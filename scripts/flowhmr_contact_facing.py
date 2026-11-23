# 攻擊命中格的出手方向（巡檢 2026-11-23）：HBFF 的 HeroBodyFacesFront（omfue OmBodyFacingTests.cpp）在 land 之後才跑，
# 阿市 AttackQ／Attack3Q 綁上去才發現命中格出手偏 −23°／43°。這裡用 diag 的骨架照同一算法先算，逐格檢查器（武器與
# 只判身體兩種模式）在綁定前就判。
#
# HBFF 的算法（非長柄、_Fh_ 片）：綁定的命中時間（ContactSeconds），肩中點到出手手的水平向量，相對角色正前方的偏角，
# |偏角| > 16° 且出手距離 >= 20 cm 就錯。出手手：兩手距離 <= 30 cm 取兩手中點；有武器取掛武器的手；徒手取離肩中點較遠
# 的手。長柄（蜻蛉切、十文字、薙刀）：槍尖方向（武器 +X）相對正前方，兩手都要在柄上。
# diag 的角色偏航 = bake 的 facing_deg（flowhmr_ue_retarget.py hero_yaw = 90 - hero_facing + bake_facing_deg），角色正前方
# 在 diag 世界的角度 = facing_deg - 270（用 HBFF rows.csv 的髖部朝向對過：阿市 AttackQ 36.3、Attack3Q 51.6）。
import math
import os
import re

import numpy as np

LIMIT = 16.0
REACH_MIN = 20.0
POLE_MESH = ('tonbokiri', 'jumonji', 'naginata')
# HBFF 只報警告的槽位（OmBodyFacingTests.cpp KnownOff）：照樣只列人工確認。
KNOWN_OFF = {('honda_tadakatsu', 'attack_3'), ('honda_tadakatsu', 'critical_3'), ('sanada_yukimura', 'attack'),
             ('sanada_yukimura', 'attack_3'), ('sanada_yukimura', 'critical')}


def _hero_row(root, hero):
    txt = open(os.path.join(root, 'scripts', 'lua_data', 'templates', 'moba_tripo_hero_visuals.lua'), encoding='utf-8').read()
    m = re.search(r'(?m)^\s*' + re.escape(hero) + r"=\{idle=", txt)
    if not m:
        return None, txt
    n = re.search(r'(?m)^\s{4}[a-z_]+=\{', txt[m.end():])
    return txt[m.start():m.end() + (n.start() if n else len(txt))], txt


def contact_slot(root, hero, name):
    """(slot, contact seconds) the clip plays with: its binding if bound, else by its name (attack / critical)."""
    row, txt = _hero_row(root, hero)
    if row is None:
        return None, None
    num = lambda k, d: float(m_.group(1)) if (m_ := re.search(r'(?<![a-z_])' + k + r'=([0-9.]+)', row)) else d
    contact, crit_contact = num('contact', 0.65), num('critical_contact', 1.1)
    for slot in ('attack', 'critical'):
        if re.search(r'(?<![a-z_])' + slot + r"='" + re.escape(name) + r"'", row):
            return slot, contact if slot == 'attack' else crit_contact
    m = re.search(r"([a-z_0-9]+)=\{'" + re.escape(name) + r"',(?:true|false),([0-9.]+),([0-9.]+)", row)
    if m and re.match(r'(attack|critical)', m.group(1)) or (m and ('_attack' in m.group(1) or '_critical' in m.group(1))):
        return m.group(1), float(m.group(3))
    short = re.sub(r'^Fh_[A-Za-z0-9]+?_', '', name)
    if re.match(r'(Gun)?Attack', short):
        return 'attack', contact
    if re.match(r'(Gun)?Critical', short):
        return 'critical', crit_contact
    return None, None


def weapon_of(root, hero):
    """(hand bone, pole?) of the hero's weapon in moba_tripo_hero_visuals.lua, or (None, False) without one."""
    _, txt = _hero_row(root, hero)
    m = re.search(r'(?m)^\s*' + re.escape(hero) + r"=\{mesh='([a-z0-9_]+)'[^\n]*?hand='([a-z_]+)'", txt)
    if not m:
        return None, False
    return m.group(2), any(p_ in m.group(1) for p_ in POLE_MESH)


def contact_facing(root, name, hero, armed, baked, weapon=True):
    """The strike (or pole) yaw at the contact, as HBFF measures it; None for a clip that is not an attack."""
    slot, t = contact_slot(root, hero, name)
    if slot is None or not t:
        return None
    hand, pole = weapon_of(root, hero) if weapon else (None, False)
    keys = sorted(int(k) for k in armed)
    x = t * 30.0
    k0 = int(math.floor(x))
    if k0 < keys[0] or k0 + 1 > keys[-1]:
        return {'slot': slot, 'contact_s': t, 'yaw_deg': None, 'note': 'contact past the clip'}
    f = x - k0

    def P(n):
        a = armed[str(k0)].get('bones', {}).get(n)
        b = armed[str(k0 + 1)].get('bones', {}).get(n)
        return None if a is None or b is None else np.asarray(a['p'], float) * (1 - f) + np.asarray(b['p'], float) * f
    front = float(baked.get('facing_deg') or 0.0) - 270.0
    wrap = lambda a: (a + 180.0) % 360.0 - 180.0
    out = {'slot': slot, 'contact_s': t, 'front_deg': round(wrap(front), 1), 'kind': 'pole' if pole else 'strike',
           'known_off': (hero, slot) in KNOWN_OFF}
    if pole:
        a0, a1 = armed[str(k0)], armed[str(k0 + 1)]
        if not all(r_.get('max_x') and r_.get('min_x') for r_ in (a0, a1)):
            out['yaw_deg'] = None
            return out
        tip = (np.subtract(a0['max_x'], a0['min_x']) * (1 - f) + np.subtract(a1['max_x'], a1['min_x']) * f)
        out['yaw_deg'] = round(-wrap(math.degrees(math.atan2(tip[1], tip[0])) - front), 1)
        out['reach_cm'] = None
        out['pass'] = abs(out['yaw_deg']) <= LIMIT
        return out
    R, L, ul, ur = P('hand_r'), P('hand_l'), P('upperarm_l'), P('upperarm_r')
    if any(v is None for v in (R, L, ul, ur)):
        out['yaw_deg'] = None
        return out
    sh = (ul + ur) / 2
    flat = lambda v: np.array([v[0], v[1], 0.0])
    if np.linalg.norm(R - L) <= 30.0:
        h = (R + L) / 2
    elif hand in ('hand_r', 'hand_l'):
        h = R if hand == 'hand_r' else L
    else:
        h = R if np.linalg.norm(flat(R - sh)) >= np.linalg.norm(flat(L - sh)) else L
    v = flat(h - sh)
    out['reach_cm'] = round(float(np.linalg.norm(v)), 1)
    out['yaw_deg'] = round(-wrap(math.degrees(math.atan2(v[1], v[0])) - front), 1)
    out['pass'] = out['reach_cm'] < REACH_MIN or abs(out['yaw_deg']) <= LIMIT
    return out
