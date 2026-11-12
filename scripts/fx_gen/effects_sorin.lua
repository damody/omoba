-- C12 大友宗麟's own effects (docs/character_pipeline/packages/otomo_sorin/v3.lua): the Christian daimyo's
-- machinery: locator missiles, a space-tearing device, an optical mask and an annihilation beam. Arcane cyan for the
-- machinery, missile orange for the missiles, beam white-gold for the beam. Shapes from kit.lua (hero centimetres).
-- The mask is a stealth: its look is a faint shimmer only.
local K = require("fx_gen.kit")

return function(E)
  local CYAN = { 0.8, 2.4, 2.8 }
  local MISSILE = { 2.8, 1.2, 0.4 }
  local BEAM = { 2.9, 2.6, 1.6 }
  local T_CYAN, T_MISSILE, T_BEAM = { 0.27, 0.8, 0.93 }, { 1.0, 0.4, 0.13 }, { 1.0, 0.87, 0.53 }

  -- `c12d_portrait` (D locator on him, always). Lean: a faint cyan ring.
  E.c12d_locator = function(L) return K.status(L, { name = "NS_gen_c12d_locator", comment = "C12 D locator: faint cyan ring; loops, lean.", tint = T_CYAN, col = CYAN,
    ring = 120, ring_k = 0.6, alpha = 0.6 }) end
  -- `c12d_matrix_grid` (D the grid at him). A cyan sigil and a ring; 0.6 s.
  E.c12d_grid = function(L) return K.burst(L, { name = "NS_gen_c12d_grid", comment = "C12 D matrix grid: cyan sigil, ring 50 -> 260 cm, 0.6 s.", tint = T_CYAN, col = CYAN,
    star = { mat = "gen_sigil", size = 200, spin = true, k = 1.0 }, ring = 260 }) end

  -- `c12w_missile` (Q each missile in flight). Lean: an orange head and a smoke trail; loops.
  E.c12w_missile = function(L) return K.flight(L, { name = "NS_gen_c12w_missile", comment = "C12 Q missile: orange head, smoke trail; loops, lean.", tint = T_MISSILE, col = MISSILE,
    head = { size = 60, k = 1.2 }, trail = { n = 14, mat = "gen_smoke", size = { 10, 24 }, k = 0.5 } }) end
  -- `c12w_impact` (each missile lands). Lean: an orange burst and a small ring.
  E.c12w_impact = function(L) return K.burst(L, { name = "NS_gen_c12w_impact", comment = "C12 Q missile impact: orange flash, ring 50 -> 200 cm, sparks, 0.4 s; lean.", tint = T_MISSILE,
    col = MISSILE, flash = 140, ring = 200, sparks = { n = 6, speed = { 150, 300 } }, dur = 0.6 }) end

  -- `c12e_pulse_shield` (E the device's shield on him, 10 s). A cyan shell and a ring; loops.
  E.c12e_shield = function(L) return K.status(L, { name = "NS_gen_c12e_shield", comment = "C12 E pulse shield: cyan shell, ring; loops.", tint = T_CYAN, col = CYAN,
    shell = 200, ring = 135 }) end
  -- `c12e_blink_start` / `c12e_blink_end` (E he tears through space). A cyan sigil, a column and a ring; 0.5 s.
  E.c12e_blink = function(L) return K.burst(L, { name = "NS_gen_c12e_blink", comment = "C12 E space tear: cyan column, sigil, ring 50 -> 250 cm, 0.5 s.", tint = T_CYAN, col = CYAN,
    column = { w = 100, h = 400, life = 0.25 }, star = { mat = "gen_sigil", size = 170, spin = true }, ring = 250 }) end

  -- `c12r_mask` (R optical mask on him, a stealth). Lean: a faint cyan shimmer.
  E.c12r_mask = function(L) return K.status(L, { name = "NS_gen_c12r_mask", comment = "C12 R optical mask: faint cyan shimmer; loops, lean.", tint = T_CYAN, col = CYAN,
    glow = { size = 140, z = 100, k = 0.25 }, alpha = 0.5 }) end

  -- `c12t_charge` (T the beam charging at him). A white-gold glow drawing in and sparks; 1 s.
  E.c12t_charge = function(L) return K.burst(L, { name = "NS_gen_c12t_charge", comment = "C12 T beam charge: white-gold glow, motes drawn up, 1 s.", tint = T_BEAM, col = BEAM,
    star = { mat = "gen_glow", size = 180, k = 0.9 }, sparks = { n = 12, ring = 80, speed = { 20, 50 }, up = 200 }, dur = 1.2 }) end
  -- `c12t_beam` (T the annihilation beam in flight, radius 100). A white-gold head and a bright streak; loops.
  E.c12t_beam = function(L) return K.flight(L, { name = "NS_gen_c12t_beam", comment = "C12 T annihilation beam: white-gold head, glow, bright trail; loops.", tint = T_BEAM, col = BEAM,
    head = { size = 150, k = 1.0 }, glow = 180, trail = { n = 16, size = { 8, 26 }, k = 1.1, radius = 30 } }) end
end
