-- C09 立花誾千代's own effects (docs/character_pipeline/packages/tachibana_ginchiyo/v3.lua): the frost maiden: a
-- frost sting, white heat, the ice spirit dance and armour breaking. Frost blue-white for the sting and the dance,
-- white-heat gold for her haste, shatter violet for the broken armour. Shapes from kit.lua (hero centimetres).
local K = require("fx_gen.kit")

return function(E)
  local FROST = { 1.4, 2.2, 3.0 }
  local HEAT = { 2.9, 2.3, 1.2 }
  local SHATTER = { 1.8, 1.0, 2.8 }
  local T_FROST, T_HEAT, T_SHATTER = { 0.47, 0.73, 1.0 }, { 1.0, 0.8, 0.4 }, { 0.6, 0.33, 0.93 }

  -- `c09w_ice` (Q frost sting on a foe, 2 s) and `c09r_ice` (R ice spirit chill, 3 s). Lean: rime and a frost ring.
  E.c09w_frost = function(L) return K.status(L, { name = "NS_gen_c09w_frost", comment = "C09 Q frost sting: rime flakes; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_FROST, col = FROST, glow = { size = 120, z = 90, k = 0.8 }, motes = { n = 8, mat = "gen_star", up = 60, size = { 8, 20 }, k = 1.6 } }) end
  E.c09r_frost = function(L) return K.status(L, { name = "NS_gen_c09r_frost", comment = "C09 R ice spirit chill: ice glow, rime; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_FROST, col = FROST, glow = { size = 110, z = 90, k = 0.5 }, motes = { n = 4, mat = "gen_star", up = 60, size = { 5, 14 } } }) end

  -- `c09e_stomp_glow` (W white heat on her). Gold-white glow, a ring and sparks rising; loops.
  E.c09e_heat = function(L) return K.status(L, { name = "NS_gen_c09e_heat", comment = "C09 W white heat: gold-white glow, sparks rising; loops. No ring (vfx shape inventory 2026-11-12).", tint = T_HEAT, col = HEAT, glow = { size = 150, z = 100, k = 0.45 }, motes = { n = 6, up = 160 } }) end

  -- `c09r_frost_nova` (R ice spirit dance at her, radius 300). Ice star, flash, ring to the 300 edge, shards.
  E.c09r_nova = function(L) return K.burst(L, { name = "NS_gen_c09r_nova", comment = "C09 R frost nova: ice star, flash, edge ring at the skill's radius, 14 shards, 0.6 s.", tint = T_FROST, col = FROST,
    star = { mat = "gen_star", size = 180, spin = true }, flash = 200, area = true, ring = K.radius(300) * 2, sparks = { n = 14, ring = 40, speed = { 400, 650 }, mat = "gen_star", size = { 8, 20 } } }) end

  -- `c09t_burst` (T armour break at her, radius 800). Violet shatter: flash, ring to the 800 edge, crack, shards.
  E.c09t_break = function(L) return K.burst(L, { name = "NS_gen_c09t_break", comment = "C09 T armour break: violet flash, ring to the 800 edge, crack, 16 shards, 0.7 s.", tint = T_SHATTER,
    col = SHATTER, flash = 230, ring = K.radius(800) * 2, ring_k = 0.7, crack = 300, sparks = { n = 16, ring = 40, speed = { 600, 900 } }, dur = 0.9 }) end

  -- `c09t_stomp_debuff` (T broken armour on a foe, 7 s). Lean: a violet ring and shards falling.
  E.c09t_broken = function(L) return K.status(L, { name = "NS_gen_c09t_broken", comment = "C09 T broken armour: shards falling; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_SHATTER, col = SHATTER, drops = 4 }) end
end
