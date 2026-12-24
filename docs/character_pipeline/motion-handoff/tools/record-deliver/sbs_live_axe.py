# B 12-15 巡檢「遊戲內那半邊改近鏡頭」: copy of sbs_live4.py; SBS_TRACK=1 crops the game picture around the hero, found by
# the self ring under his feet (light cyan, HSV h 82-100 s 25-95 v>=228). Crop height 3 ring widths (median over the play),
# ring at 72% down, centre smoothed (median of 15 frames); the hero is about 40% of the picture.
# B 12-15 reel26: copy of reel24 sbs_live3.py for 佐佐木 (actor name only).
# B 12-11 reel24 收尾 (copy of reel23 sbs_live2.py): a non-loop play's rate from the next switch's old_time (the game
# plays attacks faster than the logged rate, by attack speed). B 12-11 補充二十三 (copy of reel22 sbs_live.py): the source frame from the baked json (speed.source_frames for retimed /
# sped / looped clips, else first + clip time x 30); argument 5 is the baked json instead of the first frame.
# B 12-10 reel22 進遊戲: 「原片｜遊戲內」 side by side from a live spotlight recording. Each recorded frame is put on the
# renderer log's clock (OM_SPOTLIGHT recording line = frame t 0); the game frame playing then gives the slot and its clip
# time (OM_ANIM_TRACE pose ... frame= seq= time=, with OM_ANIM_TRACE=1); the source picture is the segment's first frame + clip time x 30.
#   python -I sbs_live.py <run p1 dir> <slot> <clip seq name> <source 30fps mp4> <segment first frame> <out.mp4> [occurrence|best]
# SBS_CROP=x0,y0,x1,y1 crops the game picture (the hero close up) before scaling.
# Writes the occurrence (default: the longest complete play) and prints its recording frames, clip times and game frames.
import os
ACTOR=os.environ['SBS_ACTOR']
import json, re, sys, subprocess, os, datetime
import cv2
import numpy as np
run, slot, seq, src, first, out = sys.argv[1:7]
bk = json.load(open(first, encoding='utf-8')); sf = (bk.get('speed') or {}).get('source_frames'); first = int(bk['first']); which = sys.argv[7] if len(sys.argv) > 7 else 'best'
log = open(os.path.join(run, 'ue-p1.log'), encoding='utf-8', errors='replace').read().splitlines()
def ts(line):
    m = re.match(r'\[(\d+)\.(\d+)\.(\d+)-(\d+)\.(\d+)\.(\d+):(\d+)\]', line)
    return datetime.datetime(*map(int, m.groups()[:6])).timestamp() + int(m.group(7)) / 1000.0 if m else None
start = next(ts(l) for l in log if 'OM_SPOTLIGHT recording dir=' in l)
frames = [json.loads(l) for l in open(os.path.join(run, 'spotlight-frames-p1', 'frames.jsonl'), encoding='utf-8')]
# per game-frame samples of the hero's slot and clip time
samples = []
for l in log:
    m = re.search(r'OM_ANIM_TRACE pose '+ACTOR+r'_\d+ t=\S+ frame=(\d+) seq=(\S+) time=([\d.]+)', l)
    if m: samples.append((ts(l) - start, m.group(2), int(m.group(1)), float(m.group(3))))
# every switch of the hero (to any slot): a play runs from its switch to the hero's next switch; the clip time comes from the
# switch line (start + elapsed x rate; a loop wraps at end), since the trace logs poses for about the first 1.2 s only.
allsw = []
for l in log:
    m = re.search(r'OM_ANIM_TRACE switch '+ACTOR+r'_\d+ \S+ -> (\S+) .*old_time=([-\d.]+).*seq=(\S+) start=([\d.]+) end=([\d.]+) rate=([\d.]+)', l)
    if m: allsw.append((ts(l) - start, m.group(1), m.group(3), float(m.group(4)), float(m.group(5)), float(m.group(6)), float(m.group(2))))
plays = []
for i, (t0, sl, sq, st, en, rate, _ot) in enumerate(allsw):
    if sl != slot or sq != seq: continue
    t1 = allsw[i + 1][0] if i + 1 < len(allsw) else t0 + 60
    loop = slot in ('idle', 'move', 'gun_idle', 'gun_move')
    if not loop and i + 1 < len(allsw) and t1 > t0 and allsw[i + 1][6] > st:
        rate = (allsw[i + 1][6] - st) / (t1 - t0)
    dur = (t1 - t0) if loop else min(t1 - t0, (en - st) / max(rate, 1e-6))
    pts = []; t = t0
    while t <= t0 + dur:
        ct = st + (t - t0) * rate
        if loop: ct = st + (ct - st) % max(en - st, 1e-6)
        pts.append((t, seq, 0, min(ct, en))); t += 1 / 30
    if loop: pts = pts[:int(round((en - st) / max(rate, 1e-6) * 30)) + 1]   # one cycle
    if pts: plays.append(pts)
