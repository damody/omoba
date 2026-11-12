-- B02 風魔小太郎's own effects (docs/character_pipeline/packages/fuma_kotaro/v3.lua): the shadow of the Hojo, a ninja
-- of smoke, fire and thunder: a vanishing step, a hazy double, a blazing trail, eighteen shuriken and the four-way
-- thunder. Shadow violet-grey for the stealth and the double, fire orange for the trail, cold steel for the shuriken
-- and blue-white for the thunder. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R
-- game units is R * 100 / 78 hero centimetres. Stuns keep the shared stun. Cues carrying `to` (the stealth crit, the
-- thunder cast) are drawn at their source only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local SHADOW = { 1.3, 0.9, 1.9 }
  local FIRE = { 2.8, 1.0, 0.25 }
  local STEEL = { 1.8, 2.0, 2.3 }
  local THUNDER = { 1.4, 1.8, 2.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b02d_windwalk` (D 迷蹤步: he vanishes). A burst of violet-grey smoke swallowing him and wind wisps; 0.7 s.
  E.b02d_vanish = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b02d_vanish",
      comment = "B02 D vanishing step: violet-grey smoke swallowing him, wind wisps, 0.7 s.",
      props = { "Color Tint = (0.6, 0.45, 0.9, 1.0)" },
      dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Smoke", comment = "8 smoke puffs.", material = "gen_smoke", life = { 0.5, 0.8 }, count = 8, dur = 1.0, camera = 20,
          spawn = { L.pos(0, 0, 80), "ShapeLocation(ShapePrimitive = Sphere, SphereRadius = 50.0, ApplyToParticlePosition = Apply);", SPIN,
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 50.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 200.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(SHADOW, 0.35, "0.8 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Wind", comment = "12 wind wisps.", count = 12, z = 90, shape = "ring", radius = 70, speed = { 150, 300 }, up = 60, drag = 2.0, life = { 0.3, 0.5 },
          size = { 6, 30 }, color = c(SHADOW, 1.0, fade), camera = 30 }),
      },
    })
  end

  -- `b02d_vendetta_start` (the stealth status, 20 s). Lean: a few faint violet wind wisps at his feet; loops.
  E.b02d_stealth = function(L)
    return L.system({
      name = "NS_gen_b02d_stealth",
      comment = "B02 D stealth: faint violet wind wisps at his feet; loops, lean.",
      props = { "Color Tint = (0.6, 0.45, 0.9, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 200.0)",
      emitters = {
        L.sparks({ name = "NE_Wisps", comment = "5 wisps a second left behind.", rate = 5, loop = "Infinite", world = true, z = 20, radius = 40, speed = { 10, 30 }, up = 40, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 8, 26 }, color = c(SHADOW, 0.8, L.FADE), camera = 15 }),
      },
    })
  end

  -- `b02d_vendetta_crit` (the stealth strike, sent at him toward the target). Drawn at him: a violet cross cut and
  -- sparks; 0.4 s.
  E.b02d_ambush = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b02d_ambush",
      comment = "B02 D stealth strike at him: violet cross cut, sparks, 0.4 s.",
      props = { "Color Tint = (0.6, 0.45, 0.9, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Cross cut 180 cm.", material = "gen_cut_cross", life = 0.22, z = 100, camera = 45, from = 150, to = 190, spin = true, color = c(SHADOW, 1.2, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 100, radius = 15, speed = { 200, 450 }, up = 60, drag = 3.0, life = { 0.15, 0.3 }, size = { 5, 26 },
          color = c(SHADOW, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b02w_spirit_lance` (W 忍法．朧: the hazy double appears at the target). A puff of violet haze and mirror glints;
  -- 0.6 s.
  E.b02w_haze = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b02w_haze",
      comment = "B02 W hazy double: violet haze puff, mirror glints, ring, 0.6 s.",
      props = { "Color Tint = (0.6, 0.45, 0.9, 1.0)" },
      dur = 0.9,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Haze", comment = "6 haze puffs.", material = "gen_smoke", life = { 0.4, 0.7 }, count = 6, dur = 0.9, camera = 20,
          spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Sphere, SphereRadius = 40.0, ApplyToParticlePosition = Apply);", SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(80.0, 170.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(SHADOW, 0.5, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 40 -> 180 cm.", material = "gen_shock", life = 0.25, from = 40, to = 180, ease = "out", z = 4, color = c(SHADOW, 0.8, fade) }),
        L.sparks({ name = "NE_Glints", comment = "10 mirror glints.", count = 10, z = 100, radius = 40, speed = { 30, 90 }, up = 80, drag = 1.5, life = { 0.3, 0.5 }, size = { 6, 24 },
          material = "gen_star", color = c(STEEL, 1.1, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b02e_flame_trail` (E 熾烈之徑 on him, 20 s). Lean: small flames licking at his feet and embers left behind; loops.
  E.b02e_trail = function(L)
    return L.system({
      name = "NS_gen_b02e_trail",
      comment = "B02 E blazing trail on him: small flames at his feet, embers left behind; loops, lean.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 220.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "6 small flames a second at his feet.", material = "gen_flame", life = { 0.3, 0.5 }, rate = 6, loop = "Infinite", camera = 15,
          spawn = { L.pos(0, 0, 15), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 30.0);",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(70.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FIRE, 0.9, PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "8 embers a second left behind.", rate = 8, loop = "Infinite", world = true, z = 20, radius = 30, speed = { 10, 30 }, up = 80, drag = 1.0,
          life = { 0.3, 0.5 }, size = { 5, 20 }, color = c(FIRE, 1.3, L.FADE), camera = 15 }),
      },
    })
  end

  -- `b02e_flame` (each flame left on the path, radius 140, per tick; many at once). Lean: a few flame tongues over the
  -- small patch and a floor glow; 1.0 s.
  E.b02e_flame = function(L)
    local r = radius(140)
    return L.system({
      name = "NS_gen_b02e_flame",
      comment = "B02 E path flame tick: a few flame tongues over the 140 patch, floor glow, 1.0 s; lean.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      dur = 1.1,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 240.0)",
      emitters = {
        L.ground({ name = "NE_Glow", comment = "Floor glow 2 x the radius.", material = "gen_glow", life = 1.0, from = r * 2, to = r * 2.1, z = 2, color = c(FIRE, 0.25, PULSE) }),
        L.emitter({ name = "NE_Flames", comment = "5 flame tongues a second over the patch.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 5, dur = 0.8, camera = 15,
          spawn = { L.pos(0, 0, 15), ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r * 0.7)),
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 130.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(100.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FIRE, 0.9, PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b02r_shuriken` (R 十八方手裏劍: every shuriken, eighteen at once from all round). Lean: a spinning steel star and a
  -- faint glow; loops.
  E.b02r_shuriken = function(L)
    return L.system({
      name = "NS_gen_b02r_shuriken",
      comment = "B02 R shuriken in flight: spinning steel star, faint glow; loops, lean.",
      props = { "Color Tint = (0.85, 0.9, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 250.0)",
      emitters = {
        L.emitter({ name = "NE_Star", comment = "Steel star 60 cm spinning fast.", material = "gen_star", life = 0.06, rate = 20, loop = "Infinite", camera = 30, spawn = { L.pos(0, 0, 100) },
          update = { SPIN, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 60.0 * %s };"):format(L.S), L.color(c(STEEL, 1.1, "1.0")) } }),
        L.glow({ name = "NE_Glow", comment = "Glow 50 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 100, camera = 25, from = 50, to = 50, color = c(STEEL, 0.5, "1.0") }),
      },
    })
  end

  -- `b02r_trap` (the shuriken trap root). A ring of steel shuriken turning round its feet and a faint steel ring; loops.
  E.b02r_trap = function(L)
    return L.system({
      name = "NS_gen_b02r_trap",
      comment = "B02 R shuriken trap: steel stars turning round its feet, faint steel ring; loops.",
      props = { "Color Tint = (0.85, 0.9, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 200.0)",
      emitters = {
        L.emitter({ name = "NE_Stars", comment = "3 stars orbiting 70 cm out.", material = "gen_star", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 20,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.0) * 70.0, sin(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.0) * 70.0, 25.0) * %s };"):format(L.S),
            "float Particles.SpriteRotation = hlsl { Particles.Age * 720.0 };", ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 40.0 * %s };"):format(L.S), L.color(c(STEEL, 1.0, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Steel ring 150 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 145, to = 155, z = 4, color = c(STEEL, 0.6, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b02t_cast` (T 四方導雷 cast, sent at him toward the target). Drawn at him: blue-white thunder gathering in his
  -- hands, a ring and sparks; 0.6 s.
  E.b02t_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b02t_cast",
      comment = "B02 T four-way thunder cast at him: blue-white glow, ring, sparks, 0.6 s.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Thunder glow 140 cm.", material = "gen_glow", life = 0.4, z = 110, camera = 40, from = 90, to = 150, color = c(THUNDER, 0.7, PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 220 cm.", material = "gen_shock", life = 0.3, from = 60, to = 220, ease = "out", z = 4, color = c(THUNDER, 0.8, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 110, radius = 20, speed = { 150, 350 }, up = 80, drag = 2.5, life = { 0.15, 0.3 }, size = { 5, 26 },
          color = c(THUNDER, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- `b02t_four_bolts` (each thunder strike on a target). A bolt from the sky, a flash, a ring and sparks; 0.5 s.
  E.b02t_bolt = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b02t_bolt",
      comment = "B02 T thunder strike: bolt from the sky, flash, ring, sparks, 0.5 s.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      dur = 0.7,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 700.0)",
      emitters = {
        L.emitter({ name = "NE_Bolt", comment = "Bolt 600 cm tall.", material = "gen_bolt", life = 0.18, count = 1, dur = 0.7, camera = 30, spawn = { L.pos(0, 0, 300) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(90.0, 600.0) * %s };"):format(L.S), L.color(c(THUNDER, 1.5, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 180 cm.", material = "gen_glow", life = 0.15, z = 80, camera = 40, from = 140, to = 200, color = c(THUNDER, 0.9, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 220 cm.", material = "gen_shock", life = 0.25, from = 50, to = 220, ease = "out", z = 4, color = c(THUNDER, 0.8, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 30, radius = 20, speed = { 200, 450 }, up = 150, drag = 2.5, life = { 0.15, 0.3 }, size = { 5, 26 },
          color = c(THUNDER, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- `b02t_lightning` (the thunder stun status). Lean: small blue crackles round the head; loops (the shared stun
  -- stars still show).
  E.b02t_crackle = function(L)
    return L.system({
      name = "NS_gen_b02t_crackle",
      comment = "B02 T thunder stun: small blue crackles round the head; loops, lean.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 280.0)",
      emitters = {
        L.sparks({ name = "NE_Crackle", comment = "8 crackles a second.", rate = 8, loop = "Infinite", z = 170, radius = 40, speed = { 60, 150 }, up = 20, drag = 3.0, life = { 0.1, 0.2 },
          size = { 5, 26 }, color = c(THUNDER, 1.4, L.FADE), camera = 30 }),
      },
    })
  end
end
