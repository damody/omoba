# A bow's release appended to a FlowHMR capture that only draws (2026-11-16 巡檢：玉子原片只拉滿弓、沒放箭，使用者要的是
# 「射弓箭」). Frames up to --at stay the capture; after it the capture goes on with the string hand snapping open, the bow
# hand recoils a little, the release is held for a moment and the body eases back to the capture's first pose (the idle).
# The frame count stays the same, so the prop track (video frames) keeps lining up with the capture up to the release.
#
#   python -I scripts/flowhmr_synth_release.py --npz target/flowhmr/motions/Fh_Tamako_Attack.npz --at 48
#
# Idempotent: the npz carries om_release; the first run keeps the capture as <name>.raw.npz, and a re-inferred npz (no
# marker) replaces that copy. The strike (styles.STRIKE_FRAME) belongs on --at + 1, where the arrow leaves.
import argparse
import json
import os

import numpy as np
from scipy.spatial.transform import Rotation as R, Slerp

parser = argparse.ArgumentParser()
parser.add_argument('--npz', required=True)
parser.add_argument('--at', type=int, required=True, help='capture frame of the full draw; the release starts after it')
parser.add_argument('--release', type=int, default=6, help='frames of the snap (0.2 s at 30 fps)')
# Held 24 frames (0.8 s), past the attack's cut (2026-11-18 弓 session, 玉子 Attack 27/30/33 視角下通過: with 10 the ease back
# to the idle began at capture frame 96, inside the clip's [60, 104], and turned the bow hand 14-21 degrees while the video
# still holds the full draw). The clip ends on the release; the game blends to the idle after it.
parser.add_argument('--hold', type=int, default=24, help='frames the release pose is held')
parser.add_argument('--back', type=int, default=30, help='frames easing back to the first pose')
parser.add_argument('--hand', choices=('r', 'l'), default='r', help='the string hand')
parser.add_argument('--mirror', action='store_true',
                    help='mirror the capture left-right first (2026-11-16: Grok drew with the left hand, the game holds the '
                         'bow in hand_l; the draw hand has to be the right one)')
parser.add_argument('--force', action='store_true')
args = parser.parse_args()

BODY = [-1, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9, 12, 13, 14, 16, 17, 18, 19]
PARENTS = list(BODY)
for wrist in (20, 21):
    for _ in range(5):
        base = len(PARENTS)
        PARENTS += [wrist, base, base + 1]
FLIP = np.array([-1.0, 1.0, -1.0])   # FlowHMR's joint positions are not turned with the root (flowhmr_to_library.py)

data = dict(np.load(args.npz, allow_pickle=False))
raw = args.npz[:-4] + '.raw.npz'
# The trailing 2: the release and hold follow the capture's own body and bow arm (below); a marker without it is redone.
wanted = np.array([args.at, int(args.mirror), args.release, args.hold, args.back, 2], np.int32)
done = data.get('om_release')
if done is not None and not args.force and done.shape == wanted.shape and (done == wanted).all():
    print(f'OM_RELEASE {os.path.basename(args.npz)}: already has this release {wanted.tolist()}')
    raise SystemExit(0)
if done is not None:
    data = dict(np.load(raw, allow_pickle=False))
elif not any(k.startswith('om_') for k in data):   # keep the capture itself, not another tool's output
    np.savez(raw, **data)

