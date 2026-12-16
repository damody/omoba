# Run by Blender (scripts/flowhmr_clip.lua bake): one FlowHMR motion (.npz, SMPL-H axis-angle) onto the CC0
# animation library's skeleton, the same skeleton scripts/mixamo_to_library.py writes, so the existing
# retargeters (OmCharacterRetarget, added_clips) take it to every hero rig.
#
# Only rotations and the pelvis path come across; no SMPL/SMPL-H body-model file is read. SMPL's rest pose is a
# T-pose whose joints all have identity world rotation, so a joint's world rotation is also its turn from its
# T-pose, and each library bone takes that turn on top of its own A_TPose.
#
#   blender -b --python-exit-code 1 -P scripts/flowhmr_to_library.py -- --library <animation_library.fbx>
#           --motion <flowhmr.npz | synthetic> --out <clip.fbx> [--report <json>] [--face first|clip|none]
#           [--root-motion keep|inplace] [--first N] [--last N] [--ratio R]
#           [--loop [--loop-min N] [--loop-max N] [--blend N]] [--trim [--hold N]] [--hand r|l|both] [--speed X]
import argparse
import json
import sys
from math import asin, atan2, degrees, radians, sin, pi, sqrt

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

parser = argparse.ArgumentParser()
parser.add_argument('--library', required=True)
parser.add_argument('--motion', required=True, help='FlowHMR .npz, or "synthetic" for a generated test motion')
parser.add_argument('--out', required=True)
parser.add_argument('--report')
parser.add_argument('--face', choices=('first', 'clip', 'none'), default='first',
                    help='turn the clip so the body faces the library front at its first second, on average over the clip, or not at all')
parser.add_argument('--face-frame', type=int, default=None,
                    help='instead of --face: the source frame (an attack contact) where hips and chest straddle the library front')
parser.add_argument('--root-motion', choices=('keep', 'inplace'), default='keep')
parser.add_argument('--first', type=int, default=0)
parser.add_argument('--last', type=int, default=-1)
parser.add_argument('--ratio', type=float, default=0.0, help='library/subject pelvis height ratio; 0 estimates it')
parser.add_argument('--loop', action='store_true',
                    help='cut a seamless loop: the window in [first,last] whose ends match best, the seam blended away')
parser.add_argument('--loop-min', type=int, default=30, help='shortest loop in frames')
parser.add_argument('--loop-max', type=int, default=150, help='longest loop in frames')
parser.add_argument('--loop-shift', type=int, default=0,
                    help='FRAMES: the chosen loop [a, b) moved by this many capture frames, both ends (its length, so the step '
                         'rate and stride, unchanged), the seam then blended there: a seam that fell on a foot touching down moved '
                         'to where neither foot lands (flowhmr_styles LOOP_SHIFT, by clip; B 2026-11-29, 巡檢: 伊達 RunKW\'s right foot '
                         'still swinging 15 cm a frame into the seam, the game\'s first frame after it slid 23.5%%). Off by default.')
parser.add_argument('--blend', type=int, default=8, help='frames before the seam that ease into the loop start')
parser.add_argument('--trim', action='store_true',
                    help='one action: crop the still lead-in and tail to the moving part, keeping --hold frames each side')
parser.add_argument('--hold', type=int, default=6)
parser.add_argument('--trim-level', type=float, default=0.3,
                    help='--trim keeps where the smoothed motion passes this share of its peak (0.15 kept the slow breathing '
                         'before a heavy wind-up: 4-6 s attacks on Honda 2026-11-10)')
parser.add_argument('--hand', choices=('r', 'l', 'both'), default='r', help='weapon hand, for the contact suggestion')
parser.add_argument('--face-weapon', action='store_true',
                    help='with --face-frame: face the line from the rear wrist to the front one (a two-handed pole thrust) '
                         'instead of hips and chest; a side-on spear lunge otherwise strikes sideways')
parser.add_argument('--face-strike', choices=('r', 'l', 'both'), default=None,
                    help='with --face-frame: turn the line from the shoulders to the striking hand (both: the hands) onto '
                         'the front, around the contact; a strike filmed at a dummy beside the person otherwise lands sideways')
parser.add_argument('--face-turn', type=float, default=0.0,
                    help='degrees about up added after every other facing choice (a pole hero: the measured turn that puts '
                         'the shown pole on the front at the contact; flowhmr_hero_set.lua pole_turn)')
parser.add_argument('--smooth', type=float, default=0.0,
                    help='Gaussian sigma in frames over the body rotations and the pelvis path (capture jitter; 0 = off)')
parser.add_argument('--settle', type=int, default=0,
                    help='ease the last N frames back into the first pose (an action that ends where it started, in guard)')
parser.add_argument('--start-pose', default=None,
                    help='NPZ@FRAME: ease the first --start-blend frames from that capture frame body pose (an action '
                         'that starts from the hero combat idle; the root keeps the heading of this clip)')
parser.add_argument('--start-blend', type=int, default=8)
# The start blend's frames as given, past the retime's own count (styles.START_BLEND_FRAMES via flowhmr_clip.lua; B 2026-11-30,
# 巡檢, weapon-in-mocap.md 2.7 第八段: 伊達 Critical3A's 14 capture frames kept the sword at the chest where the video
# already holds it overhead, 7 came within the rule). Capture frames, as the start report's 'frames'.
parser.add_argument('--start-blend-frames', type=int, default=None)
parser.add_argument('--seat-height', type=float, default=None,
                    help='METRES (subject): the first frame\'s pelvis this high above the ground instead of on its own feet: a rider '
                         'on a mount, the rest of the path (the saddle\'s bob) kept relative to it (使用者 2026-12-17 騎馬伊達)')
parser.add_argument('--ground', action='store_true',
                    help='lift the pelvis on frames where a foot would go under the floor (bake twice: measure, then lift)')
parser.add_argument('--retime-key', type=float, default=None,
                    help='capture frame of the strike for --retime instead of the hand-speed guess (the shot of a gun: the raise is faster)')
parser.add_argument('--retime', default=None,
                    help='SECONDS:IMPACT, a trimmed action is warped to last SECONDS with its strike at IMPACT seconds')
parser.add_argument('--retime-windup', type=float, default=1.5,
                    help='--retime takes up to this many seconds of source per second of wind-up (the rest is cut); never before the trimmed start')
parser.add_argument('--loop-frames', type=int, default=0,
                    help='N: the chosen loop resampled to exactly N frames (the speed set to its frames / N, the --speed resample, '
                         'seamless): its steps and the seam\'s phase kept, only played faster or slower (flowhmr_styles LOOP_FRAMES, '
                         'by clip; B 2026-11-29, 巡檢: 伊達 RunKW\'s 127-frame, 7-step loop to the 4 s move spec). Off by default.')
parser.add_argument('--speed', type=float, default=1.0,
                    help='play the cut faster (>1) or slower: resampled after --loop/--trim, a loop stays seamless')
parser.add_argument('--spine-lean', default=None,
                    help='A,B,C[,D,E] degrees: spine_01 / spine_02 / spine_03 (neck and head with it, or D and E for them) leaned further back about the '
                         'hips\' left-right axis, each the total from the pelvis (flowhmr_styles SPINE_LEAN, by clip). The '
                         'library stands about 10 degrees forward of SMPL (pelvis to neck; the upper back 12-14), so a person '
                         'thrown back lands upright (長槍 2026-11-19, 真田 Hit). Off by default.')
parser.add_argument('--hand-floor', default=None,
                    help='SIDE:FROM:TO:CM: on the output frames from FROM to TO seconds, the SIDE (r, l or both) hand bone kept at least CM '
                         'cm above the floor by turning the whole arm up at the shoulder (the elbow and the fingers keep their '
                         'bend, the arm its length); a hand already higher is left alone (flowhmr_styles WEAPON_FLOOR, by clip; '
                         'B 2026-11-29, 巡檢: 伊達 DeathKW lying with the sword hand pressed under the floor). Off by default.')
parser.add_argument('--treadmill-lock', type=float, default=None,
                    help='CM: a treadmill run (--root-motion inplace) with its planted foot moving at one speed: on the frames '
                         'from where a foot is the lower one and within CM of the lowest foot until it stops being the lower one, the leg is bent (two-bone IK at the hip '
                         'and knee, the foot keeping its own turn and height) so the foot slides back at the speed the game samples '
                         '(OmAnimatedUnitActor::SampleNativeStrideSpeed: the lower foot within 3 cm of the lowest, its mean '
                         'speed); 2 frames each side ease in and out (flowhmr_styles TREADMILL_LOCK, by clip; B 2026-11-29, 巡檢: '
                         '伊達 GunRunKW2 FlowHMR landed each foot still swinging, the planted foot ran 70 to 650 cm/s). Off by default.')
parser.add_argument('--settle-step-turn', action='store_true',
                    help='with --settle-step: the feet\'s turn held too (a support foot keeps the turn it had, a stepping foot turns to '
                         'its landing turn in the air), the knee kept within --settle-knee-toe of the toe by turning the thigh at the hip '
                         '(flowhmr_styles SETTLE_STEP_TURN; B 2026-11-29, 巡檢: 伊達 GunDashKW\'s support foot swivelled 33 deg in place)')
parser.add_argument('--settle-knee-toe', type=float, default=20.0,
                    help='with --settle-step-turn: the most degrees the knee may point away from the toe (about the hip-ankle line)')
parser.add_argument('--settle-step', type=float, default=None,
                    help='CM: the --settle tail as two steps instead of a slide (flowhmr_styles SETTLE_STEP, by clip; B 2026-11-29, '
                         '巡檢 (b): 伊達 GunDashKW settled from a lunge with both feet gliding back 19-23 cm along the floor). '
                         'The foot that slides the more steps first, lifted CM at its middle (library cm), the other planted '
                         'where it stood; then the other steps the same way and the first stays where it landed. A foot that '
                         'slides under 2 cm stays planted. Two-bone IK at the hip and knee, the foot keeping its own turn. Off by '
                         'default.')
parser.add_argument('--arm-abduct', default=None,
                    help='L,R degrees: each whole arm (upper arm, forearm, hand, fingers) turned out from the body about the '
                         'chest front-back axis, rigidly at the shoulder (flowhmr_styles ARM_ABDUCT, by clip). For a hero whose '
                         'mesh carries the hands closer in than the video (仙石 2026-11-24: upper arm 9-12 degrees short in the '
                         'torso frame, measured game against capture); negative turns in. Off by default.')
parser.add_argument('--face-ramp', type=float, default=0.0,
                    help='SECONDS: the strike turn (--face-strike / --face-turn / --face-weapon) eases in over this long before the '
                         '--face-frame instead of turning the whole clip, so the clip starts facing as the hips do (as the idle '
                         'does) and turns during the wind-up (阿市 CriticalQ2 2026-11-24: turned 76 degrees from the first '
                         'frame, the idle snapped 88 degrees into it). Full by 3 frames before the face frame; stretched '
                         'earlier when the peak turn would pass 360 degrees a second. Off (0) by default.')
parser.add_argument('--face-ramp-start', type=float, default=None,
                    help='DEGREES (with --face-frame): the strike turn eases in from the first frame instead, starting where '
                         'the baked hips face DEGREES off the front (OmBodyFacingTests hip yaw; the idle hips, so the idle '
                         'blends into the attack without a snap) and reaching the full turn by 3 frames before the face '
                         'frame (巡檢 2026-11-24: 真田 Attack2 started 141 degrees off its idle, 雜賀 Attack3 83). '
                         'The face frame and everything after it are as without it. Off by default.')
parser.add_argument('--face-ramp-share', type=float, default=1.0,
                    help='with --face-ramp-start: how much of the way from the full turn to the idle the first frame goes '
                         '(1: onto the idle, 0.5: halfway, the rest left to the game blend; 0: no ramp). Default 1.')
parser.add_argument('--face-ramp-from', type=float, default=0.0,
                    help='with --face-ramp-start: the clip second the game starts the slot at (critical_start, cast_start; '
                         'OmAnimatedUnitActor SetPosition(StartSeconds)). The hips are DEGREES there and the turn runs from '
                         'that frame; the frames before it, which the game never plays, keep that facing (B 2026-11-24)')
