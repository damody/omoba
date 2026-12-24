"""武器逐格檢查要讀的遊戲姿勢紀錄與圖片，不經 Unreal（取代 flowhmr_clip.lua diag）。

  python -I scripts/omfre_anim/diag.py --rt <重定向資料夾> --baked <烘焙資料夾> --out <輸出根目錄> [--drawn] [--every N] <片>-<英雄> …

讀 run.py 留下的計畫檔、報告與 .npz，寫 <輸出>/<片>-<英雄>/render.json（欄位、鏡頭與原本相同）和每格一張 960×720 的圖。
圖是自己畫的（骨架帶動模型、平光、每個三角形取一個貼圖顏色），只供核對姿勢與武器；成品畫面看 omfre。
--drawn 掛遊戲畫出來的武器大小（交付影片用），計畫檔要有 weapon_drawn。
"""
import argparse
import glob
import json
import math
import os
import sys

import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(1, os.path.join(HERE, '..'))
import fbx_io  # noqa: E402
import rig as R  # noqa: E402
import unreal_shim  # noqa: E402

W, H, FOV = 960, 720, 50.0


class Body:
    """模型的頂點、三角形、權重與每個三角形的顏色。"""

    def __init__(self, path, rig):
        s = fbx_io.Scene(path)
        geos = [i for i, n in s.by_id.items() if n.name == 'Geometry' and n.get('Vertices')]
        ids, up, rest = R._bones(s), R._up(s.settings), s.rest()
        at = {b: k for k, b in enumerate(ids)}
        self.v, self.tri, self.w, self.color, base = [], [], [], [], 0
        for g in geos:
            n = s.by_id[g]
            node = next(d for d, _ in s.links[g] if d in s.models)
            v = np.asarray(n.get('Vertices').props[0], float).reshape(-1, 3)
            v = ((up @ rest[node]) @ np.c_[v, np.ones(len(v))].T).T[:, :3] * [1, -1, 1]
            w = np.zeros((len(v), len(rig.names)))
            for skin, _ in s.children.get(g, ()):
                for c, _ in s.children.get(skin, ()) if s.by_id[skin].name == 'Deformer' else ():
                    cl = s.by_id[c]
                    bone = next((b for b, _ in s.children.get(c, ()) if b in at), None)
                    if bone is not None and cl.get('Indexes'):
                        np.add.at(w[:, at[bone]], np.asarray(cl.get('Indexes').props[0]), np.asarray(cl.get('Weights').props[0]))
            w /= np.maximum(w.sum(1, keepdims=True), 1e-9)
            idx = np.asarray(n.get('PolygonVertexIndex').props[0]).copy()
            ends = np.where(idx < 0)[0]
            idx[ends] = -idx[ends] - 1
            corner, a = [], 0
            for e in ends:
                corner += [(a, k, k + 1) for k in range(a + 1, e)]
                a = e + 1
            corner = np.array(corner)
            self.v.append(v), self.w.append(w), self.tri.append(idx[corner] + base)
            self.color.append(self._colors(path, n, idx, corner))
            base += len(v)
        self.v, self.w, self.tri, self.color = (np.concatenate(x) for x in (self.v, self.w, self.tri, self.color))
        self.offset = R.qrot(R.qinv(rig.gq)[None], self.v[:, None] - rig.gp[None])  # 頂點在每根骨頭裡的位置
        top = np.argsort(-self.w, 1)[:, :4]
        self.top, self.tw = top, np.take_along_axis(self.w, top, 1)
        self.to = np.take_along_axis(self.offset, top[..., None], 1)

    @staticmethod
    def _colors(path, geo, idx, corner):
        uv = geo.get('LayerElementUV')
        files = glob.glob(path[:-4] + '.fbm/*') + glob.glob(os.path.join(os.path.dirname(path), '*asecolor*'))
        files = [f for f in files if f.lower().endswith(('.png', '.jpg', '.jpeg'))]
        files.sort(key=lambda f: (not any(k in os.path.basename(f).lower() for k in ('base', 'color', 'albedo', 'diffuse')), f))
        img = cv2.imdecode(np.fromfile(files[0], np.uint8), cv2.IMREAD_COLOR) if files and uv else None
        if img is None:
            return np.full((len(corner), 3), 150.0)
        c = np.asarray(uv.get('UV').props[0], float).reshape(-1, 2)
        k = np.asarray(uv.get('UVIndex').props[0]) if uv.get('UVIndex') else np.arange(len(idx))
        if uv.get('MappingInformationType').props[0].startswith('ByVert'):
            k = k[idx]
        m = c[k[corner]].mean(1) % 1.0
        return img[((1 - m[:, 1]) * (img.shape[0] - 1)).astype(int), (m[:, 0] * (img.shape[1] - 1)).astype(int)].astype(float)

    def pose(self, gq, gp):
        return (self.tw[..., None] * (R.qrot(gq[self.top], self.to) + gp[self.top])).sum(1)


