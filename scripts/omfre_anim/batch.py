"""一位英雄從原片到實機套件的批次（W15）：原本要人盯的步驟都收在這裡，並記下每一步的機器時間。

  python -I scripts/omfre_anim/batch.py register <規格.json>        依武器類別把片名登記進 flowhmr_styles.lua（已登記的不動）
  python -I scripts/omfre_anim/batch.py cut      <規格.json> [片…]  從原片的武器軌跡找每一次出手，列出 [起, 命中, 迄] 與對照圖；不改規格
  python -I scripts/omfre_anim/batch.py tune     <規格.json> [片…]  雙手武器：逐支試兩臂的配合方式，把最好的寫回規格的 "arms"
  python -I scripts/omfre_anim/batch.py report   <規格.json>        每支的檢查結果與不過的原因類別
  python -I scripts/omfre_anim/batch.py all      <規格.json>        register → prep → bake → tune → 重烘 → game → film → pack → report

時間記在 <work>/時間.tsv（步驟、秒數、片數）。切點仍要人看過對照圖再填進規格：哪一次出手最像那一招，程式判斷不了。
`cut` 只有刀類找得準（柿崎 6 招都找到，命中格和人選的差 0～4 格）；長槍常出畫、火槍開槍時槍口不太動，多半找不到，要自己看原片。
"""
import copy
import json
import os
import re
import shutil
import sys
import time
from concurrent.futures import ThreadPoolExecutor

import cv2
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hero as H  # noqa: E402
import marks  # noqa: E402

ROOT = H.ROOT
STYLES = os.path.join(ROOT, 'scripts', 'flowhmr_styles.lua')
TRIES = [{'spacing': 1}, {'pole': 1}, {'share': .5}, {'share': .9}]  # 三位 50 支試過 7 種，勝出的幾乎都在這四種


# ---- 登記
def rules(spec):
    """{名單: {片名: 值}}；只收每一位、每一支都固定要的，個別調整仍寫在 flowhmr_styles.lua。"""
    hold, clips = spec['hold'] if 'hold' in spec else 'one', spec['clips']
    every = {c: 'true' for c in clips}
    armed = {c: 'true' for c, v in clips.items() if not v.get('free')}  # free：左手會離開武器的片
    blend = {'strike': 8, 'death': 6, 'skill': 4}
    out = {'SIZE_RECORD_ONLY': every, 'CAM_CONSTRAINED': every}
    if hold == 'bow':  # 稻姬 R32、玉子 R29 同一組設定：弓一直在畫面平面內，弦側看弓的彎度，弓軸看兩端的顏色
        out.update(BOW_IN_PLANE_ALL=every, BOW_FACE_BEND=every, BOW_TIP_PAINT=every, SPIKE_DEG={c: '18' for c in clips},
                   ROLL_SEAM_CLOSE={c: 'true' for c, v in clips.items() if v['kind'] in ('idle', 'run')})
    elif hold != 'one':
        if hold in ('pole', 'both'):
            out['START_AIM_BLEND'] = {c: f'{{from=0,frames={v.get("blend", blend[v["kind"]])}}}' for c, v in clips.items() if v['kind'] in blend}
            out['TWO_HAND_TIP_FLOOR'] = {c: '3' for c, v in clips.items() if v['kind'] == 'death' or v['slot'].startswith('critical')}
        if hold == 'both':
            out.update(FACE_FROM_HAND=every, LEFT_PIN=every)
        else:
            out.update(LEFT_WRIST_FIT=armed, LEFT_HOLD=armed)
        if hold == 'gun':
            out['LEFT_RANGE'] = {c: '{22,43}' for c in armed}
    return out


