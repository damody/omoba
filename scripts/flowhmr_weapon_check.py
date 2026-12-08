# 武器角度逐格檢查，不靠 AI（使用者 2026-11-17「想辦法做出一個不需要 AI 的檢查武器位置角度的方法」）.
#
# Every 0.1 s of a clip (3 frames at 30 fps), the prop's line on the Grok source picture against the mounted weapon's line
# on the game render (`flowhmr_clip.lua diag`), both as angles in the picture:
#   source: plain image processing. The studio background is plain and the props are bare wood: wood-coloured pixels
#           (HSV), minus the thick parts (arms, the dummy's post), split into connected pieces; the longest thin, straight,
#           saturated piece is the prop, joined with the pieces on its line (a fist hides the middle). Its direction is
#           the pieces' principal axis (a bow's chord from tip to tip). No learned model anywhere.
#   game:   no detection at all. The weapon's two ends along its length come from the render (render.json diag_armed,
#           world cm) and are projected with the same camera that took the picture (diag_frames.cameras.armed).
# The difference is the smaller angle between the two lines (they have no direction on a picture), 0..90 degrees.
# Limits: only the angle within the picture plane is measured, not the lean toward or away from the camera, and the
# render's camera stands straight in front of the hero where Grok's stood a little off.
#
#   python -I scripts/flowhmr_weapon_check.py --name Fh_Tamako_Attack --hero tamako --out <dir> [--every 3] [--limit 10]
import argparse
import csv
import json
import math
import os
import re

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(ROOT, 'target', 'flowhmr')
# 沒有武器的英雄（徒手、術士）只判身體（巡檢 2026-11-23）：--body-only 把其餘參數交給 flowhmr_body_check.py，預設路徑不變。
if '--body-only' in __import__('sys').argv:
    import subprocess as _sp
    import sys as _sys
    raise SystemExit(_sp.call([_sys.executable, '-I', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'flowhmr_body_check.py')]
                              + [x_ for x_ in _sys.argv[1:] if x_ != '--body-only']))
ap = argparse.ArgumentParser()
ap.add_argument('--name', required=True)
ap.add_argument('--hero', required=True)
ap.add_argument('--out', required=True, help='output folder')
ap.add_argument('--every', type=int, default=3, help='clip frames between checks (3 = 0.1 s at 30 fps, 使用者 2026-11-17「每0.1秒一格」)')
ap.add_argument('--limit', type=float, default=10.0, help='largest allowed angle difference, degrees')
ap.add_argument('--wrist-bend', type=float, default=70.0, help='largest natural wrist bend from its rest pose, degrees')
ap.add_argument('--wrist-twist', type=float, default=90.0, help='largest natural wrist twist about the forearm, degrees')
ap.add_argument('--size-tol', type=float, default=0.10, help='weapon length over head height, game against source: off by more than this share fails (2026-11-18)')
ap.add_argument('--grip-tol', type=float, default=0.10, help='the grip along the weapon (share of its length from the butt), game against source: off by more than this fails')
ap.add_argument('--step-max', type=float, default=30.0, help='the game weapon turned between two keys past this fails (degrees, axis and face; 使用者 2026-12-01)')
ap.add_argument('--jerk-still', type=float, default=3.0, help='Idle / Move clips: the largest second difference of the weapon axis between frames, degrees')
ap.add_argument('--roll-jerk-still', type=float, default=3.0, help='Idle / Move clips: the largest second difference of the blade roll, degrees')
ap.add_argument('--roll-jerk', type=float, default=20.0, help='other clips: the largest second difference of the blade roll, degrees')
ap.add_argument('--reversal-still', type=float, default=0.10, help='Idle / Move clips: share of frames whose axis turn reverses the one before (both over 0.5 degrees)')
ap.add_argument('--reversal', type=float, default=0.15, help='other clips: share of frames whose axis turn reverses the one before (both over 2 degrees, over 120 degrees apart)')
ap.add_argument('--kind', choices=('auto', 'line', 'bow'), default='auto', help='bow: a curved bow split by the hand, the arrow left out')
ap.add_argument('--gross', type=float, default=30.0, help='a difference over this from FlowHMR view fails, never undecided (巡檢 2026-11-17)')
ap.add_argument('--tip-short', type=float, default=0.25, help='a picture line shorter than this share of the clip whole line (90th percentile, times sin of the view) is a piece of the weapon: the painted tip does not pick its tip end')
ap.add_argument('--arm-match', type=float, default=3.0, help='#l: a frame matching only from some view is left out of --view-run '
                'when gun_3d measured it, its depth is within --gun-depth and its gun-to-forearm elevation is within this many '
                'degrees of the video\'s in 3D (FlowHMR forearm and tracked direction; 巡檢 2026-11-29, 伊達 GunAttack2G3F)')
ap.add_argument('--view-run', type=int, default=3, help='this many checked frames in a row matching only from some view (pass_view, view_sensitive), two of them over --limit from FlowHMR view, fail the clip (巡檢 2026-11-19)')
ap.add_argument('--interp-gap', type=float, default=30.0, help='two source frames a retimed frame falls between this far apart: looked at, not passed (巡檢 2026-11-19)')
ap.add_argument('--blend-arm', type=float, default=40.0, help='inside the start blend: an arm raise off by more is looked at (巡檢 2026-11-19)')
ap.add_argument('--blend-hand', type=float, default=0.24, help='inside the start blend: a hand height off by more (head heights) is looked at (巡檢 2026-11-19)')
ap.add_argument('--min-pass', type=float, default=10 / 13, help='share of checked frames that must pass for the clip to pass (玉子的標準 10/13)')
ap.add_argument('--arm-priority-max', type=float, default=0.6, help='largest share of arm-first frames (retarget arm_priority, styles.ARM_PRIORITY; 巡檢 2026-12-02 第十四段補充)')
ap.add_argument('--soft-max', type=float, default=1 / 3, help='largest share of pass_view + picture-disagreed frames for the clip to pass (巡檢 2026-11-17); '
                'also of those and the unsure frames together (巡檢 2026-11-18)')
ap.add_argument('--glove-mismatch-max', type=float, default=0.2, help='largest share of judged frames whose gloves sit on the wrong wrists '
                '(glove_side_mismatch_frames) for the clip to pass (巡檢 2026-11-29, 伊達 GunRunKW 31/40)')
ap.add_argument('--gun-depth', type=float, default=10.0, help="a gun in one hand (PISTOL_CHECK, or a second weapon tracked as a gun): the barrel's lean toward or "
                'away from the camera against the gripping forearm\'s, in 3D (the part the picture cannot show), over this on '
                'any checked frame fails (巡檢 2026-11-29, A jb24: 伊達 GunDashKW passed on the picture with the barrel square to '
                'the arm seen from above)')
ap.add_argument('--borrow-hold', type=float, default=10.0, help='a second weapon borrowed from another capture (styles '
                'OFFHAND_AIM_FROM): its 3D angle to the game forearm may differ from the donor frame\'s by this much (巡檢 2026-11-29, '
                '伊達 Critical3A: the video\'s hand holds no gun, so the picture is not judged)')
ap.add_argument('--settle-hold', type=float, default=10.0, help='a gun in one hand, inside the bake settle: its 3D angle to the '
                'game forearm may differ from the key before the settle by this much; such a frame off the video is settle_check, '
                'not counted unverified (巡檢 2026-11-29, 伊達 GunDashKW: the settle draws the arm back to the idle, OFFHAND_SETTLE_FOLLOW '
                'holds the gun to the forearm)')
ap.add_argument('--blend-turn', type=float, default=15.0, help="a gun in one hand, inside the start blend: the change of the "
                'barrel\'s angle to the gripping forearm from one key to the next, over this on any key fails (its own turn is kept) '
                '(巡檢 2026-11-29, A jb28: 伊達 GunAttack2G3F flipped 70-90 degrees in its first 0.1 s; the blend is spared only '
                'its positions)')
ap.add_argument('--arm-raise', type=float, default=20.0, help='the weapon arm raised (shoulder to wrist against straight down, degrees), game against source: '
                'off by more than this fails the frame (弓 session 2026-11-18: by the arm, not head heights, for chibi proportions)')
ap.add_argument('--body-facing', type=float, default=0.08, help='body pose: shoulder or hip width over height, game against source (0.25 square on, 0.08 side-on)')
ap.add_argument('--body-hands', type=float, default=0.15, help='body pose: the hands apart over height, game against source')
ap.add_argument('--body-stride', type=float, default=0.15, help='body pose: the ankles apart over height, game against source')
ap.add_argument('--body-angle', type=float, default=35.0, help='body pose: an elbow, shoulder, hip or knee angle (3D), game against source, degrees')
ap.add_argument('--body-angles-min', type=int, default=2, help='body pose: this many joint angles over --body-angle make the frame bad')
ap.add_argument('--body-dir', type=float, default=45.0, help='body pose, reference only (rows body_dir_deg): a limb pointing this many degrees from the source limb in 3D camera frame; depth is FlowHMR guess so --body-plane judges')
ap.add_argument('--body-plane', type=float, default=0.45, help='body pose: a limb or the shoulder/hip line, as its unit direction on the picture plane (each camera its own), this far from the source limb makes the frame bad')
ap.add_argument('--body-pic', type=float, default=0.45, help='body pose, what judges: each limb and the shoulder/hip line on the picture (source: SAM-3D-Body 2D joints; game: its bones projected), over its longest in the clip, source against game; over this the frame is bad')
ap.add_argument('--body-elbow', type=float, default=32.0, help='body pose: each elbow angle on the picture, source against game, where its upper arm and forearm are both 70%% of their full length or more on both pictures; over this the frame is bad (長槍 session 2026-11-18, 本多 Attack)')
ap.add_argument('--no-sam2d', action='store_true', help='do not run SAM-3D-Body for missing source frames (use the cache only)')
ap.add_argument('--left-hilt', type=float, default=0.10, help='雙手段左掌離刀柄（刀長的比例）上限（協調者 2026-11-19，佐佐木 Cast）')
ap.add_argument('--hand-height', type=float, default=0.12, help='the grip wrist over the pelvis in head heights, game against source: '
                'off by more than this fails the frame (巡檢 2026-11-18; 0.12 is about 18 cm on a 1.5 m head height, chest against shoulder)')
ap.add_argument('--size-pool-dir', default=None, help='where the per-hero size pools live (default target/flowhmr/size_pool); '
                'a regression writes to a copy, never the shared pool (巡檢 2026-11-18)')
ap.add_argument('--size-pool-min', type=int, default=3, help='clips of the hero with a measured length before their median decides the size')
ap.add_argument('--prop-color', default=None, help='the source prop colour: wood (H 4-24), green (a lime-green re-shoot '
                'blade, H 30-60 S>=80), or H_LO,H_HI,S_MIN (OpenCV HSV); the dummy is still found by wood (使用者 2026-11-17 改刀色重拍)')
ap.add_argument('--skip-frames', default='',
                help='clip frames not judged, "A-B,C-D": the ends of a one-shot eased into the hero idle with --start-pose/--settle '
                     '(巡檢 2026-11-23: idle_2/idle_3 play once and return to the idle; the eased frames are listed in manual_checks)')
ap.add_argument('--one-shot', action='store_true',
                help='the clip plays once (idle_2/idle_3), so the last-to-first seam is reported but not judged')
ap.add_argument('--end-on', type=float, default=20.0, help='a prop this close to the line of sight (degrees) in both game and source is compared in 3D')
ap.add_argument('--view-spread', type=int, default=20, help='degrees round the hero the view may be off; the check holds over all of it')
ap.add_argument('--align', action='store_true', help='pick the view from diag-yaw silhouettes (writes <diag>/<clip>-<hero>-yaw/align.json; under OM_TRIAL_DIR its diag/)')
ap.add_argument('--prop-track', default='auto', help='a weapon-mocap prop track (omoba.flowhmr-prop-track.v2) whose img_deg stands in where '
                'the picture finds only part of the prop; auto = target/flowhmr/prop/<name>.json when it has img_deg, none = never')
ap.add_argument('--offhand', choices=('l', 'r'), default=None,
                help='check the second weapon, the one in this hand (per-hand weapons, openspec per-hand-weapon-mocap): reads '
                     'render.json diag_armed_2, the track prop/<name>#<hand>.json, the colours <name>#<hand>, and writes '
                     '<name>#<hand>_檢核.*; the clip passes only when both hands do')
ap.add_argument('--weapon-type', default=None,
                help="with --offhand: the second weapon's type when it is not the hero's own (伊達 the gun set: matchlock); "
                     "its size pool is then <hero>.<type>.json")
ap.add_argument('--frames-dir', default=None, help='the diag render (default target/flowhmr/diag/<name>-<hero>)')
a = ap.parse_args()
assert a.weapon_type is None or a.offhand, '--weapon-type is for the second weapon only (with --offhand)'
# The name this check writes and keys by: the clip's own for its main weapon, <clip>#<hand> for the second weapon.
OUT_NAME = f'{a.name}#{a.offhand}' if a.offhand else a.name

# Clips the game never plays and the user rejected are not judged (巡檢 2026-11-20): 伊達's own Grok takes are staff-fighting
# stances, rejected by the user on 2026-11-16 (docs/character_pipeline/weapon-in-mocap.md; 944e4312 moved 伊達 to 淺井's
# clips, and no Fh_DateMasamune_* is named in scripts/lua_data or omfue Config/Source/codegen). Their game ratio 1.09
# against 0.48 only measured the wrong prop. The run writes a summary saying so and stops.
NOT_JUDGED = {f'Fh_DateMasamune_{c_}': '使用者 2026-11-16 否決（伊達自己的 Grok 片是棍術架式），遊戲改用淺井的片，不播放'
              for c_ in ('Attack', 'Attack2', 'Attack3', 'Cast', 'Critical', 'Critical2', 'Critical3', 'Death', 'Idle')}
if a.name in NOT_JUDGED:
    os.makedirs(a.out, exist_ok=True)
    _why = NOT_JUDGED[a.name]
    json.dump({'summary': {'clip': a.name, 'hero': a.hero, 'not_judged': _why, 'clip_pass': None,
                           'clip_reasons': [f'不判：{_why}']}, 'rows': []},
              open(os.path.join(a.out, f'{a.name}_檢核.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print(f'weapon check {a.name}: not judged ({_why})')
    raise SystemExit(0)


# An uncaught error's traceback goes to target/flowhmr/weapon_check_errors.log as well as stderr (巡檢 2026-11-18: 本多
# Attack exited 1 once in a regression and not on the rerun, with stderr thrown away; the next one leaves a trace).
def _log_error(kind, value, tb):
    import datetime
    import sys as _sys
    import traceback
    text = ''.join(traceback.format_exception(kind, value, tb))
    try:
        with open(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'target', 'flowhmr', 'weapon_check_errors.log'),
                  'a', encoding='utf-8') as f_:
            f_.write(f"==== {datetime.datetime.now().isoformat(timespec='seconds')} pid {os.getpid()} {' '.join(_sys.argv[1:])}\n{text}\n")
    except OSError:
        pass
    _sys.__excepthook__(kind, value, tb)


__import__('sys').excepthook = _log_error
END_ON = a.end_on

FONT = os.path.join(os.environ.get('WINDIR') or os.environ.get('SystemRoot', ''), 'Fonts', 'msjh.ttc')
KIND = a.kind if a.kind != 'auto' else ('bow' if a.hero in ('tamako', 'inahime') else 'line')


# flowhmr_styles.lua, the hero table the checks branch on (weapon type, two-handed blade, weapon drop): from the repo's
# scripts/ (ROOT), or OM_FLOWHMR_STYLES. Missing, or the hero not in it, stops the check (協調者 2026-11-21: a checker copy
# away from scripts/ read no weapon type and quietly skipped the blade-only checks, 淺井 Critical 12/21 against 7/21).
STYLES_PATH = os.environ.get('OM_FLOWHMR_STYLES') or os.path.join(ROOT, 'scripts', 'flowhmr_styles.lua')
try:
    STYLES_TEXT = open(STYLES_PATH, encoding='utf-8').read()
except OSError as e_:
    raise SystemExit(f'weapon check: flowhmr_styles.lua not readable at {STYLES_PATH} ({e_}); set OM_FLOWHMR_STYLES')


def _hero_weapon(hero):
    # The hero's weapon as flowhmr_styles.lua names it (great_spear, cross_spear, naginata, staff, katana, ...); the second
    # weapon's own type with --weapon-type.
    if a.weapon_type and hero == a.hero:
        return a.weapon_type
    txt = STYLES_TEXT
    m = re.search(r'(?m)^\s*' + re.escape(hero) + r"=\{[^\n]*?weapon='([a-z_]+)'", txt)
    return m.group(1) if m else None


def _two_hand_hero(hero):
    # A hero whose blade the retarget holds in two hands (flowhmr_styles.lua M.TWOHAND_SRC lists him: 淺井, 伊達, 雜賀, 本多):
    # the table's top-level keys, read by matching its braces (comments dropped).
    txt = STYLES_TEXT
    txt = '\n'.join(l_.split('--', 1)[0] for l_ in txt.splitlines())
    m = re.search(r'M\.TWOHAND_SRC\s*=\s*\{', txt)
    if not m:
        return False
    depth, i, keys, tok = 1, m.end(), set(), ''
    while i < len(txt) and depth:
        ch = txt[i]
        if ch == '{':
            if depth == 1:
                k_ = re.search(r'([A-Za-z_][A-Za-z0-9_]*)\s*=\s*$', tok)
                if k_:
                    keys.add(k_.group(1))
            depth += 1
            tok = ''
        elif ch == '}':
            depth -= 1
            tok = ''
        elif ch == ',' and depth == 1:
            tok = ''
        else:
            tok += ch
        i += 1
    return hero in keys


def _weapon_drop(name):
    # The capture frame (30 fps) from which the person no longer holds the weapon (flowhmr_styles.lua WEAPON_DROP, as the
    # retarget reads it): a number, or one per hand ({l=52,r=67}), when the last hand lets go.
    txt = STYLES_TEXT
    m = re.search(r'M\.WEAPON_DROP\s*=\s*\{(.*)\}\s*$', txt, re.M)
    if not m:
        return None
    v = re.search(re.escape(name) + r'\s*=\s*(\{[^}]*\}|[0-9.]+)', m.group(1))
    if not v:
        return None
    nums = [float(x) for x in re.findall(r'[0-9]+(?:\.[0-9]+)?', v.group(1))]
    return max(nums) if nums else None


def _clip_flag(table, name):
    # A per-clip switch in flowhmr_styles.lua, M.<table>={Fh_...=true,...} (comments dropped).
    txt = '\n'.join(l_.split('--', 1)[0] for l_ in STYLES_TEXT.splitlines())
    m = re.search(r'M\.' + re.escape(table) + r'\s*=\s*\{([^}]*)\}', txt)
    return bool(m and re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r'\s*=\s*true', m.group(1)))


# 武器長度只記錄（使用者 2026-11-22「改成只判角度」，Grok 生成的原片）：flowhmr_styles.lua M.SIZE_RECORD_ONLY 列出的片，
# 武器大小照量、寫進 summary.size，但不影響過關，也不進英雄的 size_pool；握點與其他判定照舊。
SIZE_RECORD_ONLY = _clip_flag('SIZE_RECORD_ONLY', a.name)
# 左臂改姿勢的片（flowhmr_styles.lua M.ARM_POSE_L，B 2026-11-28 巡檢）：左臂（上臂、前臂、手肘）換成別支片的姿勢，本來就不跟原片，
# 身體比對不判左臂、記在 body_arm_pose_skipped，報告標「左臂改姿勢、需目視」；原片雙手握柄，左手刻意離柄，「雙手段左手沒握柄」也不判。
# 其他部位照原門檻。名單外的片照舊。
def _clip_listed(table, name):
    txt = '\n'.join(l_.split('--', 1)[0] for l_ in STYLES_TEXT.splitlines())
    m = re.search(r'M\.' + re.escape(table) + r'\s*=\s*\{([^}]*)\}', txt)
    return bool(m and re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r'\s*=', m.group(1)))


ARM_POSE_L = _clip_listed('ARM_POSE_L', a.name)
# 副手沒指定種類（--offhand 沒帶 --weapon-type，巡檢 2026-11-28）：英雄的 size_pool 和 GROUP_RATIO 是主武器的（伊達的刀 0.47／0.53
# 拿去量左手燧發槍，CriticalKW#l 判短 21～31%），這把武器沒有自己的長度基準。長度只記錄、不判，也不寫進英雄的 pool。
OFFHAND_NO_TYPE = bool(a.offhand and not a.weapon_type)
if OFFHAND_NO_TYPE:
    SIZE_RECORD_ONLY = True
    print(f'warning: {a.name}#{a.offhand}: --offhand without --weapon-type, the second weapon has no size standard of its own; '
          'its length is recorded only and the size pool is left untouched', flush=True)


# 原片武器離手不比對 (弓 session 2026-11-18, 雜賀 Death: the gun on the floor from capture frame 67, the hero's hands let go
# of it there too but the game cannot drop it, so its direction read up to 89 degrees off and its tip reversed): from this
# capture frame the weapon's direction, tip, hand height, holding hand and wrist are not compared; the body still is.
DROP_AT = _weapon_drop(a.name)


def _weapon_floor(name):
    # The span (output seconds) the weapon is kept above the floor instead of following the video (flowhmr_styles.lua
    # WEAPON_FLOOR, B 2026-11-29, 巡檢: 伊達 DeathKW lying, the video's hand on the floor): {from, to, blade cm}.
    m = re.search(r'M\.WEAPON_FLOOR\s*=\s*\{(.*)\}\s*$', STYLES_TEXT, re.M)
    v = m and re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r'\s*=\s*\{([^}]*)\}', m.group(1))
    if not v:
        return None
    f_ = dict((k_, float(x_)) for k_, x_ in re.findall(r'([a-z]+)\s*=\s*([0-9]+(?:\.[0-9]+)?)', v.group(1)))
    side_ = re.search(r"side\s*=\s*'(l|r|both)'", v.group(1))
    return {'from': f_['from'], 'to': f_['to'], 'blade': f_.get('blade', 1.0), 'side': side_.group(1) if side_ else 'r'}


# Not compared with the video over that span; both ends of the weapon checked above the floor there instead (half a cm of
# slack under the asked height, the diag's own rounding), the body and the wrist judged as everywhere.
FLOOR_BODY = _weapon_floor(a.name)
FLOOR = None    # set once the diag is read: the span applies to this weapon when its hand is the span's side (or 'both')


# Pole weapons held two hands apart (弓 session 2026-11-18, 本多 Attack2 / Cast): the front hand by the head is normal, so
# the grip says nothing about which end is the tip; the track (and the picture-checked flip test) decides alone.
if _hero_weapon(a.hero) is None:
    raise SystemExit(f"weapon check: hero {a.hero} has no weapon in {STYLES_PATH} (HEROES entry with weapon='...'); the checks by weapon type cannot run"
                     " (a hero without a weapon: --body-only)")
TWO_HAND_BLADE = _two_hand_hero(a.hero)
POLE = _hero_weapon(a.hero) in ('great_spear', 'cross_spear', 'naginata', 'staff')
# A gun's clip (by the clip's owner, so 伊達 playing 雜賀's clips counts too): the left hand holds the barrel anywhere along
# it, so the grip found on the picture can sit mid-gun and name the stock as the muzzle (火槍 session 2026-11-20, 雜賀
# Attack2J 6-21: the picture's line cut at the blue glove). Where the track and the grip then disagree, the muzzle end
# the previous checked frame settled holds when the track keeps it (below).
_gun_owner = re.match(r'Fh_([A-Z][A-Za-z0-9]*?)_', a.name)
GUN = (_hero_weapon(re.sub(r'(?<!^)([A-Z])', r'_\1', _gun_owner.group(1)).lower()) if _gun_owner else _hero_weapon(a.hero)) == 'matchlock'
# The blade rules (the fists on the hilt, the left hand on it in two-handed spans, the painted blade's size) by the clip's
# own weapon too (玉子 2026-11-21: 伊達 playing 雜賀's gun clips, --hero date_masamune, read every frame as "left hand off
# the hilt", 0/13-0/46). A hero's own clips as before.
_CLIP_OWN_WEAPON = _hero_weapon(re.sub(r'(?<!^)([A-Z])', r'_\1', _gun_owner.group(1)).lower()) if _gun_owner else None
CLIP_BLADE = _hero_weapon(a.hero) in ('katana', 'nodachi', 'tanto') and (_CLIP_OWN_WEAPON or _hero_weapon(a.hero)) in ('katana', 'nodachi', 'tanto')


def font(size):
    try:
        return ImageFont.truetype(FONT, size)
    except OSError:
        return ImageFont.load_default()


# ---- inputs ------------------------------------------------------------------------------------------------------------
# A private trial's bake (OM_TRIAL_BAKED, the folder the private clip.lua copies bake into; B 2026-11-24, 巡檢核准): its
# face_ramp is what the game body was turned by. Read from the shared baked/ instead, a C trial's ramp went undone and
# 山縣 CriticalT2 C 6, 9 read as the body off. Unset, the shared baked/ as before.
BAKED_DIR = os.environ.get('OM_TRIAL_BAKED') or os.path.join(WORK, 'baked')
# A private trial's renders (OM_TRIAL_DIR/diag, where flowhmr_clip.lua diag and diag-yaw put them under OM_TRIAL_DIR; 火槍組
# 2026-11-25, 巡檢: --align wrote the shared <clip>-<hero>-yaw/align.json and the default frames read the shared, older
# render): --align, its view and the default --frames-dir go there. Unset, the shared diag/ as before.
DIAG_ROOT = os.path.join(os.environ['OM_TRIAL_DIR'], 'diag') if os.environ.get('OM_TRIAL_DIR') else os.path.join(WORK, 'diag')
baked = json.load(open(os.path.join(BAKED_DIR, a.name + '.json'), encoding='utf-8'))
speed = baked.get('speed') or {}
fps = float(baked.get('fps') or 30)
first = speed['source_first'] if isinstance(speed.get('source_first'), (int, float)) else (baked.get('first') or 0)
step = speed['source_step'] if isinstance(speed.get('source_step'), (int, float)) else 1.0
mapped = speed.get('source_frames') if baked.get('retime') and isinstance(speed.get('source_frames'), list) else None
synth = os.path.join(WORK, 'motions', a.name + '.synth.json')
mirror = os.path.isfile(synth) and json.load(open(synth, encoding='utf-8')).get('mirror') is True
# A synthesized release (scripts/flowhmr_synth_release.py, flowhmr_styles RELEASE): the video only draws, so after this
# FlowHMR frame the string hand lets go in the bake while the person in the video still holds the string at the cheek.
_ra = json.load(open(synth, encoding='utf-8')).get('release_after') if os.path.isfile(synth) else None
RELEASE_AFTER = float(_ra) if isinstance(_ra, (int, float)) else None
# The bake's ease in from the idle (flowhmr_to_library --start-blend) in clip frames: those frames are the idle's on
# purpose, so the hand height is not judged there (B 2026-11-18).
_st = baked.get('start') or {}
_rt = baked.get('retime') or {}
# 片尾收腳段（bake --settle，巡檢 2026-11-29 同意，katana2h）：bake 在 retime 之前對原片最後 settle.frames 格做，片段格用
# speed.source_frames 換算；這段身體比對只記錄、不判（腳在 flowhmr_body_check.py 判），武器照判。
_se = baked.get('settle') or {}
_sf_all = (baked.get('speed') or {}).get('source_frames') if isinstance((baked.get('speed') or {}).get('source_frames'), list) else None
SETTLE_FROM = None
if _se.get('frames'):
    _n_all = len(_sf_all) if _sf_all else int(baked.get('frames') or 0)
    _src_of = (lambda k_: float(_sf_all[k_])) if _sf_all else (lambda k_: float(baked.get('first') or 0) + k_)
    _ins = [k_ for k_ in range(_n_all) if _src_of(k_) > _src_of(_n_all - 1) - float(_se['frames'])]
    SETTLE_FROM = min(_ins) if _ins else None
# At most five frames: an old bake that eased over most of a slowed wind-up (佐佐木 Critical3, 22.7 frames) is the very
# fault this check is for.
BLEND_OUT = min(5.0, float(_st.get('frames') or 0) / float(_rt.get('windup_rate') or (step if step else 1.0) or 1.0))
# 起手前段被 retime 切掉的片（retime.source[0] > trimmed[0]，巡檢 2026-11-29 (ii)，伊達 Critical3A）：bake 自己定融入長度
# （起手 1/3、至少 4 格 × windup_rate），--start-blend 管不到。身體和手高的豁免照實際融入的片段格數，不受上面 5 格上限；
# 武器照判。其他片和 BLEND_OUT 相同。
_rt_src, _rt_trim = (_rt.get('source') or [None])[0], (_rt.get('trimmed') or [None])[0]
BODY_BLEND_OUT = (float(_st.get('frames') or 0) / float(_rt.get('windup_rate') or 1.0)
                  if (_rt_src is not None and _rt_trim is not None and _rt_src > _rt_trim and _st.get('frames')) else BLEND_OUT)

# FlowHMR's own 30 fps copy of the video when there is one: its frames are the bake's source frames, so a fast swing is
# measured on the very frame the motion came from (火槍 session 2026-11-17: 雜賀 Attack2 frame 33 read the Grok 24 fps frame
# half a 30 fps frame off, 7-10 degrees of a swing apart). The Grok original otherwise, and always for a bow: the re-encoded
# copy's colours broke the bow's wood up into one limb (玉子 Attack: 10 of 13 frames a half bow, picture and track 15-60 apart,
# against 0.2-3 on the original), and a draw is slow enough for the half-frame step.
_flow30 = os.path.join(ROOT, 'third_party', 'flowhmr', 'output', a.name, a.name + '_30fps.mp4')
SOURCE_VIDEO = _flow30 if (os.path.isfile(_flow30) and KIND != 'bow') else os.path.join(WORK, 'videos', a.name + '.mp4')
src = cv2.VideoCapture(SOURCE_VIDEO)
src_fps = src.get(cv2.CAP_PROP_FPS) or 30.0
source = []
while True:
    ok, f = src.read()
    if not ok:
        break
    source.append(cv2.flip(f, 1) if mirror else f)
assert source, 'no source frames'


# ---- the prop on the source picture (image processing only) -----------------------------------------------------------
def wood_mask(f):
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    h, s, v = (hsv[..., i].astype(int) for i in range(3))
    return ((h >= 4) & (h <= 24) & (s >= 55) & (v >= 40) & (v <= 235)).astype(np.uint8) * 255


# The prop's own colour (a re-shoot may paint the blade, katana-mocap 2026-11-17: lime green, a black grip); the dummy stays
# wood. wood keeps the original thresholds.
NAMED = {'green': (30, 60, 80, 255, 40, 255)}


def _ranges(spec):
    # A colour as scripts/flowhmr_prop_colors.json and --prop-color write it (武器動補 2026-11-17, OpenCV H 0-179):
    # a name ("green" = [30,60,80,255,40,255]; "wood" = no colour mask), [H_LO,H_HI,S_LO,S_HI,V_LO,V_HI] (the settled form),
    # [H_LO,H_HI,S_MIN] (V from 40), the same as a "a,b,c" string, or a list of these. H_LO > H_HI wraps through 0, but avoid it for magenta: hue 0-10 is the red-brown of the wooden dummy, so write magenta as [140,175,...] not [140,10,...].
    if spec is None or spec == 'wood':
        return None
    if isinstance(spec, str):
        if spec in NAMED:
            return [NAMED[spec]]
        spec = [int(v) for v in spec.split(',')]
    if isinstance(spec, list) and spec and all(isinstance(v, (int, float)) for v in spec):
        spec = [spec]
    out = []
    for r_ in spec:
        if isinstance(r_, str):
            out += _ranges(r_) or []
        elif isinstance(r_, list) and len(r_) == 6:
            out.append(tuple(int(v) for v in r_))
        elif isinstance(r_, list) and len(r_) == 3:
            out.append((int(r_[0]), int(r_[1]), int(r_[2]), 255, 40, 255))
        elif isinstance(r_, list):
            # 4 or 5 numbers read two ways (S_HI or V_MIN as the fourth, 2026-11-17 crossed messages): refuse, not guess.
            raise SystemExit(f'colour range {r_}: write [H_LO,H_HI,S_LO,S_HI,V_LO,V_HI] or [H_LO,H_HI,S_MIN]')
    return out or None


# A clip re-shot with a painted prop (武器動補 2026-11-17: scripts/flowhmr_prop_colors.json, {clip: {shaft: [...], tip: [...]}}):
# its shaft colour replaces the wood, its tip colour (if any) tells which end is the tip.
_COLORS = {}
_cj = os.path.join(ROOT, 'scripts', 'flowhmr_prop_colors.json')
if os.path.isfile(_cj):
    try:
        _COLORS = (json.load(open(_cj, encoding='utf-8')) or {}).get(OUT_NAME) or {}
    except (ValueError, OSError):
        _COLORS = {}
# --prop-color first, else the clip's json entry, else wood. The tip colour only from the json.
SHAFT = _ranges(a.prop_color) if a.prop_color is not None else _ranges(_COLORS.get('shaft'))
# The checker's own tip colour when it needs a stricter one than the track's (tip_check; 玉子 CritPowerT 2026-11-25: the
# track's tip 140-175 S120 V60 found the draw well with --bow-tip-paint, but here it took her purple stockings, grown
# onto the bow, and the size read 1.06 against 0.667; the bright tips alone, S150 V150, gave 0.66). Else the tip.
TIP = _ranges(_COLORS.get('tip_check') or _COLORS.get('tip'))


def range_mask(f, ranges):
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    m = np.zeros(hsv.shape[:2], bool)
    for h0, h1, s0, s1, v0, v1 in ranges:
        hh = (hsv[..., 0] >= h0) & (hsv[..., 0] <= h1) if h0 <= h1 else (hsv[..., 0] >= h0) | (hsv[..., 0] <= h1)
        m |= hh & (hsv[..., 1] >= s0) & (hsv[..., 1] <= s1) & (hsv[..., 2] >= v0) & (hsv[..., 2] <= v1)
    return m.astype(np.uint8) * 255


def prop_mask(f):
    if SHAFT:
        m = range_mask(f, SHAFT)
        return cv2.bitwise_or(m, range_mask(f, TIP)) if TIP else m
    return wood_mask(f)


