# 持刀診斷 (使用者 2026-11-17「是你武器沒裝好，還是原始影片就是錯的」), composed from `flowhmr_clip.lua diag` / `diag-bind`.
#
#   clip: four panels per clip frame, matched by time: (1) the Grok source video, (2) the FlowHMR bake on the library
#         mannequin (no weapon), (3) the retargeted clip on the hero (no weapon), (4) the same hero with the weapon mounted
#         the way the game mounts it (OmFistGrip). Frames rendered as <hero>_<frame>_{lib,bare,armed}_lit.png.
#   bind: the hero in its reference pose with the weapon, front and side, whole and around the weapon hand, with the hand
#         bone's axes, the fist frame the game grips with, and the weapon's own axes and grip point drawn on (render.json
#         diag_frames: world transforms and each camera).
# Runs in the FlowHMR venv (opencv, Pillow). Labels in Traditional Chinese (msjh.ttc).
import argparse
import json
import math
import os
import shutil
import subprocess

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ap = argparse.ArgumentParser()
ap.add_argument('mode', choices=('clip', 'bind'))
ap.add_argument('--video')
ap.add_argument('--frames', required=True)
ap.add_argument('--hero', required=True)
ap.add_argument('--out', required=True)
ap.add_argument('--fps', type=float, default=30.0)
ap.add_argument('--first', type=float, default=0)
ap.add_argument('--step', type=float, default=1.0)
ap.add_argument('--source-frames', default=None)
ap.add_argument('--title', default='')
ap.add_argument('--mirror-source', action='store_true')
a = ap.parse_args()

FONT_PATH = os.path.join(os.environ.get('WINDIR') or os.environ.get('SystemRoot', ''), 'Fonts', 'msjh.ttc')


def font(size):
    try:
        return ImageFont.truetype(FONT_PATH, size)
    except OSError:
        return ImageFont.load_default()


def label(img_bgr, lines, size=22):
    # A black band on top with one or more lines of text (BGR in, BGR out).
    band = (size + 10) * len(lines) + 8
    img = np.vstack([np.zeros((band, img_bgr.shape[1], 3), np.uint8), img_bgr])
    pil = Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
    d = ImageDraw.Draw(pil)
    f = font(size)
    for i, text in enumerate(lines):
        d.text((10, 6 + i * (size + 10)), text, font=f, fill=(255, 255, 255))
    return cv2.cvtColor(np.array(pil), cv2.COLOR_RGB2BGR)


def fit(img, h):
    return cv2.resize(img, (round(img.shape[1] * h / img.shape[0]), h), interpolation=cv2.INTER_AREA)


