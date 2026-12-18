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

ROOT = os.environ.get('OM_PROP_ROOT') or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
parser = argparse.ArgumentParser()
parser.add_argument('--name', required=True)
parser.add_argument('--out', required=True)
parser.add_argument('--spike-deg', type=float, default=50.0,
                    help='a frame this far (degrees) from the median of its neighbours is a wrong line and takes the median (default 50; '
                         'by track in flowhmr_styles.lua SPIKE_DEG, B 2026-12-02, 巡檢: 伊達 AttackKY14#l two 2-frame lines 47 degrees off)')
parser.add_argument('--kind', choices=('blade', 'haft', 'spear', 'gun', 'bow'), default='blade',
                    help='blade: gripped near one end (katana); haft: the thick head is the tip (axe); spear: the pointed head that widens then tapers is the tip (great spear, cross spear); gun: the thick stock is the butt, the muzzle the tip; bow: the chord between the tips')
parser.add_argument('--grip-hand', choices=('r', 'l'), default='r',
                    help="the captured person's hand on the prop (the video's own side: a mirrored clip's bow hand is the other one)")
parser.add_argument('--tip-m', type=float, default=None, help='prop length from the right hand to the tip, meters')
parser.add_argument('--pistol-shown', type=float, default=None,
                    help="a hanging pistol's share of its length that counts as shown, not aimed (default OM_PISTOL_SHOWN or 0.5); "
                         'by clip from flowhmr_styles.lua PISTOL_SHOWN (伊達 Idle10K 2026-11-28: its 0.155-0.173 sat on the 0.160 bar)')
parser.add_argument('--length-frac', type=float, default=None,
                    help="the weapon's set length against the hero's height (moba_tripo_hero_visuals.lua length); below "
                         "SHORT_FRAC the line lengths it must show scale with it")
parser.add_argument('--overlay', default=None)
parser.add_argument('--colors-key', default=None,
                    help="the key in flowhmr_prop_colors.json (default the clip's name; a second weapon's is <name>#<hand>, "
                         "openspec per-hand-weapon-mocap)")
parser.add_argument('--constrained-camera', action='store_true',
                    help="hold the fitted camera 0.45-1.15 of the person's height above the floor (flowhmr_styles.lua CAM_CONSTRAINED)")
parser.add_argument('--auto-constrain-camera', action='store_true',
                    help="fit the camera free first; where that fit is no place a person could hold it (its height outside "
                         "0.45-1.15 of the person's height above the floor, or its pitch beyond 25 degrees either way), fit it "
                         "again as --constrained-camera (flowhmr_styles.lua CAM_AUTO_CONSTRAIN, by clip prefix; B 2026-11-28)")
parser.add_argument('--level-camera', action='store_true',
                    help="hold the fitted camera's pitch within 2 degrees of level (flowhmr_styles.lua CAM_LEVEL: a Grok clip is "
                         "shot level at waist height)")
parser.add_argument('--camera', default=None,
                    help="the camera as given, yaw,pitch,x,y,z (radians, metres), in place of the box fit (flowhmr_styles.lua "
                         "CAM_FIXED, by clip; B 2026-11-30, weapon-in-mocap.md 2.7 第四、九段: fitted offline to the gloves and the "
                         "ankles, the box fit pulls the head joint up to the top of the hair)")
parser.add_argument('--bow-in-plane-all', action='store_true',
                    help="a bow filmed side-on the whole clip, drawn frames too (flowhmr_styles.lua BOW_IN_PLANE_ALL, by clip; 玉子 R29 "
                         "2026-12-16): the drawn limbs' shorter chord read as 20-45 degrees of lean toward the camera; the painted tips "
                         'are also taken at any length, the filmed bow being longer than the game one')
parser.add_argument('--bow-in-plane', action='store_true',
                    help="a bow held undrawn in the picture's plane (flowhmr_styles.lua BOW_IN_PLANE, by clip; 稻姬 CastB 2026-11-24): "
                         "both limbs beyond the bow hand are taken, an undrawn bow leans little toward the camera, and a frame "
                         "that found one limb only is bridged from its neighbours")
parser.add_argument('--emit-view', action='store_true',
                    help="each row also gets view_torso: the view ray through FlowHMR's gripping wrist (away from the camera) "
                         "in the captured torso frame (flowhmr_styles.lua GUN_DEPTH_GAME_ARM, by clip#hand; B 2026-11-29, 巡檢: "
                         "flowhmr_ue_retarget.py weapon_aim leans the gun toward or away from the camera as the game's forearm "
                         "does, its direction across the picture kept). Off by default.")
parser.add_argument('--gun-follow-arm', action='store_true',
                    help="the gun leans toward or away from the camera as the gripping forearm does (flowhmr_styles.lua "
                         "GUN_FOLLOW_ARM, by clip#hand; B 2026-11-29, 巡檢: 伊達's pistols show a quarter of their set length, "
                         "and the lean read from that shortness took either side of the picture: GunIdleG2F, GunCritical2GF and "
                         "GunDashKW leaned 22-25 degrees away from the camera on a forearm reaching 25-40 toward it, the barrel "
                         "square to the arm seen from above in the game)")
parser.add_argument('--bow-tip-paint', action='store_true',
                    help='bow: frames whose two painted tips both show take the chord from them (styles.BOW_TIP_PAINT)')
parser.add_argument('--bow-face-bend', action='store_true',
                    help="bow: the string side from the bow's bend on the picture wherever it shows, not from the string hand "
                         "(styles.BOW_FACE_BEND, by clip; B 2026-11-27, 玉子 idle: the right hand hanging or raised at the waist "
                         "is no drawing hand)")
parser.add_argument('--bow-paint-chord', action='store_true',
                    help="a painted bow undrawn: its whole paint (and painted tips) grown onto the limbs found, a hand's width "
                         "apart, so a wide limb the thin pieces dropped counts too (flowhmr_styles.lua BOW_PAINT_CHORD, by clip; "
                         "稻姬 IdleB2 2026-11-24, as flowhmr_weapon_check.py da9981cb)")
args = parser.parse_args()
COLORS_KEY = args.colors_key or args.name

OUT = os.path.join(ROOT, 'third_party', 'flowhmr', 'output', args.name)
cam = np.load(os.path.join(OUT, args.name + '_static_camera.npz'))
motion = np.load(os.path.join(OUT, 'flowhmr_latest.npz'))
boxes = np.load(os.path.join(OUT, args.name + '_bbox.npz'))['bbox']
J = np.asarray(motion['local_joints_positions'], np.float64)
K = np.asarray(cam['K'][0], np.float64)
N = len(J)
L_WRIST, R_WRIST, L_ELBOW, R_ELBOW, L_SH, R_SH, NECK, PELVIS = 20, 21, 18, 19, 16, 17, 12, 0
GRIP_J, FREE_J = (R_WRIST, L_WRIST) if args.grip_hand == 'r' else (L_WRIST, R_WRIST)
FREE_ELBOW = L_ELBOW if args.grip_hand == 'r' else R_ELBOW
GRIP_ELBOW = R_ELBOW if args.grip_hand == 'r' else L_ELBOW
# Hand to tip along the prop (meters): a practice katana gripped at the guard, an axe or spear haft beyond the hand.
TIP_PRIOR = {'blade': 0.72, 'haft': 0.6, 'spear': 1.2, 'gun': 0.7, 'bow': 0.45}[args.kind]
BUTT_PRIOR = {'blade': 0.22, 'haft': 0.35, 'spear': 0.8, 'gun': 0.3, 'bow': 0.45}[args.kind]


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
    # --constrained-camera (flowhmr_styles.lua CAM_CONSTRAINED, by clip; 巡檢 2026-11-18): the camera where a person could
    # hold it, 0.45-1.15 of the person's height above the floor (the ankles' lowest; FlowHMR's world is y up; the head joint
    # at 0.92 of the height), as scripts/flowhmr_cam_constrained.py. The boxes alone trade the camera's height for its pitch:
    # 32 of 107 fits stood under the floor looking up (本多 Attack3 21 degrees up where the video looks down on the floor).
    # Off by default: refitted that way, 11 of 23 accepted clips' weapons moved past 3 degrees and 3 turned end over end.
    lo = [-np.inf] * 5
    hi = [np.inf] * 5
    starts = (1.0,)
    if args.constrained_camera:
        floor = float(np.percentile(np.minimum(J[:, 7, 1], J[:, 8, 1]), 5))
        stature = (float(np.percentile(J[:, 15, 1], 95)) - floor) / 0.92
        lo[3], hi[3] = floor + 0.45 * stature, floor + 1.15 * stature
        starts = (floor + 0.6 * stature, floor + 0.9 * stature)
    # --level-camera (flowhmr_styles.lua CAM_LEVEL, by clip; B 2026-11-23): the pitch held within 2 degrees of level. The
    # boxes fitted 兒島 IdleK 17 degrees and 村上 Idle10K 29 degrees off a level video, and the weapon, pushed into 3D through
    # that camera, leaned as far toward the camera in the game (17-28 degrees off the picture's plane).
    if args.level_camera:
        lo[1], hi[1] = -math.radians(2.0), math.radians(2.0)

    def res(p):
        uv = project(p, J[idx, :22])
        r = []
        for k, i in enumerate(idx):
            u, v = uv[k, :, 0], uv[k, :, 1]
            r += [(u.min() - boxes[i, 0]) * 0.5, (u.max() - boxes[i, 2]) * 0.5, v.min() - boxes[i, 1], v.max() - boxes[i, 3]]
        # The person stands in front of the camera: the boxes alone also fit a mirrored camera behind them (淺井 Attack2
        # 2026-11-17: depth -2.3 m, the foreshortening went negative and every frame read 80 degrees toward the camera).
        depth = to_cam(p, J[idx, PELVIS])[:, 2]
        r += list(200.0 * np.clip(0.5 - depth, 0.0, None))
        # FlowHMR's world faces its own static camera (camera_RT is the identity; the body's heading Rh carries the turn:
        # 伊達 Move's profile fits yaw 0 with Rh 90 degrees). The boxes alone barely hold the yaw: 淺井 Attack3 drifted to
        # -42 degrees while the video and Rh show him square on, so every blade's lean came out of a camera 42 degrees off
        # the one the weapon check renders (2026-11-17, 27-33 degrees off on the picture). Held near 0, 3 px per degree.
        r += [3.0 * math.degrees(p[0])] * len(idx)
        return np.array(r)
    best = None
    for z in (-3.0, -5.0, -8.0):
        for yaw0 in (0.0, 0.6, -0.6):
            for y0 in starts:
                s = least_squares(res, [yaw0, 0.0 if args.level_camera else 0.05, 0, y0, z], loss='soft_l1', f_scale=20, bounds=(lo, hi))
                if best is None or s.cost < best.cost:
                    best = s
    return best.x, float(np.sqrt((best.fun[:-2 * len(idx)] ** 2).mean()))


CAM, CAM_RMS = fit_camera()
# --auto-constrain-camera (flowhmr_styles.lua CAM_AUTO_CONSTRAIN, B 2026-11-28, 巡檢: 伊達 Attack2KW5 fitted 39.7 degrees up
# from 1.18 m under the floor; the blade raised toward the lens took its depth from that camera and the game's sat 16-70
# degrees off for 10 frames, every frame within 4.1 once constrained): the free fit stands where a person could hold the
# camera (CAM_CONSTRAINED's 0.45-1.15 of the height above the floor) and pitches it no more than 25 degrees; otherwise the
# constrained fit. A fit within both is kept as it was.
CAM_AUTO = None
if args.auto_constrain_camera and not args.constrained_camera:
    _floor = float(np.percentile(np.minimum(J[:, 7, 1], J[:, 8, 1]), 5))
    _stature = (float(np.percentile(J[:, 15, 1], 95)) - _floor) / 0.92
    _h = (float(CAM[3]) - _floor) / _stature
    _p = math.degrees(float(CAM[1]))
    _bad = [w for w, b in (('height', not 0.45 <= _h <= 1.15), ('pitch', abs(_p) > 25.0)) if b]
    CAM_AUTO = {'free_camera': [round(float(c), 4) for c in CAM], 'free_height_of_stature': round(_h, 3),
                'free_pitch_deg': round(_p, 2), 'refit': bool(_bad), **({'why': _bad} if _bad else {})}
    if _bad:
        args.constrained_camera = True
        CAM, CAM_RMS = fit_camera()
    print(f'OM_PROP {args.name}: camera free fit {_h:.2f} of the height up, pitch {_p:+.1f} deg'
          + (f' ({", ".join(_bad)} out of bounds): refitted constrained, pitch {math.degrees(float(CAM[1])):+.1f} deg' if _bad else ': kept'))
if args.camera:
    _cf = [float(v) for v in args.camera.split(',')]
    assert len(_cf) == 5, '--camera takes yaw,pitch,x,y,z'
    print(f'OM_PROP {args.name}: camera as given {_cf} in place of the box fit {[round(float(c), 4) for c in CAM]}')
    CAM = np.array(_cf, float)


# --- the prop's image line
# A prop painted for tracking (使用者 2026-11-17：武器可以改顏色，影片是 AI 生成的): scripts/flowhmr_prop_colors.json
# {clip: {"shaft": <colour>, "tip": <colour, optional>}}, read the same way as flowhmr_weapon_check.py (_ranges, B 36aa1ab0):
# a name ("green" = [30,60,80,255,40,255]), [H_LO,H_HI,S_LO,S_HI,V_LO,V_HI], [H_LO,H_HI,S_MIN] (S to 255, V 40-255), the
# same as an "a,b,c" string, or a list of these; OpenCV H 0-179, H_LO > H_HI wraps through 0; 4 or 5 numbers are refused.
# The prop is then its colours instead of wood, and the tip's end is the one nearer the tip colour's blob. A clip not
# listed is tracked as before.
NAMED_COLORS = {'green': (30, 60, 80, 255, 40, 255)}


def color_ranges(spec):
    if spec is None or spec == 'wood':
        return None
    if isinstance(spec, str):
        if spec in NAMED_COLORS:
            return [NAMED_COLORS[spec]]
        spec = [int(v) for v in spec.split(',')]
    if isinstance(spec, list) and spec and all(isinstance(v, (int, float)) for v in spec):
        spec = [spec]
    out = []
    for r_ in spec:
        if isinstance(r_, str):
            out += color_ranges(r_) or []
        elif isinstance(r_, list) and len(r_) == 6:
            out.append(tuple(int(v) for v in r_))
        elif isinstance(r_, list) and len(r_) == 3:
            out.append((int(r_[0]), int(r_[1]), int(r_[2]), 255, 40, 255))
        elif isinstance(r_, list):
            raise SystemExit(f'colour range {r_}: write [H_LO,H_HI,S_LO,S_HI,V_LO,V_HI] or [H_LO,H_HI,S_MIN]')
    return out or None


# A short blade (B 2026-11-21, 服部's tanto at 0.21 of the height; 玉子 IdleJ5 0/121): the line lengths a blade must show
# were set for katana and longer (0.3 of the person's height, Hough's 50 px), more than the whole tanto on the picture
# (about 42 px of paint on a 365 px person). Under SHORT_FRAC they take SHORT_SHOW of the weapon's own length instead;
# longer weapons keep theirs.
SHORT_FRAC = 0.3
SHORT_SHOW = 0.5
SHORT = args.length_frac is not None and args.length_frac < SHORT_FRAC


def long_share(default):
    # A share of the person's height a held prop's line must span: the default, or SHORT_SHOW of a short blade's length.
    return min(default, SHORT_SHOW * args.length_frac) if SHORT else default


def hough_min(height):
    return min(50, max(12, int(0.4 * args.length_frac * height))) if SHORT else 50


_colors_file = os.path.join(ROOT, 'scripts', 'flowhmr_prop_colors.json')
_colors = ((json.load(open(_colors_file, encoding='utf-8')) or {}).get(COLORS_KEY) or {}) if os.path.isfile(_colors_file) else {}
SHAFT_COLOR = color_ranges(_colors.get('shaft'))
TIP_COLOR_RANGES = color_ranges(_colors.get('tip')) if SHAFT_COLOR else None
PROP_COLORS = bool(SHAFT_COLOR)
# The tip's colour only tells which end is the tip, the axis fitted on the shaft alone ({"tip_axis": false}; B 2026-12-19, 巡檢:
# the axes' magenta head, wider than the haft, pulled the fitted line off it; the haft alone left the head's end unknown).
TIP_IN_AXIS = _colors.get('tip_axis', True) is not False
# The axis from the haft's paint to the head's ({"axis": "centroids"}; B 2026-12-19, 巡檢 戰斧): a short haft is mostly in the
# fist, and a line fitted on what shows ran along the head's long side or the forearm (小島 AtkA2 / Crit22 2-14); the
# two painted blobs' centres hold the haft's direction within a few degrees.
AXIS_CENTROIDS = _colors.get('axis') == 'centroids'
# A blade painted in two bands along its width (B 2026-11-21, 使用者「一定可以畫標記」): {"edge_bands": [band A, band B]} in
# flowhmr_prop_colors.json. Which band is the edge's comes from the clip's own cut (the edge leads: Jimeng painted 1 of 2
# test clips the other way round from its prompt); the bands give the edge's side on the picture and, by their width, how far
# it turns off the picture. Clips without the entry keep the edge read off the motion alone.
EDGE_BANDS = [color_ranges(b_) for b_ in _colors.get('edge_bands')] if isinstance(_colors.get('edge_bands'), list) and len(_colors.get('edge_bands')) == 2 else None
# A haft painted only at its head (協調者 2026-11-21, 小島／村上 HitJ5 from B's v3 reference: the head yellow and purple, the
# haft still dark red and black, so no coloured line runs along it): the haft's line is the red glove's centre to the head's
# yellow-purple seam (the seam runs along the haft's own axis through the head, the bands splitting the head's width at it).
# Only a haft with edge bands (war_axe); every other clip tracks as before.
AXE_HEAD = args.kind == 'haft' and EDGE_BANDS is not None


