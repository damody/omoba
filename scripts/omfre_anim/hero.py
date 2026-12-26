"""一位英雄的動作，從原片到離線檢查，全程不開 Unreal（W15）。流程照 docs/character_pipeline/showreel-workflow.md。

  python -I scripts/omfre_anim/hero.py prep  <規格.json> [片…]   原片 → 動補（FlowHMR）→ 2D 關節
  python -I scripts/omfre_anim/hero.py bake  <規格.json> [片…]   剪格 → 烘焙 → 重定向 → 修出手朝向 → 姿勢圖 → 武器逐格檢查
  python -I scripts/omfre_anim/hero.py sheet <規格.json>         六招全程並排圖、出手格 12～17 圖

規格：{"hero", "prefix": "Fh_XxxYyy_R39", "work": 輸出資料夾, "takes": {短名: 原片 mp4}, "clips": {成片短名: {
  "from": 原片短名, "kind": "idle"|"run"|"strike"|"skill"|"hit"|"death", 另依種類：
  strike：src [起, 命中, 迄]（原片格號）；skill：src [起, 迄]、step；hit／death：first、last（動補格號）}}}
選填：hold："one"（內定，單手刀）、"both"（雙手刀）、"pole"（雙手長柄）、"gun"（雙手火槍，命中改看開槍格）、"bow"（左手弓，命中是放箭格，原片朝畫面右）；
      ranged：近身武器打遠程普攻（砍出刀光），出手格與時間照火槍；
      stance：待機側身幾度（正值讓武器指向的偏角增加；看 `game` 前先量武器偏角）；
      visuals：還沒進正式武器表的英雄，自己的一份 moba_tripo_hero_visuals.lua（烘焙與武器軌改放在 work 裡，不寫共用資料夾）；
      tip：武器尖端的追蹤色；attachment：現在空手的英雄要拿的武器（om_content::Attachment），`bind` 會寫進覆寫檔。
"""
import contextlib
import json
import math
import msvcrt
import os
import re
import shutil
import subprocess
import sys
import time
import threading
from concurrent.futures import ThreadPoolExecutor

import cv2
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
if os.path.join(ROOT, 'scripts', 'omfre_anim') not in sys.path:  # python -I 不會自己加；torso、head 要用
    sys.path.insert(1, os.path.join(ROOT, 'scripts', 'omfre_anim'))
PY = os.path.join(ROOT, 'target', 'flowhmr', 'venv', 'Scripts', 'python.exe')
LUA = os.path.join(ROOT, 'tools', 'lua', 'lua.exe')
GAME_PACKAGE = os.environ.get('OMFRE_GAME_PACKAGE') or os.path.join(ROOT, 'omfre/target/packages/omfre-windows.omp')  # 換過模型、還沒進正式套件的英雄要指到新的
HIT = 14  # 成片的出手格（0.467 秒）
FIRE = 12  # 火槍的開槍格（0.4 秒）：前搖結束就出子彈，後座接在後面
# 雙手武器的兩臂怎麼配合武器（規格的 "arms"，`batch.py tune` 會逐支試出最好的）：右手讓多少、照原片的手距／肘向／伸展。
ARMS = {'share': 'OM_TWOHAND_ARMS_SHARE', 'spacing': 'OM_TWOHAND_SRC_SPACING', 'pole': 'OM_TWOHAND_SRC_POLE', 'reach': 'OM_TWOHAND_REACH_MATCH'}
COLORS = {'shaft': 'green', 'tip': [140, 175, 120, 255, 60, 255]}
shared = threading.Lock()


def load(p):
    return json.load(open(p, encoding='utf-8'))


def replace_text(path, text):
    """一次換檔：直接覆寫時，別的程序會讀到寫到一半的空檔。"""
    with open(path + '.w15.tmp', 'w', encoding='utf-8', newline='') as f:
        f.write(text)
    for wait in range(100):  # 別的程序正在讀時 Windows 不准換檔
        try:
            return os.replace(path + '.w15.tmp', path)
        except PermissionError:
            time.sleep(.1)
    raise PermissionError(path)


@contextlib.contextmanager
def file_lock(path):
    """兩位英雄同時跑時互斥；程序結束（含當機）作業系統會自己放掉。"""
    with open(path, 'a+b') as f:
        while True:
            try:
                f.seek(0)
                msvcrt.locking(f.fileno(), msvcrt.LK_LOCK, 1)
                break
            except OSError:
                continue
        try:
            yield
        finally:
            f.seek(0)
            msvcrt.locking(f.fileno(), msvcrt.LK_UNLCK, 1)


