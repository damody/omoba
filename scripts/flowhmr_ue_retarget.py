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


def attach_weapon(actor, spec):
    # The hero's weapon the way the game holds it (moba_tripo_hero_visuals.lua weapons, OmAnimatedUnitActor): the Tripo
    # static mesh on the hand bone at the authored FRotator(pitch, yaw, roll), cm offset and length scale. The scratch
    # rig is unit-scale centimeters, which is what bNormalizeReferenceBoneScale gives the game.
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
    box = mesh.get_bounding_box()
    result['weapon_length_cm'] = round(box.max.x - box.min.x, 2)
    weapon = unreal.EditorLevelLibrary.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
    weapon.static_mesh_component.set_mobility(unreal.ComponentMobility.MOVABLE)
    weapon.static_mesh_component.set_static_mesh(mesh)
    weapon.tags = ['flowhmr_weapon']
    snap = unreal.AttachmentRule.SNAP_TO_TARGET
    weapon.attach_to_component(actor.skeletal_mesh_component, spec['bone'], snap, snap, snap, False)
    pitch, yaw, roll = spec['rotation_deg']
    weapon.set_actor_relative_transform(unreal.Transform(unreal.Vector(*spec['translation_cm']),
                                                         unreal.Rotator(roll=roll, pitch=pitch, yaw=yaw),
                                                         unreal.Vector(spec['scale'], spec['scale'], spec['scale'])), False, False)
    return weapon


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


def apply_pose(comp, anim, frame):
    # Straight on the component's AnimSingleNodeInstance: paused at the frame's time.
    inst = comp.get_anim_instance()
    inst.set_animation_asset(anim, False, 0.0)
    inst.set_playing(False)
    inst.set_position(min(frame / 30.0, anim.get_play_length()), False)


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
    if movie:
        actor = posed_actor(unreal.Vector(0, 0, 0), 90 - clip_facing(out_anim), hero, out_anim, 'flowhmr_hero')
        if plan.get('weapon'):
            attach_weapon(actor, plan['weapon'])
        # Framed by the hero's standing head height: about 1.8x it fits the view (50 deg horizontal, 4:3) with room
        # for swings; heroes range from chibi (~75 cm) to full size.
        size = float(plan.get('hero_head_cm') or 170.0)
        dist = 0.9 * 1.15 * size / math.tan(math.radians(19.3))
        dx, dy = 190 / 355.0, 300 / 355.0
        cameras = (('movie', unreal.Vector(dx * dist, dy * dist, 0.62 * size),
                    unreal.Rotator(roll=0, pitch=-6, yaw=math.degrees(math.atan2(-dy, -dx)))),)
    else:
        actor = posed_actor(unreal.Vector(-50, 0, 0), 90 - clip_facing(out_anim), hero, out_anim, 'flowhmr_hero')
        if plan.get('weapon'):
            attach_weapon(actor, plan['weapon'])
        posed_actor(unreal.Vector(60, 0, 0), 90 - clip_facing(src_anim), library, src_anim, 'flowhmr_library')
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
            cams.append((tag, cc))
        jobs = []
        for frame in plan['frames']:
            jobs.append(('pose', frame))
            for tag, cc in cams:
                jobs.append(('shot', frame, tag, cc, unreal.SceneCaptureSource.SCS_FINAL_COLOR_LDR, 'lit'))
        state.update(jobs=jobs, game=game, rt=rt, hero=tagged(game, 'flowhmr_hero').skeletal_mesh_component,
                     library=None if movie else tagged(game, 'flowhmr_library').skeletal_mesh_component)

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
                apply_pose(state['hero'], out_anim, job[1])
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