def axe_head_line(f, grip_px, height):
    # (centre, u, run points, grip point) from the red glove's centre toward the head's seam, or None. The head first (the
    # painted blobs near FlowHMR's grip wrist), then the red piece nearest its seam: 村上's armour is red too (HitJ5 24: the
    # largest red piece by the wrist was the breastplate).
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    ya, pu = range_mask(f, EDGE_BANDS[0]), range_mask(f, EDGE_BANDS[1])
    head = cv2.bitwise_or(ya, pu)
    if TIP_COLOR_RANGES:
        head = cv2.bitwise_or(head, range_mask(f, TIP_COLOR_RANGES))
    head = cv2.morphologyEx(head, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
    n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(head, 8)
    hk = [k for k in range(1, n_) if st_[k, cv2.CC_STAT_AREA] >= 0.001 * height * height
          and np.linalg.norm(np.asarray(cen_[k]) - np.asarray(grip_px)) <= 0.6 * height]
    if not hk:
        return None
    hm = np.isin(lab_, hk).astype(np.uint8) * 255
    k5 = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    seam = cv2.bitwise_and(cv2.dilate(cv2.bitwise_and(ya, hm), k5), cv2.dilate(cv2.bitwise_and(pu, hm), k5))
    ys, xs = np.nonzero(seam)
    if len(xs) < 15:
        return None
    B = np.array([xs.mean(), ys.mean()])
    red = ((((hsv[..., 0] <= 8) | (hsv[..., 0] >= 172)) & (hsv[..., 1] >= 140) & (hsv[..., 2] >= 70)).astype(np.uint8) * 255)
    red = cv2.morphologyEx(red, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
    n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(red, 8)
    ok_ = [k for k in range(1, n_) if st_[k, cv2.CC_STAT_AREA] >= 0.0005 * height * height
           and np.linalg.norm(np.asarray(cen_[k]) - B) <= 0.45 * height]
    if not ok_:
        return None
    # Nearest the seam and FlowHMR's grip wrist together: the glove's fist is at both, an armour plate at one at most
    # (村上 CastJ5 90-102: a red thigh plate 3 px nearer the seam than the glove, the haft read leaning 64 degrees).
    R = np.asarray(cen_[min(ok_, key=lambda k: np.linalg.norm(np.asarray(cen_[k]) - B) + np.linalg.norm(np.asarray(cen_[k]) - np.asarray(grip_px)))], float)
    d = B - R
    n = float(np.linalg.norm(d))
    if n < 0.08 * height:
        return None
    u = d / n
    sel = R + np.outer(np.arange(0.0, n + 1.0), u)
    return sel.mean(0), u, sel, R


def range_mask(f, ranges):
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    m = np.zeros(hsv.shape[:2], bool)
    for h0, h1, s0, s1, v0, v1 in ranges:
        hh = (hsv[..., 0] >= h0) & (hsv[..., 0] <= h1) if h0 <= h1 else (hsv[..., 0] >= h0) | (hsv[..., 0] <= h1)
        m |= hh & (hsv[..., 1] >= s0) & (hsv[..., 1] <= s1) & (hsv[..., 2] >= v0) & (hsv[..., 2] <= v1)
    return m.astype(np.uint8) * 255


def band_obs(f, h, u, plus, height):
    # The two painted bands along the blade from the grip toward +u: the unit picture vector from band B's half to band A's
    # (square to the blade), the bands' width across the blade and their centre; None where either band is not seen apart.
    if not EDGE_BANDS or plus is None or plus < 10:
        return None
    a_ = range_mask(f, EDGE_BANDS[0]) > 0
    b_ = range_mask(f, EDGE_BANDS[1]) > 0
    nrm = np.array([-u[1], u[0]], float)
    reach = max(6.0, 0.06 * float(height))
    def pts(m_):
        ys_, xs_ = np.nonzero(m_)
        if len(xs_) == 0:
            return np.zeros((0, 2))
        P_ = np.stack([xs_, ys_], 1).astype(float) - h
        al_, of_ = P_ @ u, P_ @ nrm
        keep = (al_ >= 0.1 * plus) & (al_ <= 1.05 * plus) & (np.abs(of_) <= reach)
        return P_[keep]
    pa, pb = pts(a_), pts(b_)
    if len(pa) < 30 or len(pb) < 30:
        return None
    oa, ob = float(np.median(pa @ nrm)), float(np.median(pb @ nrm))
    allp = np.concatenate([pa, pb]) @ nrm
    width = float(np.percentile(allp, 97) - np.percentile(allp, 3))
    if abs(oa - ob) < max(1.0, 0.15 * width):
        return None
    side = nrm * (1.0 if oa > ob else -1.0)
    c_ = h + np.concatenate([pa, pb]).mean(0)
    return {'a_side': [float(side[0]), float(side[1])], 'width': width, 'c': [float(c_[0]), float(c_[1])], 'height': float(height),
            'run': float(plus)}


def color_mask(f):
    m = range_mask(f, SHAFT_COLOR)
    return cv2.bitwise_or(m, range_mask(f, TIP_COLOR_RANGES)) if (TIP_COLOR_RANGES and TIP_IN_AXIS) else m


def wood_mask(f):
    if PROP_COLORS:
        return color_mask(f)
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    h, s, v = (hsv[..., i].astype(int) for i in range(3))
    return ((h >= 4) & (h <= 24) & (s >= 55) & (v >= 40) & (v <= 235)).astype(np.uint8) * 255


def tip_counts(f, o, height):
    # The tip colour's blob (below; flowhmr_weapon_check.py tip_centroid takes the largest): its distance from each end of the prop's
    # run on the picture, (the +u end, the -u end); the nearer end is the tip.
    if not TIP_COLOR_RANGES or o is None:
        return None
    m = range_mask(f, TIP_COLOR_RANGES)
    n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(m, 8)
    if n_ < 2:
        return None
    # Skin is not the tip: a blob whose median hue is at the red end (OpenCV H 170 and over, or 10 and under) is a fist
    # or a face whatever the clip's range lets in (佐佐木 Critical2 at 140-175: the magenta tip H 156-162, the pink fist
    # 172-175 even where FlowHMR's wrist sits too far up the blade to tell them apart by place; 2026-11-18).
    hue_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)[..., 0]
    skin_ = set()
    for k in range(1, n_):
        if st_[k, cv2.CC_STAT_AREA] >= 20:
            hk = float(np.median(hue_[lab_ == k]))
            if hk >= 170 or hk <= 10:
                skin_.add(k)
    g, u = np.asarray(o['grip_px'], float), np.asarray(o['u'], float)
    plus, minus = o.get('ext_full', o['ext'])
    # Not simply the largest blob: a fist's skin can fall in the tip's range (佐佐木 Critical2 重拍, the magenta range
    # 140-175 takes the pink fist), and stray blobs lie off the prop (the dummy, the background). Of the blobs on the
    # prop's line (within 12% of the run's length, at least 25 px, of it, and along it no further out than 30% past
    # either end), away from the grip wrist (below) and large enough (below), the one furthest along the line from the grip wrist (FlowHMR's, not the run's grip point: a spear's
    # run grip can sit at its head) is the tip's; a fist sits at that wrist (2026-11-18).
    run = max(1.0, float(plus + minus))
    w_ = np.asarray(o['hands'][0], float) if o.get('hands') is not None else g
    # A blob at the grip wrist is the fist, never the tip, even when it is the only one on the line (the tip out of the
    # picture, 佐佐木 Critical2 39-43 at 140-175): within max(18% of the run, 12% of the person's height) of it. The free
    # hand is not left out: a spear's front hand holds by its head (本多 Attack3, 98 px off it on a 775 px run).
    near = max(0.18 * run, 0.12 * float(height))
    cand = []
    for k in range(1, n_):
        if st_[k, cv2.CC_STAT_AREA] < 20 or k in skin_:
            continue
        d_ = np.asarray(cen_[k], float) - g
        al = float(d_ @ u)
        if np.linalg.norm(np.asarray(cen_[k], float) - w_) < near:
            continue
        if abs(d_[0] * u[1] - d_[1] * u[0]) <= max(25.0, 0.12 * run) and -minus - 0.3 * run <= al <= plus + 0.3 * run:
            cand.append((abs(al - float((w_ - g) @ u)), k))
    if not cand:
        return None
    # Large enough: a quarter of the largest on the line at least (真田 FirstWarrior 145: a 70 px speck by the butt
    # against the 2032 px head).
    big = max(st_[k, cv2.CC_STAT_AREA] for _, k in cand)
    c_ = np.asarray(cen_[max(c for c in cand if st_[c[1], cv2.CC_STAT_AREA] >= 0.25 * big)[1]], float)
    return float(np.linalg.norm(c_ - (g + u * plus))), float(np.linalg.norm(c_ - (g - u * minus)))


def fat_wood(f):
    return cv2.morphologyEx(wood_mask(f), cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (21, 21)))


def thin_wood(f):
    m = wood_mask(f)
    fat = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (21, 21)))
    fat = cv2.dilate(fat, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (11, 11)))
    t = cv2.bitwise_and(m, cv2.bitwise_not(fat))
    return cv2.morphologyEx(t, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))


def blur_blade(f, hand_px, height):
    # A painted blade in a fast swing smears wider than thin_wood keeps (佐佐木 Critical3J3 2026-11-20, source 37-38: 146
    # and 27 px left of the blade, no line, the frames bridged 127 -> 172 degrees while the blade dipped to 111 first).
    # Only where no line was found at all: the blade's whole colour mask (blade and tip) as one long piece by the grip
    # hand, its main axis the blade's line. The caller reads it loosely (a lower confidence); the tip colour still picks
    # the tip end.
    m = cv2.morphologyEx(color_mask(f), cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
    if SHORT:
        # A short blade's two painted bands show as two parallel 20 px strips (服部 HitJ5 52-72): one piece closed up, its
        # length over its width 1.7-2.5 (against a katana smear's 2.5 and more).
        m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7)))
    n_, lab_, st_, _ = cv2.connectedComponentsWithStats(m, 8)
    best, best_area = None, 0
    for k in range(1, n_):
        area = int(st_[k, cv2.CC_STAT_AREA])
        # A short painted blade (服部 HitJ5 45-72, the tanto hanging down by the thigh): its paint shows 25-35 px on a
        # 330 px person, under the katana's 0.15 of the height; its own length sets the bars instead.
        if area < (0.0008 if SHORT else 0.002) * height * height or area <= best_area:
            continue
        ys, xs = np.nonzero(lab_ == k)
        pts = np.stack([xs, ys], 1).astype(float)
        c = pts.mean(0)
        _, sv, vt = np.linalg.svd(pts - c, full_matrices=False)
        if sv[1] <= 0 or sv[0] / sv[1] < (1.6 if SHORT else 2.5):
            continue
        u = vt[0]
        if float(np.ptp((pts - c) @ u)) < (0.3 * args.length_frac if SHORT else 0.15) * height:
            continue
        if float(np.min(np.linalg.norm(pts - np.asarray(hand_px, float), axis=1))) > 0.25 * height:
            continue
        best, best_area = (c, u, pts), area
    return best


def line_near_hands(t, hands_px, reach, sat_img, sat_min=100.0, long_px=None, min_len=50):
    # The longest qualifying line that is wood all along (the rim of an arm is skin: less saturated).
    segs = cv2.HoughLinesP(t, 1, np.pi / 360, (40 if min_len >= 50 else int(0.75 * min_len)), minLineLength=min_len, maxLineGap=25)
    if segs is None:
        return None
    tried = []
    while True:
        hit = one_line(t, segs, hands_px, reach, tried)
        if hit is None:
            return None
        centre, u, sel = hit
        # A blade is wood all along its run; scattered skin and rim pixels that happen to line up are not (佐佐木 Critical
        # 2026-11-17: an 806 px "line" across arm and shirt covered 18% of its length, the blades 66-94%).
        if args.kind == 'blade':
            span_ = float(np.ptp(sel @ u))
            if span_ > 0 and len(np.unique(np.round(sel @ u).astype(int))) / span_ < 0.25:
                tried.append(u)
                if len(tried) > 6:
                    return None
                continue
        if float(np.median(sat_img[sel[:, 1].astype(int), sel[:, 0].astype(int)])) >= sat_min:
            return hit
        # A pale practice sword can be less saturated than a tanned actor's skin (伊達 Move 2026-11-17): a straight run as
        # long as a third of the person is no arm's rim.
        # Still some colour: a grey sleeve's or trouser's rim runs as long (佐佐木 Critical 2026-11-17, saturation 13 against
        # the pale sword's 50 and more).
        if long_px and float(np.ptp(sel @ u)) >= long_px and (args.kind != 'blade' or float(np.median(sat_img[sel[:, 1].astype(int), sel[:, 0].astype(int)])) >= 35.0):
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
        # A blade the frame cuts off is longer than the run it shows (佐佐木 Ganryu 67-81 2026-11-18: the sword held upright
        # out of the top of the picture, 123 px seen, lost to the 140 px line down the fists and forearm below it).
        eff = n
        if args.kind == 'blade':
            hh_, ww_ = t.shape[:2]
            if min(y1, y2) < 4 or min(x1, x2) < 4 or max(y1, y2) >= hh_ - 4 or max(x1, x2) >= ww_ - 4:
                eff = 1.5 * n
        if near < reach and eff > best_len:
            best, best_len = (a, u), eff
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


def fat_shaft(f, hand, height, sat_min, dummy):
    # A spear thrust at the camera is thick on the picture (foreshortened, near the lens): thin_wood takes it out and the
    # free forearm's rim is what is left (真田 FlameFangs 2026-11-17, frames 82-146). The long, narrow piece of thick
    # saturated wood at the grip hand is the shaft then.
    hsv_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    m = cv2.bitwise_and(fat_wood(f), ((hsv_[..., 1] >= max(70.0, sat_min)).astype(np.uint8) * 255))
    if dummy is not None:
        m = cv2.bitwise_and(m, cv2.bitwise_not(dummy))
    n, lab, st, _ = cv2.connectedComponentsWithStats(m, 8)
    best = None
    for k in range(1, n):
        if st[k, cv2.CC_STAT_AREA] < 1500:
            continue
        ys, xs = np.nonzero(lab == k)
        # Skin is redder than the wood (hue about 6-8 against 9-11; 真田 Death took a bare arm reaching down).
        if float(np.median(hsv_[ys, xs, 0])) < 8.5:
            continue
        pts = np.stack([xs, ys], 1).astype(float)
        # FlowHMR's hand lands 150+ px off the fist here (真田 FlameFangs: on the shoulder).
        if float(np.min(np.linalg.norm(pts - hand, axis=1))) > 0.4 * height:
            continue
        # From the end at the hand to the farthest point (a cross bar across the shaft turns the piece's main axis).
        a_ = pts[int(np.argmin(np.linalg.norm(pts - hand, axis=1)))]
        b_ = pts[int(np.argmax(np.linalg.norm(pts - a_, axis=1)))]
        span_ = float(np.linalg.norm(b_ - a_))
        if span_ < 1.0:
            continue
        u = (b_ - a_) / span_
        perp = np.abs((pts - a_) @ np.array([-u[1], u[0]]))
        # The cross bar and the head are wide: the shaft's run next to the hand sets the width.
        near_ = ((pts - a_) @ u) < 0.25 * span_
        width = 2.0 * float(np.percentile(perp[near_], 90)) if np.count_nonzero(near_) >= 20 else span_
        if span_ < long_share(0.3) * height or span_ < 4.0 * max(width, 1.0):
            continue
        sel = pts[perp < 12]
        if best is None or span_ > best[0]:
            best = (span_, (sel.mean(0), u, sel))
    return None if best is None else best[1]


def grip_on_line(sel, centre, u, fat_any, near_px, static=None):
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
        # A break at the training dummy is the blade's tip at a peg, not the fist (佐佐木 Attack 2026-11-17: the tip resting
        # by a peg was taken for the grip and the blade pointed back at the person).
        if static is not None and static[y, x]:
            continue
        # Nor where the picture cuts the run off: the blade runs on past the frame's edge (佐佐木 Critical2 95-96
        # 2026-11-18: the blade held up out of the top of the frame, its cut-off end read as the fist and the tip as down).
        if args.kind == 'blade' and (y < 4 or x < 4 or y >= fat_any.shape[0] - 4 or x >= fat_any.shape[1] - 4):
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


def edge_line(f, bg_edges, region, hands_px, reach, height):
    # A dark blade across the dark training dummy (佐佐木 Attack 2026-11-17): no colour tells them apart, but the blade's
    # two long edges are new edges, not the dummy's own (the clip's median picture). Pairs of parallel new edges a blade's
    # width apart, on the dummy, whose line passes by a hand.
    e = cv2.Canny(cv2.GaussianBlur(f, (5, 5), 0), 40, 100)
    e = cv2.bitwise_and(cv2.bitwise_and(e, cv2.bitwise_not(bg_edges)), region)
    segs = cv2.HoughLinesP(e, 1, np.pi / 360, 25, minLineLength=max(30, int(0.05 * height)), maxLineGap=8)
    if segs is None:
        return None
    ls = []
    for x1, y1, x2, y2 in (s_[0] for s_ in segs[:200]):
        a_, b_ = np.array([x1, y1], float), np.array([x2, y2], float)
        n_ = np.linalg.norm(b_ - a_)
        u_ = (b_ - a_) / n_
        if abs(u_[0]) < math.sin(math.radians(8)):
            continue  # the post's own grain and rims run straight up
        ls.append((a_, b_, u_, n_))
    best, best_len = None, 0.0
    for i in range(len(ls)):
        a1, b1, u1, n1 = ls[i]
        nrm = np.array([-u1[1], u1[0]])
        for j in range(i + 1, len(ls)):
            a2, b2, u2, n2 = ls[j]
            if abs(float(np.dot(u1, u2))) < math.cos(math.radians(6)):
                continue
            off = abs(float(np.dot((a2 + b2) / 2 - a1, nrm)))
            if not 3 <= off <= 22:
                continue
            t1 = sorted([0.0, n1])
            t2 = sorted([float(np.dot(a2 - a1, u1)), float(np.dot(b2 - a1, u1))])
            ov = min(t1[1], t2[1]) - max(t1[0], t2[0])
            if ov < 0.4 * min(n1, n2):
                continue
            lo, hi = min(t1[0], t2[0]), max(t1[1], t2[1])
            c0 = a1 + nrm * float(np.dot((a2 + b2) / 2 - a1, nrm)) / 2
            near = min(np.linalg.norm((h - c0) - u1 * np.clip(np.dot(h - c0, u1), lo - 2 * reach, hi + 2 * reach)) for h in hands_px)
            if near < reach and hi - lo > best_len:
                best, best_len = (c0, u1, lo, hi), hi - lo
    if best is None:
        return None
    c0, u1, lo, hi = best
    sel = np.stack([c0 + u1 * t for t in np.arange(lo, hi, 1.0)])
    return sel.mean(0), u1, sel


def along_forearm(hit, elbow_px, wrist_px, height):
    # The free arm held out straight reads as a long straight warm line (佐佐木 Attack's lunge 2026-11-17): a line about
    # parallel to that forearm and lying on it is the arm, not the blade.
    if hit is None:
        return False
    centre, u, sel = hit
    fa = wrist_px - elbow_px
    n_ = float(np.linalg.norm(fa))
    if n_ < 1e-6:
        return False
    if abs(float(np.dot(u, fa / n_))) < math.cos(math.radians(15)):
        return False
    nrm = np.array([-u[1], u[0]])
    if max(abs(float(np.dot(elbow_px - centre, nrm))), abs(float(np.dot(wrist_px - centre, nrm)))) >= 0.08 * height:
        return False
    # A blade held in both hands lies along that forearm too (佐佐木 Attack's guard), but runs on well past the fist or back
    # past the elbow; an arm stops at the fingers and bends at the elbow.
    past = float(np.max((sel - wrist_px) @ (fa / n_)))
    behind = float(np.max((sel - elbow_px) @ (-fa / n_)))
    return past < 0.12 * height and behind < 0.15 * height


def torso(j):
    right = j[R_SH] - j[L_SH]
    right /= np.linalg.norm(right)
    up = j[NECK] - j[PELVIS]
    up -= right * np.dot(up, right)
    up /= np.linalg.norm(up)
    # SMPL is right-handed: right x up points behind the body.
    fwd = -np.cross(right, up)
    return np.stack([right, up, fwd])


# --- a matchlock (火槍 session 2026-11-17, 雜賀孫市): the whole gun is one long straight run of dark wood. The thin-line
# finder above only keeps the barrel (the stock is as thick as a forearm and opens away with the arms) and then takes an
# arm's rim or a peg where the barrel is short on the picture (雜賀 Idle read no line in 104 of 301 frames, Critical2 a
# vertical line up the chest). Here the gun is the longest straight run through every wood pixel, the training dummy and
# the face taken out; the arms are as wood-coloured but bent and short. The stock is about twice the barrel's width, so
# the thicker end is the butt and the other the muzzle; skin is far lighter than the gun's wood (V ~200 against ~100),
# which tells an arm's run from the gun's where the gun points at the camera.
def gun_mask(f):
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    if PROP_COLORS:
        return color_mask(f), hsv[..., 2]
    h, s, v = (hsv[..., i].astype(int) for i in range(3))
    return ((h >= 2) & (h <= 24) & (s >= 50) & (v >= 25) & (v <= 235)).astype(np.uint8) * 255, hsv[..., 2]


def gun_dummy():
    # Wood standing still all clip long and tall (the dummy and its pegs). A gun held still (an idle) is not tall.
    cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
    acc, n_ = None, 0
    for k in range(N):
        ok, f = cap.read()
        if not ok:
            break
        if k % 4:
            continue
        m = (gun_mask(f)[0] > 0).astype(np.float32)
        acc = m if acc is None else acc + m
        n_ += 1
    if acc is None or n_ < 10:
        return None
    st = ((acc / n_) >= 0.85).astype(np.uint8) * 255
    n, lab, stats, _ = cv2.connectedComponentsWithStats(st, 8)
    tall = [k for k in range(1, n) if stats[k, cv2.CC_STAT_HEIGHT] > 0.3 * st.shape[0]]
    if not tall:
        return None
    return cv2.dilate(np.isin(lab, tall).astype(np.uint8) * 255, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (11, 11)))


