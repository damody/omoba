-- C25 茶茶's own effects (docs/character_pipeline/packages/chacha/v3.lua): a blood blade that ruptures, a crippling
-- blow and falling cherry blossoms. Blood crimson for the rupture and the blow, sakura pink for the blossoms. Shapes
-- from kit.lua (hero centimetres).
local K = require("fx_gen.kit")

return function(E)
  -- 7.6 (2026-11-17): the hero's own look for the kit's 7.6 layers (kit.lua K.v76_*): floor multiply, lingering motes, smoke.
  local V_C25 = { ground = { 0.6, 0.32, 0.36 }, ember = "gen_star", ember_k = 1.3, smoke = { 0.26, 0.06, 0.1 } }  -- 茶茶: blood-rose floor, petal stars
  local BLOOD = { 2.6, 0.25, 0.35 }
  local SAKURA = { 2.8, 1.3, 1.9 }
  local T_BLOOD, T_SAKURA = { 0.87, 0.08, 0.12 }, { 1.0, 0.47, 0.67 }

  -- `c25e_rupture` (W blood blade mark on a foe, 10 s). Lean: blood drops and a crimson ring.
  E.c25e_rupture = function(L) return K.status(L, { v76 = V_C25, name = "NS_gen_c25e_rupture", comment = "C25 W rupture: blood drops; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_BLOOD, col = BLOOD, drips = { n = 11, col = { 0.42, 0.02, 0.04 } }, foot = { size = 170 } }) end
  -- `c25r_chaos_bolt_burst` (E crippling blow on the target). A crimson crossed cut, flash and ring; 0.5 s.
  E.c25r_blow = function(L) return K.burst(L, { v76 = V_C25, name = "NS_gen_c25r_blow", comment = "C25 E crippling blow: crimson crossed cut, flash, drops, 0.5 s. No ring (vfx shape inventory 2026-11-12).", tint = T_BLOOD,
    col = BLOOD, star = { mat = "gen_cut_cross", size = 180 }, flash = 140, sparks = { n = 8, speed = { 150, 300 } } }) end
  -- `c25t_blood_ritual` (R falling blossoms, each foe within 400 struck). Sakura petals bursting and a pink ring; 0.6 s.
  E.c25t_blossom = function(L) return K.burst(L, { v76 = K.v(V_C25, { ult = true, no_ground = true }), name = "NS_gen_c25t_blossom", comment = "C25 R falling blossoms: pink star, flash, 22 petals, 0.6 s. No ring (vfx shape inventory 2026-11-12).", tint = T_SAKURA,
    col = SAKURA, star = { mat = "gen_star", size = 220, spin = true, k = 1.6 }, flash = 200, sparks = { n = 22, speed = { 120, 260 }, up = 180, mat = "gen_star", size = { 12, 26 }, k = 1.6 } }) end
end
