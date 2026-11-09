# Run by Blender (scripts/flowhmr_clip.lua retarget): a rig FBX with its object transforms applied, for the scratch Unreal
# project only (target/flowhmr/ue-verify; Interchange import, no scene-unit conversion).
#
# The Tripo hero rigs carry a 0.01 armature object scale, and the CC0 library rig comes into Unreal with a x100 root;
# Unreal's IK batch retarget strips component scale, so either one retargets at the wrong size. omfue handles this in
# OmCharacterRetargetCommandlet (MakeCentimeterEvaluationMesh / RestoreReferenceScale); the scratch project instead
# imports copies whose bones are at unit scale. The game-facing bake output (target/flowhmr/baked/*.fbx) is untouched.
#
#   blender -b --python-exit-code 1 -P scripts/flowhmr_normalize_rig.py -- <in.fbx> <out.fbx> mesh|clip
#   mesh: armature + meshes, actions dropped, textures embedded;  clip: armature + its single action
import sys

import bpy

source, out, kind = sys.argv[sys.argv.index('--') + 1:]
assert kind in ('mesh', 'clip')
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=source, ignore_leaf_bones=False)
armature = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
keep = None
if kind == 'clip':
    keep = armature.animation_data.action if armature.animation_data else None
    assert keep, 'clip fbx without an action'
    frames = keep.frame_range
for action in list(bpy.data.actions):
    if action is not keep:
        bpy.data.actions.remove(action)
if kind == 'clip':
    for obj in list(bpy.data.objects):
        if obj is not armature:
            bpy.data.objects.remove(obj)
bpy.ops.object.select_all(action='SELECT')
bpy.context.view_layer.objects.active = armature
# Rest pose and keyed pose bones are relative to the armature, so applying its turn and scale keeps the motion.
bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
# Then centimeters throughout: x100 applied to the rest bones and the meshes, the keyed bone locations scaled with them,
# and a 0.01 m scene unit, so the FBX is written in centimeters with every bone at unit scale and Unreal converts nothing.
for obj in bpy.data.objects:
    if obj.parent is None:
        obj.scale = (100.0, 100.0, 100.0)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
if keep:
    for curve in keep.fcurves:
        if curve.data_path.endswith('.location'):
            for point in curve.keyframe_points:
                point.co.y *= 100.0
                point.handle_left.y *= 100.0
                point.handle_right.y *= 100.0
bpy.context.scene.unit_settings.system = 'METRIC'
bpy.context.scene.unit_settings.scale_length = 0.01
print('OM_FLOWHMR rig', kind, armature.name, 'bones', len(armature.data.bones),
      'height', round(max((armature.matrix_world @ b.head_local).z for b in armature.data.bones), 3))
if kind == 'clip':
    bpy.context.scene.render.fps = 30
    bpy.context.scene.frame_start, bpy.context.scene.frame_end = int(frames[0]), int(frames[1])
    bpy.ops.export_scene.fbx(filepath=out, use_selection=False, object_types={'ARMATURE'}, add_leaf_bones=False, bake_anim=True,
                             bake_anim_use_all_actions=False, bake_anim_use_nla_strips=False, bake_anim_force_startend_keying=True,
                             bake_anim_simplify_factor=0.0, apply_scale_options='FBX_SCALE_NONE')
else:
    bpy.ops.export_scene.fbx(filepath=out, use_selection=False, object_types={'ARMATURE', 'MESH'}, add_leaf_bones=False,
                             bake_anim=False, path_mode='COPY', embed_textures=True, apply_scale_options='FBX_SCALE_NONE')
print('OM_FLOWHMR wrote', out)
