# Straight standing legs under a FlowHMR capture's upper body (2026-11-16 巡檢 acceptance-oichi-r8 嚴 1: Q 引導與 R 施放是
# 兩腳大開的外八深蹲，要站姿祈禱／施法). Every Grok take of 阿市 starts from the wide fighting stance, so the arms are
# right but the legs read as a horse stance. The thighs are turned to hang straight down under the hips (the root's
# heading kept, its forward tilt not passed on), the knees, ankles and toes are straightened, and the feet sit a little
# apart. The spine and arms stay the capture's. Positions move by the FK difference (flowhmr_synth_recoil.py); the
# bake's --ground puts the longer legs back on the floor.
#
#   python -I scripts/flowhmr_synth_stand.py --npz target/flowhmr/motions/Fh_Oichi_StandChain.npz [--feet-deg 4]
#
# Idempotent: the npz carries om_stand; the first run keeps the capture as <name>.raw.npz.
import argparse
import os

import numpy as np
from scipy.spatial.transform import Rotation as R

parser = argparse.ArgumentParser()
parser.add_argument('--npz', required=True)
parser.add_argument('--feet-deg', type=float, default=4.0, help='each leg out from straight down, degrees')
parser.add_argument('--force', action='store_true')
args = parser.parse_args()

BODY = [-1, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9, 12, 13, 14, 16, 17, 18, 19]
PARENTS = list(BODY)
for wrist in (20, 21):
    for _ in range(5):
        base = len(PARENTS)
        PARENTS += [wrist, base, base + 1]
FLIP = np.array([-1.0, 1.0, -1.0])
VERSION = 2

data = dict(np.load(args.npz, allow_pickle=False))
raw = args.npz[:-4] + '.raw.npz'
wanted = np.array([round(args.feet_deg * 10), VERSION], np.int32)
done = data.get('om_stand')
if done is not None and not args.force and done.shape == wanted.shape and (done == wanted).all():
    print(f'OM_STAND {os.path.basename(args.npz)}: already standing {wanted.tolist()}')
    raise SystemExit(0)
if done is not None:
    data = dict(np.load(raw, allow_pickle=False))
elif not any(k.startswith('om_') for k in data):
    np.savez(raw, **data)

poses = data['poses'].astype(np.float64)
joints = data['local_joints_positions'].astype(np.float64) * FLIP
total, n_j = poses.shape[0], poses.shape[1]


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


def heading_only(rot):
    # The root's turn about the up axis (SMPL Y), its tilt and lean dropped.
    fwd = rot.apply([0.0, 0.0, 1.0])
    return R.from_euler('y', np.arctan2(fwd[0], fwd[2]))


# The legs keep one heading for the whole take, the circular mean of the root's (version 2): following each frame's
# heading turned them with the hips, so a twisting strike crossed the feet (2026-11-16 acceptance-oichi-r10 嚴 1: 普攻
# 147-153 雙腳交叉). The feet stay planted and the hips turn over them.
def heading_angle(rot):
    fwd = rot.apply([0.0, 0.0, 1.0])
    return np.arctan2(fwd[0], fwd[2])


angles = np.array([heading_angle(R.from_rotvec(poses[f][0])) for f in range(total)])
planted = R.from_euler('y', np.arctan2(np.sin(angles).mean(), np.cos(angles).mean()))

new_poses = poses.copy()
new_joints = joints.copy()
for f in range(total):
    pose = poses[f].copy()
    root = R.from_rotvec(pose[0])
    upright = planted
    for hip, side in ((1, 1.0), (2, -1.0)):   # left hip, right hip (SMPL +X is the body's left)
        # In the rest pose the legs hang straight down: a hip whose global is the root's heading hangs that way too.
        spread = R.from_euler('z', side * np.radians(args.feet_deg))
        pose[hip] = (root.inv() * upright * spread).as_rotvec()
    for j in (4, 5, 7, 8, 10, 11):               # knees, ankles, toes straight
        pose[j] = np.zeros(3)
    new_poses[f] = pose
    new_joints[f] = joints[f] + fk(pose) - fk(poses[f])

data['poses'] = new_poses.astype(np.float32)
data['local_joints_positions'] = (new_joints * FLIP).astype(np.float32)
data['om_stand'] = wanted
np.savez(args.npz, **data)
gap = np.linalg.norm(new_joints[:, 7] - new_joints[:, 8], axis=1)
print(f'OM_STAND {os.path.basename(args.npz)}: {total} frames standing, ankles {gap.mean() * 100:.0f} cm apart')
