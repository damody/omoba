# 武器 6D 追蹤（B 2026-11-30，weapon-in-mocap.md §2.7；巡檢 2026-11-30 代使用者決定換進伊達流程）.
#
# The held weapon's whole pose per frame fitted to the video with its own mesh (a render-and-compare fit), in place of
# flowhmr_prop_track.py's 2D line lifted to 3D. Camera: the one flowhmr_prop_track.py fitted (its json's camera, the
# same the rest of the pipeline uses). Observation: the painted prop's colour mask (flowhmr_prop_colors.json). Model: the
# weapon mesh at the size the video shows (styles.WEAPON6D), the grip point at the origin. Per frame a rotation (6D form)
# and a translation minimise:
#   - the projected surface points' distance outside the paint (or the gripping glove, which may hide it);
#   - the paint's distance from the projected surface (coverage; a gun's only beyond --cover-far of the paint's reach);
#   - the grip on the gripping glove's middle on the picture, its depth near FlowHMR's wrist;
#   - the mesh tip on the painted tip where it shows (--tip-w);
#   - smoothness against the frame before.
# The first frame searches 4000 rotations (two turns about the axis). Every later frame also tries the axis mirrored in
# depth (one picture shows both) and the previous pose turned end for end where the tip shows, choosing on the picture
# and on how far the axis turned (--turn-w). A blade's edge up or edge down look alike: one choice for the clip, the one
# the arm holds with the smaller wrist bend (the game's attachment, --attach); a gun keeps the picture's.
#
# Output: the omoba.flowhmr-prop-track.v2 json of the base track with its rows' axis rebuilt from the fit (world, torso,
# heading, img_deg; face_torso / face_heading = the mesh side --side-axis turned with it; how / face_how = '6d') and the
# fit itself (r6d = the 3x3 rotation of the mesh's scaled axes in FlowHMR world, row-major; t6d = the grip point there,
# metres; iou; tip_err_pct), method
# 'weapon6d', side_axis for flowhmr_ue_retarget.py weapon_aim. Every other field of the base track is kept (camera,
# recoil_deg, gpx).
#
#   python -I scripts/flowhmr_weapon6d.py --name <clip> --key <clip[#l]> --kind blade|gun --grip-hand l|r --base <prop.json>
#       --mesh <mesh.npz> --scale sx,sy,sz --grip gx,gy,gz --attach P,Y,R --rest-height H --out <json> [--overlay <png>]
import argparse
import json
import math
import os

import cv2
import numpy as np
import torch

# OM_PROP_ROOT: a trial copy outside scripts/ (flowhmr_clip.lua OM_TRIAL_WEAPON6D) finds the repo as flowhmr_prop_track.py does.
ROOT = os.environ.get('OM_PROP_ROOT') or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ap = argparse.ArgumentParser()
ap.add_argument('--name', required=True)
ap.add_argument('--key', required=True, help='the track and colour key: <clip> or <clip>#<hand>')
ap.add_argument('--kind', required=True, choices=('blade', 'gun'))
ap.add_argument('--grip-hand', required=True, choices=('l', 'r'))
ap.add_argument('--base', required=True, help='flowhmr_prop_track.py json of the same key (its camera and rows)')
ap.add_argument('--mesh', required=True, help='npz of v (UE mesh cm) and f (triangles), flowhmr_weapon6d_mesh.py')
ap.add_argument('--scale', required=True, help='the mesh scale the video shows, sx,sy,sz')
ap.add_argument('--grip', required=True, help='the grip point in mesh units, gx,gy,gz')
ap.add_argument('--attach', required=True, help='the game attachment rotation P,Y,R (moba_tripo_hero_visuals.lua placed)')
ap.add_argument('--side-axis', default=None, help='the mesh side written as the face (blade default 0,0,-1, its edge; gun 0,0,1)')
ap.add_argument('--rest-height', type=float, required=True, help="the hero rig's head-to-ankle height over its full height")
ap.add_argument('--glove', default='95,130', help='the gripping glove hue range (OpenCV H), may hide the prop')
ap.add_argument('--fit-xmin', type=float, default=None, help='fit only the mesh beyond this X (mesh units)')
ap.add_argument('--cover-far', type=float, default=0.0, help='coverage only for paint farther from the wrist than this share of the farthest')
ap.add_argument('--grip-w', type=float, default=0.3)
ap.add_argument('--tip-w', type=float, default=1.0)
ap.add_argument('--turn-w', type=float, default=4.0)
ap.add_argument('--no-depth-flip', action='store_true', help='trial only: no depth-mirrored candidate')
ap.add_argument('--out', required=True)
ap.add_argument('--overlay', default=None)
ap.add_argument('--sig', default='', help='the settings flowhmr_clip.lua fitted with (its freshness check)')
ap.add_argument('--camera', default=None,
               help='the camera fitted to the gloves and the feet, five numbers as the line track writes them, in place of the '
                    "line track's (styles.WEAPON6D camera; B 2026-11-30, weapon-in-mocap.md 2.7 第十二段: the line track's own camera "
                    'is fitted to FlowHMR, not to where the hands and the feet are on the picture)')
