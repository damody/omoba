"""烘好的動作（共用骨架）→ 英雄骨架的動作，不經 Unreal。由 scripts/flowhmr_clip.lua retarget --engine omfre 呼叫。

計畫檔和原本給 Unreal 的同一份（環境變數 OM_FLOWHMR_RETARGET_PLAN）；輸出兩份：
  <plan.result>            和原本相同欄位的檢查報告（json）
  <plan.result 去掉副檔名>.npz  每格每骨的局部變換 lq、lp、骨名 names、父索引 parent、格率 fps、握把曲線 grip（沒有就不寫）
"""
import json
import math
import os
import sys
import traceback
import types

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fbx_io  # noqa: E402
import rig as R  # noqa: E402
import unreal_shim  # noqa: E402
from retarget import Retargeter, library_chains  # noqa: E402
from rig import facing, load_clip, load_rig, split, to_local  # noqa: E402

ALGO = os.environ.get('OM_TRIAL_RETARGET') or os.path.join(HERE, '..', 'flowhmr_ue_retarget.py')


class _MeshDesc:
    """武器模型的頂點，換成 Unreal 匯入後的座標（弓要看弦在哪一側）。"""

    def __init__(self, path):
        s = fbx_io.Scene(path)
        rest = s.rest()
        out = []
        for i, n in s.by_id.items():
            if n.name == 'Geometry' and n.get('Vertices'):
                node = next(d for d, t in s.links[i] if d in s.models)
                v = np.asarray(n.get('Vertices').props[0], float).reshape(-1, 3)
                out.append((rest[node] @ np.c_[v, np.ones(len(v))].T).T[:, :3])
        up = fbx_io_up(s.settings)
        self.v = (up @ np.c_[np.concatenate(out), np.ones(sum(map(len, out)))].T).T[:, :3] * [1, -1, 1]

    def get_static_mesh_description(self, _lod):
        return self

    def get_bounding_box(self):
        return types.SimpleNamespace(min=unreal_shim.Vector(*self.v.min(0)), max=unreal_shim.Vector(*self.v.max(0)))

    def get_vertex_count(self):
        return len(self.v)

    def get_vertex_position(self, i):
        return unreal_shim.Vector(*self.v[i.i])


def fbx_io_up(settings):
    from rig import _up
    return _up(settings)


class _VertexID:
    def set_editor_property(self, _k, v):
        self.i = v


def algorithms():
    """載入 flowhmr_ue_retarget.py 的函式（不執行它最後的主流程）。"""
    src = open(ALGO, encoding='utf-8').read()
    head, sep, _ = src.partition("\nif plan['mode'] == 'retarget':")
    assert sep, 'flowhmr_ue_retarget.py 的主流程標記變了，請更新 run.py'
    m = types.ModuleType('flowhmr_algorithms')
    m.__file__ = ALGO
    exec(compile(head, ALGO, 'exec'), m.__dict__)
    return m


def slerp(a, b, t):
    a, b = np.asarray(a, float), np.asarray(b, float)
    angle = np.arccos(np.clip(a @ b / np.linalg.norm(a) / np.linalg.norm(b), -1, 1))
    if angle < 1e-4 or angle > np.pi - 1e-3:
        return (a if t < .5 else b).tolist()
    return ((np.sin((1 - t) * angle) * a + np.sin(t * angle) * b) / np.sin(angle)).tolist()


