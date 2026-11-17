# Weapon size and grip, source video against the game (使用者 2026-11-18「你的武器大小要先對上 才能繼續動補」,
# .claude/skills/weapon-mocap/SKILL.md 1). Per clip:
#   source: the prop's whole length (the 90th percentile of the grip-to-tip plus grip-to-butt runs the tracker measured,
#           target/flowhmr/prop/<clip>.json run_m), where the fist holds it (butt run / whole length, on frames whose grip
#           sat on the line and whose run was near full length), against the person's head height and arm (shoulder to
#           wrist) from FlowHMR's joints.
#   game:   the weapon mesh (100 cm along X) times its length, the grip (moba_tripo_hero_visuals.lua weapons: grip is a
#           fraction of the length from the centre, -0.5 the butt), against the hero rig's head height and arm
#           (target/flowhmr/retargeted/<clip>-<hero>.json hero_ref_head_cm, hero_ref_arm_cm).
# The pass/fail on size is flowhmr_weapon_check.py summary.size (B 1befe83f, the person's box as the scale): this tool's
# source length comes from the tracker's camera depth, which reads 20-35% short, and is kept for the arm-based column only.
#   python -I scripts/flowhmr_weapon_size.py --hero sasaki_kojiro [--clips Fh_A,Fh_B] [--md out.md] [--json out.json]
import argparse
import glob
import json
import os
import re

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(ROOT, 'target', 'flowhmr')
VISUALS = os.path.join(ROOT, 'scripts', 'lua_data', 'templates', 'moba_tripo_hero_visuals.lua')
HEAD, L_SH, R_SH, L_EL, R_EL, L_WR, R_WR, L_FOOT, R_FOOT = 15, 16, 17, 18, 19, 20, 21, 10, 11
LIMIT = 0.10

ap = argparse.ArgumentParser()
ap.add_argument('--hero', required=True)
ap.add_argument('--clips', default=None)
ap.add_argument('--md', default=None)
ap.add_argument('--json', default=None)
a = ap.parse_args()


def weapon(hero):
    text = open(VISUALS, encoding='utf-8').read()
    m = re.search(r'^\s*' + re.escape(hero) + r"=\{mesh='([\w]+)',hand='(hand_[lr])',length=([\d.]+),grip=(-?[\d.]+)", text, re.M)
    if not m:
        raise SystemExit(f'{hero}: no weapon in {VISUALS}')
    return {'mesh': m.group(1), 'hand': m.group(2), 'length_cm': 100.0 * float(m.group(3)), 'grip_frac': 0.5 + float(m.group(4))}


def source(clip, hand):
    prop = os.path.join(WORK, 'prop', clip + '.json')
    if not os.path.isfile(prop):
        return None
    d = json.load(open(prop, encoding='utf-8'))
    runs = [(r['run_m'], r.get('grip_on_line')) for r in d['rows'] if r and r.get('run_m')]
    if not runs:
        return {'note': 'prop json predates run_m: rerun flowhmr_prop_track.py'}
    tot = np.array([t + b for (t, b), _ in runs])
    L = float(np.percentile(tot, 90))
    fr = [b / (t + b) for (t, b), on in runs if on and t + b >= 0.85 * L and t + b > 0]
    J = np.asarray(np.load(os.path.join(ROOT, 'third_party', 'flowhmr', 'output', clip, 'flowhmr_latest.npz'))['local_joints_positions'], float)
    head = J[:, HEAD, 1] - np.minimum(J[:, L_FOOT, 1], J[:, R_FOOT, 1])
    sh, el, wr = (R_SH, R_EL, R_WR) if d.get('grip_hand') == 'r' else (L_SH, L_EL, L_WR)
    arm = np.linalg.norm(J[:, el] - J[:, sh], axis=1) + np.linalg.norm(J[:, wr] - J[:, el], axis=1)
    return {'length_m': round(L, 3), 'grip_frac': round(float(np.median(fr)), 3) if len(fr) >= 3 else None, 'grip_frames': len(fr),
            'head_m': round(float(np.percentile(head, 90)), 3), 'arm_m': round(float(np.median(arm)), 3)}


def game(clip, hero, w):
    rt = os.path.join(WORK, 'retargeted', f'{clip}-{hero}.json')
    if not os.path.isfile(rt):
        return None
    r = json.load(open(rt, encoding='utf-8'))
    arm = (r.get('hero_ref_arm_cm') or {}).get('_' + w['hand'][-1])
    return {'length_cm': w['length_cm'], 'grip_frac': round(w['grip_frac'], 3), 'head_cm': r.get('hero_ref_head_cm'), 'arm_cm': arm}


w = weapon(a.hero)
clips = a.clips.split(',') if a.clips else sorted({os.path.basename(p)[:-len(f'-{a.hero}.json')] for p in
                                                   glob.glob(os.path.join(WORK, 'retargeted', f'Fh_*-{a.hero}.json'))})
out = []
for c in clips:
    s, g = source(c, w['hand']), game(c, a.hero, w)
    row = {'clip': c, 'source': s, 'game': g}
    if s and g and 'length_m' in s:
        ratio = lambda num, den: round(num / den, 3) if den else None
        row['source_per_head'] = ratio(s['length_m'], s['head_m'])
        row['game_per_head'] = ratio(g['length_cm'], g['head_cm'])
        row['source_per_arm'] = ratio(s['length_m'], s['arm_m'])
        row['game_per_arm'] = ratio(g['length_cm'], g['arm_cm'])
        rel = lambda x, y: round(x / y - 1.0, 3) if x and y else None
        row['length_off_head'] = rel(row['game_per_head'], row['source_per_head'])
        row['length_off_arm'] = rel(row['game_per_arm'], row['source_per_arm'])
        row['grip_off'] = round(g['grip_frac'] - s['grip_frac'], 3) if s.get('grip_frac') is not None else None
        row['grip_ok'] = row['grip_off'] is not None and abs(row['grip_off']) <= LIMIT
    out.append(row)
    print(json.dumps(row, ensure_ascii=False))
if a.json:
    json.dump({'hero': a.hero, 'weapon': w, 'limit': LIMIT, 'rows': out}, open(a.json, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
if a.md:
    pct = lambda x: '—' if x is None else f'{x * 100:+.0f}%'
    f2 = lambda x: '—' if x is None else f'{x:.2f}'
    lines = [f'| 片 | 原片 長/頭高 | 遊戲 長/頭高 | 差 | 原片 長/臂長 | 遊戲 長/臂長 | 差 | 握點（原片→遊戲，從尾端算） | 握點差 |', '|---|---|---|---|---|---|---|---|---|']
    for r_ in out:
        s = r_['source'] or {}
        g = r_['game'] or {}
        lines.append(f"| {r_['clip']} | {f2(r_.get('source_per_head'))} | {f2(r_.get('game_per_head'))} | {pct(r_.get('length_off_head'))} | "
                     f"{f2(r_.get('source_per_arm'))} | {f2(r_.get('game_per_arm'))} | {pct(r_.get('length_off_arm'))} | "
                     f"{f2(s.get('grip_frac'))}→{f2(g.get('grip_frac'))} | {pct(r_.get('grip_off'))} |")
    open(a.md, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