a = ap.parse_args()
dev = 'cuda' if torch.cuda.is_available() else 'cpu'
OUT = os.path.join(ROOT, 'third_party', 'flowhmr', 'output', a.name)
K = np.load(os.path.join(OUT, a.name + '_static_camera.npz'))['K'][0].astype(np.float64)
J = np.load(os.path.join(OUT, 'flowhmr_latest.npz'))['local_joints_positions'].astype(np.float64)
base = json.load(open(a.base, encoding='utf-8'))
cam_p = [float(c) for c in a.camera.split(',')] if a.camera else base['camera']
colors = json.load(open(os.path.join(ROOT, 'scripts', 'flowhmr_prop_colors.json'), encoding='utf-8'))
assert a.key in colors, f'{a.key}: no painted colours in flowhmr_prop_colors.json (the 6D fit needs the paint)'
colors = colors[a.key]
NAMED = {'green': (30, 60, 80, 255, 40, 255)}
L_WRIST, R_WRIST, L_ELBOW, R_ELBOW, L_SH, R_SH, NECK, PELVIS = 20, 21, 18, 19, 16, 17, 12, 0
WR, EL = (L_WRIST, L_ELBOW) if a.grip_hand == 'l' else (R_WRIST, R_ELBOW)


def rngs(spec):
    if spec is None:
        return []
    if isinstance(spec, str):
        return [NAMED[spec]]
    if spec and isinstance(spec[0], (int, float)):
        return [tuple(spec)]
    return [tuple(s) if not isinstance(s, str) else NAMED[s] for s in spec]


RANGES = rngs(colors.get('shaft')) + rngs(colors.get('tip'))
TIPR = rngs(colors.get('tip'))
G0, G1 = (int(x) for x in a.glove.split(','))


def camera(p):
    yaw, pitch, cx, cy, cz = p
    c, s = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    b_ = np.array([[-1, 0, 0], [0, -1, 0], [0, 0, 1]], float)
    ry = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
    return rx @ b_ @ ry, np.array([cx, cy, cz])


CR, CC = camera(cam_p)
CRt = torch.tensor(CR, device=dev, dtype=torch.float32)
CCt = torch.tensor(CC, device=dev, dtype=torch.float32)
Kt = torch.tensor(K, device=dev, dtype=torch.float32)


def project_t(X):
    x = (X - CCt) @ CRt.T
    uv = x[:, :2] / x[:, 2:3].clamp(min=1e-3)
    return uv * torch.stack([Kt[0, 0], Kt[1, 1]]) + torch.stack([Kt[0, 2], Kt[1, 2]])


def project(X):
    x = (np.asarray(X) - CC) @ CR.T
    return x[..., :2] / x[..., 2:3] * np.array([K[0, 0], K[1, 1]]) + np.array([K[0, 2], K[1, 2]])


