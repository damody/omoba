# B 12-15 巡檢「連續攻擊 10 下實錄」: from a traced spotlight run (OM_ANIM_TRACE=1), cut the first N attack / critical plays
# of 玉子 into a close-up game-only video (hero tracked by the self ring, as sbs_live5.py SBS_TRACK), 0.5 s before the first
# switch to 0.5 s after the N-th play ends, and print per hit: slot, clip, start time, interval, played share of the clip.
#   python -I combo_live.py <run p1 dir> <out.mp4> [N=10] [label] [after s: skip plays before (the walk-in's canceled windups)]
import os,json, re, sys, subprocess, os, datetime
import cv2
import numpy as np
run, out = sys.argv[1:3]; N = int(sys.argv[3]) if len(sys.argv) > 3 else 10; label = sys.argv[4] if len(sys.argv) > 4 else ''; after = float(sys.argv[5]) if len(sys.argv) > 5 else 0.0
log = open(os.path.join(run, 'ue-p1.log'), encoding='utf-8', errors='replace').read().splitlines()
def ts(line):
    m = re.match(r'\[(\d+)\.(\d+)\.(\d+)-(\d+)\.(\d+)\.(\d+):(\d+)\]', line)
    return datetime.datetime(*map(int, m.groups()[:6])).timestamp() + int(m.group(7)) / 1000.0 if m else None
start = next(ts(l) for l in log if 'OM_SPOTLIGHT recording dir=' in l)
frames = [json.loads(l) for l in open(os.path.join(run, 'spotlight-frames-p1', 'frames.jsonl'), encoding='utf-8')]
ft = [f['t'] for f in frames]
sw = []
for l in log:
    m = re.search(r'OM_ANIM_TRACE switch '+os.environ['SBS_ACTOR']+r'_\d+ (\S+) -> (\S+) .*old_time=([-\d.]+).*seq=(\S+) start=([\d.]+) end=([\d.]+) rate=([\d.]+)', l)
    if m: sw.append(dict(t=ts(l) - start, frm=m.group(1), slot=m.group(2), old=float(m.group(3)), seq=m.group(4),
                         st=float(m.group(5)), en=float(m.group(6)), rate=float(m.group(7))))
hits = []
for i, s in enumerate(sw):
    if not re.match(r'(attack|critical)', s['slot']) or s['t'] < max(ft[0], after): continue
    nxt = sw[i + 1] if i + 1 < len(sw) else None
    # the clip time reached when the next switch left it (old_time), else the whole clip
    reached = nxt['old'] if nxt and nxt['old'] >= s['st'] else s['en']
    t_end = nxt['t'] if nxt else s['t'] + (s['en'] - s['st']) / max(s['rate'], 1e-6)
    t_full = s['t'] + (s['en'] - s['st']) / max(s['rate'], 1e-6)
    hits.append(dict(n=len(hits) + 1, t=round(s['t'], 3), slot=s['slot'], clip=re.sub(r'^.*_R35','',s['seq']), st=s['st'], en=s['en'],
                     rate=s['rate'], reached=round(reached, 3), share=round((reached - s['st']) / max(s['en'] - s['st'], 1e-6), 3),
                     t_end=round(min(t_end, t_full), 3), next=nxt['slot'] if nxt else None))
    if len(hits) == N: break