def register(h):
    added = []
    with H.file_lock(os.path.join(ROOT, 'target', 'w15', 'styles.lock')):
        text = open(STYLES, encoding='utf-8', newline='').read()
        block = lambda name: re.search(rf'(?m)^M\.{name}=\{{', text)
        at = block('NEW_HERO_PROFILE')
        line = text[at.start():text.index('\n', at.start())]
        if f"'{h.pre}'" not in line:
            text = text.replace(line, line.replace('prefixes={', f"prefixes={{'{h.pre}',", 1), 1)
            added.append('NEW_HERO_PROFILE')
        # 烘焙骨架靜止時比動補人體多前傾 6.2 度，不扶正每支都駝背（2026-12-25 量 10 位：頭的位置多傾中位數 5.3 度）。
        at = block('SPINE_UPRIGHT')
        if f"'{h.pre}'" not in text[at.start():text.index('\n', at.start())]:
            text = text[:at.end()] + f"'{h.pre}'," + text[at.end():]
            added.append('SPINE_UPRIGHT')
        for name, clips in rules(h.s).items():
            at = block(name)
            stop = re.compile(r'(?m)^M\.').search(text, at.end())
            body = text[at.end():stop.start() if stop else len(text)]
            if name == 'CAM_CONSTRAINED' and f"'{h.pre}'" in re.search(r'(?m)^M\.CAM_AUTO_CONSTRAIN=.*$', text).group(0):
                continue
            new = [f'{h.pre}{c}={v}' for c, v in clips.items() if not re.search(rf'\b{h.pre}{c}\b', body)]
            if new:
                text = text[:at.end()] + ','.join(new) + ',' + text[at.end():]
                added.append(f'{name}×{len(new)}')
        if added:
            H.replace_text(STYLES, text)
    print('登記：', '、'.join(added) or '都已經登記過', flush=True)


# ---- 找切點
def strokes(frames):
    """武器尖端走得快的連續段。回傳 [(起, 命中, 迄, 轉幾度)]，格號是原片的。命中＝揮完、尖端速度掉到最快的一半以下的那一格。"""
    got, full, _ = {}, None, None
    for i, f in enumerate(frames):
        r = marks.blade(f)
        if r:
            got[i] = (np.asarray(r[0], float), np.asarray(r[1], float))
    if len(got) < 20:
        return []
    k = np.array(sorted(got))
    every = np.arange(len(frames))
    tip = np.stack([np.interp(every, k, [got[i][0][a] for i in k]) for a in (0, 1)], 1)
    butt = np.stack([np.interp(every, k, [got[i][1][a] for i in k]) for a in (0, 1)], 1)
    full = np.quantile(np.linalg.norm(tip - butt, axis=1), .9)
    smooth = lambda v: np.stack([np.convolve(np.pad(v[:, a], 1, 'edge'), [.25, .5, .25], 'valid') for a in (0, 1)], 1)
    tip, butt = smooth(tip), smooth(butt)
    speed = np.r_[0, np.linalg.norm(np.diff(tip, axis=0), axis=1)] / full
    turn = np.unwrap([np.arctan2(-(t - b)[1], (t - b)[0]) for t, b in zip(tip, butt)])
    out, i = [], 1
    while i < len(speed):
        if speed[i] < .16:
            i += 1
            continue
        j = i
        while j + 1 < len(speed) and speed[j + 1] > .08:
            j += 1
        peak = i + int(np.argmax(speed[i:j + 1]))
        hit = next((q for q in range(peak, j + 1) if speed[q] < speed[peak] / 2), j)
        # 舉起武器也很快：尖端整段是往上的不算出手。
        if tip[hit][1] - tip[max(0, peak - 3)][1] > -.15 * full or abs(tip[hit][0] - tip[i][0]) > .5 * full:
            out.append((max(0, i - 6), hit, min(len(frames) - 1, hit + 14), round(abs(np.degrees(turn[hit] - turn[max(0, i - 1)])))))
        i = j + 1
    return out


def read(path):
    cap, frames = cv2.VideoCapture(path), []
    while (got := cap.read())[0]:
        frames.append(got[1])
    return frames


