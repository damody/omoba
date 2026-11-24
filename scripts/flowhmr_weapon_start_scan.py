# A two-handed weapon's jump where the game starts a slot from the idle (B 2026-11-24, 巡檢): list only, never fails.
#
# 村上 CastJ5R: from the idle into the cast the axe swung 57 degrees in one frame. The bake's start blend (--start-pose,
# --start-blend) eases the body into the clip, but the two-handed aim (flowhmr_ue_retarget.py two_hand_lines, which
# add-to-game hands to OmTwoHandGrip) is the video's own direction from the first key, so the weapon does not ease in. HBFF
# measures the hips only and does not see this.
#
# For every hero bound in the game (omfue OmContentClasses.cpp: the clip, its slot and Binding.StartSeconds), with the
# idle slot's clip and each cast / attack / critical slot's clip retargeted two-handed (target/flowhmr/retargeted/
# <clip>-<hero>.json two_hand_lines_final, else two_hand_lines: the pole's tip-wise line per key, component space):
#   end   the angle between the idle's last key and the slot clip's key where the game starts it (StartSeconds x 30)
#   best  the same against the idle's nearest key (the game may leave the idle anywhere in its loop)
#   line only  the end angle folded at 90 (which end is the tip left out): near 180 end with a small line-only angle is a
#         tip turned round, not the line swung
# Rows over --limit (default 30 degrees) at the idle's end are listed, worst first, then attack into attack (the previous
# attack's last played key against the next attack's start key), then the ones not measured and why.
# A retarget json newer than the hero's clip in omfue may hold a newer aim than the game plays; such rows are marked.
# Last, the ability slots (ability_*, 巡檢 2026-11-24, 本多 Rouse: the spear stood up for a frame and fell back, 190 degrees
# read at the hips): the same idle-end angle at the slot's start, listed apart so the rows above stay as they were. An
# ability with a cast time plays the cast slot first, so its start may follow the cast, not the idle.
# Then every row above again with the idle's line turned about the vertical by the two clips' shoulder headings
# (hero_aim_yaw_deg; 巡檢 2026-11-24, 本多 Rouse: baked to a front 168.5 degrees off the idle's, its 158.9 mostly that): the
# component-space angle reads high where the two clips face apart; this column takes the heading out. List only.
#
#   target/flowhmr/venv/Scripts/python.exe -I scripts/flowhmr_weapon_start_scan.py [--limit 30] [--hero NAME] [--out FILE]
import argparse
import json
import math
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(ROOT, 'target', 'flowhmr')
CPP = os.path.join(ROOT, 'omfue', 'Plugins', 'OmRuntime', 'Source', 'OmGenerated', 'Private', 'OmContentClasses.cpp')
ADDED = os.path.join(ROOT, 'omfue', 'Content', 'Omoba', 'Characters', 'AddedClipsV1')
FPS = 30
SLOT = re.compile(r'^(cast|attack(_\d+)?|critical(_\d+)?)$')
ABILITY = re.compile(r'^ability_')

ap = argparse.ArgumentParser()
ap.add_argument('--limit', type=float, default=30.0)
ap.add_argument('--hero')
ap.add_argument('--out')
a = ap.parse_args()

text = open(CPP, encoding='utf-8', errors='replace').read()
binding = re.compile(r'AddedClipsV1/([\w]+)/([\w]+)\.[\w]+"\)\)\);\s*Binding\.StartSeconds = ([\d.\-]+)f;\s*Binding\.EndSeconds = ([\d.\-]+)f;.*?NativeAnimations\.Add\(FName\(TEXT\("([^"]+)"', re.S)
slots = {}
ends = {}
for hero, asset, start, end, slot in binding.findall(text):
    if not asset.startswith(hero + '_'):
        continue
    slots.setdefault(hero, {})[slot] = (asset[len(hero) + 1:], float(start))
    ends[(hero, slot)] = float(end)


