# The held prop's direction per frame, measured on the video itself (使用者 2026-11-15「伊達／村上／淺井的武器還是歪的」).
#
# FlowHMR estimates the body well but not the wrists' roll: a blade driven by the captured right wrist points up to 90
# degrees off the video (docs/character_pipeline/flowhmr-mocap.md 9.20). Every Grok video shows a plain wooden prop on a
# light studio background, so its line is easy to find in the picture:
#   1. Wood pixels (brown), minus the thick parts (arms, face, the wooden dummy's post): the prop is thin and straight.
#      The longest straight run whose line passes by the captured hands is the prop.
#   2. FlowHMR's static camera (K) with its pose fitted to FlowHMR's own person boxes puts the captured joints on the
#      picture (a few pixels off), so the right hand's 3D point and the prop's image line give a plane the prop lies in.
#   3. Within that plane the prop's tilt toward or away from the camera comes from how much of it shows: the tip's
#      distance from the hand on the picture against the prop's length. Which end is the tip and which way it leans are
#      chosen per frame against the hands' order on the grip, the side in front of the body and the neighbouring frames.
# The direction is written in the captured body's torso frame (right, up, forward), so the retarget can put it on any
# skeleton whatever turns the bake added (flowhmr_ue_retarget.py video_aim).
#
#   python -I scripts/flowhmr_prop_track.py --name <clip> --out <json> [--kind blade|haft] [--overlay <png>]
import argparse
import json
import math
import os

import cv2
import numpy as np
from scipy.optimize import least_squares

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
parser = argparse.ArgumentParser()
parser.add_argument('--name', required=True)
parser.add_argument('--out', required=True)
parser.add_argument('--kind', choices=('blade', 'haft', 'gun'), default='blade',
                    help='blade: gripped near one end (katana); haft: the thick head is the tip (axe, spear); gun: the thick stock is the butt, the muzzle the tip')
parser.add_argument('--tip-m', type=float, default=None, help='prop length from the right hand to the tip, meters')
parser.add_argument('--overlay', default=None)
args = parser.parse_args()

OUT = os.path.join(ROOT, 'third_party', 'flowhmr', 'output', args.name)
cam = np.load(os.path.join(OUT, args.name + '_static_camera.npz'))
motion = np.load(os.path.join(OUT, 'flowhmr_latest.npz'))
boxes = np.load(os.path.join(OUT, args.name + '_bbox.npz'))['bbox']
J = np.asarray(motion['local_joints_positions'], np.float64)
K = np.asarray(cam['K'][0], np.float64)
N = len(J)
L_WRIST, R_WRIST, L_ELBOW, R_ELBOW, L_SH, R_SH, NECK, PELVIS = 20, 21, 18, 19, 16, 17, 12, 0
# Hand to tip along the prop (meters): a practice katana gripped at the guard, an axe or spear haft beyond the hand.
TIP_PRIOR = {'blade': 0.72, 'haft': 0.6, 'gun': 0.7}[args.kind]
BUTT_PRIOR = {'blade': 0.22, 'haft': 0.35, 'gun': 0.3}[args.kind]


# --- camera: FlowHMR's world is gravity-up with the subject facing -Z (the camera); fit its pose to the person boxes.
def camera(p):
    yaw, pitch, cx, cy, cz = p
    c, s = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    base = np.array([[-1, 0, 0], [0, -1, 0], [0, 0, 1]], float)
    ry = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
    return rx @ base @ ry, np.array([cx, cy, cz])


def to_cam(p, pts):
    r, c = camera(p)
    return (np.asarray(pts) - c) @ r.T


def project(p, pts):
    x = to_cam(p, pts)
    uv = x[..., :2] / x[..., 2:3]
    return uv * np.array([K[0, 0], K[1, 1]]) + np.array([K[0, 2], K[1, 2]])


