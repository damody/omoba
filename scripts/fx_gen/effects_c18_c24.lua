-- C18-C24's own effects: 小早川隆景, 松姬, 長宗我部元親, 宮本武藏, 佐佐木小次郎, 加藤清正, 柳生宗嚴
-- (docs/character_pipeline/packages/<hero>/v3.lua). Shapes from kit.lua (hero centimetres; K.radius turns game units
-- into them). Cues already dedicated elsewhere are left as they are: 小早川's ride and aura (registry batch 4),
-- 武藏's c21t_flash. Slows and poisons with a shared look keep it unless noted. A `to` cue is drawn at its source.
local K = require("fx_gen.kit")

return function(E)
  -- ---------------------------------------------------------------------------------------------------------------
  -- C18 小早川隆景: the strategist's violet.
  local SCHEME = { 1.9, 0.9, 2.8 }
  local T_SCHEME = { 0.63, 0.3, 0.93 }
  -- `c18w_hold_glow` (Q the one-horse trap: rooted, silenced, disarmed, 0.2 s). Lean: a violet sigil ring at its feet.
  E.c18w_hold = function(L) return K.status(L, { name = "NS_gen_c18w_hold", comment = "C18 Q held: sigil over it; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_SCHEME, col = SCHEME, over = { mat = "gen_sigil", size = 80, z = 200, spin = true } }) end
  -- `c18e_blade_glow` (W twin chariots, at him as he winds up). A violet blade glint and flash; 0.4 s.
  E.c18e_glint = function(L) return K.burst(L, { name = "NS_gen_c18e_glint", comment = "C18 W wind-up: violet blade glint, flash, 0.4 s; lean.", tint = T_SCHEME, col = SCHEME,
    star = { mat = "gen_star", size = 120, spin = true }, flash = 120, dur = 0.5 }) end
  -- `c18t_moonfall` (R four cannons, each foe struck). A violet-white moon falling: column, flash, ring, crack; 0.6 s.
  E.c18t_moonfall = function(L) return K.burst(L, { name = "NS_gen_c18t_moonfall", comment = "C18 R moonfall: violet column, flash, crack, 0.6 s. No ring (vfx shape inventory 2026-11-12).", tint = T_SCHEME,
    col = SCHEME, column = { w = 110, h = 420, life = 0.3 }, flash = 200, crack = 220 }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C19 松姬: charm rose for the gaze, poison green for the dart, guard gold for the untouchable aura.
  local ROSE = { 2.8, 1.0, 1.8 }
  local VENOM = { 1.0, 2.6, 0.7 }
  local GUARD = { 2.8, 2.2, 1.0 }
  local T_ROSE, T_VENOM, T_GUARD = { 0.93, 0.33, 0.6 }, { 0.33, 0.87, 0.23 }, { 1.0, 0.75, 0.33 }
  -- `c19w_mana_mark` (Q charming gaze on the foe for its keep time). A rose star over its head and a few rose drops falling; plays 3 s.
  E.c19w_mark = function(L) return K.status(L, { name = "NS_gen_c19w_mark", comment = "C19 Q charming gaze: rose star over its head, rose drops falling; loops. No ring or round sigil.", tint = T_ROSE, col = ROSE,
    over = { mat = "gen_star", size = 130, z = 230, spin = true, k = 1.7 }, drops = 3 }) end
  -- `c19r_dart` (E paralysing dart in flight). Lean: a venom-green glint and a short trail; loops.
  E.c19r_dart = function(L) return K.flight(L, { name = "NS_gen_c19r_dart", comment = "C19 E poison dart: venom-green glint, short trail; loops, lean.", tint = T_VENOM, col = VENOM,
    head = { mat = "gen_star", size = 60, spin = true }, trail = { n = 10, size = { 4, 12 } } }) end
  -- `c19r_poison_fx` (E paralysing poison, 2 s). Lean: green drips and a ring.
  E.c19r_poison = function(L) return K.status(L, { name = "NS_gen_c19r_poison", comment = "C19 E paralysing poison: drips; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_VENOM, col = VENOM, drops = 8, glow = { size = 110, z = 90, k = 0.6 } }) end
  -- `c19d_teleport_start` / `c19d_teleport_end` (D surprise attack: she vanishes and lands). Rose petals and a flash.
  E.c19d_blink = function(L) return K.burst(L, { name = "NS_gen_c19d_blink", comment = "C19 D surprise attack: rose flash, petals, 0.5 s. No ring (vfx shape inventory 2026-11-12).", tint = T_ROSE, col = ROSE,
    flash = 240, flash_k = 1.1, sparks = { n = 20, ring = 40, speed = { 80, 200 }, up = 200, mat = "gen_star", size = { 12, 24 }, k = 1.6 } }) end
  -- `c19t_aura_fx` (R untouchable, 11-17 s, pushes within 300). A gold shell and a ring at the 300 edge; loops.
  E.c19t_guard = function(L) return K.status(L, { name = "NS_gen_c19t_guard", comment = "C19 R untouchable: gold shell, edge ring at 300; loops.", tint = T_GUARD, col = GUARD,
    shell = 230, shell_k = 1.5, edge = 300, edge_k = 1.4 }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C20 長宗我部元親: oni fire crimson-orange.
  local ONI = { 2.8, 0.7, 0.25 }
  local T_ONI = { 1.0, 0.25, 0.08 }
  -- `c20w_flame_fx` (Q flame guard on him, 20 s). Flames round him; loops.
  E.c20w_guard = function(L) return K.status(L, { name = "NS_gen_c20w_guard", comment = "C20 Q flame guard: flames round him, loops. No ring (vfx shape inventory 2026-11-12).", tint = T_ONI, col = ONI,
    flames = 8}) end
  -- `c20w_burst` (Q the guard bursts, radius 300). Flash, ring to the 300 edge, flames; 0.6 s.
  E.c20w_burst = function(L) return K.burst(L, { name = "NS_gen_c20w_burst", comment = "C20 Q flame burst: flash, ring to the 300 edge, 10 flames, 0.6 s.", tint = T_ONI, col = ONI,
    flash = 200, ring = K.radius(300) * 2, flames = 10, flame_r = 80 }) end
  -- `c20r_ring` (E flame dance at him, radius 550). A ring of fire to the 550 edge and flames thrown up; 0.8 s.
  E.c20r_ring = function(L) return K.burst(L, { name = "NS_gen_c20r_ring", comment = "C20 E flame dance: flash, ring to the 550 edge, 14 flames, 0.8 s.", tint = T_ONI, col = ONI,
    flash = 220, ring = K.radius(550) * 2, flames = 14, flame_r = 160, dur = 1.0 }) end
  -- `c20t_transform` (R the oni child awakes) and `c20t_metamorphosis` (R the form, 30 s).
  E.c20t_transform = function(L) return K.burst(L, { name = "NS_gen_c20t_transform", comment = "C20 R transform: fire column, flash, ring 50 -> 320 cm, flames, 0.8 s.", tint = T_ONI,
    col = ONI, column = { w = 150, h = 460, mat = "gen_flame", life = 0.45 }, flash = 220, ring = 320, flames = 10, dur = 1.0 }) end
  E.c20t_oni = function(L) return K.status(L, { name = "NS_gen_c20t_oni", comment = "C20 R oni form: flames round him, fire halo, embers; loops. No ring (vfx shape inventory 2026-11-12).", tint = T_ONI, col = ONI,
    flames = 10, flame_k = 1.2, motes = { n = 5, up = 160 } }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C21 宮本武藏: steel white with a blade-storm silver.
  local STEEL = { 2.4, 2.6, 2.9 }
  local T_STEEL = { 0.8, 0.87, 0.97 }
  -- `c21w_blade_fury_fx` (Q crescent-moon storm on him, 2 s, radius 335). Crescents circling, a ring at the 335 edge.
  E.c21w_storm = function(L) return K.status(L, { name = "NS_gen_c21w_storm", comment = "C21 Q blade storm: 3 crescents circling, loops. No ring (vfx shape inventory 2026-11-12).", tint = T_STEEL, col = STEEL,
    orbit = { n = 3, r = 110, z = 90, size = 120, mat = "gen_crescent", speed = 9 }}) end
  -- `c21e_prison_start` (W chained steel begins on the foe) and `c21e_flash` (each blow). Steel cuts.
  E.c21e_start = function(L) return K.burst(L, { name = "NS_gen_c21e_start", comment = "C21 W steel prison: steel crossed cut, flash, steel shards, 0.5 s. No ring (vfx shape inventory 2026-11-12).", tint = T_STEEL, col = STEEL,
    star = { mat = "gen_cut_cross", size = 180 }, flash = 160, sparks = { n = 10, ring = 20, speed = { 250, 450 }, size = { 8, 30 } } }) end
  E.c21e_flash = function(L) return K.burst(L, { name = "NS_gen_c21e_flash", comment = "C21 W each blow: steel crossed cut, 0.35 s; lean.", tint = T_STEEL, col = STEEL,
    star = { mat = "gen_cut_cross", size = 130 }, dur = 0.5 }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C22 佐佐木小次郎: swallow azure.
  local SWALLOW = { 1.2, 2.0, 3.0 }
  local T_SW = { 0.4, 0.67, 1.0 }
  -- `c22d_hand_glow` (D Ganryu, 4 s). Lean: an azure glow at his hands.
  E.c22d_glow = function(L) return K.status(L, { name = "NS_gen_c22d_glow", comment = "C22 D Ganryu: azure glow at his hands, glints; loops, lean.", tint = T_SW, col = SWALLOW,
    glow = { size = 80, z = 100, k = 0.7 }, motes = { n = 3, z = 100, r = 20, up = 40, mat = "gen_star", size = { 5, 12 } } }) end
  -- `c22d_return_projectile` (D the pull back to him, drawn at the foe). Lean: an azure streak; 0.4 s.
  E.c22d_return = function(L) return K.burst(L, { name = "NS_gen_c22d_return", comment = "C22 D pull: azure streak, flash, 0.4 s; lean.", tint = T_SW, col = SWALLOW,
    star = { mat = "gen_streak", size = 140, spin = true }, flash = 110, dur = 0.5 }) end
  -- `c22w_hide_model` (Q swallow nest: he vanishes into it) and `c22w_swallow_ring` (the nest, radius 435).
  E.c22w_hidden = function(L) return K.status(L, { name = "NS_gen_c22w_hidden", comment = "C22 Q in the nest: azure glow, swallows circling; loops.", tint = T_SW, col = SWALLOW,
    glow = { size = 150, z = 100, k = 0.4 }, orbit = { n = 3, r = 90, z = 120, size = 70, mat = "gen_crescent", speed = 7 } }) end
  E.c22w_nest = function(L) return K.status(L, { name = "NS_gen_c22w_nest", comment = "C22 Q swallow nest: edge ring at 435, swallows streaking; loops.", tint = T_SW, col = SWALLOW,
    edge = 435, motes = { n = 10, r = 200, up = 80, size = { 6, 40 } } }) end
  -- `c22e_swallow` (E flying swallow in flight) and `c22e_impact`.
  E.c22e_swallow = function(L) return K.flight(L, { name = "NS_gen_c22e_swallow", comment = "C22 E flying swallow: azure crescent, glow, trail; loops.", tint = T_SW, col = SWALLOW,
    head = { mat = "gen_crescent", size = 140 }, glow = 150, trail = { n = 14, size = { 5, 20 } } }) end
  E.c22e_impact = function(L) return K.burst(L, { name = "NS_gen_c22e_impact", comment = "C22 E swallow lands: azure cut, flash, sparks, 0.4 s. No ring.", tint = T_SW, col = SWALLOW,
    star = { mat = "gen_cut_cross", size = 160 }, flash = 110, sparks = { n = 8, speed = { 200, 400 } }, dur = 0.6 }) end
  -- `c22t_thunder_clap` (R dream mist, radius 750). Azure flash, ring to the 750 edge, cuts thrown out; 0.8 s.
  E.c22t_clap = function(L) return K.burst(L, { name = "NS_gen_c22t_clap", comment = "C22 R dream mist: azure flash, ring to the 750 edge, 18 cuts, 0.8 s.", tint = T_SW, col = SWALLOW,
    flash = 240, ring = K.radius(750) * 2, ring_k = 0.8, sparks = { n = 18, ring = 60, speed = { 700, 1000 }, size = { 6, 40 } }, dur = 1.0 }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C23 加藤清正: tainted blood crimson.
  local BLOOD = { 2.6, 0.25, 0.3 }
  local T_BLOOD = { 0.87, 0.08, 0.1 }
  -- `c23w_red_aura` (Q tainted rage on him, 5 s). Crimson flames and a ring; loops.
  E.c23w_rage = function(L) return K.status(L, { name = "NS_gen_c23w_rage", comment = "C23 Q tainted rage: crimson flames round him, ring; loops.", tint = T_BLOOD, col = BLOOD,
    flames = 14, flame_k = 1.6, ring = 150, ring_k = 1.4, motes = { n = 6, up = 120 } }) end
  -- `c23w_blood_burst` (Q each foe within 400) and `c23e_wall_hit_blood` (the wall's blows). Lean: a blood spray.
  E.c23w_burst = function(L) return K.burst(L, { name = "NS_gen_c23w_burst", comment = "C23 blood burst: crimson cut, 6 drops, 0.35 s; lean.", tint = T_BLOOD, col = BLOOD,
    star = { mat = "gen_cut_cross", size = 110 }, sparks = { n = 6, speed = { 120, 240 } }, dur = 0.5 }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C24 柳生宗嚴: Shinkage jade with a chill blue.
  local JADE = { 1.0, 2.6, 1.8 }
  local CHILL = { 1.4, 2.2, 3.0 }
  local T_JADE, T_CHILL = { 0.33, 0.87, 0.6 }, { 0.47, 0.73, 1.0 }
  -- `c24w_slash` (Q divine seizure on the target), `c24e_hit` (W floating boat, each foe), `c24r_slash` (E whole sword,
  -- each foe). Jade crossed cuts.
  -- (batch 169) ALICE's NS_WG_Slash_Hitmark: crossed cut lines shooting out over a dark line each, a flare line, dots.
  E.c24w_slash = function(L) return K.aslash(L, { name = "NS_gen_c24w_slash", comment = "C24 Q divine seizure (ALICE Slash_Hitmark): two crossed jade cuts, dark under, flare lines, dots; 0.6 s.",
    tint = T_JADE, col = { 0.3, 3.0, 1.2 }, len = 300, rots = { 35, -40 } }) end
  E.c24_hit = function(L) return K.aslash(L, { name = "NS_gen_c24_hit", comment = "C24 blow on a foe (ALICE Slash_Hitmark): one jade cut, dark under, flare line, dots; 0.6 s.",
    tint = T_JADE, col = { 0.3, 3.0, 1.2 }, len = 220 }) end
  -- `c24e_chill_glow` (W floating boat haste, 8 s). Lean: a chill-blue ring and motes.
  E.c24e_chill = function(L) return K.abuff(L, { name = "NS_gen_c24e_chill", comment = "C24 W floating boat haste (ALICE SmokeBuff_L): dark disc and chill glow under, smoke, chevrons rising, flares; loops.",
    tint = T_CHILL, col = { 0.4, 1.4, 4.0 }, symbol = "gen_alice_chevrons" }) end
  -- `c24t_hint` (T the last life marked on the target) and `c24t_burst` (it strikes).
  E.c24t_hint = function(L) return K.burst(L, { name = "NS_gen_c24t_hint", comment = "C24 T mark: jade sigil, 0.6 s; lean.", tint = T_JADE, col = JADE,
    star = { mat = "gen_sigil", size = 160, spin = true }, dur = 0.8 }) end
  E.c24t_burst = function(L) return K.burst(L, { name = "NS_gen_c24t_burst", comment = "C24 T last life: jade column, crossed cuts, flash, 0.7 s. No ring (vfx shape inventory 2026-11-12).", tint = T_JADE,
    col = JADE, column = { w = 100, h = 420, life = 0.3 }, star = { mat = "gen_cut_cross", size = 240 }, flash = 220, dur = 0.9 }) end
end