parser.add_argument('--face-ramp-end-back', type=int, default=3,
                    help='with --face-ramp-start: how many frames before the end frame (--face-ramp-end) the turn is full; '
                         '0 runs it on to that frame (katana-mocap 2026-11-24, 村上 CastJ5R 版本三，巡檢核准). Default 3.')
parser.add_argument('--face-ramp-end', choices=('contact', 'impact'), default='contact',
                    help='with --face-ramp-start: where the turn is full, 3 frames before the --face-frame (contact: the '
                         "game's hit, impact + 0.2 s for attacks and criticals; melee) or before the retime's impact when that "
                         'comes first (impact: a gun or a bow lets go at the impact; 巡檢 2026-11-24).')
parser.add_argument('--cut', default=None,
                    help="A:B capture seconds dropped from the middle (a still hold the video adds, e.g. a bow held full before "
                         "the release): only a nearly still span; the seam eased over 2 frames, the root carried on; frame numbers "
                         "given (--first, --last, --face-frame, --retime-key) stay the capture's (B 2026-11-25, 巡檢核准)")
parser.add_argument('--arm-pose-l', default=None,
                    help="NPZ@FRAME[:FOLLOW]: the left arm (collar, shoulder, elbow, wrist and the hand's fingers) held at that capture's pose "
                         "every frame, local to the chest so it rides the upper body (B 2026-11-28, 巡檢: 伊達 borrows 淺井's two-handed "
                         "clips one-handed, the left hand keeping its flintlock hanging as in his own idle)")
parser.add_argument('--spine-upright', action='store_true',
                    help="turn the library spine, neck and head about the hips' left-right axis so SMPL's rest stands as upright "
                         "on the library as it does on SMPL (B 2026-11-25 hunch: A_TPose leans pelvis->Head +4.8 deg, SMPL rest -1.4)")
args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
HAND_FLOOR = None
if args.hand_floor:
    _hf = args.hand_floor.split(':')
    assert len(_hf) in (4, 5) and _hf[0] in ('l', 'r', 'both') and (len(_hf) == 4 or _hf[4] in ('arm', 'elbow')), \
        '--hand-floor takes SIDE:FROM:TO:CM[:arm|elbow]'
    # elbow (B 2026-11-29, 巡檢: 伊達 DeathKW's forearm turned 49 degrees off the video's by the whole-arm turn): only the
    # upper arm turns, the elbow rising by what the hand needs, and the forearm keeps its world turn, carried up with it.
    HAND_FLOOR = {'side': _hf[0], 'from': float(_hf[1]), 'to': float(_hf[2]), 'cm': float(_hf[3]), 'lift': _hf[4] if len(_hf) == 5 else 'arm',
                  'lifted': {}, 'elbow_fallback': 0}
ARM_ABDUCT = None
if args.arm_abduct:
    _abd = [float(x) for x in args.arm_abduct.split(',')]
    assert len(_abd) == 2, '--arm-abduct takes two degrees (left,right)'
    ARM_ABDUCT = {'l': _abd[0], 'r': _abd[1]}
SPINE_LEAN = None
if args.spine_lean:
    _lean = [float(x) for x in args.spine_lean.split(',')]
    # Five values add the neck and the head on their own (B 2026-11-23, 阿市 Idle6Q / Idle10Q: FlowHMR bowed the neck and the
    # head about 10 degrees each where the video stands upright looking ahead); three keep them with spine_03 as before.
    assert len(_lean) in (3, 5), '--spine-lean takes three degrees (spine_01,spine_02,spine_03) or five (... ,neck_01,Head)'
    SPINE_LEAN = {'spine_01': _lean[0], 'spine_02': _lean[1], 'spine_03': _lean[2], 'neck_01': _lean[3 if len(_lean) == 5 else 2],
                  'Head': _lean[4 if len(_lean) == 5 else 2]}

FPS = 30
# SMPL-H joint order (52): body 0-21, then left hand 22-36 and right hand 37-51 (index, middle, pinky, ring, thumb; 3 each).
BODY_PARENTS = [-1, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9, 12, 13, 14, 16, 17, 18, 19]
FINGERS = ('index', 'middle', 'pinky', 'ring', 'thumb')
PARENTS = list(BODY_PARENTS)
for wrist in (20, 21):
    for _ in FINGERS:
        base = len(PARENTS)
        PARENTS += [wrist, base, base + 1]
PAIRS = [('pelvis', 0), ('spine_01', 3), ('spine_02', 6), ('spine_03', 9), ('neck_01', 12), ('Head', 15)]
for side, o in (('l', 0), ('r', 1)):
    PAIRS += [(f'thigh_{side}', 1 + o), (f'calf_{side}', 4 + o), (f'foot_{side}', 7 + o), (f'ball_{side}', 10 + o),
              (f'clavicle_{side}', 13 + o), (f'upperarm_{side}', 16 + o), (f'lowerarm_{side}', 18 + o), (f'hand_{side}', 20 + o)]
    for f, finger in enumerate(FINGERS):
        PAIRS += [(f'{finger}_0{n + 1}_{side}', 22 + 15 * o + 3 * f + n) for n in range(3)]
# The bones --arm-abduct turns, by side: the upper arm and everything below it (the clavicle stays).
ARM_SIDE = {bone: bone[-1] for bone, joint in PAIRS if joint >= 16}
# SMPL is Y-up with the body facing +Z; Blender is Z-up. A quarter turn about X takes +Y to +Z (and +Z to -Y).
TO_BLENDER = Quaternion((1, 0, 0), pi / 2)
UP = Vector((0, 0, 1))
# Used only when the npz carries no joint positions: a typical standing SMPL pelvis height in meters.
DEFAULT_PELVIS_HEIGHT = 0.93
# Pelvis-to-hip drop plus ankle height above the floor, added to thigh+shin to get a standing pelvis height.
HIP_DROP_AND_ANKLE = 0.17


def synthetic_motion(frames=90):
    # A test motion with known shape: a quarter squat, the right arm swung overhead and down, the left elbow bent,
    # a 30 degree turn and 0.4 m of travel. Not a body model, not FlowHMR output: it only exercises this script.
    poses = np.zeros((frames, 52, 3), np.float32)
    pelvis = np.zeros((frames, 3), np.float32)
    for t in range(frames):
        s = t / (frames - 1)
        wave = sin(pi * s)
        poses[t, 0] = (0, radians(30) * s, 0)
        for hip, knee, ankle in ((1, 4, 7), (2, 5, 8)):
            poses[t, hip] = (-0.6 * wave, 0, 0)
            poses[t, knee] = (1.2 * wave, 0, 0)
            poses[t, ankle] = (-0.6 * wave, 0, 0)
        poses[t, 17] = (0, 0, radians(-80) * wave)   # right shoulder: arm up (the right arm points -X)
        poses[t, 18] = (0, radians(-70) * wave, 0)   # left elbow: forearm forward
        poses[t, 6] = (0.25 * wave, 0, 0)            # spine2: lean forward
        pelvis[t] = (0, DEFAULT_PELVIS_HEIGHT - 0.12 * wave, 0.4 * s)
    return {'poses': poses, 'pelvis_world': pelvis, 'mocap_framerate': np.array(FPS)}, 'synthetic'


def load_motion(path):
    if path == 'synthetic':
        return synthetic_motion()
    data = dict(np.load(path, allow_pickle=False))
    return data, path


motion, source_name = load_motion(args.motion)
# --cut (玉子 Attack2T / Attack3T r2, 巡檢 2026-11-25): Grok held the full draw 1.1-1.2 s before the release; the hold is
# dropped so the strike can be retimed within 1.6x. Only a still span (CUT_STILL_*): every per-frame array loses it, the
# root after it moves on from the cut's start, and the two frames after the seam ease in from the one before.
CUT_STILL_MEAN_DEG = 4.0   # the body's mean joint turn from the span's first frame, at its most
CUT_STILL_MAX_DEG = 15.0   # any one joint's
cut_report = None
if args.cut:
    _a, _b = (float(x) for x in args.cut.split(':'))
    ca, cb = int(round(_a * FPS)), int(round(_b * FPS))
    _P = np.asarray(motion['poses'], np.float64)
    n0 = len(_P)
    assert 2 <= ca < cb <= n0 - 3, f'--cut {args.cut}: frames {ca}-{cb} not inside 2..{n0 - 3}'
    _P3 = _P.reshape(n0, -1, 3)
    _dev = np.linalg.norm(_P3[ca:cb + 1] - _P3[ca][None], axis=2)
    _mean, _max = degrees(float(_dev.mean(axis=1).max())), degrees(float(_dev.max()))
    assert _mean <= CUT_STILL_MEAN_DEG and _max <= CUT_STILL_MAX_DEG, (
        f'--cut {args.cut}: the span moves (mean joint turn up to {_mean:.1f} deg, one joint {_max:.1f}; '
        f'limits {CUT_STILL_MEAN_DEG}, {CUT_STILL_MAX_DEG}): only a still hold may be cut')
    assert args.retime, '--cut needs --retime: the checks map clip frames to the capture through the retime source_frames'
    _keep = np.r_[0:ca, cb:n0]
    for _k, _v in list(motion.items()):
        _arr = np.asarray(_v)
        if _arr.ndim >= 1 and len(_arr) == n0:
            _new = _arr[_keep].copy()
            if _k in ('trans', 'pelvis_world', 'smooth_root_pos'):
                _new[ca:] = _new[ca:] + (_arr[ca] - _arr[cb])
            if _k in ('poses', 'Rh'):
                for _j in (0, 1):
                    _w = (_j + 1) / 3.0
                    _new[ca + _j] = (1.0 - _w) * _new[ca - 1] + _w * _new[ca + _j]
            motion[_k] = _new
    _gone = cb - ca

    def _remap(v, what):
        if v is None or v < 0:
            return v
        assert not (ca < v < cb), f'--cut {args.cut}: {what} {v} falls in the cut'
        return v - _gone if v >= cb else v
    args.first = _remap(args.first, '--first')
    args.last = _remap(args.last, '--last')
    args.face_frame = _remap(args.face_frame, '--face-frame')
    args.retime_key = _remap(args.retime_key, '--retime-key')
    cut_report = {'seconds': [_a, _b], 'frames': [ca, cb], 'dropped': _gone,
                  'still_mean_deg': round(_mean, 2), 'still_max_deg': round(_max, 2)}
    print(f'OM_FLOWHMR cut capture frames {ca}-{cb} ({_gone} dropped; still: mean {_mean:.1f} deg, max {_max:.1f})')
poses = np.asarray(motion['poses'], np.float64)
if poses.ndim == 2:
    poses = poses.reshape(len(poses), -1, 3)
assert poses.shape[1] in (22, 24, 52), f'unexpected joint count {poses.shape}'
rate = float(np.asarray(motion.get('mocap_framerate', FPS)))
assert abs(rate - FPS) < 1e-3, f'FlowHMR writes 30 fps motion, got {rate}'
total = len(poses)
first = max(0, args.first)
last = total + args.last if args.last < 0 else min(total - 1, args.last)   # -1 is the last frame, -N counts back
assert last - first >= 1, 'need at least two frames'

# FlowHMR rotates root orientation and trans by 180 degrees about Y before saving, but not pelvis_world or
# local_joints_positions. Bring those into the saved frame when their path matches trans that way.
pelvis_path, joints = None, motion.get('local_joints_positions')
if 'pelvis_world' in motion:
    pelvis_path = np.asarray(motion['pelvis_world'], np.float64)
    if 'trans' in motion and len(pelvis_path) == total:
        trans = np.asarray(motion['trans'], np.float64)
        flipped = pelvis_path * np.array([-1.0, 1.0, -1.0])
        if np.std(trans - flipped, axis=0).sum() < np.std(trans - pelvis_path, axis=0).sum():
            pelvis_path = flipped
            if joints is not None:
                joints = np.asarray(joints, np.float64) * np.array([-1.0, 1.0, -1.0])
elif 'trans' in motion:
    pelvis_path = np.asarray(motion['trans'], np.float64)
    print('OM_FLOWHMR warning: no pelvis_world, pelvis heights follow trans')
assert pelvis_path is not None, 'npz has neither pelvis_world nor trans'

