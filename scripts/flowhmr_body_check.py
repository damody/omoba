# 只判身體的逐格檢查（巡檢 2026-11-23）：給沒有武器的英雄（徒手、術士：果心居士、阿市、阿松等）。
# flowhmr_weapon_check.py 遇到 flowhmr_styles.lua 沒寫 weapon 的英雄會停下；`flowhmr_weapon_check.py --body-only` 轉到這支。
#
# 每 0.1 秒一格（30 fps 的 3 格），原片和遊戲比：
#   身體：和 flowhmr_weapon_check.py 的身體比對同一套規則與門檻。原片用 SAM-3D-Body 在原片畫面上的 2D 關節
#         （scripts/flowhmr_sam2d.py，快取在 target/flowhmr/sam2d/），遊戲用 diag 相機投影的骨頭。每段肢體（上臂、前臂、
#         大腿、小腿）和肩線、髖線在畫面上的方向（--body-pic 0.45），加上手臂橫在畫面上時的手肘角度（--body-elbow 32°）。
#   手部（施法片的手勢）：雙手距離、左右手腕高度，畫面上量，除以軀幹長（脖子到兩髖中點），原片對遊戲。
#         門檻（--hands-apart、--hand-height）用已交付片回測定出，見 docs/character_pipeline/weapon-in-mocap.md。
# 判定（照有武器片的身體規則）：融入段以後，連續兩個檢查格身體不符，整支不過；不另訂通過比例。
# 抖動：遊戲兩條前臂方向的二次差與來回擺動，門檻和武器軸向一樣（Idle／Move 片 3°、10%；其他片只判來回擺動 15%）。
# 接縫：Idle／Move 片（--one-shot 除外）最後一格回第一格，前臂一格轉角比平常多出 3° 以上不過。
# 秒數：照片名判（Idle6→6 秒、Idle10→10 秒、其他 Idle／Walk／Run→4 秒），差 5% 以上不過；Attack／Critical／Cast（含 Gun 前綴）是
#       使用者規格「≤2 秒」，只設上限，超過 2 秒 5% 以上不過（巡檢 2026-11-29，取代舊的 Attack 1.2 秒、Critical 2.03 秒）；
#       其他片名或 --seconds 0 只記錄。
#
#   python -I scripts/flowhmr_body_check.py --name Fh_KashinKoji_Idle6X --hero kashin_koji --out <dir>
#       [--frames-dir <diag>] [--skip-frames 0-11,170-180] [--one-shot] [--seconds 6]
import argparse
import json
import math
import os
import re
import subprocess
import sys

import cv2
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(ROOT, 'target', 'flowhmr')
ap = argparse.ArgumentParser()
ap.add_argument('--name', required=True)
ap.add_argument('--hero', required=True)
ap.add_argument('--out', required=True, help='output folder')
ap.add_argument('--frames-dir', default=None, help='the diag render (default target/flowhmr/diag/<name>-<hero>)')
ap.add_argument('--every', type=int, default=3, help='clip frames between checks (3 = 0.1 s at 30 fps)')
ap.add_argument('--skip-frames', default='', help='clip frames not judged, "A-B,C-D" (the blend into the hero idle, 巡檢 2026-11-23)')
ap.add_argument('--one-shot', action='store_true', help='idle_2 / idle_3: played once, the loop seam is not judged')
ap.add_argument('--seconds', type=float, default=None, help='the expected length; default from the clip name, 0 records only')
ap.add_argument('--body-pic', type=float, default=0.45, help='a limb or the shoulder/hip line on the picture, source against game (as flowhmr_weapon_check.py)')
ap.add_argument('--body-elbow', type=float, default=32.0, help='an elbow angle on the picture where the arm lies across it, degrees (as flowhmr_weapon_check.py)')
ap.add_argument('--hands-apart', type=float, default=0.35, help='the hands apart over the torso length on the picture, game against source '
                '(B 2026-11-23: over the delivered clips past the start blend, two checked frames in a row reach 0.26 at most)')
ap.add_argument('--bake-limb-deg', type=float, default=10.0, help='ARM_POSE_L clips: the game\'s left upper arm and forearm against '
                'the bake\'s own (baked json arm_pose_l.left_arm, flowhmr_to_library.py), degrees in the torso\'s frame (巡檢 2026-11-29 (c); '
                'Critical3A measured 2-4)')
ap.add_argument('--donor-limb-deg', type=float, default=26.0, help='ARM_POSE_L clips: the left upper arm and forearm against the '
                'designed target (donor frame + the clip\'s own shoulder sway + ARM_ABDUCT) in the torso\'s frame, degrees (26 = the '
                'picture limit 0.45 as a turn of a unit vector; 巡檢 2026-11-29)')
ap.add_argument('--hand-height', type=float, default=0.35, help='each wrist over the hips middle, over the torso length on the picture, game against source '
                '(B 2026-11-23: the delivered clips reach 0.30 at most, two frames in a row)')
ap.add_argument('--settle-float', type=float, default=3.0, help='the bake --settle span: the lower ankle more than this many cm '
                'over its height on the rest of the clip is a foot off the floor, under it by as much a foot through it')
ap.add_argument('--settle-slip', type=float, default=0.10, help='the bake --settle span: a planted foot (the lower, within 3 cm) '
                'drifting more than this share of the leg length over its stance fails')
ap.add_argument('--jerk-still', type=float, default=3.0, help='Idle / Move clips: the largest second difference of a forearm direction, degrees')
ap.add_argument('--reversal-still', type=float, default=0.10, help='Idle / Move clips: share of frames whose forearm turn reverses the one before')
ap.add_argument('--reversal', type=float, default=0.15, help='other clips: the same share')
ap.add_argument('--no-sam2d', action='store_true', help='do not run SAM-3D-Body for missing source frames (use the cache only)')
a = ap.parse_args()

