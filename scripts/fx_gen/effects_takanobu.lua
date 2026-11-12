-- C13 龍造寺隆信's own effects (docs/character_pipeline/packages/ryuzoji_takanobu/v3.lua): the bear of Hizen: a
-- tornado wave, the storm's grip, a vortex and tornadoes. Storm jade-grey throughout. Shapes from kit.lua (hero
-- centimetres); a radius of R game units is K.radius(R).
local K = require("fx_gen.kit")

return function(E)
  local STORM = { 1.2, 2.4, 1.9 }
  local T = { 0.4, 0.8, 0.63 }

  -- `c13e_wind` (W tornado wave in flight, radius 200). A jade swirl head and wind streaks; loops.
  E.c13e_wave = function(L) return K.flight(L, { name = "NS_gen_c13e_wave", comment = "C13 W tornado wave: jade swirl head, glow, wind streaks; loops.", tint = T, col = STORM,
    head = { mat = "gen_swirl", size = 300, spin = true, k = 0.6 }, glow = 160, trail = { n = 14, size = { 8, 40 }, radius = 80, up = 60 }, z = 80, bounds = 380 }) end

  -- `c13t_vortex` (R vortex on him, radius 500). A jade swirl at his feet, an edge ring at 500 and wind rising; loops.
  E.c13t_vortex = function(L) return K.status(L, { name = "NS_gen_c13t_vortex", comment = "C13 R vortex: jade swirl 460 cm, wind rising; loops. No ring (vfx shape inventory 2026-11-12).", tint = T,
    col = STORM, motes = { n = 10, r = 150, up = 220, size = { 8, 40 } }, extra = { K.swirl(L, 460, STORM, 1.8, true, 260) } }) end

  -- `c13r_wind_fx` (E each tornado, for its life). A jade swirl turning on the ground and wind streaks spiralling up;
  -- loops.
  E.c13r_tornado = function(L) return K.status(L, { name = "NS_gen_c13r_tornado", comment = "C13 E tornado: wind streaks rising round it, glow, loops. No ring (vfx shape inventory 2026-11-12).", tint = T, col = STORM, glow = { size = 200, z = 140, k = 0.35 }, motes = { n = 14, r = 60, up = 400, size = { 8, 50 } } }) end
end
