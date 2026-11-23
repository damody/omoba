# What `flowhmr_clip.lua diag` records for the weapon check (scripts/flowhmr_weapon_check.py), loaded by
# scripts/flowhmr_ue_retarget.py render() inside the Unreal editor. Kept apart so the retarget script stays with the
# weapon-in-mocap work (巡檢 2026-11-17: two sessions must not edit one file).
#   rest(...)   the weapon hand and its forearm in the reference pose: the wrist's zero for the bend and twist check.
#   armed(...)  per frame, the mounted weapon's two ends along its length (mesh X at the shaft's height) in the world, and
#               the weapon hand, forearm and upper arm (使用者 2026-11-17「不需要 AI 的檢查方法」「每0.1秒一格」), the other
#               hand and the chest, and the weapon mesh's world axes (a bow's string side, 2026-11-17 弓正反面).
import unreal


def _v(v):
    return (v.x, v.y, v.z)


def _q(q):
    return (q.x, q.y, q.z, q.w)


def rest(hero_skeleton, bone, ref_global):
    _, ref_pose = ref_global(hero_skeleton)
    side = bone[-2:]
    out = {}
    for b in (bone, 'lowerarm' + side):
        bt = unreal.AnimPoseExtensions.get_bone_pose(ref_pose, b, unreal.AnimPoseSpaces.WORLD)
        out[b] = {'p': _v(bt.translation), 'q': _q(bt.rotation)}
    return out


def armed(weapon_comp, body_comp, bone, center_z):
    # weapon_comp None: a hero without a weapon (果心居士, 2026-11-23 B 派工): the body only, for flowhmr_body_check.py.
    if weapon_comp is not None:
        t = weapon_comp.get_world_transform()
        box = weapon_comp.get_editor_property('static_mesh').get_bounding_box()
        ends = [t.transform_location(unreal.Vector(x, 0.0, center_z)) for x in (box.min.x, box.max.x)]
    side = bone[-2:]
    bones = {}
    for b in (bone, 'lowerarm' + side, 'upperarm' + side):
        bt = body_comp.get_socket_transform(b, unreal.RelativeTransformSpace.RTS_WORLD)
        bones[b] = {'p': _v(bt.translation), 'q': _q(bt.rotation)}
    # The mesh's own axes in the world and the body around it (2026-11-17 弓正反面): a bow's string is on its mesh +Z side,
    # so the check can tell whether the string faces the archer (the drawing hand, the chest) or away.
    other = 'hand_l' if side == '_r' else 'hand_r'
    # The whole body too (身體姿勢比對, 巡檢 2026-11-18 本多 Critical「這幀武器對了 動作錯誤」): appended after the weapon's
    # arm, which stays first (the check reads the first hand as the weapon hand).
    body = ('pelvis', 'neck_01', 'head', 'upperarm_l', 'lowerarm_l', 'hand_l', 'upperarm_r', 'lowerarm_r', 'hand_r',
            'thigh_l', 'calf_l', 'foot_l', 'thigh_r', 'calf_r', 'foot_r')
    for b in (other, 'spine_03') + tuple(x for x in body if x not in bones and x != other):
        try:
            bt = body_comp.get_socket_transform(b, unreal.RelativeTransformSpace.RTS_WORLD)
            bones[b] = {'p': _v(bt.translation), 'q': _q(bt.rotation)}
        except Exception:
            pass
    if weapon_comp is None:
        return {'bones': bones}
    o = t.transform_location(unreal.Vector(0.0, 0.0, 0.0))
    axes = {}
    for name, v in (('x', unreal.Vector(1.0, 0.0, 0.0)), ('y', unreal.Vector(0.0, 1.0, 0.0)), ('z', unreal.Vector(0.0, 0.0, 1.0))):
        w = t.transform_location(v)
        d = (w.x - o.x, w.y - o.y, w.z - o.z)
        n = (d[0] ** 2 + d[1] ** 2 + d[2] ** 2) ** 0.5 or 1.0
        axes[name] = (d[0] / n, d[1] / n, d[2] / n)
    return {'min_x': _v(ends[0]), 'max_x': _v(ends[1]), 'bones': bones, 'axes': axes}
