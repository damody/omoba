-- C12 大友宗麟's own effects (docs/character_pipeline/packages/otomo_sorin/v3.lua): the Christian daimyo's
-- machinery: locator missiles, a space-tearing device, an optical mask and an annihilation beam. Arcane cyan for the
-- machinery, missile orange for the missiles, beam white-gold for the beam. Shapes from kit.lua (hero centimetres).
-- The mask is a stealth: its look is a faint shimmer only.
local K = require("fx_gen.kit")

return function(E)
  -- 7.6 (2026-11-17): the hero's own look for the kit's 7.6 layers (kit.lua K.v76_*): floor multiply, lingering motes, smoke.
  local V_C12 = { ground = { 0.64, 0.72, 0.74 }, smoke = { 0.12, 0.22, 0.26 } }  -- 宗麟: cyan-shaded floor
  local CYAN = { 0.8, 2.4, 2.8 }
  local MISSILE = { 2.8, 1.2, 0.4 }
  local BEAM = { 2.9, 2.6, 1.6 }
  local T_CYAN, T_MISSILE, T_BEAM = { 0.27, 0.8, 0.93 }, { 1.0, 0.4, 0.13 }, { 1.0, 0.87, 0.53 }

  -- `c12d_portrait` (D locator on him, always). Lean: a small cyan marker over his head (no ring: vfx shape inventory
  -- 2026-11-12).
  E.c12d_locator = function(L) return K.status(L, { name = "NS_gen_c12d_locator", comment = "C12 D locator: small cyan marker over his head; loops, lean. No ring.", tint = T_CYAN, col = CYAN,
    over = { mat = "gen_star", size = 40, z = 230, k = 1.2 }, alpha = 0.6 }) end
  -- `c12d_matrix_grid` (D the grid at him). A cyan cross of grid light, a flash and sparks thrown out; 0.6 s (no ring or
  -- round sigil: vfx shape inventory 2026-11-12).
  E.c12d_grid = function(L) return K.burst(L, { v76 = V_C12, name = "NS_gen_c12d_grid", comment = "C12 D matrix grid: cyan grid cross, flash, sparks, 0.6 s. No ring.", tint = T_CYAN, col = CYAN,
    star = { mat = "gen_cut_cross", size = 200, k = 1.2 }, flash = 140, sparks = { n = 10, speed = { 200, 400 }, k = 1.4 } }) end

  -- `c12w_missile` (Q each missile in flight). Lean: an orange head and a smoke trail; loops.
  E.c12w_missile = function(L) return K.flight(L, { v76 = V_C12, name = "NS_gen_c12w_missile", comment = "C12 Q missile: orange head, smoke trail; loops, lean.", tint = T_MISSILE, col = MISSILE,
    head = { size = 60, k = 1.2 }, trail = { n = 14, mat = "gen_proc_wind_mist", size = { 10, 24 }, k = 0.5 } }) end
  -- `c12w_impact` (each missile lands). Lean: an orange burst and a small ring.
  E.c12w_impact = function(L) return K.burst(L, { v76 = V_C12, name = "NS_gen_c12w_impact", comment = "C12 Q missile impact: orange flash, sparks, 0.4 s; lean. No ring (vfx shape inventory 2026-11-12).", tint = T_MISSILE,
    col = MISSILE, flash = 140, sparks = { n = 6, speed = { 150, 300 } }, dur = 0.6 }) end

  -- `c12e_pulse_shield` (E the device's shield on him, 10 s). A cyan shell and a ring; loops.
  E.c12e_shield = function(L) return K.status(L, { v76 = V_C12, name = "NS_gen_c12e_shield", comment = "C12 E pulse shield: cyan shell, loops. No ring (vfx shape inventory 2026-11-12).", tint = T_CYAN, col = CYAN,
    shell = 200}) end
  -- `c12e_blink_start` / `c12e_blink_end` (E he tears through space). A cyan sigil, a column and a ring; 0.5 s.
  E.c12e_blink = function(L) return K.burst(L, { v76 = V_C12, name = "NS_gen_c12e_blink", comment = "C12 E space tear: cyan column, sigil, 0.5 s. No ring (vfx shape inventory 2026-11-12).", tint = T_CYAN, col = CYAN,
    column = { w = 100, h = 400, life = 0.25 }, star = { mat = "gen_sigil", size = 170, spin = true }}) end

  -- `c12r_mask` (R optical mask on him, a stealth). Lean: a faint cyan shimmer.
  E.c12r_mask = function(L) return K.status(L, { v76 = V_C12, name = "NS_gen_c12r_mask", comment = "C12 R optical mask: faint cyan shimmer; loops, lean.", tint = T_CYAN, col = CYAN,
    glow = { size = 140, z = 100, k = 0.25 }, alpha = 0.5 }) end

  -- `c12t_charge` (T the beam charging at him). A white-gold glow drawing in and sparks; 1 s.
  E.c12t_charge = function(L) return K.burst(L, { v76 = K.v(V_C12, { ult = true, no_ground = true }), name = "NS_gen_c12t_charge", comment = "C12 T beam charge: white-gold glow, motes drawn up, 1 s.", tint = T_BEAM, col = BEAM,
    star = { mat = "gen_glow", size = 180, k = 0.9 }, sparks = { n = 12, ring = 80, speed = { 20, 50 }, up = 200 }, dur = 1.2 }) end
  -- `c12t_beam` (T the annihilation beam in flight, radius 100). A white-gold head and a bright streak; loops.
  E.c12t_beam = function(L) return K.flight(L, { v76 = V_C12, name = "NS_gen_c12t_beam", comment = "C12 T annihilation beam: white-gold head, glow, bright trail; loops.", tint = T_BEAM, col = BEAM,
    head = { size = 150, k = 1.0 }, glow = 180, trail = { n = 16, size = { 8, 26 }, k = 1.1, radius = 30 } }) end
end
