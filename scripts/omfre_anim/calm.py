"""把現有動作裡某一段手腕的突跳換成平順過渡（前臂、手與它們的扭轉骨；其他骨頭不碰），輸出成 omfre 的動作檔。

python -I scripts/omfre_anim/calm.py --out <資料夾> --side r <英雄> <動作> <新名> 起-迄[,起-迄…]
起、迄兩格保留原樣，中間照這兩格的相對旋轉內插（動作先在頭尾慢下來）。起寫成 * 是開頭整段都錯：從第 0 格起用「迄」那格的手腕。
"""
import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from compare import load_answer, to_global  # noqa: E402
from export import ANIM, export  # noqa: E402
from rig import load_rig, qmul  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))


def slerp(a, b, t):
    d = float(a @ b)
    if d < 0:
        b, d = -b, -d
    if d > .9995:
        q = a + (b - a) * t
        return q / np.linalg.norm(q)
    w = np.arccos(d)
    return (np.sin((1 - t) * w) * a + np.sin(t * w) * b) / np.sin(w)


def step(q):
    """相鄰兩格最大轉幾度。"""
    d = np.abs((q[1:] * q[:-1]).sum(-1)).clip(0, 1)
    return np.degrees(2 * np.arccos(d))


def grip_curve(path, frames, fps):
    """武器在手裡怎麼轉（OmGripQX～W），每格一個四元數；沒有就回傳 None。漏帶的話武器整支方向都會不對。"""
    curves = json.load(open(path, encoding='utf-8'))['curves']
    if 'OmGripQW' not in curves:
        return None
    keys = [np.array([k[:2] for k in curves['OmGripQ' + axis]], float) for axis in 'XYZW']
    q = np.stack([np.interp(np.arange(frames) / fps, k[:, 0], k[:, 1]) for k in keys], 1)
    return q / np.linalg.norm(q, axis=1, keepdims=True)


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    a = argparse.ArgumentParser()
    a.add_argument('--out', required=True)
    a.add_argument('--side', choices='lr', default='r')
    a.add_argument('--arm', action='store_true', help='連鎖骨、上臂一起換（整條手臂在翻時）')
    a.add_argument('hero')
    a.add_argument('clip')
    a.add_argument('name')
    a.add_argument('spans')
    o = a.parse_args()
    rig = load_rig(os.path.join(ROOT, f'omfue/SourceArt/Characters/TripoV1/{o.hero}/{o.hero}.fbx'))
    f = os.path.join(ANIM, o.hero, o.clip)
    lq, lp, meta = load_answer(f + '.fbx', f + '.json', rig.names)
    fps = meta['frame_rate'][0] / meta['frame_rate'][1]
    grip = grip_curve(f + '.json', len(lq), fps)
    held = None if grip is None else grip.copy()
    new, bones = lq.copy(), [i for i, b in enumerate(rig.names) if b.endswith('_' + o.side) and (b.startswith(('hand', 'lowerarm')) or (o.arm and b.startswith(('clavicle', 'upperarm'))))]
    for span in o.spans.split(','):
        s, e = span.split('-')
        e = int(e)
        if s == '*':
            new[:e, bones] = lq[e, bones]
            if grip is not None:
                held[:e] = grip[e]
            continue
        s = int(s)
        assert 0 <= s < e < len(lq), span
        for k in range(s + 1, e):
            t = (k - s) / (e - s)
            for i in bones:
                new[k, i] = slerp(lq[s, i], lq[e, i], t * t * (3 - 2 * t))
            if grip is not None:
                held[k] = slerp(grip[s], grip[e], t * t * (3 - 2 * t))
    hand = rig.index[f'hand_{o.side}']
    (q0, p0), (q1, p1) = to_global(rig.parent, lq, lp), to_global(rig.parent, new, lp)
    moved = np.linalg.norm(p1 - p0, axis=-1).max(0)
    npz = os.path.join(o.out, 'npz', f'{o.hero}_{o.name}.npz')
    os.makedirs(os.path.dirname(npz), exist_ok=True)
    np.savez(npz, names=rig.names, parent=rig.parent, fps=fps, lq=new, lp=lp, **({} if grip is None else {'grip': held}))
    export(npz, o.hero, o.name, os.path.join(o.out, 'anim'))
    if grip is not None:
        print(f'{o.name}：武器（手加手中轉動）每格最多轉 {step(qmul(q0[:, hand], grip)).max():.0f}° → {step(qmul(q1[:, hand], held)).max():.0f}°，還超過 10° 的格', [int(k) + 1 for k in np.where(step(qmul(q1[:, hand], held)) > 10)[0]])
    print(f'{o.name}：{len(lq)} 格，手每格最多轉 {step(q0[:, hand]).max():.0f}° → {step(q1[:, hand]).max():.0f}°；手腕位移 {moved[hand]:.2f} 公分；改到的骨 {len(bones)} 根')


if __name__ == '__main__':
    main()