def fit_camera():
    idx = np.arange(0, N, 3)

    def res(p):
        uv = project(p, J[idx, :22])
        r = []
        for k, i in enumerate(idx):
            u, v = uv[k, :, 0], uv[k, :, 1]
            r += [(u.min() - boxes[i, 0]) * 0.5, (u.max() - boxes[i, 2]) * 0.5, v.min() - boxes[i, 1], v.max() - boxes[i, 3]]
        return np.array(r)
    best = None
    for z in (-3.0, -5.0, -8.0):
        s = least_squares(res, [0, 0.05, 0, 1.0, z], loss='soft_l1', f_scale=20)
        if best is None or s.cost < best.cost:
            best = s
    return best.x, float(np.sqrt((best.fun ** 2).mean()))


CAM, CAM_RMS = fit_camera()


# --- the prop's image line
def wood_mask(f):
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    h, s, v = (hsv[..., i].astype(int) for i in range(3))
    return ((h >= 4) & (h <= 24) & (s >= 55) & (v >= 40) & (v <= 235)).astype(np.uint8) * 255


def fat_wood(f):
    return cv2.morphologyEx(wood_mask(f), cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (21, 21)))


def thin_wood(f):
    m = wood_mask(f)
    fat = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (21, 21)))
    fat = cv2.dilate(fat, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (11, 11)))
    t = cv2.bitwise_and(m, cv2.bitwise_not(fat))
    return cv2.morphologyEx(t, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))


def line_near_hands(t, hands_px, reach, sat_img, sat_min=100.0):
    # The longest qualifying line that is wood all along (the rim of an arm is skin: less saturated).
    segs = cv2.HoughLinesP(t, 1, np.pi / 360, 40, minLineLength=50, maxLineGap=25)
    if segs is None:
        return None
    tried = []
    while True:
        hit = one_line(t, segs, hands_px, reach, tried)
        if hit is None:
            return None
        centre, u, sel = hit
        if float(np.median(sat_img[sel[:, 1].astype(int), sel[:, 0].astype(int)])) >= sat_min:
            return hit
        tried.append(u)
        if len(tried) > 6:
            return None


def one_line(t, segs, hands_px, reach, tried):
    best, best_len = None, 0.0
    for x1, y1, x2, y2 in (s[0] for s in segs):
        a, b = np.array([x1, y1], float), np.array([x2, y2], float)
        d = b - a
        n = np.linalg.norm(d)
        if n < 1:
            continue
        u = d / n
        # The prop's line passes by a hand (FlowHMR's hands land up to ~100 px off on the picture, so loosely): off the line
        # by less than `reach`, and along it within twice that of the segment. The dummy's pegs are short and away.
        near = min(np.linalg.norm((h - a) - u * np.clip(np.dot(h - a, u), -2 * reach, n + 2 * reach)) for h in hands_px)
        if any(abs(np.dot(u, v)) > 0.995 for v in tried):
            continue
        if near < reach and n > best_len:
            best, best_len = (a, u), n
    if best is None:
        return None
    a, u = best
    # Refit on every thin wood pixel close to that line, and take its extent.
    ys, xs = np.nonzero(t)
    pts = np.stack([xs, ys], 1).astype(float)
    off = pts - a
    along = off @ u
    perp = np.abs(off @ np.array([-u[1], u[0]]))
    sel = pts[perp < 6]
    if len(sel) < 20:
        return None
    centre = sel.mean(0)
    _, _, vt = np.linalg.svd(sel - centre)
    u = vt[0]
    return centre, u, sel


def grip_on_line(sel, centre, u, fat_any, near_px):
    # Where a hand closes on the prop the thin line breaks under a thick blob (the fist): the breaks along the line, or an
    # end of the run that sits in a blob. The one nearest FlowHMR's hand (often 100+ px off on the picture) is the grip.
    t = np.sort((sel - centre) @ u)
    lo, hi = t[0], t[-1]
    cands = []
    for a_, b_ in zip(t[:-1], t[1:]):
        if 12 <= b_ - a_ <= 160:
            cands.append((a_ + b_) / 2)
    cands += [lo, hi]
    best, best_d = None, 1e9
    for c in cands:
        q = centre + u * c
        x, y = int(q[0]), int(q[1])
        if not (0 <= y < fat_any.shape[0] and 0 <= x < fat_any.shape[1]):
            continue
        y0, y1, x0, x1 = max(0, y - 12), y + 13, max(0, x - 12), x + 13
        if np.count_nonzero(fat_any[y0:y1, x0:x1]) < 60:
            continue
        d = float(np.linalg.norm(q - near_px))
        if d < best_d:
            best, best_d = q, d
    return best