def rotator(P, Y, R):
    # UE FRotationMatrix: columns = where the mesh's X, Y, Z go in the hand bone's frame.
    sp, cp = math.sin(math.radians(P)), math.cos(math.radians(P))
    sy, cy = math.sin(math.radians(Y)), math.cos(math.radians(Y))
    sr, cr = math.sin(math.radians(R)), math.cos(math.radians(R))
    return np.stack([np.array([cp * cy, cp * sy, sp]), np.array([sr * sp * cy - cr * sy, sr * sp * sy + cr * cy, -sr * cp]),
                     np.array([-(cr * sp * cy + sr * sy), cy * sr - cr * sp * sy, cr * cp])], 1)


# The person's stature against the rig's head-to-ankle share: metres per game unit.
stat = float(np.median((J[:, 15, 1] - 0.5 * (J[:, 7, 1] + J[:, 8, 1])) / a.rest_height))
UNIT = stat / 100.0
m = np.load(a.mesh)
V = m['v'].astype(np.float64)
F = m['f']
S3 = np.array([float(x) for x in a.scale.split(',')])
GRIP = np.array([float(x) for x in a.grip.split(',')])
RA = rotator(*(float(x) for x in a.attach.split(',')))
SIDE = np.array([float(x) for x in a.side_axis.split(',')]) if a.side_axis else np.array([0.0, 0.0, -1.0 if a.kind == 'blade' else 1.0])
Vm = (V - GRIP) * S3 * UNIT
tri = Vm[F]
area = 0.5 * np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1)
rng = np.random.default_rng(0)
idx = rng.choice(len(F), 3000, p=area / area.sum())
u_, v_ = rng.random(3000), rng.random(3000)
sw = u_ + v_ > 1
u_[sw], v_[sw] = 1 - u_[sw], 1 - v_[sw]
P = np.concatenate([tri[idx, 0] + u_[:, None] * (tri[idx, 1] - tri[idx, 0]) + v_[:, None] * (tri[idx, 2] - tri[idx, 0]), Vm])
if a.fit_xmin is not None:
    P = P[P[:, 0] / (S3[0] * UNIT) + GRIP[0] > a.fit_xmin]
Pt = torch.tensor(P, device=dev, dtype=torch.float32)
TIP_V = Vm[np.argmax(V[:, 0])]
TIP_M = torch.tensor(TIP_V, device=dev, dtype=torch.float32)
LEN_M = float(np.linalg.norm(TIP_V - Vm[np.argmin(V[:, 0])]))
AX = np.array([1.0, 0, 0])


def r6_to_R(r):
    a1, a2 = r[:3], r[3:]
    b1 = a1 / a1.norm()
    b2 = a2 - (b1 @ a2) * b1
    b2 = b2 / b2.norm()
    return torch.stack([b1, b2, torch.cross(b1, b2, dim=0)], 1)


def skew(v):
    return torch.tensor([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]], device=dev)


cap = cv2.VideoCapture(os.path.join(OUT, a.name + '_30fps.mp4'))
frames = []
while True:
    ok, f = cap.read()
    if not ok:
        break
    frames.append(f)
N = min(len(frames), len(J), int(base['frames']))
H_, W_ = frames[0].shape[:2]


def hsv_mask(hsv, ranges):
    mk = np.zeros(hsv.shape[:2], bool)
    for h0, h1, s0, s1, v0, v1 in ranges:
        hh = (hsv[..., 0] >= h0) & (hsv[..., 0] <= h1) if h0 <= h1 else (hsv[..., 0] >= h0) | (hsv[..., 0] <= h1)
        mk |= hh & (hsv[..., 1] >= s0) & (hsv[..., 1] <= s1) & (hsv[..., 2] >= v0) & (hsv[..., 2] <= v1)
    return mk