def tip_centroid(f, line=None, wrist=None, person_h=None):
    # The painted tip's middle on the picture, or None. Not simply the largest blob (katana session 2026-11-18, the same
    # rules as flowhmr_prop_track.py tip_counts, 90e4ade2): 佐佐木 Critical2's magenta range 140-175 takes the pink fist.
    #   skin: a blob whose median hue is 170 and over or 10 and under (OpenCV H) is a fist or a face, never the tip;
    #   on the line: with the picture's prop line, only blobs within max(25 px, 12% of its length) of it and along it no
    #     further than 30% past either end;
    #   not the fist: none within max(18% of the line, 12% of the person's height) of the grip wrist;
    #   of those at least a quarter of the largest, the one furthest along the line from the grip wrist.
    # Without a line it falls back to the largest non-skin blob.
    if not TIP:
        return None
    m = range_mask(f, TIP)
    n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(m, 8)
    if n_ < 2:
        return None
    hue_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)[..., 0]
    ok_ = []
    for i_ in range(1, n_):
        if st_[i_, cv2.CC_STAT_AREA] < 20:
            continue
        h_ = float(np.median(hue_[lab_ == i_]))
        if h_ >= 170 or h_ <= 10:
            continue
        ok_.append(i_)
    if not ok_:
        return None
    if line is None:
        return tuple(cen_[max(ok_, key=lambda i_: st_[i_, cv2.CC_STAT_AREA])])
    e0, e1 = np.asarray(line['ends'][0], float), np.asarray(line['ends'][1], float)
    run = max(1.0, float(np.linalg.norm(e1 - e0)))
    u = (e1 - e0) / run
    w_ = np.asarray(wrist, float) if wrist is not None else None
    near = max(0.18 * run, 0.12 * float(person_h)) if person_h else 0.18 * run
    w_al = float((w_ - e0) @ u) if w_ is not None else 0.0
    cand = []
    for i_ in ok_:
        c_ = np.asarray(cen_[i_], float)
        d_ = c_ - e0
        al = float(d_ @ u)
        if abs(d_[0] * u[1] - d_[1] * u[0]) > max(25.0, 0.12 * run) or not (-0.3 * run <= al <= 1.3 * run):
            continue
        if w_ is not None and np.linalg.norm(c_ - w_) < near:
            continue
        cand.append((abs(al - w_al), i_))
    if not cand:
        return None
    big = max(st_[i_, cv2.CC_STAT_AREA] for _, i_ in cand)
    tip_ = tuple(cen_[max(c for c in cand if st_[c[1], cv2.CC_STAT_AREA] >= 0.25 * big)[1]])
    if SHORT_TIP:
        # A tanto (服部 HitJ5 82, B 2026-11-21): the whole blade is 25-40 px; its pale magenta tip can fall out of the tip
        # range while the purple band's pinkish part by the fist falls in, and FlowHMR's wrist lands on the tip as often as on
        # the fist, so the blob picked above can be at the fist. Where it picked one, the red glove decides: the line's end
        # farther from the glove's centre is the tip. Where it picked none, as before.
        hsv_ = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
        ry, rx = np.nonzero((((hsv_[..., 0] <= 8) | (hsv_[..., 0] >= 172)) & (hsv_[..., 1] >= 140) & (hsv_[..., 2] >= 70)))
        if len(rx):
            P_ = np.stack([rx, ry], 1).astype(float)
            P_ = P_[np.linalg.norm(P_ - 0.5 * (e0 + e1), axis=1) <= 0.75 * run + 15.0]
            if len(P_) >= 20:
                g_ = P_.mean(0)
                return tuple(e0 if np.linalg.norm(e0 - g_) > np.linalg.norm(e1 - g_) else e1)
    return tip_


def person_height_px(k):
    # The person's height on the checked picture: FlowHMR's box (30 fps video pixels) scaled to the source's.
    if FB is None:
        return None
    ti = min(len(FB) - 1, round(source_frame30(k)))
    hb = float(FB[ti][3] - FB[ti][1])
    if _flow30_h is None:
        return hb
    return hb * source[0].shape[0] / _flow30_h


# Wood that never moves (the training dummy, its pegs): wood in nearly every frame of the video. The props move.
_samples = source[::max(1, len(source) // 40)]
# 0.6, not 0.85: a Grok dummy sways a little and its edges fell under 0.85, so a post's edge was taken for the blade
# (佐佐木 Fh_SasakiKojiro_Attack 6-27, 2026-11-17).
WOODFREQ = np.mean([wood_mask(f_) > 0 for f_ in _samples], axis=0)
STATIC = (WOODFREQ >= 0.6).astype(np.uint8) * 255
# Only a tall standing thing is the dummy: a prop held still (an idle, a spear aimed at the camera) stays (真田 FlameFangs).
_n, _lab, _st, _ = cv2.connectedComponentsWithStats(STATIC, 8)
STATIC = np.isin(_lab, [i for i in range(1, _n) if _st[i, cv2.CC_STAT_HEIGHT] > 0.3 * STATIC.shape[0]]).astype(np.uint8) * 255
STATIC = cv2.dilate(STATIC, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (15, 15)))
# Around the dummy (its post and what leans on it): where resident wood is the dummy's, not a prop.
_zk = max(15, int(0.15 * STATIC.shape[0]) | 1)
DUMMY_ZONE = cv2.dilate(STATIC, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (_zk, _zk)))


def source_frame30(k):
    # The clip frame's place in the FlowHMR 30 fps timeline (the bake's frames; a prop track's rows count these).
    return float(mapped[min(k, len(mapped) - 1)]) if mapped else first + k * step


def source_index(k):
    # ... and in the video's own frames (Grok 24 fps), for the picture.
    return min(len(source) - 1, round(source_frame30(k) / fps * src_fps))