def encode(frames, out, fps):
    h, w = frames[0].shape[:2]
    w2, h2 = w // 2 * 2, h // 2 * 2
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    ffmpeg = shutil.which('ffmpeg')
    assert ffmpeg, 'ffmpeg not on PATH'
    cmd = [ffmpeg, '-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'bgr24', '-s', f'{w2}x{h2}', '-r', str(fps), '-i', '-',
           '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '20', '-movflags', '+faststart', out]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for f in frames:
        proc.stdin.write(np.ascontiguousarray(f[:h2, :w2]).tobytes())
    proc.stdin.close()
    assert proc.wait() == 0, 'ffmpeg failed'


def clip():
    src = cv2.VideoCapture(a.video)
    src_fps = src.get(cv2.CAP_PROP_FPS) or 30.0
    source = []
    while True:
        ok, f = src.read()
        if not ok:
            break
        source.append(cv2.flip(f, 1) if a.mirror_source else f)
    assert source, 'no frames in ' + a.video
    ks = sorted({int(n[len(a.hero) + 1:].split('_')[0]) for n in os.listdir(a.frames)
                 if n.startswith(a.hero + '_') and n.endswith('_armed_lit.png')})
    assert ks, 'no rendered frames in ' + a.frames
    mapped = [float(v) for v in a.source_frames.split(',')] if a.source_frames else None
    H = 540
    names = [('lib', '② FlowHMR 動補結果（庫骨架，不掛武器）'), ('bare', '③ 重定向到 ' + a.hero + '（不掛武器）'),
             ('armed', '④ ' + a.hero + ' 掛武器（遊戲掛載規則）')]
    frames = []
    for k in ks:
        sf = mapped[min(k, len(mapped) - 1)] if mapped else a.first + k * a.step
        si = min(len(source) - 1, round(sf / a.fps * src_fps))
        head = f'{a.title}  片段第 {k} 格（原片第 {si} 格）'
        panels = [label(fit(source[si], H), ['① Grok 原始影片', head])]
        for tag, text in names:
            img = cv2.imread(os.path.join(a.frames, f'{a.hero}_{k:03d}_{tag}_lit.png'))
            assert img is not None, f'missing {tag} frame {k}'
            panels.append(label(fit(img, H), [text, head]))
        gap = np.full((panels[0].shape[0], 6, 3), 40, np.uint8)
        row = []
        for i, pnl in enumerate(panels):
            if i:
                row.append(gap)
            row.append(pnl)
        frames.append(np.hstack(row))
    encode(frames, a.out, a.fps)
    # A contact sheet of four moments (start, a third, two thirds, end) for a quick look.
    picks = [frames[round(i * (len(frames) - 1) / 3)] for i in range(4)]
    sheet = np.vstack([cv2.resize(f, (f.shape[1] // 2, f.shape[0] // 2), interpolation=cv2.INTER_AREA) for f in picks])
    cv2.imencode('.png', sheet)[1].tofile(os.path.splitext(a.out)[0] + '_四格.png')
    print(f'diag: {len(frames)} frames -> {a.out}')


def project(cam, p):
    d = [p[i] - cam['p'][i] for i in range(3)]
    z = sum(d[i] * cam['x'][i] for i in range(3))
    if z <= 1e-3:
        return None
    x = sum(d[i] * cam['y'][i] for i in range(3))
    y = sum(d[i] * cam['z'][i] for i in range(3))
    f = (cam['w'] / 2) / math.tan(math.radians(cam['fov']) / 2)
    return (cam['w'] / 2 + x / z * f, cam['h'] / 2 - y / z * f)


def bind():
    value = json.load(open(os.path.join(a.frames, 'render.json'), encoding='utf-8'))
    df = value['diag_frames']
    hand, weapon, box = df['hand'], df['weapon'], df['weapon_box']
    spec = value.get('bind_spec') or {}

    def at(origin, axis, length):
        return [origin[i] + axis[i] * length for i in range(3)]

    def in_weapon(local):
        # A point in the weapon mesh's own space (cm, before the mount's scale) to the world.
        s = spec.get('scale') or 1.0
        return [weapon['p'][i] + (weapon['x'][i] * local[0] + weapon['y'][i] * local[1] + weapon['z'][i] * local[2]) * s for i in range(3)]

    def in_hand(local):
        return [hand['p'][i] + hand['x'][i] * local[0] + hand['y'][i] * local[1] + hand['z'][i] * local[2] for i in range(3)]
    grip_x = (spec.get('grip') or 0.0) * 100.0
    cz = spec.get('center_z') or 0.0
    marks = {
        'hand': hand['p'],
        'grip': in_weapon((grip_x, 0, cz)),
        'xmax': in_weapon((box['max'][0], 0, cz)),
        'xmin': in_weapon((box['min'][0], 0, cz)),
    }
    fist = df.get('fist')
    panels = []
    titles = {'front': '正面（全身）', 'side': '側面（全身）', 'front_hand': '正面（武器手特寫）', 'side_hand': '側面（武器手特寫）'}
    for tag in ('front', 'side', 'front_hand', 'side_hand'):
        img = cv2.imread(os.path.join(a.frames, f'{a.hero}_000_{tag}_lit.png'))
        assert img is not None, 'missing ' + tag
        cam = df['cameras'][tag]
        pil = Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
        d = ImageDraw.Draw(pil)
        near = tag.endswith('_hand')
        L = 12.0 if near else 18.0

        def arrow(p0, p1, color, text, width=4):
            a0, a1 = project(cam, p0), project(cam, p1)
            if not a0 or not a1:
                return
            d.line([a0, a1], fill=color, width=width)
            ang = math.atan2(a1[1] - a0[1], a1[0] - a0[0])
            for s in (2.6, -2.6):
                d.line([a1, (a1[0] - 12 * math.cos(ang + s / 6), a1[1] - 12 * math.sin(ang + s / 6))], fill=color, width=width)
            d.text((a1[0] + 4, a1[1] - 10), text, font=font(18), fill=color)
        # The hand bone (the socket the weapon is attached to): X red, Y green, Z blue.
        for ax, color in (('x', (255, 60, 60)), ('y', (60, 220, 60)), ('z', (80, 140, 255))):
            arrow(hand['p'], at(hand['p'], hand[ax], L), color, 'socket ' + ax.upper())
        # The fist frame the game grips with (OmFistGrip): fingers (yellow), knuckle bar (magenta).
        if fist:
            c = in_hand(fist['centre'])
            fingers = [hand['x'][i] * fist['fingers'][0] + hand['y'][i] * fist['fingers'][1] + hand['z'][i] * fist['fingers'][2] for i in range(3)]
            bar = [hand['x'][i] * fist['bar'][0] + hand['y'][i] * fist['bar'][1] + hand['z'][i] * fist['bar'][2] for i in range(3)]
            arrow(c, at(c, fingers, L * 0.8), (255, 220, 0), '手指方向', 3)
            arrow(c, at(c, bar, L * 0.8), (255, 0, 255), '指節線（刀柄應穿過）', 3)
        # The weapon's own axes at its origin, and its length axis end to end through the grip point.
        for ax, color in (('x', (255, 140, 140)), ('y', (140, 255, 140)), ('z', (140, 180, 255))):
            arrow(weapon['p'], at(weapon['p'], weapon[ax], L * 0.7), color, 'weapon ' + ax.upper(), 2)
        pa, pb = project(cam, marks['xmin']), project(cam, marks['xmax'])
        if pa and pb:
            d.line([pa, pb], fill=(255, 255, 255), width=2)
            d.text((pb[0] + 4, pb[1] + 4), '武器 +X 端', font=font(18), fill=(255, 255, 255))
            d.text((pa[0] + 4, pa[1] + 4), '武器 -X 端', font=font(18), fill=(255, 255, 255))
        g = project(cam, marks['grip'])
        if g:
            d.ellipse([g[0] - 7, g[1] - 7, g[0] + 7, g[1] + 7], outline=(0, 255, 255), width=3)
            d.text((g[0] + 9, g[1] + 6), '武器握點（應在掌心）', font=font(18), fill=(0, 255, 255))
        out = cv2.cvtColor(np.array(pil), cv2.COLOR_RGB2BGR)
        panels.append(label(out, [f'{a.hero} bind pose 掛載檢查：{titles[tag]}']))
    top = np.hstack([panels[0], np.full((panels[0].shape[0], 6, 3), 40, np.uint8), panels[1]])
    bottom = np.hstack([panels[2], np.full((panels[2].shape[0], 6, 3), 40, np.uint8), panels[3]])
    sheet = np.vstack([top, np.full((6, top.shape[1], 3), 40, np.uint8), bottom])
    cv2.imencode('.png', sheet)[1].tofile(a.out)
    with open(os.path.splitext(a.out)[0] + '.json', 'w', encoding='utf-8') as f:
        json.dump({'hand': hand, 'weapon': weapon, 'weapon_box': box, 'fist': fist, 'spec': spec}, f, ensure_ascii=False, indent=1)
    print('diag bind: ' + a.out)


clip() if a.mode == 'clip' else bind()
