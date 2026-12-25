"""重定向結果（run.py 的 .npz）→ omfre 的動作檔：<英雄>/<片>.fbx 與同名 .json，格式照 omfre/docs/spec/export-animation.md。

  python -I scripts/omfre_anim/export.py --rt <重定向資料夾> --out <輸出資料夾> <片>-<英雄> …

骨架取自那位英雄已匯出的任何一片（omfre/target/export/anim/<英雄>/），只換掉每根骨頭的位移與旋轉曲線。
寫完立刻用 fbx_io 讀回來，逐骨逐格和來源比，超過 0.001 度或 0.0005 公分就停。
"""
import argparse
import glob
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fbx_io  # noqa: E402
from compare import load_answer  # noqa: E402
from rig import angle, mat_quat  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
ANIM = os.path.join(ROOT, 'omfre', 'target', 'export', 'anim')


def quat_mat(q):
    x, y, z, w = np.moveaxis(q / np.linalg.norm(q, axis=-1, keepdims=True), -1, 0)
    return np.stack([np.stack([1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], -1),
                     np.stack([2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], -1),
                     np.stack([2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)], -1)], -2)


def template(hero):
    files = sorted(glob.glob(os.path.join(ANIM, hero, '*.fbx')))
    assert files, f'{hero} 沒有匯出過的動作可以取骨架：{os.path.join(ANIM, hero)}'
    return files[0]


def export(npz, hero, clip, folder):
    d = np.load(npz)
    names, fps, lq, lp = [str(n) for n in d['names']], float(d['fps']), d['lq'], d['lp']
    assert fps == round(fps), fps
    frames = len(lq) - 1
    seconds = frames / fps
    keys = np.r_[np.arange(frames + 1), frames]  # 尾端多一格，值和最後一格相同（和現有匯出一致）
    times = np.round(np.arange(frames + 2) * fbx_io.TICKS / fps).astype('<i8')
    base = template(hero)
    s = fbx_io.Scene(base)
    old = json.load(open(base[:-4] + '.json', encoding='utf-8'))
    ids = {s.info[i]['name']: i for i in s.models}
    assert set(ids) == set(names), f'骨頭不同：{sorted(set(ids) ^ set(names))}'
    stack = s.stacks()[0][0]
    layer = next(c for c, _ in s.children[stack] if s.by_id[c].name == 'AnimationLayer')
    done, scale = set(), {}
    for cn, _ in s.children[layer]:
        for dst, tag in s.links.get(cn, ()):
            if dst not in s.models:
                continue
            i = names.index(s.info[dst]['name'])
            if tag == 'Lcl Translation':
                v = lp[:, i] * [1, -1, 1]
            elif tag == 'Lcl Rotation':
                assert not s.info[dst]['pre'].any() and not s.info[dst]['post'].any() and s.info[dst]['order'] == 0
                v = fbx_io.mat_euler(quat_mat(lq[:, i] * [-1, 1, -1, 1]))
            else:  # 縮放照原本的動作：有些骨架的根骨帶 100 倍，寫成 1 整個人會縮成百分之一（W6 2026-12-25 抓到）
                axes = {a[-1]: s.by_id[c].get('KeyValueFloat').props[0] for c, a in s.children[cn]}
                one = np.array([axes[a][0] for a in 'XYZ'], float)
                assert all(np.abs(axes[a] - axes[a][0]).max() < 1e-3 * abs(axes[a][0]) for a in 'XYZ'), f'{names[i]} 的縮放會動，這裡不支援'
                scale[names[i]] = one
                v = np.repeat(one[None], frames + 1, 0)
            done.add((dst, tag))
            for cv, axis in s.children[cn]:
                c = s.by_id[cv]
                col = v[keys, 'XYZ'.index(axis[-1])]
                c.get('KeyTime').props = [times]
                c.get('KeyValueFloat').props = [col.astype('<f4')]
                c.get('KeyAttrRefCount').props = [np.array([len(keys) - 1, 1], '<i4')]
                c.get('Default').props = [float(col[0])]
    assert len(done) == 3 * len(names), f'曲線不齊：{len(done)} / {3 * len(names)}'
    top = s.top
    stop = int(times[frames])
    for p in s.by_id[stack].get('Properties70').kids:
        if p.props[0] == 'LocalStop':
            p.props[4] = stop
    take = top.get('Takes').get('Take')
    take.get('LocalTime').props, take.get('ReferenceTime').props = [0, stop], [0, int(times[-1])]
    os.makedirs(os.path.join(folder, hero), exist_ok=True)
    out = os.path.join(folder, hero, clip)
    fbx_io.write(out + '.fbx', top)

    mid = frames // 2
    q = lq / np.linalg.norm(lq, axis=-1, keepdims=True)
    flags = {b['name']: b['translation'] for b in old['check_bones']}
    old_scale = {b['name']: b['local'][7:] for b in old['check_bones']}
    curves = {}
    if 'grip' in d:
        for k, axis in enumerate('XYZW'):
            curves['OmGripQ' + axis] = [[f / fps, float(d['grip'][f, k]), 'linear', 0, 0] for f in range(frames + 1)]
    path = f'/Game/Omoba/Characters/AddedClipsV1/{hero}/{hero}_{clip}.{hero}_{clip}'
    with open(out + '.json', 'w', encoding='utf-8', newline='\n') as f:
        json.dump({'schema': 'omfre.animation.v1', 'name': clip, 'source': path, 'mesh_source': old['mesh_source'], 'seconds': seconds,
                   'frames': frames, 'frame_rate': [int(fps), 1], 'rate_scale': 1, 'interpolation': 'linear', 'additive': False,
                   'root_motion': False, 'force_root_lock': False, 'curves': curves, 'notifies': [], 'check_seconds': mid / fps,
                   'check_bones': [{'name': n, 'parent': int(d['parent'][i]), 'translation': flags[n],
                                    'local': [*map(float, lp[mid, i]), *map(float, q[mid, i]), *(old_scale[n])]} for i, n in enumerate(names)]},
                  f, ensure_ascii=False)
    bq, bp, _ = load_answer(out + '.fbx', out + '.json', names)
    err = float(angle(lq, bq).max()), float(np.abs(lp - bp).max())
    back = fbx_io.Scene(out + '.fbx')
    for i, what in back.info.items():
        for cn, tag in ((c, t) for c in back.links for d_, t in back.links[c] if d_ == i):
            if tag == 'Lcl Scaling':
                got = [back.by_id[c].get('KeyValueFloat').props[0] for c, _ in back.children[cn]]
                want = old_scale[what['name']]
                assert all(np.abs(g - w).max() < 1e-3 * abs(w) for g, w in zip(got, want)), f'{clip} 的 {what["name"]} 縮放和原動作不同，擋下'
    assert err[0] < 1e-3 and err[1] < 5e-4, f'{clip} 讀回不符：{err[0]:.5f} 度、{err[1]:.6f} 公分'
    print(f'{hero}/{clip}：{frames + 1} 格，讀回差 {err[0]:.6f} 度、{err[1]:.6f} 公分')


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--rt', required=True)
    a.add_argument('--out', required=True)
    a.add_argument('clips', nargs='+', help='<片>-<英雄>')
    o = a.parse_args()
    for c in o.clips:
        clip, hero = c.rsplit('-', 1)
        export(os.path.join(o.rt, c + '.npz'), hero, clip, o.out)


if __name__ == '__main__':
    main()
