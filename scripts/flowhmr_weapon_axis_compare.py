# Where a held weapon's axis goes wrong between the video and the game, key by key (B 2026-11-24, 巡檢; first case 稻姬
# CastB: in the game the bow lay flat across the waist through the cast and swung about 70 degrees on the way in and out,
# while the source video held it upright; the weapon check had passed it only "in FlowHMR's view", its picture and its
# track disagreeing in every checked frame).
#
# The axis passes four stages; each is compared in the torso frame (right, up, forward: shoulders and neck over pelvis),
# so the body turning (face_ramp, the cast's own turn) does not count as the weapon's error:
#   track    prop/<clip>.json rows[...].torso: the axis lifted from the video (flowhmr_prop_track.py)
#   target   retargeted/<clip>-<hero>.json weapon_aim.torso[k]: the axis the retarget aimed the hand at
#   game     the diag render's diag_armed[k] (render.json): the drawn weapon's mesh axes and the hero's bones, which the
#            game clip carries too (lhcmp compares them)
#   picture  the weapon check's rows (optional --check): the video's own 2D line against the track projected (picture_vs_track)
# Per key it prints each stage's tilt from the torso's up and its lean (toward right / forward), and the gaps:
#   track->target  smoothing or the retarget changing the aim (expected small)
#   target->game   the hand not reaching the aim (wrist limits, roll, OmWeaponAim)
#   roll           about the axis: the side face (a bow's string side, a blade's edge) target vs game
#   picture        the 2D line in the video vs the track projected; large here means the lift itself is wrong
# A bow's tip end is its upper limb (weapon_aim tip_sign along the mesh's +X).
#
#   target/flowhmr/venv/Scripts/python.exe -I scripts/flowhmr_weapon_axis_compare.py --clip Fh_Inahime_CastB --hero inahime
#       [--frames-dir DIAG_DIR] [--retarget JSON] [--prop JSON] [--baked JSON] [--check 檢核.json] [--from S --to S]
#       [--out DIR]
# DIAG_DIR defaults to target/flowhmr/diag/<clip>-<hero>; any private run (OM_TRIAL_*) passes its own folders.
# Writes <out>/<clip>_axis_compare.json and .txt (out defaults to the diag folder). Read only: never fails a run.
import argparse
import json
import math
import os
import statistics

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(ROOT, 'target', 'flowhmr')
FPS = 30

ap = argparse.ArgumentParser()
ap.add_argument('--clip', required=True)
ap.add_argument('--hero', required=True)
ap.add_argument('--frames-dir')
ap.add_argument('--retarget')
ap.add_argument('--prop')
ap.add_argument('--baked')
ap.add_argument('--check')
ap.add_argument('--from', dest='t0', type=float, default=None, help='clip seconds, the window to summarise (default all)')
ap.add_argument('--to', dest='t1', type=float, default=None)
ap.add_argument('--offhand', action='store_true', help='the second weapon (diag_armed_2, weapon_aim_2)')
ap.add_argument('--out')
a = ap.parse_args()

frames_dir = a.frames_dir or os.path.join(WORK, 'diag', f'{a.clip}-{a.hero}')
rt_path = a.retarget or os.path.join(WORK, 'retargeted', f'{a.clip}-{a.hero}.json')
prop_path = a.prop or os.path.join(WORK, 'prop', a.clip + '.json')
baked_path = a.baked or os.path.join(WORK, 'baked', a.clip + '.json')
load = lambda p: json.load(open(p, encoding='utf-8'))
render, rt, baked = load(os.path.join(frames_dir, 'render.json')), load(rt_path), load(baked_path)
prop = load(prop_path) if os.path.isfile(prop_path) else None
aim = rt.get('weapon_aim_2' if a.offhand else 'weapon_aim') or {}
armed = render.get('diag_armed_2' if a.offhand else 'diag_armed') or {}
assert armed, f'{frames_dir}/render.json has no diag_armed: render the diag again'
# A two-handed retarget (spear, axe, odachi) writes no weapon_aim: its aim is two_hand_lines(_final), the pole's tip-wise
# line per key in component space (長槍組 2026-11-24: 本多 Critical3 / Idle stopped here). Those go into the torso frame
# with the game's own bones below; the roll is not compared (no side face per key).
two_lines = None if aim.get('torso') else (rt.get('two_hand_lines_final') or rt.get('two_hand_lines'))
assert aim.get('torso') or two_lines, f'{rt_path} has neither weapon_aim.torso nor two_hand_lines: retarget it again'
check_rows = {}
if a.check:
    for r in load(a.check).get('rows') or []:
        check_rows[int(r['clip_frame'])] = r

unit = lambda v: (lambda n: v / n if n > 1e-9 else None)(np.linalg.norm(v))


