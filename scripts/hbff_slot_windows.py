# The game's playback windows of FlowHMR clips, after an HBFF run (B 2026-11-24, 巡檢): list only, never fails a run.
#
# The front end starts a slot at its StartSeconds (OmAnimatedUnitActor SetPosition; critical_start, cast_start in
# scripts/lua_data's visuals) and stops at its EndSeconds. Two things went unseen until cast clips started playing
# (omfue 854d32b9):
#   A. a window past the clip's end: 村上 / 兒島 CastJ5R cast_start 5.18 / 4.18 on 1.67 / 1.57 s clips, a stale value
#      from an older clip, so the cast held the last frame;
#   B. a window where nothing moves: 佐佐木 Cast 0.10-0.45 s was the start blend and the still stand before the move,
#      read in the game as a 0.3 s freeze. The wrists' mean speed relative to the pelvis in the window (the source motion
#      through the bake's retime) under a third of the median of all cast / ability windows is listed for a look.
#
#   target/flowhmr/venv/Scripts/python.exe -I scripts/hbff_slot_windows.py <rows.csv> [--ratio 0.333]
# rows.csv is OM_BODY_FACING_OUT (run_hbff.lua writes it): hero, slot, clip, start, end per sampled frame.
import argparse
import csv
import json
import os
import statistics

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(ROOT, 'target', 'flowhmr')
FPS = 30
WRISTS = (20, 21)  # SMPL-H left, right wrist in local_joints_positions

ap = argparse.ArgumentParser()
ap.add_argument('rows')
ap.add_argument('--ratio', type=float, default=1 / 3, help='list windows under this share of the median wrist speed')
a = ap.parse_args()

slots = {}
with open(a.rows, encoding='utf-8') as f:
    for r in csv.DictReader(f):
        k = (r['hero'], r['slot'])
        if k in slots or '_Fh_' not in r['clip']:
            continue
        slots[k] = ('Fh_' + r['clip'].split('_Fh_')[-1], float(r['start']), float(r['end']))

_cache = {}


def clip_data(clip):
    # The baked clip's frames and each frame's wrists relative to the pelvis (cm), through the bake's source map.
    if clip not in _cache:
        bj = os.path.join(WORK, 'baked', clip + '.json')
        npz = os.path.join(WORK, 'motions', clip + '.npz')
        if not (os.path.isfile(bj) and os.path.isfile(npz)):
            _cache[clip] = None
            return None
        j = json.load(open(bj, encoding='utf-8'))
        joints = np.load(npz, allow_pickle=True)['local_joints_positions']
        rel = joints[:, list(WRISTS)] - joints[:, :1]
        sp = j.get('speed')
        src = sp['source_frames'] if isinstance(sp, dict) and isinstance(sp.get('source_frames'), list) \
            else [j['first'] + k for k in range(j['frames'])]
        out = []
        for x in src:
            i0 = min(int(np.floor(x)), len(rel) - 1)
            i1 = min(i0 + 1, len(rel) - 1)
            w = x - i0
            out.append((1 - w) * rel[i0] + w * rel[i1])
        _cache[clip] = (np.array(out) * 100.0, j['frames'])
    return _cache[clip]


past, speeds = [], []
for (hero, slot), (clip, t0, t1) in sorted(slots.items()):
    if slot.startswith('idle'):
        continue
    d = clip_data(clip)
    if d is None:
        continue
    xs, n = d
    length = (n - 1) / FPS
    # Only the start judges: a binding with no end plays the asset's whole length, which can run past the baked json's
    # frames (淺井 Hit: end 0 read as the asset's 2.40 s against the bake's 2.20 s), not a stale window.
    if t0 > length + 1e-3:
        past.append(f'{hero:20s} {slot:28s} {clip:36s} {t0:.2f}-{t1:.2f} s, clip {length:.2f} s')
        continue
    if slot != 'cast' and not slot.startswith('ability_'):
        continue
    k0, k1 = int(round(t0 * FPS)), min(int(round(t1 * FPS)), n - 1)
    if k1 - k0 < 1:
        continue
    v = np.linalg.norm(np.diff(xs[k0:k1 + 1], axis=0), axis=2).max(axis=1) * FPS
    speeds.append((float(v.mean()), hero, slot, clip, t0, t1))

print(f'HBFF slot windows ({os.path.basename(a.rows)}): list only, not a pass / fail')
print(f'A. windows starting past the clip end: {len(past)}')
for line in past:
    print('  ' + line)
if speeds:
    med = statistics.median(s[0] for s in speeds)
    low = [s for s in speeds if s[0] < med * a.ratio]
    print(f'B. cast / ability windows with the wrists nearly still (under {a.ratio:.2f} x median {med:.1f} cm/s): {len(low)}')
    for v, hero, slot, clip, t0, t1 in sorted(low):
        print(f'  {hero:20s} {slot:28s} {clip:36s} {t0:.2f}-{t1:.2f} s  {v:.1f} cm/s')
