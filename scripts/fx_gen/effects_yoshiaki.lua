-- B07 足利義昭's own effects (docs/character_pipeline/packages/ashikaga_yoshiaki/v3.lua): the last Ashikaga shogun,
-- calling down the heavens: a starfall, the insight gem of his cannon corps and the divine light of 「君臨天下」.
-- Starlight blue for the starfall and the gem, moon gold for the divine light. Same units and rules as effects.lua
-- (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The camp regeneration
-- keeps the shared natures_attendants.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local STAR = { 1.3, 1.8, 2.9 }
  local MOON = { 2.7, 2.2, 1.0 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b07w_stars` (Q 星瀑 channel start at the point, radius 400). The sky opens: a starlit edge ring and stars twinkling
  -- over the area; 3 s.
  E.b07w_sky = function(L)
    local r = radius(400)
    local edge = r * 2
    local hold = "saturate(8.0 * Particles.NormalizedAge) * saturate(8.0 * (1.0 - Particles.NormalizedAge))"
    return L.system({
      name = "NS_gen_b07w_sky",
      comment = "B07 Q starfall start: starlit edge ring, stars twinkling over the area, 3 s.",
      props = { "Color Tint = (0.3, 0.65, 1.0, 1.0)" },
      dur = 3.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 400.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Edge", comment = "Edge ring held 3 s.", material = "gen_ring", life = 3.0, from = edge * 0.97, to = edge, z = 5, color = c(STAR, 0.8, "0.7 * " .. hold) }),
        L.emitter({ name = "NE_Stars", comment = "8 stars a second twinkling over the area.", material = "gen_star", life = { 0.5, 0.8 }, rate = 8, dur = 3.0, camera = 20,
          spawn = { L.pos(0, 0, 250), disc(L, r * 0.85) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 40.0 * %s * %s };"):format(PULSE, L.S), L.color(c(STAR, 1.3, "1.0")) } }),
      },
    })
  end

  -- `b07w_impact` (each wave of the starfall). Lean: four falling star streaks into the area and a flash ring; 0.6 s.
  E.b07w_meteor = function(L)
    local fade = L.FADE
    local r = radius(400)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b07w_meteor",
      comment = "B07 Q starfall wave: 4 falling star streaks into the area, flash ring, 0.6 s; lean.",
      props = { "Color Tint = (0.3, 0.65, 1.0, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 700.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Fall", comment = "4 star streaks falling from 600 cm.", material = "gen_streak", life = 0.3, count = 4, dur = 0.8, camera = 20, face = "velocity",
          spawn = { L.pos(0, 0, 600), disc(L, r * 0.7), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -2000.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 260.0) * %s };"):format(L.S), L.color(c(STAR, 1.3, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 0.5 -> 1.0 x the edge at the landing.", material = "gen_shock", life = 0.3, at = 0.28, from = edge * 0.5, to = edge, ease = "out", z = 5,
          color = c(STAR, 0.7, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b07e_insight_beam` (the cannon corps' insight gem, permanent). Lean: a small blue gem glow over the unit; loops.
  E.b07e_gem = function(L)
    return L.system({
      name = "NS_gen_b07e_gem",
      comment = "B07 W cannon corps insight gem: small blue gem glow over the unit; loops, lean.",
      props = { "Color Tint = (0.3, 0.65, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-100.0, -100.0, -20.0, 100.0, 100.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Gem", comment = "Gem star 40 cm at 230 cm.", material = "gen_star", life = 1.0, rate = 1.5, loop = "Infinite", z = 230, camera = 30, from = 36, to = 44, color = c(STAR, 1.1, PULSE) }),
        L.glow({ name = "NE_Glow", comment = "Glow 70 cm.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 230, camera = 25, from = 70, to = 70, color = c(STAR, 0.4, PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b07t_moonfall` (R 君臨天下: divine light on every enemy within 1200, repeated). Lean: a gold pillar of light, a
  -- flash and a ring; 0.6 s.
  E.b07t_light = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b07t_light",
      comment = "B07 R reign over all: gold pillar of light, flash, ring, 0.6 s; lean.",
      props = { "Color Tint = (1.0, 0.85, 0.35, 1.0)" },
      dur = 0.8,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 700.0)",
      emitters = {
        L.emitter({ name = "NE_Pillar", comment = "Gold pillar 100 x 600 cm.", material = "gen_streak", life = 0.35, count = 1, dur = 0.8, camera = 20, spawn = { L.pos(0, 0, 300) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(100.0, 600.0) * %s };"):format(L.S), L.color(c(MOON, 1.1, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 160 cm.", material = "gen_glow", life = 0.18, z = 80, camera = 40, from = 120, to = 170, color = c(MOON, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 200 cm.", material = "gen_shock", life = 0.25, from = 50, to = 200, ease = "out", z = 4, color = c(MOON, 0.8, fade) }),
      },
    })
  end
end