# ---- view alignment (--align): which way round the hero the video saw it, by silhouettes ----------------------------------
def person_mask(f):
    # The person on the plain studio backdrop, by GrabCut (a graph cut on colour models, no learned model): seeded with what
    # differs from the backdrop's colour (taken on the picture's border), the dummy and the border itself as backdrop.
    h, w = f.shape[:2]
    lab = cv2.cvtColor(f, cv2.COLOR_BGR2LAB).astype(np.float32)
    border = np.concatenate([lab[:8].reshape(-1, 3), lab[-8:].reshape(-1, 3), lab[:, :8].reshape(-1, 3), lab[:, -8:].reshape(-1, 3)])
    diff = np.linalg.norm(lab - np.median(border, 0), axis=2)
    diff8 = np.clip(diff * 4, 0, 255).astype(np.uint8)
    _, fg = cv2.threshold(cv2.GaussianBlur(diff8, (5, 5), 0), 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
    mask = np.full((h, w), cv2.GC_PR_BGD, np.uint8)
    mask[fg > 0] = cv2.GC_PR_FGD
    mask[STATIC > 0] = cv2.GC_BGD
    mask[:4], mask[-4:], mask[:, :4], mask[:, -4:] = cv2.GC_BGD, cv2.GC_BGD, cv2.GC_BGD, cv2.GC_BGD
    bgd, fgd = np.zeros((1, 65), np.float64), np.zeros((1, 65), np.float64)
    cv2.grabCut(f, mask, None, bgd, fgd, 4, cv2.GC_INIT_WITH_MASK)
    m = ((mask == cv2.GC_FGD) | (mask == cv2.GC_PR_FGD)).astype(np.uint8) * 255
    m[STATIC > 0] = 0
    n, lab_, stats, _ = cv2.connectedComponentsWithStats(m, 8)
    if n < 2:
        return m
    big = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
    return (lab_ == big).astype(np.uint8) * 255


def normalised(m, size=256):
    ys, xs = np.nonzero(m)
    if len(xs) == 0:
        return np.zeros((size, size), np.uint8)
    crop = m[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    sc = (size - 8) / crop.shape[0]
    cw = max(1, int(round(crop.shape[1] * sc)))
    crop = cv2.resize(crop, (min(cw, size), size - 8), interpolation=cv2.INTER_NEAREST)
    out = np.zeros((size, size), np.uint8)
    cx = int(np.mean(np.nonzero(crop)[1])) if crop.any() else crop.shape[1] // 2
    x0 = max(0, min(size - crop.shape[1], size // 2 - cx))
    out[4:4 + crop.shape[0], x0:x0 + crop.shape[1]] = crop
    return out


if a.align:
    ydir = os.path.join(DIAG_ROOT, f'{a.name}-{a.hero}-yaw')
    yr = json.load(open(os.path.join(ydir, 'render.json'), encoding='utf-8'))
    frames_ = sorted({int(n[len(a.hero) + 1:].split('_')[0]) for n in os.listdir(ydir) if n.startswith(a.hero + '_') and n.endswith('_lit.png')})
    scores = {}
    srcs = {k: normalised(person_mask(source[source_index(k)])) for k in frames_}
    # FlowHMR's own camera gives the view to within a few tens of degrees (the render's 0, 巡檢 2026-11-17); silhouettes
    # only fine-tune it within +-20, where a turned-round body's silhouette cannot win by being its mirror image.
    for t in (340, 350, 0, 10, 20):
        total = 0.0
        for k in frames_:
            g = cv2.imread(os.path.join(ydir, f'{a.hero}_{k:03d}_y{t:03d}_lit.png'), cv2.IMREAD_GRAYSCALE)
            gm = normalised(((g > 12).astype(np.uint8) * 255))
            inter = np.logical_and(gm > 0, srcs[k] > 0).sum()
            union = np.logical_or(gm > 0, srcs[k] > 0).sum()
            total += inter / max(union, 1)
        scores[t] = total / len(frames_)
    best = max(scores, key=scores.get)
    rank = sorted(scores.items(), key=lambda kv: -kv[1])
    out = {'clip': a.name, 'hero': a.hero, 'best_yaw_deg': best, 'iou': round(scores[best], 3),
           'runner_up': [[t, round(v, 3)] for t, v in rank[1:4]], 'frames': frames_, 'mirror_source': mirror}
    json.dump(out, open(os.path.join(ydir, 'align.json'), 'w', encoding='utf-8'), indent=1)
    # The picture: each frame's source silhouette (green) over the best view's (red).
    tiles = []
    for k in frames_:
        g = cv2.imread(os.path.join(ydir, f'{a.hero}_{k:03d}_y{best:03d}_lit.png'), cv2.IMREAD_GRAYSCALE)
        gm = normalised(((g > 12).astype(np.uint8) * 255))
        tile = np.zeros((256, 256, 3), np.uint8)
        tile[..., 1] = srcs[k]
        tile[..., 2] = gm
        tiles.append(tile)
    cv2.imencode('.png', np.hstack(tiles))[1].tofile(os.path.join(ydir, 'align.png'))
    print(f'weapon check align {a.name}: best yaw {best} deg (IoU {scores[best]:.3f}); next {rank[1:4]}')
    raise SystemExit(0)

frames_dir = a.frames_dir or os.path.join(DIAG_ROOT, f'{a.name}-{a.hero}')
render = json.load(open(os.path.join(frames_dir, 'render.json'), encoding='utf-8'))
# 兩手掌心在手骨座標裡的位置（flowhmr_ue_retarget.py fist_frame，diag 2026-11-19 起才有）：雙手段量遊戲左掌是否在刀柄上。
FISTS = render.get('fist_frames') or {}


def _qrot(q, v):
    q, v = np.asarray(q, np.float64), np.asarray(v, np.float64)
    t = 2.0 * np.cross(q[:3], v)
    return v + q[3] * t + np.cross(q[:3], t)
armed = render.get('diag_armed_2' if a.offhand else 'diag_armed') or {}
if FLOOR_BODY and armed:
    # The record's weapon hand comes first in its bones (flowhmr_diag_capture.py armed).
    _floor_hand = next(iter(next(iter(armed.values())).get('bones') or {'hand_r': 0}))[-1]
    FLOOR = FLOOR_BODY if FLOOR_BODY['side'] in ('both', _floor_hand) else None
assert armed, ('render.json has no diag_armed_2: the clip was rendered without a second weapon (flowhmr_styles.lua OFFHAND)'
               if a.offhand else 'render.json has no diag_armed: run `flowhmr_clip.lua diag` again (recorded since 2026-11-17)')
# 漸進轉正（bake --face-ramp，報告 face_ramp；巡檢 2026-11-24 比照身體檢查器）：漸進期間遊戲身體和武器都比最終轉正少轉
# (1-w)·turned_deg，w 是片段格 k 的 smoothstep 權重（和 bake 同一條）。這是 bake 參數算得出來的已知值：比對前把每格的
# 武器兩端、骨頭（位置和朝向）、武器三軸都繞骨盆垂直軸轉回 -(1-w)·turned_deg，不移動診斷相機。沒有 face_ramp 的片不經過這段。
FACE_RAMP = baked.get('face_ramp') or None


def ramp_yaw(k):
    if not FACE_RAMP:
        return 0.0
    lo, hi = FACE_RAMP['from_frame'], FACE_RAMP['to_frame']
    if k >= hi:
        return 0.0
    x = 0.0 if k <= lo else (k - lo) / max(hi - lo, 1e-9)
    return -(1.0 - x * x * (3 - 2 * x)) * float(FACE_RAMP['turned_deg'])


def _unramp(k, rec):
    yaw = ramp_yaw(k)
    bn = rec.get('bones') or {}
    piv = (bn.get('pelvis') or {}).get('p')
    if piv is None and 'thigh_l' in bn and 'thigh_r' in bn:
        piv = [(bn['thigh_l']['p'][i] + bn['thigh_r']['p'][i]) / 2 for i in range(3)]
    if not yaw or piv is None:
        return
    c_, s_ = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    hz = (0.0, 0.0, math.sin(math.radians(yaw) / 2), math.cos(math.radians(yaw) / 2))

    def pt(p):
        x0, y0 = p[0] - piv[0], p[1] - piv[1]
        return [x0 * c_ - y0 * s_ + piv[0], x0 * s_ + y0 * c_ + piv[1], p[2]]

    def vec(v):
        return [v[0] * c_ - v[1] * s_, v[0] * s_ + v[1] * c_, v[2]]
    for key_ in ('min_x', 'max_x'):
        if rec.get(key_) is not None:
            rec[key_] = pt(rec[key_])
    for b_ in bn.values():
        if b_.get('p') is not None:
            b_['p'] = pt(b_['p'])
        if b_.get('q') is not None:
            ax_, ay_, az_, aw_ = hz; bx_, by_, bz_, bw_ = b_['q']
            b_['q'] = [aw_ * bx_ + ax_ * bw_ + ay_ * bz_ - az_ * by_, aw_ * by_ - ax_ * bz_ + ay_ * bw_ + az_ * bx_,
                       aw_ * bz_ + ax_ * by_ - ay_ * bx_ + az_ * bw_, aw_ * bw_ - ax_ * bx_ - ay_ * by_ - az_ * bz_]
    if rec.get('axes'):
        rec['axes'] = {n_: vec(v_) for n_, v_ in rec['axes'].items()}


if FACE_RAMP:
    for _k, _rec in armed.items():
        _unramp(int(_k), _rec)
cam = render['diag_frames']['cameras']['armed']
_align = os.path.join(DIAG_ROOT, f'{a.name}-{a.hero}-yaw', 'align.json')
VIEW = json.load(open(_align, encoding='utf-8')) if os.path.isfile(_align) else None


def painted_extent(f, line):
    # A painted prop's whole length along the picture's line (火槍 session 2026-11-18): prop_line opens thick wood away, the
    # dummy's post and forearms, and with them a green gun's stock (雜賀 StageVolley 12: the whole gun about 220 px, the line
    # about 125; Critical 45: 225 against 160), so the green re-shoots read 0.23-0.27 against the wood guns' 0.42-0.57.
    # Every painted pixel within a band of the line (6% of the picture's height either side), projected on it: the 2nd to
    # the 98th percentile, gaps under a fist included. The paint is the prop's alone (not the dummy's wood).
    if not SHAFT or line is None:
        return None
    m = prop_mask(f)
    ys, xs = np.nonzero(m)
    if len(xs) < 40:
        return None
    e0, e1 = np.asarray(line['ends'][0], np.float64), np.asarray(line['ends'][1], np.float64)
    run = float(np.linalg.norm(e1 - e0))
    if run < 1.0:
        return None
    u = (e1 - e0) / run
    d = np.stack([xs, ys], 1).astype(np.float64) - e0
    al = d @ u
    off = np.abs(d[:, 0] * u[1] - d[:, 1] * u[0])
    band = 0.06 * f.shape[0]
    keep = (off <= band) & (al >= -1.0 * run) & (al <= 2.0 * run)
    if keep.sum() < 40:
        return None
    lo, hi = np.percentile(al[keep], [2, 98])
    return float(hi - lo)


AXE = _hero_weapon(a.hero) in ('war_axe', 'club')
# A weapon the game holds in both hands though it hangs on one (巡檢 2026-11-24): 雜賀's matchlock, the poles, the axes.
TWO_HANDED = bool(GUN or POLE or AXE)
# A short blade (flowhmr_styles.lua weapon='tanto'): its painted tip is told from the glove's rim by the glove (tip_centroid).
SHORT_TIP = _hero_weapon(a.hero) == 'tanto'
# Clips whose tanto hangs by the thigh, its two bands side by side 0.28-0.4 as wide as long: such pieces stand in where no
# line passes (prop_line). By clip name, not by hero: on the delivered IdleJ5 they replaced the track in 11 frames.
SHORT_WIDE_CLIPS = {'Fh_HattoriHanzo_HitJ5'}
# A war axe painted only at its head (協調者 2026-11-21, 小島／村上 J5 from B's v3 reference: the head's edge bands yellow and
# purple, the haft dark red and black, no coloured line along it): the haft's line on the picture is the red glove's centre
# to the head's yellow-purple seam, which runs along the haft's axis through the head (flowhmr_prop_track.py AXE_HEAD).
_EB = _COLORS.get('edge_bands') if isinstance(_COLORS.get('edge_bands'), list) and len(_COLORS.get('edge_bands')) == 2 else None
AXE_HEAD = AXE and SHAFT is not None and _EB is not None
AXE_BANDS = [_ranges(b_) for b_ in _EB] if AXE_HEAD else None


def axe_head_line(f, grip=None):
    # The head first (the painted blobs, by the source wrist when one is given), then the red piece nearest its seam:
    # 村上's armour is red too (HitJ5 24: the largest red piece by the wrist was the breastplate).
    H = f.shape[0]
    ya, pu = range_mask(f, AXE_BANDS[0]), range_mask(f, AXE_BANDS[1])
    head = cv2.bitwise_or(ya, pu)
    if TIP:
        head = cv2.bitwise_or(head, range_mask(f, TIP))
    head = cv2.morphologyEx(head, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
    n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(head, 8)
    hk = [k for k in range(1, n_) if st_[k, cv2.CC_STAT_AREA] >= 0.0004 * H * H]
    if grip is not None:
        hk = [k for k in hk if math.dist(cen_[k], grip) <= 0.35 * H] or hk
    if not hk:
        return None
    hm = np.isin(lab_, hk).astype(np.uint8) * 255
    k5 = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    seam = cv2.bitwise_and(cv2.dilate(cv2.bitwise_and(ya, hm), k5), cv2.dilate(cv2.bitwise_and(pu, hm), k5))
    ys, xs = np.nonzero(seam)
    if len(xs) < 15:
        return None
    B = np.array([xs.mean(), ys.mean()])
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    red = ((((hsv[..., 0] <= 8) | (hsv[..., 0] >= 172)) & (hsv[..., 1] >= 140) & (hsv[..., 2] >= 70)).astype(np.uint8) * 255)
    red = cv2.morphologyEx(red, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
    n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(red, 8)
    ok_ = [k for k in range(1, n_) if st_[k, cv2.CC_STAT_AREA] >= 0.0002 * H * H and math.dist(cen_[k], B) <= 0.25 * H]
    if not ok_:
        return None
    # Nearest the seam and the source's grip wrist together: the glove's fist is at both, an armour plate at one at most
    # (村上 CastJ5 90-102: a red thigh plate 3 px nearer the seam than the glove).
    R = np.asarray(cen_[min(ok_, key=lambda k: math.dist(cen_[k], B) + (math.dist(cen_[k], grip) if grip is not None else 0.0))], np.float64)
    run = float(np.linalg.norm(B - R))
    if run < 0.03 * H:
        return None
    return {'ends': (R, B), 'len': run, 'ambiguous': False, 'pieces': 1, 'whole': False, 'axe_head': True}


_AXE_STATIC = []


def _axe_static():
    # The dummy only: STATIC's pieces whose middle stands off the person's usual box (an axe held still through an idle,
    # with the arms on it, is as resident and as tall as a post; 村上 Idle has no dummy and STATIC was the axe itself).
    if _AXE_STATIC:
        return _AXE_STATIC[0]
    # Loaded here, not from FB: prop_line needs it before FB is read (弓 2026-11-20, 村上 Idle 9 frames without a line).
    out = STATIC
    try:
        fb_ = np.asarray(np.load(os.path.join(ROOT, 'third_party', 'flowhmr', 'output', a.name, a.name + '_bbox.npz'))['bbox'], np.float64)
        c_ = cv2.VideoCapture(_flow30)
        h30_ = float(c_.get(cv2.CAP_PROP_FRAME_HEIGHT)) or None
        c_.release()
    except (OSError, KeyError, ValueError):
        fb_ = None
    if fb_ is not None and len(fb_):
        sc = source[0].shape[0] / h30_ if h30_ else 1.0
        x0, x1 = float(np.median(fb_[:, 0])) * sc, float(np.median(fb_[:, 2])) * sc
        if mirror:
            x0, x1 = source[0].shape[1] - x1, source[0].shape[1] - x0
        n_, lab_, st_, cen_ = cv2.connectedComponentsWithStats(STATIC, 8)
        out = np.isin(lab_, [i_ for i_ in range(1, n_) if not (x0 <= cen_[i_][0] <= x1)]).astype(np.uint8) * 255
    _AXE_STATIC.append(out)
    return out


def axe_extent(f, line):
    # A wooden axe's whole length on the picture (弓 session 2026-11-20，巡檢同意; 村上 Idle 0.41 / 小島 Move 0.36 against
    # 0.66-0.77 by eye): prop_line keeps the thin haft between the fists and the head's neck, so the head and the butt past
    # the hands drop out. Along the line's axis: the haft runs on over thin wood near the axis (gaps up to a fist, 12% of the
    # picture's height), and a thick wood blob at either end of that run (the head) adds its far reach. The dummy's wood
    # (STATIC) is not the prop. None without wood or an axe hero.
    if not AXE or SHAFT or line is None:
        return None
    H = f.shape[0]
    m = cv2.bitwise_and(wood_mask(f), cv2.bitwise_not(_axe_static()))
    e0, e1 = np.asarray(line['ends'][0], np.float64), np.asarray(line['ends'][1], np.float64)
    run = float(np.linalg.norm(e1 - e0))
    if run < 1.0:
        return None
    u = (e1 - e0) / run
    ys, xs = np.nonzero(m)
    if len(xs) < 40:
        return None
    d = np.stack([xs, ys], 1).astype(np.float64) - e0
    al = d @ u
    off = np.abs(d[:, 0] * u[1] - d[:, 1] * u[0])
    gap = 0.12 * H
    lo, hi = 0.0, run
    thin = np.sort(al[off <= max(6.0, 0.012 * H)])
    for v in thin[thin > hi]:
        if v - hi > gap:
            break
        hi = float(v)
    for v in thin[thin < lo][::-1]:
        if lo - v > gap:
            break
        lo = float(v)
    k = max(9, int(round(0.03 * H)) | 1)
    fat = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k)))
    n_, lab_, st_, _ = cv2.connectedComponentsWithStats(fat, 8)
    lo2, hi2 = lo, hi
    for i_ in range(1, n_):
        if st_[i_, cv2.CC_STAT_AREA] < 0.002 * H * H:
            continue
        by, bx = np.nonzero(lab_ == i_)
        bd = np.stack([bx, by], 1).astype(np.float64) - e0
        bal, boff = bd @ u, np.abs(bd[:, 0] * u[1] - bd[:, 1] * u[0])
        if float(np.min(boff)) > 0.02 * H:
            continue                                   # not on the haft's line
        b_lo, b_hi = np.percentile(bal, [2, 98])
        # A head sits at an end of the haft's run and reaches past it; a blob in the middle (a fist) adds nothing.
        if b_hi > hi and b_lo <= hi + 0.05 * H and b_lo >= hi - 0.25 * H:
            hi2 = max(hi2, float(b_hi))
        if b_lo < lo and b_hi >= lo - 0.05 * H and b_hi <= lo + 0.25 * H:
            lo2 = min(lo2, float(b_lo))
    if os.environ.get('OM_AXE_DEBUG'):
        q0, q1 = e0 + u * lo2, e0 + u * hi2
        print('AXE', [round(float(v)) for v in (*e0, *e1, *q0, *q1)], round(float(hi2 - lo2)), round(run))
    return float(hi2 - lo2)


_AXE_ZONE = []


def _dummy_zone():
    # DUMMY_ZONE, for an axe hero round the dummy only (_axe_static): an axe held still is not the dummy's.
    if not AXE:
        return DUMMY_ZONE
    if not _AXE_ZONE:
        _AXE_ZONE.append(cv2.dilate(_axe_static(), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (_zk, _zk))))
    return _AXE_ZONE[0]


def pistol_barrel(pts, H):
    # A pistol's paint is one wide blob, barrel and grip together (濃姬 2026-11-24: 0.34-0.48 as wide as long, past the
    # 0.25 a haft or blade passes): its line is the barrel, the longest straight run through it, not the blob's main axis
    # (the grip pulls that toward the handle). The points along that run, or None.
    c = pts.mean(0)
    q = pts - c
    band = max(3.0, 0.012 * H)
    best = None
    for th in range(0, 180, 2):
        u = np.array([math.cos(math.radians(th)), math.sin(math.radians(th))])
        n_ = np.array([-u[1], u[0]])
        al, pe = q @ u, q @ n_
        rows = np.round(pe / band).astype(int)
        for r_ in np.unique(rows):
            a_ = np.sort(al[rows == r_])
            if len(a_) < 10:
                continue
            gaps = np.nonzero(np.diff(a_) > 4.0)[0]
            starts = np.concatenate([[0], gaps + 1])
            ends = np.concatenate([gaps, [len(a_) - 1]])
            k_ = int(np.argmax(a_[ends] - a_[starts]))
            run = float(a_[ends[k_]] - a_[starts[k_]])
            if best is None or run > best[0]:
                best = (run, u, n_, r_ * band, a_[starts[k_]], a_[ends[k_]])
    if best is None or best[0] < 0.04 * H:
        return None
    run, u, n_, off, lo, hi = best
    al, pe = q @ u, q @ n_
    sel = (np.abs(pe - off) <= 1.5 * band) & (al >= lo - 2) & (al <= hi + 2)
    return pts[sel] if int(sel.sum()) >= 20 else None


def prop_line(f, grip=None):
    # An axe hero: only the dummy's resident wood is taken away, not an axe held still in the person's box (弓 2026-11-20,
    # 村上 Idle: its slanted haft stood 0.39 of the picture tall and was masked as a post, 9 frames without a line).
    if AXE_HEAD:
        return axe_head_line(f, grip)
    m = cv2.bitwise_and(prop_mask(f), cv2.bitwise_not(_axe_static() if AXE else STATIC))
    H = f.shape[0]
    # Thick wood (the dummy's post, forearms in warm light) is opened away; what is left thin is a prop, a peg or an edge.
    k = max(9, int(round(H * 0.03)) | 1)
    fat = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k)))
    # The dummy: the tallest thick wood, its pegs within a peg's length of it (they read as short thin props otherwise).
    post = np.zeros_like(fat)
    nf, fl, fs, _ = cv2.connectedComponentsWithStats(fat, 8)
    tall = [i for i in range(1, nf) if fs[i, cv2.CC_STAT_HEIGHT] > 0.3 * H]
    if tall:
        post[fl == max(tall, key=lambda i: fs[i, cv2.CC_STAT_AREA])] = 255
        reach = int(0.09 * H) | 1
        post = cv2.dilate(post, cv2.getStructuringElement(cv2.MORPH_RECT, (2 * reach + 1, 9)))
    fat = cv2.dilate(fat, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k // 2 | 1, k // 2 | 1)))
    thin = cv2.bitwise_and(m, cv2.bitwise_not(fat))
    thin = cv2.morphologyEx(thin, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
    sat = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)[..., 1]
    n, labels, stats, _ = cv2.connectedComponentsWithStats(thin, 8)
    comps = [(labels, i, 'thin') for i in range(1, n) if stats[i, cv2.CC_STAT_AREA] >= 40]
    # A painted prop thicker than the opening (雜賀 Critical3J2 2026-11-21: the green gun's barrel, 15-20 px against the
    # 15 px opening, went with the thick wood and a 36 px sliver by the stock read the gun 25-30 degrees off level): the
    # paint is no post or forearm, so the whole painted parts are pieces too (the long-and-narrow rule below still applies).
    if SHAFT:
        whole = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
        nf0, fl0, fs0, _ = cv2.connectedComponentsWithStats(whole, 8)
        comps += [(fl0, i, 'whole') for i in range(1, nf0) if fs0[i, cv2.CC_STAT_AREA] >= 40 and fs0[i, cv2.CC_STAT_HEIGHT] <= 0.3 * H]
    pieces = []
    wide_short = []
    for labels, i, src_ in comps:
        ys, xs = np.nonzero(labels == i)
        pts = np.stack([xs, ys], 1).astype(np.float64)
        c = pts.mean(0)
        u, s_, vt = np.linalg.svd(pts - c, full_matrices=False)
        axis = vt[0]
        proj = (pts - c) @ axis
        length = float(proj.max() - proj.min())
        width = float(2.0 * s_[1] / math.sqrt(len(pts))) * 2.0 if len(pts) > 1 else 0.0
        # A bow is an arc and its grip holds a fist and the arrow's head: far wider than a straight haft.
        if (PISTOL_CHECK and src_ == 'whole' and length >= 0.04 * H and 0.25 * length < width <= 0.6 * length
                and float(np.median(sat[ys, xs])) >= 90):
            bp_ = pistol_barrel(pts, H)
            if bp_ is not None:
                pts = bp_
                c = pts.mean(0)
                u, s_, vt = np.linalg.svd(pts - c, full_matrices=False)
                axis = vt[0]
                proj = (pts - c) @ axis
                length = float(proj.max() - proj.min())
                width = float(2.0 * s_[1] / math.sqrt(len(pts))) * 2.0 if len(pts) > 1 else 0.0
                ys, xs = pts[:, 1].astype(int), pts[:, 0].astype(int)
        if length < 0.04 * H or width > (0.6 if KIND == 'bow' else 0.25) * length or float(np.median(sat[ys, xs])) < 90:
            # A tanto's two painted bands side by side make it 0.28-0.4 as wide as long (服部 HitJ5 70-91, hanging by the
            # thigh): kept aside, taken only where no piece passes as above, for the clips listed (SHORT_WIDE_CLIPS).
            if SHORT_TIP and a.name in SHORT_WIDE_CLIPS and length >= 0.04 * H and width <= 0.45 * length and float(np.median(sat[ys, xs])) >= 90:
                wide_short.append({'pts': pts, 'c': c, 'axis': axis, 'len': length, 'bent': width / max(length, 1.0), 'src': src_})
            continue
        # Wood that sits there most of the clip (a dummy's brace that the feet keep hiding, under STATIC's 0.6: 佐佐木
        # Critical2, 2026-11-17) is not a swung blade (over 0.2 of the clip), when it is by the dummy and not in the hands.
        # Not for a bow (a draw holds it still), and not for a blade held still in the hands away from the dummy (伊達 Idle,
        # katana2h 2026-11-17: the whole idle's katana was dropped as background).
        if KIND != 'bow' and float(WOODFREQ[ys, xs].mean()) > 0.2:
            near_dummy = float((_dummy_zone()[ys, xs] > 0).mean()) > 0.3
            in_hands = grip is not None and min(math.dist(grip, (float(x_), float(y_))) for x_, y_ in pts[::max(1, len(pts) // 200)]) < 0.08 * H
            if near_dummy and not in_hands:
                continue
        # A peg: short and at the dummy's post. A long prop passing in front of the post stays.
        if post[int(c[1]), int(c[0])] and length < 0.15 * H:
            continue
        pieces.append({'pts': pts, 'c': c, 'axis': axis, 'len': length, 'bent': width / max(length, 1.0), 'src': src_})
    # The whole painted parts only where the thin ones missed a thick prop (Critical3J2: a sliver at 30 degrees, the gun at
    # 3): the longest whole one as wide as 0.6 of the opening or more (a gun's barrel; a blade stays with the thin pieces),
    # at least twice the longest thin one and 12 degrees or more off it. A frame with no thin piece at all stays without a
    # line (佐佐木 Attack: a swing's blur, 35 px wide). Where the thin pieces lie along the paint already, the line stays as
    # it was (the delivered clips' sizes and grips were judged on it; 60 painted clips' verdicts unchanged, B 2026-11-21).
    use_whole = False
    if SHAFT:
        th_ = [p for p in pieces if p['src'] == 'thin']
        wh_ = [p for p in pieces if p['src'] == 'whole']
        bt_ = max(th_, key=lambda p: p['len']) if th_ else None
        bw_ = max(wh_, key=lambda p: p['len']) if wh_ else None
        use_whole = (KIND != 'bow' and bw_ is not None and bt_ is not None and bw_['bent'] * bw_['len'] >= 0.6 * k
                     and bw_['len'] >= 2.0 * bt_['len'] and abs(float(np.dot(bw_['axis'], bt_['axis']))) < math.cos(math.radians(12)))
        # A pistol: the thin opening leaves slivers of it at most, so its whole painted blob (cut to the barrel above)
        # counts as soon as it is the longer (濃姬 2026-11-24).
        use_whole = use_whole or bool(PISTOL_CHECK and bw_ is not None and (bt_ is None or bw_['len'] >= bt_['len']))
        pieces = th_ + (wh_ if use_whole else [])
    if not pieces and wide_short:
        pieces = [p for p in wide_short if p['src'] == 'thin'] or wide_short
    if not pieces:
        return None
    pieces.sort(key=lambda p: -p['len'])
    rival = None
    if KIND == 'bow':
        # A bow is curved and a hand splits it into its two limbs; the arrow across it is the straightest long piece.
        straight = [p for p in pieces if p['bent'] < 0.035 and p['len'] > 0.1 * H]
        arrow = straight[0] if straight and len(pieces) > 1 else None
        rest = [p for p in pieces if p is not arrow]
        best = rest[0]
        # The limbs either side of the fist: grown piece by piece while one comes within a hand's width of the bow so far.
        keep, left = [best], rest[1:]
        grown = True
        while grown and left:
            grown = False
            have = np.concatenate([p['pts'][::4] for p in keep])
            for i in range(len(left) - 1, -1, -1):
                q = left[i]['pts'][::4]
                gap = float(np.min(np.linalg.norm(q[:, None, :] - have[None, :, :], axis=2)))
                if gap < 0.1 * H:
                    keep.append(left.pop(i)); grown = True
        # A painted bow (稻姬 CastB, B 2026-11-24, 巡檢 (a)): its wider limb goes with the thick opening above, the thin pieces
        # held the other limb only and the chord read half the bow (CastB 0-60: 74.9 against 96 tip to tip, its size 0.49
        # against 1.47). The paint and the painted tips, whole, are grown onto the limbs the same way, a hand's width apart.
        if SHAFT:
            whole_ = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
            nb_, bl_, bs_, _ = cv2.connectedComponentsWithStats(whole_, 8)
            left = []
            for i in range(1, nb_):
                if bs_[i, cv2.CC_STAT_AREA] < 40:
                    continue
                ys_, xs_ = np.nonzero(bl_ == i)
                left.append({'pts': np.stack([xs_, ys_], 1).astype(np.float64)})
            grown = True
            while grown and left:
                grown = False
                have = np.concatenate([p['pts'][::4] for p in keep])
                for i in range(len(left) - 1, -1, -1):
                    q = left[i]['pts'][::4]
                    gap = float(np.min(np.linalg.norm(q[:, None, :] - have[None, :, :], axis=2)))
                    if gap < 0.1 * H:
                        keep.append(left.pop(i)); grown = True
    else:
        best = pieces[0]
        # Pieces of the same prop on the other side of a fist: on its line and about parallel.
        keep = [best]
        for p in pieces[1:]:
            off = p['c'] - best['c']
            dist = abs(off[0] * best['axis'][1] - off[1] * best['axis'][0])
            par = abs(float(np.dot(p['axis'], best['axis'])))
            if dist < 0.02 * H + 6 and par > math.cos(math.radians(12)):
                keep.append(p)
        # Ambiguous when another long straight piece runs another way.
        kept = {id(p) for p in keep}
        rival = next((p for p in pieces[1:] if id(p) not in kept and p['len'] > 0.6 * best['len']), None)
    pts = np.concatenate([p['pts'] for p in keep])
    if KIND == 'bow':
        # The bow's line is its chord, tip to tip: the two bow pixels farthest apart.
        hull = cv2.convexHull(pts.astype(np.float32)).reshape(-1, 2).astype(np.float64)
        dd = np.linalg.norm(hull[:, None, :] - hull[None, :, :], axis=2)
        i, j = np.unravel_index(int(np.argmax(dd)), dd.shape)
        ends = (hull[i], hull[j])
        total = float(dd[i, j])
    else:
        c = pts.mean(0)
        axis = np.linalg.svd(pts - c, full_matrices=False)[2][0]
        proj = (pts - c) @ axis
        ends = (c + axis * proj.min(), c + axis * proj.max())
        total = float(proj.max() - proj.min())
    return {'ends': ends, 'len': total, 'ambiguous': rival is not None, 'pieces': len(keep), 'whole': bool(SHAFT and KIND != 'bow' and use_whole)}


def angle(p0, p1):
    return math.degrees(math.atan2(-(p1[1] - p0[1]), p1[0] - p0[0])) % 180.0


def diff(a1, a2):
    d = abs(a1 - a2) % 180.0
    return min(d, 180.0 - d)


# ---- the mounted weapon on the render (geometry only) ------------------------------------------------------------------
def turned(c, deg):
    # The camera carried round the armed hero (it stands at x 1500, flowhmr_ue_retarget.py diag) by deg about the vertical:
    # the same picture as a render from that view, for the weapon's two points.
    t = math.radians(deg)
    cs, sn = math.cos(t), math.sin(t)

    def rz(v, about=None):
        x0, y0 = (v[0] - about[0], v[1] - about[1]) if about else (v[0], v[1])
        x1, y1 = x0 * cs - y0 * sn, x0 * sn + y0 * cs
        return (x1 + about[0], y1 + about[1], v[2]) if about else (x1, y1, v[2])
    return dict(c, p=rz(c['p'], (1500.0, 0.0)), x=rz(c['x']), y=rz(c['y']), z=rz(c['z']))


def project(p, c=None):
    c = c or cam
    d = [p[i] - c['p'][i] for i in range(3)]
    z = sum(d[i] * c['x'][i] for i in range(3))
    if z <= 1e-3:
        return None
    x = sum(d[i] * c['y'][i] for i in range(3))
    y = sum(d[i] * c['z'][i] for i in range(3))
    f = (c['w'] / 2) / math.tan(math.radians(c['fov']) / 2)
    return (c['w'] / 2 + x / z * f, c['h'] / 2 - y / z * f)


# ---- the wrist: the weapon hand against its forearm, from the reference pose (巡檢 2026-11-17) --------------------------
def qmul(a_, b_):
    ax, ay, az, aw = a_; bx, by, bz, bw = b_
    return (aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz)


def qinv(q):
    return (-q[0], -q[1], -q[2], q[3])


def qrot(q, v):
    p = qmul(qmul(q, (v[0], v[1], v[2], 0.0)), qinv(q))
    return p[:3]


rest = render.get('diag_rest') or {}


def wrist(bones):
    # Bend: how far the hand swings off its rest line on the forearm; twist: its roll about the forearm. Both against the
    # reference pose, so a rig's own rest angles count as zero.
    hand = next(b for b in bones if b.startswith('hand'))
    lower = 'lowerarm' + hand[-2:]
    if hand not in rest or lower not in rest:
        return None
    cur = qmul(qinv(bones[lower]['q']), bones[hand]['q'])
    ref = qmul(qinv(rest[lower]['q']), rest[hand]['q'])
    d = qmul(qinv(ref), cur)                      # in the hand's rest frame
    if d[3] < 0:
        d = tuple(-c for c in d)
    fore = [rest[hand]['p'][i] - rest[lower]['p'][i] for i in range(3)]
    axis = qrot(qinv(rest[hand]['q']), fore)
    n = math.sqrt(sum(c * c for c in axis)) or 1.0
    axis = [c / n for c in axis]
    proj = sum(d[i] * axis[i] for i in range(3))
    tw = (axis[0] * proj, axis[1] * proj, axis[2] * proj, d[3])
    tn = math.sqrt(sum(c * c for c in tw)) or 1.0
    tw = tuple(c / tn for c in tw)
    twist = math.degrees(2 * math.atan2(abs(proj), tw[3] * tn)) if tn else 0.0
    sw = qmul(d, qinv(tw))
    bend = math.degrees(2 * math.acos(min(1.0, abs(sw[3]))))
    return round(bend, 1), round(twist if twist <= 180 else 360 - twist, 1)


def bow_face(rec):
    # 弓正反面 (使用者 2026-11-15「玉子的弓拿反了」): the string (the mesh's +Z side, roll 180 turns it to the palm) faces the
    # archer. Measured from the render's own geometry: the angle between the string side and the way from the bow's middle to
    # the chest (and to the drawing hand), both taken square to the bow. Under 90 the string faces the body; over 90 it is the
    # bow's back that does. None without the axes (a render before 2026-11-17).
    axes, bones = rec.get('axes'), rec.get('bones') or {}
    if not axes:
        return None
    m = [(rec['min_x'][i] + rec['max_x'][i]) / 2 for i in range(3)]
    ax = [rec['max_x'][i] - rec['min_x'][i] for i in range(3)]
    n = math.sqrt(sum(c * c for c in ax)) or 1.0
    ax = [c / n for c in ax]

    def to(p):
        if p is None:
            return None
        d = [p[i] - m[i] for i in range(3)]
        along = sum(d[i] * ax[i] for i in range(3))
        d = [d[i] - along * ax[i] for i in range(3)]
        dn = math.sqrt(sum(c * c for c in d))
        if dn < 1e-3:
            return None
        z = axes['z']
        return round(math.degrees(math.acos(max(-1.0, min(1.0, sum(z[i] * d[i] for i in range(3)) / dn)))), 1)
    chest = (bones.get('spine_03') or {}).get('p')
    draw = (bones.get('hand_r') or bones.get('hand_l') or {}).get('p')
    hands = [b for b in ('hand_r', 'hand_l') if b in bones]
    # The drawing hand is the one not holding the bow: the record's weapon hand comes first in its bones.
    weapon_hand = next(iter(bones))
    draw_b = next((b for b in hands if b != weapon_hand), None)
    return to(chest), to(bones[draw_b]['p'] if draw_b else None)


# ---- the checks ------------------------------------------------------------------------------------------------------------
os.makedirs(a.out, exist_ok=True)
keys = sorted(int(k) for k in armed)
SKIP = set()
for _part in filter(None, (x_.strip() for x_ in a.skip_frames.split(','))):
    _lo, _, _hi = _part.partition('-')
    SKIP.update(range(int(_lo), int(_hi or _lo) + 1))
picks = [k for k in keys if k % a.every == 0 and k not in SKIP]
rows, tiles = [], []
H = 420
# First every line, then the checks: a line much shorter than the clip's usual one is the prop half hidden or half found
# (a fist, a limb lost against the body), not a measure to trust.
# The bow's chord from weapon-mocap's prop track (2026-11-17): its bow finder splits the limbs by the arrow line through
# the grip, so it holds at full draw, where this picture finder sees half a limb. img_deg is on the unmirrored source.
track = None
TRACK_CAM = None
GRIP_ROWS = None
# auto: the mesh fit (flowhmr_weapon6d.py, <key>.6d.json, styles.WEAPON6D; 巡檢 2026-11-30) where the pipeline wrote one,
# else the line track.
# Only where the game's weapon took it (the retarget's json, the same places as the head height below, says track_method
# weapon6d): styles.WEAPON6D check-only (巡檢 2026-11-30, weapon-in-mocap.md 2.7 第五段) still fits <key>.6d.json, but the
# game follows the line, so the line stays the reference and the mesh fit only feeds the contour fit (C6 below).
_auto6 = os.path.join(WORK, 'prop', OUT_NAME + '.6d.json')


def _game_track_method():
    for _rd in ([os.path.join(os.environ['OM_TRIAL_DIR'], 'retargeted')] if os.environ.get('OM_TRIAL_DIR') else []) + [
            os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(a.frames_dir or os.path.join(DIAG_ROOT, f'{a.name}-{a.hero}')))), 'retargeted'),
            os.path.join(WORK, 'retargeted')]:
        try:
            _rj = json.load(open(os.path.join(_rd, f'{a.name}-{a.hero}.json'), encoding='utf-8'))
        except (OSError, ValueError):
            continue
        return ((_rj.get('weapon_aim_2' if a.offhand else 'weapon_aim') or {}).get('track_method')) or 'line'
    return None


_use6 = os.path.isfile(_auto6) and _game_track_method() in ('weapon6d', None)
track_path = ((_auto6 if _use6 else os.path.join(WORK, 'prop', OUT_NAME + '.json')) if a.prop_track == 'auto' else a.prop_track) if a.prop_track != 'none' else None
if track_path and os.path.isfile(track_path):
    t_ = json.load(open(track_path, encoding='utf-8'))
    # A bow's chord, or (once weapon-mocap writes img_deg for them, 2026-11-17) a blade's, spear's or axe's line.
    if t_.get('schema') == 'omoba.flowhmr-prop-track.v2' and any(r_.get('img_deg') is not None for r_ in t_['rows']):
        track = t_['rows']
        TRACK_CAM = t_.get('camera') if isinstance(t_.get('camera'), list) and len(t_['camera']) == 5 else None
    GRIP_ROWS = t_.get('rows') if t_.get('schema') == 'omoba.flowhmr-prop-track.v2' else None
else:
    GRIP_ROWS = None
# A pistol's clip (濃姬's flintlocks, 伊達's gun set; not 雜賀's matchlock, GUN): its paint read as a barrel (pistol_barrel).
PISTOL_CHECK = bool(track_path and os.path.isfile(track_path) and t_.get('kind') == 'gun' and not GUN)
# A one-handed gun's start-blend keys spared from the video's angle (below, B 2026-11-29): looked at, judged by --blend-turn,
# and not counted in the unverified share.
_GUN_BLEND_SPARED = []
# A main blade the game turns by the mesh fit (the retarget json's track_method weapon6d; B 2026-11-30, 巡檢, weapon-in-mocap.md
# 2.7 第十二段): its start-blend keys off the video are blend_check like a gun's (the body is still the idle's there), and a
# key off the video on the diag camera is judged again through the video's own camera (VIDEO_CAM below).
GAME6D = (not a.offhand) and _game_track_method() == 'weapon6d'
VIDEO_CAM_DEG = {}
# 收腳段單手持槍（巡檢 2026-11-29）：收腳段把手臂拉回待機，槍照 OFFHAND_SETTLE_FOLLOW 跟遊戲前臂，不可能和原片一樣；改判槍對遊戲前臂的
# 3D 夾角和收腳段前一格差多少。
_GUN_SETTLE_HELD = []
# 借來的副手武器（styles.OFFHAND_AIM_FROM '<donor>@<capture frame>'，巡檢 2026-11-29 (a)）：原片那隻手握刀或空手，沒有可比的線。
# 改比 3D：donor 那格 FlowHMR 的「追蹤槍向對前臂」夾角（prop track 的軀幹座標槍向＋donor capture 的前臂），對遊戲每格槍對前臂。
BORROW = None
if a.offhand:
    _bt_txt = '\n'.join(l_.split('--', 1)[0] for l_ in STYLES_TEXT.splitlines())
    _bm = re.search(r'M\.OFFHAND_AIM_FROM\s*=\s*\{([^}]*)\}', _bt_txt)
    _bv = _bm and re.search(r'(?<![A-Za-z0-9_])' + re.escape(a.name) + r"\s*=\s*'([A-Za-z0-9_]+)@(\d+)'", _bm.group(1))
    if _bv:
        _bd, _bf = _bv.group(1), int(_bv.group(2))
        _bp = json.load(open(os.path.join(os.environ.get('OM_TRIAL_PROP') or os.path.join(WORK, 'prop'), f'{_bd}#{a.offhand}.json'), encoding='utf-8'))
        _bJ = np.asarray(np.load(os.path.join(WORK, 'motions', _bd + '.npz'))['local_joints_positions'], np.float64)
        _bj = _bJ[min(_bf, len(_bJ) - 1)]
        _br = _bj[17] - _bj[16]; _br = _br / np.linalg.norm(_br)
        _bu = _bj[12] - _bj[0]; _bu = _bu - _br * float(_bu @ _br); _bu = _bu / np.linalg.norm(_bu)
        _bT = np.stack([_br, _bu, -np.cross(_br, _bu)])
        _bw, _be = (20, 18) if a.offhand == 'l' else (21, 19)
        _bfa = _bT @ (_bj[_bw] - _bj[_be]); _bfa = _bfa / np.linalg.norm(_bfa)
        _bg = np.asarray(_bp['rows'][_bf]['torso'], np.float64); _bg = _bg / np.linalg.norm(_bg)
        BORROW = {'donor': _bd, 'frame': _bf, 'donor_deg': round(math.degrees(math.acos(max(-1.0, min(1.0, float(_bg @ _bfa))))), 2),
                  'hold_limit_deg': a.borrow_hold, 'frames': []}


def gun_to_forearm_deg(k_):
    rr_ = armed.get(str(k_))
    if not rr_ or rr_.get('min_x') is None or rr_.get('max_x') is None:
        return None
    bn_ = rr_.get('bones') or {}
    hb_ = next(iter(bn_), None)
    if not hb_ or ('lowerarm_' + hb_[-1]) not in bn_:
        return None
    g_ = np.subtract(rr_['max_x'], rr_['min_x']).astype(np.float64)
    f_ = np.subtract(bn_[hb_]['p'], bn_['lowerarm_' + hb_[-1]]['p']).astype(np.float64)
    if np.linalg.norm(g_) < 1e-6 or np.linalg.norm(f_) < 1e-6:
        return None
    return math.degrees(math.acos(max(-1.0, min(1.0, float(g_ @ f_) / float(np.linalg.norm(g_) * np.linalg.norm(f_))))))


def settle_hold_off(k_):
    if SETTLE_FROM is None or SETTLE_FROM < 1:
        return None
    d0_, d1_ = gun_to_forearm_deg(SETTLE_FROM - 1), gun_to_forearm_deg(k_)
    return None if d0_ is None or d1_ is None else abs(d1_ - d0_)


def src_wrists_px(k):
    # FlowHMR's two wrists on the picture as checked here, by the prop track's fitted camera (flowhmr_prop_track.camera),
    # keyed by the game's side: a mirrored source's right hand is the game's left. None without the camera.
    if TRACK_CAM is None or FJ is None or FK is None:
        return None
    ti = round(source_frame30(k))
    if ti >= len(FJ):
        return None
    yaw, pitch, cx, cy, cz = TRACK_CAM
    c_, s_, cp_, sp_ = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
    r_ = (np.array([[1, 0, 0], [0, cp_, -sp_], [0, sp_, cp_]]) @ np.array([[-1, 0, 0], [0, -1, 0], [0, 0, 1]], float)
          @ np.array([[c_, 0, s_], [0, 1, 0], [-s_, 0, c_]]))
    x_ = (FJ[ti, [21, 20]] - np.array([cx, cy, cz])) @ r_.T
    if (x_[:, 2] <= 0).any():
        return None
    uv = x_[:, :2] / x_[:, 2:3] * np.array([FK[0, 0], FK[1, 1]]) + np.array([FK[0, 2], FK[1, 2]])
    if mirror:
        w_ = source[0].shape[1]
        return {'l': (w_ - uv[0, 0], uv[0, 1]), 'r': (w_ - uv[1, 0], uv[1, 1])}
    return {'r': tuple(uv[0]), 'l': tuple(uv[1])}


def glove_hold(img, line, sdir, bh, blade):
    # 手套判持武器手（使用者 2026-11-19「左右手帶不同顏色的手套」，flowhmr_styles.lua M.GLOVES：右手純紅、左手純藍）：
    # 畫面上兩種手套都看得到時，貼在武器線上（刀類只算刀柄：刀鐔往柄尾 0.45 倍刀身，到刀鐔前 0.03）的手套就是握著的手。
    # 回傳遊戲那一側的手（鏡像片的右手是遊戲的左手）；看不到兩隻手套時回傳 None，照舊用手腕判。
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    h_, s_, v_ = hsv[..., 0].astype(np.int16), hsv[..., 1], hsv[..., 2]
    red = (((h_ <= 8) | (h_ >= 172)) & (s_ >= 150) & (v_ >= 70))
    blue = ((h_ >= 100) & (h_ <= 128) & (s_ >= 130) & (v_ >= 50))
    need = 0.0015 * bh * bh
    seen = {'r': red.sum() >= need, 'l': blue.sum() >= need}
    if not (seen['r'] and seen['l']):
        # A glove clip (most frames show both, GLOVED_CLIP) with one glove out of sight, behind the body (弓 session
        # 2026-11-20, 佐佐木 HitR2 33, 45: the blue hand hidden, the wrists' distance read both hands on the hilt): the glove
        # in sight decides, the hidden hand does not hold. Neither in sight: not known (巡檢: never both hands then).
        if not GLOVED_CLIP:
            return None
        if not (seen['r'] or seen['l']):
            return {'hands': None, 'px': {}, 'centre': {}, 'unsure': True}
    # Each glove's middle on the picture (its largest blob), for the body-side check below the loop's glove call.
    cen = {}
    for side, m in (('r', red), ('l', blue)):
        if not seen[side]:
            continue
        n_, lab_, st_, c_ = cv2.connectedComponentsWithStats(m.astype(np.uint8), 8)
        if n_ >= 2:
            k_ = 1 + int(np.argmax(st_[1:, cv2.CC_STAT_AREA]))
            cen[side] = [round(float(c_[k_][0]), 1), round(float(c_[k_][1]), 1)]
    e0, e1 = (np.asarray(e_, np.float64) for e_ in line['ends'])
    if blade and sdir is not None:
        ha = heading(tuple(e0), tuple(e1))
        tp, bp = (e1, e0) if min(abs(ha - sdir) % 360.0, 360.0 - abs(ha - sdir) % 360.0) <= 90.0 else (e0, e1)
        e0, e1 = bp - 0.45 * (tp - bp), bp + 0.03 * (tp - bp)   # 只算刀柄：手套壓在刀身上（張開的手掌）不算握（佐佐木 Idle／Cast 重拍）
    elif SHAFT and line.get('whole'):
        # 塗色的槍、長柄（線取自整塊塗色區時）：握在尾端的手套蓋住塗色，畫面上的線停在手套邊上（雜賀 Critical3J2 54～60，紅手套握槍托）；兩端各延長一個拳頭寬（0.06 框高）再量。
        u_ = (e1 - e0) / max(float(np.linalg.norm(e1 - e0)), 1e-9)
        e0, e1 = e0 - 0.06 * bh * u_, e1 + 0.06 * bh * u_
    elif KIND == 'bow':
        # 弓的握把在弓身弧頂，不在弦上（巡檢 2026-11-25 甲案；玉子 SkyT、Attack2T、Idle6T）：弦（梢到梢的線）的中段是拉弦手的位置，
        # 下弓臂末端也在弦線上，貼著弦的紅手套被判成握弓。改看弓身塗色在弦中段（0.3～0.7）離弦最遠的那一點（弧頂），
        # 以它為中心、沿弦方向各 0.15 弦長的一段；沒有塗色時才退回弦的中段。
        c_ = e1 - e0
        cc_ = max(float(c_ @ c_), 1e-9)
        apex_ = None
        if SHAFT:
            # 零星的塗色雜點不算（玉子 SkyT 第 42 格：臉旁 3 個綠點被當成弧頂）：和找弓線一樣先 3×3 開運算，只留 40 像素以上的塊。
            bm_ = cv2.morphologyEx(range_mask(img, SHAFT).astype(np.uint8), cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
            bn_, bl_, bs_, _ = cv2.connectedComponentsWithStats(bm_, 8)
            big_ = [i_ for i_ in range(1, bn_) if bs_[i_, cv2.CC_STAT_AREA] >= 40]
            bys_, bxs_ = np.nonzero(np.isin(bl_, big_)) if big_ else (np.zeros(0, int), np.zeros(0, int))
            if len(bxs_):
                bp_ = np.stack([bxs_, bys_], 1).astype(np.float64)
                bt_ = (bp_ - e0) @ c_ / cc_
                mid_ = (bt_ >= 0.3) & (bt_ <= 0.7)
                if mid_.sum() >= 20:
                    bd_ = np.abs((bp_[mid_] - e0) @ np.array([-c_[1], c_[0]])) / math.sqrt(cc_)
                    apex_ = bp_[mid_][int(np.argmax(bd_))]
        if apex_ is None:
            apex_ = e0 + 0.5 * c_
        e0, e1 = apex_ - 0.15 * c_, apex_ + 0.15 * c_
    u = e1 - e0
    uu = max(float(u @ u), 1e-9)
    out, wrap = {}, {}
    nrm = np.array([-u[1], u[0]]) / max(float(np.sqrt(uu)), 1e-9)
    for side, m in (('r', red), ('l', blue)):
        if not seen[side]:
            out[side], wrap[side] = 0.0, None
            continue
        ys, xs = np.nonzero(m)
        pts = np.stack([xs, ys], 1).astype(np.float64)
        t_raw = (pts - e0) @ u / uu
        t = np.clip(t_raw, 0.0, 1.0)
        d = np.linalg.norm(pts - (e0 + t[:, None] * u), axis=1)
        # 握著＝手套包住一段柄：貼在線上（0.02 框高內）的手套沿柄蓋住 20% 以上。張開的手掌貼在刀鐔旁只蓋到一點點。
        near = d < 0.02 * bh
        out[side] = round(len(set(np.floor(t[near] * 20).astype(int).tolist())) / 20.0, 2) if near.any() else 0.0
        # 而且要包住柄（弓 session 2026-11-20，巡檢同意；佐佐木 HitR2 69～75：藍手套張開垂在紅拳下方、手指朝下，貼著柄的下緣
        # 蓋到 25%）：柄所在那段（0.06 框高內）的手套，柄線兩側都要各有 20% 以上，而且兩側都伸出 0.01 框高以上。拳頭握柄時
        # 柄從拳中間穿過；靠在柄一側的手掌只在一側。
        band = (t_raw >= 0.0) & (t_raw <= 1.0) & (d < 0.06 * bh)
        if band.sum() >= 20:
            sd = (pts[band] - e0) @ nrm
            pos, neg = float(np.mean(sd > 0)), float(np.mean(sd < 0))
            wrap[side] = bool(min(pos, neg) >= 0.2 and float(sd.max()) >= 0.01 * bh and float(-sd.min()) >= 0.01 * bh)
        else:
            wrap[side] = False
    on = [s2 for s2, f in out.items() if f >= 0.2 and wrap.get(s2)]
    # 碰到武器的手套（雙手武器用，巡檢 2026-11-24）。
    touch = []
    if TWO_HANDED and not blade:
        # 雙手武器：畫面線常只取到兩手之間或手前的一段（雜賀 Idle10S：藍手套前的 80 像素槍管，紅手套在線後一整段長）。沿線把
        # 同色塗色延伸到整支武器（線的 0.02 框高內、前後各最多 2 倍線長），手套貼在這段（0.03 框高內）就算碰到。
        e0_, e1_ = (np.asarray(e_, np.float64) for e_ in line['ends'])
        v_ = e1_ - e0_
        vv_ = max(float(v_ @ v_), 1e-9)
        lo_, hi_ = 0.0, 1.0
        if SHAFT:
            pys, pxs = np.nonzero(range_mask(img, SHAFT))
            if len(pxs):
                pp_ = np.stack([pxs, pys], 1).astype(np.float64)
                tp_ = (pp_ - e0_) @ v_ / vv_
                dp_ = np.abs((pp_ - e0_) @ np.array([-v_[1], v_[0]])) / math.sqrt(vv_)
                on_ = (dp_ < 0.02 * bh) & (tp_ >= -2.0) & (tp_ <= 3.0)
                if on_.any():
                    lo_, hi_ = min(0.0, float(tp_[on_].min())), max(1.0, float(tp_[on_].max()))
        a_, b_ = e0_ + lo_ * v_, e0_ + hi_ * v_
        w_ = b_ - a_
        ww_ = max(float(w_ @ w_), 1e-9)
        for side, m in (('r', red), ('l', blue)):
            if not seen[side]:
                continue
            ys, xs = np.nonzero(m)
            pts = np.stack([xs, ys], 1).astype(np.float64)
            t2 = np.clip((pts - a_) @ w_ / ww_, 0.0, 1.0)
            if float(np.linalg.norm(pts - (a_ + t2[:, None] * w_), axis=1).min()) < 0.03 * bh:
                touch.append(side)
    if mirror:
        on = ['l' if x == 'r' else 'r' for x in on]
        touch = ['l' if x == 'r' else 'r' for x in touch]
    return {'hands': sorted(on), 'touch': sorted(touch), 'px': out, 'wrap': wrap, 'centre': cen}


def fist_runs(img, e0, e1):
    # Where along the picture's line (0 at e0, 1 at e1) something other than the weapon covers it: the Lab colour of a
    # 5 px band against the line's median, over max(25, 3x its median) for 3 px or more, ends (3%) left out.
    e0, e1 = np.asarray(e0, np.float64), np.asarray(e1, np.float64)
    n = int(np.linalg.norm(e1 - e0))
    if n < 30:
        return []
    lab = cv2.cvtColor(img, cv2.COLOR_BGR2LAB).astype(np.float64)
    u = (e1 - e0) / n
    nv = np.array([-u[1], u[0]])
    ts = np.linspace(0.0, 1.0, n)
    cols = []
    for t in ts:
        p = e0 + t * (e1 - e0)
        q = [p + nv * o for o in (-2, -1, 0, 1, 2)]
        c = [lab[int(round(y)), int(round(x))] for x, y in q if 0 <= int(round(y)) < img.shape[0] and 0 <= int(round(x)) < img.shape[1]]
        cols.append(np.median(c, 0) if c else np.full(3, np.nan))
    cols = np.array(cols)
    dev = np.linalg.norm(cols - np.nanmedian(cols, 0), axis=1)
    hot = (dev > max(25.0, 3.0 * float(np.nanmedian(dev)))) & (ts >= 0.03) & (ts <= 0.97)
    runs, i = [], 0
    while i < n:
        if hot[i]:
            j = i
            while j + 1 < n and (hot[j + 1] or (j + 10 < n and hot[j + 1:j + 11].any())):
                j += 1
            if j - i + 1 >= 3:
                runs.append(float((ts[i] + ts[j]) / 2))
            i = j + 1
        else:
            i += 1
    return runs


def seg_dist2(p, e0, e1):
    p, e0, e1 = (np.asarray(v, np.float64)[:2] for v in (p, e0, e1))
    u = e1 - e0
    t = float(np.clip(np.dot(p - e0, u) / max(float(np.dot(u, u)), 1e-9), 0.0, 1.0))
    return float(np.linalg.norm(p - (e0 + t * u)))


def seg_dist3(p, e0, e1):
    p, e0, e1 = (np.asarray(v, np.float64) for v in (p, e0, e1))
    u = e1 - e0
    t = float(np.clip(np.dot(p - e0, u) / max(float(np.dot(u, u)), 1e-9), 0.0, 1.0))
    return float(np.linalg.norm(p - (e0 + t * u)))


def grip_px(k):
    # The track's grip on the picture as checked here (gpx: the hands FlowHMR projects), any how; None without a track.
    return grip_px_at(round(source_frame30(k)))


def grip_px_at(ti):
    if not GRIP_ROWS or ti >= len(GRIP_ROWS) or not GRIP_ROWS[ti].get('gpx'):
        return None
    g_ = GRIP_ROWS[ti]['gpx']
    return (source[0].shape[1] - float(g_[0]), float(g_[1])) if mirror else (float(g_[0]), float(g_[1]))


lines = {k: prop_line(source[source_index(k)], grip_px(k)) for k in picks}
found = sorted(l_['len'] for l_ in lines.values() if l_)
usual = found[len(found) // 2] if found else 0.0
# The weapon's whole length on the picture: the 90th percentile of the clip's lines. A line far shorter than that, for
# the weapon's turn from the line of sight, is a piece of the blade (katana 2026-11-19, 佐佐木 Attack 0 and 6: the
# charging blade glints white and only 40 px by the tip is found, against 214 px across): the painted tip then picks
# an end of that piece and is not the evidence for which end is the tip.
FULL_LINE = found[min(len(found) - 1, int(0.9 * len(found)))] if found else 0.0


def source_angle_at(v):
    # The source's screen angle (0-180) on the video's own frame v, by the same rule as a checked frame: the picture's
    # whole line, else the measured track; None when neither measures it.
    v = max(0, min(len(source) - 1, v))
    ti = round(v * fps / src_fps)
    ln = prop_line(source[v], grip_px_at(ti))
    td_, _ = track_deg_at(ti)
    part_ = bool(ln and ln['len'] < 0.7 * usual)
    if td_ is not None and (ln is None or part_ or ln['ambiguous'] or diff(angle(*ln['ends']), td_) > a.limit):
        return td_
    return None if (ln is None or part_ or ln['ambiguous']) else angle(*ln['ends'])


def source_angle_interp(k):
    # 非整數原片格 (巡檢 2026-11-19, 佐佐木 Critical3 clip 33 at source 104.59): the retimed clip frame falls between two
    # video frames, and the nearer one alone is up to half a frame of a fast swing off. The angle is taken between the two
    # (along the shorter way round the 180-degree line). Returns (angle, (v0, a0), (v1, a1), frac) or None where the place
    # is within 0.05 of a whole frame or either side measures nothing.
    fv = source_frame30(k) / fps * src_fps
    v0 = int(math.floor(fv))
    fr = fv - v0
    if fr < 0.05 or fr > 0.95 or v0 + 1 >= len(source):
        return None
    a0, a1 = source_angle_at(v0), source_angle_at(v0 + 1)
    if a0 is None or a1 is None:
        return None
    dd = ((a1 - a0 + 90.0) % 180.0) - 90.0
    return (a0 + fr * dd) % 180.0, (v0, a0), (v0 + 1, a1), fr


def source_view_deg(k):
    # The source prop axis against the camera's line of sight (0 = end on to the lens): the track's world direction in its
    # own fitted camera (flowhmr_prop_track.py camera(): rx(pitch) @ diag(-1,-1,1) @ ry(yaw)), against the optical axis.
    return row_view_deg(round(source_frame30(k)))


def row_view_deg(ti):
    # The same for a track row (FlowHMR 30 fps frame).
    if not track or TRACK_CAM is None or ti >= len(track) or track[ti].get('how') != 'measured' or not track[ti].get('world'):
        return None
    yaw, pitch = TRACK_CAM[0], TRACK_CAM[1]
    c, s_ = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    w = track[ti]['world']
    v = (c * w[0] + s_ * w[2], w[1], -s_ * w[0] + c * w[2])          # ry
    v = (-v[0], -v[1], v[2])                                          # base
    v = (v[0], cp * v[1] - sp * v[2], sp * v[1] + cp * v[2])          # rx
    n = math.sqrt(sum(x * x for x in v)) or 1.0
    # Signed too: the track's world runs from the grip to the tip; camera +z is away from the lens.
    return math.degrees(math.acos(min(1.0, abs(v[2]) / n))), ('away' if v[2] > 0 else 'toward')


def game_view_deg(rec, c=None):
    # The mounted weapon's axis against the render camera's line of sight to its middle.
    c = c or cam
    a0, a1 = rec['min_x'], rec['max_x']
    ax = [a1[i] - a0[i] for i in range(3)]
    mid = [(a0[i] + a1[i]) / 2 for i in range(3)]
    ray = [mid[i] - c['p'][i] for i in range(3)]
    na = math.sqrt(sum(x * x for x in ax)) or 1.0
    nr = math.sqrt(sum(x * x for x in ray)) or 1.0
    return math.degrees(math.acos(min(1.0, abs(sum(ax[i] * ray[i] for i in range(3))) / (na * nr))))


# The largest kick laid on the track (its RECOIL_CLIP deg at the peak; 0 without one).
RECOIL_PEAK = max((float(r_.get('recoil_deg') or 0.0) for r_ in (track or []) if isinstance(r_, dict)), default=0.0)


def recoil_deg(k):
    # A shot's kick laid on the capture on purpose (styles.RECOIL, 使用者「明確擊發、有後座力」): the track marks those frames.
    ti = round(source_frame30(k))
    return track[ti].get('recoil_deg') if track and ti < len(track) else None


def track_dir(k):
    # The track's own pointing (img_deg runs from the grip toward the tip, -180..180 on the unmirrored video) and its grip
    # (gpx: the hands projected) on the picture as checked here; measured frames only.
    ti = round(source_frame30(k))
    if not track or ti >= len(track) or track[ti].get('img_how') in ('slerp', 'median', 'held'):
        return None, None
    row = track[ti]
    deg = row.get('img_deg')
    gpx = row.get('gpx')
    if deg is not None:
        deg = (180.0 - float(deg)) % 360.0 if mirror else float(deg) % 360.0
    if gpx is not None:
        gpx = (source[0].shape[1] - float(gpx[0]), float(gpx[1])) if mirror else (float(gpx[0]), float(gpx[1]))
    return deg, gpx


def heading(p0, p1):
    # Directed screen angle from p0 to p1, 0-360 (0 = right, 90 = up).
    return math.degrees(math.atan2(-(p1[1] - p0[1]), p1[0] - p0[0])) % 360.0


def track_deg(k):
    # The track's rows are FlowHMR 30 fps frames, not the video's 24 fps ones (火槍 session 2026-11-17: track[si] read a
    # frame about 20% early): look it up by the clip frame's 30 fps place.
    return track_deg_at(round(source_frame30(k)))


def track_deg_at(ti):
    if not track or ti >= len(track) or track[ti].get('img_deg') is None:
        return None, None
    # Filled-in frames (slerp, median, held) are not a measure of the source picture: only measured ones stand in.
    if track[ti].get('img_how') in ('slerp', 'median', 'held'):
        return None, None
    deg = float(track[ti]['img_deg'])
    return ((180.0 - deg) % 180.0 if mirror else deg % 180.0), track[ti].get('img_how')



def _row_picture_long(i, cache={}):
    # Is the source picture's prop line at track row i (FlowHMR 30 fps) long enough that it is not end on to the lens?
    if i not in cache:
        si = min(len(source) - 1, round(i / fps * src_fps))
        g = track[i].get('gpx')
        g = None if g is None else ((source[0].shape[1] - float(g[0]), float(g[1])) if mirror else (float(g[0]), float(g[1])))
        ln = prop_line(source[si], g)
        # A turn through the line of sight collapses the shaft toward a dot; an arm over part of it only shortens it
        # (本多 Attack2 95-98 read 46%): under 30% of the usual length, or no line at all, the turn may be real.
        cache[i] = bool(ln and usual and ln['len'] >= 0.3 * usual)
    return cache[i]


def track_flipped_rows():
    # 追蹤假翻面 (spear-mocap via 弓 session 2026-11-17, 本多 Attack2 83-97): the tracker turned the spear end for end through
    # the depth axis in about three frames while the picture kept a full-length horizontal shaft. A real turn through the
    # line of sight shrinks the shaft to a dot on screen. So a pointing jump over 120 degrees between two rows, with the
    # track itself showing the prop well across the view (over 60 degrees off the line of sight) on a row within five
    # before and after, the two anchors pointing opposite ways, and the picture's line never under 30% of its usual length
    # from anchor to anchor, is the tracker's flip. Near end on (真田 Attack, Attack2: the track 70 degrees and more toward
    # or away from the lens) a small 3D turn rightly swings the screen pointing round, and nothing is counted.
    # Flips toggle a parity; the minority parity's rows are the flipped ones. The game's motion comes from the track, so
    # these are exactly the rows where the track cannot vouch for itself.
    if not track:
        return set()
    rows = [i for i, r in enumerate(track) if r.get('img_deg') is not None and r.get('img_how') not in ('slerp', 'median', 'held')]

    def across(i):
        v = row_view_deg(i)
        return v is not None and v[0] > 60.0

    def pointing_gap(i, j):
        dd = abs(float(track[i]['img_deg']) - float(track[j]['img_deg'])) % 360.0
        return min(dd, 360.0 - dd)

    parity, p = {}, 0
    for n, i in enumerate(rows):
        if n and pointing_gap(rows[n - 1], i) > 120.0:
            j = rows[n - 1]
            before = next((q for q in reversed(rows[:n]) if q >= j - 5 and across(q)), None)
            after = next((q for q in rows[n:] if q <= i + 5 and across(q)), None)
            if (before is not None and after is not None and pointing_gap(before, after) > 120.0
                    and all(_row_picture_long(q) for q in range(before, after + 1))):
                p ^= 1
        parity[i] = p
    ones = sum(parity.values())
    bad = 1 if 2 * ones <= len(parity) else 0
    return {i for i, v in parity.items() if v == bad}


# A hand-marked blade (flowhmr_prop_hints.json <clip>._marks, B 2026-12-09, 巡檢 mocap20: 伊達 Reel19C3's silver katana):
# each marked frame's tip end was set by eye, so there is no tracker flip to find, and a fast swing across unmarked frames
# is a real turn (the flip rule read 100 rows of it as flipped and called them tip reversed). Clips without _marks as before.
_HINTS_MARKS = (json.load(open(os.path.join(ROOT, 'scripts', 'flowhmr_prop_hints.json'), encoding='utf-8')).get(a.name) or {})
HAND_MARKED = isinstance(_HINTS_MARKS, dict) and bool(_HINTS_MARKS.get('_marks'))
TRACK_FLIPPED = set() if HAND_MARKED else (track_flipped_rows() if KIND != 'bow' else set())
if HAND_MARKED:
    print('hand-marked blade (_marks): no tracker flip inferred')
if TRACK_FLIPPED:
    print(f'track flips end for end on {len(TRACK_FLIPPED)} rows (picture keeps a full line): {min(TRACK_FLIPPED)}-{max(TRACK_FLIPPED)}')


# ---- 武器大小與握點 (使用者 2026-11-18, weapon-mocap 技能 1): the weapon's length over the head height and where the hand
# holds it, game against source. The source side in meters: the picture's full line on frames where the prop lies across
# the view, scaled by the person's own box on that frame (FlowHMR's bbox height against its head joint to sole height plus
# 0.12 m to the crown). The track's fitted camera is not used: it fits the joints, not the crown, to the box and so sits
# too near, which ran 20-35% short (本多 Attack2 1.12 against Cast 0.93; 弓 session 2026-11-18 on 佐佐木 0.175). The head
# height is FlowHMR's pelvis-spine-neck-head chain plus a leg (ground to head joint, not crown), which holds through
# crouches; the game's is likewise ground to the Head bone. The game side: the mounted
# mesh's length in the diag over the hero's reference Head height (the retarget's hero_ref_head_cm). The grip: the grip
# wrist along the weapon from its butt, as a share of the length, on both.
FJ = FK = FB = None
GRIP_J = 21
HERO_HEAD = None
SRC_HEAD = None
try:
    _fh = os.path.join(ROOT, 'third_party', 'flowhmr', 'output', a.name)
    FJ = np.asarray(np.load(os.path.join(_fh, 'flowhmr_latest.npz'))['local_joints_positions'], np.float64)
    FK = np.asarray(np.load(os.path.join(_fh, a.name + '_static_camera.npz'))['K'][0], np.float64)
    _d = lambda i, j: np.linalg.norm(FJ[:, i] - FJ[:, j], axis=1)
    SRC_HEAD = float(np.median(_d(0, 3) + _d(3, 6) + _d(6, 9) + _d(9, 12) + _d(12, 15) + (_d(1, 4) + _d(4, 7) + _d(2, 5) + _d(5, 8)) / 2
                               + np.abs(FJ[:, 1, 1] - FJ[:, 0, 1])))
    FB = np.asarray(np.load(os.path.join(_fh, a.name + '_bbox.npz'))['bbox'], np.float64)
    _c30 = cv2.VideoCapture(_flow30)
    _flow30_h = float(_c30.get(cv2.CAP_PROP_FRAME_HEIGHT)) or None
    _c30.release()
    if track_path and os.path.isfile(track_path) and json.load(open(track_path, encoding='utf-8')).get('grip_hand') == 'l':
        GRIP_J = 20
except (OSError, KeyError, ValueError):
    FJ = FK = FB = _flow30_h = None
# The retarget's json of this very run: a private trial's (OM_TRIAL_DIR/retargeted, or the retargeted/ beside its diag
# root, flowhmr_clip.lua --retarget-dir) before the shared one. Read only from the shared one, every trial's game head
# height was None and the size went unjudged as "None vs None" (巡檢 2026-11-24, 玉子 CritPowerT: its bow 43% long).
HERO_HEAD_FROM = None
FLOOR_LOW = None    # the weapon's lowest end per key over the WEAPON_FLOOR span as the game draws it (the retarget's)
for _rd in ([os.path.join(os.environ['OM_TRIAL_DIR'], 'retargeted')] if os.environ.get('OM_TRIAL_DIR') else []) + [
        os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(frames_dir))), 'retargeted'), os.path.join(WORK, 'retargeted')]:
    try:
        _rj = json.load(open(os.path.join(_rd, f'{a.name}-{a.hero}.json'), encoding='utf-8'))
        HERO_HEAD = float(_rj['hero_ref_head_cm'])
        HERO_HEAD_FROM = os.path.abspath(_rd)
        if FLOOR:
            FLOOR_LOW = ((_rj.get('weapon_aim_2' if a.offhand else 'weapon_aim') or {}).get('weapon_floor') or {}).get('low_cm')
        break
    except (OSError, KeyError, ValueError, TypeError):
        HERO_HEAD = None