def extent(sel, centre, u, h):
    # The prop's continuous run from the hand outwards on each side (gaps up to 30 px, the other hand can cover it).
    s = np.sort((sel - centre) @ u - np.dot(h - centre, u))
    out = []
    for side in (1, -1):
        vals = np.sort(s * side)
        vals = vals[vals > -15]
        reach = 0.0
        for v in vals:
            if v - reach > 70:
                break
            reach = max(reach, v)
        out.append(max(0.0, reach))
    return out  # [+u side, -u side]


def torso(j):
    right = j[R_SH] - j[L_SH]
    right /= np.linalg.norm(right)
    up = j[NECK] - j[PELVIS]
    up -= right * np.dot(up, right)
    up /= np.linalg.norm(up)
    # SMPL is right-handed: right x up points behind the body.
    fwd = -np.cross(right, up)
    return np.stack([right, up, fwd])


# What is thick wood in nearly every frame stands still: the training dummy (a haft's head moves).
STATIC = None
if args.kind in ('haft', 'gun'):
    cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
    acc, n_ = None, 0
    for k in range(N):
        ok, f = cap.read()
        if not ok:
            break
        if k % 5:
            continue
        m = (fat_wood(f) > 0).astype(np.float32)
        acc = m if acc is None else acc + m
        n_ += 1
    if acc is not None and n_ >= 10:
        STATIC = cv2.dilate(((acc / n_) >= 0.85).astype(np.uint8) * 255, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (15, 15)))
cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
frames_px = []
obs = []
for i in range(N):
    ok, f = cap.read()
    if not ok:
        obs.append(None)
        continue
    hands = project(CAM, J[i, [R_WRIST, L_WRIST]])
    height = boxes[i, 3] - boxes[i, 1]
    t = thin_wood(f)
    # Not the face: its rim survives the thin filter and reads as a short straight edge.
    head = project(CAM, J[i, 15])
    cv2.circle(t, (int(head[0]), int(head[1])), int(0.1 * height), 0, -1)
    sat_img = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)[..., 1]
    # Wood is more saturated than this person's skin (a pale practice sword on a pale-skinned actor, Asai 2026-11-16):
    # the face's saturation sets the bar.
    hx, hy = int(head[0]), int(head[1])
    r_ = max(6, int(0.035 * height))
    face = sat_img[max(0, hy - r_):hy + r_, max(0, hx - r_):hx + r_]
    sat_min = min(100.0, float(np.median(face)) + 12.0) if face.size else 100.0
    hit = line_near_hands(t, list(hands), 0.15 * height, sat_img, sat_min)
    loose = False
    if hit is None:
        # FlowHMR's hands can land 100+ px off on the picture (Asai attack's follow-through): the longest wood line around
        # the person instead, as long as a fifth of them, at a lower confidence.
        x0, y0, x1, y1 = boxes[i]
        w_ = x1 - x0
        centre_px = np.array([(x0 + x1) / 2, (y0 + y1) / 2])
        hit = line_near_hands(t, [centre_px], 0.5 * max(w_, height), sat_img, sat_min)
        if hit is not None and np.ptp(hit[2] @ hit[1]) < 0.2 * height:
            hit = None
        loose = hit is not None
    if hit is None:
        obs.append(None)
        continue
    centre, u, sel = hit
    # The grip point on the picture: the fist's break in the line nearest FlowHMR's right hand, else that hand's foot.
    g = grip_on_line(sel, centre, u, fat_wood(f), hands[0])
    on_line = g is not None
    h = g if on_line else centre + u * np.dot(hands[0] - centre, u)
    plus, minus = extent(sel, centre, u, h)
    # A haft's head (axe, spearhead) is a thick block of wood at one end of the thin line: wood blob just past each end.
    head = (0.0, 0.0)
    if args.kind in ('haft', 'gun'):
        # Saturated wood only (skin is paler), and not what stands still all clip long (the training dummy).
        hsv_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
        fat = cv2.bitwise_and(fat_wood(f), ((hsv_[..., 1] >= 120).astype(np.uint8) * 255))
        if STATIC is not None:
            fat = cv2.bitwise_and(fat, cv2.bitwise_not(STATIC))
        def blob(end):
            m = np.zeros_like(fat)
            cv2.circle(m, (int(end[0]), int(end[1])), 35, 255, -1)
            return float(np.count_nonzero(cv2.bitwise_and(m, fat)))
        head = (blob(h + u * plus), blob(h - u * minus))
    z = to_cam(CAM, J[i, R_WRIST])[2]
    if os.environ.get('OM_PROP_DEBUG') and i % 16 == 2:
        print('dbg', i, 'ext', [round(e) for e in (plus, minus)], 'u', u.round(2), 'miss', round(float(np.linalg.norm(hands[0] - h))))
    obs.append({'on_line': on_line, 'head': head, 'loose': loose, 'u': u, 'grip_px': h, 'ext': (plus, minus), 'z': z, 'hands': hands,
                'miss_px': float(np.linalg.norm(hands[0] - h))})

