"""倒地後武器平放在地上：只改「武器在手裡怎麼轉」，身體、手臂、手都不動（使用者驗收過的倒地也能用）。

python -I scripts/omfre_anim/lay_flat.py <英雄> <武器.fbx> <附掛.json> <來源資料夾> <片=新名> <起-迄> --out <資料夾> [--yaw 度]
起～迄這幾格把武器平順放倒：最長的一邊水平、最薄的一邊朝上，方向照迄那格原本指的方向；之後在世界裡保持不動。
"""
import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
from calm import grip_curve, slerp, step  # noqa: E402
from compare import load_answer, to_global  # noqa: E402
from export import export  # noqa: E402
from ground import fist, mat, rotator, vertices  # noqa: E402
from rig import load_rig, mat_quat, qmul  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    a = argparse.ArgumentParser()
    for n in ('hero', 'mesh', 'attachment', 'folder', 'clip', 'span'):
        a.add_argument(n)
    a.add_argument('--out', required=True)
    a.add_argument('--yaw', type=float, default=0, help='放平後再繞垂直軸轉幾度，避免壓在身體底下')
    a.add_argument('--roll', type=float, default=0, help='薄的一面不完全朝上，留一點斜')
    o = a.parse_args()
    clip, new = o.clip.split('=')
    start, end = map(int, o.span.split('-'))
    rig = load_rig(os.path.join(ROOT, f'omfue/SourceArt/Characters/TripoV1/{o.hero}/{o.hero}.fbx'))
    at = json.load(open(o.attachment, encoding='utf-8'))
    turn, centre = fist(rig, at['bone'][-1])
    v = np.unique(np.round(vertices(o.mesh) * [1, -1, 1], 2), axis=0) * at['scale']
    axes = turn @ rotator(*at['rotation_deg'])  # 武器的三個軸，手骨座標
    held = (v @ rotator(*at['rotation_deg']).T + at['translation_cm'] - [0, -7, 0]) @ turn.T
    order = np.argsort(np.ptp(v, axis=0))
    thin, long = int(order[0]), int(order[2])
    f = os.path.join(o.folder, clip)
    lq, lp, meta = load_answer(f + '.fbx', f + '.json', rig.names)
    fps = meta['frame_rate'][0] / meta['frame_rate'][1]
    grip = grip_curve(f + '.json', len(lq), fps)
    grip = np.tile([0, 0, 0, 1.], (len(lq), 1)) if grip is None else grip
    q, p = to_global(rig.parent, lq, lp)
    hand = rig.index[at['bone']]
    world = mat(q[:, hand])
    now = world @ mat(grip) @ axes
    fist_at = p[:, hand] + world @ centre

    def low(g):
        return np.einsum('nij,vj->nvi', world @ mat(g), held)[..., 2].min(1) + fist_at[:, 2]
    x = now[end][:, long] * [1, 1, 0]
    c, s = np.cos(np.radians(o.yaw)), np.sin(np.radians(o.yaw))
    x = np.array([[c, -s, 0], [s, c, 0], [0, 0, 1.]]) @ (x / np.linalg.norm(x))
    z = np.array([0, 0, 1.]) * (1 if now[end][2, thin] >= 0 else -1)
    r = np.radians(o.roll)
    side = np.cross(z, x)
    z = z * np.cos(r) + side * np.sin(r)
    goal = np.zeros((3, 3))
    goal[:, long], goal[:, thin] = x, z
    rest = 3 - long - thin
    goal[:, rest] = np.cross(goal[:, (rest + 1) % 3], goal[:, (rest + 2) % 3])
    goal = mat_quat(goal[None])[0]
    out = grip.copy()
    for k in range(start, len(lq)):
        t = min((k - start) / max(end - start, 1), 1)
        m = mat(slerp(mat_quat(now[k][None])[0], goal, t * t * (3 - 2 * t)))
        g = mat_quat((world[k].T @ m @ axes.T)[None])[0]
        out[k] = g if g @ out[k - 1] >= 0 else -g
    npz = os.path.join(o.out, 'npz', f'{o.hero}_{new}.npz')
    os.makedirs(os.path.dirname(npz), exist_ok=True)
    np.savez(npz, names=rig.names, parent=rig.parent, fps=fps, lq=lq, lp=lp, grip=out)
    export(npz, o.hero, new, os.path.join(o.out, 'anim'))
    print(f'{new}：最低 {low(grip).min():.0f} → {low(out).min():.1f} 公分，最後一格 {low(out)[-1]:.1f}、拳心離地 {fist_at[-1, 2]:.1f}；武器每格最多轉 {step(qmul(q[:, hand], grip)).max():.0f}° → {step(qmul(q[:, hand], out)).max():.0f}°')


if __name__ == '__main__':
    main()