def source_m_per_px(ti):
    # Meters per picture pixel at the person, from their box on this frame (see above), or None.
    if FJ is None or FB is None or ti >= len(FJ) or ti >= len(FB):
        return None
    bh = float(FB[ti, 3] - FB[ti, 1])
    ext = float(FJ[ti, 15, 1] - FJ[ti, [7, 8, 10, 11], 1].min()) + 0.12
    return ext / bh if bh > 1 and ext > 0.3 else None


def source_depth(ti):
    # The grip wrist's distance in front of the track's fitted camera (meters), or None.
    if FJ is None or TRACK_CAM is None or ti >= len(FJ):
        return None
    yaw, pitch, cx, cy, cz = TRACK_CAM
    c, s_ = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    v = FJ[ti, GRIP_J] - np.array([cx, cy, cz])
    v = (c * v[0] + s_ * v[2], v[1], -s_ * v[0] + c * v[2])
    v = (-v[0], -v[1], v[2])
    z = sp * v[1] + cp * v[2]
    return float(z) if z > 0 else None


# The source picture's 2D joints (SAM-3D-Body, flowhmr_sam2d.py) loaded before the frames are judged: the gloves' sides
# are checked against the body's (below). The body pose check further down uses the same cache.
import subprocess
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import flowhmr_sam2d
_sam_frames0 = sorted({round(source_frame30(k_)) for k_ in picks})
SAM2D = flowhmr_sam2d.load(a.name)
if any(str(t_) not in SAM2D for t_ in _sam_frames0) and not a.no_sam2d:
    subprocess.run([sys.executable, '-I', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'flowhmr_sam2d.py'), '--name', a.name,
                    '--frames', ','.join(str(t_) for t_ in _sam_frames0)], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    SAM2D = flowhmr_sam2d.load(a.name)


def _glove_centres(img, bh):
    # The two gloves' middles (largest blob of each colour, glove_hold's ranges), or None without both.
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    h_, s_, v_ = hsv[..., 0].astype(np.int16), hsv[..., 1], hsv[..., 2]
    out = {}
    for side, m in (('r', ((h_ <= 8) | (h_ >= 172)) & (s_ >= 150) & (v_ >= 70)), ('l', (h_ >= 100) & (h_ <= 128) & (s_ >= 130) & (v_ >= 50))):
        if m.sum() < 0.0015 * bh * bh:
            return None
        n_, lab_, st_, c_ = cv2.connectedComponentsWithStats(m.astype(np.uint8), 8)
        k_ = 1 + int(np.argmax(st_[1:, cv2.CC_STAT_AREA]))
        out[side] = [float(c_[k_][0]), float(c_[k_][1])]
    return out


def _glove_side_frame(k, cen):
    # One frame's gloves against the body's wrists: True, False, or None where the wrists are too close to tell (both on
    # one hilt) or not measured.
    p_ = SAM2D.get(str(round(source_frame30(k))))
    if not cen or not p_ or 'wr_r' not in p_ or 'wr_l' not in p_ or FB is None:
        return None
    ti_ = min(len(FB) - 1, round(source_frame30(k)))
    bh_ = float(FB[ti_][3] - FB[ti_][1]) * (source[0].shape[0] / _flow30_h if _flow30_h else 1.0)
    w_ = source[0].shape[1]
    pt_ = lambda v_: np.array([w_ - v_[0], v_[1]] if mirror else v_, np.float64)   # the checked picture is flipped for a mirror
    wr_r, wr_l = pt_(p_['wr_r']), pt_(p_['wr_l'])
    if np.linalg.norm(wr_r - wr_l) < 0.15 * bh_:
        return None
    red_, blue_ = np.asarray(cen['r'], np.float64), np.asarray(cen['l'], np.float64)
    ok_r = np.linalg.norm(red_ - wr_r) < np.linalg.norm(red_ - wr_l)
    ok_b = np.linalg.norm(blue_ - wr_l) < np.linalg.norm(blue_ - wr_r)
    return True if ok_r and ok_b else (False if not ok_r and not ok_b else None)


# A person wears the gloves the whole clip: the frames whose wrists stand apart decide for the clip (a majority, two at
# least), and the frames with both fists on one hilt follow it (佐佐木 Hit 0-18: both gloves on the hilt, apart only from 24).
_gs = []
_both = []
for k_ in picks:
    _ti = min(len(FB) - 1, round(source_frame30(k_))) if FB is not None else None
    if _ti is None:
        break
    _bh0 = float(FB[_ti][3] - FB[_ti][1]) * (source[0].shape[0] / _flow30_h if _flow30_h else 1.0)
    _cen0 = _glove_centres(source[source_index(k_)], _bh0)
    _both.append(_cen0 is not None)
    _v = _glove_side_frame(k_, _cen0)
    if _v is not None:
        _gs.append(_v)
# A glove clip: both gloves in sight in most checked frames (a frame with one hidden then reads by the other, glove_hold).
GLOVED_CLIP = bool(_both) and sum(_both) >= 0.5 * len(_both)
GLOVES_CLIP = None if len(_gs) < 2 else (True if _gs.count(True) > _gs.count(False) else (False if _gs.count(False) > _gs.count(True) else None))


def glove_body_side(k, glove):
    # 手套要接在對的那隻手（弓 session 2026-11-20，巡檢同意；佐佐木 Hit 重拍：面向鏡頭，Grok 把紅手套戴在左手，左手
    # 持刀，手套判成右手持刀而過關）：紅手套（提示詞的右手）要比較靠近原片人體的右腕，藍手套靠近左腕（SAM-3D-Body 的
    # 2D 關節，量在原片上；FlowHMR 投影的手腕會偏 100 px 以上，不用）。True 一致、False 對不上、None 量不到。
    # The clip's verdict where it has one (False anywhere it was found: the gloves are on the wrong hands all clip long),
    # else the frame's own.
    if glove is None or not glove.get('centre'):
        return None
    if GLOVES_CLIP is False:
        return False
    if len(glove['centre']) < 2:
        return GLOVES_CLIP
    v_ = _glove_side_frame(k, glove['centre'])
    return GLOVES_CLIP if v_ is None else v_