poses = data['poses'].astype(np.float64)
joints = data['local_joints_positions'].astype(np.float64) * FLIP
total, n_j = poses.shape[0], poses.shape[1]
if args.mirror:
    # Mirror about the world X plane: positions negate x, rotations keep x and negate y, z (M R M), sides swap.
    swap = list(range(n_j))
    for a_, b_ in ((1, 2), (4, 5), (7, 8), (10, 11), (13, 14), (16, 17), (18, 19), (20, 21)):
        swap[a_], swap[b_] = b_, a_
    for k in range(15):
        swap[22 + k], swap[37 + k] = 37 + k, 22 + k
    poses = poses[:, swap] * np.array([1.0, -1.0, -1.0])
    joints = joints[:, swap] * np.array([-1.0, 1.0, 1.0])
    for key in ('trans', 'pelvis_world', 'smooth_root_pos'):
        if key in data:
            data[key] = data[key] * np.array([-1.0, 1.0, 1.0], data[key].dtype)
    if 'Rh' in data:
        data['Rh'] = data['Rh'] * np.array([1.0, -1.0, -1.0], data['Rh'].dtype)
    if 'foot_contacts' in data and data['foot_contacts'].shape[1] == 4:
        data['foot_contacts'] = data['foot_contacts'][:, [2, 3, 0, 1]]   # left ankle/toe, right ankle/toe
F = args.at
assert n_j == 52 and 0 < F < total - 2, 'need a 52-joint capture and a draw frame inside it'


def globals_of(pose):
    g = [None] * n_j
    for j in range(n_j):
        local = R.from_rotvec(pose[j])
        g[j] = local if PARENTS[j] < 0 else g[PARENTS[j]] * local
    return g


def fk(pose, root):
    g = globals_of(pose)
    pos = np.zeros((n_j, 3))
    pos[0] = root
    for j in range(1, n_j):
        pos[j] = pos[PARENTS[j]] + g[PARENTS[j]].apply(OFFSETS[j])
    return pos


g0 = globals_of(poses[0])
OFFSETS = [None] + [g0[PARENTS[j]].inv().apply(joints[0, j] - joints[0, PARENTS[j]]) for j in range(1, n_j)]

side = 1 if args.hand == 'r' else 0
SH, EL, WR = 16 + side, 18 + side, 20 + side            # string arm
BSH, BWR = 16 + (1 - side), 20 + (1 - side)            # bow arm
FINGERS = range(22 + 15 * side, 37 + 15 * side)


def turn_global(pose, j, delta):
    # Turn joint j (and everything below it) by a world-space rotation, keeping its parent.
    g = globals_of(pose)
    new = delta * g[j]
    pose[j] = (g[PARENTS[j]].inv() * new).as_rotvec()


def released(u, kick, at=None):
    # The capture's pose at frame at (the draw, F, by default) with the release applied by u (0..1) and the bow kick by
    # kick (0..1).
    at = F if at is None else at
    pose = poses[at].copy()
    g = globals_of(pose)
    up = g[9].apply([0.0, 1.0, 0.0])
    across = g[9].apply([1.0, 0.0, 0.0])
    p = fk(pose, joints[at, 0])
    # String arm: the elbow goes on back (about the torso's up, the way that parts the hands) and opens.
    best = None
    for sign in (1, -1):
        trial = pose.copy()
        turn_global(trial, SH, R.from_rotvec(up * sign * np.radians(20)))
        q = fk(trial, joints[at, 0])
        gap = np.linalg.norm(q[WR] - q[BWR])
        if best is None or gap > best[0]:
            best = (gap, sign)
    turn_global(pose, SH, R.from_rotvec(up * best[1] * np.radians(20) * u))
    p = fk(pose, joints[at, 0])
    upper, fore = p[EL] - p[SH], p[WR] - p[EL]
    n = np.cross(upper, fore)
    if np.linalg.norm(n) > 1e-6:
        n /= np.linalg.norm(n)
        # Opening the elbow turns the forearm toward the upper arm's line: about n that is -n.
        turn_global(pose, EL, R.from_rotvec(-n * np.radians(35) * u))
    for j in FINGERS:                                   # the fingers let the string go
        pose[j] = (R.from_rotvec(pose[j] * (1 - u))).as_rotvec()
    # Bow arm: a small dip of the bow hand.
    best = None
    for sign in (1, -1):
        trial = pose.copy()
        turn_global(trial, BSH, R.from_rotvec(across * sign * np.radians(8)))
        q = fk(trial, joints[at, 0])
        if best is None or q[BWR, 1] < best[0]:
            best = (q[BWR, 1], sign)
    turn_global(pose, BSH, R.from_rotvec(across * best[1] * np.radians(8) * kick))
    return pose