def camera(x, height, reach, pitch=-6.0):
    dist = 0.9 * 1.15 * reach / math.tan(math.radians(19.3))
    aim = 0.62 * height - dist * math.tan(math.radians(6.0))
    q = np.array(unreal_shim.Rotator(roll=0, pitch=pitch, yaw=-90).quaternion().tup())
    ax = [list(map(float, R.qrot(q, np.eye(3)[i]))) for i in range(3)]
    return {'p': [x, dist, aim - dist * math.tan(math.radians(pitch))], 'q': list(map(float, q)), 'x': ax[0], 'y': ax[1], 'z': ax[2],
            'fov': FOV, 'w': W, 'h': H}


def draw(cam, parts):
    """parts：[(世界頂點, 三角形, 顏色)]。由遠到近塗三角形。"""
    p, f, r, u = (np.array(cam[k]) for k in 'pxyz')
    k = W / 2 / math.tan(math.radians(FOV / 2))
    img = np.full((H, W, 3), (196, 200, 204), np.uint8)
    ground = []
    for a in np.arange(-300, 301, 50.0):
        ground += [((a, -300), (a, 250)), ((-300, a), (300, a))]
    cx = p[0]
    for a, b in ground:
        q = np.array([[a[0] + cx, a[1], 0], [b[0] + cx, b[1], 0]]) - p
        z = q @ f
        if (z > 5).all():
            s = np.stack([W / 2 + k * (q @ r) / z, H / 2 - k * (q @ u) / z], -1)
            cv2.line(img, tuple(int(c) for c in s[0]), tuple(int(c) for c in s[1]), (176, 180, 184), 1, cv2.LINE_AA)
    polys, depth, cols = [], [], []
    sun = np.array([0.35, 0.6, 0.72])
    sun /= np.linalg.norm(sun)
    for v, tri, col in parts:
        d = v - p
        z = d @ f
        s = np.stack([W / 2 + k * (d @ r) / z, H / 2 - k * (d @ u) / z], -1)
        t = v[tri]
        n = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        n *= -np.sign((n * (t[:, 0] - p)).sum(1, keepdims=True))  # 朝鏡頭那面
        polys.append(s[tri]), depth.append(z[tri].mean(1))
        cols.append(np.clip(col * (0.55 + 0.75 * np.maximum(n @ sun, 0))[:, None], 0, 255))
    polys, depth, cols = np.concatenate(polys), np.concatenate(depth), np.concatenate(cols)
    fixed = np.round(polys * 16).astype(np.int32)
    for i in np.argsort(-depth):
        cv2.fillConvexPoly(img, fixed[i], cols[i], cv2.LINE_8, 4)
    return img


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--rt', required=True)
    a.add_argument('--baked', default=os.path.join(HERE, '..', '..', 'target', 'flowhmr', 'baked'))
    a.add_argument('--out', required=True)
    a.add_argument('--drawn', action='store_true')
    a.add_argument('--every', type=int, default=1)
    a.add_argument('--no-images', action='store_true')
    a.add_argument('clips', nargs='+')
    o = a.parse_args()
    unreal = unreal_shim.install()
    for c in o.clips:
        clip, hero = c.rsplit('-', 1)
        os.environ['OM_FLOWHMR_RETARGET_PLAN'] = os.path.abspath(os.path.join(o.rt, c + '.plan.json'))
        import importlib
        import run
        importlib.reload(run)
        unreal.VertexID = run._VertexID
        al = run.algorithms()
        plan, done = al.plan, json.load(open(os.path.join(o.rt, c + '.json'), encoding='utf-8'))
        assert done['success'], c
        al.weapon_mesh = lambda spec: run._MeshDesc(spec['fbx'])
        rig = R.load_rig(plan['hero_fbx'])
        rig.skeleton = rig
        d = np.load(os.path.join(o.rt, c + '.npz'))
        gq, gp = R.to_global(rig.parent, d['lq'], d['lp'])
        undo = float(json.load(open(os.path.join(o.baked, clip + '.json'), encoding='utf-8')).get('facing_deg') or 0)
        yaw = math.radians(90 - done['facing']['hero_deg'] + undo)
        turn = np.array([0, 0, math.sin(yaw / 2), math.cos(yaw / 2)])
        gq, gp = R.qmul(turn, gq), R.qrot(turn, gp) + [1500, 0, 0]
        size = float(done.get('hero_ref_head_cm') or 170)
        cam = camera(1500, size, size)
        body = Body(plan['hero_fbx'], rig)
        out = os.path.join(o.out, c)
        os.makedirs(out, exist_ok=True)
        low = {n.lower(): i for i, n in enumerate(rig.names)}
        xf = lambda k, b: {'p': list(map(float, gp[k, low[b]])), 'q': list(map(float, gq[k, low[b]]))}
        weapons = []
        for key, track in (('weapon', 'weapon_aim'), ('weapon2', 'weapon_aim_2')):
            w = plan.get(key)
            if not w:
                continue
            drawn = plan.get('weapon_drawn' if key == 'weapon' else 'weapon_drawn2') if o.drawn else None
            spec = al.fist_spec(rig, dict(w, **drawn) if drawn else w)
            pitch, yw, roll = spec['rotation_deg']
            q0 = np.array(spec.get('grip_q') or unreal.Rotator(roll=roll, pitch=pitch, yaw=yw).quaternion().tup(), float)
            mesh = al.weapon_mesh(spec)
            tri = _weapon_triangles(spec['fbx'])
            weapons.append((spec, q0, np.array(spec['translation_cm'], float), np.array(spec.get('scale_xyz') or (spec['scale'],) * 3, float),
                            mesh.v, tri, (done.get('grip_track') or {}).get(track)))
        ref = lambda b: {'p': list(map(float, rig.gp[low[b]])), 'q': list(map(float, rig.gq[low[b]]))}
        hand = plan['weapon']['bone'] if plan.get('weapon') else 'hand_r'
        sides = [hand[-2:]] + [s for s in ('_r', '_l') if s != hand[-2:]]
        res = {'success': True, 'engine': 'omfre-anim', 'camera_pitch_deg': -6.0, 'out_dir': out, 'pose_probe': {}, 'stills': [],
               'diag_rest': {b + s: ref(b + s) for s in sides for b in ('hand', 'lowerarm')}, 'diag_frames': {'cameras': {'armed': cam}},
               'fist_frames': {h: al.fist_frame(rig, h) for h in ('hand_l', 'hand_r')}}
        for old in glob.glob(os.path.join(out, '*_armed_lit.*')):
            os.remove(old)
        hide = done.get('weapon_drop_key')
        for k in range(len(gq)):
            parts = [(body.pose(gq[k], gp[k]), body.tri, body.color)] if not o.no_images and k % o.every == 0 else None
            for wi, (spec, q0, t0, sc, v, tri, track) in enumerate(weapons):
                q1, t1 = q0, t0
                if track:
                    g = np.array(track['q'][min(k, len(track['q']) - 1)], float)
                    piv = np.array(track['pivot'], float)
                    q1, t1 = R.qmul(g, q0), piv + R.qrot(g, t0 - piv)
                b = low[spec['bone']]
                wq = R.qmul(gq[k, b], q1)
                world = lambda x: gp[k, b] + R.qrot(gq[k, b], t1) + R.qrot(wq, np.asarray(x, float) * sc)
                cz = float(plan['weapon2' if wi else 'weapon'].get('center_z') or 0)
                side = spec['bone'][-2:]
                other = 'hand_l' if side == '_r' else 'hand_r'
                order = [spec['bone'], 'lowerarm' + side, 'upperarm' + side, other, 'spine_03']
                order += [x for x in ('pelvis', 'neck_01', 'head', 'upperarm_l', 'lowerarm_l', 'hand_l', 'upperarm_r', 'lowerarm_r', 'hand_r', 'thigh_l',
                                      'calf_l', 'foot_l', 'thigh_r', 'calf_r', 'foot_r') if x not in order]
                axes = R.qrot(wq, np.eye(3) * sc)
                axes = axes / np.linalg.norm(axes, axis=1, keepdims=True)
                res.setdefault('diag_armed_2' if wi else 'diag_armed', {})[str(k)] = {
                    'min_x': world([v[:, 0].min(), 0, cz]).tolist(), 'max_x': world([v[:, 0].max(), 0, cz]).tolist(),
                    'bones': {x: xf(k, x) for x in order if x in low}, 'axes': {n: axes[i].tolist() for i, n in enumerate('xyz')}}
                if parts and not (hide is not None and k >= hide):
                    parts.append((world(v), tri, np.full((len(tri), 3), (225.0, 225.0, 230.0))))
            if parts:
                name = f'{hero}_{k:03d}_armed_lit.png'
                cv2.imencode('.png', draw(cam, parts), [cv2.IMWRITE_PNG_COMPRESSION, 1])[1].tofile(os.path.join(out, name))
                res['stills'].append(name)
            res['pose_probe'][str(k)] = {'hero': {n: round(float(gp[k, low[n.lower()], 2]), 1) for n in ('Head', 'hand_r', 'hand_l', 'pelvis')}}
        json.dump(res, open(os.path.join(out, 'render.json'), 'w', encoding='utf-8'), indent=1)
        print(f'{c}：{len(gq)} 格 → {out}')


def _weapon_triangles(path):
    s, out, base = fbx_io.Scene(path), [], 0
    for n in s.by_id.values():
        if n.name == 'Geometry' and n.get('Vertices'):
            idx = np.asarray(n.get('PolygonVertexIndex').props[0]).copy()
            ends = np.where(idx < 0)[0]
            idx[ends] = -idx[ends] - 1
            a = 0
            for e in ends:
                out += [(idx[a] + base, idx[k] + base, idx[k + 1] + base) for k in range(a + 1, e)]
                a = e + 1
            base += len(n.get('Vertices').props[0]) // 3
    return np.array(out)


if __name__ == '__main__':
    main()