# The tip's length on the picture's scale: at least the prior, more where the video shows it longer.
fx = K[0, 0]
# Foreshortening from the whole visible run (both sides of the hand): an axe's thick head drops out of the thin line, so
# one side alone under-reads; the whole run does not depend on which end is the tip (Murakami idle 2026-11-16).
seen = [(o['ext'][0] + o['ext'][1]) * o['z'] / fx for o in obs if o]
# The clip's own longest showing (90th percentile) is the prop lying across the picture; the prior only floors it, or a
# prop the video shows shorter than the prior (an axe whose thick head drops out of the thin line) reads as pointing at
# the camera in every frame (Murakami idle 2026-11-16).
# The median, with room: a run within 0.8 of it lies across the picture (an occasional long false line, a forearm,
# must not make every other frame read as pointing at the camera).
tip_m = args.tip_m or max(0.6 * (TIP_PRIOR + BUTT_PRIOR), 0.8 * float(np.median(seen)) if seen else TIP_PRIOR + BUTT_PRIOR)


def plane_basis(o, i):
    # a: in the picture plane at the hand's depth along +u; b: along the view ray through the hand (away from camera).
    xh = to_cam(CAM, J[i, R_WRIST])
    b = xh / np.linalg.norm(xh)
    p1 = np.array([(o['grip_px'][0] - K[0, 2]) / fx, (o['grip_px'][1] - K[1, 2]) / K[1, 1], 1.0])
    q = o['grip_px'] + 40 * o['u']
    p2 = np.array([(q[0] - K[0, 2]) / fx, (q[1] - K[1, 2]) / K[1, 1], 1.0])
    n = np.cross(p1, p2)
    a = np.cross(n, b)
    a /= np.linalg.norm(a)
    if np.dot(a[:2], o['u']) < 0:
        a = -a
    return a, b


