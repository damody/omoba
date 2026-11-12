-- B16 望月千代女's own effects (docs/character_pipeline/packages/mochizuki_chiyome/v3.lua): the kunoichi and her
-- ninja hound: a flying raid, falling bamboo leaves, swift thunder, the hound and the beast-spirit union. Moon violet
-- for the hound and the raid, bamboo green for the leaves, thunder blue for the swift thunder. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The leaves'
-- stun and the hound's root keep the shared looks.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local MOON = { 1.7, 1.0, 2.6 }
  local SILVER = { 2.2, 2.2, 2.7 }
  local BAMBOO = { 1.0, 2.6, 0.9 }
  local THUNDER = { 1.0, 1.3, 2.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b16w_spin_ring` (W 飛襲令 attack bonus on her and the hound). Lean: a moon-violet ring turning at the feet;
  -- loops.
  E.b16w_raid = function(L)
    return L.system({
      name = "NS_gen_b16w_raid",
      comment = "B16 W flying raid bonus: moon-violet swirl turning at the feet; loops, lean.",
      props = { "Color Tint = (0.75, 0.45, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 60.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Swirl 130 cm.", material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 300.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 130.0 * %s };"):format(L.S), L.color(c(MOON, 0.7, "0.7 * " .. PULSE)) } }),
      },
    })
  end

  -- `b16w_blink` (the hound leaps beside the target) and `b16f_blink` (the swap). A puff of violet smoke, a silver
  -- flash and a few petals; 0.5 s.
  E.b16w_blink = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b16w_blink",
      comment = "B16 hound leap / swap: violet smoke puff, silver flash, petals, 0.5 s.",
      props = { "Color Tint = (0.75, 0.45, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Silver flash 130 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 40, from = 100, to = 140, color = c(SILVER, 0.6, fade) }),
        L.sparks({ name = "NE_Smoke", comment = "8 smoke puffs.", count = 8, z = 60, radius = 30, speed = { 80, 160 }, up = 60, drag = 2.0, life = { 0.35, 0.5 }, size = { 30, 60 },
          material = "gen_smoke", color = c(MOON, 0.6, fade), camera = 20 }),
        L.sparks({ name = "NE_Petals", comment = "6 petals.", count = 6, z = 90, radius = 15, speed = { 150, 280 }, up = 80, drag = 2.0, life = { 0.3, 0.45 }, size = { 8, 20 },
          material = "gen_star", color = c(MOON, 1.2, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b16e_leaves` (E 落葉散華 round her, radius 500). Spinning bamboo leaves: green blades thrown out spinning, a ring
  -- to the 500 edge and a green flash; 0.7 s.
  E.b16e_leaves = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b16e_leaves",
      comment = "B16 E falling leaves: green blades thrown out spinning, ring to the 500 edge, green flash, 0.7 s.",
      props = { "Color Tint = (0.35, 1.0, 0.3, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Green flash 180 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 140, to = 190, color = c(BAMBOO, 0.6, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.35, from = 80, to = edge, ease = "out", z = 5, color = c(BAMBOO, 0.7, fade) }),
        L.emitter({ name = "NE_Blades", comment = "20 leaf blades thrown out to the edge, spinning.", material = "gen_crescent", life = { 0.4, 0.55 }, count = 20, dur = 0.9, camera = 25,
          spawn = { L.pos(0, 0, 90), ring(L, 40), ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(r * 1.8), L.num(r * 2.4)) },
          update = { "Drag(UseLinearDrag = true, Drag = 1.5, IgnoreMass = true);", SOLVE, "float Particles.SpriteRotation = hlsl { float(Particles.UniqueID) * 77.0 + Particles.Age * 900.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 40.0 * %s };"):format(L.S), L.color(c(BAMBOO, 1.1, fade)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b16r_lightning_ring` (R 迅雷 learned or raised, at her). A blue thunder flash and a crackling ring; 0.5 s.
  E.b16r_thunder = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b16r_thunder",
      comment = "B16 R swift thunder: blue thunder flash, crackling ring, sparks, 0.5 s.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 150 cm.", material = "gen_glow", life = 0.16, z = 100, camera = 40, from = 120, to = 160, color = c(THUNDER, 0.8, fade) }),
        L.glow({ name = "NE_Bolt", comment = "Bolt 160 cm.", material = "gen_bolt", life = 0.14, z = 110, camera = 45, from = 150, to = 170, spin = true, color = c(THUNDER, 1.2, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 220 cm.", material = "gen_shock", life = 0.3, from = 50, to = 220, ease = "out", z = 4, color = c(THUNDER, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b16d_aura` (the ninja hound's body, permanent). Very lean: a faint moon-violet ring at its feet; loops.
  E.b16d_hound = function(L)
    return L.system({
      name = "NS_gen_b16d_hound",
      comment = "B16 D ninja hound: faint moon-violet ring at its feet; loops, very lean.",
      props = { "Color Tint = (0.75, 0.45, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 60.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Ring 110 cm.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = 105, to = 115, z = 4, color = c(MOON, 0.6, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- `b16t_aura` (T 獸靈同化 union on the hound, with her nearby). Beast-spirit flames: violet-silver flames rising round
  -- it and spirit motes; loops.
  E.b16t_union = function(L)
    return L.system({
      name = "NS_gen_b16t_union",
      comment = "B16 T beast-spirit union: violet-silver flames rising round it, spirit motes; loops.",
      props = { "Color Tint = (0.75, 0.45, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "8 spirit flame tongues a second.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 8, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 15), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 150.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(75.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("lerp(" .. c(SILVER, 0.7, PULSE) .. ", " .. c(MOON, 0.9, PULSE) .. ", Particles.NormalizedAge)") } }),
        L.sparks({ name = "NE_Motes", comment = "5 motes a second.", rate = 5, loop = "Infinite", z = 80, radius = 45, speed = { 10, 30 }, up = 120, drag = 1.0, life = { 0.4, 0.6 },
          size = { 5, 18 }, color = c(MOON, 1.2, L.FADE), camera = 25 }),
      },
    })
  end
end
