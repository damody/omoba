# Run by UnrealEditor-Cmd -run=pythonscript inside the scratch project that scripts/flowhmr_clip.lua verify-ue
# creates under target/flowhmr/ue-verify (never omfue). Imports the CC0 library mesh, imports each baked FlowHMR
# clip onto its skeleton, and reads back frame count, length and a few bone positions at the bake's probe frame,
# so the Lua side can compare them with what Blender wrote.
#
# Plan (env OM_FLOWHMR_VERIFY_PLAN): {"library": fbx, "clips": [{"name", "fbx", "probe_frame"}], "result": json}
import json
import os
import traceback

import unreal

CHAINS = {
    'pelvis': ['root', 'pelvis'],
    'Head': ['root', 'pelvis', 'spine_01', 'spine_02', 'spine_03', 'neck_01', 'Head'],
    'hand_r': ['root', 'pelvis', 'spine_01', 'spine_02', 'spine_03', 'clavicle_r', 'upperarm_r', 'lowerarm_r', 'hand_r'],
    'hand_l': ['root', 'pelvis', 'spine_01', 'spine_02', 'spine_03', 'clavicle_l', 'upperarm_l', 'lowerarm_l', 'hand_l'],
    'foot_l': ['root', 'pelvis', 'thigh_l', 'calf_l', 'foot_l'],
}


def import_task(source, destination, options):
    task = unreal.AssetImportTask()
    task.filename = source
    task.destination_path = destination
    task.automated = True
    task.replace_existing = True
    task.save = True
    task.options = options
    unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks([task])
    return [unreal.load_asset(p) for p in task.imported_object_paths]


def component_position(anim, bone, frame):
    total = unreal.Transform()
    for name in CHAINS[bone]:
        local = unreal.AnimationLibrary.get_bone_pose_for_frame(anim, name, frame, False)
        total = local.multiply(total)  # child-to-parent first, then up the chain
    return [round(v, 2) for v in (total.translation.x, total.translation.y, total.translation.z)]


plan = json.load(open(os.environ['OM_FLOWHMR_VERIFY_PLAN'], encoding='utf-8'))
result = {'schema': 'omoba.flowhmr-ue-verify.v1', 'engine': unreal.SystemLibrary.get_engine_version(), 'clips': []}
try:
    mesh_options = unreal.FbxImportUI()
    mesh_options.import_mesh = True
    mesh_options.import_as_skeletal = True
    mesh_options.import_animations = False
    mesh_options.import_materials = False
    mesh_options.import_textures = False
    mesh_options.mesh_type_to_import = unreal.FBXImportType.FBXIT_SKELETAL_MESH
    imported = import_task(plan['library'], '/Game/FlowhmrVerify/Library', mesh_options)
    mesh = next(a for a in imported if isinstance(a, unreal.SkeletalMesh))
    skeleton = mesh.skeleton
    result['skeleton'] = skeleton.get_path_name()
    for clip in plan['clips']:
        anim_options = unreal.FbxImportUI()
        anim_options.import_mesh = False
        anim_options.import_animations = True
        anim_options.import_as_skeletal = True
        anim_options.skeleton = skeleton
        anim_options.mesh_type_to_import = unreal.FBXImportType.FBXIT_ANIMATION
        anim_options.anim_sequence_import_data.set_editor_property('import_bone_tracks', True)
        assets = import_task(clip['fbx'], '/Game/FlowhmrVerify/Clips', anim_options)
        anims = [a for a in assets if isinstance(a, unreal.AnimSequence)]
        row = {'name': clip['name'], 'imported': [a.get_path_name() for a in assets]}
        if anims:
            anim = anims[0]
            row['frames'] = unreal.AnimationLibrary.get_num_frames(anim)
            row['seconds'] = anim.get_play_length()
            row['bones_tracked'] = len(unreal.AnimationLibrary.get_animation_track_names(anim))
            row['probe_ue_cm'] = {bone: component_position(anim, bone, clip['probe_frame']) for bone in CHAINS}
        result['clips'].append(row)
    result['success'] = True
except Exception:
    result['success'] = False
    result['error'] = traceback.format_exc()
with open(plan['result'], 'w', encoding='utf-8') as f:
    json.dump(result, f, indent=1)
unreal.log('OM_FLOWHMR_VERIFY done success=%s' % result['success'])
