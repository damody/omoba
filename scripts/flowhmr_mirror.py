# A FlowHMR capture mirrored left-right (使用者 2026-11-18「雜賀跟本多的cast武器綁錯誤的手上」): Grok's actor held the weapon
# in the left hand and cast with the right, where the game mounts the weapon on hand_r. Mirrored, the video's left hand is
# the hero's right one; the rest of the pipeline already follows a mirrored motion (<name>.synth.json mirror, written here):
# flowhmr_clip.lua tracks the prop on the video's own (left) hand and flips the measured direction's right component, and
# flowhmr_weapon_check.py and the demo flip the source video so both sides still match.
#
#   python -I scripts/flowhmr_mirror.py --npz target/flowhmr/motions/Fh_HondaTadakatsu_Cast.npz
#
# Idempotent: the npz carries om_mirror; the first run keeps the capture as <name>.raw.npz. A re-inferred npz (no marker)
# is mirrored again. Not for a bow's synthetic release (flowhmr_synth_release.py --mirror does both at once).
import argparse
import json
import os

import numpy as np

parser = argparse.ArgumentParser()
parser.add_argument('--npz', required=True)
args = parser.parse_args()

data = dict(np.load(args.npz, allow_pickle=False))
if data.get('om_release') is not None:
    raise SystemExit(f'{args.npz}: has a synthetic release; use flowhmr_synth_release.py --mirror')
synth = args.npz[:-4] + '.synth.json'
if data.get('om_mirror') is not None:
    print(f'OM_MIRROR {os.path.basename(args.npz)}: already mirrored')
else:
    np.savez(args.npz[:-4] + '.raw.npz', **data)
    poses = data['poses']
    n_j = poses.shape[1]
    assert n_j == 52, 'need a 52-joint capture'
    # Mirror about the world X plane: positions negate x, rotations keep x and negate y, z (M R M), sides swap
    # (the same as flowhmr_synth_release.py --mirror).
    swap = list(range(n_j))
    for a_, b_ in ((1, 2), (4, 5), (7, 8), (10, 11), (13, 14), (16, 17), (18, 19), (20, 21)):
        swap[a_], swap[b_] = b_, a_
    for k in range(15):
        swap[22 + k], swap[37 + k] = 37 + k, 22 + k
    data['poses'] = (poses[:, swap] * np.array([1.0, -1.0, -1.0], poses.dtype)).astype(poses.dtype)
    lj = data['local_joints_positions']
    data['local_joints_positions'] = (lj[:, swap] * np.array([-1.0, 1.0, 1.0], lj.dtype)).astype(lj.dtype)
    for key in ('trans', 'pelvis_world', 'smooth_root_pos'):
        if key in data:
            data[key] = data[key] * np.array([-1.0, 1.0, 1.0], data[key].dtype)
    if 'Rh' in data:
        data['Rh'] = data['Rh'] * np.array([1.0, -1.0, -1.0], data['Rh'].dtype)
    if 'foot_contacts' in data and data['foot_contacts'].shape[1] == 4:
        data['foot_contacts'] = data['foot_contacts'][:, [2, 3, 0, 1]]   # left ankle/toe, right ankle/toe
    data['om_mirror'] = np.array([1], np.int32)
    np.savez(args.npz, **data)
    print(f'OM_MIRROR {os.path.basename(args.npz)}: mirrored left-right (capture kept as .raw.npz)')
with open(synth, 'w', encoding='utf-8') as out:
    json.dump({'mirror': True}, out)
