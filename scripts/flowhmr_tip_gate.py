# 烘之前的刀向擋關（B 2026-12-21，巡檢：「追蹤的刀尖端落在洋紅上、刀尖在握刀手前方」自動檢查，烘之前就擋）。
#
# 起因：武士刀第二批，追蹤器把刀向讀反（明智的長髮與紅披風、片倉換手），或片名沒登記追蹤色、改抓別的直線（showreel-workflow.md
# 10.4）。烘完的離線檢查拿同一條線比對，所以照樣「通過」，要進遊戲錄影才看得出來。這支只看原片畫面，不看追蹤器自己的判斷：
#   1. 片名要在 flowhmr_prop_colors.json 有 shaft（刀身色）；沒有就直接不過。
#   2. 逐格從追蹤結果的握點（gpx）沿刀向（img_deg）走：刀身色的點要落在握點「前方」（刀向那一側），比後方多。
#   3. 握點離最近的刀身色點不超過 --grip-px（抓錯手時握點不在刀上）。
#   4. 刀尖色（洋紅）在這條線上要落在握點前方；只在後方看得到就是刀尖讀反。線上看不到刀尖色的格（刀尖出畫、被擋）不判。
# 刀身在畫面上太短（少於 --min-px 個點，刀正對鏡頭或被擋）的格不判。
# 追蹤結果用 target/flowhmr/prop/<name>.json；沒有或要重算時加 --track：照 flowhmr_clip.lua 的參數只跑追蹤，寫到 --out，不動共用 prop。
#
#   python -I scripts/flowhmr_tip_gate.py --name Fh_AkechiMitsuhide_R38Crit22 --out <dir> [--track] [--grip-hand r] [--window 11-17]
# 攻擊片用 --window 11-17（出手格 14 與前後 3 格，爆擊定格落在出手格後約 3 格）；舉刀途中的錯格只列出。
# 限制：衣服和刀身同色（片倉的綠衣）時刀身色點會混進衣服，刀向那項可能誤報或漏報，要看標示圖。
#   exit 0 = 過；1 = 不過（印出不過的格，--out 下有標示圖 <name>_tipgate.jpg）
import argparse
import json
import math
import os
import subprocess
import sys

import cv2
import numpy as np

sys.stdout.reconfigure(encoding='utf-8')
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ap = argparse.ArgumentParser()
ap.add_argument('--name', required=True)
ap.add_argument('--out', required=True)
ap.add_argument('--track', action='store_true', help='先只跑追蹤（寫到 --out），不用共用 prop 結果')
ap.add_argument('--grip-hand', default='r')
ap.add_argument('--min-px', type=int, default=30, help='刀身色點少於這個數的格不判')
ap.add_argument('--grip-px', type=float, default=100.0, help='握點離最近的刀身色點超過這個距離（像素）就是握點不在刀上')
ap.add_argument('--window', default=None, help='只在這些格擋（例如攻擊片 11-17＝出手格 14 前後 3 格）；其他格只列出不擋')
ap.add_argument('--max-bad', type=int, default=0, help='允許不過的格數')
args = ap.parse_args()
os.makedirs(args.out, exist_ok=True)

colors = json.load(open(os.path.join(ROOT, 'scripts', 'flowhmr_prop_colors.json'), encoding='utf-8')).get(args.name) or {}
if not colors.get('shaft'):
    print(f'{args.name}: flowhmr_prop_colors.json 沒有登記這個片名的刀身色（showreel-workflow.md 10.4 第 2 步）')
    sys.exit(1)

# 色表讀法照 flowhmr_prop_track.py color_ranges（名稱、6 個數、3 個數、"a,b,c" 字串或它們的清單；H 低於上限時繞過 0）
NAMED = {'green': (30, 60, 80, 255, 40, 255)}
def ranges(spec):
    if isinstance(spec, str):
        if spec in NAMED:
            return [NAMED[spec]]
        spec = [int(v) for v in spec.split(',')]
    if spec and all(isinstance(v, (int, float)) for v in spec):
        spec = [spec]
    out = []
    for r_ in spec:
        if isinstance(r_, str):
            out += ranges(r_)
        elif len(r_) == 6:
            out.append(tuple(int(v) for v in r_))
        elif len(r_) == 3:
            out.append((int(r_[0]), int(r_[1]), int(r_[2]), 255, 40, 255))
    return out
def mask(hsv, rs):
    m = np.zeros(hsv.shape[:2], np.uint8)
    for h0, h1, s0, s1, v0, v1 in rs:
        if h0 <= h1:
            m |= cv2.inRange(hsv, (h0, s0, v0), (h1, s1, v1))
        else:
            m |= cv2.inRange(hsv, (h0, s0, v0), (179, s1, v1)) | cv2.inRange(hsv, (0, s0, v0), (h1, s1, v1))
    return m
shaft = ranges(colors['shaft'])
tip = ranges(colors.get('tip') or [140, 175, 80, 255, 60, 255])

