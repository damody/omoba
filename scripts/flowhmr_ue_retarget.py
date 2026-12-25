# Run in the scratch project of scripts/flowhmr_clip.lua (target/flowhmr/ue-verify, never omfue): retarget by
# UnrealEditor-Cmd -run=pythonscript, render by UnrealEditor -RenderOffscreen (no window, no cook; started from the project init_unreal.py).
# Two modes, from the plan in env OM_FLOWHMR_RETARGET_PLAN:
#
#   retarget  (-NullRHI) import the CC0 library mesh, the hero's Tripo FBX and the baked clip; build source/target IK rigs
#             and a retargeter the way OmCharacterRetargetCommandlet does (auto characterization + FBIK, exact chain
#             map, quarter-turn facing correction from the feet, target auto-align) and batch-retarget the clip onto
#             the hero skeleton. Reports bone heights of source and result at sample frames.
#   render    (full editor, offscreen) play the hero mesh and the library mannequin, paused at each sample frame of their
#             AnimSequences, and write PNG stills through a SceneCapture2D (front and side, lit).
#
# Plan: {"mode", "hero", "hero_fbx", "library_fbx", "clip", "clip_fbx", "frames": [..], "out_dir", "result"}
import json
import math
import os
import traceback

import unreal

ROOT = '/Game/FlowhmrVerify'
tools = unreal.AssetToolsHelpers.get_asset_tools()
plan = json.load(open(os.environ['OM_FLOWHMR_RETARGET_PLAN'], encoding='utf-8'))
result = {'schema': 'omoba.flowhmr-ue-retarget.v1', 'mode': plan['mode'], 'hero': plan['hero'], 'engine': unreal.SystemLibrary.get_engine_version()}
# Every run imports into a folder of its own: a reimport into an existing path keeps the earlier skeleton asset (and
# its reference pose), and an earlier run's rigs stay loaded and cannot be replaced.
RUN = f"{ROOT}/{plan.get('tag', 'run')}"
HERO_DIR = f"{RUN}/Heroes/{plan['hero']}"
OUT_DIR = f"{RUN}/Retargeted/{plan['hero']}"
RIG_DIR = f"{RUN}/Rigs/{plan['hero']}"
PROBE_BONES = ('pelvis', 'Head', 'hand_r', 'hand_l', 'foot_l', 'foot_r')


def import_fbx(source, destination, options):
    task = unreal.AssetImportTask()
    task.filename, task.destination_path = source, destination
    task.automated, task.replace_existing, task.save = True, True, True
    task.options = options
    tools.import_asset_tasks([task])
    return [unreal.load_asset(p) for p in task.imported_object_paths]


def mesh_options(materials):
    o = unreal.FbxImportUI()
    o.import_mesh, o.import_as_skeletal, o.import_animations = True, True, False
    o.import_materials, o.import_textures = materials, materials
    o.mesh_type_to_import = unreal.FBXImportType.FBXIT_SKELETAL_MESH
    return o


def first(assets, cls):
    return next(a for a in assets if isinstance(a, cls))


def fresh(path, name, cls, factory):
    full = f'{path}/{name}'
    if unreal.EditorAssetLibrary.does_asset_exist(full):
        unreal.EditorAssetLibrary.delete_asset(full)
    return tools.create_asset(name, path, cls, factory)


def ref_global(skeleton):
    pose = unreal.AnimPoseExtensions.get_reference_pose(skeleton)
    return {str(n): unreal.AnimPoseExtensions.get_bone_pose(pose, n, unreal.AnimPoseSpaces.WORLD)
            for n in unreal.AnimPoseExtensions.get_bone_names(pose)}, pose


def facing_yaw(skeleton):
    # As ReferenceFacingYaw in OmCharacterRetargetCommandlet.cpp: foot -> toe/ball steps.
    world, pose = ref_global(skeleton)
    fx = fy = 0.0
    for name, xf in world.items():
        low = name.lower()
        if 'toe' not in low and not low.startswith('ball'):
            continue
        parent = str(unreal.AnimPoseExtensions.get_parent_bone(pose, name)) if hasattr(unreal.AnimPoseExtensions, 'get_parent_bone') else None
        if not parent or parent not in world:
            parent = name.replace('ball', 'foot')
        if parent not in world:
            continue
        d = xf.translation - world[parent].translation
        n = math.hypot(d.x, d.y)
        if n > 1e-4:
            fx, fy = fx + d.x / n, fy + d.y / n
    return math.degrees(math.atan2(fy, fx)) if math.hypot(fx, fy) >= 0.1 else None


def anim_pose(anim, frame):
    opts = unreal.AnimPoseEvaluationOptions()
    return unreal.AnimPoseExtensions.get_anim_pose_at_frame(anim, frame, opts)


def heights(anim, frames):
    rows = {}
    for f in frames:
        pose = anim_pose(anim, f)
        rows[str(f)] = {b: [round(v, 2) for v in (lambda t: (t.x, t.y, t.z))(unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD).translation)]
                        for b in PROBE_BONES}
    return rows


# ---- two-handed grip -------------------------------------------------------------------------------------------------
# The game attaches a weapon to one hand bone only (OmAnimatedUnitActor native attachments) and plays clips as a single
# node, so nothing at runtime puts the other hand on a spear. The clip carries it instead: per frame, the weapon's
# shaft from hand_r and the authored grip (moba_tripo_hero_visuals.lua grip_transform), the point of the shaft nearest
# the left palm (smoothed over time), the left fist's bar axis (-Z) turned along the shaft, and a two-bone IK of
# upperarm_l/lowerarm_l to reach it. First the right wrist turns so the shaft runs the way the captured person held the
# pole, from the left palm to the right one: the fixed grip alone points it wherever the right fist happens to face
# (Honda 2026-11-10: out of the left arm's reach in every frame, the tip at the camera). Plain math on (x, y, z) and (x, y, z, w) tuples, UE conventions.
def v_add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def v_sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def v_mul(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def v_dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def v_cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def v_len(a): return math.sqrt(v_dot(a, a))


def v_norm(a):
    n = v_len(a)
    return v_mul(a, 1.0 / n) if n > 1e-9 else (0.0, 0.0, 0.0)


def q_mul(a, b):
    # Hamilton product, (x, y, z, w): q_mul(a, b) applies b first, then a (FQuat a * b).
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz)


def q_inv(q): return (-q[0], -q[1], -q[2], q[3])


def q_rot(q, v):
    t = v_mul(v_cross(q[:3], v), 2.0)
    return v_add(v_add(v, v_mul(t, q[3])), v_cross(q[:3], t))


def q_slerp(a, b, t):
    # Spherical blend from a (t=0) to b (t=1), the short way round.
    d = sum(x * y for x, y in zip(a, b))
    if d < 0:
        b, d = tuple(-x for x in b), -d
    if d > 0.9995:
        q = tuple(x + (y - x) * t for x, y in zip(a, b))
    else:
        th = math.acos(d)
        sa, sb = math.sin((1 - t) * th) / math.sin(th), math.sin(t * th) / math.sin(th)
        q = tuple(sa * x + sb * y for x, y in zip(a, b))
    n = math.sqrt(sum(x * x for x in q))
    return tuple(x / n for x in q)


# 使用者 2026-11-18「武器的動補要平滑一點 現在一直在抖很怪」: the measured axis per key, smoothed in time with a 7-key
# quadratic Savitzky-Golay filter (keeps a swing's shape better than a mean), never moved more than SMOOTH_CAP_DEG off the
# measurement (the check allows 10).
SG7 = (-2.0, 3.0, 6.0, 7.0, 6.0, 3.0, -2.0)
SMOOTH_CAP_DEG = 5.0


def smooth_dirs(dirs, loop=False, cap_deg=SMOOTH_CAP_DEG):
    n = len(dirs)
    if n < 5:
        return [v_norm(d) for d in dirs]
    raw = [v_norm(d) for d in dirs]
    out = []
    for k in range(n):
        acc = (0.0, 0.0, 0.0)
        for o, w_ in zip(range(-3, 4), SG7):
            j = (k + o) % n if loop else min(n - 1, max(0, k + o))
            acc = v_add(acc, v_mul(raw[j], w_ / 21.0))
        v = v_norm(acc) if v_len(acc) > 1e-6 else raw[k]
        d = math.degrees(math.acos(max(-1.0, min(1.0, v_dot(v, raw[k])))))
        if d > cap_deg:
            # Back toward the measurement until it is cap_deg off.
            t = 1.0 - cap_deg / d
            om = math.radians(d)
            v = v_norm(v_add(v_mul(v, math.sin((1 - t) * om) / math.sin(om)), v_mul(raw[k], math.sin(t * om) / math.sin(om))))
        out.append(v)
    return out


def smooth_dirs_passes(dirs, loop=False, passes=1):
    # 長槍 2026-11-20 (flowhmr_styles.lua SMOOTH_PASSES): the filter run PASSES times, each pass at most SMOOTH_CAP_DEG off
    # the measurement (本多 Idle's small sway reversed 14% of frames after one pass, 1.6% after three).
    raw = [v_norm(d) for d in dirs]
    out = smooth_dirs(dirs, loop)
    for _ in range(max(1, int(passes or 1)) - 1):
        nxt = []
        for v, r_ in zip(smooth_dirs(out, loop, cap_deg=180.0), raw):
            d = math.degrees(math.acos(max(-1.0, min(1.0, v_dot(v, r_)))))
            if d > SMOOTH_CAP_DEG:
                t = 1.0 - SMOOTH_CAP_DEG / d
                om = math.radians(d)
                v = v_norm(v_add(v_mul(v, math.sin((1 - t) * om) / math.sin(om)), v_mul(r_, math.sin(t * om) / math.sin(om))))
            nxt.append(v)
        out = nxt
    return out


def smooth_angles_deg(vals, loop=False):
    # The same filter on an angle track (degrees), unwrapped first.
    n = len(vals)
    if n < 5:
        return list(vals)
    un = [vals[0]]
    for v in vals[1:]:
        d = (v - un[-1] + 180.0) % 360.0 - 180.0
        un.append(un[-1] + d)
    # The seam's turn past what the keys on either side of it turn (the step a loop would take there anyway).
    seam = (un[0] - un[-1] + 180.0) % 360.0 - 180.0 - 0.5 * ((un[1] - un[0]) + (un[-1] - un[-2]))
    if loop and abs(seam) > 0.5:
        # A loop whose ends do not meet: the gap is spread over the last keys, at most SEAM_SPREAD_DEG a key, so the last
        # key runs into the first, and the rest is smoothed as a plain clip. Filtering across the seam instead swung the
        # first keys 40 degrees out on a 120-degree gap (佐佐木 Death 2026-11-18) and left a 15-degree gap a single
        # 15-degree step (伊達 Move, katana2h 2026-11-18; B: 玉子 Attack's 50-degree seam shows when attacks repeat).
        m = min(max(4, int(math.ceil(abs(seam) / SEAM_SPREAD_DEG))), max(1, n // 3))
        for i in range(m):
            t = (i + 1) / float(m + 1)
            un[n - m + i] += seam * t * t * (3.0 - 2.0 * t)
        loop = False
    out = []
    for k in range(n):
        s = 0.0
        for o, w_ in zip(range(-3, 4), SG7):
            j = (k + o) % n if loop else min(n - 1, max(0, k + o))
            # Each neighbour on the turn nearest this key's: a loop whose angle winds a whole turn over the clip met its
            # first keys 360 degrees off across the seam (佐佐木 Hit 2026-11-18, -144 degrees at key 0).
            s += (un[k] + ((un[j] - un[k] + 180.0) % 360.0 - 180.0)) * w_ / 21.0
        out.append(s)
    return out


def q_between(a, b):
    # The shortest rotation taking direction a onto direction b.
    a, b = v_norm(a), v_norm(b)
    d = v_dot(a, b)
    if d < -0.999999:
        axis = v_cross((1.0, 0.0, 0.0), a)
        if v_len(axis) < 1e-6:
            axis = v_cross((0.0, 1.0, 0.0), a)
        axis = v_norm(axis)
        return (axis[0], axis[1], axis[2], 0.0)
    c = v_cross(a, b)
    q = (c[0], c[1], c[2], 1.0 + d)
    n = math.sqrt(sum(x * x for x in q))
    return tuple(x / n for x in q)


WRIST_BEND_MAX_DEG = 70.0    # 巡檢 2026-11-17: past these the wrist reads as broken (flowhmr_weapon_check.py wrist_over)
WRIST_TWIST_MAX_DEG = 90.0
WRIST_SOFT = 0.0              # weapon_aim: the roll path's cost per share of the wrist limit exceeded (6 made 佐佐木
                              # SwallowNest's edge hop 60 degrees a key between the rolls the wrist allows; WRIST_SLACK
                              # alone holds the wrist)
AIM_ELBOW_FRAC = 0.5          # weapon_aim: the share of the wrist's extra bend folded at the elbow (the rest at the shoulder)
WRIST_SLACK = 2.0             # weapon_aim: the smoothed roll stands while the wrist moves at most this many limits
SEAM_SPREAD_DEG = 10.0        # smooth_angles_deg: a loop's unmet ends spread over the last keys, at most this a key
ROLL_SEAM_SPREAD_DEG = 0.5    # weapon_aim roll_seam_close: the weapon side's seam spread over keys, this a key on average
ROLL_GATE_DEG = 30.0          # weapon_aim: the measured roll is kept only this near the clip-wide path
WRIST_MOVE_MAX = 0.15         # weapon_aim: the face's roll may move the wrist at most this share of the forearm's length


def q_axis(axis, ang):
    s_ = math.sin(ang / 2)
    a = v_norm(axis)
    return (a[0] * s_, a[1] * s_, a[2] * s_, math.cos(ang / 2))


def twist_swing(q, axis):
    # q = twist * swing, twist about AXIS (unit): the twist angle (signed, radians) and the swing's axis and angle.
    p = v_dot((q[0], q[1], q[2]), axis)
    tw = (axis[0] * p, axis[1] * p, axis[2] * p, q[3])
    n = math.sqrt(sum(x * x for x in tw))
    tw = tuple(x / n for x in tw) if n > 1e-9 else (0.0, 0.0, 0.0, 1.0)
    sw = q_mul(q_inv(tw), q)
    if sw[3] < 0:
        sw = tuple(-x for x in sw)
    t_ang = 2 * math.atan2(v_dot((tw[0], tw[1], tw[2]), axis), tw[3])
    t_ang = (t_ang + math.pi) % (2 * math.pi) - math.pi
    s_ang = 2 * math.acos(max(-1.0, min(1.0, sw[3])))
    s_axis = v_norm((sw[0], sw[1], sw[2])) if s_ang > 1e-6 else (0.0, 0.0, 1.0)
    return tw, t_ang, s_axis, s_ang


def twist_continuous(t_ang, state):
    # The wrist's twist about the forearm, kept on the branch nearest the previous key's (協調者 2026-11-20, 淺井 Critical2):
    # twist_swing wraps it into +-180, so a twist going past 180 came back as -179 and the share past WRIST_TWIST_MAX_DEG
    # handed to the forearm jumped from +89 to -89, the forearm turning about itself by 180 in one key while the hand
    # stayed put. STATE (a dict per arm, carried key to key in order) holds the last key's; None keeps the wrapped value.
    if state is None:
        return t_ang
    prev = state.get('tw')
    if prev is not None:
        t_ = prev + ((t_ang - prev + math.pi) % (2 * math.pi) - math.pi)
        if abs(t_ - t_ang) > 1e-6:
            state['unwrapped'] = state.get('unwrapped', 0) + 1
        t_ang = t_
    state['tw'] = t_ang
    return t_ang


def bend_continuous(axis_w, s_ang, state):
    # The bend past the limit goes to the arm along the swing's axis (world). Near a half turn that axis is ill-defined and
    # came back reversed from one key to the next (佐佐木 Attack 17-18, 淺井 FlashCut 3-5: the forearm swung 100-164 degrees
    # at the elbow in one key while the hand moved 8-37): the same swing the other way round (-axis, 2pi - angle), when the
    # bend is past a quarter turn and the axis turned against the last key's. STATE as twist_continuous's.
    if state is None:
        return axis_w, s_ang
    prev = state.get('bend_axis')
    if prev is not None and s_ang > math.pi / 2 and v_dot(axis_w, prev) < 0.0:
        axis_w, s_ang = v_mul(axis_w, -1.0), 2 * math.pi - s_ang
        state['bend_flipped'] = state.get('bend_flipped', 0) + 1
    state['bend_axis'] = axis_w
    return axis_w, s_ang


def wrist_share(hand_q, lower_q, elbow_p, hand_t, hand_rest, state=None):
    # The weapon hand turned to HAND_Q (world) on a forearm LOWER_Q (world) at ELBOW_P: the hand's turn from its rest pose
    # (HAND_REST, local to the forearm) split into the twist about the forearm (HAND_T, the hand's offset in the forearm's
    # frame, gives the axis) and the bend. Past the limits (巡檢 2026-11-17「不能只讓刀對了，手腕卻折斷」): the extra twist
    # goes to the forearm turning about itself (pronation), the extra bend to the forearm swinging at the elbow, which
    # moves the wrist a little; the hand keeps HAND_Q exactly. Returns the forearm's new world turn, the wrist's new
    # position and the bend and twist left on the wrist (degrees).
    axis = v_norm(hand_t)
    bent_ = False
    for it_ in range(4):
        local = q_mul(q_inv(lower_q), hand_q)
        delta = q_mul(local, q_inv(hand_rest))
        tw, t_ang, s_axis, s_ang = twist_swing(delta, axis)
        if it_ == 0:
            t_ang = twist_continuous(t_ang, state)
        lim_t, lim_s = math.radians(WRIST_TWIST_MAX_DEG), math.radians(WRIST_BEND_MAX_DEG)
        # 1e-6: a twist held at the limit read back a hair past it and spent the iterations on nothing (佐佐木 Attack 17:
        # all four on the twist, the wrist left bent 160 degrees between keys bent to 70; 協調者 2026-11-20).
        if abs(t_ang) > lim_t + 1e-6:
            extra = t_ang - math.copysign(lim_t, t_ang)
            lower_q = q_mul(lower_q, q_axis(axis, extra))
            continue
        if s_ang > lim_s:
            w_local = q_rot(tw, s_axis)
            axis_w, s_use = q_rot(lower_q, w_local), s_ang
            if not bent_:
                axis_w, s_use = bend_continuous(axis_w, s_ang, state)
                bent_ = True
            lower_q = q_mul(q_axis(axis_w, s_use - lim_s), lower_q)
            continue
        break
    local = q_mul(q_inv(lower_q), hand_q)
    delta = q_mul(local, q_inv(hand_rest))
    _, t_ang, _, s_ang = twist_swing(delta, axis)
    return lower_q, v_add(elbow_p, q_rot(lower_q, hand_t)), math.degrees(s_ang), math.degrees(t_ang)


def wrist_swivel(hand_q, lower_q, shoulder_p, wrist_p, hand_t, hand_rest, elbow_p=None, state=None):
    # The turn of the arm about the shoulder-wrist line (the wrist and the elbow's angle stay; the elbow goes round) that
    # brings the wrist's bend from LOWER_Q to HAND_Q within WRIST_BEND_MAX_DEG, the least one, or the one that brings it
    # nearest: 1.5 degree steps, +-180. Identity when the bend is within the limit already. The twist is left to the
    # forearm (it turns about itself).
    lim_s = math.radians(WRIST_BEND_MAX_DEG)
    axis = v_norm(hand_t)
    line = v_sub(wrist_p, shoulder_p)

    def bend_at(lq):
        return twist_swing(q_mul(q_mul(q_inv(lq), hand_q), q_inv(hand_rest)), axis)[3]
    if v_len(line) <= 1e-6 or bend_at(lower_q) <= lim_s:
        return (0.0, 0.0, 0.0, 1.0)
    # 協調者 2026-11-20 (淺井 FlashCut 3-5, Critical 30): the least turn picked the elbow's side afresh every key and it went
    # round the shoulder-wrist line 100-200 degrees from one key to the next. With STATE (and ELBOW_P), a turn is also
    # charged the elbow's jump from the last key's place about the line.
    ln = v_norm(line)
    prev_e = state.get('elbow_off') if state is not None else None
    e0 = None
    if elbow_p is not None:
        e0 = v_sub(elbow_p, shoulder_p)
        e0 = v_sub(e0, v_mul(ln, v_dot(e0, ln)))
    if prev_e is not None:
        prev_e = v_sub(prev_e, v_mul(ln, v_dot(prev_e, ln)))

    def jump(sw):
        if prev_e is None or e0 is None or v_len(prev_e) < 1e-6 or v_len(e0) < 1e-6:
            return 0.0
        e_ = q_rot(sw, e0)
        return math.atan2(v_dot(v_cross(prev_e, e_), ln), v_dot(prev_e, e_))
    best = None
    for step in range(0, 121):
        for sign_ in ((1,) if step == 0 else (1, -1)):
            phi = math.radians(1.5 * step) * sign_
            sw = q_axis(line, phi)
            b_ = bend_at(q_mul(sw, lower_q))
            key = (0 if b_ <= lim_s else 1, abs(phi) + abs(jump(sw)) if b_ <= lim_s else b_)
            if best is None or key < best[0]:
                best = (key, sw)
    return best[1]


def wrist_share_shoulder(hand_q, upper_q, lower_q, shoulder_p, lower_t, hand_t, hand_rest, state=None, swivel=True, elbow_frac=0.0):
    # wrist_share with the extra bend taken at the shoulder (巡檢 2026-11-19; katana2h: 淺井 Idle / Hit's arms 85-90
    # degrees up where the video's are about 60): the bend past the wrist's limit swings the upper arm and the forearm
    # together about the shoulder, the elbow's angle kept as the clip has it. The forearm swinging alone at the elbow
    # folded 淺井's right elbow 40-75 degrees past the video's (elbow 58 -> 100, Hit 80 -> 157) and pulled the wrist up to
    # the shoulder. The extra twist still goes to the forearm turning about itself. The hand keeps HAND_Q exactly, the
    # wrist's limits as wrist_share's. LOWER_T is the forearm's offset in the upper arm's frame. Returns the upper arm's
    # and forearm's new world turns, the elbow's and the wrist's new positions and the bend and twist left on the wrist.
    axis = v_norm(hand_t)
    # First the elbow round the shoulder-wrist line (the wrist stays where the clip has it, the elbow's angle too), the
    # least turn that brings the wrist's bend within its limit, or the one that brings it nearest; only the rest swings
    # the whole arm about the shoulder. Swung at once, 淺井 Idle's arm went up to 101 degrees from straight down
    # against the video's 64, the wrist off its place.
    lim_t, lim_s = math.radians(WRIST_TWIST_MAX_DEG), math.radians(WRIST_BEND_MAX_DEG)
    bent_ = False
    elbow0 = v_add(shoulder_p, q_rot(upper_q, lower_t))
    wrist0 = v_add(elbow0, q_rot(lower_q, hand_t))
    # SWIVEL False (weapon_aim): no turn about the shoulder-wrist line (it threw 佐佐木 FlyingSwallowJ3's bent wind-up elbow
    # out to the side, frames 0-6). ELBOW_FRAC of the extra bend folds the forearm at the elbow, the rest swings the whole arm.
    sw = wrist_swivel(hand_q, lower_q, shoulder_p, wrist0, hand_t, hand_rest, elbow_p=elbow0, state=state) if swivel else (0.0, 0.0, 0.0, 1.0)
    lower_q = q_mul(sw, lower_q)
    upper_q = q_mul(sw, upper_q)
    for it_ in range(4):
        local = q_mul(q_inv(lower_q), hand_q)
        delta = q_mul(local, q_inv(hand_rest))
        tw, t_ang, s_axis, s_ang = twist_swing(delta, axis)
        if it_ == 0:
            t_ang = twist_continuous(t_ang, state)
        # 1e-6: a twist held at the limit read back a hair past it and spent the iterations on nothing (佐佐木 Attack 17:
        # all four on the twist, the wrist left bent 160 degrees between keys bent to 70; 協調者 2026-11-20).
        if abs(t_ang) > lim_t + 1e-6:
            extra = t_ang - math.copysign(lim_t, t_ang)
            lower_q = q_mul(lower_q, q_axis(axis, extra))
            continue
        if s_ang > lim_s:
            axis_w, s_use = q_rot(lower_q, q_rot(tw, s_axis)), s_ang
            if not bent_:
                axis_w, s_use = bend_continuous(axis_w, s_ang, state)
                bent_ = True
            ex_ = s_use - lim_s
            if elbow_frac > 0.0:
                lower_q = q_mul(q_axis(axis_w, elbow_frac * ex_), lower_q)
            turn = q_axis(axis_w, (1.0 - elbow_frac) * ex_)
            lower_q = q_mul(turn, lower_q)
            upper_q = q_mul(turn, upper_q)
            continue
        break
    local = q_mul(q_inv(lower_q), hand_q)
    delta = q_mul(local, q_inv(hand_rest))
    _, t_ang, _, s_ang = twist_swing(delta, axis)
    elbow_p = v_add(shoulder_p, q_rot(upper_q, lower_t))
    if state is not None:
        state['elbow_off'] = v_sub(elbow_p, shoulder_p)
    return upper_q, lower_q, elbow_p, v_add(elbow_p, q_rot(lower_q, hand_t)), math.degrees(s_ang), math.degrees(t_ang)


def source_left_reach(source, keys, length):
    # The person's left wrist from the left shoulder per key, in arms (upper arm + forearm): turns do not change it.
    out = []
    for i in range(keys):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(source, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        get = lambda b: tup_v(unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD).translation)
        s_, e_, w_ = get('upperarm_l'), get('lowerarm_l'), get('hand_l')
        arm_ = v_len(v_sub(e_, s_)) + v_len(v_sub(w_, e_))
        out.append(v_len(v_sub(w_, s_)) / arm_ if arm_ > 1e-6 else 0.0)
    return out


def bone_rest_local(anim, bone):
    ref = unreal.AnimPoseExtensions.get_reference_pose(anim.get_editor_property('skeleton'))
    return tup_q(unreal.AnimPoseExtensions.get_bone_pose(ref, bone, unreal.AnimPoseSpaces.LOCAL).rotation)


def tup_v(v): return (v.x, v.y, v.z)
def tup_q(q): return (q.x, q.y, q.z, q.w)


PALM = (0.0, -7.0, 0.0)
# A blade's edge side in its own mesh space (使用者 2026-11-17「記住武士刀是有正面反面的」). weapon_katana: the blade runs
# along +X; across it the -Z side is thin (0.25-0.35 mesh units thick, the edge) and the +Z side thick (0.85, the back),
# and the tip curves toward +Z (the back): the edge is -Z (measured on the imported mesh's vertices, 2026-11-17).
EDGE_AXIS = {'weapon_katana': (0.0, 0.0, -1.0)}
# Two-handed meshes whose roll about the shaft is filtered in time though nothing measures it (two_hand_fix).
ROLL_SMOOTH_MESHES = ('weapon_tonbokiri', 'weapon_jumonji')
# Which end of a mesh's X the tip is at, where the mesh says so (weapon_katana: the blade runs along +X, as measured above).
# The others (巡檢 2026-11-17「槍口、槍頭也用 mesh 指定」): every authored grip (moba_tripo_hero_visuals.lua, grip < 0)
# holds the -X end, and two_hand_fix has always taken +X for the tip (shaft_point(x + 1) - shaft_point(x)), so the
# muzzle, the spearhead and the axe head are +X. Bows stay with the vote (both ends are tips; the upper one is measured).
TIP_SIGN = {'weapon_katana': 1.0, 'weapon_matchlock': 1.0, 'weapon_flintlock': 1.0, 'weapon_tonbokiri': 1.0,
            'weapon_jumonji': 1.0, 'weapon_war_axe': 1.0, 'weapon_tanto': 1.0, 'weapon_tanto_thin': 1.0}


def fist_frame(hero, hand):
    # The rig's fist the way the game finds it (omfue OmFistGrip.h FOmFistFrame): fingers hand -> middle_01, the knuckle
    # line pinky_01 -> index_01 square to them (the thumb side), the palm, and where a haft runs through the closed fist,
    # all in the hand bone's frame. None when the rig has no finger bones.
    side = hand[-2:]
    ref = unreal.AnimPoseExtensions.get_reference_pose(hero.skeleton)
    try:
        world = {b: unreal.AnimPoseExtensions.get_bone_pose(ref, b, unreal.AnimPoseSpaces.WORLD)
                 for b in (hand, 'index_01' + side, 'middle_01' + side, 'pinky_01' + side)}
    except Exception:
        return None
    h = world[hand]
    hq = tup_q(h.rotation)

    def local(b):
        return q_rot(q_inv(hq), v_sub(tup_v(world[b].translation), tup_v(h.translation)))
    middle = local('middle_01' + side)
    knuckle = v_len(middle)
    if knuckle < 0.5:
        return None
    fingers = v_mul(middle, 1.0 / knuckle)
    bar = v_sub(local('index_01' + side), local('pinky_01' + side))
    bar = v_norm(v_sub(bar, v_mul(fingers, v_dot(bar, fingers))))
    normal = v_cross(fingers, bar)
    palm = v_mul(normal, -1.0) if side == '_l' else normal
    centre = v_add(v_mul(fingers, 0.85 * knuckle), v_mul(palm, 0.3 * knuckle))
    return {'fingers': fingers, 'bar': bar, 'centre': centre}


def basis_quat(x, y, z):
    # The rotation taking the unit axes onto x, y, z (orthonormal, right-handed in the cross-product sense).
    m = ((x[0], y[0], z[0]), (x[1], y[1], z[1]), (x[2], y[2], z[2]))
    tr = m[0][0] + m[1][1] + m[2][2]
    if tr > 0:
        s = math.sqrt(tr + 1.0) * 2
        return ((m[2][1] - m[1][2]) / s, (m[0][2] - m[2][0]) / s, (m[1][0] - m[0][1]) / s, 0.25 * s)
    if m[0][0] > m[1][1] and m[0][0] > m[2][2]:
        s = math.sqrt(1.0 + m[0][0] - m[1][1] - m[2][2]) * 2
        return (0.25 * s, (m[0][1] + m[1][0]) / s, (m[0][2] + m[2][0]) / s, (m[2][1] - m[1][2]) / s)
    if m[1][1] > m[2][2]:
        s = math.sqrt(1.0 + m[1][1] - m[0][0] - m[2][2]) * 2
        return ((m[0][1] + m[1][0]) / s, 0.25 * s, (m[1][2] + m[2][1]) / s, (m[0][2] - m[2][0]) / s)
    s = math.sqrt(1.0 + m[2][2] - m[0][0] - m[1][1]) * 2
    return ((m[0][2] + m[2][0]) / s, (m[1][2] + m[2][1]) / s, 0.25 * s, (m[1][0] - m[0][1]) / s)


def fist_spec(hero, spec):
    # The weapon spec carried from the ideal hand frame (moba_tripo_hero_visuals.lua grip_transform) onto this rig's fist,
    # as the game does at runtime (OmFistGrip), with both palms and the left knuckle line for the two-handed fix.
    # 使用者 2026-11-15「所有角色的武器都拿歪了」: the rigs' hand bones are rolled 45-85 degrees off the ideal frame.
    out = dict(spec)
    frame = fist_frame(hero, spec['bone'])
    if not frame:
        return out
    left = spec['bone'] == 'hand_l'
    ideal_f, ideal_b = (0.0, -1.0, 0.0), (0.0, 0.0, -1.0 if left else 1.0)
    turn = q_mul(basis_quat(frame['fingers'], frame['bar'], v_cross(frame['fingers'], frame['bar'])),
                 q_inv(basis_quat(ideal_f, ideal_b, v_cross(ideal_f, ideal_b))))
    pitch, yaw, roll = spec['rotation_deg']
    authored = tup_q(unreal.Rotator(roll=roll, pitch=pitch, yaw=yaw).quaternion())
    out['grip_q'] = q_mul(turn, authored)
    out['translation_cm'] = list(v_add(q_rot(turn, v_sub(tuple(spec['translation_cm']), PALM)), frame['centre']))
    out['fist'] = frame
    for hand, key in (('hand_r', 'palm_r'), ('hand_l', 'palm_l')):
        f = fist_frame(hero, hand)
        if f:
            out[key] = f['centre']
            if hand == 'hand_l':
                out['bar_l'] = f['bar']
    return out


LEFT_POLES = {}


def source_hand_lines(source, keys, length, turn_deg):
    # The captured person's wrists, left -> right, per frame of the retargeted clip, turned into the hero's component
    # space (the retargeter turns the source root by `turn_deg`; the sign is chosen against the hero below). A full-size
    # body holds a pole with the hands ~40 cm apart, where a chibi hero's palms end up a few cm apart and their line
    # points anywhere (Honda attack/critical 2026-11-10: the spear stood upright while the video held it level).
    rows = []
    for i in range(keys):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(source, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        get = lambda b: tup_v(unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD).translation)
        rows.append({b: get(b) for b in ('hand_l', 'hand_r', 'upperarm_l', 'lowerarm_l', 'pelvis')})
    arm = v_len(v_sub(rows[0]['lowerarm_l'], rows[0]['upperarm_l'])) + v_len(v_sub(rows[0]['hand_l'], rows[0]['lowerarm_l']))
    lines = {}
    # Candidate turns between the two component spaces: the retargeter's and the other quarter turns (+-180 alone cannot
    # tell a wrong guess apart: Honda 2026-11-10 tips pointed backwards). The hero's palms pick one below.
    for sign in (0.0, 90.0, 180.0, 270.0):
        half = math.radians(sign) / 2
        q = (0.0, 0.0, math.sin(half), math.cos(half))
        lines[sign] = [(q_rot(q, v_sub(r['hand_r'], r['hand_l'])), v_len(v_sub(r['hand_r'], r['hand_l']))) for r in rows]
        # The left elbow's side off its shoulder-wrist line, turned the same way (the left arm's bend below).
        poles = []
        for r in rows:
            a_, e_ = v_sub(r['hand_l'], r['upperarm_l']), v_sub(r['lowerarm_l'], r['upperarm_l'])
            d_ = v_norm(a_) if v_len(a_) > 1e-6 else (0.0, 0.0, 0.0)
            poles.append(q_rot(q, v_sub(e_, v_mul(d_, v_dot(e_, d_)))))
        LEFT_POLES[sign] = poles
    # The person's front hand, the one farther from the pelvis on the floor plane: > 0 when it is the right hand, so
    # the tip runs past it (+line); the hero's palms are too close together to tell.
    flat = lambda v: math.hypot(v[0], v[1])
    front = [(flat(v_sub(r['hand_r'], r['pelvis'])) - flat(v_sub(r['hand_l'], r['pelvis']))) / max(arm, 1e-6) for r in rows]
    return lines, arm, front


def source_aim(source, keys, length, turn_deg, aim):
    # The prop's direction measured on the video (scripts/flowhmr_prop_track.py, 使用者 2026-11-15「武器還是歪的」), per
    # key: given in the captured torso's frame (right, up, forward), put back on the source clip's own torso and turned into
    # the hero's component space like the wrists' lines. None where the plan has no track.
    if not aim or not source:
        return None
    half = math.radians(turn_deg) / 2
    q = (0.0, 0.0, math.sin(half), math.cos(half))
    n = len(aim['torso'])
    out = []
    for i in range(keys):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(source, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        get = lambda b: tup_v(unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD).translation)
        right = v_norm(v_sub(get('upperarm_r'), get('upperarm_l')))
        up = v_sub(get('neck_01'), get('pelvis'))
        up = v_norm(v_sub(up, v_mul(right, v_dot(up, right))))
        fwd = v_cross(right, up)       # UE is left-handed: right x up is the front
        j = min(n - 1, int(round(i * (n - 1) / max(1, keys - 1))))
        t, c = aim['torso'][j], float(aim['conf'][j])
        d = v_norm(v_add(v_add(v_mul(right, t[0]), v_mul(up, t[1])), v_mul(fwd, t[2])))
        out.append((q_rot(q, d), c))
    # A short smoothing of the confidence so the blend does not pop.
    conf = [c for _, c in out]
    return [(d, sum(conf[max(0, k - 3):k + 4]) / len(conf[max(0, k - 3):k + 4])) for k, (d, _) in enumerate(out)]


def roll_onto(q, local, axis, want):
    # Turn q about the unit axis so its mesh direction `local` faces `want` across that axis (a blade's edge, a bow's
    # string side). An exact turn about the axis: the shortest turn between two near-opposite vectors could tip the axis.
    cur = q_rot(q, local)
    cur = v_sub(cur, v_mul(axis, v_dot(cur, axis)))
    tgt = v_sub(want, v_mul(axis, v_dot(want, axis)))
    if v_len(cur) < 1e-4 or v_len(tgt) < 1e-4:
        return q
    cur, tgt = v_norm(cur), v_norm(tgt)
    ang = math.atan2(v_dot(v_cross(cur, tgt), axis), v_dot(cur, tgt))
    s_ = math.sin(ang / 2)
    return q_mul((axis[0] * s_, axis[1] * s_, axis[2] * s_, math.cos(ang / 2)), q)


def hero_face(anim, aim):
    # The measured edge (or string) side per key of ANIM on ANIM's own torso, like hero_aim; None without one.
    if not aim or not aim.get('face'):
        return None
    keys = unreal.AnimationLibrary.get_num_frames(anim) + 1
    length = anim.get_play_length()
    names = set(str(n) for n in unreal.AnimPoseExtensions.get_bone_names(anim_pose(anim, 0)))
    neck = 'neck_01' if 'neck_01' in names else 'Head'
    n = len(aim['face'])
    out = []
    for i in range(keys):
        f_ = aim['face'][min(n - 1, int(round(i * (n - 1) / max(1, keys - 1))))]
        if not f_:
            out.append(None)
            continue
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(anim, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        get = lambda b: tup_v(unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD).translation)
        right = v_norm(v_sub(get('upperarm_r'), get('upperarm_l')))
        up = v_sub(get(neck), get('pelvis'))
        up = v_norm(v_sub(up, v_mul(right, v_dot(up, right))))
        fwd = v_cross(right, up)
        out.append(v_norm(v_add(v_add(v_mul(right, f_[0]), v_mul(up, f_[1])), v_mul(fwd, f_[2]))))
    return out


def smooth_faces(faces, axes, loop=False):
    # The edge side per key as a roll about the blade's axis, filtered in time (katana2h 2026-11-18, 淺井 Attack2: the edge
    # jerked 37 degrees a key; katana 2026-11-18, 佐佐木 Attack: an edge read off the tip's speed flips 150-200 degrees in
    # two or three keys where the swing turns). The roll is measured against a reference carried along the axis (parallel
    # transport); a 7-key median on the circle drops flips up to three keys long (a steady spin passes it unchanged), then
    # the SG7 filter. No cap on the rate: 淺井 Attack2 really turns its edge 32-38 degrees a key.
    # Keys without a measurement borrow the nearest one and stay None.
    n = len(faces)
    have = [k for k, f_ in enumerate(faces) if f_]
    if len(have) < 5 or len(axes) != n:
        return faces
    filled = [faces[min(have, key=lambda h: abs(h - k))] for k in range(n)]
    refs, ang = [], []
    ref = None
    for k in range(n):
        a_ = v_norm(axes[k])
        if ref is None:
            ref = v_sub(filled[k], v_mul(a_, v_dot(filled[k], a_)))
            if v_len(ref) < 1e-4:
                ref = v_cross(a_, (0.0, 0.0, 1.0)) if abs(a_[2]) < 0.9 else v_cross(a_, (1.0, 0.0, 0.0))
        ref = v_sub(ref, v_mul(a_, v_dot(ref, a_)))
        ref = v_norm(ref) if v_len(ref) > 1e-6 else v_norm(v_cross(a_, (0.0, 0.0, 1.0)))
        refs.append(ref)
        f_ = v_sub(filled[k], v_mul(a_, v_dot(filled[k], a_)))
        ang.append(math.degrees(math.atan2(v_dot(v_cross(ref, f_), a_), v_dot(ref, f_))) if v_len(f_) > 1e-6 else (ang[-1] if ang else 0.0))
    # The median on the circle (the window's value nearest all the others): unwrapping first would carry a half-turn
    # flip on as a whole turn.
    cd = lambda x, y: abs((x - y + 180.0) % 360.0 - 180.0)
    # The median not across a loop's seam: an attack made a loop can start and end its edge 120 degrees apart (佐佐木
    # Attack2, its axis 107 degrees apart too). smooth_angles_deg below closes such a seam over the last keys.
    pick = lambda k, o: ang[min(n - 1, max(0, k + o))]
    mid = []
    for k in range(n):
        win_ = [pick(k, o) for o in range(-3, 4)]
        mid.append(min(win_, key=lambda x: sum(cd(x, y) for y in win_)))
    med = [mid[0]]
    for x in mid[1:]:
        med.append(med[-1] + ((x - med[-1] + 180.0) % 360.0 - 180.0))
    sm = smooth_angles_deg(med, loop)
    out = []
    for k in range(n):
        if not faces[k]:
            out.append(None)
            continue
        a_ = v_norm(axes[k])
        out.append(v_norm(q_rot(q_axis(a_, math.radians(sm[k])), refs[k])))
    return out


def hero_aim(anim, aim):
    # The measured prop axis per key of ANIM, put on ANIM's own torso (as weapon_aim does): no source-to-hero turn to
    # guess. None without a track.
    if not aim:
        return None
    keys = unreal.AnimationLibrary.get_num_frames(anim) + 1
    length = anim.get_play_length()
    names = set(str(n) for n in unreal.AnimPoseExtensions.get_bone_names(anim_pose(anim, 0)))
    neck = 'neck_01' if 'neck_01' in names else 'Head'
    n = len(aim['torso'])
    out = []
    # 長槍 session 2026-11-17 (本多 Attack2: the line swung 155 degrees while the person never turned): the hero's own
    # shoulder line and hip line per key, as yaw degrees in component space, to tell a turning hero from a twisting one.
    dbg = result['hero_aim_yaw_deg'] = {'shoulders': [], 'hips': []}
    # The weapon eased in from the idle's over the bake's start blend (styles.START_AIM_BLEND, flowhmr_clip.lua start_aim;
    # katana-mocap 2026-11-24, 村上 CastJ5R 版本三，巡檢核准): the idle's line at the start pose (component space) is put on
    # key 0's torso, then carried on each key's torso, so it turns with the start; slerped to the measured axis by
    # 1-smoothstep(i/n), the curve of the body's start blend. Off for any clip not listed.
    # A table in START_AIM_BLEND (katana-mocap 2026-11-24, 村上 CastJ5R; 巡檢: the blend on the game's start, 0.114 s) gives
    # its own window: the idle's line held before `from`, then eased over `frames` by `curve`: smoothstep, linear or
    # ease_out (1-(1-t)^2, no ease in: the axe already turning when the game starts the cast; 巡檢 第四版).
    sa = plan.get('start_aim') or None
    sa_line = v_norm(tuple(float(v) for v in sa['line'])) if sa else None
    sa_n = max(1, int(sa['frames'])) if sa else 0
    sa_from = int(sa.get('from') or 0) if sa else 0
    sa_curve = (sa.get('curve') or 'smoothstep') if sa else 'smoothstep'
    sa_loc = None
    sa_sweep = None
    for i in range(keys):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(anim, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        get = lambda b: tup_v(unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD).translation)
        right = v_norm(v_sub(get('upperarm_r'), get('upperarm_l')))
        hips = v_sub(get('thigh_r'), get('thigh_l'))
        dbg['shoulders'].append(round(math.degrees(math.atan2(right[1], right[0])), 1))
        dbg['hips'].append(round(math.degrees(math.atan2(hips[1], hips[0])), 1))
        up = v_sub(get(neck), get('pelvis'))
        up = v_norm(v_sub(up, v_mul(right, v_dot(up, right))))
        fwd = v_cross(right, up)
        j = min(n - 1, int(round(i * (n - 1) / max(1, keys - 1))))
        t = aim['torso'][j]
        want = v_norm(v_add(v_add(v_mul(right, t[0]), v_mul(up, t[1])), v_mul(fwd, t[2])))
        # A gun keeps its barrel's angle to the ground (火槍 session 2026-11-17, B 複查雜賀 Attack: the torso frame put the
        # barrel 5-9 degrees above the video's): placed in the hero's level heading frame, as weapon_aim does for a blade.
        # A head-painted axe's haft the same (協調者 2026-11-21, 斧 Cast: 6 degrees straighter than the video's on the torso
        # frame): only where its track carries a heading (flowhmr_prop_track.py AXE_HEAD); the other axes as before.
        # omfre (W15 2026-12-25): a two-handed blade the same; 柿崎's hunched torso put the whole sword 10-16 degrees low.
        hd = aim.get('heading') if aim.get('kind') in ('gun', 'spear') or (aim.get('kind') == 'haft' and aim.get('heading')) or (aim.get('kind') == 'blade' and plan.get('blade_level')) else None
        if hd and hd[j]:
            rl = v_sub(right, v_mul((0.0, 0.0, 1.0), right[2]))
            if v_len(rl) > 1e-4:
                rl = v_norm(rl)
                zl = (0.0, 0.0, 1.0)
                fl = v_cross(rl, zl)
                want = v_norm(v_add(v_add(v_mul(rl, hd[j][0]), v_mul(zl, hd[j][1])), v_mul(fl, hd[j][2])))
        if sa_line and i < sa_from + sa_n:
            if sa_loc is None:
                # Turned about the vertical by this clip's shoulder heading at key 0 less the idle's at the start pose
                # (sa['idle_yaw']): a clip baked to another front than the idle (本多 Rouse, 168.5 degrees) gets the
                # idle's line on its own side. 0.5 degrees for 村上 CastJ5R.
                if sa.get('idle_yaw') is not None:
                    tz = math.radians(math.degrees(math.atan2(right[1], right[0])) - float(sa['idle_yaw']))
                    cz, sz = math.cos(tz), math.sin(tz)
                    sa_line = (sa_line[0] * cz - sa_line[1] * sz, sa_line[0] * sz + sa_line[1] * cz, sa_line[2])
                    result['start_aim_turn_deg'] = round(math.degrees(tz), 2)
                sa_loc = (v_dot(sa_line, right), v_dot(sa_line, up), v_dot(sa_line, fwd))
            li = v_norm(v_add(v_add(v_mul(right, sa_loc[0]), v_mul(up, sa_loc[1])), v_mul(fwd, sa_loc[2])))
            if i < sa_from:
                want = li
            else:
                tt = (i - sa_from) / sa_n
                w_ = tt if sa_curve == 'linear' else 1 - (1 - tt) * (1 - tt) if sa_curve == 'ease_out' else tt * tt * (3 - 2 * tt)
                if sa_sweep is None:
                    sa_sweep = start_aim_sweep(li, want, right, up, fwd, v_sub(v_mul(v_add(get('hand_l'), get('hand_r')), 0.5),
                                                                                    v_mul(v_add(get('upperarm_l'), get('upperarm_r')), 0.5)))
                    if sa_sweep:
                        result['start_aim_sweep'] = {'key': i, 'apart_deg': sa_sweep['apart_deg'], 'turn_deg': round(math.degrees(sa_sweep['turn']), 1)}
                want = sweep_dir(li, want, w_, right, up, fwd, sa_sweep) if sa_sweep else v_slerp(li, want, w_)
        out.append(want)
    # 使用者 2026-11-18「武器的動補要平滑一點」: smoothed in time like weapon_aim's axis (at most SMOOTH_CAP_DEG off).
    sm = smooth_dirs_passes(out, bool(plan.get('loop')), plan.get('smooth_passes'))
    dbg['smooth_dev_deg_max'] = round(max(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(a_, b_))))) for a_, b_ in zip(out, sm)), 2)
    return sm


