# 實機滑步量測（B 2026-11-30，巡檢：量測工具修正併進正式工具，A 以後用這支）。讀 UE 的 OM_ANIM_TRACE log，算著地腳每格
# 水平位移（腳長 3009 遊戲單位的 %）。
#
# 取樣（--sampling）：
#   v2（預設）：trace 的 move_feet 在 actor Tick 讀 GetBoneLocation，骨架是上一格 evaluate 的姿勢、模型位置和朝向卻是這一格的；
#       畫面在 TG_PostPhysics 用同一格的姿勢畫。所以畫面上第 f 格的腳＝第 f+1 格紀錄的腳換回第 f 格的模型位置（move … shown=）
#       和朝向（pose … comp=）：腳(f) = shown(f) + Rz(comp(f) − comp(f+1)) · (紀錄(f+1) − shown(f+1))。只有 trace 時窗
#       （換片後 1.2 秒、轉角 0.5 秒）兩格都有 shown、comp 才換得了，其他格退回 raw 並標 raw。
#   raw：舊算法（第 f 格紀錄的腳直接相減），切換、轉向那幾格會失真（起步第 1 格 35～43%，實際約 10%），留著對照舊數字。
#
# 模式：
#   start [--frames N]       每次 idle 類 → move 類起步，第 1～N 格（第 1 格是切換格）
#   corner --at F [--frames N]  第 F 格前 3 格到後 N 格（轉角、掉頭；F 取 trace 的 turn／move_catch_up 那格）
#   steady                   第一次起步後第 30 格以後、排除一格轉 >3° 前後 10 格，著地格中位數／p90（巡檢：穩定跑只算著地格）
# 著地＝這格較低的那隻腳，這格和前一格都在區間最低腳 +150 單位內。--actor 預設 OmHeroDateMasamune_0。
# 用法：python scripts/flowhmr_feet_slide.py <ue-p1.log> start|corner|steady [--at F] [--frames N] [--sampling v2|raw] [--json OUT]
import argparse, json, math, re, sys
import numpy as np

FOOT = 3009.0
ap = argparse.ArgumentParser()
ap.add_argument('log')
ap.add_argument('mode', choices=['start', 'corner', 'steady'])
ap.add_argument('--at', type=int)
ap.add_argument('--frames', type=int, default=None)
ap.add_argument('--sampling', choices=['v2', 'raw'], default='v2')
ap.add_argument('--actor', default='OmHeroDateMasamune_0')
ap.add_argument('--json')
a = ap.parse_args()
num = lambda k, s: float(re.search(k + r'=([-\d.]+)', s).group(1))
vec = lambda k, s: np.array([float(x) for x in re.search(k + r'=\(?([-\d.,]+)', s).group(1).strip(',').split(',')])

fr, starts = {}, []
for line in open(a.log, encoding='utf-8', errors='replace'):
    if a.actor not in line or 'OM_ANIM_TRACE' not in line: continue
    body = line.split('OM_ANIM_TRACE ')[1]
    m = re.search(r'frame=(\d+)', body)
    if not m: continue
    f = int(m.group(1)); d = fr.setdefault(f, {}); k = body.split()[0]
    if k == 'switch' and re.search(r' (idle\w*|\w+_idle) -> (move|\w+_move) ', body): starts.append(f)
    elif k == 'move' and 'shown=' in body: d['shown'] = vec('shown', body)[:2]
    elif k == 'move_feet' and ' move frame' in body: d['l'] = vec(' l', body); d['r'] = vec(' r', body)
    elif k == 'pose' and 'comp=' in body: d['comp'] = num('comp', body)