r_cam, _ = camera(CAM)
cands, unary = [], []
for i, o in enumerate(obs):
    if o is None:
        cands.append([])
        unary.append([])
        continue
    a, b = plane_basis(o, i)
    T = torso(J[i])
    rows, costs = [], []
    for side in (1, -1):
        e_tip, e_butt = o['ext'] if side == 1 else o['ext'][::-1]
        c = min(1.0, (e_tip + e_butt) * o['z'] / (fx * tip_m))
        for lean in (1, -1):
            d_cam = side * c * a + lean * math.sqrt(max(0.0, 1 - c * c)) * b
            d = r_cam.T @ d_cam                       # camera -> FlowHMR world
            cost = 0.0
            # The longer visible side is the tip, unless the prop is foreshortened (then the hidden side may be).
            short = (e_tip + e_butt) * o['z'] / fx < 0.3 * tip_m
            if short and args.kind == 'blade':
                # Pointed at the camera: only the hilt shows below the fists (Asai idle), the blade is the hidden side.
                if e_tip > e_butt:
                    cost += 1.5
            elif e_tip < e_butt:
                cost += 2.0 * min(1.0, (e_butt - e_tip) / 40.0)
            if args.kind == 'blade':
                # The left hand holds the hilt below the right one: on the butt side.
                lh = o['hands'][1] - o['grip_px']
                gap = np.dot(lh, o['u'] * side)
                # Only a left hand on the prop's line (both hands on the hilt), not one held out free.
                if abs(np.dot(lh, (-o['u'][1], o['u'][0]))) < 30 and abs(gap) < 150:
                    cost += 2.5 * min(1.0, max(0.0, gap) / 25.0)
            if args.kind in ('haft', 'gun'):
                # A haft's head end carries the thick block; a gun's thick end is its stock, the muzzle the other way.
                hp, hm = o['head'] if side == 1 else o['head'][::-1]
                if hp + hm > 300:
                    cost += 3.0 * (hm if args.kind == 'haft' else hp) / (hp + hm)
            # In front of the body rather than through it.
            cost += 0.6 * max(0.0, -np.dot(d, T[2]))
            rows.append(d)
            costs.append(cost)
    cands.append(rows)
    unary.append(costs)

# Viterbi over the frames that have a line: unary + the turn between neighbours.
best_path = [None] * N
idx = [i for i in range(N) if cands[i]]
if idx:
    score = {idx[0]: list(unary[idx[0]])}
    back = {}
    for p, i in zip(idx, idx[1:]):
        gap = i - p
        sc, bk = [], []
        for d, cu in zip(cands[i], unary[i]):
            opts = [score[p][j] + 2.0 * math.acos(max(-1, min(1, float(np.dot(d, dp))))) / math.pi / max(1, gap ** 0.5)
                    for j, dp in enumerate(cands[p])]
            j = int(np.argmin(opts))
            sc.append(opts[j] + cu)
            bk.append(j)
        score[i] = sc
        back[i] = bk
    j = int(np.argmin(score[idx[-1]]))
    for k in range(len(idx) - 1, -1, -1):
        i = idx[k]
        best_path[i] = j
        if k:
            j = back[i][j]

rows = []
for i in range(N):
    if best_path[i] is None:
        rows.append(None)
        continue
    d = cands[i][best_path[i]]
    o = obs[i]
    T = torso(J[i])
    # Confidence: a clear line through the hand, not hugely foreshortened.
    total = o['ext'][0] + o['ext'][1]
    h_px = boxes[i, 3] - boxes[i, 1]
    hand_ok = 1.0 if o['on_line'] else min(1.0, max(0.0, (0.2 * h_px - o['miss_px']) / (0.1 * h_px)))
    conf = min(1.0, total / 60.0) * (0.6 if o['loose'] else 1.0) * max(hand_ok, 0.8 if o['on_line'] else 0.0)
    rows.append({'world': [round(float(c), 4) for c in d], 'torso': [round(float(c), 4) for c in T @ d],
                 'conf': round(float(conf), 3)})

# Smoothing: a frame whose direction is far from both neighbours' median (a wrong line for one frame) takes the median;
# gaps of up to 12 frames between confident frames are bridged by turning from one side to the other (2026-11-16 巡檢：
# 沒對齊的格子要補).
def _unit(v):
    v = np.asarray(v, float)
    n = np.linalg.norm(v)
    return v / n if n > 1e-9 else v
good = [i for i in range(N) if rows[i] and rows[i]['conf'] >= 0.5]
for i in good:
    nb = [np.array(rows[k]['torso']) for k in range(i - 3, i + 4) if 0 <= k < N and k != i and rows[k] and rows[k]['conf'] >= 0.5]
    if len(nb) >= 3:
        med = _unit(np.median(np.stack(nb), axis=0))
        if float(np.dot(med, rows[i]['torso'])) < math.cos(math.radians(50)):
            rows[i]['torso'] = [round(float(c), 4) for c in med]
            rows[i]['conf'] = round(rows[i]['conf'] * 0.8, 3)