def angle(u, v):
    if u is None or v is None:
        return None
    return math.degrees(math.acos(max(-1.0, min(1.0, float(np.dot(unit(u), unit(v)))))))


def game_torso(bones):
    # The same frame as flowhmr_prop_track.py torso(): right from the left to the right shoulder, up from the pelvis to
    # the neck. UE is left-handed (x forward, y right, z up), so forward is right x up there (SMPL's is -(right x up)).
    p = lambda n: np.array(bones[n]['p'], float)
    right = unit(p('upperarm_r') - p('upperarm_l'))
    up = p('neck_01') - p('pelvis')
    up = unit(up - right * np.dot(up, right))
    return np.stack([right, up, np.cross(right, up)])


def tilt_lean(v):
    # Tilt from the torso's up, and which way it leans (0 right, 90 forward, 180 left, -90 back).
    v = unit(np.asarray(v, float))
    return math.degrees(math.acos(max(-1.0, min(1.0, v[1])))), math.degrees(math.atan2(v[2], v[0]))


def side_in_plane(face, axis):
    f = np.asarray(face, float) - axis * np.dot(face, axis)
    return unit(f)


tip_sign = float(aim.get('tip_sign') or 1.0)
n_aim = len(aim['torso']) if aim.get('torso') else len(two_lines)
comp_yaw = None
if two_lines:
    # The diag stands the hero turned by its own hero_yaw (flowhmr_ue_retarget.py posed_actor, not written to render.json),
    # so component space is the render's world turned about the vertical. One turn and one tip end (which mesh end the
    # lines point at) for the whole clip, fitted over all keys (2D Procrustes): a constant offset is the diag's placement,
    # while a key off the rest, or a tip turned round (about 180 degrees), still shows.
    best = None
    for sgn in (1.0, -1.0):
        sc = ss = 0.0
        for k_ in range(n_aim):
            r_ = armed.get(str(k_))
            if not r_:
                continue
            g_ = np.array(r_['axes']['x'], float) * sgn
            l_ = np.array(two_lines[k_], float)
            sc += l_[0] * g_[0] + l_[1] * g_[1]
            ss += l_[0] * g_[1] - l_[1] * g_[0]
        th = math.atan2(ss, sc)
        score = math.hypot(sc, ss)
        if best is None or score > best[0]:
            best = (score, sgn, th)
    _, tip_sign, th = best
    comp_yaw = math.degrees(th)
    c_, s_ = math.cos(th), math.sin(th)
    two_lines = [[c_ * l[0] - s_ * l[1], s_ * l[0] + c_ * l[1], l[2]] for l in two_lines]
side_axis = np.array(aim.get('side_axis') or [0.0, 0.0, 1.0], float)
first = int(baked['first'])
sp = baked.get('speed')
src_of = (lambda k: float(sp['source_frames'][k])) if isinstance(sp, dict) and isinstance(sp.get('source_frames'), list) else (lambda k: first + k)
rows = []
for k in range(int(baked['frames'])):
    rec = armed.get(str(k))
    if not rec or k >= n_aim:
        continue
    T = game_torso(rec['bones'])
    ax = rec.get('axes') or {}
    gx = np.array(ax['x'], float) * tip_sign
    g_axis = T @ gx
    g_face = T @ (side_axis[0] * np.array(ax['x'], float) + side_axis[1] * np.array(ax['y'], float) + side_axis[2] * np.array(ax['z'], float))
    t_axis = np.array(aim['torso'][k], float) if aim.get('torso') else T @ np.array(two_lines[k], float)
    t_face = np.array(aim['face'][k], float) if aim.get('face') and k < len(aim['face']) else None
    si = src_of(k)
    tr_axis = None
    if prop:
        i = int(round(si))
        pr = prop['rows'][i] if 0 <= i < len(prop['rows']) else None
        tr_axis = np.array(pr['torso'], float) if pr and pr.get('torso') else None
    row = {'k': k, 't': round(k / FPS, 3), 'source_frame30': round(si, 2)}
    for name, v in (('track', tr_axis), ('target', t_axis), ('game', g_axis)):
        if v is not None:
            tl, ln = tilt_lean(v)
            row[name + '_tilt'], row[name + '_lean'] = round(tl, 1), round(ln, 1)
    row['track_to_target'] = None if tr_axis is None else round(angle(tr_axis, t_axis), 1)
    row['target_to_game'] = round(angle(t_axis, g_axis), 1)
    if t_face is not None:
        ua = unit(g_axis)
        row['roll'] = round(angle(side_in_plane(t_face, ua), side_in_plane(g_face, ua)) or 0.0, 1)
    c = check_rows.get(k)
    if c:
        row['picture_vs_track'] = c.get('picture_vs_track_deg')
        # The video's 2D line (image degrees, 90 upright) and the track projected on the same picture.
        ends = c.get('source_line_ends_px')
        if isinstance(ends, list) and len(ends) == 2:
            (x0, y0), (x1, y1) = ends
            row['picture_deg'] = round(math.degrees(math.atan2(-(y1 - y0), x1 - x0)) % 180.0, 1)
        row['track_deg'] = c.get('track_deg')
        row['check_status'] = c.get('status')
    rows.append(row)