# ---- inputs (as flowhmr_weapon_check.py) ------------------------------------------------------------------------------
# A private trial's bake (OM_TRIAL_BAKED, the folder the private clip.lua copies bake into; B 2026-11-24, 巡檢核准): its
# face_ramp is what the game body was turned by. Read from the shared baked/ instead, a C trial's ramp went undone and
# 山縣 CriticalT2 C 6, 9 read as the body off. Unset, the shared baked/ as before.
BAKED_DIR = os.environ.get('OM_TRIAL_BAKED') or os.path.join(WORK, 'baked')
baked = json.load(open(os.path.join(BAKED_DIR, a.name + '.json'), encoding='utf-8'))
speed = baked.get('speed') or {}
fps = float(baked.get('fps') or 30)
first = speed['source_first'] if isinstance(speed.get('source_first'), (int, float)) else (baked.get('first') or 0)
step = speed['source_step'] if isinstance(speed.get('source_step'), (int, float)) else 1.0
mapped = speed.get('source_frames') if baked.get('retime') and isinstance(speed.get('source_frames'), list) else None
synth = os.path.join(WORK, 'motions', a.name + '.synth.json')
mirror = os.path.isfile(synth) and json.load(open(synth, encoding='utf-8')).get('mirror') is True
_st = baked.get('start') or {}
_rt = baked.get('retime') or {}
BLEND_OUT = min(5.0, float(_st.get('frames') or 0) / float(_rt.get('windup_rate') or (step if step else 1.0) or 1.0))
# 起手前段被 retime 切掉的片（retime.source[0] > trimmed[0]，巡檢 2026-11-29 (ii)，伊達 Critical3A）：bake 自己定融入長度
# （起手 1/3、至少 4 格 × windup_rate），--start-blend 管不到。身體和手高的豁免照實際融入的片段格數，不受上面 5 格上限；
# 武器照判。其他片和 BLEND_OUT 相同。
_rt_src, _rt_trim = (_rt.get('source') or [None])[0], (_rt.get('trimmed') or [None])[0]
BODY_BLEND_OUT = (float(_st.get('frames') or 0) / float(_rt.get('windup_rate') or 1.0)
                  if (_rt_src is not None and _rt_trim is not None and _rt_src > _rt_trim and _st.get('frames')) else BLEND_OUT)
# 片尾收腳段（bake --settle，巡檢 2026-11-29 同意，katana2h：伊達 GunDashKW 原片停在弓步，收腳是補出來的）：bake 在 retime
# 之前對原片最後 settle.frames 格做，所以片段格是「對應原片格落在最後 settle.frames 格內」的那些（speed.source_frames 換算）。
# 這段身體比對只記錄、不判，只算這段，不往前延伸；另外判腳（下方 settle_feet）。
_se = baked.get('settle') or {}
_sf_all = speed.get('source_frames') if isinstance(speed.get('source_frames'), list) else None
SETTLE_FROM = None
if _se.get('frames'):
    _n_all = len(_sf_all) if _sf_all else int(baked.get('frames') or 0)
    _src_of = (lambda k_: float(_sf_all[k_])) if _sf_all else (lambda k_: float(baked.get('first') or 0) + k_)
    _ins = [k_ for k_ in range(_n_all) if _src_of(k_) > _src_of(_n_all - 1) - float(_se['frames'])]
    SETTLE_FROM = min(_ins) if _ins else None
_flow30 = os.path.join(ROOT, 'third_party', 'flowhmr', 'output', a.name, a.name + '_30fps.mp4')
SOURCE_VIDEO = _flow30 if os.path.isfile(_flow30) else os.path.join(WORK, 'videos', a.name + '.mp4')
_c = cv2.VideoCapture(SOURCE_VIDEO)
SRC_W = float(_c.get(cv2.CAP_PROP_FRAME_WIDTH))
_c.release()
assert SRC_W > 0, f'no source video {SOURCE_VIDEO}'

frames_dir = a.frames_dir or os.path.join(WORK, 'diag', f'{a.name}-{a.hero}')
render = json.load(open(os.path.join(frames_dir, 'render.json'), encoding='utf-8'))
armed = render.get('diag_armed') or {}
assert armed, 'render.json has no diag_armed: run `flowhmr_clip.lua diag` again'
cam = render['diag_frames']['cameras']['armed']


def source_frame30(k):
    return float(mapped[min(k, len(mapped) - 1)]) if mapped else first + k * step


def project(p):
    d = [p[i] - cam['p'][i] for i in range(3)]
    z = sum(d[i] * cam['x'][i] for i in range(3))
    if z <= 1e-3:
        return None
    x = sum(d[i] * cam['y'][i] for i in range(3))
    y = sum(d[i] * cam['z'][i] for i in range(3))
    f = (cam['w'] / 2) / math.tan(math.radians(cam['fov']) / 2)
    return (cam['w'] / 2 + x / z * f, cam['h'] / 2 - y / z * f)


os.makedirs(a.out, exist_ok=True)
keys = sorted(int(k) for k in armed)
SKIP = set()
for _part in filter(None, (x_.strip() for x_ in a.skip_frames.split(','))):
    _lo, _, _hi = _part.partition('-')
    SKIP.update(range(int(_lo), int(_hi or _lo) + 1))
picks = [k for k in keys if k % a.every == 0 and k not in SKIP]

# ---- body (the same joints, limbs and limits as flowhmr_weapon_check.py) ------------------------------------------------
GAME_B = {'pelvis': 'pelvis', 'hip_l': 'thigh_l', 'hip_r': 'thigh_r', 'knee_l': 'calf_l', 'knee_r': 'calf_r', 'ankle_l': 'foot_l',
          'ankle_r': 'foot_r', 'neck': 'neck_01', 'head': 'head', 'sh_l': 'upperarm_l', 'sh_r': 'upperarm_r', 'el_l': 'lowerarm_l',
          'el_r': 'lowerarm_r', 'wr_l': 'hand_l', 'wr_r': 'hand_r'}
