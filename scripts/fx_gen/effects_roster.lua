-- Batch 3 of the generated effects (docs/plans/2026-11-09-vfx-inventory.md): the rest of the default bot roster's cues.
-- Same units and rules as effects.lua (hero centimetres, User.Scale, dark cores for contrast). Statuses loop on the unit
-- (SyncStatusCue: on the root, from the feet); flights loop on what flies (registry `loop`/`face`).
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local function sphere(r) return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(r) end
  local function ring(r) return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(r) end
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"

  -- Weakened (`b29e_armor_ring` armour break, `a34t_debuff` magic resist cut): a dark ring at the feet with marks sinking
  -- into it, looping. Reads as "pressed down": everything moves downward.
  E.debuff = function(L)
    return L.system({
      name = "NS_gen_debuff",
      comment = "Debuff: dark ground ring, broken inner ring, marks sinking down round the body; loops.",
      props = { "Color Tint = (0.9, 0.15, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Dark disc 190 cm.", material = "shade", life = 1.0, rate = 2, loop = "Infinite", z = 2,
          from = 190, to = 190, sort = -1, color = L.rgb(0.0, 0.0, 0.0, "0.45 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring closing 210 -> 150 cm.", material = "gen_ring", life = 0.8, rate = 1.5, loop = "Infinite", z = 4,
          from = 210, to = 150, color = L.tint(2.6, PULSE) }),
        L.sparks({ name = "NE_Sink", comment = "8 marks a second sinking from above the head.", rate = 8, loop = "Infinite", shape = "ring", radius = 60,
          z = 220, speed = { 5, 15 }, up = -320, drag = 0.5, life = { 0.45, 0.6 }, size = { 16, 110 }, color = L.tint(4.5, PULSE) }),
      },
    })
  end

  -- Slowed (`b29e_move_slow`): a cold heavy ground disc and drops dragging down at the legs, looping.
  E.slow = function(L)
    return L.system({
      name = "NS_gen_slow",
      comment = "Slow: ground disc and ring at the feet, drag marks falling at the legs; loops.",
      props = { "Color Tint = (0.35, 0.55, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 200.0)",
      emitters = {
        L.ground({ name = "NE_Disc", comment = "Disc 170 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 3,
          from = 170, to = 170, color = L.tint(1.0, "0.7 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 160 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 4,
          from = 150, to = 165, color = L.tint(2.2, PULSE) }),
        L.sparks({ name = "NE_Drag", comment = "10 drag marks a second at the legs, falling.", rate = 10, loop = "Infinite", shape = "ring", radius = 45,
          z = 90, speed = { 5, 15 }, up = -220, drag = 0.5, life = { 0.3, 0.45 }, size = { 8, 46 }, color = L.tint(3.0, L.FADE) }),
      },
    })
  end

  -- Rooted (`c17w_root_glow`): bars of light standing round the legs and a ring binding them, looping.
  E.root = function(L)
    local bar = "(float(Particles.UniqueID) * 1.2566)"
    return L.system({
      name = "NS_gen_root",
      comment = "Root: five light bars round the legs, binding ring, dark ground disc; loops.",
      props = { "Color Tint = (1.0, 0.45, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 220.0)",
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Dark disc 170 cm.", material = "shade", life = 1.0, rate = 2, loop = "Infinite", z = 2,
          from = 170, to = 170, sort = -1, color = L.rgb(0.0, 0.0, 0.0, "0.4 * " .. PULSE) }),
        L.emitter({ name = "NE_Bars", comment = "5 bars a second standing round the legs, a fifth of a turn apart.", material = "gen_streak", life = 1.0,
          count = 5, dur = 1.0, loop = "Infinite", face = "velocity",
          spawn = { ("Position Particles.Position = hlsl { float3(cos(%s) * 72.0, sin(%s) * 72.0, 65.0) * %s };"):format(bar, bar, L.S),
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 1.0));" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(32.0, 150.0) * %s };"):format(L.S), L.color(L.tint(4.0, PULSE)) } }),
        L.glow({ name = "NE_Band", comment = "Binding ring 130 cm at the knees.", material = "gen_ring", life = 0.5, rate = 2, loop = "Infinite", z = 50,
          camera = 20, from = 175, to = 150, color = L.tint(3.2, PULSE) }),
      },
    })
  end

  -- Burning (`c15e_fire` fire field): flames licking up round the body and embers, looping.
  E.burn = function(L)
    return L.system({
      name = "NS_gen_burn",
      comment = "Burn: flames licking up round the body, embers, scorch ring; loops.",
      props = { "Color Tint = (1.0, 0.32, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.ground({ name = "NE_Scorch", comment = "Scorch disc 160 cm.", material = "shade", life = 1.0, rate = 2, loop = "Infinite", z = 2,
          from = 160, to = 160, sort = -1, color = L.rgb(0.05, 0.01, 0.0, "0.4 * " .. PULSE) }),
        L.emitter({ name = "NE_Flames", comment = "14 flames a second rising from the body.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 14,
          loop = "Infinite", dur = 1.0, camera = 30,
          spawn = { L.pos(0, 0, 40), sphere("45.0"), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 140.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(115.0, 45.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.rgb(1.7, 0.36, 0.05, "0.85 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "14 embers a second.", rate = 14, loop = "Infinite", z = 60, radius = 45, speed = { 10, 40 }, up = 200,
          drag = 1.0, life = { 0.5, 0.8 }, size = { 6, 22 }, color = L.tint(4.5, L.FADE) }),
      },
    })
  end

  -- Muzzle flash (`b04t_shot` gun shot, `c15t_arrow_attack` empowered arrow): a flash and a cone of sparks ahead of the
  -- shooter (+X is the way it faces), smoke, 0.3 s.
  E.muzzle = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_muzzle",
      comment = "Muzzle flash ahead: star flash, forward cone of sparks, puff of smoke, 0.3 s.",
      props = { "Color Tint = (1.0, 0.6, 0.15, 1.0)" },
      dur = 0.8,
      bounds = "box(-100.0, -200.0, -20.0, 400.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 130 cm at 90 cm ahead.", material = "gen_glow", life = 0.08, x = 90, z = 110, camera = 30,
          from = 130, to = 90, color = L.tint(2.5, fade) }),
        L.glow({ name = "NE_Star", comment = "Star 110 cm.", material = "gen_star", life = 0.07, x = 90, z = 110, camera = 30, from = 120, to = 70,
          spin = true, color = L.rgb(3.4, 2.6, 1.4, fade) }),
        L.emitter({ name = "NE_Cone", comment = "10 sparks flung forward.", material = "gen_streak", life = { 0.12, 0.22 }, count = 10, dur = 0.5,
          face = "velocity", camera = 30,
          spawn = { L.pos(90, 0, 110),
            "AddVelocity(VelocityMode = InCone, RandomnessMode = SimulationDefaults, ConeAngleMode = Degrees, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 500.0, Maximum = 1100.0), ConeAxis = (1.0, 0.0, 0.0), ConeAngle = 18.0);" },
          update = { "Drag(UseLinearDrag = true, Drag = 4.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(8.0, 60.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.tint(4.5, fade)) } }),
        L.emitter({ name = "NE_Smoke", comment = "3 puffs of smoke.", material = "gen_smoke", life = { 0.4, 0.6 }, count = 3, dur = 0.8,
          spawn = { L.pos(100, 0, 110), sphere("12.0"), "AddVelocity(VelocityMode = Linear, Velocity = (60.0, 0.0, 50.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 110.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.35, 0.33, 0.3, 0.45 * sin(Particles.NormalizedAge * 3.14159))") } }),
      },
    })
  end

  -- Ground slam (`a07e_slam`, and bigger for `b29t_strike_fall`): a crater stain, a fast shock ring, a second slower one,
  -- dust thrown out and rock chips, 0.6 s.
  local function slam(L, name, comment, k)
    local fade = L.FADE
    return L.system({
      name = name,
      comment = comment,
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-300 * k, -300 * k, 300 * k, 300 * k),
      emitters = {
        L.ground({ name = "NE_Crater", comment = "Crater stain.", material = "shade", life = 0.9, from = 220 * k, to = 250 * k, z = 2, sort = -1,
          color = L.rgb(0.03, 0.02, 0.0, "0.7 * " .. fade) }),
        L.ground({ name = "NE_Shock", comment = "Fast shock ring.", material = "gen_ring", life = 0.3, from = 60 * k, to = 420 * k, ease = "out", z = 4,
          color = L.tint(3.0, fade .. " * " .. fade) }),
        L.ground({ name = "NE_Shock2", comment = "Slower second ring.", material = "gen_ring", life = 0.5, at = 0.06, from = 40 * k, to = 300 * k,
          ease = "out", z = 5, color = L.tint(2.0, fade) }),
        L.glow({ name = "NE_Flash", comment = "Flash at the ground.", material = "gen_glow", life = 0.12, z = 20, from = 200 * k, to = 260 * k,
          color = L.tint(2.0, fade) }),
        L.emitter({ name = "NE_Dust", comment = "8 dust puffs thrown out low.", material = "gen_smoke", life = { 0.5, 0.8 }, count = 8, dur = 1.0,
          spawn = { L.pos(0, 0, 20), ring(L.num(50 * k)),
            ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(150 * k), L.num(300 * k)),
            SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(80.0, 170.0, Particles.NormalizedAge) * %s * %s };"):format(L.num(k), L.S),
            L.color("float4(0.42, 0.36, 0.28, 0.55 * sin(Particles.NormalizedAge * 3.14159))") } }),
        L.sparks({ name = "NE_Chips", comment = "16 chips.", count = 16, z = 20, radius = 30, speed = { 300, 650 }, up = 300, drag = 2.0,
          life = { 0.3, 0.5 }, size = { 8, 30 }, color = L.tint(4.0, fade) }),
      },
    })
  end
  E.slam = function(L) return slam(L, "NS_gen_slam", "Ground slam: crater, two shock rings, flash, dust, chips, 0.6 s.", 1.0) end
  -- Small: one of many blows falling in an area (b29t_strike_fall falls every 0.1 s; the big one cluttered the screen in game).
  E.slam_small = function(L) return slam(L, "NS_gen_slam_small", "Small ground slam (one of a rain of blows): crater, two shock rings, flash, dust, chips, 0.6 s.", 0.55) end

  -- Nova (`b08r_soul_shield_burst`, `c17w_break`): a sphere of light bursting outward from the body, a ring and motes, 0.5 s.
  E.nova = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_nova",
      comment = "Nova: dark core, bursting sphere of light, camera ring, ground ring, motes, 0.5 s.",
      props = { "Color Tint = (0.6, 0.35, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Dark core 180 cm.", material = "shade", life = 0.2, z = 90, camera = 45, from = 170, to = 190, sort = -1,
          color = L.rgb(0.02, 0.0, 0.04, "0.7 * " .. fade) }),
        L.glow({ name = "NE_Sphere", comment = "Sphere 120 -> 320 cm.", material = "gen_glow", life = 0.25, z = 90, camera = 45, from = 120, to = 320,
          color = L.tint(1.8, fade .. " * " .. fade) }),
        L.glow({ name = "NE_Rim", comment = "Rim ring 100 -> 340 cm.", material = "gen_ring", life = 0.3, z = 90, camera = 45, from = 100, to = 340,
          color = L.tint(2.8, fade) }),
        L.ground({ name = "NE_Ground", comment = "Ground ring 80 -> 320 cm.", material = "gen_ring", life = 0.4, from = 80, to = 320, ease = "out",
          color = L.tint(2.2, fade) }),
        L.sparks({ name = "NE_Motes", comment = "20 motes outward.", count = 20, z = 90, radius = 20, speed = { 250, 550 }, drag = 3.0, camera = 45,
          life = { 0.3, 0.5 }, size = { 8, 36 }, color = L.tint(4.5, fade) }),
      },
    })
  end

  -- Heal (`c17d_heal`; also fits the generic heal): a soft green column, plus-shaped glints and motes rising, ring at the
  -- feet, 0.9 s.
  E.heal = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_heal",
      comment = "Heal: ring at the feet, soft column, rising motes and glints, 0.9 s.",
      props = { "Color Tint = (0.3, 1.0, 0.4, 1.0)" },
      dur = 1.2,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 360.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Ring 80 -> 220 cm.", material = "gen_ring", life = 0.6, from = 80, to = 220, ease = "out", z = 4,
          color = L.tint(2.6, fade) }),
        L.emitter({ name = "NE_Column", comment = "Soft column 140 x 300 cm.", material = "gen_glow", life = 0.6, dur = 1.0, face = "velocity", camera = 25,
          spawn = { L.pos(0, 0, 140), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 1.0));" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(140.0 * (1.0 - 0.5 * Particles.NormalizedAge), 300.0) * %s };"):format(L.S),
            L.color(L.tint(2.0, PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "18 motes rising round the body.", count = 18, shape = "ring", radius = 55, z = 20, speed = { 10, 40 },
          up = 300, drag = 1.0, life = { 0.5, 0.9 }, size = { 12, 70 }, color = L.tint(5.5, fade) }),
        L.emitter({ name = "NE_Glints", comment = "6 star glints on the body.", material = "gen_star", life = { 0.3, 0.5 }, count = 6, dur = 1.0, camera = 30,
          spawn = { L.pos(0, 0, 100), sphere("55.0"), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 90.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 60.0 * %s * %s };"):format(PULSE, L.S),
            L.color(L.tint(3.5, "1.0")) } }),
      },
    })
  end

  -- Bullet (`b04t_bullet`): a small hot slug with a short bright streak behind it in the world, looping while it flies.
  E.bullet = function(L)
    return L.system({
      name = "NS_gen_bullet",
      comment = "Bullet flight: hot slug, streak trail in the world; loops while it flies.",
      props = { "Color Tint = (1.0, 0.7, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Slug", comment = "Slug glow 70 cm.", material = "gen_glow", life = 0.06, rate = 30, loop = "Infinite", z = 110, camera = 30,
          from = 70, to = 60, color = L.tint(3.0, "1.0") }),
        L.glow({ name = "NE_Core", comment = "White core 35 cm.", material = "gen_star", life = 0.05, rate = 30, loop = "Infinite", z = 110, camera = 30,
          from = 40, to = 30, spin = true, color = L.rgb(3.4, 3.0, 2.2, "1.0") }),
        L.glow({ name = "NE_Trail", comment = "Trail dots left behind, 60 a second.", material = "gen_glow", life = 0.12, rate = 60, loop = "Infinite",
          z = 110, from = 40, to = 10, world = true, color = L.tint(2.5, L.FADE) }),
      },
    })
  end

  -- Orbiting orbs (`a02w_orb_projectile` venom orb status): three glowing orbs circling the chest, looping.
  E.orb = function(L)
    local orbit = "(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.1888)"
    return L.system({
      name = "NS_gen_orb",
      comment = "Orbs: three glowing orbs circling the chest with a faint ring; loops.",
      props = { "Color Tint = (0.3, 1.0, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.5,
      bounds = "box(-150.0, -150.0, 40.0, 150.0, 150.0, 200.0)",
      emitters = {
        L.emitter({ name = "NE_Orbs", comment = "3 orbs per 1.5 s, each two thirds of a turn: in step they read as one ring of three.",
          material = "gen_glow", life = 1.5, count = 3, dur = 1.5, loop = "Infinite",
          spawn = { L.pos(0, 0, 120) },
          update = { ("Position Particles.Position = hlsl { float3(cos(%s) * 70.0, sin(%s) * 70.0, 120.0 + 10.0 * sin(%s)) * %s };"):format(orbit, orbit, orbit, L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 46.0 * %s };"):format(L.S), L.color(L.tint(3.0, "1.0")) } }),
        L.emitter({ name = "NE_Cores", comment = "The orbs' white cores.", material = "gen_star", life = 1.5, count = 3, dur = 1.5, loop = "Infinite",
          spawn = { L.pos(0, 0, 120) },
          update = { ("Position Particles.Position = hlsl { float3(cos(%s) * 70.0, sin(%s) * 70.0, 120.0 + 10.0 * sin(%s)) * %s };"):format(orbit, orbit, orbit, L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 24.0 * %s };"):format(L.S), L.color(L.rgb(2.6, 3.2, 2.4, "1.0")) } }),
      },
    })
  end

  -- Light from above (`a34t_godray` A34 急速冷卻 active): a tall pale column on the unit and motes drifting down, looping.
  E.godray = function(L)
    return L.system({
      name = "NS_gen_godray",
      comment = "Light from above: tall column, ground ring, motes drifting down; loops.",
      props = { "Color Tint = (0.5, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 600.0)",
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Column 130 x 560 cm, overlapping pulses.", material = "gen_glow", life = 1.0, rate = 2, dur = 1.0,
          loop = "Infinite", face = "velocity", camera = 20,
          spawn = { L.pos(0, 0, 280), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 1.0));" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(130.0, 560.0) * %s };"):format(L.S), L.color(L.tint(1.8, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 170 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 4, from = 160, to = 180,
          color = L.tint(2.0, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "8 motes a second drifting down.", rate = 8, loop = "Infinite", shape = "ring", radius = 50, z = 400,
          speed = { 5, 15 }, up = -260, drag = 0.2, life = { 1.0, 1.4 }, size = { 8, 30 }, color = L.tint(3.5, L.FADE) }),
      },
    })
  end

  -- Wind run (`a02t_windrun` A02 shadow meld): pale wind arcs swirling round the body and streaks trailing, looping.
  E.windrun = function(L)
    local swirl = "(Particles.MaterialRandom * 6.2832 + Particles.Age * 9.0)"
    return L.system({
      name = "NS_gen_windrun",
      comment = "Wind run: wind streaks swirling round the body, soft ground ring; loops.",
      props = { "Color Tint = (0.55, 1.0, 0.75, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 240.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Soft ring 170 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 4, from = 160,
          to = 180, color = L.tint(1.6, "0.7 * " .. PULSE) }),
        L.emitter({ name = "NE_Swirl", comment = "14 streaks a second swirling round the body, rising.", material = "gen_streak", life = 0.5, rate = 14,
          loop = "Infinite", dur = 1.0, face = "velocity",
          spawn = { L.pos(0, 0, 40), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 1.0));" },
          update = {
            ("Position Particles.Position = hlsl { float3(cos(%s) * 75.0, sin(%s) * 75.0, 30.0 + 140.0 * Particles.NormalizedAge) * %s };"):format(swirl, swirl, L.S),
            ("Vector3 Particles.Velocity = hlsl { float3(-sin(%s), cos(%s), 0.25) };"):format(swirl, swirl),
            ("Vector2 Particles.SpriteSize = hlsl { float2(20.0, 120.0) * %s };"):format(L.S), L.color(L.tint(4.5, PULSE)) } }),
      },
    })
  end

  -- ---------------------------------------------------------------------------------------------------------------------
  -- Batch 4: the roster's own cast cues, impacts and flights. One-shot cues are never looping systems (a cue with no
  -- bFxLoop keeps its component 10 s: CatalogCue), flights are (registry loop/face).

  -- A hero's own cast (`a02e_cast`, `a34r_cast`, `a34w_cast`, `c17e_cast`, `a07w_cast`, `a07d_cast`, `c15t_release`,
  -- `a34t_refresher`, `b08_blade_glow`): on top of the shared `cast`, a flash at the hands, a turning ring of light round
  -- the body and sparks thrown up, 0.5 s, in the hero's colour.
  E.spell_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_spell_cast",
      comment = "Hero cast: hand flash, turning ring round the body, sparks thrown up, 0.5 s.",
      props = { "Color Tint = (0.4, 0.7, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Hands", comment = "Flash 120 -> 170 cm ahead at the hands.", material = "gen_glow", life = 0.16, x = 45, z = 110, camera = 40,
          from = 120, to = 170, color = L.tint(2.2, fade) }),
        L.glow({ name = "NE_Star", comment = "Star 110 cm at the hands.", material = "gen_star", life = 0.12, x = 45, z = 110, camera = 40, from = 120,
          to = 60, spin = true, color = L.tint(3.5, fade) }),
        L.ground({ name = "NE_Band", comment = "Ring 150 -> 230 cm at the waist, turning.", material = "gen_ring", life = 0.4, z = 70, from = 150, to = 230,
          ease = "out", rot = "hlsl { Particles.MaterialRandom * 360.0 }", color = L.tint(3.0, fade .. " * " .. fade) }),
        L.sparks({ name = "NE_Up", comment = "14 sparks thrown up round the body.", count = 14, shape = "ring", radius = 45, z = 40, speed = { 60, 160 },
          up = 520, drag = 2.5, life = { 0.3, 0.45 }, size = { 9, 60 }, color = L.tint(5.0, fade) }),
      },
    })
  end

  -- Ice burst (`a34e_iceberg` A34 冰山之襲, on its target): ice shards bursting up out of the ground, frost ring, cold mist,
  -- 0.7 s.
  E.ice_burst = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_ice_burst",
      comment = "Ice burst: shards bursting up, flash, frost ring, cold mist, 0.7 s.",
      props = { "Color Tint = (0.45, 0.8, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 380.0)",
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Cold dark disc 220 cm.", material = "shade", life = 0.7, from = 200, to = 230, z = 2, sort = -1,
          color = L.rgb(0.0, 0.02, 0.06, "0.6 * " .. fade) }),
        L.emitter({ name = "NE_Shards", comment = "9 shards bursting up out of the ground round the target.", material = "gen_streak", life = { 0.35, 0.5 },
          count = 9, dur = 1.0, face = "velocity",
          spawn = { L.pos(0, 0, 10), ring("40.0"),
            "AddVelocity(VelocityMode = InCone, RandomnessMode = SimulationDefaults, ConeAngleMode = Degrees, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 500.0, Maximum = 900.0), ConeAxis = (0.0, 0.0, 1.0), ConeAngle = 25.0);" },
          update = { "Drag(UseLinearDrag = true, Drag = 6.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(34.0, 170.0) * (1.0 - 0.6 * Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.rgb(1.6, 2.6, 3.4, L.FADE)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 140 -> 230 cm.", material = "gen_glow", life = 0.15, z = 80, camera = 40, from = 140, to = 230,
          color = L.tint(2.0, fade) }),
        L.ground({ name = "NE_Ring", comment = "Frost ring 80 -> 280 cm.", material = "gen_ring", life = 0.45, from = 80, to = 280, ease = "out", z = 4,
          color = L.tint(3.0, fade) }),
        L.emitter({ name = "NE_Mist", comment = "5 cold mist puffs.", material = "gen_smoke", life = { 0.6, 0.9 }, count = 5, dur = 1.0,
          spawn = { L.pos(0, 0, 30), ring("60.0"), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 170.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.7, 0.85, 1.0, 0.45 * sin(Particles.NormalizedAge * 3.14159))") } }),
      },
    })
  end

  -- Strike from the sky (`c17r_flash` C17 天罰, `c17t_aurora`, `b29e_thunderclap`): a beam of light coming down on the
  -- spot, a flash, a ring and motes thrown out, 0.6 s.
  E.holy_strike = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_holy_strike",
      comment = "Strike from the sky: beam coming down, flash, ground ring, motes, 0.6 s.",
      props = { "Color Tint = (1.0, 0.75, 0.35, 1.0)" },
      dur = 0.9,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 700.0)",
      emitters = {
        L.emitter({ name = "NE_Beam", comment = "Beam 110 x 640 cm, narrowing.", material = "gen_glow", life = 0.35, dur = 0.9, face = "velocity", camera = 25,
          spawn = { L.pos(0, 0, 320), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -1.0));" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(110.0 * (1.0 - Particles.NormalizedAge), 640.0) * %s };"):format(L.S),
            L.color(L.tint(2.4, fade)) } }),
        L.emitter({ name = "NE_Core", comment = "White core 36 x 640 cm.", material = "gen_glow", life = 0.2, dur = 0.9, face = "velocity", camera = 25,
          spawn = { L.pos(0, 0, 320), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -1.0));" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(36.0 * (1.0 - Particles.NormalizedAge), 640.0) * %s };"):format(L.S),
            L.color(L.rgb(3.2, 3.0, 2.6, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Ground flash 180 -> 260 cm.", material = "gen_glow", life = 0.15, z = 20, from = 180, to = 260,
          color = L.tint(2.0, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 -> 320 cm.", material = "gen_ring", life = 0.45, from = 80, to = 320, ease = "out", z = 4,
          color = L.tint(3.0, fade) }),
        L.sparks({ name = "NE_Motes", comment = "16 motes thrown out.", count = 16, z = 30, radius = 20, speed = { 250, 500 }, up = 200, drag = 2.5,
          life = { 0.35, 0.55 }, size = { 9, 46 }, color = L.tint(4.5, fade) }),
      },
    })
  end

  -- Summon (`b01e_summon` B01 雜賀眾): a circle of light on the ground, a puff of smoke and sparks rising where the unit
  -- comes, 0.8 s.
  E.summon = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_summon",
      comment = "Summon: ground circle opening, inner ring, smoke puff, rising sparks, 0.8 s.",
      props = { "Color Tint = (1.0, 0.6, 0.2, 1.0)" },
      dur = 1.2,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 360.0)",
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Dark disc 230 cm.", material = "shade", life = 0.8, from = 220, to = 240, z = 2, sort = -1,
          color = L.rgb(0, 0, 0, "0.55 * " .. fade) }),
        L.ground({ name = "NE_Circle", comment = "Circle 120 -> 240 cm.", material = "gen_ring", life = 0.7, from = 120, to = 240, ease = "out", z = 4,
          color = L.tint(3.0, PULSE) }),
        L.ground({ name = "NE_Inner", comment = "Inner ring 60 -> 140 cm.", material = "gen_ring", life = 0.55, at = 0.1, from = 60, to = 140, ease = "out",
          z = 5, color = L.tint(3.5, fade) }),
        L.emitter({ name = "NE_Smoke", comment = "6 smoke puffs.", material = "gen_smoke", life = { 0.5, 0.8 }, count = 6, at = 0.15, dur = 1.2,
          spawn = { L.pos(0, 0, 40), sphere("50.0"), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 180.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.4, 0.38, 0.36, 0.55 * sin(Particles.NormalizedAge * 3.14159))") } }),
        L.sparks({ name = "NE_Rise", comment = "16 sparks rising.", count = 16, at = 0.1, shape = "ring", radius = 70, z = 10, speed = { 20, 60 }, up = 480,
          drag = 2.0, life = { 0.4, 0.6 }, size = { 9, 60 }, color = L.tint(5.0, fade) }),
      },
    })
  end

  -- Frost flight (`a34w_bolt`, `a34r_breath`, `c15w_frost_arrow`): an icy head with a white core and cold mist and
  -- glints left behind in the world, looping while it flies.
  E.frost_bolt = function(L)
    return L.system({
      name = "NS_gen_frost_bolt",
      comment = "Frost flight: icy head, white core, mist and glints trailing in the world; loops while it flies.",
      props = { "Color Tint = (0.45, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Head glow 140 cm.", material = "gen_glow", life = 0.08, rate = 30, loop = "Infinite", z = 100, camera = 30,
          from = 140, to = 120, color = L.tint(2.4, "1.0") }),
        L.glow({ name = "NE_Core", comment = "White core 70 cm.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 30,
          from = 80, to = 50, spin = true, color = L.rgb(2.6, 3.0, 3.4, "1.0") }),
        L.emitter({ name = "NE_Mist", comment = "Mist left behind, 30 a second.", material = "gen_glow", life = { 0.25, 0.4 }, rate = 30, loop = "Infinite",
          dur = 1.0, world = true,
          spawn = { L.pos(0, 0, 100), sphere("15.0") },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.tint(1.6, "0.7 * " .. L.FADE)) } }),
        L.sparks({ name = "NE_Glints", comment = "Glints left behind, 20 a second.", rate = 20, loop = "Infinite", world = true, z = 100, radius = 20,
          speed = { 30, 90 }, drag = 2.0, life = { 0.25, 0.45 }, size = { 6, 20 }, color = L.rgb(2.4, 3.0, 3.4, L.FADE) }),
      },
    })
  end

  -- Energy flight (`b08w_fang`, `b08d_fang`, `b08t_sky_fang`): a bright head and a glowing trail in the cue's colour,
  -- looping while it flies.
  E.energy_bolt = function(L)
    return L.system({
      name = "NS_gen_energy_bolt",
      comment = "Energy flight: bright head, white core, glowing trail and motes in the world; loops while it flies.",
      props = { "Color Tint = (0.3, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Head glow 130 cm.", material = "gen_glow", life = 0.08, rate = 30, loop = "Infinite", z = 100, camera = 30,
          from = 130, to = 110, color = L.tint(2.6, "1.0") }),
        L.glow({ name = "NE_Core", comment = "White core 60 cm.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 30,
          from = 70, to = 45, spin = true, color = L.rgb(3.0, 3.0, 3.2, "1.0") }),
        L.glow({ name = "NE_Trail", comment = "Trail left behind, 50 a second.", material = "gen_glow", life = 0.25, rate = 50, loop = "Infinite", z = 100,
          from = 80, to = 15, world = true, color = L.tint(2.2, L.FADE) }),
        L.sparks({ name = "NE_Motes", comment = "Motes left behind, 20 a second.", rate = 20, loop = "Infinite", world = true, z = 100, radius = 15,
          speed = { 30, 100 }, drag = 2.0, life = { 0.25, 0.4 }, size = { 6, 24 }, color = L.tint(4.5, L.FADE) }),
      },
    })
  end

  -- ---------------------------------------------------------------------------------------------------------------------
  -- Batch 5: built-in events (OmUnitActor / OmWorldBridgeActor play them when the row names an Effect).

  -- `fx_level_up`: the own hero gained a level. A gold column, rings rising up the body and stars, 1.2 s.
  E.level_up = function(L)
    local fade = L.FADE
    local function rise(name, at, from, to)
      return L.emitter({ name = name, comment = "Ring rising up the body.", material = "gen_ring", life = 0.7, count = 1, at = at, dur = 1.6, face = "ground",
        spawn = { L.pos(0, 0, 10), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 320.0));", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
          "Vector Particles.SpriteAlignment = (1.0, 0.0, 0.0);" },
        update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(from, to, L.S),
          L.color(L.tint(3.0, fade)) } })
    end
    return L.system({
      name = "NS_gen_level_up",
      comment = "Level up: ground ring, gold column, three rings rising up the body, stars and motes, 1.2 s.",
      props = { "Color Tint = (1.0, 0.78, 0.25, 1.0)" },
      dur = 1.6,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 500.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Ground ring 80 -> 300 cm.", material = "gen_ring", life = 0.7, from = 80, to = 300, ease = "out", z = 4,
          color = L.tint(3.2, fade) }),
        L.emitter({ name = "NE_Column", comment = "Column 150 x 420 cm.", material = "gen_glow", life = 0.9, dur = 1.6, face = "velocity", camera = 25,
          spawn = { L.pos(0, 0, 210), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 1.0));" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(150.0 * (1.0 - 0.6 * Particles.NormalizedAge), 420.0) * %s };"):format(L.S),
            L.color(L.tint(1.6, PULSE)) } }),
        rise("NE_Rise1", 0, "170.0", "110.0"),
        rise("NE_Rise2", 0.15, "150.0", "100.0"),
        rise("NE_Rise3", 0.3, "130.0", "90.0"),
        L.emitter({ name = "NE_Stars", comment = "8 stars round the body.", material = "gen_star", life = { 0.5, 0.8 }, count = 8, at = 0.1, dur = 1.6, camera = 30,
          spawn = { L.pos(0, 0, 110), sphere("70.0"), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 70.0 * %s * %s };"):format(PULSE, L.S), L.color(L.tint(4.0, "1.0")) } }),
        L.sparks({ name = "NE_Motes", comment = "20 motes rising.", count = 20, shape = "ring", radius = 70, z = 10, speed = { 10, 40 }, up = 420, drag = 1.2,
          life = { 0.6, 1.0 }, size = { 10, 60 }, color = L.tint(5.0, fade) }),
      },
    })
  end

  -- `fx_recall`: a hero recalling home, looping until the recall ends: a circle at the feet, an inner ring closing, a
  -- column of light and motes drawn up.
  E.recall = function(L)
    return L.system({
      name = "NS_gen_recall",
      comment = "Recall: ground circle and closing inner ring, column of light, motes drawn up; loops while recalling.",
      props = { "Color Tint = (0.25, 0.65, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 560.0)",
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Dark disc 220 cm.", material = "shade", life = 1.0, rate = 2, loop = "Infinite", z = 2, from = 220, to = 220,
          sort = -1, color = L.rgb(0.0, 0.0, 0.02, "0.45 * " .. PULSE) }),
        L.ground({ name = "NE_Circle", comment = "Circle 210 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 4, from = 200, to = 215,
          color = L.tint(2.6, PULSE) }),
        L.ground({ name = "NE_Inner", comment = "Inner ring closing 160 -> 60 cm.", material = "gen_ring", life = 0.8, rate = 1.5, loop = "Infinite", z = 5,
          from = 160, to = 60, color = L.tint(3.0, PULSE) }),
        L.emitter({ name = "NE_Column", comment = "Column 120 x 500 cm.", material = "gen_glow", life = 1.0, rate = 2, dur = 1.0, loop = "Infinite",
          face = "velocity", camera = 20,
          spawn = { L.pos(0, 0, 250), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 1.0));" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(120.0, 500.0) * %s };"):format(L.S), L.color(L.tint(1.4, "0.7 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "14 motes a second rising round the body.", rate = 14, loop = "Infinite", shape = "ring", radius = 100, z = 10,
          speed = { 5, 20 }, up = 380, drag = 0.8, life = { 0.6, 0.9 }, size = { 9, 50 }, color = L.tint(4.5, L.FADE) }),
      },
    })
  end

  -- `fx_silence`: a violet seal ring over the head with marks falling from it, looping.
  E.silence = function(L)
    return L.system({
      name = "NS_gen_silence",
      comment = "Silence: violet seal ring and dark disc over the head, marks falling; loops.",
      props = { "Color Tint = (0.65, 0.3, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, 60.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shade", comment = "Dark disc 120 cm over the head.", material = "shade", life = 0.5, rate = 4, loop = "Infinite", z = 175,
          from = 120, to = 120, sort = -1, color = L.rgb(0.02, 0.0, 0.04, "0.45 * " .. PULSE) }),
        L.ground({ name = "NE_Seal", comment = "Seal ring 110 cm over the head.", material = "gen_ring", life = 0.5, rate = 4, loop = "Infinite", z = 170,
          from = 115, to = 105, color = L.tint(3.0, PULSE) }),
        L.ground({ name = "NE_Inner", comment = "Inner ring 60 cm.", material = "gen_ring", life = 0.5, rate = 4, loop = "Infinite", z = 172,
          from = 55, to = 65, color = L.tint(2.4, PULSE) }),
        L.sparks({ name = "NE_Fall", comment = "6 marks a second falling from the seal.", rate = 6, loop = "Infinite", shape = "ring", radius = 50, z = 165,
          speed = { 5, 15 }, up = -200, drag = 0.5, life = { 0.4, 0.6 }, size = { 8, 40 }, color = L.tint(4.0, L.FADE) }),
      },
    })
  end

  -- ---------------------------------------------------------------------------------------------------------------------
  -- Batch 6: every projectile's flight (`fx_projectile`, OmNativeCombat::FlightCue moves the component from the shooter
  -- to the end point; Tint is the projectile's style colour). Small: ranged attacks fire every second.
  E.projectile = function(L)
    return L.system({
      name = "NS_gen_projectile",
      comment = "Projectile flight: head glow, white core, glowing trail and sparks left in the world; loops while it flies.",
      props = { "Color Tint = (1.0, 0.85, 0.45, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-600.0, -600.0, -50.0, 600.0, 600.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Head glow 90 cm.", material = "gen_glow", life = 0.06, rate = 40, loop = "Infinite", z = 110, camera = 30,
          from = 90, to = 80, color = L.tint(2.6, "1.0") }),
        L.glow({ name = "NE_Core", comment = "White core 35 cm.", material = "gen_star", life = 0.05, rate = 40, loop = "Infinite", z = 110, camera = 30,
          from = 40, to = 30, spin = true, color = L.rgb(2.0, 2.0, 1.9, "1.0") }),
        L.glow({ name = "NE_Trail", comment = "Trail left behind, 160 a second (unbroken at a tower shot's speed).", material = "gen_glow", life = 0.22, rate = 160, loop = "Infinite", z = 110,
          from = 55, to = 10, world = true, color = L.tint(1.8, L.FADE) }),
        L.sparks({ name = "NE_Sparks", comment = "Sparks left behind, 25 a second.", rate = 25, loop = "Infinite", world = true, z = 110, radius = 10,
          speed = { 20, 80 }, drag = 2.0, life = { 0.15, 0.3 }, size = { 5, 18 }, color = L.tint(4.0, L.FADE) }),
      },
    })
  end

  -- ---------------------------------------------------------------------------------------------------------------------
  -- Batch 8: a link between two units (c17w_chain, runtime_tether). The far end is User.To (a Position the runtime sets:
  -- OmUnitActor CatalogCue, SetVariablePosition "To"); particles are spawned in the world along the line from the
  -- system to it, jittered like an arc. One short pulse: a tether replays it every 0.5 s (OmRuntimeFacts).
  -- k widens and brightens the arc (NS_gen_chain_bolt, k 2.3: a lightning chain that reads from the game camera, b05w_arc).
  local function chain(L, name, k)
    local along = "Engine.Owner.Position + (User.To - Engine.Owner.Position) * %s + float3(%s, %s, %s) * User.Scale"
    local t = "Particles.MaterialRandom"
    local jitter = ("sin(Particles.MaterialRandom * 173.0) * %.1f"):format(22 * k)
    local jitter2 = ("cos(Particles.MaterialRandom * 241.0) * %.1f"):format(22 * k)
    local glow = k > 1 and 1.25 or 1
    local function line(name, comment, o)
      return L.emitter({ name = name, comment = comment, material = o.material, life = o.life, count = o.count, dur = 0.6, world = true,
        face = o.face, camera = o.camera, sort = o.sort,
        spawn = {
          ("Position Particles.Position = hlsl { %s };"):format(along:format(o.t or t, o.jx or jitter, o.jy or jitter2, o.z or "110.0")),
          o.spin and "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" or nil,
        },
        update = {
          ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (1.0 - Particles.NormalizedAge * 0.6) * User.Scale };"):format(o.w, o.h or o.w),
          L.color(o.color),
        } })
    end
    return L.system({
      name = name,
      comment = "Link between two units: a jittered arc of glows from the system to User.To, a bright core line and a flare at each end.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)", "Position To = (400.0, 0.0, 0.0)" },
      loop = "Once", dur = 0.6,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        line("NE_Shade", "Dark under-line: 50 soft shade sprites along the link, so the colour reads on the bright ground.", { material = "shade", life = 0.4 * glow, count = 50, w = 40 * k, sort = -1,
          jx = "0.0", jy = "0.0", color = L.rgb(0.0, 0.0, 0.0, "0.22 * " .. L.FADE) }),
        line("NE_Arc", "Arc: 100 glows along the line, jittered 22 cm (times k), 26 cm each (times k).", { material = "gen_glow", life = { 0.25 * glow, 0.4 * glow }, count = 100, w = 26 * k, color = L.tint(1.6 * glow, L.FADE) }),
        line("NE_Core", "Core: 100 small stars on the line itself.", { material = "gen_star", life = { 0.15 * glow, 0.3 * glow }, count = 100, w = 12 * k, spin = true,
          jx = "0.0", jy = "0.0", color = L.tint(2.4 * glow, L.FADE) }),
        line("NE_From", "Flare where the link starts.", { material = "gen_glow", life = 0.35 * glow, count = 1, w = 70 * k, t = "0.0", jx = "0.0", jy = "0.0",
          camera = 30, color = L.tint(2.6 * glow, L.FADE) }),
        line("NE_To", "Flare where the link ends.", { material = "gen_glow", life = 0.35 * glow, count = 1, w = 90 * k, t = "1.0", jx = "0.0", jy = "0.0",
          camera = 30, color = L.tint(2.8 * glow, L.FADE) }),
      },
    })
  end
  E.chain = function(L) return chain(L, "NS_gen_chain", 1) end
  E.chain_bolt = function(L) return chain(L, "NS_gen_chain_bolt", 2.3) end
end
