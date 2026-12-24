"""烘好的動作（共用骨架）→ 英雄骨架的動作，不經 Unreal。由 scripts/flowhmr_clip.lua retarget --engine omfre 呼叫。

計畫檔和原本給 Unreal 的同一份（環境變數 OM_FLOWHMR_RETARGET_PLAN）；輸出兩份：
  <plan.result>            和原本相同欄位的檢查報告（json）
  <plan.result 去掉副檔名>.npz  每格每骨的局部變換 lq、lp、骨名 names、父索引 parent、格率 fps、握把曲線 grip（沒有就不寫）
"""
import json
import os
import sys
import traceback
import types

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fbx_io  # noqa: E402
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
        if weapon.get('two_hand'):
            al.two_hand_fix(out, al.fist_spec(hero, weapon), clip, rt.turn)
        elif weapon and aim and plan.get('weapon_aim', True):
            al.weapon_aim(out, al.fist_spec(hero, weapon), aim, floor_specs=al.floor_specs_for(hero, 'weapon', 'drawn'))
        if plan.get('weapon2') and plan.get('prop_aim2') and plan.get('weapon_aim', True):
            assert not weapon.get('two_hand'), 'a second weapon with a two-handed main weapon'
            al.weapon_aim(out, al.fist_spec(hero, plan['weapon2']), plan['prop_aim2'], key='weapon_aim_2',
                          floor_specs=al.floor_specs_for(hero, 'weapon2', 'drawn2'))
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
