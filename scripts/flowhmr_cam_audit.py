# The camera each clip's prop track fitted (scripts/flowhmr_prop_track.py fit_camera): its pitch, which decides the
# advice, and for reference its height in statures above the floor (FlowHMR's own joints: the ankles' lowest is the
# floor, the head joint at 0.92 of the height) beside the range --constrained-camera clamps it to (0.45-1.15). Read-only.
#
# A fit far off the video's real camera tilts every 3D weapon direction the track lifts from the picture (斧組即夢片
# 2026-11-21, docs/character_pipeline/weapon-in-mocap.md: 小島 AttackJ pitch -50.6 on a level video, the game's axe
# 12-40 degrees off the track; with the constrained camera 2/13 -> 9/13).
# Advice by pitch alone (巡檢 2026-11-21; the height alone is no guide: the delivered 村上 Idle sits at 0.14):
#   OK         |pitch| <= 20
#   CHECK      20 < |pitch| <= 30: look at the video. Seven delivered clips fit 21-26 degrees and passed (雜賀 Critical
#              -26.4, 玉子 Idle -26.4, ...), and so do two of the axe clips that failed for it (小島 IdleJ 26.0,
#              MightyStrikeJ 23.9): pitch cannot tell them apart. A level video here: try CAM_CONSTRAINED.
#   CONSTRAIN  |pitch| > 30 (小島 AttackJ -50.6, 村上 AttackJ -36.4; no delivered clip): add the clip to
#              flowhmr_styles.lua CAM_CONSTRAINED if the video is level.
#
#   python -I scripts/flowhmr_cam_audit.py <clip> [<clip> ...] [--prop-dir DIR] [--flowhmr-dir DIR]
import argparse
import json
import math
import os

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ap = argparse.ArgumentParser()
ap.add_argument('clips', nargs='+', help='clip names, e.g. Fh_MurakamiYoshikiyo_Idle')
ap.add_argument('--prop-dir', default=os.path.join(ROOT, 'target', 'flowhmr', 'prop'), help='where <clip>.json tracks are')
ap.add_argument('--flowhmr-dir', default=os.path.join(ROOT, 'third_party', 'flowhmr', 'output'),
                help='FlowHMR output (<clip>/flowhmr_latest.npz)')
a = ap.parse_args()

LO, HI = 0.45, 1.15
CHECK_DEG, CONSTRAIN_DEG = 20.0, 30.0
bad = 0
for n in a.clips:
    try:
        track = json.load(open(os.path.join(a.prop_dir, n + '.json'), encoding='utf-8'))
        J = np.asarray(np.load(os.path.join(a.flowhmr_dir, n, 'flowhmr_latest.npz'))['local_joints_positions'], np.float64)
    except (OSError, KeyError, ValueError) as e:
        print(f'{n}: cannot read ({e})')
        bad += 1
        continue
    cam = track.get('camera')
    if not (isinstance(cam, list) and len(cam) == 5):
        print(f'{n}: track has no fitted camera')
        bad += 1
        continue
    floor = float(np.percentile(np.minimum(J[:, 7, 1], J[:, 8, 1]), 5))
    stature = (float(np.percentile(J[:, 15, 1], 95)) - floor) / 0.92
    height = (cam[3] - floor) / stature
    pitch = math.degrees(cam[1])
    advice = 'CONSTRAIN' if abs(pitch) > CONSTRAIN_DEG else 'CHECK' if abs(pitch) > CHECK_DEG else 'OK'
    clamp = 'inside' if LO <= height <= HI else 'outside'
    print(f'{n}: {advice:9s} pitch {pitch:6.1f} deg; height {height:5.2f} statures (reference: {clamp} the '
          f'--constrained-camera range {LO}-{HI}); yaw {math.degrees(cam[0]):5.1f} deg; constrained {bool(track.get("camera_constrained"))}')
raise SystemExit(1 if bad else 0)