def lines_of(clip, hero):
    path = os.path.join(WORK, 'retargeted', f'{clip}-{hero}.json')
    if not os.path.isfile(path):
        return None, 'no retarget json', None
    j = json.load(open(path, encoding='utf-8'))
    lines = j.get('two_hand_lines_final') or j.get('two_hand_lines')
    if not (isinstance(lines, list) and len(lines) > 1):
        return None, 'not retargeted two-handed', path
    return lines, None, path


def angle(u, v):
    nu, nv = math.sqrt(sum(c * c for c in u)), math.sqrt(sum(c * c for c in v))
    d = sum(x * y for x, y in zip(u, v)) / (nu * nv)
    return math.degrees(math.acos(max(-1.0, min(1.0, d))))


def newer_than_game(path, hero, clip):
    asset = os.path.join(ADDED, hero, f'{hero}_{clip}.uasset')
    return os.path.isfile(asset) and os.path.getmtime(path) > os.path.getmtime(asset) + 60


over, under, skipped, chain = [], [], [], []
ab_rows, ab_skipped = [], []
turned = []


def shoulders_of(clip, hero):
    path = os.path.join(WORK, 'retargeted', f'{clip}-{hero}.json')
    try:
        y = (json.load(open(path, encoding='utf-8')).get('hero_aim_yaw_deg') or {}).get('shoulders')
    except (OSError, ValueError):
        return None
    return y if isinstance(y, list) and y else None


def turned_angle(idle_line, idle_yaw, line, yaw):
    # The idle's line turned about the vertical by yaw - idle_yaw (degrees), against the clip's line.
    t = math.radians(yaw - idle_yaw)
    c, s_ = math.cos(t), math.sin(t)
    return angle((idle_line[0] * c - idle_line[1] * s_, idle_line[0] * s_ + idle_line[1] * c, idle_line[2]), line)


def add_turned(hero, slot, clip, idle_clip, idle_lines, lines, k):
    yi, yc = shoulders_of(idle_clip, hero), shoulders_of(clip, hero)
    if not yi or not yc:
        turned.append((-1.0, f'{hero:20s} {slot:32s} {clip:36s} no hero_aim_yaw_deg (an older retarget)'))
        return
    ki = min(len(yi) - 1, len(idle_lines) - 1)
    kc = min(len(yc) - 1, k)
    d = turned_angle(idle_lines[-1], float(yi[ki]), lines[k], float(yc[kc]))
    turned.append((d, f'{hero:20s} {slot:32s} {clip:36s} key {k:3d} | headings {float(yi[ki]):7.1f} -> {float(yc[kc]):7.1f} deg, '
                      f'idle end turned {d:5.1f} deg (line only {min(d, 180.0 - d):5.1f})'))
for hero in sorted(slots):
    if a.hero and hero != a.hero:
        continue
    bound = slots[hero]
    if 'idle' not in bound or not bound['idle'][0].startswith('Fh_'):
        continue
    idle_clip = bound['idle'][0]
    idle_lines, why, idle_path = lines_of(idle_clip, hero)
    if idle_lines is None:
        continue  # not a two-handed hero's idle: nothing to compare
    for slot, (clip, start) in sorted(bound.items()):
        if ABILITY.match(slot):
            if not clip.startswith('Fh_'):
                ab_skipped.append(f'{hero:20s} {slot:32s} {clip:36s} library clip (no retarget aim)')
                continue
            lines, why, path = lines_of(clip, hero)
            if lines is None:
                ab_skipped.append(f'{hero:20s} {slot:32s} {clip:36s} {why}')
                continue
            k = min(len(lines) - 1, max(0, int(round(start * FPS))))
            end = angle(idle_lines[-1], lines[k])
            best = min(angle(d, lines[k]) for d in idle_lines)
            note = ' [retarget json newer than the game clip]' if (newer_than_game(path, hero, clip) or newer_than_game(idle_path, hero, idle_clip)) else ''
            ab_rows.append((end, f'{hero:20s} {slot:32s} {clip:36s} start {start:.2f} s (key {k:3d}) | idle end {end:5.1f} deg '
                                 f'(line only {min(end, 180.0 - end):5.1f}), nearest idle key {best:5.1f} deg{note}'))
            add_turned(hero, slot, clip, idle_clip, idle_lines, lines, k)
            continue
        if not SLOT.match(slot):
            continue
        if not clip.startswith('Fh_'):
            skipped.append(f'{hero:20s} {slot:12s} {clip:36s} library clip (no retarget aim)')
            continue
        lines, why, path = lines_of(clip, hero)
        if lines is None:
            skipped.append(f'{hero:20s} {slot:12s} {clip:36s} {why}')
            continue
        k = min(len(lines) - 1, max(0, int(round(start * FPS))))
        end = angle(idle_lines[-1], lines[k])
        best = min(angle(d, lines[k]) for d in idle_lines)
        note = []
        if newer_than_game(path, hero, clip) or newer_than_game(idle_path, hero, idle_clip):
            note.append('retarget json newer than the game clip')
        line_only = min(end, 180.0 - end)  # the same line with its other end forward (a tip flip) reads near 180
        row = (end, f'{hero:20s} {slot:12s} {clip:36s} start {start:.2f} s (key {k:3d}) | idle end {end:5.1f} deg '
                    f'(line only {line_only:5.1f}), nearest idle key {best:5.1f} deg' + (f'  [{"; ".join(note)}]' if note else ''))
        (over if end > a.limit else under).append(row)
        add_turned(hero, slot, clip, idle_clip, idle_lines, lines, k)

