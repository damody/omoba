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
from rig import load_rig, mat_quat, qmul, to_local  # noqa: E402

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


def turn(a, b):
    """把方向 a 轉到 b 的四元數。"""
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    q = np.array([*np.cross(a, b), 1 + a @ b])
    return q / np.linalg.norm(q)


def reach_to(rig, lq, q0, p0, side, k, goal, move, elbow_to=None):
    """手移到 goal、方向多轉 move，用上臂、前臂兩節去搆。回傳搆不到的公分數。"""
    n = rig.index
    up, low, end = (n[f'{b}_{side}'] for b in ('upperarm', 'lowerarm', 'hand'))
    a, b, c = p0[k, up], p0[k, low], p0[k, end]
    la, lb, d = np.linalg.norm(b - a), np.linalg.norm(c - b), goal - a
    want = np.linalg.norm(d)
    reach = min(want, (la + lb) * .999)
    d /= want
    hint = b - a if elbow_to is None else elbow_to
    bend = hint - d * (hint @ d)  # 手肘留在原本那一側，或指定的方向
    bend /= np.linalg.norm(bend)
    x = (la * la - lb * lb + reach * reach) / (2 * reach)
    elbow = a + d * x + bend * np.sqrt(max(la * la - x * x, 0))
    qa = qmul(turn(b - a, elbow - a), q0[k, up])
    c1 = elbow + mat(qmul(turn(b - a, elbow - a), [0, 0, 0, 1.])) @ (c - b)
    qb = qmul(turn(c1 - elbow, a + d * reach - elbow), qmul(turn(b - a, elbow - a), q0[k, low]))
    spin = mat_quat(move[None])[0]
    inv = np.array([-1, -1, -1, 1])
    lq[k, up] = qmul(q0[k, rig.parent[up]] * inv, qa)
    lq[k, low] = qmul(qa * inv, qb)
    lq[k, end] = qmul(qb * inv, qmul(spin, q0[k, end]))
    return want - reach


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    a = argparse.ArgumentParser()
    for n in ('hero', 'mesh', 'attachment', 'folder'):
        a.add_argument(n)
    a.add_argument('--out')
    a.add_argument('--clear', type=float, default=CLEAR, help='抬到離地幾公分；手腕轉動會讓拳心下沉一點，蹲低的弓給 4～5')
    a.add_argument('--outward', action='store_true', help='下端往身體外側擺（弓蹲低時用）')
    a.add_argument('--raise', dest='up', type=float, default=0, help='插地深度有幾成靠兩手一起抬高解決（保留往下砸的斜度），其餘才轉手腕；單手武器只抬握武器的手')
    a.add_argument('--fade', type=int, default=5, help='前後幾格漸入漸出')
    a.add_argument('--grip', dest='only', action='store_true', help='身體、手臂、手都不動，只讓武器在手裡轉（使用者驗收過的動作用）；握把留在拳心')
    a.add_argument('--even', action='store_true', help='循環動作：整段手抬高同樣的量，不轉手腕，接頭不變（配 --both 或單手）')
    a.add_argument('--both', action='store_true', help='雙手武器：另一隻手跟著武器，不離開握柄')
    a.add_argument('clips', nargs='*')
    o = a.parse_args()
    o.up = 1 if o.even else o.up
    arms_move = o.both or o.up > 0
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
        rise = np.clip(o.clear - low, 0, None) * o.up
        axes = np.zeros((len(lq), 3))
        far = arms[np.arange(len(arms)), np.abs(np.linalg.norm(arms, axis=-1)).argmax(1)]
        if arms_move or o.only:  # 長柄兩端都可能插地：抬最低的那一端
            far = arms[np.arange(len(arms)), arms[..., 2].argmin(1)]
        flat = np.cross(far, [0, 0, 1.])
        axes[:] = flat / np.linalg.norm(flat, axis=1, keepdims=True)
        if o.outward:  # 武器下端往身體外側擺，不會掃進裙襬和腿
            away = (fist_at - p[:, rig.index['pelvis']]) * [1, 1, 0]
            axes[:] = np.cross([0, 0, -1.], away / np.linalg.norm(away, axis=1, keepdims=True))
        spin = lambda k, deg: mat([*(axes[k] * np.sin(np.radians(deg) / 2)), np.cos(np.radians(deg) / 2)])
        for k in np.where(low < o.clear)[0]:
            for deg in np.arange(0, CAP + .5, .5):
                if (arms[k] @ spin(k, deg).T)[:, 2].min() + fist_at[k, 2] + rise[k] >= o.clear:
                    break
            else:
                if o.only:  # 拳頭本來就貼近地面：取露出最多的角度，剩下的印在最後一行
                    height = [(arms[k] @ spin(k, d).T)[:, 2].min() for d in np.arange(0, 41, 1.)]
                    lift[k] = float(np.argmax(np.array(height) - .05 * np.arange(41)))
                    continue
                raise RuntimeError(f'{clip} 第 {k} 格抬 {CAP:.0f} 度還在地面下')
            lift[k] = deg
        # 前後 4 格漸入漸出，抬高的量只會多不會少
        need = lift.copy()
        lead, high = axes.copy(), rise.copy()
        for k in range(len(lift)):
            fade = [need[j] * (.5 + .5 * np.cos(np.pi * min(abs(j - k) / o.fade, 1))) for j in range(len(need))]
            lift[k] = max(fade)
            rise[k] = max(high[j] * (.5 + .5 * np.cos(np.pi * min(abs(j - k) / o.fade, 1))) for j in range(len(high)))
            if (arms_move or o.only) and lift[k] > 0:  # 漸入漸出的格沿用插地那一格的方向，不會來回甩
                axes[k] = lead[int(np.argmax(fade))]
        if o.only:  # 漸變的格可能轉過頭、換另一端插地：改用同方向上離得最近、又不插地的角度
            for k in np.where(lift > 0)[0]:
                turns = np.arange(-60, 61, 1.)
                height = np.array([(arms[k] @ spin(k, d).T)[:, 2].min() for d in turns]) + fist_at[k, 2]
                good = height >= min(o.clear, height.max()) - .3
                lift[k] = turns[good][np.abs(turns[good] - lift[k]).argmin()]
        if o.even:
            lift[:], rise[:] = 0, high.max()
        out = lq.copy()
        if o.only:  # 世界座標的轉動換到手骨座標，疊在原本的手中轉動前面
            hq = q[:, hand] * np.where((q[:, hand] * q[0, hand]).sum(-1, keepdims=True) < 0, -1, 1)
            base = np.tile([0, 0, 0, 1.], (len(lq), 1)) if grip is None else grip
            turn_ = np.array([[*(axes[k] * np.sin(np.radians(lift[k]) / 2)), np.cos(np.radians(lift[k]) / 2)] for k in range(len(lq))])
            grip = qmul(qmul(qmul(hq * [-1, -1, -1, 1], turn_), hq), base)
            for k in range(1, len(grip)):
                grip[k] *= -1 if grip[k] @ grip[k - 1] < 0 else 1
            inside = np.einsum('nij,vj->nvi', mat(grip), held)
        parent = q[:, rig.parent[hand]]
        for k in np.where(lift > 0)[0] if not arms_move and not o.only else ():
            h = np.radians(lift[k]) / 2
            r = np.array([*(axes[k] * np.sin(h)), np.cos(h)])
            out[k, hand] = qmul(parent[k] * [-1, -1, -1, 1], qmul(r, q[k, hand]))
        if arms_move:
            other, miss = 'l' if side == 'r' else 'r', [0]
            far_hand = rig.index['hand_' + other]
            for k in np.where((lift > 0) | (rise > 0))[0]:
                move = spin(k, lift[k])
                # 繞拳心轉，不是繞手腕：兩手和武器一起動，相對位置不變
                goal = lambda b: fist_at[k] + move @ (p[k, b] - fist_at[k]) + [0, 0, rise[k]]
                miss += [reach_to(rig, out, q, p, s_, k, goal(b), move) for s_, b in ([(side, hand), (other, far_hand)] if o.both else [(side, hand)])]
            print(f'{new}：手最多抬高 {rise.max():.0f} 公分，最多搆不到 {max(miss):.1f} 公分')
        q1, p1 = to_global(rig.parent, out, lp)
        w1 = mat(q1[:, hand])
        low1 = (np.einsum('nij,vj->nvi', w1, inside) if grip is None else np.einsum('nij,nvj->nvi', w1, inside))[..., 2].min(1) + (p1[:, hand] + w1 @ centre)[:, 2]
        npz = os.path.join(o.out, 'npz', f'{o.hero}_{new}.npz')
        os.makedirs(os.path.dirname(npz), exist_ok=True)
        np.savez(npz, names=rig.names, parent=rig.parent, fps=fps, lq=out, lp=lp, **({} if grip is None else {'grip': grip}))
        export(npz, o.hero, new, os.path.join(o.out, 'anim'))
        print(f'{new}：{"武器在手裡" if o.only else "手腕"}最多抬 {lift.max():.0f}°（{int((lift > 0).sum())} 格），最低變 {low1.min():.1f} 公分；手每格最多轉 {step(q[:, hand]).max():.0f}° → {step(q1[:, hand]).max():.0f}°')


if __name__ == '__main__':
    main()
