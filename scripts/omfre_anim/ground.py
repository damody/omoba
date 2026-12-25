"""量武器離地多高；揮到地面下的格把手腕抬高到剛好貼地（其他骨頭不碰）。

python -I scripts/omfre_anim/ground.py <英雄> <武器模型.fbx> <附掛.json> <動作資料夾> [動作…]                 只量
python -I scripts/omfre_anim/ground.py <英雄> <武器模型.fbx> <附掛.json> <動作資料夾> --out <資料夾> <動作=新名>…  抬高
附掛.json：om_content::Attachment 一筆（bone、translation_cm、rotation_deg、scale）。
"""
import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fbx_io  # noqa: E402
from calm import grip_curve, step  # noqa: E402
from compare import load_answer, to_global  # noqa: E402
from export import export  # noqa: E402
from rig import load_rig, qmul, to_local  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))
CLEAR = 1.0  # 抬到離地幾公分
CAP = 60.0  # 最多抬幾度，超過就停


def mat(q):
    x, y, z, w = np.moveaxis(np.asarray(q, float), -1, 0)
    return np.stack([np.stack([1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], -1),
                     np.stack([2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], -1),
                     np.stack([2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)], -1)], -2)


def rotator(pitch, yaw, roll):
    """Unreal 的 FRotationMatrix（列向量是各軸），轉成行向量用的矩陣。"""
    (sp, sy, sr), (cp, cy, cr) = np.sin(np.radians([pitch, yaw, roll])), np.cos(np.radians([pitch, yaw, roll]))
    return np.array([[cp * cy, cp * sy, sp], [sr * sp * cy - cr * sy, sr * sp * sy + cr * cy, -sr * cp],
                     [-(cr * sp * cy + sr * sy), cy * sr - cr * sp * sy, cr * cp]]).T


def vertices(path):
    """靜態模型的頂點（公分、右手系），套上節點自己的縮放、旋轉與位移。"""
    top = fbx_io.read(path)
    objects = next(n for n in top if n.name == 'Objects') if isinstance(top, list) else top.get('Objects')
    v = np.concatenate([np.array(g.get('Vertices').props[0], float).reshape(-1, 3) for g in objects.all('Geometry') if g.get('Vertices')])
    model = objects.all('Model')
    assert len(model) == 1, f'{path} 有 {len(model)} 個節點'
    lcl = {k.props[0]: np.array(k.props[4:7], float) for k in model[0].get('Properties70').kids if str(k.props[0]).startswith('Lcl')}
    if 'Lcl Scaling' in lcl:
        v = v * lcl['Lcl Scaling']
    if 'Lcl Rotation' in lcl:
        v = v @ np.asarray(fbx_io.euler_mat(lcl['Lcl Rotation'])).T
    return v + lcl.get('Lcl Translation', 0)


