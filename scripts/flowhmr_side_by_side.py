# 原片｜遊戲 並排（武器動補驗收）. Left: the Grok source frame the clip frame came from (mirrored when the motion is);
# right: the hero with the weapon as the game mounts it (flowhmr_clip.lua diag armed render). Each frame is labelled;
# every 0.2 s (6 frames) the tip direction (0-360, 0 = right, 90 = up) of the source and of the game from
# flowhmr_weapon_check.py is shown (巡檢 2026-11-20: the undirected 0-180 axis read 179.1° for a tip pointing right).
# The game picture is cropped so the hero fills it as much as the person fills the source (巡檢 2026-11-20: the small
# hero looked like another pose).
#   target/flowhmr/venv/Scripts/python.exe -I scripts/flowhmr_side_by_side.py --name Fh_Tamako_Attack --hero tamako \
#       --check <檢核.json> [--out <mp4>]
#   (target/flowhmr/land/side_by_side.py forwards here.)
#   (default out: target/驗收影片/武器動補/<英雄中文名>_<片名>.mp4, all in one flat folder)
import argparse
import json
import os
import subprocess

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # the repo root (this file is scripts/...)
FONT_PATH = os.path.join(os.environ.get('WINDIR') or os.environ.get('SystemRoot', ''), 'Fonts', 'msjh.ttc')
WORK = os.path.join(ROOT, 'target', 'flowhmr')
ap = argparse.ArgumentParser()
ap.add_argument('--name', required=True)
ap.add_argument('--hero', required=True)
ap.add_argument('--check', default=None)
ap.add_argument('--title', default='')
ap.add_argument('--out', default=None)
# 巡檢 2026-11-17: a note on the whole clip (e.g. 原片錯誤，待重拍) and per-frame human notes ({"12": "人工確認：刀被身體擋住"}).
ap.add_argument('--note', default='')
ap.add_argument('--manual', default=None)
# 巡檢 2026-11-18: a clip that has not passed (frames, by eye, size, jitter) goes to target/flowhmr/未過驗收/<英雄>_<片>.mp4,
# never into 武器動補/ (weapon-mocap 技能第 6 條: 有已知問題的片不放進給使用者看的資料夾).
ap.add_argument('--failed', action='store_true')
# 火槍 session 2026-11-18（雜賀 StageVolley）: a retimed volley skips 3-4 source frames per clip frame and Grok's muzzle
# flash lasts one frame, so the nearest frame missed two of three shots. --flash shows, per clip frame, the source frame
# with the most muzzle-flash pixels within the span that clip frame covers (the header names the frame shown).
ap.add_argument('--flash', action='store_true')
# 協調者 2026-11-20（方向 C 加長刀柄）：私人試驗的 diag 資料夾（預設 target/flowhmr/diag/<片>-<英雄>），以及遊戲畫面右下角的
# 柄尾特寫（柄尾附近放大，看加長的柄有沒有從身體另一側穿出去）。
ap.add_argument('--frames-dir', default=None)
ap.add_argument('--butt-inset', action='store_true')
ap.add_argument('--motion-weapon', action='store_true')
# 協調者 2026-11-20（雙手刀組：伊達借用的雜賀片掛成武士刀）: the hero's weapon set the clip is retarget with
# (flowhmr_clip.lua --weapon-set; add-to-game --set-clips). Default: worked out from moba_tripo_hero_visuals.lua (clip_set
# below); 'none' forces the hero's own weapon.
ap.add_argument('--weapon-set', default=None)
# 使用者 2026-11-30（巡檢轉達）「原影片｜舊版｜新版 6D」同時比對: --compare DIR=LABEL, once per game panel, each a diag
# folder (its <hero>_<k>_armed_lit.png, all rendered with the same diag camera), shown left to right after the source with
# their labels; the crop is worked out on the first one and used for all, so the panels line up. --still K|auto also
# writes that frame as a still beside the video (auto: the frame whose weapon end is highest in the first panel's render,
# the top of the swing).
ap.add_argument('--compare', action='append', default=None)
ap.add_argument('--still', default=None)
a = ap.parse_args()
COMPARE = [tuple(c_.split('=', 1)) if '=' in c_ else (c_, os.path.basename(os.path.normpath(c_))) for c_ in (a.compare or [])]
if COMPARE:
    a.frames_dir = COMPARE[0][0]
