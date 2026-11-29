# B 2026-11-29（巡檢 (c)）：ARM_POSE_L 的 bake 端健全檢查，抓「bake 的左臂換錯」。Blender 背景跑：
#   blender -b --factory-startup --python scripts/flowhmr_arm_pose_bake_check.py -- --name <clip> [--limit-deg 20] [--median-deg 12] [--no-sway] [--out DIR]
# 讀本片的 bake FBX，和 donor 片自己 bake 出來的 FBX（共用 baked，donor 的原片格照 donor baked json 的 speed.source_frames 換到
# 最近的 bake 格），兩邊都在軀幹座標（右 = upperarm_l→upperarm_r，上 = pelvis→neck_01 去掉右的分量，前 = 上 × 右）量左上臂、
# 左前臂方向。目標 = donor bake 的左臂繞「下 × 外」軸外展 ARM_ABDUCT 度，再乘上本片左上臂相對整段平均的擺動 follow 次方（--no-sway 不乘）
# （和 flowhmr_to_library.py --arm-pose-l 同一套設計）。每格差 ≤ --limit-deg（20°），上臂、前臂全片中位數 ≤ --median-deg（12°）才過（巡檢 2026-11-29）
# （只看每格最大值分不出換錯：Critical3A 正確 24.2°、錯成 RunKW 擺臂 24.3°，中位數 7.4 對 18.9）。名單外的片不跑。結果寫 <out>/<clip>_arm_pose_bake.json，
# 最後一行 OM_ARM_POSE_BAKE，exit 0 過、1 不過、2 無法量。新檔。
import bpy, sys, os, re, json, math
import numpy as np

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
opt = {'--limit-deg': '20', '--median-deg': '12', '--out': None, '--baked-dir': None}
flags = set()
i = 0
while i < len(argv):
    if argv[i] in ('--sway', '--no-sway'):
        flags.add(argv[i]); i += 1
    else:
        opt[argv[i]] = argv[i + 1]; i += 2
name = opt['--name']
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
WORK = os.path.join(ROOT, 'target', 'flowhmr')
BAKED = opt['--baked-dir'] or os.environ.get('OM_TRIAL_BAKED') or os.path.join(WORK, 'baked')
SHARED = os.path.join(WORK, 'baked')
OUT = opt['--out'] or os.path.join(WORK, 'check')
LIMIT = float(opt['--limit-deg'])
MEDIAN = float(opt['--median-deg']) if opt['--median-deg'] else None


def styles_text():
    p_ = os.environ.get('OM_FLOWHMR_STYLES') or os.path.join(ROOT, 'scripts', 'flowhmr_styles.lua')
    return '\n'.join(l_.split('--', 1)[0] for l_ in open(p_, encoding='utf-8').read().splitlines())


txt = styles_text()
m = re.search(r'M\.ARM_POSE_L\s*=\s*\{([^}]*)\}', txt)
v = m and re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r"\s*=\s*'([A-Za-z0-9_]+)@(\d+)(?::([0-9.]+))?'", m.group(1))
if not v:
    print(f'OM_ARM_POSE_BAKE {name}: not in styles.ARM_POSE_L, nothing to check'); sys.exit(0)
donor, dframe, follow = v.group(1), int(v.group(2)), float(v.group(3) or 0.0)
ab = re.search(r'M\.ARM_ABDUCT\s*=\s*\{(.*)\}\s*$', txt, re.M)
ab = ab and re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r'\s*=\s*\{\s*([-0-9.]+)\s*,', ab.group(1))
abduct = float(ab.group(1)) if ab else 0.0


def nz(x):
    return x / np.linalg.norm(x)


def rot(axis, deg):
    x, y, z = nz(np.asarray(axis, float)); t = math.radians(deg); c, s = math.cos(t), math.sin(t)
    K = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]]); return np.eye(3) + s * K + (1 - c) * K @ K


def turn_between(a, b, share):
    ax = np.cross(a, b)
    if np.linalg.norm(ax) < 1e-9:
        return np.eye(3)
    return rot(ax, share * math.degrees(math.acos(max(-1.0, min(1.0, float(a @ b))))))


def ang(a, b):
    return math.degrees(math.acos(max(-1.0, min(1.0, float(a @ b)))))


