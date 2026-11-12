-- C05 前田慶次's own effects (docs/character_pipeline/packages/maeda_keiji/v3.lua): the kabukimono's thunder spear:
-- Matsukaze's haste, a thunder dance, the thundering spear and the instant thunder flash. Thunder gold-white for the
-- spear and the dance, Matsukaze jade for the haste, eclipse violet for the flash's area. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. A `to` cue is
-- drawn at its source. The area hints keep
-- their ground rings (fx_family.lua).
local K = require("fx_gen.kit")
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local THUNDER = { 2.8, 2.5, 1.2 }
  local JADE = { 0.8, 2.6, 1.6 }
  local ECLIPSE = { 1.6, 0.8, 2.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c05w_armlet` (Q Matsukaze haste on him, 8 s). Lean: jade wind streaks at his feet and wisps lifting off
  -- him; loops (no ring: vfx shape inventory 2026-11-12).
  E.c05w_matsukaze = function(L)
    return L.system({
      name = "NS_gen_c05w_matsukaze",
      comment = "C05 Q Matsukaze: jade wind streaks at his feet, wisps lifting; loops, lean. No ring.",
      props = { "Color Tint = (0.27, 0.87, 0.53, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.sparks({ name = "NE_Wind", comment = "6 wind streaks a second.", rate = 6, loop = "Infinite", z = 30, shape = "ring", radius = 60, speed = { 60, 120 }, up = 30, drag = 1.0, life = { 0.3, 0.45 },
          size = { 6, 40 }, color = c(JADE, 1.1, L.FADE), camera = 20 }),
        L.sparks({ name = "NE_Lift", comment = "5 jade wisps a second lifting off him.", rate = 5, loop = "Infinite", shape = "ring", radius = 35, z = 40, speed = { 5, 15 }, up = 240,
          drag = 0.8, life = { 0.4, 0.6 }, size = { 6, 28 }, color = c(JADE, 1.5, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c05e_bolt` (W thunder dance bolt in flight, several at once). Lean: a gold-white spark and a short trail; loops.
  E.c05e_bolt = function(L)
    return L.system({
      name = "NS_gen_c05e_bolt",
      comment = "C05 W thunder bolt in flight: gold-white spark, short trail; loops, lean.",
      props = { "Color Tint = (0.93, 0.83, 0.4, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Spark", comment = "Spark 75 cm.", material = "gen_bolt", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 75, to = 75, spin = true, color = c(THUNDER, 1.1, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "12 sparks a second left behind.", rate = 12, loop = "Infinite", world = true, z = 110, radius = 10, speed = { 10, 30 }, drag = 1.0,
          life = { 0.12, 0.2 }, size = { 4, 14 }, color = c(THUNDER, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- `c05e_impact` (each bolt lands): a bolt strike and a flash; 0.4 s, lean. `c05r_chain_lightning` (the spear's
  -- lightning) is a beam below.
  local function strike(L, name, comment)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (0.93, 0.83, 0.4, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 400.0)",
      emitters = {
        L.emitter({ name = "NE_Bolt", comment = "Bolt 55 x 280 cm.", material = "gen_bolt", life = 0.18, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 140) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(55.0, 280.0) * %s };"):format(L.S), L.color(c(THUNDER, 1.2, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 110 cm.", material = "gen_glow", life = 0.18, z = 90, camera = 40, from = 80, to = 120, color = c(THUNDER, 0.8, fade) }),
      },
    })
  end
  E.c05e_impact = function(L) return strike(L, "NS_gen_c05e_impact", "C05 W thunder bolt lands: bolt strike, flash, 0.4 s; lean. No ring (vfx shape inventory 2026-11-12).") end
  -- The spear's lightning runs from him to each foe it strikes (User.To): a gold-white lightning beam.
  E.c05r_chain = function(L) return K.beam(L, { name = "NS_gen_c05r_chain", comment = "C05 E thundering spear lightning: gold-white lightning from him to the foe, jittered arc, flares; 0.5 s.",
    tint = { 0.93, 0.83, 0.4 }, col = THUNDER, n = 50, w = 22, core_k = 1.6, arc = 28, arc_w = 46, arc_k = 1.4, flare = 100, dur = 0.6 }) end

  -- `c05r_tempest` (E thundering spear slow on a foe, 3 s). Lean: crackling gold sparks on it; loops.
  E.c05r_shock = function(L)
    return L.system({
      name = "NS_gen_c05r_shock",
      comment = "C05 E spear slow: crackling gold sparks on it, a faint glow; loops, lean.",
      props = { "Color Tint = (0.93, 0.83, 0.4, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Crackle", comment = "Crackle 80 cm.", material = "gen_bolt", life = 0.12, rate = 5, loop = "Infinite", z = 100, camera = 40, from = 70, to = 90, spin = true, color = c(THUNDER, 1.0, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c05t_blink_start` (he vanishes) and `c05t_blink_end` (he lands). A gold-white bolt column and a flash; 0.5 s.
  local function blink(L, name, comment)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (0.93, 0.83, 0.4, 1.0)" },
      dur = 0.7,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 500.0)",
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Bolt column 90 x 440 cm.", material = "gen_bolt", life = 0.25, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 220) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(90.0, 440.0) * %s };"):format(L.S), L.color(c(THUNDER, 1.2, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 180 cm.", material = "gen_glow", life = 0.22, z = 100, camera = 40, from = 130, to = 190, color = c(THUNDER, 0.8, fade) }),
      },
    })
  end
  E.c05t_blink_start = function(L) return blink(L, "NS_gen_c05t_blink_start", "C05 R he vanishes: gold-white bolt column, flash, 0.5 s. No ring (vfx shape inventory 2026-11-12).") end
  E.c05t_blink_end = function(L) return blink(L, "NS_gen_c05t_blink_end", "C05 R he lands: gold-white bolt column, flash, 0.5 s. No ring (vfx shape inventory 2026-11-12).") end

  -- `c05t_eclipse_area` (R the flash strikes the area, radius 600). A violet edge ring, a dark swirl and bolts across
  -- the area; 1 s.
  E.c05t_eclipse = function(L)
    local fade = L.FADE
    local edge = radius(600) * 2
    return L.system({
      name = "NS_gen_c05t_eclipse",
      comment = "C05 R eclipse strike: violet ring to the 600 edge, swirl, 8 bolts across the area, 1 s.",
      props = { "Color Tint = (0.53, 0.27, 0.93, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 400.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.45, from = 100, to = edge, ease = "out", z = 5, color = c(ECLIPSE, 1.0, fade) }),
        L.emitter({ name = "NE_Swirl", comment = "Swirl 400 cm.", material = "gen_swirl", life = 0.9, count = 1, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 6) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 200.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 400.0 * %s };"):format(L.S), L.color(c(ECLIPSE, 1.0, PULSE)) } }),
        L.emitter({ name = "NE_Bolts", comment = "8 bolts over the area.", material = "gen_bolt", life = 0.2, count = 8, dur = 1.0, camera = 20,
          spawn = { L.pos(0, 0, 140), ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(edge * 0.4)) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 280.0) * %s };"):format(L.S), L.color(c(THUNDER, 1.1, fade)) } }),
      },
    })
  end
end
