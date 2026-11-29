# The captured forearm at one capture frame in the captured torso's frame (right, up, forward), the frame the prop track
# writes the weapon's direction in (flowhmr_prop_track.py torso()). For a borrowed second weapon held to its forearm
# (flowhmr_styles.lua OFFHAND_AIM_FOLLOW_ARM; flowhmr_clip.lua prop_aim -> flowhmr_ue_retarget.py weapon_aim; B 2026-11-29,
# 巡檢: 伊達 Critical3A's pistol taken from IdleK2's frame 12 turned 25 degrees off its forearm over the start).
# Prints: OM_FOREARM <right> <up> <forward>
import argparse
import numpy as np

ap = argparse.ArgumentParser()
ap.add_argument('--npz', required=True, help='the donor capture (motions/<clip>.npz)')
ap.add_argument('--frame', type=float, required=True, help='capture frame (30 fps)')
ap.add_argument('--hand', choices=('l', 'r'), required=True)
a = ap.parse_args()
J = np.asarray(np.load(a.npz)['local_joints_positions'], np.float64)
L_WRIST, R_WRIST, L_ELBOW, R_ELBOW, L_SH, R_SH, NECK, PELVIS = 20, 21, 18, 19, 16, 17, 12, 0
j = J[int(np.clip(round(a.frame), 0, len(J) - 1))]


def torso(j_):
    right = j_[R_SH] - j_[L_SH]
    right = right / np.linalg.norm(right)
    up = j_[NECK] - j_[PELVIS]
    up = up - right * np.dot(up, right)
    up = up / np.linalg.norm(up)
    return np.stack([right, up, -np.cross(right, up)])


w, e = (L_WRIST, L_ELBOW) if a.hand == 'l' else (R_WRIST, R_ELBOW)
f = torso(j) @ (j[w] - j[e])
f = f / np.linalg.norm(f)
print('OM_FOREARM %.5f %.5f %.5f' % tuple(f))