def load_arms(fbx):
    # Every frame's left upper arm and forearm of the one armature in fbx, in the torso's frame.
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=fbx)
    arm = next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE')
    act = arm.animation_data.action if arm.animation_data else None
    f0, f1 = (int(act.frame_range[0]), int(act.frame_range[1])) if act else (0, 0)
    res = []
    for f in range(f0, f1 + 1):
        bpy.context.scene.frame_set(f)
        P = {n: np.array(arm.matrix_world @ arm.pose.bones[n].head) for n in ('upperarm_l', 'upperarm_r', 'lowerarm_l', 'hand_l', 'neck_01', 'pelvis')}
        r = nz(P['upperarm_r'] - P['upperarm_l']); u = P['neck_01'] - P['pelvis']; u = nz(u - r * float(u @ r))
        T = np.stack([r, u, np.cross(u, r)])
        res.append((nz(T @ (P['lowerarm_l'] - P['upperarm_l'])), nz(T @ (P['hand_l'] - P['lowerarm_l']))))
    return res


def unmeasured(why):
    print(f'OM_ARM_POSE_BAKE {name}: UNMEASURED {why}'); sys.exit(2)


clip_fbx, donor_fbx = os.path.join(BAKED, name + '.fbx'), os.path.join(SHARED, donor + '.fbx')
for p_ in (clip_fbx, donor_fbx, os.path.join(SHARED, donor + '.json'), os.path.join(BAKED, name + '.json')):
    if not os.path.isfile(p_):
        unmeasured(f'missing {p_}')
drep = json.load(open(os.path.join(SHARED, donor + '.json'), encoding='utf-8'))
crep = json.load(open(os.path.join(BAKED, name + '.json'), encoding='utf-8'))
dsf = (drep.get('speed') or {}).get('source_frames')
dsf = dsf if isinstance(dsf, list) else [float((drep.get('first') or 0) + k) for k in range(int(drep['frames']))]
dk = int(np.argmin([abs(float(s) - dframe) for s in dsf]))
if abs(float(dsf[dk]) - dframe) > 1.0:
    unmeasured(f'donor bake {donor} has no frame near capture frame {dframe} (nearest {dsf[dk]})')
D = load_arms(donor_fbx)
if dk >= len(D):
    unmeasured(f'donor bake {donor}: frame {dk} past its {len(D)} frames')
du, df = D[dk]
Cs = load_arms(clip_fbx)
ab_m = rot(np.cross([0.0, -1.0, 0.0], [-1.0, 0.0, 0.0]), abduct)
if (ab_m @ np.array([0.0, -1.0, 0.0]))[0] > 0:
    ab_m = ab_m.T
sway = '--no-sway' not in flags and follow > 0
if sway:
    def smpl_T(j):
        r = nz(j[17] - j[16]); u = j[12] - j[0]; u = nz(u - r * float(u @ r)); return np.stack([r, u, -np.cross(r, u)])
    own = np.asarray(np.load(os.path.join(WORK, 'motions', name + '.npz'))['local_joints_positions'], float)
    oua = np.stack([nz(smpl_T(x) @ (x[18] - x[16])) for x in own])
    csf = (crep.get('speed') or {}).get('source_frames')
    csf = csf if isinstance(csf, list) else [float((crep.get('first') or 0) + k) for k in range(len(Cs))]
    lo, hi = int(math.floor(min(csf))), int(math.ceil(max(csf)))
    mean = nz(oua[max(0, lo):hi + 1].mean(axis=0))
rows = []
for k, (cu, cf) in enumerate(Cs):
    R = ab_m
    if sway:
        s = int(np.clip(round(float(csf[min(k, len(csf) - 1)])), 0, len(oua) - 1))
        R = ab_m @ turn_between(mean, oua[s], follow)
    rows.append({'frame': k, 'upper_deg': round(ang(cu, R @ du), 2), 'fore_deg': round(ang(cf, R @ df), 2)})
bad = [r['frame'] for r in rows if max(r['upper_deg'], r['fore_deg']) > LIMIT]
med_u, med_f = float(np.median([r['upper_deg'] for r in rows])), float(np.median([r['fore_deg'] for r in rows]))
median_bad = MEDIAN is not None and max(med_u, med_f) > MEDIAN
summary = {'clip': name, 'donor': donor, 'donor_capture_frame': dframe, 'donor_bake_frame': dk, 'abduct_deg': abduct,
           'sway': bool(sway), 'follow': follow, 'limit_deg': LIMIT, 'frames': len(rows),
           'upper_max_deg': max(r['upper_deg'] for r in rows), 'fore_max_deg': max(r['fore_deg'] for r in rows),
           'upper_median_deg': round(med_u, 2), 'fore_median_deg': round(med_f, 2), 'median_limit_deg': MEDIAN, 'median_bad': median_bad,
           'bad_frames': bad, 'pass': not bad and not median_bad}
os.makedirs(OUT, exist_ok=True)
json.dump({'summary': summary, 'rows': rows}, open(os.path.join(OUT, name + '_arm_pose_bake.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print('OM_ARM_POSE_BAKE ' + json.dumps(summary, ensure_ascii=False))
sys.exit(0 if summary['pass'] else 1)