BODY_SEGS = {'upperarm_l': ('sh_l', 'el_l'), 'forearm_l': ('el_l', 'wr_l'), 'upperarm_r': ('sh_r', 'el_r'), 'forearm_r': ('el_r', 'wr_r'),
             'thigh_l': ('hip_l', 'knee_l'), 'shin_l': ('knee_l', 'ankle_l'), 'thigh_r': ('hip_r', 'knee_r'), 'shin_r': ('knee_r', 'ankle_r'),
             'shoulders': ('sh_l', 'sh_r'), 'hips': ('hip_l', 'hip_r')}
BODY_SHORT = 0.35


def _swap(name):
    return name[:-2] + ('_r' if name.endswith('_l') else '_l') if name[-2:] in ('_l', '_r') else name


# 漸進轉正（bake --face-ramp，報告 face_ramp）：漸進期間遊戲身體比最終轉正少轉，少的角度是 bake 參數算得出來的已知值。
# 比對前逐格繞骨盆垂直軸扣回，不移動診斷相機（巡檢 2026-11-24）。片段格 k 的權重 w 是 from_frame→to_frame 的 smoothstep，
# 遊戲座標下（繞 +Z）把漸進版轉回最終轉正要轉 -(1-w)·turned_deg：阿市 CriticalQ2R 對已交付 CriticalQ2 逐格擬合，扣回後骨頭殘差 ≤0.3 cm。
RAMP = baked.get('face_ramp') or None


def ramp_yaw(k):
    if not RAMP:
        return 0.0
    lo, hi = RAMP['from_frame'], RAMP['to_frame']
    if k >= hi:
        return 0.0
    x = 0.0 if k <= lo else (k - lo) / max(hi - lo, 1e-9)
    return -(1.0 - x * x * (3 - 2 * x)) * float(RAMP['turned_deg'])


def unramp(k, bn):
    yaw = ramp_yaw(k)
    if not yaw or 'pelvis' not in bn:
        return bn
    c_, s_ = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    px, py = bn['pelvis']['p'][0], bn['pelvis']['p'][1]
    out = {}
    for b_, r_ in bn.items():
        x0, y0 = r_['p'][0] - px, r_['p'][1] - py
        out[b_] = dict(r_, p=(x0 * c_ - y0 * s_ + px, x0 * s_ + y0 * c_ + py, r_['p'][2]))
    return out


def game_pic(k):
    bn = (armed.get(str(k)) or {}).get('bones') or {}
    if not all(b in bn for b in GAME_B.values()):
        return None
    bn = unramp(k, bn)
    out = {}
    for name, b in GAME_B.items():
        q = project(bn[b]['p'])
        if q is None:
            return None
        out[name] = np.asarray(q, np.float64)
    return out


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import flowhmr_sam2d  # noqa: E402
_sam_frames = sorted({round(source_frame30(k_)) for k_ in picks})
SAM2D = flowhmr_sam2d.load(a.name)
if any(str(t_) not in SAM2D for t_ in _sam_frames) and not a.no_sam2d:
    subprocess.run([sys.executable, '-I', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'flowhmr_sam2d.py'), '--name', a.name,
                    '--frames', ','.join(str(t_) for t_ in _sam_frames)], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    SAM2D = flowhmr_sam2d.load(a.name)


def src_pic(k):
    p_ = SAM2D.get(str(round(source_frame30(k))))
    if not p_:
        return None
    return {(_swap(n_) if mirror else n_): np.array([SRC_W - v_[0], v_[1]] if mirror else v_, np.float64) for n_, v_ in p_.items()}


def _ang(u, v):
    nu, nv = np.linalg.norm(u), np.linalg.norm(v)
    if nu < 1e-9 or nv < 1e-9:
        return None
    return math.degrees(math.acos(max(-1.0, min(1.0, float(np.dot(u, v) / (nu * nv))))))


def _torso(q_):
    return float(np.linalg.norm(q_['neck'] - (q_['hip_l'] + q_['hip_r']) / 2))


_pic, _qs = {}, {}
for k_ in picks:
    sp_, gp_ = src_pic(k_), game_pic(k_)
    if sp_ and gp_ and all(n_ in sp_ for ab_ in BODY_SEGS.values() for n_ in ab_) and 'neck' in sp_:
        _qs[k_] = (sp_, gp_)
        _pic[k_] = ({nm_: sp_[b_] - sp_[a_] for nm_, (a_, b_) in BODY_SEGS.items()},
                    {nm_: gp_[b_] - gp_[a_] for nm_, (a_, b_) in BODY_SEGS.items()})
_torso_px = {side_: [_torso(q_[side_]) for q_ in _qs.values()] for side_ in (0, 1)}
_full = {}
for side_ in (0, 1):
    for nm_ in BODY_SEGS:
        if nm_ in ('shoulders', 'hips'):
            _full[side_, nm_] = max(_torso_px.get(side_) or [0.0])
            continue
        _pair = (nm_, nm_[:-1] + ('r' if nm_.endswith('l') else 'l'))
        _full[side_, nm_] = max([float(np.linalg.norm(v_[side_][x_])) for v_ in _pic.values() for x_ in _pair] or [0.0])


def hand_metrics(q_):
    # On the picture over the torso length (neck to the hips' middle): the hands apart, and each wrist above the hips'
    # middle (+ up; the picture's y runs down).
    t_ = _torso(q_)
    if t_ < 1e-6:
        return None
    mid_ = (q_['hip_l'] + q_['hip_r']) / 2
    return {'hands_apart': float(np.linalg.norm(q_['wr_l'] - q_['wr_r'])) / t_,
            'hand_height_l': float(mid_[1] - q_['wr_l'][1]) / t_, 'hand_height_r': float(mid_[1] - q_['wr_r'][1]) / t_}


