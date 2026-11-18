# The video's camera with physical bounds, for the weapon check's view angles and projections only
# (巡檢 2026-11-18 (A)): flowhmr_prop_track.py fits the camera to FlowHMR's person boxes alone, and 32 of 107 clips came
# out under the floor looking up (B: 本多 Attack3 21 degrees up where the video looks down on the floor). Here the
# camera's height is held to 0.45-1.15 of the person's height above the floor (FlowHMR's world is y up; the floor the
# ankles' lowest, the height the head joint's / 0.92). The prop track keeps its own camera: refitted there, 11 of the 23
# accepted clips' weapon directions moved more than 3 degrees and 3 turned end over end (伊達 Move, 佐佐木 Hit, 玉子 Idle).
#
# Same parameters as the prop track's camera ([yaw, pitch, cx, cy, cz], radians and FlowHMR metres; the optical axis'
# up part is -sin(pitch)), one file per clip:
#   python -I scripts/flowhmr_cam_constrained.py [--name Fh_X ...]   -> target/flowhmr/cam_constrained/<clip>.json
# Without --name: every clip with a prop track (target/flowhmr/prop/<clip>.json).
import argparse
import glob
import json
import math
import os

import numpy as np
from scipy.optimize import least_squares

ROOT = os.environ.get('OM_PROP_ROOT') or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ap = argparse.ArgumentParser()
ap.add_argument('--name', nargs='*', default=None)
ap.add_argument('--out-dir', default=os.path.join(ROOT, 'target', 'flowhmr', 'cam_constrained'))
a = ap.parse_args()
L_ANKLE, R_ANKLE, HEAD, PELVIS = 7, 8, 15, 0
LOW, HIGH = 0.45, 1.15


def camera(p):
    # flowhmr_prop_track.py camera(), the same.
    yaw, pitch, cx, cy, cz = p
    c, s = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    base = np.array([[-1, 0, 0], [0, -1, 0], [0, 0, 1]], float)
    ry = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
    return rx @ base @ ry, np.array([cx, cy, cz])


def fit(name):
    out = os.path.join(ROOT, 'third_party', 'flowhmr', 'output', name)
    cam = np.load(os.path.join(out, name + '_static_camera.npz'))
    J = np.asarray(np.load(os.path.join(out, 'flowhmr_latest.npz'))['local_joints_positions'], np.float64)
    boxes = np.load(os.path.join(out, name + '_bbox.npz'))['bbox']
    K = np.asarray(cam['K'][0], np.float64)
    idx = np.arange(0, len(J), 3)
    floor = float(np.percentile(np.minimum(J[:, L_ANKLE, 1], J[:, R_ANKLE, 1]), 5))
    stature = (float(np.percentile(J[:, HEAD, 1], 95)) - floor) / 0.92

    def to_cam(p, pts):
        r, c = camera(p)
        return (np.asarray(pts) - c) @ r.T

    def project(p, pts):
        x = to_cam(p, pts)
        uv = x[..., :2] / x[..., 2:3]
        return uv * np.array([K[0, 0], K[1, 1]]) + np.array([K[0, 2], K[1, 2]])

    def res(p):
        # flowhmr_prop_track.py fit_camera's residuals: the person boxes, in front of the camera, yaw held near 0.
        uv = project(p, J[idx, :22])
        r = []
        for k, i in enumerate(idx):
            u, v = uv[k, :, 0], uv[k, :, 1]
            r += [(u.min() - boxes[i, 0]) * 0.5, (u.max() - boxes[i, 2]) * 0.5, v.min() - boxes[i, 1], v.max() - boxes[i, 3]]
        r += list(200.0 * np.clip(0.5 - to_cam(p, J[idx, PELVIS])[:, 2], 0.0, None))
        r += [3.0 * math.degrees(p[0])] * len(idx)
        return np.array(r)
    lo = [-np.inf, -np.inf, -np.inf, floor + LOW * stature, -np.inf]
    hi = [np.inf, np.inf, np.inf, floor + HIGH * stature, np.inf]
    best = None
    for z in (-3.0, -5.0, -8.0):
        for yaw0 in (0.0, 0.6, -0.6):
            for y0 in (0.6, 0.9):
                s = least_squares(res, [yaw0, 0.05, 0, floor + y0 * stature, z], loss='soft_l1', f_scale=20, bounds=(lo, hi))
                if best is None or s.cost < best.cost:
                    best = s
    p = [float(x) for x in best.x]
    rms = float(np.sqrt((best.fun[:4 * len(idx)] ** 2).mean()))
    return {'schema': 'omoba.flowhmr-cam-constrained.v1', 'name': name, 'camera': p, 'camera_box_rms_px': round(rms, 2),
            'floor_y': round(floor, 4), 'stature_m': round(stature, 4), 'height_m': round(p[3] - floor, 4),
            'look_up_deg': round(-math.degrees(p[1]), 2), 'at_low_bound': p[3] - floor < LOW * stature + 0.01,
            'bounds_m': [round(LOW * stature, 4), round(HIGH * stature, 4)]}


names = a.name or sorted(os.path.basename(f)[:-5] for f in glob.glob(os.path.join(ROOT, 'target', 'flowhmr', 'prop', 'Fh_*.json')))
os.makedirs(a.out_dir, exist_ok=True)
failed = []
for n in names:
    try:
        row = fit(n)
    except Exception as e:  # a clip without FlowHMR output
        failed.append(n)
        print(f'{n}: {e}')
        continue
    with open(os.path.join(a.out_dir, n + '.json'), 'w', encoding='utf-8') as f:
        json.dump(row, f, ensure_ascii=False, indent=1)
    print(f"{n}: height {row['height_m']} m (of {row['stature_m']}), look up {row['look_up_deg']} deg, box rms {row['camera_box_rms_px']} px")
print(f'{len(names) - len(failed)} written to {a.out_dir}, {len(failed)} failed')
raise SystemExit(1 if failed else 0)