assert len(hits) == N, f'only {len(hits)} attack plays in the recording'
for a, b in zip(hits, hits[1:]): a['interval'] = round(b['t'] - a['t'], 3)
t0, t1 = hits[0]['t'] - 0.5, hits[-1]['t_end'] + 0.5
assert t1 <= ft[-1], f'recording ends at {ft[-1]:.2f}s before the last play ends {t1:.2f}s'
sel = [i for i, t in enumerate(ft) if t0 <= t <= t1]
def ring(g):
    hsv = cv2.cvtColor(g, cv2.COLOR_BGR2HSV)
    m = ((hsv[..., 0] >= 82) & (hsv[..., 0] <= 100) & (hsv[..., 1] >= 25) & (hsv[..., 1] <= 95) & (hsv[..., 2] >= 228)).astype(np.uint8)
    m[:140] = 0
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8))
    n, lab, st, cen = cv2.connectedComponentsWithStats(m)
    comps = sorted([i for i in range(1, n) if st[i, 4] >= 400], key=lambda i: -st[i, 4])
    if not comps: return None
    a0 = comps[0]; x0, y0, w0, h0 = st[a0, :4]; x1, y1 = x0 + w0, y0 + h0
    for i in comps[1:3]:
        x, y, w, h = st[i, :4]
        if st[i, 4] > 0.3 * st[a0, 4] and abs((x + w / 2) - (x0 + w0 / 2)) < 2.0 * w0 and abs((y + h / 2) - (y0 + h0 / 2)) < 1.5 * h0:
            x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x + w), max(y1, y + h)
    if x1 - x0 < 60: return None
    return ((x0 + x1) / 2, (y0 + y1) / 2, x1 - x0)
imgs = [cv2.imread(os.path.join(run, 'spotlight-frames-p1', f'frame_{i:06d}.jpg')) for i in sel]
rs = [ring(g) for g in imgs]; ok = [r for r in rs if r]
assert ok, 'no self ring found'
rw = float(np.median([r[2] for r in ok]))
# the hero stands still while attacking: one fixed crop (median centre) keeps the camera steady
cx, cy = float(np.median([r[0] for r in ok])), float(np.median([r[1] for r in ok]))
H = 3.0 * rw; W = H * 16 / 9; OW, OH = 1280, 720
# 遠程：框到目標。人在左側 18% 處，右邊看得到被打的敵人（巡檢 12-16）
W = 7.6 * rw; H = W * 9 / 16; x, y = cx - 0.30 * W, cy - 0.70 * H
tmp = out + '.frames'; os.makedirs(tmp, exist_ok=True)
for n, (i, g) in enumerate(zip(sel, imgs)):
    pad = int(max(W, H))
    gp = cv2.copyMakeBorder(g, pad, pad, pad, pad, cv2.BORDER_CONSTANT, value=(0, 0, 0))
    xi, yi = int(round(x)) + pad, int(round(y)) + pad
    b = cv2.resize(gp[yi:yi + int(round(H)), xi:xi + int(round(W))], (OW, OH))
    t = ft[i]; cur = [h for h in hits if h['t'] <= t]
    txt = f"{label}  hit {cur[-1]['n']}/{N}  {cur[-1]['slot']} ({cur[-1]['clip']})" if cur else f'{label}'
    cv2.putText(b, txt, (16, 36), cv2.FONT_HERSHEY_SIMPLEX, 1.0, (0, 0, 0), 4); cv2.putText(b, txt, (16, 36), cv2.FONT_HERSHEY_SIMPLEX, 1.0, (255, 255, 255), 2)
    cv2.imwrite(os.path.join(tmp, f'{n:05d}.jpg'), b)
fps = len(sel) / max(1e-3, ft[sel[-1]] - ft[sel[0]])
subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-framerate', f'{fps:.3f}', '-i', os.path.join(tmp, '%05d.jpg'), '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '18', out], check=True)
iv = [h['interval'] for h in hits if 'interval' in h]
summary = dict(hits=N, seconds=round(ft[sel[-1]] - ft[sel[0]], 3), mean_interval=round(float(np.mean(iv)), 3), fps=round(fps, 2),
               crit=sum(1 for h in hits if h['slot'].startswith('critical')), ring_width=round(rw), crop=[round(x), round(y), round(W), round(H)],
               first_frame=sel[0], last_frame=sel[-1])
json.dump({'summary': summary, 'hits': hits}, open(out + '.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(json.dumps(summary, ensure_ascii=False))
for h in hits: print(h)