def masks(f, wrist_px, k):
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    mk = cv2.morphologyEx(hsv_mask(hsv, RANGES).astype(np.uint8), cv2.MORPH_OPEN, np.ones((2, 2), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(mk, 8)
    keep = np.zeros_like(mk)
    # Pieces of some size near the gripping hand (the weapon), not specks on the other glove.
    reach = 0.45 * stat * K[0, 0] / max(1e-3, ((J[k, WR] - CC) @ CR.T)[2])
    for j in range(1, n):
        if st[j, cv2.CC_STAT_AREA] < 12:
            continue
        ys, xs = np.nonzero(lab == j)
        if np.min(np.hypot(xs - wrist_px[0], ys - wrist_px[1])) < reach:
            keep[lab == j] = 1
    hh = ((hsv[..., 0] >= G0) & (hsv[..., 0] <= G1)) if G0 <= G1 else ((hsv[..., 0] >= G0) | (hsv[..., 0] <= G1))
    glove = hh & (hsv[..., 1] >= 80) & (hsv[..., 2] >= 40)
    return keep.astype(bool), glove, hsv


def dist_t(mask):
    d = cv2.distanceTransform((~mask).astype(np.uint8), cv2.DIST_L2, 5)
    return torch.tensor(d, device=dev, dtype=torch.float32)


def sample(img, uv):
    g = torch.stack([uv[:, 0] / (W_ - 1) * 2 - 1, uv[:, 1] / (H_ - 1) * 2 - 1], 1)[None, None]
    return torch.nn.functional.grid_sample(img[None, None], g, align_corners=True, padding_mode='border')[0, 0, 0]


def loss_fn(r6, t, D_in, Mpts, wrist, prev, glove_px, tip_px):
    R = r6_to_R(r6)
    uv = project_t(Pt @ R.T + t)
    l_in = (sample(D_in, uv).clamp(max=20) ** 2).mean()
    l_cov = (torch.cdist(Mpts, uv).min(1).values.clamp(max=20) ** 2).mean() if len(Mpts) else torch.zeros((), device=dev)
    if glove_px is not None:
        g2 = project_t(t[None])[0]
        zc = ((t - CCt) @ CRt.T)[2]
        zw = ((wrist - CCt) @ CRt.T)[2]
        l_grip = a.grip_w * (((g2 - glove_px).norm() / 4.0) ** 2 + ((zc - zw) / 0.10) ** 2)
    else:
        l_grip = a.grip_w * ((t - wrist).norm() / 0.08) ** 2
    l_s = torch.zeros((), device=dev)
    if prev is not None:
        l_s = 2.0 * ((r6 - prev[0]).norm() ** 2) + 200.0 * ((t - prev[1]).norm() ** 2)
    l_tip = torch.zeros((), device=dev)
    if tip_px is not None:
        l_tip = a.tip_w * ((project_t((TIP_M @ R.T + t)[None])[0] - tip_px).norm() / 6.0) ** 2
    return l_in + l_cov + l_grip + l_s + l_tip


def rand_rot(n, g):
    q = torch.randn(n, 4, generator=g)
    q = q / q.norm(dim=1, keepdim=True)
    w, x, y, z = q.T
    return torch.stack([torch.stack([1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], 1),
                        torch.stack([2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], 1),
                        torch.stack([2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)], 1)], 1)


def raster(R, t, shape):
    uv = project(tri.reshape(-1, 3) @ R.T + t).reshape(-1, 3, 2)
    sil = np.zeros(shape, np.uint8)
    cv2.fillPoly(sil, [np.round(q * 8).astype(np.int32) for q in uv], 1, lineType=cv2.LINE_8, shift=3)
    return sil.astype(bool)


rng_t = torch.Generator().manual_seed(0)
fit = []
prev = None
for k in range(N):
    wrist = J[k, WR]
    wpx = project(wrist[None])[0]
    mk, glove, hsv = masks(frames[k], wpx, k)
    D_in = dist_t(mk | cv2.dilate(glove.astype(np.uint8), np.ones((5, 5), np.uint8)).astype(bool))
    ys, xs = np.nonzero(mk)
    if a.cover_far > 0 and len(xs):
        dd = np.hypot(xs - wpx[0], ys - wpx[1])
        kf = dd > a.cover_far * dd.max()
        ys, xs = ys[kf], xs[kf]
    sel = rng.choice(len(xs), min(800, len(xs)), replace=False) if len(xs) else []
    Mpts = torch.tensor(np.stack([xs[sel], ys[sel]], 1) if len(xs) else np.zeros((0, 2)), device=dev, dtype=torch.float32)
    wrist_t = torch.tensor(wrist, device=dev, dtype=torch.float32)
    tip_px = None
    if a.tip_w > 0 and TIPR:
        tm = hsv_mask(hsv, TIPR) & mk
        if tm.sum() >= 15:
            ty, tx = np.nonzero(tm)
            far_ = np.argmax(np.hypot(tx - wpx[0], ty - wpx[1]))
            tip_px = torch.tensor([tx[far_], ty[far_]], device=dev, dtype=torch.float32)
    # The gripping glove: its piece nearest the wrist's projection (FlowHMR's wrist sits ~15 px off the video's glove).
    gl = cv2.morphologyEx(glove.astype(np.uint8), cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    n_, _, st_, cen_ = cv2.connectedComponentsWithStats(gl, 8)
    glove_px = None
    cand = [j for j in range(1, n_) if st_[j, cv2.CC_STAT_AREA] > 30]
    if cand:
        j = min(cand, key=lambda j: np.hypot(*(cen_[j] - wpx)))
        glove_px = torch.tensor(cen_[j], device=dev, dtype=torch.float32)
    if prev is None:
        Rs = rand_rot(4000, rng_t).to(dev)
        if glove_px is not None:
            zw = float(((wrist_t - CCt) @ CRt.T)[2])
            g_ = glove_px.cpu().numpy()
            xc = np.array([(g_[0] - K[0, 2]) / K[0, 0] * zw, (g_[1] - K[1, 2]) / K[1, 1] * zw, zw])
            wrist_t = torch.tensor(xc @ CR + CC, device=dev, dtype=torch.float32)
        best = None
        for i in range(0, 4000, 500):
            Rb = Rs[i:i + 500]
            uv = project_t((torch.einsum('bij,pj->bpi', Rb, Pt) + wrist_t).reshape(-1, 3)).reshape(len(Rb), -1, 2)
            li = torch.stack([sample(D_in, u).clamp(max=40).mean() for u in uv])
            lc = torch.stack([torch.cdist(Mpts, u).min(1).values.clamp(max=40).mean() for u in uv]) if len(Mpts) else torch.zeros_like(li)
            j = int((li + lc).argmin())
            if best is None or float((li + lc)[j]) < best[0]:
                best = (float((li + lc)[j]), Rb[j])
        R0 = best[1]
        Kx = skew(R0[:, 0] / R0[:, 0].norm())
        starts = [R0, (torch.eye(3, device=dev) + 2 * Kx @ Kx) @ R0]
        iters = 400
    else:
        starts, iters = ['prev'], 120
        Rp = r6_to_R(prev[0])
        if tip_px is not None:
            # A swing can turn the blade round within a frame: the previous pose turned end for end too.
            Kz = skew(Rp[:, 2] / Rp[:, 2].norm())
            starts.append((torch.eye(3, device=dev) + 2 * Kz @ Kz) @ Rp)
        if not a.no_depth_flip:
            # One picture, two axes: mirrored through the plane square to the line of sight they look the same.
            ax0 = Rp[:, 0]
            vv = prev[1] - CCt
            vv = vv / vv.norm()
            ax1 = ax0 - 2 * (ax0 @ vv) * vv
            c_ = torch.cross(ax0, ax1, dim=0)
            sn = c_.norm()
            if sn > 1e-4:
                Kk = skew(c_ / sn)
                ang = torch.atan2(sn, ax0 @ ax1)
                starts.append((torch.eye(3, device=dev) + torch.sin(ang) * Kk + (1 - torch.cos(ang)) * Kk @ Kk) @ Rp)
    cands = []
    for st in starts:
        if isinstance(st, str):
            r6 = prev[0].clone().requires_grad_(True)
        else:
            r6 = torch.cat([st[:, 0], st[:, 1]]).clone().requires_grad_(True)
        t = (prev[1] if prev is not None else wrist_t).clone().requires_grad_(True)
        opt = torch.optim.Adam([r6, t], lr=0.01)
        for it in range(iters):
            opt.zero_grad()
            l = loss_fn(r6, t, D_in, Mpts, wrist_t, prev, glove_px, tip_px)
            l.backward()
            opt.step()
            if it == iters // 2:
                for g_ in opt.param_groups:
                    g_['lr'] = 0.003
        score = float(l)
        if prev is not None:
            # On the picture and on how far the axis turned, not on the 6D smoothing alone.
            l_img = loss_fn(r6.detach(), t.detach(), D_in, Mpts, wrist_t, None, glove_px, tip_px)
            score = float(l_img) + a.turn_w * (1 - float(r6_to_R(r6.detach())[:, 0] @ r6_to_R(prev[0])[:, 0]))
        cands.append((score, r6.detach(), t.detach()))
    _, r6, t = min(cands, key=lambda c_: c_[0])
    prev = (r6, t)
    R = r6_to_R(r6).cpu().numpy().astype(np.float64)
    tt = t.cpu().numpy().astype(np.float64)
    sil = raster(R, tt, mk.shape)
    vis = ~glove
    iou = float((sil & mk & vis).sum() / max(1, ((sil | mk) & vis).sum()))
    tip_err = None
    if tip_px is not None:
        tip_err = float(np.linalg.norm(project((R @ TIP_V + tt)[None])[0] - tip_px.cpu().numpy()))
    fit.append({'R': R, 't': tt, 'iou': iou, 'tip_err_px': tip_err, 'paint_px': int(mk.sum())})
    if k % 30 == 0:
        print(f'OM_W6D {a.key} frame {k}: iou {iou:.3f}' + ('' if tip_err is None else f' tip {tip_err:.1f}px'), flush=True)


def torso(j):
    right = j[R_SH] - j[L_SH]
    right /= np.linalg.norm(right)
    up = j[NECK] - j[PELVIS]
    up -= right * np.dot(up, right)
    up /= np.linalg.norm(up)
    return np.stack([right, up, -np.cross(right, up)])


# The edge up or down (the turn of the mesh half round its length): one choice for the clip, the one the gripping arm
# holds with the smaller wrist bend (FlowHMR forearm against the fingers the game's attachment gives that pose). The half
# turn is about the grip-to-tip line, so the tip stays on the painted tip: about the mesh x the katana's tip (3 deg off
# it) swung 6 deg off the picture (B 11-30 formal: the turned clips 8-9 % tip error, 10 deg far-end angle).
_c = TIP_V / np.linalg.norm(TIP_V)
FLIP = 2.0 * np.outer(_c, _c) - np.eye(3)


def bend(R, k):
    Hh = R @ RA.T
    fingers = -Hh[:, 1]
    fa = J[k, WR] - J[k, EL]
    return math.degrees(math.acos(max(-1.0, min(1.0, float(fa @ fingers) / (np.linalg.norm(fa) + 1e-9)))))


b0 = float(np.median([bend(f_['R'], k) for k, f_ in enumerate(fit)]))
b1 = float(np.median([bend(f_['R'] @ FLIP, k) for k, f_ in enumerate(fit)]))
# Only a blade: a gun's stock and lock show which way up it is, the picture already chose (B 11-30 formal: the three
# guns the arm turned over fell to contour 0.06 against the old 0.33-0.40).
roll_flip = a.kind == 'blade' and b1 < b0
# A blade painted with two edge bands (flowhmr_prop_colors.json edge_bands, the first band the edge's; B 2026-11-30, 巡檢,
# weapon-in-mocap.md 2.7: the arm chose the edge wrong for a whole clip, 伊達 IdleKY 0/151, Critical3KY 0/72, the game grip
# lacking a ~100 degree turn): the edge is the paint's wherever the video shows it. Per frame the fitted edge's side across
# the blade on the picture against the side the edge band lies on; a frame that disagrees turns half round the grip-to-tip
# line. A frame where the bands cannot tell (either under 30 px, the two not apart, or the edge nearly toward the lens)
# takes the nearest frame that can (the earlier on a tie), never the arm, so the edge does not flip midway. Unpainted
# blades keep the arm's choice.
EDGE_BANDS = colors.get('edge_bands') if a.kind == 'blade' else None
edge_from, band_counts = 'arm', None
if EDGE_BANDS and len(EDGE_BANDS) == 2:
    def band_side(R, t, f):
        g, tp, ed = project(np.stack([t, R @ TIP_V + t, R @ SIDE * 0.05 + t]))
        u = tp - g
        ln = float(np.linalg.norm(u))
        if ln < 10:
            return 0
        u /= ln
        nrm = np.array([-u[1], u[0]])
        d_ = ed - g
        dn = float(d_ @ nrm) / max(1e-6, float(np.linalg.norm(d_)))
        if abs(dn) < 0.25:
            return 0
        hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
        o = []
        for r_ in EDGE_BANDS:
            ys, xs = np.nonzero(hsv_mask(hsv, rngs(r_)))
            pp = np.stack([xs, ys], 1).astype(float) - g
            al, of = pp @ u, pp @ nrm
            o.append(of[(al >= 0.05 * ln) & (al <= 1.15 * ln) & (np.abs(of) <= 0.08 * H_)])
        if len(o[0]) < 30 or len(o[1]) < 30 or abs(float(np.median(o[0])) - float(np.median(o[1]))) < 1.0:
            return 0
        return 1 if (np.median(o[0]) - np.median(o[1])) * dn > 0 else -1
    vote = [band_side(f_['R'], f_['t'], frames[k]) for k, f_ in enumerate(fit)]
    known = [k for k, v_ in enumerate(vote) if v_]
    if known:
        edge_from = 'bands'
        turn = [vote[min(known, key=lambda j: (abs(j - k), j))] < 0 for k in range(len(fit))]
        for f_, t_ in zip(fit, turn):
            if t_:
                f_['R'] = f_['R'] @ FLIP
        band_counts = {'kept': sum(1 for v_ in vote if v_ > 0), 'turned': sum(1 for v_ in vote if v_ < 0),
                       'filled': len(fit) - len(known), 'frames_turned': sum(turn)}
        roll_flip = 2 * sum(turn) > len(fit)
        print(f'OM_W6D {a.key}: edge from the painted bands, frames kept {band_counts["kept"]} / turned {band_counts["turned"]}'
              f' / filled from the nearest {band_counts["filled"]} (arm: wrist bend {b0:.1f} / turned {b1:.1f} deg)')
if edge_from == 'arm':
    if roll_flip:
        for f_ in fit:
            f_['R'] = f_['R'] @ FLIP
    print(f'OM_W6D {a.key}: edge from the arm, wrist bend median {b0:.1f} / turned {b1:.1f} deg, {"turned" if roll_flip else "kept"}')

rows = []
old = base['rows']
for k in range(N):
    f_ = fit[k]
    d = f_['R'] @ AX
    side = f_['R'] @ SIDE
    side = side - d * float(side @ d)
    side /= np.linalg.norm(side)
    T = torso(J[k])
    row = dict(old[k]) if k < len(old) and old[k] else {}
    for key_ in ('view_torso', 'blur', 'tip_how'):
        row.pop(key_, None)
    row.update({'world': [round(float(c), 4) for c in d], 'torso': [round(float(c), 4) for c in T @ d],
                'face_torso': [round(float(c), 4) for c in T @ side], 'how': '6d', 'face_how': '6d',
                'conf': 1.0 if f_['paint_px'] >= 40 else 0.5,
                'r6d': [round(float(c), 5) for c in f_['R'].reshape(-1)], 't6d': [round(float(c), 5) for c in f_['t']],
                'iou': round(f_['iou'], 3),
                'tip_err_pct': None})
    rows.append(row)
# The tip error as a share of the weapon's length on the picture.
for k in range(N):
    f_ = fit[k]
    if f_['tip_err_px'] is None:
        continue
    a0, a1 = project(np.stack([f_['t'], f_['R'] @ TIP_V + f_['t']]))
    rows[k]['tip_err_pct'] = round(100.0 * f_['tip_err_px'] / max(1.0, float(np.linalg.norm(a1 - a0))), 2)
# The axis's angle on the picture (flowhmr_prop_track.py img_deg: counter-clockwise from picture right, toward the tip),
# and the heading frame (right = the shoulders made level, up = gravity) for the blade (flowhmr_ue_retarget.py weapon_aim).
for k in range(N):
    d = np.array(rows[k]['world'])
    a_, b_ = project(np.stack([fit[k]['t'], fit[k]['t'] + d * 0.3]))
    v = b_ - a_
    if float(np.linalg.norm(v)) > 1e-3:
        rows[k]['img_deg'] = round(math.degrees(math.atan2(-v[1], v[0])), 2)
        rows[k]['img_how'] = '6d'
    rt = J[k, R_SH] - J[k, L_SH]
    rt = np.array([rt[0], 0.0, rt[2]])
    if np.linalg.norm(rt) < 1e-6:
        continue
    rt /= np.linalg.norm(rt)
    upw = np.array([0.0, 1.0, 0.0])
    Hm = np.stack([rt, upw, -np.cross(rt, upw)])
    rows[k]['heading'] = [round(float(c), 4) for c in Hm @ d]
    fw = torso(J[k]).T @ np.array(rows[k]['face_torso'])
    rows[k]['face_heading'] = [round(float(c), 4) for c in Hm @ fw]
ious = [f_['iou'] for f_ in fit]
tips = [r['tip_err_pct'] for r in rows if r.get('tip_err_pct') is not None]
summary = {'iou_median': round(float(np.median(ious)), 3), 'iou_p10': round(float(np.percentile(ious, 10)), 3),
           'tip_err_pct_median': round(float(np.median(tips)), 2) if tips else None,
           'tip_err_pct_p90': round(float(np.percentile(tips, 90)), 2) if tips else None,
           'tip_err_pct_max': round(float(np.max(tips)), 2) if tips else None, 'tip_frames': len(tips),
           'wrist_bend_median_deg': round(min(b0, b1), 1), 'edge_turned': bool(roll_flip), 'edge_from': edge_from,
           **({'edge_bands': band_counts} if band_counts else {})}
out = {k_: v_ for k_, v_ in base.items() if k_ != 'rows'}
if a.camera:
    # The fit's own camera is the track's: flowhmr_weapon_check.py's contour fit projects with it.
    out['camera_line'], out['camera'] = base['camera'], cam_p
out.update({'method': 'weapon6d', 'frames': N, 'found': N, 'side_axis': [float(c) for c in SIDE],
            'weapon6d': {'mesh': os.path.basename(a.mesh), 'scale': [float(c) for c in S3], 'grip': [float(c) for c in GRIP],
                         'attach': a.attach, 'rest_height': a.rest_height, 'unit_m': round(UNIT, 5), 'length_m': round(LEN_M, 4),
                         'glove': a.glove, 'fit_xmin': a.fit_xmin, 'cover_far': a.cover_far, 'grip_w': a.grip_w,
                         'tip_w': a.tip_w, 'turn_w': a.turn_w, 'depth_flip': not a.no_depth_flip, 'base': os.path.basename(a.base), 'sig': a.sig, 'camera': cam_p, 'camera_from': 'styles' if a.camera else 'line',
                         'summary': summary},
            'axis': base.get('axis', '') + '; method weapon6d: rows from the mesh fit (r6d = mesh scaled axes in FlowHMR world, row-major)',
            'rows': rows})
os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
json.dump(out, open(a.out, 'w', encoding='utf-8'))
print(f'OM_W6D {a.key}: {a.kind} {N} frames, iou median {summary["iou_median"]}, tip error % median {summary["tip_err_pct_median"]} '
      f'max {summary["tip_err_pct_max"]} ({len(tips)} frames)')

if a.overlay:
    tiles = []
    for k in np.linspace(2, N - 3, 12).astype(int):
        f = frames[k].copy()
        sil = raster(fit[k]['R'], fit[k]['t'], f.shape[:2])
        cnt, _ = cv2.findContours(sil.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
        cv2.drawContours(f, cnt, -1, (0, 0, 255), 2)
        cv2.putText(f, f'{k} iou {fit[k]["iou"]:.2f}', (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.9, (0, 0, 255), 2)
        tiles.append(cv2.resize(f, (f.shape[1] // 2, f.shape[0] // 2)))
    grid = np.concatenate([np.concatenate(tiles[i:i + 4], 1) for i in range(0, 12, 4)], 0)
    cv2.imwrite(a.overlay, grid)