# The weapon arm raised off the floor over a span (flowhmr_styles.lua WEAPON_FLOOR, B 2026-11-29, 巡檢: 伊達 DeathKW, the
# bake turns that arm up at the shoulder where the video's hand lies on the floor): there its upper arm, forearm, elbow, hand
# height and the hands' spacing are not compared with the video; the rest of the body is.
def _weapon_floor(name):
    p_ = os.environ.get('OM_FLOWHMR_STYLES') or os.path.join(ROOT, 'scripts', 'flowhmr_styles.lua')
    txt_ = open(p_, encoding='utf-8').read()
    m_ = re.search(r'M\.WEAPON_FLOOR\s*=\s*\{(.*)\}\s*$', txt_, re.M)
    v_ = m_ and re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r'\s*=\s*\{([^}]*)\}', m_.group(1))
    if not v_:
        return None
    f_ = dict(re.findall(r'([a-z]+)\s*=\s*([0-9.]+)', v_.group(1)))
    side_ = re.search(r"side\s*=\s*'(l|r|both)'", v_.group(1))
    return {'from': float(f_['from']), 'to': float(f_['to']), 'side': side_.group(1) if side_ else 'r'}


FLOOR = _weapon_floor(a.name)
# 左臂改姿勢（flowhmr_styles.lua ARM_POSE_L，巡檢 2026-11-29 (c)）：左臂換成 donor 那格的姿勢，原片是雙手握刀，比原片沒有意義。
# 改和設計好的目標比 3D（軀幹座標：右、上、前）。目標照 flowhmr_to_library.py --arm-pose-l／--arm-abduct 的做法：donor 那格的
# 左臂，乘上本片左上臂（相對自己整段平均方向）的擺動的 follow 次方，再繞「下 × 外」軸外展 ARM_ABDUCT 度；刻意的設定不算錯，
# 融入或 IK 拉走的才抓得到。雙手距離只記錄。
ARM_SKIP = ['upperarm_l', 'forearm_l', 'elbow_l', 'hand_height_l', 'hands_apart']


def _styles_text():
    p_ = os.environ.get('OM_FLOWHMR_STYLES') or os.path.join(ROOT, 'scripts', 'flowhmr_styles.lua')
    return '\n'.join(l_.split('--', 1)[0] for l_ in open(p_, encoding='utf-8').read().splitlines())


def _nz(v):
    return v / np.linalg.norm(v)


def _smpl_torso(j_):
    r_ = _nz(j_[17] - j_[16])
    u_ = j_[12] - j_[0]; u_ = _nz(u_ - r_ * float(u_ @ r_))
    return np.stack([r_, u_, -np.cross(r_, u_)])


def _rot(axis_, deg_):
    # Rodrigues: a turn of deg_ about axis_ (unit), as a matrix.
    x_, y_, z_ = _nz(np.asarray(axis_, np.float64)); t_ = math.radians(deg_); c_, s_ = math.cos(t_), math.sin(t_)
    K_ = np.array([[0, -z_, y_], [z_, 0, -x_], [-y_, x_, 0]])
    return np.eye(3) + s_ * K_ + (1 - c_) * (K_ @ K_)


def _turn_between(a_, b_, share_):
    # share_ of the least turn taking unit a_ onto unit b_, as a matrix.
    ax_ = np.cross(a_, b_)
    if np.linalg.norm(ax_) < 1e-9:
        return np.eye(3)
    return _rot(ax_, share_ * math.degrees(math.acos(max(-1.0, min(1.0, float(a_ @ b_))))))


def _arm_donor(name):
    txt_ = _styles_text()
    m_ = re.search(r'M\.ARM_POSE_L\s*=\s*\{([^}]*)\}', txt_)
    v_ = m_ and re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r"\s*=\s*'([A-Za-z0-9_]+)@(\d+)(?::([0-9.]+))?'", m_.group(1))
    if not v_:
        return None
    ab_ = re.search(r'M\.ARM_ABDUCT\s*=\s*\{(.*)\}\s*$', txt_, re.M)
    ab_ = ab_ and re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r'\s*=\s*\{\s*([-0-9.]+)\s*,', ab_.group(1))
    J_ = np.asarray(np.load(os.path.join(WORK, 'motions', v_.group(1) + '.npz'))['local_joints_positions'], np.float64)
    j_ = J_[min(int(v_.group(2)), len(J_) - 1)]
    T_ = _smpl_torso(j_)
    own_ = np.asarray(np.load(os.path.join(WORK, 'motions', name + '.npz'))['local_joints_positions'], np.float64)
    oua_ = np.stack([_nz(_smpl_torso(x_) @ (x_[18] - x_[16])) for x_ in own_])
    return {'donor': v_.group(1), 'frame': int(v_.group(2)), 'follow': float(v_.group(3) or 0.0), 'abduct_deg': float(ab_.group(1)) if ab_ else 0.0,
            'ua': _nz(T_ @ (j_[18] - j_[16])), 'fa': _nz(T_ @ (j_[20] - j_[18])), 'arm': T_ @ (j_[20] - j_[16]),
            'torso_len': float(np.linalg.norm(j_[12] - (j_[1] + j_[2]) / 2)), 'own_ua': oua_, 'own_J': own_}


ARM_DONOR = _arm_donor(a.name)
if ARM_DONOR is not None:
    # The clip's own upper arm about its average over the frames the clip plays (the bake's sway reference).
    _src_all = [source_frame30(k_) for k_ in keys]
    _lo, _hi = int(math.floor(min(_src_all))), int(math.ceil(max(_src_all)))
    ARM_DONOR['own_mean'] = _nz(ARM_DONOR['own_ua'][max(0, _lo):_hi + 1].mean(axis=0))
    # ARM_ABDUCT: a positive turn carries the hanging left arm out to its side (-right), about down x outward.
    _ab = _rot(np.cross([0.0, -1.0, 0.0], [-1.0, 0.0, 0.0]), ARM_DONOR['abduct_deg'])
    if (_ab @ np.array([0.0, -1.0, 0.0]))[0] > 0:
        _ab = _ab.T
    ARM_DONOR['abduct_m'] = _ab