# 使用者 2026-11-17「輸出的影片要在同一個資料夾」: every side-by-side in one flat folder, <英雄中文名>_<片名>.mp4.
CN = {'tamako': '玉子', 'sasaki_kojiro': '佐佐木小次郎', 'date_masamune': '伊達政宗', 'asai_nagamasa': '淺井長政',
      'honda_tadakatsu': '本多忠勝', 'sanada_yukimura': '真田幸村', 'saika_magoichi': '雜賀孫市',
      'murakami_yoshikiyo': '村上義清', 'kojima_sadaoki': '小島貞興',
      'maeda_toshiie': '前田利家', 'maeda_keiji': '前田慶次', 'tokugawa_ieyasu': '德川家康', 'yamagata_masakage': '山縣昌景',
      'shimazu_yoshihiro': '島津義弘', 'inahime': '稻姬', 'nohime': '濃姬', 'hattori_hanzo': '服部半藏'}
if not a.out:
    short = a.name.split('_', 2)[-1] if a.name.count('_') >= 2 else a.name
    folder = os.path.join(ROOT, 'target', 'flowhmr', '未過驗收') if a.failed else os.path.join(ROOT, 'target', '驗收影片', '武器動補')
    a.out = os.path.join(folder, f"{CN.get(a.hero, a.hero)}_{short}.mp4")
os.makedirs(os.path.dirname(a.out), exist_ok=True)
# A private trial's bake (OM_TRIAL_BAKED, the folder the private clip.lua copies bake into; B 2026-11-24, 巡檢核准): its
# face_ramp is what the game body was turned by. Read from the shared baked/ instead, a C trial's ramp went undone and
# 山縣 CriticalT2 C 6, 9 read as the body off. Unset, the shared baked/ as before.
BAKED_DIR = os.environ.get('OM_TRIAL_BAKED') or os.path.join(WORK, 'baked')
baked = json.load(open(os.path.join(BAKED_DIR, a.name + '.json'), encoding='utf-8'))
speed = baked.get('speed') or {}
mapped = speed.get('source_frames') if baked.get('retime') and isinstance(speed.get('source_frames'), list) else None
first = speed.get('source_first') if isinstance(speed.get('source_first'), (int, float)) else (baked.get('first') or 0)
# A --speed cut without retime steps through the source by source_step per clip frame, as flowhmr_weapon_check.py
# source_frame30 does (佐佐木 session 2026-11-24: 山縣 CastT showed the wrong source frames).
step = speed['source_step'] if isinstance(speed.get('source_step'), (int, float)) else 1.0
synth = os.path.join(WORK, 'motions', a.name + '.synth.json')
mirror = os.path.isfile(synth) and json.load(open(synth, encoding='utf-8')).get('mirror') is True
cap = cv2.VideoCapture(os.path.join(WORK, 'videos', a.name + '.mp4'))
src_fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
source = []
while True:
    ok, f = cap.read()
    if not ok:
        break
    source.append(cv2.flip(f, 1) if mirror else f)
# 巡檢 2026-11-20（使用者「佐佐木的刀太短了」）: the game picture hangs the weapon as the game draws it
# (moba_tripo_hero_visuals.lua drawn_length / katana_hilt_kept), never the motion's shorter weapon that
# target/flowhmr/diag keeps for the weapon check. By default the drawn-weapon diag is rendered into
# target/flowhmr/diag_drawn (flowhmr_clip.lua diag --drawn-weapon --diag-root) when it is missing or older than the
# retarget; --motion-weapon keeps the old picture.
if a.frames_dir:
    frames_dir = a.frames_dir
elif a.motion_weapon:
    frames_dir = os.path.join(WORK, 'diag', f'{a.name}-{a.hero}')