def _longest_run(r):
    z = np.zeros((r.shape[0], 1), np.int8)
    d = np.diff(np.hstack([z, (r > 0).astype(np.int8), z]), axis=1)
    sr, sc = np.nonzero(d == 1)
    er, ec = np.nonzero(d == -1)
    if not len(sr):
        return None
    ln = ec - sc
    k = int(np.argmax(ln))
    return int(ln[k]), int(sr[k]), int(sc[k]), int(ec[k])


def _thickness(m, p, u, reach):
    # Wood pixels across the run at p, contiguous out from the line (both sides).
    n = np.array([-u[1], u[0]])
    tot = 0
    for side in (1, -1):
        for k in range(0, int(reach)):
            q = p + n * side * k
            x, y = int(round(q[0])), int(round(q[1]))
            if not (0 <= y < m.shape[0] and 0 <= x < m.shape[1]) or not m[y, x]:
                break
            tot += 1
    return tot


# A pistol (濃姬's flintlock, 0.32 of the person; 巡檢 2026-11-24): a gun shorter than 雜賀's matchlock (0.44 and over).
PISTOL = args.kind == 'gun' and bool(args.length_frac) and args.length_frac < 0.44
PISTOL_POINTED = float(os.environ.get('OM_PISTOL_POINTED', '0.6')) * args.length_frac if PISTOL else None
GLOVE_USED = []
# Set below: the pistol shows near its whole length across the clip (the median run 0.7 of its length or more).
PISTOL_FULL = [False]
# A pistol hanging down at the side (伊達 IdleK / IdleK2's off-hand flintlock; 巡檢 2026-11-24, katana2h): about 0.6 of its
# length shows, under the matchlock's "aimed at the camera" bound (0.32 of the person, more than a pistol's whole
# length), so every frame read aimed: the run cut to 0.017 m, the depth guessed toward the camera (in the game 8-12
# degrees back, 16 toward the camera). Where most of the clip shows it like that (PISTOL_HANG_SHARE of the frames looked
# at before the track), a frame showing PISTOL_SHOWN of its length or more is not aimed. Clips mostly seen otherwise
# (伊達's gun set: at most 15 % of frames, maybe aimed for real) track exactly as before.
PISTOL_SHOWN = (args.pistol_shown if args.pistol_shown is not None else float(os.environ.get('OM_PISTOL_SHOWN', '0.5'))) * args.length_frac if PISTOL else None
PISTOL_HANG_SHARE = 0.5
PISTOL_HANG = [False]
PISTOL_SEEN = [None]
PISTOL_LEN_MIN = 0.35
PISTOL_LEN = [None]
PISTOL_UNAIMED = [0]
PISTOL_GLOVE = PISTOL and os.environ.get('OM_PISTOL_GLOVE', '1') == '1'


def glove_centre(f, i, hand, height, side):
    # The glove re-shoots' fist (red right, blue left; flowhmr_styles.lua GLOVES) nearest FlowHMR's wrist on the picture:
    # FlowHMR's wrist lands up to 0.2 of the person off it (濃姬 AttackN 18). None without a glove-sized blob.
    hsv_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    hh_, ss_, vv_ = hsv_[..., 0].astype(np.int16), hsv_[..., 1], hsv_[..., 2]
    if side == 'r':
        m_ = ((hh_ <= 8) | (hh_ >= 172)) & (ss_ >= 150) & (vv_ >= 70)
    else:
        m_ = (hh_ >= 100) & (hh_ <= 128) & (ss_ >= 130) & (vv_ >= 50)
    n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(m_.astype(np.uint8), 8)
    need_ = 0.0015 * height * height
    best_ = None
    for k_ in range(1, n_):
        if st_[k_, cv2.CC_STAT_AREA] < need_:
            continue
        d_ = float(np.linalg.norm(cen_[k_] - hand))
        if d_ <= 0.35 * height and (best_ is None or d_ < best_[0]):
            best_ = (d_, cen_[k_])
    return None if best_ is None else np.asarray(best_[1], float)


def gun_obs(f, i, hands, dummy):
    H_, W_ = f.shape[:2]
    x0, y0, x1, y1 = boxes[i]
    height = float(y1 - y0)
    m, v = gun_mask(f)
    if dummy is not None:
        m[dummy > 0] = 0
    head = project(CAM, J[i, 15])
    hx, hy = int(head[0]), int(head[1])
    # Skin's brightness: the bright side of the wood-coloured pixels on the person (arms, face; the gun is the dark side).
    bx0, by0, bx1, by1 = (max(0, int(c)) for c in boxes[i])
    on_p = v[by0:by1, bx0:bx1][m[by0:by1, bx0:bx1] > 0]
    face_v = float(np.percentile(on_p, 85)) if on_p.size > 100 else 190.0
    cv2.circle(m, (hx, hy), int(0.085 * height), 0, -1)
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
    pad = 0.6 * height
    cx0, cy0 = max(0, int(x0 - pad)), max(0, int(y0 - 0.25 * height))
    cx1, cy1 = min(W_, int(x1 + pad)), min(H_, int(y1 + 0.15 * height))
    crop = m[cy0:cy1, cx0:cx1]
    if crop.size == 0 or not crop.any():
        return None
    s = 0.5
    small = (cv2.resize(crop, None, fx=s, fy=s, interpolation=cv2.INTER_AREA) > 100).astype(np.uint8) * 255
    hs, ws = small.shape
    diag = int(math.hypot(ws, hs)) + 4
    gap = max(3, int(0.03 * height * s))
    kv = cv2.getStructuringElement(cv2.MORPH_RECT, (1, 3))
    kh = cv2.getStructuringElement(cv2.MORPH_RECT, (gap, 1))
    per = []
    for th in range(0, 180, 2):
        M = cv2.getRotationMatrix2D((ws / 2, hs / 2), th, 1.0)
        M[:, 2] += (diag / 2 - ws / 2, diag / 2 - hs / 2)
        r = cv2.warpAffine(small, M, (diag, diag), flags=cv2.INTER_NEAREST)
        r = cv2.morphologyEx(cv2.dilate(r, kv), cv2.MORPH_CLOSE, kh)
        run = _longest_run(r)
        if run is None:
            continue
        ln, row, a_, b_ = run
        inv = cv2.invertAffineTransform(M)
        ends = [inv @ np.array([x_, row, 1.0]) for x_ in (a_, b_ - 1)]
        ends = [np.array([e[0] / s + cx0, e[1] / s + cy0]) for e in ends]
        per.append((ln / s, th, ends))
    if not per:
        return None
    per.sort(key=lambda c: -c[0])
    picks = []
    for c in per:
        if all(min(abs(c[1] - p[1]), 180 - abs(c[1] - p[1])) > 12 for p in picks):
            picks.append(c)
        if len(picks) >= 3:
            break
    ys, xs = np.nonzero(m)
    pts = np.stack([xs, ys], 1).astype(np.float64)
    band = max(4.0, 0.015 * height)
    best = None
    for ln, th, (p, q) in picks:
        u = (q - p) / max(1e-6, np.linalg.norm(q - p))
        c0 = p
        for _ in range(2):
            off = pts - c0
            al = off @ u
            pe = np.abs(off @ np.array([-u[1], u[0]]))
            sel = pts[(pe < band) & (al > -10) & (al < ln + 10)]
            if len(sel) < 30:
                break
            vx, vy, X, Y = cv2.fitLine(sel.astype(np.float32), cv2.DIST_HUBER, 0, 0.01, 0.01).ravel()
            nu = np.array([vx, vy], float)
            if np.dot(nu, u) < 0:
                nu = -nu
            t0 = np.dot(c0 - np.array([X, Y]), nu)
            c0, u = np.array([X, Y]) + nu * t0, nu
        off = pts - c0
        al = off @ u
        pe = np.abs(off @ np.array([-u[1], u[0]]))
        sel_m = (pe < band) & (al > -10) & (al < ln + 10)
        if sel_m.sum() < 30:
            continue
        sel = pts[sel_m]
        a_l = al[sel_m]
        lo, hi = float(np.percentile(a_l, 1)), float(np.percentile(a_l, 99))
        span = hi - lo
        vv = v[sel[:, 1].astype(int), sel[:, 0].astype(int)].astype(float)
        run_v = float(np.median(vv))
        # A painted gun (flowhmr_prop_colors.json) is as light as skin or lighter (雜賀 綠槍 2026-11-18: V 245 against the
        # face's 250, every frame thrown away): its colour already tells it from an arm.
        dark = PROP_COLORS or run_v < face_v - 30
        # Near FlowHMR's hands (they land up to ~150 px off on this picture).
        def seg_dist(h):
            t_ = min(hi, max(lo, float(np.dot(h - c0, u))))
            return float(np.linalg.norm(h - (c0 + u * t_)))
        near = min(seg_dist(h) for h in hands)
        score = span * (1.0 if dark else 0.6) * (1.0 if near < 0.5 * height else 0.5)
        if best is None or score > best[0]:
            best = (score, c0, u, lo, hi, span, dark, near, run_v)
    if best is None:
        return None
    _, c0, u, lo, hi, span, dark, near, run_v = best
    # The butt is the thicker end: widths at 6-14 % in from each end.
    reach = 0.08 * height
    w_hi = np.median([_thickness(m, c0 + u * (hi - fr * span), u, reach) for fr in (0.06, 0.1, 0.14)])
    w_lo = np.median([_thickness(m, c0 + u * (lo + fr * span), u, reach) for fr in (0.06, 0.1, 0.14)])
    # The firing line is the barrel's: a matchlock's stock drops below it (the whole run read 5 degrees steeper than the
    # barrel on 雜賀 Attack, 2026-11-17). Refit on the dark wood of the muzzle half only (the supporting hand is skin).
    if max(w_hi, w_lo) > 1.35 * max(1.0, min(w_hi, w_lo)):
        off = pts - c0
        al = off @ u
        pe = np.abs(off @ np.array([-u[1], u[0]]))
        mid = lo + 0.45 * span
        half = (al > mid) if w_hi < w_lo else (al < hi - 0.45 * span)
        pick = (pe < band) & half & (al > lo - 5) & (al < hi + 5)
        bp = pts[pick]
        if len(bp) >= 40:
            bv = v[bp[:, 1].astype(int), bp[:, 0].astype(int)].astype(float)
            bp = bp[bv < face_v - 30] if np.count_nonzero(bv < face_v - 30) >= 40 else bp
            vx, vy, X, Y = cv2.fitLine(bp.astype(np.float32), cv2.DIST_HUBER, 0, 0.01, 0.01).ravel()
            nu = np.array([vx, vy], float)
            if np.dot(nu, u) < 0:
                nu = -nu
            if np.dot(nu, u) > math.cos(math.radians(15)):
                e0, e1 = c0 + u * lo, c0 + u * hi
                c0, u = np.array([X, Y], float), nu
                lo, hi = float(np.dot(e0 - c0, u)), float(np.dot(e1 - c0, u))
                span = hi - lo
    hand = hands[0]
    t_g = min(hi, max(lo, float(np.dot(hand - c0, u))))
    grip = c0 + u * t_g
    miss = float(np.linalg.norm(hand - grip))
    if miss > 0.15 * height and max(w_hi, w_lo) > 1.5 * min(w_hi, w_lo):
        # FlowHMR's hand far off the picture (雜賀 Critical2: camera fit 55 px off): the trigger hand sits about a third of
        # the way in from the butt.
        t_g = hi - 0.3 * span if w_hi > w_lo else lo + 0.3 * span
        grip = c0 + u * t_g
    z = to_cam(CAM, J[i, GRIP_J])[2]
    # Aimed at the camera (雜賀 SaikaCorps 66-130): the gun shrinks to its muzzle and the run found is a forearm, as
    # thick at both ends and half the gun's length. Its line on the picture means nothing; the lean search takes the gun
    # as pointing along the view (in front of the body), and no picture angle is written.
    even = max(w_hi, w_lo) < 1.35 * max(1.0, min(w_hi, w_lo))
    shown = bool(PISTOL and not PISTOL_FULL[0] and even and PISTOL_SHOWN * height <= span < 0.32 * height)
    PISTOL_UNAIMED[0] += int(shown)
    pointed = span < (PISTOL_POINTED if PISTOL_FULL[0] else 0.32) * height and even and not (shown and PISTOL_HANG[0])
    ext = (hi - t_g, t_g - lo)
    if pointed:
        ext = (0.08 * span, 0.08 * span)
    # A skin-light run is an arm, not the gun (雜賀 Critical3 from frame 114: the video's gun has left the hands and lies
    # on the dummy): too little to trust, the neighbours' gun holds.
    conf_mul = (1.0 if dark else 0.3) * (1.0 if span >= 0.25 * height else 0.7) * (1.0 if near < 0.5 * height else 0.6)
    if os.environ.get('OM_PROP_DEBUG') and i % 16 == 2:
        print('gun', i, 'span', round(span), 'dark', dark, 'runV', round(run_v), 'skinV', round(face_v), 'w', w_lo, w_hi, 'near', round(near))
    return {'on_line': miss < 0.12 * height, 'head': (1000.0 * w_hi, 1000.0 * w_lo), 'loose': False, 'u': u, 'grip_px': grip,
            'ext': ext, 'z': z, 'hands': hands, 'span': 0.16 * span if pointed else span, 'pointed': pointed, 'conf_total': span, 'on_dummy': 0.0, 'miss_px': miss,
            'conf_mul': conf_mul, 'how2d': 'gun_run', 'run_v': run_v, 'skin_v': face_v, 'span_px': span, 'ends': (c0 + u * lo, c0 + u * hi), 'width': (float(w_lo), float(w_hi))}


def spear_heads(f, h, u, plus, minus, height, sat_min, dummy):
    # A spear's head on the picture (槍 session 2026-11-17): past the shaft the wood widens (the leaf, a cross spear's
    # bar) and then narrows to a point; the butt stays as wide as the shaft, or ends in a fist (wide to the end). The
    # perpendicular wood width is read along the line from inside the run out past each end. 0..1 per end [+u, -u].
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    m = (wood_mask(f) > 0) & (hsv[..., 1] >= sat_min)
    H_, W_ = m.shape
    nrm = np.array([-u[1], u[0]])
    def width(p, half=max(8, int(0.07 * height))):
        offs = np.arange(-half, half + 1)
        q = p[None, :] + offs[:, None] * nrm[None, :]
        x, y = np.round(q[:, 0]).astype(int), np.round(q[:, 1]).astype(int)
        if x.min() < 0 or y.min() < 0 or x.max() >= W_ or y.max() >= H_:
            return None
        c = half
        if dummy is not None and dummy[y[c], x[c]]:
            return -1            # over the training dummy: no reading, look on past it
        col = m[y, x]
        hit = [k for k in range(c - 3, c + 4) if col[k]]
        if not hit:
            return 0
        k0 = k1 = hit[0]
        while k0 > 0 and col[k0 - 1]:
            k0 -= 1
        while k1 < len(col) - 1 and col[k1 + 1]:
            k1 += 1
        if k0 == 0 or k1 == len(col) - 1:
            return None          # wider than the window: a fist, an arm, the body
        return k1 - k0 + 1
    span = plus + minus
    mid = [width(h + u * t) for t in np.linspace(-minus + 0.25 * span, plus - 0.25 * span, 15)]
    mid = [w for w in mid if w and w > 0]
    if len(mid) < 4:
        return (0.0, 0.0)
    shaft = float(np.median(mid))
    out = []
    for side, ext in ((1, plus), (-1, minus)):
        end = h + u * side * ext
        prof = []
        gone = 0
        wide = 0
        for t in np.arange(-0.12 * height, 0.25 * height, 2.0):
            w = width(end + u * side * t)
            if w == -1:
                continue
            if w is None and t > -0.03 * height:
                # Wider than the window: a cross spear's bar (真田) reads in a wider one; a fist is skin, below the
                # saturation floor, and reads as a gap.
                w2 = width(end + u * side * t, max(16, int(0.2 * height)))
                if w2 and w2 >= 2.5 * shaft:
                    wide += 1
            prof.append(w)
            if w == 0:
                gone += 1
                if gone >= 5:
                    break
            else:
                gone = 0
        if globals().get('DEBUG'):
            print('head side', side, 'shaft', shaft, 'prof', prof)
        if gone < 5:
            out.append(0.0)      # runs off the picture or into something wide: no say
            continue
        vals = [w for w in prof if w]
        if not vals or any(w is None for w in prof[-12:]):
            out.append(0.0)
            continue
        k = int(np.argmax([w or 0 for w in prof]))
        peak = prof[k]
        tail = [w for w in prof[k:] if w]
        # Widens to 1.5 shafts or more, then narrows over several samples to a point (not cut square like a butt).
        taper = len(tail) >= 4 and tail[-1] <= 0.5 * peak and np.mean(tail[len(tail) // 2:]) < 0.8 * peak
        bulge = peak / max(shaft, 1.0)
        out.append(float(min(1.0, max(0.0, (bulge - 1.3) / 0.7))) if taper else 0.0)
    return tuple(out)


SPAN_PX = float(np.median(boxes[:, 3] - boxes[:, 1]))
# Which end is the tip, read off the video by a person where the picture alone cannot tell (scripts/flowhmr_prop_hints.json:
# {clip: {frame: [dx, dy]}}, the tip's direction on the picture at that frame). The pass over the frames carries it on: a
# spear does not change ends between frames.
# OM_PROP_HINTS: a private trial's copy of the hints (B 2026-11-28, marks tried before they go in the shared file).
_hints_file = os.environ.get('OM_PROP_HINTS') or os.path.join(ROOT, 'scripts', 'flowhmr_prop_hints.json')
_hints_clip = (json.load(open(_hints_file, encoding='utf-8')).get(COLORS_KEY, {}) if os.path.isfile(_hints_file) else {})
TIP_HINTS = {int(k): np.asarray(v, float) for k, v in _hints_clip.items() if not k.startswith('_')}
# A clip's hints marked "_over_tip_colour": true outweigh the tip's own colour (katana2h 2026-11-27: 淺井 CriticalG 69, the tip
# out of the picture, its colour read the blade pointing down; hint and colour both 50, the colour won). Others as before.
HINT_COST = 100.0 if _hints_clip.get('_over_tip_colour') else 50.0
# A blade the picture cannot pick out, marked by a person (B 2026-11-28, 巡檢: 伊達's gun clips hold an unpainted silver katana
# against a grey shirt and backdrop, 0/181 frames found): flowhmr_prop_hints.json {clip: {"_marks": {frame: [grip_x, grip_y,
# tip_x, tip_y]}}}, the fist's centre and the blade's tip on the picture. A clip with marks is measured on those frames only
# (the line from the fist to the tip, its tip end fixed), the frames between turned along the great circle as any gap.
TIP_MARKS = {int(k): np.asarray(v, float) for k, v in (_hints_clip.get('_marks') or {}).items()}
for _k, _m in TIP_MARKS.items():
    assert _m.shape == (4,), f'_marks {_k}: write [grip_x, grip_y, tip_x, tip_y]'
    TIP_HINTS[_k] = _m[2:] - _m[:2]
# Each mark's length on the picture is how much of the blade the marker saw, not its lean: the run is taken as the clip's longest
# mark (the blade side-on, in the picture's plane), as an unpainted blade hanging by the leg is in these clips.
MARK_LEN = max((float(np.linalg.norm(_m[2:] - _m[:2])) for _m in TIP_MARKS.values()), default=0.0)
# A marked blade that does point at or away from the camera (B 2026-12-16, 佐佐木 AtkU2/AtkU3: a level cut passes through the
# view axis, its sliver on the picture read as a blade standing straight up): {clip: {"_lean": {frame: degrees}}}, degrees
# out of the picture's plane, + away from the camera, - toward it. Only for the clips that write it; off for every other.
MARK_LEAN = {int(k): math.radians(float(v)) for k, v in (_hints_clip.get('_lean') or {}).items()}
assert all(k in TIP_MARKS for k in MARK_LEAN), '_lean: frames without a _marks entry'
if MARK_LEAN:
    print(f'flowhmr prop track: WARNING {args.name} {len(MARK_LEAN)} frames lean as marked by a person (_lean)')


def spear_static_thin(still):
    # Thin wood still all clip long. A spear can be held still for most of a clip (本多 Attack holds the thrust, Idle the
    # guard): only the dummy's short pegs are taken out, not a still line as long as a third of the person.
    m = still.astype(np.uint8) * 255
    if args.kind != 'spear':
        return m
    n, lab, st, _ = cv2.connectedComponentsWithStats(m)
    for k in range(1, n):
        if max(st[k, cv2.CC_STAT_WIDTH], st[k, cv2.CC_STAT_HEIGHT]) >= 0.3 * SPAN_PX:
            m[lab == k] = 0
    return m


def spear_static_wood(still):
    # Wood still all clip long: the dummy. For a spear, its thick post and short pegs only (a still spear is thin and long).
    m = still.astype(np.uint8) * 255
    if args.kind != 'spear':
        return m
    fat = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (21, 21)))
    n, lab, st, _ = cv2.connectedComponentsWithStats(fat)
    for k in range(1, n):
        # The dummy's post stands as tall as a quarter of the person; a flat still block is where the spear and fists lie
        # in two phases of the clip at the same place (真田 Attack: held across the chest, then thrust along that row).
        if st[k, cv2.CC_STAT_AREA] < 3000 or st[k, cv2.CC_STAT_HEIGHT] < 0.25 * SPAN_PX:
            fat[lab == k] = 0
    # Its pegs stick out of the post (the dilation below takes them in); loose still thin pieces are left to THIN_STATIC.
    return fat


