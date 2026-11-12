-- B25 本願寺顯如's own effects (docs/character_pipeline/packages/honganji_kennyo/v3.lua): the Ikko abbot: an exorcism
-- strike that burns mana, flying sutras, an evil force and the Asura hell. Temple gold for the sutras and the strike,
-- dark crimson for the evil force and the hell. Same units and rules as effects.lua (hero centimetres, User.Scale); a
-- radius of R game units is R * 100 / 78 hero centimetres. The hell is wide (1000-1200), so it draws its edge and a
-- swirl at its heart, not a fill over the whole area. The stun keeps the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local GOLD = { 2.7, 2.1, 0.8 }
  local MANA = { 0.8, 1.4, 2.9 }
  local EVIL = { 2.4, 0.3, 0.5 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b25w_burst` (Q exorcism strike on the target, mana burned). A gold sigil flash and blue mana torn away; 0.5 s.
  E.b25w_burst = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b25w_burst",
      comment = "B25 Q exorcism strike: gold sigil flash, blue mana motes torn away, 0.5 s.",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)" },
      dur = 0.7,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Sigil", comment = "Gold sigil 150 cm.", material = "gen_sigil", life = 0.25, z = 110, camera = 40, from = 120, to = 170, spin = true, color = c(GOLD, 1.0, fade) }),
        L.glow({ name = "NE_Flash", comment = "Flash 120 cm.", material = "gen_glow", life = 0.16, z = 110, camera = 40, from = 90, to = 130, color = c(GOLD, 0.7, fade) }),
        L.sparks({ name = "NE_Mana", comment = "10 mana motes torn away.", count = 10, z = 110, radius = 20, speed = { 150, 300 }, up = 120, drag = 2.0, life = { 0.25, 0.4 }, size = { 5, 18 },
          color = c(MANA, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b25e_pulse` (W each sutra in flight, several at once). Lean: a gold glyph glow and a short trail; loops.
  E.b25e_sutra = function(L)
    return L.system({
      name = "NS_gen_b25e_sutra",
      comment = "B25 W sutra in flight: gold glyph glow, short trail; loops, lean.",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Glyph", comment = "Glyph 190 cm.", material = "gen_sigil", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 190, to = 190, spin = true, color = c(GOLD, 2.2, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "16 motes a second left behind.", rate = 16, loop = "Infinite", world = true, z = 110, radius = 10, speed = { 5, 15 }, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 12, 34 }, color = c(GOLD, 2.0, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b25r_bolt` (E evil force in flight). A dark crimson orb and a smoky trail; loops.
  E.b25r_bolt = function(L)
    return L.system({
      name = "NS_gen_b25r_bolt",
      comment = "B25 E evil force in flight: dark crimson orb, smoky trail; loops.",
      props = { "Color Tint = (0.9, 0.15, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Orb", comment = "Orb 90 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 90, to = 90, color = c(EVIL, 0.9, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "12 smoke wisps a second left behind.", rate = 12, loop = "Infinite", world = true, z = 110, radius = 12, speed = { 5, 15 }, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 10, 26 }, material = "gen_smoke", color = c(EVIL, 0.6, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b25r_impact` (the evil force lands). A crimson burst and a ring; 0.4 s.
  E.b25r_impact = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b25r_impact",
      comment = "B25 E evil force impact: crimson burst, ring, shards, 0.4 s.",
      props = { "Color Tint = (0.9, 0.15, 0.25, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Burst 140 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 100, to = 150, color = c(EVIL, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 200 cm.", material = "gen_shock", life = 0.25, from = 50, to = 200, ease = "out", z = 4, color = c(EVIL, 0.8, fade) }),
        L.sparks({ name = "NE_Shards", comment = "8 shards.", count = 8, z = 100, radius = 10, speed = { 150, 300 }, up = 60, drag = 2.5, life = { 0.2, 0.35 }, size = { 5, 18 },
          color = c(EVIL, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b25t_ground` (R Asura hell at the point, radius 1000-1200, while he channels up to 6 s). A crimson edge ring at
  -- 1100, a hell swirl turning at its heart and crimson flames licking up across the inner half; loops.
  E.b25t_hell = function(L)
    local r = radius(1100)
    return L.system({
      name = "NS_gen_b25t_hell",
      comment = "B25 R Asura hell: crimson edge ring at 1100, hell swirl at its heart, flames across the inner half; loops.",
      props = { "Color Tint = (0.9, 0.15, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.95, to = r * 2, z = 6, color = c(EVIL, 2.2, "1.0 * " .. PULSE) }),
        L.emitter({ name = "NE_Swirl", comment = "Hell swirl 500 cm at the heart.", material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 200.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 560.0 * %s };"):format(L.S), L.color(c(EVIL, 1.6, "1.0 * " .. PULSE)) } }),
        L.emitter({ name = "NE_Flames", comment = "14 flames a second over the inner half.", material = "gen_flame", life = { 0.5, 0.7 }, rate = 20, loop = "Infinite", camera = 15,
          spawn = { L.pos(0, 0, 20), disc(L, r * 0.5), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(100.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(EVIL, 1.7, PULSE)) } }),
      },
    })
  end
end
