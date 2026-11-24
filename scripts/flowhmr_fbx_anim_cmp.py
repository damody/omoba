# Compares the animation in FBX files key by key (B 2026-11-24, 巡檢; from 火槍組's rebake check on 濃姬 AttackN).
#
# FBX export is not deterministic: the same bake twice gives files of the same size that differ in about 12 600 bytes
# (time stamps, ids), so md5 cannot tell whether a baked clip changed. This imports each file into an empty Blender scene
# and compares every fcurve's keyframes (time and value) against the first file.
#
#   <blender 4.5> -b --factory-startup --python scripts/flowhmr_fbx_anim_cmp.py -- BASE.fbx OTHER.fbx [OTHER2.fbx ...] [--tol 1e-6]
#
# One line per other file: CMP <file> curves <n> missing <n> keys <n> max_abs_diff <x> SAME|DIFF. Exit 0 when every
# other file has the same curves, the same key counts and no difference above --tol; 1 otherwise. A file holding a
# single action is matched to the other's single action whatever their names (the action is named after its file).
import sys

import bpy

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
tol = 1e-6
if '--tol' in argv:
    k = argv.index('--tol')
    tol = float(argv[k + 1])
    del argv[k:k + 2]
if len(argv) < 2:
    print('usage: blender -b --python flowhmr_fbx_anim_cmp.py -- BASE.fbx OTHER.fbx [...] [--tol X]')
    sys.exit(2)


def load(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=path)
    actions = list(bpy.data.actions)
    out = {}
    for a in actions:
        name = '' if len(actions) == 1 else a.name
        for fc in a.fcurves:
            out[(name, fc.data_path, fc.array_index)] = [tuple(p.co) for p in fc.keyframe_points]
    return out


base = load(argv[0])
ok = True
for other in argv[1:]:
    o = load(other)
    keys = set(base) | set(o)
    missing = [k for k in keys if k not in base or k not in o]
    mx, n, count_bad = 0.0, 0, 0
    for k in keys:
        if k in base and k in o:
            a, b = base[k], o[k]
            if len(a) != len(b):
                count_bad += 1
                continue
            for (t1, v1), (t2, v2) in zip(a, b):
                mx = max(mx, abs(t1 - t2), abs(v1 - v2))
                n += 1
    same = not missing and not count_bad and mx <= tol
    ok = ok and same
    print(f'CMP {other} curves {len(keys)} missing {len(missing)} key_count_mismatch {count_bad} keys {n} '
          f'max_abs_diff {mx:.3g} {"SAME" if same else "DIFF"}', flush=True)
    for k in sorted(missing)[:5]:
        print('  missing', k)
sys.exit(0 if ok else 1)
