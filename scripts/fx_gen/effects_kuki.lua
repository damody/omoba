-- A20 九鬼嘉隆's own effects (docs/character_pipeline/packages/kuki_yoshitaka/v3.lua): the pirate daimyo of the
-- Kumano sea: pirate waters raised at a point, a water burst around him, boot waves that wash forward and the pirate
-- daimyo's arrival. Sea teal and deep blue with white foam. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. a20e_move_slow keeps the shared slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local SEA = { 0.35, 1.6, 2.4 }
  local DEEP = { 0.25, 0.7, 2.2 }
  local FOAM = { 2.2, 2.5, 2.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a20w_waters` (Q 海賊領域: the waters' banner, an aura of radius 700 that lasts until destroyed). The pirate
  -- waters: a teal sheen over the area, ripples spreading across it, foam glints and a faint edge ring at the real 700
  -- edge; loops, lean (it can stay a long time).
  E.a20w_waters = function(L)
    local r = radius(700)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a20w_waters",
      comment = "A20 Q pirate waters: teal sheen over the area, ripples, foam glints, faint edge ring at 700; loops, lean.",
      props = { "Color Tint = (0.3, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 200.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.ground({ name = "NE_Sheen", comment = "Teal sheen over the area (the glow texture fades well inside, so 1.6 x the edge).", material = "gen_glow", life = 2.0, rate = 1, loop = "Infinite", from = edge * 1.55, to = edge * 1.6, z = 2,
          color = c(SEA, 0.35, "0.6 * " .. PULSE) }),
        L.emitter({ name = "NE_Ripples", comment = "7 ripples a second across the area, 100 -> 380 cm.", material = "gen_ring", life = 1.2, rate = 7, loop = "Infinite", face = "ground",
          spawn = { L.pos(0, 0, 4), disc(L, r * 0.85) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(100.0, 380.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FOAM, 0.9, "0.8 * " .. L.FADE)) } }),
        L.emitter({ name = "NE_Foam", comment = "6 foam glints a second.", material = "gen_star", life = { 0.4, 0.7 }, rate = 6, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 10), disc(L, r * 0.85), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 30.0 * %s };"):format(L.S), L.color(c(FOAM, 1.0, PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = edge * 0.98, to = edge, z = 5,
          color = c(SEA, 1.0, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- `a20w_vendetta_start` (in his waters he slips through units). Wet: drips falling off him and a small ripple at
  -- his feet; loops, lean.
  E.a20w_wet = function(L)
    return L.system({
      name = "NS_gen_a20w_wet",
      comment = "A20 Q in the waters: drips falling off him, small ripple at his feet; loops, lean.",
      props = { "Color Tint = (0.3, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.sparks({ name = "NE_Drips", comment = "6 drips a second.", rate = 6, loop = "Infinite", z = 120, radius = 40, speed = { 5, 15 }, up = -180, drag = 0.5, life = { 0.4, 0.6 },
          size = { 5, 24 }, color = c(SEA, 1.3, L.FADE), camera = 25 }),
        L.ground({ name = "NE_Ripple", comment = "Ripple 60 -> 170 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 60, to = 170, z = 4,
          color = c(FOAM, 0.6, "0.6 * " .. L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a20e_burst` (W 水體爆破 at him: enemies within 700 are slowed, then stunned). The water burst: a column of
  -- spray, a wave ring out to the real 700 edge, the edge held, foam and droplets thrown out; 1.0 s.
  E.a20e_burst = function(L)
    local fade = L.FADE
    local r = radius(700)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a20e_burst",
      comment = "A20 W water burst: spray column, wave ring to the 700 edge, edge held, foam, droplets, 1.0 s.",
      props = { "Color Tint = (0.3, 0.8, 1.0, 1.0)" },
      dur = 1.3,
      bounds = ("box(%s, %s, -20.0, %s, %s, 420.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Spray column 260 x 380 cm.", material = "gen_streak", life = 0.4, count = 1, dur = 1.3, camera = 20, face = "axis", spawn = { L.pos(0, 0, 190) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(260.0 * (1.0 - 0.5 * Particles.NormalizedAge), 380.0) * %s };"):format(L.S), L.color(c(FOAM, 0.9, PULSE)) } }),
        L.ground({ name = "NE_Wave", comment = "Wave ring 120 cm -> the edge.", material = "gen_shock", life = 0.45, from = 120, to = edge, ease = "out", z = 5, color = c(SEA, 0.9, fade) }),
        L.ground({ name = "NE_Wave2", comment = "Deep blue second wave.", material = "gen_shock", life = 0.45, at = 0.1, from = 120, to = edge, ease = "out", z = 6, color = c(DEEP, 0.7, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held.", material = "gen_ring", life = 0.5, at = 0.35, from = edge * 0.96, to = edge, z = 7,
          color = c(SEA, 1.0, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.sparks({ name = "NE_Droplets", comment = "24 droplets thrown up and out.", count = 24, z = 30, shape = "ring", radius = 60, speed = { 300, 700 }, up = 450, drag = 1.5, life = { 0.4, 0.7 },
          size = { 6, 40 }, color = c(FOAM, 1.1, fade), camera = 25 }),
        L.emitter({ name = "NE_Foam", comment = "8 foam puffs round him.", material = "gen_smoke", life = { 0.6, 0.9 }, count = 8, dur = 1.3, camera = 10,
          spawn = { L.pos(0, 0, 30), ring(L, 80), "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 150.0, Maximum = 300.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 200.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color("float4(0.85, 0.95, 1.0, 0.5 * " .. PULSE .. ")") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a20r_wave` (E 海賊長靴: each boot wave washing forward). A small wave crest of foam with a sea-teal body and
  -- spray left behind; loops while it flies, lean (many fly).
  E.a20r_wave = function(L)
    return L.system({
      name = "NS_gen_a20r_wave",
      comment = "A20 E boot wave: foam crest, sea-teal body, spray left behind; loops, lean.",
      props = { "Color Tint = (0.3, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Body", comment = "Sea-teal body 120 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 40, camera = 20, from = 120, to = 120,
          color = c(SEA, 0.9, "1.0") }),
        L.emitter({ name = "NE_Crest", comment = "Foam crest crescent 110 cm.", material = "gen_crescent", life = 0.06, rate = 25, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 50), "float Particles.SpriteRotation = -90.0;" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 110.0 * %s };"):format(L.S), L.color(c(FOAM, 0.9, "1.0")) } }),
        L.sparks({ name = "NE_Spray", comment = "12 spray streaks a second left behind.", rate = 12, loop = "Infinite", world = true, z = 40, radius = 30, speed = { 10, 30 }, up = 120, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 6, 30 }, color = c(FOAM, 1.0, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a20t_tidehunter_model` (R 海賊大名．參上 on him for 20-30 s). The pirate daimyo: a deep-blue water swirl at his
  -- feet, a foam ring, water motes rising and drips; loops.
  E.a20t_daimyo = function(L)
    return L.system({
      name = "NS_gen_a20t_daimyo",
      comment = "A20 R pirate daimyo: deep-blue water swirl at his feet, foam ring, water motes rising, drips; loops.",
      props = { "Color Tint = (0.3, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Water swirl 220 cm.", material = "gen_swirl", life = 1.0, rate = 1.2, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 200.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 220.0 * %s };"):format(L.S), L.color(c(DEEP, 0.7, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Foam", comment = "Foam ring 170 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = 165, to = 175, z = 5, color = c(FOAM, 0.7, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "8 water motes a second rising.", rate = 8, loop = "Infinite", z = 20, shape = "ring", radius = 65, speed = { 5, 15 }, up = 170, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 6, 28 }, color = c(SEA, 1.3, L.FADE), camera = 25 }),
      },
    })
  end
end
