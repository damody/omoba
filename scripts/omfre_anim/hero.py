"""一位英雄的動作，從原片到離線檢查，全程不開 Unreal（W15）。流程照 docs/character_pipeline/showreel-workflow.md。

  python -I scripts/omfre_anim/hero.py prep  <規格.json> [片…]   原片 → 動補（FlowHMR）→ 2D 關節
  python -I scripts/omfre_anim/hero.py bake  <規格.json> [片…]   剪格 → 烘焙 → 重定向 → 修出手朝向 → 姿勢圖 → 武器逐格檢查
  python -I scripts/omfre_anim/hero.py sheet <規格.json>         六招全程並排圖、出手格 12～17 圖

規格：{"hero", "prefix": "Fh_XxxYyy_R39", "work": 輸出資料夾, "takes": {短名: 原片 mp4}, "clips": {成片短名: {
  "from": 原片短名, "kind": "idle"|"run"|"strike"|"skill"|"hit"|"death", 另依種類：
  strike：src [起, 命中, 迄]（原片格號）；skill：src [起, 迄]、step；hit／death：first、last（動補格號）}}}
"""
import json
import os
import shutil
import subprocess
import sys
import threading
from concurrent.futures import ThreadPoolExecutor

import cv2
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
PY = os.path.join(ROOT, 'target', 'flowhmr', 'venv', 'Scripts', 'python.exe')
LUA = os.path.join(ROOT, 'tools', 'lua', 'lua.exe')
HIT = 14  # 成片的出手格（0.467 秒）
COLORS = {'shaft': 'green', 'tip': [140, 175, 120, 255, 60, 255]}
shared = threading.Lock()


def load(p):
    return json.load(open(p, encoding='utf-8'))


