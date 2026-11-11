-- A03 石川數正's own effects (docs/character_pipeline/packages/ishikawa_kazumasa/v3.lua): a master of 蠱 (gu
-- insects) and a spider form. Sickly yellow-green glow for the venom, dark violet haze, and dark specks for the
-- insects themselves (alpha-blended so they read as bugs, not light). Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. generic_lifesteal stays shared.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local VENOM = { 1.4, 2.4, 0.3 }
  local VIOLET = { 1.4, 0.4, 2.2 }
  local BUG = "float4(0.05, 0.03, 0.06, %s)"
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  local function box(L, x, y, z)
    return ("ShapeLocation(ShapePrimitive = Box/Plane, ApplyToParticlePosition = Apply, BoxSize = (%s, %s, %s));"):format(L.num(x), L.num(y), L.num(z))
  end
  -- Insects: dark specks darting about at random (a fresh random velocity each, a little drag), o: name, comment,
  -- rate/count, loop, z, shape (spawn line), speed, size, world, life.
  local function bugs(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "shade", life = o.life or { 0.3, 0.5 }, rate = o.rate, count = o.count, loop = o.loop, dur = o.dur,
      world = o.world, camera = 20, sort = 1,
      spawn = { L.pos(o.x or 0, 0, o.z or 100), o.shape,
        ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(o.speed * 0.5), L.num(o.speed)) },
      update = { "Drag(UseLinearDrag = true, Drag = 1.5, IgnoreMass = true);", SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(o.size or 16), L.S),
        L.color(BUG:format("0.9 * saturate(5.0 * " .. L.FADE .. ")")) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a03w_projectile` (Q 計步蠱: the homing gu). A glowing yellow-green gu at the head, a violet haze about it and a
  -- few insects buzzing round it; loops while it flies.
  E.a03w_gu = function(L)
    return L.system({
      name = "NS_gen_a03w_gu",
      comment = "A03 Q homing gu: yellow-green glowing head, violet haze, insects buzzing round it, green trail; loops.",
      props = { "Color Tint = (0.6, 1.0, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Yellow-green head 60 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 35, from = 60, to = 50,
          color = c(VENOM, 1.0, "1.0") }),
        L.glow({ name = "NE_Haze", comment = "Violet haze 130 cm.", material = "gen_glow", life = 0.08, rate = 20, loop = "Infinite", z = 100, camera = 25, from = 130, to = 110,
          color = c(VIOLET, 0.5, "0.7") }),
        bugs(L, { name = "NE_Bugs", comment = "25 insects a second buzzing round it.", rate = 25, loop = "Infinite", z = 100, shape = sphere(L, 30), speed = 120, life = { 0.2, 0.35 } }),
        L.sparks({ name = "NE_Trail", comment = "20 green motes a second left behind.", rate = 20, loop = "Infinite", world = true, z = 100, radius = 15, speed = { 5, 20 }, up = 20,
          drag = 1.0, life = { 0.25, 0.4 }, size = { 6, 20 }, color = c(VENOM, 1.3, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a03w_poison_viper` (計步蠱 infesting an enemy, 10 s). Gu crawling on him: insects swarming round his body, a
  -- sickly green glow at his chest and a violet stain at his feet; loops.
  E.a03w_infest = function(L)
    return L.system({
      name = "NS_gen_a03w_infest",
      comment = "A03 Q gu infesting: insects swarming round his body, green glow at the chest, violet stain at the feet; loops.",
      props = { "Color Tint = (0.6, 1.0, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Green glow 70 cm at the chest.", material = "gen_glow", life = 0.5, rate = 4, loop = "Infinite", z = 100, camera = 35, from = 65, to = 75,
          color = c(VENOM, 0.7, "0.6 * " .. PULSE) }),
        bugs(L, { name = "NE_Bugs", comment = "18 insects a second swarming round him.", rate = 24, loop = "Infinite", z = 90, shape = sphere(L, 55), speed = 90 }),
        L.ground({ name = "NE_Stain", comment = "Violet stain 130 cm.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", from = 135, to = 150, z = 3,
          color = c(VIOLET, 0.8, "0.8 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a03w_tick_sound` (each tick of the gu's damage). A small sting: a green puff and a few insects darting out;
  -- 0.4 s.
  E.a03w_sting = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a03w_sting",
      comment = "A03 Q gu tick: small green puff at the chest, a few insects darting out, 0.4 s.",
      props = { "Color Tint = (0.6, 1.0, 0.2, 1.0)" },
      dur = 0.7,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Puff", comment = "Green puff 80 cm.", material = "gen_glow", life = 0.2, z = 100, camera = 35, from = 50, to = 90, color = c(VENOM, 0.9, fade) }),
        bugs(L, { name = "NE_Bugs", comment = "8 insects darting out.", count = 8, dur = 0.7, z = 100, shape = sphere(L, 15), speed = 260, life = { 0.25, 0.4 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a03e_spider_model` (W 蜘蛛化型 on: the spider form). A shadow of the spider on him: a violet haze off his
  -- skinned body (sampled from the mesh) and a pale web under his feet; loops, light.
  E.a03e_spider = function(L)
    return L.system({
      name = "NS_gen_a03e_spider",
      comment = "A03 W spider form: violet haze off his skinned body, pale web under the feet; loops, light.",
      props = { "Color Tint = (0.7, 0.4, 1.0, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Haze", comment = "10 violet haze wisps a second off his body.", material = "gen_smoke", life = { 0.5, 0.8 }, rate = 10, loop = "Infinite", gpu = true,
          camera = 15, sort = -1,
          spawn = { L.ON_BODY, SPIN, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 50.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 90.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.16, 0.06, 0.22, 0.45 * " .. PULSE .. ")") } }),
        L.emitter({ name = "NE_Web", comment = "Pale web 220 cm under him.", material = "gen_crack", life = 1.0, rate = 2, loop = "Infinite", face = "ground",
          spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 220.0 * %s };"):format(L.S), L.color(c({ 1.6, 1.4, 1.9 }, 0.6, "0.35 * " .. PULSE)) } }),
      },
    })
  end

  -- The change of form: dark violet smoke bursting round him, a pale web ring flashing out, insects scattering;
  -- `big` for into the spider, smaller back out of it.
  local function change(L, name, comment, big)
    local fade = L.FADE
    local k = big and 1.0 or 0.7
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (0.7, 0.4, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Smoke", comment = "Dark violet smoke bursting round him.", material = "gen_smoke", life = { 0.5, 0.7 }, count = big and 12 or 8, dur = 1.0, sort = -1,
          spawn = { L.pos(0, 0, 80), sphere(L, 40),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 150.0, Maximum = 300.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(90 * k), L.num(190 * k), L.S),
            L.color("float4(0.14, 0.05, 0.2, 0.7 * " .. PULSE .. ")") } }),
        L.emitter({ name = "NE_Web", comment = "Pale web flashing out.", material = "gen_crack", life = 0.45, count = 1, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(120 * k), L.num(300 * k), L.S),
            L.color(c({ 1.6, 1.4, 1.9 }, 0.8, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Violet flash.", material = "gen_glow", life = 0.15, z = 100, camera = 35, from = 140 * k, to = 200 * k, color = c(VIOLET, 0.7, fade) }),
        bugs(L, { name = "NE_Bugs", comment = "Insects scattering.", count = big and 20 or 12, dur = 1.0, z = 90, shape = sphere(L, 30), speed = 320, life = { 0.35, 0.55 } }),
      },
    })
  end
  E.a03e_to_spider = function(L) return change(L, "NS_gen_a03e_to_spider", "A03 W into the spider: violet smoke burst, web ring, insects scattering, 0.7 s.", true) end
  E.a03e_from_spider = function(L) return change(L, "NS_gen_a03e_from_spider", "A03 W back out of the spider: smaller violet smoke burst, web ring, insects, 0.6 s.", false) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a03r_poison_viper` (E 蠱惑術: his attacks poison, 4 s; many units carry it). Poisoned: green bubbles off him and
  -- a faint green stain at the feet; loops, light.
  E.a03r_venom = function(L)
    return L.system({
      name = "NS_gen_a03r_venom",
      comment = "A03 E poison: green bubbles off him, faint green stain at the feet; loops, light.",
      props = { "Color Tint = (0.6, 1.0, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Bubbles", comment = "5 green bubbles a second.", material = "gen_ring", life = { 0.4, 0.6 }, rate = 5, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 60), sphere(L, 40), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 110.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(10.0, 28.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(VENOM, 1.2, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Stain", comment = "Faint green stain 120 cm.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", from = 120, to = 135, z = 3,
          color = c(VENOM, 0.7, "0.65 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a03t_swarm` (R 蟲嗜群列: the swarm rolling forward, radius 300 widening to 400). A wide cloud of insects the
  -- width of the start radius, a violet haze through it and green glints; loops while it flies.
  E.a03t_swarm = function(L)
    local w = radius(300)
    return L.system({
      name = "NS_gen_a03t_swarm",
      comment = "A03 R insect swarm: wide cloud of insects 300 radius across, violet haze, green glints; loops.",
      props = { "Color Tint = (0.7, 0.5, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -50.0, %s, %s, 360.0)"):format(-w - 300, -w - 100, w + 300, w + 100),
      emitters = {
        bugs(L, { name = "NE_Bugs", comment = "160 insects a second across the swarm.", rate = 280, loop = "Infinite", z = 90, shape = box(L, 240, w * 1.6, 140), speed = 180,
          size = 30, life = { 0.25, 0.4 } }),
        L.emitter({ name = "NE_Haze", comment = "14 violet haze puffs a second through it.", material = "gen_smoke", life = { 0.35, 0.5 }, rate = 14, loop = "Infinite", camera = 10, sort = -1,
          spawn = { L.pos(0, 0, 80), box(L, 200, w * 1.4, 60), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(200.0, 320.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.18, 0.07, 0.25, 0.6 * " .. PULSE .. ")") } }),
        L.emitter({ name = "NE_Glints", comment = "20 green glints a second.", material = "gen_glow", life = { 0.15, 0.25 }, rate = 20, loop = "Infinite", camera = 25,
          spawn = { L.pos(0, 0, 90), box(L, 200, w * 1.4, 100) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 45.0 * %s };"):format(L.S), L.color(c(VENOM, 1.4, PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a03t_swarm_hit_sound` (the swarm passing through an enemy). Devoured: insects swarming over him a moment, a
  -- green burst and a violet stain; 0.6 s.
  E.a03t_devour = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a03t_devour",
      comment = "A03 R swarm hit: insects swarming over him, green burst, violet stain, 0.6 s.",
      props = { "Color Tint = (0.7, 0.5, 1.0, 1.0)" },
      dur = 0.9,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        bugs(L, { name = "NE_Bugs", comment = "30 insects over him.", count = 30, dur = 0.9, z = 90, shape = sphere(L, 55), speed = 110, life = { 0.4, 0.6 } }),
        L.glow({ name = "NE_Burst", comment = "Green burst 130 cm.", material = "gen_glow", life = 0.2, z = 100, camera = 35, from = 90, to = 150, color = c(VENOM, 0.9, fade) }),
        L.ground({ name = "NE_Stain", comment = "Violet stain 160 cm.", material = "gen_glow", life = 0.5, from = 120, to = 170, z = 3, color = c(VIOLET, 0.5, PULSE) }),
      },
    })
  end
end