def feet(f):
    """畫面上第 f 格的兩腳和取樣方式。"""
    p, q = fr.get(f, {}), fr.get(f + 1, {})
    if a.sampling == 'v2' and all(k in p for k in ('shown', 'comp')) and all(k in q for k in ('shown', 'comp', 'l')):
        t = math.radians(p['comp'] - q['comp']); c, s = math.cos(t), math.sin(t)
        out = {}
        for side in 'lr':
            v = q[side][:2] - q['shown']
            out[side] = np.array([p['shown'][0] + c * v[0] - s * v[1], p['shown'][1] + s * v[0] + c * v[1], q[side][2]])
        return out, 'v2'
    if 'l' in p: return {'l': p['l'], 'r': p['r']}, 'raw'
    return None, None


def rows(f0, f1):
    P = {f: feet(f) for f in range(f0, f1 + 1)}
    zs = [min(x[0]['l'][2], x[0]['r'][2]) for x in P.values() if x[0]]
    if not zs: return []
    ground = min(zs); out = []
    for f in range(f0 + 1, f1 + 1):
        (p, hp), (q, hq) = P[f - 1], P[f]
        if not p or not q: continue
        # 一格 v2、一格 raw 不能相減（兩種取樣差一格的姿勢）：這對格都用 raw。
        if hp != hq:
            if 'l' not in fr.get(f - 1, {}) or 'l' not in fr.get(f, {}): continue
            p = {'l': fr[f - 1]['l'], 'r': fr[f - 1]['r']}; q = {'l': fr[f]['l'], 'r': fr[f]['r']}; hp = hq = 'raw'
        side = 'l' if q['l'][2] <= q['r'][2] else 'r'
        out.append({'frame': f, 'side': side, 'planted': bool(q[side][2] <= ground + 150 and p[side][2] <= ground + 150),
                    'slide_pct': round(float(np.linalg.norm(q[side][:2] - p[side][:2])) / FOOT * 100, 2),
                    'sampling': 'v2' if hp == hq == 'v2' else 'raw'})
    return out


res = {'log': a.log, 'mode': a.mode, 'sampling': a.sampling}
if a.mode == 'start':
    N = a.frames or 18; res['starts'] = []
    for f0 in starts:
        rr = rows(f0, f0 + N)
        for r in rr: r['k'] = r['frame'] - f0
        res['starts'].append({'switch_frame': f0, 'rows': rr})
        print(f'== start {f0}')
        for r in rr: print(f"  {'*' if r['planted'] else ' '} k={r['k']:2d} {r['side']} {r['slide_pct']:6.1f}%  {r['sampling']}")
elif a.mode == 'corner':
    if a.at is None: sys.exit('corner needs --at FRAME')
    N = a.frames or 12
    rr = rows(a.at - 3, a.at + N)
    for r in rr: r['k'] = r['frame'] - a.at
    res['corner'] = {'at': a.at, 'rows': rr}
    print(f'== corner {a.at}')
    for r in rr: print(f"  {'*' if r['planted'] else ' '} k={r['k']:+3d} {r['side']} {r['slide_pct']:6.1f}%  {r['sampling']}")
else:
    if not starts: sys.exit('no start in the log')
    f0 = starts[0]; last = max(f for f in fr if 'l' in fr[f])
    turns = [f for f in fr if 'comp' in fr[f] and 'comp' in fr.get(f - 1, {}) and abs((fr[f]['comp'] - fr[f - 1]['comp'] + 180) % 360 - 180) > 3]
    rr = [r for r in rows(f0, last) if r['frame'] - f0 > 30 and r['planted'] and all(abs(r['frame'] - t) > 10 for t in turns)]
    v = np.array([r['slide_pct'] for r in rr])
    res['steady'] = {'n': len(v), 'median': round(float(np.median(v)), 2) if len(v) else None,
                     'p90': round(float(np.percentile(v, 90)), 2) if len(v) else None,
                     'v2_rows': sum(1 for r in rr if r['sampling'] == 'v2')}
    print(f"steady planted n={res['steady']['n']} median {res['steady']['median']}% p90 {res['steady']['p90']}% (v2 rows {res['steady']['v2_rows']})")
if a.json:
    json.dump(res, open(a.json, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