# 遊戲對 bake（巡檢 2026-11-29 (c) 改）：bake 報告 arm_pose_l.left_arm 是 flowhmr_to_library.py 對 bake 出來的 library 骨架量的，
# 和遊戲 diag 是兩份資料，不是自己比自己。沒有這份（舊 bake）或格數和 bake 不同時，不退回別的比法，判無法量、片子不過。
ARM_BAKE = None
if ARM_DONOR is not None:
    _la = (baked.get('arm_pose_l') or {}).get('left_arm')
    if _la and len(_la.get('upper') or []) == int(baked.get('frames') or -1):
        ARM_BAKE = {k_: np.asarray(v_, np.float64) if k_ in ('upper', 'fore') else v_ for k_, v_ in _la.items()}


def _arm_bake(k_):
    if ARM_BAKE is None or not 0 <= k_ < len(ARM_BAKE['upper']):
        return None
    return {'upperarm_l': _nz(ARM_BAKE['upper'][k_]), 'forearm_l': _nz(ARM_BAKE['fore'][k_]), 'elbow_l': float(ARM_BAKE['elbow_deg'][k_]),
            'hand_height_l': float(ARM_BAKE['hand_height'][k_])}


def _arm_target(k_):
    D_ = ARM_DONOR
    s_ = int(np.clip(round(source_frame30(k_)), 0, len(D_['own_ua']) - 1))
    R_ = D_['abduct_m'] @ _turn_between(D_['own_mean'], D_['own_ua'][s_], D_['follow'])
    j_ = D_['own_J'][s_]; T_ = _smpl_torso(j_); tl_ = float(np.linalg.norm(j_[12] - (j_[1] + j_[2]) / 2))
    sh_ = T_ @ (j_[16] - (j_[1] + j_[2]) / 2) / tl_
    ua_, fa_ = R_ @ D_['ua'], R_ @ D_['fa']
    return {'upperarm_l': ua_, 'forearm_l': fa_, 'elbow_l': math.degrees(math.acos(max(-1.0, min(1.0, float(-ua_ @ fa_))))),
            'hand_height_l': float(sh_[1] + (R_ @ D_['arm'])[1] / D_['torso_len'])}


def _arm_game(k_):
    bn_ = (armed.get(str(k_)) or {}).get('bones') or {}
    need_ = ('upperarm_l', 'upperarm_r', 'lowerarm_l', 'hand_l', 'neck_01', 'pelvis', 'thigh_l', 'thigh_r')
    if not all(b_ in bn_ for b_ in need_):
        return None
    P_ = lambda b_: np.asarray(bn_[b_]['p'], np.float64)
    r_ = _nz(P_('upperarm_r') - P_('upperarm_l'))
    u_ = P_('neck_01') - P_('pelvis'); u_ = _nz(u_ - r_ * float(u_ @ r_))
    T_ = np.stack([r_, u_, np.cross(r_, u_)])  # UE is left-handed: right x up is the front
    hm_ = (P_('thigh_l') + P_('thigh_r')) / 2; tl_ = float(np.linalg.norm(P_('neck_01') - hm_))
    ua_, fa_ = _nz(T_ @ (P_('lowerarm_l') - P_('upperarm_l'))), _nz(T_ @ (P_('hand_l') - P_('lowerarm_l')))
    return {'upperarm_l': ua_, 'forearm_l': fa_, 'elbow_l': math.degrees(math.acos(max(-1.0, min(1.0, float(-ua_ @ fa_))))),
            'hand_height_l': float(T_[1] @ (P_('hand_l') - hm_)) / tl_}
FLOOR_SKIP = ['upperarm_{0}', 'forearm_{0}', 'elbow_{0}', 'hand_height_{0}', 'hands_apart']
rows = []
for k_ in picks:
    r_ = {'clip_frame': k_, 'source_frame30': round(source_frame30(k_), 2), 'body_pic': None, 'body_over': [], 'body_bad': False}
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
        r_['body_over'] = [nm_ for nm_, d_ in pic_.items() if d_ > a.body_pic]
        _sq, _gq = _qs[k_]
        r_['body_elbow_pic_deg'] = {s_: [None if (x_ := _ang(q_['sh_' + s_] - q_['el_' + s_], q_['wr_' + s_] - q_['el_' + s_])) is None else round(x_, 1)
                                         for q_ in (_sq, _gq)] for s_ in ('l', 'r')}
        for s_ in ('l', 'r'):
            _ea = r_['body_elbow_pic_deg'][s_]
            _ua, _fa = 'upperarm_' + s_, 'forearm_' + s_
            if None in _ea or min(_full[0, _ua], _full[1, _ua], _full[0, _fa], _full[1, _fa]) < 1e-6:
                continue
            _lf = min(float(np.linalg.norm(_pic[k_][x_][_ua])) / _full[x_, _ua] for x_ in (0, 1))
            _lf = min(_lf, min(float(np.linalg.norm(_pic[k_][x_][_fa])) / _full[x_, _fa] for x_ in (0, 1)))
            if _lf >= 0.7 and abs(_ea[0] - _ea[1]) > a.body_elbow:
                r_['body_over'].append('elbow_' + s_)
        hs_, hg_ = hand_metrics(_sq), hand_metrics(_gq)
        if hs_ and hg_:
            r_['hands'] = {m_: [round(hs_[m_], 3), round(hg_[m_], 3)] for m_ in hs_}
            if abs(hg_['hands_apart'] - hs_['hands_apart']) > a.hands_apart:
                r_['body_over'].append('hands_apart')
            for s_ in ('l', 'r'):
                if abs(hg_['hand_height_' + s_] - hs_['hand_height_' + s_]) > a.hand_height:
                    r_['body_over'].append('hand_height_' + s_)
        if FLOOR and FLOOR['from'] <= k_ / fps <= FLOOR['to']:
            r_['body_floor_skipped'] = sorted({x_.format(s_) for s_ in (('l', 'r') if FLOOR['side'] == 'both' else (FLOOR['side'],)) for x_ in FLOOR_SKIP})
            r_['body_over'] = [nm_ for nm_ in r_['body_over'] if nm_ not in r_['body_floor_skipped']]
        if ARM_DONOR is not None:
            r_['arm_pose_skipped'] = [nm_ for nm_ in r_['body_over'] if nm_ in ARM_SKIP]
            r_['body_over'] = [nm_ for nm_ in r_['body_over'] if nm_ not in ARM_SKIP]
            ag_, at_ = _arm_game(k_), _arm_bake(k_)
            if ag_ is not None and at_ is not None:
                dv_ = {nm_: round(math.degrees(math.acos(max(-1.0, min(1.0, float(ag_[nm_] @ at_[nm_]))))), 1) for nm_ in ('upperarm_l', 'forearm_l')}
                dv_['elbow_l'] = round(abs(ag_['elbow_l'] - at_['elbow_l']), 1)
                dv_['hand_height_l'] = round(abs(ag_['hand_height_l'] - at_['hand_height_l']), 3)
                r_['arm_pose_target_off'] = dv_
                lim_ = {'upperarm_l': a.bake_limb_deg, 'forearm_l': a.bake_limb_deg, 'elbow_l': a.body_elbow, 'hand_height_l': a.hand_height}
                r_['body_over'] += [nm_ + '_bake' for nm_, d_ in dv_.items() if d_ > lim_[nm_]]
            else:
                r_['arm_pose_target_off'] = None
                r_['arm_pose_unmeasured'] = True
        r_['body_bad'] = bool(k_ >= BODY_BLEND_OUT and (SETTLE_FROM is None or k_ < SETTLE_FROM) and r_['body_over'])
        if SETTLE_FROM is not None and k_ >= SETTLE_FROM:
            r_['settle'] = True
    else:
        r_['body_unmeasured'] = True
    rows.append(r_)