# What is thick wood in nearly every frame stands still: the training dummy (a haft's head moves).
# The tip's colour is set: the shape tests on the ends (a spear's head, a haft's block, a gun's stock) give way to it.
TIP_COLOR = bool(TIP_COLOR_RANGES)


def tip_decided(o):
    # +1 / -1: the tip's colour clearly at the +u / -u end of the run; 0: not told.
    tc = o.get('tipc') if o else None
    if not tc:
        return 0
    a_, b_ = tc
    # Distances to the two ends: told only where one end is clearly the nearer (not a blob midway, the run seen end-on).
    if abs(a_ - b_) < 20 or min(a_, b_) > 0.6 * max(a_, b_):
        return 0
    return 1 if a_ < b_ else -1


def track_line():
    # The prop's straight line (blade, haft, gun): one line per frame, its tilt from the foreshortening (below).
    STATIC = None
    # Thin wood that stands still all clip long: the training dummy's arm pegs, in line with a blade resting on them
    # (佐佐木 Attack 2026-11-17 took a peg for the sword).
    cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
    acc_t, n_t = None, 0
    bg_frames = []
    for k in range(N):
        ok, f = cap.read()
        if not ok:
            break
        if k % 4:
            continue
        m = (thin_wood(f) > 0).astype(np.float32)
        acc_t = m if acc_t is None else acc_t + m
        bg_frames.append(f)
        n_t += 1
    THIN_STATIC = cv2.dilate(spear_static_thin((acc_t / n_t) >= 0.8), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9)))         if acc_t is not None and n_t >= 10 else None
    # The dummy itself (thick wood standing still): a dark blade crossing it cannot be told from it by colour, so a line
    # lying mostly on it is not trusted (佐佐木 Attack took a peg for the sword while the blade rested on the dummy).
    cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
    acc_f, n_f, sat_f = None, 0, None
    for k in range(N):
        ok, f = cap.read()
        if not ok:
            break
        if k % 4:
            continue
        m = (wood_mask(f) > 0).astype(np.float32)
        acc_f = m if acc_f is None else acc_f + m
        sv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)[..., 1].astype(np.float32)
        sat_f = sv if sat_f is None else sat_f + sv
        n_f += 1
    DUMMY = cv2.dilate(((acc_f / n_f) >= 0.8).astype(np.uint8) * 255, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (31, 31)))         if acc_f is not None and n_f >= 10 else None
    if acc_f is not None and n_f >= 10 and args.kind == 'spear':
        # A warm grey studio wall sits right at the wood mask's saturation floor (真田 Attack, about 55): the dummy is
        # saturated wood on average, not a wall that flickers over the floor; and only its tall post (spear_static_wood).
        still_f = ((acc_f / n_f) >= 0.8) & ((sat_f / n_f) >= 80)
        DUMMY = cv2.dilate(spear_static_wood(still_f), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (31, 31)))
    # A painted short blade: only the blade carries the paint, so what stands still in the paint is the tanto held still
    # (服部 IdleJ5: 0.97 of its line "on the dummy", every frame's confidence cut to 0.3), never a dummy.
    if SHORT and PROP_COLORS:
        DUMMY = None
    # Nor a head-painted axe: held still at the side all clip long (村上 CastJ5) its paint reads as the dummy.
    if AXE_HEAD:
        DUMMY = None
    # The dummy alone, for the blade's grip and edge tests: what stands still is also a sword held still (佐佐木 Idle
    # 2026-11-17: the idle's sword counted as the dummy, its grip was refused and the blade read off the head). The dummy is
    # a tall standing piece (post and pegs in one) whose middle is off the person's usual box.
    DUMMY_POST = None
    if acc_f is not None and n_f >= 10:
        st_ = ((acc_f / n_f) >= 0.8).astype(np.uint8) * 255
        nl_, lab_, sts_, cen_ = cv2.connectedComponentsWithStats(st_, 8)
        bx = np.median(boxes, axis=0)
        keep_ = [k for k in range(1, nl_) if sts_[k, cv2.CC_STAT_HEIGHT] > 0.3 * st_.shape[0]
                 and not (bx[0] <= cen_[k][0] <= bx[2])]
        if keep_:
            DUMMY_POST = cv2.dilate(np.isin(lab_, keep_).astype(np.uint8) * 255, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (31, 31)))
    BG_EDGES = None
    if bg_frames and DUMMY_POST is not None:
        bg = np.median(np.stack(bg_frames), 0).astype(np.uint8)
        BG_EDGES = cv2.dilate(cv2.Canny(cv2.GaussianBlur(bg, (5, 5), 0), 40, 100), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9)))
    del bg_frames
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
        if acc is not None and n_ >= 10 and not AXE_HEAD:
            STATIC = cv2.dilate(((acc / n_) >= 0.85).astype(np.uint8) * 255, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (15, 15)))
    GUN_DUMMY = gun_dummy() if args.kind == 'gun' else None
    # The glove re-shoots (flowhmr_styles.lua GLOVES, 使用者 2026-11-19: red right, blue left): both gloves in most of the
    # clip. Only they read a painted blade's grip at its guard (below); the clips before them keep their tracks.
    GLOVED = False
    if args.kind == 'blade' and PROP_COLORS:
        cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
        hits_, seen_ = 0, 0
        for k in range(N):
            ok, f = cap.read()
            if not ok:
                break
            if k % 10:
                continue
            hsv_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
            hh_, ss_, vv_ = hsv_[..., 0].astype(np.int16), hsv_[..., 1], hsv_[..., 2]
            need_ = 0.0015 * float(boxes[k, 3] - boxes[k, 1]) ** 2
            red_n = int(np.count_nonzero(((hh_ <= 8) | (hh_ >= 172)) & (ss_ >= 150) & (vv_ >= 70)))
            blue_n = int(np.count_nonzero((hh_ >= 100) & (hh_ <= 128) & (ss_ >= 130) & (vv_ >= 50)))
            seen_ += 1
            hits_ += int(red_n >= need_ and blue_n >= need_)
        GLOVED = seen_ > 0 and hits_ >= 0.5 * seen_
    # A pistol held side-on (濃姬 AttackN, 巡檢 2026-11-24): its whole length on the picture, about 0.26 of the person, is
    # under the matchlock's "aimed at the camera" bound (0.32), so every frame read as aimed and its depth was guessed
    # toward the camera (50-75 degrees off). Where the clip shows the pistol near its whole length (the median run 0.7
    # of its length or more), the bound goes with its length and the grip is the glove's fist; a pistol mostly seen
    # shorter (伊達's gun set, 0.19) tracks exactly as before.
    if PISTOL:
        cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
        rel_ = []
        PISTOL_UNAIMED[0] = 0
        for i in range(N):
            ok, f = cap.read()
            if not ok:
                break
            if i % 5:
                continue
            o_ = gun_obs(f, i, project(CAM, J[i, [GRIP_J, FREE_J]]), GUN_DUMMY)
            if o_ is not None:
                rel_.append(o_['span_px'] / max(1.0, float(boxes[i, 3] - boxes[i, 1])))
        PISTOL_SEEN[0] = float(np.median(rel_)) if rel_ else None
        PISTOL_FULL[0] = PISTOL_SEEN[0] is not None and PISTOL_SEEN[0] >= 0.7 * args.length_frac
        PISTOL_HANG[0] = bool(rel_) and not PISTOL_FULL[0] and PISTOL_UNAIMED[0] >= PISTOL_HANG_SHARE * len(rel_)
        PISTOL_UNAIMED[0] = 0
    cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
    frames_px = []
    obs = []
    for i in range(N):
        ok, f = cap.read()
        if not ok:
            obs.append(None)
            continue
        hands = project(CAM, J[i, [GRIP_J, FREE_J]])
        height = boxes[i, 3] - boxes[i, 1]
        if args.kind == 'gun':
            if PISTOL_GLOVE and PISTOL_FULL[0]:
                g_ = glove_centre(f, i, hands[0], float(height), args.grip_hand)
                if g_ is not None:
                    hands = np.array([g_, hands[1]])
                    GLOVE_USED.append(i)
            # A matchlock (火槍 session 2026-11-17): the whole gun, stock and barrel, as the longest straight wood run.
            obs.append(gun_obs(f, i, hands, GUN_DUMMY))
            if obs[-1] is not None:
                obs[-1]['tipc'] = tip_counts(f, obs[-1], float(boxes[i, 3] - boxes[i, 1]))
            continue
        if TIP_MARKS:
            if i not in TIP_MARKS:
                obs.append(None)
                continue
            g_, tp_ = TIP_MARKS[i][:2], TIP_MARKS[i][2:]
            L_ = float(np.linalg.norm(tp_ - g_))
            u_ = (tp_ - g_) / max(L_, 1e-6)
            obs.append({'box_h': float(height), 'on_line': True, 'head': project(CAM, J[i, 15]), 'loose': False, 'u': u_, 'grip_px': g_,
                        'ext': (MARK_LEN, 0.0), 'z': to_cam(CAM, J[i, GRIP_J])[2], 'hands': hands, 'span': MARK_LEN, 'on_dummy': 0.0, 'far_hand': False,
                        'edge': False, 'miss_px': float(np.linalg.norm(hands[0] - g_)), 'height': float(height), 'hilt_grip': False,
                        'blur': False, 'ext_full': (MARK_LEN, 0.0), 'cut': (False, False), 'marked': True})
            continue
        t = thin_wood(f)
        # Not for a painted short blade: only the blade carries the paint, and an idle tanto held still reads as static
        # (服部 IdleJ5: half its paint taken away, no line left).
        if THIN_STATIC is not None and not (SHORT and PROP_COLORS):
            t = cv2.bitwise_and(t, cv2.bitwise_not(THIN_STATIC))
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
        # Not below a grey shirt's rim: the head's sample can land on the backdrop (佐佐木 Critical 2026-11-17).
        if args.kind == 'blade':
            sat_min = max(sat_min, 35.0)
        hit = line_near_hands(t, list(hands), 0.15 * height, sat_img, sat_min, long_share(0.3) * height, hough_min(height))
        if os.environ.get('OM_PROP_DBG3') and i in [int(x) for x in os.environ['OM_PROP_DBG3'].split(',')]:
            _fa = project(CAM, J[i, [FREE_ELBOW, FREE_J]]); _ga = project(CAM, J[i, [GRIP_ELBOW, GRIP_J]])
            print('DBG3', i, 'raw', None if hit is None else (hit[0].round().tolist(), hit[1].round(2).tolist(), round(float(np.ptp(hit[2] @ hit[1])))),
                  'free_arm_like', None if hit is None else along_forearm(hit, _fa[0], _fa[1], height),
                  'grip_arm_like', None if hit is None else along_forearm(hit, _ga[0], _ga[1], height),
                  'grip_arm', _ga.round().tolist(), 'sat_min', round(sat_min), 'H', round(float(height)), 'long', round(long_share(0.3) * height), 'hough', hough_min(height),
                  'blur', (lambda bb: None if bb is None else (bb[0].round().tolist(), bb[1].round(2).tolist(), round(float(np.ptp(bb[2] @ bb[1]))), along_forearm(bb, _ga[0], _ga[1], height)))(blur_blade(f, hands[0], height)))
        free_arm = project(CAM, J[i, [FREE_ELBOW, FREE_J]])
        grip_arm = project(CAM, J[i, [GRIP_ELBOW, GRIP_J]])

        def arm_like(h_):
            # A blade's line is no forearm's: the free one held out, nor (佐佐木 Critical 2026-11-17, both fists over the
            # head with the blade hidden behind it) the sword arm's own from the fist down to the elbow.
            return along_forearm(h_, free_arm[0], free_arm[1], height) or (args.kind == 'blade' and along_forearm(h_, grip_arm[0], grip_arm[1], height))
        if arm_like(hit):
            hit = None
        loose = False
        # A far longer straight wood line around the person is the prop, not what passes FlowHMR's hand (100-200 px off on
        # this picture): 伊達 Move took the free forearm's rim while the sword lay in plain view (2026-11-17).
        x0, y0, x1, y1 = boxes[i]
        centre_px = np.array([(x0 + x1) / 2, (y0 + y1) / 2])
        wide = line_near_hands(t, [centre_px], 0.5 * max(x1 - x0, height), sat_img, sat_min, long_share(0.3) * height, hough_min(height))
        if arm_like(wide):
            wide = None
        if wide is not None and np.ptp(wide[2] @ wide[1]) >= long_share(0.3) * height and                 (hit is None or np.ptp(wide[2] @ wide[1]) >= 1.8 * np.ptp(hit[2] @ hit[1])):
            hit = wide
        if args.kind == 'spear':
            fs = fat_shaft(f, hands[0], height, sat_min, DUMMY)
            # Not a bare forearm (thick and as saturated as wood on a tanned arm; 真田 Death reaching for the spear on the floor).
            if fs is not None and (along_forearm(fs, free_arm[0], free_arm[1], height) or along_forearm(fs, grip_arm[0], grip_arm[1], height)):
                fs = None
            if fs is not None and (hit is None or np.ptp(fs[2] @ fs[1]) >= 0.9 * np.ptp(hit[2] @ hit[1])):
                hit = fs
        if hit is None:
            # FlowHMR's hands can land 100+ px off on the picture (Asai attack's follow-through): the longest wood line around
            # the person instead, as long as a fifth of them, at a lower confidence.
            x0, y0, x1, y1 = boxes[i]
            w_ = x1 - x0
            centre_px = np.array([(x0 + x1) / 2, (y0 + y1) / 2])
            hit = line_near_hands(t, [centre_px], 0.5 * max(w_, height), sat_img, sat_min, min_len=hough_min(height))
            if arm_like(hit):
                hit = None
            if hit is not None and np.ptp(hit[2] @ hit[1]) < long_share(0.2) * height:
                hit = None
            loose = hit is not None
        def dummy_share(sel_):
            if DUMMY_POST is None:
                return 0.0
            yy = np.clip(sel_[:, 1].astype(int), 0, DUMMY_POST.shape[0] - 1)
            xx = np.clip(sel_[:, 0].astype(int), 0, DUMMY_POST.shape[1] - 1)
            return float(np.mean(DUMMY_POST[yy, xx] > 0))
        edge = False
        blur = False
        def miss(h_):
            c_, u_, _ = h_
            return float(np.linalg.norm((hands[0] - c_) - u_ * np.dot(hands[0] - c_, u_)))
        gx, gy = int(np.clip(hands[0][0], 0, f.shape[1] - 1)), int(np.clip(hands[0][1], 0, f.shape[0] - 1))
        hand_on_dummy = DUMMY_POST is not None and DUMMY_POST[gy, gx] > 0
        # Always in the running where there is a dummy: a long line around the person (an arm held straight out, the back
        # leg) can pass the hand loosely while the blade itself lies across the dummy (佐佐木 Attack's lunge).
        if args.kind == 'blade' and BG_EDGES is not None:
            eh = edge_line(f, BG_EDGES, DUMMY_POST, list(hands), 0.2 * height, height)
            if eh is not None and (hit is None or dummy_share(hit[2]) > 0.5 or miss(eh) + 0.02 * height < miss(hit)):
                hit, loose, edge = eh, False, True
        if os.environ.get('OM_PROP_DBG2') and i in [int(x) for x in os.environ['OM_PROP_DBG2'].split(',')]:
            ln = lambda h_: None if h_ is None else (h_[0].round().tolist(), h_[1].round(2).tolist(), round(float(np.ptp(h_[2] @ h_[1]))),
                                                     round(len(np.unique(np.round(h_[2] @ h_[1]).astype(int))) / max(1.0, float(np.ptp(h_[2] @ h_[1]))), 2))
            fa = free_arm
            print('DBG', i, 'hit', ln(hit), 'edge', edge, 'hands', hands.round().tolist(), 'free_arm', fa.round().tolist(), 'hod', hand_on_dummy,
                  'eh', ln(edge_line(f, BG_EDGES, DUMMY_POST, list(hands), 0.2 * height, height)) if BG_EDGES is not None else None, 'h', round(float(height)))
        if hit is None and args.kind == 'blade' and PROP_COLORS:
            hit = blur_blade(f, hands[0], height)
            if arm_like(hit):
                hit = None
            # A short blade's blob is its whole paint, still and clear, not a smear: read as firmly as a line.
            loose = hit is not None and not SHORT
            blur = hit is not None
        axe_grip = None
        if AXE_HEAD:
            ah = axe_head_line(f, hands[0], height)
            if ah is not None:
                hit, loose, edge, blur, axe_grip = ah[:3], False, False, False, ah[3]
        if hit is None:
            obs.append(None)
            continue
        centre, u, sel = hit
        if AXIS_CENTROIDS and TIP_COLOR_RANGES:
            def big_blob(m_, skip_red=False):
                n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(m_, 8)
                hue_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)[..., 0] if skip_red else None
                best_ = None
                for k_ in range(1, n_):
                    a_ = st_[k_, cv2.CC_STAT_AREA]
                    if a_ < 40 or np.linalg.norm(np.asarray(cen_[k_]) - hands[0]) > 0.6 * height:
                        continue
                    if skip_red:
                        hk_ = float(np.median(hue_[lab_ == k_]))
                        if hk_ >= 170 or hk_ <= 10:
                            continue
                    if best_ is None or a_ > best_[0]:
                        best_ = (a_, np.asarray(cen_[k_], float), lab_ == k_)
                return best_
            gb_, tb_ = big_blob(range_mask(f, SHAFT_COLOR)), big_blob(range_mask(f, TIP_COLOR_RANGES), True)
            if gb_ is not None and tb_ is not None and np.linalg.norm(tb_[1] - gb_[1]) > 0.04 * height:
                u_c = (tb_[1] - gb_[1]) / np.linalg.norm(tb_[1] - gb_[1])
                ys_, xs_ = np.nonzero(gb_[2] | tb_[2])
                sel = np.stack([xs_, ys_], 1).astype(float)
                centre, u = gb_[1], u_c
        # The grip point on the picture: the fist's break in the line nearest FlowHMR's right hand, else that hand's foot.
        g = grip_on_line(sel, centre, u, fat_wood(f), hands[0], DUMMY_POST)
        on_line = g is not None
        h = g if on_line else centre + u * np.dot(hands[0] - centre, u)
        if blur:
            # A smeared blade shows no fist break: the grip is the run's end nearer the grip hand (as for the edges below).
            ts = (sel - centre) @ u
            th = float(np.dot(hands[0] - centre, u))
            h = centre + u * (ts.min() if abs(ts.min() - th) < abs(ts.max() - th) else ts.max())
        if edge:
            # The blade's edges start where it leaves the fist: the end of the run nearer the hand is the grip side.
            ts = (sel - centre) @ u
            th = float(np.dot(hands[0] - centre, u))
            h = centre + u * (ts.min() if abs(ts.min() - th) < abs(ts.max() - th) else ts.max())
            on_line = True
        if axe_grip is not None:
            # The glove's centre is the grip (the right fist on the haft).
            h, on_line = axe_grip, True
        # FlowHMR's hands can land 200+ px off on the picture (淺井 Attack's ending put them on the head while the fists held
        # the blade at the chest): a long, truly wood-coloured line that is not the free forearm is still the blade, gripped
        # at its end nearer that hand.
        far_hand = False
        sat_line = float(np.median(sat_img[np.clip(sel[:, 1].astype(int), 0, f.shape[0] - 1), np.clip(sel[:, 0].astype(int), 0, f.shape[1] - 1)]))
        if not on_line and not edge and not loose and float(np.linalg.norm(hands[0] - h)) > 0.1 * height                 and float(np.ptp(sel @ u)) >= 0.25 * height and sat_line >= sat_min:
            ts = (sel - centre) @ u
            th = float(np.dot(hands[0] - centre, u))
            near_end = ts.min() if abs(ts.min() - th) < abs(ts.max() - th) else ts.max()
            # Not an end the frame cuts off (佐佐木 Critical2 95-96 2026-11-18: the blade up out of the top of the picture,
            # the cut end 118 px from the hand against the pommel's 121, read as the fist and the tip as down).
            q_ = centre + u * near_end
            if args.kind == 'blade' and (q_[1] < 4 or q_[0] < 4 or q_[1] >= f.shape[0] - 4 or q_[0] >= f.shape[1] - 4):
                near_end = ts.max() if near_end == ts.min() else ts.min()
            h = centre + u * near_end
            far_hand = True
        # A painted blade is painted from the guard to the tip only (佐佐木 glove re-shoots 2026-11-20, Cast 31-180 and
        # Critical3 32-103 held or bridged): the fist closes on the short bare hilt by the painted run's near end, while
        # FlowHMR's wrist lands 100-150 px up the forearm, past extent()'s 70 px gap, so both sides read 0 and the miss
        # put the confidence under 0.5. The painted run's end nearer the grip wrist (not the tip colour's end) is the guard:
        # the grip is there and the run is measured from it. A red blob at it (the right glove, flowhmr_styles.lua GLOVES)
        # is the fist on the line; else the wrist within 30% of the person's height of it stands in as a far hand.
        hilt_grip = False
        if args.kind == 'blade' and PROP_COLORS and GLOVED and not edge and not on_line:
            ts_ = (sel - centre) @ u
            lo_, hi_ = float(ts_.min()), float(ts_.max())
            e_lo, e_hi = centre + u * lo_, centre + u * hi_
            lo_near = np.linalg.norm(hands[0] - e_lo) <= np.linalg.norm(hands[0] - e_hi)
            r_ = max(20, int(0.06 * height))
            def _blob_at(q_, m_):
                d_ = np.zeros_like(m_)
                cv2.circle(d_, (int(q_[0]), int(q_[1])), r_, 255, -1)
                return int(np.count_nonzero(cv2.bitwise_and(d_, m_)))
            if TIP_COLOR_RANGES:
                tm_ = range_mask(f, TIP_COLOR_RANGES)
                t_lo, t_hi = _blob_at(e_lo, tm_), _blob_at(e_hi, tm_)
                if SHORT:
                    # A short blade's whole run (25-40 px) lies inside one 20 px circle at either end, so both counts take
                    # the whole tip (服部 HitJ5 48-51, 73-78: the grip put on the tip, the blade read pointing back up), and
                    # the red glove's shaded rim falls in the magenta range too: the red glove's centre by the run is the
                    # fist, its nearer end the grip.
                    hsv_r = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
                    ys_, xs_ = np.nonzero(((hsv_r[..., 0] <= 8) | (hsv_r[..., 0] >= 172)) & (hsv_r[..., 1] >= 140) & (hsv_r[..., 2] >= 70))
                    if len(xs_):
                        P_ = np.stack([xs_, ys_], 1).astype(float)
                        mid_ = 0.5 * (e_lo + e_hi)
                        P_ = P_[np.linalg.norm(P_ - mid_, axis=1) <= 0.75 * (hi_ - lo_) + 15.0]
                        if len(P_) >= 20:
                            c_r = P_.mean(0)
                            lo_near = bool(np.linalg.norm(c_r - e_lo) < np.linalg.norm(c_r - e_hi))
                elif max(t_lo, t_hi) >= 20 and (t_lo > t_hi) == lo_near:
                    lo_near = not lo_near
            g_ = e_lo if lo_near else e_hi
            hsv_g = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
            red_ = ((((hsv_g[..., 0] <= 8) | (hsv_g[..., 0] >= 172)) & (hsv_g[..., 1] >= 140) & (hsv_g[..., 2] >= 70))
                    .astype(np.uint8) * 255)
            glove_ = _blob_at(g_, red_) >= 0.08 * math.pi * r_ * r_
            wrist_d = float(np.linalg.norm(hands[0] - g_))
            if os.environ.get('OM_PROP_HILT'):
                print('hilt', i, 'glove', glove_, 'wrist_d', round(wrist_d), 'run', round(hi_ - lo_), 'H', round(float(height)),
                      'P', [round(float(v)) for v in (*g_, *(e_hi if lo_near else e_lo), *hands[0], *hands[1])])
            # Only where the run from the grip as found reads nothing (both sides under 30 px, a confidence under 0.5): a
            # frame the old reading measured keeps it (the delivered clips' tracks stay as they were).
            p0_, m0_ = extent(sel, centre, u, h)
            # A short painted blade with the glove on its run's end: always from there (服部 HitJ5 73-78: FlowHMR's wrist on
            # the tip put the grip there, the run measured 30 px back from it and the tip read at the fist).
            # Only where that grip sits nearer the far end than the glove's: the frames read from the fist keep their reading
            # (and the clip's length from them).
            g_far = e_hi if lo_near else e_lo
            on_tip = SHORT and glove_ and float(np.linalg.norm(h - g_far)) < float(np.linalg.norm(h - g_))
            if (glove_ or wrist_d <= 0.3 * height) and (p0_ + m0_ < 30.0 or on_tip):
                h = g_
                hilt_grip = True
                on_line = bool(glove_)
                far_hand = not glove_
        plus, minus = extent(sel, centre, u, h)
        if hilt_grip:
            plus, minus = (hi_ - lo_, 0.0) if lo_near else (0.0, hi_ - lo_)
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
        if args.kind == 'spear':
            # From the line's whole extent: the run out from the grip stops at a fist.
            along = (sel - h) @ u
            p_full, m_full = max(plus, float(along.max())), max(minus, float(-along.min()))
            head = spear_heads(f, h, u, p_full, m_full, height, sat_min, DUMMY)
            # A cross spear's bar (真田): a block of thick wood more saturated than skin at one end of the line.
            hsv_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
            fat = cv2.bitwise_and(fat_wood(f), ((hsv_[..., 1] >= max(95.0, sat_min + 15.0)).astype(np.uint8) * 255))
            if DUMMY is not None:
                fat = cv2.bitwise_and(fat, cv2.bitwise_not(DUMMY))
            r_ = max(20, int(0.08 * height))

            def blob(end):
                m_ = np.zeros_like(fat)
                cv2.circle(m_, (int(end[0]), int(end[1])), r_, 255, -1)
                return float(np.count_nonzero(cv2.bitwise_and(m_, fat)))
            bp, bm = blob(h + u * p_full), blob(h - u * m_full)
            area = math.pi * r_ * r_
            if max(bp, bm) > 0.12 * area and max(bp, bm) > 3.0 * min(bp, bm):
                big = 1.0 if bp > bm else 0.0
                head = (max(head[0], big), max(head[1], 1.0 - big))
        z = to_cam(CAM, J[i, GRIP_J])[2]
        if os.environ.get('OM_PROP_DEBUG') and i % int(os.environ.get('OM_PROP_DEBUG')) == 2:
            print('dbg', i, 'ext', [round(e) for e in (plus, minus)], 'head', [round(float(x), 2) for x in head], 'u', u.round(2), 'miss', round(float(np.linalg.norm(hands[0] - h))), 'span', round(float(np.ptp(sel @ u))), 'online', on_line, 'loose', loose, 'H', round(float(height)))
        on_dummy = 0.0
        if DUMMY is not None and not edge:
            sel_d = sel
            if args.kind == 'spear':
                # Only the run the hands hold: the dummy's pegs in line with the spear far off are not the spear lying
                # on the dummy (真田 Attack holds it across the chest, level with the pegs).
                al = (sel - h) @ u
                sel_d = sel[(al <= plus + 10) & (al >= -minus - 10)]
                if len(sel_d) == 0:
                    sel_d = sel
            yy = np.clip(sel_d[:, 1].astype(int), 0, DUMMY.shape[0] - 1)
            xx = np.clip(sel_d[:, 0].astype(int), 0, DUMMY.shape[1] - 1)
            on_dummy = float(np.mean(DUMMY[yy, xx] > 0))
        obs.append({'box_h': float(height), 'on_line': on_line, 'head': head, 'loose': loose, 'u': u, 'grip_px': h, 'ext': (plus, minus), 'z': z, 'hands': hands,
                    'span': float(np.ptp(sel @ u)), 'on_dummy': on_dummy, 'far_hand': far_hand, 'edge': edge,
                    'miss_px': float(np.linalg.norm(hands[0] - h)), 'height': float(height), 'hilt_grip': hilt_grip, 'blur': blur})
        al_ = (sel - h) @ u
        obs[-1]['ext_full'] = (max(plus, float(al_.max())), max(minus, float(-al_.min())))
        # Which ends of the run the frame cuts off: a cut end's length says nothing (佐佐木 Ganryu 75-82 2026-11-18).
        def _cut(q_):
            return bool(q_[1] < 6 or q_[0] < 6 or q_[1] >= f.shape[0] - 6 or q_[0] >= f.shape[1] - 6)
        obs[-1]['cut'] = (_cut(h + u * obs[-1]['ext_full'][0]), _cut(h - u * obs[-1]['ext_full'][1]))
        if EDGE_BANDS and args.kind == 'blade':
            # Along whichever side of the grip the blade runs (M6 0-14: the grip was found at the run's end, the blade all on -u).
            pl_, mi_ = obs[-1]['ext_full']
            obs[-1]['band'] = band_obs(f, h, u, pl_, height) if pl_ >= mi_ else band_obs(f, h, -u, mi_, height)
        obs[-1]['tipc'] = tip_counts(f, obs[-1], height)

    # Not for a painted gun (flowhmr_prop_colors.json shaft; B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第十二段): its paint
    # is brighter than skin by design (伊達 DashKY's green pistol, every frame 0.21 and held upside down); the colour finds it.
    if args.kind == 'gun' and not PROP_COLORS:
        # Against the clip's own gun length: a run far shorter than it and not clearly darker than skin is a forearm in
        # shadow (雜賀 Critical3 from frame 114, V 160 against skin 190, half the gun's length; the gun has left the hands).
        full = [o['span_px'] for o in obs if o and o['run_v'] < 0.75 * o['skin_v'] and not o.get('pointed')]
        if full:
            med = float(np.median(full))
            for o in obs:
                if o and not o.get('pointed') and o['span_px'] < 0.6 * med and o['run_v'] >= 0.75 * o['skin_v']:
                    o['conf_mul'] *= 0.3
    # The tip's length on the picture's scale: at least the prior, more where the video shows it longer.
    fx = K[0, 0]
    # Foreshortening from the whole visible run (both sides of the hand): an axe's thick head drops out of the thin line, so
    # one side alone under-reads; the whole run does not depend on which end is the tip (Murakami idle 2026-11-16).
    # Not the frames read from the guard of a painted blade (above): the clip's length stays what the old readings set,
    # so the frames they measured keep their lean.
    seen = [max(o['ext'][0] + o['ext'][1], o['span']) * o['z'] / fx for o in obs if o and not o.get('hilt_grip')]
    # The clip's own longest showing (90th percentile) is the prop lying across the picture; the prior only floors it, or a
    # prop the video shows shorter than the prior (an axe whose thick head drops out of the thin line) reads as pointing at
    # the camera in every frame (Murakami idle 2026-11-16).
    # The median, with room: a run within 0.8 of it lies across the picture (an occasional long false line, a forearm,
    # must not make every other frame read as pointing at the camera).
    # A short blade's floor from its own length (against a 1.7 m person), not a katana's prior.
    prior_m = 1.7 * args.length_frac if SHORT else TIP_PRIOR + BUTT_PRIOR
    tip_m = args.tip_m or max(0.6 * prior_m, 0.8 * float(np.median(seen)) if seen else prior_m)
    # Only a hanging pistol (PISTOL_HANG, 巡檢 2026-11-24): on 伊達's side-on R set the clip's own length moved GunIdleG2F's
    # frame 108 to 10.4 degrees (delivered 37/37 before), and on 濃姬 the short length read the short frames as aimed at the
    # camera (IdleN2 jerk 15 -> 33 degrees); those keep the blade prior.
    if PISTOL and not args.tip_m and PISTOL_HANG[0]:
        # A pistol's own length (巡檢 2026-11-24, katana2h): not a katana's prior (0.6 m floor, its length_frac 0.32 just over
        # SHORT_FRAC). 伊達's gun set shows it side-on at 0.26-0.31 m; against 0.6 m every frame read 50-60 degrees off the
        # picture, and IdleK2's hanging pistol (0.22 m) leaned toward the camera. The clip's own longest showing (90th
        # percentile) is the pistol across the picture; one never shown near its length (under PISTOL_LEN_MIN of the
        # set length) takes the set length (1.7 m x length_frac).
        set_m = 1.7 * args.length_frac
        own_m = float(np.percentile(seen, 90)) if seen else 0.0
        tip_m = own_m if own_m >= PISTOL_LEN_MIN * set_m else set_m
        PISTOL_LEN[0] = (own_m, set_m, tip_m)
    if AXE_HEAD and seen and not args.tip_m:
        # The glove-to-seam run is half the axe, far under the haft prior: the clip's own showings set it.
        tip_m = 0.8 * float(np.median(seen))
    # A spear lies across the picture in a good share of any clip, and its pale or hand-covered stretches drop out of the
    # line far more often than a false line runs longer than it: the clip's long showings, against the person's height on
    # the picture (no depth involved), are its full length (真田 Idle read 1.2 m from the prior and leaned every frame 50
    # degrees off the picture).
    rel_full = None
    if args.kind == 'spear':
        rels = [max(o['ext'][0] + o['ext'][1], o['span']) / max(1.0, o['box_h']) for o in obs if o]
        rel_full = float(np.percentile(rels, 85)) if rels else None


    def plane_basis(o, i):
        # a: in the picture plane at the hand's depth along +u; b: along the view ray through the hand (away from camera).
        # The view ray through the grip as the picture shows it: FlowHMR's wrist lands up to ~100 px off on the picture,
        # and a ray through it left the axis off the picture's line (伊達 Move read 45 degrees toward the camera).
        p1 = np.array([(o['grip_px'][0] - K[0, 2]) / fx, (o['grip_px'][1] - K[1, 2]) / K[1, 1], 1.0])
        b = p1 / np.linalg.norm(p1)
        q = o['grip_px'] + 40 * o['u']
        p2 = np.array([(q[0] - K[0, 2]) / fx, (q[1] - K[1, 2]) / K[1, 1], 1.0])
        n = np.cross(p1, p2)
        a = np.cross(n, b)
        a /= np.linalg.norm(a)
        if np.dot(a[:2], o['u']) < 0:
            a = -a
        return a, b


    r_cam, _ = camera(CAM)
    LEAN_GRID = [math.radians(x) for x in range(-80, 81, 10)]
    cands, unary, tips2d = [], [], []
    for i, o in enumerate(obs):
        if o is None:
            tips2d.append([])
            cands.append([])
            unary.append([])
            continue
        a, b = plane_basis(o, i)
        T = torso(J[i])
        arm_s = None
        if args.gun_follow_arm and args.kind == 'gun':
            # How far the gripping forearm runs along the view ray (away from the camera): a fist's barrel runs down it,
            # and the picture shows only the part across (GUN_FOLLOW_ARM).
            fa_ = r_cam @ (J[i, GRIP_J] - J[i, GRIP_ELBOW])
            if float(np.linalg.norm(fa_)) > 1e-6:
                arm_s = float(np.dot(fa_, b)) / float(np.linalg.norm(fa_))
        rows, costs, t2 = [], [], []
        # Both fists on a spear (the free hand on its line on the picture, the wrists apart): the spear runs along the
        # captured wrists, so it leans toward or away from the camera as their line does (長槍 session 2026-11-18: 本多
        # Attack3 83-92, a two-handed downward thrust side-on, read 44-46 degrees toward the camera from a stretch the
        # hands cover while the wrists lean 8-13; the game's spear leaned with it and the left hand counted as let go).
        hand_lean = None
        if args.kind == 'spear':
            lh_ = o['hands'][1] - o['grip_px']
            perp_ = abs(float(np.dot(lh_, (-o['u'][1], o['u'][0]))))
            hw_ = to_cam(CAM, J[i, [GRIP_J, FREE_J]])
            hd_ = hw_[1] - hw_[0]
            ha_, hb_ = float(np.dot(hd_, a)), float(np.dot(hd_, b))
            if perp_ < 0.05 * o['box_h'] and math.hypot(ha_, hb_) > 0.2 and abs(ha_) > 0.05:
                hand_lean = math.atan2(hb_ * math.copysign(1.0, ha_), abs(ha_))
                # Only wrists lying near the picture plane: their depth decides no more than that the spear lies across
                # the picture too (a steeper wrist line from FlowHMR's depth turned 本多 Rouse / 真田 Cast end over end).
                if abs(hand_lean) > math.radians(20):
                    hand_lean = None
        for side in (1, -1):
            e_tip, e_butt = o['ext'] if side == 1 else o['ext'][::-1]
            # The whole line's length, not the runs out from the grip (a grip read off the line made those 0 and the prop
            # point straight at the camera).
            c = min(1.0, max(e_tip + e_butt, o['span']) * o['z'] / (fx * tip_m))
            if o.get('edge'):
                # Read across the dummy, the blade's run ends where a peg or the post hides it (佐佐木 Attack's thrust
                # 2026-11-17): its shortness is no evidence of a lean toward or away from the camera.
                c = max(c, 0.75)
            if rel_full:
                c = min(1.0, max(e_tip + e_butt, o['span']) / max(1.0, o['box_h']) / rel_full)
            if i in MARK_LEAN:
                c = max(0.01, math.cos(MARK_LEAN[i]))
            # The lean toward or away from the camera on a grid (2026-11-17): the length on the picture is only soft
            # evidence. A prop can show shorter than it leans (a hand or a leg hides part of it: 伊達 Move read 50
            # degrees toward the camera while the video held it level), never longer; and a small pull toward the picture
            # plane where nothing else decides.
            for phi in LEAN_GRID:
                cp = math.cos(phi)
                d_cam = side * cp * a + math.sin(phi) * b
                d = r_cam.T @ d_cam                       # camera -> FlowHMR world
                cost = (4.0 * (c - cp) ** 2 if cp < c else 0.8 * (cp - c) ** 2) + 0.3 * math.sin(phi) ** 2
                if i in MARK_LEAN:
                    cost += 40.0 * (phi - MARK_LEAN[i]) ** 2
                if arm_s is not None:
                    # Toward or away from the camera as the forearm is, not as the shortness alone would take it.
                    cost += 4.0 * (math.sin(phi) - arm_s) ** 2
                # The longer visible side is the tip, unless the prop is foreshortened (then the hidden side may be).
                short = (e_tip + e_butt) * o['z'] / fx < 0.3 * tip_m
                # Fists held below the neck, the blade foreshortened: a middle guard (chudan), the tip at the opponent, so
                # at the camera, not hidden behind the body (淺井 Attack3 2026-11-17: frames 32-38 read pointing back and
                # down, then turned 90 degrees in two frames when the blade rose into view). Overhead the rule below holds.
                guard_front = short and args.kind == 'blade' and J[i, GRIP_J][1] < J[i, NECK][1] - 0.05
                # One end of a blade's run cut off by the frame, the other in the picture: the hilt is in the fists, so in
                # the picture; the cut end is the tip, and the visible lengths decide nothing (佐佐木 Ganryu 75-82
                # 2026-11-18: held upright out of the top of the picture, the run down the fists and forearm read longer).
                # Only where more than a hilt shows on the cut side: fists at the edge of the picture have the hilt's end
                # cut off (伊達 Tanegashima 55-57 2026-11-18: 0.08-0.13 m past the fists at the top edge, the blade down).
                cut_t, cut_b = (o.get('cut') or (False, False)) if side == 1 else (o.get('cut') or (False, False))[::-1]
                # And the run on both sides of the grip: a run from the fists to the edge alone does not tell which way the
                # blade goes (伊達 Attack 42: 0.16 m up to the top edge, nothing past the fists, the blade out of the line).
                cut_run = (e_tip if cut_t else e_butt) * o['z'] / fx
                free_run = (e_butt if cut_t else e_tip) * o['z'] / fx
                if args.kind == 'blade' and cut_t != cut_b and cut_run >= 0.15 and free_run >= 0.05:
                    if cut_b:
                        cost += 3.0
                elif short and args.kind == 'blade' and not guard_front:
                    # Pointed at the camera: only the hilt shows below the fists (Asai idle), the blade is the hidden side.
                    if e_tip > e_butt:
                        cost += 1.5
                elif e_tip < e_butt:
                    # The fists sit on the hilt: past them one side runs a short hilt, the other the whole blade. Where the
                    # grip is found on the line and one side is far the longer, that side is the tip (佐佐木 Attack
                    # 2026-11-17: the turn between neighbouring frames outvoted a 367 px against 0 px reading).
                    w_ = 4.0 if o['on_line'] and e_butt > 2.5 * e_tip + 40 else 2.0
                    if args.kind == 'spear':
                        # A spear is held anywhere along it (本多 Attack holds it a hand behind the head): only a lean.
                        w_ = 0.15
                    cost += w_ * min(1.0, (e_butt - e_tip) / 40.0)
                if args.kind == 'blade':
                    # The hilt is in the hands: the end of the run nearer the hands' midpoint is the butt, the farther the
                    # tip (佐佐木 Attack 2026-11-17: the grip read at the elbow or the face, both sides came out alike and
                    # the blade pointed back at the person for frames on end).
                    hm = 0.5 * (o['hands'][0] + o['hands'][1])
                    # One hand on the hilt, the other held out free (佐佐木 DreamMist 54 2026-11-17: hands 264 px apart, the
                    # midpoint above the fist read the pommel as the tip): a grip found on the line with one side far the
                    # longer decides alone. Without that the free hand opposite the blade still helps (Hit 49-89).
                    apart = float(np.linalg.norm(o['hands'][0] - o['hands'][1])) > 0.15 * o['height']
                    end_tip = o['grip_px'] + o['u'] * side * e_tip
                    end_butt = o['grip_px'] - o['u'] * side * e_butt
                    gap_ = float(np.linalg.norm(hm - end_butt) - np.linalg.norm(hm - end_tip))
                    if gap_ > 0 and not (apart and o['on_line'] and e_tip > 2.5 * e_butt + 40):
                        cost += 2.0 * min(1.0, gap_ / (0.15 * o["height"]))
                    # The left hand holds the hilt below the right one: on the butt side.
                    lh = o['hands'][1] - o['grip_px']
                    gap = np.dot(lh, o['u'] * side)
                    # Only a left hand on the prop's line (both hands on the hilt), not one held out free.
                    if abs(np.dot(lh, (-o['u'][1], o['u'][0]))) < 30 and abs(gap) < 150:
                        cost += 1.0 * min(1.0, max(0.0, gap) / 25.0)
                if i in TIP_HINTS and float(np.dot(o['u'] * side, TIP_HINTS[i])) < 0:
                    cost += HINT_COST
                if tip_decided(o) and (tip_decided(o) > 0) != (side == 1):
                    # The tip's own colour at the other end (flowhmr_prop_colors.json).
                    cost += 50.0
                if hand_lean is not None:
                    # No steeper than the wrists' line and 10 degrees: only how far it leans, not which way or which end is
                    # the tip (a signed pull flipped 真田 Attack2's tip end over end), up to 2.0.
                    cost += min(2.0, 2.0 * max(0.0, abs(phi) - abs(hand_lean) - math.radians(10)) ** 2)
                if args.kind == 'spear' and not TIP_COLOR:
                    # The pointed head seen on one end (spear_heads) is the tip: weighs more than which side is longer
                    # (the hands slide anywhere along a 3 m spear).
                    hp, hm = o['head'] if side == 1 else o['head'][::-1]
                    cost += 6.0 * max(0.0, hm - hp)
                if args.kind in ('haft', 'gun') and not TIP_COLOR:
                    # A haft's head end carries the thick block; a gun's thick end is its stock, the muzzle the other way.
                    hp, hm = o['head'] if side == 1 else o['head'][::-1]
                    if hp + hm > 300:
                        cost += 3.0 * (hm if args.kind == 'haft' else hp) / (hp + hm)
                if short and (args.kind == 'gun' or guard_front):
                    # A gun seen end-on is aimed, a guarded blade points at the opponent: in front of the body.
                    cost += 1.5 * max(0.0, -np.dot(d, T[2]))
                elif short:
                    # Only the hilt shows: the blade is hidden, and behind the head or body far more often than pointed
                    # exactly at the camera (伊達 Attack 2026-11-17: raised overhead, the blade read toward the camera).
                    cost += 1.5 * max(0.0, -math.sin(phi))
                elif args.kind == 'blade' and max(J[i, GRIP_J][1], J[i, FREE_J][1]) > J[i, NECK][1] + 0.02:
                    # Fists raised over the head (jodan, a wind-up): the blade lies back over the head and shoulders, not
                    # out toward the camera (佐佐木 Critical 2026-11-17 read it pointing at the camera, then swung through
                    # the camera's axis).
                    cost += 0.6 * max(0.0, np.dot(d, T[2]))
                else:
                    # In front of the body rather than through it.
                    cost += 0.6 * max(0.0, -np.dot(d, T[2]))
                rows.append(d)
                costs.append(cost)
                t2.append((side * np.asarray(o['u'], float), c))
        tips2d.append(t2)
        cands.append(rows)
        unary.append(costs)

    # Viterbi over the frames that have a line: unary + the turn between neighbours.
    def turn_cost(th, gap):
        c_ = 2.0 * th / math.pi / max(1, gap ** 0.5)
        if args.kind == 'blade':
            # A blade swings no more than about 60 degrees a frame (33 ms) even in a fast cut: past that the tip end was
            # read on the wrong side (佐佐木 Attack 2026-11-17 flipped half a turn and back from frame to frame).
            c_ += 6.0 * max(0.0, th - math.radians(60) * gap) / math.radians(60)
        return c_

    def flip2d(ti, ci, tp, cp_, gap):
        # Where both frames show a long run of the blade (lying across the picture, not at the camera), its tip does not
        # swap ends on the picture from one frame to the next: going through the view axis to swap them is cheap in 3D
        # but not what the video shows (佐佐木 Attack 2026-11-17, frames 48-50 and 64-66).
        # A spear too (本多 Idle 2026-11-18, spear session: frame 18 swapped ends and back in three 40-degree steps through
        # the view axis, under FAST_COST's 40 degrees a frame, while the picture held the spear level at 178 degrees).
        if args.kind not in ('blade', 'spear') or gap > 2:
            return 0.0
        both = min(ci, cp_)
        if both < 0.5:
            return 0.0
        return 3.0 * (both - 0.5) / 0.5 * max(0.0, -float(np.dot(ti, tp)))
    def gun_hold(i, p, ti, tp, gap):
        # A gun lying across the picture on both frames, its line turned no more than 30 degrees between them, does not
        # swap muzzle and stock (火槍 session 2026-11-20, 雜賀 Attack2J 67-77: the muzzle's colour lost behind the left
        # fist, the run past the fist read the stock as the muzzle, 179 degrees round while the video held the gun level).
        # Only where this frame's own muzzle colour does not decide; a gun turned through the view shows a short, pointed
        # run on the way and is left to the costs above.
        if args.kind != 'gun' or gap > 2 or obs[i].get('pointed') or obs[p].get('pointed') or tip_decided(obs[i]):
            return 0.0
        if abs(float(np.dot(ti, tp))) < math.cos(math.radians(30)):
            return 0.0
        return 50.0 * max(0.0, -float(np.dot(ti, tp)))
    # A spear: past 40 degrees a frame costs (本多 Attack 2026-11-17, spear session).
    FAST_COST = 8.0 if args.kind == 'spear' else 0.0
    best_path = [None] * N
    idx = [i for i in range(N) if cands[i]]
    # The haft pass below may pin a frame to its flipped tip; the path is then run again with those frames held, so the
    # frames beside them pick their depth against the corrected tip (村上 Idle 105, 協調者 2026-11-20: it kept the depth
    # that led into 106's wrong end, 19 degrees toward the camera while the picture held the axe at 143 degrees).
    pinned = {}

    def viterbi():
        if not idx:
            return
        BIG = 1e9
        pin_cost = lambda i, j_: 0.0 if i not in pinned or j_ in pinned[i] else BIG
        score = {idx[0]: [u_ + pin_cost(idx[0], j_) for j_, u_ in enumerate(unary[idx[0]])]}
        back = {}
        for p, i in zip(idx, idx[1:]):
            gap = i - p
            sc, bk = [], []
            for d, cu, (ti, ci) in zip(cands[i], unary[i], tips2d[i]):
                opts = [score[p][j] + turn_cost(math.acos(max(-1, min(1, float(np.dot(d, dp))))), gap)
                        + flip2d(ti, ci, *tips2d[p][j], gap)
                        + gun_hold(i, p, ti, tips2d[p][j][0], gap)
                        + FAST_COST * max(0.0, math.acos(max(-1, min(1, float(np.dot(d, dp))))) - math.radians(40) * gap)
                        for j, dp in enumerate(cands[p])]
                j = int(np.argmin(opts))
                sc.append(opts[j] + cu + pin_cost(i, len(sc)))
                bk.append(j)
            score[i] = sc
            back[i] = bk
        j = int(np.argmin(score[idx[-1]]))
        for k in range(len(idx) - 1, -1, -1):
            i = idx[k]
            best_path[i] = j
            if k:
                j = back[i][j]
    viterbi()
    # An axe's head read at the haft's end for a frame or three (村上 Idle 106, 巡檢 2026-11-20: the same line on the picture
    # 180 degrees round while the video holds the axe head up-left through 102-110): a short run whose tip is opposite to
    # the frames on both sides, while those agree and the line stands still at both joins (within 10 degrees), takes the
    # flipped tip. Only such a short, bounded run; a fast swing or a long stretch is left to the pass above.
    if args.kind == 'haft' and idx:
        tipd = {i: tips2d[i][best_path[i]][0] for i in idx}
        still = math.cos(math.radians(10.0))
        pos_ = 0
        while pos_ < len(idx):
            lo_ = pos_
            if lo_ == 0:
                pos_ += 1
                continue
            a_ = idx[lo_ - 1]
            hi_ = lo_
            while hi_ < len(idx) and float(np.dot(tipd[idx[hi_]], tipd[a_])) < -still:
                hi_ += 1
            run = idx[lo_:hi_]
            if run and hi_ < len(idx) and len(run) <= 3 and idx[hi_] - a_ <= 8:
                b_ = idx[hi_]
                if float(np.dot(tipd[b_], tipd[a_])) > still:
                    for i in run:
                        flip = [j_ for j_ in range(len(cands[i])) if float(np.dot(tips2d[i][j_][0], tipd[i])) < 0]
                        if flip:
                            best_path[i] = min(flip, key=lambda j_: unary[i][j_])
                            tipd[i] = tips2d[i][best_path[i]][0]
                            pinned[i] = set(flip)
            pos_ = max(hi_, lo_ + 1)

    if pinned:
        viterbi()

    rows = []
    for i in range(N):
        if best_path[i] is None:
            rows.append(None)
            continue
        d = cands[i][best_path[i]]
        o = obs[i]
        T = torso(J[i])
        # Confidence: a clear line through the hand, not hugely foreshortened.
        total = o.get('conf_total', o['ext'][0] + o['ext'][1])
        h_px = boxes[i, 3] - boxes[i, 1]
        hand_ok = 1.0 if o['on_line'] else min(1.0, max(0.0, (0.2 * h_px - o['miss_px']) / (0.1 * h_px)))
        if args.kind == 'gun':
            # The gun's whole run stands on its own (gun_obs); FlowHMR's hand only weighs in through conf_mul.
            hand_ok = 1.0
        if args.kind == 'spear' and o['span'] >= 0.5 * h_px and o['miss_px'] < 0.3 * h_px:
            # A spear's line as long as half the person cannot be anything else; FlowHMR's hand lands 100 px off it
            # (本多 Attack): the miss says nothing about the line.
            hand_ok = 1.0
        if o.get('far_hand'):
            hand_ok = max(hand_ok, 0.7)
        # A short blade's full confidence at SHORT_SHOW of its own length on the picture, not 60 px.
        full_px = min(60.0, SHORT_SHOW * args.length_frac * h_px) if SHORT else 60.0
        conf = min(1.0, total / full_px) * (0.6 if o['loose'] else 1.0) * max(hand_ok, 0.8 if o['on_line'] else 0.0)
        if o.get('on_dummy', 0.0) > 0.5:
            conf *= 0.3
        conf *= o.get('conf_mul', 1.0)
        rows.append({'world': [round(float(c), 4) for c in d], 'torso': [round(float(c), 4) for c in T @ d],
                     'conf': round(float(conf), 3), 'gpx': [round(float(c), 1) for c in o['grip_px']]})
        if o.get('blur'):
            rows[-1]['blur'] = True
        # 使用者 2026-11-18「你的武器大小要先對上」(scripts/flowhmr_weapon_size.py): the prop's runs on the picture from the
        # grip to the tip and to the butt, in metres at the grip's depth, and whether the grip was found on the line.
        t2_ = tips2d[i][best_path[i]][0]
        e_ = o['ext'] if float(np.dot(t2_, o['u'])) >= 0 else o['ext'][::-1]
        rows[-1]['run_m'] = [round(float(e_[0]) * float(o['z']) / fx, 3), round(float(e_[1]) * float(o['z']) / fx, 3)]
        rows[-1]['grip_on_line'] = bool(o['on_line'])
        if tip_decided(o):
            # Which end is the tip came from the tip's colour on the picture (not the shape tests or a hint).
            rows[-1]['tip_how'] = 'tip_color'
        if args.kind == 'gun' and not o.get('pointed'):
            # The gun's line on the picture (flowhmr_weapon_check.py takes it where its own finder sees part of the gun).
            rows[-1]['img_deg'] = round(math.degrees(math.atan2(-o['u'][1], o['u'][0])), 2)
            rows[-1]['img_how'] = o['how2d']
    return rows, obs, tip_m, sum(1 for o in obs if o)