def ease_out(t):
    return 1 - (1 - t) ** 3


def smooth(t):
    return t * t * (3 - 2 * t)


# Through the release and the hold the frames are the capture's own (the body and the bow arm go on as filmed) with only
# the string hand let go, and the bow's kick fades out over the hold's first half (2026-11-18 弓 session, 玉子 Attack 27/30/33
# 視角下通過: the draw frame held still froze the bow while the video's bow went on 6 degrees by capture frame 104, and the
# kick held at 0.3 added 2.4). The ease back to the first pose starts from the capture at the hold's end.
HOLD_END = min(total - 1, F + args.release + args.hold)
base_of = lambda f: min(f, HOLD_END)
new_poses = poses.copy()
weights = np.zeros(total)                      # how far each frame has gone back to the first pose
end = released(1.0, 0.0, HOLD_END)
for f in range(F + 1, total):
    k = f - F
    if k <= args.release:
        t = k / args.release
        new_poses[f] = released(ease_out(t), np.sin(np.pi * min(1.0, 1.4 * t)) * 0.7 + 0.3 * t, f)
    else:
        b = min(1.0, max(0.0, (k - args.release - args.hold) / args.back))
        w = smooth(b)
        weights[f] = w
        if w <= 0:
            new_poses[f] = released(1.0, 0.3 * max(0.0, 1.0 - 2.0 * (k - args.release) / max(1, args.hold)), base_of(f))
        else:
            for j in range(n_j):
                s = Slerp([0, 1], R.from_rotvec([end[j], poses[0, j]]))
                new_poses[f, j] = s([w])[0].as_rotvec()

# Positions: FK of the new pose plus the capture's own offset from FK at the draw (fading to the first frame's while going
# back), so the frames meet the capture exactly at the draw.
fix_at = lambda f: joints[f] - fk(poses[f], joints[f, 0])
fix_first = joints[0] - fk(poses[0], joints[0, 0])
new_joints = joints.copy()
for key in ('trans', 'pelvis_world', 'smooth_root_pos', 'Rh', 'foot_contacts'):
    if key in data and len(data[key]) == total:
        arr = data[key].astype(np.float64).copy()
        for f in range(F + 1, total):
            arr[f] = (1 - weights[f]) * arr[base_of(f)] + weights[f] * arr[0]
        if key == 'Rh':
            arr[F + 1:] = new_poses[F + 1:, 0]
        data[key] = arr.astype(data[key].dtype)
for f in range(F + 1, total):
    w = weights[f]
    root = (1 - w) * joints[base_of(f), 0] + w * joints[0, 0]
    new_joints[f] = fk(new_poses[f], root) + (1 - w) * fix_at(base_of(f)) + w * fix_first

data['poses'] = new_poses.astype(np.float32)
data['local_joints_positions'] = (new_joints * FLIP).astype(np.float32)
data['om_release'] = wanted
# The demo flips the source video when the motion was mirrored (flowhmr_clip.lua demo), so both sides still match.
with open(args.npz[:-4] + '.synth.json', 'w', encoding='utf-8') as out:
    json.dump({'release_after': F, 'mirror': bool(args.mirror)}, out)
np.savez(args.npz, **data)
hand = new_joints[:, 20 + side]
peak = np.linalg.norm(np.diff(hand[F:F + args.release + 2], axis=0), axis=1).max() * 30
print(f'OM_RELEASE {os.path.basename(args.npz)}: release after frame {F}, string hand peak {peak * 100:.0f} cm/s, '
      f'back to the first pose by frame {min(total - 1, F + args.release + args.hold + args.back)}')