floor = 0.0
subject_height = DEFAULT_PELVIS_HEIGHT
if joints is not None and np.asarray(joints).shape[1] >= 12:
    joints = np.asarray(joints, np.float64)
    floor = float(joints[:, [10, 11], 1].min())
    thigh = np.median(np.linalg.norm(joints[:, [1, 2]] - joints[:, [4, 5]], axis=-1))
    shin = np.median(np.linalg.norm(joints[:, [4, 5]] - joints[:, [7, 8]], axis=-1))
    subject_height = float(thigh + shin + HIP_DROP_AND_ANKLE)


if args.seat_height is not None:
    floor = float(pelvis_path[args.first][1]) - args.seat_height

# ---- loop and trim (numpy, on the SMPL local rotations) -------------------------------------------------------------
def aa_to_q(aa):
    angle = np.linalg.norm(aa, axis=-1, keepdims=True)
    half = angle / 2
    axis = np.divide(aa, angle, out=np.zeros_like(aa), where=angle > 1e-9)
    return np.concatenate([np.cos(half), axis * np.sin(half)], axis=-1)


def q_to_aa(q):
    q = q * np.where(q[..., :1] < 0, -1.0, 1.0)
    s = np.linalg.norm(q[..., 1:], axis=-1, keepdims=True)
    angle = 2 * np.arctan2(s, q[..., :1])
    return np.divide(q[..., 1:] * angle, s, out=np.zeros_like(q[..., 1:]), where=s > 1e-9)


def q_mul(a, b):
    w1, x1, y1, z1 = np.moveaxis(a, -1, 0)
    w2, x2, y2, z2 = np.moveaxis(b, -1, 0)
    return np.stack([w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2, w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2,
                     w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2, w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2], axis=-1)


def q_conj(q):
    return q * np.array([1.0, -1.0, -1.0, -1.0])


def q_angle(a, b):
    """Angle in degrees between rotations, elementwise over the last axis."""
    dot = np.clip(np.abs(np.sum(a * b, axis=-1)), 0.0, 1.0)
    return np.degrees(2 * np.arccos(dot))


def q_pow(q, w):
    """slerp(identity, q, w)."""
    return aa_to_q(q_to_aa(q) * w)


