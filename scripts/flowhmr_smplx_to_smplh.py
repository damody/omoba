# Run by the FlowHMR venv (scripts/flowhmr_clip.lua smplx-substitute): an SMPL-H-shaped body model built from the user's
# official SMPL-X model, for when the AMASS SMPL-H neutral model (MANO site) is not available.
#
# SMPL-X joints 0-21 are SMPL-H's body joints; 22-24 (jaw, eyes) do not exist in SMPL-H; 25-54 are both hands in SMPL-H's
# finger order (index, middle, pinky, ring, thumb). The substitute keeps those 52 joints with SMPL-X's mesh, folds the
# jaw/eye skinning weights into the head and keeps the matching pose correctives.
#
# Not the real SMPL-H: SMPL-X's shape space differs, so FlowHMR's 16 predicted betas cannot be applied. The shape
# directions are zeroed and every subject gets the SMPL-X neutral mean skeleton. Joint rotations (what flowhmr_to_library.py
# carries to the game skeleton) are unaffected; skeleton proportions and the pelvis path are approximate.
#
#   python -I scripts/flowhmr_smplx_to_smplh.py <SMPLX_NEUTRAL.npz> <out model.npz> <provenance.json>
import hashlib
import json
import sys

import numpy as np

source, out, provenance = sys.argv[1:4]
x = np.load(source, allow_pickle=False)
assert x['kintree_table'].shape == (2, 55) and x['v_template'].shape[1] == 3, 'expected an SMPL-X model (55 joints)'
keep = list(range(22)) + list(range(25, 55))
old_to_new = {old: new for new, old in enumerate(keep)}
parents = x['kintree_table'][0]
new_parents = np.array([-1] + [old_to_new[int(parents[j])] for j in keep[1:]], np.int64)
kintree = np.stack([new_parents, np.arange(52)])

weights = x['weights'].astype(np.float64).copy()
weights[:, 15] += weights[:, 22] + weights[:, 23] + weights[:, 24]  # jaw and eyes follow the head
weights = weights[:, keep]
weights /= weights.sum(axis=1, keepdims=True)

# posedirs: 9 pose-blend columns per non-root joint, SMPL-X joints 1..54.
posedirs = x['posedirs']
columns = [c for j in keep[1:] for c in range((j - 1) * 9, j * 9)]
posedirs = posedirs[:, :, columns]

shapedirs = np.zeros((x['v_template'].shape[0], 3, 16), np.float32)
J_regressor = x['J_regressor'][keep]
np.savez(out, v_template=x['v_template'], f=x['f'].astype(np.int64), J_regressor=J_regressor, kintree_table=kintree,
         weights=weights.astype(np.float32), posedirs=posedirs, shapedirs=shapedirs,
         J=(J_regressor @ x['v_template']).astype(np.float32))

sha = hashlib.sha256(open(source, 'rb').read()).hexdigest()
with open(provenance, 'w', encoding='utf-8') as f:
    json.dump({'schema': 'omoba.flowhmr-smplh-substitute.v1', 'official_smplh': False, 'derived_from': source,
               'derived_from_sha256': sha, 'joints': 52, 'kept_smplx_joints': keep, 'shape_betas': 'zeroed (SMPL-X shape space)',
               'license': 'SMPL-X model license (non-commercial); derived file stays local, not redistributed'}, f, indent=1)
j = J_regressor @ x['v_template']
print(f'OM_FLOWHMR substitute: 52 joints, {len(x["v_template"])} verts, pelvis {j[0].round(3)}, '
      f'head {j[15].round(3)}, left wrist {j[20].round(3)} -> {out}')