SWEEP_APART_DEG = 120.0     # start_aim: lines farther apart than this ...
SWEEP_LEVEL_DOT = 0.5       # ... both this near level (|cos| to the torso's up; 60 degrees off vertical) sweep round the front


def _az_el(d, right, up, fwd):
    return math.atan2(v_dot(d, fwd), v_dot(d, right)), math.asin(max(-1.0, min(1.0, v_dot(d, up))))


def start_aim_sweep(a, b, right, up, fwd, hands):
    # 長槍組 2026-11-24 (真田 FirstWarrior: the idle's line 150 degrees from key 0's; the least turn stood the spear up over
    # keys 2-3; 巡檢核准): two level lines far apart turn about the torso's up through the side the hands are on (the front),
    # the tilt eased on its own, so the shaft sweeps level before the body instead of over the head. None otherwise.
    apart = math.degrees(math.acos(max(-1.0, min(1.0, v_dot(a, b)))))
    if apart <= SWEEP_APART_DEG or abs(v_dot(a, up)) >= SWEEP_LEVEL_DOT or abs(v_dot(b, up)) >= SWEEP_LEVEL_DOT:
        return None
    a0, _ = _az_el(a, right, up, fwd)
    a1, _ = _az_el(b, right, up, fwd)
    front = math.atan2(v_dot(hands, fwd), v_dot(hands, right))
    short = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
    other = short - math.copysign(2 * math.pi, short)
    # The way whose middle lies nearer the hands' side.
    off = lambda d_: abs((a0 + d_ / 2 - front + math.pi) % (2 * math.pi) - math.pi)
    turn = short if off(short) <= off(other) else other
    return {'apart_deg': round(apart, 1), 'turn': turn}


def sweep_dir(a, b, t, right, up, fwd, sw):
    # From a toward b by the share t on start_aim_sweep's way: the heading round the torso's up the chosen way (kept on that
    # side as b moves key to key), the tilt linear.
    a0, e0 = _az_el(a, right, up, fwd)
    a1, e1 = _az_el(b, right, up, fwd)
    d_ = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
    if d_ * sw['turn'] < 0 and abs(d_) > 1e-6:
        d_ += math.copysign(2 * math.pi, sw['turn'])
    az, el = a0 + d_ * t, e0 + (e1 - e0) * t
    ce = math.cos(el)
    return v_norm(v_add(v_add(v_mul(right, ce * math.cos(az)), v_mul(fwd, ce * math.sin(az))), v_mul(up, math.sin(el))))


def v_slerp(a, b, t):
    # From direction a toward b by the share t (unit vectors).
    dot = max(-1.0, min(1.0, v_dot(a, b)))
    th = math.acos(dot)
    if th < 1e-6:
        return a
    if th > math.pi - 1e-3:
        return b if t >= 0.5 else a
    k0, k1 = math.sin((1 - t) * th) / math.sin(th), math.sin(t * th) / math.sin(th)
    return v_norm(v_add(v_mul(a, k0), v_mul(b, k1)))


def raise_right_hand(frames, source, keys, length):
    # A raised hand as high against the head as the captured person's (katana2h 2026-11-18: 淺井 Attack / SkyFang raise
    # the fists over the head on the video and only to the face on the hero). The retargeter keeps the hand's height
    # against the pelvis, but a chibi hero's head is big: against the head the hand lands about 0.1 pelvis heights lower.
    # Where the source's right hand is above its shoulder, the hero's right wrist goes up by the difference in head
    # heights (each rig's standing head height as the unit), the arm bent onto it (two-bone IK, the hand keeps its turn).
    # The shaft hangs off hand_r and the left fist follows it below. Returns the lift per key (cm), the game's
    # OmTwoHandGrip RaiseCm applies the same.
    src = []
    for i in range(keys):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(source, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        get = lambda b: unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD).translation.z
        src.append({b: get(b) for b in ('Head', 'hand_r', 'upperarm_r')})
    src_ref = max(r['Head'] for r in src)
    hero_ref = max(row['Head']['p'][2] for row in frames)
    if src_ref <= 1.0 or hero_ref <= 1.0:
        return None
    raw = []
    for s, row in zip(src, frames):
        x = min(max((s['hand_r'] - s['upperarm_r']) / src_ref / 0.1, 0.0), 1.0)
        gate = x * x * (3 - 2 * x)
        want = (s['hand_r'] - s['Head']) / src_ref
        have = (row['hand_r']['p'][2] - row['Head']['p'][2]) / hero_ref
        raw.append(max(0.0, want - have) * hero_ref * gate)
    lift = []
    for k in range(len(raw)):
        w_ = raw[max(0, k - 2):k + 3]
        lift.append(sum(w_) / len(w_))
    for row, up in zip(frames, lift):
        if up <= 1e-3:
            continue
        s_, e_, w_ = row['upperarm_r']['p'], row['lowerarm_r']['p'], row['hand_r']['p']
        l1, l2 = v_len(v_sub(e_, s_)), v_len(v_sub(w_, e_))
        to = v_sub(v_add(w_, (0.0, 0.0, up)), s_)
        d = min(max(v_len(to), abs(l1 - l2) * 1.001 + 1e-3), (l1 + l2) * 0.999)
        dirn = v_norm(to)
        bend = v_sub(v_sub(e_, s_), v_mul(dirn, v_dot(v_sub(e_, s_), dirn)))
        bend = v_norm(bend) if v_len(bend) > 1e-3 else (0.0, 0.0, -1.0)
        along = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        elbow = v_add(s_, v_add(v_mul(dirn, along), v_mul(bend, math.sqrt(max(0.0, l1 * l1 - along * along)))))
        reach = v_add(s_, v_mul(dirn, d))
        r_up = q_between(v_sub(e_, s_), v_sub(elbow, s_))
        moved = v_add(elbow, q_rot(r_up, v_sub(w_, e_)))
        r_low = q_between(v_sub(moved, elbow), v_sub(reach, elbow))
        row['upperarm_r'] = dict(row['upperarm_r'], q=q_mul(r_up, row['upperarm_r']['q']))
        row['lowerarm_r'] = dict(row['lowerarm_r'], p=elbow, q=q_mul(r_low, q_mul(r_up, row['lowerarm_r']['q'])))
        row['hand_r'] = dict(row['hand_r'], p=reach)
    return lift


def right_reach(frames, source, keys, length):
    # The right wrist as far from the right shoulder as the person's, in arms (upper arm + forearm; at most 0.97), along
    # the hero's own shoulder-wrist line (巡檢 2026-11-19, 長槍: 本多 Critical2's right arm locked straight at 174.9 degrees
    # from key 45, the video's 121-140; the chibi's short arm reached for the video's raised grip). The arm bent onto it
    # (two-bone IK, the elbow on its own side, the hand keeping its turn); the shaft hangs off hand_r, so the whole pole
    # moves with the fist and keeps its angle. Returns the move per key (cm, component space), smoothed over 5 keys; the
    # game's OmTwoHandGrip RightMoveCm applies the same.
    src = []
    for i in range(keys):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(source, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        get = lambda b: tup_v(unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD).translation)
        s_, e_, w_ = get('upperarm_r'), get('lowerarm_r'), get('hand_r')
        arm_ = v_len(v_sub(e_, s_)) + v_len(v_sub(w_, e_))
        src.append(v_len(v_sub(w_, s_)) / arm_ if arm_ > 1e-6 else 0.0)
    raw = []
    for ratio, row in zip(src, frames):
        s_, e_, w_ = row['upperarm_r']['p'], row['lowerarm_r']['p'], row['hand_r']['p']
        arm_ = v_len(v_sub(e_, s_)) + v_len(v_sub(w_, e_))
        to = v_sub(w_, s_)
        if ratio <= 1e-3 or v_len(to) <= 1e-6:
            raw.append((0.0, 0.0, 0.0))
            continue
        want = v_add(s_, v_mul(v_norm(to), min(ratio, 0.97) * arm_))
        raw.append(v_sub(want, w_))
    moves = []
    for k in range(len(raw)):
        w_ = raw[max(0, k - 2):k + 3]
        moves.append(tuple(sum(m[i] for m in w_) / len(w_) for i in range(3)))
    return move_right_hand(frames, moves)


def move_right_hand(frames, moves):
    # The right arm bent onto its wrist moved by these (cm, component space, per key): two-bone IK, the elbow on its own side.
    for row, mv in zip(frames, moves):
        if v_len(mv) <= 1e-3:
            continue
        s_, e_, w_ = row['upperarm_r']['p'], row['lowerarm_r']['p'], row['hand_r']['p']
        l1, l2 = v_len(v_sub(e_, s_)), v_len(v_sub(w_, e_))
        to = v_sub(v_add(w_, mv), s_)
        d = min(max(v_len(to), abs(l1 - l2) * 1.001 + 1e-3), (l1 + l2) * 0.999)
        dirn = v_norm(to)
        bend = v_sub(v_sub(e_, s_), v_mul(dirn, v_dot(v_sub(e_, s_), dirn)))
        bend = v_norm(bend) if v_len(bend) > 1e-3 else (0.0, 0.0, -1.0)
        along = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        elbow = v_add(s_, v_add(v_mul(dirn, along), v_mul(bend, math.sqrt(max(0.0, l1 * l1 - along * along)))))
        reach = v_add(s_, v_mul(dirn, d))
        r_up = q_between(v_sub(e_, s_), v_sub(elbow, s_))
        moved = v_add(elbow, q_rot(r_up, v_sub(w_, e_)))
        r_low = q_between(v_sub(moved, elbow), v_sub(reach, elbow))
        row['upperarm_r'] = dict(row['upperarm_r'], q=q_mul(r_up, row['upperarm_r']['q']))
        row['lowerarm_r'] = dict(row['lowerarm_r'], p=elbow, q=q_mul(r_low, q_mul(r_up, row['lowerarm_r']['q'])))
        row['hand_r'] = dict(row['hand_r'], p=reach)
    return moves


