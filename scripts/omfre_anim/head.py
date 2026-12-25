"""把頭抬回原片的角度：動補（FlowHMR）估頭部俯仰普遍偏低約 20～30 度，仰頭的動作也估不出來。

用 SAM-3D-Body 逐格量原片「耳朵→眼睛」的仰角當作頭的俯仰，和動補的頭相減，只補在脖子和頭（各一半），軀幹、手、武器、腳都不動。
在匯出前套用（hero.py game），檢查器仍對原本的重定向結果；和跑步扶正（upright.py）同一個位置。
python -I scripts/omfre_anim/head.py <規格.json> [片…]   量（結果存在 work/head）並列出每支補幾度，不改動作檔
"""
import contextlib
import io
import json
import os
import sys
import warnings

import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
from compare import to_global  # noqa: E402
from rig import load_rig, qmul, qrot, qinv  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))
FH = os.path.join(ROOT, 'third_party', 'flowhmr')
LEVEL = 5.0          # 平視時耳朵→眼睛本來就高約 5 度
LOW, HIGH = -10, 55  # 補的角度上下限，超過多半是量錯
STEP, BLEND = 3, 8   # 每幾格量一次；開頭幾格從待機的補償漸變過來
AWAY = 110           # 臉和鏡頭的夾角超過這個（只看得到後腦）就不採用
STRAY = 12           # 和前後兩次的中位數差超過這個（被手或武器擋住、量錯）就不採用
JUMP = 5             # 補的角度每格最多變幾度；再快看起來像點頭
FALL = 20            # 死亡片開頭幾格把抬頭漸漸放掉
OFF = 8              # 抬完之後，頭的俯仰和原片的中位數最多差幾度
BACK = 45            # 抬完之後，頭相對胸口最多往後仰幾度
PARENT = [-1, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9, 12]


def frames(hero, short):
    """成片每一格對到動補的哪一格。"""
    b = json.load(open(os.path.join(hero.baked, hero.pre + short + '.json'), encoding='utf-8'))
    return [round(f) for f in (b.get('speed') or {}).get('source_frames') or range(b['first'], b['last'] + 1)]


def mocap(name, at):
    poses = np.load(os.path.join(ROOT, 'target/flowhmr/motions', name + '.npz'), allow_pickle=True)['poses']
    out = []
    for t in at:
        m, chain, j = np.eye(3), [], 15
        while j >= 0:
            chain.append(j)
            j = PARENT[j]
        for j in chain[::-1]:
            m = m @ cv2.Rodrigues(poses[min(t, len(poses) - 1), j])[0]
        out.append(np.degrees(np.arcsin(np.clip(m[1, 2], -1, 1))))
    return np.array(out)


def measure(hero, shorts):
    """{片: {動補格: 頭的俯仰}}；量過的留著（原片換了就重量）。"""
    todo, got = {}, {}
    for c in shorts:
        name, path = hero.pre + c, os.path.join(hero.work, 'head', c + '.json')
        stamp = os.path.getmtime(os.path.join(FH, 'output', name, name + '_30fps.mp4'))
        have = json.load(open(path)) if os.path.isfile(path) else {}
        have = have['face'] if have.get('video_mtime') == stamp and 'face' in have else {}
        use = sorted(set(frames(hero, c)))
        need = [f for f in sorted(set(use[::STEP]) | {use[-1]}) if str(f) not in have]
        got[c] = have
        if need:
            todo[c] = (name, path, stamp, need)
    if todo:
        warnings.filterwarnings('ignore')
        sys.path.insert(0, os.path.join(FH, 'third_party', 'sam-3d-body'))
        import torch
        from sam_3d_body import SAM3DBodyEstimator, load_sam_3d_body
        ck = os.path.join(FH, 'ckpts', 'sam-3d-body-dinov3')
        model, cfg = load_sam_3d_body(os.path.join(ck, 'model.ckpt'), device=torch.device('cuda'), mhr_path=os.path.join(ck, 'assets', 'mhr_model.pt'))
        est = SAM3DBodyEstimator(sam_3d_body_model=model, model_cfg=cfg, human_detector=None, human_segmentor=None, fov_estimator=None)
        for c, (name, path, stamp, need) in todo.items():
            d = os.path.join(FH, 'output', name)
            box, lens = np.load(os.path.join(d, name + '_bbox.npz'))['bbox'], np.load(os.path.join(d, name + '_static_camera.npz'))['K']
            cap = cv2.VideoCapture(os.path.join(d, name + '_30fps.mp4'))
            for f in need:
                cap.set(cv2.CAP_PROP_POS_FRAMES, f)
                ok, img = cap.read()
                with contextlib.redirect_stdout(io.StringIO()):  # 這個工具每張圖都印兩行
                    res = ok and f < len(box) and est.process_one_image(cv2.cvtColor(img, cv2.COLOR_BGR2RGB), bboxes=box[f:f + 1].astype(np.float32),
                                                                        cam_int=torch.tensor(lens[min(f, len(lens) - 1)][None], dtype=torch.float32), inference_type='body')
                if res:
                    k = np.asarray(res[0]['pred_keypoints_3d'])  # 鼻 0、眼 1 2、耳 3 4；相機座標 y 向下
                    v = (k[1] + k[2] - k[3] - k[4]) / 2
                    got[c][str(f)] = [round(float(np.degrees(np.arctan2(-v[1], np.hypot(v[0], v[2])))) - LEVEL, 1),
                                      round(float(np.degrees(np.arccos(np.clip(-v[2] / np.linalg.norm(v), -1, 1)))), 1)]  # [俯仰, 臉和鏡頭的夾角]
            os.makedirs(os.path.dirname(path), exist_ok=True)
            json.dump({'video_mtime': stamp, 'face': got[c]}, open(path, 'w'))
    return got