else:
    # 協調者 2026-11-20: the auto render hangs the weapon set the clip was retargeted with (伊達's borrowed 雜賀 gun clips
    # came out with his katana, blade upright). A set clip renders into its own diag_drawn/<set>/ folder, and a cached render
    # whose drawn mesh is not the set's (or the hero's own) weapon renders again.
    import re as _re
    _vis = open(os.path.join(ROOT, 'scripts', 'lua_data', 'templates', 'moba_tripo_hero_visuals.lua'), encoding='utf-8').read()

    def _row(hero, head):
        # The hero's table `hero={<head>...}` with balanced braces (its weapon row starts {mesh=, its animations {idle=).
        for m_ in _re.finditer(r'\n\s*' + _re.escape(hero) + r'=\{' + head, _vis):
            i_, depth = m_.end() - len(head) - 1, 0
            for j_ in range(i_, len(_vis)):
                depth += {'{': 1, '}': -1}.get(_vis[j_], 0)
                if depth == 0:
                    return _vis[i_:j_ + 1]
        return ''

    def _mesh(row):
        m_ = _re.match(r"\{mesh='([a-z0-9_]+)'", row)
        return m_.group(1) if m_ else None

    def clip_set(hero, name):
        # A set clip: the game plays it from a `<set>_...` slot (moba_tripo_hero_visuals.lua: 伊達 gun_attack =
        # Fh_SaikaMagoichi_Attack), or it is another hero's clip whose weapon is the set's (雜賀's matchlock clips that no
        # slot plays yet, Critical2/3, were retargeted with --weapon-set gun too).
        weapon = _row(hero, 'mesh=')
        sm = _re.search(r'sets=\{', weapon)
        if not sm:
            return None
        sets = dict(_re.findall(r"([a-z0-9_]+)=\{mesh='([a-z0-9_]+)'", weapon[sm.end():]))
        anims = _row(hero, 'idle=')
        for s_ in sets:
            if _re.search(r"\[?'?" + _re.escape(s_) + r"_[A-Za-z0-9_]+'?\]?=\{'" + _re.escape(name) + "'", anims):
                return s_
        pm = _re.match(r'Fh_([A-Za-z0-9]+)_', name)
        if pm:
            other = _re.sub(r'(?<!^)([A-Z])', r'_\1', pm.group(1)).lower()
            if other != hero:
                om = _mesh(_row(other, 'mesh='))
                for s_, mesh_ in sets.items():
                    if om == mesh_:
                        return s_
        return None

    wset = None if a.weapon_set == 'none' else (a.weapon_set or clip_set(a.hero, a.name))
    # 巡檢 2026-11-29（katana2h：伊達 GunIdleG2F 重算後右手的刀不見了）: an offhand set (伊達's gun, offhand=true) is held
    # beside the main weapon, not instead of it; its clips are retargeted with both (styles.OFFHAND), and the diag without
    # --weapon-set hangs the katana and the drawn gun (flowhmr_clip.lua weapon_drawn2). Only an explicit --weapon-set keeps it.
    if wset and not a.weapon_set and _re.search(_re.escape(wset) + r"=\{[^{}]*offhand=true", _row(a.hero, 'mesh=')):
        wset = None
    _wrow = _row(a.hero, 'mesh=')
    want_mesh = _mesh(_wrow)
    if wset:
        _sm = _re.search(r'sets=\{', _wrow)
        want_mesh = dict(_re.findall(r"([a-z0-9_]+)=\{mesh='([a-z0-9_]+)'", _wrow[_sm.end():] if _sm else '')).get(wset)
        if not want_mesh:
            raise SystemExit(f'{a.hero} has no weapon set {wset}')
    drawn_root = os.path.join(WORK, 'diag_drawn', wset) if wset else os.path.join(WORK, 'diag_drawn')
    frames_dir = os.path.join(drawn_root, f'{a.name}-{a.hero}')
    rt = os.path.join(WORK, 'retargeted', f'{a.name}-{a.hero}.json')
    rj = os.path.join(frames_dir, 'render.json')
    stale = not os.path.isfile(rj) or (os.path.isfile(rt) and os.path.getmtime(rj) < os.path.getmtime(rt))
    if not stale and want_mesh:
        # The drawn mesh is the set's weapon or its per-hero kept-hilt copy (weapon_katana_<hero>[:<set>]).
        got = ((json.load(open(rj, encoding='utf-8')).get('weapon_drawn') or {}).get('mesh')) or ''
        stale = bool(got) and not got.startswith(want_mesh)
    # 巡檢 2026-11-27（雜賀組：AimAttack 重出的 mp4 和 11-23 那支逐位元相同）: a cached render also stands only for the drawn
    # length and the drawn mesh file it was made with (ca341a07 changed 雜賀 0.40, 本多 1.19, 真田 1.28, 伊達 0.45, 佐佐木 0.50;
    # a katana's length is in its rebuilt weapon_katana_<hero> mesh). Both go into <frames>/drawn.json after a render; a
    # cache without it renders once more.
    def _drawn_sig(mesh_):
        def _table(name_):
            m_ = _re.search(r'local ' + name_ + r'=\{([^}]*)\}', _vis)
            return dict(_re.findall(r"\[?'?([a-z_]+(?::[a-z_]+)?)'?\]?=([0-9.]+|true)", m_.group(1))) if m_ else {}
        key_ = a.hero + (':' + wset if wset else '')
        row_ = _wrow
        if wset:
            _sm2 = _re.search(wset + r'=\{', _wrow)
            row_ = _wrow[_sm2.start():] if _sm2 else _wrow
        da_ = _re.match(r"[^{}]*?drawn_as='([a-z_:]+)'", row_[row_.find('{') + 1:] if '{' in row_ else '')
        if da_:
            key_ = da_.group(1)
        fbx_ = os.path.join(ROOT, 'omfue', 'SourceArt', 'Structures', 'TripoStaticV1', mesh_, mesh_ + '.fbx') if mesh_ else None
        sig_ = {'mesh': mesh_, 'drawn_length': _table('drawn_length').get(key_),
                'fbx_mtime': round(os.path.getmtime(fbx_), 1) if fbx_ and os.path.isfile(fbx_) else None}
        # 巡檢 2026-11-29（§2.6 伊達武器校正，katana2h 重產的並排和舊版逐像素相同）: the render also hangs the hero's other
        # drawn weapons (伊達's offhand gun, its drawn_length hero:set) and the calibrated sections (drawn_section). Only a
        # hero that has any of them gets these keys, so every other hero's cache stays valid.
        sets_ = {k: v for k, v in _table('drawn_length').items() if k.startswith(a.hero + ':')}
        def _nested(name_):
            # A table of per-key tables (drawn_section's {y=,z=}, drawn_grip_offset's {x,y,z}): this hero's rows, as text.
            out_ = {}
            ms_ = _re.search(r'local ' + name_ + r'=\{', _vis)
            if ms_:
                i_, depth = ms_.end() - 1, 0
                for j_ in range(i_, len(_vis)):
                    depth += {'{': 1, '}': -1}.get(_vis[j_], 0)
                    if depth == 0:
                        break
                for k_, body_ in _re.findall(r"\[?'?([a-z_]+(?::[a-z_]+)?)'?\]?=\{([^{}]*)\}", _vis[i_ + 1:j_]):
                    if k_ == a.hero or k_.startswith(a.hero + ':'):
                        out_[k_] = body_.replace(' ', '')
            return out_
        sec_ = {k_: dict(_re.findall(r'([a-z]+)=([0-9.]+)', b_)) for k_, b_ in _nested('drawn_section').items()}
        # drawn_grip_offset (§2.6 握法修正, 伊達's gun 1 cm palmward): a grip moved alone re-renders too (katana2h 2026-11-29:
        # GunIdleG2F came out pixel for pixel as before).
        off_ = _nested('drawn_grip_offset')
        if sets_:
            sig_['drawn_length_sets'] = sets_
        if sec_:
            sig_['drawn_section'] = sec_
        if off_:
            sig_['drawn_grip_offset'] = off_
        return sig_
    dj = os.path.join(frames_dir, 'drawn.json')
    if not stale and want_mesh:
        _got = ((json.load(open(rj, encoding='utf-8')).get('weapon_drawn') or {}).get('mesh')) or None
        _have = json.load(open(dj, encoding='utf-8')) if os.path.isfile(dj) else None
        stale = _have != _drawn_sig(_got)
        if stale:
            print(f'side_by_side: drawn cache {a.name}-{a.hero} made with {_have}, now {_drawn_sig(_got)}', flush=True)
    if stale:
        print(f'side_by_side: drawn diag {a.name}-{a.hero}' + (f' weapon set {wset}' if wset else ''), flush=True)
        subprocess.run([os.path.join(ROOT, 'tools', 'lua', 'lua.exe'), 'scripts/flowhmr_clip.lua', 'diag', '--name', a.name,
                        '--hero', a.hero, '--drawn-weapon', '--diag-root', drawn_root]
                       + (['--weapon-set', wset] if wset else [])
                       + ['--out', os.path.join(drawn_root, f'{a.name}-{a.hero}.mp4'),
                          '--wait-live-lock', '3600'], cwd=ROOT, check=True)
        if want_mesh:
            _got = ((json.load(open(rj, encoding='utf-8')).get('weapon_drawn') or {}).get('mesh')) or None
            json.dump(_drawn_sig(_got), open(dj, 'w', encoding='utf-8'), ensure_ascii=False)
