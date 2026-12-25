"""把現有循環動作的上半身扶正（腿、骨盆、手臂相對軀幹都不變），輸出成 omfre 的動作檔。

python -I scripts/omfre_anim/upright.py --clip animation_library_Anim_Armature_Jog_Fwd_Loop --name Om_Jog_Upright --lean 14 --out <資料夾> <英雄>…
python -I scripts/omfre_anim/upright.py --bind <沒有覆寫的 presentation.json> <覆寫檔>
  所有還在用那支慢跑的英雄一次換成扶正版（使用者 2026-12-25 選「採用」）：動作收進 omfre/target/w15/export，寫好覆寫檔。
  已經有自己跑步動作的英雄跳過；自己的跑步由 hero.py 的 game 用同一個前傾上限扶正。
--lean：扶正後軀幹（骨盆到脖子）平均前傾幾度；本來就更直的不動。頭另外抬 --head 度，抵銷低頭。
"""
import argparse
import datetime
import hashlib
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
LEAN, HEAD = 14, 8
JOG, UPRIGHT = 'animation_library_Anim_Armature_Jog_Fwd_Loop', 'Om_Jog_Upright'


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


def cap_run(npz, fbx, out):
    """動補跑步也套同一個前傾上限：超過才扶正，另存一份。回傳 (前, 後)。"""
    rig, z = load_rig(fbx), dict(np.load(npz))
    z['lq'], before, after = raise_torso(rig, z['lq'], z['lp'], LEAN, HEAD)
    np.savez(out, **z)
    return before, after


def bind(tables, target):
    load = lambda p: json.load(open(p, encoding='utf-8'))
    store, export_dir = lambda p, v: open(p, 'w', encoding='utf-8', newline='\n').write(json.dumps(v, ensure_ascii=False, indent=1) + '\n'), os.path.join(ROOT, 'omfre/target/w15/export')
    sha = lambda f: hashlib.sha256(open(f, 'rb').read()).hexdigest()
    shipped = {e['aliases'][0]: e for e in load(os.path.join(ROOT, 'omfre/target/export/manifest.json'))['entries'] if e.get('id', '').endswith(JOG)}
    book, whole = load(target), load(os.path.join(export_dir, 'manifest.json'))
    own = {r['hero'] for r in book['overrides'] if r['slot'] == 'move' and UPRIGHT not in r['animation']['asset']}
    book['overrides'] = [r for r in book['overrides'] if UPRIGHT not in r['animation']['asset']]
    whole['entries'] = [e for e in whole['entries'] if not e['id'].endswith('/' + UPRIGHT)]
    made, leans = {}, []
    for u in load(tables)['units']:
        move = ((u.get('body') or {}).get('animations') or {}).get('move')
        if u['kind'] != 'Hero' or not move or move['asset'] not in shipped or u['id'] in own:
            continue
        e = shipped[move['asset']]
        h = e['id'].split('/')[1]
        if h not in made:
            rig = load_rig(os.path.join(ROOT, e['model']))
            lq, lp, meta = load_answer(os.path.join(ROOT, e['file']), os.path.join(ROOT, e['sidecar']['file']), rig.names)
            q, before, after = raise_torso(rig, lq, lp, LEAN, HEAD)
            npz = os.path.join(ROOT, 'omfre/target/w15/upright', h + '.npz')
            os.makedirs(os.path.dirname(npz), exist_ok=True)
            np.savez(npz, names=rig.names, parent=rig.parent, fps=meta['frame_rate'][0] / meta['frame_rate'][1], lq=q, lp=lp)
            export(npz, h, UPRIGHT, os.path.join(export_dir, 'anim'))
            leans.append((round(before, 1), round(after, 1), h))
            rel = {k: f'omfre/target/w15/export/anim/{h}/{UPRIGHT}.{k}' for k in ('fbx', 'json')}
            info = load(os.path.join(ROOT, rel['json']))
            whole['entries'].append({**e, 'aliases': [info['source']], 'bytes': os.path.getsize(os.path.join(ROOT, rel['fbx'])), 'file': rel['fbx'], 'id': f'anim/{h}/{UPRIGHT}',
                                     'sha256': sha(os.path.join(ROOT, rel['fbx'])), 'sidecar': {'file': rel['json'], 'sha256': sha(os.path.join(ROOT, rel['json']))}})
            book['clips'][info['source']] = {'file': rel['fbx'], 'sha256': sha(os.path.join(ROOT, rel['fbx'])), 'seconds': info['seconds']}
            made[h] = info['source']
        book['overrides'].append({'hero': u['id'], 'slot': 'move', 'by': 'W15', 'date': str(datetime.date.today()),
                                  'replaces': {'asset': move['asset'], 'mixamo': '_Mx_' in move['asset']}, 'animation': {**move, 'asset': made[h]}})
    used = {r['animation']['asset'] for r in book['overrides']}
    book['clips'] = {k: v for k, v in sorted(book['clips'].items()) if k in used}
    whole['entries'].sort(key=lambda e: e['id'])
    store(target, book)
    store(os.path.join(export_dir, 'manifest.json'), whole)
    n = sum(UPRIGHT in r['animation']['asset'] for r in book['overrides'])
    print(f'扶正版跑步：{len(made)} 支動作、{n} 個英雄單位；前傾 {min(leans)[0]}～{max(leans)[0]}° → {min(x[1] for x in leans)}～{max(x[1] for x in leans)}°；自己有跑步的 {len(own)} 位跳過')


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    if sys.argv[1:2] == ['--bind']:
        return bind(*sys.argv[2:4])
    a = argparse.ArgumentParser()
    a.add_argument('--clip', required=True)
    a.add_argument('--name', required=True)
    a.add_argument('--lean', type=float, default=LEAN)
    a.add_argument('--head', type=float, default=HEAD)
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
