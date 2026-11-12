-- A29 石田三成's own effects (docs/character_pipeline/packages/ishida_mitsunari/v3.lua): a schemer of poison and the
-- abyss: sleeve poison arrows, ghostly hands from the ground, a withering aura and a swarm of vultures. Poison green
-- for the arrows, abyss violet for the hands, the aura and the vultures. Same units and rules as effects.lua (hero
-- centimetres, User.Scale). The poison status and number, and the aura's slow, keep the shared looks.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local POISON = { 0.7, 2.6, 0.5 }
  local ABYSS = { 1.4, 0.5, 2.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a29w_warmup` (Q 袖毒矢 wind-up on the caster). Green poison mist gathering in his sleeves: a green glow, mist
  -- drawn in and glints; 0.6 s.
  E.a29w_warmup = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a29w_warmup",
      comment = "A29 Q wind-up: green glow, poison mist drawn in, glints, 0.6 s.",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      dur = 0.8,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Green glow 60 -> 130 cm.", material = "gen_glow", life = 0.6, z = 110, camera = 40, from = 60, to = 130, color = c(POISON, 0.7, PULSE) }),
        L.sparks({ name = "NE_Mist", comment = "10 mist wisps drawn in.", count = 10, z = 110, shape = "ring", radius = 120, speed = { -200, -120 }, drag = 0.5, life = { 0.4, 0.6 },
          size = { 20, 40 }, material = "gen_smoke", color = c(POISON, 0.6, "0.7 * " .. PULSE), camera = 30 }),
        L.sparks({ name = "NE_Glints", comment = "6 green glints.", count = 6, z = 110, radius = 30, speed = { 30, 80 }, up = 60, drag = 1.5, life = { 0.3, 0.5 }, size = { 5, 22 },
          material = "gen_star", color = c(POISON, 1.3, fade), camera = 40 }),
      },
    })
  end

  -- `a29w_arrow` (each poison arrow in flight). A thin green streak with a poison mist trail; loops.
  E.a29w_arrow = function(L)
    return L.system({
      name = "NS_gen_a29w_arrow",
      comment = "A29 Q poison arrow in flight: thin green streak, poison mist trail; loops.",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Shaft", comment = "Green streak 30 x 150 cm along the flight.", material = "gen_streak", life = 0.06, rate = 25, loop = "Infinite", face = "axis",
          spawn = { L.pos(0, 0, 100) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(30.0, 150.0) * %s };"):format(L.S), L.color(c(POISON, 1.2, "1.0")) } }),
        L.glow({ name = "NE_Head", comment = "Green tip glow 50 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 30, from = 50, to = 50, color = c(POISON, 1.0, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "14 mist wisps a second left behind.", rate = 14, loop = "Infinite", world = true, z = 100, radius = 10, speed = { 5, 15 }, drag = 1.0,
          life = { 0.25, 0.4 }, size = { 15, 35 }, material = "gen_smoke", color = c(POISON, 0.6, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a29w_impact` (an arrow hits). A green poison splash: a flash, a small ring and droplets; 0.45 s.
  E.a29w_impact = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a29w_impact",
      comment = "A29 Q arrow hit: green flash, small ring, poison droplets, 0.45 s.",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      dur = 0.7,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Green flash 120 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 40, from = 90, to = 130, color = c(POISON, 0.9, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 40 -> 170 cm.", material = "gen_shock", life = 0.25, from = 40, to = 170, ease = "out", z = 4, color = c(POISON, 0.8, fade) }),
        L.sparks({ name = "NE_Drops", comment = "10 poison droplets.", count = 10, z = 90, radius = 15, speed = { 150, 320 }, up = 150, drag = 2.0, life = { 0.25, 0.4 }, size = { 6, 24 },
          color = c(POISON, 1.3, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a29e_overgrowth_fx` (E 深淵之握: ghostly hands hold the target, root and disarm). A dark abyss rift at its feet,
  -- violet claws of wisps reaching up round it and motes; loops.
  E.a29e_grip = function(L)
    return L.system({
      name = "NS_gen_a29e_grip",
      comment = "A29 E abyssal grip: dark violet rift at its feet, wisp claws reaching up round it, motes; loops.",
      props = { "Color Tint = (0.6, 0.3, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Rift", comment = "Abyss sigil 170 cm.", material = "gen_arcane", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 170.0 * %s };"):format(L.S), L.color(c(ABYSS, 0.8, "0.7 * " .. PULSE)) } }),
        L.emitter({ name = "NE_Claws", comment = "8 wisp claws a second reaching up round it.", material = "gen_streak", life = { 0.35, 0.5 }, rate = 8, loop = "Infinite", camera = 15, face = "velocity",
          spawn = { L.pos(0, 0, 10), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 260.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(30.0, 110.0) * %s };"):format(L.S), L.color(c(ABYSS, 1.1, PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "5 violet motes a second.", rate = 5, loop = "Infinite", z = 40, radius = 40, speed = { 5, 15 }, up = 120, drag = 1.0, life = { 0.4, 0.6 },
          size = { 5, 18 }, color = c(ABYSS, 1.3, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a29r_enfeeble_fx` (R 衰心靈光 on every enemy in the aura). Lean, many carry it: violet motes sinking and a faint
  -- violet glow at the chest; loops.
  E.a29r_wither = function(L)
    return L.system({
      name = "NS_gen_a29r_wither",
      comment = "A29 R withering aura on an enemy: violet motes sinking, faint chest glow; loops, lean.",
      props = { "Color Tint = (0.6, 0.3, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.sparks({ name = "NE_Sink", comment = "4 motes a second sinking.", rate = 4, loop = "Infinite", z = 170, radius = 40, speed = { 5, 10 }, up = -120, drag = 0.5, life = { 0.6, 0.9 },
          size = { 6, 20 }, color = c(ABYSS, 1.1, L.FADE), camera = 25 }),
        L.glow({ name = "NE_Glow", comment = "Faint chest glow 70 cm.", material = "gen_glow", life = 1.0, rate = 1.2, loop = "Infinite", z = 100, camera = 30, from = 70, to = 70,
          color = c(ABYSS, 0.4, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a29t_spirit_glow` (T 兀鷹群: each vulture). Dark violet: a violet body glow, a crescent of wings and a wisp
  -- trail; loops, lean (up to many at once).
  E.a29t_vulture = function(L)
    return L.system({
      name = "NS_gen_a29t_vulture",
      comment = "A29 T vulture: violet body glow, wing crescent, wisp trail; loops, lean.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 350.0)",
      emitters = {
        L.glow({ name = "NE_Body", comment = "Violet glow 80 cm.", material = "gen_glow", life = 0.08, rate = 15, loop = "Infinite", z = 150, camera = 30, from = 80, to = 80, color = c(ABYSS, 0.8, "1.0") }),
        L.glow({ name = "NE_Wings", comment = "Wing crescent 110 cm.", material = "gen_crescent", life = 0.08, rate = 15, loop = "Infinite", z = 150, camera = 35, from = 110, to = 110,
          color = c(ABYSS, 1.0, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "8 wisps a second left behind.", rate = 8, loop = "Infinite", world = true, z = 150, radius = 15, speed = { 5, 15 }, drag = 1.0,
          life = { 0.25, 0.4 }, size = { 6, 22 }, color = c(ABYSS, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a29t_spirit_hit_fx` (a vulture strikes). A violet claw rake: three slashes, a flash and wisps; 0.4 s.
  E.a29t_rake = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a29t_rake",
      comment = "A29 T vulture strike: violet claw slashes, flash, wisps, 0.4 s.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Violet flash 100 cm.", material = "gen_glow", life = 0.14, z = 100, camera = 40, from = 80, to = 110, color = c(ABYSS, 0.8, fade) }),
        L.emitter({ name = "NE_Claws", comment = "3 claw slashes.", material = "gen_streak", life = 0.18, count = 3, dur = 0.6, camera = 45,
          spawn = { ("Position Particles.Position = hlsl { float3(0.0, (float(Particles.UniqueID) - 1.0) * 22.0, 100.0 + (float(Particles.UniqueID) - 1.0) * 6.0) * %s };"):format(L.S),
            "float Particles.SpriteRotation = hlsl { 35.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(18.0, 130.0) * %s };"):format(L.S), L.color(c(ABYSS, 1.3, fade)) } }),
        L.sparks({ name = "NE_Wisps", comment = "8 wisps.", count = 8, z = 100, radius = 15, speed = { 120, 260 }, up = 60, drag = 2.5, life = { 0.2, 0.35 }, size = { 5, 20 },
          color = c(ABYSS, 1.3, fade), camera = 35 }),
      },
    })
  end
end