n = baked['frames']
checks = {}
if a.check and os.path.isfile(a.check):
    for row in json.load(open(a.check, encoding='utf-8')).get('rows', []):
        checks[int(row['clip_frame'])] = row
try:
    font = ImageFont.truetype(FONT_PATH, 26)
    small = ImageFont.truetype(FONT_PATH, 22)
except OSError:
    font = small = ImageFont.load_default()
manual = {int(k): v for k, v in json.load(open(a.manual, encoding='utf-8')).items()} if a.manual else {}
H = 540
TOP = 90 + (40 if a.note else 0)
# One scratch folder per run (長槍 session 2026-11-17: every session now writes into one folder and the shared one raced).
tmp = os.path.join(os.path.dirname(a.out), f'_sbs_frames_{os.path.splitext(os.path.basename(a.out))[0]}_{os.getpid()}')
os.makedirs(tmp, exist_ok=True)
def src_at(k):
    sf = float(mapped[min(max(k, 0), len(mapped) - 1)]) if mapped else first + k * step
    return sf / 30.0 * src_fps


# ---- the game crop (巡檢 2026-11-20) --------------------------------------------------------------------------------
# The person's box on the source (FlowHMR's detector box, 30 fps video pixels, tight around the body) against the game
# hero's box from its bones projected with the diag camera (render.json). The head bone sits at the skull's base and the
# foot bones above the soles: the bone span grows by 23% upwards and 10% downwards (measured on 佐佐木 Hit frame 8).
# One zoom for the whole clip (the median), so the hero does not pulse; the centre follows the hero, placed where the
# person is on the source, smoothed over 9 frames.
SRC_W, SRC_H = source[0].shape[1], source[0].shape[0]
render = {}
try:
    render = json.load(open(os.path.join(frames_dir, 'render.json'), encoding='utf-8'))
