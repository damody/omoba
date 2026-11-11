-- A02 稻姬's own effects (docs/character_pipeline/packages/inahime/v3.lua): an archer of scorpion venom and wind.
-- Toxic green, bubbles and drips for the venom; pale green-white wind streaks for her blessings; a green-shadowed
-- body for the shadow meld. Same units and rules as effects.lua (hero centimetres, User.Scale). a02w_poison_number
-- keeps NS_gen_a02w_poison_number, already hers.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local VENOM = { 0.6, 2.4, 0.25 }
  local WIND = { 1.6, 2.8, 2.0 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  -- Wind streaks circling round her: velocity-aligned streaks given a tangential push so they curve round.
  local function wind(L, name, comment, rate, r, z, up, a)
    return L.emitter({ name = name, comment = comment, material = "gen_streak", life = { 0.3, 0.45 }, rate = rate, loop = "Infinite", face = "velocity", camera = 20,
      spawn = { L.pos(0, 0, z), ring(L, r),
        ("AddVelocity(VelocityMode = Linear, Velocity = hlsl { (normalize(float3(-Particles.Position.y, Particles.Position.x, 0.001)) * 260.0 + float3(0.0, 0.0, %s)) * %s });"):format(L.num(up), L.S) },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(16.0, 120.0) * (1.0 - 0.5 * Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(WIND, 1.6, a .. " * " .. L.FADE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02w_orb_projectile` (Q 蠍毒箭 toggled on: her arrows carry venom). Venom on the bow: a green glow at her
  -- hands, drops of venom dripping and a thin green wisp; loops, quiet.
  E.a02w_venom_bow = function(L)
    return L.system({
      name = "NS_gen_a02w_venom_bow",
      comment = "A02 Q venom toggled on: green glow at her hands, venom drips, thin green wisp; loops.",
      props = { "Color Tint = (0.3, 1.0, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Green glow 55 cm at her hands.", material = "gen_glow", life = 0.4, rate = 5, loop = "Infinite", x = 35, z = 110, camera = 40,
          from = 50, to = 60, color = c(VENOM, 0.9, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Drips", comment = "5 venom drops a second dripping.", rate = 5, loop = "Infinite", z = 105, radius = 10, speed = { 5, 15 }, up = -260, drag = 0.2,
          life = { 0.3, 0.45 }, size = { 6, 20 }, color = c(VENOM, 1.4, L.FADE), camera = 40 }),
        L.sparks({ name = "NE_Wisp", comment = "3 green wisps a second rising.", rate = 3, loop = "Infinite", z = 115, radius = 12, speed = { 5, 15 }, up = 120, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 6, 36 }, color = c(VENOM, 1.0, "0.7 * " .. L.FADE), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02w_poison_glow` (the venom's slow and poison on the struck unit). Poisoned: a toxic green pool at the feet,
  -- bubbles rising and popping, and green wisps; loops.
  E.a02w_venom = function(L)
    return L.system({
      name = "NS_gen_a02w_venom",
      comment = "A02 venom status: toxic green pool at the feet, bubbles rising, green wisps; loops.",
      props = { "Color Tint = (0.25, 1.0, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 280.0)",
      emitters = {
        L.ground({ name = "NE_Pool", comment = "Toxic pool 160 cm.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", from = 150, to = 165, z = 3,
          color = c(VENOM, 0.6, "0.6 * " .. PULSE) }),
        L.emitter({ name = "NE_Bubbles", comment = "8 bubbles a second rising off him.", material = "gen_ring", life = { 0.4, 0.6 }, rate = 8, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 50), sphere(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(12.0, 34.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(VENOM, 1.3, "0.9 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Wisps", comment = "4 green wisps a second.", rate = 4, loop = "Infinite", z = 70, radius = 40, speed = { 5, 20 }, up = 160, drag = 1.0,
          life = { 0.4, 0.7 }, size = { 6, 40 }, color = c(VENOM, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02e_cast` (W 風之祈, at her: healed and quickened). A prayer to the wind: a pale green swirl round her, a gust
  -- ring on the floor and wind streaks lifting; 0.7 s.
  E.a02e_wind_prayer = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a02e_wind_prayer",
      comment = "A02 W wind prayer: pale green swirl round her, gust ring, wind streaks lifting, 0.7 s.",
      props = { "Color Tint = (0.3, 1.0, 0.45, 1.0)" },
      dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 340.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Swirl 260 cm round her, turning.", material = "gen_swirl", life = 0.6, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 20) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 360.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(160.0, 280.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(WIND, 0.8, PULSE)) } }),
        L.ground({ name = "NE_Gust", comment = "Gust ring 100 -> 300 cm.", material = "gen_shock", life = 0.35, from = 100, to = 300, ease = "out", z = 4, color = c(WIND, 0.7, fade) }),
        L.sparks({ name = "NE_Lift", comment = "14 wind streaks lifting.", count = 14, z = 30, shape = "ring", radius = 70, speed = { 50, 150 }, up = 500, drag = 1.5,
          life = { 0.3, 0.5 }, size = { 10, 90 }, color = c(WIND, 1.2, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02e_bow_glow` (W 風之祈 haste status). Quickened by the wind: pale streaks circling round her at the waist and
  -- a faint green ring; loops, light.
  E.a02e_wind = function(L)
    return L.system({
      name = "NS_gen_a02e_wind",
      comment = "A02 W haste: pale wind streaks circling her waist, faint green ring; loops, light.",
      props = { "Color Tint = (0.3, 1.0, 0.45, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 280.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Faint green ring 160 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 155, to = 165, z = 4,
          color = c(WIND, 0.6, "0.4 * " .. PULSE) }),
        wind(L, "NE_Wind", "16 wind streaks a second circling her waist.", 16, 60, 90, 40, "0.8"),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02t_windrun` (R 融影術: invisible, faster; shown to whom the status is shown). Melted into shadow: a dark green
  -- haze curling off her skinned body (sampled from the mesh), and wind streaks at her feet; loops.
  E.a02t_meld = function(L)
    return L.system({
      name = "NS_gen_a02t_meld",
      comment = "A02 R shadow meld: dark green haze curling off her skinned body, wind streaks at her feet; loops.",
      props = { "Color Tint = (0.55, 1.0, 0.75, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Haze", comment = "16 dark green haze wisps a second off her body.", material = "gen_smoke", life = { 0.5, 0.8 }, rate = 16, loop = "Infinite", gpu = true,
          camera = 20,
          spawn = { L.ON_BODY, SPIN, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 100.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.12, 0.3, 0.18, 0.55 * " .. PULSE .. ")") } }),
        wind(L, "NE_Wind", "8 wind streaks a second at her feet.", 8, 50, 25, 20, "0.6"),
      },
    })
  end
end