def fist(rig, side):
    """照 om-actor/src/grip.rs：(拳頭校正的旋轉, 拳心)，手骨座標。"""
    lq, lp = to_local(rig.parent, rig.gq, rig.gp)
    q, p = to_global(rig.parent, lq[None], lp[None])
    n, h = rig.index, rig.index['hand_' + side]
    inv = mat(q[0, h]).T
    at = lambda b: inv @ (p[0, n[f'{b}_{side}']] - p[0, h])
    mid = at('middle_01')
    knuckle = np.linalg.norm(mid)
    f = mid / knuckle
    bar = at('index_01') - at('pinky_01')
    bar -= f * (bar @ f)
    bar /= np.linalg.norm(bar)
    normal = np.cross(f, bar)
    palm = -normal if side == 'l' else normal
    i, j = np.array([0, -1., 0]), np.array([0, 0, -1. if side == 'l' else 1.])
    return np.stack([f, bar, normal], 1) @ np.stack([i, j, np.cross(i, j)], 1).T, f * .85 * knuckle + palm * .3 * knuckle


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    a = argparse.ArgumentParser()
    for n in ('hero', 'mesh', 'attachment', 'folder'):
        a.add_argument(n)
    a.add_argument('--out')
    a.add_argument('clips', nargs='*')
    o = a.parse_args()
    rig = load_rig(os.path.join(ROOT, f'omfue/SourceArt/Characters/TripoV1/{o.hero}/{o.hero}.fbx'))
    at = json.load(open(o.attachment, encoding='utf-8'))
    side = at['bone'][-1]
    turn, centre = fist(rig, side)
    v = np.unique(np.round(vertices(o.mesh) * [1, -1, 1], 2), axis=0) * at['scale']
    print('模型範圍（縮放後，公分）', v.min(0).round(1), v.max(0).round(1))
    held = (v @ rotator(*at['rotation_deg']).T + at['translation_cm'] - [0, -7, 0]) @ turn.T  # 以拳心為原點，手骨座標
    hand = rig.index['hand_' + side]
    names = o.clips or sorted(f[:-4] for f in os.listdir(o.folder) if f.endswith('.fbx'))
    for item in names:
        clip, _, new = item.partition('=')
        f = os.path.join(o.folder, clip)
        lq, lp, meta = load_answer(f + '.fbx', f + '.json', rig.names)
        fps = meta['frame_rate'][0] / meta['frame_rate'][1]
        grip = grip_curve(f + '.json', len(lq), fps)
        q, p = to_global(rig.parent, lq, lp)
        world = mat(q[:, hand])
        fist_at = p[:, hand] + world @ centre
        inside = held if grip is None else np.einsum('nij,vj->nvi', mat(grip), held)
        arms = np.einsum('nij,vj->nvi', world, inside) if grip is None else np.einsum('nij,nvj->nvi', world, inside)
        low = arms[..., 2].min(1) + fist_at[:, 2]
        head = [f'{k}:{low[k]:.0f}' for k in range(len(low)) if low[k] < 0]
        print(f'{clip}：最低 {low.min():.0f} 公分；地面下的格 {head}')
        if not o.out or not new:
            continue
        lift = np.zeros(len(lq))
        axes = np.zeros((len(lq), 3))
        far = arms[np.arange(len(arms)), np.abs(np.linalg.norm(arms, axis=-1)).argmax(1)]
        flat = np.cross(far, [0, 0, 1.])
        axes[:] = flat / np.linalg.norm(flat, axis=1, keepdims=True)
        spin = lambda k, deg: mat([*(axes[k] * np.sin(np.radians(deg) / 2)), np.cos(np.radians(deg) / 2)])
        for k in np.where(low < CLEAR)[0]:
            for deg in np.arange(0, CAP + .5, .5):
                if (arms[k] @ spin(k, deg).T)[:, 2].min() + fist_at[k, 2] >= CLEAR:
                    break
            else:
                raise RuntimeError(f'{clip} 第 {k} 格抬 {CAP:.0f} 度還在地面下')
            lift[k] = deg
        # 前後 4 格漸入漸出，抬高的量只會多不會少
        need = lift.copy()
        for k in range(len(lift)):
            lift[k] = max(need[j] * (.5 + .5 * np.cos(np.pi * min(abs(j - k) / 5, 1))) for j in range(len(need)))
        out = lq.copy()
        parent = q[:, rig.parent[hand]]
        for k in np.where(lift > 0)[0]:
            h = np.radians(lift[k]) / 2
            r = np.array([*(axes[k] * np.sin(h)), np.cos(h)])
            out[k, hand] = qmul(parent[k] * [-1, -1, -1, 1], qmul(r, q[k, hand]))
        q1, p1 = to_global(rig.parent, out, lp)
        w1 = mat(q1[:, hand])
        low1 = (np.einsum('nij,vj->nvi', w1, inside) if grip is None else np.einsum('nij,nvj->nvi', w1, inside))[..., 2].min(1) + (p1[:, hand] + w1 @ centre)[:, 2]
        npz = os.path.join(o.out, 'npz', f'{o.hero}_{new}.npz')
        os.makedirs(os.path.dirname(npz), exist_ok=True)
        np.savez(npz, names=rig.names, parent=rig.parent, fps=fps, lq=out, lp=lp, **({} if grip is None else {'grip': grip}))
        export(npz, o.hero, new, os.path.join(o.out, 'anim'))
        print(f'{new}：手腕最多抬 {lift.max():.0f}°（{int((lift > 0).sum())} 格），最低變 {low1.min():.1f} 公分；手每格最多轉 {step(q[:, hand]).max():.0f}° → {step(q1[:, hand]).max():.0f}°')


if __name__ == '__main__':
    main()
