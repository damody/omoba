-- C15 玉子's own effects (docs/character_pipeline/packages/tamako/v3.lua): an archer of starlight (亂射's cue is a
-- starfall). Gold and white light, star sparkles; real fire for the burst arrow's trail. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. c15t_stunned
-- keeps the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local GOLD = { 2.8, 2.0, 0.8 }
  local WHITE = { 3.0, 2.8, 2.4 }
  local FIRE = { 1.6, 0.3, 0.03 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function stars(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_star", life = o.life or { 0.25, 0.4 }, rate = o.rate, count = o.count, at = o.at, dur = o.dur,
      loop = o.loop, world = o.world, camera = 35,
      spawn = { L.pos(o.x or 0, 0, o.z or 100), o.shape, o.vel or "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 20.0));", SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * (0.6 + 0.8 * frac(Particles.MaterialRandom * 7.7)) * %s };"):format(L.num(o.size or 26), L.S),
        L.color(c(o.col or GOLD, 1.0, PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15w_frost_arrow` (Q 亂射: a homing arrow at each enemy in the area; loops, faces its motion). An arrow of
  -- starlight: a bright gold streak along its flight, a white star at the head and sparkles left behind.
  E.c15w_star_arrow = function(L)
    return L.system({
      name = "NS_gen_c15w_star_arrow",
      comment = "C15 Q starlight arrow: gold streak along its flight, white star head, sparkles left behind; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Shaft", comment = "Gold streak 260 cm along the flight.", material = "gen_streak", life = 0.06, rate = 30, loop = "Infinite", face = "axis", camera = 25,
          spawn = { L.pos(-80, 0, 100), "Vector Particles.SpriteAlignment = (1.0, 0.0, 0.0);", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(26.0, 260.0) * %s };"):format(L.S), L.color(c(GOLD, 1.2, "1.0")) } }),
        L.glow({ name = "NE_Head", comment = "White star 90 cm at the head.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", x = 40, z = 100, camera = 35,
          from = 100, to = 70, spin = true, color = c(WHITE, 1.1, "1.0") }),
        L.glow({ name = "NE_Glow", comment = "Gold glow 120 cm.", material = "gen_glow", life = 0.08, rate = 25, loop = "Infinite", z = 100, camera = 25, from = 120, to = 100,
          color = c(GOLD, 0.7, "0.9") }),
        stars(L, { name = "NE_Trail", comment = "20 sparkles a second left behind.", rate = 20, loop = "Infinite", world = true, z = 100, shape = sphere(L, 12), size = 22 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15w_impact` (each arrow landing; the target is stunned): a star strikes. A white-gold star burst, a ring, and
  -- sparkles scattering; 0.4 s.
  E.c15w_star_impact = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c15w_star_impact",
      comment = "C15 Q arrow lands: white-gold star burst, ring, sparkles scattering, 0.4 s.",
      props = { "Color Tint = (1.0, 0.72, 0.3, 1.0)" },
      dur = 0.7,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Star 220 cm.", material = "gen_star", life = 0.14, z = 100, camera = 45, from = 240, to = 110, spin = true, color = c(WHITE, 1.2, fade) }),
        L.glow({ name = "NE_Flash", comment = "Gold flash 170 cm.", material = "gen_glow", life = 0.12, z = 100, camera = 40, from = 140, to = 200, color = c(GOLD, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 240 cm.", material = "gen_ring", life = 0.3, from = 60, to = 240, ease = "out", z = 4, color = c(GOLD, 1.0, fade) }),
        stars(L, { name = "NE_Sparkles", comment = "10 sparkles scattering.", count = 10, dur = 0.7, z = 100, shape = sphere(L, 15), size = 24,
          vel = "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 200.0, Maximum = 450.0));" }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15e_burst_arrow` (W 爆裂箭 loosed, at her): the bow flares. A flash ahead of her, a cone of flame and sparks
  -- thrown forward along the shot; 0.5 s.
  E.c15e_burst_launch = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c15e_burst_launch",
      comment = "C15 W burst arrow loosed: flash ahead, cone of flame and sparks thrown forward, 0.5 s.",
      props = { "Color Tint = (1.0, 0.4, 0.06, 1.0)" },
      dur = 0.8,
      bounds = "box(-150.0, -300.0, -20.0, 700.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 200 cm ahead.", material = "gen_glow", life = 0.12, x = 90, z = 110, camera = 35, from = 160, to = 220, color = c(GOLD, 0.9, fade) }),
        L.emitter({ name = "NE_Flame", comment = "8 flames thrown forward.", material = "gen_flame", life = { 0.25, 0.4 }, count = 8, dur = 0.8, camera = 30,
          spawn = { L.pos(100, 0, 110),
            "AddVelocity(VelocityMode = InCone, RandomnessMode = SimulationDefaults, ConeAngleMode = Degrees, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 400.0, Maximum = 800.0), ConeAxis = (1.0, 0.0, 0.0), ConeAngle = 18.0);", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FIRE, 1.0, "0.9 * " .. fade)) } }),
        L.emitter({ name = "NE_Sparks", comment = "12 sparks thrown forward.", material = "gen_streak", life = { 0.14, 0.24 }, count = 12, dur = 0.8, face = "velocity", camera = 30,
          spawn = { L.pos(100, 0, 110),
            "AddVelocity(VelocityMode = InCone, RandomnessMode = SimulationDefaults, ConeAngleMode = Degrees, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 700.0, Maximum = 1400.0), ConeAxis = (1.0, 0.0, 0.0), ConeAngle = 14.0);" },
          update = { "Drag(UseLinearDrag = true, Drag = 4.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(8.0, 70.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(GOLD, 1.6, fade)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15e_fire` (the burst arrow's fire, on each burning segment it lays down, radius 170). A strip of burning
  -- ground: flames standing over the real 170 patch, a scorched floor under them, embers rising; loops while it burns.
  E.c15e_fire_patch = function(L)
    local r = radius(170)
    return L.system({
      name = "NS_gen_c15e_fire_patch",
      comment = "C15 W burning segment: flames over the 170 patch, scorched floor, embers; loops.",
      props = { "Color Tint = (1.0, 0.32, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Scorch", comment = "Scorched floor over the patch.", material = "shade", life = 1.0, rate = 2, loop = "Infinite", from = r * 1.8, to = r * 2.0, z = 2, sort = -1,
          color = L.rgb(0.04, 0.01, 0.0, "0.5 * " .. PULSE) }),
        L.ground({ name = "NE_Glow", comment = "Fire glow over the patch.", material = "gen_glow", life = 0.8, rate = 3, loop = "Infinite", from = r * 1.6, to = r * 1.9, z = 3,
          color = c(FIRE, 0.8, "0.6 * " .. PULSE) }),
        L.emitter({ name = "NE_Flames", comment = "16 flames a second over the patch.", material = "gen_flame", life = { 0.45, 0.65 }, rate = 16, loop = "Infinite",
          spawn = { L.pos(0, 0, 40), disc(L, r * 0.8), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 50.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(FIRE, 1.0, "0.9 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "8 embers a second.", rate = 8, loop = "Infinite", z = 60, radius = r * 0.6, speed = { 10, 40 }, up = 250, drag = 1.0,
          life = { 0.4, 0.7 }, size = { 5, 22 }, color = L.tint(5.0, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15t_arrow_glow` (R 百箭齊發: the state of each deadly arrow she sets on a target; it attacks, invulnerable). A
  -- spectral arrow of gold light standing over the target, its glow and sparkles; loops.
  E.c15t_deadly_arrow = function(L)
    return L.system({
      name = "NS_gen_c15t_deadly_arrow",
      comment = "C15 R deadly arrow: spectral gold arrow of light standing, glow, sparkles; loops.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 360.0)",
      emitters = {
        L.emitter({ name = "NE_Shaft", comment = "Gold shaft 30 x 260 cm, upright.", material = "gen_streak", life = 0.1, rate = 20, loop = "Infinite", camera = 25,
          spawn = { L.pos(0, 0, 160) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(30.0, 260.0) * %s };"):format(L.S), L.color(c(GOLD, 1.1, "0.9")) } }),
        L.glow({ name = "NE_Glow", comment = "Gold glow 160 cm.", material = "gen_glow", life = 0.5, rate = 4, loop = "Infinite", z = 160, camera = 20, from = 150, to = 170,
          color = c(GOLD, 0.5, "0.7 * " .. PULSE) }),
        stars(L, { name = "NE_Sparkles", comment = "5 sparkles a second.", rate = 5, loop = "Infinite", z = 160, shape = sphere(L, 60), size = 22 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15t_arrow_attack` (each deadly arrow loosing its blow): a small gold flash and star; 0.2 s. Frequent, so small.
  E.c15t_arrow_shot = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c15t_arrow_shot",
      comment = "C15 R deadly arrow shot: small gold flash and star, 0.2 s; small, it is frequent.",
      props = { "Color Tint = (1.0, 0.85, 0.4, 1.0)" },
      dur = 0.4,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 120 cm.", material = "gen_glow", life = 0.1, z = 140, camera = 35, from = 90, to = 130, color = c(GOLD, 0.8, fade) }),
        L.glow({ name = "NE_Star", comment = "Star 110 cm.", material = "gen_star", life = 0.09, z = 140, camera = 40, from = 120, to = 60, spin = true, color = c(WHITE, 1.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15t_release` (R 百箭齊發 loosed, at her). A hundred arrows: a white-gold star burst, rays of light shooting up,
  -- a ring and sparkles; 0.6 s.
  E.c15t_release = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c15t_release",
      comment = "C15 R release: white-gold star burst, rays shooting up, ring, sparkles, 0.6 s.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      dur = 0.9,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 700.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Star 300 cm.", material = "gen_star", life = 0.18, z = 130, camera = 45, from = 320, to = 140, spin = true, color = c(WHITE, 1.2, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 100 -> 320 cm.", material = "gen_shock", life = 0.35, from = 100, to = 320, ease = "out", z = 4, color = c(GOLD, 1.0, fade) }),
        L.sparks({ name = "NE_Rays", comment = "16 rays of light shooting up.", count = 16, z = 120, radius = 40, speed = { 50, 150 }, up = 1400, drag = 1.0, life = { 0.25, 0.4 },
          size = { 14, 160 }, color = c(GOLD, 1.6, fade) }),
        stars(L, { name = "NE_Sparkles", comment = "12 sparkles.", count = 12, dur = 0.9, z = 130, shape = sphere(L, 60), size = 26,
          vel = "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 150.0, Maximum = 350.0));" }),
      },
    })
  end
end