reasons, manual = [], []
if ARM_DONOR is not None:
    manual.append(f"左臂改姿勢（styles.ARM_POSE_L，donor {ARM_DONOR['donor']} 第 {ARM_DONOR['frame']} 格，跟本片肩擺 {ARM_DONOR['follow']:g}，"
                  f"外展 {ARM_DONOR['abduct_deg']:g}°）：左上臂、左前臂、左肘、左手高和 bake 自己的左臂比 3D，雙手距離只記錄；逐格目視左手垂著、不碰刀、不穿模")
    _apu = [r['clip_frame'] for r in rows if r.get('arm_pose_unmeasured')]
    if ARM_BAKE is None:
        reasons.append('左臂改姿勢：bake 報告沒有 arm_pose_l.left_arm（舊 bake）或格數和 bake 不同，左臂無法和 bake 比，要用現行 flowhmr_to_library.py 重 bake')
    elif _apu:
        reasons.append(f'左臂改姿勢：檢查格 {_apu} 遊戲或 bake 缺左臂骨頭，無法比')
if FLOOR:
    manual.append(f"地面夾限段（styles.WEAPON_FLOOR，{FLOOR['from']:g}～{FLOOR['to']:g} 秒）持武器手臂抬離地面，不比對原片的上臂、前臂、手肘、手高和雙手距離：側面逐格目視手和刀都在地面上、不像骨折")
_bb_run = [r['clip_frame'] for i, r in enumerate(rows) if r['body_bad'] and any(0 <= j < len(rows) and rows[j]['body_bad'] for j in (i - 1, i + 1))]
if _bb_run:
    reasons.append(f"身體姿勢不符：連續的檢查格 {_bb_run}（原片 2D 關節對遊戲畫面，四肢或肩、髖線的方向、手肘彎曲角度、雙手距離或手高超過門檻）")
# 收腳段的腳（巡檢 2026-11-29）：每一格取較低那隻腳踝的高度，對照片子其他格著地時的中位數；高出 --settle-float cm 是浮空、
# 低於同樣的量是穿地。較低且在最低腳 3 cm 內的腳算著地，一段連續著地期間的水平漂移除以腿長，超過 --settle-slip 不過。
settle_feet = None
if SETTLE_FROM is not None:
    _fz = {}
    for k_ in keys:
        bn_ = (armed.get(str(k_)) or {}).get('bones') or {}
        if all(x_ in bn_ for x_ in ('foot_l', 'foot_r', 'thigh_l', 'calf_l')):
            _fz[k_] = bn_
    _low = {k_: min(b_['foot_l']['p'][2], b_['foot_r']['p'][2]) for k_, b_ in _fz.items()}
    _rest = [v_ for k_, v_ in _low.items() if k_ < SETTLE_FROM]
    _leg = [float(np.linalg.norm(np.subtract(b_['thigh_l']['p'], b_['calf_l']['p'])) + np.linalg.norm(np.subtract(b_['calf_l']['p'], b_['foot_l']['p']))) for b_ in _fz.values()]
    if _rest and _leg:
        _ref, _legm = float(np.median(_rest)), float(np.median(_leg))
        _sk = [k_ for k_ in sorted(_fz) if k_ >= SETTLE_FROM]
        _float = [k_ for k_ in _sk if _low[k_] > _ref + a.settle_float]
        _sink = [k_ for k_ in _sk if _low[k_] < _ref - a.settle_float]
        _slip, _run, _prev = {}, {}, None
        for k_ in _sk:
            b_ = _fz[k_]
            for s_ in ('l', 'r'):
                o_ = 'r' if s_ == 'l' else 'l'
                z_, zo_ = b_['foot_' + s_]['p'][2], b_['foot_' + o_]['p'][2]
                if z_ <= zo_ and z_ <= _low[k_] + 3.0:
                    if s_ not in _run:
                        _run[s_] = (k_, b_['foot_' + s_]['p'])
                    k0_, p0_ = _run[s_]
                    d_ = float(np.hypot(b_['foot_' + s_]['p'][0] - p0_[0], b_['foot_' + s_]['p'][1] - p0_[1])) / _legm
                    if d_ > _slip.get(s_, (0.0, None))[0]:
                        _slip[s_] = (d_, k_)
                else:
                    _run.pop(s_, None)
        settle_feet = {'ref_ankle_cm': round(_ref, 1), 'leg_cm': round(_legm, 1),
                       'low_ankle_cm': {str(k_): round(_low[k_], 1) for k_ in _sk},
                       'float_frames': _float, 'sink_frames': _sink,
                       'slip_share': {s_: [round(v_[0], 3), v_[1]] for s_, v_ in _slip.items()}}
        if _float:
            reasons.append(f"收腳段腳浮空：第 {_float} 格較低的腳踝高出其他格著地時 {a.settle_float:g} cm 以上")
        if _sink:
            reasons.append(f"收腳段腳穿地：第 {_sink} 格較低的腳踝低於其他格著地時 {a.settle_float:g} cm 以上")
        _sl = [f"{'左' if s_ == 'l' else '右'}腳 {v_[0]:.0%}（第 {v_[1]} 格）" for s_, v_ in _slip.items() if v_[0] > a.settle_slip]
        if _sl:
            reasons.append(f"收腳段著地腳滑移超過腿長 {a.settle_slip:.0%}：" + '、'.join(_sl))
    else:
        reasons.append('收腳段量不到腳（diag 沒有 foot／thigh／calf 骨頭），不能當作通過')
    manual.append(f"片尾收腳段（bake --settle，第 {SETTLE_FROM} 格起）身體只記錄、不比原片：並排影片目視收腳自然、不滑步")