def ease_rest(plan, aim):
    """身體從待機姿勢融入時，刀也從待機那一格的刀向轉過來；`--settle` 的結尾同樣轉回去。

    只融身體的話，第 0 格是待機的手配上原片的刀向，刀會倒插或憑空轉向。
    """
    baked = json.load(open(os.path.splitext(plan['clip_fbx'])[0] + '.json', encoding='utf-8'))
    start, settle = baked.get('start'), baked.get('settle')
    if not start:
        return None
    pose, frame = start['pose'].rsplit('@', 1)
    rest = os.path.splitext(os.path.basename(pose))[0]
    if rest == plan['clip']:
        return None
    of = json.load(open(os.path.join(os.path.dirname(plan['result']), f'{rest}-{plan["hero"]}.plan.json'), encoding='utf-8'))
    first = json.load(open(os.path.splitext(of['clip_fbx'])[0] + '.json', encoding='utf-8'))
    key = int(frame) - (first.get('loop') or {}).get('start', first['first'])
    count = len(aim['torso'])
    smooth = lambda t: t * t * (3 - 2 * t)
    for name in ('torso', 'heading', 'face', 'face_heading'):
        rows = aim.get(name)
        if not rows:
            continue
        to = of['prop_aim'][name][key]
        for i in range(min(start['frames'], count)):
            rows[i] = slerp(to, rows[i], smooth(i / start['frames']))
        for i in range(min(settle['frames'], count) if settle else 0):
            rows[count - 1 - i] = slerp(to, rows[count - 1 - i], smooth(i / settle['frames']))
    return {'rest': rest, 'key': key, 'start_frames': start['frames'], 'settle_frames': settle and settle['frames']}


STANCE = .025  # 鞋底比待機時高出不到身高的這個比例，算站在地上


def sole_ground(out, rig, plan):
    """鞋底貼地：動補的骨盆高度換到英雄身上後，鞋底固定低約身高 4%。

    著地的格讓鞋底剛好在地面；跳起的格只補待機時的量，不會被拉回地上。跑步整支墊同一個高度，不改原本的起伏。
    整個人一起上下，姿勢與刀向不變。
    """
    from diag import Body
    body = Body(plan['hero_fbx'], rig)
    feet = [i for i, n in enumerate(rig.names) if n.lower().startswith(('foot_', 'ball_'))]
    shoe = body.w[:, feet].sum(1) > .5
    tall = np.ptp(body.v[:, 2])
    gq, gp = R.to_global(rig.parent, out.lq, out.lp)
    low = np.array([body.pose(q, p)[shoe][:, 2].min() for q, p in zip(gq, gp)])
    ground = float(np.median(low))
    if plan['clip'] != plan['sole_ground']:  # 計畫檔寫的是待機片的片名，它要先重定向
        rest = os.path.join(os.path.dirname(plan['result']), f'{plan["sole_ground"]}-{plan["hero"]}.json')
        ground = json.load(open(rest, encoding='utf-8'))['sole_ground']['ground']
    loop = plan.get('loop_close') or plan.get('loop')
    if loop and np.ptp(low) > STANCE * tall:
        lift = np.full(len(low), -low.min())
    else:
        lift = np.where(low < ground + STANCE * tall, -low, -ground)
        n, near = len(low), range(-3, 4)
        at = (lambda k: k % n) if loop else (lambda k: min(max(k, 0), n - 1))
        weight = np.array([math.exp(-(j / 1.5) ** 2 / 2) for j in near])
        lift = np.array([weight @ [lift[at(k + j)] for j in near] for k in range(n)]) / weight.sum()
        lift = np.maximum(lift, -low)
    pelvis = next(i for i, name in enumerate(rig.names) if name.lower() == 'pelvis')
    gp[:, pelvis, 2] += lift
    up = rig.parent[pelvis]
    out.lp[:, pelvis] = gp[:, pelvis] if up < 0 else R.qrot(R.qinv(gq[:, up]), gp[:, pelvis] - gp[:, up])
    scale = 180 / tall
    return {'ground': ground, 'lift_cm_at_180': [round(float(x) * scale, 1) for x in (lift.min(), np.median(lift), lift.max())],
            'sole_cm_at_180': [round(float(x) * scale, 1) for x in ((low + lift).min(), np.median(low + lift), (low + lift).max())]}