def cut(h, only):
    rows, found = [], {}
    names = [c for c, v in h.s['clips'].items() if v['kind'] == 'strike' and (not only or c in only)]
    for c in names:
        v = h.s['clips'][c]
        frames = read(os.path.join(ROOT, h.s['takes'][v['from']]))
        found[c] = strokes(frames)
        print(f'{c}（{v["from"]}）：' + '；'.join(f'[{a}, {b}, {z}] 轉 {d}°' for a, b, z, d in found[c]) + (f'　現在用 {v["src"]}' if 'src' in v else ''), flush=True)
        for a, b, z, d in found[c]:
            row = []
            for i in np.linspace(a, z, 10).round().astype(int).tolist():
                im = cv2.resize(frames[i][:, frames[i].shape[1] // 7:frames[i].shape[1] * 6 // 7], (240, 188))
                cv2.putText(im, f'{c} {i}' + ('*' if abs(i - b) <= (z - a) / 18 else ''), (4, 18), 0, .5, (0, 0, 255), 1)
                row.append(im)
            rows.append(np.hstack(row))
    if rows:
        out = os.path.join(h.work, '切點對照.jpg')
        cv2.imencode('.jpg', np.vstack(rows))[1].tofile(out)
        print(out)
    return found


# ---- 兩臂的配合方式
def verdict(h, c):
    d = os.path.join(h.work, 'check', c)
    name = next((f for f in os.listdir(d) if f.endswith('.json')), None) if os.path.isdir(d) else None
    return H.load(os.path.join(d, name)) if name else None


def score(check):
    """整支過 → 武器對上的格數 → 身體不符的格少。武器先於手臂：不拿刀線換手臂。"""
    s = check['summary']
    return (bool(s['clip_pass']), s['passed'], -len(s['body_bad_frames']))


def tune(h, spec_path, only):
    if h.hold in ('one', 'bow'):
        return []
    names = [c for c in h.s['clips'] if (not only or c in only) and c != 'Idle4' and verdict(h, c)]
    # 待機片很長、換手臂又幾乎沒差別，點名才試。
    need = [c for c in names if only or not verdict(h, c)['summary']['clip_pass'] and h.s['clips'][c]['kind'] != 'idle']
    root, jobs = os.path.join(h.work, 'tune'), []
    for i, way in enumerate(TRIES):
        t = copy.copy(h)
        t.work, t.s = os.path.join(root, str(i)), copy.deepcopy(h.s)
        for d in ('log', 'diag', 'check', 'pool'):
            os.makedirs(os.path.join(t.work, d), exist_ok=True)
        for d in ('retargeted', 'prop', 'baked'):
            if os.path.isdir(os.path.join(h.work, d)):
                shutil.copytree(os.path.join(h.work, d), os.path.join(t.work, d), dirs_exist_ok=True)
        if h.trial:
            t.baked, t.trial = os.path.join(t.work, 'baked'), {**h.trial, 'OM_TRIAL_BAKED': os.path.join(t.work, 'baked'), 'OM_TRIAL_PROP': os.path.join(t.work, 'prop')}
        for c in need:
            t.s['clips'][c]['arms'] = way
            jobs.append((t, c, i))

    def one(job):
        t, c, i = job
        try:
            t.retarget(c)
            t.diag(c)
            t.check(c, f'〔{TRIES[i]}〕')
            return c, i, score(verdict(t, c))
        except Exception as e:
            print(f'{c} {TRIES[i]} 沒完成：{str(e)[:200]}', flush=True)
    best = {c: (None, score(verdict(h, c))) for c in need}  # 現在的結果當底，同分就不換
    with ThreadPoolExecutor(8) as ex:
        for got in ex.map(one, jobs):
            if got and (got[0] not in best or got[2] > best[got[0]][1]):
                best[got[0]] = got[1:]
    changed = []
    with H.file_lock(os.path.join(ROOT, 'target', 'w15', 'spec.lock')):
        spec = H.load(spec_path)
        for c, (i, s) in best.items():
            print(f'{c}：選 {"不變" if i is None else TRIES[i]}（整支{"過" if s[0] else "不過"}、武器 {s[1]} 格、身體不符 {-s[2]} 格）', flush=True)
            if i is not None:
                changed.append(c)
                spec['clips'][c]['arms'] = TRIES[i]
        if changed:
            H.replace_text(spec_path, json.dumps(spec, ensure_ascii=False, indent=1) + '\n')
    h.s['clips'] = spec['clips']
    shutil.rmtree(root)
    return changed


# ---- 不過的原因
def reasons(check, kind):
    """每一條不過的理由歸到一類：起手（刻意從待機接進來）、手臂、武器、量不準、抖動、持手。"""
    s, rows = check['summary'], {r['clip_frame']: r for r in check['rows']}
    if s['clip_pass']:
        return []
    out = []
    lead = 7 if kind == 'strike' else 5 if kind == 'skill' else 0
    fail = s['failed_frames']
    late = [f for f in fail if f >= lead]
    if fail and not late:
        out.append('起手')
    if late:
        out.append('武器 ' + ','.join(map(str, late)))
    text = '；'.join(s['clip_reasons'])
    if '身體姿勢不符' in text:
        arms = all(set(k.split('_')[0] for k in rows[f]['body_over']) <= {'upperarm', 'forearm', 'elbow'} for f in s['body_bad_frames'] if f in rows)
        out.append(('手臂 ' if arms else '身體 ') + f'{len(s["body_bad_frames"])}/{s["checked"]}')
    if '持武器手不符' in text:
        out.append('持手')
    if '抖動' in text:
        out.append('抖動')
    if '未確認格' in text or '視角下' in text:
        out.append('量不準')
    if '未達' in text and not out:
        out.append('量不準')
    return out or ['其他：' + text[:60]]


def report(h):
    lines, good = ['片\t結果\t武器格\t身體不符\t原因'], 0
    for c, v in h.s['clips'].items():
        check = verdict(h, c)
        if not check:
            lines.append(f'{c}\t沒有檢查結果')
            continue
        s = check['summary']
        good += bool(s['clip_pass'])
        lines.append(f'{c}\t{"過" if s["clip_pass"] else "不過"}\t{s["passed"]}/{s["checked"]}\t{len(s["body_bad_frames"])}\t{"；".join(reasons(check, v["kind"]))}')
    lines.append(f'整支過\t{good}/{len(h.s["clips"])}')
    text = '\n'.join(lines) + '\n'
    open(os.path.join(h.work, '檢查結果.tsv'), 'w', encoding='utf-8').write(text)
    print(text, flush=True)


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    step, path, only = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3:]
    h = H.Hero(path)

    def timed(name, call, count=None):
        t = time.time()
        got = call()
        took = time.time() - t
        with open(os.path.join(h.work, '時間.tsv'), 'a', encoding='utf-8') as f:
            f.write(f'{time.strftime("%m-%d %H:%M")}\t{name}\t{took:.0f}\t{count or len(only) or len(h.s["clips"])}\n')
        print(f'── {name} {took:.0f} 秒', flush=True)
        return got
    if step == 'register':
        register(h)
    elif step == 'cut':
        timed('找切點', lambda: cut(h, only))
    elif step == 'tune':
        timed('選手臂', lambda: tune(h, path, only))
    elif step == 'report':
        report(h)
    elif step == 'all':
        register(h)
        timed('動補與 2D 關節', lambda: h.prep([]), len(h.s['takes']))
        bad = timed('烘焙、重定向、檢查', lambda: h.all([]))
        changed = timed('選手臂', lambda: tune(h, path, []))
        if changed:
            bad += timed('重烘換過手臂的片', lambda: h.all(changed), len(changed))
        if bad:
            sys.exit('這幾支沒完成，後面不做：' + '、'.join(bad))
        timed('匯出與全槽檢查', lambda: h.game([]))
        timed('並排影片', lambda: h.film([]))
        timed('套件', h.pack)
        report(h)
    else:
        sys.exit('register、cut、tune、report 或 all')


if __name__ == '__main__':
    sys.exit(main())