def window(r):
    return (a.t0 is None or r['t'] >= a.t0 - 1e-6) and (a.t1 is None or r['t'] <= a.t1 + 1e-6)


win = [r for r in rows if window(r)]


def med(key):
    xs = [r[key] for r in win if r.get(key) is not None]
    return (round(statistics.median(xs), 1), round(max(xs), 1)) if xs else (None, None)


def swing(key):
    # The largest change of the game tilt between neighbouring keys (a bow thrown across in two frames).
    xs = [(r['k'], r[key]) for r in rows if r.get(key) is not None]
    best = max(((abs(b[1] - a_[1]), a_[0], b[0]) for a_, b in zip(xs, xs[1:])), default=None)
    return None if best is None else {'deg': round(best[0], 1), 'from_key': best[1], 'to_key': best[2]}


summary = {'clip': a.clip, 'hero': a.hero, 'frames_dir': frames_dir, 'retarget': rt_path, 'prop': prop_path if prop else None,
           'window_s': [a.t0, a.t1], 'keys': len(win),
           'aim': 'weapon_aim.torso' if aim.get('torso') else 'two_hand_lines (fitted diag turn %.1f deg, tip end %+d)' % (comp_yaw, tip_sign)}
for key in ('track_to_target', 'target_to_game', 'roll'):
    m, x = med(key)
    summary[key] = {'median': m, 'max': x}
pv = [float(r['picture_vs_track']) for r in win if r.get('picture_vs_track') not in (None, 'None')]
summary['picture_vs_track'] = {'median': round(statistics.median(pv), 1), 'max': round(max(pv), 1), 'n': len(pv)} if pv else None
for key in ('track_tilt', 'target_tilt', 'game_tilt'):
    m, x = med(key)
    summary[key] = {'median': m, 'max': x}
summary['game_tilt_swing'] = swing('game_tilt')
# The stage that moves the axis most is where to look first.
gaps = {'lift (picture vs track)': (summary['picture_vs_track'] or {}).get('median'),
        'retarget (track->target)': summary['track_to_target']['median'],
        'hand (target->game)': summary['target_to_game']['median'],
        'roll about the axis': summary['roll']['median']}
summary['largest_gap'] = max(((v, k) for k, v in gaps.items() if v is not None), default=(None, None))[1]

out = a.out or frames_dir
os.makedirs(out, exist_ok=True)
json.dump({'summary': summary, 'rows': rows}, open(os.path.join(out, f'{a.clip}_axis_compare.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
lines = [f'weapon axis compare {a.clip} ({a.hero}); torso frame; tilt = degrees from the torso\'s up, lean 0 right / 90 forward',
         f'aim: {summary["aim"]}', f'window {a.t0}..{a.t1} s, {len(win)} keys; median / max of each gap:']
for key in ('picture_vs_track', 'track_to_target', 'target_to_game', 'roll'):
    lines.append(f'  {key:18s} {summary[key]}')
lines.append(f'  tilt track {summary["track_tilt"]}  target {summary["target_tilt"]}  game {summary["game_tilt"]}')
lines.append(f'  largest game tilt change between keys: {summary["game_tilt_swing"]}')
lines.append(f'  largest gap: {summary["largest_gap"]}')
lines.append('  k     t  src30 | track tilt/lean | target tilt/lean | game tilt/lean | tr->tg tg->gm  roll | pic-vs-trk')
for r in rows:
    mark = '*' if window(r) else ' '
    f = lambda n: '   -   ' if r.get(n + '_tilt') is None else f'{r[n + "_tilt"]:5.1f}/{r[n + "_lean"]:6.1f}'
    lines.append(f'{mark}{r["k"]:3d} {r["t"]:5.2f} {r["source_frame30"]:6.1f} | {f("track")} | {f("target")} | {f("game")} | '
                 f'{r.get("track_to_target") if r.get("track_to_target") is not None else "-":>6} {r["target_to_game"]:6} '
                 f'{r.get("roll", "-"):>5} | {r.get("picture_vs_track") or ""}'
                 + (f' (picture {r["picture_deg"]}, track {r.get("track_deg")})' if r.get('picture_deg') is not None else ''))
open(os.path.join(out, f'{a.clip}_axis_compare.txt'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
print('\n'.join(lines[:9]))
print(f'wrote {os.path.join(out, a.clip + "_axis_compare.txt")}')
