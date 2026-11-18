# The source picture's 2D body joints for the weapon check's body pose (scripts/flowhmr_weapon_check.py, 身體姿勢):
# SAM-3D-Body (FlowHMR's own body model, third_party/flowhmr) run on the 30 fps source frames with FlowHMR's person box and
# camera. FlowHMR's 3D joints projected through the prop track's fitted camera sit 50-125 px off and guess a forearm
# that points at the lens (雜賀 Idle: the left elbow high, the hand on the gun read as off it); these sit on the picture.
#   python scripts/flowhmr_sam2d.py --name Fh_X --frames 0,3,6
# Cached in target/flowhmr/sam2d/<name>.json ({"video_mtime": ..., "frames": {"<frame>": {"sh_l": [x, y], ...}}}),
# redone when the source video is newer. Picture pixels of the 30 fps video, the person's own left and right.
import argparse
import json
import os
import sys
import warnings

R = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
FH = os.path.join(R, 'third_party', 'flowhmr')
KP = {'sh_l': 5, 'sh_r': 6, 'el_l': 7, 'el_r': 8, 'wr_l': 62, 'wr_r': 41, 'hip_l': 9, 'hip_r': 10, 'knee_l': 11,
      'knee_r': 12, 'ankle_l': 13, 'ankle_r': 14, 'neck': 69, 'nose': 0}


def cache_path(name):
    return os.path.join(R, 'target', 'flowhmr', 'sam2d', name + '.json')


def load(name):
    p = cache_path(name)
    video = os.path.join(FH, 'output', name, name + '_30fps.mp4')
    if not os.path.isfile(p) or not os.path.isfile(video):
        return {}
    c = json.load(open(p, encoding='utf-8'))
    return c.get('frames', {}) if c.get('video_mtime') == os.path.getmtime(video) else {}


def run(name, frames):
    warnings.filterwarnings('ignore')
    sys.path.insert(0, os.path.join(FH, 'third_party', 'sam-3d-body'))
    import cv2
    import numpy as np
    import torch
    from sam_3d_body import load_sam_3d_body, SAM3DBodyEstimator
    d = os.path.join(FH, 'output', name)
    video = os.path.join(d, name + '_30fps.mp4')
    have = load(name)
    todo = sorted({int(f) for f in frames} - {int(k) for k in have})
    if todo:
        dev = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
        ck = os.path.join(FH, 'ckpts', 'sam-3d-body-dinov3')
        model, cfg = load_sam_3d_body(os.path.join(ck, 'model.ckpt'), device=dev, mhr_path=os.path.join(ck, 'assets', 'mhr_model.pt'))
        est = SAM3DBodyEstimator(sam_3d_body_model=model, model_cfg=cfg, human_detector=None, human_segmentor=None, fov_estimator=None)
        B = np.load(os.path.join(d, name + '_bbox.npz'))['bbox']
        K = np.load(os.path.join(d, name + '_static_camera.npz'))['K']
        cap = cv2.VideoCapture(video)
        for t in todo:
            if t >= len(B):
                continue
            cap.set(cv2.CAP_PROP_POS_FRAMES, t)
            ok, img = cap.read()
            if not ok:
                continue
            res = est.process_one_image(cv2.cvtColor(img, cv2.COLOR_BGR2RGB), bboxes=B[t:t + 1].astype(np.float32),
                                        cam_int=torch.tensor(K[min(t, len(K) - 1):min(t, len(K) - 1) + 1], dtype=torch.float32),
                                        inference_type='body')
            if not res:
                continue
            k2 = np.asarray(res[0]['pred_keypoints_2d'])
            have[str(t)] = {nm: [round(float(k2[i, 0]), 1), round(float(k2[i, 1]), 1)] for nm, i in KP.items()}
        os.makedirs(os.path.dirname(cache_path(name)), exist_ok=True)
        json.dump({'video_mtime': os.path.getmtime(video), 'frames': have}, open(cache_path(name), 'w', encoding='utf-8'))
    return have


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--name', required=True)
    ap.add_argument('--frames', required=True, help='comma-separated 30 fps source frames')
    a = ap.parse_args()
    got = run(a.name, [int(x) for x in a.frames.split(',') if x.strip()])
    print(f'sam2d {a.name}: {len(got)} frames cached')
