"""拿弓的英雄倒地後，弓在手裡鬆開、平放在身旁（只改「武器在手裡怎麼轉」的曲線，手腕不動）。

動補倒地時手腕多半還撐著，弓會直直插進地面。hero.py 的 game 對 hold="bow" 的死亡片自動套用。
"""
import numpy as np

from ground import fist, mat, rotator
from rig import load_rig, mat_quat, to_global

STEEP = 25  # 最後一格弓身和地面夾角超過幾度才處理


def flat(v):
    v = v * [1, 1, 0]
    return v / np.linalg.norm(v)


def slerp(a, b, t):
    d = float(a @ b)
    b, d = (-b, -d) if d < 0 else (b, d)
    w = np.arccos(min(d, 1))
    q = a if w < 1e-4 else (np.sin((1 - t) * w) * a + np.sin(t * w) * b) / np.sin(w)
    return q / np.linalg.norm(q)


def tilt(m):
    return np.degrees(np.arcsin(np.clip(np.abs(m[..., 2, 0]), 0, 1)))


def lay_bow(npz, fbx, attachment, span=None):
    """改寫 npz 的 grip；span＝[起, 迄] 指定在哪幾格放平（倒得快、弓會先戳進地面時用），沒給就看手的高度。回傳 (改前最後一格的傾角, 改後, 起格, 迄格)，本來就平就回傳 None。"""
    rig, z = load_rig(fbx), dict(np.load(npz))
    side = attachment['bone'][-1]
    held = fist(rig, side)[0] @ rotator(*attachment['rotation_deg'])
    q, p = to_global(rig.parent, z['lq'], z['lp'])
    n = rig.index
    hand, count = n['hand_' + side], len(q)
    grip = z['grip'] if 'grip' in z else np.tile([0, 0, 0, 1.], (count, 1))
    world = mat(q[:, hand])
    bow = world @ mat(grip) @ held  # 各欄：弓身、側面、弦的方向
    before = float(tilt(bow[-1]))
    if before <= STEEP:
        return None
    height = p[:, hand, 2]
    floor = height.min()
    start = int(np.argmax(height < floor + .6 * (height[0] - floor)))
    end = min(int(np.argmax(height < floor + 4)) + 4, count - 1)
    if span:
        start, end = span
    body = flat(p[-1, n['neck_01']] - p[-1, n['pelvis']])  # 弓和身體平行
    x = body if body @ bow[-1][:, 0] >= 0 else -body
    if abs(body @ bow[-1][:, 0]) < .1:  # 幾乎垂直時，弓的上端朝頭
        x = body if bow[-1][2, 0] > 0 else -body
    s = np.cross([0, 0, 1.], x)
    s = s if s @ bow[-1][:, 2] >= 0 else -s
    goal = mat_quat(np.stack([x, np.cross(s, x), s], 1)[None])[0]
    out = grip.copy()
    for k in range(start, count):
        t = min((k - start) / max(end - start, 1), 1)
        m = mat(slerp(mat_quat(bow[k][None])[0], goal, t * t * (3 - 2 * t)))
        g = mat_quat((world[k].T @ m @ held.T)[None])[0]
        out[k] = g if g @ out[k - 1] >= 0 else -g
    z['grip'] = out
    np.savez(npz, **z)
    return before, float(tilt((world @ mat(out) @ held)[-1])), start, end