for k in picks:
    si = source_index(k)
    frame = source[si].copy()
    line = lines[k]
    partial = bool(line and line['len'] < 0.7 * usual)
    td, thow = track_deg(k)
    # Where the picture's own line is missing, partial or ambiguous, the track's chord is the source angle.
    # A picture line off the track's measure by more than the limit: one of them is wrong (a dummy's post, a forearm taken
    # for a short rifle, 雜賀 AimAttack 18, 2026-11-17); the measured track stands in, flagged, and 巡檢's 1/3 cap holds.
    recoil = recoil_deg(k)
    # Only a whole line counts as disagreeing: one already known to be partial or ambiguous gives way to the track as such.
    disagrees = bool(td is not None and line and not partial and not line['ambiguous'] and diff(angle(*line['ends']), td) > a.limit)
    use_track = td is not None and (line is None or partial or line['ambiguous'] or disagrees)
    game = cv2.imread(os.path.join(frames_dir, f'{a.hero}_{k:03d}_armed_lit.png'))
    assert game is not None, f'missing render frame {k}'
    g0, g1 = project(armed[str(k)]['min_x']), project(armed[str(k)]['max_x'])
    ga = angle(g0, g1) if g0 and g1 else None
    # 刀尖在哪一側 (巡檢 2026-11-17: 佐佐木 five clips held the blade the wrong way round, which a 0-180 line never shows):
    # the game's tip is the end farther from the weapon hand, the source's the end farther from the grip (the track's gpx,
    # the hands; katana-mocap's rule), else the track's own pointing. Over 90 degrees apart, the weapon is reversed.
    # 槍口正對鏡頭 (火槍 session 2026-11-17, 雜賀 SaikaCorps 15-33): a prop end on to the camera shrinks to a dot and its
    # screen angle means nothing. Both ends of the comparison under END_ON degrees off the line of sight: compare those
    # angles in 3D instead (the game's from the render camera, the source's from the track's fitted camera).
    gview = game_view_deg(armed[str(k)]) if KIND != 'bow' else None
    _sv = source_view_deg(k) if KIND != 'bow' else None
    sview, s_toward = _sv if _sv else (None, None)
    # The game's tip (the end farther from the weapon hand) toward the lens or away from it, for the manual check of end-on
    # frames (巡檢 2026-11-17: 槍口朝鏡頭或背向鏡頭要一致).
    g_toward = None
    if gview is not None:
        rec_ = armed[str(k)]
        hand_ = next(iter(rec_.get('bones') or {}), None)
        if hand_:
            hp_ = rec_['bones'][hand_]['p']
            d2 = lambda q: sum((q[i] - hp_[i]) ** 2 for i in range(3))
            tip_, butt_ = (rec_['max_x'], rec_['min_x']) if d2(rec_['max_x']) >= d2(rec_['min_x']) else (rec_['min_x'], rec_['max_x'])
            dot = sum((tip_[i] - butt_[i]) * cam['x'][i] for i in range(3))
            g_toward = 'away' if dot > 0 else 'toward'
    end_on = bool(gview is not None and sview is not None and gview < END_ON and sview < END_ON)
    tip_diff = gdir = sdir = None
    tip3 = butt3 = hp = None
    tip_how = None
    tip_uncertain = False
    if KIND != 'bow' and g0 and g1 and not end_on:
        rec = armed[str(k)]
        hand = next(iter(rec.get('bones') or {}), None)
        hp = (rec['bones'][hand]['p'] if hand else None)
        if hp is not None:
            dist = lambda q: sum((q[i] - hp[i]) ** 2 for i in range(3))
            tip3, butt3 = (rec['max_x'], rec['min_x']) if dist(rec['max_x']) >= dist(rec['min_x']) else (rec['min_x'], rec['max_x'])
            gt, gb = project(tip3), project(butt3)
            gdir = heading(gb, gt) if gt and gb else None
            tdir, gpx = track_dir(k)
            sdir = None
            # The picture's line gives the axis; which end is the tip comes from the track's measured pointing when there is
            # one (its tracker follows the hands through the clip), else from the end farther from the grip. gpx alone flipped
            # fast swings where the projected hands fell along the blade (佐佐木 Attack2 6 and 9, katana-mocap 2026-11-17).
            _vw = sview if sview is not None else gview
            line_short = bool(line is not None and FULL_LINE > 0 and line['len'] < a.tip_short
                              * FULL_LINE * (math.sin(math.radians(_vw)) if _vw is not None else 1.0))
            tc = tip_centroid(source[source_index(k)], line, gpx, person_height_px(k)) if TIP and not line_short else None
            if line is not None and tc is not None:
                e0, e1 = line['ends']
                far, near = (e0, e1) if math.dist(e0, tc) <= math.dist(e1, tc) else (e1, e0)
                sdir = heading(near, far)
                tip_how = 'picture+painted_tip'
                # The painted tip mid-line (弓 2026-11-20, 佐佐木 Attack3J2 33: the blade over the dummy's arm, the picture's
                # line ran on past the magenta tip): neither end is clearly the tip's. The blade runs from the grip toward
                # the painted tip, so the side comes from the grip; no grip clearly off the tip along the line, a human looks.
                if math.dist(far, tc) * 1.5 > math.dist(near, tc):
                    _ax = (e1[0] - e0[0], e1[1] - e0[1])
                    _run = max(1.0, math.hypot(*_ax))
                    _al = ((tc[0] - gpx[0]) * _ax[0] + (tc[1] - gpx[1]) * _ax[1]) / _run if gpx is not None else 0.0
                    if abs(_al) >= 0.15 * _run:
                        sdir = heading(e0, e1) if _al > 0 else heading(e1, e0)
                        tip_how = 'picture+painted_tip (tip mid-line, side from grip)'
                    else:
                        tip_uncertain = True
                        tip_how = 'picture+painted_tip (tip mid-line, no grip)'
            elif line is not None and not use_track and (tdir is not None or gpx is not None):
                e0, e1 = line['ends']
                by_track = by_grip = None
                flipped = round(source_frame30(k)) in TRACK_FLIPPED
                if tdir is not None and flipped:
                    tdir = (tdir + 180.0) % 360.0
                if tdir is not None:
                    a0 = heading(e0, e1)
                    by_track = a0 if min(abs(a0 - tdir) % 360.0, 360.0 - abs(a0 - tdir) % 360.0) <= 90.0 else (a0 + 180.0) % 360.0
                # The grip names the tip only when it sits clearly toward one end: a spear held mid-shaft (本多 Attack2, gpx on
                # the front hand at 44% of the line) leaves both ends about as far, and its word is noise.
                if gpx is not None and not POLE and max(math.dist(e0, gpx), math.dist(e1, gpx)) >= 1.5 * max(1.0, min(math.dist(e0, gpx), math.dist(e1, gpx))):
                    far, near = (e1, e0) if math.dist(e1, gpx) >= math.dist(e0, gpx) else (e0, e1)
                    by_grip = heading(near, far)
                # Two cues for which end is the tip: the track's pointing and the end away from the grip. The game's motion
                # comes from the track, so the track alone cannot catch its own flip (真田 Idle 0-9, spear-mocap 2026-11-17),
                # and the grip alone misreads fast swings (佐佐木 Attack2 6, 9). Agreeing, they stand; not, a human looks.
                # A flip found against the picture is itself the evidence: the corrected track stands over the grip (a spear's
                # gpx can sit on the front hand, by the head).
                if flipped and by_track is not None:
                    sdir = by_track
                    tip_how = 'picture+track (track flipped, corrected)'
                elif by_track is not None and by_grip is not None and abs(by_track - by_grip) % 360.0 > 90.0 and abs(by_track - by_grip) % 360.0 < 270.0:
                    sdir = by_track
                    _prev = rows[-1] if GUN and rows and not rows[-1]['tip_uncertain'] else None
                    _held = _prev is not None and _prev['tip_dir_source'] is not None and \
                        min(abs(by_track - _prev['tip_dir_source']) % 360.0, 360.0 - abs(by_track - _prev['tip_dir_source']) % 360.0) <= 45.0
                    if _held:
                        # Never flipped on the grip's word alone: the track and the last settled frame agree on the muzzle end.
                        tip_how = 'picture+track (grip disagreed; the previous frame\'s muzzle end held)'
                    else:
                        tip_uncertain = True
                        tip_how = 'picture: track and grip disagree'
                else:
                    sdir = by_track if by_track is not None else by_grip
                    tip_how = 'picture+track+grip' if by_track is not None and by_grip is not None else ('picture+track' if by_track is not None else 'picture+gpx')
            elif tdir is not None:
                sdir = (tdir + 180.0) % 360.0 if round(source_frame30(k)) in TRACK_FLIPPED else tdir
                tip_how = 'track (flipped, corrected)' if round(source_frame30(k)) in TRACK_FLIPPED else 'track'
            if line_short and tip_how:
                tip_how += ' (short line: painted tip skipped)'
            if gdir is not None and sdir is not None:
                dd = abs(gdir - sdir) % 360.0
                tip_diff = round(min(dd, 360.0 - dd), 1)
    sa = td if use_track else (angle(*line['ends']) if line else None)
    # Between two source frames the interpolated angle stands for the frame (巡檢 2026-11-19). Over INTERP_GAP degrees
    # between the two, the swing is too fast for a straight blend: the frame is not passed by numbers, it is looked at.
    interp = source_angle_interp(k) if sa is not None else None
    interp_gap = None if interp is None else diff(interp[1][1], interp[2][1])
    sa_rounded = sa
    if interp is not None:
        sa = interp[0]
    d = diff(sa, ga) if sa is not None and ga is not None else None
    # The view is known to within about +-20 degrees (the silhouettes cannot tell finer, 2026-11-17): the difference over
    # that range decides; a frame that passes from some views and fails from others is left undecided.
    lo = hi = d
    spread_g = []
    # A prop near the line of sight turns on screen by about its 3D turn / sin(view): the screen limit is the 3D limit so
    # scaled by the farther of the two views (both must be near: a game end on against a source across is a real miss, 本多
    # Strongest 27), up to --gross (katana-mocap 2026-11-18, 佐佐木 Critical 0: game 25°, source
    # 33° off the line of sight, screen 26° apart). Under END_ON both, the 3D comparison below takes over.
    lim = a.limit
    if gview is not None and sview is not None:
        lim = min(a.gross, a.limit / max(0.05, math.sin(math.radians(max(gview, sview)))))
    if d is not None:
        spread = []
        for t in range(-a.view_spread, a.view_spread + 1, 5):
            c_ = turned(cam, t)
            q0, q1 = project(armed[str(k)]['min_x'], c_), project(armed[str(k)]['max_x'], c_)
            if q0 and q1:
                spread_g.append(angle(q0, q1))
                spread.append(diff(sa, spread_g[-1]))
        lo, hi = min(spread), max(spread)
    if use_track:
        status = 'pass' if hi <= lim else ('fail' if lo > lim else 'view_sensitive')
    else:
        status = 'no_source_line' if line is None else ('ambiguous' if line['ambiguous'] else ('partial' if partial else
                 ('pass' if hi <= lim else ('fail' if lo > lim else 'view_sensitive'))))
    # 改比 3D 要有佐證 (巡檢 2026-11-19, katana 佐佐木 SwallowNest 21: the track's line on the thigh read 3 degrees off the
    # lens while the picture showed the blade across): the source picture's own line, or the track's grip found on the
    # line, must back the track's 3D axis. Neither: the frame is not judged in 3D, it is unverified.
    _ti_eo = round(source_frame30(k))
    end_on_backed = bool((line is not None and not line['ambiguous'])
                         or (GRIP_ROWS and _ti_eo < len(GRIP_ROWS) and GRIP_ROWS[_ti_eo].get('grip_on_line')))
    if end_on:
        status = ('end_on_pass' if abs(gview - sview) <= a.limit else 'fail') if end_on_backed else 'end_on_unverified'
    tip_reversed = bool(tip_diff is not None and tip_diff > 90.0 and not tip_uncertain)
    if tip_reversed:
        status = 'fail'
    # 刻意後座（巡檢 2026-11-29 防護）：只在 bake 套用的後座窗內（追蹤有 recoil_deg 的格），而且離原片不超過窗內最大後座
    # 角加 10°；超過的照判不過。
    if recoil and status in ('fail', 'view_sensitive') and not tip_reversed and (d is None or d <= RECOIL_PEAK + a.limit):
        status = 'recoil'
    # 視角下通過 (2026-11-17, katana2h 淺井: a blade pointed near the camera swings 1-57 degrees on screen over +-20): the view
    # FlowHMR saw is the best guess of the video's, so a frame within the limit from it passes, counted apart from the
    # frames that pass from every view. One over the limit from FlowHMR's own view stays undecided.
    if status == 'view_sensitive' and d is not None and d <= lim:
        status = 'pass_view'
    # 巡檢 2026-11-17: an undecided frame never hides a gross error. Over --gross from FlowHMR's own view fails, whatever the
    # other views say (the source measure was the picture's or a measured track frame; a disputed picture line already
    # gave way to the track above).
    if d is not None and d > a.gross and status in ('view_sensitive', 'pass_view'):
        status = 'fail'
    # 護欄: a fast swing between the two source frames. No pass by numbers there; a fail stands only when the game misses
    # both source frames and the blend between them too.
    interp_eye = bool(interp_gap is not None and interp_gap > a.interp_gap and ga is not None and not end_on and not tip_reversed
                      and (status in ('pass', 'pass_view', 'view_sensitive')
                           or (status == 'fail' and not (diff(interp[1][1], ga) > lim and diff(interp[2][1], ga) > lim))))
    if interp_eye:
        status = 'interp_check'
    # 半格之內 (巡檢 2026-11-19): with the two source frames within --interp-gap, the game within the limit of either of
    # them passes too; half a frame (about 16 ms) is not to be seen, and the retime's place between them is not exact.
    # The neighbour is judged as a frame is (巡檢 2026-11-19, 佐佐木 Critical2 21: 20 degrees off at FlowHMR's view, 5-34 over
    # +-20, passed outright on a neighbour 14.9 off at that one view): within the limit from every view it passes, from
    # FlowHMR's view only it is pass_view, a soft frame.
    interp_near = None
    if (interp_gap is not None and interp_gap <= a.interp_gap and ga is not None and not end_on and not tip_reversed
            and status in ('fail', 'view_sensitive')):
        for nb_ in (interp[1][1], interp[2][1]):
            if diff(nb_, ga) > lim:
                continue
            nb_st = 'pass' if spread_g and max(diff(nb_, g_) for g_ in spread_g) <= lim else 'pass_view'
            if interp_near != 'pass':
                interp_near = nb_st
    if interp_near:
        status = interp_near
    wr_ = wrist(armed[str(k)]['bones']) if armed[str(k)].get('bones') else None
    wrist_bad = bool(wr_ and (wr_[0] > a.wrist_bend or wr_[1] > a.wrist_twist))
    face = bow_face(armed[str(k)]) if KIND == 'bow' else None
    src_len_m = src_grip = game_grip = None
    src_at_edge = False
    if (KIND != 'bow' and line is not None and not partial and not line['ambiguous'] and not disagrees and not end_on
            and sdir is not None and not tip_uncertain and sview is not None and sview > 60.0 and tip3 is not None and hp is not None):
        mpp = source_m_per_px(round(source_frame30(k)))
        if mpp is not None:
            _pe = painted_extent(frame, line)
            _ae = axe_extent(frame, line)
            src_len_m = max(line['len'], _pe or 0.0, _ae or 0.0) * mpp / math.sin(math.radians(sview))
        e0_, e1_ = line['ends']
        a_ = heading(e0_, e1_)
        tipp, butp = (e1_, e0_) if min(abs(a_ - sdir) % 360.0, 360.0 - abs(a_ - sdir) % 360.0) <= 90.0 else (e0_, e1_)
        gp_ = track_dir(k)[1]
        butt_is_e0 = butp is e0_
        if gp_ is not None:
            ax_ = (tipp[0] - butp[0], tipp[1] - butp[1])
            n2 = ax_[0] ** 2 + ax_[1] ** 2
            if n2 > 0:
                src_grip = ((gp_[0] - butp[0]) * ax_[0] + (gp_[1] - butp[1]) * ax_[1]) / n2
                # The line must run through the hand that holds it: one off to the side by over 12% of its length is
                # other wood of the same angle (火槍 session 2026-11-18, 雜賀 AimCritical 45-60: the dummy's arm under the gun).
                if abs((gp_[0] - butp[0]) * ax_[1] - (gp_[1] - butp[1]) * ax_[0]) / n2 > 0.12:
                    src_grip = src_len_m = None
        # A line with an end at the picture's border runs out of the picture: its length is cut and the tracker puts the
        # grip at the visible end (長槍 session 2026-11-18, 真田 Cast 30/60, Attack3 84/93: gpx on the line's top at the
        # upper border, read 84-87% against the hand's 15%). Neither is measured there.
        _fh, _fw = frame.shape[:2]
        _mg = max(4.0, 0.01 * min(_fh, _fw))
        if any(p_[0] <= _mg or p_[1] <= _mg or p_[0] >= _fw - 1 - _mg or p_[1] >= _fh - 1 - _mg for p_ in (e0_, e1_)):
            src_grip = src_len_m = None
            src_at_edge = True
        # A head-painted axe's line runs from the glove to the head's seam (axe_head_line): half the axe, its butt the fist.
        # Neither the length nor the grip is measured on it (協調者 2026-11-21: 小島 HitJ5 read 0.40 m against about 0.93).
        if line.get('axe_head'):
            src_grip = src_len_m = None
        ax3 = [tip3[i] - butt3[i] for i in range(3)]
        n3 = sum(x * x for x in ax3)
        if n3 > 0:
            game_grip = sum((hp[i] - butt3[i]) * ax3[i] for i in range(3)) / n3
    # A bow: its line is the chord tip to tip, its whole length (弓 session 2026-11-18, 玉子 hankyu); the hand holds the
    # middle, so only the length is compared. The track's own view of the bow (toward its upper tip) says how flat it lies.
    if KIND == 'bow' and line is not None and not line['ambiguous']:
        bv = row_view_deg(round(source_frame30(k)))
        mpp = source_m_per_px(round(source_frame30(k)))
        if bv is not None and bv[0] > 60.0 and mpp is not None:
            src_len_m = line['len'] * mpp / math.sin(math.radians(bv[0]))
    # 握持手高度 (巡檢 2026-11-18, 佐佐木 Attack2 / Critical3: hands over the head in the video, at the chest in the game,
    # the blade's angle on screen alike by chance): the grip wrist's height over the pelvis in head heights (FlowHMR: ground to
    # head joint; game: the hero's reference Head), source against game. Off by more than --hand-height fails the frame,
    # Idle and Move too.
    hh_src = hh_game = hh_off = None
    _pp = ((render.get('pose_probe') or {}).get(str(k)) or {}).get('hero') or {}
    # The game's weapon hand (the hand bone nearest the mounted weapon) and the source's same hand: a mirrored source's
    # left is the game's right (雜賀 Cast mirrored 2026-11-18 read 35 frames low against the wrong wrist).
    # The diag lists the weapon's own hand bone first (the one it hangs on: hand_r, a bow's hand_l). Nearest-to-the-weapon
    # read a pole's other hand (本多 Cast mirrored, 2026-11-18: hand l in the game, 39/54).
    _bn0 = armed[str(k)].get('bones') or {}
    _gh = next((h_ for h_ in _bn0 if h_ in ('hand_r', 'hand_l')), 'hand_l' if GRIP_J == 20 else 'hand_r')
    _sj = (21 if _gh == 'hand_r' else 20) if not mirror else (20 if _gh == 'hand_r' else 21)
    _ti = round(source_frame30(k))
    if FJ is not None and SRC_HEAD and HERO_HEAD and _ti < len(FJ) and _gh in _pp and 'pelvis' in _pp:
        hh_src = float(FJ[_ti, _sj, 1] - FJ[_ti, 0, 1]) / SRC_HEAD
        hh_game = (_pp[_gh] - _pp['pelvis']) / HERO_HEAD
        hh_off = hh_game - hh_src
    # Judged by the arm's raise, not the height (弓 session 2026-11-18, 佐佐木 Attack2 12-18: the chibi hero's short arm and
    # big head read a raise alike as 0.2 head heights lower): the shoulder-to-wrist line against straight down, degrees,
    # source against game. The head heights stay in the rows for reference.
    arm_src = arm_game = arm_off = None
    _ua = 'upperarm_' + _gh[-1]
    _sh = 16 if _sj == 20 else 17
    if FJ is not None and _ti < len(FJ) and _ua in _bn0 and _gh in _bn0:
        _vs = FJ[_ti, _sj] - FJ[_ti, _sh]
        _vg = np.subtract(_bn0[_gh]['p'], _bn0[_ua]['p'])
        if np.linalg.norm(_vs) > 1e-6 and np.linalg.norm(_vg) > 1e-6:
            arm_src = math.degrees(math.acos(max(-1.0, min(1.0, float(-_vs[1] / np.linalg.norm(_vs))))))
            arm_game = math.degrees(math.acos(max(-1.0, min(1.0, float(-_vg[2] / np.linalg.norm(_vg))))))
            arm_off = arm_game - arm_src
    hand_low = bool(arm_off is not None and abs(arm_off) > a.arm_raise and k >= BODY_BLEND_OUT)
    # 持武器手一致 (使用者 2026-11-18「雜賀跟本多的cast武器綁錯誤的手上」, 巡檢): the hands on the weapon, source against
    # game. Source: the wrist FlowHMR projects (the prop track's fitted camera) nearest the picture's whole line, when the
    # other is clearly off it; game: the hand bone the weapon hangs on. A source held by one hand
    # only, and that hand not on the game's weapon, fails the frame. Two hands on it on either side leave it be.
    hold_src = hold_game = None
    glove = None
    fists_t = hands_game_t = None
    hand_wrong = False
    weapon_free = False
    left_hilt_off = None
    left_off_hilt = False
    if line is not None and not partial and not line['ambiguous'] and not disagrees and not use_track:
        _w = src_wrists_px(k)
        _ti2 = round(source_frame30(k))
        if _w and FB is not None and _ti2 < len(FB):
            _bh = float(FB[_ti2, 3] - FB[_ti2, 1])
            _runs = fist_runs(frame, *line['ends'])
            if _runs:
                # A fist on the weapon covers its wood: where the colour along the line breaks off (本多 Cast 60: at 0.85,
                # the left fist; the open right palm above the shaft does not cover it). Each break goes to the nearer
                # wrist; one break with both wrists by it is a two-hand grip. FlowHMR's own wrists sit 60-125 px off
                # there, too far to tell a palm over the shaft from the fist by distance alone.
                _e0, _e1 = (np.asarray(e_, np.float64) for e_ in line['ends'])
                # A wrist within 40% of the box of any break is on the weapon too: two hands on a hilt or on a rifle's
                # stock and fore-end sit 50-125 px off FlowHMR's wrists and 0.1-0.3 of the box apart (B 2026-11-18:
                # 雜賀 Idle / Hit, 佐佐木 Hit, 伊達 Move read one hand at 25%); the free hand of 本多 / 雜賀 Cast is 0.7 off.
                # A break with no wrist within 15% of the box is not a hand (伊達 Move 30-54: a break at the blade's
                # far end, 0.95, both wrists 300 px off, read the left hand; 巡檢 2026-11-18). One hand only where the
                # other wrist is 40% of the box and twice as far off; else both (within 40%) or undecided.
                # 25%, not 15%: 真田 FlameFangs, a spear thrust held wide, lost the far hand's break at 15% and read one hand.
                _all = [_e0 + t_ * (_e1 - _e0) for t_ in _runs]
                _rps = [rp_ for rp_ in _all if min(float(np.linalg.norm(np.asarray(p_) - rp_)) for p_ in _w.values()) < 0.25 * _bh]
                fists_t = [round(t_, 3) for t_, rp_ in zip(_runs, _all) if min(float(np.linalg.norm(np.asarray(p_) - rp_)) for p_ in _w.values()) < 0.25 * _bh]
                _runs = _runs if _rps else []
            if _runs:
                _near = {s_: min(float(np.linalg.norm(np.asarray(p_) - rp_)) for rp_ in _rps) for s_, p_ in _w.items()}
                _d = sorted((v_, s_) for s_, v_ in _near.items())
                _other_on = min(float(np.linalg.norm(np.asarray(_w[_d[1][1]]) - rp_)) for rp_ in _all) < 0.25 * _bh
                # A fist at the line's butt end holds it too (巡檢 2026-11-21, 真田 Hit 36-45: the right fist round the spear's
                # butt by the hip, the left mid-shaft; the colour runs out under the right fist with no break to find, so only
                # the left read and the frame said one hand): the other wrist within a quarter of the box of the end away
                # from the tip (the grip end) is on the weapon. The tip's end by sdir; none known, as before.
                if not _other_on and sdir is not None:
                    _bt = _e0 if abs((heading(_e0, _e1) - sdir + 180.0) % 360.0 - 180.0) <= 90.0 else _e1
                    _other_on = float(np.linalg.norm(np.asarray(_w[_d[1][1]]) - _bt)) < 0.25 * _bh
                if _d[1][0] < 0.40 * _bh or _other_on:
                    hold_src = sorted(s_ for _, s_ in _d)
                elif _d[1][0] >= 2.0 * _d[0][0]:
                    hold_src = [_d[0][1]]
                else:
                    hold_src = []
            else:
                # 持武器手分時段（使用者 2026-11-19「佐佐木小次郎_Cast 拿武器的手設定錯了」）：彩色刀身只看得到刀鐔到刀尖，
                # 握在黑色刀柄上的拳頭在線外；刀類把線從刀鐔往柄尾延長 0.45 倍刀身（刀柄）再量兩腕。
                _le0, _le1 = line['ends']
                if CLIP_BLADE and sdir is not None:
                    _ha = heading(_le0, _le1)
                    _tp, _bp = (_le1, _le0) if min(abs(_ha - sdir) % 360.0, 360.0 - abs(_ha - sdir) % 360.0) <= 90.0 else (_le0, _le1)
                    _tp, _bp = np.asarray(_tp, np.float64), np.asarray(_bp, np.float64)
                    _le0, _le1 = tuple(_bp - 0.45 * (_tp - _bp)), tuple(_tp)
                    _near_tol = 0.15     # 佐佐木 Cast 21-51：左腕 68-81 px（0.11 框高），右腕 300-460 px
                else:
                    _near_tol = 0.10
                _ds = sorted((seg_dist2(p_, _le0, _le1), s_) for s_, p_ in _w.items())
                # No break (a hilt inside the fist at the line's end): the nearer wrist within a tenth of the box, the
                # other 2.5 times as far and 40% of the box off at least (雜賀 Cast 90: left 39 px, right 423; two hands
                # on a hilt, 淺井 Attack2 0 and 佐佐木 Attack2 6, read one hand at 8%: FlowHMR's wrists sit 50-125 px off).
                # Both wrists a quarter of the box off the whole line: nobody holds it (雜賀 Death 33-36, the gun dropped
                # on the floor; 火槍 session 2026-11-18). The game's hand keeps its weapon, so the arm is not compared.
                weapon_free = _ds[0][0] > 0.25 * _bh
                if _ds[0][0] < _near_tol * _bh:
                    hold_src = [_ds[0][1]] if _ds[1][0] > max(2.5 * _ds[0][0], 0.40 * _bh) else sorted(s_ for _, s_ in _ds)
                else:
                    hold_src = []
        _gb = (float(FB[round(source_frame30(k)), 3] - FB[round(source_frame30(k)), 1])
               if FB is not None and round(source_frame30(k)) < len(FB) else None)
        glove = glove_hold(frame, line, sdir, _gb, CLIP_BLADE) if _gb else None
        if glove is not None:
            glove['body_side_ok'] = glove_body_side(k, glove)
            # Gloves on the wrong hands: which hand holds is not known (the frame is looked at, below). The body's sides not
            # measured (no SAM-3D-Body joints): the gloves stand, as before.
            hold_src = None if (glove['body_side_ok'] is False or glove.get('unsure')) else glove['hands']
        elif hold_src is not None and len(hold_src) == 2 and CLIP_BLADE and not TWO_HAND_BLADE:
            # 沒手套的單手刀原片（舊木刀片，協調者 2026-11-20，佐佐木 Move）：兩腕都靠近刀柄只說明手在附近，FlowHMR 的手腕偏
            # 50～125 px，分不出是握著還是空手擺在柄旁。不推成「雙手」，判「?」（不確定）；單手與無手的判法照舊。雙手刀英雄
            # （styles M.TWOHAND_SRC 有列的，淺井、伊達）照舊判雙手，「雙手段左手要握柄」繼續檢查。
            hold_src = None
        _bn = armed[str(k)].get('bones') or {}
        if all(h_ in _bn for h_ in ('hand_r', 'hand_l')):
            # Each game hand's place along the weapon (0 at min_x, 1 at max_x), for the hands' spacing against the fists.
            _a0, _a1 = np.asarray(armed[str(k)]['min_x'], np.float64), np.asarray(armed[str(k)]['max_x'], np.float64)
            _ax = _a1 - _a0
            hands_game_t = {h_[-1]: round(float(np.dot(np.asarray(_bn[h_]['p'], np.float64) - _a0, _ax) / max(float(np.dot(_ax, _ax)), 1e-9)), 3)
                            for h_ in ('hand_l', 'hand_r')}
            # The game's weapon hand: the bone it hangs on (listed first), not the nearest (a pole's other hand).
            hold_game = [_gh[-1]]
        # 雙手武器（雜賀的火繩槍、長柄、斧；巡檢 2026-11-24）：兩手本來都在武器上，遊戲把它掛在其中一隻手。手套判「只有一手
        # 握」時，另一隻手套也碰到武器線、而且遊戲掛的手是碰到的其中一隻，原片就算雙手握，不判持武器手不符。單手武器（刀、手槍）
        # 照舊。雜賀 Idle10S：藍手套沿槍身蓋 20～25%、紅手套握槍托只蓋 0～5%，41 格被判成「原片左手拿」。
        if (TWO_HANDED and glove is not None and hold_src is not None and len(hold_src) == 1 and hold_game
                and len(glove.get('touch') or []) == 2 and hold_game[0] in glove['touch']):
            hold_src = list(glove['touch'])
        hand_wrong = bool(hold_src is not None and hold_game and len(hold_src) == 1 and hold_src[0] not in hold_game)
        # 雙手段的左手要握在刀柄上（協調者 2026-11-19 裁定，佐佐木 Cast 第 0～12 格：遊戲左手懸在右拳旁、離刀 0.3 刀長）：
        # 每格都量；判不判失敗看時段表（下方：原片「雙手」時段的格），（手骨＋fist_frame 掌心）到刀柄（柄尾到右掌前 0.06 刀長）的距離，以刀長計。
        if (CLIP_BLADE
                and FISTS.get('hand_l') and FISTS.get('hand_r') and 'hand_l' in _bn and 'hand_r' in _bn and 'q' in _bn['hand_l'] and 'q' in _bn['hand_r']):
            _L = float(np.linalg.norm(_ax))
            if _L > 1e-6:
                _u = _ax / _L
                _pl = np.asarray(_bn['hand_l']['p'], np.float64) + _qrot(_bn['hand_l']['q'], FISTS['hand_l']['centre'])
                _pr = np.asarray(_bn['hand_r']['p'], np.float64) + _qrot(_bn['hand_r']['q'], FISTS['hand_r']['centre'])
                _tr = float((_pr - _a0) @ _u) / _L
                _lo, _hi = sorted((0.0 if _tr < 0.5 else 1.0, _tr + (0.06 if _tr < 0.5 else -0.06)))
                _tl = min(max(float((_pl - _a0) @ _u) / _L, _lo), _hi)
                left_hilt_off = round(float(np.linalg.norm(_pl - (_a0 + _u * _tl * _L))) / _L, 3)
    # The source's grip from the fist, not the track's gpx (長槍 session 2026-11-18, 真田 Cast 30: the whole spear in the
    # picture over the head, gpx at the line's right end, 84% against the right fist's 15%). The break in the line's colour
    # nearest the game weapon hand's wrist (a quarter of the box at most) is the grip; with no such break, gpx counts only
    # within a quarter of the box of that wrist.
    src_grip_how = 'gpx' if src_grip is not None else None
    if src_grip is not None:
        _wg = src_wrists_px(k)
        _ti4 = round(source_frame30(k))
        _wh = _wg.get(_gh[-1]) if _wg else None
        if _wh is not None and FB is not None and _ti4 < len(FB):
            _bh4 = float(FB[_ti4, 3] - FB[_ti4, 1])
            _e0g, _e1g = (np.asarray(e_, np.float64) for e_ in line['ends'])
            _fd = sorted((float(np.linalg.norm(_e0g + t_ * (_e1g - _e0g) - np.asarray(_wh))), t_) for t_ in fist_runs(frame, _e0g, _e1g))
            _wo = _wg.get('l' if _gh[-1] == 'r' else 'r')
            if _fd and _fd[0][0] < 0.25 * _bh4:
                # Clearly that hand's: the other wrist 2.5 times as far at least. FlowHMR's wrists can sit 200 px off
                # together (真田 Cast 9-21: both right of the hands, the front fist nearer the right wrist), and the rear
                # fist often breaks no colour, so a break between the two is not measured.
                _p_ = _e0g + _fd[0][1] * (_e1g - _e0g)
                if _wo is None or float(np.linalg.norm(_p_ - np.asarray(_wo))) >= 2.5 * max(_fd[0][0], 1.0):
                    src_grip = _fd[0][1] if butt_is_e0 else 1.0 - _fd[0][1]
                    src_grip_how = 'fist'
                else:
                    src_grip, src_grip_how = None, 'fist_ambiguous'
            elif (math.dist(track_dir(k)[1], _wh) > 0.25 * _bh4
                  or (_wo is not None and math.dist(track_dir(k)[1], _wo) < 2.5 * max(math.dist(track_dir(k)[1], _wh), 1.0))):
                src_grip, src_grip_how = None, 'gpx_off_hand'
    if weapon_free:
        hand_low = False
    # 融入段看得出姿勢不對就算問題 (巡檢 2026-11-19, 佐佐木 Critical3 0: the hands at the chest from the idle, the video's
    # overhead): inside the start blend the arm is not failed, but a raise off by over --blend-arm or a hand height off by
    # over --blend-hand (twice the limits) is looked at.
    blend_eye = bool(k < BLEND_OUT and not weapon_free
                     and ((hh_off is not None and abs(hh_off) > a.blend_hand) or (arm_off is not None and abs(arm_off) > a.blend_arm)))
    if blend_eye and status in ('pass', 'pass_view', 'view_sensitive', 'end_on_pass'):
        status = 'blend_check'
    # A gun in one hand inside the start blend: the body still comes from the idle's start pose there, so the gun cannot
    # lie as the video's (OFFHAND_START_FOLLOW holds it to the eased forearm by design); off the video it is looked at,
    # not failed, and its jumps are judged by --blend-turn (B 2026-11-29, 巡檢, 伊達 GunAttack2G3F 0 and 3).
    elif (k < BLEND_OUT and status == 'fail'
          and (PISTOL_CHECK or bool(a.offhand and GRIP_ROWS is not None and t_.get('kind') == 'gun') or GAME6D)):
        status = 'blend_check'
        _GUN_BLEND_SPARED.append(k)
    # A gun in one hand inside the bake settle, off the video: held to the game forearm as it was on the key before the settle
    # (within --settle-hold) it is settle_check, not counted unverified; otherwise it stays failed (巡檢 2026-11-29).
    settle_hold_ = None
    if (SETTLE_FROM is not None and k >= SETTLE_FROM and status == 'fail'
            and (PISTOL_CHECK or bool(a.offhand and GRIP_ROWS is not None and t_.get('kind') == 'gun'))):
        settle_hold_ = settle_hold_off(k)
        if settle_hold_ is not None and settle_hold_ <= a.settle_hold:
            status = 'settle_check'
            _GUN_BLEND_SPARED.append(k)
            _GUN_SETTLE_HELD.append({'clip_frame': k, 'hold_off_deg': round(settle_hold_, 1)})
    # A borrowed second weapon: judged in 3D against the donor frame, not on the picture (巡檢 2026-11-29 (a)).
    if BORROW is not None:
        # The arm is the donor's too (ARM_POSE_L): its raise and hold against the video are not this weapon's to judge.
        hand_low = hand_wrong = left_off_hilt = False
        _bd_ = gun_to_forearm_deg(k)
        if _bd_ is not None:
            _bo_ = abs(_bd_ - BORROW['donor_deg'])
            BORROW['frames'].append({'clip_frame': k, 'to_forearm_deg': round(_bd_, 1), 'off_deg': round(_bo_, 1)})
            status = 'borrow_pass' if _bo_ <= a.borrow_hold else 'fail'
    if hand_low:
        status = 'fail'
    status_before_hand = status
    if hand_wrong or left_off_hilt:
        status = 'fail'
    # 手套和人體左右對不上：不准判通過，列不確定（弓 session 2026-11-20，巡檢同意）。
    glove_bad = bool(glove is not None and (glove.get('body_side_ok') is False or glove.get('unsure')))
    if glove_bad and status in ('pass', 'pass_view', 'view_sensitive', 'end_on_pass', 'recoil', 'blend_check', 'interp_check', 'settle_check', 'borrow_pass'):
        status = 'glove_check'
    dropped = bool(DROP_AT is not None and source_frame30(k) >= DROP_AT)
    if dropped:
        status = status_before_hand = 'weapon_dropped'
        tip_reversed = hand_low = hand_wrong = wrist_bad = tip_uncertain = disagrees = left_off_hilt = False
        # Nor its size: the weapon on the floor reads erratic lengths (弓 session 2026-11-18, 雜賀 Death r1: 0.31-0.76 on the
        # floor against 0.52-0.56 held), so these frames neither measure the length or grip nor go into the hero's pool.
        src_len_m = src_grip = game_grip = None
    floor_low = None
    if FLOOR and not dropped and FLOOR['from'] <= k / fps <= FLOOR['to']:
        status = status_before_hand = 'weapon_floor'
        tip_reversed = hand_low = hand_wrong = tip_uncertain = disagrees = left_off_hilt = False
        src_len_m = src_grip = game_grip = None
        # As the game draws it (the retarget's low_cm), else the diag's ends (the motion's size).
        floor_low = (FLOOR_LOW or {}).get(str(k))
        floor_low = round(min(armed[str(k)]['min_x'][2], armed[str(k)]['max_x'][2]), 2) if floor_low is None else floor_low
        if floor_low < FLOOR['blade'] - 0.5:
            status = 'fail'
    rows.append({'status_before_hand': status_before_hand,'clip_frame': k, **({'weapon_floor_low_cm': floor_low} if FLOOR else {}), 'source_frame': si, 'source_frame_exact': round(source_frame30(k) / fps * src_fps, 2), 'source_deg': None if sa is None else round(sa, 1),
                 'source_deg_rounded_frame': None if sa_rounded is None else round(sa_rounded, 1),
                 'source_interp': None if interp is None else {'frames': [interp[1][0], interp[2][0]], 'deg': [round(interp[1][1], 1), round(interp[2][1], 1)],
                                                               'frac': round(interp[3], 2), 'gap_deg': round(interp_gap, 1),
                                                               'passed_by_neighbour': interp_near},
                 'hand_height_source': None if hh_src is None else round(hh_src, 3), 'hand_height_game': None if hh_game is None else round(hh_game, 3),
                 'hand_height_off': None if hh_off is None else round(hh_off, 3), 'hand_height_bad': hand_low,
                 'arm_raise_source_deg': None if arm_src is None else round(arm_src, 1), 'arm_raise_game_deg': None if arm_game is None else round(arm_game, 1),
                 'arm_raise_off_deg': None if arm_off is None else round(arm_off, 1), 'blend_pose_off': blend_eye,
                 'holding_hands_source': hold_src, 'holding_hands_game': hold_game, 'fists_source_t': fists_t, 'hands_game_t': hands_game_t, 'holding_hand_wrong': hand_wrong, 'weapon_free_source': weapon_free, 'glove_hold': glove,
                 'left_hilt_off': left_hilt_off, 'left_off_hilt': left_off_hilt,
                 'game_deg': None if ga is None else round(ga, 1), 'diff_deg': None if d is None else round(d, 1), 'status': status,
                 'limit_deg': round(lim, 1), 'diff_min_deg': None if lo is None else round(lo, 1), 'diff_max_deg': None if hi is None else round(hi, 1),
                 'source_from': ('track:' + str(thow) + (' (picture disagreed)' if disagrees else '')) if use_track else ('picture' if line else None),
                 'track_deg': None if td is None else round(td, 1),
                 'picture_vs_track_deg': None if (td is None or not line) else round(diff(angle(*line['ends']), td), 1),
                 'recoil_deg': recoil, 'picture_disagreed': disagrees,
                 'view_deg_game': None if gview is None else round(gview, 1), 'view_deg_source': None if sview is None else round(sview, 1), 'end_on': end_on,
                 'muzzle_game': g_toward, 'muzzle_source': s_toward, 'tip_diff_deg': tip_diff, 'tip_reversed': tip_reversed, 'tip_uncertain': tip_uncertain,
                 'tip_dir_source': None if sdir is None else round(sdir, 1), 'tip_dir_game': None if gdir is None else round(gdir, 1),
                 'tip_dir_track': None if track_dir(k)[0] is None else round(track_dir(k)[0], 1), 'tip_how': tip_how,
                 'string_to_chest_deg': face[0] if face else None, 'string_to_draw_hand_deg': face[1] if face else None,
                 'string_away': bool(face and face[0] is not None and face[0] > 90.0),
                 'wrist_bend_deg': wr_[0] if wr_ else None, 'wrist_twist_deg': wr_[1] if wr_ else None, 'wrist_over': wrist_bad,
                 'source_len_m': None if src_len_m is None else round(src_len_m, 3), 'source_grip_share': None if src_grip is None else round(src_grip, 3),
                 'game_grip_share': None if game_grip is None else round(game_grip, 3), 'source_line_at_edge': src_at_edge, 'source_grip_how': src_grip_how,
                 'source_line_ends_px': [[round(float(v_), 1) for v_ in e_[:2]] for e_ in line['ends']] if line else None,
                 'source_wrists_px': {s_: [round(float(v_), 1) for v_ in p_] for s_, p_ in (src_wrists_px(k) or {}).items()}})
    # The picture: source with its line (green), game with the weapon's line (red) and the source's angle beside it (green).
    sc = H / frame.shape[0]
    left = cv2.resize(frame, (round(frame.shape[1] * sc), H), interpolation=cv2.INTER_AREA)
    if line:
        p0, p1 = (tuple(int(v * sc) for v in e) for e in line['ends'])
        cv2.line(left, p0, p1, (0, 220, 0) if not use_track else (0, 120, 0), 4 if not use_track else 2)
    if use_track:
        # The track's chord (bright green) through the picture line's middle, or the frame's middle.
        cx, cy = ((line['ends'][0][0] + line['ends'][1][0]) / 2 * sc, (line['ends'][0][1] + line['ends'][1][1]) / 2 * sc) if line             else (left.shape[1] / 2, left.shape[0] / 2)
        r_ = 0.25 * H
        dx, dy = r_ * math.cos(math.radians(td)), -r_ * math.sin(math.radians(td))
        cv2.line(left, (int(cx - dx), int(cy - dy)), (int(cx + dx), int(cy + dy)), (0, 255, 0), 4)
    gc = H / game.shape[0]
    right = cv2.resize(game, (round(game.shape[1] * gc), H), interpolation=cv2.INTER_AREA)
    if g0 and g1 and not dropped:   # a dropped weapon is hidden in the game (and the diag): no line for it
        q0, q1 = (int(g0[0] * gc), int(g0[1] * gc)), (int(g1[0] * gc), int(g1[1] * gc))
        cv2.line(right, q0, q1, (0, 0, 255), 3)
        if sa is not None:
            # The source's angle drawn through the weapon's middle, as long as the weapon: the two lines side by side.
            mx, my = (q0[0] + q1[0]) / 2, (q0[1] + q1[1]) / 2
            half = math.hypot(q1[0] - q0[0], q1[1] - q0[1]) / 2
            ux, uy = math.cos(math.radians(sa)), -math.sin(math.radians(sa))
            cv2.line(right, (int(mx - ux * half), int(my - uy * half)), (int(mx + ux * half), int(my + uy * half)), (0, 220, 0), 2)
    tile = np.hstack([left, np.full((H, 6, 3), 40, np.uint8), right])
    colour = {'pass': (60, 200, 60), 'fail': (60, 60, 255), 'ambiguous': (0, 200, 255), 'partial': (0, 200, 255), 'view_sensitive': (0, 200, 255), 'no_source_line': (160, 160, 160), 'recoil': (200, 160, 60), 'weapon_dropped': (160, 160, 160), 'weapon_floor': (160, 160, 160), 'pass_view': (140, 220, 140), 'end_on_pass': (140, 220, 140), 'interp_check': (0, 200, 255), 'end_on_unverified': (0, 200, 255), 'blend_check': (0, 200, 255), 'settle_check': (0, 200, 255), 'borrow_pass': (60, 200, 60), 'glove_check': (0, 200, 255)}[status]
    tile = cv2.copyMakeBorder(tile, 6, 6, 6, 6, cv2.BORDER_CONSTANT, value=colour)
    pil = Image.fromarray(cv2.cvtColor(np.vstack([np.zeros((64, tile.shape[1], 3), np.uint8), tile]), cv2.COLOR_BGR2RGB))
    dr = ImageDraw.Draw(pil)
    verdict = {'pass': '通過', 'fail': f'超過 {a.limit:g}°', 'ambiguous': '原片偵測有歧義（另一條長木條）', 'partial': '原片只偵測到一部分（不採計）', 'view_sensitive': '視角敏感（不下結論）', 'no_source_line': '原片找不到木條',
               'recoil': f'刻意後座 {recoil}°（使用者要求，不算失敗）',
               'weapon_dropped': '原片武器離手不比對（身體照判）',
               'weapon_floor': f'地面夾限段不比對原片：武器最低 {floor_low} cm（≥{FLOOR["blade"] if FLOOR else 0:g}）',
               'end_on_pass': (f'【注意】正對鏡頭，改比 3D（遊戲 {gview:.0f}°、原片 {sview:.0f}°）通過；刀尖 遊戲'
                               f'{"朝鏡頭" if g_toward == "toward" else "背向"}／原片{"朝鏡頭" if s_toward == "toward" else "背向"}') if end_on else '',
               'pass_view': f'【注意】視角下通過（FlowHMR 視角 ≤{a.limit:g}°，±{a.view_spread}° 內有超過）',
               'glove_check': ('【不確定】兩隻手套都看不到，持武器手要目視' if (glove or {}).get('unsure')
                               else '【不確定】手套和人體左右對不上（紅手套不在原片右腕或藍手套不在左腕），持武器手要目視'),
               'blend_check': (f'【需目視】片頭融入段姿勢差很多（抬手差 {arm_off if arm_off is not None else 0:.0f}°、手高差 {hh_off if hh_off is not None else 0:+.2f}）' if blend_eye else ''),
               'borrow_pass': (f"【借槍】槍對遊戲前臂 {BORROW['frames'][-1]['to_forearm_deg']:.1f}°，donor {BORROW['donor_deg']:.1f}°（≤{a.borrow_hold:g}°）" if BORROW and BORROW['frames'] else '【借槍】'),
               'settle_check': f'【收腳段】槍對遊戲前臂和收腳前差 {settle_hold_ if settle_hold_ is not None else 0:.1f}°（≤{a.settle_hold:g}°），不算未確認',
               'end_on_unverified': (f'【未確認】追蹤說正對鏡頭（遊戲 {gview:.0f}°、原片 {sview:.0f}°），但原片找不到畫面線、追蹤握點也不在線上，不改比 3D'
                                     if end_on else ''),
               'interp_check': (f'【需目視】原片落在第 {interp[1][0]}～{interp[2][0]} 格之間，兩格角度差 {interp_gap:.0f}°（>{a.interp_gap:g}°），不自動判過'
                                if interp else '')}[status]
    if disagrees:
        verdict += '　【注意】畫面與追蹤不一致，改用追蹤'
    if tip_reversed:
        verdict += f'　【刀尖反了】刀尖方向差 {tip_diff:.0f}°'
    if tip_uncertain:
        verdict += '　【注意】刀尖哪端：追蹤和握把位置說法不同，請人工確認'
    if left_off_hilt:
        verdict += f'　【雙手段左手沒握柄】離柄 {left_hilt_off:.2f} 刀長（上限 {a.left_hilt:.2f}）'
    if hand_wrong:
        verdict += f'　【持武器手不同】原片 {"右" if hold_src[0] == "r" else "左"}手、遊戲 {"、".join("右" if h_ == "r" else "左" for h_ in hold_game)}手'
    if hand_low:
        verdict += f'　【抬手角度不符】遊戲手{"低" if arm_off < 0 else "高"} {abs(arm_off):.0f}°（肩到腕離正下方：原片 {arm_src:.0f}°、遊戲 {arm_game:.0f}°）'
    view = f'  輪廓最吻合視角 {VIEW["best_yaw_deg"]}°（重疊 {VIEW["iou"]:.2f}）' if VIEW else ''
    dr.text((10, 4), f'{a.name}  片段第 {k} 格（{k / fps:.1f} 秒，原片第 {si} 格）  {verdict}{view}', font=font(22), fill=(255, 255, 255))
    txt = f'原片 {sa:.1f}°' if sa is not None else '原片 —'
    if interp is not None:
        txt += f'（插值：第 {interp[1][0]} 格 {interp[1][1]:.1f}°、第 {interp[2][0]} 格 {interp[2][1]:.1f}°，{interp[3]:.2f}' + ('，對上其中一格' if interp_near else '') + '）'
    txt += f'   遊戲 {ga:.1f}°' if ga is not None else '   遊戲 —'
    txt += f'   差 {d:.1f}°（視角±{a.view_spread}°內 {lo:.0f}～{hi:.0f}°）' if d is not None else ''
    if face and face[0] is not None:
        txt += f'   弦朝胸 {face[0]:.0f}°' + ('（弓背朝內，拿反）' if face[0] > 90 else '')
    if wr_:
        txt += f'   手腕 彎{wr_[0]:.0f}° 扭{wr_[1]:.0f}°' + ('（超出人體範圍）' if wrist_bad else '')
    dr.text((10, 34), txt + '    綠：原片木條　紅：遊戲武器', font=font(20), fill=(255, 120, 120) if wrist_bad else (255, 255, 255))
    img = cv2.cvtColor(np.array(pil), cv2.COLOR_RGB2BGR)
    cv2.imencode('.png', img)[1].tofile(os.path.join(a.out, f'{OUT_NAME}_{k:03d}.png'))
    tiles.append(img)

# One sheet of every check, three per row.
cols = 3
w = max(t.shape[1] for t in tiles)
padded = [cv2.copyMakeBorder(t, 0, 0, 0, w - t.shape[1], cv2.BORDER_CONSTANT, value=(20, 20, 20)) for t in tiles]
while len(padded) % cols:
    padded.append(np.full_like(padded[0], 20))
sheet = np.vstack([np.hstack(padded[i:i + cols]) for i in range(0, len(padded), cols)])
scale = min(1.0, 3600 / sheet.shape[1])
sheet = cv2.resize(sheet, (int(sheet.shape[1] * scale), int(sheet.shape[0] * scale)), interpolation=cv2.INTER_AREA)
cv2.imencode('.png', sheet)[1].tofile(os.path.join(a.out, f'{OUT_NAME}_檢核總表.png'))
with open(os.path.join(a.out, f'{OUT_NAME}_檢核.csv'), 'w', newline='', encoding='utf-8-sig') as fh:
    wr = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
    wr.writeheader()
    wr.writerows(rows)
# 持武器手: one frame alone is FlowHMR's wrist projection, not a change of hands (真田 FlameFangs 12, a spear held wide;
# 巡檢 2026-11-18): a wrong hand fails only with a checked neighbour wrong too; alone it is noted and the frame keeps
# its other verdicts.
for i_, r_ in enumerate(rows):
    if r_['holding_hand_wrong'] and not any(0 <= j_ < len(rows) and rows[j_]['holding_hand_wrong'] for j_ in (i_ - 1, i_ + 1)):
        r_['holding_hand_wrong'] = False
        r_['holding_hand_alone'] = True
        if not r_['hand_height_bad']:
            r_['status'] = r_['status_before_hand']
# ---- 持武器手時段表（使用者 2026-11-19、協調者）：每檢查格的原片持武器手（右／左／雙手／判不出）平滑成時段：
# 判不出的格取 3 格內最近的判斷，5 格多數決，不到 3 格的時段併入前一段。原片單手、遊戲掛的是另一隻手的時段（2 格以上有判斷）
# 判整支不過；判不出的時段只記下。
def _hs_lab(r_):
    h_ = r_['holding_hands_source']
    return None if not h_ else ('both' if len(h_) == 2 else h_[0])
_hs_raw = [_hs_lab(r_) for r_ in rows]
_hs_fill = []
for i_, l_ in enumerate(_hs_raw):
    if l_ is None:
        near_ = [(abs(j_ - i_), _hs_raw[j_]) for j_ in range(max(0, i_ - 3), min(len(rows), i_ + 4)) if _hs_raw[j_] is not None]
        l_ = min(near_)[1] if near_ else '?'
    _hs_fill.append(l_)
_hs_mode = []
for i_ in range(len(_hs_fill)):
    w_ = [x_ for x_ in _hs_fill[max(0, i_ - 2):i_ + 3] if x_ != '?']
    _hs_mode.append(max(set(w_), key=lambda x_: (w_.count(x_), x_ == _hs_fill[i_])) if w_ else '?')
_hs_runs = []
for i_, l_ in enumerate(_hs_mode):
    if _hs_runs and _hs_runs[-1][0] == l_:
        _hs_runs[-1][2] = i_
    else:
        _hs_runs.append([l_, i_, i_])
_hs_merged = []
for run_ in _hs_runs:
    if _hs_merged and run_[2] - run_[1] + 1 < 3:
        _hs_merged[-1][2] = run_[2]
    elif _hs_merged and _hs_merged[-1][0] == run_[0]:
        _hs_merged[-1][2] = run_[2]
    else:
        _hs_merged.append(list(run_))
# 雙手時段的左手要握在刀柄上（協調者 2026-11-19）：時段表判「雙手」的格，遊戲左掌離柄超過 --left-hilt 刀長，相鄰的檢查格也超過，
# 該格判失敗；單獨一格只記下。
_both_ = set()
for l_, i0_, i1_ in _hs_merged:
    if l_ == 'both':
        _both_.update(range(i0_, i1_ + 1))
_lf_ = [i_ in _both_ and rows[i_]['left_hilt_off'] is not None and rows[i_]['left_hilt_off'] > a.left_hilt for i_ in range(len(rows))]
if ARM_POSE_L:
    _lf_ = [False] * len(rows)
for i_, r_ in enumerate(rows):
    r_['left_off_hilt'] = bool(_lf_[i_] and any(0 <= j_ < len(rows) and _lf_[j_] for j_ in (i_ - 1, i_ + 1)))
    if r_['left_off_hilt']:
        r_['status'] = 'fail'
    elif _lf_[i_]:
        r_['left_off_hilt_alone'] = True
hand_segments, hand_mismatch = [], []
_hs_zh = {'r': '右手', 'l': '左手', 'both': '雙手', '?': '判不出'}
for l_, i0_, i1_ in _hs_merged:
    seg_ = rows[i0_:i1_ + 1]
    measured_ = sum(1 for x_ in _hs_raw[i0_:i1_ + 1] if x_ is not None)
    games_ = [g_ for r_ in seg_ for g_ in (r_['holding_hands_game'] or [])]
    game_ = max(set(games_), key=games_.count) if games_ else None
    item_ = {'from': seg_[0]['clip_frame'], 'to': seg_[-1]['clip_frame'], 'source': l_, 'game': game_, 'measured_rows': measured_, 'rows': len(seg_)}
    hand_segments.append(item_)
    if l_ in ('r', 'l') and game_ and game_ != l_ and measured_ >= 2:
        hand_mismatch.append(item_)
# ---- 身體姿勢比對 (巡檢 / 弓 session 2026-11-18, 本多 Critical「這幀武器對了 動作錯誤」: the blade within 0.1 degrees,
# the body a deep side lunge in the video and square to the camera, hands at the chest, in the game). Per checked frame,
# 身體姿勢 (使用者 2026-11-18 退件本多 Critical「這幀武器對了 動作錯誤」): the source's body against the game's, each
# checked frame past the start blend. Two checked frames in a row body_bad fail the clip.
# What judges (--body-pic, 0.45): the source picture's own 2D joints (SAM-3D-Body on the 30 fps frame with FlowHMR's box and
# camera, scripts/flowhmr_sam2d.py, cached in target/flowhmr/sam2d/) against the game's bones projected by the diag camera.
# Each limb (upper arm, forearm, thigh, shin) as its picture vector over its longest in the clip on that side (a chibi's
# short arm against the person's; a limb turned to the lens shortens on its own picture), the shoulder and hip lines over
# the torso's longest; source against game, the length of the difference: 0 the same, 0.45 about a quarter turn of a
# full-length limb or the same direction at half length, 2 opposite.
#   Why the picture: FlowHMR's 3D joints follow the person but guess the depth of a forearm that points at the lens, and the
#   game's hands are put on the weapon after it; against FlowHMR every supporting arm read wrong (雜賀 Idle / Aim*), and
#   its joints projected through the prop track's camera sit 50-125 px off. SAM-3D-Body's joints sit on the picture.
#   Why 0.45: 本多 Critical's front forearm reaches out along the spear on the source and folds to the chest in the game,
#   0.5-0.9 over frames 33-60 and at 6, the frame the user sent back (the other limbs 0.03-0.31); its elbow angle is the
#   same in 3D (133° against 135°) and the weapon's direction in the torso frame 7° off, so nothing 3D sees it.
#   The same reading finds a supporting hand that hangs off a two-hand grip (佐佐木 Idle, 淺井 Attack2: the source's two
#   hands on the hilt, the game's left hand at the belt) and a gun held at the chest where the source's hangs at the hip.
# Reference only, in the rows (FlowHMR 3D): body (hands apart over the arms, stride over the legs, elbow/shoulder/hip/knee
# angles, the facing ratio), body_dir_deg (each limb's 3D direction in its camera frame), body_plane (its picture-plane
# part), body_ref_over (what --body-hands/-stride/-angle/-plane would have flagged).
SRC_J = {'pelvis': 0, 'hip_l': 1, 'hip_r': 2, 'knee_l': 4, 'knee_r': 5, 'ankle_l': 7, 'ankle_r': 8, 'neck': 12, 'head': 15,
         'sh_l': 16, 'sh_r': 17, 'el_l': 18, 'el_r': 19, 'wr_l': 20, 'wr_r': 21}
