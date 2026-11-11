-- C17 阿市's own effects (docs/character_pipeline/packages/oichi/v3.lua): the princess of light and blessings.
-- Pale sakura pink and white light, falling petals. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. c17w_chain keeps NS_gen_chain (it draws to
-- the tether's far end), c17d_heal keeps the green heal.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SAKURA = { 2.4, 1.0, 1.5 }
  local WHITE = { 2.8, 2.4, 2.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  -- Petals: small pink ovals that tumble and drift down. o: name, comment, rate/count, at, dur, loop, z, shape, fall,
  -- life, size, alpha, world.
  local function petals(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_glow", life = o.life or { 0.9, 1.3 }, rate = o.rate, count = o.count, at = o.at,
      dur = o.dur, loop = o.loop, world = o.world, camera = 30,
      spawn = { L.pos(0, 0, o.z or 200), o.shape,
        ("AddVelocity(VelocityMode = Linear, RandomnessMode = SimulationDefaults, Velocity = (0.0, 0.0, %s));"):format(L.num(-(o.fall or 120))),
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
      update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 400.0 * (Particles.MaterialRandom - 0.5) };",
        SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (0.7 + 0.6 * frac(Particles.MaterialRandom * 9.1)) * %s };"):format(L.num(o.size or 22), L.num((o.size or 22) * 1.7), L.S),
        L.color(c(SAKURA, 1.2, (o.alpha or "0.9") .. " * " .. PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_root_glow` (W 光鍊罰則 root on the enemy). Bound in light: three rings of pale light at the ankles, knees
  -- and waist, turning, and a soft pink glow at the feet; loops.
  E.c17w_light_bind = function(L)
    local function band(name, z, size, a)
      return L.emitter({ name = name, comment = "Light band " .. size .. " cm at " .. z .. " cm, turning.", material = "gen_ring", life = 0.5, rate = 4, loop = "Infinite",
        face = "ground", spawn = { L.pos(0, 0, z), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(size), L.S), L.color(c(WHITE, 1.0, a .. " * " .. PULSE)) } })
    end
    return L.system({
      name = "NS_gen_c17w_light_bind",
      comment = "C17 W root: three pale light bands at ankle, knee and waist, pink glow at the feet; loops.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 220.0)",
      emitters = {
        L.ground({ name = "NE_Glow", comment = "Pink glow 170 cm at the feet.", material = "gen_glow", life = 0.6, rate = 3, loop = "Infinite", from = 160, to = 175, z = 3,
          color = L.rgb(SAKURA[1], SAKURA[2], SAKURA[3], "0.5 * " .. PULSE) }),
        band("NE_Ankle", 15, 130, "0.9"),
        band("NE_Knee", 55, 115, "0.75"),
        band("NE_Waist", 100, 100, "0.6"),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_guard_glow` (W 光鍊罰則 on an ally: less damage taken while the chain holds). A soft pink veil round the
  -- ally and petals circling down round him; loops.
  E.c17w_guard = function(L)
    return L.system({
      name = "NS_gen_c17w_guard",
      comment = "C17 W guard on an ally: soft pink veil, petals drifting down round him; loops.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Veil", comment = "Pink veil 240 cm.", material = "gen_shield", life = 0.8, rate = 2.5, loop = "Infinite", z = 100, camera = -20, from = 235, to = 250,
          color = L.rgb(SAKURA[1] * 0.6, SAKURA[2] * 0.6, SAKURA[3] * 0.6, "0.45 * " .. PULSE) }),
        petals(L, { name = "NE_Petals", comment = "6 petals a second drifting down round him.", rate = 6, loop = "Infinite", z = 230, shape = ring(L, 80), fall = 140 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_break` (the chain of light breaking on the target: the damage lands). Light shatters: a white-pink flash,
  -- shards of light flung out, a burst of petals and a floor ring; 0.5 s.
  E.c17w_break = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c17w_break",
      comment = "C17 W chain break: white-pink flash, light shards flung out, petal burst, floor ring, 0.5 s.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      dur = 1.2,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "White-pink flash 240 cm.", material = "gen_glow", life = 0.16, z = 100, camera = 40, from = 200, to = 280, color = c(WHITE, 1.0, fade) }),
        L.glow({ name = "NE_Star", comment = "Star 220 cm.", material = "gen_star", life = 0.14, z = 100, camera = 45, from = 240, to = 120, spin = true, color = c(WHITE, 1.2, fade) }),
        L.sparks({ name = "NE_Shards", comment = "16 shards of light.", count = 16, z = 100, radius = 10, speed = { 400, 800 }, drag = 4.0, life = { 0.18, 0.3 }, size = { 8, 46 },
          color = c(SAKURA, 1.8, fade), camera = 40 }),
        L.ground({ name = "NE_Ring", comment = "Floor ring 80 -> 300 cm.", material = "gen_ring", life = 0.3, from = 80, to = 300, ease = "out", z = 4, color = c(SAKURA, 1.2, fade) }),
        petals(L, { name = "NE_Petals", comment = "14 petals thrown out and drifting down.", count = 14, dur = 1.2, z = 120,
          shape = "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 90.0);", fall = 90 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17e_blessing_glow` (E 祈勝光輝 status: armour, damage and regeneration). Blessed: warm pink-gold motes rising,
  -- a petal now and then and a soft ring at the feet; loops.
  E.c17e_blessing = function(L)
    return L.system({
      name = "NS_gen_c17e_blessing",
      comment = "C17 E blessing status: warm pink-gold motes rising, a few petals, soft floor ring; loops.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Soft ring 180 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 170, to = 185, z = 4,
          color = L.rgb(2.4, 1.4, 1.2, "0.5 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "8 pink-gold motes a second rising.", rate = 8, loop = "Infinite", shape = "ring", radius = 55, z = 20, speed = { 5, 20 }, up = 180,
          drag = 0.8, life = { 0.6, 0.9 }, size = { 6, 22 }, color = L.rgb(3.0, 1.8, 1.6, PULSE), camera = 25 }),
        petals(L, { name = "NE_Petals", comment = "2 petals a second.", rate = 2, loop = "Infinite", z = 220, shape = ring(L, 70), fall = 120, alpha = "0.7" }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17e_cast` (E 祈勝光輝 landing on its target, anywhere on the map). A column of pink light comes down on him,
  -- petals swirl, and a ring of light opens on the floor; 0.8 s.
  E.c17e_bless_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c17e_bless_cast",
      comment = "C17 E blessing lands: pink light column coming down, petals swirling, floor ring opening, 0.8 s.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      dur = 1.4,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 620.0)",
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Pink column 140 x 600 cm.", material = "gen_glow", life = 0.6, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 300) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(lerp(160.0, 60.0, Particles.NormalizedAge), 600.0) * %s };"):format(L.S),
            L.color(c(SAKURA, 1.0, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring of light 100 -> 280 cm.", material = "gen_ring", life = 0.5, from = 100, to = 280, ease = "out", z = 4, color = c(WHITE, 0.9, fade) }),
        petals(L, { name = "NE_Petals", comment = "16 petals swirling down.", count = 16, dur = 1.4, z = 320, shape = ring(L, 90), fall = 260, life = { 0.8, 1.2 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17r_flash` (Q 神助一擊, at the target point: a blinding flash on every enemy within 200). A white star bursting,
  -- rays, a ring of light out to the real 200 edge and petals blown out; 0.6 s.
  E.c17r_flash = function(L)
    local fade = L.FADE
    local edge = radius(200) * 2 -- 513 hero-cm across
    return L.system({
      name = "NS_gen_c17r_flash",
      comment = "C17 Q blinding flash: white star, rays, ring of light to the 200 edge, petals blown out, 0.6 s.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 400.0)"):format(-edge / 2 - 100, -edge / 2 - 100, edge / 2 + 100, edge / 2 + 100),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Blinding flash 460 cm.", material = "gen_glow", life = 0.18, z = 110, camera = 40, from = 380, to = 480, color = c(WHITE, 1.1, fade) }),
        L.glow({ name = "NE_Star", comment = "White star 400 cm.", material = "gen_star", life = 0.16, z = 110, camera = 50, from = 420, to = 180, spin = true, color = c(WHITE, 1.3, fade) }),
        L.ground({ name = "NE_Edge", comment = "Ring of light to the 200 edge.", material = "gen_shock", life = 0.3, from = 100, to = edge, ease = "out", z = 4, color = c(SAKURA, 1.3, fade) }),
        L.ground({ name = "NE_Glow", comment = "Pink glow over the area.", material = "gen_glow", life = 0.4, from = edge * 0.8, to = edge, z = 3, color = c(SAKURA, 0.8, PULSE) }),
        L.sparks({ name = "NE_Rays", comment = "14 rays of light.", count = 14, z = 110, radius = 10, speed = { 600, 1100 }, drag = 5.0, life = { 0.14, 0.24 }, size = { 10, 90 },
          color = c(WHITE, 1.4, fade), camera = 40 }),
        petals(L, { name = "NE_Petals", comment = "18 petals blown out.", count = 18, dur = 1.2, z = 110,
          shape = "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 160.0);", fall = 80 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17t_aurora` (R 極光守護, at the target point: enemies within 800 take damage, allies heal). An aurora falls on
  -- the area: soft curtains of green, pink and white light standing round the real 800 edge, a glow over the whole
  -- floor, a ring of light to the edge, motes rising and petals drifting all over; 2.0 s.
  E.c17t_aurora = function(L)
    local fade = L.FADE
    local r = radius(800) -- 1026 hero-cm
    local edge = r * 2
    local function hold(a) return ("saturate(4.0 * Particles.NormalizedAge) * saturate(2.5 * (1.0 - Particles.NormalizedAge)) * %s"):format(a) end
    local function curtain(name, comment, col, count, at)
      return L.emitter({ name = name, comment = comment, material = "gen_glow", life = { 1.2, 1.6 }, count = count, at = at, dur = 2.2, camera = 10,
        spawn = { L.pos(0, 0, 260), ring(L, r * 0.85) },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(220.0, 520.0) * (0.8 + 0.4 * frac(Particles.MaterialRandom * 5.3)) * %s };"):format(L.S),
          L.color(c(col, 1.1, hold("0.8"))) } })
    end
    return L.system({
      name = "NS_gen_c17t_aurora",
      comment = "C17 R aurora: green, pink and white curtains round the 800 edge, floor glow, ring of light, motes, petals, 2.0 s.",
      props = { "Color Tint = (0.6, 1.0, 0.85, 1.0)" },
      dur = 2.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 700.0)"):format(-r - 200, -r - 200, r + 200, r + 200),
      emitters = {
        L.ground({ name = "NE_Glow", comment = "Soft glow over the whole floor.", material = "gen_glow", life = 1.8, from = edge * 0.85, to = edge, z = 3,
          color = L.rgb(0.8, 1.6, 1.3, hold("0.45")) }),
        L.ground({ name = "NE_Ring", comment = "Ring of light 300 cm -> the 800 edge.", material = "gen_shock", life = 0.5, from = 300, to = edge, ease = "out", z = 5, color = c(WHITE, 1.0, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held.", material = "gen_ring", life = 1.7, at = 0.2, from = edge * 0.96, to = edge, z = 6, color = L.rgb(1.2, 2.2, 1.8, hold("0.8")) }),
        curtain("NE_CurtainGreen", "10 green curtains of light round the edge.", { 0.6, 2.2, 1.4 }, 10, 0.0),
        curtain("NE_CurtainPink", "8 pink curtains.", SAKURA, 8, 0.15),
        curtain("NE_CurtainWhite", "6 white curtains.", WHITE, 6, 0.3),
        L.emitter({ name = "NE_Motes", comment = "40 motes of light rising all over the area.", material = "gen_glow", life = { 0.9, 1.4 }, count = 40, at = 0.1, dur = 2.4, camera = 20,
          spawn = { L.pos(0, 0, 30), disc(L, r * 0.85), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 220.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 26.0 * %s };"):format(L.S), L.color(L.rgb(1.6, 3.0, 2.4, PULSE)) } }),
        petals(L, { name = "NE_Petals", comment = "30 petals drifting down over the area.", count = 30, dur = 2.4, z = 380, shape = disc(L, r * 0.8), fall = 200, life = { 1.4, 1.9 } }),
      },
    })
  end
end