good = [i for i in range(N) if rows[i] and rows[i]['conf'] >= 0.5]
bridged = 0
for a_, b_ in zip(good, good[1:]):
    if 1 < b_ - a_ <= 13:
        da, db = np.array(rows[a_]['torso']), np.array(rows[b_]['torso'])
        for k in range(a_ + 1, b_):
            t_ = (k - a_) / (b_ - a_)
            d = _unit((1 - t_) * da + t_ * db) if float(np.dot(da, db)) > -0.5 else (da if t_ < 0.5 else db)
            rows[k] = {'world': rows[k]['world'] if rows[k] else [0.0, 0.0, 0.0], 'torso': [round(float(c), 4) for c in d],
                       'conf': round(0.75 * min(rows[a_]['conf'], rows[b_]['conf']), 3)}
            bridged += 1

# Gaps (no line found) take the nearest frames' direction at no confidence.
filled = 0
for i in range(N):
    if rows[i] is None:
        near = min((k for k in range(N) if rows[k]), key=lambda k: abs(k - i), default=None)
        if near is not None:
            rows[i] = dict(rows[near], conf=0.0)
            filled += 1
json.dump({'schema': 'omoba.flowhmr-prop-track.v1', 'name': args.name, 'kind': args.kind, 'frames': N,
           'camera': [round(float(c), 4) for c in CAM], 'camera_box_rms_px': round(CAM_RMS, 1), 'tip_m': round(tip_m, 3),
           'found': sum(1 for o in obs if o), 'filled': filled, 'bridged': bridged, 'rows': rows}, open(args.out, 'w', encoding='utf-8'))
print(f'OM_PROP {args.name}: line in {sum(1 for o in obs if o)}/{N} frames, camera rms {CAM_RMS:.1f}px, tip {tip_m:.2f} m')

if args.overlay:
    cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
    tiles = []
    picks = np.linspace(2, N - 3, 12).astype(int)
    for i in range(N):
        ok, f = cap.read()
        if not ok or i not in picks:
            continue
        hand = J[i, R_WRIST]
        if rows[i]:
            d = np.array(rows[i]['world'])
            a_, b_ = project(CAM, np.stack([hand, hand + d * tip_m * 0.7]))
            if obs[i] is not None:
                shift = obs[i]['grip_px'] - a_
                a_, b_ = a_ + shift, b_ + shift
                cv2.circle(f, tuple(int(c) for c in obs[i]['grip_px']), 8, (255, 0, 0), -1)
            cv2.line(f, tuple(int(c) for c in a_), tuple(int(c) for c in b_), (0, 0, 255) if rows[i]['conf'] > 0.3 else (0, 160, 255), 5)
            # Top view inset: the prop from above (x right on the picture = -X world, up = toward the camera).
            ox, oy = 90, 90
            cv2.rectangle(f, (0, 0), (180, 180), (40, 40, 40), -1)
            cv2.circle(f, (ox, oy), 4, (255, 255, 255), -1)
            cv2.line(f, (ox, oy), (int(ox - d[0] * 80), int(oy + d[2] * 80)), (0, 0, 255), 4)
            T = torso(J[i])
            cv2.line(f, (ox, oy), (int(ox - T[2][0] * 40), int(oy + T[2][2] * 40)), (0, 255, 0), 2)
            cv2.putText(f, f'{i} c{rows[i]["conf"]:.2f} up{d[1]:+.2f}', (8, 172), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 2)
        for hpx, col in zip(project(CAM, J[i, [R_WRIST, L_WRIST]]), ((0, 255, 255), (255, 0, 255))):
            cv2.circle(f, tuple(int(c) for c in hpx), 10, col, 3)
        tiles.append(cv2.resize(f, (640, 360)))
    while len(tiles) % 4:
        tiles.append(np.zeros_like(tiles[0]))
    cv2.imwrite(args.overlay, np.vstack([np.hstack(tiles[k:k + 4]) for k in range(0, len(tiles), 4)]))
