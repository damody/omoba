-- B27 兒島貞興's own effects (docs/character_pipeline/packages/kojima_sadaoki/v3.lua): 鬼小島, an oni of a warrior with a
-- thrown axe. Crimson and ember-orange fire, dark smoke, brown rock for the ground slam. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
-- b27t_move_slow keeps the shared slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local CRIMSON = { 2.4, 0.25, 0.08 }
  local EMBER = { 2.8, 1.0, 0.2 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local DUST = "float4(0.4, 0.3, 0.24, %s)"

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b27w_armlet_glow` (Q 騎術: faster moving and attacking). Ember-red glow at his arms and wind-swept embers
  -- streaming back off him; loops, light.
  E.b27w_horse = function(L)
    return L.system({
      name = "NS_gen_b27w_horse",
      comment = "B27 Q horsemanship: ember glow at his arms, embers streaming back off him, faint red ring; loops.",
      props = { "Color Tint = (1.0, 0.35, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-240.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_ArmL", comment = "Ember glow 50 cm at one arm.", material = "gen_glow", life = 0.4, rate = 5, loop = "Infinite", y = 40, z = 120, camera = 40,
          from = 45, to = 55, color = c(EMBER, 0.8, "0.7 * " .. PULSE) }),
        L.glow({ name = "NE_ArmR", comment = "Ember glow 50 cm at the other arm.", material = "gen_glow", life = 0.4, rate = 5, loop = "Infinite", y = -40, z = 120, camera = 40,
          from = 45, to = 55, color = c(EMBER, 0.8, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Embers", comment = "14 embers a second streaming back.", rate = 14, loop = "Infinite", z = 90, radius = 40, speed = { 5, 20 }, up = 60, drag = 0.8,
          life = { 0.3, 0.5 }, size = { 6, 40 }, color = c(EMBER, 1.5, L.FADE), camera = 25 }),
        L.ground({ name = "NE_Ring", comment = "Faint red ring 150 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 140, to = 155, z = 4,
          color = c(CRIMSON, 0.6, "0.4 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b27e_axe` (W 剛力擊: the axe thrown at the target, tracking). A spinning crimson crescent of the axe, an ember
  -- core and a trail of embers and dark smoke left behind; loops while it flies.
  E.b27e_axe = function(L)
    return L.system({
      name = "NS_gen_b27e_axe",
      comment = "B27 W thrown axe: spinning crimson crescent, ember core, ember and smoke trail; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Spin", comment = "Crimson crescent 130 cm, spinning fast.", material = "gen_crescent", life = 0.08, rate = 30, loop = "Infinite", camera = 35,
          spawn = { L.pos(0, 0, 100), SPIN },
          update = {
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 130.0 * %s };"):format(L.S), L.color(c(CRIMSON, 1.3, "1.0")) } }),
        L.glow({ name = "NE_Core", comment = "Ember core 80 cm.", material = "gen_glow", life = 0.08, rate = 25, loop = "Infinite", z = 100, camera = 30, from = 85, to = 75,
          color = c(EMBER, 0.8, "0.9") }),
        L.sparks({ name = "NE_Trail", comment = "30 embers a second left behind.", rate = 30, loop = "Infinite", world = true, z = 100, radius = 20, speed = { 10, 40 }, up = 40,
          drag = 1.0, life = { 0.25, 0.4 }, size = { 6, 24 }, color = c(EMBER, 1.4, L.FADE), camera = 25 }),
        L.emitter({ name = "NE_Smoke", comment = "10 dark smoke puffs a second left behind.", material = "gen_smoke", life = { 0.35, 0.5 }, rate = 10, loop = "Infinite", world = true,
          sort = -1, spawn = { L.pos(0, 0, 100), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(50.0, 110.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.1, 0.04, 0.03, 0.5 * " .. PULSE .. ")") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b27e_hit_sound` (W 剛力擊 lands: stunned). The axe bites: a crimson cross-cut, a hot flash, sparks and embers
  -- thrown out and a short ring on the floor; 0.5 s.
  E.b27e_axe_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b27e_axe_hit",
      comment = "B27 W axe hit: crimson cross-cut, hot flash, sparks and embers thrown out, floor ring, 0.5 s.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)" },
      dur = 0.8,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Crimson cross-cut 190 cm.", material = "gen_cut_cross", life = 0.25, z = 110, from = 150, to = 200, ease = "out", camera = 40,
          color = c(CRIMSON, 1.3, fade) }),
        L.glow({ name = "NE_Flash", comment = "Hot flash 180 cm.", material = "gen_glow", life = 0.12, z = 110, from = 140, to = 200, camera = 40, color = c(EMBER, 1.0, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "18 sparks thrown out.", count = 18, z = 110, radius = 15, speed = { 300, 700 }, up = 150, drag = 2.5, life = { 0.2, 0.35 },
          size = { 6, 40 }, color = c(EMBER, 1.6, fade), camera = 40 }),
        L.ground({ name = "NE_Ring", comment = "Red ring 60 -> 200 cm.", material = "gen_shock", life = 0.25, from = 60, to = 200, ease = "out", z = 4, color = c(CRIMSON, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b27r_b15w3_aura` (E 無畏衝鋒: more attack and spell immunity). The oni roused: crimson fire licking off his
  -- skinned body (sampled from the mesh), a dark smoke haze and a slow ember ring at his feet; loops.
  E.b27r_oni = function(L)
    return L.system({
      name = "NS_gen_b27r_oni",
      comment = "B27 E courage: crimson fire off his skinned body, dark haze, ember ring at the feet; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 340.0)",
      emitters = {
        L.emitter({ name = "NE_Fire", comment = "24 crimson flames a second off his body.", material = "gen_flame", life = { 0.25, 0.4 }, rate = 24, loop = "Infinite", gpu = true,
          camera = 25, sort = 1,
          spawn = { L.ON_BODY, SPIN, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 140.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 16.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(CRIMSON, 1.1, "0.8 * " .. PULSE)) } }),
        L.emitter({ name = "NE_Haze", comment = "6 dark haze wisps a second off his body.", material = "gen_smoke", life = { 0.5, 0.8 }, rate = 6, loop = "Infinite", gpu = true,
          camera = 15, sort = -1,
          spawn = { L.ON_BODY, SPIN, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(50.0, 110.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.12, 0.03, 0.02, 0.45 * " .. PULSE .. ")") } }),
        L.emitter({ name = "NE_Ring", comment = "Ember ring 190 cm, turning slowly.", material = "gen_sigil", life = 0.8, rate = 2.5, loop = "Infinite", face = "ground",
          spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 40.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 190.0 * %s };"):format(L.S), L.color(c(CRIMSON, 0.9, "0.45 * " .. PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b27r_model_grow` (E 無畏衝鋒 cast: he swells to 1.3x). The roar: a crimson burst ring, a pillar of fire rising
  -- round him and embers thrown up; 0.8 s.
  E.b27r_roar = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b27r_roar",
      comment = "B27 E cast roar: crimson burst ring, fire pillar rising round him, embers thrown up, 0.8 s.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)" },
      dur = 1.0,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 420.0)",
      emitters = {
        L.ground({ name = "NE_Burst", comment = "Burst ring 80 -> 340 cm.", material = "gen_shock", life = 0.35, from = 80, to = 340, ease = "out", z = 4, color = c(CRIMSON, 0.9, fade) }),
        L.emitter({ name = "NE_Pillar", comment = "12 small flames rising round him.", material = "gen_flame", life = { 0.3, 0.45 }, count = 12, dur = 1.0,
          spawn = { L.pos(0, 0, 30), ring(L, 55), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 420.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(55.0, 15.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(CRIMSON, 1.1, "0.8 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "20 embers thrown up.", count = 20, z = 60, shape = "ring", radius = 50, speed = { 80, 220 }, up = 600, drag = 1.2,
          life = { 0.5, 0.8 }, size = { 6, 30 }, color = c(EMBER, 1.5, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b27t_slam` (R 裂地刃: the ground slammed, radius 1000). A dark crater, crimson-lit fissures across the area, a
  -- shock ring to the real edge, an edge ring held a moment, rocks and dust rolling out low; about 1.2 s.
  E.b27t_slam = function(L)
    local fade = L.FADE
    local r = radius(1000)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b27t_slam",
      comment = "B27 R rending slam: crater, crimson fissures, shock to the 1000 edge, edge ring, rocks, dust, 1.2 s.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)" },
      dur = 1.5,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-r - 150, -r - 150, r + 150, r + 150),
      emitters = {
        L.ground({ name = "NE_Crater", comment = "Dark crater 460 cm.", material = "shade", life = 1.2, from = 420, to = 480, z = 2, sort = -1,
          color = L.rgb(0.05, 0.01, 0.0, "0.7 * saturate(3.0 * " .. fade .. ")") }),
        L.emitter({ name = "NE_Fissures", comment = "7 crimson fissures across the area.", material = "gen_crack", life = 0.9, count = 7, dur = 1.5, face = "ground",
          spawn = { L.pos(0, 0, 4), disc(L, r * 0.55), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(r * 0.7), L.S),
            L.color(c(CRIMSON, 0.5, "0.7 * saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Shock", comment = "Shock ring 150 cm -> the edge in 0.35 s.", material = "gen_shock", life = 0.35, from = 150, to = edge, ease = "out", z = 5,
          color = c(CRIMSON, 0.7, "0.6 * " .. fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.7 s.", material = "gen_ring", life = 0.7, at = 0.12, from = edge * 0.95, to = edge, z = 6,
          color = c(CRIMSON, 1.1, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.glow({ name = "NE_Flash", comment = "Crimson flash 420 cm.", material = "gen_glow", life = 0.15, z = 40, from = 320, to = 460, color = c(CRIMSON, 0.9, fade) }),
        L.sparks({ name = "NE_Rocks", comment = "26 rocks thrown up.", count = 26, z = 20, shape = "ring", radius = r * 0.3, speed = { 200, 650 }, up = 700, drag = 1.2,
          life = { 0.5, 0.8 }, size = { 14, 44 }, color = L.rgb(1.3, 0.8, 0.55, fade) }),
        L.emitter({ name = "NE_Dust", comment = "8 dust puffs rolling out low.", material = "gen_smoke", life = { 0.6, 0.8 }, count = 8, dur = 1.5, sort = -1,
          spawn = { L.pos(0, 0, 30), ring(L, 90),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 600.0, Maximum = 1100.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 240.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(DUST:format("0.35 * " .. PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b27t_screen_shake` (R 裂地刃 on each hero hit). The blade wave reaches him: a crimson crack under his feet, a
  -- burst of rock chips and a puff of dust; 0.5 s.
  E.b27t_rend = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b27t_rend",
      comment = "B27 R hero hit: crimson crack under the feet, rock chips, dust puff, 0.5 s.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Crack", comment = "Crimson crack 170 cm under the feet.", material = "gen_crack", life = 0.5, count = 1, dur = 0.8, face = "ground",
          spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 170.0 * %s };"):format(L.S),
            L.color(c(CRIMSON, 0.9, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.sparks({ name = "NE_Chips", comment = "10 rock chips.", count = 10, z = 20, radius = 30, speed = { 120, 300 }, up = 400, drag = 1.8, life = { 0.3, 0.5 }, size = { 8, 24 },
          color = L.rgb(1.3, 0.8, 0.55, fade) }),
        L.emitter({ name = "NE_Dust", comment = "5 dust puffs.", material = "gen_smoke", life = { 0.4, 0.6 }, count = 5, dur = 0.8, sort = -1,
          spawn = { L.pos(0, 0, 25), ring(L, 35),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 150.0, Maximum = 300.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 150.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(DUST:format("0.5 * " .. PULSE)) } }),
      },
    })
  end
end