_unm = [r['clip_frame'] for r in rows if r.get('body_unmeasured')]
if len(_unm) > len(rows) / 3:
    reasons.append(f"身體量不到的格太多：{len(_unm)}/{len(rows)}（{_unm}），原片關節或遊戲骨頭缺")
elif _unm:
    manual.append(f"身體量不到（第 {'、'.join(str(x) for x in _unm)} 格）：在並排影片逐格目視")


# ---- smoothness: the game's forearm directions, frame by frame (as the weapon axis in flowhmr_weapon_check.py) -----------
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
    steps = np.degrees(np.arccos(np.clip(np.sum(L[1:] * L[:-1], axis=1), -1.0, 1.0)))
    return {'jerk_p95': round(float(np.percentile(j, 95)), 2), 'jerk_max': round(float(j.max()), 2),
            'jerk_max_frame': int(np.argmax(j)) + 1, 'reversal_frames': rev, 'reversal_share': round(len(rev) / max(1, len(w) - 1), 3),
            'seam_step': round(math.degrees(math.acos(max(-1.0, min(1.0, float(np.dot(L[-1], L[0])))))), 2),
            'step_median': round(float(np.median(steps)), 2)}


def gait_spikes(L, loop):
    # Walk / run (巡檢 2026-11-23, weapon-in-mocap.md): the arm swing reverses every half stride, so a gait clip's forearm
    # turns are judged by spikes only: a second difference over 3x the clip's median, not within 2 frames of a swing
    # reversal. Looping clips wrap the last frame onto the first. Indices are into L.
    L = np.array([_unit(x) for x in L]); n = len(L)
    if n < 5:
        return None
    m = n if loop else n - 1
    step = np.array([L[(i + 1) % n] - L[i] for i in range(m)])
    k = len(step) if loop else len(step) - 1
    jerk = np.degrees(np.linalg.norm(np.array([step[(i + 1) % len(step)] - step[i] for i in range(k)]), axis=1))
    rev = [i for i in range(k) if np.dot(step[i], step[(i + 1) % len(step)]) < 0]
    med = float(np.median(jerk))
    near = {(r + o) % n for r in rev for o in range(-2, 3)}
    spikes = [i for i in range(k) if jerk[i] > 3 * med and i not in near]
    return {'jerk_median': round(med, 2), 'jerk_max': round(float(jerk.max()), 2), 'jerk_max_frame': int(np.argmax(jerk)),
            'swing_reversal_frames': rev, 'spike_frames': spikes}


STILL = bool(re.search(r'(Idle|Move|Walk|Run)', a.name))
GAIT = bool(re.match(r'(Walk|Run|Move|Jog)', re.sub(r'^Fh_[A-Za-z0-9]+?_', '', a.name)))
_ks = [x for x in keys if x not in SKIP]
step_min, cos_max = (0.5, 0.0) if STILL else (2.0, -0.5)
jit = {'still_clip': STILL}
for s_ in ('l', 'r'):
    _v = []
    for x in _ks:
        bn = armed[str(x)].get('bones') or {}
        if 'lowerarm_' + s_ in bn and 'hand_' + s_ in bn:
            _v.append(np.subtract(bn['hand_' + s_]['p'], bn['lowerarm_' + s_]['p']))
    jit['forearm_' + s_] = axis_jitter(_v, step_min, cos_max) if len(_v) == len(_ks) else None
    if GAIT and jit['forearm_' + s_]:
        _gs = gait_spikes(_v, not a.one_shot)
        if _gs:
            _gs['spike_frames'] = [_ks[i] for i in _gs['spike_frames']]
            _gs['swing_reversal_frames'] = [_ks[i] for i in _gs['swing_reversal_frames']]
            _gs['jerk_max_frame'] = _ks[_gs['jerk_max_frame']]
        jit['forearm_' + s_]['gait'] = _gs
jit['gait_clip'] = GAIT
_why = []
for s_ in ('l', 'r'):
    g_ = jit['forearm_' + s_]
    if not g_:
        continue
    side_ = '左' if s_ == 'l' else '右'
    if GAIT:
        _gs = g_.get('gait')
        if _gs and _gs['spike_frames']:
            _why.append(f"{side_}前臂不合步伐週期的尖峰：第 {_gs['spike_frames']} 格（二次差超過全片中位數 {_gs['jerk_median']}° 的 3 倍，且不在擺臂反轉格前後 2 格）")
        if not a.one_shot and g_['seam_step'] - g_['step_median'] > a.jerk_still:
            _why.append(f"迴圈接縫{side_}前臂一格轉 {g_['seam_step']}°（平常 {g_['step_median']}°，多出上限 {a.jerk_still:g}°）")
        continue
    if STILL and g_['jerk_max'] > a.jerk_still:
        _why.append(f"{side_}前臂方向二次差最大 {g_['jerk_max']}°（第 {g_['jerk_max_frame']} 格，上限 {a.jerk_still:g}°）")
    if g_['reversal_share'] > (a.reversal_still if STILL else a.reversal):
        _why.append(f"{side_}前臂來回擺動 {len(g_['reversal_frames'])} 格（{g_['reversal_share']:.0%}，上限 {(a.reversal_still if STILL else a.reversal):.0%}）")
    if STILL and not a.one_shot and g_['seam_step'] - g_['step_median'] > a.jerk_still:
        _why.append(f"迴圈接縫{side_}前臂一格轉 {g_['seam_step']}°（平常 {g_['step_median']}°，多出上限 {a.jerk_still:g}°）")
