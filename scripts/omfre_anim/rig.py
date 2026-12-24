"""骨架與動作的載入：FBX → 左手座標、公分、單位縮放的全域變換（四元數 x,y,z,w ＋ 位移）。"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fbx_io  # noqa: E402

FLIP = np.diag([1.0, -1.0, 1.0, 1.0])


def qmul(a, b):
    ax, ay, az, aw = np.moveaxis(np.asarray(a, float), -1, 0)
    bx, by, bz, bw = np.moveaxis(np.asarray(b, float), -1, 0)
    return np.stack([aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
                     aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz], -1)


def qinv(q):
    return np.asarray(q, float) * np.array([-1.0, -1.0, -1.0, 1.0])


def qrot(q, v):
    q, v = np.asarray(q, float), np.asarray(v, float)
    u, w = q[..., :3], q[..., 3:]
    t = 2 * np.cross(np.broadcast_to(u, np.broadcast_shapes(u.shape, v.shape)), v)
    return v + w * t + np.cross(np.broadcast_to(u, t.shape), t)


def qnorm(q):
    return q / np.linalg.norm(q, axis=-1, keepdims=True)


def qlerp(a, b, t):
    """Unreal 的 FastLerp：線性、走短邊；呼叫端自己正規化。"""
    s = np.where(np.sum(a * b, -1, keepdims=True) >= 0, 1.0, -1.0)
    return a * (s * (1 - t)) + b * t


def qbetween(a, b):
    """單位向量 a 轉到 b 的最小旋轉。"""
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    w = 1 + float(a @ b)
    if w < 1e-6:
        q = np.array([-a[2], 0, a[0], 0]) if abs(a[0]) > abs(a[1]) else np.array([0, -a[2], a[1], 0])
    else:
        q = np.append(np.cross(a, b), w)
    return q / np.linalg.norm(q)


def mat_quat(m):
    """(…,3,3) 旋轉矩陣 → 四元數（取最大的分量，數值穩定）。"""
    m = np.asarray(m, float)
    f = m.reshape(-1, 3, 3)
    k = np.empty((len(f), 4, 4))
    xx, yy, zz = f[:, 0, 0], f[:, 1, 1], f[:, 2, 2]
    k[:, 0] = np.stack([1 + xx - yy - zz, f[:, 0, 1] + f[:, 1, 0], f[:, 0, 2] + f[:, 2, 0], f[:, 2, 1] - f[:, 1, 2]], -1)
    k[:, 1] = np.stack([f[:, 0, 1] + f[:, 1, 0], 1 - xx + yy - zz, f[:, 1, 2] + f[:, 2, 1], f[:, 0, 2] - f[:, 2, 0]], -1)
    k[:, 2] = np.stack([f[:, 0, 2] + f[:, 2, 0], f[:, 1, 2] + f[:, 2, 1], 1 - xx - yy + zz, f[:, 1, 0] - f[:, 0, 1]], -1)
    k[:, 3] = np.stack([f[:, 2, 1] - f[:, 1, 2], f[:, 0, 2] - f[:, 2, 0], f[:, 1, 0] - f[:, 0, 1], 1 + xx + yy + zz], -1)
    d = np.stack([k[:, i, i] for i in range(4)], -1)
    q = k[np.arange(len(f)), np.argmax(d, -1)]
    return qnorm(q).reshape(m.shape[:-2] + (4,))


def angle(a, b):
    """兩個四元數相差幾度。"""
    d = np.abs(np.sum(qnorm(np.asarray(a, float)) * qnorm(np.asarray(b, float)), -1))
    return np.degrees(2 * np.arccos(np.clip(d, -1, 1)))


def split(m):
    """右手 4×4（可帶均勻縮放）→ 左手 (四元數, 位移)。"""
    m = FLIP @ m @ FLIP
    s = np.linalg.norm(m[..., :3, :3], axis=-2, keepdims=True)
    return mat_quat(m[..., :3, :3] / s), m[..., :3, 3].copy()


class Rig:
    """參考姿勢。names／parent 照骨頭順序；gq、gp 是全域、lq、lp 是局部（縮放都是 1，位移已乘進公分）。"""

    def __init__(self, names, parent, gq, gp):
        self.names, self.parent = list(names), list(parent)
        self.index = {n: i for i, n in enumerate(self.names)}
        self.gq, self.gp = np.asarray(gq, float), np.asarray(gp, float)
        self.lq, self.lp = to_local(self.parent, self.gq, self.gp)

    def kids(self, i):
        return [k for k, p in enumerate(self.parent) if p == i]


def to_local(parent, gq, gp):
    lq, lp = gq.copy(), gp.copy()
    for i, p in enumerate(parent):
        if p >= 0:
            inv = qinv(gq[..., p, :])
            lq[..., i, :] = qmul(inv, gq[..., i, :])
            lp[..., i, :] = qrot(inv, gp[..., i, :] - gp[..., p, :])
    return lq, lp


def to_global(parent, lq, lp):
    gq, gp = np.array(lq, float), np.array(lp, float)
    for i, p in enumerate(parent):
        if p >= 0:
            gq[..., i, :] = qmul(gq[..., p, :], lq[..., i, :])
            gp[..., i, :] = gp[..., p, :] + qrot(gq[..., p, :], lp[..., i, :])
    return gq, gp


def _up(settings):
    """檔案座標 → Z 朝上（正面 -Y），等於 Unreal 匯入時的軸向轉換。"""
    up = settings.get('UpAxis', 2)
    m = np.eye(4)
    if up == 1:
        m[:3, :3] = [[1, 0, 0], [0, 0, -1], [0, 1, 0]]
    m[:3, :3] *= float(settings.get('UnitScaleFactor', 1.0))
    return m


def _bones(scene):
    """骨頭節點：root 以下全部（檔內階層順序，父在前）。"""
    order = scene.order()
    root = next(i for i in order if scene.info[i]['name'].lower() == 'root' and scene.info[i]['type'] != 'Mesh')
    keep, out = {root}, []
    for i in order:
        if i in keep or scene.parent[i] in keep:
            if scene.info[i]['type'] == 'Mesh':
                continue
            keep.add(i)
            out.append(i)
    return out


def load_rig(path):
    s = fbx_io.Scene(path)
    ids, rest, up = _bones(s), s.rest(), _up(s.settings)
    q, p = split(np.stack([up @ rest[i] for i in ids]))
    at = {b: k for k, b in enumerate(ids)}
    return Rig([s.info[i]['name'] for i in ids], [at.get(s.parent[i], -1) for i in ids], q, p)


def load_clip(path, rig, fps=30):
    """動作在 rig 骨頭順序的全域姿勢 [格, 骨, …]，並把第 0 格的 root 對到參考姿勢（單位、朝向一起校正）。"""
    s = fbx_io.Scene(path)
    ids = {s.info[i]['name']: i for i in _bones(s)}
    curves = s.curves()
    times = np.unique(np.concatenate([a[0] for c in curves.values() for v in c.values() for a in v if a is not None]))
    step = fbx_io.TICKS / fps
    keys = int(round((times[-1] - times[0]) / step)) + 1
    grid = times[0] + np.arange(keys) * step
    local = s.sample(grid)
    glob = {}
    for i in s.order():
        p = s.parent[i]
        glob[i] = (glob[p] if p in glob else np.eye(4)) @ local[i]
    root = ids[rig.names[0]]
    raw = glob[root][0]
    ref = np.eye(4)
    ref[:3, :3] = quat_mat(rig.gq[0])
    ref[:3, 3] = rig.gp[0]
    fix = FLIP @ ref @ FLIP @ np.linalg.inv(raw)
    q, p = zip(*[split(fix @ glob[ids[n]]) for n in rig.names])
    q, p = np.stack(q, 1), np.stack(p, 1)
    # 單位：骨頭長度和參考姿勢一樣（檔案有的寫公尺、有的帶 100 倍的節點縮放）
    kids = [i for i, a in enumerate(rig.parent) if a > 0 and np.linalg.norm(rig.lp[i]) > 1]
    size = np.median([np.linalg.norm(rig.lp[i]) / np.linalg.norm(p[0, i] - p[0, rig.parent[i]]) for i in kids])
    return q, (p - rig.gp[0]) * size + rig.gp[0]


def quat_mat(q):
    e = np.eye(3)
    return np.stack([qrot(q, e[i]) for i in range(3)], -1)


def facing(rig):
    """腳踝到腳尖的水平方向，度。"""
    f = np.zeros(2)
    for i, n in enumerate(rig.names):
        if rig.parent[i] >= 0 and ('toe' in n.lower() or n.lower().startswith('ball')):
            d = (rig.gp[i] - rig.gp[rig.parent[i]])[:2]
            if np.linalg.norm(d) > 1e-4:
                f += d / np.linalg.norm(d)
    return float(np.degrees(np.arctan2(f[1], f[0]))) if np.linalg.norm(f) >= 0.1 else None