def main():
    unreal = unreal_shim.install()
    unreal.VertexID = _VertexID
    al = algorithms()
    plan, result = al.plan, al.result
    # 雙手握柄左拳有兩個等距位置時選哪邊：已交付的片照當時 Unreal 的選擇（data/two_hand_ties.json），新片每格都取離右拳近的。
    if 'two_hand_tie_sides' not in plan:
        with open(os.path.join(HERE, 'data', 'two_hand_ties.json'), encoding='utf-8') as f:
            plan['two_hand_tie_sides'] = json.load(f).get(plan['clip'], 'inner')
    al.weapon_mesh = lambda spec: _MeshDesc(spec['fbx'])
    try:
        lib, hero = load_rig(plan['library_fbx']), load_rig(plan['hero_fbx'])
        hero.skeleton = hero
        given = plan.get('target_chains')
        rt = Retargeter(lib, hero, given['chains'] if given else library_chains(), pelvis=(given or {}).get('root', 'pelvis'))
        cq, cp = load_clip(plan['clip_fbx'], lib)
        lq, lp = rt.run(cq, cp)
        if not given:
            from fbik import solve
            lq, lp = solve(rt, cq, cp, lq, lp)
        clip = unreal_shim.Anim(lib, *to_local(lib.parent, cq, cp), name=plan['clip'])
        out = unreal_shim.Anim(hero, lq, lp, name=plan['hero'] + '_' + plan['clip'])
        result['source_rig_chains'] = result['target_rig_chains'] = len(rt.names)
        result['facing'] = {'library_deg': facing(lib), 'hero_deg': facing(hero), 'correction_deg': rt.turn}
        weapon, aim = plan.get('weapon') or {}, plan.get('prop_aim')
        if aim and plan.get('ease_rest'):
            result['ease_rest'] = ease_rest(plan, aim)
        if weapon.get('two_hand'):
            al.two_hand_fix(out, al.fist_spec(hero, weapon), clip, rt.turn)
        elif weapon and aim and plan.get('weapon_aim', True):
            al.weapon_aim(out, al.fist_spec(hero, weapon), aim, floor_specs=al.floor_specs_for(hero, 'weapon', 'drawn'))
        if plan.get('weapon2') and plan.get('prop_aim2') and plan.get('weapon_aim', True):
            assert not weapon.get('two_hand'), 'a second weapon with a two-handed main weapon'
            al.weapon_aim(out, al.fist_spec(hero, plan['weapon2']), plan['prop_aim2'], key='weapon_aim_2',
                          floor_specs=al.floor_specs_for(hero, 'weapon2', 'drawn2'))
        if plan.get('sole_ground'):
            result['sole_ground'] = sole_ground(out, hero, plan)
        result['frames'], result['seconds'] = len(out.lq) - 1, out.get_play_length()
        result['source_probe'], result['hero_probe'] = al.heights(clip, plan['frames']), al.heights(out, plan['frames'])
        ref = lambda r, b: r.gp[next(i for i, n in enumerate(r.names) if n.lower() == b)]
        result['hero_ref_head_cm'], result['library_ref_head_cm'] = round(ref(hero, 'head')[2], 2), round(ref(lib, 'head')[2], 2)
        gap = lambda a, b: float(np.linalg.norm(ref(hero, a) - ref(hero, b)))
        result['hero_ref_arm_cm'] = {s: round(gap('upperarm' + s, 'lowerarm' + s) + gap('lowerarm' + s, 'hand' + s), 2) for s in ('_r', '_l')}
        result['retargeted_clip'] = os.path.splitext(plan['result'])[0] + '.npz'
        extra = {}
        track = (result.get('grip_track') or {}).get('weapon_aim')
        if track:
            extra['grip'] = np.array(track['q'], float)
        lq, lp = out.lq, out.lp
        if plan.get('loop_close'):  # 循環片補一格和第 0 格相同的收尾（flowhmr_styles.lua LOOP_CLOSE），握把曲線走短邊
            lq, lp = np.concatenate([lq, lq[:1]]), np.concatenate([lp, lp[:1]])
            if 'grip' in extra:
                g = extra['grip']
                extra['grip'] = np.concatenate([g, g[:1] * (-1 if g[0] @ g[-1] < 0 else 1)])
        np.savez(result['retargeted_clip'], lq=lq, lp=lp, names=np.array(hero.names), parent=np.array(hero.parent), fps=out.fps, **extra)
        result['success'] = True
    except Exception:
        result['success'], result['error'] = False, traceback.format_exc()
        print(result['error'], file=sys.stderr)
    al.write_result()
    return 0 if result['success'] else 1


if __name__ == '__main__':
    sys.exit(main())