jit['smooth_pass'] = not _why
if _why:
    reasons.append('身體抖動：' + '；'.join(_why))
jit['loop_wrap_cm'] = (baked.get('qc') or {}).get('loop_wrap_cm')

# ---- length --------------------------------------------------------------------------------------------------------------
_sec = (baked.get('qc') or {}).get('seconds') or (len(keys) / fps)
if a.seconds is not None:
    _want = a.seconds or None
else:
    _short = re.sub(r'^Fh_[A-Za-z0-9]+?_', '', a.name)
    _want = (6.0 if re.match(r'Idle6', _short) else 10.0 if re.match(r'Idle10', _short) else 4.0 if re.match(r'(Idle|Walk|Run|Move)', _short)
             else None)
# Attack／Critical／Cast：使用者規格 ≤2 秒（巡檢 2026-11-29），只設上限。
_most = (2.0 if a.seconds is None and re.match(r'(Gun)?(Attack|Critical|Cast)', re.sub(r'^Fh_[A-Za-z0-9]+?_', '', a.name)) else None)
length = {'seconds': round(float(_sec), 3), 'expected': _want, **({'at_most': _most} if _most else {})}
if _want and abs(_sec - _want) > 0.05 * _want:
    reasons.append(f"秒數 {_sec:.2f} s，規格 {_want:g} s（差超過 5%）")
if _most and _sec > _most * 1.05:
    reasons.append(f"秒數 {_sec:.2f} s，規格 ≤{_most:g} s（超過 5%）")

if SKIP:
    manual.append(f"第 {a.skip_frames} 格是融入英雄 idle 的混合段，不判（巡檢 2026-11-23）：目視確認開頭、結尾順接 idle")
manual.append('只判身體（沒有武器）：在並排影片逐格目視手勢、手的位置和身體朝向')
# 命中格的出手方向（巡檢 2026-11-23，阿市 AttackQ／Attack3Q）：HBFF HeroBodyFacesFront 的同一算法在綁定前先判。
import flowhmr_contact_facing  # noqa: E402
_cf = flowhmr_contact_facing.contact_facing(ROOT, a.name, a.hero, armed, baked, weapon=False)
if _cf and _cf.get('yaw_deg') is not None and not _cf.get('pass'):
    _msg = f"命中格（{_cf['slot']} {_cf['contact_s']:g} 秒）出手方向偏離正前方 {_cf['yaw_deg']:g}°（HBFF 上限 {flowhmr_contact_facing.LIMIT:g}°）"
    if _cf.get('known_off'):
        manual.append(_msg + '：HBFF 列為已知偏離，只報警告；逐格目視')
    else:
        reasons.append(_msg + '：bake 要加 --face-frame／--face-strike（或 --face-turn）轉正')
_bad = [r['clip_frame'] for r in rows if r['body_bad']]
summary = {'clip': a.name, 'hero': a.hero, 'body_only': True, 'checked': len(rows),
           **({'face_ramp_unturned': RAMP} if RAMP else {}),
           'passed': sum(1 for r in rows if not r['body_bad'] and not r.get('body_unmeasured')),
           'failed_frames': [], 'unsure_frames': [], 'unverified_frames': _unm,
           'body_bad_frames': _bad, 'body_bad_run_frames': _bb_run, 'body_checked': sum(1 for r in rows if r['body_pic'] is not None),
           'start_blend_frames': round(BLEND_OUT, 1),
           **({'start_blend_body_frames': round(BODY_BLEND_OUT, 1)} if BODY_BLEND_OUT != BLEND_OUT else {}),
           **({'arm_pose_target': {'donor': ARM_DONOR['donor'], 'frame': ARM_DONOR['frame'], 'follow': ARM_DONOR['follow'],
                                   'abduct_deg': ARM_DONOR['abduct_deg'], 'reference': 'bake' if ARM_BAKE is not None else 'missing', 'limb_limit_deg': a.bake_limb_deg, 'elbow_limit_deg': a.body_elbow,
                                   'hand_height_limit': a.hand_height}} if ARM_DONOR is not None else {}),
           **({'settle': {'from_clip_frame': SETTLE_FROM, 'to_clip_frame': max(keys), 'bake_frames': _se.get('frames'), 'feet': settle_feet}} if SETTLE_FROM is not None else {}),
           'jitter': jit, 'length': length, 'contact_facing': _cf,
           'body_full_px': {nm_: [round(_full[0, nm_], 1), round(_full[1, nm_], 1)] for nm_ in BODY_SEGS} if _pic else None,
           'body_limits': {'limb_picture': a.body_pic, 'elbow_picture_deg': a.body_elbow, 'hands_apart': a.hands_apart, 'hand_height': a.hand_height,
                           'judged_by': 'limb_picture+elbow_picture+hands'},
           'source_video': SOURCE_VIDEO}
if SKIP:
    summary['skipped_frames'] = sorted(k for k in keys if k in SKIP)
if a.one_shot:
    summary['one_shot'] = True
summary.update({'manual_checks': manual, 'clip_pass': not reasons, 'clip_reasons': reasons})
json.dump({'summary': summary, 'rows': rows}, open(os.path.join(a.out, f'{a.name}_檢核.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(f"body check {a.name}: {summary['passed']}/{len(rows)} body ok, bad {_bad}, unmeasured {_unm}, length {length['seconds']} s"
      + f" (spec {_want})" + f"; clip {'PASS' if summary['clip_pass'] else 'NOT PASS: ' + '; '.join(reasons)}")
