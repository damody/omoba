-- C10 香宗我部親泰's own effects (docs/character_pipeline/packages/kosokabe_chikayasu/v3.lua): a black dragon wave,
-- energy drain, the echo sword and the boundless circle. Black-dragon violet for the wave and the circle, mana blue
-- for the drain, echo steel for the cleave. Shapes from kit.lua (hero centimetres).
local K = require("fx_gen.kit")

return function(E)
  -- 7.6 (2026-11-17): the hero's own look for the kit's 7.6 layers (kit.lua K.v76_*): floor multiply, lingering motes, smoke.
  local V_C10 = { ground = { 0.6, 0.5, 0.75 }, smoke = { 0.22, 0.12, 0.35 } }  -- 親泰: dragon-violet floor and smoke
  local DRAGON = { 1.6, 0.7, 2.6 }
  local MANA = { 0.8, 1.4, 2.9 }
  local STEEL = { 2.2, 2.4, 2.8 }
  local T_DRAGON, T_MANA, T_STEEL = { 0.53, 0.23, 0.87 }, { 0.27, 0.47, 0.97 }, { 0.73, 0.8, 0.93 }

  -- `c10w_wave` (Q black dragon wave in flight, 165 widening to 245). A violet crescent and a dark wake; loops.
  E.c10w_wave = function(L) return K.flight(L, { v76 = V_C10, name = "NS_gen_c10w_wave", comment = "C10 Q black dragon wave: violet crescent, glow, dark wake; loops.", tint = T_DRAGON, col = DRAGON,
    head = { mat = "gen_crescent", size = math.floor(K.radius(205) * 2) }, glow = 220, trail = { n = 14, mat = "gen_proc_earth_ash", size = { 14, 34 }, k = 0.6, radius = 80 }, z = 90, bounds = 450 }) end
  -- `c10w_wave_hit` (Q the wave's slow on a foe, 6 s). Lean: a violet ring and dark wisps.
  E.c10w_slowed = function(L) return K.status(L, { v76 = V_C10, name = "NS_gen_c10w_slowed", comment = "C10 Q dragon wave slow: dark wisps; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_DRAGON, col = DRAGON, motes = { n = 4, mat = "gen_proc_earth_ash", up = 60, size = { 14, 28 }, k = 0.6 } }) end

  -- `c10e_manavoid_cast` (E the drain begins on the foe) and `c10e_manavoid` (E the drain lands). Blue mana torn away.
  E.c10e_cast = function(L) return K.burst(L, { v76 = V_C10, name = "NS_gen_c10e_cast", comment = "C10 E drain begins: blue sigil, motes, 0.5 s; lean.", tint = T_MANA, col = MANA,
    star = { mat = "gen_sigil", size = 130, spin = true }, sparks = { n = 8, speed = { 60, 140 }, up = 150 } }) end
  E.c10e_drain = function(L) return K.burst(L, { v76 = V_C10, name = "NS_gen_c10e_drain", comment = "C10 E drain lands: blue flash, mana torn away, 0.6 s. No ring (vfx shape inventory 2026-11-12).", tint = T_MANA, col = MANA,
    flash = 170, sparks = { n = 12, speed = { 200, 350 }, up = 150 } }) end

  -- `c10r_cleave` (D echo sword on each foe within 485). Lean: a steel crossed cut.
  E.c10r_cleave = function(L) return K.burst(L, { v76 = V_C10, name = "NS_gen_c10r_cleave", comment = "C10 D echo cleave: steel crossed cut, 0.4 s; lean.", tint = T_STEEL, col = STEEL,
    star = { mat = "gen_cut_cross", size = 120 }, dur = 0.5 }) end

  -- `c10t_cast` (R boundless circle at him, radius 600) and `c10t_end` (it closes).
  E.c10t_cast = function(L) return K.burst(L, { v76 = K.v(V_C10, { ult = true, no_ground = true }), name = "NS_gen_c10t_cast", comment = "C10 R boundless circle: violet flash, sigil, 0.8 s. No ring (vfx shape inventory 2026-11-12).", tint = T_DRAGON, col = DRAGON,
    flash = 220, star = { mat = "gen_sigil", size = 300, spin = true, k = 0.9 }, dur = 1.0 }) end
  E.c10t_end = function(L) return K.burst(L, { v76 = K.v(V_C10, { ult = true, no_ground = true }), name = "NS_gen_c10t_end", comment = "C10 R circle closes: violet flash, 0.5 s. No ring (vfx shape inventory 2026-11-12).", tint = T_DRAGON, col = DRAGON,
    flash = 180}) end
  -- `c10t_shake` (R each foe the circle strikes). Lean: a violet star and a small ring.
  E.c10t_shake = function(L) return K.burst(L, { v76 = V_C10, name = "NS_gen_c10t_shake", comment = "C10 R circle strike on a foe: violet star, 0.4 s; lean. No ring (vfx shape inventory 2026-11-12).", tint = T_DRAGON, col = DRAGON,
    star = { mat = "gen_star", size = 120, spin = true }, dur = 0.5 }) end
  -- `c10t_reflection_slow` (R the circle's slow, 6-9 s). Lean: a violet ring and a faint glow.
  E.c10t_slowed = function(L) return K.status(L, { v76 = V_C10, name = "NS_gen_c10t_slowed", comment = "C10 R circle slow: faint glow; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_DRAGON, col = DRAGON, glow = { size = 100, z = 80, k = 0.35 } }) end
end