class Hero:
    def __init__(self, spec):
        self.s = load(spec)
        self.hero, self.pre, self.work = self.s['hero'], self.s['prefix'], os.path.join(ROOT, self.s['work'])
        self.once, self.tables = threading.Lock(), {}
        self.hold = self.s.get('hold', 'one')
        self.ranged = self.hold in ('gun', 'bow') or bool(self.s.get('ranged'))
        self.hit = FIRE if self.ranged else HIT
        self.baked, self.trial = os.path.join(ROOT, 'target/flowhmr/baked'), {}
        if self.s.get('visuals'):
            self.baked = os.path.join(self.work, 'baked')
            self.trial = {'OM_TRIAL_VISUALS': os.path.join(ROOT, self.s['visuals']), 'OM_TRIAL_BAKED': self.baked, 'OM_TRIAL_PROP': os.path.join(self.work, 'prop')}
        for d in ('log', 'retargeted', 'diag', 'check', 'pool', 'baked', 'prop'):
            os.makedirs(os.path.join(self.work, d), exist_ok=True)

    def run(self, tag, *args, env=None, cwd=ROOT):
        log = os.path.join(self.work, 'log', tag + '.log')
        with open(log, 'w', encoding='utf-8') as f:
            r = subprocess.run([str(a) for a in args], cwd=cwd, stdout=f, stderr=subprocess.STDOUT,
                               env={**os.environ, 'PYTHONIOENCODING': 'utf-8', 'OPENBLAS_NUM_THREADS': '1', 'OMP_NUM_THREADS': '4', 'MKL_NUM_THREADS': '4', 'OM_SOLE_REST': self.pre + 'Idle4', **({} if tag.endswith('_infer') else self.trial), **(env or {})})
        text = open(log, encoding='utf-8', errors='replace').read()
        return r.returncode, text

    def must(self, tag, *args, env=None):
        rc, text = self.run(tag, *args, env=env)
        if rc:
            raise RuntimeError(f'{tag} 失敗（結束碼 {rc}）：' + ' '.join([l for l in text.splitlines() if not l.startswith('\t')][-3:])[-500:])
        return text

    def clip(self, *args, tag, env=None):
        return self.must(tag, LUA, 'scripts/flowhmr_clip.lua', *args, env=env)

    # ---- 原片 → 動補
    def colors(self, names):
        """追蹤色要登記原片名和剪接後的片名（漏登時離線檢查照樣全過）。"""
        p = os.path.join(ROOT, 'scripts', 'flowhmr_prop_colors.json')
        with shared, file_lock(os.path.join(ROOT, 'target', 'w15', 'prop_colors.lock')):
            text = open(p, encoding='utf-8', newline='').read()
            have = json.loads(text)
            colors = {**COLORS, **({'tip': self.s['tip']} if 'tip' in self.s else {})}
            add = ''.join(f',\n "{n}": {json.dumps(colors)}' for n in names if n not in have)
            if add:
                at = text.rstrip().rindex('}')
                text = text[:at].rstrip() + add + '\n}' + ('\n' if text.endswith('\n') else '')
                json.loads(text)
                replace_text(p, text)

    def prep(self, only):
        """動補一次拿鎖做 5 支（模型只載入一次，別條線能在批次之間插進來）；2D 關節不用鎖，隨到隨做。"""
        names = {}
        for short, mp4 in self.s['takes'].items():
            src = os.path.join(ROOT, mp4)
            if only and short not in only or not os.path.isfile(src):
                continue
            names[short] = name = self.pre + short
            video = os.path.join(ROOT, 'target/flowhmr/videos', name + '.mp4')
            if not os.path.exists(video):
                shutil.copyfile(src, video)
            self.colors([name] + [self.pre + c for c, v in self.s['clips'].items() if v['from'] == short])

        def joints(short):
            self.joints(short, self.wanted(short))
            print(short, '動補與 2D 關節完成', flush=True)

        done = [s for s in names if os.path.isfile(os.path.join(ROOT, 'target/flowhmr/motions', names[s] + '.npz'))]
        todo = [s for s in names if s not in done]
        with ThreadPoolExecutor(2) as ex:
            jobs = [ex.submit(joints, s) for s in done]
            for i in range(0, len(todo), 5):
                part = todo[i:i + 5]
                also = ['--also', ','.join(names[s] for s in part[1:])] if part[1:] else []
                self.clip('infer', '--name', names[part[0]], '--static-camera', '--wait-live-lock', 7200, *also, tag=part[0] + '_infer')
                jobs += [ex.submit(joints, s) for s in part]
            for j in jobs:
                j.result()

    def wanted(self, short):
        """成片會用到這支原片的哪些格（前後各多留 4 格，微調切點時不用重算）。"""
        out = set()
        for clip, c in self.s['clips'].items():
            if c['from'] != short:
                continue
            table = self.table(clip)
            if len(table) > 200:  # 整支都剪進來的，只算烘焙的那一段；循環片的長度由工具自己找，多留一段
                at = lambda k, d: int(c['bake'][c['bake'].index(k) + 1]) if k in c['bake'] else d
                table = range(at('--first', 0), at('--last', at('--first', 0) + 150) + 1)
            out |= {f + d for f in table for d in range(-4, 5)}
        return sorted(f for f in out if 0 <= f <= 300)

    def joints(self, short, frames):
        """原片這些格的 2D 關節；算過的留著，只補缺的。"""
        name = self.pre + short
        path = os.path.join(ROOT, 'target/flowhmr/sam2d', name + '.json')
        have = load(path)['frames'] if os.path.isfile(path) else {}
        frames = [f for f in frames if str(f) not in have]
        if frames:
            self.must(short + '_sam2d', PY, '-X', 'utf8', '-I', 'scripts/flowhmr_sam2d.py', '--name', name, '--frames', ','.join(map(str, frames)))

    def table(self, short):
        """成片每一格取原片（動補 30 fps）的哪一格。"""
        with self.once:  # 幾支片同時做時會互相問到同一張表
            if short not in self.tables:
                self.tables[short] = self.cut(short)
            return self.tables[short]

    def cut(self, short):
        c = self.s['clips'][short]
        if 'table' in c:
            return c['table']
        if c['kind'] == 'strike' and self.hold in ('gun', 'bow'):
            # 起手到開槍平均分到 FIRE 格，之後 1 倍速留住後座。
            a, b, z = (x * 1.25 for x in c['src'])
            table = [round(a + (b - a) * i / FIRE) for i in range(FIRE + 1)]
            return table + list(range(table[-1] + 1, min(round(z), table[-1] + 21) + 1))
        if c['kind'] == 'strike':
            t = self.must(short + '_tab', PY, '-X', 'utf8', '-I', 'scripts/flowhmr_tab.py', '--src-frame', *c['src'], '--clip', self.pre + c['from'])
            return [int(x) for x in t.strip().splitlines()[-1].split(',')][HIT - self.hit:]  # 遠程揮砍：起手少兩格，出手對上出彈
        if 'src' in c:  # 原片格的一段或幾段，中間靜止的剪掉
            return [k for a, b in c['src'] for k in range(round(a * 1.25), round(b * 1.25), c.get('step', 2 if c['kind'] == 'skill' else 1))]
        return list(range(0, 301))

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
        d['video_mtime'] = os.path.getmtime(v30)  # 檢查器對的是 output 這一份
        json.dump(d, open(os.path.join(fh, 'sam2d', s + '.json'), 'w'))
        p = os.path.join(ROOT, 'scripts', 'flowhmr_prop_hints.json')
        with shared, file_lock(os.path.join(ROOT, 'target', 'w15', 'prop_hints.lock')):
            raw = open(p, encoding='utf-8', newline='').read()
            hints = json.loads(raw)
            given = hints.get(b) or {}
            if given:
                pick = lambda d: {str(i): d[str(f)] for i, f in enumerate(table) if str(f) in d}
                hints[s] = {**{k: pick(v) if k in ('_marks', '_lean') else v for k, v in given.items() if k.startswith('_')}, **pick(given)}
                replace_text(p, json.dumps(hints, ensure_ascii=False, indent=1) + ('\n' if raw.endswith('\n') else ''))
        json.dump(table, open(os.path.join(self.work, 'log', short + '_frames.json'), 'w'))

    # ---- 烘焙 → 重定向 → 紀錄
    def bake(self, short, args):
        name = self.pre + short
        self.clip('bake', '--name', name, *args, tag=short + '_bake')
        self.retarget(short)

    def retarget(self, short):
        name = self.pre + short
        self.clip('retarget', '--name', name, '--hero', self.hero, *(['--one-hand'] if self.hold == 'one' else []), '--engine', 'omfre', '--retarget-dir', os.path.join(self.work, 'retargeted'),
                  tag=short + '_retarget', env={ARMS[k]: str(v) for k, v in self.s['clips'][short].get('arms', {}).items()})
        if self.s['clips'][short]['kind'] == 'death':
            self.ground(short)

    def ground(self, short):
        """倒地後身體陷進地面時整個人抬高到剛好貼地。只看最低的 3% 頂點：裙甲、披風的一個角低一點看不出來，為它抬高反而會讓人浮起來。"""
        sys.path.insert(1, os.path.join(ROOT, 'scripts', 'omfre_anim'))
        import rig as R
        from diag import Body
        base = os.path.join(self.work, 'retargeted', f'{self.pre}{short}-{self.hero}')
        plan = load(base + '.plan.json')
        rig = R.load_rig(plan['hero_fbx'])
        body, z = Body(plan['hero_fbx'], rig), dict(np.load(base + '.npz'))
        gq, gp = R.to_global(rig.parent, z['lq'], z['lp'])
        low = np.array([np.percentile(body.pose(a, b)[:, 2], 3) for a, b in zip(gq, gp)])
        need = np.maximum(0, -low)
        if need.max() < .5:
            return
        # 前後 4 格漸進，任何一格都不少於它需要的高度。
        n, w = len(need), 1 - np.arange(5) / 5
        lift = np.array([max(need[j] * w[abs(j - k)] for j in range(max(0, k - 4), min(n, k + 5))) for k in range(n)])
        pelvis = rig.names.index('pelvis')
        lp, up = z['lp'].copy(), np.zeros((n, 3))
        up[:, 2] = lift
        parent = rig.parent[pelvis]
        if parent >= 0:  # 換到父骨自己的座標
            up = R.qrot(R.qinv(gq[:, parent]), up)
        lp[:, pelvis] += up
        z['lp'] = lp
        np.savez(base + '.npz', **z)
        after = R.to_global(rig.parent, z['lq'], lp)[1]
        assert abs((after[:, pelvis] - gp[:, pelvis])[:, 2] - lift).max() < .01, '抬高的方向不對'
        print(f'{short} 倒地貼地：最多抬高 {lift.max():.1f}（英雄模型單位），{int((need > 0).sum())} 格', flush=True)

    def diag(self, short, *extra):
        self.must(short + '_diag', PY, '-X', 'utf8', '-I', 'scripts/omfre_anim/diag.py', '--rt', os.path.join(self.work, 'retargeted'), '--baked', self.baked, '--out',
                  os.path.join(self.work, 'diag'), *extra, f'{self.pre}{short}-{self.hero}')
        return load(os.path.join(self.work, 'diag', f'{self.pre}{short}-{self.hero}', 'render.json'))

    def facing(self, short, seconds):
        """命中朝向：和 HBFF 同一算法（scripts/flowhmr_contact_facing.py）。弓看箭線（拉弦的手腕→握弓的手腕）。"""
        if self.hold == 'bow':
            with shared:
                bones = self.diag(short, '--no-images')['diag_armed'][str(round(seconds * 30))]['bones']
            way = np.subtract(bones['hand_l']['p'], bones['hand_r']['p'])
            own = load(os.path.join(self.baked, self.pre + short + '.json'))['facing_deg']
            yaw = round(-((math.degrees(math.atan2(way[1], way[0])) - own + 270 + 180) % 360 - 180), 1)
            return {'yaw_deg': yaw, 'blade_deg': yaw, 'reach_cm': round(float(np.linalg.norm(way)), 1)}
        sys.path.insert(0, os.path.join(ROOT, 'scripts'))
        import flowhmr_contact_facing as m
        name = self.pre + short
        with shared:
            m.contact_slot = lambda *_: ('attack', seconds)
            m.weapon_of = lambda *_: ('hand_r', self.hold in ('pole', 'gun'))  # 長柄與火槍看武器本身的指向
            armed, baked = self.diag(short, '--no-images')['diag_armed'], load(os.path.join(self.baked, name + '.json'))
            got = m.contact_facing(ROOT, name, self.hero, armed, baked)
        key = armed[str(round(seconds * 30))]
        way = np.subtract(key['max_x'], key['min_x'])
        got['blade_deg'] = round(-((math.degrees(math.atan2(way[1], way[0])) - baked['facing_deg'] + 270 + 180) % 360 - 180), 1)
        return got

    def one(self, short):
        self.make(short)
        import torso  # 駝背在這裡擋下，不靠眼睛（協調者 2026-12-25）
        for _ in range(2):  # 有些片補一次還差一點，再補一次；總共超過 8 度 straighten 會停下來
            more = torso.of(self, short)[2]
            if abs(more) <= torso.LIMIT or self.s['clips'][short].get('lean_ok'):
                break
            # 固定的扶正之外還有剩（每位、每支都不同，靜止骨架算不出來）：照量到的差補進脊椎後靠，重烘一次。
            print(f'{short} 軀幹還差 {more:+.1f}°，自動補進脊椎再烘一次', flush=True)
            self.straighten(short, more)
            self.make(short)
        torso.gate(self, short)

    def straighten(self, short, more):
        """flowhmr_styles.lua 的 SPINE_LEAN（骨盆以上往後靠幾度）加上 more；已經有值的疊加。"""
        path, name = os.path.join(ROOT, 'scripts', 'flowhmr_styles.lua'), self.pre + short
        with file_lock(os.path.join(ROOT, 'target', 'w15', 'styles.lock')):
            text = open(path, encoding='utf-8', newline='').read()
            old = re.search(rf'(?m)^(M\.SPINE_LEAN=\{{.*?)\b{name}=\{{([-\d.,]+)\}},', text)
            total = round(more + (float(old.group(2).split(',')[0]) if old else 0), 1)
            if abs(total) > 8:  # 協調者 2026-12-26：再多可能是把真的彎腰修掉
                raise RuntimeError(f'{short} 要補 {total:+.1f}°，超過 8°，先對原片看是不是真的彎腰')
            if old:
                text = text[:old.start(2)] + f'{total},{total},{total}' + text[old.end(2):]
            else:
                text = text.replace('M.SPINE_LEAN={', f'M.SPINE_LEAN={{{name}={{{total},{total},{total}}},', 1)
            replace_text(path, text)

    def make(self, short):
        c = self.s['clips'][short]
        # 起手姿勢＝待機循環的第一格；待機片其他時間的刀可能放得很低，接起來會跳。
        rest = os.path.join(self.baked, self.pre + 'Idle4.json')
        rest = 0 if short == 'Idle4' else load(rest)['loop']['start']
        idle = os.path.join(ROOT, 'target/flowhmr/motions', self.pre + 'Idle4.npz').replace('\\', '/') + f'@{rest}'
        start = ['--start-pose', idle]
        note, kind = '', c['kind']
        # stance：側身站的英雄（長柄、雙手刀、火槍）整個人轉這麼多度，武器才大致朝前；攻擊從同一個朝向開始轉到目標。
        stance = self.s.get('stance', 0)
        side = ['--face-turn', stance] if stance else []
        table = self.table(short)
        if kind in ('strike', 'skill', 'death'):
            self.joints(c['from'], [f for f in self.wanted(c['from']) if f in set(table)])
        if kind == 'idle' or kind == 'run':
            self.compose(short, c['from'], table)
            self.bake(short, c['bake'] + (start if c.get('start') else []) + ([] if kind == 'run' else side))
        elif kind in ('hit', 'death'):
            if c['from'] != short:
                self.compose(short, c['from'], table)
            self.bake(short, c['bake'] + start + side)
        else:
            if kind == 'strike':
                hit, back, blend = self.hit, 5, 6 if self.hold in ('gun', 'bow') else 8
            else:  # hit 是出招那一格（原片格號）
                hit = min(range(len(table)), key=lambda i: abs(table[i] - c['hit'] * 1.25))
                back, blend = 2, 4
            self.compose(short, c['from'], table)
            last = len(table) - 1
            base = ['--first', 0, '--last', last, '--face-frame', hit, '--root-motion', 'inplace', *start, '--start-blend-frames', c.get('blend', blend),
                    '--face-ramp-start', stance, '--face-ramp-from', 0, '--face-ramp-end-back', back, *c.get('bake', [])]
            self.clip('bake', '--name', self.pre + short, *base, tag=short + '_bake0')
            own = load(os.path.join(self.baked, self.pre + short + '.json'))['facing_deg']
            phi = c.get('phi', -180.0 if self.hold == 'bow' else 0.0)  # 弓的原片朝畫面右拍
            for _ in range(4):
                turn = round((88 + phi - own + 180) % 360 - 180, 1)
                self.bake(short, base + ['--face-turn', turn])
                face = self.facing(short, round(hit / 30, 3))
                yaw, way = face.get('yaw_deg'), face['blade_deg']
                note = f'出手偏角 {yaw}（拳頭離肩 {face.get("reach_cm")} 公分）、刀 {way}（φ {phi:.1f}）'
                if kind != 'strike' or yaw is None:  # 技能不一定用握刀手出招，照原片的方向就好
                    break
                # 雙手握的武器以武器的指向為準（拳頭常收在身側，照拳頭轉會把刀轉偏）。單手刀：拳頭留在命中朝向的規則內（±16°，留 2° 餘裕），其餘盡量讓刀指向正前方。拳頭離肩膀水平不到 20 公分時方向沒有意義，規則本來就不判。
                more = -way if self.hold != 'one' or (face.get('reach_cm') or 99) < 20 else min(max(-way, -14 - yaw), 14 - yaw)
                if abs(more) < 2:
                    break
                phi += more
        self.diag(short)
        self.check(short, note)

    def check(self, short, note=''):
        kind = self.s['clips'][short]['kind']
        rc, text = self.run(short + '_check', PY, '-X', 'utf8', '-I', 'scripts/flowhmr_weapon_check.py', '--name', self.pre + short, '--hero', self.hero, '--out',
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
        with ThreadPoolExecutor(4) as ex:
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
                    d.text((i * 300 + 230, 4), f'{k}' + ('★' if k == self.hit else ''), font=font, fill=(255, 0, 0))
                rows.append(np.array(pil))
            if rows:
                out = os.path.join(self.work, tag + '.jpg')
                Image.fromarray(np.vstack(rows)).save(out, quality=88)
                print(out)

    # ---- 進 omfre：匯出、預覽檔、全槽檢查、朝向表、每支並排影片
    def game(self, only):
        """`shot` 是 om-world 的離線工具（omfre/target/w15/shot.exe，或 OMFRE_SHOT 指定）。"""
        shot = os.environ.get('OMFRE_SHOT') or os.path.join(ROOT, 'omfre/target/w15/shot.exe')
        names = [n for n in self.s['clips'] if not only or n in only]
        out = os.path.join(self.work, 'game')
        # 跑步的前傾超過上限就扶正（使用者 2026-12-25）；檢查器仍對原本的重定向結果。
        sys.path.insert(1, os.path.join(ROOT, 'scripts', 'omfre_anim'))
        from upright import cap_run
        final = os.path.join(self.work, 'final')
        os.makedirs(final, exist_ok=True)
        for n in names:
            src = os.path.join(self.work, 'retargeted', f'{self.pre}{n}-{self.hero}.npz')
            if self.s['clips'][n]['kind'] == 'run':
                before, after = cap_run(src, load(src[:-4] + '.plan.json')['hero_fbx'], os.path.join(final, os.path.basename(src)))
                print(f'{n} 前傾 {before:.1f}° → {after:.1f}°', flush=True)
            else:
                shutil.copyfile(src, os.path.join(final, os.path.basename(src)))
        if self.s.get('head'):  # 動補把頭估得太低，照原片抬回來（head.py）
            import head
            head.apply(self, names, final)
        if self.hold == 'bow':  # 倒地後弓平放，不要插進地面
            from lay import lay_bow
            for n in names:
                if self.s['clips'][n]['kind'] == 'death':
                    f = os.path.join(final, f'{self.pre}{n}-{self.hero}.npz')
                    r = lay_bow(f, load(os.path.join(self.work, 'retargeted', os.path.basename(f)[:-4] + '.plan.json'))['hero_fbx'], self.s['attachment'])
                    print(f'{n} 倒地的弓：' + ('本來就平' if r is None else f'和地面夾角 {r[0]:.0f}° → {r[1]:.0f}°（第 {r[2]}～{r[3]} 格放下）'), flush=True)
        self.must('export', PY, '-X', 'utf8', '-I', 'scripts/omfre_anim/export.py', '--rt', final, '--out', os.path.join(out, 'anim'),
                  *[f'{self.pre}{n}-{self.hero}' for n in names])
        rows = []
        for n in names:
            c = self.s['clips'][n]
            row = {'hero': self.hero, 'slot': c['slot'], 'file': f'anim/{self.hero}/{self.pre}{n}.fbx', 'loop': c['kind'] in ('idle', 'run')}
            if c['kind'] == 'strike':
                row.update(impact_seconds=0.4, contact_seconds=0.6 if self.hold == 'gun' else None, end_seconds=c.get('end', 0.95)) if self.ranged else row.update(impact_seconds=0.267, contact_seconds=0.467, end_seconds=0.8)
            elif c['slot'] == 'cast':
                row['end_seconds'] = 0.8
            rows.append(row)
        preview = os.path.join(out, 'preview.json')
        json.dump({'clips': rows}, open(preview, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
        root = os.path.join(ROOT, 'omfre')
        for step, args in (('clip', ['--columns', 8, '--views', 'side,game']), ('check', ['--only', self.hero]), ('rows', ['--only', self.hero])):
            rc, text = self.run('game_' + step, shot, step, os.path.join(out, step), '--root', root, '--package', GAME_PACKAGE, '--clips', preview, *args, cwd=root)
            print(step, rc, text[-900:].strip(), flush=True)
            if rc:
                raise RuntimeError(f'{step} 失敗，資料夾裡的圖是舊的')

    # ---- 交付影片：原片｜omfre 側面｜omfre 遊戲視角
    def film(self, only):
        from PIL import Image, ImageDraw, ImageFont
        shot = os.environ.get('OMFRE_SHOT') or os.path.join(ROOT, 'omfre/target/w15/shot.exe')
        out, font = os.path.join(self.work, 'film'), ImageFont.truetype(os.path.join(os.environ['WINDIR'], 'Fonts', 'msjh.ttc'), 22)
        shots = {v: os.path.join(out, v) for v in ('side', 'game')}
        for view, folder in shots.items():
            self.must('film_' + view, shot, 'clip', folder, '--root', os.path.join(ROOT, 'omfre'), '--package', GAME_PACKAGE, '--clips', os.path.join(self.work, 'game', 'preview.json'), '--frames', '--views', view)
        for n, c in self.s['clips'].items():
            if only and n not in only:
                continue
            name = self.pre + n
            baked = load(os.path.join(self.baked, name + '.json'))
            table = (baked.get('speed') or {}).get('source_frames')
            cap, src = cv2.VideoCapture(os.path.join(ROOT, 'third_party/flowhmr/output', name, name + '_30fps.mp4')), []
            while (got := cap.read())[0]:
                src.append(got[1])
            checks = {r['clip_frame']: r for r in load(next(os.path.join(d, f) for d, _, fs in os.walk(os.path.join(self.work, 'check', n)) for f in fs if f.endswith('.json')))['rows']}
            rel = f'{self.hero}_{c["slot"]}_{name}'
            count = len(os.listdir(os.path.join(shots['side'], rel)))
            loops = {'strike': 4, 'skill': 2, 'hit': 2, 'death': 1, 'run': 3, 'idle': 2 if n == 'Idle4' else 1}[c['kind']]
            mp4 = os.path.join(out, f'{self.hero}_{n}.mp4')
            p = subprocess.Popen([shutil.which('ffmpeg'), '-y', '-v', 'error', '-f', 'rawvideo', '-pix_fmt', 'bgr24', '-s', '1680x620', '-r', '30', '-i', '-',
                                  '-c:v', 'libx264', '-crf', '16', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', mp4], stdin=subprocess.PIPE)
            strike, pages = c['kind'] == 'strike', []
            for k in range(count):
                f = int(round(table[min(k, len(table) - 1)])) if table else baked['first'] + k
                a = src[min(f, len(src) - 1)]
                scale = min(720 / a.shape[1], 540 / a.shape[0])
                a = cv2.resize(a, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
                page = np.full((620, 1680, 3), 24, np.uint8)
                y, x = 60 + (540 - a.shape[0]) // 2, (720 - a.shape[1]) // 2
                page[y:y + a.shape[0], x:x + a.shape[1]] = a
                for i, view in enumerate(('side', 'game')):
                    page[60:600, 720 + 480 * i:1200 + 480 * i] = cv2.imread(os.path.join(shots[view], rel, f'{k:04}.png'))[:, -480:]
                img = Image.fromarray(page[:, :, ::-1])
                d, r = ImageDraw.Draw(img), checks.get(k)
                hit = '　←命中格' if strike and k == self.hit else ''
                angle = f'　武器角度差 {r["diff_deg"]:.0f}°' if r and r.get('diff_deg') is not None else ''
                d.text((12, 6), f'{n}（{c["slot"]}）第 {k} 格{hit}{angle}', font=font, fill=(255, 220, 120) if hit else (235, 235, 235))
                for x, t in ((12, '原片（Grok，武器長度不判）'), (732, 'omfre 側面'), (1212, 'omfre 遊戲視角')):
                    d.text((x, 32), t, font=font, fill=(170, 190, 210))
                pages.append(np.asarray(img)[:, :, ::-1].tobytes())
            for turn in range(loops):
                for k, page in enumerate(pages):
                    # 攻擊的最後一輪放慢到四分之一，才看得清楚每一格。
                    for _ in range(4 if strike and turn == loops - 1 else 1):
                        p.stdin.write(page)
                for _ in range(0 if c['kind'] in ('idle', 'run') else 8):
                    p.stdin.write(pages[-1])
            p.stdin.close()
            assert p.wait() == 0
            print(mp4, flush=True)

    # ---- 實機用：外加的資產套件與動作槽綁定
    def pack(self):
        """`game/<英雄>.omp`（om-client `-om-more-packages`）與 `game/bindings.json`（同呈現對照表的 animations）。"""
        import hashlib
        tool = os.environ.get('OMFRE_PACK') or os.path.join(ROOT, 'omfre/target/w5/release/om-pack.exe')
        out, entries, slots = os.path.join(self.work, 'game'), [], {}
        rel = lambda f: os.path.relpath(f, ROOT).replace('\\', '/')
        sha = lambda f: hashlib.sha256(open(f, 'rb').read()).hexdigest()
        for row in load(os.path.join(out, 'preview.json'))['clips']:
            fbx = os.path.join(out, row['file'])
            side = fbx[:-4] + '.json'
            info = load(side)
            entries.append({'aliases': [info['source']], 'bytes': os.path.getsize(fbx), 'file': rel(fbx), 'id': f'anim/{self.hero}/{info["name"]}', 'kind': 'animation',
                            'model': f'omfue/SourceArt/Characters/TripoV1/{self.hero}/{self.hero}.fbx', 'sha256': sha(fbx), 'sidecar': {'file': rel(side), 'sha256': sha(side)}})
            slots[row['slot']] = {'asset': info['source'], 'start_seconds': 0.0, 'end_seconds': row.get('end_seconds') and min(row['end_seconds'], info['seconds']), 'impact_seconds': row.get('impact_seconds'),
                                  'contact_seconds': row.get('contact_seconds'), 'loop': row['loop'], 'lunge': None, 'next_slot': None,
                                  'weapon_look': None, 'weapon_from_seconds': None, 'weapon_to_seconds': None}
        manifest = os.path.join(out, 'manifest.json')
        json.dump({'schema': 'omfre.export-manifest.v1', 'root': '主 repo 根目錄', 'entries': entries, 'builtin': [], 'absent': [], 'missing': []},
                  open(manifest, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
        json.dump({self.hero: slots}, open(os.path.join(out, 'bindings.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
        package = os.path.join(out, self.hero + '.omp')
        print(self.must('pack', tool, 'build', '--platform', 'windows', '--root', ROOT, '--manifest', manifest, '--only', self.pre, '--out', package)[-600:])
        print(self.must('pack_check', tool, 'check', package)[-300:])

    def bind(self, tables, target=None):
        """把動作檔收進 `omfre/target/w15/export`，並寫進 om-content 的動作綁定覆寫檔（格式：omfre/docs/spec/animation-overrides.md）。

        `target`：先寫到別的檔試。`tables`：沒有覆寫時的呈現對照表（om-content 建置輸出的 presentation.json），用來記下取代了哪個原綁定。
        """
        import datetime
        import shutil
        export = os.path.join(ROOT, 'omfre/target/w15/export')
        target, manifest = target or os.path.join(ROOT, 'client/crates/om-content/data/animation-overrides.json'), os.path.join(export, 'manifest.json')
        body = next(u['body'] for u in load(tables)['units'] if u['kind'] == 'Hero' and u['id'] == self.hero)
        body, worn = body['animations'], body['attachments']
        mine, slots = load(os.path.join(self.work, 'game/manifest.json')), load(os.path.join(self.work, 'game/bindings.json'))[self.hero]
        book = load(target) if os.path.exists(target) else {'schema': 'omfre.animation-overrides.v1', 'clips': {}, 'overrides': []}
        old = {row['slot']: row for row in book['overrides'] if row['hero'] == self.hero}
        whole = load(manifest) if os.path.exists(manifest) else {**mine, 'entries': []}
        whole['entries'] = [e for e in whole['entries'] if not e['id'].startswith(f'anim/{self.hero}/{self.pre}')]
        for e in mine['entries']:
            files = {}
            for key, src in (('fbx', e['file']), ('json', e['sidecar']['file'])):
                files[key] = f'omfre/target/w15/export/{e["id"]}.{key}'
                os.makedirs(os.path.dirname(os.path.join(ROOT, files[key])), exist_ok=True)
                shutil.copyfile(os.path.join(ROOT, src), os.path.join(ROOT, files[key]))
            whole['entries'].append({**e, 'file': files['fbx'], 'sidecar': {**e['sidecar'], 'file': files['json']}})
            book['clips'][e['aliases'][0]] = {'file': files['fbx'], 'sha256': e['sha256'], 'seconds': load(os.path.join(ROOT, files['json']))['seconds']}
        rows = [row for row in book['overrides'] if row['hero'] != self.hero]
        for slot, animation in slots.items():
            was = body.get(slot, {}).get('asset')
            if was == animation['asset']:
                raise RuntimeError(f'{tables} 已經套過覆寫，要給沒有覆寫的那一份')
            row = {'hero': self.hero, 'slot': slot, 'by': 'W15', 'date': str(datetime.date.today()),
                   'replaces': was and {'asset': was, 'mixamo': '_Mx_' in was}, 'animation': animation}
            if slot in old and old[slot]['animation'] == animation:
                row['date'] = old[slot]['date']
            rows.append(row)
        if self.s.get('attachment'):  # 現在空手的英雄：這套動作要拿的武器
            held = next((x['mesh'] for x in worn if x['id'] == 'weapon'), None)
            book['weapons'] = [w for w in book.get('weapons', []) if w['hero'] != self.hero] + [
                {'hero': self.hero, 'by': 'W15', 'date': str(datetime.date.today()), 'replaces': held, 'attachment': self.s['attachment']}]
        used = {row['animation']['asset'] for row in rows}
        book['clips'], book['overrides'] = {k: v for k, v in sorted(book['clips'].items()) if k in used}, rows
        whole['entries'].sort(key=lambda e: e['id'])
        for p, value in ((manifest, whole), (target, book)):
            replace_text(p, json.dumps(value, ensure_ascii=False, indent=1) + '\n')
        print(f'{self.hero}：{len(slots)} 個動作槽，其中 {sum(bool(r["replaces"] and r["replaces"]["mixamo"]) for r in rows if r["hero"] == self.hero)} 個原本是 Mixamo')


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    step, spec, only = sys.argv[1], Hero(sys.argv[2]), sys.argv[3:]
    if step == 'prep':
        spec.prep(only)
    elif step == 'bake':
        return 1 if spec.all(only) else 0
    elif step == 'check':
        with ThreadPoolExecutor(4) as ex:
            list(ex.map(spec.check, [n for n in spec.s['clips'] if not only or n in only]))
    elif step == 'sheet':
        spec.sheet()
    elif step == 'game':
        spec.game(only)
    elif step == 'film':
        spec.film(only)
    elif step == 'pack':
        spec.pack()
    elif step == 'bind':
        spec.bind(*only)
    else:
        sys.exit('prep、bake、check、sheet、game、film、pack 或 bind')


if __name__ == '__main__':
    sys.exit(main())