def two_hand_fix(anim, spec, source=None, turn_deg=0.0):
    looped = bool(plan.get('loop'))
    # New heroes' wrist limits for the right fist too (plan two_hand_wrist_limit; B 2026-12-18, 巡檢 10.1), the same
    # wrist_share / wrist_share_shoulder as before with the tighter limits; written into the result for OmTwoHandGrip.
    global WRIST_BEND_MAX_DEG, WRIST_TWIST_MAX_DEG
    if plan.get('two_hand_wrist_limit'):
        WRIST_BEND_MAX_DEG, WRIST_TWIST_MAX_DEG = (float(v) for v in plan['two_hand_wrist_limit'])
        result['two_hand_wrist_limit'] = [WRIST_BEND_MAX_DEG, WRIST_TWIST_MAX_DEG]

    def win(seq, k, r):
        # The frames within r of k; a loop wraps around its seam (its last frame runs into its first), so the fix does not
        # pop when the clip starts over (使用者 2026-11-10: idle 動補後左手在抖).
        if looped:
            return [seq[(k + o) % len(seq)] for o in range(-r, r + 1)]
        return seq[max(0, k - r):k + r + 1]
    ctrl = anim.get_editor_property('controller')
    keys = unreal.AnimationLibrary.get_num_frames(anim) + 1
    length = anim.get_play_length()
    bones = ('pelvis', 'clavicle_l', 'upperarm_l', 'lowerarm_l', 'hand_l', 'clavicle_r', 'upperarm_r', 'lowerarm_r', 'hand_r', 'foot_l', 'ball_l', 'foot_r', 'ball_r', 'Head')
    pitch, yaw, roll = spec['rotation_deg']
    grip_q = spec.get('grip_q') or tup_q(unreal.Rotator(roll=roll, pitch=pitch, yaw=yaw).quaternion())
    grip_t = tuple(spec['translation_cm'])
    # The rig's own fists (fist_spec); the ideal hand frame without them.
    palm_r, palm_l = spec.get('palm_r', PALM), spec.get('palm_l', PALM)
    bar_l = spec.get('bar_l', (0.0, 0.0, -1.0))
    scale = float(spec['scale'])
    center = float(spec.get('center_z') or 0.0)
    x_right = float(spec.get('grip') or 0.0) * 100.0
    frames = []
    for i in range(keys):
        t = length * i / max(1, keys - 1)
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(anim, t, unreal.AnimPoseEvaluationOptions())
        row = {}
        for b in bones:
            w = unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD)
            l = unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.LOCAL)
            row[b] = {'p': tup_v(w.translation), 'q': tup_q(w.rotation), 'lp': tup_v(l.translation), 'ls': tup_v(l.scale3d)}
        frames.append(row)
    # Not where the clip turns it off (flowhmr_styles.lua RAISE_OFF -> plan two_hand_raise_off): no RaiseCm reaches the game.
    raise_cm = raise_right_hand(frames, source, keys, length) if source and not plan.get('two_hand_raise_off') else None
    if raise_cm:
        result['two_hand_raise_cm'] = [round(c, 2) for c in raise_cm]
    # The rear hand's reach (right_reach): by hero (flowhmr_styles.lua TWOHAND_SRC right_reach -> plan two_hand_right_reach),
    # OM_TWOHAND_RIGHT_REACH=1 for any. Its moves write the right arm's tracks below as a raise does.
    if source and (plan.get('two_hand_right_reach') or os.environ.get('OM_TWOHAND_RIGHT_REACH') == '1'):
        moves = right_reach(frames, source, keys, length)
        result['two_hand_right_move_cm'] = [[round(c, 3) for c in m] for m in moves]
        if not raise_cm:
            raise_cm = [0.0] * keys

    # Shaft in component space: a mesh-local point (x, 0, center_z) through the grip (scale, rotate, offset) and hand_r.
    def shaft_point(row, x):
        local = v_add(q_rot(grip_q, (x * scale, 0.0, center * scale)), grip_t)
        return v_add(row['hand_r']['p'], q_rot(row['hand_r']['q'], local))

    # The pole's line in the capture: left palm -> right palm, smoothed; kept from the last frame where the palms are apart.
    # Palms farther apart than 1.5 arms cannot hold one pole (a capture that lost the hands): those frames point the pole
    # where the feet point, a little down, as a forward thrust.
    arm0 = v_len(v_sub(frames[0]['lowerarm_l']['p'], frames[0]['upperarm_l']['p'])) + \
        v_len(v_sub(frames[0]['hand_l']['p'], frames[0]['lowerarm_l']['p']))
    src_lines, src_arm, src_front = source_hand_lines(source, keys, length, turn_deg) if source else (None, 0.0, None)
    if src_lines:
        # The turn's sign: the one whose lines agree with the hero's palms where those are clearly apart.
        def agree(sign):
            total = 0.0
            for row, (d, n) in zip(frames, src_lines[sign]):
                hd = v_sub(v_add(row['hand_r']['p'], q_rot(row['hand_r']['q'], palm_r)), v_add(row['hand_l']['p'], q_rot(row['hand_l']['q'], palm_l)))
                if v_len(hd) > 0.25 * arm0 and n > 1e-3:
                    total += v_dot(v_norm(hd), v_norm(d))
            return total
        scores = {sign: agree(sign) for sign in src_lines}
        sign = max(scores, key=scores.get)
        # A pinned turn (flowhmr_clip.lua --two-hand-turn): the vote above swings between quarter turns on a still or
        # crouched pose (伊達 borrowing 淺井's idle voted 270 and laid the blade sideways, 使用者 2026-11-17「伊達的idle
        # 拿刀動作錯誤」; the same source on 淺井 voted 0, as do the clips with a clear swing).
        pinned = plan.get('two_hand_turn_deg')
        if pinned is not None:
            sign = float(pinned)
            assert sign in src_lines, f'--two-hand-turn {pinned}: one of {sorted(src_lines)}'
        src_lines = src_lines[sign]
        src_poles = LEFT_POLES.get(sign)
        aim = source_aim(source, keys, length, sign, plan.get('prop_aim'))
        if aim:
            result['two_hand_aim_frames'] = sum(1 for _, c in aim if c > 0.5)
        result['two_hand_source_turn_deg'] = sign
        result['two_hand_source_turn_scores'] = {str(k): round(v, 1) for k, v in scores.items()}
    else:
        aim = None
        src_poles = None
    # The measured axis exactly, every key (使用者 2026-11-17「把武器也加入動補」): it replaces the wrists' line and the
    # blend, and the right hand takes it without the +-4 key smoothing. --no-weapon-aim keeps the old blend.
    exact = hero_aim(anim, plan.get('prop_aim')) if plan.get('weapon_aim', True) else None
    if exact:
        result['two_hand_exact'] = True
    # A katana's edge side per key (使用者 2026-11-17「記住武士刀是有正面反面的」): the right fist turns about the measured
    # axis so the mesh's edge faces it; the game gets the same faces (OmTwoHandGrip Faces).
    edge = EDGE_AXIS.get(spec.get('mesh'))
    faces = hero_face(anim, plan.get('prop_aim')) if exact and edge else None
    if faces:
        faces = smooth_faces(faces, exact, looped)
        result['two_hand_edge_axis'] = list(edge)
        result['two_hand_faces'] = [[round(c, 5) for c in f_] if f_ else [0.0, 0.0, 0.0] for f_ in faces]
    lines, last, spread, from_source, src_used = [], None, 0, 0, []
    for k, row in enumerate(frames):
        rp = v_add(row['hand_r']['p'], q_rot(row['hand_r']['q'], palm_r))
        lp = v_add(row['hand_l']['p'], q_rot(row['hand_l']['q'], palm_l))
        d = v_sub(rp, lp)
        sd, sn = src_lines[k] if src_lines else (None, 0.0)
        # A full-size person holds a 3 m spear with the hands up to ~1 m apart (more than 1.5 arms); past both arms plus
        # the shoulders (2.4 arms) the capture lost a hand.
        used = bool(src_lines and 0.25 * src_arm < sn <= 2.4 * src_arm)
        src_used.append(used)
        if used:
            # The person's hands on the pole: their line is the pole's.
            last = v_norm(sd)
            from_source += 1
        elif (src_lines and sn > 2.4 * src_arm) or (not src_lines and v_len(d) > 1.5 * arm0):
            fwd = (0.0, 0.0, 0.0)
            for side in ('l', 'r'):
                step = v_sub(row['ball_' + side]['p'], row['foot_' + side]['p'])
                fwd = v_add(fwd, v_norm((step[0], step[1], 0.0)))
            fwd = v_norm(fwd)
            if v_len(fwd) > 0.1:
                last = v_norm((fwd[0], fwd[1], -0.25))
                spread += 1
        elif v_len(d) > 3.0:
            last = v_norm(d)
        lines.append(last)
    result['two_hand_spread_frames'] = spread
    result['two_hand_source_line_frames'] = from_source
    if src_lines:
        apart = sorted(n / max(src_arm, 1e-6) for _, n in src_lines)
        result['two_hand_source_apart_arms'] = [round(apart[int(q * (len(apart) - 1))], 2) for q in (0.0, 0.25, 0.5, 0.75, 1.0)]
    fallback = next((d for d in lines if d), None)
    lines = [d or fallback for d in lines]
    # A loop (idle, run) carries the pole steady: a frame where a hand leaves the pole (the run's free arm pumping,
    # Honda 2026-11-10) has a wrist line far from the clip's own, so it takes the clip's mean direction instead. Lines
    # are sign-free here (the tip is chosen below), so the mean aligns each to the first.
    if looped and fallback:
        ref = fallback
        mean = (0.0, 0.0, 0.0)
        for d in lines:
            mean = v_add(mean, d if v_dot(d, ref) >= 0 else v_mul(d, -1.0))
        mean = v_norm(mean)
        steadied = 0
        for k, d in enumerate(lines):
            if abs(v_dot(d, mean)) < math.cos(math.radians(35.0)):
                lines[k] = mean if v_dot(d, mean) >= 0 else v_mul(mean, -1.0)
                steadied += 1
        result['two_hand_loop_steadied_frames'] = steadied
    # Which end is the tip: past the front hand, the palm farther from the pelvis (a right-handed spear stance often has
    # the left hand forward, so "past the right fist" alone pointed thrusts back), then toward where the feet point.
    if fallback:
        dots = []
        for k, (row, d) in enumerate(zip(frames, lines)):
            if src_lines and src_used[k]:
                # Lines from the person run left -> right wrist: keep them when the right hand is in front.
                dots.append(src_front[k])
                continue
            fwd = (0.0, 0.0, 0.0)
            for side in ('l', 'r'):
                step = v_sub(row['ball_' + side]['p'], row['foot_' + side]['p'])
                fwd = v_add(fwd, v_norm((step[0], step[1], 0.0)))
            pel = row['pelvis']['p']
            flat = lambda v: (v[0], v[1], 0.0)
            rp = v_add(row['hand_r']['p'], q_rot(row['hand_r']['q'], palm_r))
            lp = v_add(row['hand_l']['p'], q_rot(row['hand_l']['q'], palm_l))
            reach = v_len(flat(v_sub(rp, pel))) - v_len(flat(v_sub(lp, pel)))     # > 0: the right hand is in front
            span = v_len(v_sub(frames[0]["lowerarm_l"]["p"], frames[0]["upperarm_l"]["p"])) * 2 + 1.0
            dots.append(2.0 * reach / span + 0.5 * v_dot(d, v_norm(fwd)))
        flips = 0
        for k in range(len(lines)):
            window = win(dots, k, 8)
            if sum(window) < 0:
                lines[k] = v_mul(lines[k], -1.0)
                flips += 1
        result['two_hand_tip_flipped_frames'] = flips
        # The video's own line of the prop where it was measured (tip-wise), over the wrists' guess.
        # The tracker finds the head end by its thick block (flowhmr_prop_track.py), where the wrists' choice above put
        # Murakami's axe head on the floor (2026-11-16).
        if exact and spec.get('two_hand_mode') != 'close':
            lines = list(exact)
        elif aim and spec.get('two_hand_mode') != 'close':
            lines = [v_slerp(d, a_, c) if c > 0 else d for d, (a_, c) in zip(lines, aim)]
        # The pole's line per key, tip-wise, in component space (before the +-4 key smoothing): add-to-game hands it to
        # the game's OmTwoHandGrip so the game clip holds the spear exactly as this demo does (2026-11-11: the game's own
        # pass has no source wrists, and pointed spread frames forward and flipped tips the demo did not).
        result['two_hand_lines'] = [[round(c, 5) for c in d] for d in lines]
    # A katana (two_hand_mode 'close', 2026-11-15): FlowHMR's own wrist turns the blade about 90 degrees off the video, so
    # where the captured hands are together on the hilt (within 0.45 of an arm, fading out by 0.75) the blade carries on
    # along both forearms (elbow -> wrist, averaged on the hero), and the left fist closes right under the right one.
    # The wrists' own line is no use there: hands stacked along a blade pointed at the camera come out side by side.
    # Elsewhere the clip keeps its own arms; the weights blend the keys in between.
    close = spec.get('two_hand_mode') == 'close'
    weights = [1.0] * len(frames)
    aim_weights = weights
    if close:
        assert src_lines, 'two_hand_mode close needs the source clip'
        full, none = 0.45 * src_arm, 0.75 * src_arm
        raw = []
        for _, n in src_lines:
            x = min(max((none - n) / max(none - full, 1e-6), 0.0), 1.0)
            raw.append(x * x * (3 - 2 * x))
        weights = [sum(win(raw, k, 6)) / len(win(raw, k, 6)) for k in range(len(raw))]
        aim_weights = list(weights)
        lines, prev_turn, prev_part, debug = [], None, None, []
        for k, row in enumerate(frames):
            tip = v_norm(v_sub(shaft_point(row, x_right + 1.0), shaft_point(row, x_right)))
            forearms = v_add(v_norm(v_sub(row['hand_l']['p'], row['lowerarm_l']['p'])), v_norm(v_sub(row['hand_r']['p'], row['lowerarm_r']['p'])))
            want = v_norm(forearms) if v_len(forearms) > 0.2 else tip
            # The video's line of the blade where it was measured: over the forearms (two hands) or the wrist (one hand).
            if exact:
                want = exact[k]
                aim_weights[k] = 1.0
            elif aim and aim[k][1] > 0:
                want = v_slerp(want if weights[k] > 1e-3 else tip, aim[k][0], aim[k][1])
                aim_weights[k] = max(weights[k], aim[k][1])
            # Turned from the clip's own blade toward the forearms by the weight. Of the turns that take the blade onto the
            # forearms (the shortest one, then any spin about the blade), the one nearest the previous key's: where the two
            # stand nearly opposite the shortest turn flips its axis from key to key, and a plain average or the shortest
            # turn swung the blade 83-121 degrees in one key (Asai FlashCut).
            debug.append([[round(c, 3) for c in tip], [round(c, 3) for c in want]])
            if aim_weights[k] <= 1e-3:
                lines.append(tip)
                prev_turn = prev_part = None
                continue
            base = q_between(tip, want)
            if prev_turn is None:
                full = base
            else:
                full, best = base, -1.0
                for step in range(36):
                    half = math.pi * step / 36
                    spin = (tip[0] * math.sin(half), tip[1] * math.sin(half), tip[2] * math.sin(half), math.cos(half))
                    cand = q_mul(base, spin)
                    score = abs(sum(a * b for a, b in zip(cand, prev_turn)))
                    if score > best:
                        full, best = cand, score
            prev_turn = full

            def part(q, t):
                # The share t of q from the identity along q itself (no short-way flip): -q goes round the other way.
                th = math.acos(max(-1.0, min(1.0, q[3])))
                if th < 1e-6:
                    return (0.0, 0.0, 0.0, 1.0)
                k_ = math.sin(t * th) / math.sin(th)
                return (q[0] * k_, q[1] * k_, q[2] * k_, math.cos(t * th))
            options = [part(full, aim_weights[k]), part(tuple(-c for c in full), aim_weights[k])]
            if prev_part is None:
                chosen = min(options, key=lambda q: math.acos(min(1.0, abs(q[3]))))
            else:
                chosen = max(options, key=lambda q: abs(sum(a * b for a, b in zip(q, prev_part))))
            prev_part = chosen
            lines.append(v_norm(q_rot(chosen, tip)))
        fallback = lines[0]
        result['two_hand_lines'] = [[round(c, 5) for c in d] for d in lines]
        result['two_hand_weights'] = [round(w, 4) for w in weights]
        result['two_hand_aim_weights'] = [round(w, 4) for w in aim_weights]
        result['two_hand_close_tip_want'] = debug
        result['two_hand_close_frames'] = sum(1 for w in weights if w > 0.5)
    # A hand off the pole (長槍 session 2026-11-18: 本多 Attack3 96-125, 真田 FirstWarrior 20-90, a cast's open palm): where
    # the person's left hand is off the measured shaft (its distance from the line through the right wrist, 0.5 to 0.8 of
    # an arm; a two-handed idle's grip reads up to 0.4), the hero's left arm keeps its own motion. The game's OmTwoHandGrip
    # takes the same weights (flowhmr_clip.lua add-to-game passes them where any key is released).
    elif exact and src_lines:
        raw = []
        for k, (sd, sn) in enumerate(src_lines):
            # The person's wrists against the axis on the person's own torso (source_aim), both in the source's space; the
            # axis put on the hero's torso (exact) carries the hero's lean and twist, which are not the person's (長槍
            # session 2026-11-18: 本多 Attack3 0-12 read the left hand 0.95-1.09 arms off the shaft on the hero's axis,
            # 0.18-0.34 against the video's own). A spear for now: 雜賀's guns were reviewed in the game with the hero's axis.
            own = aim and (plan.get('prop_aim') or {}).get('kind') == 'spear' and k < len(aim) and v_len(aim[k][0]) > 1e-6
            d_ = v_norm(aim[k][0]) if own else v_norm(exact[k])
            off = v_len(v_sub(sd, v_mul(d_, v_dot(sd, d_)))) / max(src_arm, 1e-6) if sn > 1e-6 else 0.0
            x = min(max((off - 0.5) / 0.3, 0.0), 1.0)
            raw.append(1.0 - x * x * (3 - 2 * x))
        weights = [sum(win(raw, k, 4)) / len(win(raw, k, 4)) for k in range(len(raw))]
        if plan.get('two_hand_left_pin') or plan.get('two_hand_left_hold'):
            # Both fists on the weapon all the way on the video (LEFT_PIN below; styles.LEFT_HOLD, where the left slides
            # along the shaft as the video's does): no release read off the wrists.
            weights = [1.0] * len(frames)
        aim_weights = [1.0] * len(frames)
        result['two_hand_weights'] = [round(w, 4) for w in weights]
        # The right hand keeps the measured axis everywhere (OmTwoHandGrip takes the left's weights for it otherwise).
        result['two_hand_aim_weights'] = aim_weights
        result['two_hand_released_frames'] = sum(1 for w in weights if w < 0.5)
    # The left hand off over given keys too (flowhmr_clip.lua left_release_keys, styles.LEFT_RELEASE): 0 there, easing
    # over 3 keys each side, the right hand keeping the grip.
    free = set(plan.get('left_release_keys') or [])
    if free:
        near_ = [min([abs(k - f) for f in free]) for k in range(len(frames))]
        weights = [min(w, 0.0 if d_ == 0 else min(1.0, d_ / 3.0)) for w, d_ in zip(weights, near_)]
        result['two_hand_weights'] = [round(w, 4) for w in weights]
        result['two_hand_aim_weights'] = [round(w, 4) for w in aim_weights]
        result['two_hand_released_frames'] = sum(1 for w in weights if w < 0.5)
    # The weapon out of the person's hands (flowhmr_clip.lua weapon_drop_keys, styles.WEAPON_DROP): neither hand takes the
    # grip there, easing out over its first 4 keys; both arms keep the clip's own motion (OmTwoHandGrip the same weights).
    drop = set(plan.get('weapon_drop_keys') or [])
    if drop:
        # The grip holds up to the drop and eases out over its first 4 keys (the hand still on the weapon till then).
        first_drop = min(drop)
        fade = [max(0.0, 1.0 - (k - first_drop + 1) / 4.0) if k in drop else 1.0 for k in range(len(frames))]
        weights = [min(w, f) for w, f in zip(weights, fade)]
        aim_weights = [min(w, f) for w, f in zip(aim_weights, fade)]
        result['two_hand_weights'] = [round(w, 4) for w in weights]
        result['two_hand_aim_weights'] = [round(w, 4) for w in aim_weights]
        result['two_hand_released_frames'] = sum(1 for w in weights if w < 0.5)
        result['two_hand_dropped_frames'] = len(drop)
        # The key from which the game hides the weapon (the death binding's ImpactSeconds, OmAnimatedUnitActor
        # NativeDeathWeaponSeconds); the diag render hides it from there too.
        result['weapon_drop_key'] = first_drop
    # Both arms give way (plan two_hand_arms_share 0..1, styles.ARMS_SHARE; OM_TWOHAND_ARMS_SHARE for any; W15 2026-12-25,
    # 前田慶次: the shaft hung off the right fist alone, so all of the chibi's misfit fell on the left arm, its upper arm 97-140
    # degrees off the video's while the weapon matched). The right wrist moves square to the shaft by this share of the gap
    # between the shaft's line and where the left palm is on its own, smoothed over 5 keys, at most 14 cm; the line keeps its angle.
    arms_share = float(os.environ.get('OM_TWOHAND_ARMS_SHARE') or plan.get('two_hand_arms_share') or 0.0)
    if arms_share > 0 and lines:
        gaps = []
        for k, row in enumerate(frames):
            if weights[k] <= 1e-3 or aim_weights[k] <= 1e-3 or not lines[k]:
                gaps.append((0.0, 0.0, 0.0))
                continue
            n_ = v_norm(lines[k])
            a_ = shaft_point(row, x_right)
            turn_ = q_between(v_sub(shaft_point(row, x_right + 1.0), a_), n_)
            a_ = v_add(row['hand_r']['p'], q_rot(turn_, v_sub(a_, row['hand_r']['p'])))
            g_ = v_sub(v_add(row['hand_l']['p'], q_rot(row['hand_l']['q'], palm_l)), a_)
            g_ = v_mul(v_sub(g_, v_mul(n_, v_dot(g_, n_))), arms_share * weights[k])
            gaps.append(v_mul(g_, min(1.0, 14.0 / max(v_len(g_), 1e-6))))
        gaps = [tuple(sum(g_[i] for g_ in win(gaps, k, 2)) / len(win(gaps, k, 2)) for i in range(3)) for k in range(len(gaps))]
        move_right_hand(frames, gaps)
        if not raise_cm:
            raise_cm = [0.0] * keys
        result['two_hand_arms_share'] = {'share': arms_share, 'move_cm_max': round(max(v_len(g_) for g_ in gaps), 1)}
    original = [{b: dict(row[b]) for b in ('hand_r', 'upperarm_l', 'lowerarm_l', 'hand_l', 'clavicle_l', 'lowerarm_r', 'upperarm_r', 'clavicle_r')} for row in frames]
    # The measured axis can need more turn than a wrist has: the extra goes to the forearm (wrist_share), before the left
    # hand finds the shaft, so it closes where the moved right fist holds it.
    share = bool(exact) and plan.get('wrist_share', True) and os.environ.get('OM_WRIST_SHARE') != '0'
    rest_r = bone_rest_local(anim, 'hand_r') if share else None
    # The extra bend at the shoulder, not the elbow (wrist_share_shoulder): by hero (flowhmr_styles.lua TWOHAND_SRC
    # shoulder -> plan two_hand_shoulder_share), OM_TWOHAND_SHOULDER_SHARE=1 for any. The game's OmTwoHandGrip the same
    # (bShoulderShare).
    shoulder = share and (bool(plan.get('two_hand_shoulder_share')) or os.environ.get('OM_TWOHAND_SHOULDER_SHARE') == '1')
    if shoulder:
        result['two_hand_shoulder_share'] = True
    # How it takes the extra bend (協調者 2026-11-21, by clip or hero: flowhmr_styles.lua TWOHAND_SHOULDER_MODE -> plan
    # two_hand_shoulder_mode; OM_TWOHAND_SHOULDER_MODE for any): 'ns50' skips the turn about the shoulder-wrist line first
    # (it threw 淺井 Hit's right upper arm up to 80 degrees against the video's 40) and folds half at the elbow, half with
    # the whole arm at the shoulder, as the one-handed split50; the default keeps the turn and swings it all at the shoulder.
    # The game's OmTwoHandGrip bShoulderSplit the same.
    shoulder_mode = os.environ.get('OM_TWOHAND_SHOULDER_MODE') or plan.get('two_hand_shoulder_mode') or 'default'
    assert shoulder_mode in ('default', 'ns50'), 'two_hand_shoulder_mode must be default or ns50: ' + str(shoulder_mode)
    if shoulder and shoulder_mode == 'ns50':
        result['two_hand_shoulder_mode'] = 'ns50'
    wrist_left = []
    # The weapon's tip kept this many cm above the ground (component z 0), by clip (flowhmr_styles.lua TWO_HAND_TIP_FLOOR ->
    # plan two_hand_tip_floor; B 2026-12-16, 本多 R27 CritA: a deep crouch put the spearhead 12 cm under the floor at the hit).
    # The line's rise alone changes, its heading stays; off for any clip not listed.
    if plan.get('two_hand_tip_floor') and fallback and lines:
        floor_cm, x_tip = float(plan['two_hand_tip_floor']), weapon_mesh(spec).get_bounding_box().max.x
        # omfre (W15 2026-12-24): the tip the game draws, where its weapon is longer than the motion's (前田慶次's spear is twice as long).
        drawn = plan.get('two_hand_tip_drawn')
        if drawn:
            x_tip = x_right + (weapon_mesh(drawn).get_bounding_box().max.x - x_right) * drawn['scale'] / scale
        lines, raised = list(lines), {}
        for k, row in enumerate(frames):
            if aim_weights[k] <= 1e-3:
                continue
            axis0 = v_sub(shaft_point(row, x_right + 1.0), shaft_point(row, x_right))
            off = v_sub(shaft_point(row, x_tip), row['hand_r']['p'])
            want = was = v_norm(lines[k])
            for _ in range(8):
                low = row['hand_r']['p'][2] + q_rot(q_between(axis0, want), off)[2]
                if low >= floor_cm - 0.05:
                    break
                z_ = min(0.9, want[2] + (floor_cm - low) / max(1.0, (x_tip - x_right) * scale))
                flat = v_norm((want[0], want[1], 0.0))
                want = (flat[0] * math.sqrt(1.0 - z_ * z_), flat[1] * math.sqrt(1.0 - z_ * z_), z_)
            if want is not was:
                lines[k] = want
                raised[k] = round(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(was, want))))), 1)
        result['two_hand_tip_floor'] = {'cm': floor_cm, 'raised_deg': raised}
    # The other end kept above the ground the same way (plan two_hand_butt_floor {cm, drawn}, styles.TWO_HAND_BUTT_FLOOR; W15
    # 2026-12-25, 前田慶次 Crit1: the drawn spear twice as long as the motion's went 18 cm under the floor at keys 11-13 of the
    # smash, the shaft near upright in low hands). The line lies flatter there, its heading stays; off for any clip not listed.
    butt = plan.get('two_hand_butt_floor')
    if butt and fallback and lines:
        floor_cm, x_butt = float(butt['cm']), weapon_mesh(spec).get_bounding_box().min.x
        drawn = butt.get('drawn')
        if drawn:
            x_butt = x_right + (weapon_mesh(drawn).get_bounding_box().min.x - x_right) * drawn['scale'] / scale
        want_deg = [0.0] * len(frames)
        for k, row in enumerate(frames):
            if aim_weights[k] <= 1e-3:
                continue
            axis0 = v_sub(shaft_point(row, x_right + 1.0), shaft_point(row, x_right))
            off = v_sub(shaft_point(row, x_butt), row['hand_r']['p'])
            n = v_norm(lines[k])
            flat = v_norm((n[0], n[1], 0.0))
            rise = math.degrees(math.asin(max(-1.0, min(1.0, n[2]))))
            down = 0.0
            while down < rise + 60.0:
                r_ = math.radians(rise - down)
                want = (flat[0] * math.cos(r_), flat[1] * math.cos(r_), math.sin(r_))
                if row['hand_r']['p'][2] + q_rot(q_between(axis0, want), off)[2] >= floor_cm:
                    break
                down += 0.5
            want_deg[k] = down
        # Eased into the keys beside, never less than a key needs.
        ease = [max(want_deg[j] * max(0.0, 1.0 - abs(j - k) / 2.0) for j in range(max(0, k - 1), min(len(want_deg), k + 2))) for k in range(len(want_deg))]
        lines, lowered = list(lines), {}
        for k, down in enumerate(ease):
            if down > 0.0 and aim_weights[k] > 1e-3:
                n = v_norm(lines[k])
                flat, r_ = v_norm((n[0], n[1], 0.0)), math.asin(max(-1.0, min(1.0, n[2]))) - math.radians(down)
                lines[k] = (flat[0] * math.cos(r_), flat[1] * math.cos(r_), math.sin(r_))
                lowered[k] = round(down, 1)
        result['two_hand_butt_floor'] = {'cm': floor_cm, 'lowered_deg': lowered}
    # A spear has no measured face: its head's flat side turns with FlowHMR's wrist, which shakes (長槍 session 2026-11-18:
    # 本多 Cast 239, 真田 FirstWarrior 128 degrees of roll jerk). The side the hand would give it, filtered like a
    # katana's edge (smooth_faces), then held to.
    if fallback and exact and not faces and spec.get('mesh') in ROLL_SMOOTH_MESHES:
        side_l = (0.0, 0.0, 1.0)
        sides = []
        for k, row in enumerate(frames):
            if aim_weights[k] <= 1e-3:
                sides.append(None)
                continue
            tip = v_sub(shaft_point(row, x_right + 1.0), shaft_point(row, x_right))
            q_ = q_mul(q_between(tip, lines[k]), row['hand_r']['q'])
            sides.append(q_rot(q_, q_rot(grip_q, side_l)))
        # The head held (styles.FLAT_HEAD; 長槍 2026-11-25, 玉子: 真田 FirstWarrior's level sweep spun the head 250-280 degrees
        # over keys 6-11, FlowHMR's wrist unreliable in the sweep): the side (the head's arms, mesh +Z) kept at the turn about
        # the shaft from straight down that the first key has (the idle's, which the start pose eases from), so the head
        # neither spins nor jumps off the idle at the start.
        fh_ = plan.get('flat_head')
        if fh_:
            k0_, k1_ = (0, len(sides) - 1) if fh_ is True else (int(fh_[0]), min(len(sides) - 1, int(fh_[1])))
            def _down(k):
                l_ = v_norm(lines[k])
                d_ = v_sub((0.0, 0.0, -1.0), v_mul(l_, -l_[2]))
                return (l_, v_norm(d_)) if v_len(d_) > 1e-3 else (l_, None)
            th_ = None
            for k in range(k0_, k1_ + 1):
                l_, d_ = _down(k)
                if sides[k] is not None and d_ is not None:
                    th_ = math.atan2(v_dot(v_cross(d_, sides[k]), l_), v_dot(d_, sides[k]))
                    break
            held_ = 0
            if th_ is not None:
                for k in range(k0_, k1_ + 1):
                    l_, d_ = _down(k)
                    if sides[k] is None or d_ is None:
                        continue
                    sides[k] = v_norm(v_add(v_mul(d_, math.cos(th_)), v_mul(v_cross(l_, d_), math.sin(th_))))
                    held_ += 1
            result['two_hand_flat_head'] = {'keys': [k0_, k1_], 'held': held_, 'turn_from_down_deg': None if th_ is None else round(math.degrees(th_), 1)}
        if sum(1 for s_ in sides if s_) >= 5:
            faces, edge = smooth_faces(sides, lines, looped), side_l
            result['two_hand_roll_smoothed'] = True
            # The game's OmTwoHandGrip holds the same side (Faces, EdgeAxis in mesh space).
            result['two_hand_edge_axis'] = list(edge)
            result['two_hand_faces'] = [[round(c, 5) for c in f_] if f_ else [0.0, 0.0, 0.0] for f_ in faces]
    # The right hand's line per key as used here, after the smoothing (a loop's window wraps its seam, the game's does not):
    # the game takes it as it is (OmTwoHandGrip bLinesFinal, 長槍 session 2026-11-18: 真田 Hit / BraveWarriors 8-26 cm off
    # the demo at the clip's first and last keys).
    final_lines = list(lines) if lines else []
    twist_state = {}
    edge_moved = [0, 0.0]
    # The edge's side within what the wrist can do and the left hand can reach (B 2026-11-21). An edge the video does not
    # show is a guess (flowhmr_prop_track.py: a still blade keeps the kamae's edge down): held to it, 淺井 Idle's right wrist
    # needed 150 degrees of bend, the share swung the arm out to the side and the left hand reached the hilt in no key.
    # Per key, the sides about the blade in 5 degree steps; a side is charged 4 a degree for the wrist's bend past
    # WRIST_BEND_MAX_DEG (after its best turn about the shoulder-wrist line and the twist given to the forearm), for
    # leaving the grip farther from the left shoulder than the measured side leaves it (300 an arm length; any farther
    # when the measured side is out of the wrist's reach), 0.3 a degree for its turn off the measured side and 1.7 more
    # on a key the blade sweeps (4 degrees a key or faster: the cut shows the edge); going from key to key is charged for the turn
    # (a free pick per key flipped 淺井 Attack3's edge 175 degrees). The cheapest path through the clip (Viterbi). Keys
    # whose measured side the wrist takes keep it wherever the path agrees. The game takes the faces as chosen (Faces).
    if fallback and faces and share and rest_r is not None and os.environ.get('OM_TWOHAND_EDGE_REACH', '1') != '0':
        lim_b, lim_t_ = math.radians(WRIST_BEND_MAX_DEG), math.radians(WRIST_TWIST_MAX_DEG)
        steps_ = 72
        layers = []
        for k, row in enumerate(frames):
            if aim_weights[k] <= 1e-3 or not faces[k]:
                layers.append(None)
                continue
            window = win(lines, k, 0 if exact else 4)
            want = v_norm((sum(d[0] for d in window), sum(d[1] for d in window), sum(d[2] for d in window)))
            tip = v_sub(shaft_point(row, x_right + 1.0), shaft_point(row, x_right))
            hq0 = q_mul(q_between(tip, want), row['hand_r']['q'])
            axis_h = v_norm(row['hand_r']['lp'])
            lq0, ep0, wp0, sp0, sl0 = row['lowerarm_r']['q'], row['lowerarm_r']['p'], row['hand_r']['p'], row['upperarm_r']['p'], row['upperarm_l']['p']
            arm_l_ = v_len(v_sub(row['lowerarm_l']['p'], sl0)) + v_len(v_sub(row['hand_l']['p'], row['lowerarm_l']['p']))

            def bend_of(hq_):
                sw_ = wrist_swivel(hq_, lq0, sp0, wp0, row['hand_r']['lp'], rest_r, elbow_p=ep0)
                lq_ = q_mul(sw_, lq0)
                for _ in range(3):
                    _, t_a, _, s_a = twist_swing(q_mul(q_mul(q_inv(lq_), hq_), q_inv(rest_r)), axis_h)
                    if abs(t_a) <= lim_t_ + 1e-6:
                        return s_a
                    lq_ = q_mul(lq_, q_axis(axis_h, t_a - math.copysign(lim_t_, t_a)))
                return twist_swing(q_mul(q_mul(q_inv(lq_), hq_), q_inv(rest_r)), axis_h)[3]
            opts = []
            for st_ in range(steps_):
                f_ = q_rot(q_axis(want, 2.0 * math.pi * st_ / steps_), faces[k])
                hq_ = roll_onto(hq0, q_rot(grip_q, edge), want, f_)
                far_ = v_len(v_sub(v_add(wp0, q_rot(hq_, palm_r)), sl0))
                opts.append((bend_of(hq_), far_, f_))
            far_meas = opts[0][1]
            meas_ok = opts[0][0] <= lim_b
            costs = []
            for st_, (b_, far_, f_) in enumerate(opts):
                off_ = min(st_, steps_ - st_) * 360.0 / steps_
                # nearer the left shoulder than the measured side earns only where the wrist cannot take that side
                nearer = (far_ - far_meas) / max(arm_l_, 1e-6)
                if meas_ok:
                    nearer = max(0.0, nearer)
                bend_over = math.degrees(max(0.0, b_ - lim_b))
                costs.append(0.3 * off_ + 300.0 * nearer + 4.0 * bend_over)
            # A sweeping blade's edge is measured (it leads the cut, flowhmr_prop_track.py): its turn off the measured side costs
            # 2 a degree, a still one's (a guess) 0.3 (the axis turning under 4 degrees a key).
            def want_at(i_):
                w_ = win(lines, i_, 0 if exact else 4)
                return v_norm((sum(d[0] for d in w_), sum(d[1] for d in w_), sum(d[2] for d in w_)))
            k0_, k1_ = max(0, k - 1), min(len(frames) - 1, k + 1)
            sweep_ = math.degrees(math.acos(max(-1.0, min(1.0, v_dot(want_at(k0_), want_at(k1_)))))) / max(1, k1_ - k0_)
            if sweep_ >= 4.0:
                costs = [c_ + 1.7 * min(st_, steps_ - st_) * 360.0 / steps_ for st_, c_ in enumerate(costs)]
            fv = [v_norm(v_sub(o[2], v_mul(want, v_dot(o[2], want)))) for o in opts]
            layers.append((costs, [o[2] for o in opts], fv, want))
        # Viterbi over the keys that have a side; the turn between neighbouring sides costs 1 per degree.
        idx = [k for k, l_ in enumerate(layers) if l_]
        if idx:
            best = list(layers[idx[0]][0])
            back = []
            prev_v = layers[idx[0]][2]
            for k in idx[1:]:
                c_, _, cur_v, _ = layers[k]
                nb, bk = [], []
                for j in range(steps_):
                    # the turn between the actual sides (the measured side itself moves from key to key)
                    tj = [math.degrees(math.acos(max(-1.0, min(1.0, v_dot(prev_v[i], cur_v[j]))))) for i in range(steps_)]
                    i_ = min(range(steps_), key=lambda i: best[i] + tj[i])
                    nb.append(best[i_] + tj[i_] + c_[j])
                    bk.append(i_)
                best = nb
                back.append(bk)
                prev_v = cur_v
            j = min(range(steps_), key=lambda i: best[i])
            path = [j]
            for bk in reversed(back):
                j = bk[j]
                path.append(j)
            path.reverse()
            # The chosen turn off the measured side, unwrapped and averaged over 5 keys: where the wrist's room moves to the
            # other side of the blade, the edge goes round over a few keys rather than in one.
            phi = []
            for j in path:
                a_ = j * 360.0 / steps_
                a_ = a_ - 360.0 if a_ > 180.0 else a_
                if phi:
                    # A turn of exactly half round from the last key goes the positive way unless the clip says the other
                    # (styles.EDGE_REACH_UNWRAP_NEG -> plan two_hand_edge_reach_unwrap_neg; OM_EDGE_REACH_UNWRAP_NEG=1 for a
                    # trial). katana2h 2026-11-27: 淺井 Attack2G key 17->18 -35 -> +145 went +180 on top of the measured edge's
                    # own turn, the smoothed edge turned near 360 degrees mid-ramp and lifted both hands to the head (0.371
                    # against the source's 0.093); the negative way 0.097, frame 18 no longer failing.
                    while a_ - phi[-1] > (179.0 if (plan.get('two_hand_edge_reach_unwrap_neg') or os.environ.get('OM_EDGE_REACH_UNWRAP_NEG')) else 180.0):
                        a_ -= 360.0
                    while a_ - phi[-1] < -180.0:
                        a_ += 360.0
                phi.append(a_)
            if any(abs(a_) > 1e-6 for a_ in phi):
                # The box's width and how many times it runs, by clip (styles.EDGE_REACH_SMOOTH -> plan two_hand_edge_reach_smooth
                # [width, passes]; OM_EDGE_REACH_WIN / OM_EDGE_REACH_PASSES for a trial). katana2h 2026-11-27: 淺井 Attack2G／
                # Attack3G／Critical2G turned the edge 141／232／110 degrees here and the 5-key box left a corner at each end of
                # the ramp, roll jerk 37／33／30 against 20; 5 twice (a triangle) 9.0／8.3／11.8 with the frame check unchanged
                # (9 once: 19.8 and one more frame failed). Defaults 5 and 1: as before.
                _ers = plan.get('two_hand_edge_reach_smooth') or [os.environ.get('OM_EDGE_REACH_WIN') or 5, os.environ.get('OM_EDGE_REACH_PASSES') or 1]
                _hw, _np = max(1, int(_ers[0]) // 2), max(1, int(_ers[1]))
                sm = list(phi)
                for _ in range(_np):
                    sm = [sum(sm[max(0, i - _hw):i + _hw + 1]) / len(sm[max(0, i - _hw):i + _hw + 1]) for i in range(len(sm))]
                if _hw != 2 or _np != 1:
                    result['two_hand_edge_reach_smooth'] = [2 * _hw + 1, _np]
                for k, a_ in zip(idx, sm):
                    if abs(a_) > 0.5:
                        w_ = layers[k][3]
                        faces[k] = q_rot(q_axis(w_, math.radians(a_)), faces[k])
                        edge_moved[0] += 1
                        edge_moved[1] = max(edge_moved[1], abs(a_))
    hit_pitch_ = float(plan.get('two_hand_hit_pitch') or 0.0) if plan.get('two_hand_hit_s') is not None else 0.0
    hit_pk_ = int(round(float(plan['two_hand_hit_s']) * (keys - 1) / max(length, 1e-6))) if hit_pitch_ else 0
    if hit_pitch_:
        result['two_hand_hit_pitch'] = {'deg': hit_pitch_, 'key': hit_pk_}
    if fallback:
        for k, row in enumerate(frames):
            if aim_weights[k] <= 1e-3:
                continue
            window = win(lines, k, 0 if exact else 4)
            want = v_norm((sum(d[0] for d in window), sum(d[1] for d in window), sum(d[2] for d in window)))
            if hit_pitch_ and abs(k - hit_pk_) <= 4:
                # Lowered around the strike (plan two_hand_hit_pitch, + down), full within 1 key, eased out over 4.
                w_ = 1.0 if abs(k - hit_pk_) <= 1 else 0.5 * (1.0 + math.cos(math.pi * (abs(k - hit_pk_) - 1) / 3.0))
                hz_ = v_norm((want[0], want[1], 0.0)) if math.hypot(want[0], want[1]) > 1e-4 else None
                if hz_:
                    el_ = math.asin(max(-1.0, min(1.0, want[2]))) - math.radians(hit_pitch_ * w_)
                    want = v_norm(v_add(v_mul(hz_, math.cos(el_)), (0.0, 0.0, math.sin(el_))))
            final_lines[k] = want
            tip = v_sub(shaft_point(row, x_right + 1.0), shaft_point(row, x_right))     # the shaft toward the tip
            row['hand_r']['q'] = q_mul(q_between(tip, want), row['hand_r']['q'])
            if faces and faces[k]:
                row['hand_r']['q'] = roll_onto(row['hand_r']['q'], q_rot(grip_q, edge), want, faces[k])
            if shoulder:
                uq, lq, ep, wp, b_, t_ = wrist_share_shoulder(row['hand_r']['q'], row['upperarm_r']['q'], row['lowerarm_r']['q'],
                                                              row['upperarm_r']['p'], row['lowerarm_r']['lp'], row['hand_r']['lp'], rest_r,
                                                              state=twist_state, swivel=shoulder_mode != 'ns50',
                                                              elbow_frac=AIM_ELBOW_FRAC if shoulder_mode == 'ns50' else 0.0)
                row['upperarm_r'] = dict(row['upperarm_r'], q=uq)
                row['lowerarm_r'] = dict(row['lowerarm_r'], q=lq, p=ep)
                row['hand_r'] = dict(row['hand_r'], p=wp)
                wrist_left.append((b_, t_))
            elif share:
                lq, wp, b_, t_ = wrist_share(row['hand_r']['q'], row['lowerarm_r']['q'], row['lowerarm_r']['p'], row['hand_r']['lp'], rest_r,
                                             state=twist_state)
                row['lowerarm_r'] = dict(row['lowerarm_r'], q=lq)
                row['hand_r'] = dict(row['hand_r'], p=wp)
                wrist_left.append((b_, t_))
    first = frames[0]
    arm = v_len(v_sub(first['lowerarm_l']['p'], first['upperarm_l']['p'])) + v_len(v_sub(first['hand_l']['p'], first['lowerarm_l']['p']))
    # The left fist sits on the shaft at least `near` from the right one (in mesh units along X; + is toward the butt).
    # First choice: where the left palm already is, projected on the shaft. When that is out of the arm's reach (chibi
    # heroes have arms of about 24 cm), the reachable shaft point nearest it, on either side of the right fist.
    near = 0.3 * arm / scale
    # Hands together on a katana's hilt (close_hands): the left fist this many arms from the right one, by hero
    # (flowhmr_styles.lua CLOSE_ARMS by clip -> plan two_hand_close_arms; 淺井 IdleG 2026-11-25: the 0.3-arm default held the
    # hands 0.43 of the torso apart against the video's 0.23, the left elbow 89 against 142). OM_TWOHAND_CLOSE_ARMS for trials.
    close_arms_ = float(plan.get('two_hand_close_arms') or os.environ.get('OM_TWOHAND_CLOSE_ARMS') or 0.0)
    close_t = close_arms_ * arm / scale if close_arms_ > 0 else near
    right_gap = 0.0
    params = []
    tie_sides, ties = plan.get('two_hand_tie_sides'), {}
    # Behind OM_TWOHAND_SRC_SPACING until checked (火槍 session 2026-11-18: with the reach fix 雜賀 AimIdle / Attack held the
    # hands 0.45-0.52 apart against the video's 0.32-0.34 and the left elbow hung): the left fist as far from the right
    # one as the person's hands, in arms, and the left elbow bent the person's way.
    # Two switches since the 長槍 A/B (2026-11-18, spear-ab-src-spacing.md): the spacing helped 本多 Attack/Critical and 真田
    # FirstWarrior, while the elbow side turned the left upper arm 7-21 degrees further off the video's on three of five
    # clips. Set by hero (flowhmr_styles.lua TWOHAND_SRC -> plan two_hand_src_spacing / two_hand_src_pole: 雜賀 needs both);
    # OM_TWOHAND_SRC_SPACING=1 / OM_TWOHAND_SRC_POLE=1 turn either on for any hero.
    src_spacing = (bool(plan.get('two_hand_src_spacing')) or os.environ.get('OM_TWOHAND_SRC_SPACING') == '1') and bool(src_lines)
    src_pole = (bool(plan.get('two_hand_src_pole')) or os.environ.get('OM_TWOHAND_SRC_POLE') == '1') and bool(src_lines)
    # The left fist where the person's left wrist is as far from its shoulder, in arms (長槍 session 2026-11-19: 本多
    # Attack's front arm 0.80-0.86 arms from the shoulder, elbow bent 60-73 degrees, against the video's 0.95-0.98 and 23-36;
    # the person's spacing bent it 6-11 degrees more). On the shaft, of the two points that far from the shoulder the one
    # nearer the place chosen so far. By hero (flowhmr_styles.lua TWOHAND_SRC reach -> plan two_hand_reach_match),
    # OM_TWOHAND_REACH_MATCH=1 for any.
    reach_match = (bool(plan.get('two_hand_reach_match')) or os.environ.get('OM_TWOHAND_REACH_MATCH') == '1') and source is not None
    src_reach = source_left_reach(source, len(frames), length) if reach_match else None
    if reach_match:
        result['two_hand_reach_match'] = True
    if close_arms_ > 0:
        result['two_hand_close_arms'] = close_arms_
    # The left fist below the right one, toward the butt, every key (巡檢 2026-11-24, 島津 Idle6S2: the video's blue
    # glove under the red one on a slanted haft; FlowHMR's left palm sat a few cm from the right grip, so the fist went
    # above it for keys 0-29 and 90-180 and below for 30-80, the left forearm 46-53 degrees off in 19 keys). Only the
    # clips listed (flowhmr_styles.lua LEFT_BELOW -> plan two_hand_left_below), each checked by eye on the video; a haft
    # held near upright cannot take it (島津 Idle6S: the short arm reached below the right fist in 26 of 181 keys).
    # OM_TWOHAND_LEFT_BELOW=1 for any (A/B runs).
    left_below = bool(plan.get('two_hand_left_below')) or os.environ.get('OM_TWOHAND_LEFT_BELOW') == '1'
    below_flipped = 0
    # The left fist held at one place, right behind the right one toward the butt, every key (B 2026-12-16, 佐佐木's nodachi
    # attacks: the haft rule let the fist slide 60 units off the pommel and past the right fist onto the blade). Only the
    # clips listed (flowhmr_styles.lua LEFT_PIN -> plan two_hand_left_pin); off for every other.
    left_pin = bool(plan.get('two_hand_left_pin'))
    if left_pin:
        result['two_hand_left_pin'] = round(close_t, 3)
        print(f'flowhmr retarget: warning: left fist pinned {close_t:.1f} behind the right one (LEFT_PIN)')
    for k, row in enumerate(frames):
        a, b = shaft_point(row, x_right), shaft_point(row, x_right - 1.0)
        unit = max(v_len(v_sub(b, a)), 1e-6)
        axis = v_mul(v_sub(b, a), 1.0 / unit)
        rpalm = v_add(row['hand_r']['p'], q_rot(row['hand_r']['q'], palm_r))
        right_gap = max(right_gap, v_len(v_sub(rpalm, a)))

        def keep_off(t):
            return t if abs(t) >= near else (near if t >= 0 else -near)
        palm = v_add(row['hand_l']['p'], q_rot(row['hand_l']['q'], palm_l))
        t = keep_off(v_dot(v_sub(palm, a), axis) / unit)
        if src_spacing and src_used[k]:
            t = keep_off(math.copysign(src_lines[k][1] / max(src_arm, 1e-6) * arm / unit, t))
        if left_below:
            # Under the right fist: of the two shaft points as far from it, the lower one (world up is +Z; + t runs
            # toward the butt on a haft held head up).
            up_ = v_dot(axis, (0.0, 0.0, 1.0))
            want_t = -abs(t) if up_ > 0 else abs(t)
            below_sign = 1.0 if want_t >= 0 else -1.0
            if want_t != t:
                below_flipped += 1
            t = keep_off(want_t)
        if v_len(v_sub(v_add(a, v_mul(axis, t * unit)), row['upperarm_l']['p'])) > arm * 0.95:
            tc = v_dot(v_sub(row['upperarm_l']['p'], a), axis) / unit
            # Out of reach: the reachable point of the shaft nearest the wanted one, not the point nearest the
            # shoulder (長槍 session 2026-11-18: 本多 Critical's left fist came back to the chest every key, the hands
            # half as far apart as the video's and half the reach forward).
            off2 = v_dot(v_sub(row['upperarm_l']['p'], a), v_sub(row['upperarm_l']['p'], a)) - (tc * unit) ** 2
            r2 = (arm * 0.95) ** 2
            if r2 > off2:
                half = math.sqrt(r2 - off2) / unit
                t = keep_off(min(max(t, tc - half), tc + half))
            else:
                t = keep_off(tc)
        if src_reach and k < len(src_reach) and src_reach[k] > 1e-3:
            tc = v_dot(v_sub(row['upperarm_l']['p'], a), axis) / unit
            off2 = v_dot(v_sub(row['upperarm_l']['p'], a), v_sub(row['upperarm_l']['p'], a)) - (tc * unit) ** 2
            # The person's wrist distance; the shaft holds the palm, which sits about half its offset farther out along
            # the arm (本多 Attack: the palm at 0.95 arms left the wrist at 0.77-0.86; a whole offset straightened the arm).
            r2 = (min(src_reach[k], 0.97) * arm + 0.45 * v_len(palm_l)) ** 2
            if r2 > off2:
                half = math.sqrt(r2 - off2) / unit
                roots = (tc - half, tc + half)
                side = 0 if abs(roots[0] - t) <= abs(roots[1] - t) else 1
                if abs(abs(roots[0] - t) - abs(roots[1] - t)) < 1e-6:
                    # An exact tie (the step above left t on tc, half way between the two): which side wins was the last bit of
                    # the sum, so it jumped from key to key. Plan two_hand_tie_sides: {key: side} takes a recorded choice,
                    # 'inner' (new clips) the side nearer the right fist on every key (following the key before let the fist
                    # drift to the butt: 本多 Idle10 第 230 格); without it the old pick stands.
                    if tie_sides == 'inner':
                        side = min((0, 1), key=lambda i: abs(roots[i]))
                    elif tie_sides:
                        side = int(tie_sides.get(str(k), side))
                    ties[str(k)] = side
                t = keep_off(roots[side])
            else:
                t = keep_off(tc)
        if left_below and t * below_sign < 0:
            # The reach above may cross to the upper side: the fist stays under, as near as it may sit.
            t = below_sign * near
        if close or left_pin:
            t = close_t
        params.append(t)
    if ties:
        result['two_hand_tie_sides'] = ties
    smooth = []
    for k in range(len(params)):
        window = win(params, k, 6)
        smooth.append(sum(window) / len(window))
    # The left fist kept on one stretch of the shaft in front of the right one, by clip (flowhmr_styles.lua LEFT_RANGE ->
    # plan two_hand_left_range [nearest, farthest]): the video's arm puts it wherever it reaches, on a short gun out over the
    # muzzle or back past the trigger hand (雜賀 R28, B 2026-12-16).
    left_range = plan.get('two_hand_left_range')
    if left_range:
        hold_range = lambda t_: -min(max(-t_, float(left_range[0])), float(left_range[1]))
        result['two_hand_left_range_moved'] = sum(1 for t_ in smooth if abs(hold_range(t_) - t_) > 1e-6)
        smooth = [hold_range(t_) for t_ in smooth]
    misses = 0
    out = {b: ([], [], []) for b in ('upperarm_l', 'lowerarm_l', 'hand_l', 'hand_r') + (('lowerarm_r',) if share or raise_cm else ()) +
           (('upperarm_r',) if raise_cm or shoulder else ())}
    if share:
        result['two_hand_twist_unwrapped_keys'] = twist_state.get('unwrapped', 0)
        result['two_hand_bend_flipped_keys'] = twist_state.get('bend_flipped', 0)
        result['two_hand_wrist_left_deg_max'] = [round(max((w_[0] for w_ in wrist_left), default=0.0), 1),
                                                 round(max((abs(w_[1]) for w_ in wrist_left), default=0.0), 1)]
    # Which way the left fist's bar runs along the shaft: one choice for the whole clip. Choosing per frame flipped the
    # fist half a turn whenever the captured bar stood near square to the shaft (使用者 2026-11-10: idle 左手在抖).
    # The shaft's direction comes from a fixed side of the right grip, not from where the left palm sits: taken toward the
    # palm, it turned round whenever the palm slid past the right grip (t changing sign) and the fist turned half round with
    # it (本多 Hit 第 16 格、真田 BraveWarriors 第 6／16 格; 巡檢 2026-11-20). Clips whose t stays below zero are unchanged.
    def shaft_dir(row, t):
        return v_norm(v_sub(shaft_point(row, x_right), shaft_point(row, x_right - (-abs(t) if abs(t) > 1e-9 else -1.0))))
    # The vote as it always was (its shaft toward the palm), then turned into shaft_dir's fixed side so the fist keeps the
    # way it had over most of the held keys: where the palm sat past the right grip (t > 0) the old shaft ran the other
    # way. Every delivered clip keeps its fist (本多 Cast, 雜賀 Cast／SaikaCorps／Death; 巡檢 2026-11-20).
    along = 0.0
    for row, t in zip(frames, smooth):
        shaft = v_norm(v_sub(shaft_point(row, x_right), shaft_point(row, x_right - t)))
        along += v_dot(q_rot(row['hand_l']['q'], bar_l), shaft)
    bar_sign = bar_vote = 1.0 if along >= 0 else -1.0
    # two_hand_bar_sign stays the vote (the game's OmTwoHandGrip takes it and turns it the same way).
    side_held = sum(w_ * (1.0 if t <= 0 else -1.0) for w_, t in zip(weights, smooth))
    if side_held < 0:
        bar_sign = -bar_sign
    # The left fist's place on the shaft so the left WRIST stands as far
    # from the left shoulder as the person's (in arms), the palm's offset taken as the fist will actually turn; the reach
    # above sizes it with half the palm's offset, which on a 24 cm chibi arm overshoots and locks the arm straight
    # (長槍 2026-11-20: 本多 Critical 32/61 keys out of reach, elbow 175 against the video's 138). By clip
    # (flowhmr_styles.lua LEFT_WRIST_FIT -> plan two_hand_wrist_reach), OM_TWOHAND_WRIST_REACH=1 for any. Only the left
    # fist's place changes (two_hand_left_t, which the game's OmTwoHandGrip LeftT takes as it is).
    if (bool(plan.get('two_hand_wrist_reach')) or os.environ.get('OM_TWOHAND_WRIST_REACH') == '1') and source is not None:
        src_w = source_left_reach(source, len(frames), length)

        def wrist_d(row, t):
            target_ = shaft_point(row, x_right - t)
            shaft_ = shaft_dir(row, t)
            qh = q_mul(q_between(q_rot(row['hand_l']['q'], bar_l), v_mul(shaft_, bar_sign)), row['hand_l']['q'])
            return v_len(v_sub(v_sub(target_, q_rot(qh, palm_l)), row['upperarm_l']['p']))
        fixed = []
        for k, (row, t) in enumerate(zip(frames, smooth)):
            if k >= len(src_w) or src_w[k] <= 1e-3 or weights[k] <= 1e-3:
                fixed.append(t)
                continue
            goal = min(src_w[k], 0.97) * arm
            a_ = shaft_point(row, x_right)
            unit_ = max(v_len(v_sub(shaft_point(row, x_right - 1.0), a_)), 1e-6)
            ax_ = v_mul(v_sub(shaft_point(row, x_right - 1.0), a_), 1.0 / unit_)
            tc = v_dot(v_sub(row['upperarm_l']['p'], a_), ax_) / unit_
            if wrist_d(row, t) <= goal or abs(t - tc) < 1e-6:
                fixed.append(t)
                continue
            if wrist_d(row, tc) >= goal:
                nt = tc
            else:
                lo, hi = tc, t
                for _ in range(30):
                    mid = 0.5 * (lo + hi)
                    if wrist_d(row, mid) > goal:
                        hi = mid
                    else:
                        lo = mid
                nt = lo
            # keep the fist off the right one as before
            if abs(nt) < near:
                nt = near if t >= 0 else -near
            fixed.append(nt)
        smooth = [sum(win(fixed, k, 2)) / len(win(fixed, k, 2)) for k in range(len(fixed))]
        result['two_hand_wrist_reach_moved'] = sum(1 for a_, b_ in zip(fixed, params) if abs(a_ - b_) > 1e-6)
        if left_range:
            smooth = [hold_range(t_) for t_ in smooth]
    # New heroes' left wrist (styles.NEW_HERO_PROFILE -> plan two_hand_wrist_limit {bend, twist}; B 2026-12-18, 巡檢
    # showreel-workflow 10.1「手不要勉強武器去旋轉」): the fist still lies along the shaft, and per key the elbow's side (a turn
    # of the pole about the shoulder-wrist line, up to 90 degrees) and the fist's place along the shaft (up to 15 cm either
    # way) are chosen so the wrist's bend and twist against its rest pose stay within the limits, the least change first.
    # Both go to the game as LeftT / LeftPoles (OmTwoHandGrip), so the game's left arm is this one. Keys still past the
    # limits are reported (two_hand_left_wrist_over), not forced. Clips not listed keep the old fist exactly.
    lw_lim_ = plan.get('two_hand_wrist_limit')
    lw_roll = lw_twist = lw_hit_k = None
    lw_fix, lw_off, lw_state = [], [], {}
    LW_OFF_CM_, LW_HIT_OFF_CM_ = 8.0, 4.0  # 巡檢 12-19：命中前後 3 格手腕不超限優先，副手可離桿到 4 cm
    if lw_lim_:
        rest_l_ = bone_rest_local(anim, 'hand_l')
        lim_b_, lim_t_ = float(lw_lim_[0]), float(lw_lim_[1])
        LW_PRONATE_ = 90.0
        def lw_ik_(row, t, phi, base_pole, psi=0.0):
            target = shaft_point(row, x_right - t)
            shaft = shaft_dir(row, t)
            q_hand = row['hand_l']['q']
            q_hand_new = q_mul(q_axis(shaft, math.radians(psi)), q_mul(q_between(q_rot(q_hand, bar_l), v_mul(shaft, bar_sign)), q_hand))
            wrist = v_sub(target, q_rot(q_hand_new, palm_l))
            s_, e_, w_ = row['upperarm_l']['p'], row['lowerarm_l']['p'], row['hand_l']['p']
            l1, l2 = v_len(v_sub(e_, s_)), v_len(v_sub(w_, e_))
            to = v_sub(wrist, s_)
            d = min(max(v_len(to), abs(l1 - l2) * 1.001 + 1e-3), (l1 + l2) * 0.999)
            dirn = v_norm(to)
            bend = v_sub(v_sub(e_, s_), v_mul(dirn, v_dot(v_sub(e_, s_), dirn)))
            if base_pole is not None:
                pole = v_sub(base_pole, v_mul(dirn, v_dot(base_pole, dirn)))
                if v_len(pole) > 1e-3 * max(src_arm, 1.0):
                    bend = pole
            bend = v_norm(bend) if v_len(bend) > 1e-3 else (0.0, 0.0, -1.0)
            bend = q_rot(q_axis(dirn, math.radians(phi)), bend)
            along = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
            up = math.sqrt(max(0.0, l1 * l1 - along * along))
            elbow = v_add(s_, v_add(v_mul(dirn, along), v_mul(bend, up)))
            reach = v_add(s_, v_mul(dirn, d))
            r_up = q_between(v_sub(e_, s_), v_sub(elbow, s_))
            moved_wrist = v_add(elbow, q_rot(r_up, v_sub(w_, e_)))
            r_low = q_between(v_sub(moved_wrist, elbow), v_sub(reach, elbow))
            q_low = q_mul(r_low, q_mul(r_up, row['lowerarm_l']['q']))
            delta = q_mul(q_mul(q_inv(q_low), q_hand_new), q_inv(rest_l_))
            _, t_ang, _, s_ang = twist_swing(delta, v_norm(row['hand_l']['lp']))
            # The twist past the limit goes to the forearm turning about itself (as wrist_share), at most LW_PRONATE_.
            t_deg = math.degrees(t_ang)
            extra = math.copysign(min(max(0.0, abs(t_deg) - lim_t_), LW_PRONATE_), t_deg)
            lw_ik_.extra = extra
            # The forearm against the shaft (巡檢 2026-12-19, showreel-workflow 10.1: the off hand's standard): near square in a
            # natural grip.
            fa_ = v_norm(v_sub(reach, elbow))
            lw_ik_.fa = math.degrees(math.acos(max(-1.0, min(1.0, abs(v_dot(fa_, shaft)))))) if True else 90.0
            return math.degrees(s_ang), abs(t_deg) - abs(extra), bend
        step_ = 2.5 / max(scale, 1e-6)
        dts_ = [0.0] + [sg * step_ * i for i in range(1, 7) for sg in (1.0, -1.0)]
        phis_ = [0.0, 15.0, -15.0, 30.0, -30.0, 45.0, -45.0, 60.0, -60.0, 90.0, -90.0]
        # 3) the fist's roll about the shaft (the knuckles facing another way round the pole, the arm turning with it): the
        # captured roll often leaves the wrist folded back (前田 120-180 degrees) where a person's forearm would turn.
        psis_ = [float(a) for a in range(-180, 180, 15)]
        def ang_(a):
            return abs((a + 180.0) % 360.0 - 180.0)
        # 4) the fist the other way along the shaft (an underhand grip against an overhand one): the clip takes the one that
        # leaves fewer degrees past the limits; the game's OmTwoHandGrip gets it through two_hand_bar_sign.
        # The off hand's standard (巡檢 2026-12-19): the forearm 35-145 degrees off the shaft over the clip, 45-135 within 3 keys
        # of the strike; the fist's roll no more than 35 degrees a key. The old 60 / 80 against the rest pose stays a soft term
        # (a fist across a pole is 63-71 degrees off that pose standing still: 本多, 真田). Off by default (巡檢 12-19 kept 前田 on the old cost); OM_OFFHAND_ANGLE=1 for a trial.
        offhand_ = os.environ.get('OM_OFFHAND_ANGLE') == '1'
        hit_k_ = int(round(float(plan['two_hand_hit_s']) * (keys - 1) / max(length, 1e-6))) if plan.get('two_hand_hit_s') is not None else None
        def over_(k, b_, tw_):
            w_ = max(0.0, b_ - lim_b_) + max(0.0, tw_ - lim_t_)
            if not offhand_:
                return w_
            band_ = 45.0 if (hit_k_ is not None and abs(k - hit_k_) <= 3) else 55.0
            # lw_ik_.fa is the acute angle (0-90): 90 is square, the band's edge 90 - band_.
            return 3.0 * max(0.0, (90.0 - band_) - lw_ik_.fa + 2.0) + 0.1 * w_
        def lw_search_(bs):
            nonlocal bar_sign
            bar_sign = bs
            before_, after_, poles_, dt_, psi_, phi_prev, psi_prev, ex_prev = [], [], [], [], [], 0.0, None, 0.0
            for k, (row, t) in enumerate(zip(frames, smooth)):
                base_ = src_poles[k] if (src_pole and src_poles and k < len(src_poles)) else None
                b0, t0, _ = lw_ik_(row, t, 0.0, base_)
                before_.append((b0, t0))
                best = None
                for ps in psis_:
                    b_, tw_, _ = lw_ik_(row, t, 0.0, base_, ps)
                    over = over_(k, b_, tw_)
                    cost = over * 10.0 + ang_(ps) * 0.02 + (ang_(ps - psi_prev) * 0.3 if psi_prev is not None else 0.0) + abs(lw_ik_.extra - ex_prev) * 0.3
                    if offhand_ and psi_prev is not None:
                        cost += 5.0 * max(0.0, ang_(ps - psi_prev) - 25.0)
                    if best is None or cost < best[0]:
                        best = (cost, ps)
                ps_k = best[1]
                best = None
                for dt in dts_:
                    for ph in phis_:
                        for ps in (ps_k - 7.5, ps_k, ps_k + 7.5):
                            b_, tw_, _ = lw_ik_(row, t + dt, ph, base_, ps)
                            over = over_(k, b_, tw_)
                            cost = over * 10.0 + abs(dt) * scale * 0.2 + abs(ph) * 0.05 + abs(ph - phi_prev) * 0.05 + abs(lw_ik_.extra - ex_prev) * 0.3
                            if best is None or cost < best[0]:
                                best = (cost, dt, ph, ps, lw_ik_.extra)
                dt_.append(best[1]); poles_.append(best[2]); psi_.append(best[3]); phi_prev, psi_prev, ex_prev = best[2], best[3], best[4]
            return before_, after_, poles_, dt_, psi_
        bs0_ = bar_sign
        runs_ = {}
        for bs in (bs0_, -bs0_):
            r_ = lw_search_(bs)
            tot_ = 0.0
            for k, (row, t) in enumerate(zip(frames, smooth)):
                b_, tw_, _x = lw_ik_(row, t + r_[3][k], r_[2][k], src_poles[k] if (src_pole and src_poles and k < len(src_poles)) else None, r_[4][k])
                tot_ += over_(k, b_, tw_)
            runs_[bs] = (tot_, r_)
        bs_ = min(runs_, key=lambda b: runs_[b][0] - (1e-6 if b == bs0_ else 0.0))
        bar_sign = bs_
        before_, after_, poles_, dt_, psi_ = runs_[bs_][1]
        before_ = runs_[bs0_][1][0]
        after_ = []
        if bs_ != bs0_:
            bar_vote = -bar_vote
        result['two_hand_left_bar_flipped'] = bs_ != bs0_
        # Smoothed over +-2 keys so the elbow and the fist do not tick between choices.
        def sm_(seq):
            return [sum(win(seq, k, 2)) / len(win(seq, k, 2)) for k in range(len(seq))]
        # The roll unwrapped key to key before smoothing, so +175 next to -175 averages to 180, not 0.
        for k in range(1, len(psi_)):
            psi_[k] = psi_[k - 1] + ((psi_[k] - psi_[k - 1] + 180.0) % 360.0 - 180.0)
        dt_s, ph_s, ps_s = sm_(dt_), sm_(poles_), sm_(psi_)
        lw_roll = ps_s
        new_poles, lw_tw_raw = [], []
        for k, (row, t) in enumerate(zip(frames, smooth)):
            base_ = src_poles[k] if (src_pole and src_poles and k < len(src_poles)) else None
            b_, tw_, bend_ = lw_ik_(row, t + dt_s[k], ph_s[k], base_, ps_s[k])
            lw_tw_raw.append(lw_ik_.extra)
            after_.append((b_, tw_)); new_poles.append(bend_)
        smooth = [t + d for t, d in zip(smooth, dt_s)]
        src_pole, src_poles = True, new_poles
        # 5) what is still past the limits goes to the forearm (wrist_share: the twist to the forearm turning about itself,
        # the bend to it swinging at the elbow), which takes the palm off the shaft: at most LW_OFF_CM_, and within 3 keys of
        # the strike (plan two_hand_hit_s) at most LW_HIT_OFF_CM_, the rest left on the wrist and reported.
        lw_twist = True
        lw_hit_k = int(round(float(plan['two_hand_hit_s']) * (keys - 1) / max(length, 1e-6))) if plan.get('two_hand_hit_s') is not None else None
        over_ = [k for k, (b_, tw_) in enumerate(after_) if b_ > lim_b_ + 0.5 or tw_ > lim_t_ + 0.5]
        result['two_hand_left_wrist_fit'] = {
            'limit_deg': [lim_b_, lim_t_],
            'before_max_deg': [round(max(b for b, _ in before_), 1), round(max(t_ for _, t_ in before_), 1)],
            'after_max_deg': [round(max(b for b, _ in after_), 1), round(max(t_ for _, t_ in after_), 1)],
            'slide_cm_max': round(max(abs(d) for d in dt_s) * scale, 1), 'pole_turn_deg_max': round(max(abs(p) for p in ph_s), 1),
            'roll_deg_max': round(max(ang_(p) for p in ps_s), 1),
            'over_keys': over_, 'per_key_deg': [[round(b, 1), round(t_, 1)] for b, t_ in after_]}
        print(f"flowhmr retarget: left wrist fit {result['two_hand_left_wrist_fit']['before_max_deg']} -> "
              f"{result['two_hand_left_wrist_fit']['after_max_deg']}, {len(over_)} keys still over")
    left_world = []
    for k, (row, t) in enumerate(zip(frames, smooth)):
        target = shaft_point(row, x_right - t)
        shaft = shaft_dir(row, t)
        q_hand = row['hand_l']['q']
        bar = q_rot(q_hand, bar_l)
        want = v_mul(shaft, bar_sign)
        q_hand_new = q_mul(q_between(bar, want), q_hand)
        if lw_roll:
            q_hand_new = q_mul(q_axis(shaft, math.radians(lw_roll[k])), q_hand_new)
        wrist = v_sub(target, q_rot(q_hand_new, palm_l))
        s_, e_, w_ = row['upperarm_l']['p'], row['lowerarm_l']['p'], row['hand_l']['p']
        l1, l2 = v_len(v_sub(e_, s_)), v_len(v_sub(w_, e_))
        to = v_sub(wrist, s_)
        d = v_len(to)
        if d > (l1 + l2) * 0.999:
            misses += 1
        d = min(max(d, abs(l1 - l2) * 1.001 + 1e-3), (l1 + l2) * 0.999)
        dirn = v_norm(to)
        bend = v_sub(v_sub(e_, s_), v_mul(dirn, v_dot(v_sub(e_, s_), dirn)))
        if src_pole and src_poles and k < len(src_poles):
            pole = v_sub(src_poles[k], v_mul(dirn, v_dot(src_poles[k], dirn)))
            if v_len(pole) > 1e-3 * max(src_arm, 1.0):
                bend = pole
        bend = v_norm(bend) if v_len(bend) > 1e-3 else (0.0, 0.0, -1.0)
        along = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        up = math.sqrt(max(0.0, l1 * l1 - along * along))
        elbow = v_add(s_, v_add(v_mul(dirn, along), v_mul(bend, up)))
        reach = v_add(s_, v_mul(dirn, d))
        r_up = q_between(v_sub(e_, s_), v_sub(elbow, s_))
        q_up = q_mul(r_up, row['upperarm_l']['q'])
        moved_wrist = v_add(elbow, q_rot(r_up, v_sub(w_, e_)))
        r_low = q_between(v_sub(moved_wrist, elbow), v_sub(reach, elbow))
        q_low = q_mul(r_low, q_mul(r_up, row['lowerarm_l']['q']))
        if lw_twist:
            q_ik_ = q_low
            # The twist first and in full (the forearm turning about itself keeps the palm where it is), then the bend.
            bend_lim_ = WRIST_BEND_MAX_DEG
            WRIST_BEND_MAX_DEG = 179.0
            q_low, _, _, _ = wrist_share(q_hand_new, q_low, elbow, row['hand_l']['lp'], rest_l_, state=lw_state)
            WRIST_BEND_MAX_DEG = bend_lim_
            q_sh_, wp_, b_, t_ = wrist_share(q_hand_new, q_low, elbow, row['hand_l']['lp'], rest_l_, state=None)
            off_ = v_len(v_sub(wp_, v_add(elbow, q_rot(q_low, row['hand_l']['lp']))))
            cap_ = LW_HIT_OFF_CM_ if (lw_hit_k is not None and abs(k - lw_hit_k) <= 3) else LW_OFF_CM_
            if off_ > cap_:
                q_sh_ = q_slerp(q_low, q_sh_, cap_ / off_)
            q_low = q_sh_
            lw_fix.append(q_mul(q_low, q_inv(q_ik_)))
            lw_off.append(min(off_, cap_))
        left_world.append(q_hand_new)
        writes = (('upperarm_l', q_up, row['clavicle_l']['q']), ('lowerarm_l', q_low, q_up),
                  ('hand_l', q_hand_new, q_low), ('hand_r', row['hand_r']['q'], row['lowerarm_r']['q']))
        if share:
            writes += (('lowerarm_r', row['lowerarm_r']['q'], row['upperarm_r']['q']),)
        elif raise_cm:
            writes += (('lowerarm_r', row['lowerarm_r']['q'], row['upperarm_r']['q']),)
        if raise_cm or shoulder:
            writes += (('upperarm_r', row['upperarm_r']['q'], row['clavicle_r']['q']),)
        for name, world, parent in writes:
            local = q_mul(q_inv(parent), world)
            w_k = aim_weights[k] if name in ('hand_r', 'lowerarm_r', 'upperarm_r') else weights[k]
            o = original[k]
            parent0 = {'upperarm_l': o['clavicle_l']['q'], 'lowerarm_l': o['upperarm_l']['q'], 'hand_l': o['lowerarm_l']['q'],
                       'hand_r': o['lowerarm_r']['q'], 'lowerarm_r': o['upperarm_r']['q'],
                       'upperarm_r': o['clavicle_r']['q']}[name]
            pos, rot, scl = out[name]
            pos.append(unreal.Vector(*row[name]['lp']))
            rot.append((q_mul(q_inv(parent0), o[name]['q']), local, w_k))
            scl.append(unreal.Vector(*row[name]['ls']))
    # The blend of the captured and the fixed rotation goes the same way round as at the key held most firmly, with both
    # rotations followed continuously from there: the short way round swapped sides wherever the two passed half a turn
    # apart, and the bone turned half round in one key (本多 Hit, the left fist 165-173 degrees from the captured one at
    # weight 0.6-0.7; 巡檢 2026-11-20). Where the short way is that same way (every clip whose bones never pass half a turn
    # from the capture) the blend is q_slerp exactly as before.
    blend_other = 0
    dot4 = lambda p_, q_: sum(x * y for x, y in zip(p_, q_))
    for name, (pos, rot, scl) in out.items():
        n_ = len(rot)
        # Each stretch of keys between ones the grip lets go of entirely (weight 0, where both ways are the capture) on its
        # own: the capture can turn past half a turn while the hand is off (雜賀 SaikaCorps, 本多 Cast), and the way round
        # the grip comes back on is that stretch's own, as before.
        caps, fixs, sides = [None] * n_, [None] * n_, [1.0] * n_
        k0 = 0
        while k0 < n_:
            k1 = k0
            while k1 + 1 < n_ and (rot[k1][2] > 0.0) == (rot[k1 + 1][2] > 0.0):
                k1 += 1
            anchor = max(range(k0, k1 + 1), key=lambda k_: (rot[k_][2], -k_))
            caps[anchor], fixs[anchor] = rot[anchor][0], rot[anchor][1]
            for order in (range(anchor + 1, k1 + 1), range(anchor - 1, k0 - 1, -1)):
                for k_ in order:
                    j_ = k_ - 1 if k_ > anchor else k_ + 1
                    c_, f_ = rot[k_][0], rot[k_][1]
                    caps[k_] = c_ if dot4(c_, caps[j_]) >= 0 else tuple(-x for x in c_)
                    fixs[k_] = f_ if dot4(f_, fixs[j_]) >= 0 else tuple(-x for x in f_)
            side_ = 1.0 if dot4(caps[anchor], fixs[anchor]) >= 0 else -1.0
            for k_ in range(k0, k1 + 1):
                sides[k_] = side_
            k0 = k1 + 1
        chosen = []
        for k_ in range(n_):
            cap, fix, w_ = rot[k_]
            side = sides[k_]
            if w_ >= 1.0:
                chosen.append(fix)
                continue
            far = tuple(side * x for x in fixs[k_])
            if dot4(caps[k_], far) >= 0 or dot4(caps[k_], far) < -1.0 + 1e-12:
                chosen.append(q_slerp(cap, fix, w_))
                continue
            # The same way round as the anchor, which is the long way here.
            th = math.acos(max(-1.0, min(1.0, dot4(caps[k_], far))))
            sa, sb = math.sin((1 - w_) * th) / math.sin(th), math.sin(w_ * th) / math.sin(th)
            q_ = tuple(sa * x + sb * y for x, y in zip(caps[k_], far))
            nq = math.sqrt(sum(x * x for x in q_))
            chosen.append(tuple(x / nq for x in q_))
            blend_other += 1
        rot[:] = [unreal.Quat(*q_) for q_ in chosen]
    result['two_hand_blend_other_keys'] = blend_other
    if faces:
        # The faces as the right fist took them (the edge turned within the wrist above): the game's OmTwoHandGrip takes these.
        result['two_hand_edge_reach_keys'] = edge_moved[0]
        result['two_hand_edge_reach_deg_max'] = edge_moved[1]
        result['two_hand_faces'] = [[round(c, 5) for c in f_] if f_ else [0.0, 0.0, 0.0] for f_ in faces]
    ctrl.open_bracket(unreal.Text('FlowHMR two-handed grip'), False)
    for name, (pos, rot, scl) in out.items():
        assert ctrl.set_bone_track_keys(name, pos, rot, scl, False), 'could not write the track of ' + name
    ctrl.close_bracket(False)
    unreal.EditorAssetLibrary.save_loaded_asset(anim)
    # Where the left palm ended up against the shaft, measured on the written clip.
    gaps = []
    for i in range(0, keys, max(1, keys // 12)):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(anim, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        hl = unreal.AnimPoseExtensions.get_bone_pose(pose, 'hand_l', unreal.AnimPoseSpaces.WORLD)
        hr = unreal.AnimPoseExtensions.get_bone_pose(pose, 'hand_r', unreal.AnimPoseSpaces.WORLD)
        palm = v_add(tup_v(hl.translation), q_rot(tup_q(hl.rotation), palm_l))
        row = {'hand_r': {'p': tup_v(hr.translation), 'q': tup_q(hr.rotation)}}
        a, b = shaft_point(row, x_right), shaft_point(row, x_right - 1.0)
        axis = v_norm(v_sub(b, a))
        off = v_sub(palm, a)
        gaps.append(v_len(v_sub(off, v_mul(axis, v_dot(off, axis)))))
    # Left fist turn per frame (deg) after the fix, before vs after: the jitter a viewer sees on the hand.
    def turn_p95(qs):
        steps = sorted(math.degrees(2 * math.acos(min(1.0, abs(sum(a * b for a, b in zip(p, q)))))) for p, q in zip(qs, qs[1:]))
        return round(steps[int(0.95 * (len(steps) - 1))], 2) if steps else 0.0
    result['two_hand_left_turn_p95_deg'] = {'capture': turn_p95([row['hand_l']['q'] for row in frames]), 'fixed': turn_p95(left_world)}
    if looped and len(left_world) > 2:
        # The step from the last frame back to the first, against a typical step: a pop at the seam shows here.
        seam = turn_p95([left_world[-1], left_world[0]])
        result['two_hand_loop_seam_deg'] = {'left_fist': seam, 'typical_step': turn_p95(left_world)}
    # The game's OmTwoHandGrip takes the left fist's place, its bar's way along the shaft and the right hand's final line
    # as this pass chose them (LeftT, BarSign, bLinesFinal): every clip, not only with the person's spacing (長槍 session
    # 2026-11-18: 7 of 真田's 11 clips off the demo at the ends, FirstWarrior's left fist half a turn round).
    result['two_hand_left_t'] = [round(t, 5) for t in smooth]
    if lw_roll:
        result['two_hand_left_roll_deg'] = [round(a, 3) for a in lw_roll]
        result['two_hand_left_forearm_fix'] = [[round(c, 6) for c in q_] for q_ in lw_fix]
        result['two_hand_left_off_shaft_cm'] = {'max': round(max(lw_off, default=0.0), 2), 'per_key': [round(o, 2) for o in lw_off], 'hit_key': lw_hit_k}
    if left_below:
        result['two_hand_left_below_flipped'] = below_flipped
        print(f'flowhmr retarget: warning: left fist kept below the right one (LEFT_BELOW), {below_flipped} keys moved')
    result['two_hand_bar_sign'] = bar_vote
    if len(final_lines) == len(frames):
        result['two_hand_lines_final'] = [[round(c, 5) for c in d] for d in final_lines]
    if src_pole:
        result['two_hand_left_pole'] = [[round(c, 4) for c in p_] for p_ in (src_poles or [])]
    result['two_hand'] = {'frames': keys, 'out_of_reach_frames': misses, 'grip_offset_mean_cm': round(sum(smooth) / len(smooth) * scale, 1),
                          'right_palm_to_grip_max_cm': round(right_gap, 2), 'arm_cm': round(arm, 1),
                          'palm_to_shaft_max_cm': round(max(gaps), 2)}


def floor_specs_for(hero, weapon_key, drawn_key):
    # The weapon kept above the floor (plan weapon_floor, styles.WEAPON_FLOOR, B 2026-11-29): this one when its hand is
    # the span's side ('r', 'l' or 'both'), as the game draws it (the motion's own size where nothing else is drawn);
    # None otherwise. Not the motion's size as well: 伊達's pistol is drawn half as long, and the motion's one, under the
    # floor before the span, jumped 55 degrees at its first key (巡檢 2026-11-29: the game's 0.16 mesh).
    wf_ = plan.get('weapon_floor')
    spec_ = plan.get(weapon_key)
    if not wf_ or not spec_ or wf_.get('side', 'r') not in ('both', spec_['bone'][-1]):
        return None
    return [fist_spec(hero, dict(spec_, **wf_[drawn_key]) if wf_.get(drawn_key) else spec_)]


def weapon_aim(anim, spec, aim, key='weapon_aim', floor_specs=None):
    # The weapon's axis per key exactly as measured on the video (scripts/flowhmr_prop_track.py; 使用者 2026-11-17「想辦法把
    # 武器也加入動補」, docs/character_pipeline/weapon-in-mocap.md): the weapon hangs rigidly off its hand bone, so turning that
    # bone turns the weapon. Per key the hand turns by the shortest rotation taking the mounted weapon's length axis (mesh
    # X through the fist, fist_spec) onto the measured one, then (a bow) about that axis so its string side faces the
    # measured one. One hand or the other, one-handed weapons; no smoothing here (the track is filled and continuous).
    # The direction comes in the captured torso's frame (right, up, forward) and is put on the hero's own torso per key,
    # so no turn between the source and hero component spaces has to be guessed.
    # key: where the result goes; the second weapon's (openspec per-hand-weapon-mocap) is weapon_aim_2, on the other arm.
    bone = spec['bone']
    side = bone[-2:]
    parent = 'lowerarm' + side
    upper = 'upperarm' + side
    # OM_WRIST_SHARE=0 leaves the forearm as the clip has it, the wrist taking the whole turn (katana 2026-11-19 A/B:
    # 佐佐木 Attack's right elbow 84 against the video's 169 at key 30, the forearm swung by the share?).
    share = plan.get('wrist_share', True) and os.environ.get('OM_WRIST_SHARE') != '0'
    hand_rest = bone_rest_local(anim, bone) if share else None
    ctrl = anim.get_editor_property('controller')
    keys = unreal.AnimationLibrary.get_num_frames(anim) + 1
    length = anim.get_play_length()
    pitch, yaw, roll = spec['rotation_deg']
    grip_q = spec.get('grip_q') or tup_q(unreal.Rotator(roll=roll, pitch=pitch, yaw=yaw).quaternion())
    names = set(str(n) for n in unreal.AnimPoseExtensions.get_bone_names(anim_pose(anim, 0)))
    neck = 'neck_01' if 'neck_01' in names else 'Head'
    n = len(aim['torso'])
    rows = []
    for i in range(keys):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(anim, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        w = lambda b: unreal.AnimPoseExtensions.get_bone_pose(pose, b, unreal.AnimPoseSpaces.WORLD)
        loc = unreal.AnimPoseExtensions.get_bone_pose(pose, bone, unreal.AnimPoseSpaces.LOCAL)
        ploc = unreal.AnimPoseExtensions.get_bone_pose(pose, parent, unreal.AnimPoseSpaces.LOCAL)
        right = v_norm(v_sub(tup_v(w('upperarm_r').translation), tup_v(w('upperarm_l').translation)))
        up = v_sub(tup_v(w(neck).translation), tup_v(w('pelvis').translation))
        up = v_norm(v_sub(up, v_mul(right, v_dot(up, right))))
        fwd = v_cross(right, up)       # UE is left-handed: right x up is the front
        j = min(n - 1, int(round(i * (n - 1) / max(1, keys - 1))))
        t = aim['torso'][j]
        want = v_norm(v_add(v_add(v_mul(right, t[0]), v_mul(up, t[1])), v_mul(fwd, t[2])))
        face, ft = None, None
        if aim.get('face') and aim['face'][j]:
            f_ = aim['face'][j]
            ft = [round(c, 5) for c in f_]
            face = v_norm(v_add(v_add(v_mul(right, f_[0]), v_mul(up, f_[1])), v_mul(fwd, f_[2])))
        # A blade keeps its angle to the ground (flowhmr_prop_track.py heading, 佐佐木 Move 2026-11-17: the chibi torso
        # leans further forward than the person's and the torso frame put the blade 8-9 degrees low): placed in the hero's
        # level heading frame, then written back in its torso frame, which is what the game's OmWeaponAim reads.
        hd = aim.get('heading') if aim.get('kind') in ('blade', 'spear') else None
        if hd and hd[j]:
            rl = v_sub(right, v_mul((0.0, 0.0, 1.0), right[2]))
            if v_len(rl) > 1e-4:
                rl = v_norm(rl)
                zl = (0.0, 0.0, 1.0)
                fl = v_cross(rl, zl)
                h_ = hd[j]
                want = v_norm(v_add(v_add(v_mul(rl, h_[0]), v_mul(zl, h_[1])), v_mul(fl, h_[2])))
                t = [v_dot(want, right), v_dot(want, up), v_dot(want, fwd)]
                fh = aim.get('face_heading')
                if face and fh and fh[j]:
                    face = v_norm(v_add(v_add(v_mul(rl, fh[j][0]), v_mul(zl, fh[j][1])), v_mul(fl, fh[j][2])))
                    ft = [round(v_dot(face, c), 5) for c in (right, up, fwd)]
        rows.append({'q': tup_q(w(bone).rotation), 'pq': tup_q(w(parent).rotation), 'lp': tup_v(loc.translation),
                     'uq': tup_q(w(upper).rotation), 'pp': tup_v(w(parent).translation), 'plp': tup_v(ploc.translation),
                     'pls': tup_v(ploc.scale3d), 'plq': tup_q(ploc.rotation),
                     'ls': tup_v(loc.scale3d), 'want': want, 'face': face, 'torso': [round(c, 5) for c in t],
                     'face_torso': ft if face else False, 'frame': (right, up, fwd),
                     'up_p': tup_v(w(upper).translation), 'cq': tup_q(w('clavicle' + side).rotation),
                     'ulp': tup_v(unreal.AnimPoseExtensions.get_bone_pose(pose, upper, unreal.AnimPoseSpaces.LOCAL).translation),
                     'uls': tup_v(unreal.AnimPoseExtensions.get_bone_pose(pose, upper, unreal.AnimPoseSpaces.LOCAL).scale3d),
                     **({'hp': tup_v(w(bone).translation)} if floor_specs else {})})
    # Which end of the mesh is the measured tip (a bow: the upper one): one choice for the clip, the end that already
    # points that way more often (the mount's own design).
    axis = lambda q: q_rot(q, q_rot(grip_q, (1.0, 0.0, 0.0)))
    sign = 1.0 if sum(v_dot(axis(r['q']), r['want']) for r in rows) >= 0 else -1.0
    # A blade's tip is its mesh's, never a vote (佐佐木 SwallowNest 2026-11-17: the vote took the pommel for the tip in 5 of
    # 15 clips, the blade pointing down where the video's points up; the 0-180 degree picture check cannot see it).
    tip_from = 'vote'
    if spec.get('mesh') in TIP_SIGN:
        sign, tip_from = TIP_SIGN[spec['mesh']], 'mesh'
    # A bow's string side: measured on the mesh where it can be (mesh_string_side); otherwise the mesh's Z (its bend) one
    # way or the other, the way the clip's poses already lean.
    side_axis, side_from = None, None
    face_from_hand = False
    if aim.get('kind') == 'blade':
        # A katana's edge (使用者 2026-11-17「記住武士刀是有正面反面的」): its mesh's edge side (EDGE_AXIS). A blade mesh
        # not in that table keeps its roll: a vote could put the back where the edge is for a whole clip.
        # A clip whose edge is left to the hand (styles.FACE_FROM_HAND -> aim face_from_hand, B 2026-11-28, 巡檢; 伊達): the
        # mesh's edge side all the same, its target the hand's own edge (below, after the axis-only turn).
        face_from_hand = bool(aim.get('face_from_hand')) and spec.get('mesh') in EDGE_AXIS
        side_axis = EDGE_AXIS.get(spec.get('mesh')) if (any(r['face'] for r in rows) or face_from_hand) else None
        side_from = 'mesh' if side_axis else None
        if not side_axis:
            for r in rows:
                r['face'], r['face_torso'] = None, False
    elif any(r['face'] for r in rows) and aim.get('method') == 'weapon6d' and aim.get('side_axis'):
        # The whole pose fitted with the mesh (flowhmr_weapon6d.py, styles.WEAPON6D; weapon-in-mocap.md 2.7, 巡檢
        # 2026-11-30): the face is the fitted mesh's own side, so that side, not one read off the mesh's shape or voted.
        side_axis = tuple(float(c) for c in aim['side_axis'])
        side_from = 'weapon6d'
    elif any(r['face'] for r in rows):
        side_axis = mesh_string_side(spec)
        side_from = 'mesh'
        if side_axis is None:
            sz = sum(v_dot(q_rot(r['q'], q_rot(grip_q, (0.0, 0.0, 1.0))), r['face']) for r in rows if r['face'])
            side_axis, side_from = (0.0, 0.0, 1.0 if sz >= 0 else -1.0), 'vote'
    pos, rot, scl, turns, lines = [], [], [], [], []
    fpos, frot, fscl, wrist, face_shift = [], [], [], [], {}
    twist_state = {}
    need_rows_, need_local_rows_ = [], []
    # The upper arm keeps the elbow where it was (the game's OmWeaponAim the same).
    keep_arm = bool(share)
    # Before the share, the arm round the shoulder-wrist line (wrist_swivel; the game's OmWeaponAim bWristSwivel): by hero
    # (flowhmr_styles.lua WRIST_SWIVEL -> plan wrist_swivel), OM_WRIST_SWIVEL=1 for any. katana 2026-11-19 A/B: 佐佐木
    # Attack's right elbow 169 -> 84 degrees (video 169) with the share swinging the forearm, 157 without it.
    swivel = keep_arm and (bool(plan.get('wrist_swivel')) or os.environ.get('OM_WRIST_SWIVEL') == '1')
    # The wrist's extra bend: 'elbow' (default) or 'split50' (half at the elbow, half with the arm at the shoulder), by clip.
    aim_arm = os.environ.get('OM_AIM_ARM') or plan.get('aim_arm') or 'elbow'
    assert aim_arm in ('elbow', 'split50'), 'aim_arm must be elbow or split50: ' + str(aim_arm)
    upos, urot, uscl = [], [], []

    def wrist_need(q_, r_):
        # The wrist's bend and twist (degrees) from its rest to Q_ on the clip's own forearm, before any sharing.
        d_ = q_mul(q_mul(q_inv(r_['pq']), q_), q_inv(hand_rest))
        _, t_, _, s_ = twist_swing(d_, v_norm(r_['lp']))
        return round(math.degrees(s_), 1), round(math.degrees(t_), 1)

    # 使用者 2026-11-18「武器的動補要平滑一點 現在一直在抖很怪」. 1) The axis: smoothed in time (smooth_dirs), at most
    # SMOOTH_CAP_DEG off the measurement; the torso coordinates the game reads follow it.
    loop_ = bool(plan.get('loop'))
    # The wrist's limits by clip (plan wrist_limit {bend, twist} degrees, flowhmr_clip.lua from styles.WRIST_LIMIT; B 2026-12-01,
    # 使用者「手腕看起來像折斷」: 伊達's wrist kept straight, the forearm turning about itself and the arm taking the rest).
    # The defaults (70 / 90) for every clip not listed; written into the result for omfue OmWeaponAim to use the same.
    global WRIST_BEND_MAX_DEG, WRIST_TWIST_MAX_DEG
    wl_ = plan.get('wrist_limit')
    if wl_:
        WRIST_BEND_MAX_DEG, WRIST_TWIST_MAX_DEG = float(wl_[0]), float(wl_[1])
    raw_want = [r['want'] for r in rows]
    for r, w_ in zip(rows, smooth_dirs_passes(raw_want, loop_, plan.get('smooth_passes'))):
        r['want'] = w_
        r['torso'] = [round(v_dot(w_, c), 5) for c in r['frame']]
    smooth_dev = [math.degrees(math.acos(max(-1.0, min(1.0, v_dot(v_norm(a_), r['want']))))) for a_, r in zip(raw_want, rows)]
    # A borrowed second weapon held to its forearm (styles.OFFHAND_AIM_FOLLOW_ARM -> the aim's follow_forearm, the donor's
    # captured forearm in the torso's frame at the frame OFFHAND_AIM_FROM takes; B 2026-11-29, 巡檢: 伊達 Critical3A's pistol
    # kept in the torso's frame turned 7 to 32 degrees off the forearm against IdleK2's 19): per key the donor's weapon
    # direction carried by the least rotation from the donor's forearm to this key's game forearm, so the turn between
    # weapon and forearm stays the donor's. The torso coordinates the game reads follow. Off by default.
    if key == 'weapon_aim_2' and aim.get('follow_forearm'):
        dff_ = aim['follow_forearm']
        turn_ = []
        for i_, r_ in enumerate(rows):
            rt_, ut_, ft_ = r_['frame']
            dg_ = aim['torso'][min(len(aim['torso']) - 1, int(round(i_ * (len(aim['torso']) - 1) / max(1, len(rows) - 1))))]
            gw_ = v_norm(v_add(v_add(v_mul(rt_, dg_[0]), v_mul(ut_, dg_[1])), v_mul(ft_, dg_[2])))
            fw_ = v_norm(v_add(v_add(v_mul(rt_, dff_[0]), v_mul(ut_, dff_[1])), v_mul(ft_, dff_[2])))
            fa_ = v_norm(q_rot(r_['pq'], v_norm(r_['lp'])))
            w_ = v_norm(q_rot(q_between(fw_, fa_), gw_))
            turn_.append(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(r_['want'], w_))))))
            r_['want'] = w_
            r_['torso'] = [round(v_dot(w_, c_), 5) for c_ in r_['frame']]
        result.setdefault('offhand_aim_follow_arm', {})[key] = {'keys': len(rows), 'turn_max_deg': round(max(turn_), 2) if turn_ else 0.0}
    # The second weapon held to its forearm over the bake's start blend and end settle (styles.OFFHAND_START_FOLLOW /
    # OFFHAND_SETTLE_FOLLOW -> plan offhand_start_follow / offhand_settle_follow, the spans in clip keys; B 2026-11-29,
    # 巡檢, A jb28: 伊達 GunAttack2G3F's body eased in from the idle's arm held out while the pistol already took the clip's
    # own first pose, the muzzle down, 59-71 degrees off the forearm and then flipped level; GunDashKW's settle drew the
    # arm back to the idle with the pistol still on the video's, 14.8 degrees off): inside a span the axis keeps the turn
    # from the forearm it has on the first key outside it, carried by the least rotation from that key's forearm to this
    # key's. The torso coordinates the game reads follow. Off by default.
    if key == 'weapon_aim_2' and (plan.get('offhand_start_follow') or plan.get('offhand_settle_follow')):
        fa_ = [v_norm(q_rot(r['pq'], v_norm(r['lp']))) for r in rows]
        nr_ = len(rows)
        osf_ = int(plan.get('offhand_start_follow') or 0)
        oss_ = int(plan.get('offhand_settle_follow') or 0)
        spans_ = []
        if 0 < osf_ < nr_:
            spans_.append((range(osf_), osf_))
        if 0 < oss_ < nr_ - osf_:
            spans_.append((range(nr_ - oss_, nr_), nr_ - oss_ - 1))
        for span_, at_ in spans_:
            for i_ in span_:
                w_ = v_norm(q_rot(q_between(fa_[at_], fa_[i_]), rows[at_]['want']))
                rows[i_]['want'] = w_
                rows[i_]['torso'] = [round(v_dot(w_, c_), 5) for c_ in rows[i_]['frame']]
        result.setdefault('offhand_follow', {})[key] = {'start_keys': osf_, 'settle_keys': oss_}
    # The weapon kept above the floor over a span (styles.WEAPON_FLOOR -> plan weapon_floor, B 2026-11-29, 巡檢: 伊達 DeathKW
    # lying, the sword under the floor): on those keys both ends of the weapon (the motion's mesh and the drawn one, each
    # from the grip along its length) at least CM above the floor (component z 0). The axis keeps its heading and only its
    # rise changes, by the least that does it; the bake already lifted the hand (--hand-floor). Where the grip itself is too
    # low for any direction the axis goes level. The torso coordinates the game reads follow.
    # The loop seam spread (styles.SEAM_SMOOTH -> plan seam_smooth {weapon_aim=N, weapon_aim_2=N}; B 2026-11-29, 巡檢: 伊達 RunKW's
    # blade turned 6.37 degrees from the last key to the first against 1.11 a key, Idle10K 5.35 against 0.13): the turn G from
    # the last key's axis to the first's is split in half, the last N keys turned toward the first by up to half of it and the
    # first N back toward the last by up to the other half, both eased in (smoothstep), so the two ends meet. The torso
    # coordinates the game reads follow. Off by default.
    sk_ = int(((plan.get('seam_smooth') or {}).get(key)) or 0)
    if sk_ > 0 and len(rows) > 2 * sk_ + 2:
        nr_ = len(rows)
        a_, b_ = rows[-1]['want'], rows[0]['want']
        gap_ = math.degrees(math.acos(max(-1.0, min(1.0, v_dot(v_norm(a_), v_norm(b_))))))
        ax_ = v_cross(a_, b_)
        if gap_ > 1e-3 and v_len(ax_) > 1e-9:
            ss_ = lambda x_: x_ * x_ * (3.0 - 2.0 * x_)
            for i_ in list(range(nr_ - sk_, nr_)) + list(range(sk_)):
                w_ = 0.5 * ss_((i_ - (nr_ - 1 - sk_)) / sk_) if i_ >= nr_ - sk_ else -0.5 * ss_((sk_ - i_) / sk_)
                v_ = v_norm(q_rot(q_axis(ax_, math.radians(gap_ * w_)), rows[i_]['want']))
                rows[i_]['want'] = v_
                rows[i_]['torso'] = [round(v_dot(v_, c_), 5) for c_ in rows[i_]['frame']]
        after_ = math.degrees(math.acos(max(-1.0, min(1.0, v_dot(v_norm(rows[-1]['want']), v_norm(rows[0]['want']))))))
        result.setdefault('seam_smooth', {})[key] = {'keys': sk_, 'gap_deg': round(gap_, 2), 'after_deg': round(after_, 2)}
    # A gun's shot kick in 3D (styles.RECOIL_CLIP -> the aim's recoil, degrees per row from flowhmr_prop_track.py recoil_deg;
    # B 2026-11-29, 巡檢: 伊達 GunDashKW's 16-degree kick laid on the picture's heading came out 2.5 degrees in 3D): per key
    # the axis turned about the torso's right by that many degrees, the way that lifts the muzzle. The hand bone follows the
    # barrel below, so the fist stays on the grip. The torso coordinates the game reads follow. Off for any clip not listed.
    if aim.get('recoil'):
        rc_ = aim['recoil']
        nrc_ = len(rc_)
        peak_ = []
        for i_, r_ in enumerate(rows):
            d_ = float(rc_[min(nrc_ - 1, int(round(i_ * (nrc_ - 1) / max(1, len(rows) - 1))))])
            if abs(d_) < 1e-6:
                continue
            rt_, ut_, ft_ = r_['frame']
            w0_ = r_['want']
            # The sign that raises the muzzle: a small test turn about the right axis must add to the up component.
            sg_ = 1.0 if v_dot(q_rot(q_axis(rt_, math.radians(1.0)), w0_), ut_) >= v_dot(w0_, ut_) else -1.0
            w_ = v_norm(q_rot(q_axis(rt_, sg_ * math.radians(d_)), w0_))
            r_['want'] = w_
            r_['torso'] = [round(v_dot(w_, c_), 5) for c_ in r_['frame']]
            peak_.append((round(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(w0_, w_))))), 2), i_))
        result.setdefault('recoil_3d', {})[key] = {'keys': len(peak_), 'max_turn_deg': max(peak_)[0] if peak_ else 0.0,
                                                   'max_key': max(peak_)[1] if peak_ else None}
    # The second weapon toward or away from the camera as the game's forearm (styles.GUN_DEPTH_GAME_ARM -> the aim's view,
    # flowhmr_prop_track.py --emit-view; B 2026-11-29, 巡檢: 伊達 AttackKW2's game forearm reached 20 degrees further toward
    # the camera than FlowHMR's, which GUN_FOLLOW_ARM leaned the gun by, 11.7 degrees off): per key the axis keeps its
    # direction across the picture (square to the view ray through the wrist) and takes the forearm's component along that
    # ray. The torso coordinates the game reads follow. Off by default.
    if key == 'weapon_aim_2' and aim.get('view'):
        # The depth from the palm (the hand bone and the grip) in place of the forearm (styles.GUN_DEPTH_PALM -> plan
        # gun_depth_palm; B 2026-12-01, 巡檢, weapon-in-mocap.md 第十三段第 3 項: 伊達 IdleKY's gun 17.5 degrees off).
        palm_ = bool(plan.get('gun_depth_palm'))
        vw_ = aim['view']
        nv_ = len(vw_)
        turn_ = []
        for i_, r_ in enumerate(rows):
            vt_ = vw_[min(nv_ - 1, int(round(i_ * (nv_ - 1) / max(1, len(rows) - 1))))]
            rt_, ut_, ft_ = r_['frame']
            v_ = v_norm(v_add(v_add(v_mul(rt_, vt_[0]), v_mul(ut_, vt_[1])), v_mul(ft_, vt_[2])))
            fa_ = v_norm(q_rot(r_['pq'], v_norm(r_['lp'])))
            if palm_:
                fa_ = v_norm(v_mul(axis(r_['q']), sign))
            w0_ = r_['want']
            p_ = v_sub(w0_, v_mul(v_, v_dot(w0_, v_)))
            if v_len(p_) < 1e-6:
                continue
            s_ = max(-1.0, min(1.0, v_dot(fa_, v_)))
            w_ = v_norm(v_add(v_mul(v_norm(p_), math.sqrt(max(0.0, 1.0 - s_ * s_))), v_mul(v_, s_)))
            turn_.append(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(w0_, w_))))))
            r_['want'] = w_
            r_['torso'] = [round(v_dot(w_, c_), 5) for c_ in r_['frame']]
        result.setdefault('gun_depth_game_arm', {})[key] = {'keys': len(turn_), 'turn_max_deg': round(max(turn_), 2) if turn_ else 0.0,
                                                            'from': 'palm' if palm_ else 'forearm'}
    floor_report = None
    if floor_specs:
        wf_ = plan['weapon_floor']
        c_ = float(wf_.get('floor', 0.0)) + float(wf_['cm'])
        ends_ = []
        for fs_ in floor_specs:
            # Each end as the diag records it (flowhmr_diag_capture.py armed): the mesh point (x, 0, center_z) through the
            # grip's scale, turn and offset on the hand; with its reach along the weapon's axis.
            box_ = weapon_mesh(fs_).get_bounding_box()
            sc_ = fs_.get('scale_xyz') or (fs_['scale'],) * 3
            pr_, py_, prl_ = fs_['rotation_deg']
            gq_ = fs_.get('grip_q') or tup_q(unreal.Rotator(roll=prl_, pitch=pr_, yaw=py_).quaternion())
            cz_ = float(fs_.get('center_z') or 0.0) * sc_[2]
            for x_ in (box_.min.x, box_.max.x):
                ends_.append((v_add(q_rot(gq_, (x_ * sc_[0], 0.0, cz_)), tuple(fs_['translation_cm'])),
                              v_dot(q_rot(gq_, (x_ * sc_[0], 0.0, 0.0)), q_rot(grip_q, (1.0, 0.0, 0.0)))))
        floor_report = {'from': wf_['from'], 'to': wf_['to'], 'cm': wf_['cm'], 'raised_deg': {}, 'short_cm': {}, 'low_cm': {}}

        def bounds_(r_, want_):
            # The hand as the aim turns it onto WANT_ (its axis-only turn); each end's height there, and the rise of the
            # axis that keeps it at the floor line (its reach along the axis, linearised; solved again until it settles).
            q_ = q_mul(q_between(v_mul(axis(r_['q']), sign), want_), r_['q'])
            lo_, hi_, low_ = -1.0, 1.0, None
            for off_, along_ in ends_:
                z_ = v_add(r_['hp'], q_rot(q_, off_))[2]
                coef_ = sign * along_
                low_ = z_ if low_ is None else min(low_, z_)
                if abs(coef_) < 1e-6:
                    continue
                b_ = want_[2] + (c_ - z_) / coef_
                if coef_ > 0:
                    lo_ = max(lo_, b_)
                else:
                    hi_ = min(hi_, b_)
            return lo_, hi_, low_
        for k_, r_ in enumerate(rows):
            if not (wf_['from'] <= length * k_ / max(1, keys - 1) <= wf_['to']):
                continue
            was_ = r_['want']
            new_ = was_
            h_ = (was_[0], was_[1], 0.0)
            if v_len(h_) < 1e-6:
                h_ = (r_['frame'][2][0], r_['frame'][2][1], 0.0)
            h_ = v_norm(h_)
            short_ = None
            # The grip moves as the hand turns: solved again on the turned hand until it settles.
            for _ in range(4):
                lo_, hi_, low_ = bounds_(r_, new_)
                wz_ = new_[2]
                if lo_ <= wz_ <= hi_:
                    break
                nz_ = max(-0.999, min(0.999, min(max(wz_, lo_), hi_) if lo_ <= hi_ else 0.0))
                short_ = round(c_ - low_, 1) if lo_ > hi_ else None
                new_ = v_norm(v_add(v_mul(h_, math.sqrt(1.0 - nz_ * nz_)), (0.0, 0.0, nz_)))
            # The weapon's lowest end on the floor's key as written (flowhmr_weapon_check.py reads it: the diag hangs the
            # motion's size, not the drawn one).
            floor_report['low_cm'][str(k_)] = round(bounds_(r_, new_)[2] - float(wf_.get('floor', 0.0)), 2)
            if new_ is was_:
                continue
            floor_report['raised_deg'][str(k_)] = round(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(new_, was_))))), 1)
            if short_ is not None:
                floor_report['short_cm'][str(k_)] = short_
            r_['want'] = new_
            r_['torso'] = [round(v_dot(new_, c), 5) for c in r_['frame']]
    q_ax = [q_mul(q_between(v_mul(axis(r['q']), sign), r['want']), r['q']) for r in rows]
    # The edge the hand already shows where the video's was not measured (face_from_hand): FlowHMR's own turn of the hand
    # about the blade, made square to the axis; the smoothing and the wrist-aware path below then run on it as on a
    # measured edge (伊達 CriticalKW without it: the hand's own roll shook 26.6 degrees a frame, key 26), and the game's
    # OmWeaponAim follows the face written out. A key with a measured edge (painted bands) keeps it.
    if face_from_hand and side_axis:
        side_h_ = q_rot(grip_q, side_axis)
        for k_, r_ in enumerate(rows):
            if r_['face']:
                continue
            a_ = r_['want']
            c_ = q_rot(q_ax[k_], side_h_)
            c_ = v_sub(c_, v_mul(a_, v_dot(c_, a_)))
            if v_len(c_) > 1e-6:
                r_['face'] = v_norm(c_)
                r_['face_torso'] = [round(v_dot(r_['face'], c), 5) for c in r_['frame']]
    # 2) The roll about the axis (a katana's edge, a bow's string side), from the hand's axis-only turn. Chosen for the
    # whole clip at once rather than key by key (佐佐木 Attack 2026-11-18: the edge jumped 45-127 degrees between keys):
    # near the measured side, little change from key to key, and never a roll the wrist cannot take (WRIST_MOVE_MAX,
    # 佐佐木 SwallowNest), then smoothed like the axis where the wrist still allows it.
    roll = [0.0] * keys
    roll_face = [None] * keys
    roll_seam_closed = None
    side_off = []
    if side_axis and any(r['face'] for r in rows):
        # face_from_hand: the hand's own edge turns with the hand, not flipping like an edge read off the tip's speed; the
        # filter below took 伊達 CriticalKW's 160-degree turn at the end (keys 44-60) for flips and held it back, the wrist
        # bent 160 degrees to that. The path below still smooths it.
        # The mesh fit's edge (weapon6d) is the fitted pose's own, smoothed in the fit and never flipping: not filtered again.
        if spec.get('mesh') in EDGE_AXIS and not face_from_hand and aim.get('method') != 'weapon6d':
            # A katana's measured edge, filtered like two_hand_fix's (smooth_faces) before the roll is read off it: the
            # edge read off the tip's speed flips where a cut turns (katana 2026-11-18, 佐佐木 Critical3 126 degrees in
            # one key, Hit, SwallowNest).
            fs = smooth_faces([r['face'] for r in rows], [r['want'] for r in rows], loop_)
            for r, f_ in zip(rows, fs):
                r['face'] = f_
        side_w = q_rot(grip_q, side_axis)
        for k, r in enumerate(rows):
            if not r['face']:
                continue
            a_ = r['want']
            cur = q_rot(q_ax[k], side_w)
            cur = v_sub(cur, v_mul(a_, v_dot(cur, a_)))
            tgt = v_sub(r['face'], v_mul(a_, v_dot(r['face'], a_)))
            if v_len(cur) > 1e-4 and v_len(tgt) > 1e-4:
                cur, tgt = v_norm(cur), v_norm(tgt)
                roll_face[k] = math.degrees(math.atan2(v_dot(v_cross(cur, tgt), a_), v_dot(cur, tgt)))
        rolled = lambda k, deg: q_mul(q_axis(rows[k]['want'], math.radians(deg)), q_ax[k])
        # The path and the smoothing below run on the edge's own angle about the axis against a reference carried along
        # it (parallel transport), not on the roll from the hand's axis-only turn: that turn is the shortest one onto the
        # axis, and where the hand has to turn nearly 180 degrees it swaps sides from key to key, so a smooth roll on it
        # was a jumping edge (katana 2026-11-18, 佐佐木 Hit, SwallowNest, Critical3: 60-130 degree steps). side_off[k] is the
        # axis-only turn's side on that reference; roll = angle - side_off.
        side_off, ref = [], None
        # The reference carried to each key's axis by the least rotation from the last key's (parallel transport, as
        # flowhmr_weapon_check.py roll_jitter reads the game's edge) for the clips listed (styles.ROLL_TRANSPORT -> plan
        # roll_transport; B 2026-11-29, 巡檢: 伊達 GunDashKW's dash squeezed 3.5x swings the axis tens of degrees a key,
        # and projecting the reference onto the new axis turned it with the swing: a smooth roll on it was an edge that
        # spun 87 degrees in a key on screen, roll jerk 103 against 20; carried, 9.5). Off by default (projection, as before).
        _transport, _prev_a = bool(plan.get('roll_transport')), None
        for k, r in enumerate(rows):
            a_ = v_norm(r['want'])
            cur = q_rot(q_ax[k], side_w)
            if ref is None:
                ref = v_sub(cur, v_mul(a_, v_dot(cur, a_)))
            elif _transport and _prev_a is not None:
                ref = q_rot(q_between(_prev_a, a_), ref)
            _prev_a = a_
            ref = v_sub(ref, v_mul(a_, v_dot(ref, a_)))
            ref = v_norm(ref) if v_len(ref) > 1e-6 else v_norm(v_cross(a_, (0.0, 0.0, 1.0)))
            cur = v_sub(cur, v_mul(a_, v_dot(cur, a_)))
            side_off.append(math.degrees(math.atan2(v_dot(v_cross(ref, cur), a_), v_dot(ref, cur))) if v_len(cur) > 1e-6 else (side_off[-1] if side_off else 0.0))
        roll_face = [None if x is None else x + side_off[k] for k, x in enumerate(roll_face)]
        if _transport:
            result.setdefault('roll_transport', []).append(key)
        if share:
            def moved(k, deg):
                r = rows[k]
                was = v_add(r['pp'], q_rot(r['pq'], r['lp']))
                return v_len(v_sub(wrist_share(rolled(k, deg - side_off[k]), r['pq'], r['pp'], r['lp'], hand_rest)[1], was))
            cands = [15.0 * c - 180.0 for c in range(24)]
            dd = lambda x, y: abs((x - y + 180.0) % 360.0 - 180.0)
            unary = []
            for k in range(keys):
                lim = WRIST_MOVE_MAX * v_len(rows[k]['lp'])
                row_ = []
                for c in cands:
                    m_ = moved(k, c)
                    # Soft (katana 2026-11-18, 佐佐木 Hit, SwallowNest: a hard wall made the path hop between the rolls
                    # the wrist allows, 50-70 degrees a key): 50% past the limit costs as much as 90 degrees off.
                    cost = WRIST_SOFT * max(0.0, m_ / max(lim, 1e-6) - 1.0)
                    if roll_face[k] is not None:
                        cost += dd(c, roll_face[k]) / 30.0
                    row_.append(cost)
                unary.append(row_)
            # Viterbi: a 15-degree step between keys costs as much as 30 degrees off the measured side.
            acc = list(unary[0])
            back = []
            for k in range(1, keys):
                nxt, bk = [], []
                for j, c in enumerate(cands):
                    best_i = min(range(len(cands)), key=lambda i: acc[i] + dd(cands[i], c) / 15.0)
                    nxt.append(acc[best_i] + dd(cands[best_i], c) / 15.0 + unary[k][j])
                    bk.append(best_i)
                acc = nxt
                back.append(bk)
            j = min(range(len(cands)), key=lambda i: acc[i])
            path = [j]
            for bk in reversed(back):
                j = bk[j]
                path.append(j)
            path.reverse()
            chosen = [cands[j] for j in path]
            # The measured roll itself wherever the wrist takes it; the clip-wide choice (15-degree steps) only where it
            # does not (玉子 2026-11-18: the steps alone left the bow's string side 5-31 degrees off), then smoothed.
            # Where the wrist cannot take a value, the feasible roll nearest to it on the arc back to the clip-wide choice
            # (玉子 Attack 2026-11-18: falling back to the 15-degree step outright twisted the bow 10-19 degrees a key
            # at the clip's end).
            def nearest_ok(k, want, fallback, slack=1.0):
                lim = slack * WRIST_MOVE_MAX * v_len(rows[k]['lp'])
                if moved(k, want) <= lim:
                    return want
                span = (want - fallback + 180.0) % 360.0 - 180.0
                # The fallback past the limit too: nothing on the arc keeps the wrist, so the wanted roll stands
                # (katana 2026-11-18, 佐佐木 Death 64-68, Critical2 26-30: returning the 15-degree step stair-stepped
                # the edge 15-30 degrees a key where the measured edge turned 2-17 degrees a key).
                if moved(k, fallback) > lim:
                    return want
                lo, hi = 0.0, 1.0
                for _ in range(12):
                    mid = 0.5 * (lo + hi)
                    if moved(k, fallback + mid * span) <= lim:
                        lo = mid
                    else:
                        hi = mid
                return fallback + lo * span
            # The measured roll only where it stays near the clip-wide path: a cut's edge read off the tip's speed flips
            # 150-200 degrees in two or three keys where the swing turns (佐佐木 Attack 2026-11-18, katana session), and
            # the path above already declined to follow it.
            # Faded rather than cut at the gate (a hard switch stepped the edge exactly 15-45 degrees a key, 佐佐木 2026-11-18):
            # all of the measurement within ROLL_GATE_DEG of the path, none past twice that.
            target = []
            for k in range(keys):
                f_ = roll_face[k]
                if f_ is None:
                    target.append(chosen[k])
                    continue
                w_ = min(1.0, max(0.0, (2.0 * ROLL_GATE_DEG - dd(f_, chosen[k])) / ROLL_GATE_DEG))
                blend = chosen[k] + w_ * ((f_ - chosen[k] + 180.0) % 360.0 - 180.0)
                target.append(nearest_ok(k, blend, chosen[k]))
            # Unwrapped against the clip-wide path so a measured value and a chosen one never meet 360 degrees apart.
            for k in range(keys):
                target[k] = chosen[k] + ((target[k] - chosen[k] + 180.0) % 360.0 - 180.0)
            sm = smooth_angles_deg(target, loop_)
            # The smoothed roll wherever the wrist moves at most twice the limit: holding the limit exactly key by key
            # brought the hops back.
            for k in range(keys):
                roll[k] = nearest_ok(k, sm[k], target[k], WRIST_SLACK)
        else:
            filled = [x if x is not None else side_off[k] for k, x in enumerate(roll_face)]
            roll = smooth_angles_deg(filled, loop_)
        # Back to the roll from the hand's axis-only turn.
        roll = [x - side_off[k] for k, x in enumerate(roll)]
        # A loop's roll met at its seam on the carried reference, but that reference comes round the loop turned (its
        # holonomy), so the weapon's side opened again at the seam (B 2026-11-27, 玉子 Idle4T with --bow-face-bend: 3.8 deg
        # in one key, 4.11 on the check, every other key 0.1). By clip (styles.ROLL_SEAM_CLOSE): the side's own turn about
        # the axis across the seam, past the keys' own step on either side of it, spread over the last keys, at most
        # ROLL_SEAM_SPREAD_DEG a key on average. Measured on the weapon as shown, not on the roll from the hand: a clip
        # whose body does not loop (玉子 Idle6T, both ends pinned to one picture, no --loop blend) turns the hand at the
        # seam, and a roll closed on the hand left the bow 5.55 deg there (B 2026-11-28).
        # 'pinned' (styles.ROLL_SEAM_CLOSE, B 2026-11-30, 巡檢: 伊達 Idle6KY, its body pinned to IdleK2's pose at both ends by
        # --start-blend / --settle, no --loop): closed the same though the bake is no loop; true keeps it to loops.
        if (loop_ or plan.get('roll_seam_close') == 'pinned') and plan.get('roll_seam_close') and keys >= 8:
            def side_turn(i, j):
                a_ = v_norm(rows[j]['want'])
                fi, fj = q_rot(rolled(i, roll[i]), side_w), q_rot(rolled(j, roll[j]), side_w)
                fi, fj = v_sub(fi, v_mul(a_, v_dot(fi, a_))), v_sub(fj, v_mul(a_, v_dot(fj, a_)))
                return math.degrees(math.atan2(v_dot(v_cross(fi, fj), a_), v_dot(fi, fj)))
            gap = side_turn(keys - 1, 0) - 0.5 * (side_turn(0, 1) + side_turn(keys - 2, keys - 1))
            if abs(gap) > 0.2:
                m = min(max(8, int(math.ceil(abs(gap) / ROLL_SEAM_SPREAD_DEG))), max(1, keys // 3))
                for i in range(m):
                    t = (i + 1) / float(m + 1)
                    roll[keys - m + i] += gap * t * t * (3.0 - 2.0 * t)
                roll_seam_closed = [round(gap, 2), m]
        roll_face = [None if x is None else x - side_off[k] for k, x in enumerate(roll_face)]
        for k, r in enumerate(rows):
            if roll_face[k] is not None:
                off = abs((roll[k] - roll_face[k] + 180.0) % 360.0 - 180.0)
                if off >= 1.0:
                    face_shift[str(k)] = round(off)
            # What the hand shows, every key: the game's OmWeaponAim and the side check below follow it.
            f_ = q_rot(rolled(k, roll[k]), side_w)
            a_ = r['want']
            f_ = v_norm(v_sub(f_, v_mul(a_, v_dot(f_, a_))))
            r['face'] = f_
            r['face_torso'] = [round(v_dot(f_, c), 5) for c in r['frame']]
    hand_q = [q_mul(q_axis(r['want'], math.radians(roll[k_])), q_ax[k_]) if roll[k_] else q_ax[k_] for k_, r in enumerate(rows)]
    # The wrist's bend past a soft limit given back to the arm, for a mesh-fitted weapon (plan weapon6d_release [knee, cap]
    # degrees, flowhmr_clip.lua from styles.WEAPON6D release; B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第十二段): the hand's
    # swing off its rest on the clip's forearm eased from the knee toward the cap (b' = cap - (cap - knee) exp(-(b - knee) /
    # (cap - knee))). The amount taken back is the most of the five keys around, smoothed (Gaussian, 1.5 keys) and never less
    # than the bend past the cap; the hand turns back toward its rest by it and the weapon goes with the hand (its axis, edge,
    # torso line). Keys under the knee keep the fit. The fit put 伊達's hand 86-118 degrees off; with the grip turned
    # (moba_tripo_hero_visuals.lua grip_turn) and this the wrist asks a median 13 and none over 70.
    rel_ = plan.get('weapon6d_release') if aim.get('method') == 'weapon6d' else None
    if rel_ and share:
        knee_, cap_ = float(rel_[0]), float(rel_[1])
        bend_, sw_ = [], []
        for k_, r in enumerate(rows):
            d_ = q_mul(q_mul(q_inv(r['pq']), hand_q[k_]), q_inv(hand_rest))
            tw_, _, sax_, sang_ = twist_swing(d_, v_norm(r['lp']))
            bend_.append(math.degrees(sang_)); sw_.append((tw_, sax_, sang_))
        soft_ = [b_ if b_ <= knee_ else cap_ - (cap_ - knee_) * math.exp(-(b_ - knee_) / (cap_ - knee_)) for b_ in bend_]
        dl_ = [b_ - s_ for b_, s_ in zip(bend_, soft_)]
        nk_ = len(dl_)
        idx_ = (lambda i: i % nk_) if loop_ else (lambda i: min(nk_ - 1, max(0, i)))
        mx_ = [max(dl_[idx_(i + j)] for j in range(-2, 3)) for i in range(nk_)]
        ker_ = [math.exp(-0.5 * (j / 1.5) ** 2) for j in range(-4, 5)]
        sm_ = [sum(w_ * mx_[idx_(i + j - 4)] for j, w_ in enumerate(ker_)) / sum(ker_) for i in range(nk_)]
        dl2_ = [min(b_, max(a_, b_ - cap_)) for a_, b_ in zip(sm_, bend_)]
        turned_ = []
        for k_, r in enumerate(rows):
            tw_, sax_, sang_ = sw_[k_]
            if dl2_[k_] <= 1e-3 or sang_ < 1e-6:
                turned_.append(0.0); continue
            ns_ = max(0.0, sang_ - math.radians(dl2_[k_]))
            q2_ = q_mul(q_mul(r['pq'], q_mul(tw_, q_axis(sax_, ns_))), hand_rest)
            turned_.append(round(math.degrees(2 * math.acos(min(1.0, abs(sum(a * b for a, b in zip(q2_, hand_q[k_])))))), 2))
            hand_q[k_] = q2_
            w_ = v_norm(v_mul(axis(q2_), sign))
            r['want'] = w_
            r['torso'] = [round(v_dot(w_, c), 5) for c in r['frame']]
            if side_axis and r.get('face') is not None:
                f_ = q_rot(q2_, q_rot(grip_q, side_axis))
                f_ = v_norm(v_sub(f_, v_mul(w_, v_dot(f_, w_))))
                r['face'] = f_
                r['face_torso'] = [round(v_dot(f_, c), 5) for c in r['frame']]
        result.setdefault('weapon6d_release', {})[key] = {'knee_cap': [knee_, cap_], 'bend_before_deg': [round(x, 1) for x in bend_],
                                                          'release_deg': [round(x, 2) for x in dl2_], 'hand_turn_deg': turned_}
    # Arm first (B 2026-12-02, 巡檢, weapon-in-mocap.md 第十四段補充; plan arm_priority from flowhmr_styles.lua ARM_PRIORITY by
    # clip, 伊達 only, off for any clip not listed): on keys whose wrist would bend more than KNEE past WRIST_BEND_MAX_DEG
    # (伊達 CriticalKY14's raised blade: 70-78 degrees, the elbow folded from the video's 145 to 75), the hand turns back to
    # the limit on the clip's own forearm and the weapon goes with it (its axis, face, torso line): the arm stays as the
    # video has it, the blade off the video there (the checker records those keys, arm_priority). WIN keys either side of
    # the contact (CONTACT seconds) keep the blade first; RAMP keys ease between; the hand's turn on its forearm is smoothed
    # (Gaussian 1.5 keys) through the arm-first keys so its face does not hop. omfue OmWeaponAim needs nothing: it reads
    # the axis and the face per key and the wrist is within its limit there. Env OM_ARM_PRIORITY (contact seconds) /
    # _WIN / _RAMP / _KNEE override for a trial.
    apc_ = dict(plan.get('arm_priority') or {})
    if os.environ.get('OM_ARM_PRIORITY'):
        apc_['contact'] = float(os.environ['OM_ARM_PRIORITY'])
    for k_, e_ in (('win', 'OM_ARM_PRIORITY_WIN'), ('ramp', 'OM_ARM_PRIORITY_RAMP'), ('knee', 'OM_ARM_PRIORITY_KNEE')):
        if os.environ.get(e_):
            apc_[k_] = float(os.environ[e_])
    if apc_.get('contact') is not None and share and key == 'weapon_aim':
        lim_ = WRIST_BEND_MAX_DEG
        win_, ramp_ = int(apc_.get('win', 3)), int(apc_.get('ramp', 5))
        ck_ = float(apc_['contact']) * (keys - 1) / max(1e-6, length)
        bend_, sw_ = [], []
        for k_, r in enumerate(rows):
            d_ = q_mul(q_mul(q_inv(r['pq']), hand_q[k_]), q_inv(hand_rest))
            tw_, _, sax_, sang_ = twist_swing(d_, v_norm(r['lp']))
            bend_.append(math.degrees(sang_)); sw_.append((tw_, sax_, sang_))
        nk_ = len(bend_)
        dl_ = [max(0.0, b_ - lim_) for b_ in bend_]
        knee_ = float(apc_.get('knee', 10))
        core_ = [k for k in range(nk_) if dl_[k] > knee_]
        def reg_(k):
            if not core_: return 0.0
            d = min(abs(k - c) for c in core_)
            if d == 0: return 1.0
            if d >= ramp_: return 0.0
            x = 1.0 - d / ramp_; return x * x * (3 - 2 * x)
        def wt_(k):
            d = abs(k - ck_) - win_
            if d <= 0: return 0.0
            if d >= ramp_: return 1.0
            x = d / ramp_; return x * x * (3 - 2 * x)
        wk_ = [min(wt_(k), reg_(k)) for k in range(nk_)]
        dl2_ = [wk_[k] * dl_[k] for k in range(nk_)]
        turned_ = []
        for k_, r in enumerate(rows):
            tw_, sax_, sang_ = sw_[k_]
            if dl2_[k_] <= 1e-3 or sang_ < 1e-6:
                turned_.append(0.0); continue
            ns_ = max(0.0, sang_ - math.radians(dl2_[k_]))
            q2_ = q_mul(q_mul(r['pq'], q_mul(tw_, q_axis(sax_, ns_))), hand_rest)
            turned_.append(round(math.degrees(2 * math.acos(min(1.0, abs(sum(a * b for a, b in zip(q2_, hand_q[k_])))))), 2))
            hand_q[k_] = q2_
        # The hand's turn on its forearm smoothed through the arm-first keys (weight wk_), so its face does not hop.
        loc_ = [q_mul(q_inv(r['pq']), hand_q[k_]) for k_, r in enumerate(rows)]
        for k_ in range(1, nk_):
            if sum(a * b_ for a, b_ in zip(loc_[k_], loc_[k_ - 1])) < 0: loc_[k_] = tuple(-x for x in loc_[k_])
        kg_ = [math.exp(-0.5 * (j / 1.5) ** 2) for j in range(-4, 5)]
        for k_, r in enumerate(rows):
            if wk_[k_] <= 1e-3: continue
            acc_, ws_ = [0.0] * 4, 0.0
            for j, g_ in enumerate(kg_):
                i_ = min(nk_ - 1, max(0, k_ + j - 4)); acc_ = [a + g_ * x for a, x in zip(acc_, loc_[i_])]; ws_ += g_
            n_ = math.sqrt(sum(x * x for x in acc_)); sq_ = tuple(x / n_ for x in acc_)
            m_ = q_slerp(loc_[k_], sq_, wk_[k_])
            q2_ = q_mul(r['pq'], m_)
            hand_q[k_] = q2_
            w_ = v_norm(v_mul(axis(q2_), sign))
            r['want'] = w_
            r['torso'] = [round(v_dot(w_, c), 5) for c in r['frame']]
            if side_axis and r.get('face') is not None:
                f_ = q_rot(q2_, q_rot(grip_q, side_axis))
                f_ = v_norm(v_sub(f_, v_mul(w_, v_dot(f_, w_))))
                r['face'] = f_
                r['face_torso'] = [round(v_dot(f_, c), 5) for c in r['frame']]
        result.setdefault('arm_priority', {})[key] = {'contact_key': round(ck_, 2), 'win': win_, 'ramp': ramp_, 'limit_deg': lim_,
            'bend_before_deg': [round(x, 1) for x in bend_], 'weight': [round(x, 3) for x in wk_],
            'release_deg': [round(x, 2) for x in dl2_], 'hand_turn_deg': turned_,
            'keys': [k for k in range(nk_) if wk_[k] > 0.0], 'core': core_, 'knee_deg': knee_}
    # The blade's face through given keys from two anchors (plan roll_anchor [a, b], flowhmr_clip.lua from styles.ROLL_ANCHOR
    # by clip; B 2026-12-02, 巡檢, weapon-in-mocap.md 第十四段補充: 伊達 AttackKY14 keys 12-16, the fit's face hopping 38-58
    # degrees a key where the painted bands blur in the swing): keys a and b, whose bands are clear, keep theirs; between them
    # the face is a's carried along the blade (least turn key to key) and turned about it evenly to b's. The axis stays; the
    # hand turns about the blade only. Env OM_ROLL_ANCHOR=a,b for a trial. Off for any clip not listed.
    ra_ = os.environ.get('OM_ROLL_ANCHOR') or (','.join(str(int(x)) for x in plan['roll_anchor']) if plan.get('roll_anchor') else None)
    if ra_ and key == 'weapon_aim' and side_axis:
        ka_, kb_ = (int(x) for x in ra_.split(','))
        sw_l = q_rot(grip_q, side_axis)
        def face_of(k):
            w = rows[k]['want']; f = q_rot(hand_q[k], sw_l)
            return v_norm(v_sub(f, v_mul(w, v_dot(f, w))))
        refs_ = {ka_: face_of(ka_)}
        for k in range(ka_ + 1, kb_ + 1):
            t_ = q_between(rows[k - 1]['want'], rows[k]['want'])
            w = rows[k]['want']; f = q_rot(t_, refs_[k - 1])
            refs_[k] = v_norm(v_sub(f, v_mul(w, v_dot(f, w))))
        def ang(u, v, w):
            return math.atan2(v_dot(v_cross(u, v), w), v_dot(u, v))
        th_b = ang(refs_[kb_], face_of(kb_), rows[kb_]['want'])
        done_ = []
        for k in range(ka_ + 1, kb_):
            w = rows[k]['want']
            tgt = q_rot(q_axis(w, th_b * (k - ka_) / (kb_ - ka_)), refs_[k])
            phi = ang(face_of(k), tgt, w)
            hand_q[k] = q_mul(q_axis(w, phi), hand_q[k])
            rows[k]['face'] = face_of(k)
            rows[k]['face_torso'] = [round(v_dot(rows[k]['face'], c), 5) for c in rows[k]['frame']]
            done_.append(round(math.degrees(phi), 1))
        result.setdefault('roll_anchor', {})[key] = {'keys': [ka_, kb_], 'end_turn_deg': round(math.degrees(th_b), 1), 'turned_deg': done_}
    # The blade turned in the fist (B 2026-12-10, 巡檢, weapon-in-mocap.md 第十五段補充二十一: 使用者「武器還行，就是手歪了」):
    # the hand, forearm and arm stay as the clip has them, and the blade's whole turn off the video is taken by the grip,
    # turned about the fist's centre (fist_frame, where the haft runs through the closed fist) by the shortest rotation
    # taking the hand's own blade axis onto the wanted one (no roll about the haft: the edge keeps following the hand,
    # styles.FACE_FROM_HAND). Per key in the hand bone's frame: the diag (render) and, later, the game put the weapon there.
    # By clip (styles.GRIP_AIM -> plan grip_aim); env OM_GRIP_AIM=1 for a private trial. Off for any clip not listed.
    grip_aim = bool(plan.get('grip_aim')) or os.environ.get('OM_GRIP_AIM') == '1'
    grip_rows = None
    if grip_aim:
        pivot = spec.get('palm' + side) or (0.0, 0.0, 0.0)
        ff_ = spec.get('fist')
        haft0 = v_mul(q_rot(grip_q, (1.0, 0.0, 0.0)), sign)
        normal_ = v_cross(ff_['fingers'], ff_['bar']) if ff_ else None
        grip_rows = {'pivot': [round(c, 4) for c in pivot], 'q': [], 'deg': [], 'in_palm_deg': [], 'out_palm_deg': [],
                     'haft_hand': [round(c, 6) for c in haft0], 'palm_normal': [round(c, 6) for c in normal_] if normal_ else None}
        # First the forearm's own roll (pronation / supination: the forearm keeps its direction and the hand its place,
        # both turned about the elbow-to-wrist line) takes the blade's heading round that line; the fist then takes only
        # what is left, the blade's angle to the forearm. A fist turned the whole way (up to 122 degrees on Reel19C3S1)
        # would put the haft through the fingers. OM_GRIP_ROLL=0: the fist takes it all (report only).
        roll_on = os.environ.get('OM_GRIP_ROLL') != '0'
        # Chosen over the clip at once (Viterbi over the roll, every 3 degrees): per key the fist's turn left (degrees),
        # heavily past its limits (in the palm 65, out of it 20), and the forearm's pronation past what an arm does: the
        # thumb's turn about the forearm from its neutral (thumb toward the shoulder side of the bent elbow) within 90, up
        # to 150 with the elbow straight (the upper arm's own turn adds then); between keys the roll's change, past 30 a key
        # heavily. The roll is on the circle, so it never winds up.
        IN_LIM_, OUT_LIM_, PRO_BENT_, PRO_STRAIGHT_ = 65.0, 20.0, 90.0, 150.0
        def grip_eval(r, ph):
            fa_ = v_norm(q_rot(r['pq'], r['lp']))
            qh_ = q_mul(q_axis(fa_, ph), r['q'])
            src_ = v_mul(axis(qh_), sign)
            dh_ = q_mul(q_mul(q_inv(qh_), q_between(src_, r['want'])), qh_)
            tot_ = math.degrees(2 * math.acos(min(1.0, abs(dh_[3]))))
            inp_, outp_, pro_, lim_ = 0.0, 0.0, 0.0, PRO_STRAIGHT_
            if normal_:
                h1_ = q_rot(dh_, haft0)
                pa_ = lambda h: math.degrees(math.asin(max(-1.0, min(1.0, v_dot(h, normal_)))))
                outp_ = pa_(h1_) - pa_(haft0)
                i0_ = v_norm(v_sub(haft0, v_mul(normal_, v_dot(haft0, normal_))))
                i1_ = v_sub(h1_, v_mul(normal_, v_dot(h1_, normal_)))
                i1_ = v_norm(i1_) if v_len(i1_) > 1e-6 else i0_
                inp_ = math.degrees(math.atan2(v_dot(v_cross(i0_, i1_), normal_), v_dot(i0_, i1_)))
                up_ = v_norm(v_sub(r['pp'], r['up_p']))
                bend_ = math.degrees(math.acos(max(-1.0, min(1.0, v_dot(up_, fa_)))))
                ref_ = v_sub(v_mul(up_, -1.0), v_mul(fa_, v_dot(v_mul(up_, -1.0), fa_)))
                th_ = q_rot(qh_, ff_['bar'])
                th_ = v_sub(th_, v_mul(fa_, v_dot(th_, fa_)))
                if v_len(ref_) > 0.05 and v_len(th_) > 0.05:
                    ref_, th_ = v_norm(ref_), v_norm(th_)
                    pro_ = math.degrees(math.atan2(v_dot(v_cross(ref_, th_), fa_), v_dot(ref_, th_)))
                lim_ = PRO_STRAIGHT_ + (PRO_BENT_ - PRO_STRAIGHT_) * min(1.0, max(0.0, (bend_ - 10.0) / 30.0))
            return tot_, inp_, outp_, pro_, lim_, dh_, qh_
        # Fast-flip windows (巡檢 2026-12-10, weapon-in-mocap.md 補充二十一之二): keys where the blade sweeps past the forearm's
        # axis and its heading round it is ill-defined (one blade direction off a hair reads as a 260-degree turn). There
        # the roll and the fist are not chased key by key: both run from the window's first key to its last by the short
        # way, eased, the blade's direction left where that puts it (25 degrees allowed in the window, 10 outside). Each
        # window widened by GRIP_WINDOW_PAD keys either side. plan grip_windows [[first, last], ...] (styles.GRIP_AIM
        # {windows=...}); env OM_GRIP_WINDOWS "24-28,66-71" for a trial.
        GRIP_WINDOW_PAD = 2
        wins_ = [tuple(w_) for w_ in (plan.get('grip_windows') or [])]
        if os.environ.get('OM_GRIP_WINDOWS'):
            wins_ = [tuple(int(x) for x in w_.split('-')) for w_ in os.environ['OM_GRIP_WINDOWS'].split(',') if w_]
        wins_ = [(max(0, a - GRIP_WINDOW_PAD), min(len(rows) - 1, b + GRIP_WINDOW_PAD)) for a, b in wins_]
        in_win = lambda k: any(a < k < b for a, b in wins_)
        grip_rows['windows'] = [list(w_) for w_ in wins_]
        STEP_ = 3
        # The roll is a straight angle, not a turn on the circle (a forearm cannot wind past its stop): the pronation is
        # the clip's own (unwrapped along the keys) plus the roll, both about the forearm.
        base_ = [grip_eval(r, 0.0) for r in rows]
        pro0_ = [base_[0][3]]
        for b_ in base_[1:]:
            d_ = (b_[3] - pro0_[-1] + 180.0) % 360.0 - 180.0
            pro0_.append(pro0_[-1] + d_)
        cands_ = [math.radians(c) for c in range(-270, 271, STEP_)] if (roll_on and normal_) else [0.0]
        # Where the forearm's turn is centred is not known (the thumb's neutral above is a guess on a chibi rig); its span
        # is: about 180 degrees all told. So the pronation stays within the limit of one centre for the whole clip, the
        # centre the one that leaves the fist least to do (every 15 degrees).
        evals_ = [[grip_eval(rows[k], c)[:5] for c in cands_] for k in range(len(rows))]
        def solve(centre):
            def cost(k, j):
                tot_, inp_, outp_, _, lim_ = evals_[k][j]
                pro_ = pro0_[k] + math.degrees(cands_[j]) - centre
                if in_win(k):
                    # In a window: what the fist cannot take within its limits (and the wrist its 25) is the blade's error.
                    return 2.0 * max(0.0, tot_ - IN_LIM_ - 10.0) + 20.0 * max(0.0, abs(pro_) - lim_)
                return (tot_ + 20.0 * max(0.0, abs(inp_) - IN_LIM_) + 20.0 * max(0.0, abs(outp_) - OUT_LIM_)
                        + 20.0 * max(0.0, abs(pro_) - lim_))
            def trans(i, j):
                d_ = abs(i - j) * STEP_
                return 0.3 * d_ + 20.0 * max(0.0, d_ - 30.0)
            acc_ = [cost(0, j) for j in range(len(cands_))]
            back_ = []
            for k in range(1, len(rows)):
                bk_, nxt_ = [], []
                for j in range(len(cands_)):
                    # Only rolls within 45 degrees of the last key's are worth trying (the rest cost far more).
                    lo_ = max(0, j - 15); hi_ = min(len(cands_), j + 16)
                    i_best = min(range(lo_, hi_), key=lambda i: acc_[i] + trans(i, j))
                    bk_.append(i_best)
                    nxt_.append(acc_[i_best] + trans(i_best, j) + cost(k, j))
                back_.append(bk_)
                acc_ = nxt_
            j = min(range(len(cands_)), key=lambda i: acc_[i])
            total_ = acc_[j]
            path = [j]
            for bk_ in reversed(back_):
                j = bk_[j]
                path.append(j)
            path.reverse()
            return total_, path
        best_ = None
        for centre_ in (range(-90, 91, 15) if len(cands_) > 1 else (0,)):
            t_, pth_ = solve(float(centre_))
            if best_ is None or t_ < best_[0]:
                best_ = (t_, pth_, float(centre_))
        _, path_, pro_centre_ = best_
        grip_rows['pronation_centre_deg'] = pro_centre_
        phis_ = [cands_[i_] for i_ in path_]
        if roll_on and len(phis_) > 4:
            # Smoothed over 5 keys (the 3-degree steps and the source forearm's own jitter), so the roll does not shake.
            phis_ = [sum(phis_[max(0, i - 2):i + 3]) / len(phis_[max(0, i - 2):i + 3]) for i in range(len(phis_))]
        ease = lambda t: t * t * (3.0 - 2.0 * t)
        grip_rows['pronation_deg'] = [round(pro0_[k_] + math.degrees(phis_[k_]) - pro_centre_, 2) for k_ in range(len(rows))]
        grip_rows['pronation_limit_deg'] = [round(grip_eval(r, phis_[k_])[4], 1) for k_, r in enumerate(rows)]
        grip_rows['forearm_roll_deg'] = [round(math.degrees(x), 2) for x in phis_]
        # The forearm's twist at the elbow against its reference pose (report only): before and after the roll.
        lrest_ = bone_rest_local(anim, parent)
        def elbow_twist(uq_, pq_):
            loc_ = q_mul(q_inv(uq_), pq_)
            return round(math.degrees(twist_swing(q_mul(loc_, q_inv(lrest_)), v_norm(q_rot(loc_, v_norm(rows[0]['lp']))))[1]), 2)
        grip_rows['elbow_twist_src_deg'] = [elbow_twist(r['uq'], r['pq']) for r in rows]
        def palm_ang(h):
            return math.degrees(math.asin(max(-1.0, min(1.0, v_dot(h, normal_)))))
        dhs_ = []
        for k_, r in enumerate(rows):
            fa_ = v_norm(q_rot(r['pq'], r['lp']))
            rr_ = q_axis(fa_, phis_[k_])
            r['pq_grip'] = q_mul(rr_, r['pq'])
            grip_rows.setdefault('elbow_twist_deg', []).append(elbow_twist(r['uq'], r['pq_grip']))
            r['q_grip'] = q_mul(rr_, r['q'])
            src_ = v_mul(axis(r['q_grip']), sign)
            dw_ = q_between(src_, r['want'])
            dh_ = q_mul(q_mul(q_inv(r['q_grip']), dw_), r['q_grip'])
            if dh_[3] < 0:
                dh_ = tuple(-c for c in dh_)
            dhs_.append(dh_)
        # In a window (step 2 of 補充二十一之二; the fist eased from one end to the other left the blade 89 degrees off):
        # the fist's turn held within its limits (in the palm IN_LIM_, out of it the wrist's below), then no key's turn
        # more than GRIP_STEP_ from the last (forward, then back), the rest left to the wrist.
        GRIP_STEP_ = 13.0
        def clamp_in(dh):
            if not normal_:
                return dh
            h1 = q_rot(dh, haft0)
            i0 = v_norm(v_sub(haft0, v_mul(normal_, v_dot(haft0, normal_))))
            i1 = v_sub(h1, v_mul(normal_, v_dot(h1, normal_)))
            if v_len(i1) < 1e-6:
                return dh
            a = math.degrees(math.atan2(v_dot(v_cross(i0, v_norm(i1)), normal_), v_dot(i0, v_norm(i1))))
            if abs(a) <= IN_LIM_:
                return dh
            h1c = q_rot(q_axis(normal_, math.radians((IN_LIM_ if a > 0 else -IN_LIM_) - a)), h1)
            return q_mul(q_between(h1, h1c), dh)
        for a_, b_ in wins_:
            for k_ in range(a_ + 1, b_):
                dhs_[k_] = clamp_in(dhs_[k_])
        def qang(a, b):
            return math.degrees(2 * math.acos(min(1.0, abs(sum(x * y for x, y in zip(a, b))))))
        def toward(a, b, lim):
            d_ = qang(a, b)
            return b if d_ <= lim else q_slerp(a, b, lim / d_)
        # The window's two end keys keep their own turn (the blade on the video there); only the keys between move.
        # Forward and back a few times: one back pass alone can undo the forward one at the window's start.
        for a_, b_ in wins_:
            for _ in range(4):
                for k_ in range(a_ + 1, b_):
                    dhs_[k_] = toward(dhs_[k_ - 1], dhs_[k_], GRIP_STEP_)
                for k_ in range(b_ - 1, a_, -1):
                    dhs_[k_] = toward(dhs_[k_ + 1], dhs_[k_], GRIP_STEP_)
        for k_, r in enumerate(rows):
            dh_ = dhs_[k_]
            wh_ = (0.0, 0.0, 0.0, 1.0)
            if normal_:
                # The haft out of the palm's plane past OUT_LIM_: the excess is the wrist's (a bend of the hand), not the fist's.
                h1_ = q_rot(dh_, haft0)
                ex_ = palm_ang(h1_) - palm_ang(haft0)
                if abs(ex_) > OUT_LIM_:
                    ax_ = v_cross(h1_, normal_)
                    if v_len(ax_) > 1e-6:
                        cut_ = math.radians(abs(ex_) - OUT_LIM_) * (1.0 if ex_ > 0 else -1.0)
                        h1c_ = q_rot(q_axis(ax_, cut_), h1_)
                        if abs(palm_ang(h1c_) - palm_ang(haft0)) > abs(ex_):
                            h1c_ = q_rot(q_axis(ax_, -cut_), h1_)
                        wh_ = q_between(h1c_, h1_)
                        dh_ = q_mul(q_inv(wh_), dh_)
            qh_ = q_mul(r['q_grip'], wh_)
            if in_win(k_):
                # The blade still off in a window: the wrist bends it the rest of the way, up to 25 degrees all told.
                bl0_ = v_mul(q_rot(qh_, q_rot(dh_, q_rot(grip_q, (1.0, 0.0, 0.0)))), sign)
                off_ = math.degrees(math.acos(max(-1.0, min(1.0, v_dot(bl0_, r['want'])))))
                used_ = math.degrees(2 * math.acos(min(1.0, abs(wh_[3]))))
                give_ = min(off_, max(0.0, 25.0 - used_))
                if give_ > 0.01 and off_ > 1e-3:
                    full_ = q_between(bl0_, r['want'])
                    part_ = q_slerp((0.0, 0.0, 0.0, 1.0), full_, give_ / off_)
                    qh_ = q_mul(part_, qh_)
                    wh_ = q_mul(q_inv(r['q_grip']), qh_)
            grip_rows.setdefault('wrist_deg', []).append(round(math.degrees(2 * math.acos(min(1.0, abs(wh_[3])))), 2))
            # The hand's share in its own frame (on top of the clip's hand): add-to-game's OmWeaponAim GripWrist.
            grip_rows.setdefault('wrist_q', []).append([round(c, 7) for c in wh_])
            if dh_[3] < 0:
                dh_ = tuple(-c for c in dh_)
            grip_rows['q'].append([round(c, 6) for c in dh_])
            bl_ = v_mul(q_rot(qh_, q_rot(dh_, q_rot(grip_q, (1.0, 0.0, 0.0)))), sign)
            grip_rows.setdefault('blade_err_deg', []).append(round(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(bl_, r['want']))))), 2))
            grip_rows.setdefault('in_window', []).append(bool(in_win(k_)))
            # The forearm's axis in the hand's frame (elbow to wrist): the turn's share about it is the forearm's own roll.
            grip_rows.setdefault('forearm_hand', []).append([round(c, 6) for c in q_rot(q_inv(qh_), q_rot(r['pq_grip'], v_norm(r['lp'])))])
            grip_rows.setdefault('want_hand', []).append([round(c, 6) for c in q_rot(q_inv(qh_), r['want'])])
            grip_rows['deg'].append(round(math.degrees(2 * math.acos(min(1.0, abs(dh_[3])))), 2))
            if normal_:
                # The haft's turn split on the fist: about the palm's normal (rocking in the palm, thumb side to little
                # finger side) and out of the palm's plane (toward the fingers or the heel of the hand).
                h1_ = q_rot(dh_, haft0)
                inp0 = v_norm(v_sub(haft0, v_mul(normal_, v_dot(haft0, normal_))))
                inp1 = v_sub(h1_, v_mul(normal_, v_dot(h1_, normal_)))
                inp1 = v_norm(inp1) if v_len(inp1) > 1e-6 else inp0
                grip_rows['in_palm_deg'].append(round(math.degrees(math.atan2(v_dot(v_cross(inp0, inp1), normal_), v_dot(inp0, inp1))), 2))
                grip_rows['out_palm_deg'].append(round(palm_ang(h1_) - palm_ang(haft0), 2))
            hand_q[k_] = qh_
        st_ = [0.0] + [round(math.degrees(2 * math.acos(min(1.0, abs(sum(a * b for a, b in zip(grip_rows['q'][i], grip_rows['q'][i - 1])))))), 2)
                       for i in range(1, len(grip_rows['q']))]
        grip_rows['step_deg'] = st_
        result.setdefault('grip_track', {})[key] = grip_rows
    # A loop's hand closed at its seam for the weapons listed (plan hand_seam_close [weapon_aim / weapon_aim_2], flowhmr_clip.lua
    # from styles.HAND_SEAM_CLOSE by <clip> or <clip>#<hand>; B 2026-12-11, 巡檢: 伊達 R24GunIdleF's pistol, which has no roll of
    # its own (the hand's least turn onto the axis), turned 20.8 degrees at the seam, the wrist's need 12.5 at the first key
    # and 33.4 at the last; ROLL_SEAM_CLOSE works on a measured face only; run right before the keys are written, after
    # every later turn of the hand). The hand's whole turn from the last key to the
    # first, past the clip's median step, spread over the last keys (smoothstep, at most ROLL_SEAM_SPREAD_DEG a key on
    # average, at most a third of the clip); the weapon's axis follows the hand. Off for any clip not listed.
    if key in (plan.get("hand_seam_close") or []) and len(rows) >= 8:
        nk_ = len(rows)
        def qd_(a, b):
            return math.degrees(2 * math.acos(min(1.0, abs(sum(x * y for x, y in zip(a, b))))))
        med_ = sorted(qd_(hand_q[i], hand_q[i - 1]) for i in range(1, nk_))[(nk_ - 1) // 2]
        d_ = q_mul(hand_q[0], q_inv(hand_q[nk_ - 1]))
        if d_[3] < 0: d_ = tuple(-x for x in d_)
        gap_ = qd_(hand_q[0], hand_q[nk_ - 1])
        if gap_ > med_ + 0.2:
            m_ = min(max(8, int(math.ceil(gap_ / ROLL_SEAM_SPREAD_DEG))), max(1, nk_ // 3))
            # Leave the median step across the seam: blend toward d_ by the share past it.
            share_ = (gap_ - med_) / gap_
            for i in range(m_):
                t_ = (i + 1) / float(m_ + 1)
                w_ = share_ * t_ * t_ * (3.0 - 2.0 * t_) * (m_ + 1) / m_ if i == m_ - 1 else share_ * t_ * t_ * (3.0 - 2.0 * t_)
                k_ = nk_ - m_ + i
                hand_q[k_] = q_mul(q_slerp((0.0, 0.0, 0.0, 1.0), d_, min(1.0, w_)), hand_q[k_])
                r = rows[k_]
                w2_ = v_norm(v_mul(axis(hand_q[k_]), sign))
                r['want'] = w2_
                r['torso'] = [round(v_dot(w2_, c), 5) for c in r['frame']]
            result.setdefault('hand_seam_closed', {})[key] = {'gap_deg': round(gap_, 2), 'median_deg': round(med_, 2), 'keys': m_,
                                                               'after_deg': round(qd_(hand_q[0], hand_q[nk_ - 1]), 2)}
        # The forearm's twist under the hand closed the same way (R24GunIdleF: the hand met at the seam, 0.31 against a 0.52
        # median, but the wrist's need about the forearm was 12.5 at the first key and 33.4 at the last, and with the wrist kept
        # straight that twist is the forearm's, which the pistol follows): the body forearm turned about its own axis over the
        # last keys so the need's twist meets at the seam. The wrist stays where it was (the turn is about the forearm's axis).
        def nt_(k):
            return twist_swing(q_mul(q_mul(q_inv(rows[k]['pq']), hand_q[k]), q_inv(hand_rest)), v_norm(rows[k]['lp']))[1]
        ts_ = [nt_(k) for k in range(nk_)] if hand_rest is not None else [0.0] * nk_
        stp_ = sorted(abs((ts_[i] - ts_[i - 1] + math.pi) % (2 * math.pi) - math.pi) for i in range(1, nk_))[(nk_ - 1) // 2]
        dt_ = (ts_[0] - ts_[-1] + math.pi) % (2 * math.pi) - math.pi
        if abs(dt_) > stp_ + math.radians(0.2):
            ex_ = dt_ - math.copysign(stp_, dt_)
            m2_ = min(max(8, int(math.ceil(math.degrees(abs(ex_)) / ROLL_SEAM_SPREAD_DEG))), max(1, nk_ // 3))
            for i in range(m2_):
                t_ = (i + 1) / float(m2_)
                s_ = t_ * t_ * (3.0 - 2.0 * t_)
                k_ = nk_ - m2_ + i
                rows[k_]['pq'] = q_mul(rows[k_]['pq'], q_axis(v_norm(rows[k_]['lp']), -ex_ * s_))
            result.setdefault('forearm_seam_closed', {})[key] = {'gap_deg': round(math.degrees(dt_), 2), 'median_deg': round(math.degrees(stp_), 2),
                                                                  'keys': m2_, 'after_deg': round(math.degrees((nt_(0) - nt_(nk_ - 1) + math.pi) % (2 * math.pi) - math.pi), 2)}
    for key_, r in enumerate(rows):
        q = hand_q[key_]
        # The wrist's bend and twist this key would take with no limit, on the clip's own forearm (report only, B 2026-11-28,
        # katana2h: every key of 伊達's and 佐佐木's clips left at WRIST_BEND_MAX_DEG): with 'wrist_need_local' (the hand's
        # turn in the forearm's frame) and 'hand_rest', a grip's tilt can be tried offline against the bend it would need.
        need_local_ = q_mul(q_inv(r['pq']), q)
        _, need_t_, _, need_s_ = twist_swing(q_mul(need_local_, q_inv(hand_rest)), v_norm(r['lp']))
        need_rows_.append((round(math.degrees(need_s_), 1), round(math.degrees(need_t_), 1)))
        need_local_rows_.append([round(c, 6) for c in need_local_])
        turns.append(math.degrees(2 * math.acos(min(1.0, abs(sum(a * b for a, b in zip(q, r['q'])))))))
        lines.append([round(c, 5) for c in r['want']])
        pq = r['pq']
        uq = r['uq']
        pp = r['pp']
        if swivel and not grip_aim:
            sw = wrist_swivel(q, pq, r['up_p'], v_add(pp, q_rot(pq, r['lp'])), r['lp'], hand_rest)
            pq, uq = q_mul(sw, pq), q_mul(sw, uq)
            pp = v_add(r['up_p'], q_rot(sw, v_sub(pp, r['up_p'])))
        # The bend past the wrist's limit, half folded at the elbow and half swung at the shoulder (B 2026-11-21, 佐佐木
        # FlyingSwallowJ3: the whole of it at the elbow folded the right elbow from the video's 146 to 105 degrees, frames
        # 12-36; the whole at the shoulder raised the arm 18-26 degrees past the video's; half and half kept both under the
        # check's limits, 11/13 with no body mismatch). By clip only (協調者 2026-11-21): it moved the delivered 佐佐木 Attack3 /
        # Critical3 / Hit 6-16 cm and 21-60 degrees from what was accepted, so the old share (all at the elbow, the upper arm
        # turned to keep the wrist in place) stays the default; flowhmr_styles.lua AIM_ARM -> plan aim_arm 'split50' turns
        # it on, as omfue OmWeaponAim bWristSplit (weapon_aim wrist_split). OM_AIM_ARM=elbow / split50 sets it for any clip.
        if grip_aim:
            pq = r['pq_grip']
            wrist.append((0.0, 0.0))
        elif share and aim_arm == 'split50':
            uq, pq, _, _, bend, twist = wrist_share_shoulder(q, uq, pq, r['up_p'], r['plp'], r['lp'], hand_rest, state=twist_state,
                                                            swivel=False, elbow_frac=AIM_ELBOW_FRAC)
            wrist.append((round(bend, 1), round(twist, 1)))
            upos.append(unreal.Vector(*r['ulp']))
            urot.append(unreal.Quat(*q_mul(q_inv(r['cq']), uq)))
            uscl.append(unreal.Vector(*r['uls']))
        elif share:
            pq0 = pq
            pq, _, bend, twist = wrist_share(q, pq, pp, r['lp'], hand_rest, state=twist_state)
            wrist.append((round(bend, 1), round(twist, 1)))
            if keep_arm:
                # The forearm's swing at the elbow (wrist_share) dropped the raised arm 18-31 degrees (佐佐木 Attack2
                # 2026-11-18, B's arm-raise check; without the aim the arm matched the video within 5): the upper arm
                # turns at the shoulder instead so the wrist stays where the clip had it, the forearm keeping its turn.
                wrist0 = v_add(pp, q_rot(pq0, r['lp']))
                elbow_want = v_sub(wrist0, q_rot(pq, r['lp']))
                r_up = q_between(v_sub(pp, r['up_p']), v_sub(elbow_want, r['up_p']))
                uq = q_mul(r_up, uq)
                upos.append(unreal.Vector(*r['ulp']))
                urot.append(unreal.Quat(*q_mul(q_inv(r['cq']), uq)))
                uscl.append(unreal.Vector(*r['uls']))
        fpos.append(unreal.Vector(*r['plp']))
        frot.append(unreal.Quat(*(q_mul(q_inv(uq), pq) if (share or grip_aim) else r['plq'])))
        fscl.append(unreal.Vector(*r['pls']))
        local = q_mul(q_inv(pq), q)
        pos.append(unreal.Vector(*r['lp']))
        rot.append(unreal.Quat(*local))
        scl.append(unreal.Vector(*r['ls']))
    ctrl.open_bracket(unreal.Text('FlowHMR weapon aim'), False)
    if keep_arm and not grip_aim:
        assert ctrl.set_bone_track_keys(upper, upos, urot, uscl, False), 'could not write the track of ' + upper
    if share or grip_aim:
        assert ctrl.set_bone_track_keys(parent, fpos, frot, fscl, False), 'could not write the track of ' + parent
    assert ctrl.set_bone_track_keys(bone, pos, rot, scl, False), 'could not write the track of ' + bone
    ctrl.close_bracket(False)
    unreal.EditorAssetLibrary.save_loaded_asset(anim)
    # Measured on the written clip: the weapon's axis against the wanted one, per key (0 when the pass took).
    errs = []
    for i in range(keys):
        pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(anim, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
        q = tup_q(unreal.AnimPoseExtensions.get_bone_pose(pose, bone, unreal.AnimPoseSpaces.WORLD).rotation)
        d = v_mul(axis(q), sign)
        if grip_rows:
            d = v_mul(q_rot(q, q_rot(tuple(grip_rows['q'][i]), q_rot(grip_q, (1.0, 0.0, 0.0)))), sign)
        errs.append(round(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(d, rows[i]['want']))))), 2))
    turns_sorted = sorted(turns)
    # Kept on the hand per key: the string side's turn from the wanted one (0 where the pass took, for keys with a side).
    side_errs = []
    if side_axis:
        for i in range(keys):
            if not rows[i]['face']:
                continue
            pose = unreal.AnimPoseExtensions.get_anim_pose_at_time(anim, length * i / max(1, keys - 1), unreal.AnimPoseEvaluationOptions())
            q = tup_q(unreal.AnimPoseExtensions.get_bone_pose(pose, bone, unreal.AnimPoseSpaces.WORLD).rotation)
            a_ = rows[i]['want']
            cur = q_rot(q, q_rot(grip_q, side_axis))
            cur = v_sub(cur, v_mul(a_, v_dot(cur, a_)))
            tgt = v_sub(rows[i]['face'], v_mul(a_, v_dot(rows[i]['face'], a_)))
            if v_len(cur) > 1e-4 and v_len(tgt) > 1e-4:
                side_errs.append(round(math.degrees(math.acos(max(-1.0, min(1.0, v_dot(v_norm(cur), v_norm(tgt)))))), 2))
    result[key] = {'bone': bone, 'keys': keys, 'tip_sign': sign, 'tip_from': tip_from, 'side_axis': side_axis, 'side_from': side_from,
                   'track_method': aim.get('method') or 'line',
                   **({'wrist_bend_max_deg': WRIST_BEND_MAX_DEG, 'wrist_twist_max_deg': WRIST_TWIST_MAX_DEG} if wl_ else {}),
                            **({'face_from_hand': True} if face_from_hand else {}),
                            'side_error_deg_max': max(side_errs) if side_errs else None,
                            # Keys whose face rolled off the measured one to keep the wrist in place, and by how much.
                            'face_shift_deg': face_shift,
                            # The smoothing (使用者 2026-11-18): how far the axis moved off the measurement, and the roll
                            # about it per key (degrees from the hand's axis-only turn; None where nothing was measured).
                            'smooth_dev_deg_max': round(max(smooth_dev), 2) if smooth_dev else 0.0,
                            'roll_deg': [round(x, 1) for x in roll],
                            **({'roll_seam_closed': roll_seam_closed} if roll_seam_closed else {}),
                            'roll_measured_deg': [None if x is None else round(x, 1) for x in roll_face],
                            'roll_side_off_deg': [round(x, 1) for x in side_off] if side_off else None,
                            'hand_turn_deg_median': round(turns_sorted[len(turns) // 2], 1), 'hand_turn_deg_max': round(turns_sorted[-1], 1),
                            'axis_error_deg_max': max(errs), 'lines': lines, 'wrist_share': bool(share), 'wrist_swivel': bool(swivel),
                            'aim_arm': aim_arm if share else None,
                            'twist_unwrapped_keys': twist_state.get('unwrapped', 0), 'bend_flipped_keys': twist_state.get('bend_flipped', 0),
                            'wrist_left_deg_max': [max((w_[0] for w_ in wrist), default=0.0), max((abs(w_[1]) for w_ in wrist), default=0.0)],
                            'wrist_left_deg': [list(w_) for w_ in wrist],
                            'wrist_need_deg': [list(w_) for w_ in need_rows_],
                            'wrist_need_deg_median': [sorted(w_[0] for w_ in need_rows_)[len(need_rows_) // 2],
                                                      sorted(abs(w_[1]) for w_ in need_rows_)[len(need_rows_) // 2]] if need_rows_ else None,
                            'wrist_need_local': need_local_rows_, 'hand_rest': [round(c, 6) for c in hand_rest],
                            'grip_axis_hand': [round(c * sign, 6) for c in q_rot(grip_q, (1.0, 0.0, 0.0))],
                            'forearm_axis': [round(c, 6) for c in v_norm(rows[0]['lp'])] if rows else None,
                            # Per key in the clip's torso frame: add-to-game hands these to omfue OmWeaponAim, which puts them
                            # on the game clip's own torso the same way.
                            'torso': [r['torso'] for r in rows], 'face': [r['face_torso'] for r in rows],
                            **({'weapon_floor': floor_report} if floor_report else {})}


def retarget():
    library = first(import_fbx(plan['library_fbx'], f'{RUN}/Library', mesh_options(False)), unreal.SkeletalMesh)
    hero = first(import_fbx(plan['hero_fbx'], HERO_DIR, mesh_options(True)), unreal.SkeletalMesh)
    def import_clip(folder, scale):
        clip_opts = unreal.FbxImportUI()
        clip_opts.import_mesh, clip_opts.import_animations, clip_opts.import_as_skeletal = False, True, True
        clip_opts.skeleton = library.skeleton
        clip_opts.mesh_type_to_import = unreal.FBXImportType.FBXIT_ANIMATION
        data = clip_opts.anim_sequence_import_data
        data.set_editor_property('import_uniform_scale', scale)
        return first(import_fbx(plan['clip_fbx'], folder, clip_opts), unreal.AnimSequence)

    clip = import_clip(f'{RUN}/Clips', 1.0)
    # An armature-only FBX carries no bind pose, so the unit conversion that the mesh got may not reach the tracks:
    # compare the pelvis height at the first frame with the skeleton's, and reimport at x100 when it is in meters.
    _, lib_ref = ref_global(library.skeleton)
    ref_pelvis = unreal.AnimPoseExtensions.get_bone_pose(lib_ref, 'pelvis', unreal.AnimPoseSpaces.WORLD).translation.z
    clip_pelvis = unreal.AnimPoseExtensions.get_bone_pose(anim_pose(clip, 0), 'pelvis', unreal.AnimPoseSpaces.WORLD).translation.z
    result['clip_unit_check'] = {'ref_pelvis': ref_pelvis, 'clip_pelvis': clip_pelvis}
    if 0.002 < clip_pelvis / ref_pelvis < 0.05:
        clip = import_clip(f'{RUN}/ClipsCm', 100.0)
        result['clip_unit_check']['reimported_scale'] = 100.0

    rigs = {}
    for side, mesh in (('source_rig', library), ('target_rig', hero)):
        rig = fresh(RIG_DIR, side, unreal.IKRigDefinition, unreal.IKRigDefinitionFactory())
        c = unreal.IKRigController.get_controller(rig)
        explicit = plan.get('target_chains') if side == 'target_rig' else None
        if explicit:
            # The hero's own chains from its manifest, FK only, as the game's OmCharacterRetarget builds them (MakeRig with
            # target_chains; 巡檢 2026-11-19: 佐佐木 has them, and the demo's auto chains + FBIK put both elbows 1.3-2.8
            # degrees off the game's, 6.6 once the wrist share started from the other forearm; 玉子, without them, matched).
            ok = c.set_skeletal_mesh(mesh) and c.set_retarget_root(explicit['root'])
            for ch in explicit['chains']:
                ok = ok and str(c.add_retarget_chain(ch['name'], ch['start'], ch['end'], 'None')) == ch['name']
            result['target_rig_explicit_chains'] = len(explicit['chains'])
        else:
            ok = c.set_skeletal_mesh(mesh) and c.apply_auto_generated_retarget_definition() and c.apply_auto_fbik()
        chains = c.get_retarget_chains()
        assert ok and len(chains) >= 8, f'auto characterization failed for {mesh.get_path_name()} ({len(chains)} chains)'
        rigs[side] = rig
        result[side + '_chains'] = len(chains)
    rtg = fresh(RIG_DIR, 'retargeter', unreal.IKRetargeter, unreal.IKRetargetFactory())
    assert rtg, 'could not create the retargeter in ' + RIG_DIR
    rc = unreal.IKRetargeterController.get_controller(rtg)
    rc.set_ik_rig(unreal.RetargetSourceOrTarget.SOURCE, rigs['source_rig'])
    rc.set_ik_rig(unreal.RetargetSourceOrTarget.TARGET, rigs['target_rig'])
    rc.set_preview_mesh(unreal.RetargetSourceOrTarget.SOURCE, library)
    rc.set_preview_mesh(unreal.RetargetSourceOrTarget.TARGET, hero)
    rc.add_default_ops()
    rc.auto_map_chains(unreal.AutoMapChainType.EXACT, True)
    src_yaw, dst_yaw = facing_yaw(library.skeleton), facing_yaw(hero.skeleton)
    turn = 0
    if src_yaw is not None and dst_yaw is not None:
        turn = int(round(((dst_yaw - src_yaw + 180) % 360 - 180) / 90.0)) * 90
        turn = 180 if turn == -180 else turn
    result['facing'] = {'library_deg': src_yaw, 'hero_deg': dst_yaw, 'correction_deg': turn}
    if turn:
        world, pose = ref_global(library.skeleton)
        root = str(unreal.AnimPoseExtensions.get_bone_names(pose)[0])
        ref_root = unreal.AnimPoseExtensions.get_bone_pose(pose, root, unreal.AnimPoseSpaces.LOCAL).rotation
        half = math.radians(turn) / 2
        yaw = unreal.Quat(0.0, 0.0, math.sin(half), math.cos(half))
        offset = ref_root.inversed() * yaw * ref_root
        rc.set_rotation_offset_for_retarget_pose_bone(root, offset, unreal.RetargetSourceOrTarget.SOURCE)
    rc.auto_align_all_bones(unreal.RetargetSourceOrTarget.TARGET)
    unreal.EditorAssetLibrary.save_loaded_asset(rtg)

    if unreal.EditorAssetLibrary.does_directory_exist(OUT_DIR):
        unreal.EditorAssetLibrary.delete_directory(OUT_DIR)
    inputs = unreal.IKRetargetBatchOperationInputs()
    inputs.set_editor_property('source_mesh', library)
    inputs.set_editor_property('target_mesh', hero)
    inputs.set_editor_property('ik_retarget_asset', rtg)
    inputs.set_editor_property('assets_to_retarget', [unreal.EditorAssetLibrary.find_asset_data(clip.get_path_name())])
    inputs.set_editor_property('target_path', OUT_DIR)
    inputs.set_editor_property('prefix', plan['hero'] + '_')
    result['retargeter'] = rtg.get_path_name()
    inputs.set_editor_property('include_referenced_assets', False)
    outputs = [a.get_asset() for a in unreal.IKRetargetBatchOperation.run_batch_retarget(inputs)]
    retargeted = [o for o in outputs if isinstance(o, unreal.AnimSequence)]
    assert len(retargeted) == 1, f'batch retarget produced {outputs}'
    out = retargeted[0]
    unreal.EditorAssetLibrary.save_loaded_asset(out)
    if (plan.get('weapon') or {}).get('two_hand'):
        two_hand_fix(out, fist_spec(hero, plan['weapon']), clip, turn)
    elif plan.get('weapon') and plan.get('prop_aim') and plan.get('weapon_aim', True):
        weapon_aim(out, fist_spec(hero, plan['weapon']), plan['prop_aim'], floor_specs=floor_specs_for(hero, 'weapon', 'drawn'))
    # The second weapon (flowhmr_clip.lua offhand_spec, styles.OFFHAND): its own hand turned to its own measured axis. The
    # two calls change different arms (each its hand, forearm and upper arm), so the order does not matter.
    if plan.get('weapon2') and plan.get('prop_aim2') and plan.get('weapon_aim', True):
        assert not (plan.get('weapon') or {}).get('two_hand'), 'a second weapon with a two-handed main weapon'
        weapon_aim(out, fist_spec(hero, plan['weapon2']), plan['prop_aim2'], key='weapon_aim_2',
                   floor_specs=floor_specs_for(hero, 'weapon2', 'drawn2'))
    result['source_clip'] = clip.get_path_name()
    result['hero_mesh'] = hero.get_path_name()
    result['library_mesh'] = library.get_path_name()
    result['retargeted_clip'] = out.get_path_name()
    result['frames'] = unreal.AnimationLibrary.get_num_frames(out)
    result['seconds'] = out.get_play_length()
    result['source_probe'] = heights(clip, plan['frames'])
    result['hero_probe'] = heights(out, plan['frames'])
    _, hero_pose = ref_global(hero.skeleton)
    result['hero_ref_head_cm'] = round(unreal.AnimPoseExtensions.get_bone_pose(hero_pose, 'Head', unreal.AnimPoseSpaces.WORLD).translation.z, 2)
    # 使用者 2026-11-18「你的武器大小要先對上」(scripts/flowhmr_weapon_size.py): the hero's arm, shoulder to wrist, and the
    # head's height, in its reference pose (cm), for the weapon's length against the body.
    hp_ = lambda b: tup_v(unreal.AnimPoseExtensions.get_bone_pose(hero_pose, b, unreal.AnimPoseSpaces.WORLD).translation)
    result['hero_ref_arm_cm'] = {side: round(v_len(v_sub(hp_('lowerarm' + side), hp_('upperarm' + side))) +
                                             v_len(v_sub(hp_('hand' + side), hp_('lowerarm' + side))), 2) for side in ('_r', '_l')}
    _, lib_pose = ref_global(library.skeleton)
    result['library_ref_head_cm'] = round(unreal.AnimPoseExtensions.get_bone_pose(lib_pose, 'Head', unreal.AnimPoseSpaces.WORLD).translation.z, 2)


def posed_actor(world_loc, yaw, mesh, anim, tag):
    # A SkeletalMeshActor playing one AnimSequence as a single node. The editor world neither evaluates skeletal animation
    # nor ticks these components, so the shots are taken in Simulate, where the copies of these actors tick as in play.
    actor = unreal.EditorLevelLibrary.spawn_actor_from_class(unreal.SkeletalMeshActor, world_loc, unreal.Rotator(roll=0, pitch=0, yaw=yaw))
    actor.tags = [tag]
    comp = actor.skeletal_mesh_component
    comp.set_skinned_asset_and_update(mesh, True)
    comp.set_animation_mode(unreal.AnimationMode.ANIMATION_SINGLE_NODE)
    comp.set_animation(anim)
    comp.set_editor_property('visibility_based_anim_tick_option', unreal.VisibilityBasedAnimTickOption.ALWAYS_TICK_POSE_AND_REFRESH_BONES)
    return actor


def weapon_mesh(spec):
    # The hero's Tripo weapon mesh in the scratch project, imported from its FBX the first time.
    folder = f"{ROOT}/Weapons/{spec['mesh']}"
    path = f"{folder}/{spec['mesh']}"
    mesh = unreal.load_asset(path) if unreal.EditorAssetLibrary.does_asset_exist(path) else None
    if mesh is None:
        o = unreal.FbxImportUI()
        o.import_mesh, o.import_as_skeletal, o.import_animations = True, False, False
        o.import_materials, o.import_textures = True, True
        o.mesh_type_to_import = unreal.FBXImportType.FBXIT_STATIC_MESH
        o.static_mesh_import_data.combine_meshes = True
        mesh = first(import_fbx(spec['fbx'], folder, o), unreal.StaticMesh)
    return mesh


def mesh_string_side(spec):
    # A bow's string side in its own mesh space, from its shape (使用者 2026-11-17「弓是有正面反面的」): strung, its tips
    # sit off its middle toward the string (weapon_hankyu: body at z 0, tips and string at z 16-20 -> +Z). Square to the
    # length axis X; None for a straight mesh. Not a vote over the clip's poses, which can pick the back.
    if not spec.get('mesh'):
        return None
    try:
        desc = weapon_mesh(spec).get_static_mesh_description(0)
        pts = []
        for i in range(desc.get_vertex_count()):
            v = unreal.VertexID()
            v.set_editor_property('id_value', i)
            p = desc.get_vertex_position(v)
            pts.append((p.x, p.y, p.z))
    except Exception as e:
        result['mesh_string_side_error'] = repr(e)
        return None
    if len(pts) < 50:
        return None
    lo, hi = min(p[0] for p in pts), max(p[0] for p in pts)
    span = hi - lo
    mid_x = 0.5 * (lo + hi)
    ends = [p for p in pts if abs(p[0] - mid_x) > 0.4 * span]
    middle = [p for p in pts if abs(p[0] - mid_x) < 0.1 * span]
    if not ends or not middle:
        return None
    off = tuple(sum(p[k] for p in ends) / len(ends) - sum(p[k] for p in middle) / len(middle) for k in (1, 2))
    if math.hypot(*off) < 0.05 * span:
        return None
    return v_norm((0.0, off[0], off[1]))


def attach_weapon(actor, spec, tag='flowhmr_weapon'):
    # The hero's weapon the way the game holds it (moba_tripo_hero_visuals.lua weapons, OmAnimatedUnitActor): the Tripo
    # static mesh on the hand bone at the authored FRotator(pitch, yaw, roll), cm offset and length scale. The scratch
    # rig is unit-scale centimeters, which is what bNormalizeReferenceBoneScale gives the game.
    mesh = weapon_mesh(spec)
    box = mesh.get_bounding_box()
    result['weapon_length_cm' if tag == 'flowhmr_weapon' else 'weapon2_length_cm'] = round(box.max.x - box.min.x, 2)
    weapon = unreal.EditorLevelLibrary.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
    weapon.static_mesh_component.set_mobility(unreal.ComponentMobility.MOVABLE)
    weapon.static_mesh_component.set_static_mesh(mesh)
    weapon.tags = [tag]
    snap = unreal.AttachmentRule.SNAP_TO_TARGET
    weapon.attach_to_component(actor.skeletal_mesh_component, spec['bone'], snap, snap, snap, False)
    pitch, yaw, roll = spec['rotation_deg']
    rotator = unreal.Quat(*spec['grip_q']).rotator() if spec.get('grip_q') else unreal.Rotator(roll=roll, pitch=pitch, yaw=yaw)
    # scale_xyz: drawn longer along X than its section (flowhmr_clip.lua drawn_spec, 使用者 2026-11-23「武器太粗了」).
    sxyz = spec.get('scale_xyz') or (spec['scale'],) * 3
    weapon.set_actor_relative_transform(unreal.Transform(unreal.Vector(*spec['translation_cm']), rotator,
                                                         unreal.Vector(*sxyz)), False, False)
    # The grip as hung, for the blade turned in the fist per frame (grip_track, weapon_aim grip_aim).
    GRIP_BASE[tag] = (tuple(spec['translation_cm']), tup_q(rotator.quaternion()), tuple(sxyz))
    return weapon


GRIP_BASE = {}


def apply_grip(world, frame):
    # The retarget's grip track (weapon_aim grip_aim, weapon-in-mocap.md 第十五段補充二十一): the weapon turned about the
    # fist's centre by that key's turn, in the hand bone's frame, on top of the grip it was hung with.
    tracks = plan.get('grip_track') or {}
    for key_, tag_ in (('weapon_aim', 'flowhmr_weapon'), ('weapon_aim_2', 'flowhmr_weapon_2')):
        g = tracks.get(key_)
        if not g or tag_ not in GRIP_BASE:
            continue
        k = max(0, min(int(frame), len(g['q']) - 1))
        d = tuple(g['q'][k])
        piv = tuple(g['pivot'])
        t0, q0, s0 = GRIP_BASE[tag_]
        t1 = v_add(piv, q_rot(d, v_sub(t0, piv)))
        q1 = q_mul(d, q0)
        for a_ in unreal.GameplayStatics.get_all_actors_with_tag(world, tag_):
            a_.set_actor_relative_transform(unreal.Transform(unreal.Vector(*t1), unreal.Quat(*q1).rotator(), unreal.Vector(*s0)),
                                            False, False)


def attach_drawn(actor, hero):
    # The weapon as the game draws it where the plan carries one (flowhmr_clip.lua drawn_spec, 使用者 2026-11-19「武器被縮的
    # 太短小了」: the acceptance videos): the same grip point in the palm, the drawn length or a katana's lengthened mesh in
    # the original katana's material. Without it, the motion's weapon (the weapon check's diag). The motion is the retarget's.
    if not plan.get('weapon'):
        # A hero without a weapon (果心居士, 2026-11-23): nothing in the hands; the body check reads the bones only.
        result['weapon_drawn'] = None
        return None
    drawn = plan.get('weapon_drawn')
    shown = attach_weapon(actor, fist_spec(hero, dict(plan['weapon'], **drawn) if drawn else plan['weapon']))
    if drawn and drawn.get('material_like'):
        like = weapon_mesh(dict(plan['weapon'], mesh=drawn['material_like']))
        for i_ in range(like.get_num_sections(0)):
            shown.static_mesh_component.set_material(i_, like.get_material(i_))
    result['weapon_drawn'] = {k_: drawn.get(k_) for k_ in ('mesh', 'scale', 'scale_xyz')} if drawn else None
    # The second weapon in the other hand (styles.OFFHAND), drawn the same way (weapon_drawn2: a set weapon's game size).
    if plan.get('weapon2'):
        drawn2 = plan.get('weapon_drawn2')
        second = attach_weapon(actor, fist_spec(hero, dict(plan['weapon2'], **drawn2) if drawn2 else plan['weapon2']), 'flowhmr_weapon_2')
        if drawn2 and drawn2.get('material_like'):
            like = weapon_mesh(dict(plan['weapon2'], mesh=drawn2['material_like']))
            for i_ in range(like.get_num_sections(0)):
                second.static_mesh_component.set_material(i_, like.get_material(i_))
    return shown


def clip_facing(anim):
    # Where the body faces at the clip's first frame (yaw of the feet's foot -> ball steps, degrees), in its own component
    # space: a clip need not face where its rig's rest pose does.
    pose = anim_pose(anim, 0)
    fx = fy = 0.0
    for side in ('l', 'r'):
        foot = unreal.AnimPoseExtensions.get_bone_pose(pose, 'foot_' + side, unreal.AnimPoseSpaces.WORLD).translation
        ball = unreal.AnimPoseExtensions.get_bone_pose(pose, 'ball_' + side, unreal.AnimPoseSpaces.WORLD).translation
        n = math.hypot(ball.x - foot.x, ball.y - foot.y)
        if n > 1e-4:
            fx, fy = fx + (ball.x - foot.x) / n, fy + (ball.y - foot.y) / n
    return math.degrees(math.atan2(fy, fx)) if math.hypot(fx, fy) > 0.1 else 90.0


def rig_facing(key, anim):
    # Where the rig's rest pose faces (retarget measured it from the feet), the way the game turns a unit to its target
    # and plays the clip as is. Turning each clip by its own first frame would hide where the bake faced the strike.
    value = plan.get(key)
    return value if value is not None else clip_facing(anim)


def apply_pose(comp, anim, frame):
    # Straight on the component's AnimSingleNodeInstance: paused at the frame's time.
    inst = comp.get_anim_instance()
    inst.set_animation_asset(anim, False, 0.0)
    inst.set_playing(False)
    inst.set_position(min(frame / 30.0, anim.get_play_length()), False)


def diag_capture():
    # The weapon check's records (scripts/flowhmr_diag_capture.py, B session's file), loaded beside this script.
    if getattr(diag_capture, 'module', None):
        return diag_capture.module
    import importlib.util
    here = os.path.dirname(os.environ.get('OM_FLOWHMR_RETARGET_SCRIPT') or os.path.abspath(__file__))
    spec = importlib.util.spec_from_file_location('flowhmr_diag_capture', os.path.join(here, 'flowhmr_diag_capture.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    diag_capture.module = module
    return module


def render():
    # Runs in the full editor (UnrealEditor -RenderOffscreen, started from the scratch project's init_unreal.py), not a
    # commandlet, whose world never ticks. Build the scene in the editor world, start Simulate, then step on Slate ticks:
    # pose, let a few frames go by, capture, export; quit the editor when done.
    hero = unreal.load_asset(plan['hero_mesh'])
    library = unreal.load_asset(plan['library_mesh'])
    out_anim = unreal.load_asset(plan['retargeted_clip'])
    src_anim = unreal.load_asset(plan['source_clip'])
    unreal.EditorLoadingAndSavingUtils.new_blank_map(False)
    spawn = unreal.EditorLevelLibrary.spawn_actor_from_class
    sun = spawn(unreal.DirectionalLight, unreal.Vector(0, 0, 500), unreal.Rotator(roll=0, pitch=-40, yaw=-60))
    sun.light_component.set_intensity(4.0)
    for x, y in ((300, 400), (-300, 400), (400, -200)):
        fill = spawn(unreal.PointLight, unreal.Vector(x, y, 220), unreal.Rotator(0, 0, 0))
        fill.light_component.set_intensity(3000.0)
        fill.light_component.set_attenuation_radius(1500.0)
    floor = spawn(unreal.StaticMeshActor, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
    floor.static_mesh_component.set_static_mesh(unreal.load_asset('/Engine/BasicShapes/Plane'))
    floor.set_actor_scale3d(unreal.Vector(8, 8, 1))
    # Both bodies turned to face +Y (the front camera), side by side along X: the hero left, the library mannequin right.
    # Movie mode (demo): the hero alone at the origin, one camera from the front three-quarters, every frame.
    movie = bool(plan.get('movie'))
    diag = plan.get('diag')
    posed = []
    if diag:
        # 持刀診斷 (使用者 2026-11-17「是你武器沒裝好，還是原始影片就是錯的」): every layer apart, each from the front the
        # video saw. clip: the library mannequin playing the FlowHMR bake (no weapon), the hero playing the retargeted clip
        # bare, and the same hero armed the way the game holds it. bind: the hero in its reference pose, armed, whole and
        # around the weapon hand, with the hand bone's and the weapon's frames written to the result for the axis overlay.
        floor.set_actor_scale3d(unreal.Vector(40, 40, 1))
        # The fill lights above stand around the origin: the bodies at +-1500 get their own, the same way.
        for cx in (-1500, 1500):
            for x, y in ((300, 400), (-300, 400), (400, -200)):
                fill = spawn(unreal.PointLight, unreal.Vector(cx + x, y, 220), unreal.Rotator(0, 0, 0))
                fill.light_component.set_intensity(3000.0)
                fill.light_component.set_attenuation_radius(1500.0)
        undo = float(plan.get('bake_facing_deg') or 0.0)
        hero_yaw = 90 - rig_facing('hero_facing_deg', out_anim) + undo
        size = float(plan.get('hero_head_cm') or 170.0)
        lib_size = float(plan.get('library_head_cm') or 157.0)

        # The weapon check's view (scripts/flowhmr_weapon_check.py): turned around the body by diag_yaw degrees, the one
        # whose silhouette matched the video's best (diag 'yaw', flowhmr_diag_capture.py).
        orbit = float(plan.get('diag_yaw') or 0.0)

        # The video's camera pitch where the prop track fitted one (flowhmr_clip.lua render camera_pitch_deg), else 6 degrees
        # down; the camera moves up or down so it still looks at the point the 6-degree one did (巡檢 2026-11-18 (a)).
        # Behind OM_DIAG_TRACK_PITCH=1 until the sampled before/after comparison is through (巡檢 2026-11-18).
        cam_pitch = plan.get('camera_pitch_deg') if os.environ.get('OM_DIAG_TRACK_PITCH') == '1' else None
        cam_pitch = -6.0 if cam_pitch is None else max(-35.0, min(15.0, float(cam_pitch)))
        result['camera_pitch_deg'] = round(cam_pitch, 2)

        def front_cam(tag, x, height, reach, turn=None):
            dist = 0.9 * 1.15 * reach / math.tan(math.radians(19.3))
            phi = math.radians(orbit if turn is None else turn)
            aim_z = 0.62 * height - dist * math.tan(math.radians(6.0))
            z = aim_z - dist * math.tan(math.radians(cam_pitch))
            return (tag, unreal.Vector(x + dist * math.sin(phi), dist * math.cos(phi), z),
                    unreal.Rotator(roll=0, pitch=cam_pitch, yaw=-90 - math.degrees(phi)))
        if diag == 'yaw':
            # The bare hero alone from every 10 degrees around it, for the silhouette match.
            posed_actor(unreal.Vector(0, 0, 0), hero_yaw, hero, out_anim, 'flowhmr_hero')
            posed = [('flowhmr_hero', out_anim)]
            cameras = tuple(front_cam(f'y{t:03d}', 0, size, size, t) for t in range(0, 360, 10))
        elif diag == 'clip':
            lib_actor = posed_actor(unreal.Vector(-1500, 0, 0), 90 - rig_facing('library_facing_deg', src_anim) + undo, library, src_anim, 'flowhmr_library')
            posed_actor(unreal.Vector(0, 0, 0), hero_yaw, hero, out_anim, 'flowhmr_hero')
            armed = posed_actor(unreal.Vector(1500, 0, 0), hero_yaw, hero, out_anim, 'flowhmr_armed')
            attach_drawn(armed, hero)
            result['diag_rest'] = diag_capture().rest(hero.skeleton, (plan.get('weapon') or {}).get('bone', 'hand_r'), ref_global)  # flowhmr_diag_capture.py
            # Both wrists' reference (B 2026-12-18, 巡檢 showreel-workflow 10.1: two-handed weapons and two pistols report both).
            for side_ in ('hand_r', 'hand_l'):
                if side_ not in result['diag_rest']:
                    result['diag_rest'].update(diag_capture().rest(hero.skeleton, side_, ref_global))
            posed = [('flowhmr_library', src_anim), ('flowhmr_hero', out_anim), ('flowhmr_armed', out_anim)]
            cameras = (front_cam('lib', -1500, lib_size, lib_size), front_cam('bare', 0, size, size), front_cam('armed', 1500, size, size))
        else:
            actor = unreal.EditorLevelLibrary.spawn_actor_from_class(unreal.SkeletalMeshActor, unreal.Vector(0, 0, 0), unreal.Rotator(roll=0, pitch=0, yaw=hero_yaw))
            actor.tags = ['flowhmr_hero']
            actor.skeletal_mesh_component.set_skinned_asset_and_update(hero, True)
            spec = fist_spec(hero, plan['weapon'])
            attach_weapon(actor, spec)
            result['bind_spec'] = {k: spec[k] for k in ('bone', 'scale', 'translation_cm', 'rotation_deg', 'grip', 'center_z') if k in spec}
            result['bind_spec']['grip_q'] = spec.get('grip_q')
            # The weapon hand in the reference pose, in the world (the actor's yaw on the component-space pose).
            _, ref = ref_global(hero.skeleton)
            hand = unreal.AnimPoseExtensions.get_bone_pose(ref, plan['weapon']['bone'], unreal.AnimPoseSpaces.WORLD).translation
            yaw = math.radians(hero_yaw)
            hx, hy = hand.x * math.cos(yaw) - hand.y * math.sin(yaw), hand.x * math.sin(yaw) + hand.y * math.cos(yaw)
            near = 70.0
            cameras = (front_cam('front', 0, size, size * 1.1),
                       ('side', unreal.Vector(0.9 * 1.15 * size * 1.1 / math.tan(math.radians(19.3)), 0, 0.62 * size), unreal.Rotator(roll=0, pitch=-6, yaw=180)),
                       ('front_hand', unreal.Vector(hx, hy + near, hand.z), unreal.Rotator(roll=0, pitch=0, yaw=-90)),
                       ('side_hand', unreal.Vector(hx + near, hy, hand.z), unreal.Rotator(roll=0, pitch=0, yaw=180)))
    elif movie:
        video_view = bool(plan.get('video_view'))
        # The bake turned the motion by facing_deg about Blender's Z (flowhmr_to_library.py); Unreal's Y is Blender's -Y,
        # so undoing it is a yaw of +facing_deg here. The rig front then faces the camera the way the person faced the video's.
        undo = float(plan.get('bake_facing_deg') or 0.0) if video_view else 0.0
        actor = posed_actor(unreal.Vector(0, 0, 0), 90 - rig_facing('hero_facing_deg', out_anim) + undo, hero, out_anim, 'flowhmr_hero')
        if plan.get('weapon'):
            attach_drawn(actor, hero)
        # Framed by the hero's standing head height: about 1.8x it fits the view (50 deg horizontal, 4:3) with room
        # for swings; heroes range from chibi (~75 cm) to full size.
        size = float(plan.get('hero_head_cm') or 170.0)
        dist = 0.9 * 1.15 * size / math.tan(math.radians(19.3))
        dx, dy = (0.0, 1.0) if video_view else (190 / 355.0, 300 / 355.0)
        cameras = (('movie', unreal.Vector(dx * dist, dy * dist, 0.62 * size),
                    unreal.Rotator(roll=0, pitch=-6, yaw=math.degrees(math.atan2(-dy, -dx)))),)
    else:
        actor = posed_actor(unreal.Vector(-50, 0, 0), 90 - rig_facing('hero_facing_deg', out_anim), hero, out_anim, 'flowhmr_hero')
        if plan.get('weapon'):
            attach_weapon(actor, fist_spec(hero, plan['weapon']))
        posed_actor(unreal.Vector(60, 0, 0), 90 - rig_facing('library_facing_deg', src_anim), library, src_anim, 'flowhmr_library')
        cameras = (('front', unreal.Vector(0, 430, 110), unreal.Rotator(roll=0, pitch=-8, yaw=-90)),
                   ('side', unreal.Vector(470, 0, 110), unreal.Rotator(roll=0, pitch=-8, yaw=180)))
    for tag, loc, rot in cameras:
        cap = spawn(unreal.SceneCapture2D, loc, rot)
        cap.tags = ['flowhmr_cam_' + tag]
        cc = cap.capture_component2d
        cc.fov_angle = 50
        cc.capture_every_frame, cc.capture_on_movement = False, False
    os.makedirs(plan['out_dir'], exist_ok=True)
    unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).editor_play_simulate()
    editor = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    stills = []
    state = {'wait': 0, 'index': 0, 'boot': 0, 'jobs': None}

    def tagged(game, tag):
        found = unreal.GameplayStatics.get_all_actors_with_tag(game, tag)
        assert found, 'nothing tagged ' + tag + ' in the simulate world'
        return found[0]

    def finish(error=None):
        unreal.unregister_slate_post_tick_callback(state['handle'])
        result['stills'] = stills
        result['out_dir'] = plan['out_dir']
        result['success'] = error is None
        if error:
            result['error'] = error
        write_result()
        try:
            unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).editor_request_end_play()
        finally:
            unreal.SystemLibrary.quit_editor()

    def setup(game):
        # The render target belongs to the game world too: one made in the editor world is duplicated into Simulate,
        # and exporting the editor's copy reads an image nobody drew.
        rt = unreal.RenderingLibrary.create_render_target2d(game, 960, 720, unreal.TextureRenderTargetFormat.RTF_RGBA8)
        cams = []
        for tag, _, _ in cameras:
            cc = tagged(game, 'flowhmr_cam_' + tag).capture_component2d
            cc.texture_target = rt
            if diag == 'yaw':
                # The hero alone on black: its silhouette (flowhmr_weapon_check.py --align).
                cc.set_editor_property('primitive_render_mode', unreal.SceneCapturePrimitiveRenderMode.PRM_USE_SHOW_ONLY_LIST)
                cc.set_editor_property('show_only_actors', [tagged(game, 'flowhmr_hero')])
            cams.append((tag, cc))
        jobs = []
        for frame in plan['frames']:
            jobs.append(('pose', frame))
            for tag, cc in cams:
                jobs.append(('shot', frame, tag, cc, unreal.SceneCaptureSource.SCS_FINAL_COLOR_LDR, 'lit'))
        state.update(jobs=jobs, game=game, rt=rt, hero=tagged(game, 'flowhmr_hero').skeletal_mesh_component,
                     library=None if movie or diag else tagged(game, 'flowhmr_library').skeletal_mesh_component,
                     posed=[(tagged(game, t).skeletal_mesh_component, a) for t, a in posed])
        if diag:
            # Where everything is, for the axis overlay (flowhmr_diag_video.py projects these with each camera).
            def xf(t):
                q = t.rotation
                return {'p': tup_v(t.translation), 'q': tup_q(q),
                        'x': tup_v(q.get_axis_x()), 'y': tup_v(q.get_axis_y()), 'z': tup_v(q.get_axis_z())}
            frames_ = {}
            if diag == 'bind':
                comp = state['hero']
                frames_['hand'] = xf(comp.get_socket_transform(plan['weapon']['bone'], unreal.RelativeTransformSpace.RTS_WORLD))
                weapon = tagged(game, 'flowhmr_weapon').static_mesh_component
                frames_['weapon'] = xf(weapon.get_world_transform())
                box = weapon.get_editor_property('static_mesh').get_bounding_box()
                frames_['weapon_box'] = {'min': tup_v(box.min), 'max': tup_v(box.max)}
                fist = fist_frame(unreal.load_asset(plan['hero_mesh']), plan['weapon']['bone'])
                if fist:
                    frames_['fist'] = fist
            frames_['cameras'] = {}
            for tag, cc in cams:
                t = cc.get_world_transform()
                frames_['cameras'][tag] = dict(xf(t), fov=cc.fov_angle, w=960, h=720)
            result['diag_frames'] = frames_

    def tick(_delta):
        try:
            if state['jobs'] is None:
                # Simulate starts on a later tick; then a few seconds for shaders and textures.
                game = editor.get_game_world()
                state['boot'] += 1
                assert state['boot'] < 3000, 'Simulate never started'
                if game is None:
                    return
                setup(game)
                state['wait'] = 240
                return
            if state['wait'] > 0:
                state['wait'] -= 1
                return
            if state['index'] >= len(state['jobs']):
                finish()
                return
            job = state['jobs'][state['index']]
            state['index'] += 1
            if job[0] == 'pose':
                if diag:
                    for comp, anim in state['posed']:
                        apply_pose(comp, anim, job[1])
                    apply_grip(state['game'], job[1])
                    # The weapon out of the hands (styles.WEAPON_DROP): hidden from that key, as the game hides it.
                    hide_from = plan.get('weapon_hide_from')
                    if hide_from is not None:
                        for tag_ in ('flowhmr_weapon', 'flowhmr_weapon_2'):
                            for a_ in unreal.GameplayStatics.get_all_actors_with_tag(state['game'], tag_):
                                a_.set_actor_hidden_in_game(job[1] >= hide_from)
                    state['wait'] = 4
                    return
                apply_pose(state['hero'], out_anim, job[1])
                apply_grip(state['game'], job[1])
                if state['library']:
                    apply_pose(state['library'], src_anim, job[1])
                state['wait'] = 4 if movie else 10
                return
            _, frame, tag, cc, source, suffix = job
            probe = result.setdefault('pose_probe', {})
            if str(frame) not in probe:
                # What the posed components hold at this frame (cm, world z): the bodies the camera sees.
                probe[str(frame)] = {who: {b: round(c.get_socket_location(b).z, 1) for b in ('Head', 'hand_r', 'hand_l', 'pelvis')}
                                     for who, c in (('hero', state['hero']), ('library', state['library'])) if c}
            if diag == 'clip' and tag == 'armed' and str(frame) not in result.setdefault('diag_armed', {}):
                result['diag_armed'][str(frame)] = diag_capture().armed(  # flowhmr_diag_capture.py
                    tagged(state['game'], 'flowhmr_weapon').static_mesh_component if plan.get('weapon') else None,
                    tagged(state['game'], 'flowhmr_armed').skeletal_mesh_component,
                    (plan.get('weapon') or {}).get('bone', 'hand_r'), float((plan.get('weapon') or {}).get('center_z') or 0.0))
                # The second weapon (styles.OFFHAND) the same way, its hand first: the weapon check --offhand reads it.
                if plan.get('weapon2'):
                    result.setdefault('diag_armed_2', {})[str(frame)] = diag_capture().armed(
                        tagged(state['game'], 'flowhmr_weapon_2').static_mesh_component,
                        tagged(state['game'], 'flowhmr_armed').skeletal_mesh_component,
                        plan['weapon2']['bone'], float(plan['weapon2'].get('center_z') or 0.0))
                # Both fists in their hand bones' frames (fist_frame), once: the weapon check puts the game's palms on the
                # hilt with them (使用者 2026-11-19 佐佐木 Cast「當前武器在哪隻手或是雙手」: the two-handed left fist off the hilt).
                if 'fist_frames' not in result:
                    mesh_ = unreal.load_asset(plan['hero_mesh'])
                    result['fist_frames'] = {h_: fist_frame(mesh_, h_) for h_ in ('hand_l', 'hand_r')}
            if state.get('captured') != state['index']:
                # Capture on this tick; export a few ticks later, once the renderer has drawn it.
                cc.capture_source = source
                cc.capture_scene()
                state['captured'] = state['index']
                state['index'] -= 1
                state['wait'] = 3
                return
            name = f"{plan['hero']}_{frame:03d}_{tag}_{suffix}"
            unreal.RenderingLibrary.export_render_target(state['game'], state['rt'], plan['out_dir'], name + '.png')
            stills.append(name + '.png')
            state['wait'] = 1
        except Exception:
            finish(traceback.format_exc())

    state['handle'] = unreal.register_slate_post_tick_callback(tick)


def write_result():
    with open(plan['result'], 'w', encoding='utf-8') as f:
        json.dump(result, f, indent=1)
    unreal.log('OM_FLOWHMR_RETARGET done success=%s' % result.get('success'))


if plan['mode'] == 'retarget':
    try:
        retarget()
        result['success'] = True
    except Exception:
        result['success'] = False
        result['error'] = traceback.format_exc()
    write_result()
else:
    # Started from the scratch project's init_unreal.py, before the editor world is up: set the scene up a few ticks later.
    boot = {'ticks': 60}

    def start(_delta):
        boot['ticks'] -= 1
        if boot['ticks'] > 0:
            return
        unreal.unregister_slate_post_tick_callback(boot['handle'])
        try:
            render()
        except Exception:
            result['success'] = False
            result['error'] = traceback.format_exc()
            write_result()
            unreal.SystemLibrary.quit_editor()

    boot['handle'] = unreal.register_slate_post_tick_callback(start)