def track_bow():
    # A bow (使用者 2026-11-17「把武器也加入動補」; docs/character_pipeline/weapon-in-mocap.md). Its axis is the chord from the
    # lower tip to the upper tip, measured where the video shows it best:
    #   1. The limbs: moving, saturated, thin wood (the dummy stands still, the skin is paler). At draw the arrow is the
    #      straight line through the grip along the draw (wood or dark shaft, within 25 degrees of FlowHMR's wrist line);
    #      the limbs are the pixels off that line around the grip, the arm and the face along it are left out.
    #   2. The chord's direction on the picture: a parabola symmetric about the bow's middle fitted to the limbs, so a tip
    #      outside the picture (the top limb at full draw) does not tilt it the way a tip-to-tip line would.
    #   3. In 3D the axis lies in the plane of that picture line and the camera. Within it, the lean toward the camera
    #      comes from a drawn bow standing square to the arrow (the bow hand's wrist minus the string hand's, FlowHMR 3D;
    #      Li et al. CVPR 2019 model a held tool as a segment tied to the hands the same way) and from the chord's length
    #      on the picture against its longest showing; a Viterbi pass over the frames keeps the lean continuous.
    hsv_all = []
    thins = []
    cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
    frames = []
    for i in range(N):
        ok, f = cap.read()
        if not ok:
            break
        frames.append(f)
    for f in frames:
        thins.append(thin_wood(f))
    acc = np.mean([(t > 0) for t in thins[::3]], axis=0)
    static = cv2.dilate((acc >= 0.8).astype(np.uint8) * 255, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9)))
    fx_, fy_ = K[0, 0], K[1, 1]

    def pieces(i):
        f = frames[i]
        height = boxes[i, 3] - boxes[i, 1]
        hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
        head = project(CAM, J[i, 15])
        hx, hy = int(head[0]), int(head[1])
        r_ = max(6, int(0.035 * height))
        face = hsv[max(0, hy - r_):hy + r_, max(0, hx - r_):hx + r_, 1]
        sat_min = min(110.0, float(np.median(face)) + 15.0) if face.size else 100.0
        t = cv2.bitwise_and(thins[i], cv2.bitwise_not(static))
        t[hsv[..., 1] < sat_min] = 0
        cv2.circle(t, (hx, hy), int(0.08 * height), 0, -1)
        # Around the person only (the frame's far side has nothing of theirs).
        x0, y0, x1, y1 = boxes[i]
        m = np.zeros_like(t)
        m[:int(y1), max(0, int(x0 - 0.5 * height)):int(x1 + 0.5 * height)] = 255
        t = cv2.bitwise_and(t, m)
        hands = project(CAM, J[i, [GRIP_J, FREE_J]])
        # The arrow.
        g_ = cv2.cvtColor(f, cv2.COLOR_BGR2GRAY)
        dark = ((g_ < 110) & (hsv[..., 1] < 120)).astype(np.uint8) * 255
        dfat = cv2.dilate(cv2.morphologyEx(dark, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9))), np.ones((7, 7), np.uint8))
        line_mask = cv2.bitwise_and(cv2.bitwise_or(t, cv2.bitwise_and(dark, cv2.bitwise_not(dfat))), cv2.bitwise_not(static))
        line_mask = cv2.bitwise_and(line_mask, m)
        segs = cv2.HoughLinesP(line_mask, 1, np.pi / 360, 50, minLineLength=int(0.15 * height), maxLineGap=25)
        wl = hands[1] - hands[0]
        wl = wl / max(1e-6, np.linalg.norm(wl))
        arrow, best = None, 0.0
        drawn3 = np.linalg.norm(J[i, GRIP_J] - J[i, FREE_J])
        if segs is not None and drawn3 > 0.35:
            for x1_, y1_, x2_, y2_ in (s_[0] for s_ in segs):
                d = np.array([x2_ - x1_, y2_ - y1_], float)
                n = np.linalg.norm(d)
                u_ = d / n
                if abs(np.dot(u_, wl)) < math.cos(math.radians(25)):
                    continue
                if n > best:
                    best, arrow = n, (np.array([x1_, y1_], float), u_)
        ys, xs = np.nonzero(t)
        pts = np.stack([xs, ys], 1).astype(float)
        if arrow is not None:
            a, u = arrow
            centre = np.array([(x0 + x1) / 2, (y0 + y1) / 2])
            if np.dot(u, centre - a) < 0:
                u = -u                                           # toward the string hand (the body)
            nrm = np.array([-u[1], u[0]])
            al, pe = (pts - a) @ u, (pts - a) @ nrm
            near = (np.abs(pe) > 0.04 * height) & (np.abs(pe) < 0.1 * height)
            if near.sum() >= 20:
                g = float(np.percentile(al[near], 20))
                keep = (np.abs(pe) > 0.04 * height) & (al > g - 0.08 * height) & (al < g + 0.3 * height)
                # The bow arm's forearm runs along the arrow just under it, on the string side of the grip.
                keep &= ~((np.abs(pe) < 0.09 * height) & (al > g + 0.03 * height))
                return pts[keep], a + u * g, u, height
        # Not drawn: the longest thin, straight-ish piece near either hand.
        mk = np.zeros(t.shape, np.uint8)
        n_, lab, stats, _ = cv2.connectedComponentsWithStats(cv2.dilate(t, np.ones((5, 5), np.uint8)), 8)
        bestk, beste = None, 0.0
        cands = []
        for k in range(1, n_):
            if stats[k, 4] < 120:
                continue
            yy, xx = np.nonzero((lab == k) & (t > 0))
            if len(xx) < 60:
                continue
            q = np.stack([xx, yy], 1).astype(float)
            dh = min(np.min(np.hypot(q[:, 0] - h[0], q[:, 1] - h[1])) for h in hands)
            if dh > 0.3 * height:
                continue
            c = q.mean(0)
            _, _, vt = np.linalg.svd(q - c, full_matrices=False)
            ext = float(np.ptp((q - c) @ vt[0]))
            if ext >= 0.15 * height and len(xx) / ext <= 12:
                cands.append((q, c, vt[0]))
                if ext > beste:
                    bestk, beste = q, ext
        if bestk is None:
            return None
        if args.bow_in_plane:
            # The bow hand covers the grip and parts the limbs into two pieces: the other limb, beyond the hand along the
            # longest piece's line, belongs to the bow too (稻姬 CastB: the upper limb alone gave half the chord).
            bc, bu = next((c, v) for q, c, v in cands if q is bestk)
            gh = min(hands, key=lambda h: np.linalg.norm(bc - h))
            side_b = float(np.dot(bc - gh, bu))
            for q, c, v in cands:
                if q is bestk or abs(float(np.dot(v, bu))) < math.cos(math.radians(35)):
                    continue
                off = c - gh
                if float(np.dot(off, bu)) * side_b >= 0 or abs(float(np.dot(off, np.array([-bu[1], bu[0]])))) > 0.12 * height:
                    continue
                bestk = np.concatenate([bestk, q])
        if args.bow_paint_chord and PROP_COLORS:
            # The painted bow's wider limb goes with the thick opening in thin_wood and was never a piece (稻姬 IdleB2: the
            # lower limb alone read 115 deg against 95 tip to tip). The paint, whole, saturated, off the head and by the
            # person, is grown onto the piece a hand's width apart; not the still mask: a bow held still all clip long (an
            # idle) is still too, and a hand's width from the piece keeps the dummy out.
            pm = cv2.morphologyEx(color_mask(f), cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
            pm[hsv[..., 1] < sat_min] = 0
            cv2.circle(pm, (hx, hy), int(0.08 * height), 0, -1)
            pm = cv2.bitwise_and(pm, m)
            nb_, bl_, bs_, _ = cv2.connectedComponentsWithStats(pm, 8)
            left = []
            for k in range(1, nb_):
                if bs_[k, cv2.CC_STAT_AREA] < 40:
                    continue
                ys_, xs_ = np.nonzero(bl_ == k)
                left.append(np.stack([xs_, ys_], 1).astype(float))
            grown = True
            while grown and left:
                grown = False
                have = bestk[::4]
                for k in range(len(left) - 1, -1, -1):
                    q = left[k][::4]
                    if float(np.min(np.linalg.norm(q[:, None, :] - have[None, :, :], axis=2))) < 0.1 * height:
                        bestk = np.concatenate([bestk, left.pop(k)]); grown = True
            bestk = np.unique(bestk, axis=0)
        return bestk, None, None, height

    def chord(pts):
        # The symmetric parabola's axis: its direction (toward the picture's top), centre and the extent along it.
        c = pts.mean(0)
        _, _, vt = np.linalg.svd(pts - c, full_matrices=False)
        th0 = math.atan2(vt[0][1], vt[0][0])

        def res(p):
            th, s0, t0, k = p
            u = np.array([math.cos(th), math.sin(th)])
            nrm = np.array([-u[1], u[0]])
            s = (pts - c) @ u
            return (pts - c) @ nrm - (t0 + k * (s - s0) ** 2)
        r = least_squares(res, [th0, 0.0, 0.0, 0.0], loss='soft_l1', f_scale=3)
        u = np.array([math.cos(r.x[0]), math.sin(r.x[0])])
        if u[1] > 0:
            u = -u
        s = (pts - c) @ u
        return u, c, float(np.ptp(s)), float(np.median(np.abs(r.fun)))

    def circle_chord(pts, grip):
        # A drawn bow bends into a near circle whose symmetry line runs through its centre and the grip (where the arrow
        # crosses it): the chord stands square to that line. A tip outside the picture does not move either point.
        keep = np.ones(len(pts), bool)
        for _ in range(4):
            q = pts[keep]
            A = np.c_[2 * q, np.ones(len(q))]
            sol, *_ = np.linalg.lstsq(A, (q ** 2).sum(1), rcond=None)
            cx, cy, cc = sol
            rad = math.sqrt(max(1e-6, cc + cx * cx + cy * cy))
            err = np.abs(np.hypot(pts[:, 0] - cx, pts[:, 1] - cy) - rad)
            keep = err < max(3.0, 2.5 * float(np.median(err[keep])))
        v = np.asarray(grip) - np.array([cx, cy])
        if np.linalg.norm(v) < 1e-6:
            return None
        v /= np.linalg.norm(v)
        u = np.array([-v[1], v[0]])
        if u[1] > 0:
            u = -u
        c = pts[keep].mean(0)
        s = (pts[keep] - grip) @ u
        return u, c, float(2 * max(abs(s.min()), abs(s.max()))), float(np.median(err[keep])), rad

    def tip_paint(i):
        # Both painted tips on the picture (B 2026-11-24, 稻姬 CritDownB: the bow aimed down 30 deg with FlowHMR's wrists
        # 35-55 deg off the arrow, the limbs read 9/91; its magenta tips show in nearly every frame): the chord is the line
        # between them. Of the tip-coloured blobs off the skin and within reach of the bow hand, the farthest pair.
        f = frames[i]
        height = boxes[i, 3] - boxes[i, 1]
        m_ = range_mask(f, TIP_COLOR_RANGES)
        n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(m_, 8)
        hue_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)[..., 0]
        gh = project(CAM, J[i, GRIP_J])
        # A tip ends a limb: the bow's own paint lies right by it (玉子 CritPowerT: her purple kimono and stockings fall in
        # the tip's 140-175 and made a 1.5 m pair of a 0.57 bow).
        shaft_ = range_mask(f, SHAFT_COLOR) > 0 if SHAFT_COLOR else None
        # 0.04 of the height: a blurred swing leaves a pale gap between the tip and its limb (稻姬 CritDownB 26-27).
        r_ = max(4, int(0.04 * height))
        ring_ = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r_ + 1, 2 * r_ + 1))
        cand = []
        for k in range(1, n_):
            if st_[k, cv2.CC_STAT_AREA] < 20:
                continue
            hk = float(np.median(hue_[lab_ == k]))
            if hk >= 170 or hk <= 10:
                continue
            if shaft_ is not None:
                x_, y_, w_, h_ = (int(v) for v in st_[k, :4])
                x0_, y0_ = max(0, x_ - r_), max(0, y_ - r_)
                blob_ = (lab_[y0_:y_ + h_ + r_, x0_:x_ + w_ + r_] == k).astype(np.uint8)
                near_ = cv2.dilate(blob_, ring_) > 0
                if int((near_ & shaft_[y0_:y_ + h_ + r_, x0_:x_ + w_ + r_]).sum()) < 3:
                    continue
            q = np.asarray(cen_[k], float)
            if np.linalg.norm(q - gh) < 0.9 * height:
                cand.append((st_[k, cv2.CC_STAT_AREA], q))
        cand = [q for _, q in sorted(cand, key=lambda x: -x[0])[:4]]
        best = None
        for a_ in range(len(cand)):
            for b_ in range(a_ + 1, len(cand)):
                d_ = float(np.linalg.norm(cand[a_] - cand[b_]))
                if d_ >= 0.45 * height and (best is None or d_ > best[0]):
                    best = (d_, cand[a_], cand[b_])
        if best is None:
            return None
        ext, p1, p2 = best
        # The bow's set length (--length-frac, the visuals length against the height): a pair more than 25% off it is
        # not this bow's tips (巡檢 2026-11-24); the frame goes back to the limbs.
        if args.length_frac and not args.bow_in_plane_all and abs(ext / (args.length_frac * height) - 1.0) > 0.25:
            return None
        u = (p2 - p1) / ext
        if u[1] > 0:
            u = -u
        c = 0.5 * (p1 + p2)
        grip = c + u * np.dot(gh - c, u)
        drawn = float(np.linalg.norm(J[i, GRIP_J] - J[i, FREE_J])) > 0.35
        # --bow-face-bend: the string side from the bend on the picture (B 2026-11-27, 玉子 Idle10T3: the hands apart made
        # every idle frame "drawn", so the string took the hanging right hand's side, 45-77 deg off the picture's). The
        # painted limbs between the tips (opened, specks under 40 px dropped): their middle sits off the tips' line on the
        # bow's back, so the string lies the other way.
        string2d = None
        if args.bow_face_bend and shaft_ is not None:
            sm_ = cv2.morphologyEx(shaft_.astype(np.uint8), cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
            nk_, lk_, sk_, _ = cv2.connectedComponentsWithStats(sm_, 8)
            keep_ = np.isin(lk_, [k for k in range(1, nk_) if sk_[k, cv2.CC_STAT_AREA] >= 40])
            ys_, xs_ = np.nonzero(keep_)
            if len(xs_):
                q_ = np.c_[xs_, ys_].astype(float) - p1
                nrm_ = np.array([-u[1], u[0]])
                t_ = (q_ @ u) / ext if np.dot(p2 - p1, u) > 0 else -(q_ @ u) / ext
                o_ = q_ @ nrm_
                band_ = (t_ > 0.3) & (t_ < 0.7) & (np.abs(o_) < 0.3 * ext)
                if band_.sum() >= 20:
                    off_ = float(np.median(o_[band_]))
                    if abs(off_) > 0.015 * height:
                        string2d = -nrm_ * math.copysign(1.0, off_)
        return {'u': u, 'tip_u': u, 'grip_px': grip, 'ext': ext, 'resid': 0.0, 'drawn': drawn, 'z': to_cam(CAM, J[i, GRIP_J])[2],
                # n: both painted tips found is a full measurement (玉子 2026-11-25: n 0 gave the frame conf 0, and where the
                # limbs measured other frames well (conf >= 0.5) every tip-paint frame was dropped and held: LowT 90/91 held).
                'string2d': string2d, 'centre_px': c, 'n': 400, 'height': height}

    obs = [None] * N
    for i in range(min(N, len(frames))):
        if args.bow_tip_paint and TIP_COLOR_RANGES:
            o_ = tip_paint(i)
            if o_ is not None:
                obs[i] = o_
                continue
        hit = pieces(i)
        if hit is None or len(hit[0]) < 80:
            continue
        pts, grip, arrow_u, height = hit
        circ = circle_chord(pts, grip) if arrow_u is not None else None
        tip_u = None
        if circ is not None and circ[4] < 2.0 * height:
            u, c, ext, resid, _ = circ
            # The tips: on each side of the arrow the limb point farthest from the grip; both inside the picture give
            # the chord itself (this bow is gripped off its middle, so the circle's square is a few degrees off).
            side = (pts - grip) @ np.array([-arrow_u[1], arrow_u[0]])
            tips = []
            for sel in (side < 0, side > 0):
                q = pts[sel]
                if len(q) < 20:
                    break
                tips.append(q[int(np.argmax(np.hypot(q[:, 0] - grip[0], q[:, 1] - grip[1])))])
            Hh, Ww = frames[i].shape[:2]
            if len(tips) == 2 and all(4 < t_[0] < Ww - 5 and 4 < t_[1] < Hh - 5 for t_ in tips):
                tip_u = tips[0] - tips[1]
                tip_u = tip_u / np.linalg.norm(tip_u)
                if tip_u[1] > 0:
                    tip_u = -tip_u
                ext = float(np.linalg.norm(tips[0] - tips[1]))
        else:
            u, c, ext, resid = chord(pts)
            # Not drawn: the tips are the bow's two farthest points; both inside the picture give the chord itself.
            _, _, vt = np.linalg.svd(pts - c, full_matrices=False)
            p1 = pts[int(np.argmin((pts - c) @ vt[0]))]
            p2 = pts[int(np.argmax(np.hypot(pts[:, 0] - p1[0], pts[:, 1] - p1[1])))]
            Hh, Ww = frames[i].shape[:2]
            if all(4 < t_[0] < Ww - 5 and 4 < t_[1] < Hh - 5 for t_ in (p1, p2)) and np.linalg.norm(p2 - p1) > 0.15 * height:
                tip_u = (p2 - p1) / np.linalg.norm(p2 - p1)
                if tip_u[1] > 0:
                    tip_u = -tip_u
                ext = float(np.linalg.norm(p2 - p1))
        if ext < 0.15 * height:
            continue
        # Not drawn: the string side on the picture from the bow's bend (使用者 2026-11-17「弓是有正面反面的」). A strung
        # bow's middle sits off its tips' line on the back, so the string lies the other way.
        string2d = None
        if arrow_u is None:
            nrm_ = np.array([-u[1], u[0]])
            s_ = (pts - c) @ u
            lo_, hi_ = np.percentile(s_, [8, 92])
            ends_ = (s_ <= lo_) | (s_ >= hi_)
            mid_ = np.abs(s_ - 0.5 * (lo_ + hi_)) < 0.12 * (hi_ - lo_)
            if ends_.sum() >= 10 and mid_.sum() >= 10:
                off_ = float(np.mean((pts[mid_] - c) @ nrm_) - np.mean((pts[ends_] - c) @ nrm_))
                if abs(off_) > 0.015 * height:
                    string2d = -nrm_ * math.copysign(1.0, off_)
        if grip is None:
            # The grip on the bow's line nearest the bow hand.
            hp = project(CAM, J[i, GRIP_J])
            grip = c + u * np.dot(hp - c, u)
        z = to_cam(CAM, J[i, GRIP_J])[2]
        if os.environ.get('OM_PROP_DEBUG_DIR') and i % 8 == 0:
            dbg = frames[i].copy()
            for x_, y_ in pts.astype(int):
                dbg[y_, x_] = (0, 0, 255)
            cv2.line(dbg, tuple((c - u * ext / 2).astype(int)), tuple((c + u * ext / 2).astype(int)), (0, 200, 0), 2)
            cv2.circle(dbg, tuple(np.asarray(grip).astype(int)), 8, (255, 0, 0), 2)
            cv2.imwrite(os.path.join(os.environ['OM_PROP_DEBUG_DIR'], f'{i:03d}.jpg'), cv2.resize(dbg, (640, 360)))
        obs[i] = {'u': u, 'tip_u': tip_u, 'grip_px': grip, 'ext': ext, 'resid': resid, 'drawn': arrow_u is not None, 'z': z, 'string2d': string2d,
                  'centre_px': c, 'n': len(pts), 'height': height}

    # Frames with both tips in the picture: how far the circle's square turns from the true chord, to correct the others.
    turns = [math.atan2(o['u'][0] * o['tip_u'][1] - o['u'][1] * o['tip_u'][0], float(np.dot(o['u'], o['tip_u'])))
             for o in obs if o and o['drawn'] and o.get('tip_u') is not None]
    turn = float(np.median(turns)) if len(turns) >= 5 else 0.0
    for o in obs:
        if not o:
            continue
        if o.get('tip_u') is not None:
            o['u'], o['how2d'] = o['tip_u'], 'tips'
        elif o['drawn']:
            c_, s_ = math.cos(turn), math.sin(turn)
            o['u'] = np.array([c_ * o['u'][0] - s_ * o['u'][1], s_ * o['u'][0] + c_ * o['u'][1]])
            o['how2d'] = 'circle'
        else:
            o['how2d'] = 'line'
    print(f'OM_PROP bow: both tips seen in {len(turns)} frames, circle-to-chord turn {math.degrees(turn):+.1f} deg')
    seen = [o['ext'] * o['z'] / fx_ for o in obs if o and o.get('how2d') != 'circle']
    if args.bow_in_plane:
        # Undrawn frames whose chord shows much shorter than the others found one limb only: their line is off the
        # chord, so they are bridged from their neighbours (conf below 0.5).
        full = [o['ext'] * o['z'] / fx_ for o in obs if o and not o['drawn']]
        full = float(np.median(full)) if full else 0.0
        for o in obs:
            if o and not o['drawn'] and o['ext'] * o['z'] / fx_ < 0.75 * full:
                o['short'] = True
    length = args.tip_m or (float(np.percentile(seen, 90)) if seen else 0.9)
    r_cam, _ = camera(CAM)
    # Per frame: the lean phi in [-90, 90] degrees within the picture plane's line (d = cos a + sin b), as costs on a grid.
    grid = np.radians(np.arange(-88, 89, 2.0))
    unary = {}
    basis = {}
    for i, o in enumerate(obs):
        if o is None:
            continue
        p1 = np.array([(o['grip_px'][0] - K[0, 2]) / fx_, (o['grip_px'][1] - K[1, 2]) / fy_, 1.0])
        b = p1 / np.linalg.norm(p1)
        q = o['grip_px'] + 40 * o['u']
        p2 = np.array([(q[0] - K[0, 2]) / fx_, (q[1] - K[1, 2]) / fy_, 1.0])
        nrm = np.cross(p1, p2)
        a = np.cross(nrm, b)
        a /= np.linalg.norm(a)
        if np.dot(a[:2], o['u']) < 0:
            a = -a
        basis[i] = (a, b)
        c_len = min(1.0, o['ext'] * o['z'] / (fx_ * length))
        # A tip outside the picture: its length on the picture says nothing of the lean.
        cost = (0.0 if o.get('how2d') == 'circle' else 1.0) * (np.cos(grid) - c_len) ** 2
        if args.bow_in_plane and not o['drawn']:
            cost = cost + 4.0 * np.sin(grid) ** 2
        if args.bow_in_plane_all:
            cost = 0.05 * cost + 12.0 * np.sin(grid) ** 2
        if o['drawn']:
            arrow = r_cam @ (J[i, GRIP_J] - J[i, FREE_J])
            arrow /= np.linalg.norm(arrow)
            d = np.cos(grid)[:, None] * a + np.sin(grid)[:, None] * b
            cost = cost + 4.0 * (d @ arrow) ** 2
        unary[i] = cost
    idx = sorted(unary)
    path = {}
    if idx:
        score = unary[idx[0]].copy()
        backs = {}
        for p_, i in zip(idx, idx[1:]):
            gap = max(1, i - p_)
            step = (grid[:, None] - grid[None, :]) ** 2 * 3.0 / gap
            tot = score[None, :] + step
            backs[i] = np.argmin(tot, axis=1)
            score = tot[np.arange(len(grid)), backs[i]] + unary[i]
        j = int(np.argmin(score))
        for k in range(len(idx) - 1, -1, -1):
            i = idx[k]
            path[i] = j
            if k:
                j = int(backs[i][j])
    rows = [None] * N
    for i in idx:
        o = obs[i]
        a, b = basis[i]
        phi = grid[path[i]]
        d_cam = math.cos(phi) * a + math.sin(phi) * b
        d = r_cam.T @ d_cam
        T = torso(J[i])
        conf = min(1.0, o['n'] / 400.0) * (1.0 if o['resid'] < 5 else 0.6) * (1.0 if o['drawn'] else 0.7)
        if o.get('short'):
            conf *= 0.5
        row = {'world': [round(float(x), 4) for x in d], 'torso': [round(float(x), 4) for x in T @ d], 'conf': round(float(conf), 3),
               'img_deg': round(math.degrees(math.atan2(-o['u'][1], o['u'][0])), 2), 'img_how': o['how2d']}
        if o['drawn'] and not (args.bow_face_bend and o.get('string2d') is not None):
            # The string side, for the bow's roll: from the grip toward the string hand, square to the axis.
            face = J[i, FREE_J] - J[i, GRIP_J]
            face = face - d * np.dot(face, d)
            if np.linalg.norm(face) > 1e-6:
                face /= np.linalg.norm(face)
                row['face_torso'] = [round(float(x), 4) for x in T @ face]
        elif o.get('string2d') is not None:
            # The bend's side on the picture, as a direction square to the axis (in the picture plane, camera x right, y down).
            face = r_cam.T @ np.array([o['string2d'][0], o['string2d'][1], 0.0])
            face = face - d * np.dot(face, d)
            if np.linalg.norm(face) > 1e-6:
                face /= np.linalg.norm(face)
                row['face_torso'] = [round(float(x), 4) for x in T @ face]
                row['face_how'] = 'bend'
        rows[i] = row
    return rows, obs, length, sum(1 for o in obs if o)


if args.kind == 'bow':
    rows, obs, tip_m, found = track_bow()
else:
    rows, obs, tip_m, found = track_line()
for r_ in rows:
    if r_:
        r_['how'] = 'measured'


def _unit(v):
    v = np.asarray(v, float)
    n = np.linalg.norm(v)
    return v / n if n > 1e-9 else v


def _slerp(a, b, t):
    # Along the great circle from unit a to unit b (the axis's quaternion slerp: the turn from a to b, a share t of it).
    a, b = _unit(a), _unit(b)
    th = math.acos(max(-1.0, min(1.0, float(np.dot(a, b)))))
    if th < 1e-6:
        return a
    if th > math.pi - 1e-3:
        return a if t < 0.5 else b
    return _unit((math.sin((1 - t) * th) * a + math.sin(t * th) * b) / math.sin(th))


# A frame whose direction is far from its neighbours' median (a wrong line for one frame) takes the median.
good = [i for i in range(N) if rows[i] and rows[i]['conf'] >= 0.5]
seen_ = {i: np.array(rows[i]['torso']) for i in good}
# Not a spear: its pass over the frames already keeps it continuous and on the hinted end, and the median of a few torso-frame
# directions while the body turns cascades frame to frame (本多 RedThunder 2026-11-17: the second half all became medians).
for i in (good if args.kind != 'spear' else []):
    nb = [np.array(rows[k]['torso']) for k in range(i - 3, i + 4) if 0 <= k < N and k != i and rows[k] and rows[k]['conf'] >= 0.5]
    if len(nb) >= 3:
        med = _unit(np.median(np.stack(nb), axis=0))
        far = float(np.dot(med, rows[i]['torso'])) < math.cos(math.radians(args.spike_deg))
        if far and args.kind == 'blade':
            # A cut swings the blade half a turn in a few frames (佐佐木 Attack 2026-11-17: from pointing back over the
            # shoulder to thrusting at the dummy in 4 frames, and the median turned the thrust round): only a spike, a
            # frame far from both nearest confident neighbours while those two agree, is a wrong line.
            pk = [k for k in good if k < i][-1:]
            nk = [k for k in good if k > i][:1]
            far = bool(pk and nk) and float(np.dot(seen_[pk[0]], seen_[nk[0]])) > math.cos(math.radians(45))                 and float(np.dot(seen_[pk[0]], seen_[i])) < math.cos(math.radians(50))                 and float(np.dot(seen_[nk[0]], seen_[i])) < math.cos(math.radians(50))
        if far:
            rows[i]['torso'] = [round(float(c), 4) for c in med]
            rows[i]['conf'] = round(rows[i]['conf'] * 0.8, 3)
            rows[i]['how'] = 'median'
# Frames without a confident measure between two confident ones turn along the great circle between them (使用者
# 2026-11-17「信心低的格子用四元數 slerp 補間」); before the first and after the last they hold the nearest at no confidence.
good = [i for i in range(N) if rows[i] and rows[i]['conf'] >= 0.5]
bridged = filled = 0
for a_, b_ in zip(good, good[1:]):
    if b_ - a_ < 2:
        continue
    da, db = rows[a_]['torso'], rows[b_]['torso']
    fa, fb = rows[a_].get('face_torso'), rows[b_].get('face_torso')
    for k in range(a_ + 1, b_):
        t_ = (k - a_) / (b_ - a_)
        row = {'world': rows[k]['world'] if rows[k] else [0.0, 0.0, 0.0],
               'torso': [round(float(c), 4) for c in _slerp(da, db, t_)],
               'conf': round((0.75 if b_ - a_ <= 15 else 0.5) * min(rows[a_]['conf'], rows[b_]['conf']), 3), 'how': 'slerp'}
        if fa and fb:
            row['face_torso'] = [round(float(c), 4) for c in _slerp(fa, fb, t_)]
        rows[k] = row
        bridged += 1
pool = good or [k for k in range(N) if rows[k]]
for i in range(N):
    if pool and (rows[i] is None or (good and (i < good[0] or i > good[-1]))):
        near = min(pool, key=lambda k: abs(k - i))
        if near != i:
            rows[i] = dict(rows[near], conf=0.0, how='held')
            filled += 1
# A katana's edge side (使用者 2026-11-17「記住武士刀是有正面反面的」): the wooden prop shows no edge, so it comes from the
# motion. A cut leads with the edge: where the blade sweeps fast, its edge turns toward where the tip is heading (the tip's
# velocity across the blade, in the torso frame); where it is still, the edge keeps its last side carried along the axis.
# Before the first sweep it faces down (below a raised blade: forward), the kamae's edge.
if args.kind == 'blade' and all(rows):
    A = [_unit(r['torso']) for r in rows]
    # A smeared blade read from its colour blob (blur_blade) gives the axis only: its sharp dip turned the sweep and the
    # edge followed it half a turn by the clip's end (佐佐木 Critical3J3 2026-11-20: face 68-176 degrees off from frame 42,
    # the right elbow bent to make up the wrist's turn). For the edge, the stretch between the measured frames around it
    # turns along the great circle between them, as before the blob was read.
    anchors = [k for k in range(N) if rows[k].get('how') == 'measured' and not rows[k].get('blur') and rows[k]['conf'] >= 0.5]
    for a_, b_ in zip(anchors, anchors[1:]):
        if any(rows[k].get('blur') for k in range(a_ + 1, b_)):
            for k in range(a_ + 1, b_):
                A[k] = _slerp(A[a_], A[b_], (k - a_) / (b_ - a_))
    def across(v, a):
        return np.asarray(v, float) - a * float(np.dot(v, a))
    e = across([0.0, -1.0, 0.0], A[0])
    if np.linalg.norm(e) < 0.3:
        e = across([0.0, 0.0, 1.0], A[0])
    e = _unit(e)
    # The painted bands (EDGE_BANDS): which one is the edge's, from the clip's cut. Where the bands' centre crosses the
    # blade 3 px a frame or more, the leading band is the edge's; 80% of those frames must agree (and 5 at least), or the
    # bands are not used for the clip. Frames whose blade run is under half the clip's median are left out. Then, per frame they are seen: the edge's side on the picture, and how far it turns
    # off the picture from the bands' width against the clip's widest (95th percentile, over the person's height).
    BAND_E = {}
    if EDGE_BANDS:
        bo = [(o or {}).get('band') if isinstance(o, dict) else None for o in obs]
        # A run far shorter than the clip's is the blade half lost (M6 30-31: in the cut's blur on the post the grip was
        # found near the tip, and the bands read on the wrong side): its bands are not used.
        runs_ = [b_['run'] for b_ in bo if b_]
        if runs_:
            run_med = float(np.median(runs_))
            bo = [b_ if b_ and b_['run'] >= 0.5 * run_med else None for b_ in bo]
        lead_a = lead_b = 0
        for k in range(1, N - 1):
            if bo[k] and bo[k - 1] and bo[k + 1]:
                mv = float((np.array(bo[k + 1]['c']) - np.array(bo[k - 1]['c'])) @ np.array(bo[k]['a_side'])) / 2.0
                if abs(mv) >= 3.0:
                    lead_a += int(mv > 0)
                    lead_b += int(mv < 0)
        tot = lead_a + lead_b
        sign_e = 1.0 if tot >= 5 and lead_a >= 0.8 * tot else (-1.0 if tot >= 5 and lead_b >= 0.8 * tot else 0.0)
        print(f'edge bands: cut frames band A leads {lead_a}, band B leads {lead_b}: '
              + ('edge is band ' + ('A' if sign_e > 0 else 'B') if sign_e else 'no agreed edge band, bands not used'))
        if sign_e:
            wn = [b_['width'] / max(b_['height'], 1.0) for b_ in bo if b_]
            wmax = float(np.percentile(wn, 95)) if wn else 1.0
            r_cb, _ = camera(CAM)
            # The width by the median of the 5 frames about it: one frame's width is noisy (M6 0-14: the edge turned 45 degrees
            # back and forth a frame on a still blade).
            wr = [b_['width'] / max(b_['height'], 1.0) if b_ else None for b_ in bo]
            for k in range(N):
                if bo[k]:
                    n2 = np.array(bo[k]['a_side']) * sign_e
                    near_ = [w_ for w_ in wr[max(0, k - 2):k + 3] if w_ is not None]
                    BAND_E[k] = (r_cb.T @ np.array([n2[0], n2[1], 0.0]), min(1.0, float(np.median(near_)) / max(wmax, 1e-6)))
    for k in range(N):
        a = A[k]
        prev = across(e, a)
        if np.linalg.norm(prev) < 1e-3:
            prev = across([0.0, -1.0, 0.0], a)
        prev = _unit(prev)
        sweep = across(A[min(N - 1, k + 1)] - A[max(0, k - 1)], a)
        n_ = float(np.linalg.norm(sweep))
        span = min(N - 1, k + 1) - max(0, k - 1)
        deg = math.degrees(n_ / max(1, span))
        w = 0.3 * min(1.0, max(0.0, (deg - 1.5) / 4.0))
        s_ = sweep / n_ if n_ > 1e-6 else sweep
        # The hand does not turn the sword over when the swing reverses (佐佐木 Attack 15-16 2026-11-18: the edge turned
        # 200 degrees in two keys as the wind-up became the cut, the game blade's roll jumped 75 degrees a frame): the edge
        # leans toward the line of the sweep, whichever way along it is nearer, no more than about 17 degrees a frame.
        if float(np.dot(s_, prev)) < 0:
            s_ = -s_
        e = _unit(prev + w * s_) if n_ > 1e-6 and w > 0 else prev
        if k in BAND_E:
            # The edge from the bands: its part on the picture square to the blade, and off the picture by the bands'
            # narrowing; toward or away from the camera is not painted, so the side nearer the edge carried so far.
            n3 = across(torso(J[k]) @ BAND_E[k][0], a)
            if np.linalg.norm(n3) > 1e-3:
                n3 = _unit(n3)
                m3 = _unit(np.cross(a, n3))
                ca = BAND_E[k][1]
                sa = math.sqrt(max(0.0, 1.0 - ca * ca))
                c1, c2 = _unit(ca * n3 + sa * m3), _unit(ca * n3 - sa * m3)
                e = c1 if float(np.dot(c1, e)) >= float(np.dot(c2, e)) else c2
                rows[k]['face_how'] = 'band'
        rows[k]['face_torso'] = [round(float(c), 4) for c in e]
# Filled rows: their world direction from the filled torso one (the torso frame is orthonormal).
for i in range(N):
    if rows[i] and rows[i].get('how') in ('slerp', 'held', 'median'):
        rows[i]['world'] = [round(float(c), 4) for c in torso(J[i]).T @ np.array(rows[i]['torso'])]
# A bow: every row gets a string side (使用者 2026-11-17「弓是有正面反面的」); one without its own takes the nearest
# measured one, made square to its axis, so the bow's roll is never left to chance.
if args.kind == 'bow':
    have = [k for k in range(N) if rows[k] and rows[k].get('face_torso') and rows[k].get('how') != 'held']
    for i in range(N):
        if not rows[i] or not have or (rows[i].get('face_torso') and rows[i].get('how') != 'held'):
            continue
        near = min(have, key=lambda k: abs(k - i))
        a_ = np.array(rows[i]['torso'])
        f_ = np.array(rows[near]['face_torso'])
        f_ = f_ - a_ * np.dot(f_, a_)
        if np.linalg.norm(f_) > 1e-6:
            rows[i]['face_torso'] = [round(float(c), 4) for c in f_ / np.linalg.norm(f_)]
            rows[i]['face_how'] = 'near'
# Blades, hafts and guns: the axis's angle on the source picture, as the bow has it, so the frame checker can take the
# source angle from here (B 2026-11-17). Drawn from the grip pixel (on the ray through it at the wrist's depth); a filled row
# keeps its how in img_how. Degrees counter-clockwise from picture right, toward the tip.
if args.kind != 'bow':
    r_c, c_c = camera(CAM)
    for i in range(N):
        if not rows[i]:
            continue
        d = np.array(rows[i]['world'])
        P = J[i, GRIP_J]
        o = obs[i]
        if o is not None and o.get('grip_px') is not None:
            z = float(to_cam(CAM, P)[2])
            g = np.asarray(o['grip_px'], float)
            P = r_c.T @ (np.array([(g[0] - K[0, 2]) / K[0, 0], (g[1] - K[1, 2]) / K[1, 1], 1.0]) * z) + c_c
        a_, b_ = project(CAM, np.stack([P, P + d * 0.3]))
        v = b_ - a_
        if float(np.linalg.norm(v)) < 1e-3:
            continue
        rows[i]['img_deg'] = round(math.degrees(math.atan2(-v[1], v[0])), 2)
        rows[i]['img_how'] = rows[i].get('how', 'measured')
# A blade also in the heading frame (right = the shoulders' line made level, up = gravity, forward): a hero whose torso
# leans unlike the person's (佐佐木 Move 2026-11-17: the chibi body leans further forward and the torso frame put the blade
# 8-9 degrees lower than the video) keeps the blade's angle to the ground this way (flowhmr_ue_retarget.py weapon_aim).
# A gun too (雜賀 Attack 2026-11-17: the torso frame put the barrel 5-9 degrees above the video's).
# A head-painted axe too (協調者 2026-11-21, 斧 Cast: the haft put on the hero's torso stood 6 degrees straighter than the
# video's, the hero's torso leaning otherwise than the person's): flowhmr_ue_retarget.py hero_aim takes a haft's heading
# where the track carries one. Axes without the head paint keep their tracks as they were.
if args.kind in ('blade', 'gun', 'spear') or AXE_HEAD:
    for i in range(N):
        if not rows[i]:
            continue
        rt = J[i, R_SH] - J[i, L_SH]
        rt = np.array([rt[0], 0.0, rt[2]])
        if np.linalg.norm(rt) < 1e-6:
            continue
        rt /= np.linalg.norm(rt)
        upw = np.array([0.0, 1.0, 0.0])
        H = np.stack([rt, upw, -np.cross(rt, upw)])
        rows[i]['heading'] = [round(float(c), 4) for c in H @ np.array(rows[i]['world'])]
        if rows[i].get('face_torso'):
            fw = torso(J[i]).T @ np.array(rows[i]['face_torso'])
            rows[i]['face_heading'] = [round(float(c), 4) for c in H @ fw]
# A gun's shot kicks the muzzle up (使用者 2026-11-16「明確擊發、有後座力」, kept by 巡檢 2026-11-17 over the frame match: the
# video itself barely recoils). The heading frame holds the barrel to the video's angle to the ground, so the synthetic
# upper-body kick (scripts/flowhmr_synth_recoil.py, om_recoil in the motion) no longer lifts it: the same kick, on the same
# curve, is laid on the barrel here. recoil_deg marks those frames for the frame check (deliberate, listed apart).
if args.kind == 'gun':
    _motion = os.path.join(ROOT, 'target', 'flowhmr', 'motions', args.name + '.npz')
    _rec = np.load(_motion)['om_recoil'] if os.path.isfile(_motion) and 'om_recoil' in np.load(_motion).files else None
    if _rec is not None and len(_rec) >= 3:
        _shots, _deg = [int(x) for x in _rec[:-2]], float(_rec[-2]) / 10.0

        def _profile(k):
            if k < 0 or k > 12:
                return 0.0
            if k <= 2:
                return k / 2
            if k <= 5:
                return 1 - (k - 2) / 3
            return -0.18 * math.sin(math.pi * (k - 5) / 7)
        for i in range(N):
            if not rows[i] or not rows[i].get('heading'):
                continue
            amt = sum(_profile(i - k) for k in _shots)
            if abs(amt) < 1e-6:
                continue
            h_ = np.array(rows[i]['heading'], float)
            flat = np.array([h_[0], 0.0, h_[2]])
            if np.linalg.norm(flat) < 1e-6:
                continue
            ax = np.cross(h_, [0.0, 1.0, 0.0])
            ax /= np.linalg.norm(ax)
            th = math.radians(_deg * amt)
            # Rodrigues about ax: toward up for a positive kick.
            r_ = h_ * math.cos(th) + np.cross(ax, h_) * math.sin(th) + ax * np.dot(ax, h_) * (1 - math.cos(th))
            rows[i]['heading'] = [round(float(c), 4) for c in r_ / np.linalg.norm(r_)]
            rows[i]['recoil_deg'] = round(_deg * amt, 2)
        print(f'OM_PROP {args.name}: recoil {_deg:g} deg at {_shots}')
if args.emit_view:
    # The view ray through the gripping wrist, camera -> FlowHMR world -> captured torso, on every row (GUN_DEPTH_GAME_ARM).
    _rc, _ = camera(CAM)
    for i in range(N):
        if rows[i]:
            _p = to_cam(CAM, J[i, GRIP_J])
            _v = torso(J[i]) @ (_rc.T @ (_p / np.linalg.norm(_p)))
            rows[i]['view_torso'] = [round(float(x), 4) for x in _v]
json.dump({'schema': 'omoba.flowhmr-prop-track.v2', 'name': args.name, 'kind': args.kind, 'frames': N,
           'grip_hand': args.grip_hand, 'camera': [round(float(c), 4) for c in CAM], 'camera_box_rms_px': round(CAM_RMS, 1),
           'spike_deg': args.spike_deg if args.spike_deg != 50.0 else None, 'camera_constrained': bool(args.constrained_camera), 'camera_level': bool(args.level_camera), 'camera_fixed': args.camera or None,
           **({'camera_auto': CAM_AUTO} if CAM_AUTO is not None else {}),
           **({'pistol_shown': args.pistol_shown} if args.pistol_shown is not None else {}),
           **({'bow_in_plane': True} if args.bow_in_plane else {}),
           **({'bow_in_plane_all': True} if args.bow_in_plane_all else {}),
           **({'gun_follow_arm': True} if args.gun_follow_arm and args.kind == 'gun' else {}),
           **({'emit_view': True} if args.emit_view else {}),
           **({'bow_paint_chord': True} if args.bow_paint_chord else {}),
           **({'bow_tip_paint': True} if args.bow_tip_paint else {}),
           **({'bow_face_bend': True} if args.bow_face_bend else {}),
           'tip_m': round(tip_m, 3), 'found': found, 'filled': filled, 'bridged': bridged,
           'axis': 'torso = the prop axis toward its tip (a bow: toward the upper tip) in the captured torso frame (right, up, forward); '
                   'world = FlowHMR world; face_torso = a bow\'s string side, a blade\'s edge side; heading, face_heading = a blade\'s axis and edge in the level heading frame (right, up, forward); how =measured|median|slerp|held',
           'rows': rows}, open(args.out, 'w', encoding='utf-8'))
if PISTOL_HANG[0]:
    print(f'OM_PROP {args.name}: warning: pistol hanging, {PISTOL_UNAIMED[0]}/{N} frames show {PISTOL_SHOWN:.3f}-0.32 of the person, read as leaning, not aimed at the camera')
if PISTOL_LEN[0]:
    print(f'OM_PROP {args.name}: warning: pistol length {PISTOL_LEN[0][2]:.3f} m (own longest showing {PISTOL_LEN[0][0]:.3f} m, set length {PISTOL_LEN[0][1]:.3f} m), not the 0.6 m blade floor')
if PISTOL_FULL[0]:
    print(f'OM_PROP {args.name}: warning: pistol seen side-on (median run {PISTOL_SEEN[0]:.3f} of the person), glove grip in {len(GLOVE_USED)}/{N} frames, aimed-at-camera bound {PISTOL_POINTED:.3f} of the person')
print(f'OM_PROP {args.name}: {args.kind} in {found}/{N} frames, slerp {bridged}, held {filled}, camera rms {CAM_RMS:.1f}px, length {tip_m:.2f} m')


if args.overlay:
    cap = cv2.VideoCapture(os.path.join(OUT, args.name + '_30fps.mp4'))
    tiles = []
    picks = np.linspace(2, N - 3, 12).astype(int)
    for i in range(N):
        ok, f = cap.read()
        if not ok or i not in picks:
            continue
        hand = J[i, GRIP_J]
        if rows[i]:
            d = np.array(rows[i]['world'])
            a_, b_ = project(CAM, np.stack([hand, hand + d * tip_m * 0.7]))
            if args.kind == 'bow':
                a_, b_ = project(CAM, np.stack([hand - d * tip_m * 0.5, hand + d * tip_m * 0.5]))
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