def amounts(hero, short, seen, count=None):
    """成片每一格要抬幾度。看不到臉的、和前後差太多的不採用，由前後補；count 收 [補值, 量了] 的次數。"""
    at = frames(hero, short)
    keys = sorted(int(k) for k in seen)
    face = np.array([seen[str(k)][0] for k in keys]) - mocap(hero.pre + short, keys)
    near = np.array([np.median(face[max(0, i - 2):i + 3]) for i in range(len(face))])
    good = (np.array([seen[str(k)][1] for k in keys]) < AWAY) & (abs(face - near) < STRAY)
    if count is not None:
        count[short] = [int((~good).sum()), len(good)]
    if not good.any():
        raise RuntimeError(f'{short} 整支都看不到臉，頭的角度要人看')
    more = np.interp(at, np.array(keys)[good], np.clip(face[good], LOW, HIGH))
    pad = np.pad(more, 3, mode='edge')
    return np.convolve(np.sort(np.lib.stride_tricks.sliding_window_view(np.pad(pad, 1, mode='edge'), 3), axis=1)[:, 1], np.ones(7) / 7, 'valid')


def lift(npz, fbx, deg, out):
    """脖子與頭各轉一半，繞頭自己的左右軸（水平）。"""
    rig, z = load_rig(fbx), dict(np.load(npz))
    n, lq = list(rig.names), z['lq'].copy()
    head = n.index('head' if 'head' in n else 'Head')
    gq = to_global(rig.parent, lq, z['lp'])[0]
    ahead = qrot(gq[:, head], np.tile(qrot(qinv(rig.gq[head][None]), np.array([[0., 1., 0.]]))[0], (len(lq), 1)))  # 靜止時臉朝 +Y
    side = np.cross(ahead * [1, 1, 0], [0., 0., 1.])
    side /= np.maximum(np.linalg.norm(side, axis=1), 1e-6)[:, None]  # 右手方向：正角度＝抬頭
    for bone in (n.index('neck_01'), head):
        up, half = to_global(rig.parent, lq, z['lp'])[0][:, rig.parent[bone]], np.radians(deg / 2) / 2
        r = np.concatenate([side * np.sin(half)[:, None], np.cos(half)[:, None]], 1)
        lq[:, bone] = qmul(qmul(qmul(qinv(up), r), up), lq[:, bone])
    z['lq'] = lq
    np.savez(out, **z)


def pitch(npz, fbx, bone=None):
    rig, z = load_rig(fbx), np.load(npz)
    n = list(rig.names)
    i = n.index(bone or ('head' if 'head' in n else 'Head'))
    g = to_global(rig.parent, z['lq'], z['lp'])[0][:, i]
    return np.degrees(np.arcsin(np.clip(qrot(g, np.tile(qrot(qinv(rig.gq[i][None]), np.array([[0., 1., 0.]]))[0], (len(g), 1)))[:, 2], -1, 1)))