assert plays, f'no play of {slot} {seq}'
for i, p in enumerate(plays): print(f'play {i}: rec {p[0][0]:.2f}-{p[-1][0]:.2f}s clip t {p[0][3]:.3f}-{p[-1][3]:.3f} game frames {p[0][2]}-{p[-1][2]} ({len(p)})')
ft = [f['t'] for f in frames]
inrec = [q for q in plays if q[0][0] >= ft[0] + 0.3 and q[-1][0] <= ft[-1] - 0.4]
assert inrec, 'no play inside the recording'
p = max(inrec, key=lambda q: (q[-1][3] - q[0][3], -q[0][0])) if which == 'best' else plays[int(which)]
print('chosen play rec', round(p[0][0], 2), 'clip t', p[0][3], '-', p[-1][3])
sel = [i for i, t in enumerate(ft) if p[0][0] - 0.25 <= t <= p[-1][0] + 0.35]
cs = cv2.VideoCapture(src); srcf = []
while True:
    ok, f = cs.read()
    if not ok: break
    srcf.append(f)
tmp = out + '.frames'; os.makedirs(tmp, exist_ok=True)
track = None
if os.environ.get('SBS_TRACK'):
    def ring(g):
        hsv = cv2.cvtColor(g, cv2.COLOR_BGR2HSV)
        m = ((hsv[..., 0] >= 82) & (hsv[..., 0] <= 100) & (hsv[..., 1] >= 25) & (hsv[..., 1] <= 95) & (hsv[..., 2] >= 228)).astype(np.uint8)
        m[:140] = 0   # HUD bars at the top
        m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8))
        n, lab, st, cen = cv2.connectedComponentsWithStats(m)
        comps = sorted([i for i in range(1, n) if st[i, 4] >= 400], key=lambda i: -st[i, 4])
        if not comps: return None
        a0 = comps[0]; x0, y0, w0, h0 = st[a0, :4]; x1, y1 = x0 + w0, y0 + h0
        for i in comps[1:3]:   # the hero's legs split the ring: join near pieces
            x, y, w, h = st[i, :4]
            if st[i, 4] > 0.3 * st[a0, 4] and abs((x + w / 2) - (x0 + w0 / 2)) < 2.0 * w0 and abs((y + h / 2) - (y0 + h0 / 2)) < 1.5 * h0:
                x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x + w), max(y1, y + h)
        if x1 - x0 < 60: return None
        return ((x0 + x1) / 2, (y0 + y1) / 2, x1 - x0)
    rs = [ring(cv2.imread(os.path.join(run, 'spotlight-frames-p1', f'frame_{i:06d}.jpg'))) for i in sel]
    ok = [r for r in rs if r]
    assert ok, 'SBS_TRACK: no self ring found'
    rw = float(np.median([r[2] for r in ok]))
    cxs, cys, last = [], [], ok[0]
    for r in rs:
        last = r or last; cxs.append(last[0]); cys.append(last[1])
    def med(v, k):
        return [float(np.median(v[max(0, j - k // 2):j + k // 2 + 1])) for j in range(len(v))]
    cxs, cys = med(cxs, 15), med(cys, 15)
    H = 3.0 * rw; W = H * 720 / 524
    track = [(cx - W / 2, cy - 0.72 * H, W, H) for cx, cy in zip(cxs, cys)]
    print('track ring width', round(rw), 'crop', round(W), 'x', round(H), 'found', len(ok), '/', len(rs))
def crop(g, x, y, w, h):
    pad = int(max(w, h))
    gp = cv2.copyMakeBorder(g, pad, pad, pad, pad, cv2.BORDER_CONSTANT, value=(0, 0, 0))
    x, y = int(round(x)) + pad, int(round(y)) + pad
    return cv2.resize(gp[y:y + int(round(h)), x:x + int(round(w))], (720, 524))
rows = []
for n, i in enumerate(sel):
    t = ft[i]
    near = min(p, key=lambda s: abs(s[0] - t))
    ct = near[3] if p[0][0] <= t <= p[-1][0] else (p[0][3] if t < p[0][0] else p[-1][3])
    ci = int(round(ct * 30))
    if sf: ci = ci % len(sf) if (bk.get('loop')) else min(ci, len(sf) - 1)
    k = min(len(srcf) - 1, int(round(sf[ci])) if sf else first + ci)
    g = cv2.imread(os.path.join(run, 'spotlight-frames-p1', f'frame_{i:06d}.jpg'))
    a = cv2.resize(srcf[k][40:680, 200:1080], (720, 524))
    if track:
        b = crop(g, *track[n])
    elif os.environ.get('SBS_CROP'):
        x0, y0, x1, y1 = map(int, os.environ['SBS_CROP'].split(','))
        b = cv2.resize(g[y0:y1, x0:x1], (720, 524))
    else:
        b = cv2.resize(g, (int(g.shape[1] * 524 / g.shape[0]), 524))
        cx = b.shape[1] // 2; b = b[:, max(0, cx - 360):cx + 360]
    img = np.hstack([a, b])
    cv2.putText(img, f'source frame {k} (clip t {ct:.2f}s)', (10, 26), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 0, 0), 2)
    cv2.putText(img, f'game {slot} {seq.split("Fh_MaedaToshiie_")[-1]} rec {t:.2f}s', (730, 26), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (255, 255, 255), 2)
    cv2.imwrite(os.path.join(tmp, f'{n:05d}.jpg'), img)
    rows.append((n, i, round(t, 3), round(ct, 3), k, near[2]))
fps = len(sel) / max(1e-3, ft[sel[-1]] - ft[sel[0]])
subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-framerate', f'{fps:.3f}', '-i', os.path.join(tmp, '%05d.jpg'), '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '18', out], check=True)
json.dump({'rows': rows, 'fps': fps, 'play': [p[0], p[-1]]}, open(out + '.json', 'w'), indent=0)
print('wrote', out, len(sel), 'frames', f'{fps:.1f} fps')
