"""原片的刀是純綠色、刀尖洋紅：逐格直接量出刀的線，寫成手標（flowhmr_prop_hints.json 的 `_marks`，原片名下）。

給側面拍的跑步、待機用：刀大半被身體擋住時追蹤器會抓錯線。刀視為在畫面平面內，朝鏡頭揮的攻擊不能用，
攻擊只用 `--tips` 告訴追蹤器哪一頭是刀尖。
  python -I scripts/omfre_anim/marks.py <原片名> [--write] [--sheet 圖.jpg]
"""
import argparse
import json
import math
import os
import sys

import cv2
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def blade(img):
    """(刀尖, 綠色段的另一頭, 綠色像素)；量不到回傳 None。"""
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    green = cv2.inRange(hsv, (48, 150, 70), (72, 255, 255))
    n, lab, st, _ = cv2.connectedComponentsWithStats(cv2.dilate(green, np.ones((5, 5), np.uint8)))
    if n < 2:
        return None
    big = 1 + int(np.argmax(st[1:, cv2.CC_STAT_AREA]))
    ys, xs = np.nonzero((lab == big) & (green > 0))
    if len(xs) < 60:
        return None
    pts = np.stack([xs, ys], 1).astype(float)
    mid = pts.mean(0)
    axis = np.linalg.svd(pts - mid, full_matrices=False)[2][0]
    t = (pts - mid) @ axis
    ends = [pts[t <= np.quantile(t, .02)].mean(0), pts[t >= np.quantile(t, .98)].mean(0)]
    tip = cv2.inRange(hsv, (140, 90, 60), (165, 255, 255))
    near = [tip[max(0, int(y) - 25):int(y) + 26, max(0, int(x) - 25):int(x) + 26].astype(bool).sum() for x, y in ends]
    edge = [min(x, y, img.shape[1] - 1 - x, img.shape[0] - 1 - y) < 12 for x, y in ends]
    if max(near) >= 8:
        a, b = ends if near[0] >= near[1] else ends[::-1]
    elif edge[0] != edge[1]:  # 刀尖出畫：碰到畫面邊的那頭是刀尖
        a, b = ends if edge[0] else ends[::-1]
    else:
        return None
    return a, b, pts


def angle(v):
    return math.degrees(math.atan2(-v[1], v[0]))


def wrap(a):
    return (a + 180) % 360 - 180


def measure(frames):
    seen = {i: r for i, r in ((i, blade(f)) for i, f in enumerate(frames)) if r}
    full = np.quantile([np.linalg.norm(a - b) for a, b, _ in seen.values()], .9)
    # 刀是彎的：只露出靠刀尖的一段時，那一段的方向和整支不同。彎度由整支都看得到的格量。
    bend = []
    for a, b, pts in seen.values():
        if np.linalg.norm(a - b) > .93 * full:
            u = (a - b) / np.linalg.norm(a - b)
            m = pts[abs((pts - (a + b) / 2) @ u) < 6].mean(0)
            bend.append(wrap(angle(a - m) - angle(m - b)))
    bend = float(np.median(bend))
    out = {}
    for i, (a, b, _) in seen.items():
        part = min(1.0, np.linalg.norm(a - b) / full)
        turn = math.radians(angle(a - b) - bend * (1 - part))
        base = a - full * np.array([math.cos(turn), -math.sin(turn)])
        out[i] = [round(float(x), 1) for x in (*base, *a)]
    return out, bend, full


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('name')
    ap.add_argument('--write', action='store_true')
    ap.add_argument('--tips', action='store_true', help='只寫刀尖方向（攻擊用，不動前後傾斜）')
    ap.add_argument('--sheet')
    ap.add_argument('--drop', default='', help='量錯的格：12,30-34')
    a = ap.parse_args()
    sys.stdout.reconfigure(encoding='utf-8')
    cap, frames = cv2.VideoCapture(os.path.join(ROOT, 'third_party/flowhmr/output', a.name, a.name + '_30fps.mp4')), []
    while (got := cap.read())[0]:
        frames.append(got[1])
    marks, bend, full = measure(frames)
    for part in filter(None, a.drop.split(',')):
        lo, hi = (part.split('-') * 2)[:2]
        for i in range(int(lo), int(hi) + 1):
            marks.pop(i, None)
    print(f'{a.name}：{len(marks)}/{len(frames)} 格量到刀，刀長 {full:.0f} 像素，前後半段差 {bend:.1f}°')
    turn = [wrap(angle(np.subtract(marks[i][2:], marks[i][:2])) - angle(np.subtract(marks[i - 1][2:], marks[i - 1][:2]))) for i in marks if i - 1 in marks]
    print(f'相鄰格最多轉 {max(map(abs, turn)):.1f}°')
    if a.sheet:
        tiles = []
        for i in range(0, len(frames), max(1, len(frames) // 64)):
            f = frames[i].copy()
            if i in marks:
                x0, y0, x1, y1 = map(int, marks[i])
                cv2.line(f, (x0, y0), (x1, y1), (0, 0, 255), 4)
            cv2.putText(f, str(i), (10, 60), 0, 2, (0, 0, 0), 4)
            tiles.append(cv2.resize(f, (260, 260 * f.shape[0] // f.shape[1])))
        cv2.imwrite(a.sheet, np.vstack([np.hstack(tiles[k:k + 8]) for k in range(0, len(tiles) // 8 * 8, 8)]))
    if a.write:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import hero
        with hero.file_lock(os.path.join(ROOT, 'target', 'w15', 'prop_hints.lock')):
            p = os.path.join(ROOT, 'scripts', 'flowhmr_prop_hints.json')
            raw = open(p, encoding='utf-8', newline='').read()
            hints = json.loads(raw)
            if a.tips:
                hints[a.name] = {'_over_tip_colour': True, **{str(i): [round(m[2] - m[0], 1), round(m[3] - m[1], 1)] for i, m in marks.items()}}
            else:
                hints[a.name] = {'_marks': {str(i): m for i, m in marks.items()}}
            hero.replace_text(p, json.dumps(hints, ensure_ascii=False, indent=1) + ('\n' if raw.endswith('\n') else ''))


if __name__ == '__main__':
    main()