class Hero:
    def __init__(self, spec):
        self.s = load(spec)
        self.hero, self.pre, self.work = self.s['hero'], self.s['prefix'], os.path.join(ROOT, self.s['work'])
        for d in ('log', 'rt', 'diag', 'check', 'pool'):
            os.makedirs(os.path.join(self.work, d), exist_ok=True)

    def run(self, tag, *args, env=None):
        log = os.path.join(self.work, 'log', tag + '.log')
        with open(log, 'w', encoding='utf-8') as f:
            r = subprocess.run([str(a) for a in args], cwd=ROOT, stdout=f, stderr=subprocess.STDOUT,
                               env={**os.environ, 'PYTHONIOENCODING': 'utf-8', 'OPENBLAS_NUM_THREADS': '1', **(env or {})})
        text = open(log, encoding='utf-8', errors='replace').read()
        return r.returncode, text

    def must(self, tag, *args):
        rc, text = self.run(tag, *args)
        if rc:
            raise RuntimeError(f'{tag} 失敗：' + ' '.join([l for l in text.splitlines() if not l.startswith('\t')][-3:])[-500:])
        return text

    def clip(self, *args, tag):
        return self.must(tag, LUA, 'scripts/flowhmr_clip.lua', *args)

    # ---- 原片 → 動補
    def colors(self, names):
        """追蹤色要登記原片名和剪接後的片名（漏登時離線檢查照樣全過）。"""
        p = os.path.join(ROOT, 'scripts', 'flowhmr_prop_colors.json')
        with shared:
            text = open(p, encoding='utf-8', newline='').read()
            have = json.loads(text)
            add = ''.join(f',\n "{n}": {json.dumps(COLORS)}' for n in names if n not in have)
            if add:
                at = text.rstrip().rindex('}')
                text = text[:at].rstrip() + add + '\n}' + ('\n' if text.endswith('\n') else '')
                json.loads(text)
                open(p, 'w', encoding='utf-8', newline='').write(text)

    def prep(self, only):
        for short, mp4 in self.s['takes'].items():
            name = self.pre + short
            src = os.path.join(ROOT, mp4)
            if only and short not in only or not os.path.isfile(src):
                continue
            video = os.path.join(ROOT, 'target/flowhmr/videos', name + '.mp4')
            if not os.path.exists(video):
                shutil.copyfile(src, video)
            self.colors([name] + [self.pre + c for c, v in self.s['clips'].items() if v['from'] == short])
            if not os.path.isfile(os.path.join(ROOT, 'target/flowhmr/motions', name + '.npz')):
                self.clip('infer', '--name', name, '--static-camera', '--wait-live-lock', 7200, tag=short + '_infer')
            if not os.path.isfile(os.path.join(ROOT, 'target/flowhmr/sam2d', name + '.json')):
                v = cv2.VideoCapture(video)
                n = int(round(v.get(7) / v.get(5) * 30)) + 1
                self.must(short + '_sam2d', PY, '-I', 'scripts/flowhmr_sam2d.py', '--name', name, '--frames', ','.join(map(str, range(n))))
            print(short, '動補與 2D 關節完成', flush=True)

    # ---- 剪格：影片、動作、相機、2D 關節、手標用同一張格表
    def compose(self, short, base, table):
        b, s = self.pre + base, self.pre + short
        fh, out = os.path.join(ROOT, 'target/flowhmr'), os.path.join(ROOT, 'third_party/flowhmr/output')
        o = os.path.join(out, s)
        os.makedirs(o, exist_ok=True)
        cap, frames = cv2.VideoCapture(os.path.join(out, b, b + '_30fps.mp4')), []
        while True:
            ok, f = cap.read()
            if not ok:
                break
            frames.append(f)
        n, (h, w) = len(frames), frames[0].shape[:2]
        assert max(table) < n, f'{short} 格表超出原片（{max(table)} / {n}）'
        v30 = os.path.join(o, s + '_30fps.mp4')
        p = subprocess.Popen([shutil.which('ffmpeg'), '-y', '-v', 'error', '-f', 'rawvideo', '-pix_fmt', 'bgr24', '-s', f'{w}x{h}', '-r', '30', '-i', '-',
                              '-c:v', 'libx264', '-crf', '10', '-pix_fmt', 'yuv420p', v30], stdin=subprocess.PIPE)
        for i in table:
            p.stdin.write(frames[i].tobytes())
        p.stdin.close()
        assert p.wait() == 0
        shutil.copyfile(v30, os.path.join(fh, 'videos', s + '.mp4'))

        def npz(src, dst):
            z, new = np.load(src, allow_pickle=True), {}
            for k in z.files:
                a = z[k]
                new[k] = a[table] if a.ndim and a.shape[0] == n else (np.array(len(table), a.dtype) if k == 'num_frames' else a)
            np.savez(dst, **new)
        npz(os.path.join(fh, 'motions', b + '.npz'), os.path.join(fh, 'motions', s + '.npz'))
        for f in (b + '_bbox.npz', b + '_static_camera.npz', 'flowhmr_latest.npz'):
            if os.path.exists(os.path.join(out, b, f)):
                npz(os.path.join(out, b, f), os.path.join(o, f.replace(b, s)))
        d = load(os.path.join(fh, 'sam2d', b + '.json'))
        d['frames'] = {str(i): d['frames'][str(f)] for i, f in enumerate(table) if str(f) in d['frames']}
        d['video_mtime'] = os.path.getmtime(os.path.join(fh, 'videos', s + '.mp4'))
        json.dump(d, open(os.path.join(fh, 'sam2d', s + '.json'), 'w'))
        p = os.path.join(ROOT, 'scripts', 'flowhmr_prop_hints.json')
        with shared:
            raw = open(p, encoding='utf-8', newline='').read()
            hints = json.loads(raw)
            marks = (hints.get(b) or {}).get('_marks') or {}
            if marks:
                hints[s] = {'_marks': {str(i): marks[str(f)] for i, f in enumerate(table) if str(f) in marks}}
                open(p, 'w', encoding='utf-8', newline='').write(json.dumps(hints, ensure_ascii=False, indent=1) + ('\n' if raw.endswith('\n') else ''))
        json.dump(table, open(os.path.join(self.work, 'log', short + '_frames.json'), 'w'))

    # ---- 烘焙 → 重定向 → 紀錄
    def bake(self, short, args):
        name = self.pre + short
        self.clip('bake', '--name', name, *args, tag=short + '_bake')
        self.clip('retarget', '--name', name, '--hero', self.hero, '--one-hand', '--engine', 'omfre', '--retarget-dir', os.path.join(self.work, 'rt'),
                  tag=short + '_retarget')

    def diag(self, short, *extra):
        self.must(short + '_diag', PY, '-I', 'scripts/omfre_anim/diag.py', '--rt', os.path.join(self.work, 'rt'), '--out',
                  os.path.join(self.work, 'diag'), *extra, f'{self.pre}{short}-{self.hero}')
        return load(os.path.join(self.work, 'diag', f'{self.pre}{short}-{self.hero}', 'render.json'))

    def facing(self, short, seconds):
        """命中朝向：和 HBFF 同一算法（scripts/flowhmr_contact_facing.py）。"""
        sys.path.insert(0, os.path.join(ROOT, 'scripts'))
        import flowhmr_contact_facing as m
        name = self.pre + short
        with shared:
            m.contact_slot = lambda *_: ('attack', seconds)
            return m.contact_facing(ROOT, name, self.hero, self.diag(short, '--no-images')['diag_armed'],
                                    load(os.path.join(ROOT, 'target/flowhmr/baked', name + '.json')))

    def one(self, short):
        c = self.s['clips'][short]
        idle = os.path.join(ROOT, 'target/flowhmr/motions', self.pre + 'Idle4.npz').replace('\\', '/') + '@150'
        start = ['--start-pose', idle]
        note, kind = '', c['kind']
        if kind == 'idle' or kind == 'run':
            self.compose(short, c['from'], list(range(0, 301)))
            self.bake(short, c['bake'] + (start if c.get('start') else []))
        elif kind in ('hit', 'death'):
            if c['from'] != short:
                self.compose(short, c['from'], list(range(0, 301)))
            self.bake(short, c['bake'] + start)
        else:
            if kind == 'strike':
                t = self.must(short + '_tab', PY, '-I', 'scripts/flowhmr_tab.py', '--src-frame', *c['src'], '--clip', self.pre + c['from'])
                table = [int(x) for x in t.strip().splitlines()[-1].split(',')]
                hit, back, blend = HIT, 5, 8
            else:
                a, b = (int(round(x * 1.25)) for x in c['src'])
                table = list(range(a, b, c.get('step', 2)))
                hit, back, blend = len(table) // 2, 2, 4
            if 'table' in c:
                table = c['table']
            self.compose(short, c['from'], table)
            last = len(table) - 1
            base = ['--first', 0, '--last', last, '--face-frame', hit, '--root-motion', 'inplace', *start, '--start-blend-frames', c.get('blend', blend),
                    '--face-ramp-start', 0, '--face-ramp-from', 0, '--face-ramp-end-back', back, *c.get('bake', [])]
            self.clip('bake', '--name', self.pre + short, *base, tag=short + '_bake0')
            own = load(os.path.join(ROOT, 'target/flowhmr/baked', self.pre + short + '.json'))['facing_deg']
            phi, best = c.get('phi', 0.0), None
            for _ in range(4):
                turn = round((88 + phi - own + 180) % 360 - 180, 1)
                self.bake(short, base + ['--face-turn', turn])
                yaw = self.facing(short, round(hit / 30, 3)).get('yaw_deg')
                note = f'出手偏角 {yaw}（φ {phi:.1f}）'
                if yaw is None or abs(yaw) <= 8:
                    break
                phi -= yaw
        self.diag(short)
        rc, text = self.run(short + '_check', PY, '-I', 'scripts/flowhmr_weapon_check.py', '--name', self.pre + short, '--hero', self.hero, '--out',
                            os.path.join(self.work, 'check', short), '--every', 2 if kind == 'strike' else 6, '--size-pool-dir', os.path.join(self.work, 'pool'),
                            '--frames-dir', os.path.join(self.work, 'diag', f'{self.pre}{short}-{self.hero}'))
        line = next((l for l in reversed(text.splitlines()) if l.startswith('weapon check')), text[-300:])
        print(f'{short} {note} | {line[:700]}', flush=True)

    def all(self, only):
        names = [n for n in self.s['clips'] if not only or n in only]
        for n in [n for n in names if n == 'Idle4']:
            self.one(n)

        def safe(n):
            try:
                self.one(n)
            except Exception as e:
                print(f'{n} 沒完成：{e}', flush=True)
                return n
        with ThreadPoolExecutor(6) as ex:
            bad = [x for x in ex.map(safe, [n for n in names if n != 'Idle4']) if x]
        return bad

    def sheet(self):
        from PIL import Image, ImageDraw, ImageFont
        font = ImageFont.truetype('C:/Windows/Fonts/msjh.ttc', 26)
        strikes = [(n, c) for n, c in self.s['clips'].items() if c['kind'] == 'strike']
        for tag, keys in (('六招全程', range(4, 19, 2)), ('出手格', range(12, 18))):
            rows = []
            for n, c in strikes:
                ims = []
                for k in keys:
                    im = cv2.imread(os.path.join(self.work, 'diag', f'{self.pre}{n}-{self.hero}', f'{self.hero}_{k:03d}_armed_lit.png'))
                    if im is None:
                        break
                    h, w = im.shape[:2]
                    ims.append(cv2.resize(im[:int(h * .72), w // 6:w * 5 // 6], (300, int(300 * h * .72 / (w * 2 / 3)))))
                if len(ims) < len(keys):
                    continue
                pil = Image.fromarray(cv2.cvtColor(np.hstack(ims), cv2.COLOR_BGR2RGB))
                d = ImageDraw.Draw(pil)
                d.text((6, 4), c.get('label', n), font=font, fill=(255, 0, 0))
                for i, k in enumerate(keys):
                    d.text((i * 300 + 230, 4), f'{k}' + ('★' if k == HIT else ''), font=font, fill=(255, 0, 0))
                rows.append(np.array(pil))
            if rows:
                out = os.path.join(self.work, tag + '.jpg')
                Image.fromarray(np.vstack(rows)).save(out, quality=88)
                print(out)


def main():
    step, spec, only = sys.argv[1], Hero(sys.argv[2]), sys.argv[3:]
    if step == 'prep':
        spec.prep(only)
    elif step == 'bake':
        return 1 if spec.all(only) else 0
    elif step == 'sheet':
        spec.sheet()
    else:
        sys.exit('prep、bake 或 sheet')


if __name__ == '__main__':
    sys.exit(main())