GAME_B = {'pelvis': 'pelvis', 'hip_l': 'thigh_l', 'hip_r': 'thigh_r', 'knee_l': 'calf_l', 'knee_r': 'calf_r', 'ankle_l': 'foot_l',
          'ankle_r': 'foot_r', 'neck': 'neck_01', 'head': 'head', 'sh_l': 'upperarm_l', 'sh_r': 'upperarm_r', 'el_l': 'lowerarm_l',
          'el_r': 'lowerarm_r', 'wr_l': 'hand_l', 'wr_r': 'hand_r'}


def _swap(name):
    return name[:-2] + ('_r' if name.endswith('_l') else '_l') if name[-2:] in ('_l', '_r') else name


def src_body(k):
    # FlowHMR's joints, keyed by the game's side (a mirrored source's left is the game's right): 3D and on the picture.
    if FJ is None or TRACK_CAM is None or FK is None:
        return None
    ti = round(source_frame30(k))
    if ti >= len(FJ):
        return None
    yaw, pitch, cx, cy, cz = TRACK_CAM
    c_, s_, cp_, sp_ = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
    r_ = (np.array([[1, 0, 0], [0, cp_, -sp_], [0, sp_, cp_]]) @ np.array([[-1, 0, 0], [0, -1, 0], [0, 0, 1]], float)
          @ np.array([[c_, 0, s_], [0, 1, 0], [-s_, 0, c_]]))
    j3, j2 = {}, {}
    for name, idx in SRC_J.items():
        key = _swap(name) if mirror else name
        p3 = np.asarray(FJ[ti, idx], np.float64)
        x_ = (p3 - np.array([cx, cy, cz])) @ r_.T
        if x_[2] <= 0:
            return None
        uv = x_[:2] / x_[2] * np.array([FK[0, 0], FK[1, 1]]) + np.array([FK[0, 2], FK[1, 2]])
        j3[key] = p3
        j2[key] = np.array([source[0].shape[1] - uv[0], uv[1]]) if mirror else uv
    j3['_fwd'] = r_[2]
    # The camera's right, up and view directions in FlowHMR's frame (the picture's x right, y down); a mirrored source's
    # right is the picture's left.
    j3['_cam'] = np.stack([-r_[0] if mirror else r_[0], -r_[1], r_[2]])
    return j3, j2


def game_body(k):
    bn = armed[str(k)].get('bones') or {}
    if not all(b in bn for b in GAME_B.values()):
        return None
    j3, j2 = {}, {}
    for name, b in GAME_B.items():
        j3[name] = np.asarray(bn[b]['p'], np.float64)
        q = project(bn[b]['p'])
        if q is None:
            return None
        j2[name] = np.asarray(q, np.float64)
    j3['_fwd'] = np.asarray(cam['x'], np.float64)
    j3['_cam'] = np.stack([np.asarray(cam['y'], np.float64), np.asarray(cam['z'], np.float64), np.asarray(cam['x'], np.float64)])
    return j3, j2


def _ang(u, v):
    nu, nv = np.linalg.norm(u), np.linalg.norm(v)
    if nu < 1e-9 or nv < 1e-9:
        return None
    return math.degrees(math.acos(max(-1.0, min(1.0, float(np.dot(u, v) / (nu * nv))))))


def body_metrics(j3, j2):
    # Proportion-free (本多 Critical calibration, B 2026-11-18): over the body's height a chibi hero's short legs and big head
    # read the hands 0.80 apart against the video's 0.83 where the hero's were half as far. So: facing as the picture's
    # width over the 3D width (|cos| of the turn from the camera, 1 square on, 0 side-on), the hands apart over the
    # two arms' length, the stride over the two legs' length.
    L = lambda a_, b_: float(np.linalg.norm(j3[a_] - j3[b_]))
    arms = L('sh_l', 'el_l') + L('el_l', 'wr_l') + L('sh_r', 'el_r') + L('el_r', 'wr_r')
    legs = L('hip_l', 'knee_l') + L('knee_l', 'ankle_l') + L('hip_r', 'knee_r') + L('knee_r', 'ankle_r')
    if arms < 1e-6 or legs < 1e-6 or L('sh_l', 'sh_r') < 1e-6 or L('hip_l', 'hip_r') < 1e-6:
        return None
    # Facing: how much of the shoulder (hip) line lies across the camera, sqrt(1 - (line . view)^2) in 3D with each
    # camera's own view direction (1 square on, 0 side-on); the picture's width over the height saturated at 1.
    fwd = j3['_fwd'] / (np.linalg.norm(j3['_fwd']) or 1.0)
    def face(a_, b_):
        u = (j3[a_] - j3[b_]) / L(a_, b_)
        return math.sqrt(max(0.0, 1.0 - float(np.dot(u, fwd)) ** 2))
    down = j3['pelvis'] - j3['neck']
    out = {'shoulder_w': face('sh_l', 'sh_r'), 'hip_w': face('hip_l', 'hip_r'), 'hands': L('wr_l', 'wr_r') / arms, 'stride': L('ankle_l', 'ankle_r') / legs}
    for s_ in ('l', 'r'):
        out['elbow_' + s_] = _ang(j3['sh_' + s_] - j3['el_' + s_], j3['wr_' + s_] - j3['el_' + s_])
        out['shoulder_' + s_] = _ang(j3['el_' + s_] - j3['sh_' + s_], down)
        out['hip_' + s_] = _ang(j3['knee_' + s_] - j3['hip_' + s_], down)
        out['knee_' + s_] = _ang(j3['hip_' + s_] - j3['knee_' + s_], j3['ankle_' + s_] - j3['knee_' + s_])
    # Each limb's direction in its own camera's right/up/view frame (unit vectors; compared as the angle between them).
    out['_dirs'] = {}
    for nm_, (a_, b_) in BODY_SEGS.items():
        v_ = j3[b_] - j3[a_]
        nv_ = np.linalg.norm(v_)
        out['_dirs'][nm_] = None if nv_ < 1e-9 else j3['_cam'] @ (v_ / nv_)
    return out


BODY_SEGS = {'upperarm_l': ('sh_l', 'el_l'), 'forearm_l': ('el_l', 'wr_l'), 'upperarm_r': ('sh_r', 'el_r'), 'forearm_r': ('el_r', 'wr_r'),
             'thigh_l': ('hip_l', 'knee_l'), 'shin_l': ('knee_l', 'ankle_l'), 'thigh_r': ('hip_r', 'knee_r'), 'shin_r': ('knee_r', 'ankle_r'),
             'shoulders': ('sh_l', 'sh_r'), 'hips': ('hip_l', 'hip_r')}
# The facing ratio (shoulder_w, hip_w) is kept for reference only: sin of the turn from the camera, it reads 伊達 Move's
# 14° against 4° near side-on as 0.24 against 0.07. The shoulder and hip lines' directions in BODY_SEGS judge the facing.
BODY_RATIO = {'hands': a.body_hands, 'stride': a.body_stride}
BODY_ANGLES = ('elbow_l', 'elbow_r', 'shoulder_l', 'shoulder_r', 'hip_l', 'hip_r', 'knee_l', 'knee_r')
# The source picture's own 2D joints (SAM-3D-Body, scripts/flowhmr_sam2d.py, cached per clip) against the game's bones on
# its picture: what judges the frame. FlowHMR's 3D joints above are kept for reference.
import subprocess
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import flowhmr_sam2d
_sam_frames = sorted({round(source_frame30(r_['clip_frame'])) for r_ in rows})
SAM2D = flowhmr_sam2d.load(a.name)
if any(str(t_) not in SAM2D for t_ in _sam_frames) and not a.no_sam2d:
    subprocess.run([sys.executable, '-I', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'flowhmr_sam2d.py'), '--name', a.name,
                    '--frames', ','.join(str(t_) for t_ in _sam_frames)], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    SAM2D = flowhmr_sam2d.load(a.name)


def src_pic(k):
    p_ = SAM2D.get(str(round(source_frame30(k))))
    if not p_:
        return None
    w_ = source[0].shape[1]
    # A mirrored source: the picture flipped, the person's left is the game's right.
    return {(_swap(n_) if mirror else n_): np.array([w_ - v_[0], v_[1]] if mirror else v_, np.float64) for n_, v_ in p_.items()}


_pic = {}
for r_ in rows:
    k_ = r_['clip_frame']
    gb_ = game_body(k_)
    sp_ = src_pic(k_)
    if gb_ and sp_ and all(n_ in sp_ for ab_ in BODY_SEGS.values() for n_ in ab_):
        _pic[k_] = ({nm_: sp_[b_] - sp_[a_] for nm_, (a_, b_) in BODY_SEGS.items()},
                    {nm_: gb_[1][b_] - gb_[1][a_] for nm_, (a_, b_) in BODY_SEGS.items()})
# Each limb over its longest on that side's picture in the clip (a chibi hero's short arm against the person's long one;
# a limb that turns toward the lens shortens on its own picture).
# The shoulder and hip lines over the torso's longest instead (neck to the hips' middle): side-on they are a few pixels long
# and their own longest made noise of them (佐佐木 Move walking side-on: the hips at 0.97).
_torso = {}
for k_ in _pic:
    sp_, gb_ = src_pic(k_), game_body(k_)
    for side_, q_ in ((0, sp_), (1, gb_[1])):
        _torso.setdefault(side_, []).append(float(np.linalg.norm(q_['neck'] - (q_['hip_l'] + q_['hip_r']) / 2)))
# A limb's full length is its longest in the clip on either side of the body (2026-11-18 弓 session, 佐佐木 Idle one-hand
# 21/21 on forearm_l alone: the left forearm points at the lens the whole clip, 16 px at most in the video and 13 in the
# game against 98 and 51 for the right, so over its own longest a few pixels' wobble read 1.2-1.4).
_full = {}
for side_ in (0, 1):
    for nm_ in BODY_SEGS:
        if nm_ in ('shoulders', 'hips'):
            _full[side_, nm_] = max(_torso.get(side_) or [0.0])
            continue
        _pair = (nm_, nm_[:-1] + ('r' if nm_.endswith('l') else 'l'))
        _full[side_, nm_] = max([float(np.linalg.norm(v_[side_][x_])) for v_ in _pic.values() for x_ in _pair] or [0.0])
# Pointing at the lens on both pictures (under BODY_SHORT of its full length in the video and in the game), a limb's picture
# direction is noise and it is not judged that frame (body_short); one short and the other not is still a difference.
BODY_SHORT = 0.35


def body_arm_unmeasured(k):
    # The source arms whose SAM-3D-Body joints the gloves cannot vouch for (see the call below): a glove clip only.
    if not GLOVED_CLIP or FB is None:
        return []
    p_ = src_pic(k)
    if not p_:
        return []
    ti_ = min(len(FB) - 1, round(source_frame30(k)))
    bh_ = float(FB[ti_][3] - FB[ti_][1]) * (source[0].shape[0] / _flow30_h if _flow30_h else 1.0)
    hsv = cv2.cvtColor(source[source_index(k)], cv2.COLOR_BGR2HSV)
    h_, s_, v_ = hsv[..., 0].astype(np.int16), hsv[..., 1], hsv[..., 2]
    # Brighter than glove_hold's ranges (V 110 up): 服部's navy suit reads blue at V about 53 and its blobs by the neck
    # stood in for a hidden glove; the gloves themselves sit at V 200 and up.
    masks = {'r': ((h_ <= 8) | (h_ >= 172)) & (s_ >= 150) & (v_ >= 110), 'l': (h_ >= 100) & (h_ <= 128) & (s_ >= 130) & (v_ >= 110)}
    out = []
    for side_, m_ in masks.items():
        # The person's own side: a mirrored source wears the red glove on the game's left.
        ps_ = (_swap('wr_' + side_) if mirror else 'wr_' + side_)
        if ps_ not in p_:
            continue
        seen_ = m_.sum() >= 0.0015 * bh_ * bh_
        far_ = False
        if seen_:
            n_, lab_, st_, c_ = cv2.connectedComponentsWithStats(m_.astype(np.uint8), 8)
            g_ = np.asarray(c_[1 + int(np.argmax(st_[1:, cv2.CC_STAT_AREA]))], np.float64)
            far_ = float(np.linalg.norm(g_ - p_[ps_])) > 0.2 * bh_
        if not seen_ or far_:
            gs_ = ps_[-1]
            out += ['upperarm_' + gs_, 'forearm_' + gs_, 'elbow_' + gs_]
    return out


for r_ in rows:
    k_ = r_['clip_frame']
    sb_, gb_ = src_body(k_), game_body(k_)
    ms_ = body_metrics(*sb_) if sb_ else None
    mg_ = body_metrics(*gb_) if gb_ else None
    r_['body'] = None
    r_['body_bad'] = False
    r_['body_pic'] = None
    if ms_ and mg_:
        over = [m_ for m_, lim_ in BODY_RATIO.items() if abs(mg_[m_] - ms_[m_]) > lim_]
        ang_over = [m_ for m_ in BODY_ANGLES if ms_[m_] is not None and mg_[m_] is not None and abs(mg_[m_] - ms_[m_]) > a.body_angle]
        dirs_, plane_ = {}, {}
        for nm_ in BODY_SEGS:
            u_, v_ = ms_['_dirs'][nm_], mg_['_dirs'][nm_]
            dirs_[nm_] = None if u_ is None or v_ is None else math.degrees(math.acos(max(-1.0, min(1.0, float(np.dot(u_, v_))))))
            plane_[nm_] = None if u_ is None or v_ is None else float(np.linalg.norm(u_[:2] - v_[:2]))
        r_['body_plane'] = {nm_: None if d_ is None else round(d_, 3) for nm_, d_ in plane_.items()}
        r_['body'] = {m_: [None if ms_[m_] is None else round(ms_[m_], 3), None if mg_[m_] is None else round(mg_[m_], 3)] for m_ in ms_ if m_ != '_dirs'}
        r_['body_dir_deg'] = {nm_: None if d_ is None else round(d_, 1) for nm_, d_ in dirs_.items()}
        r_['body_ref_over'] = over + (ang_over if len(ang_over) >= a.body_angles_min else []) +             ['plane:' + nm_ for nm_, d_ in plane_.items() if d_ is not None and d_ > a.body_plane]
    if k_ in _pic:
        pic_ = {}
        for nm_ in BODY_SEGS:
            fs_, fg_ = _full[0, nm_], _full[1, nm_]
            if fs_ < 1e-6 or fg_ < 1e-6:
                continue
            vs_, vg_ = _pic[k_][0][nm_] / fs_, _pic[k_][1][nm_] / fg_
            if nm_ not in ('shoulders', 'hips') and np.linalg.norm(vs_) < BODY_SHORT and np.linalg.norm(vg_) < BODY_SHORT:
                r_.setdefault('body_short', []).append(nm_)
                continue
            pic_[nm_] = float(np.linalg.norm(vs_ - vg_))
        r_['body_pic'] = {nm_: round(d_, 3) for nm_, d_ in pic_.items()}
        r_['body_pic_len'] = {nm_: [round(float(np.linalg.norm(_pic[k_][0][nm_])), 1), round(float(np.linalg.norm(_pic[k_][1][nm_])), 1)] for nm_ in pic_}
        r_['body_over'] = [nm_ for nm_, d_ in pic_.items() if d_ > a.body_pic]
        # The torso's lean on each picture (hips' middle to neck, degrees off the picture's up, + to the picture's right)
        # and each elbow's angle on the picture (長槍 session 2026-11-18, 本多 Attack: the person upright with the front arm
        # straight, the hero bent forward with it folded; no limb's direction alone was over 0.45).
        _sq, _gq = src_pic(k_), game_body(k_)[1]
        def _lean(q_):
            v_ = q_['neck'] - (q_['hip_l'] + q_['hip_r']) / 2
            return math.degrees(math.atan2(float(v_[0]), -float(v_[1])))
        r_['body_lean_deg'] = [round(_lean(_sq), 1), round(_lean(_gq), 1)]
        r_['body_elbow_pic_deg'] = {s_: [None if (x_ := _ang(q_['sh_' + s_] - q_['el_' + s_], q_['wr_' + s_] - q_['el_' + s_])) is None else round(x_, 1)
                                         for q_ in (_sq, _gq)] for s_ in ('l', 'r')}
        # The elbow judges where the arm lies across the picture on both sides (upper arm and forearm 70% of their full
        # length at least): there the picture's angle is the arm's own. 32°: 本多 Attack's front arm 35-62° (18-21, 33-36)
        # against 25-28° in the lunge; over the 79 clips with a body every other clip it flags already fails the body, and
        # 雜賀 Hit's left arm, accepted, reads 31° at most.
        for s_ in ('l', 'r'):
            _ea = r_['body_elbow_pic_deg'][s_]
            _ua, _fa = 'upperarm_' + s_, 'forearm_' + s_
            if None in _ea or min(_full[0, _ua], _full[1, _ua], _full[0, _fa], _full[1, _fa]) < 1e-6:
                continue
            _lf = min(float(np.linalg.norm(_pic[k_][x_][_ua])) / _full[x_, _ua] for x_ in (0, 1))
            _lf = min(_lf, min(float(np.linalg.norm(_pic[k_][x_][_fa])) / _full[x_, _fa] for x_ in (0, 1)))
            if _lf >= 0.7 and abs(_ea[0] - _ea[1]) > a.body_elbow:
                r_['body_over'].append('elbow_' + s_)
        # 合成放箭後不比對 (弓 session 2026-11-18, 玉子 Attack 33/36: the string arm opened by the synthesized release
        # against the video's arm still at the cheek, a difference made on purpose): past release_after the string hand's
        # arm (the hand the bow does not hang on) is left out; the rest of the body is still judged.
        if RELEASE_AFTER is not None and source_frame30(k_) > RELEASE_AFTER:
            _bh = next((h_ for h_ in ((armed.get(str(k_)) or {}).get('bones') or {}) if h_ in ('hand_r', 'hand_l')), None)
            if _bh:
                _ss = 'r' if _bh == 'hand_l' else 'l'
                r_['body_release_skipped'] = ['upperarm_' + _ss, 'forearm_' + _ss, 'elbow_' + _ss]
                r_['body_over'] = [nm_ for nm_ in r_['body_over'] if nm_ not in r_['body_release_skipped']]
        # 被擋住的手臂記未量測（協調者 2026-11-22，服部 AttackJ8G 第 15、18 格：左手擺在身後被身體擋住，SAM-3D-Body
        # 把看不到的左腕猜到前面右拳旁，左前臂判成不符）。只在手套片（GLOVED_CLIP）用手套核對原片那一側的手臂：
        # 該側手套在畫面上找不到（被擋），或找到了但離 SAM 的同側手腕超過 0.2 個人物框高（SAM 猜錯），那一格那一側的
        # 上臂、前臂、手肘不判，記在 body_unmeasured。遊戲端照判；其他部位、另一隻手照原門檻判。
        _unm = body_arm_unmeasured(k_)
        if _unm:
            r_['body_unmeasured'] = _unm
            r_['body_over'] = [nm_ for nm_ in r_['body_over'] if nm_ not in _unm]
        if ARM_POSE_L:
            r_['body_arm_pose_skipped'] = ['upperarm_l', 'forearm_l', 'elbow_l']
            r_['body_over'] = [nm_ for nm_ in r_['body_over'] if nm_ not in r_['body_arm_pose_skipped']]
        # The weapon arm turned up off the floor by the bake over the WEAPON_FLOOR span (B 2026-11-29): its upper arm,
        # forearm, elbow, hand height and the hands' spacing not compared with the video there (flowhmr_body_check.py too).
        if FLOOR_BODY and FLOOR_BODY['from'] <= k_ / fps <= FLOOR_BODY['to']:
            r_['body_floor_skipped'] = sorted({x_.format(s_) for s_ in (('l', 'r') if FLOOR_BODY['side'] == 'both' else (FLOOR_BODY['side'],))
                                               for x_ in ('upperarm_{0}', 'forearm_{0}', 'elbow_{0}', 'hand_height_{0}', 'hands_apart')})
            r_['body_over'] = [nm_ for nm_ in r_['body_over'] if nm_ not in r_['body_floor_skipped']]
        r_['body_bad'] = bool(k_ >= BODY_BLEND_OUT and (SETTLE_FROM is None or k_ < SETTLE_FROM) and r_['body_over'])
fails = [r for r in rows if r['status'] == 'fail']
unsure = [r for r in rows if r['status'] in ('ambiguous', 'partial', 'view_sensitive', 'no_source_line', 'interp_check', 'end_on_unverified', 'blend_check', 'glove_check', 'settle_check')]
def contour_fit(k):
    # 和原片輪廓的貼合度（巡檢 2026-11-30，weapon-in-mocap.md 2.7）: the game weapon's turn as the render has it (its mesh
    # axes), read in the hero's own frame (a blade: the heading frame, right made level and up; else the torso frame, as
    # flowhmr_ue_retarget.py weapon_aim places it), put on FlowHMR's body at that capture frame, drawn with the mesh fit's
    # mesh at the fit's grip point (flowhmr_weapon6d.py) and projected with the video's own fitted camera: the silhouette
    # against the painted prop on the 30 fps picture. The two renders' cameras differ, this one does not. Needs a mesh-fit
    # reference track (<key>.6d.json); listed, not judged. Returns (IoU, tip error as % of the weapon's picture length).
    if C6 is None or mirror:
        return None
    rec = armed.get(str(k)) or {}
    ax = rec.get('axes')
    bn = rec.get('bones') or {}
    if not ax or not all(b_ in bn for b_ in ('upperarm_r', 'upperarm_l', 'neck_01', 'pelvis')):
        return None
    ti = round(source_frame30(k))
    rows6 = C6['rows']
    if ti >= len(rows6) or ti >= len(FJ) or not rows6[ti].get('t6d'):
        return None
    # The mesh fit lost the prop (weapon-in-mocap.md 2.7 第十段, 伊達 Attack3KW5 #l from capture 25: the gun swung across the
    # thigh, the fit went 1.6 m toward the lens and carried that on for 50 frames, IoU 0.04): its grip far from the holding
    # wrist and its own silhouette not on the paint. No reference there; the frame is listed, not scored.
    _w6 = FJ[ti][20 if C6.get('grip_hand') == 'l' else 21]
    if (np.linalg.norm(np.asarray(rows6[ti]['t6d'], np.float64) - _w6) > CONTOUR_LOST_M
            and (rows6[ti].get('iou') or 0.0) < CONTOUR_LOST_IOU):
        CONTOUR_LOST.append(k)
        return None
    P_ = lambda b_: np.asarray(bn[b_]['p'], np.float64)
    J_ = FJ[ti]
    if C6['kind'] == 'blade':
        rg = P_('upperarm_r') - P_('upperarm_l')
        rg = np.array([rg[0], rg[1], 0.0]) / max(1e-9, float(np.hypot(rg[0], rg[1])))
        ug = np.array([0.0, 0.0, 1.0])
        rf = J_[17] - J_[16]
        rf = np.array([rf[0], 0.0, rf[2]]) / max(1e-9, float(np.hypot(rf[0], rf[2])))
        uf = np.array([0.0, 1.0, 0.0])
    else:
        rg = P_('upperarm_r') - P_('upperarm_l')
        rg /= np.linalg.norm(rg)
        ug = P_('neck_01') - P_('pelvis')
        ug -= rg * (ug @ rg)
        ug /= np.linalg.norm(ug)
        rf = J_[17] - J_[16]
        rf = rf / np.linalg.norm(rf)
        uf = J_[12] - J_[0]
        uf = uf - rf * (uf @ rf)
        uf /= np.linalg.norm(uf)
    fg = np.cross(rg, ug)            # UE is left-handed: right x up is the front
    ff = -np.cross(rf, uf)           # FlowHMR (SMPL) is right-handed
    to_f = lambda v: float(v @ rg) * rf + float(v @ ug) * uf + float(v @ fg) * ff
    X = to_f(np.asarray(ax['x'], np.float64))
    Z = to_f(np.asarray(ax['z'], np.float64))
    X /= np.linalg.norm(X)
    Z -= X * (Z @ X)
    Z /= np.linalg.norm(Z)
    R = np.stack([X, np.cross(Z, X), Z], 1)
    t = np.asarray(rows6[ti]['t6d'], np.float64)
    cap = cv2.VideoCapture(_flow30)
    cap.set(cv2.CAP_PROP_POS_FRAMES, ti)
    ok, img = cap.read()
    cap.release()
    if not ok:
        return None
    yaw, pitch, cx, cy, cz = C6['camera']
    c_, s_, cp_, sp_ = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
    CR = (np.array([[1, 0, 0], [0, cp_, -sp_], [0, sp_, cp_]]) @ np.array([[-1, 0, 0], [0, -1, 0], [0, 0, 1]], float)
          @ np.array([[c_, 0, s_], [0, 1, 0], [-s_, 0, c_]]))
    CC = np.array([cx, cy, cz])

    def proj(Xw):
        x_ = (np.asarray(Xw) - CC) @ CR.T
        return x_[..., :2] / x_[..., 2:3] * np.array([FK[0, 0], FK[1, 1]]) + np.array([FK[0, 2], FK[1, 2]])
    uv = proj(C6['tri'].reshape(-1, 3) @ R.T + t).reshape(-1, 3, 2)
    sil = np.zeros(img.shape[:2], np.uint8)
    cv2.fillPoly(sil, [np.round(q * 8).astype(np.int32) for q in uv], 1, shift=3)
    # The tip colour only where it touches the shaft's paint (伊達's pistol tip range takes the red glove too).
    shaft_ = (range_mask(img, SHAFT) > 0).astype(np.uint8)
    near_ = cv2.dilate(shaft_, np.ones((15, 15), np.uint8)) > 0
    tipm_ = ((range_mask(img, TIP) > 0) & near_) if TIP else np.zeros(img.shape[:2], bool)
    pm = (shaft_.astype(bool) | tipm_).astype(np.uint8)
    g_ = proj(t[None])[0]
    # The game blade's tip direction through the video's camera (img_deg's sense: counter-clockwise from picture right).
    _a0, _a1 = proj(np.stack([t, R @ C6['tip'] + t]))
    if float(np.linalg.norm(_a1 - _a0)) > 1e-3:
        VIDEO_CAM_DEG[k] = math.degrees(math.atan2(-(_a1[1] - _a0[1]), _a1[0] - _a0[0]))
    reach = 0.45 * C6['stat'] * FK[0, 0] / max(1e-3, float(((t - CC) @ CR.T)[2]))
    yy, xx = np.mgrid[0:img.shape[0], 0:img.shape[1]]
    win = np.hypot(xx - g_[0], yy - g_[1]) < reach
    ker = np.ones((5, 5), np.uint8)
    sb, pb = cv2.dilate(sil, ker) > 0, (cv2.dilate(pm, ker) > 0) & win
    uni = int((sb | pb).sum())
    iou = round(float((sb & pb).sum() / uni), 3) if uni else None
    tip = None
    if TIP:
        tm = tipm_ & win
        if tm.sum() >= 15:
            ty, tx = np.nonzero(tm)
            j_ = np.argmax(np.hypot(tx - g_[0], ty - g_[1]))
            a0, a1 = proj(np.stack([t, R @ C6['tip'] + t]))
            tip = round(100.0 * float(np.hypot(a1[0] - tx[j_], a1[1] - ty[j_])) / max(1.0, float(np.linalg.norm(a1 - a0))), 2)
    if CONTOUR_DEBUG is not None and k in CONTOUR_DEBUG:
        dbg = img.copy()
        dbg[pb] = (0, 200, 0)
        dbg[sb] = (0, 0, 255)
        dbg[sb & pb] = (0, 255, 255)
        cv2.imwrite(os.path.join(a.out, f'contour_{k:03d}.png'), dbg)
    return iou, tip


C6 = None
CONTOUR_LOST, CONTOUR_LOST_M, CONTOUR_LOST_IOU = [], 0.5, 0.15
try:
    _p6 = track_path if (a.prop_track != 'auto' or _use6) else (_auto6 if os.path.isfile(_auto6) else None)
    _t6 = json.load(open(_p6, encoding='utf-8')) if _p6 and os.path.isfile(_p6) else None
    if _t6 and _t6.get('method') == 'weapon6d' and FJ is not None and FK is not None:
        _w6 = _t6['weapon6d']
        _m6 = np.load(os.path.join(os.path.dirname(_p6), 'weapon6d_mesh', _w6['mesh']))
        _V6 = _m6['v'].astype(np.float64)
        _Vm6 = (_V6 - np.array(_w6['grip'])) * np.array(_w6['scale']) * _w6['unit_m']
        C6 = {'rows': _t6['rows'], 'kind': _t6['kind'], 'camera': _t6['camera'], 'tri': _Vm6[_m6['f']], 'grip_hand': _t6.get('grip_hand'),
              'tip': _Vm6[np.argmax(_V6[:, 0])], 'stat': _w6['unit_m'] * 100.0}
except Exception as e_:
    print(f'contour fit: no mesh fit reference ({e_})')


CONTOUR_DEBUG = None if not os.environ.get('OM_CONTOUR_DEBUG') else {int(x) for x in os.environ['OM_CONTOUR_DEBUG'].split(',')}
for r_ in rows:
    try:
        _cf_ = contour_fit(r_['clip_frame'])
    except Exception as e_:
        _cf_ = None
        print(f"contour fit frame {r_['clip_frame']}: {e_}")
    r_['contour_iou'], r_['contour_tip_err_pct'] = _cf_ if _cf_ else (None, None)
# Depth by the video's camera (B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第十二段: 伊達 Critical3A 18 and 21, the line
# and the fit agreed on the picture, the line's guessed depth put the diag camera's angle 16-41 degrees off): a mesh-fit
# blade's frame off the video on the diag camera passes when the game blade through the video's camera lies within --limit
# of the line track's direction on the video. Listed as video_cam_pass_frames.
VIDEO_CAM_PASS = []
if GAME6D and VIDEO_CAM_DEG:
    try:
        _vl_ = json.load(open(os.path.join(os.path.dirname(track_path), OUT_NAME + '.json'), encoding='utf-8'))['rows']
        for r_ in rows:
            k_ = r_['clip_frame']
            ti_ = round(source_frame30(k_))
            if r_['status'] != 'fail' or k_ not in VIDEO_CAM_DEG or ti_ >= len(_vl_) or _vl_[ti_].get('img_deg') is None:
                continue
            d_ = abs((VIDEO_CAM_DEG[k_] - _vl_[ti_]['img_deg'] + 180.0) % 360.0 - 180.0)
            r_['video_cam_diff_deg'] = round(d_, 1)
            if d_ <= a.limit:
                r_['status'] = 'pass_video_cam'
                VIDEO_CAM_PASS.append(k_)
    except Exception as e_:
        print(f'video camera re-check: skipped ({e_})')
    fails = [r for r in rows if r['status'] == 'fail']
# 手臂優先（巡檢 2026-12-02，weapon-in-mocap.md 第十四段補充；flowhmr_styles.lua ARM_PRIORITY → retarget 的 arm_priority）：手腕超限、
# 手臂照原片、刀跟手的格，主刀角度差只記錄（status arm_priority，原狀態記在 arm_priority_status），不算進分母、不算軟格；
# 這類格（retarget 標的 key，含過關的）不能超過全片 --arm-priority-max（60%）。副手、沒開的片不變。
ARM_PRIO = None
if not a.offhand:
    for _rd in ([os.path.join(os.environ['OM_TRIAL_DIR'], 'retargeted')] if os.environ.get('OM_TRIAL_DIR') else []) + [
            os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(frames_dir))), 'retargeted'), os.path.join(WORK, 'retargeted')]:
        try:
            _apj = json.load(open(os.path.join(_rd, f'{a.name}-{a.hero}.json'), encoding='utf-8'))
        except (OSError, ValueError):
            continue
        _ap = (_apj.get('arm_priority') or {}).get('weapon_aim')
        if _ap and _ap.get('keys'):
            ARM_PRIO = {'keys': set(int(k_) for k_ in _ap['keys']), 'contact_key': _ap.get('contact_key'), 'from': os.path.abspath(_rd)}
        break
if ARM_PRIO:
    _ok_st = ('pass', 'pass_view', 'end_on_pass', 'borrow_pass', 'pass_video_cam')
    for r_ in rows:
        if r_['clip_frame'] in ARM_PRIO['keys']:
            r_['arm_priority'] = True
            if r_['status'] not in _ok_st and r_['status'] not in ('weapon_dropped', 'weapon_floor', 'recoil'):
                r_['arm_priority_status'] = r_['status']
                r_['status'] = 'arm_priority'
    fails = [r for r in rows if r['status'] == 'fail']
    unsure = [r for r in unsure if r['status'] != 'arm_priority']
summary = {'clip': a.name, 'hero': a.hero, 'limit_deg': a.limit, 'checked': len(rows),
           **({'face_ramp_unturned': FACE_RAMP} if FACE_RAMP else {}),
           'passed': sum(1 for r in rows if r['status'] in ('pass', 'pass_view', 'end_on_pass', 'borrow_pass', 'pass_video_cam')),
           'video_cam_pass_frames': VIDEO_CAM_PASS,
           'end_on_frames': [r['clip_frame'] for r in rows if r['status'] == 'end_on_pass'],
           'passed_every_view': sum(1 for r in rows if r['status'] == 'pass'),
           'passed_at_view_frames': [r['clip_frame'] for r in rows if r['status'] == 'pass_view'],
           'failed_frames': [r['clip_frame'] for r in fails], 'recoil_frames': [r['clip_frame'] for r in rows if r['status'] == 'recoil'],
           'weapon_dropped_frames': [r['clip_frame'] for r in rows if r['status'] == 'weapon_dropped'], 'weapon_drop_at': DROP_AT,
           **({'weapon_floor': FLOOR, 'weapon_floor_frames': [r['clip_frame'] for r in rows if r.get('weapon_floor_low_cm') is not None],
               'weapon_floor_low_cm': min((r['weapon_floor_low_cm'] for r in rows if r.get('weapon_floor_low_cm') is not None), default=None)} if FLOOR else {}),
           'unsure_frames': [r['clip_frame'] for r in unsure],
           'wrist_over_frames': [r['clip_frame'] for r in rows if r['wrist_over']],
           'hand_height_frames': [r['clip_frame'] for r in rows if r['hand_height_bad']], 'hand_height_tol': a.hand_height, 'arm_raise_tol_deg': a.arm_raise, 'start_blend_frames': round(BLEND_OUT, 1), **({'start_blend_body_frames': round(BODY_BLEND_OUT, 1)} if BODY_BLEND_OUT != BLEND_OUT else {}), **({'settle_from_clip_frame': SETTLE_FROM} if SETTLE_FROM is not None else {}),
           'hand_height_checked': sum(1 for r in rows if r['hand_height_off'] is not None),
           'wrong_hand_frames': [r['clip_frame'] for r in rows if r['holding_hand_wrong']],
           'wrong_hand_alone_frames': [r['clip_frame'] for r in rows if r.get('holding_hand_alone')],
           'grip_hand_frames': {str(r['clip_frame']): ('?' if not r['holding_hands_source'] else ('both' if len(r['holding_hands_source']) == 2
                                else r['holding_hands_source'][0].upper())) for r in rows},
           'holding_hand_checked': sum(1 for r in rows if r['holding_hands_source'] is not None and r['holding_hands_game']),
           'wrist_limits_deg': {'bend': a.wrist_bend, 'twist': a.wrist_twist},
           'string_away_frames': [r['clip_frame'] for r in rows if r['string_away']],
           'string_to_chest_deg_max': max((r['string_to_chest_deg'] for r in rows if r['string_to_chest_deg'] is not None), default=None),
           'picture_disagreed_frames': [r['clip_frame'] for r in rows if r['picture_disagreed']],
           'tip_reversed_frames': [r['clip_frame'] for r in rows if r['tip_reversed']],
           'tip_uncertain_frames': [r['clip_frame'] for r in rows if r['tip_uncertain']],
           'track_flipped_source_rows': sorted(TRACK_FLIPPED),
           'tip_checked': sum(1 for r in rows if r['tip_diff_deg'] is not None),
           'max_diff_deg': max((r['diff_deg'] for r in rows if r['diff_deg'] is not None), default=None), 'mirror_source': mirror}