BODY = 22
quats = aa_to_q(poses[:, :BODY])            # (T, 22, 4) body joints; fingers ride along unchanged
loop_report, trim_report = None, None
if args.loop:
    # The window [a, b] whose end pose (and the step into it) best matches its start. Frame b is not exported: the clip
    # runs a..b-1 and wraps to a the way b-1 ran into b.
    span_min, span_max = max(8, args.loop_min), max(args.loop_min, args.loop_max)
    best = None
    for a_ in range(first + 1, last - span_min + 1):
        ends = np.arange(a_ + span_min, min(last, a_ + span_max) + 1)
        if not len(ends):
            continue
        pose = q_angle(quats[a_][None], quats[ends]).mean(axis=1)
        step_a = q_mul(q_conj(quats[a_ - 1]), quats[a_])
        step_b = q_mul(q_conj(quats[ends - 1]), quats[ends])
        step = q_angle(step_a[None], step_b).mean(axis=1)
        height = np.abs(pelvis_path[a_][1] - pelvis_path[ends][:, 1]) * 100   # cm
        cost = pose + 2.0 * step + 0.5 * height
        k = int(cost.argmin())
        if best is None or cost[k] < best[0]:
            best = (float(cost[k]), a_, int(ends[k]), float(pose[k]), float(height[k]))
    assert best, f'no loop of {span_min}-{span_max} frames in {first}-{last}'
    _, a_, b_, seam_raw, height_raw = best
    shift_ = int(args.loop_shift or 0)
    if shift_:
        assert first + 1 <= a_ + shift_ and b_ + shift_ <= last, f'--loop-shift {shift_}: the loop {a_}-{b_} moved out of {first}-{last}'
        a_, b_ = a_ + shift_, b_ + shift_
        seam_raw = float(q_angle(quats[a_], quats[b_]).mean())
        height_raw = float(abs(pelvis_path[a_][1] - pelvis_path[b_][1]) * 100)
    n = max(1, min(args.blend, (b_ - a_) // 3))
    delta = q_mul(q_conj(quats[b_]), quats[a_])     # quats[b] * delta = quats[a]
    pelvis_path = np.array(pelvis_path, np.float64)
    for k in range(b_ - n, b_ + 1):
        t = (k - (b_ - n)) / n
        w = t * t * (3 - 2 * t)
        quats[k] = q_mul(quats[k], q_pow(delta, w))
        pelvis_path[k] = pelvis_path[k] + w * (pelvis_path[a_] - pelvis_path[b_])
    poses[:, :BODY] = q_to_aa(quats)
    first, last = a_, b_ - 1
    loop_report = {'start': a_, 'end': b_, 'frames': b_ - a_, 'seam_raw_deg': round(seam_raw, 2),
                   'seam_height_raw_cm': round(height_raw, 2), 'blend_frames': n, **({'shift': shift_} if shift_ else {})}
    print(f'OM_FLOWHMR loop {a_}-{b_} ({b_ - a_} frames) seam {seam_raw:.1f} deg raw, blended over {n}')
if args.trim:
    # Per-frame motion: mean joint turn between neighbours, smoothed; the action is where it passes --trim-level of its peak.
    energy = q_angle(quats[first:last], quats[first + 1:last + 1]).mean(axis=1)
    smooth = np.convolve(energy, np.ones(5) / 5, mode='same')
    peak = float(smooth.max())
    active = np.nonzero(smooth > args.trim_level * peak)[0]
    if len(active) and peak > 0.2:
        start, end = first + int(active[0]), first + int(active[-1]) + 1
        new_first, new_last = max(first, start - args.hold), min(last, end + args.hold)
        trim_report = {'from': [first, last], 'to': [new_first, new_last], 'peak_deg_per_frame': round(peak, 2)}
        print(f'OM_FLOWHMR trim {first}-{last} -> {new_first}-{new_last}')
        first, last = new_first, new_last
retime_report = None
if args.retime and not loop_report:
    # 使用者 2026-11-11: the three attacks (and the three criticals) all last as long and strike at the same time.
    # The strike is where the weapon hand passes half its top speed (as quality() suggests the impact). The wind-up
    # before it and the follow-through after it are warped separately onto [0, IMPACT] and [IMPACT, SECONDS]; a long
    # wind-up keeps only its last part (at most --retime-windup source seconds per output second, the start eases in
    # from the idle), a short one takes more of the source around it, up to the whole capture.
    length, impact = (float(v) for v in args.retime.split(':'))
    assert 0 < impact < length, '--retime SECONDS:IMPACT with 0 < IMPACT < SECONDS'
    assert joints is not None, '--retime needs local_joints_positions'
    hand_ids = [21] if args.hand == 'r' else [20] if args.hand == 'l' else [20, 21]
    world = np.asarray(joints, np.float64) - np.asarray(joints, np.float64)[:, :1] + np.asarray(pelvis_path, np.float64)[:, None]
    speed_ = np.zeros(last - first)
    for h_ in hand_ids:
        speed_ = np.maximum(speed_, np.linalg.norm(world[first + 1:last + 1, h_] - world[first:last, h_], axis=1) * FPS)
    speed_ = np.convolve(speed_, np.ones(3) / 3, mode='same')
    top = int(speed_.argmax())
    s_ = top
    while s_ > 0 and speed_[s_ - 1] >= 0.5 * speed_[top]:
        s_ -= 1
    key = first + s_ + 0.5
    if args.retime_key is not None:
        # 使用者 2026-11-15「雜賀根本沒有開槍」: the fastest hand is the rifle going up, so the shot itself fell outside the cut.
        key = min(max(float(args.retime_key), first + 1.0), last - 1.0)
    before_n = impact * FPS * args.retime_windup
    after_n = (length - impact) * FPS
    # Never before the trimmed action's start (2026-11-11 A 特效維護: a short wind-up padded with the standing guard before
    # it read in game as a long frozen stance, the server's wind-up phase stretching that padding): a short wind-up is
    # slowed to fill [0, IMPACT] instead.
    a_ = max(first, int(np.floor(key - before_n)))
    b_ = min(total - 1, int(np.ceil(key + after_n)))
    retime_report = {'seconds': length, 'impact_s': impact, 'source_key': key, 'source': [a_, b_],
                     'trimmed': [first, last], 'windup_rate': round((key - a_) / (impact * FPS), 3),
                     'follow_rate': round((b_ - key) / ((length - impact) * FPS), 3)}
    print(f'OM_FLOWHMR retime {first}-{last} strike {key:.1f} -> source {a_}-{b_} as {length:g} s, strike at {impact:g} s')
    first, last = a_, b_
start_report = None
if args.start_pose and not loop_report:
    # 使用者 2026-11-10: every action starts from the combat idle. The video already starts from the idle's first frame;
    # this takes the capture the rest of the way: frame `first` is the idle pose, easing into the clip's own motion.
    path, _, at = args.start_pose.rpartition('@')
    idle = np.asarray(np.load(path)['poses'], np.float64).reshape(-1, poses.shape[1], 3)
    target = aa_to_q(idle[int(at), :BODY])

    def yaw_of(q):
        # Heading about SMPL's up axis (Y) of the root's forward (+Z).
        w, x, y, z = q
        fx, fz = 2 * (x * z + w * y), 1 - 2 * (x * x + y * y)
        return np.arctan2(fx, fz)
    turn = yaw_of(quats[first, 0]) - yaw_of(target[0])
    target[0] = q_mul(np.array([np.cos(turn / 2), 0.0, np.sin(turn / 2), 0.0]), target[0])
    n = max(1, min(args.start_blend, (last - first) // 3))
    if retime_report and retime_report['windup_rate'] < 1 and retime_report['source'][0] == retime_report['trimmed'][0]:
        # The blend runs over capture frames before the retime resamples them: a wind-up slowed down (windup_rate < 1
        # capture frames per output frame) stretched the 8 frames over far more of the clip (佐佐木 Critical3 2026-11-18:
        # 0.352, the ease from the idle covered 0-0.73 s and held the sword raised overhead down at the chest). The same
        # --start-blend output frames instead.
        n = max(1, int(round(n * retime_report['windup_rate'])))
    if retime_report and retime_report['source'][0] > retime_report['trimmed'][0]:
        # --retime cut into a long wind-up: the clip starts mid-raise, far from the idle. Ease in over a third of the
        # wind-up's output frames, four at least, not snapping there in 8 frames (Honda attack 3 / critical 3,
        # 2026-11-11). It was 60% of the wind-up: 佐佐木 Attack2 (巡檢 2026-11-18) eased 12 capture frames, output 0-8,
        # and held the sword raised by the head down at the chest; the game's own blend-in covers the idle. The cost:
        # the first keys move fastest (佐佐木 Attack2 22-24 cm a key against the cut's 15, katana session bakereg).
        rate_ = retime_report['windup_rate']
        n = max(1, int(round(max(4.0, retime_report['impact_s'] * FPS / 3.0) * rate_)))
    if args.start_blend_frames:
        n = max(1, int(args.start_blend_frames))
    before = float(q_angle(quats[first, 1:], target[1:]).mean())
    for k in range(first, first + n):
        t = (k - first) / n
        w = 1.0 - t * t * (3 - 2 * t)          # 1 at the first frame, easing to 0
        delta = q_mul(q_conj(quats[k]), target)
        quats[k] = q_mul(quats[k], q_pow(delta, w))
    poses[:, :BODY] = q_to_aa(quats)
    start_report = {'pose': args.start_pose, 'frames': n, 'start_to_idle_deg_before': round(before, 2)}
    print(f'OM_FLOWHMR start from {args.start_pose} over {n} frames (was {before:.1f} deg off)')
arm_pose_report = None
if args.arm_pose_l:
    # The left arm off another capture (伊達 IdleK2's hanging pistol hand, 巡檢 2026-11-28): SMPL-H's left collar (13),
    # shoulder (16), elbow (18), wrist (20) and the left hand's fingers (22-36) take the donor frame's local turns on every
    # frame; parented to the spine, the arm follows the chest. The clip's own left arm (a second hand on the hilt) is gone.
    # NPZ@FRAME[:FOLLOW]: FOLLOW (0..1, default 0) keeps that share of the clip's own collar and shoulder swing about their
    # average on top of the held pose, so the arm sways with the strike instead of hanging dead (巡檢 2026-11-28).
    path_, _, at_ = args.arm_pose_l.rpartition('@')
    at_, _, follow_ = at_.partition(':')
    follow_ = float(follow_) if follow_ else 0.0
    assert 0.0 <= follow_ <= 1.0, '--arm-pose-l: FOLLOW is 0..1'
    donor_ = np.asarray(np.load(path_)['poses'], np.float64).reshape(-1, poses.shape[1], 3)
    assert donor_.shape[1] == poses.shape[1], '--arm-pose-l: the donor has another joint count'
    d_ = aa_to_q(donor_[int(at_), :BODY])
    arm_ = [13, 16, 18, 20]
    moved_ = float(q_angle(quats[first:last + 1][:, arm_], np.broadcast_to(d_[arm_], quats[first:last + 1][:, arm_].shape)).mean())
    sway_ = None
    if follow_ > 0:
        sway_ = {}
        for jn_ in (13, 16):
            own_ = quats[:, jn_].copy()
            own_ *= np.where(np.sum(own_ * own_[first], axis=-1, keepdims=True) < 0, -1.0, 1.0)
            mean_ = own_[first:last + 1].mean(axis=0); mean_ /= np.linalg.norm(mean_)
            dev_ = q_mul(np.broadcast_to(q_conj(mean_), own_.shape), own_)
            quats[:, jn_] = q_mul(np.broadcast_to(d_[jn_], own_.shape), q_pow(dev_, follow_))
            sway_[jn_] = round(float(q_angle(quats[first:last + 1, jn_], np.broadcast_to(d_[jn_], (last + 1 - first, 4))).max()), 2)
        quats[:, [18, 20]] = d_[[18, 20]]
    else:
        quats[:, arm_] = d_[arm_]
    poses[:, :BODY] = q_to_aa(quats)
    poses[:, 22:37] = donor_[int(at_), 22:37]
    arm_pose_report = {'pose': args.arm_pose_l, 'joints': arm_, 'fingers': [22, 36], 'mean_turn_deg': round(moved_, 2),
                       'follow': follow_, **({'sway_max_deg': sway_} if sway_ else {})}
    print(f'OM_FLOWHMR left arm from {args.arm_pose_l} ({moved_:.1f} deg off the clip own arm on average)')
smooth_report = None
if args.smooth > 0:
    # Jitter is frame-to-frame back-and-forth; a small Gaussian (sigma ~1 frame) removes it and keeps a blow's timing.
    # Weighted quaternion mean per joint (signs aligned to the centre frame), a loop wraps around its seam.
    sigma = args.smooth
    radius = max(1, int(round(3 * sigma)))
    weights = np.exp(-0.5 * (np.arange(-radius, radius + 1) / sigma) ** 2)
    span = list(range(first, (last + 1) if not loop_report else last + 1))
    n = len(span)
    src_q, src_p = quats.copy(), np.array(pelvis_path, np.float64)
    pelvis_path = np.array(pelvis_path, np.float64)

    def at(k):
        if loop_report:
            return first + (k - first) % n
        return min(max(k, first), last)
    for k in span:
        centre = src_q[k]
        total_q = np.zeros_like(centre)
        total_p = np.zeros(3)
        for w, o in zip(weights, range(-radius, radius + 1)):
            q = src_q[at(k + o)]
            q = np.where(np.sum(q * centre, axis=-1, keepdims=True) < 0, -q, q)
            total_q += w * q
            total_p += w * src_p[at(k + o)]
        quats[k] = total_q / np.linalg.norm(total_q, axis=-1, keepdims=True)
        pelvis_path[k] = total_p / weights.sum()
    poses[:, :BODY] = q_to_aa(quats)
    smooth_report = {'sigma': sigma}
    print(f'OM_FLOWHMR smooth sigma {sigma:g} frames')
settle_report = None
if args.settle > 0 and not loop_report:
    # The tail eases into the first frame's pose and pelvis height (Honda 2026-11-10: 戰國最強 ended 20+ cm low).
    n = min(args.settle, (last - first) // 2)
    pelvis_path = np.array(pelvis_path, np.float64)
    before = float(q_angle(quats[last], quats[first]).mean())
    for k in range(last - n + 1, last + 1):
        t = (k - (last - n)) / n
        w = t * t * (3 - 2 * t)
        delta = q_mul(q_conj(quats[k]), quats[first])
        quats[k] = q_mul(quats[k], q_pow(delta, w))
        pelvis_path[k][1] = (1 - w) * pelvis_path[k][1] + w * pelvis_path[first][1]
    poses[:, :BODY] = q_to_aa(quats)
    settle_report = {'frames': n, 'end_to_start_deg_before': round(before, 2)}
    print(f'OM_FLOWHMR settle last {n} frames (end was {before:.1f} deg from the start pose)')
speed_report = None
if args.loop_frames:
    assert loop_report, '--loop-frames needs --loop'
    assert not retime_report and abs(args.speed - 1.0) <= 1e-3, '--loop-frames sets the speed itself: no --speed or --retime with it'
    args.speed = loop_report['frames'] / float(args.loop_frames)
    loop_report['resampled_frames'] = int(args.loop_frames)
    print(f'OM_FLOWHMR loop resampled {loop_report["frames"]} -> {args.loop_frames} frames (speed x{args.speed:.4f})')
if retime_report or abs(args.speed - 1.0) > 1e-3:
    # Resample [first, last] (a loop: [first, last + 1), its wrap) at speed x: slerp every joint, lerp the pelvis path.
    assert 0.25 <= args.speed <= 4.0, '--speed between 0.25 and 4'
    span = (last + 1 - first) if loop_report else (last - first)
    count = max(2, int(round(span / args.speed)) + (0 if loop_report else 1))
    step = span / (count if loop_report else count - 1)
    if retime_report:
        count = int(round(retime_report['seconds'] * FPS)) + 1
        step = None
    key_frame = retime_report['impact_s'] * FPS if retime_report else 0.0
    allq = aa_to_q(poses)
    newq, newp = [], []

    def source_at(k):
        if not retime_report:
            return first + k * step
        key = retime_report['source_key']
        if k <= key_frame:
            return first + (key - first) * k / key_frame
        return key + (last - key) * (k - key_frame) / (count - 1 - key_frame)
    source_frames = []
    for k in range(count):
        x = source_at(k)
        source_frames.append(round(float(x), 3))
        i0 = min(int(np.floor(x)), total - 1)
        i1 = min(i0 + 1, total - 1)
        w = x - i0
        a, b = allq[i0], allq[i1]
        b = np.where(np.sum(a * b, axis=-1, keepdims=True) < 0, -b, b)
        newq.append(q_mul(a, q_pow(q_mul(q_conj(a), b), w)))
        newp.append((1 - w) * np.asarray(pelvis_path[i0]) + w * np.asarray(pelvis_path[i1]))
    # source_frames: the source frame each clip frame came from (a --retime warp is not one step; the demo syncs on it).
    speed_report = {'speed': args.speed, 'source_first': first, 'source_step': step, 'frames': count,
                    'source_frames': source_frames}
    poses = q_to_aa(np.array(newq))
    pelvis_path = np.array(newp)
    quats = aa_to_q(poses[:, :BODY])
    total, first, last = count, 0, count - 1
    print(f'OM_FLOWHMR speed x{args.speed:g}: {count} frames')


def quat(axis_angle):
    v = Vector(axis_angle)
    return Quaternion(v.normalized(), v.length) if v.length > 1e-9 else Quaternion()


def smpl_world(frame):
    world = []
    for j in range(poses.shape[1] if poses.shape[1] == 52 else 22):
        local = quat(poses[frame, j])
        world.append(local if PARENTS[j] < 0 else world[PARENTS[j]] @ local)
    # Into Blender axes: the same turn seen from Z-up.
    return [TO_BLENDER @ q @ TO_BLENDER.inverted() for q in world]


def blender_point(p):
    return TO_BLENDER @ Vector(p)


def heading(v):
    return atan2(v.y, v.x)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=args.library, ignore_leaf_bones=False)
library = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
tpose = next(a for a in bpy.data.actions if a.name.endswith('|A_TPose'))
library.animation_data_create()
library.animation_data.action = tpose
if tpose.slots:
    library.animation_data.action_slot = tpose.slots[0]
bpy.context.scene.frame_set(int(tpose.frame_range[0]))
bpy.context.view_layer.update()
to_world = library.matrix_world.copy()
library_t = {b: (to_world @ library.pose.bones[b].matrix).to_quaternion() for b, _ in PAIRS if b in library.pose.bones}
missing = [b for b, _ in PAIRS if b not in library.pose.bones]
assert not missing, f'library lacks bones {missing}'
pelvis_t = (to_world @ library.pose.bones['pelvis'].matrix).translation.copy()
across_t = (to_world @ library.pose.bones['thigh_r'].matrix).translation - (to_world @ library.pose.bones['thigh_l'].matrix).translation
library_front = UP.cross(Vector((across_t.x, across_t.y, 0))).normalized()
# SMPL's T-pose faces -Y once in Blender axes; turn the whole motion so it faces the library's front.
smpl_front = blender_point((0, 0, 1))
rest_turn = Quaternion(UP, heading(library_front) - heading(smpl_front))
# 駝背 (使用者 2026-11-25「大谷吉繼為什麼都駝背了？頭抬起來」, B): SMPL's zero pose maps onto the library's A_TPose, whose
# spine leans pelvis->Head +4.8 degrees forward where SMPL's rest leans -1.4; every clip carried the 6.2 degrees onto the
# upright heroes (the retarget copies the library's directions). The upper body's rest turned back by that much, about the
# hips' left-right axis, so an upright person stands upright on the library. The pelvis keeps its own (the legs hang off it).
SMPL_REST_LEAN_DEG = -1.4   # SMPL-H neutral rest, pelvis (0) -> head (15), forward positive
SPINE_UPRIGHT = ('spine_01', 'spine_02', 'spine_03', 'neck_01', 'Head')
spine_upright_report = None
if args.spine_upright:
    _ph = lambda n: (to_world @ library.pose.bones[n].matrix).translation
    _v = _ph('Head') - _ph('pelvis')
    _lean = degrees(atan2(_v.dot(library_front), _v.z))
    _axis = across_t.normalized()
    _turn = None
    for _sgn in (1.0, -1.0):
        _q = Quaternion(_axis, radians(_sgn * (_lean - SMPL_REST_LEAN_DEG)))
        _w = _q @ _v
        if abs(degrees(atan2(_w.dot(library_front), _w.z)) - SMPL_REST_LEAN_DEG) < 0.5:
            _turn = _q
            break
    assert _turn is not None, 'spine upright: no turn brings the A_TPose lean to SMPL rest'
    for _b in SPINE_UPRIGHT:
        library_t[_b] = _turn @ library_t[_b]
    spine_upright_report = {'library_lean_deg': round(_lean, 2), 'smpl_rest_lean_deg': SMPL_REST_LEAN_DEG, 'turn_deg': round(_lean - SMPL_REST_LEAN_DEG, 2)}
    print(f'OM_FLOWHMR spine upright: A_TPose pelvis->Head {_lean:+.1f} deg, turned {_lean - SMPL_REST_LEAN_DEG:.1f} deg back')
ratio = args.ratio if args.ratio > 0 else pelvis_t.z / subject_height


def body_front(world):
    # The pelvis turn applied to the library's front: what the hips face at this frame.
    v = rest_turn @ world[0] @ rest_turn.inverted() @ library_front
    return Vector((v.x, v.y, 0))


facing = 0.0
if args.face_frame is not None:
    # An attack's contact frame: the hips and the chest (spine3) split the difference about the front, so both stay
    # close to where the unit faces when the blow lands (omfue OmBodyFacingTests allows 16 degrees each).
    # --face-frame is a source frame; after --speed the poses are resampled, so map it into the new frames.
    at = args.face_frame
    if retime_report:
        # Back through the retime warp: the wind-up [a, key] onto [0, impact], the follow-through onto the rest.
        a_, b_ = retime_report['source']
        key, kf, end = retime_report['source_key'], retime_report['impact_s'] * FPS, len(poses) - 1
        at = int(round(kf * (at - a_) / (key - a_) if at <= key else kf + (end - kf) * (at - key) / (b_ - key)))
    elif speed_report:
        at = int(round((at - speed_report['source_first']) / speed_report['source_step']))
    world_at = smpl_world(min(max(at, 0), len(poses) - 1))
    chest = rest_turn @ world_at[9] @ rest_turn.inverted() @ library_front
    mid = body_front(world_at).normalized() + Vector((chest.x, chest.y, 0)).normalized()
    face_at = min(max(at, 0), len(poses) - 1) - first
    if mid.length > 1e-6:
        facing = heading(library_front) - heading(mid)
elif args.face != 'none':
    span = range(first, min(last, first + FPS) + 1) if args.face == 'first' else range(first, last + 1)
    sum_front = Vector((0, 0, 0))
    for frame in span:
        front = body_front(smpl_world(frame))
        if front.length > 1e-6:
            sum_front += front.normalized()
    if sum_front.length > 1e-6:
        facing = heading(library_front) - heading(sum_front)
face_turn = Quaternion(UP, facing)
# The whole posed body turns by face_turn; each joint's own turn is first carried from SMPL's rest frame into the library's.
turn = face_turn @ rest_turn
# --face-ramp: the hips' facing, before any strike turn; frames before the ramp keep it.
facing_hips = facing
RAMP = None
start = blender_point(pelvis_path[first])
print(f'OM_FLOWHMR source {source_name} frames {first}-{last} of {total} ratio {ratio:.4f} '
      f'subject pelvis {subject_height:.3f} m facing {degrees(facing):+.1f} deg root {args.root_motion}')

clip_name = args.out.replace('\\', '/').split('/')[-1].rsplit('.', 1)[0]
baked = bpy.data.actions.new(name='Armature|Armature|' + clip_name)
library.animation_data.action = baked
slot = baked.slots.new(id_type='OBJECT', name=library.name)
library.animation_data.action_slot = slot
for pb in library.pose.bones:
    pb.rotation_mode = 'QUATERNION'
    pb.matrix_basis = Matrix.Identity(4)
bpy.context.view_layer.update()
order = sorted(PAIRS, key=lambda row: len(library.pose.bones[row[0]].parent_recursive))
to_armature = to_world.inverted()
hand_joints = poses.shape[1] == 52
TRACKED = ('pelvis', 'Head', 'hand_r', 'hand_l', 'foot_l', 'foot_r', 'ball_l', 'ball_r', 'upperarm_l', 'upperarm_r')


def bake_pass(lift):
    global frames, track
    frames, track = 0, []
    for frame in range(first, last + 1):
        bake_frame(frame, lift[frame - first] if lift is not None else 0.0)


def ramp_weight(k):
    # 0 before the ramp, 1 from its end on; smoothstep between.
    a, b = RAMP['from'], RAMP['to']
    if k >= b:
        return 1.0
    if k <= a:
        return 0.0
    x = (k - a) / (b - a)
    return x * x * (3 - 2 * x)


def bake_frame(frame, lift):
    global frames
    world = smpl_world(frame)
    if RAMP:
        # This frame's own facing: from the hips' toward the full strike turn.
        face_turn = Quaternion(UP, facing_hips + ramp_weight(frame - first) * (facing - facing_hips))
        turn = face_turn @ rest_turn
    else:
        face_turn, turn = globals()['face_turn'], globals()['turn']
    path = blender_point(pelvis_path[frame])
    if args.root_motion == 'inplace':
        horizontal = Vector((0, 0, 0))
    else:
        horizontal = turn @ Vector((path.x - start.x, path.y - start.y, 0)) * ratio
    height = (path.z - floor) * ratio + lift
    if SPINE_LEAN:
        # The hips' left-right axis this frame (the library's thigh_l -> thigh_r turned with the pelvis); a positive turn
        # about it takes up toward the back.
        lean_axis = (face_turn @ rest_turn @ world[0] @ rest_turn.inverted()) @ across_t.normalized()
    if ARM_ABDUCT:
        # The chest this frame (SMPL spine3 turned like the bones); each arm's turn axis is down x outward, so a positive
        # angle carries a hanging arm toward its own side whatever way the chest faces. Every bone of the arm takes the
        # same world turn, so the elbow and the fingers keep their bend and the arm swings whole about the shoulder.
        chest = face_turn @ rest_turn @ world[9] @ rest_turn.inverted()
        down = chest @ -UP
        abduct = {}
        for side, sign in (('l', -1), ('r', 1)):
            if ARM_ABDUCT[side]:
                axis = down.cross(chest @ (across_t.normalized() * sign)).normalized()
                abduct[side] = Quaternion(axis, radians(ARM_ABDUCT[side]))
    for bone, joint in order:
        if joint >= len(world):
            continue
        rotation = face_turn @ rest_turn @ world[joint] @ rest_turn.inverted() @ library_t[bone]
        if SPINE_LEAN and bone in SPINE_LEAN:
            rotation = Quaternion(lean_axis, radians(SPINE_LEAN[bone])) @ rotation
        if ARM_ABDUCT and ARM_SIDE.get(bone) in abduct:
            rotation = abduct[ARM_SIDE[bone]] @ rotation
        pb = library.pose.bones[bone]
        at = (to_world @ pb.matrix).translation.copy()
        if bone == 'pelvis':
            at = Vector((pelvis_t.x + horizontal.x, pelvis_t.y + horizontal.y, height))
        pb.matrix = to_armature @ (Matrix.Translation(at) @ rotation.to_matrix().to_4x4())
        bpy.context.view_layer.update()
    if HAND_FLOOR and HAND_FLOOR['from'] <= frames / FPS <= HAND_FLOOR['to']:
        # The hand under the floor line (cm, library world, the floor at 0 as --ground keeps the feet): the whole arm turned
        # up about the shoulder by the least angle that brings the hand there, its heading kept; the children follow.
        for side_ in (('l', 'r') if HAND_FLOOR['side'] == 'both' else (HAND_FLOOR['side'],)):
            up_b, hand_b = library.pose.bones['upperarm_' + side_], library.pose.bones['hand_' + side_]
            sh_ = (to_world @ up_b.matrix).translation.copy()
            hp_ = (to_world @ hand_b.matrix).translation.copy()
            need_ = HAND_FLOOR['cm'] / 100.0 - hp_.z
            if need_ > 1e-5 and HAND_FLOOR['lift'] == 'elbow':
                lo_b = library.pose.bones['lowerarm_' + side_]
                el_ = (to_world @ lo_b.matrix).translation.copy()
                lo_w_ = (to_world @ lo_b.matrix).copy()
                ve_ = el_ - sh_
                fe_ = Vector((ve_.x, ve_.y, 0.0))
                ze_ = (el_.z + need_ - sh_.z) / max(ve_.length, 1e-6)
                if fe_.length > 1e-6 and -1.0 < ze_ < 1.0:
                    ne_ = fe_.normalized() * sqrt(1.0 - ze_ * ze_) + Vector((0.0, 0.0, ze_))
                    te_ = ve_.normalized().rotation_difference(ne_)
                    pe_ = Matrix.Translation(sh_) @ te_.to_matrix().to_4x4() @ Matrix.Translation(-sh_)
                    up_b.matrix = to_armature @ (pe_ @ (to_world @ up_b.matrix))
                    bpy.context.view_layer.update()
                    d_ = (to_world @ lo_b.matrix).translation - el_
                    lo_b.matrix = to_armature @ (Matrix.Translation(d_) @ lo_w_)
                    bpy.context.view_layer.update()
                    HAND_FLOOR['lifted'][f'{frames}{side_}'] = round(need_ * 100.0, 2)
                    continue
                HAND_FLOOR['elbow_fallback'] += 1
            if need_ > 1e-5:
                v_ = hp_ - sh_
                reach_ = v_.length
                flat_ = Vector((v_.x, v_.y, 0.0))
                z_ = (hp_.z + need_ - sh_.z) / max(reach_, 1e-6)
                if flat_.length > 1e-6 and -1.0 < z_ < 1.0:
                    new_ = flat_.normalized() * sqrt(1.0 - z_ * z_) + Vector((0.0, 0.0, z_))
                    turn_ = v_.normalized().rotation_difference(new_)
                    pivot_ = Matrix.Translation(sh_) @ turn_.to_matrix().to_4x4() @ Matrix.Translation(-sh_)
                    up_b.matrix = to_armature @ (pivot_ @ (to_world @ up_b.matrix))
                    bpy.context.view_layer.update()
                    HAND_FLOOR['lifted'][f'{frames}{side_}'] = round(need_ * 100.0, 2)
    for pb in library.pose.bones:
        pb.keyframe_insert('rotation_quaternion', frame=frames)
        pb.keyframe_insert('location', frame=frames)
    track.append([list((to_world @ library.pose.bones[name].matrix).translation * 100) for name in TRACKED])
    frames += 1


frames, track = 0, []
bake_pass(None)
weapon_report = None
if args.face_weapon and args.face_frame is not None:
    # Measured on the bake: the line from the rear hand to the front one (farther from the pelvis) at the contact frame,
    # turned onto the library front, then baked again. A side-on spear lunge thrusts along that line, not the hips.
    pos = np.array(track)
    k = min(max(face_at, 0), len(pos) - 1)
    pel, hr, hl = (Vector(pos[k][TRACKED.index(n)]) for n in ('pelvis', 'hand_r', 'hand_l'))
    flat = lambda v: Vector((v.x, v.y, 0))
    front, rear = (hr, hl) if flat(hr - pel).length >= flat(hl - pel).length else (hl, hr)
    line = flat(front - rear)
    # Both hands on one pole sit 5-75 cm apart on the library body; farther is a capture that lost the hands (Honda
    # critical round 2: 133 cm, arms spread while the video holds the pole), and the line would be the shoulders.
    weapon_report = {'hands_apart_cm': round(line.length, 1), 'turned_deg': 0.0, 'used': False}
    if 5.0 < line.length <= 75.0:
        delta = heading(library_front) - heading(line)
        delta = (delta + pi) % (2 * pi) - pi
        facing += delta
        face_turn = Quaternion(UP, facing)
        turn = face_turn @ rest_turn
        bake_pass(None)
        weapon_report.update(turned_deg=round(degrees(delta), 1), used=True)
        print(f'OM_FLOWHMR face weapon: hands {line.length:.0f} cm apart, turned {degrees(delta):+.0f} deg')
    else:
        print(f'OM_FLOWHMR face weapon: hands {line.length:.0f} cm apart, not on one pole; hips and chest kept')
strike_report = None
if args.face_strike and args.face_frame is not None:
    # Measured on the bake around the contact (7 frames): the shoulders' midpoint to the striking hand (both: the hands'
    # midpoint), flat. The dummy stands beside the person facing the camera (dummy-first-frame.png), so the hips faced
    # front while the blow went sideways (2026-11-11, Honda 48-70 degrees). A hand within 20 cm of the shoulders reaches
    # nowhere (a raised fist, a battle cry): nothing is turned.
    pos = np.array(track)
    i = {n: TRACKED.index(n) for n in ('hand_r', 'hand_l', 'upperarm_l', 'upperarm_r')}
    flat = lambda v: Vector((v[0], v[1], 0))
    sumv = Vector((0, 0, 0))
    k0 = min(max(face_at, 0), len(pos) - 1)
    for k in range(max(0, k0 - 3), min(len(pos), k0 + 4)):
        sh = (Vector(pos[k][i['upperarm_l']]) + Vector(pos[k][i['upperarm_r']])) / 2
        hand = Vector(pos[k][i['hand_r']]) if args.face_strike == 'r' else Vector(pos[k][i['hand_l']]) if args.face_strike == 'l'             else (Vector(pos[k][i['hand_r']]) + Vector(pos[k][i['hand_l']])) / 2
        sumv += flat(hand - sh)
    n = min(len(pos), k0 + 4) - max(0, k0 - 3)
    reach = sumv.length / max(1, n)
    strike_report = {'reach_cm': round(reach, 1), 'turned_deg': 0.0, 'used': False}
    if reach >= 20.0:
        delta = heading(library_front) - heading(sumv)
        delta = (delta + pi) % (2 * pi) - pi
        facing += delta
        face_turn = Quaternion(UP, facing)
        turn = face_turn @ rest_turn
        bake_pass(None)
        strike_report.update(turned_deg=round(degrees(delta), 1), used=True)
        print(f'OM_FLOWHMR face strike: reach {reach:.0f} cm, turned {degrees(delta):+.0f} deg')
    else:
        print(f'OM_FLOWHMR face strike: reach {reach:.0f} cm, nothing turned')
turn_report = None
if abs(args.face_turn) > 1e-6:
    # On top of hips, chest and the weapon line: a turn measured on the game clip's shown pole (two_hand_lines). The
    # captured person stands facing the camera with the dummy at the side (Honda 2026-11-11: the spear 48-70 degrees off
    # the front), so the body alone strikes sideways; this puts the weapon on the front and the body side-on.
    facing += radians(args.face_turn)
    face_turn = Quaternion(UP, facing)
    turn = face_turn @ rest_turn
    bake_pass(None)
    turn_report = {'turned_deg': round(args.face_turn, 1)}
    print(f'OM_FLOWHMR face turn: {args.face_turn:+.0f} deg')
ramp_report = None
if args.face_ramp_start is not None and args.face_frame is not None:
    # The facing at the first frame that puts the baked hips DEGREES off the front: body_front is where the hips face
    # under no turn, and facing turns it onto heading(library_front) (as the --face-frame facing above).
    # The frame the game starts the slot at (--face-ramp-from; criticals 0.35 s, some casts later): the turn starts there.
    k0 = max(0, int(round(args.face_ramp_from * FPS)))
    assert first + k0 <= last, (f'--face-ramp-from {args.face_ramp_from} s is past the clip ({(last - first) / FPS:.2f} s): '
                                'fix the slot start in the visuals or pass --face-ramp-from')
    front0 = body_front(smpl_world(first + k0))
    start_facing = heading(library_front) - heading(front0) + radians(args.face_ramp_start) if front0.length > 1e-6 else facing
    delta_deg = args.face_ramp_share * degrees((facing - start_facing + pi) % (2 * pi) - pi)
    facing_hips = facing - radians(delta_deg)
    # Full by 3 frames before the blow: the face frame, or the retime's impact when that comes first (火槍組 2026-11-24:
    # 雜賀 Attack3 fires at its retime key 61 while faced at 67; ramping to the face frame left the shot 12 degrees short).
    hit_k = face_at
    if retime_report and args.face_ramp_end == 'impact':
        hit_k = min(hit_k, int(round(retime_report['impact_s'] * FPS)) - first)
    assert args.face_ramp_end_back >= 0, '--face-ramp-end-back takes 0 or more frames'
    end_k = max(0, hit_k - args.face_ramp_end_back)
    RAMP = {'from': k0, 'to': end_k} if end_k > k0 else None
    peak = 1.5 * abs(delta_deg) * FPS / (end_k - k0) if end_k > k0 else None
    if not RAMP:
        print(f'OM_FLOWHMR face ramp start: WARNING the game start frame {k0} is not before the turn end {end_k}: no ramp')
    if RAMP:
        bake_pass(None)
    ramp_report = {'turned_deg': round(delta_deg, 1), 'from_frame': k0, 'to_frame': end_k, 'start_hips_deg': args.face_ramp_start, 'from_s': args.face_ramp_from, 'hit_frame': hit_k, 'end': args.face_ramp_end, 'share': args.face_ramp_share,
                   'seconds': round((end_k - k0) / FPS, 3), 'peak_deg_per_s': round(peak, 1) if peak else None}
    if args.face_ramp_end_back != 3:
        ramp_report['end_back'] = args.face_ramp_end_back
    print(f'OM_FLOWHMR face ramp start: hips {args.face_ramp_start:+.0f} deg at frame {k0}, {delta_deg:+.0f} deg '
          f'over frames {k0}-{end_k} (peak {peak if peak else 0:.0f} deg/s)')
elif args.face_ramp > 0 and args.face_frame is not None and abs(facing - facing_hips) > 1e-6:
    delta_deg = degrees((facing - facing_hips + pi) % (2 * pi) - pi)
    facing = facing_hips + radians(delta_deg)
    end_k = max(0, face_at - 3)
    span = max(1, int(round(args.face_ramp * FPS)))
    # smoothstep peaks at 1.5x the mean rate
    need = int(np.ceil(1.5 * abs(delta_deg) * FPS / 360.0))
    span = min(max(span, need), end_k) if end_k > 0 else 0
    RAMP = {'from': end_k - span, 'to': end_k}
    peak = 1.5 * abs(delta_deg) * FPS / span if span else None
    bake_pass(None)
    ramp_report = {'turned_deg': round(delta_deg, 1), 'from_frame': end_k - span, 'to_frame': end_k,
                   'seconds': round(span / FPS, 3), 'peak_deg_per_s': round(peak, 1) if peak else None}
    print(f'OM_FLOWHMR face ramp: {delta_deg:+.0f} deg over frames {end_k - span}-{end_k} '
          f'({span / FPS:.2f} s, peak {peak if peak else 0:.0f} deg/s)')
ground_report = None
if args.ground:
    # The lowest of the feet per frame (cm, Z up); lift where it is under the floor, a running max over 5 frames so the
    # body rises and settles instead of popping. Lifts are in library meters for the pelvis height.
    low = np.array(track)[:, [TRACKED.index(n) for n in ('foot_l', 'foot_r', 'ball_l', 'ball_r')], 2].min(axis=1)
    need = np.maximum(0.0, -low)
    if need.max() > 0.5:
        lift = np.array([need[max(0, k - 2):k + 3].max() for k in range(len(need))]) / 100.0
        bake_pass(lift)
        ground_report = {'max_lift_cm': round(float(need.max()), 2), 'frames_lifted': int((need > 0.5).sum())}
        print(f'OM_FLOWHMR ground: lifted up to {need.max():.1f} cm on {(need > 0.5).sum()} frames')
treadmill_report = None
if args.treadmill_lock is not None:
    # 履帶支撐腳鎖定（B 2026-11-29，巡檢選 a）：FlowHMR 估的腳落地時還在往前擺，著地格相對身體的速度從 70 跳到 650 cm/s，
    # 遊戲用著地格的平均速度換播放倍率，速度不一的格就滑。每段「較低那隻腳、離最低腳 CM 內」改成以遊戲取樣的速度等速
    # 往後，高度和腳掌轉向不變；大腿、小腿用兩骨 IK 跟上，膝蓋留在原來那一側，前後各 2 格漸入漸出。
    H_ = float(args.treadmill_lock)
    pos_ = np.array(track)
    side_ix = {'l': TRACKED.index('foot_l'), 'r': TRACKED.index('foot_r')}
    feet_ = {s_: pos_[:, i_].copy() for s_, i_ in side_ix.items()}
    n_ = len(pos_)
    low_ = float(min(feet_['l'][:, 2].min(), feet_['r'][:, 2].min()))
    lower_ = np.where(feet_['l'][:, 2] <= feet_['r'][:, 2], 'l', 'r')
    cyc_ = loop_report is not None

    def _sampled(ft_):
        # The game's rule: steps where the lower foot stays the same one and both ends within 3 cm of the lowest foot.
        dist__, time__, dir__, steps__ = 0.0, 0.0, np.zeros(2), []
        for k_ in range(1, n_):
            s_ = lower_[k_]
            if s_ != lower_[k_ - 1] or ft_[s_][k_, 2] > low_ + 3.0 or ft_[s_][k_ - 1, 2] > low_ + 3.0:
                continue
            d_ = ft_[s_][k_, :2] - ft_[s_][k_ - 1, :2]
            dist__ += float(np.linalg.norm(d_)); time__ += 1.0 / FPS; dir__ += d_; steps__.append((k_, d_))
        return dist__, time__, dir__, steps__
    dist0, time0, dir0, steps0 = _sampled(feet_)
    assert time0 > 0 and np.linalg.norm(dir0) > 1e-6, '--treadmill-lock: no grounded steps (a treadmill run with --root-motion inplace?)'
    v_ = dist0 / time0
    u_ = dir0 / np.linalg.norm(dir0)
    # The foot's length: ankle to the toe tip (the ball bone's tail), at rest.
    foot_len = {s_: (library.data.bones['ball_' + s_].tail_local - library.data.bones['foot_' + s_].head_local).length
                * to_world.to_scale()[0] * 100.0 for s_ in ('l', 'r')}
    BLEND_ = 2
    want = {}
    for s_ in ('l', 'r'):
        mask_ = (lower_ == s_) & (feet_[s_][:, 2] <= low_ + H_)
        # Once in, held until the foot stops being the lower one (巡檢 2026-11-29, A jb22/jb23: the hero's ankle stays within
        # the game's 3 cm through the push-off while the library's rises 12-15 cm, so the eased frames after a height window
        # were counted by the game's sampler at 50-140 cm/s and the sampled speed fell 199 -> 167, the foot slid more). The
        # eased frames then fall where the other foot is the lower one, which the sampler never counts.
        for _p in range(2):
            for k_ in (range(n_) if not cyc_ else range(2 * n_)):
                k1_, k0_ = k_ % n_, (k_ - 1) % n_
                if (k_ >= 1 or cyc_) and not mask_[k1_] and mask_[k0_] and lower_[k1_] == s_:
                    mask_[k1_] = True
        runs_ = []
        if cyc_ and mask_.all():
            runs_ = [list(range(n_))]
        else:
            k0_ = int(np.argmin(mask_)) if cyc_ else -1
            cur_ = []
            for j_ in (range(1, n_ + 1) if cyc_ else range(0, n_)):
                k_ = (k0_ + j_) % n_ if cyc_ else j_
                if mask_[k_]:
                    cur_.append(k_)
                elif cur_:
                    runs_.append(cur_)
                    cur_ = []
            if cur_:
                runs_.append(cur_)
        for run_ in runs_:
            m_ = len(run_)
            c_ = feet_[s_][run_, :2].mean(axis=0)
            for j_ in range(-BLEND_, m_ + BLEND_):
                if 0 <= j_ < m_:
                    k_, w_ = run_[j_], 1.0
                else:
                    off_ = -j_ if j_ < 0 else j_ - m_ + 1
                    k_ = run_[0] - off_ if j_ < 0 else run_[-1] + off_
                    if cyc_:
                        k_ %= n_
                    elif not 0 <= k_ < n_:
                        continue
                    w_ = (BLEND_ + 1 - off_) / (BLEND_ + 1.0)
                if (s_, k_) in want and want[(s_, k_)][1] >= w_:
                    continue
                # Before and after the run the foot eases toward the run's first / last point, not along the line past it
                # (RunKW 118-119: the line carried on past the landing put the swinging foot 25 cm ahead).
                jc_ = min(max(j_, 0), m_ - 1)
                want[(s_, k_)] = (c_ + u_ * v_ * (jc_ - (m_ - 1) / 2.0) / FPS, w_)
    clamped_, shift_max, knee_ = 0, 0.0, []
    for k_ in range(n_):
        todo_ = [(s_, want[(s_, k_)]) for s_ in ('l', 'r') if (s_, k_) in want]
        if not todo_:
            continue
        bpy.context.scene.frame_set(k_)
        bpy.context.view_layer.update()
        for s_, (t_xy, w_) in todo_:
            th_, ca_, fo_ = (library.pose.bones[b_ + s_] for b_ in ('thigh_', 'calf_', 'foot_'))
            Hp = (to_world @ th_.matrix).translation.copy()
            Kp = (to_world @ ca_.matrix).translation.copy()
            Mf = (to_world @ fo_.matrix).copy()
            Ap = Mf.translation.copy()
            T_ = Vector(((Ap.x * 100.0 + w_ * (t_xy[0] - Ap.x * 100.0)) / 100.0,
                         (Ap.y * 100.0 + w_ * (t_xy[1] - Ap.y * 100.0)) / 100.0, Ap.z))
            shift_max = max(shift_max, (T_ - Ap).length * 100.0)
            if (T_ - Ap).length < 1e-7:
                continue
            L1, L2 = (Kp - Hp).length, (Ap - Kp).length
            d_ = (T_ - Hp).length
            if d_ > 0.995 * (L1 + L2):
                T_ = Hp + (T_ - Hp) * (0.995 * (L1 + L2) / d_)
                d_ = (T_ - Hp).length
                clamped_ += 1
            d_ = max(d_, abs(L1 - L2) + 1e-6)
            ud_ = (T_ - Hp) / d_
            sd_ = (Kp - Hp) - ud_ * (Kp - Hp).dot(ud_)
            if sd_.length < 1e-8:
                sd_ = ((Kp - Hp).cross(Ap - Hp)).cross(ud_)
            sd_.normalize()
            cos_a = max(-1.0, min(1.0, (L1 * L1 + d_ * d_ - L2 * L2) / (2 * L1 * d_)))
            Kn = Hp + L1 * (ud_ * cos_a + sd_ * sqrt(max(0.0, 1.0 - cos_a * cos_a)))
            r1_ = (Kp - Hp).rotation_difference(Kn - Hp)
            th_.matrix = to_armature @ (Matrix.Translation(Hp) @ r1_.to_matrix().to_4x4() @ Matrix.Translation(-Hp) @ (to_world @ th_.matrix))
            bpy.context.view_layer.update()
            K2 = (to_world @ ca_.matrix).translation.copy()
            A2 = (to_world @ fo_.matrix).translation.copy()
            r2_ = (A2 - K2).rotation_difference(T_ - K2)
            ca_.matrix = to_armature @ (Matrix.Translation(K2) @ r2_.to_matrix().to_4x4() @ Matrix.Translation(-K2) @ (to_world @ ca_.matrix))
            bpy.context.view_layer.update()
            fo_.matrix = to_armature @ (Matrix.Translation((to_world @ fo_.matrix).translation) @ Mf.to_3x3().to_4x4())
            bpy.context.view_layer.update()
            K3 = (to_world @ ca_.matrix).translation
            A3 = (to_world @ fo_.matrix).translation
            knee_.append(degrees((Hp - K3).angle(A3 - K3)))
            for b_ in (th_, ca_, fo_):
                b_.keyframe_insert('rotation_quaternion', frame=k_)
                b_.keyframe_insert('location', frame=k_)
    # The tracked points again, for the report and quality().
    for k_ in range(n_):
        bpy.context.scene.frame_set(k_)
        bpy.context.view_layer.update()
        track[k_] = [list((to_world @ library.pose.bones[name].matrix).translation * 100) for name in TRACKED]
    pos1_ = np.array(track)
    feet1_ = {s_: pos1_[:, i_].copy() for s_, i_ in side_ix.items()}
    dist1, time1, dir1, steps1 = _sampled(feet1_)

    def _slip(steps__):
        return [float(np.linalg.norm(d_ - u_ * v_ / FPS)) / foot_len[lower_[k_]] * 100.0 for k_, d_ in steps__]
    sb_, sa_ = _slip(steps0), _slip(steps1)
    treadmill_report = {'cm': H_, 'speed_cm_s': round(v_, 1), 'speed_after_cm_s': round(dist1 / time1, 1) if time1 else None,
                        'dir': [round(float(x), 4) for x in u_], 'foot_len_cm': {s_: round(x_, 1) for s_, x_ in foot_len.items()},
                        'frames_moved': len(want), 'max_shift_cm': round(shift_max, 2), 'clamped': clamped_,
                        'knee_deg': [round(min(knee_), 1), round(max(knee_), 1)] if knee_ else None,
                        'grounded_steps': [len(steps0), len(steps1)],
                        'slip_pct_max': [round(max(sb_), 2) if sb_ else None, round(max(sa_), 2) if sa_ else None],
                        'slip_pct_median': [round(float(np.median(sb_)), 2) if sb_ else None, round(float(np.median(sa_)), 2) if sa_ else None]}
    print('OM_FLOWHMR treadmill lock ' + json.dumps(treadmill_report))
settle_step_report = None
if args.settle_step is not None:
    # 收腳踏步（B 2026-11-29，巡檢選 (b)：滑步就是使用者在意的腳不對）：--settle 把整個姿勢往起始姿勢轉過去，腳貼地滑回。
    # 收腳段（bake 在 retime 前對原片最後 settle.frames 格做，這裡換成片段格）改成兩步：滑得多的腳先抬起踏到收腳後的位置，
    # 另一隻鎖在原地當支撐；接著另一隻踏，先踏的那隻鎖在落點。抬腳高度在步子中間最高（正弦），水平位置照 smoothstep。
    assert settle_report, '--settle-step needs --settle'
    n_ = len(track)
    ns_ = float(settle_report['frames'])
    if speed_report:
        sf_ = speed_report['source_frames']
        span_ = [k_ for k_ in range(n_) if sf_[k_] > sf_[-1] - ns_]
    else:
        span_ = [k_ for k_ in range(n_) if k_ > n_ - 1 - ns_]
    assert len(span_) >= 4 and span_[0] >= 1, '--settle-step: the settle span is under 4 clip frames'
    pos_ = np.array(track)
    side_ix = {'l': TRACKED.index('foot_l'), 'r': TRACKED.index('foot_r')}
    at_, end_ = span_[0] - 1, n_ - 1
    Pa_ = {s_: pos_[at_, i_].copy() for s_, i_ in side_ix.items()}
    Pe_ = {s_: pos_[end_, i_].copy() for s_, i_ in side_ix.items()}
    slide_ = {s_: float(np.linalg.norm(Pe_[s_][:2] - Pa_[s_][:2])) for s_ in ('l', 'r')}
    order_ = sorted(('l', 'r'), key=lambda s_: -slide_[s_])
    m_ = len(span_)
    halves_ = {order_[0]: span_[:m_ // 2], order_[1]: span_[m_ // 2:]}
    lift_ = float(args.settle_step)
    goal_ = {}
    # --settle-step-turn: each foot's world turn at the frame before the settle and at the clip's end (the landing), and where
    # its ball sits in the foot's own frame (the toe's direction), read before the span is changed.
    turn_lock_ = bool(args.settle_step_turn)
    rot_goal_, toe_off_, knee_toe_ = {}, {}, []
    if turn_lock_:
        Ra_, Re_ = {}, {}
        for k__, store_ in ((at_, Ra_), (end_, Re_)):
            bpy.context.scene.frame_set(k__)
            bpy.context.view_layer.update()
            for s_ in ('l', 'r'):
                M__ = to_world @ library.pose.bones['foot_' + s_].matrix
                store_[s_] = M__.to_quaternion()
                if k__ == at_:
                    toe_off_[s_] = M__.to_3x3().inverted() @ ((to_world @ library.pose.bones['ball_' + s_].matrix).translation - M__.translation)
    for s_ in ('l', 'r'):
        steps_ = halves_[s_] if slide_[s_] >= 2.0 else []
        for k_ in span_:
            if steps_ and k_ in steps_:
                t_ = (steps_.index(k_) + 1) / len(steps_)
                w_ = t_ * t_ * (3 - 2 * t_)
                p_ = Pa_[s_] + (Pe_[s_] - Pa_[s_]) * w_
                p_[2] = Pa_[s_][2] + (Pe_[s_][2] - Pa_[s_][2]) * t_ + lift_ * sin(pi * t_)
            elif steps_ and k_ > steps_[-1]:
                p_ = Pe_[s_].copy()
            else:
                p_ = Pa_[s_].copy()
            goal_[(s_, k_)] = p_
            if turn_lock_:
                if steps_ and k_ in steps_:
                    # Lift first, turn in the air, land turned (巡檢 2026-11-29, A jb60): the turn only while the foot is up at
                    # least max(5 cm, half the lift), smoothstep over that part of the step.
                    thr_ = min(0.999, max(5.0, 0.5 * lift_) / lift_) if lift_ > 0 else 0.0
                    a0_ = asin(thr_) / pi; a1_ = 1.0 - a0_
                    u_ = min(1.0, max(0.0, (t_ - a0_) / max(1e-6, a1_ - a0_)))
                    rot_goal_[(s_, k_)] = Ra_[s_].slerp(Re_[s_], u_ * u_ * (3 - 2 * u_))
                elif steps_ and k_ > steps_[-1]:
                    rot_goal_[(s_, k_)] = Re_[s_].copy()
                else:
                    rot_goal_[(s_, k_)] = Ra_[s_].copy()
    clamped_, knee_, err_ = 0, [], 0.0
    for k_ in span_:
        bpy.context.scene.frame_set(k_)
        bpy.context.view_layer.update()
        for s_ in ('l', 'r'):
            th_, ca_, fo_ = (library.pose.bones[b_ + s_] for b_ in ('thigh_', 'calf_', 'foot_'))
            Hp = (to_world @ th_.matrix).translation.copy()
            Kp = (to_world @ ca_.matrix).translation.copy()
            Mf = (to_world @ fo_.matrix).copy()
            Ap = Mf.translation.copy()
            T_ = Vector(tuple(float(x_) / 100.0 for x_ in goal_[(s_, k_)]))
            if (T_ - Ap).length < 1e-7 and not turn_lock_:
                continue
            L1, L2 = (Kp - Hp).length, (Ap - Kp).length
            d_ = (T_ - Hp).length
            if d_ > 0.995 * (L1 + L2):
                T_ = Hp + (T_ - Hp) * (0.995 * (L1 + L2) / d_)
                d_ = (T_ - Hp).length
                clamped_ += 1
            d_ = max(d_, abs(L1 - L2) + 1e-6)
            ud_ = (T_ - Hp) / d_
            sd_ = (Kp - Hp) - ud_ * (Kp - Hp).dot(ud_)
            if sd_.length < 1e-8:
                sd_ = ((Kp - Hp).cross(Ap - Hp)).cross(ud_)
            sd_.normalize()
            if turn_lock_:
                # The knee follows the toe: the toe's direction square to the hip-ankle line; a knee more than
                # --settle-knee-toe off it turns about that line to the limit (the thigh takes the twist at the hip).
                toe_ = rot_goal_[(s_, k_)].to_matrix() @ toe_off_[s_]
                toe_ = toe_ - ud_ * toe_.dot(ud_)
                if toe_.length > 1e-8:
                    toe_.normalize()
                    off_ = degrees(sd_.angle(toe_))
                    if off_ > args.settle_knee_toe:
                        sgn_ = 1.0 if sd_.cross(toe_).dot(ud_) >= 0 else -1.0
                        sd_ = Quaternion(ud_, sgn_ * radians(off_ - args.settle_knee_toe)) @ sd_
                        sd_.normalize()
            cos_a = max(-1.0, min(1.0, (L1 * L1 + d_ * d_ - L2 * L2) / (2 * L1 * d_)))
            Kn = Hp + L1 * (ud_ * cos_a + sd_ * sqrt(max(0.0, 1.0 - cos_a * cos_a)))
            if turn_lock_:
                # The thigh turned whole (its roll too) so the knee lands on Kn: about the hip-ankle line first, then the
                # least turn for what is left; the twist sits at the hip.
                kv_ = (Kp - Hp) - ud_ * (Kp - Hp).dot(ud_)
                kt_ = (Kn - Hp) - ud_ * (Kn - Hp).dot(ud_)
                tw_ = kv_.rotation_difference(kt_) if kv_.length > 1e-8 and kt_.length > 1e-8 else Quaternion()
                r1_ = ((tw_ @ (Kp - Hp)).rotation_difference(Kn - Hp)) @ tw_
            else:
                r1_ = (Kp - Hp).rotation_difference(Kn - Hp)
            th_.matrix = to_armature @ (Matrix.Translation(Hp) @ r1_.to_matrix().to_4x4() @ Matrix.Translation(-Hp) @ (to_world @ th_.matrix))
            bpy.context.view_layer.update()
            K2 = (to_world @ ca_.matrix).translation.copy()
            A2 = (to_world @ fo_.matrix).translation.copy()
            r2_ = (A2 - K2).rotation_difference(T_ - K2)
            ca_.matrix = to_armature @ (Matrix.Translation(K2) @ r2_.to_matrix().to_4x4() @ Matrix.Translation(-K2) @ (to_world @ ca_.matrix))
            bpy.context.view_layer.update()
            Rf_ = rot_goal_[(s_, k_)].to_matrix().to_4x4() if turn_lock_ else Mf.to_3x3().to_4x4()
            fo_.matrix = to_armature @ (Matrix.Translation((to_world @ fo_.matrix).translation) @ Rf_)
            bpy.context.view_layer.update()
            K3 = (to_world @ ca_.matrix).translation
            A3 = (to_world @ fo_.matrix).translation
            knee_.append(degrees((Hp - K3).angle(A3 - K3)))
            if turn_lock_:
                ud3_ = (A3 - Hp).normalized()
                kn3_ = (K3 - Hp) - ud3_ * (K3 - Hp).dot(ud3_)
                to3_ = rot_goal_[(s_, k_)].to_matrix() @ toe_off_[s_]
                to3_ = to3_ - ud3_ * to3_.dot(ud3_)
                if kn3_.length > 1e-8 and to3_.length > 1e-8:
                    knee_toe_.append(degrees(kn3_.angle(to3_)))
            err_ = max(err_, (A3 - Vector(tuple(float(x_) / 100.0 for x_ in goal_[(s_, k_)]))).length * 100.0)
            for b_ in (th_, ca_, fo_):
                b_.keyframe_insert('rotation_quaternion', frame=k_)
                b_.keyframe_insert('location', frame=k_)
    for k_ in range(n_):
        bpy.context.scene.frame_set(k_)
        bpy.context.view_layer.update()
        track[k_] = [list((to_world @ library.pose.bones[name].matrix).translation * 100) for name in TRACKED]
    settle_step_report = {'lift_cm': lift_, 'from_frame': span_[0], 'to_frame': span_[-1], 'order': order_,
                          'steps': {s_: [halves_[s_][0], halves_[s_][-1]] if slide_[s_] >= 2.0 else None for s_ in ('l', 'r')},
                          'slide_before_cm': {s_: round(v_, 1) for s_, v_ in slide_.items()}, 'clamped': clamped_,
                          'miss_cm_max': round(err_, 2), 'knee_deg': [round(min(knee_), 1), round(max(knee_), 1)] if knee_ else None,
                          **({'turn_lock': True, 'knee_toe_max_deg': round(max(knee_toe_), 1) if knee_toe_ else None,
                              'knee_toe_limit_deg': args.settle_knee_toe,
                              'feet_apart_min_cm': round(min(float(np.linalg.norm(np.array(track[k_][side_ix['l']][:2]) - np.array(track[k_][side_ix['r']][:2]))) for k_ in span_), 1)}
                           if turn_lock_ else {})}
    print('OM_FLOWHMR settle step ' + json.dumps(settle_step_report))
print(f'OM_FLOWHMR baked {frames} frames (hands {"on" if hand_joints else "off"})')

# ARM_POSE_L clips: the baked left arm frame by frame, for flowhmr_body_check.py to hold the game's arm against (巡檢 2026-11-29
# (c): the game against the bake, not against a target worked out again from SMPL). The torso's frame: right = upperarm_l to
# upperarm_r, up = pelvis to neck_01 square to it, front = up x right (Blender is right-handed; the game's frame in UE, which is
# left-handed, is right x up). Hand height: hand_l above the thighs' middle along up, over the thighs' middle to neck_01.
if arm_pose_report is not None:
    _la = {'upper': [], 'fore': [], 'elbow_deg': [], 'hand_height': []}
    for k_ in range(frames):
        bpy.context.scene.frame_set(k_)
        bpy.context.view_layer.update()
        P_ = {b_: to_world @ library.pose.bones[b_].matrix.translation for b_ in ('upperarm_l', 'upperarm_r', 'lowerarm_l', 'hand_l', 'neck_01', 'pelvis', 'thigh_l', 'thigh_r')}
        r_ = (P_['upperarm_r'] - P_['upperarm_l']).normalized()
        u_ = P_['neck_01'] - P_['pelvis']; u_ = (u_ - r_ * u_.dot(r_)).normalized(); f_ = u_.cross(r_)
        on_ = lambda v_: [round(v_.dot(x_), 5) for x_ in (r_, u_, f_)]
        ua_, fa_ = (P_['lowerarm_l'] - P_['upperarm_l']).normalized(), (P_['hand_l'] - P_['lowerarm_l']).normalized()
        hm_ = (P_['thigh_l'] + P_['thigh_r']) / 2
        _la['upper'].append(on_(ua_)); _la['fore'].append(on_(fa_))
        _la['elbow_deg'].append(round(degrees((-ua_).angle(fa_)), 2))
        _la['hand_height'].append(round((P_['hand_l'] - hm_).dot(u_) / (P_['neck_01'] - hm_).length, 4))
    arm_pose_report['left_arm'] = _la

# Spot values the UE-side check compares against: world positions (cm, library world axes) at the middle frame.
probe = {}
mid = frames // 2
bpy.context.scene.frame_set(mid)
bpy.context.view_layer.update()
for name in ('pelvis', 'hand_r', 'hand_l', 'foot_l', 'Head'):
    probe[name] = [round(v * 100, 2) for v in (to_world @ library.pose.bones[name].matrix).translation]



def quality():
    """Numbers scripts/flowhmr_hero_set.lua gates on (cm, seconds, degrees; library world axes, Z up)."""
    pos = np.array(track)                                   # (frames, bones, 3) cm
    ix = {name: i for i, name in enumerate(TRACKED)}
    out = {'frames': len(pos), 'seconds': round(len(pos) / FPS, 3)}
    q = quats[first:last + 1]
    if len(q) >= 3:
        # Angular acceleration: a jittery capture turns joints back and forth between neighbouring frames.
        rel = q_mul(q_conj(q[:-1]), q[1:])
        acc = q_angle(rel[:-1], rel[1:])
        out['jitter_p95_deg'] = round(float(np.percentile(acc, 95)), 2)
        out['jitter_max_deg'] = round(float(acc.max()), 2)
        out['motion_deg'] = round(float(q_angle(q[:-1], q[1:]).mean(axis=1).sum()), 1)
    feet = pos[:, [ix['foot_l'], ix['foot_r'], ix['ball_l'], ix['ball_r']], 2]
    out['lowest_foot_cm'] = round(float(feet.min()), 2)
    out['highest_lowest_foot_cm'] = round(float(feet.min(axis=1).max()), 2)    # how far both feet leave the floor
    # Foot skate: horizontal speed of a foot while it is on the floor (within 4 cm of the lowest foot).
    skate = []
    for name in ('ball_l', 'ball_r'):
        p_ = pos[:, ix[name]]
        planted = p_[:-1, 2] < feet.min() + 4
        speed = np.linalg.norm(p_[1:, :2] - p_[:-1, :2], axis=1) * FPS
        if planted.any():
            skate.append(float(np.median(speed[planted])))
    out['foot_skate_cm_s'] = round(max(skate), 1) if skate else 0.0
    out['pelvis_range_cm'] = round(float(pos[:, ix['pelvis'], 2].max() - pos[:, ix['pelvis'], 2].min()), 1)
    out['head_min_cm'] = round(float(pos[:, ix['Head'], 2].min()), 1)
    out['head_start_cm'] = round(float(pos[0, ix['Head'], 2]), 1)
    out['head_end_cm'] = round(float(pos[-1, ix['Head'], 2]), 1)
    hands = [ix['hand_r']] if args.hand == 'r' else [ix['hand_l']] if args.hand == 'l' else [ix['hand_r'], ix['hand_l']]
    speed = np.zeros(len(pos) - 1)
    for h_ in hands:
        speed = np.maximum(speed, np.linalg.norm(pos[1:, h_] - pos[:-1, h_], axis=1) * FPS)
    if len(speed) >= 3:
        speed = np.convolve(speed, np.ones(3) / 3, mode='same')
        top = int(speed.argmax())
        fast = speed >= 0.5 * speed[top]
        s_, e_ = top, top
        while s_ > 0 and fast[s_ - 1]:
            s_ -= 1
        while e_ < len(speed) - 1 and fast[e_ + 1]:
            e_ += 1
        # The swing starts where the weapon hand passes half its top speed and lands where it falls back under it.
        out['hand_peak_cm_s'] = round(float(speed[top]), 1)
        out['suggest_impact_s'] = round((s_ + 0.5) / FPS, 3)
        out['suggest_contact_s'] = round((e_ + 1.5) / FPS, 3)
    if loop_report:
        # The wrap from the last exported frame to the first, against a typical step inside the clip.
        wrap = np.abs(pos[0] - pos[-1]).max()
        steps_ = np.abs(pos[1:] - pos[:-1]).max(axis=(1, 2))
        out['loop_wrap_cm'] = round(float(wrap), 2)
        out['loop_step_p95_cm'] = round(float(np.percentile(steps_, 95)), 2)
    return out


qc = quality()
print('OM_FLOWHMR qc ' + json.dumps(qc))

for obj in list(bpy.data.objects):
    if obj is not library:
        bpy.data.objects.remove(obj)
for action in list(bpy.data.actions):
    if action is not baked:
        bpy.data.actions.remove(action)
bpy.context.scene.render.fps = FPS
bpy.context.scene.frame_start = 0
bpy.context.scene.frame_end = frames - 1
bpy.ops.object.select_all(action='DESELECT')
library.select_set(True)
bpy.context.view_layer.objects.active = library
bpy.ops.export_scene.fbx(filepath=args.out, use_selection=True, object_types={'ARMATURE'}, add_leaf_bones=False, bake_anim=True,
                         bake_anim_use_all_actions=False, bake_anim_use_nla_strips=False, bake_anim_force_startend_keying=True,
                         bake_anim_simplify_factor=0.0)
# A cut's report in capture frames (玉子 Attack3T / Attack2T trial 2026-11-25: weapon_check and side_by_side read
# speed.source_frames as capture frames, and after the seam they paired the game with the still-full draw 24-26 frames
# early): every source frame number written goes back over the cut; frame numbers before it are as they were.
_rep_first, _rep_last, _rep_speed, _rep_retime = first, last, speed_report, retime_report
if cut_report:
    _ca, _gone = cut_report['frames'][0], cut_report['dropped']

    def _back(v):
        return v + _gone if isinstance(v, (int, float)) and v >= _ca else v
    _rep_first, _rep_last = _back(first), _back(last)
    if speed_report:
        _rep_speed = dict(speed_report, source_first=_back(speed_report.get('source_first')),
                          source_frames=[round(_back(v), 3) for v in speed_report.get('source_frames') or []])
    if retime_report:
        _rep_retime = dict(retime_report, source=[_back(v) for v in retime_report['source']],
                           source_key=_back(retime_report['source_key']))
    cut_report['report_frames'] = 'capture'
if args.report:
    with open(args.report, 'w', encoding='utf-8') as f:
        json.dump({'schema': 'omoba.flowhmr-bake.v1', 'source': source_name, 'out': args.out, 'frames': frames, 'fps': FPS,
                   'first': _rep_first, 'last': _rep_last, 'source_frames': total, 'ratio': ratio, 'subject_pelvis_m': subject_height,
                   'facing_deg': degrees(facing), 'root_motion': args.root_motion, 'hands': hand_joints,
                   'probe_frame': mid, 'probe_world_cm': probe, 'loop': loop_report, 'trim': trim_report, 'speed': _rep_speed, 'retime': _rep_retime,
                   'smooth': smooth_report, 'start': start_report, 'settle': settle_report, 'ground': ground_report, 'face_weapon': weapon_report, 'face_turn': turn_report, 'face_ramp': ramp_report, **({'cut': cut_report} if cut_report else {}), 'face_strike': strike_report, **({'spine_upright': spine_upright_report} if spine_upright_report else {}), **({'arm_pose_l': arm_pose_report} if arm_pose_report else {}), **({'treadmill_lock': treadmill_report} if treadmill_report else {}), **({'settle_step': settle_step_report} if settle_step_report else {}), **({'hand_floor': {k_: v_ for k_, v_ in HAND_FLOOR.items() if k_ != 'lifted'} | {'frames_lifted': len(HAND_FLOOR['lifted']), 'max_lift_cm': max(HAND_FLOOR['lifted'].values(), default=0.0)}} if HAND_FLOOR else {}),
                   'qc': qc}, f, indent=1)
print('OM_FLOWHMR wrote', args.out)
