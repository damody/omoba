"""軀幹有沒有比動補多傾：每支片比「動補的人」和「套到英雄後」骨盆→脖子、骨盆→頭與鉛直線的夾角，
兩種平均後取中位數的差（正數＝遊戲裡多傾，駝背）。只看頭：深彎腰時人體模型的頭關節比遊戲骨架低，會誤判成後仰；只看脖子：兩邊脖子的
位置本來就差約 2 度。

hero.py 每支烘完就用 gate() 檢查，超過 LIMIT 度就停下；人看過、確定要放行的片，在規格的那一支寫 "lean_ok": "理由"。
python -I scripts/omfre_anim/torso.py <規格.json>…    只列表，不改任何檔
python -I scripts/omfre_anim/torso.py --test <規格.json> <片>    把一支合格的片故意弄成駝背、後仰，確認都會被擋下（只寫暫存資料夾）
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
from compare import to_global  # noqa: E402
from rig import load_rig  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))
LIMIT, BLEND = 3.0, 8  # 度；開頭幾格是從待機接過來的，不比


def tilt(v):
    return np.degrees(np.arctan2(np.hypot(v[..., 0], v[..., 1]), v[..., 2]))


def backward(man):
    """動補的人整體是往後仰的（受擊、往後倒）。tilt 不分前後，這時「少傾」其實是駝背，補正要反過來。躺平的片不算。"""
    p = man[:, :, [0, 2, 1]].astype(float)
    side, toe = p[:, 1] - p[:, 2], (p[:, 10] - p[:, 7]) + (p[:, 11] - p[:, 8])
    front = np.cross(side * [1, 1, 0], [0, 0, 1.])
    front *= np.sign((front * toe).sum())
    front /= np.linalg.norm(front, axis=1)[:, None]
    v = p[:, 12] - p[:, 0]
    angle = np.degrees(np.arctan2((v * front).sum(1), v[:, 2]))
    k = BLEND if len(angle) > 2 * BLEND else 0
    return -45 < np.median(angle[k:]) < -3


def lean(retargeted, motion, plan, part=None):
    """(動補, 遊戲, 遊戲減動補)，都是中位數。part：烘焙取用的動補格。"""
    base = json.load(open(plan, encoding='utf-8'))
    rig, z = load_rig(base['hero_fbx']), np.load(retargeted)
    man = np.load(motion, allow_pickle=True)['local_joints_positions']
    game = to_global(rig.parent, z['lq'], z['lp'])[1]
    names = list(rig.names)
    head, neck, hips = names.index('head' if 'head' in names else 'Head'), names.index('neck_01'), names.index('pelvis')
    g = (tilt(game[:, head] - game[:, hips]) + tilt(game[:, neck] - game[:, hips])) / 2
    m = (tilt((man[:, 15] - man[:, 0])[:, [0, 2, 1]]) + tilt((man[:, 12] - man[:, 0])[:, [0, 2, 1]])) / 2
    if part:
        pick = [min(round(i), len(m) - 1) for i in part]
        m, man = m[pick], man[pick]
    way = -1 if backward(man) else 1
    if len(g) == len(m):  # 同一張格表：逐格相減
        k = BLEND if len(g) > 2 * BLEND else 0
        return float(np.median(m[k:])), float(np.median(g[k:])), way * float(np.median(g[k:] - m[k:]))
    a, b = float(np.median(m)), float(np.median(g))  # 循環片剪過長度，只比整支的中位數
    return a, b, way * (b - a)


def of(hero, short):
    base = os.path.join(hero.work, 'retargeted', f'{hero.pre}{short}-{hero.hero}')
    baked = json.load(open(os.path.join(hero.baked, hero.pre + short + '.json'), encoding='utf-8'))
    return lean(base + '.npz', os.path.join(ROOT, 'target/flowhmr/motions', hero.pre + short + '.npz'), base + '.plan.json', (baked.get('speed') or {}).get('source_frames') or range(baked['first'], baked['last'] + 1))


def gate(hero, short):
    man, game, more = of(hero, short)
    print(f'{short} 軀幹前傾：動補 {man:.1f}°、遊戲 {game:.1f}°、差 {more:+.1f}°', flush=True)
    if abs(more) > LIMIT and not hero.s['clips'][short].get('lean_ok'):
        raise RuntimeError(f'軀幹和動補差 {more:+.1f}°，超過 {LIMIT:.0f}°（正數是駝背、負數是後仰）')


def test(hero, short):
    """原樣要過；軀幹往前、往後各多彎 8 度都要被擋；寫了 lean_ok 才放行。"""
    import copy
    import shutil
    import tempfile
    from upright import conj
    from rig import qmul
    name = f'{hero.pre}{short}-{hero.hero}'
    src = os.path.join(hero.work, 'retargeted', name)
    rig = load_rig(json.load(open(src + '.plan.json', encoding='utf-8'))['hero_fbx'])
    clean, names = dict(np.load(src + '.npz')), list(rig.names)

    def result(bend, reason=None):
        with tempfile.TemporaryDirectory() as d:
            h = copy.copy(hero)
            h.work, h.s = d, copy.deepcopy(hero.s)
            h.s['clips'][short].pop('lean_ok', None)
            if reason:
                h.s['clips'][short]['lean_ok'] = reason
            os.makedirs(os.path.join(d, 'retargeted'))
            shutil.copyfile(src + '.plan.json', os.path.join(d, 'retargeted', name + '.plan.json'))
            z = {k: v.copy() for k, v in clean.items()}
            gq, gp = to_global(rig.parent, z['lq'], z['lp'])
            v = gp[:, names.index('head' if 'head' in names else 'Head')] - gp[:, names.index('pelvis')]
            axis = np.cross(np.tile([0., 0., 1.], (len(v), 1)), v * [1, 1, 0])  # 繞這個軸轉正角度＝更往原本的方向傾
            axis /= np.linalg.norm(axis, axis=1)[:, None]
            i, half = names.index('spine_01'), np.radians(bend) / 2
            r, up = np.concatenate([axis * np.sin(half), np.full((len(v), 1), np.cos(half))], 1), gq[:, rig.parent[i]]
            z['lq'][:, i] = qmul(qmul(qmul(conj(up), r), up), z['lq'][:, i])
            np.savez(os.path.join(d, 'retargeted', name + '.npz'), **z)
            try:
                gate(h, short)
                return '放行'
            except RuntimeError as e:
                return f'擋下（{e}）'
    got = {'原樣': result(0), '故意駝背 8°': result(8), '故意後仰 8°': result(-8), '駝背但寫了理由': result(8, '測試')}
    for k, v in got.items():
        print(f'{k}：{v}')
    ok = [v[:2] for v in got.values()] == ['放行', '擋下', '擋下', '放行']
    print('測試通過' if ok else '測試沒過')
    return 0 if ok else 1


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    from hero import Hero
    if sys.argv[1] == '--test':
        sys.exit(test(Hero(os.path.abspath(sys.argv[2])), sys.argv[3]))
    for path in sys.argv[1:]:
        h, rows = Hero(os.path.abspath(path)), []
        for c in h.s['clips']:
            try:
                rows.append((c, *of(h, c)))
            except (OSError, KeyError) as e:
                print(f'{h.hero} {c} 量不到：{type(e).__name__}')
        if rows:
            d = [r[3] for r in rows]
            print(f'{h.hero}\t{np.median(d):+.1f}°\t超過 {LIMIT:.0f}° 的 {sum(abs(x) > LIMIT for x in d)}/{len(d)} 支\t' + '、'.join(f'{r[0]} {r[3]:+.1f}' for r in rows))
