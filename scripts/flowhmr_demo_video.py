# Compose a FlowHMR demo mp4: the source video on the left, the hero playing the retargeted clip on the right
# (frames rendered by `flowhmr_clip.lua demo`, <hero>_<frame>_movie_lit.png), matched by time.
# Runs in the FlowHMR venv (opencv); encodes H.264 through ffmpeg when it is on PATH, else mp4v.
import argparse
import os
import shutil
import subprocess

import cv2
import numpy as np

ap = argparse.ArgumentParser()
ap.add_argument('--video', required=True)
ap.add_argument('--frames', required=True)
ap.add_argument('--hero', required=True)
ap.add_argument('--out', required=True)
ap.add_argument('--fps', type=float, default=30.0)
ap.add_argument('--first', type=float, default=0)
ap.add_argument('--step', type=float, default=1.0, help='source frames per clip frame (a sped-up clip: its --speed)')
ap.add_argument('--source-frames', default=None,
                help='comma list: the source frame of every clip frame (a retimed clip), instead of --first/--step')
ap.add_argument('--title', default='')
ap.add_argument('--mirror-source', action='store_true',
                help='flip the source video left-right (the motion was mirrored: flowhmr_synth_release.py --mirror)')
ap.add_argument('--playback', type=float, default=1.0, help='play both sides this much faster (every Nth frame, same fps)')
a = ap.parse_args()

src = cv2.VideoCapture(a.video)
src_fps = src.get(cv2.CAP_PROP_FPS) or 30.0
source = []
while True:
    ok, f = src.read()
    if not ok:
        break
    source.append(cv2.flip(f, 1) if a.mirror_source else f)
assert source, 'no frames in ' + a.video

rendered = sorted(n for n in os.listdir(a.frames) if n.startswith(a.hero + '_') and n.endswith('_movie_lit.png'))
assert rendered, 'no rendered frames in ' + a.frames
H = 720


def fit(img):
    return cv2.resize(img, (round(img.shape[1] * H / img.shape[0]), H), interpolation=cv2.INTER_AREA)


def label(img, text):
    cv2.rectangle(img, (0, 0), (img.shape[1], 44), (0, 0, 0), -1)
    cv2.putText(img, text, (14, 31), cv2.FONT_HERSHEY_SIMPLEX, 0.85, (255, 255, 255), 2, cv2.LINE_AA)
    return img


frames = []
keep = max(1, int(round(a.playback)))
for index, name in enumerate(rendered):
    if index % keep:
        continue
    k = int(name[len(a.hero) + 1:].split('_')[0])
    if a.source_frames:
        mapped = [float(v) for v in a.source_frames.split(',')]
        t = mapped[min(k, len(mapped) - 1)] / a.fps
    else:
        t = (a.first + k * a.step) / a.fps
    left = label(fit(source[min(len(source) - 1, round(t * src_fps))]), 'Source video' + (' - ' + a.title if a.title else ''))
    right = label(fit(cv2.imread(os.path.join(a.frames, name))), 'FlowHMR -> ' + a.hero + (' x%g' % a.playback if keep > 1 else ''))
    frame = np.hstack([left, np.full((H, 8, 3), 32, np.uint8), right])
    frames.append(frame[:, : frame.shape[1] // 2 * 2])

h, w = frames[0].shape[:2]
os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
ffmpeg = shutil.which('ffmpeg')
if ffmpeg:
    cmd = [ffmpeg, '-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'bgr24', '-s', f'{w}x{h}', '-r', str(a.fps), '-i', '-',
           '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '20', '-movflags', '+faststart', a.out]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for f in frames:
        proc.stdin.write(f.tobytes())
    proc.stdin.close()
    assert proc.wait() == 0, 'ffmpeg failed'
else:
    out = cv2.VideoWriter(a.out, cv2.VideoWriter_fourcc(*'mp4v'), a.fps, (w, h))
    for f in frames:
        out.write(f)
    out.release()
print(f'demo: {len(frames)} frames {w}x{h} @ {a.fps} fps -> {a.out}')
