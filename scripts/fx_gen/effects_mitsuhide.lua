-- C01 明智光秀's own effects (docs/character_pipeline/packages/akechi_mitsuhide/v3.lua): blood and fire: a blood blade
-- frenzy, a pillar of ground flame, charges of blood and fire on his blade and a rain of meteors. Blood crimson for the
-- frenzy, Honnoji fire orange for the flame and the meteors. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. A `to` cue is drawn at its source.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local BLOOD = { 2.6, 0.25, 0.3 }
  local FIRE = { 2.8, 1.0, 0.25 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c01w_model_arquebusier` (Q blood blade frenzy on him, 12 s). Crimson blade arcs circling him and blood motes; loops.
  E.c01w_frenzy = function(L)
    return L.system({
      name = "NS_gen_c01w_frenzy",
      comment = "C01 Q blood blade frenzy: 2 crimson blade arcs circling him, blood motes; loops.",
      props = { "Color Tint = (0.87, 0.08, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Arcs", comment = "2 crescents orbiting 70 cm out.", material = "gen_crescent", life = 1.0, count = 2, dur = 1.0, loop = "Infinite", camera = 25,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 3.1416 + Particles.Age * 5.0) * 70.0, sin(float(Particles.UniqueID) * 3.1416 + Particles.Age * 5.0) * 70.0, 90.0) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 80.0 * %s };"):format(L.S), L.color(c(BLOOD, 1.1, "1.0")) } }),
        L.sparks({ name = "NE_Motes", comment = "6 blood motes a second.", rate = 6, loop = "Infinite", z = 40, shape = "ring", radius = 50, speed = { 5, 15 }, up = 100, drag = 1.0, life = { 0.5, 0.8 },
          size = { 5, 15 }, color = c(BLOOD, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- batch113 (acceptance batch112 另記: a plain white ball over his head at 104 and 144): `c01w_slam_gesture` (each attack
  -- windup in the frenzy) and `c01r_slam_gesture` (E) had no effect, so the engine drew its white placeholder there. A
  -- short glint on the blade instead: a dark crescent swipe, its thin hot edge and a few drops flicked off; 0.3 s.
  local function windup(L, name, what, col, tint)
    local fade = L.FADE
    local hot = ("float4(1.8, %s, %s, %s)"):format(L.num(col[2] / col[1] * 1.8 + 0.35), L.num(col[3] / col[1] * 1.8 + 0.3), fade)
    return L.system({
      name = name,
      comment = ("C01 %s windup: dark crescent swipe, a thin hot edge, drops, 0.3 s."):format(what),
      props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(tint[1], tint[2], tint[3]) },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Swipe", comment = "Dark crescent 70 -> 100 cm in front of the chest, 0.22 s.", material = "gen_crescent", life = 0.22, z = 100, camera = 45, from = 70, to = 100,
          spin = true, color = c(col, 0.5, fade) }),
        L.glow({ name = "NE_Edge", comment = "Its hot edge: a thin bright streak 90 -> 110 cm, 0.12 s.", material = "gen_streak", life = 0.12, z = 105, camera = 50, from = 90, to = 110,
          spin = true, color = hot }),
        L.sparks({ name = "NE_Drops", comment = "5 drops flicked off.", count = 5, z = 100, radius = 15, speed = { 150, 280 }, up = 40, drag = 3.0, life = { 0.2, 0.3 }, size = { 4, 12 },
          color = c(col, 0.9, fade), camera = 45 }),
      },
    })
  end
  E.c01w_windup = function(L) return windup(L, "NS_gen_c01w_windup", "Q frenzy attack", BLOOD, { 0.87, 0.08, 0.1 }) end
  E.c01r_windup = function(L) return windup(L, "NS_gen_c01r_windup", "E charged attack", FIRE, { 1.0, 0.3, 0.1 }) end

  -- `c01w_blood_burst` (each foe within 400 his attacks cut, many at once). Lean: a crimson slash flash; 0.35 s.
  E.c01w_burst = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c01w_burst",
      comment = "C01 Q blood burst on each foe: crimson cut, blood spray, 0.35 s; lean.",
      props = { "Color Tint = (0.87, 0.08, 0.1, 1.0)" },
      dur = 0.5,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Cut 120 cm.", material = "gen_streak", life = 0.2, z = 100, camera = 40, from = 100, to = 130, spin = true, color = c(BLOOD, 1.3, fade) }),
        L.sparks({ name = "NE_Spray", comment = "6 drops.", count = 6, z = 100, radius = 10, speed = { 120, 240 }, up = 60, drag = 2.5, life = { 0.2, 0.3 }, size = { 4, 12 },
          color = c(BLOOD, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c01e_light_strike` (W ground flame at the point, radius 300). A pillar of fire, a ring to the 300 edge and embers;
  -- 0.8 s.
  E.c01e_pillar = function(L)
    local fade = L.FADE
    local edge = radius(300) * 2
    return L.system({
      name = "NS_gen_c01e_pillar",
      comment = "C01 W ground flame: fire pillar, ring to the 300 edge, flames and embers, 0.8 s.",
      props = { "Color Tint = (1.0, 0.36, 0.08, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.emitter({ name = "NE_Pillar", comment = "Pillar 160 x 460 cm.", material = "gen_streak", life = 0.4, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 230) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(160.0, 460.0) * %s };"):format(L.S), L.color(c(FIRE, 0.9, fade)) } }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.35, from = 80, to = edge, ease = "out", z = 5, color = c(FIRE, 1.0, fade) }),
        L.emitter({ name = "NE_Flames", comment = "12 flames rising.", material = "gen_proc_spirit_flare", life = { 0.4, 0.6 }, count = 12, dur = 1.0, camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, edge * 0.3), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 260.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(110.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FIRE, 1.0, fade)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c01r_weapon_glow` (E blood and fire charges on him, always). Lean: a faint crimson-orange glow and an ember now and
  -- then; loops.
  E.c01r_charge = function(L)
    return L.system({
      name = "NS_gen_c01r_charge",
      comment = "C01 E charges: faint crimson-orange glow at his blade, an ember now and then; loops, lean.",
      props = { "Color Tint = (1.0, 0.3, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 70 cm at his hand.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 100, camera = 40, from = 65, to = 75, color = c(FIRE, 0.6, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Embers", comment = "3 embers a second.", rate = 3, loop = "Infinite", z = 100, radius = 20, speed = { 10, 30 }, up = 80, drag = 1.0, life = { 0.3, 0.5 },
          size = { 4, 10 }, color = c(FIRE, 1.2, L.FADE), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c01t_meteor_fly` (R each meteor of the rain, many over the area). A fire orb falling with a trail, then a burst
  -- and a ring the size of its 340 impact; 0.9 s.
  E.c01t_meteor = function(L)
    local fade = L.FADE
    local edge = radius(340) * 2
    return L.system({
      name = "NS_gen_c01t_meteor",
      comment = "C01 R meteor: fire orb falling 600 cm with a trail.45 s0.9 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.36, 0.08, 1.0)" },
      dur = 1.1,
      bounds = ("box(%s, %s, -20.0, %s, %s, 700.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.emitter({ name = "NE_Orb", comment = "Orb 110 cm falling 600 cm in 0.45 s.", material = "gen_proc_spirit_flare", life = 0.45, count = 1, dur = 1.0, camera = 40,
          spawn = { L.pos(0, 0, 620), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -1330.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 110.0 * %s };"):format(L.S), L.color(c(FIRE, 1.2, "1.0")) } }),
        L.emitter({ name = "NE_Trail", comment = "Trail streak behind the orb.", material = "gen_streak", life = 0.45, count = 1, dur = 1.0, camera = 30,
          spawn = { L.pos(0, 0, 760), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -1330.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 260.0) * %s };"):format(L.S), L.color(c(FIRE, 0.8, "0.8")) } }),
        -- batch113 (acceptance batch112 另記: at 915 one big soft orange glow over him): the landing in layers instead: a
        -- small white-hot core, flame tongues thrown out, sparks, dark smoke rising, and a smaller glow for the light.
        L.glow({ name = "NE_Core", comment = "White-hot core 60 -> 100 cm at the landing (0.45 s), 0.14 s.", material = "gen_glow", life = 0.14, at = 0.45, z = 50, camera = 45,
          from = 60, to = 100, color = ("float4(1.8, 1.25, 0.6, %s)"):format(fade) }),
        L.emitter({ name = "NE_Tongues", comment = "8 flame tongues thrown out from the landing, shrinking, 0.35-0.5 s.", material = "gen_proc_spirit_flare", life = { 0.35, 0.5 }, count = 8, at = 0.45, dur = 1.0, camera = 35,
          spawn = { L.pos(0, 0, 40), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 20.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 220.0, Maximum = 380.0));",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 4.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(0.8, 1.0) * lerp(80.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FIRE, 1.0, fade)) } }),
        L.sparks({ name = "NE_Sparks", comment = "14 sparks flung.", count = 14, at = 0.45, z = 40, radius = 15, speed = { 350, 650 }, up = 120, drag = 2.5, life = { 0.3, 0.5 },
          size = { 5, 28 }, color = c(FIRE, 1.1, fade), camera = 40 }),
        L.emitter({ name = "NE_Smoke", comment = "3 dark smoke puffs rising from the landing, 0.9 s.", material = "gen_proc_earth_ash", life = 0.9, count = 3, at = 0.45, dur = 1.0, camera = 20,
          spawn = { L.pos(0, 0, 60), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };", "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 170.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(("float4(0.22, 0.1, 0.06, 0.6 * %s)"):format(fade)) } }),
        L.glow({ name = "NE_Burst", comment = "Soft glow 120 -> 160 cm at the landing for the light, 0.25 s (was 160 -> 230 cm at 0.9).", material = "gen_glow", life = 0.25, at = 0.45, z = 40, camera = 30,
          from = 120, to = 160, color = c(FIRE, 0.5, "0.6 * " .. fade) }),
      },
    })
  end
end