# Attack into attack (巡檢 2026-11-24): the previous attack's last played key (EndSeconds, 0 = the whole clip) against the
# next one's start key, round the three attack slots in the game's order.
for hero in sorted(slots):
    if a.hero and hero != a.hero:
        continue
    bound = slots[hero]
    order = [s_ for s_ in ('attack', 'attack_2', 'attack_3') if s_ in bound]
    for i, s0 in enumerate(order):
        s1 = order[(i + 1) % len(order)]
        if len(order) < 2 or s0 == s1:
            continue
        c0, c1 = bound[s0][0], bound[s1][0]
        if not (c0.startswith('Fh_') and c1.startswith('Fh_')):
            continue
        l0, _, p0 = lines_of(c0, hero)
        l1, _, p1 = lines_of(c1, hero)
        if l0 is None or l1 is None:
            continue
        e = ends.get((hero, s0)) or 0.0
        k0 = min(len(l0) - 1, int(round(e * FPS))) if e > 0 else len(l0) - 1
        k1 = min(len(l1) - 1, max(0, int(round(bound[s1][1] * FPS))))
        d = angle(l0[k0], l1[k1])
        chain.append((d, f'{hero:20s} {s0:8s} -> {s1:8s} {c0} key {k0} -> {c1} key {k1} | {d:5.1f} deg (line only {min(d, 180.0 - d):5.1f})'))

out = [f'two-handed weapon jump from the idle to the slot start (list only); over {a.limit:g} deg: {len(over)}, '
       f'within: {len(under)}, not measured: {len(skipped)}']
out += ['  ' + r for _, r in sorted(over, reverse=True)]
out.append(f'within {a.limit:g} deg:')
out += ['  ' + r for _, r in sorted(under, reverse=True)]
out.append(f'attack into attack (the previous attack\'s last played key -> the next one\'s start), over {a.limit:g} deg marked *:')
out += [('* ' if d > a.limit else '  ') + r for d, r in sorted(chain, reverse=True)]
out.append('not measured:')
out += ['  ' + s for s in skipped]
out.append(f'ability slots from the idle (list only; an ability with a cast time may start after the cast slot instead), over {a.limit:g} deg marked *:')
out += [('* ' if d > a.limit else '  ') + r for d, r in sorted(ab_rows, reverse=True)]
out.append('ability slots not measured:')
out += ['  ' + s for s in ab_skipped]
out.append(f'the idle end turned by the shoulder headings (idle end key -> the slot start key; list only), over {a.limit:g} deg marked *:')
out += [('* ' if d > a.limit else '  ') + r for d, r in sorted(turned, reverse=True)]
text_out = '\n'.join(out) + '\n'
if a.out:
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    open(a.out, 'w', encoding='utf-8').write(text_out)
print(text_out if not a.out else '\n'.join(out[:len(over) + 1]))