def apply(hero, shorts, folder):
    """folder 裡的重定向結果就地抬頭。死亡片倒地後量不準，只在開頭跟著待機，倒下時漸漸放掉。每支套完都檢查，不合格就停下。"""
    seen, count, bad = measure(hero, sorted({c for c in shorts if hero.s['clips'][c]['kind'] != 'death'} | {'Idle4'})), {}, []
    # 重定向後的頭和動補可能差一個固定角度（仙石高 6 度）；每位量一次待機扣掉，3 度以內不管。
    idle = os.path.join(hero.work, 'retargeted', f'{hero.pre}Idle4-{hero.hero}')
    own = pitch(idle + '.npz', json.load(open(idle + '.plan.json', encoding='utf-8'))['hero_fbx'])
    own = float(np.median(own) - np.median(mocap(hero.pre + 'Idle4', frames(hero, 'Idle4'))))
    own = own if abs(own) > 3 else 0.0
    rest = float(np.median(amounts(hero, 'Idle4', seen['Idle4']))) - own
    for c in shorts:
        clip = hero.s['clips'][c]
        if clip['kind'] == 'death':
            deg, count[c] = rest * np.clip(1 - np.arange(FALL + 1) / FALL, 0, 1), [0, 0]
        else:
            deg = amounts(hero, c, seen[c], count) - own
        if clip['kind'] not in ('idle', 'run', 'death') or c in ('Idle6', 'Idle10'):  # 這些片開頭是從待機接過來的
            w = np.clip(np.arange(len(deg)) / BLEND, 0, 1)
            deg = rest + (deg - rest) * w
        f = os.path.join(folder, f'{hero.pre}{c}-{hero.hero}.npz')
        raw = os.path.join(hero.work, 'retargeted', os.path.basename(f))
        fbx = json.load(open(raw[:-4] + '.plan.json', encoding='utf-8'))['hero_fbx']
        size = len(np.load(f)['lq'])
        deg = np.pad(deg[:size], (0, max(size - len(deg), 0)), mode='edge')
        if clip['kind'] == 'run':  # 跑步扶正時頭已經跟著抬了一些
            deg = np.maximum(deg - np.median(pitch(f, fbx) - pitch(raw, fbx)), 0)
        over = np.maximum(pitch(f, fbx) + deg - pitch(f, fbx, 'spine_03') - BACK, 0).max()
        if over > 0:
            deg = np.minimum(deg, deg.max() - over)
        before = pitch(f, fbx)
        lift(f, fbx, deg, f)
        now = pitch(f, fbx)
        jump = float(abs(np.diff(now - before)).max())
        nod = float(abs(np.diff(now, 2)).max() - abs(np.diff(before, 2)).max())  # 抬頭之後多出來的抖動
        off = 0.0
        if clip['kind'] != 'death':
            at, keys = frames(hero, c), sorted(int(k) for k in seen[c])
            want = np.interp(at, keys, [seen[c][str(k)][0] for k in keys])
            n = min(len(want), len(now))
            late = slice(min(BLEND, n - 1), n)
            off = float(np.median(now[:n][late] - want[:n][late]))
        print(f'{c} 抬頭 {np.median(deg):.0f}°（{deg.min():.0f}～{deg.max():.0f}）、頭 {np.median(before):.0f}° → {np.median(now):.0f}°、'
              f'補值 {count[c][0]}/{count[c][1]}、每格最多變 {jump:.1f}°、多出的抖動 {nod:+.1f}°、和原片差 {off:+.0f}°', flush=True)
        if (jump > JUMP or nod > 2 or abs(off) > OFF) and not clip.get('head_ok'):
            bad.append(c)
    if bad:
        raise RuntimeError('頭會抖、點頭或和原片差太多，要人看：' + '、'.join(bad) + '（看過要放行，在規格那一支寫 "head_ok": "理由"）')


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    from hero import Hero
    h = Hero(os.path.abspath(sys.argv[1]))
    for c, s in measure(h, sys.argv[2:] or [c for c, v in h.s['clips'].items() if v['kind'] != 'death']).items():
        d = amounts(h, c, s)
        print(f'{h.hero} {c} 抬頭 {np.median(d):.0f}°（{d.min():.0f}～{d.max():.0f}）')