except (OSError, ValueError):
    pass
cam = (render.get('diag_frames') or {}).get('cameras', {}).get('armed')
armed = render.get('diag_armed') or {}


def project(p):
    d_ = [p[i] - cam['p'][i] for i in range(3)]
    z = sum(d_[i] * cam['x'][i] for i in range(3))
    if z <= 1e-3:
        return None
    x = sum(d_[i] * cam['y'][i] for i in range(3))
    y = sum(d_[i] * cam['z'][i] for i in range(3))
    f_ = (cam['w'] / 2) / np.tan(np.radians(cam['fov']) / 2)
    return cam['w'] / 2 + x / z * f_, cam['h'] / 2 - y / z * f_


def game_box(k):
    bones = (armed.get(str(k)) or {}).get('bones') or {}
    pts = [q for q in (project(b['p']) for b in bones.values()) if q is not None] if cam else []
    if len(pts) < 8:
        return None
    xs, ys = [q[0] for q in pts], [q[1] for q in pts]
    span = max(ys) - min(ys)
    return min(xs), min(ys) - 0.23 * span, max(xs), max(ys) + 0.10 * span


FB = None
try:
    _fh = os.path.join(ROOT, 'third_party', 'flowhmr', 'output', a.name)
    FB = np.asarray(np.load(os.path.join(_fh, a.name + '_bbox.npz'))['bbox'], np.float64)
    _c30 = cv2.VideoCapture(os.path.join(_fh, a.name + '_30fps.mp4'))
    _s30 = SRC_H / (float(_c30.get(cv2.CAP_PROP_FRAME_HEIGHT)) or SRC_H)
    _c30.release()
    FB = FB * _s30
except (OSError, KeyError, ValueError):
    FB = None


def src_box(k):
    if FB is None:
        return None
    sf = float(mapped[min(max(k, 0), len(mapped) - 1)]) if mapped else first + k * step
    b = FB[min(len(FB) - 1, max(0, round(sf)))]
    x0, x1 = (SRC_W - b[2], SRC_W - b[0]) if mirror else (b[0], b[2])
    return x0, b[1], x1, b[3]


