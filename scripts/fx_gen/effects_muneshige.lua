-- C11 立花宗茂's own effects (docs/character_pipeline/packages/tachibana_muneshige/v3.lua): the peerless of the west:
-- Raikiri, the swiftness of thunder, the eye of thunder and his peerless blows. Thunder violet-white throughout, mana
-- blue for the peerless drain. Shapes from kit.lua (hero centimetres).
local K = require("fx_gen.kit")

return function(E)
  -- 7.6 (2026-11-17): the hero's own look for the kit's 7.6 layers (kit.lua K.v76_*): floor multiply, lingering motes, smoke.
  local V_C11 = { ground = { 0.66, 0.64, 0.72 }, ember = "gen_bolt", ember_k = 1.4, smoke = { 0.2, 0.2, 0.32 } }  -- 宗茂: thunder-scorched floor, bolt flickers
  local THUNDER = { 2.0, 1.8, 3.0 }
  local MANA = { 0.8, 1.4, 2.9 }
  local T, T_MANA = { 0.67, 0.6, 1.0 }, { 0.27, 0.47, 0.97 }

  -- `c11w_bolt` (Q Raikiri bolts in flight, one per jump). Lean: a crackling bolt head and sparks; loops.
  E.c11w_bolt = function(L) return K.flight(L, { v76 = V_C11, name = "NS_gen_c11w_bolt", comment = "C11 Q Raikiri bolt: crackling bolt head, glow, sparks; loops, lean.", tint = T, col = THUNDER,
    head = { mat = "gen_bolt", size = 90, spin = true, k = 1.2 }, glow = 120, trail = { n = 12, size = { 4, 14 }, k = 1.2 } }) end
  -- `c11w_arc_lightning` (Q each foe struck). Lean: a bolt down, a flash and a small ring.
  E.c11w_arc = function(L) return K.burst(L, { v76 = V_C11, name = "NS_gen_c11w_arc", comment = "C11 Q Raikiri strike: bolt, flash, 0.4 s; lean. No ring (vfx shape inventory 2026-11-12).", tint = T, col = THUNDER,
    column = { w = 60, h = 300, mat = "gen_bolt", life = 0.18, k = 1.3 }, flash = 130, dur = 0.6 }) end
  -- `c11w_no_draw` (Q he becomes lightning while the bolts jump). Crackle and a violet glow where he is; loops.
  E.c11w_lightning = function(L) return K.status(L, { v76 = V_C11, name = "NS_gen_c11w_lightning", comment = "C11 Q lightning form: crackle, glow, loops. No ring (vfx shape inventory 2026-11-12).", tint = T, col = THUNDER,
    crackle = { size = 130, n = 8 }, glow = { size = 160, z = 100, k = 0.5 }}) end

  -- `c11e_static_link` (W swiftness of thunder on him, 20 s). Lean: faint crackle and a ring.
  E.c11e_swift = function(L) return K.status(L, { v76 = V_C11, name = "NS_gen_c11e_swift", comment = "C11 W swiftness of thunder: faint crackle, loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T, col = THUNDER,
    crackle = { size = 80, n = 3 }}) end

  -- `c11r_shock` (E eye of thunder stun on a foe, and his peerless haste). Crackling bolts and a ring; loops.
  E.c11r_shock = function(L) return K.status(L, { v76 = V_C11, name = "NS_gen_c11r_shock", comment = "C11 E shock: crackling bolts, loops. No ring (vfx shape inventory 2026-11-12).", tint = T, col = THUNDER,
    crackle = { size = 110, n = 7 }}) end
  -- `c11r_thunder_ring` (E six bolts at the point, radius 450). A bolt column, flash, ring to the 450 edge, crack.
  E.c11r_ring = function(L) return K.burst(L, { v76 = V_C11, name = "NS_gen_c11r_ring", comment = "C11 E eye of thunder: bolt column, flash, ring to the 450 edge, crack, 0.7 s.", tint = T, col = THUNDER,
    column = { w = 90, h = 460, mat = "gen_bolt", life = 0.25, k = 1.3 }, flash = 220, ring = K.radius(450) * 2, crack = 260, dur = 0.9 }) end

  -- `c11t_manavoid` (T a peerless blow drains a foe). Lean: a blue flash and mana motes.
  E.c11t_drain = function(L) return K.burst(L, { v76 = K.v(V_C11, { ult = true, no_ground = true }), name = "NS_gen_c11t_drain", comment = "C11 T peerless drain: blue flash, mana torn away, 0.5 s; lean.", tint = T_MANA, col = MANA,
    flash = 140, sparks = { n = 8, speed = { 150, 300 }, up = 120 }, dur = 0.6 }) end
end
