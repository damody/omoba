# One demo for a hero's whole FlowHMR motion set (scripts/flowhmr_hero_set.lua demo): every slot's side-by-side clip
# (scripts/flowhmr_demo_video.py output) in turn, a title card before each, loops played three times so the seam shows,
# and a contact sheet of the hero frames. Runs in the FlowHMR venv (opencv); H.264 through ffmpeg when it is on PATH.
import argparse
import json
import os
import shutil
import subprocess

import cv2
import numpy as np

ap = argparse.ArgumentParser()
ap.add_argument('--manifest', required=True)
ap.add_argument('--out', required=True)
ap.add_argument('--sheet', required=True)
ap.add_argument('--fps', type=float, default=30.0)
a = ap.parse_args()
manifest = json.load(open(a.manifest, encoding='utf-8'))
H = 720


def read(path):
    cap = cv2.VideoCapture(path)
    frames = []
    while True:
        ok, f = cap.read()
        if not ok:
            break
        frames.append(f)
    return frames


def text(img, s, org, scale=0.8, color=(255, 255, 255), thick=2):
    cv2.putText(img, s, org, cv2.FONT_HERSHEY_SIMPLEX, scale, color, thick, cv2.LINE_AA)


def wrap(s, width):
    words, lines, line = s.split(), [], ''
    for w in words:
        if len(line) + len(w) + 1 > width:
            lines.append(line)
            line = w
        else:
            line = (line + ' ' + w).strip()
    if line:
        lines.append(line)
    return lines


segments = []
W = None
style = manifest.get('style', {})
for slot in manifest['slots']:
    frames = read(slot['video'])
    assert frames, 'no frames in ' + slot['video']
    W = W or frames[0].shape[1]
    frames = [cv2.resize(f, (W, H)) if f.shape[:2] != (H, W) else f for f in frames]
    # Title card: slot, length, the prompt it came from and its gates.
    card = np.full((H, W, 3), 18, np.uint8)
    text(card, f"{manifest['hero']}  /  {slot['label']}", (40, 80), 1.3, (255, 255, 255), 3)
    info = f"{slot.get('seconds') or 0:.2f} s" + ('  loop (shown 3x)' if slot['loop'] else '')
    info += f"   {style.get('gender', '')}, {style.get('build', '')}, {style.get('weapon', '')} ({style.get('weight', '')})"
    text(card, info, (40, 130), 0.8, (200, 220, 255))
    y = 190
    for line in wrap(slot['prompt'], 120)[:12]:
        text(card, line, (40, y), 0.6, (190, 190, 190), 1)
        y += 30
    y += 20
    for g in slot['gates'] or ['all quality gates passed']:
        text(card, g, (40, y), 0.7, (90, 90, 255) if g.startswith('FAIL') else (80, 200, 255) if g.startswith('warn') else (120, 230, 120))
        y += 34
    segments.append([card] * int(a.fps * 2.5))
    body = frames * (3 if slot['loop'] else 1)
    for f in body:
        f = f.copy()
        cv2.rectangle(f, (0, H - 40), (W, H), (0, 0, 0), -1)
        text(f, slot['label'] + (' (loop)' if slot['loop'] else ''), (14, H - 12), 0.8)
        segments.append([f])

out_frames = [f for seg in segments for f in seg]
h, w = out_frames[0].shape[:2]
w -= w % 2
os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
ffmpeg = shutil.which('ffmpeg')
if ffmpeg:
    cmd = [ffmpeg, '-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'bgr24', '-s', f'{w}x{h}', '-r', str(a.fps), '-i', '-',
           '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '21', '-movflags', '+faststart', a.out]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for f in out_frames:
        proc.stdin.write(np.ascontiguousarray(f[:, :w]).tobytes())
    proc.stdin.close()
    assert proc.wait() == 0, 'ffmpeg failed'
else:
    vw = cv2.VideoWriter(a.out, cv2.VideoWriter_fourcc(*'mp4v'), a.fps, (w, h))
    for f in out_frames:
        vw.write(np.ascontiguousarray(f[:, :w]))
    vw.release()

# Contact sheet: one row per slot, five hero frames spread over the clip.
TW, TH, LABEL = 240, 180, 260
rows = []
for slot in manifest['slots']:
    names = sorted(n for n in os.listdir(slot['frames']) if n.endswith('_movie_lit.png'))
    row = np.full((TH, LABEL + 5 * TW, 3), 24, np.uint8)
    text(row, slot['label'][:24], (10, 40), 0.6)
    text(row, f"{slot.get('seconds') or 0:.2f} s" + (' loop' if slot['loop'] else ''), (10, 75), 0.55, (200, 220, 255), 1)
    fails = [g for g in slot['gates'] if g.startswith('FAIL')]
    warns = [g for g in slot['gates'] if g.startswith('warn')]
    text(row, 'FAIL' if fails else ('warn x%d' % len(warns) if warns else 'pass'), (10, 110), 0.6,
         (90, 90, 255) if fails else (80, 200, 255) if warns else (120, 230, 120))
    for k in range(5):
        if not names:
            break
        img = cv2.imread(os.path.join(slot['frames'], names[min(len(names) - 1, round(k * (len(names) - 1) / 4))]))
        row[:, LABEL + k * TW:LABEL + (k + 1) * TW] = cv2.resize(img, (TW, TH), interpolation=cv2.INTER_AREA)
    rows.append(row)
cv2.imwrite(a.sheet, np.vstack(rows))
print(f"set demo: {len(manifest['slots'])} slots, {len(out_frames)} frames {w}x{h} -> {a.out}; sheet {a.sheet}")
