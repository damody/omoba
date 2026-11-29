# 武器網格輸出成 npz，給 flowhmr_weapon6d.py 擬合用（B 2026-11-30，weapon-in-mocap.md §2.7）。
# The weapon FBX's vertices and triangles in UE mesh space (Blender x100, Y negated, as the editor imports it): v (cm),
# f (triangles, wound for the flipped Y). flowhmr_clip.lua caches it under target/flowhmr/weapon6d/mesh/.
#   blender -b -P scripts/flowhmr_weapon6d_mesh.py -- <weapon.fbx> <out.npz>
import sys

import bpy
import numpy as np

a = sys.argv[sys.argv.index('--') + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=a[0])
V, F = [], []
for o in bpy.context.scene.objects:
    if o.type != 'MESH':
        continue
    me = o.data
    me.calc_loop_triangles()
    m = o.matrix_world
    b = len(V)
    V += [((m @ v.co).x * 100, -(m @ v.co).y * 100, (m @ v.co).z * 100) for v in me.vertices]
    F += [[b + t.vertices[0], b + t.vertices[2], b + t.vertices[1]] for t in me.loop_triangles]
assert V and F, 'no mesh in ' + a[0]
np.savez(a[1], v=np.array(V, np.float32), f=np.array(F, np.int32))
print('OM_W6D_MESH', a[0], len(V), len(F))
