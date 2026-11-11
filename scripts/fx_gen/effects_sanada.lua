-- B06 真田幸村's own effects (docs/character_pipeline/packages/sanada_yukimura/v3.lua): the crimson-armoured
-- 赤備え with the six coins (六文銭) on his banner. Crimson fire and gold. Same units and rules as effects.lua (hero
-- centimetres, User.Scale). b06e_flame_bolt / b06e_hit are already his (effects.lua); b06e_stunned keeps the stun.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local CRIMSON = { 2.2, 0.18, 0.08 }
  local GOLD = { 2.6, 1.7, 0.4 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06w_rally_glow` (W 真田勇士 status on every ally he rallies within 500: attack and regeneration). A war spirit
  -- on each of them: crimson streaks rising, a faint crimson ring at the feet and a gold ember now and then. Light,
  -- since a whole lane wave can carry it.
  E.b06w_rally = function(L)
    return L.system({
      name = "NS_gen_b06w_rally",
      comment = "B06 W rally status: crimson streaks rising, faint crimson ring at the feet, gold embers; loops, light.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Faint crimson ring 170 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 160, to = 175, z = 4,
          color = L.rgb(CRIMSON[1], CRIMSON[2], CRIMSON[3], "0.45 * " .. PULSE) }),
        L.sparks({ name = "NE_Streaks", comment = "8 crimson streaks a second rising.", rate = 8, loop = "Infinite", shape = "ring", radius = 45, z = 20, speed = { 5, 20 },
          up = 420, drag = 1.2, life = { 0.3, 0.45 }, size = { 18, 120 }, color = L.rgb(CRIMSON[1] * 2.5, CRIMSON[2] * 2.5, CRIMSON[3] * 2.5, L.FADE) }),
        L.sparks({ name = "NE_Embers", comment = "3 gold embers a second.", rate = 3, loop = "Infinite", z = 80, radius = 40, speed = { 10, 40 }, up = 160, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 5, 18 }, color = L.rgb(GOLD[1] * 1.6, GOLD[2] * 1.6, GOLD[3] * 1.6, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06r_guard_glow` (E 心眼 passive: targeted by an enemy spell, he gains magic resistance for a few seconds). The
  -- mind's eye opens: a faint gold shell round him, a thin gold ring at the feet and a glint at his brow.
  E.b06r_mind_eye = function(L)
    return L.system({
      name = "NS_gen_b06r_mind_eye",
      comment = "B06 mind's eye guard: faint gold shell, thin gold floor ring, glint at the brow; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 340.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Gold shell 260 cm, breathing.", material = "gen_shield", life = 0.8, rate = 2.5, loop = "Infinite", z = 100, camera = -20,
          from = 250, to = 265, color = L.rgb(GOLD[1] * 0.7, GOLD[2] * 0.7, GOLD[3] * 0.7, "0.45 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Thin gold ring 200 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 195, to = 205, z = 4,
          color = L.rgb(GOLD[1], GOLD[2], GOLD[3], "0.6 * " .. PULSE) }),
        L.glow({ name = "NE_Glint", comment = "Glint 70 cm at the brow.", material = "gen_star", life = 0.3, rate = 2.0, loop = "Infinite", z = 165, camera = 60, from = 30, to = 80,
          spin = true, color = L.rgb(3.2, 2.6, 1.2, PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06r_cooldown_tint` (心眼 spent: it cannot fire again for a while). Barely there: a dim dark-red ring at his feet,
  -- so an enemy who looks can tell the guard is down.
  E.b06r_spent = function(L)
    return L.system({
      name = "NS_gen_b06r_spent",
      comment = "B06 mind's eye spent: dim dark-red ring at the feet; loops, barely there.",
      props = { "Color Tint = (0.6, 0.1, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 60.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Dim dark-red ring 150 cm.", material = "gen_ring", life = 1.0, rate = 2.0, loop = "Infinite", from = 145, to = 150, z = 3,
          color = L.rgb(0.6, 0.06, 0.04, "0.35 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06t_strafe` (R 日本第一武士 status on him: double attack speed, more life and attack). The greatest warrior
  -- burns: crimson flames rising off his skinned body (sampled from the mesh), the six coins of his banner circling
  -- his waist in gold, a crimson ring and embers at his feet; loops.
  E.b06t_first_warrior = function(L)
    local function coin(i)
      local angle = ("(Emitter.Age * 1.8 + %s)"):format(L.num(i * 1.0472))
      return L.emitter({ name = "NE_Coin" .. i, comment = "Gold coin " .. i .. " of six circling his waist.", material = "gen_glow", life = 0.12, rate = 20, loop = "Infinite",
        camera = 30,
        spawn = { ("Position Particles.Position = hlsl { float3(cos(%s) * 85.0, sin(%s) * 85.0, 95.0) * %s };"):format(angle, angle, L.S) },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 34.0 * %s };"):format(L.S), L.color(c(GOLD, 1.3, L.FADE)) } })
    end
    local emitters = {
      L.emitter({ name = "NE_BodyFire", comment = "30 crimson flames a second rising off his body.", material = "gen_flame", life = { 0.25, 0.4 }, rate = 30, loop = "Infinite",
        gpu = true, camera = 25,
        spawn = { L.ON_BODY, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));", SPIN },
        update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 25.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(c(CRIMSON, 0.9, "0.85 * " .. L.FADE)) } }),
      L.ground({ name = "NE_Ring", comment = "Crimson ring 220 cm.", material = "gen_ring", life = 0.7, rate = 3.0, loop = "Infinite", from = 210, to = 225, z = 4,
        color = L.rgb(CRIMSON[1] * 1.2, CRIMSON[2] * 1.2, CRIMSON[3] * 1.2, "0.55 * " .. PULSE) }),
      L.sparks({ name = "NE_Embers", comment = "10 embers a second rising.", rate = 10, loop = "Infinite", z = 40, shape = "ring", radius = 60, speed = { 10, 40 }, up = 260,
        drag = 1.0, life = { 0.4, 0.7 }, size = { 5, 22 }, color = L.rgb(GOLD[1] * 1.8, GOLD[2] * 1.4, GOLD[3], L.FADE), camera = 25 }),
    }
    for i = 0, 5 do emitters[#emitters + 1] = coin(i) end
    return L.system({
      name = "NS_gen_b06t_first_warrior",
      comment = "B06 R greatest warrior: crimson flames off his skinned body, six gold coins circling his waist, crimson ring, embers; loops.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 360.0)",
      emitters = emitters,
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06t_hit_shake` (each attack that lands while R lasts, on the target): a cross-spear (十文字槍) blow. A crimson X
  -- cut, a burst of crimson fire, a dark core, a floor shock ring and gold sparks; 0.4 s.
  E.b06t_cross_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b06t_cross_hit",
      comment = "B06 R hit: crimson X cut of the cross spear, fire burst, dark core, floor shock ring, gold sparks, 0.4 s.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 0.6,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Dark core 150 cm.", material = "shade", life = 0.2, z = 100, camera = 40, from = 140, to = 170, sort = -1,
          color = L.rgb(0.04, 0.0, 0.0, "0.75 * " .. fade) }),
        L.emitter({ name = "NE_Cross", comment = "Crimson X cut 260 cm.", material = "gen_cut_cross", life = 0.18, dur = 0.6, camera = 55,
          spawn = { L.pos(0, 0, 100), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 90.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(200.0, 280.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(CRIMSON, 1.4, fade)) } }),
        L.emitter({ name = "NE_Fire", comment = "6 crimson flames bursting.", material = "gen_flame", life = { 0.2, 0.3 }, count = 6, dur = 0.6, camera = 45,
          spawn = { L.pos(0, 0, 100), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 20.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 200.0, Maximum = 400.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(100.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(CRIMSON, 0.9, fade)) } }),
        L.ground({ name = "NE_Shock", comment = "Floor shock ring 80 -> 320 cm.", material = "gen_shock", life = 0.28, from = 80, to = 320, ease = "out", z = 4,
          color = L.tint(2.4, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "12 gold sparks.", count = 12, z = 100, radius = 10, speed = { 350, 750 }, drag = 4.5, life = { 0.14, 0.26 }, size = { 6, 40 },
          color = L.rgb(GOLD[1] * 1.8, GOLD[2] * 1.5, GOLD[3], fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06t_haste_glow` (R 全軍 haste status on every ally: more movement speed while his aura lasts). The red army on
  -- the march: crimson wind streaks low at the feet left in the world, and a small crimson ring. Light.
  E.b06t_army_haste = function(L)
    return L.system({
      name = "NS_gen_b06t_army_haste",
      comment = "B06 R army haste: crimson wind streaks low at the feet left in the world, small crimson ring; loops, light.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -20.0, 400.0, 400.0, 200.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Small crimson ring 130 cm.", material = "gen_ring", life = 0.6, rate = 2.5, loop = "Infinite", from = 125, to = 135, z = 3,
          color = L.rgb(CRIMSON[1], CRIMSON[2], CRIMSON[3], "0.4 * " .. PULSE) }),
        L.emitter({ name = "NE_Wind", comment = "10 crimson wind streaks a second at the feet, left behind.", material = "gen_streak", life = { 0.25, 0.4 }, rate = 10, loop = "Infinite",
          world = true, face = "velocity",
          spawn = { L.pos(0, 0, 25), ring(L, 35), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 30.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, 70.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(CRIMSON, 2.0, "0.8 * " .. L.FADE)) } }),
      },
    })
  end
end
