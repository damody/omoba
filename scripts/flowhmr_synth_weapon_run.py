# A weapon hero's run: the library's run cycle with the weapon arm held from the hero's own FlowHMR walk (Fh_*_Move),
# so the blade or haft is carried the way the video carries it while the legs run (巡檢 2026-11-17: the game plays the
# library Jog_Fwd_Loop for the armed heroes since e5e72735, whose free arm swings the weapon; FlowHMR's own walk slides).
# The weapon's direction itself comes afterwards from the walk video (flowhmr_clip.lua weapon-run, prop track of the
# held frame, flowhmr_ue_retarget.py weapon_aim). Built on scripts/flowhmr_synth_bow_run.py.
#
#   blender -b --python-exit-code 1 -P scripts/flowhmr_synth_weapon_run.py -- --library <animation_library.fbx>
#           --run Jog_Fwd_Loop --hold <baked/Fh_DateMasamune_Move.fbx> --hold-frame 30 --side r --out <fbx> --report <json>
import argparse
import json
import math
import sys

import bpy
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
parser = argparse.ArgumentParser()
parser.add_argument('--library', required=True)
parser.add_argument('--run', default='Jog_Fwd_Loop', help='the library action whose body runs')
parser.add_argument('--hold', required=True, help='baked FlowHMR walk whose weapon arm is held')
parser.add_argument('--hold-frame', type=int, default=30)
parser.add_argument('--side', default='r', help='the weapon hand')
parser.add_argument('--aim-from', default=None, help='recorded in the report: the walk clip the weapon direction is measured on')
parser.add_argument('--out', required=True)
parser.add_argument('--report')
args = parser.parse_args(argv)

bpy.ops.import_scene.fbx(filepath=args.library, ignore_leaf_bones=False)
library = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
run = next(a for a in bpy.data.actions if a.name.endswith('|' + args.run))
before = set(bpy.data.objects)
bpy.ops.import_scene.fbx(filepath=args.hold, ignore_leaf_bones=False)
holder = next(o for o in bpy.data.objects if o.type == 'ARMATURE' and o not in before)
assert holder.animation_data and holder.animation_data.action, args.hold + ' has no action'

# The arm from the clavicle down, fingers included.
side = '_' + args.side
root = library.data.bones['clavicle' + side]
arm = [root.name] + [b.name for b in root.children_recursive]
scene = bpy.context.scene
scene.frame_set(args.hold_frame)
held = {name: holder.pose.bones[name].matrix_basis.copy() for name in arm if name in holder.pose.bones}
assert 'hand' + side in held, 'the held clip has no hand' + side
# The arm's own direction in the armature, not under the spine: the run leans the torso forward and would carry a
# bone-local arm (and the bow) with it, 60-80 degrees off upright (measured on 稻姬 and 玉子).
held_dir = {name: holder.pose.bones[name].matrix.to_quaternion() for name in arm if name in holder.pose.bones}
chain = [n for n in ['clavicle' + side, 'upperarm' + side, 'lowerarm' + side, 'hand' + side] if n in held_dir]

start, end = (int(round(v)) for v in run.frame_range)
library.animation_data_create()


def play(action):
    # Blender 4.4+ slotted actions: an action assigned without its slot animates nothing, and the run came out as the
    # rest pose (right arm straight out, feet still) with only the held arm posed (2026-11-16 驗收 r1g 嚴 1).
    library.animation_data.action = action
    if hasattr(library.animation_data, 'action_slot') and not library.animation_data.action_slot and action.slots:
        library.animation_data.action_slot = action.slots[0]


play(run)
out = bpy.data.actions.new(name='Armature|Armature|' + bpy.path.display_name_from_filepath(args.out))
frames = []
for f in range(start, end + 1):
    scene.frame_set(f)
    for name in arm:
        if name in held: library.pose.bones[name].matrix_basis = held[name]
    # Down the chain: each bone turned to the held direction, its head where the running body puts it.
    for name in chain:
        bpy.context.view_layer.update()
        pb = library.pose.bones[name]
        m = pb.matrix.copy()
        loc = m.to_translation()
        pb.matrix = Matrix.Translation(loc) @ held_dir[name].to_matrix().to_4x4()
    bpy.context.view_layer.update()
    frames.append({pb.name: pb.matrix_basis.copy() for pb in library.pose.bones})
    play(run)
# The run's body must move: a still clip is the rest pose leaking through (see play).
spread = max((frames[k][b].to_quaternion().rotation_difference(frames[0][b].to_quaternion())).angle
             for k in range(len(frames)) for b in ('thigh_l', 'upperarm_r') if b in frames[0])
assert spread > 0.2, 'the run does not move (spread %.3f rad): its action was not evaluated' % spread
library.animation_data.action = None
library.animation_data.action = out
for k, pose in enumerate(frames):
    for pb in library.pose.bones:
        loc, rot, scale = pose[pb.name].decompose()
        pb.location, pb.scale = loc, scale
        pb.rotation_mode = 'QUATERNION'
        pb.rotation_quaternion = rot
        for path in ('location', 'rotation_quaternion', 'scale'):
            pb.keyframe_insert(path, frame=k)

for obj in list(bpy.data.objects):
    if obj is not library:
        bpy.data.objects.remove(obj)
for action in list(bpy.data.actions):
    if action is not out:
        bpy.data.actions.remove(action)
n = len(frames)
scene.render.fps = 30
scene.frame_start, scene.frame_end = 0, n - 1
bpy.ops.object.select_all(action='DESELECT')
library.select_set(True)
bpy.context.view_layer.objects.active = library
bpy.ops.export_scene.fbx(filepath=args.out, use_selection=True, object_types={'ARMATURE'}, add_leaf_bones=False, bake_anim=True,
                         bake_anim_use_all_actions=False, bake_anim_use_nla_strips=False, bake_anim_force_startend_keying=True,
                         bake_anim_simplify_factor=0.0)
if args.report:
    with open(args.report, 'w', encoding='utf-8') as f:
        json.dump({'schema': 'omoba.flowhmr-bake.v1', 'synthetic': 'weapon_run', 'aim_from': args.aim_from, 'side': args.side, 'out': args.out, 'frames': n, 'fps': 30,
                   'first': 0, 'last': n - 1, 'probe_frame': n // 2, 'loop': {'first': 0, 'last': n - 1},
                   'run': args.run, 'hold': args.hold, 'hold_frame': args.hold_frame, 'held_bones': sorted(held)},
                  f, indent=1, ensure_ascii=False)
print('OM_FLOWHMR weapon_run frames %d held %d bones' % (n, len(held)))