prop = os.path.join(ROOT, 'target', 'flowhmr', 'prop', args.name + '.json')
if args.track:
    prop = os.path.join(args.out, args.name + '.json')
    cmd = [sys.executable, '-I', os.path.join(ROOT, 'scripts', 'flowhmr_prop_track.py'), '--name', args.name, '--kind', 'blade',
           '--grip-hand', args.grip_hand, '--out', prop, '--overlay', os.path.join(args.out, args.name + '_track.png')]
    r = subprocess.run(cmd, cwd=ROOT)
    if r.returncode:
        print(f'{args.name}: 追蹤失敗 exit {r.returncode}')
        sys.exit(1)
if not os.path.isfile(prop):
    print(f'{args.name}: 沒有追蹤結果 {prop}（加 --track）')
    sys.exit(1)
rows = json.load(open(prop, encoding='utf-8'))['rows']

cap = cv2.VideoCapture(os.path.join(ROOT, 'third_party', 'flowhmr', 'output', args.name, args.name + '_30fps.mp4'))
frames = []
while True:
    ok, f = cap.read()
    if not ok:
        break
    frames.append(f)
if len(frames) != len(rows):
    print(f'{args.name}: 影片 {len(frames)} 格，追蹤 {len(rows)} 列，對不上')
    sys.exit(1)

win = None
if args.window:
    a_, b_ = (int(x) for x in args.window.split('-'))
    win = range(a_, b_ + 1)
bad, judged, ims = [], 0, []
for i, (f, r) in enumerate(zip(frames, rows)):
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    g = mask(hsv, shaft)
    m = mask(hsv, tip)
    dbg = f.copy()
    note = '-'
    if r.get('gpx') is not None and r.get('img_deg') is not None:
        gx, gy = r['gpx']
        a = math.radians(r['img_deg'])
        d = np.array([math.cos(a), -math.sin(a)])          # img_deg 是 y 朝上（prop_track: atan2(-u_y, u_x)）
        ys, xs = np.nonzero(g)
        if len(xs) >= args.min_px:
            v = np.stack([xs - gx, ys - gy], 1).astype(float)
            along = v @ d
            across = np.abs(v @ np.array([-d[1], d[0]]))
            # 刀身色裡離這條線不遠的點（畫面別處的綠不算）
            near = across < max(12.0, 0.15 * np.abs(along).max())
            fwd, back = int(np.sum(near & (along > 8))), int(np.sum(near & (along < -8)))
            if fwd + back >= args.min_px:
                judged += 1
                ok_dir = fwd > back
                # 握點要在刀上：追蹤抓錯手（片倉爆擊2：原片前手拿刀，握點落在後腰）時，刀身色離握點很遠。
                gap = float(np.sqrt((v ** 2).sum(1)).min())
                ok_grip = gap <= args.grip_px
                ok_tip = True
                if ok_dir:
                    # 刀尖色在這條線上的哪一側：只在握點後方看得到就是刀尖讀反；線上都沒有（刀尖出畫、被擋）不判。
                    # 不拿「最遠的刀身色點」比：深綠衣褲（柳生的袴）也會落進刀身色，最遠點跑到膝蓋上。
                    my, mx = np.nonzero(m)
                    if len(mx):
                        w = np.stack([mx - gx, my - gy], 1).astype(float)
                        wa = w @ d
                        wn = np.abs(w @ np.array([-d[1], d[0]])) < 20
                        tf, tb = int(np.sum(wn & (wa > 8))), int(np.sum(wn & (wa < -8)))
                        ok_tip = not (tb >= 3 and tb > tf)
                        if tf:
                            far = np.array([gx, gy]) + d * wa[wn & (wa > 8)].max()
                            cv2.circle(dbg, (int(far[0]), int(far[1])), 30, (255, 0, 255), 2)
                note = 'ok' if ok_dir and ok_tip and ok_grip else ('握點不在刀上' if not ok_grip else '刀向反' if not ok_dir else '刀尖色在握點後方')
                if note != 'ok':
                    bad.append((i, note, fwd, back, gap))
        end = (int(gx + d[0] * 200), int(gy + d[1] * 200))
        cv2.line(dbg, (int(gx), int(gy)), end, (0, 0, 255) if note not in ('ok', '-') else (0, 200, 255), 3)
        cv2.circle(dbg, (int(gx), int(gy)), 8, (0, 255, 255), 2)
    cv2.putText(dbg, f'{i} {"BAD" if note not in ("ok", "-") else note}', (10, 40), 0, 1.4, (0, 0, 255), 3)
    ims.append(cv2.resize(dbg, (int(dbg.shape[1] * 240 / dbg.shape[0]), 240)))
while len(ims) % 5:
    ims.append(np.zeros_like(ims[0]))
cv2.imwrite(os.path.join(args.out, args.name + '_tipgate.jpg'), np.vstack([np.hstack(ims[k:k + 5]) for k in range(0, len(ims), 5)]))
for i, note, fwd, back, gap in bad:
    print(f'  格 {i}{"" if win is None or i in win else "（窗外，只列出）"}: {note}（握點前方刀身點 {fwd}、後方 {back}、握點到刀身 {gap:.0f} px）')
hard = [x for x in bad if win is None or x[0] in win]
passed = len(hard) <= args.max_bad
print(f'{args.name}: 判 {judged}/{len(rows)} 格，不過 {len(bad)} 格（擋 {len(hard)} 格{"，窗 " + args.window if win else ""}）→ {"過" if passed else "不過"}')
sys.exit(0 if passed else 1)
