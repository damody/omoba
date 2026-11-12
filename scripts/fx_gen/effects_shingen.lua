-- B31 武田信玄's own effects (docs/character_pipeline/packages/takeda_shingen/v3.lua): 風林火山: the forest's rain of
-- arrows, the fire formation and the immovable mountain (the wind has no look of its own). Forest bronze-green for the
-- arrows, Takeda crimson fire for the formation, mountain gold-earth for the mountain. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local FOREST = { 1.2, 2.4, 0.8 }
  local FIRE = { 2.8, 0.6, 0.2 }
  local MOUNTAIN = { 2.6, 1.9, 0.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b31e_arrow` (W 林: each arrow of the volley, many at once). Lean: a green arrow streak and a short trail; loops.
  E.b31e_arrow = function(L)
    return L.system({
      name = "NS_gen_b31e_arrow",
      comment = "B31 W forest volley arrow: green streak head, short trail; loops, lean.",
      props = { "Color Tint = (0.4, 0.8, 0.27, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Head glow 55 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 55, to = 55, color = c(FOREST, 1.0, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "10 leaves a second left behind.", rate = 10, loop = "Infinite", world = true, z = 110, radius = 8, speed = { 5, 15 }, drag = 1.0,
          life = { 0.15, 0.25 }, size = { 5, 16 }, color = c(FOREST, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b31r_fire_burst` (R 火 cast at him, radius 500). A crimson fire blast: flash, ring to the 500 edge, flames
  -- thrown out; 0.7 s.
  E.b31r_burst = function(L)
    local fade = L.FADE
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_b31r_burst",
      comment = "B31 R fire formation cast: crimson flash, ring to the 500 edge, flames thrown out, 0.7 s.",
      props = { "Color Tint = (1.0, 0.2, 0.07, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 220 cm.", material = "gen_glow", life = 0.2, z = 90, camera = 40, from = 170, to = 230, color = c(FIRE, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.35, from = 100, to = edge, ease = "out", z = 5, color = c(FIRE, 1.0, fade) }),
        L.sparks({ name = "NE_Flames", comment = "16 flames thrown out.", count = 16, z = 60, shape = "ring", radius = 40, speed = { 500, 800 }, up = 60, drag = 2.5, life = { 0.3, 0.45 },
          size = { 20, 50 }, material = "gen_flame", color = c(FIRE, 1.0, fade), camera = 25 }),
      },
    })
  end

  -- `b31r_foxfire_aura` (the fire formation on him, burning enemies within 500, 7 s). Crimson flames round him and a
  -- fire ring at the 500 edge; loops.
  E.b31r_formation = function(L)
    local r = radius(500)
    return L.system({
      name = "NS_gen_b31r_formation",
      comment = "B31 R fire formation: crimson flames round him, fire ring at the 500 edge; loops.",
      props = { "Color Tint = (1.0, 0.2, 0.07, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "10 flame tongues a second.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 10, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 50), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(90.0, 36.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FIRE, 1.0, PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.94, to = r * 2, z = 5, color = c(FIRE, 0.9, "0.7 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b31t_model_grow` (T 山 cast: he grows). Mountain gold: a stone-gold column, a ground ring and rubble; 0.8 s.
  E.b31t_grow = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b31t_grow",
      comment = "B31 T immovable mountain cast: gold column, ground ring, rubble rising, 0.8 s.",
      props = { "Color Tint = (1.0, 0.7, 0.3, 1.0)" },
      dur = 1.0,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 500.0)",
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Column 150 x 450 cm.", material = "gen_streak", life = 0.45, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 220) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(150.0, 450.0) * %s };"):format(L.S), L.color(c(MOUNTAIN, 0.8, fade)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 -> 300 cm.", material = "gen_shock", life = 0.35, from = 80, to = 300, ease = "out", z = 4, color = c(MOUNTAIN, 0.9, fade) }),
        L.sparks({ name = "NE_Rubble", comment = "12 rubble chunks rising.", count = 12, z = 20, shape = "ring", radius = 70, speed = { 20, 60 }, up = 300, drag = 1.0, life = { 0.5, 0.8 },
          size = { 8, 22 }, color = c(MOUNTAIN, 1.1, fade), camera = 25 }),
      },
    })
  end

  -- `b31t_aura` (the mountain on him, 25 s, spell immune). A gold-earth shell and a stone ring at his feet; loops.
  E.b31t_mountain = function(L)
    return L.system({
      name = "NS_gen_b31t_mountain",
      comment = "B31 T immovable mountain: gold-earth shell, stone ring at his feet, motes; loops.",
      props = { "Color Tint = (1.0, 0.7, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Shell 220 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 110, camera = 30, from = 215, to = 225, color = c(MOUNTAIN, 0.7, "0.8 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 150 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 145, to = 155, z = 4, color = c(MOUNTAIN, 0.9, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "5 motes a second.", rate = 5, loop = "Infinite", z = 20, shape = "ring", radius = 60, speed = { 5, 15 }, up = 140, drag = 1.0, life = { 0.6, 0.9 },
          size = { 6, 18 }, color = c(MOUNTAIN, 1.2, L.FADE), camera = 25 }),
      },
    })
  end
end
