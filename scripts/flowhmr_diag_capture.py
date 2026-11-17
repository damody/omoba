# What `flowhmr_clip.lua diag` records for the weapon check (scripts/flowhmr_weapon_check.py), loaded by
# scripts/flowhmr_ue_retarget.py render() inside the Unreal editor. Kept apart so the retarget script stays with the
# weapon-in-mocap work (巡檢 2026-11-17: two sessions must not edit one file).
#   rest(...)   the weapon hand and its forearm in the reference pose: the wrist's zero for the bend and twist check.
#   armed(...)  per frame, the mounted weapon's two ends along its length (mesh X at the shaft's height) in the world, and
#               the weapon hand, forearm and upper arm (使用者 2026-11-17「不需要 AI 的檢查方法」「每0.1秒一格」).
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
    t = weapon_comp.get_world_transform()
    box = weapon_comp.get_editor_property('static_mesh').get_bounding_box()
    ends = [t.transform_location(unreal.Vector(x, 0.0, center_z)) for x in (box.min.x, box.max.x)]
    side = bone[-2:]
    bones = {}
    for b in (bone, 'lowerarm' + side, 'upperarm' + side):
        bt = body_comp.get_socket_transform(b, unreal.RelativeTransformSpace.RTS_WORLD)
        bones[b] = {'p': _v(bt.translation), 'q': _q(bt.rotation)}
    return {'min_x': _v(ends[0]), 'max_x': _v(ends[1]), 'bones': bones}
