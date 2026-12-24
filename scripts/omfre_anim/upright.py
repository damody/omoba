"""把現有循環動作的上半身扶正（腿、骨盆、手臂相對軀幹都不變），輸出成 omfre 的動作檔。

python -I scripts/omfre_anim/upright.py --clip animation_library_Anim_Armature_Jog_Fwd_Loop --name Om_Jog_Upright --lean 14 --out <資料夾> <英雄>…
--lean：扶正後軀幹（骨盆到脖子）平均前傾幾度；本來就更直的不動。頭另外抬 --head 度，抵銷低頭。
"""
import argparse
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from compare import load_answer, to_global  # noqa: E402
from export import ANIM, export  # noqa: E402
from rig import load_rig, qmul  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))


def tilt(v):
    return np.degrees(np.arctan2(np.hypot(v[..., 0], v[..., 1]), v[..., 2]))


def conj(q):
    return q * [-1, -1, -1, 1]


def raise_torso(rig, lq, lp, lean, head):
    """每格同一個角度，所以原本的上下起伏與扭轉都留著。回傳 (局部旋轉, 前, 後)。"""
    n = rig.index
    torso = lambda q: (lambda p: p[:, n['neck_01']] - p[:, n['pelvis']])(to_global(rig.parent, q, lp)[1])
    v = torso(lq).mean(0)
    before = float(tilt(torso(lq)).mean())
    axis = np.cross([v[0], v[1], 0], [0, 0, 1])
    axis /= np.linalg.norm(axis)

    def turned(deg):
        q = lq.copy()
        for bone, share in (('spine_01', deg / 3), ('spine_02', deg / 3), ('spine_03', deg / 3), ('neck_01', head / 2), ('head', head / 2)):
            i = n[bone] if bone in n else n['Head']
            up = to_global(rig.parent, q, lp)[0][:, rig.parent[i]]
            half = np.radians(share) / 2
            r = np.broadcast_to([*(axis * np.sin(half)), np.cos(half)], up.shape)
            q[:, i] = qmul(qmul(qmul(conj(up), r), up), q[:, i])
        return q

    lo, hi = 0.0, 60.0  # 角度和前傾單調，二分找到指定的平均前傾
    if before <= lean:
        return lq, before, before
    for _ in range(30):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if tilt(torso(turned(mid)).mean(0)) > lean else (lo, mid)
    q = turned(hi)
    return q, before, float(tilt(torso(q)).mean())


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    a = argparse.ArgumentParser()
    a.add_argument('--clip', required=True)
    a.add_argument('--name', required=True)
    a.add_argument('--lean', type=float, default=14)
    a.add_argument('--head', type=float, default=8)
    a.add_argument('--out', required=True)
    a.add_argument('heroes', nargs='+')
    o = a.parse_args()
    for h in o.heroes:
        rig = load_rig(os.path.join(ROOT, f'omfue/SourceArt/Characters/TripoV1/{h}/{h}.fbx'))
        f = os.path.join(ANIM, h, o.clip)
        lq, lp, meta = load_answer(f + '.fbx', f + '.json', rig.names)
        q, before, after = raise_torso(rig, lq, lp, o.lean, o.head)
        npz = os.path.join(o.out, 'npz', h + '.npz')
        os.makedirs(os.path.dirname(npz), exist_ok=True)
        np.savez(npz, names=rig.names, parent=rig.parent, fps=meta['frame_rate'][0] / meta['frame_rate'][1], lq=q, lp=lp)
        export(npz, h, o.name, os.path.join(o.out, 'anim'))
        print(f'{h}：前傾 {before:.1f}° → {after:.1f}°')


if __name__ == '__main__':
    main()