GB = [game_box(k) for k in range(n)]
SB = [src_box(k) for k in range(n)]
_fr = [(s[3] - s[1]) / SRC_H for s in SB if s] or [0.85]
_gh = [g[3] - g[1] for g in GB if g]
CROP_H = float(np.median(_gh)) / float(np.median(_fr)) if _gh else None
CROP_W = CROP_H * SRC_W / SRC_H if CROP_H else None


def _fill(vals):
    # Missing frames take the nearest known one.
    known = [i for i, v in enumerate(vals) if v is not None]
    return [vals[min(known, key=lambda j: abs(j - i))] for i in range(len(vals))] if known else vals


def _smooth(xs, w=9):
    return [float(np.mean(xs[max(0, i - w // 2):i + w // 2 + 1])) for i in range(len(xs))]


if CROP_H:
    GB, SB = _fill(GB), _fill(SB)
    # Where the person's centre is on the source, as a share of the frame; the crop puts the hero's centre there too.
    _rx = _smooth([((s[0] + s[2]) / 2 / SRC_W) if s else 0.5 for s in SB])
    _ry = _smooth([((s[1] + s[3]) / 2 / SRC_H) if s else 0.5 for s in SB])
    _gx = _smooth([(g[0] + g[2]) / 2 for g in GB])
    _gy = _smooth([(g[1] + g[3]) / 2 for g in GB])


def crop_game(g, k):
    if not CROP_H:
        return g
    x0 = int(round(_gx[k] - _rx[k] * CROP_W))
    y0 = int(round(_gy[k] - _ry[k] * CROP_H))
    w, h = int(round(CROP_W)), int(round(CROP_H))
    pad = max(0, -x0, -y0, x0 + w - g.shape[1], y0 + h - g.shape[0])
    if pad:
        g = cv2.copyMakeBorder(g, pad, pad, pad, pad, cv2.BORDER_CONSTANT, value=(0, 0, 0))
    return g[y0 + pad:y0 + pad + h, x0 + pad:x0 + pad + w]


# 巡檢 2026-11-20: the label names the weapon's end (刀尖／槍口／槍尖／箭頭), by the hero's weapon in flowhmr_styles.lua.
def _hero_weapon(hero):
    try:
        txt = open(os.path.join(ROOT, 'scripts', 'flowhmr_styles.lua'), encoding='utf-8').read()
    except OSError:
        return None
    m = __import__('re').search(r'(?m)^\s*' + __import__('re').escape(hero) + r"=\{[^\n]*?weapon='([a-z_]+)'", txt)
    return m.group(1) if m else None


_TIPS = {'katana': '刀尖', 'nodachi': '刀尖', 'tanto': '刀尖', 'naginata': '刀尖', 'matchlock': '槍口', 'dual_pistol': '槍口',
         'great_spear': '槍尖', 'cross_spear': '槍尖', 'bow': '箭頭', 'short_bow': '箭頭'}
TIP_WORD = _TIPS.get(_hero_weapon(a.hero), '武器前端')


def butt_px(k):
    # The weapon's butt on the render: of diag_armed's two ends, the one nearer the grip hand is the butt.
    rec = armed.get(str(k)) or {}
    if not cam or 'min_x' not in rec or 'max_x' not in rec:
        return None
    hb = ((rec.get('bones') or {}).get('hand_r') or {}).get('p')
    e0, e1 = rec['min_x'], rec['max_x']
    if hb is not None:
        d0 = sum((e0[i] - hb[i]) ** 2 for i in range(3)); d1 = sum((e1[i] - hb[i]) ** 2 for i in range(3))
        e0 = e0 if d0 <= d1 else e1
    return project(e0)


def flash_px(img):
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    return int(((hsv[..., 2] >= 235) & (hsv[..., 1] >= 60) & (hsv[..., 0] >= 8) & (hsv[..., 0] <= 40)).sum())


STILL_K = None
if a.still == 'auto':
    # the weapon's end farther from the grip hand, highest on the first panel's render (z up), over the clip
    def _tip_z(k_):
        rec_ = armed.get(str(k_)) or {}
        if 'min_x' not in rec_ or 'max_x' not in rec_:
            return None
        hb_ = ((rec_.get('bones') or {}).get('hand_r') or {}).get('p')
        e0_, e1_ = rec_['min_x'], rec_['max_x']
        if hb_ is not None:
            d0_ = sum((e0_[i] - hb_[i]) ** 2 for i in range(3)); d1_ = sum((e1_[i] - hb_[i]) ** 2 for i in range(3))
            e1_ = e1_ if d1_ >= d0_ else e0_
        return e1_[2]
    _tz = [(_tip_z(k_), k_) for k_ in range(n)]
    _tz = [t_ for t_ in _tz if t_[0] is not None]
    STILL_K = max(_tz)[1] if _tz else n // 2
elif a.still is not None:
    STILL_K = int(a.still)
for k in range(n):
    si = min(len(source) - 1, round(src_at(k)))
    if a.flash and n > 1:
        lo = (src_at(k - 1) + src_at(k)) / 2 if k > 0 else src_at(k)
        hi = (src_at(k) + src_at(k + 1)) / 2 if k < n - 1 else src_at(k)
        span = [i for i in range(int(np.ceil(lo)), int(np.floor(hi)) + 1) if 0 <= i < len(source)]
        if span:
            best = max(span, key=lambda i: flash_px(source[i]))
            if flash_px(source[best]) >= 50:
                si = best
    left = source[si]
    left = cv2.resize(left, (int(left.shape[1] * H / left.shape[0]), H))
    g_full = cv2.imread(os.path.join(frames_dir, f'{a.hero}_{k:03d}_armed_lit.png'))
    g = crop_game(g_full, k)
    right = cv2.resize(g, (int(g.shape[1] * H / g.shape[0]), H))
    if COMPARE:
        # one panel per compared render, the same crop, a gap between them
        panels = []
        for dir_, _lab in COMPARE:
            gi = cv2.imread(os.path.join(dir_, f'{a.hero}_{k:03d}_armed_lit.png'))
            gi = crop_game(gi, k) if gi is not None else np.zeros_like(g)
            panels.append(cv2.resize(gi, (right.shape[1], H)))
            panels.append(np.full((H, 8, 3), 20, np.uint8))
        right = np.hstack(panels[:-1])
    if a.butt_inset:
        right = right.copy()
        bt = butt_px(k)
        if bt is not None:
            # The butt's neighbourhood on the full render, 3 x the crop's zoom, in the bottom-right corner.
            half = max(20, int(0.12 * (CROP_H or g_full.shape[0])))
            pad_ = half
            gp = cv2.copyMakeBorder(g_full, pad_, pad_, pad_, pad_, cv2.BORDER_CONSTANT, value=(0, 0, 0))
            cx, cy = int(round(bt[0])) + pad_, int(round(bt[1])) + pad_
            patch = gp[cy - half:cy + half, cx - half:cx + half]
            side = int(0.42 * H)
            patch = cv2.resize(patch, (side, side), interpolation=cv2.INTER_LINEAR)
            cv2.circle(patch, (side // 2, side // 2), max(4, side // 40), (255, 0, 255), 2)
            y0_, x0_ = H - side - 6, right.shape[1] - side - 6
            right[y0_:y0_ + side, x0_:x0_ + side] = patch
            cv2.rectangle(right, (x0_ - 2, y0_ - 2), (x0_ + side + 1, y0_ + side + 1), (255, 0, 255), 2)
    img = Image.fromarray(cv2.cvtColor(np.hstack([left, right]), cv2.COLOR_BGR2RGB))
    canvas = Image.new('RGB', (img.width, H + TOP), (20, 20, 20))
    canvas.paste(img, (0, TOP))
    d = ImageDraw.Draw(canvas)
    if a.note:
        d.text((10, 88), f'【整支片】{a.note}', font=font, fill=(255, 90, 90))
    if a.butt_inset:
        _side = int(0.42 * H)
        d.text((left.shape[1] + right.shape[1] - _side - 6, TOP + H - _side - 36), '柄尾特寫（洋紅圈）', font=small, fill=(255, 120, 255))
    if COMPARE:
        d.text((10, 6), f'{a.title or a.name}　片段第 {k} 格（{k / 30:.2f} 秒，原片第 {si} 格）', font=font, fill=(255, 255, 255))
        _pw = (right.shape[1] - 8 * (len(COMPARE) - 1)) // len(COMPARE)
        d.text((10, TOP - 40), '原影片' + ('（鏡像）' if mirror else ''), font=font, fill=(255, 255, 120))
        for i_, (_dir, lab_) in enumerate(COMPARE):
            d.text((left.shape[1] + i_ * (_pw + 8) + 10, TOP - 40), lab_, font=font, fill=(255, 255, 120))
    else:
        d.text((10, 6), f'{a.title or a.name}　片段第 {k} 格（{k / 30:.2f} 秒，原片第 {si} 格）　左：原片{"（鏡像）" if mirror else ""}｜右：遊戲（掛武器）', font=font, fill=(255, 255, 255))
    near = min(checks, key=lambda c: abs(c - k)) if checks else None
    if near is not None and abs(near - k) <= 2:
        r = checks[near]
        # 巡檢 2026-11-20: the tip's direction, 0-360 (0 = right, 90 = up), not the undirected 0-180 axis.
        TIP = TIP_WORD
        ts, tg = r.get('tip_dir_source'), r.get('tip_dir_game')
        if ts is not None and tg is not None:
            td = r.get('tip_diff_deg')
            if td is None:
                td = round(abs((ts - tg + 180) % 360 - 180), 1)
            head = f'檢查格 {near}　{TIP}朝向（0°＝右，90°＝上）：原片 {ts}°　遊戲 {tg}°　差 {td}°（{r.get("status")}）'
        else:
            head = (f'檢查格 {near}　{TIP}朝向：未判定（武器線 原片 {r.get("source_deg")}°　遊戲 {r.get("game_deg")}°，'
                    f'差 {r.get("diff_deg")}°）（{r.get("status")}）')
        d.text((10, 46), head, font=small, fill=(120, 255, 120) if (r.get('diff_deg') or 99) <= 10 else (255, 200, 80))
        # top 2026-11-17: the source angle came from the prop track because the picture disagreed by 15+ degrees, and the
        # game's angle comes from the same track: flag the frame for a human look.
        notes = []
        if r.get('picture_disagreed') or 'picture disagreed' in str(r.get('source_from') or ''):
            notes.append(('【注意】畫面與追蹤不一致，請人工確認', (255, 60, 60)))
        # 巡檢 2026-11-17: a frame passed only at FlowHMR's view (within 10 degrees there, over it somewhere within +-20).
        if r.get('status') == 'pass_view':
            notes.append(('【注意】視角下通過（FlowHMR 視角 ≤10°，±20° 內有超過）', (255, 170, 40)))
        # The other unsure ones (巡檢 2026-11-17: every soft verdict marked on the video).
        soft = {'view_sensitive': '【注意】不確定：只在部分視角下 ≤10°', 'end_on_pass': '【注意】刀槍幾乎正對鏡頭，依朝向判定',
                'recoil': '【說明】刻意的開槍上踢（使用者要求），不算失敗', 'partial': '【注意】原片只抓到部分線段',
                'ambiguous': '【注意】原片偵測有歧義', 'no_source_line': '【注意】原片找不到武器線'}
        if r.get('status') in soft:
            notes.append((soft[r['status']], (255, 170, 40) if r['status'] != 'recoil' else (120, 200, 255)))
        if near in manual:
            notes.append(('【人工】' + manual[near], (120, 200, 255)))
        for n_, (text_, col_) in enumerate(notes):
            d.rectangle([n_ * 10, TOP + n_ * 10, canvas.width - 1 - n_ * 10, H + TOP - 1 - n_ * 10], outline=col_, width=8)
            d.text((canvas.width - 760, 40 + 25 * n_), text_, font=small, fill=col_)
    canvas.save(os.path.join(tmp, f'{k:04d}.png'))
    if a.still is not None and k == STILL_K:
        canvas.save(os.path.splitext(a.out)[0] + f'_第{k}格.jpg', quality=92)
ff = __import__('imageio_ffmpeg').get_ffmpeg_exe()
subprocess.run([ff, '-y', '-loglevel', 'error', '-framerate', '15', '-i', os.path.join(tmp, '%04d.png'), '-vf', 'pad=ceil(iw/2)*2:ceil(ih/2)*2',
                '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '18', a.out], check=True)
for f_ in os.listdir(tmp):
    os.remove(os.path.join(tmp, f_))
os.rmdir(tmp)
print('wrote', a.out)