# The clip's verdict (玉子的標準 and 巡檢 2026-11-17): no failed frame, enough passes, and the soft passes (pass_view, or a
# source taken from the track because the picture disagreed) at most --soft-max of the frames, or a human looks first.
_cf = [r_['contour_iou'] for r_ in rows if r_.get('contour_iou') is not None]
_ct = [r_['contour_tip_err_pct'] for r_ in rows if r_.get('contour_tip_err_pct') is not None]
summary['contour_fit'] = {'median': round(float(np.median(_cf)), 3), 'p10': round(float(np.percentile(_cf, 10)), 3), 'frames': len(_cf),
                          'tip_err_pct_median': round(float(np.median(_ct)), 2) if _ct else None,
                          'tip_err_pct_max': round(float(np.max(_ct)), 2) if _ct else None,
                          'fit_lost_frames': CONTOUR_LOST,
                          'about': 'the game weapon turned as rendered, on the FlowHMR body at the mesh fit grip, through the video camera: '
                                   'IoU with the painted prop; tip error % of its picture length (listed, not judged)'} if _cf else None
# The line track and the mesh fit disagreeing where the video does not show the tip (B 2026-11-30, 巡檢, weapon-in-mocap.md
# 2.7 第十二段: 伊達 Critical3KY 21, the line read level to the left through the fast swing while the video and the fit
# had the blade up overhead): their directions on the picture more than LINE6D_DEG apart on a frame whose tip paint was
# not found (the line row's tip_how empty). Listed for a look on the side-by-side, not judged.
LINE6D_DEG = 20.0
try:
    _tp_ = track_path if track_path and os.path.isfile(track_path) else None
    _ld_ = os.path.dirname(_tp_) if _tp_ else os.path.join(WORK, 'prop')
    _lp_ = _tp_ if _tp_ and not _tp_.endswith('.6d.json') else os.path.join(_ld_, OUT_NAME + '.json')
    _sp_ = _tp_ if _tp_ and _tp_.endswith('.6d.json') else os.path.join(_ld_, OUT_NAME + '.6d.json')
    if not os.path.isfile(_sp_) and os.path.isfile(_auto6):
        _sp_ = _auto6
    _lr_ = json.load(open(_lp_, encoding='utf-8'))['rows'] if os.path.isfile(_lp_) else None
    _sr_ = json.load(open(_sp_, encoding='utf-8')) if os.path.isfile(_sp_) else None
    _sr_ = _sr_['rows'] if _sr_ and _sr_.get('method') == 'weapon6d' else None
    L6 = None
    if _lr_ and _sr_:
        L6 = {'limit_deg': LINE6D_DEG, 'frames': [],
              'about': 'line track vs mesh fit on the picture, more than limit_deg apart where the tip paint was not found; listed, not judged'}
        for r_ in rows:
            ti_ = round(source_frame30(r_['clip_frame']))
            if ti_ >= min(len(_lr_), len(_sr_)):
                continue
            la_, sa_ = _lr_[ti_].get('img_deg'), _sr_[ti_].get('img_deg')
            if la_ is None or sa_ is None:
                continue
            d_ = abs((la_ - sa_ + 180.0) % 360.0 - 180.0)
            r_['line_6d_diff_deg'] = round(d_, 1)
            if d_ > LINE6D_DEG and not _lr_[ti_].get('tip_how'):
                L6['frames'].append({'clip_frame': r_['clip_frame'], 'source_frame': ti_, 'line_deg': round(la_, 1),
                                     'six_deg': round(sa_, 1), 'diff_deg': round(d_, 1)})
    summary['line_6d_disagree'] = L6
except Exception as e_:
    print(f'line vs mesh fit: not compared ({e_})')
summary['hand_segments'] = hand_segments
summary['left_off_hilt_frames'] = [r_['clip_frame'] for r_ in rows if r_['left_off_hilt']]
summary['left_hilt_off_max'] = max((r_['left_hilt_off'] for r_ in rows if r_['left_hilt_off'] is not None), default=None)
summary['hand_segment_mismatch'] = hand_mismatch
soft = sorted(set(summary['passed_at_view_frames']) | set(summary['picture_disagreed_frames']) | set(summary['end_on_frames'])
              | set(summary['tip_uncertain_frames']))
reasons = []
if ARM_PRIO:
    _apf = [r_['clip_frame'] for r_ in rows if r_.get('arm_priority')]
    soft = [k_ for k_ in soft if k_ not in set(_apf)]
    summary['arm_priority'] = {'frames': _apf, 'share': round(len(_apf) / max(1, len(rows)), 3), 'max_share': a.arm_priority_max,
                               'recorded_frames': {str(r_['clip_frame']): {'status': r_['arm_priority_status'], 'diff_deg': r_.get('diff_deg')}
                                                   for r_ in rows if r_['status'] == 'arm_priority'},
                               'contact_key': ARM_PRIO['contact_key'], 'from': ARM_PRIO['from']}
    if len(_apf) > a.arm_priority_max * len(rows) + 1e-9:
        reasons.append(f"手臂優先格 {len(_apf)}/{len(rows)} 超過 {a.arm_priority_max:.0%}（第 {_apf} 格）")
# A diag older than the clip's synth (mirror on or off, B 2026-11-18: 雜賀/本多 Cast turned mirrored at 10:49 against a
# 02:34 render) checks the new source against the old game: every side and hand reads wrong. Re-render first.
# Likewise a bake newer than the diag (雜賀 Attack3 re-shot and baked 10:53 against a 02:31 render).
_rj = os.path.getmtime(os.path.join(frames_dir, 'render.json'))
if os.path.isfile(synth) and os.path.getmtime(synth) > _rj:
    reasons.append('diag 比 motions/<片>.synth.json 舊（鏡像設定改過），原片和遊戲對不上，請先重新 render diag')
elif os.path.getmtime(os.path.join(BAKED_DIR, a.name + '.json')) > _rj:
    reasons.append('diag 比 baked/<片>.json 舊（重新 bake 過），遊戲動作不是現在這份，請先重新 render diag')
if summary['left_off_hilt_frames']:
    reasons.append(f"雙手段左手沒握在刀柄上：第 {summary['left_off_hilt_frames']} 格（離柄最多 {summary['left_hilt_off_max']:.2f} 刀長，上限 {a.left_hilt:.2f}）")
if (CLIP_BLADE and not FISTS
        and any(x_['source'] == 'both' for x_ in hand_segments)):
    reasons.append('diag 沒有掌心資料（fist_frames），量不到雙手段左手是否握柄，請用新版 flowhmr_ue_retarget.py 重新 render diag')
for m_ in hand_mismatch:
    reasons.append(f"持武器手不符：第 {m_['from']}～{m_['to']} 格原片{_hs_zh[m_['source']]}拿武器，遊戲掛在{_hs_zh[m_['game']]}")
# Size and grip over the frames that could measure them (three at least; fewer leave it to another clip of the hero).
_lens = [r['source_len_m'] for r in rows if r['source_len_m'] is not None]
# 大小只用武器視角 80° 以上的格（巡檢 2026-11-21 裁示 P1，真田 Hit）：長度要除以 sin(視角)，FlowHMR 視角略偏時，斜看的格會被
# 放大（真田 Hit 第 93 格 66.5° 量到 1.93，正側面 88° 的格 1.43～1.52）。基準（全長÷頭高、p90）不變；80° 以上不到 3 格照舊用全部格。
# 弓另有自己的視角量法，照舊。
SIZE_VIEW_MIN = 80.0
_lens_side = [r['source_len_m'] for r in rows if r['source_len_m'] is not None and (r.get('view_deg_source') or 0.0) >= SIZE_VIEW_MIN]
_lens_all_n = len(_lens)
if KIND != 'bow' and len(_lens_side) >= 3:
    _lens = _lens_side
_sg = [r['source_grip_share'] for r in rows if r['source_grip_share'] is not None]
_gg = [r['game_grip_share'] for r in rows if r['source_grip_share'] is not None and r['game_grip_share'] is not None]
_glen = float(np.median([math.dist(armed[str(k)]['min_x'], armed[str(k)]['max_x']) for k in picks]))
size = {'definition': 'weapon length / ground-to-head-joint height (source: FlowHMR head joint 15; game: Head bone)', 'source_len_m': None, 'source_head_m': None if SRC_HEAD is None else round(SRC_HEAD, 3), 'source_ratio': None,
        'game_len': round(_glen, 1), 'game_head': HERO_HEAD, 'game_ratio': None if not HERO_HEAD else round(_glen / HERO_HEAD, 3),
        'ratio_off': None, 'frames': len(_lens), 'source_grip_share': None, 'game_grip_share': None, 'grip_off': None, 'grip_frames': len(_sg),
        'size_pass': None, 'grip_pass': None, 'view_min_deg': SIZE_VIEW_MIN, 'frames_all_views': _lens_all_n}
# The picture's line is the wood it can see: a katana's hilt inside the fist, or a shaft lost against the dummy, shortens
# it and never lengthens it, so the length is the 90th percentile over the frames, and it is only judged where the grip
# sits inside the line (the wood seen on both sides of the hand: median 10-90% along it). Elsewhere the numbers are kept
# for reference and the size is left to a clip of the hero that shows the whole weapon.
# Ten measured frames at least (弓 session 2026-11-18: five frames gave 佐佐木 Critical2 a third of the length).
# A hand within 10% of an end cannot tell a weapon held at its end from one whose end is hidden (火槍 session 2026-11-18,
# 雜賀 AimCritical: the stock behind the cheek gave 6%); it is not judged. A katana's hilt end shows past the hand.
_grip_inside = len(_sg) >= 10 and 0.10 <= float(np.median(_sg)) <= 0.90
_PAINTED_BLADE = CLIP_BLADE and (a.prop_color is not None or bool(_COLORS.get('shaft')))
if len(_lens) >= 3 and SRC_HEAD and HERO_HEAD:
    size['source_len_m'] = round(float(np.percentile(_lens, 90)), 3)
    size['source_ratio'] = round(size['source_len_m'] / SRC_HEAD, 3)
    size['ratio_off'] = round(size['game_ratio'] / size['source_ratio'] - 1.0, 3)
    if _grip_inside or (KIND == 'bow' and len(_lens) >= 10):
        size['size_pass'] = abs(size['ratio_off']) <= a.size_tol
        if not size['size_pass']:
            reasons.append(f"武器大小不符：遊戲 長/頭高 {size['game_ratio']:.2f}，原片 {size['source_ratio']:.2f}（差 {size['ratio_off']:+.0%}，上限 ±{a.size_tol:.0%}）")
    else:
        size['note'] = ('可量格不到 10 格' if len(_sg) < 10 else '原片只看得到手一側的武器（刀柄在手裡或一段被擋）') + '，長度只供參考，不判'
if AXE_HEAD:
    size['not_measured'] = True
    size['note'] = '量不到：只有斧頭上色，畫面線只到斧頭（手套→黃紫交界），斧長與握點都不量、不判；改在並排影片同一格人工量整支斧子 ÷ 身高'
# A painted blade (弓 session 2026-11-18, 佐佐木 Critical3 r2 純側面: a green blade, a black hilt): the colour shows the
# blade only, from the guard to the tip, while the hand holds the hilt behind it, so the share along the picture's line
# (FlowHMR's projected wrist, 50-125 px off, against the guard end) is not the grip on the whole sword the game's measures:
# 12% against 23%, frame by frame -10% to 26%. Not judged; the numbers are kept for reference.
if _grip_inside and _PAINTED_BLADE:
    size['source_grip_share'] = round(float(np.median(_sg)), 3)
    size['game_grip_share'] = round(float(np.median(_gg)), 3)
    size['grip_note'] = '握點未量：彩色刀只有刀身上色，黑色刀柄不在遮罩內，原片握點量的是刀身段（數值只供參考）'
# A gun in one hand (a pistol's clip, or a second weapon tracked as a gun): kept, not judged (巡檢 2026-11-29, 伊達 GunRunKW2
# #l: the source's share jumped between 0.19-0.36 and 0.87-0.89 frame to frame, the short barrel's muzzle and butt read the
# wrong way round; the old leaning track left no frame to measure). A's live side view checks the fist on the grip.
elif _grip_inside and (PISTOL_CHECK or bool(a.offhand and GRIP_ROWS is not None and t_.get('kind') == 'gun')):
    size['source_grip_share'] = round(float(np.median(_sg)), 3)
    size['game_grip_share'] = round(float(np.median(_gg)), 3)
    size['grip_off'] = round(size['game_grip_share'] - size['source_grip_share'], 3)
    size['grip_note'] = '單手持槍握點只記不判：原片端握點在槍口、槍尾兩頭跳（短槍管判反），實機側視看拳頭是否握在槍柄上'
elif _grip_inside:
    size['source_grip_share'] = round(float(np.median(_sg)), 3)
    size['game_grip_share'] = round(float(np.median(_gg)), 3)
    size['grip_off'] = round(size['game_grip_share'] - size['source_grip_share'], 3)
    size['grip_pass'] = abs(size['grip_off']) <= a.grip_tol
    if not size['grip_pass']:
        reasons.append(f"握點不符：遊戲握在離尾端 {size['game_grip_share']:.0%}，原片 {size['source_grip_share']:.0%}（差 {size['grip_off']:+.0%}，上限 ±{a.grip_tol:.0%}）")
# The size belongs to the hero's weapon, not to one clip (katana2h's proposal, B 2026-11-18): one clip's length scatters
# with the angle and with how much of the hilt the fist hides (伊達/淺井 0.456-0.594 over their clips). Every clip that
# measured a length (three frames at least) is kept per hero in target/flowhmr/size_pool/<hero>.json, and the hero's
# number (below) decides the size for every clip of the hero; the clip's own is kept as clip_size_pass.
# A hero playing another hero's weapon (弓 session 2026-11-20, 伊達 with 雜賀's gun clips: the gun's 0.18 pulled the
# katana standard from 0.508 to 0.477 and failed 伊達 Move +10.5%) keeps that weapon's clips in a pool of its own,
# <hero>.<weapon>.json: the clip's owner (Fh_<Owner>_) names the weapon by flowhmr_styles.lua. The own weapon's pool stays
# <hero>.json, and reads only the clips of that weapon.
def _clip_owner(name):
    m_ = re.match(r'Fh_([A-Z][A-Za-z0-9]*?)_', name)
    return re.sub(r'(?<!^)([A-Z])', r'_\1', m_.group(1)).lower() if m_ else None


def _clip_weapon(name):
    o_ = _clip_owner(name)
    return (_hero_weapon(o_) if o_ else None) or HERO_WEAPON


HERO_WEAPON = _hero_weapon(a.hero)
CLIP_WEAPON = _clip_weapon(a.name)
BORROWED = bool(HERO_WEAPON and CLIP_WEAPON and CLIP_WEAPON != HERO_WEAPON)
_pool_path = os.path.join(a.size_pool_dir or os.path.join(ROOT, 'target', 'flowhmr', 'size_pool'),
                          f'{a.hero}.{CLIP_WEAPON}.json' if BORROWED or a.weapon_type else f'{a.hero}.json')
try:
    _pool = json.load(open(_pool_path, encoding='utf-8'))
except (OSError, ValueError):
    _pool = {}
