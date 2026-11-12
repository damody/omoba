-- C25 茶茶's own effects (docs/character_pipeline/packages/chacha/v3.lua): a blood blade that ruptures, a crippling
-- blow and falling cherry blossoms. Blood crimson for the rupture and the blow, sakura pink for the blossoms. Shapes
-- from kit.lua (hero centimetres).
local K = require("fx_gen.kit")

return function(E)
  local BLOOD = { 2.6, 0.25, 0.35 }
  local SAKURA = { 2.8, 1.3, 1.9 }
  local T_BLOOD, T_SAKURA = { 0.87, 0.08, 0.12 }, { 1.0, 0.47, 0.67 }

  -- `c25e_rupture` (W blood blade mark on a foe, 10 s). Lean: blood drops and a crimson ring.
  E.c25e_rupture = function(L) return K.status(L, { name = "NS_gen_c25e_rupture", comment = "C25 W rupture: crimson ring, blood drops; loops, lean.", tint = T_BLOOD, col = BLOOD,
    ring = 120, drops = 5 }) end
  -- `c25r_chaos_bolt_burst` (E crippling blow on the target). A crimson crossed cut, flash and ring; 0.5 s.
  E.c25r_blow = function(L) return K.burst(L, { name = "NS_gen_c25r_blow", comment = "C25 E crippling blow: crimson crossed cut, flash, ring 50 -> 220 cm, drops, 0.5 s.", tint = T_BLOOD,
    col = BLOOD, star = { mat = "gen_cut_cross", size = 180 }, flash = 140, ring = 220, sparks = { n = 8, speed = { 150, 300 } } }) end
  -- `c25t_blood_ritual` (R falling blossoms, each foe within 400 struck). Sakura petals bursting and a pink ring; 0.6 s.
  E.c25t_blossom = function(L) return K.burst(L, { name = "NS_gen_c25t_blossom", comment = "C25 R falling blossoms: pink star, petals, ring 50 -> 220 cm, 0.6 s.", tint = T_SAKURA,
    col = SAKURA, star = { mat = "gen_star", size = 140, spin = true }, ring = 220, sparks = { n = 12, speed = { 80, 200 }, up = 150, mat = "gen_star", size = { 6, 14 } } }) end
end
