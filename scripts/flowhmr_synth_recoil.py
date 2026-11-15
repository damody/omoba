# A gun's recoil laid over a FlowHMR capture at each shot (2026-11-16 巡檢：雜賀開槍只動 6 度，使用者要「明確擊發、有
# 後座力」；量到的原片上身俯仰不到 1 度、手移動 1～2 cm). At every shot frame the upper body kicks back (spine2/spine3 about
# the torso's left-right axis) and the head follows: the muzzle rises with the torso by --deg, peaks two frames after the
# shot, springs back within 0.1 s with a small dip below and settles. The tracked gun direction is torso-relative
# (flowhmr_prop_track.py), so it rises with the torso instead of fighting the kick.
#
#   python -I scripts/flowhmr_synth_recoil.py --npz target/flowhmr/motions/Fh_SaikaMagoichi_AimAttack.npz --at 66 [--at 90] --deg 12
#
# Idempotent: the npz carries om_recoil; the first run keeps the capture as <name>.raw.npz, and a re-inferred npz (no
# marker) replaces that copy.
import argparse
import os

import numpy as np
from scipy.spatial.transform import Rotation as R

parser = argparse.ArgumentParser()
parser.add_argument('--npz', required=True)
parser.add_argument('--at', type=int, action='append', required=True, help='capture frame of a shot (repeatable)')
parser.add_argument('--deg', type=float, default=12.0, help='muzzle rise at the peak, degrees')
parser.add_argument('--force', action='store_true')
args = parser.parse_args()

BODY = [-1, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9, 12, 13, 14, 16, 17, 18, 19]
PARENTS = list(BODY)
for wrist in (20, 21):
    for _ in range(5):
        base = len(PARENTS)
        PARENTS += [wrist, base, base + 1]
FLIP = np.array([-1.0, 1.0, -1.0])   # FlowHMR's joint positions are not turned with the root (flowhmr_to_library.py)
# Mostly low in the spine: the prop track's torso up is pelvis -> neck, and a kick high in the spine turned the arms 12 deg
# but that line only 4.5, so the tracked gun pulled the muzzle back down (render: 3-4 deg). The neck keeps the eye on the
# sights a little.
SHARE = {3: 0.55, 6: 0.3, 9: 0.15, 12: -0.2}
VERSION = 3

data = dict(np.load(args.npz, allow_pickle=False))
raw = args.npz[:-4] + '.raw.npz'
wanted = np.array(sorted(args.at) + [round(args.deg * 10), VERSION], np.int32)   # the shots, the size, this version
done = data.get('om_recoil')
if done is not None and not args.force and done.shape == wanted.shape and (done == wanted).all():
    print(f'OM_RECOIL {os.path.basename(args.npz)}: already has this recoil {wanted.tolist()}')
    raise SystemExit(0)
if done is not None:
    data = dict(np.load(raw, allow_pickle=False))
elif not any(k.startswith('om_') for k in data):   # keep the capture itself, not another tool's output
    np.savez(raw, **data)

poses = data['poses'].astype(np.float64)
joints = data['local_joints_positions'].astype(np.float64) * FLIP
total, n_j = poses.shape[0], poses.shape[1]
assert n_j == 52


def globals_of(pose):
    g = [None] * n_j
    for j in range(n_j):
        local = R.from_rotvec(pose[j])
        g[j] = local if PARENTS[j] < 0 else g[PARENTS[j]] * local
    return g


g0 = globals_of(poses[0])
OFFSETS = [None] + [g0[PARENTS[j]].inv().apply(joints[0, j] - joints[0, PARENTS[j]]) for j in range(1, n_j)]


def fk(pose):
    g = globals_of(pose)
    pos = np.zeros((n_j, 3))
    for j in range(1, n_j):
        pos[j] = pos[PARENTS[j]] + g[PARENTS[j]].apply(OFFSETS[j])
    return pos


def profile(k):
    # Shot at k = 0: up to the peak in 2 frames, back within 3 more (0.1 s), a small dip, settled by 12.
    if k < 0 or k > 12:
        return 0.0
    if k <= 2:
        return k / 2
    if k <= 5:
        return 1 - (k - 2) / 3
    return -0.18 * np.sin(np.pi * (k - 5) / 7)


def kick(pose, amount):
    # Turn the spine about the level axis square to the barrel (support hand minus trigger hand), the sign that lifts the
    # support hand: the muzzle end. Not the torso's own across axis: a rifle aimed off to the side lies along it, and
    # turning about it only rolled the gun (render 2026-11-16: 1-3 deg).
    if abs(amount) < 1e-6:
        return pose
    p = fk(pose)
    barrel = p[20] - p[21]
    barrel[1] = 0.0
    if np.linalg.norm(barrel) < 1e-4:
        barrel = globals_of(pose)[9].apply([0.0, 0.0, 1.0]); barrel[1] = 0.0
    across = np.cross([0.0, 1.0, 0.0], barrel / np.linalg.norm(barrel))
    across /= np.linalg.norm(across)
    best = None
    for sign in (1, -1):
        trial = pose.copy()
        q = globals_of(trial)
        trial[3] = (q[PARENTS[3]].inv() * R.from_rotvec(across * sign * 0.1) * q[3]).as_rotvec()
        lift = fk(trial)[20, 1] - p[20, 1]
        if best is None or lift > best[0]:
            best = (lift, sign)
    out = pose.copy()
    for j, share in SHARE.items():
        q = globals_of(out)
        delta = R.from_rotvec(across * best[1] * np.radians(args.deg) * amount * share)
        out[j] = (q[PARENTS[j]].inv() * delta * q[j]).as_rotvec()
    return out


new_poses = poses.copy()
new_joints = joints.copy()
touched = 0
for f in range(total):
    amount = sum(profile(f - k) for k in args.at)
    if abs(amount) < 1e-6:
        continue
    new_poses[f] = kick(poses[f], amount)
    # Positions move by exactly the FK difference, so untouched frames and the capture's own detail stay as they were.
    new_joints[f] = joints[f] + fk(new_poses[f]) - fk(poses[f])
    touched += 1

data['poses'] = new_poses.astype(np.float32)
data['local_joints_positions'] = (new_joints * FLIP).astype(np.float32)
data['om_recoil'] = wanted
np.savez(args.npz, **data)
rise = max(np.linalg.norm(new_joints[f, 21] - joints[f, 21]) for f in range(total)) * 100
print(f'OM_RECOIL {os.path.basename(args.npz)}: shots at {args.at}, {args.deg:g} deg, {touched} frames, '
      f'gun hand moves up to {rise:.1f} cm')