# A clip re-shot or re-checked without a measurable length drops its old entry (火槍 session 2026-11-18: 雜賀 Cast's old
# mirrored take, its ends read backwards, stayed in the pool after the re-shoot).
if not OFFHAND_NO_TYPE and (size['source_ratio'] is not None or OUT_NAME in _pool):
    if size['source_ratio'] is not None and not SIZE_RECORD_ONLY:
        _pool[OUT_NAME] = {'source_ratio': size['source_ratio'], 'frames': size['frames'], 'judged_alone': size['size_pass'] is not None,
                         'frame_ratios': [round(x / SRC_HEAD, 3) for x in _lens]}
    else:
        _pool.pop(OUT_NAME, None)
    os.makedirs(os.path.dirname(_pool_path), exist_ok=True)
    _tmp = _pool_path + f'.{os.getpid()}.tmp'
    json.dump(_pool, open(_tmp, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    os.replace(_tmp, _pool_path)
# A hidden hilt or a gun aimed at the camera only shortens the line (雜賀 StageAttack 0.19 against Death 0.57), so the
# clips' median reads short (B 2026-11-18: 雜賀 +25%, 佐佐木 +10% off by it), and even the frames pooled read 雜賀 +11%
# where Death, the one clip that shows the whole gun, reads -10%. The clips judged on their own decide (their median);
# with none, the 90th percentile over every frame of the hero's clips, three clips at least.
# Only the clips the game plays for the hero (scripts/lua_data/templates/moba_tripo_hero_visuals.lua, the hero's entry)
# and the clip checked now (katana2h 2026-11-18, 伊達 Move: 伊達's own staff-fighting takes, Critical 0.68 / Critical3 0.44 /
# Death 0.95, rejected by the user on 11-16 and never played, set his standard at 0.90 against 0.53). A hero not in the
# file keeps every clip.
def _game_clips(hero):
    try:
        lines = open(os.path.join(ROOT, 'scripts', 'lua_data', 'templates', 'moba_tripo_hero_visuals.lua'), encoding='utf-8').read().splitlines()
    except OSError:
        return None
    out, inside = set(), False
    for ln in lines:
        if re.match(r'^    ' + re.escape(hero) + r'=\{', ln):
            inside = True
        elif inside and (re.match(r'^    [a-z_0-9]+=\{', ln) or re.match(r'^  \}', ln)):
            break
        if inside:
            out.update(re.findall(r'Fh_[A-Za-z0-9_]+', ln.split('--', 1)[0]))
    return out or None


_used = _game_clips(a.hero)
# Clips of another weapon left in the pool before it was split by weapon: not this weapon's standard.
_other_weapon = sorted(k_ for k_ in _pool if k_ != OUT_NAME and _clip_weapon(k_) != CLIP_WEAPON)
_pool = {k_: v_ for k_, v_ in _pool.items() if k_ not in _other_weapon}
# 長度只記錄的片（M.SIZE_RECORD_ONLY）不算英雄的基準。
_pool = {k_: v_ for k_, v_ in _pool.items() if not _clip_flag('SIZE_RECORD_ONLY', k_)}
_excluded = sorted(k_ for k_ in _pool if _used is not None and k_ not in _used and k_ != OUT_NAME)
_pool = {k_: v_ for k_, v_ in _pool.items() if k_ not in _excluded}
# A clip whose own weapon reads longer than the group's settled ratio by more than --size-tol is a longer prop in that
# video, not the hero's: a line only shortens by foreshortening or a hidden end, so a long one is the prop itself (弓
# session 2026-11-18, 真田 Hit: the whole spear on the picture, 1.689 against the group's 1.41, put the hero at 1.671 and
# failed Idle, Move, Attack2 by -15%; without it 1.408). It is still judged on its own; it only leaves the hero's standard.
_GR0 = {'saika_magoichi': 0.50, 'honda_tadakatsu': 1.40, 'maeda_keiji': 1.40, 'sanada_yukimura': 1.41, 'maeda_toshiie': 1.41,
        'asai_nagamasa': 0.53, 'date_masamune': 0.53, 'sasaki_kojiro': 0.47, 'tokugawa_ieyasu': 0.53, 'yamagata_masakage': 0.53,
        'uesugi_kenshin': 0.53, 'tamako': 0.667}.get(_clip_owner(a.name) if BORROWED else a.hero)
_long = sorted(k_ for k_, v_ in _pool.items() if _GR0 and k_ != OUT_NAME and v_.get('judged_alone') and v_.get('source_ratio') and v_['source_ratio'] > _GR0 * (1.0 + a.size_tol))
_pool = {k_: v_ for k_, v_ in _pool.items() if k_ not in _long}
_alone = [v['source_ratio'] for v in _pool.values() if v.get('judged_alone')]
_hr = _how = None
# The judged clips' frames pooled at their 90th percentile, not the clips' median: a judged clip can still lie foreshortened
# (雜賀 SaikaCorps 0.27 against Death 0.57 put the median at 0.45, +14%).
_alone_fr = [x for v in _pool.values() if v.get('judged_alone') for x in v.get('frame_ratios', [v['source_ratio']])]
if _alone:
    _hr, _how = float(np.percentile(_alone_fr, 90)), f'{len(_alone)} 支可單獨判的片所有格的 90 百分位'
elif len(_pool) >= a.size_pool_min:
    _hr = float(np.percentile([x for v in _pool.values() for x in v.get('frame_ratios', [v['source_ratio']])], 90))
    _how = f'{len(_pool)} 支片所有格的 90 百分位'
# The group's settled source ratio (docs/character_pipeline/weapon-groups.md「定案與新值」, whole length / head height)
# stands in when the clips cannot (巡檢 2026-11-18, 雜賀: one judged clip left, SaikaCorps aimed at the lens, 0.27 against
# the gun's 0.50): fewer than three clips behind the number, or the number under 80% of the group's (foreshortened).
GROUP_RATIO = {'saika_magoichi': 0.50, 'honda_tadakatsu': 1.40, 'maeda_keiji': 1.40, 'sanada_yukimura': 1.41,
               'maeda_toshiie': 1.41, 'asai_nagamasa': 0.53, 'date_masamune': 0.53, 'sasaki_kojiro': 0.47,
               'tokugawa_ieyasu': 0.53, 'yamagata_masakage': 0.53, 'uesugi_kenshin': 0.53, 'tamako': 0.667}
_n_behind = len(_alone) if _alone else len(_pool)
_gr = GROUP_RATIO.get(_clip_owner(a.name) if BORROWED else a.hero)
_group_used = bool(_gr and (_hr is None or _n_behind < 3 or _hr < 0.8 * _gr))
if _group_used:
    _how = f"基準改用 weapon-groups（原片比例 {_gr:g}；可用的片 {_n_behind} 支" + (f"、量到 {_hr:.3f}" if _hr else '') + '）'
    _hr = _gr
# Not a head-painted axe's clip: its size is not measured, nor judged against the hero's other clips (協調者 2026-11-21).
if _hr and size['game_ratio'] and not AXE_HEAD:
    size['hero'] = {'clips': len(_pool), 'judged_alone_clips': len(_alone), 'frames': sum(len(v.get('frame_ratios', [0])) for v in _pool.values()),
                    'source_ratio': round(_hr, 3), 'how': _how, 'excluded_not_in_game': _excluded, 'excluded_other_weapon': _other_weapon, 'pool_file': os.path.basename(_pool_path), 'excluded_longer_than_group': _long, 'group_ratio_used': _group_used,
                    'source_ratio_range': [min(v['source_ratio'] for v in _pool.values()), max(v['source_ratio'] for v in _pool.values())] if _pool else None,
                    'ratio_off': round(size['game_ratio'] / _hr - 1.0, 3)}
    size['hero']['size_pass'] = abs(size['hero']['ratio_off']) <= a.size_tol
    if size['size_pass'] is False:
        reasons.remove(next(x for x in reasons if x.startswith('武器大小不符')))
    size['clip_size_pass'] = size['size_pass']
    size['size_pass'] = size['hero']['size_pass']
    if not size['size_pass']:
        reasons.append(f"武器大小不符（英雄{_how}）：遊戲 長/頭高 {size['game_ratio']:.2f}，原片 {_hr:.2f}（差 {size['hero']['ratio_off']:+.0%}，上限 ±{a.size_tol:.0%}）")
size['game_head_from'] = HERO_HEAD_FROM
# A bow seen longer than the game's is that video's prop, not foreshortening (a line only shortens): the clip's own
# judgement stands over the hero's standard (巡檢 2026-11-24, 玉子 CritPowerT 1.21 head heights against the game's 0.67,
# passed on the group's 0.667, which is the game's own). Bows only for now; other weapons as before.
if KIND == 'bow' and size.get('clip_size_pass') is False and size['ratio_off'] is not None and size['ratio_off'] < -a.size_tol:
    size['size_pass'] = False
    size['longer_than_game'] = True
    reasons[:] = [x for x in reasons if not x.startswith('武器大小不符')]
    reasons.append(f"武器大小不符（這支片的弓比遊戲長）：遊戲 長/頭高 {size['game_ratio']:.2f}，原片 {size['source_ratio']:.2f}（差 {size['ratio_off']:+.0%}，上限 ±{a.size_tol:.0%}）；英雄基準不能蓋掉，要重拍或改遊戲弓長")
# Not measured is a failure, not a pass (巡檢 2026-11-24: "None vs None" passed every bow): no length on either side, or
# no judgement from the clip or the hero. A head-painted axe keeps its own note (measured by hand on the side-by-side).
if size['size_pass'] is None and not AXE_HEAD:
    _miss = [w_ for w_, ok_ in (('遊戲頭高（retargeted json 找不到）', HERO_HEAD), ('原片頭高', SRC_HEAD),
                                ('原片武器長（可量格不到 3 格）', len(_lens) >= 3)) if not ok_]
    size['not_measured'] = True
    reasons.append('武器大小量不到：' + ('、'.join(_miss) if _miss else (size.get('note') or '片和英雄都沒有可判的長度')) + '，不能當作通過')
if SIZE_RECORD_ONLY:
    reasons[:] = [x for x in reasons if not x.startswith('武器大小不符') and not x.startswith('武器大小量不到')]
    size['record_only'] = True
    size['record_only_note'] = '武器長度只記錄、不判（使用者 2026-11-22「改成只判角度」，Grok 原片）；握點照判'
    if OFFHAND_NO_TYPE:
        size['record_only_note'] = '副手沒指定 --weapon-type，沒有這把武器自己的長度基準：長度只記錄、不判，不寫 size_pool（巡檢 2026-11-28）；握點照判'
summary['size'] = size


# 武器抖動 (使用者 2026-11-18「武器的動補要平滑一點 現在一直在抖很怪」, weapon-mocap 技能 4): every diag frame of the game, the
# axis's second difference |L[k+1] - 2L[k] + L[k-1]| in degrees, how often a turn reverses the one before (back and forth),
# and the blade roll about the axis likewise. Idle and Move may not sway frame by frame at all; other clips may swing hard
# but not shake: they are held to reversals and roll only. The source's track is measured alike, for reference.
def _unit(v):
    v = np.asarray(v, np.float64)
    n = np.linalg.norm(v)
    return v / n if n else v


def axis_jitter(L, step_min, cos_max):
    L = np.array([_unit(x) for x in L])
    if len(L) < 3:
        return None
    j = np.degrees(np.linalg.norm(L[2:] - 2 * L[1:-1] + L[:-2], axis=1))
    w = L[1:] - L[:-1]
    wm = np.degrees(np.linalg.norm(w, axis=1))
    rev = [i + 1 for i in range(1, len(w)) if wm[i] >= step_min and wm[i - 1] >= step_min
           and np.dot(w[i], w[i - 1]) / (np.linalg.norm(w[i]) * np.linalg.norm(w[i - 1])) < cos_max]
    return {'jerk_p95': round(float(np.percentile(j, 95)), 2), 'jerk_max': round(float(j.max()), 2),
            'jerk_max_frame': int(np.argmax(j)) + 1, 'reversal_frames': rev, 'reversal_share': round(len(rev) / max(1, len(w) - 1), 3)}


def roll_jitter(recs):
    # The spin about the blade alone: the last frame's blade face carried to this frame's axis by the least rotation
    # (parallel transport), so a fast swing of the axis itself does not read as roll (katana-mocap 2026-11-18, 佐佐木
    # Attack3: a 55° axis step read as 71° roll jerk by plain projection).
    # Even so, a cut that swings the axis 30° or more a frame turns the wrist with it (佐佐木 Attack3 frames 23-24: 55° and
    # 53° axis steps with a one-way 50° then 74° spin); a twist that goes one way inside such a swing is the cut, not a
    # shake, so its jerk is reported but not judged. A spin over 90° in one frame is a flipped face and always judged.
    r, sw = [0.0], [0.0]
    for i in range(1, len(recs)):
        x0 = _unit(np.subtract(recs[i - 1]['max_x'], recs[i - 1]['min_x']))
        x = _unit(np.subtract(recs[i]['max_x'], recs[i]['min_x']))
        y0, y1 = _unit(recs[i - 1]['axes']['y']), _unit(recs[i]['axes']['y'])
        c, ax_ = float(np.dot(x0, x)), np.cross(x0, x)
        sw.append(math.degrees(math.acos(max(-1.0, min(1.0, c)))))
        if c > -0.999:
            y0 = y0 * c + np.cross(ax_, y0) + ax_ * np.dot(ax_, y0) / (1.0 + c)
        p0, p1 = _unit(y0 - np.dot(y0, x) * x), _unit(y1 - np.dot(y1, x) * x)
        r.append(math.degrees(math.atan2(float(np.dot(np.cross(p0, p1), x)), float(np.dot(p0, p1)))))
    s = np.array(r)
    r = np.cumsum(r)
    if len(r) < 3:
        return None
    jr = np.abs(r[2:] - 2 * r[1:-1] + r[:-2])
    st = np.abs(np.diff(r))
    # jr[j] spans steps j+1 and j+2.
    swing = [j for j in range(len(jr)) if max(sw[j + 1], sw[j + 2]) >= 30.0 and abs(s[j + 1]) <= 90.0 and abs(s[j + 2]) <= 90.0
             and s[j + 1] * s[j + 2] >= 0]
    jj = jr.copy()
    jj[swing] = 0.0
    out = {'roll_step_median': round(float(np.median(st)), 2), 'roll_step_max': round(float(st.max()), 2),
           'roll_jerk_p95': round(float(np.percentile(jj, 95)), 2), 'roll_jerk_max': round(float(jj.max()), 2), 'roll_jerk_max_frame': int(np.argmax(jj)) + 1}
    if swing:
        out.update({'roll_jerk_swing_frames': [j + 1 for j in swing], 'roll_jerk_swing_max': round(float(jr[swing].max()), 2)})
    return out


STILL = bool(re.search(r'(Idle|Move)', a.name))
# Clips that loop for ever: Idle / Move, and a run or a walk too (巡檢 2026-11-29, katana2h: 伊達 RunKW's seam was never
# judged). Only the seam is held to the loop rule; the rest of a run's smoothness keeps the moving clips' limits.
LOOP_CLIP = STILL or bool(re.search(r'(Run|Walk)', a.name))
# The weapon's own smoothness up to where the person lets go of it (a dropped weapon's frames are not judged).
_ks = sorted(int(x) for x in armed if (DROP_AT is None or source_frame30(int(x)) < DROP_AT) and int(x) not in SKIP)
_recs = [armed[str(x)] for x in _ks]
step_min, cos_max = (0.5, 0.0) if STILL else (2.0, -0.5)
jit = {'still_clip': STILL, 'loop_clip': LOOP_CLIP, 'game': axis_jitter([np.subtract(r_['max_x'], r_['min_x']) for r_ in _recs], step_min, cos_max), 'source': None}
if jit['game'] and all(r_.get('axes') for r_ in _recs):
    jit['game'].update(roll_jitter(_recs) or {})
# The loop seam, last frame back to the first (弓 session 2026-11-18, 6b4110f6: a looped clip no longer spreads a seam
# over its last frames, so 玉子 Attack snaps 61° there in game). Reported for every clip; Idle and Move loop for ever and
# are held to it, by how far the seam's step stands off the clip's median step.
if jit['game'] and len(_recs) >= 3:
    _sx = [_unit(np.subtract(r_['max_x'], r_['min_x'])) for r_ in (_recs[-1], _recs[0])]
    _seam = {'axis_step': round(math.degrees(math.acos(max(-1.0, min(1.0, float(np.dot(*_sx)))))), 2),
             'axis_step_median': round(float(np.median([math.degrees(math.acos(max(-1.0, min(1.0, float(np.dot(
                 _unit(np.subtract(p_['max_x'], p_['min_x'])), _unit(np.subtract(q_['max_x'], q_['min_x']))))))))
                 for p_, q_ in zip(_recs, _recs[1:])])), 2)}
    if all(r_.get('axes') for r_ in _recs):
        _rs = roll_jitter([_recs[-1], _recs[0], _recs[0]]) or {}
        _seam['roll_step'] = _rs.get('roll_step_max')
        _seam['roll_step_median'] = jit['game'].get('roll_step_median')
    jit['game']['seam'] = _seam
if track:
    _tw = [track[min(len(track) - 1, round(source_frame30(x)))].get('world') for x in _ks]
    if all(_tw):
        jit['source'] = axis_jitter(_tw, step_min, cos_max)
_g = jit['game'] or {}
_why = []
if _g:
    if STILL and _g['jerk_max'] > a.jerk_still:
        _why.append(f"軸向二次差最大 {_g['jerk_max']}°（第 {_g['jerk_max_frame']} 格，上限 {a.jerk_still:g}°）")
    if _g['reversal_share'] > (a.reversal_still if STILL else a.reversal):
        _why.append(f"來回擺動 {len(_g['reversal_frames'])} 格（{_g['reversal_share']:.0%}，上限 {(a.reversal_still if STILL else a.reversal):.0%}）")
    if 'roll_jerk_max' in _g and _g['roll_jerk_max'] > (a.roll_jerk_still if STILL else a.roll_jerk):
        _why.append(f"刃面滾轉二次差最大 {_g['roll_jerk_max']}°（第 {_g['roll_jerk_max_frame']} 格，上限 {(a.roll_jerk_still if STILL else a.roll_jerk):g}°）")
    _sm = _g.get('seam') or {}
    if LOOP_CLIP and not a.one_shot and _sm and _sm['axis_step'] - _sm['axis_step_median'] > a.jerk_still:
        _why.append(f"迴圈接縫刀軸一格轉 {_sm['axis_step']}°（平常 {_sm['axis_step_median']}°，多出上限 {a.jerk_still:g}°）")
    if LOOP_CLIP and not a.one_shot and _sm.get('roll_step') is not None and _sm['roll_step'] - (_sm.get('roll_step_median') or 0.0) > a.roll_jerk_still:
        _why.append(f"迴圈接縫刃面一格轉 {_sm['roll_step']}°（平常 {_sm['roll_step_median']}°，多出上限 {a.roll_jerk_still:g}°）")
jit['smooth_pass'] = (not _why) if _g else None
summary['jitter'] = jit
if _why:
    reasons.append('武器抖動：' + '；'.join(_why))
# 手槍的 3D 朝向（巡檢 2026-11-29, A jb24 俯視：伊達 GunDashKW 的槍管和伸直的手臂幾乎垂直，畫面平面上的比對全過）。原片是側拍，
# 槍朝鏡頭內外的分量畫面看不到，追蹤只能從槍在畫面上變短去猜，分不出朝鏡頭或朝外。拳握手槍的槍管順著前臂，所以拿遊戲裡握槍
# 前臂朝鏡頭內外的角度當預期：每個比對格量槍軸與前臂各自對診斷相機視線的仰角（asin），相減超過 --gun-depth 就不過。俯視
# （水平面）槍對前臂的偏擺只記不判：預期槍向是「畫面平面內照原片、深度跟前臂」，遊戲對它的差拆開就是 #l 的畫面平面角
# 加上這裡的深度差，俯視偏擺再判一次是重複，還會把原片本來就有的手腕彎曲算成錯（巡檢 2026-11-29 定）。前臂或槍的水平分量
# 不到 0.25（垂槍）時不量。只有單手持槍經過這段：手槍片（PISTOL_CHECK），或第二把武器的追蹤是槍（伊達的 #l，
# --weapon-type matchlock 讓 GUN 成立、PISTOL_CHECK 不成立）；雜賀雙手火繩槍不經過。
GUN_ONE_HAND = PISTOL_CHECK or bool(a.offhand and GRIP_ROWS is not None and t_.get('kind') == 'gun')
_VIEW_RUN_SPARED = []
if GUN_ONE_HAND:
    _view = -np.asarray(cam['x'], np.float64)
    _view /= np.linalg.norm(_view)
    _g3 = []
    for r_ in rows:
        rec_ = armed.get(str(r_['clip_frame']))
        if r_['status'] == 'weapon_dropped' or not rec_ or rec_.get('min_x') is None or rec_.get('max_x') is None:
            continue
        bn_ = rec_.get('bones') or {}
        hb_ = next(iter(bn_), None)
        if not hb_ or ('lowerarm_' + hb_[-1]) not in bn_:
            continue
        g_ = np.subtract(rec_['max_x'], rec_['min_x']).astype(np.float64)
        f_ = np.subtract(bn_[hb_]['p'], bn_['lowerarm_' + hb_[-1]]['p']).astype(np.float64)
        if np.linalg.norm(g_) < 1e-6 or np.linalg.norm(f_) < 1e-6:
            continue
        g_ /= np.linalg.norm(g_)
        f_ /= np.linalg.norm(f_)
        gd_ = math.degrees(math.asin(max(-1.0, min(1.0, float(g_ @ _view)))))
        fd_ = math.degrees(math.asin(max(-1.0, min(1.0, float(f_ @ _view)))))
        top_ = None
        if np.linalg.norm(g_[:2]) >= 0.25 and np.linalg.norm(f_[:2]) >= 0.25:
            top_ = round(abs(math.degrees(math.atan2(g_[0] * f_[1] - g_[1] * f_[0], float(g_[:2] @ f_[:2])))), 1)
        _g3.append({'clip_frame': r_['clip_frame'], 'gun_depth_deg': round(gd_, 1), 'arm_depth_deg': round(fd_, 1),
                    'depth_off_deg': round(gd_ - fd_, 1), 'top_off_deg': top_, 'start_blend': bool(r_['clip_frame'] < BLEND_OUT)})
    # 開頭融入段只記不判，和手臂高度的規則一樣（B 2026-11-29, 伊達 GunAttack2G3F 0-3：遊戲前臂從待機漸入、一格轉 10° 以上，
    # 槍照這支片的追蹤，量到 -44° 是融入不是槍向）。
    _j3 = [x_ for x_ in _g3 if not x_['start_blend']]
    _over3 = [x_['clip_frame'] for x_ in _j3 if abs(x_['depth_off_deg']) > a.gun_depth]
    # 第十三段第 3 項（巡檢 2026-12-01）：flowhmr_styles.lua M.GUN_DEPTH_PALM 列出的片，#l 的槍深度由手掌決定，深度差只記錄不判
    # （summary.gun_depth_record_only），判畫面內角度（FlowHMR 視角 ≤ --limit）；「只在某個視角下才對上」的格也不再要求深度。
    GUN_DEPTH_PALM = bool(a.offhand) and _clip_flag('GUN_DEPTH_PALM', a.name)
    if GUN_DEPTH_PALM:
        summary['gun_depth_record_only'] = {'over_frames': _over3, 'limit_deg': a.gun_depth,
                                            'max_deg': max((abs(x_['depth_off_deg']) for x_ in _j3), default=None)}
        _over3 = []
    # 「只在某個視角下才對上」原本是沒有 3D 量測時代替深度判斷的規則（巡檢 2026-11-29 選 (a)）：#l 的這種格，gun_3d 有量到、
    # 深度差 ≤ --gun-depth、FlowHMR 視角 ≤ --limit，三項都成立就不算軟格。主武器和沒有 gun_3d 的照舊。
    if a.offhand:
        _d3 = {x_['clip_frame']: x_ for x_ in _g3}
        _vp = [r_['clip_frame'] for r_ in rows if r_['status'] == 'pass_view' and r_['clip_frame'] in _d3
               and (GUN_DEPTH_PALM or abs(_d3[r_['clip_frame']]['depth_off_deg']) <= a.gun_depth)
               and r_.get('diff_deg') is not None and r_['diff_deg'] <= a.limit]
        if _vp:
            soft = [f_ for f_ in soft if f_ not in set(_vp)]
        _g3_view_pass = _vp
        # 槍對前臂的 3D 仰角差，遊戲對原片（gf3d 同一算法）：--view-run 的排除條件之一（巡檢 2026-11-29 (1)）。
        _gfa = {}
        _mot = os.path.join(WORK, 'motions', a.name + '.npz')
        if GRIP_ROWS is not None and os.path.isfile(_mot):
            _J = np.asarray(np.load(_mot)['local_joints_positions'], np.float64)
            _mir = t_.get('grip_hand') != a.offhand
            _el = lambda v_: math.degrees(math.asin(max(-1.0, min(1.0, float(v_[1])))))
            for r_ in rows:
                k_ = r_['clip_frame']; rr_ = armed.get(str(k_)) or {}; bn_ = rr_.get('bones') or {}
                i_ = int(np.clip(round(source_frame30(k_)), 0, len(_J) - 1))
                gr_ = GRIP_ROWS[i_] if i_ < len(GRIP_ROWS) else None
                if (not gr_ or not gr_.get('torso') or rr_.get('min_x') is None
                        or not all(b_ in bn_ for b_ in ('upperarm_l', 'upperarm_r', 'neck_01', 'pelvis', 'hand_' + a.offhand, 'lowerarm_' + a.offhand))):
                    continue
                j_ = _J[i_]
                rs_ = j_[17] - j_[16]; rs_ = rs_ / np.linalg.norm(rs_)
                us_ = j_[12] - j_[0]; us_ = us_ - rs_ * float(us_ @ rs_); us_ = us_ / np.linalg.norm(us_)
                Ts_ = np.stack([rs_, us_, -np.cross(rs_, us_)])
                ws_, es_ = (21, 19) if (a.offhand == 'r') != _mir else (20, 18)
                fs_ = Ts_ @ (j_[ws_] - j_[es_]); fs_ = fs_ / np.linalg.norm(fs_)
                if _mir:
                    fs_ = fs_ * np.array([-1.0, 1.0, 1.0])
                gs_ = np.asarray(gr_['torso'], np.float64); gs_ = gs_ / np.linalg.norm(gs_)
                P_ = lambda b_: np.asarray(bn_[b_]['p'], np.float64)
                rg_ = P_('upperarm_r') - P_('upperarm_l'); rg_ = rg_ / np.linalg.norm(rg_)
                ug_ = P_('neck_01') - P_('pelvis'); ug_ = ug_ - rg_ * float(ug_ @ rg_); ug_ = ug_ / np.linalg.norm(ug_)
                Tg_ = np.stack([rg_, ug_, np.cross(rg_, ug_)])
                gg_ = Tg_ @ np.subtract(rr_['max_x'], rr_['min_x']); gg_ = gg_ / np.linalg.norm(gg_)
                fg_ = Tg_ @ (P_('hand_' + a.offhand) - P_('lowerarm_' + a.offhand)); fg_ = fg_ / np.linalg.norm(fg_)
                _gfa[k_] = round((_el(gg_) - _el(fg_)) - (_el(gs_) - _el(fs_)), 1)
        # The three conditions (巡檢 2026-11-29 (1)): gun_3d measured, depth within --gun-depth, the 3D gun-to-forearm
        # elevation within --arm-match of the video's; the picture at FlowHMR's view is what --view-run itself weighs.
        _VIEW_RUN_SPARED.extend(r_['clip_frame'] for r_ in rows if r_['status'] in ('pass_view', 'view_sensitive')
                                and r_['clip_frame'] in _d3 and abs(_d3[r_['clip_frame']]['depth_off_deg']) <= a.gun_depth
                                and r_['clip_frame'] in _gfa and abs(_gfa[r_['clip_frame']]) <= a.arm_match)
        _g3_arm = _gfa
    _mx3 = max(_j3, key=lambda x_: abs(x_['depth_off_deg']), default=None)
    _tops = [x_['top_off_deg'] for x_ in _j3 if x_['top_off_deg'] is not None]
    summary['gun_3d'] = {'limit_deg': a.gun_depth, 'frames': _g3, 'over_frames': _over3,
                         **({'view_pass_frames': _g3_view_pass, 'arm_elev_off_deg': _g3_arm, 'arm_match_deg': a.arm_match,
                             'view_run_spared_frames': list(_VIEW_RUN_SPARED)} if a.offhand else {}),
                         'depth_off_max_deg': None if _mx3 is None else _mx3['depth_off_deg'],
                         'depth_off_max_frame': None if _mx3 is None else _mx3['clip_frame'],
                         'top_off_max_deg': max(_tops) if _tops else None}
    # 開頭融入段的朝向跳動（巡檢 2026-11-29, A jb28：伊達 GunAttack2G3F 起手 0.1 秒槍翻 70～90°）：融入段只記錄的豁免只適用
    # 位置。融入段每一格（到融入結束後一格）量槍對握槍前臂的夾角變多少，超過 --blend-turn 就不過；槍軸本身每格轉多少只記錄（整隻手臂從待機擺進來，槍跟著轉是正常的）。
    _bt = []
    for k_ in range(1, int(math.ceil(BLEND_OUT)) + 2):
        r0_, r1_ = armed.get(str(k_ - 1)), armed.get(str(k_))
        if not r0_ or not r1_ or r0_.get('min_x') is None or r1_.get('min_x') is None:
            continue
        gf_ = []
        for rr_ in (r0_, r1_):
            bn_ = rr_.get('bones') or {}
            hb_ = next(iter(bn_), None)
            g_ = np.subtract(rr_['max_x'], rr_['min_x']).astype(np.float64)
            f_ = np.subtract(bn_[hb_]['p'], bn_['lowerarm_' + hb_[-1]]['p']).astype(np.float64) if hb_ and ('lowerarm_' + hb_[-1]) in bn_ else None
            gf_.append((g_ / np.linalg.norm(g_), None if f_ is None else f_ / np.linalg.norm(f_)))
        turn_ = math.degrees(math.acos(max(-1.0, min(1.0, float(gf_[0][0] @ gf_[1][0])))))
        rel_ = None
        if gf_[0][1] is not None and gf_[1][1] is not None:
            d0_ = math.degrees(math.acos(max(-1.0, min(1.0, float(gf_[0][0] @ gf_[0][1])))))
            d1_ = math.degrees(math.acos(max(-1.0, min(1.0, float(gf_[1][0] @ gf_[1][1])))))
            rel_ = round(abs(d1_ - d0_), 1)
        _bt.append({'clip_frame': k_, 'turn_deg': round(turn_, 1), 'to_forearm_change_deg': rel_})
    # Judged on the angle to the forearm: the whole arm swinging in from the idle turns the barrel with it (GunAttack2G3F
    # held to the forearm: 23 degrees a key, the angle to it 0), a flip turns it against the arm (71 -> 34 in two keys).
    _bt_over = [x_['clip_frame'] for x_ in _bt if x_['to_forearm_change_deg'] is not None and x_['to_forearm_change_deg'] > a.blend_turn]
    summary['gun_3d']['start_blend_turn'] = {'limit_deg': a.blend_turn, 'frames': _bt, 'over_frames': _bt_over}
    # 收腳段同樣判槍對前臂夾角每格的變化（巡檢 2026-11-29），從收腳段前一格到片尾。
    if SETTLE_FROM is not None and SETTLE_FROM >= 1:
        _stn = []
        _ks_all = sorted(int(x_) for x_ in armed)
        for k_ in [x_ for x_ in _ks_all if x_ >= SETTLE_FROM]:
            d0_, d1_ = gun_to_forearm_deg(k_ - 1), gun_to_forearm_deg(k_)
            if d0_ is not None and d1_ is not None:
                _stn.append({'clip_frame': k_, 'to_forearm_change_deg': round(abs(d1_ - d0_), 1)})
        _st_over = [x_['clip_frame'] for x_ in _stn if x_['to_forearm_change_deg'] > a.blend_turn]
        summary['gun_3d']['settle_turn'] = {'limit_deg': a.blend_turn, 'from_clip_frame': SETTLE_FROM, 'frames': _stn, 'over_frames': _st_over,
                                            'held': _GUN_SETTLE_HELD, 'hold_limit_deg': a.settle_hold}
        if _st_over:
            reasons.append(f"收腳段槍向跳動超過 {a.blend_turn:g}°：第 {_st_over} 格")
    if _bt_over:
        reasons.append(f"開頭融入段槍向跳動超過 {a.blend_turn:g}°：第 {_bt_over} 格（槍軸每格最大 {max(x_['turn_deg'] for x_ in _bt):.1f}°，"
                       f"槍對前臂夾角每格最大變化 {max((x_['to_forearm_change_deg'] or 0.0) for x_ in _bt):.1f}°）")
    if _over3:
        reasons.append(f"槍朝鏡頭內外和握槍前臂差超過 {a.gun_depth:g}°（3D，畫面看不到的分量）：第 {_over3} 格，深度差最大{_mx3['depth_off_deg']:+.1f}°（第 "
                       f"{_mx3['clip_frame']} 格）" + (f"，俯視槍對前臂最大 {max(_tops):.1f}°" if _tops else ''))
    elif not _j3:
        reasons.append('手槍片量不到 3D 朝向（diag 沒有槍兩端或握槍前臂），不能當作通過')
# 借槍的跳動：相鄰兩格槍對前臂夾角的變化照 --blend-turn 判（巡檢 2026-11-29 (a)）。
if BORROW is not None:
    _bfr = sorted(BORROW['frames'], key=lambda x_: x_['clip_frame'])
    _bks = sorted(int(x_) for x_ in armed)
    _bturn = []
    for k0_, k1_ in zip(_bks, _bks[1:]):
        d0_, d1_ = gun_to_forearm_deg(k0_), gun_to_forearm_deg(k1_)
        if d0_ is not None and d1_ is not None:
            _bturn.append({'clip_frame': k1_, 'to_forearm_change_deg': round(abs(d1_ - d0_), 1)})
    BORROW['turn'] = {'limit_deg': a.blend_turn, 'max_deg': max((x_['to_forearm_change_deg'] for x_ in _bturn), default=0.0),
                      'over_frames': [x_['clip_frame'] for x_ in _bturn if x_['to_forearm_change_deg'] > a.blend_turn]}
    BORROW['frames'] = _bfr
    summary['borrowed_offhand'] = BORROW
    if BORROW['turn']['over_frames']:
        reasons.append(f"借槍槍向跳動超過 {a.blend_turn:g}°：第 {BORROW['turn']['over_frames']} 格")
    if not BORROW['frames']:
        reasons.append('借槍量不到 3D 夾角（diag 沒有槍兩端或握槍前臂），不能當作通過')
if summary['failed_frames']:
    reasons.append(f"失敗格 {summary['failed_frames']}")
if FLOOR and summary.get('weapon_floor_low_cm') is not None and summary['weapon_floor_low_cm'] < FLOOR['blade'] - 0.5:
    reasons.append(f"地面夾限段武器低於地面 +{FLOOR['blade']:g} cm（最低 {summary['weapon_floor_low_cm']} cm）")
# Frames with the weapon out of the person's hands are not judged, so the shares count the others.
_judged = max(1, len(rows) - len(summary['weapon_dropped_frames']) - sum(1 for r in rows if r['status'] == 'weapon_floor'))
# 手臂優先只記錄的格（arm_priority）在通過率裡不算失敗；分母照全片，軟格、未確認格的比例也照全片算（巡檢 2026-12-02）。
_ap_rec = sum(1 for r in rows if r['status'] == 'arm_priority')
# 刻意後座格也不算進分母（巡檢 2026-11-29，伊達 GunDashKW：後座窗落在片尾，3 格 recoil 讓 #l 只剩 8/11）。扣完可判的格
# 至少要剩原本的 2/3，不到就整支不過。窗外的 recoil 不存在（status 只在窗內給），窗內偏差超過後座角＋10° 已在上面判不過。
_rec_n = sum(1 for r in rows if r['status'] == 'recoil')
if _rec_n:
    _judged0 = _judged
    _judged = max(1, _judged - _rec_n)
    summary['recoil_excluded'] = {'frames': _rec_n, 'judged_before': _judged0, 'judged_after': _judged, 'peak_deg': round(RECOIL_PEAK, 2)}
    if _judged < (2.0 / 3.0) * _judged0 - 1e-9:
        reasons.append(f"刻意後座格 {_rec_n} 格扣掉後，可判的格只剩 {_judged}/{_judged0}，不到 2/3")
# 收腳段 settle_check 的格在通過率裡算通過（巡檢 2026-11-29 選 (1)：已用 3D 量過，前臂夾角差 ≤ --settle-hold、跳動照 --blend-turn
# 判）；只限 bake settle 範圍內的格，兩項任一不過就照判不過。摘要另列 settle_check_frames，不混進 passed。
summary['settle_check_frames'] = [x_['clip_frame'] for x_ in _GUN_SETTLE_HELD]
_settle_ok = 0 if any('收腳段槍向跳動' in r_ for r_ in reasons) else len(_GUN_SETTLE_HELD)
if summary['passed'] + _settle_ok + _ap_rec < a.min_pass * _judged - 1e-9:
    reasons.append(f"通過 {summary['passed']}" + (f"＋收腳段 {_settle_ok}" if _settle_ok else '') + f"/{_judged} 未達 {a.min_pass:.0%}")
if len(soft) > a.soft_max * _judged + 1e-9:
    reasons.append(f"視角下通過＋畫面不一致 {len(soft)} 格，超過 {a.soft_max:.0%}（{soft}），要人工看並排影片或修追蹤")
# Soft passes and unsure frames are both frames nothing confirmed (巡檢 2026-11-18, 伊達 Attack3: three soft and three
# unsure, 7/13 clean): together they too stay within --soft-max.
_unver = sorted((set(soft) | set(summary['unsure_frames'])) - set(_GUN_BLEND_SPARED))
summary['unverified_frames'] = _unver
if len(soft) <= a.soft_max * _judged + 1e-9 and len(_unver) > a.soft_max * _judged + 1e-9:
    reasons.append(f"未確認格（軟格＋待確認）{len(_unver)} 格，超過 {a.soft_max:.0%}（{_unver}），要人工看並排影片或修追蹤")
# 身體姿勢: two checked frames in a row body_bad fail the clip (the start's ease from the idle is not judged).
_bb = [r['clip_frame'] for r in rows if r.get('body_bad')]
# 連續視角下才對上 (巡檢 2026-11-19, 佐佐木 Critical2 21-30: the blade 20 degrees flatter than the source for 0.4 s, each
# frame soft, 4 of 21 under the share): --view-run checked frames in a row that match only from some view, two of them
# over --limit from FlowHMR's own view, are a stretch the eye sees, not a view estimate off on one frame. Soft runs
# within the limit at FlowHMR's view (真田 Death, a blade near the lens) are left to the share.
_vr, _cur = [], []
for r in rows + [None]:
    # A #l frame with 3D proof (gun_3d depth within --gun-depth, gun-to-forearm within --arm-match of the video) is left
    # out of the run (巡檢 2026-11-29 (1)).
    if r is not None and r['clip_frame'] in _VIEW_RUN_SPARED:
        continue
    if r is not None and r['status'] in ('pass_view', 'view_sensitive'):
        _cur.append(r)
        continue
    if len(_cur) >= a.view_run and sum(1 for r_ in _cur if r_['diff_deg'] is not None and r_['diff_deg'] > a.limit) >= 2:
        _vr += [r_['clip_frame'] for r_ in _cur]
    _cur = []
summary['view_run_frames'] = _vr
if _vr:
    reasons.append(f"連續 {a.view_run} 格以上只在視角下對上、其中兩格以上在 FlowHMR 視角差超過 {a.limit:.0f}°（{_vr}），刀角在這段持續偏離原片，要修動作")
_bb_run = [r['clip_frame'] for i, r in enumerate(rows) if r.get('body_bad') and any(0 <= j < len(rows) and rows[j].get('body_bad') for j in (i - 1, i + 1))]
summary['body_bad_frames'] = _bb
summary['body_checked'] = sum(1 for r in rows if r.get('body_pic'))
summary['body_unmeasured'] = {str(r['clip_frame']): r['body_unmeasured'] for r in rows if r.get('body_unmeasured')}
summary['body_release_after'] = RELEASE_AFTER
summary['body_full_px'] = {nm_: [round(_full[0, nm_], 1), round(_full[1, nm_], 1)] for nm_ in BODY_SEGS} if _pic else None
summary['body_torso_px'] = [round(max(_torso.get(0) or [0.0]), 1), round(max(_torso.get(1) or [0.0]), 1)] if _pic else None
summary['body_release_skipped_frames'] = [r['clip_frame'] for r in rows if r.get('body_release_skipped')]
if ARM_POSE_L:
    summary['body_arm_pose_skipped'] = ['upperarm_l', 'forearm_l', 'elbow_l']
summary['body_limits'] = {'facing': a.body_facing, 'hands': a.body_hands, 'stride': a.body_stride, 'angle_deg': a.body_angle, 'angles_min': a.body_angles_min, 'limb_plane': a.body_plane, 'limb_picture': a.body_pic, 'elbow_picture_deg': a.body_elbow, 'judged_by': 'limb_picture+elbow_picture'}
if _bb_run:
    reasons.append(f"身體姿勢不符：連續的檢查格 {_bb_run}（原片 2D 關節對遊戲畫面，四肢或肩、髖線的方向，或手肘彎曲角度超過門檻），武器對了動作不對")
if summary['body_release_skipped_frames']:
    print(f"body: 合成放箭後不比對拉弦手手臂 {summary['body_release_skipped_frames']}（release_after {RELEASE_AFTER:g}）")
# What the numbers did not judge and a human must look at frame by frame (巡檢 2026-11-18): the acceptance still asks for
# them, so a clip that passes here is not done until they are seen.
_manual = []
if ARM_POSE_L:
    _manual.append('左臂改姿勢、需目視（flowhmr_styles.lua ARM_POSE_L）：左上臂、前臂、手肘和「雙手段左手握柄」不比對原片；逐格確認左手垂著、不碰刀、不穿模，揮刀時不僵硬')
if SKIP:
    summary['skipped_frames'] = sorted(k for k in keys if k in SKIP)
    _manual.append(f"第 {a.skip_frames} 格是融入英雄 idle 的混合段，不判（巡檢 2026-11-23）：目視確認開頭、結尾順接 idle")
if a.one_shot:
    summary['one_shot'] = True
if _PAINTED_BLADE and not size.get('grip_note'):
    size['grip_note'] = '握點未量：彩色刀只有刀身上色，黑色刀柄不在遮罩內'
if _PAINTED_BLADE:
    _manual.append('握點未量：逐格目視確認手握在刀柄上，不是刀身中段')
if summary.get('weapon_floor_frames'):
    _manual.append(f"地面夾限段（styles.WEAPON_FLOOR，第 {summary['weapon_floor_frames'][0]}～{summary['weapon_floor_frames'][-1]} 格）不比對原片：側面逐格目視刀平放在身旁、不入地，手腕不像骨折")
if summary['weapon_dropped_frames']:
    _manual.append(f"原片武器離手（第 {summary['weapon_dropped_frames'][0]} 格起不比對）：逐格目視確認遊戲裡武器也放開或掉落，不是一直握著")
# A line running out of the picture measured neither length nor grip (巡檢 2026-11-18): those frames are looked at.
summary['source_line_at_edge_frames'] = [r['clip_frame'] for r in rows if r.get('source_line_at_edge')]
if summary['source_line_at_edge_frames']:
    _manual.append(f"原片武器出畫（第 {'、'.join(str(x) for x in summary['source_line_at_edge_frames'])} 格不量長度和握點）：逐格目視確認長度和握點與遊戲一致")
summary['blend_check_frames'] = [r['clip_frame'] for r in rows if r.get('blend_pose_off')]
if summary['blend_check_frames']:
    _manual.append('片頭融入段姿勢差很多（' + '、'.join(
        f"第 {r['clip_frame']} 格：抬手差 {r['arm_raise_off_deg']}°、手高差 {r['hand_height_off']}" for r in rows if r.get('blend_pose_off'))
        + '）：逐格目視；看得出不對就改 styles 的 START_BLEND 重 bake')
summary['glove_side_mismatch_frames'] = [r['clip_frame'] for r in rows if (r.get('glove_hold') or {}).get('body_side_ok') is False]
summary['glove_unseen_frames'] = [r['clip_frame'] for r in rows if (r.get('glove_hold') or {}).get('unsure')]
if summary['glove_unseen_frames']:
    _manual.append(f"手套片兩隻手套都看不到（第 {'、'.join(str(x) for x in summary['glove_unseen_frames'])} 格）：持武器手逐格目視")
summary['glove_side_unmeasured_frames'] = [r['clip_frame'] for r in rows if r.get('glove_hold') and r['glove_hold'].get('body_side_ok') is None]
if summary['glove_side_mismatch_frames']:
    _manual.append(f"手套和人體左右對不上（第 {'、'.join(str(x) for x in summary['glove_side_mismatch_frames'])} 格：紅手套不在原片右腕、"
                   "或藍手套不在左腕）：持武器手不能用手套判，逐格目視哪隻手握；原片左右手戴反就改提示詞重拍")
# 手套和人體左右對不上的格太多就判不過（巡檢 2026-11-29）：伊達 GunRunKW 原片 31/40 格紅藍手套戴反、刀槍左右對調，
# 但武器角度只差 1.8° 以內，逐格角度看不出來。超過 --glove-mismatch-max（預設 20%，分母同通過率）就列進 clip_reasons。
summary['glove_side_mismatch_share'] = round(len(summary['glove_side_mismatch_frames']) / _judged, 3)
summary['glove_side_mismatch_max'] = a.glove_mismatch_max
if summary['glove_side_mismatch_share'] > a.glove_mismatch_max + 1e-9:
    reasons.append(f"手套和人體左右對不上 {len(summary['glove_side_mismatch_frames'])}/{_judged} 格，超過 {a.glove_mismatch_max:.0%}"
                   f"（第 {'、'.join(str(x) for x in summary['glove_side_mismatch_frames'])} 格）：原片紅藍手套戴反或刀槍左右對調，改提示詞重拍")
summary['end_on_unverified_frames'] = [r['clip_frame'] for r in rows if r['status'] == 'end_on_unverified']
summary['interp_check_frames'] = [r['clip_frame'] for r in rows if r['status'] == 'interp_check']
summary['interp_frames'] = sum(1 for r in rows if r.get('source_interp'))
if summary['interp_check_frames']:
    _manual.append('原片兩格之間擺動過快（' + '、'.join(
        f"第 {r['clip_frame']} 格：原片第 {r['source_interp']['frames'][0]} 格 {r['source_interp']['deg'][0]}°／第 {r['source_interp']['frames'][1]} 格 {r['source_interp']['deg'][1]}°"
        for r in rows if r['status'] == 'interp_check') + '）：逐格目視確認遊戲武器落在兩格之間')
if AXE_HEAD:
    # 協調者 2026-11-21: the size of a head-painted axe by hand, on the side-by-side video, the same frame and the same ruler.
    _manual.append('斧長量不到（只有斧頭上色）：在並排影片同一格，原片和遊戲都量整支斧子（含深色斧柄和柄尾）÷ 身高，差要在 10% 內')
# 命中格的出手方向（巡檢 2026-11-23）：HBFF HeroBodyFacesFront 的同一算法在綁定前先判（scripts/flowhmr_contact_facing.py）。
import flowhmr_contact_facing
_cf = flowhmr_contact_facing.contact_facing(ROOT, a.name, a.hero, armed, baked, weapon=True)
summary['contact_facing'] = _cf
if _cf and _cf.get('yaw_deg') is not None and not _cf.get('pass'):
    _what = '槍尖' if _cf.get('kind') == 'pole' else '出手'
    _msg = f"命中格（{_cf['slot']} {_cf['contact_s']:g} 秒）{_what}方向偏離正前方 {_cf['yaw_deg']:g}°（HBFF 上限 {flowhmr_contact_facing.LIMIT:g}°）"
    if _cf.get('known_off'):
        _manual.append(_msg + '：HBFF 列為已知偏離（KnownOff），只報警告；逐格目視')
    else:
        reasons.append(_msg + '：bake 要加 --face-frame／--face-strike（或 --face-turn）轉正')
# 武器相鄰格轉動（使用者 2026-12-01「新做法的槍還會莫名轉圈，我們沒檢查到」，巡檢）：遊戲武器每個 key 的姿勢（retarget json 的
# 軸加刃面／弦側，都用擷取者軀幹座標的 torso 和 face；face 先對軸正交化）相鄰兩 key 轉動超過 --step-max（預設 30°）就不過，列在
# summary.game_step。沒有 face 的 key 只算軸。刀只判刃面翻轉（繞刀軸的 roll：把前一 key 的刃面以最小轉動帶到這一 key 的軸，再量和這一
# key 刃面的夾角），槍和其他武器判全部轉動（巡檢 2026-12-01：快速揮刀時刀軸本來就會一格轉很多，要抓的是轉圈和翻面）。
def _game_aim_row():
    for _rd in ([os.path.join(os.environ['OM_TRIAL_DIR'], 'retargeted')] if os.environ.get('OM_TRIAL_DIR') else []) + [
            os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(a.frames_dir or os.path.join(DIAG_ROOT, f'{a.name}-{a.hero}')))), 'retargeted'),
            os.path.join(WORK, 'retargeted')]:
        try:
            _rj = json.load(open(os.path.join(_rd, f'{a.name}-{a.hero}.json'), encoding='utf-8'))
        except (OSError, ValueError):
            continue
        return _rj.get('weapon_aim_2' if a.offhand else 'weapon_aim')
    return None


_ga = _game_aim_row()
_STEP_ROLL_ONLY = ((a.weapon_type if a.offhand and a.weapon_type else CLIP_WEAPON) in ('katana', 'nodachi', 'tanto'))
if _ga and _ga.get('torso') and len(_ga['torso']) > 1:
    _L = np.asarray(_ga['torso'], np.float64)
    _F = _ga.get('face') or [None] * len(_L)
    _steps = []
    for _k in range(1, len(_L)):
        _a0, _a1 = _L[_k - 1] / np.linalg.norm(_L[_k - 1]), _L[_k] / np.linalg.norm(_L[_k])
        _f0, _f1 = _F[_k - 1], _F[_k]
        if _f0 and _f1:
            _g0 = np.asarray(_f0, np.float64) - _a0 * np.dot(_f0, _a0)
            _g1 = np.asarray(_f1, np.float64) - _a1 * np.dot(_f1, _a1)
            _g0, _g1 = _g0 / np.linalg.norm(_g0), _g1 / np.linalg.norm(_g1)
            _R0 = np.stack([_a0, _g0, np.cross(_a0, _g0)])
            _R1 = np.stack([_a1, _g1, np.cross(_a1, _g1)])
            _c = (np.trace(_R1 @ _R0.T) - 1.0) / 2.0
            if _STEP_ROLL_ONLY:
                _ax = np.cross(_a0, _a1)
                _s, _cc = np.linalg.norm(_ax), float(np.dot(_a0, _a1))
                _t = _g0 if _s < 1e-9 else (_g0 * _cc + np.cross(_ax / _s, _g0) * _s + (_ax / _s) * np.dot(_ax / _s, _g0) * (1.0 - _cc))
                _t = _t - _a1 * np.dot(_t, _a1)
                _c = float(np.dot(_t / np.linalg.norm(_t), _g1))
        elif _STEP_ROLL_ONLY:
            _c = 1.0
        else:
            _c = float(np.dot(_a0, _a1))
        _steps.append(round(float(np.degrees(np.arccos(np.clip(_c, -1.0, 1.0)))), 1))
    _over = [_k for _k, _v in enumerate(_steps, start=1) if _v > a.step_max]
    summary['game_step'] = {'max_deg': max(_steps), 'limit_deg': a.step_max, 'over_keys': _over,
                            'roll_only': _STEP_ROLL_ONLY,
                            'about': ('the blade face turned about the blade axis from the key before' if _STEP_ROLL_ONLY else 'the game weapon turned from the key before (axis and face)') + ', degrees; over the limit fails'}
    if _over:
        reasons.append(f"武器相鄰格轉動超過 {a.step_max:g}°：key {_over}（最大 {max(_steps)}°），遊戲武器一格轉太多或轉圈" if not _STEP_ROLL_ONLY else f"刀刃面相鄰格繞刀軸翻轉超過 {a.step_max:g}°：key {_over}（最大 {max(_steps)}°），刃面翻面")
summary['manual_checks'] = _manual
summary.update({'prop_colors': {'shaft': SHAFT, 'tip': TIP, 'from': 'arg' if a.prop_color is not None else ('json' if _COLORS else 'wood')}, 'soft_frames': soft, 'clip_pass': not reasons, 'clip_reasons': reasons, 'source_video': SOURCE_VIDEO})
json.dump({'summary': summary, 'rows': rows}, open(os.path.join(a.out, f'{OUT_NAME}_檢核.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(f"weapon check {OUT_NAME}: {summary['passed']}/{len(rows)} pass (at FlowHMR's view only: {summary['passed_at_view_frames']}), fail {summary['failed_frames']}, unsure {summary['unsure_frames']}, "
      f"max {summary['max_diff_deg']}, wrist over {summary['wrist_over_frames']}"
      + (f", string away {summary['string_away_frames']} (max {summary['string_to_chest_deg_max']})" if KIND == 'bow' else '')
      + (f", recoil (intended) {summary['recoil_frames']}" if summary['recoil_frames'] else '')
      + (f", tip reversed {summary['tip_reversed_frames']} ({summary['tip_checked']} checked)" if KIND != 'bow' else '')
      + (", size not measured (head-painted axe)" if AXE_HEAD else f", size {size['game_ratio']} vs {size['source_ratio']} ({size['frames']} frames)")
      + (f", grip {size['game_grip_share']} vs {size['source_grip_share']}" if KIND != 'bow' else '')
      + (f", jerk max {_g.get('jerk_max')} reversals {len(_g.get('reversal_frames', []))} roll jerk max {_g.get('roll_jerk_max')}" if _g else '')
      + f"; clip {'PASS' if summary['clip_pass'] else 'NOT PASS: ' + '; '.join(reasons)}"
      + (f"; 需目視：{'；'.join(summary['manual_checks'])}" if summary['manual_checks'] else ''))
