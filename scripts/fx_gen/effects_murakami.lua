-- B29 村上義清's own effects (docs/character_pipeline/packages/murakami_yoshikiyo/v3.lua): a great-axe warrior who
-- breaks the earth. Amber light in the cracks, brown rock and dust; dark red for the armour-breaking aura, gold for
-- morale. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is
-- R * 100 / 78 hero centimetres. b29w_stunned and b29e_move_slow keep the shared stun and slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local AMBER = { 2.6, 1.2, 0.3 }
  local RED = { 1.8, 0.2, 0.1 }
  local GOLD = { 2.6, 1.8, 0.5 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local DUST = "float4(0.42, 0.34, 0.26, %s)"

  -- An earth slam of radius r hero-cm at the system's origin: dark crater, amber cracks across the area, a shock
  -- ring to the real edge, an edge ring held a moment, rocks thrown up, dust rolling out low; about 1 s.
  local function quake(L, name, comment, r, cracks)
    local fade = L.FADE
    local edge = r * 2
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      dur = 1.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-r - 150, -r - 150, r + 150, r + 150),
      emitters = {
        L.ground({ name = "NE_Crater", comment = "Dark crater 420 cm at the axe.", material = "shade", life = 1.2, from = 380, to = 440, z = 2, sort = -1,
          color = L.rgb(0.04, 0.02, 0.0, "0.7 * saturate(3.0 * " .. fade .. ")") }),
        L.emitter({ name = "NE_Cracks", comment = cracks .. " amber cracks across the area.", material = "gen_crack", life = 1.0, count = cracks, dur = 1.4, face = "ground",
          spawn = { L.pos(0, 0, 4), disc(L, r * 0.5), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(r * 0.8), L.S),
            L.color(c(AMBER, 0.6, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Shock", comment = "Shock ring 150 cm -> the edge in 0.3 s.", material = "gen_shock", life = 0.3, from = 150, to = edge, ease = "out", z = 5,
          color = c(AMBER, 1.0, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.6 s.", material = "gen_ring", life = 0.6, at = 0.1, from = edge * 0.95, to = edge, z = 6,
          color = c(AMBER, 1.1, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.glow({ name = "NE_Flash", comment = "Amber flash 380 cm.", material = "gen_glow", life = 0.14, z = 40, from = 300, to = 420, color = c(AMBER, 0.9, fade) }),
        L.sparks({ name = "NE_Rocks", comment = "26 rocks thrown up.", count = 26, z = 20, shape = "ring", radius = r * 0.35, speed = { 200, 600 }, up = 700, drag = 1.2,
          life = { 0.5, 0.8 }, size = { 14, 44 }, color = L.rgb(1.3, 0.9, 0.6, fade) }),
        L.emitter({ name = "NE_Dust", comment = "14 dust puffs rolling out low.", material = "gen_smoke", life = { 0.7, 1.0 }, count = 14, dur = 1.4, sort = -1,
          spawn = { L.pos(0, 0, 30), ring(L, 80),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 500.0, Maximum = 900.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(150.0, 330.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(DUST:format("0.6 * " .. PULSE)) } }),
      },
    })
  end
  E.b29w_earthshock = function(L) return quake(L, "NS_gen_b29w_earthshock", "B29 Q earthshock: crater, amber cracks, shock to the 550 edge, edge ring, rocks, dust, 1.2 s.", radius(550), 8) end
  E.b29e_quake = function(L) return quake(L, "NS_gen_b29e_quake", "B29 W quake axe landing: crater, amber cracks, shock to the 500 edge, edge ring, rocks, dust, 1.2 s.", radius(500), 7) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29e_thunderclap` (W 震地斧 as he leaps): the take-off. Dust kicked out round his feet, a short amber flash and
  -- a few chips; 0.6 s.
  E.b29e_leap = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b29e_leap",
      comment = "B29 W leap take-off: dust kicked out round his feet, amber flash, chips, 0.6 s.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      dur = 0.9,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Dust ring 80 -> 300 cm.", material = "gen_shock", life = 0.3, from = 80, to = 300, ease = "out", z = 4, color = c(AMBER, 0.7, fade) }),
        L.emitter({ name = "NE_Dust", comment = "8 dust puffs kicked out.", material = "gen_smoke", life = { 0.45, 0.65 }, count = 8, dur = 0.9, sort = -1,
          spawn = { L.pos(0, 0, 25), ring(L, 40),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 300.0, Maximum = 550.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 200.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(DUST:format("0.55 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Chips", comment = "10 chips.", count = 10, z = 20, radius = 30, speed = { 150, 350 }, up = 350, drag = 2.0, life = { 0.3, 0.5 }, size = { 8, 26 },
          color = L.rgb(1.3, 0.9, 0.6, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29e_aura_glow` (破軍靈光: his aura, enemies within 800 lose armour) on him. A slow dark-red ring of broken marks
  -- at his feet and a few red motes; loops, quiet.
  E.b29e_breaker = function(L)
    return L.system({
      name = "NS_gen_b29e_breaker",
      comment = "B29 armour-breaking aura on him: dark-red ring at the feet turning slowly, red motes; loops.",
      props = { "Color Tint = (1.0, 0.25, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Marks", comment = "Ring of marks 210 cm, turning.", material = "gen_sigil", life = 0.7, rate = 3.0, loop = "Infinite", face = "ground",
          spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 30.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 210.0 * %s };"):format(L.S), L.color(c(RED, 0.9, "0.4 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "4 red motes a second.", rate = 4, loop = "Infinite", shape = "ring", radius = 70, z = 20, speed = { 5, 20 }, up = 150, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 5, 20 }, color = c(RED, 1.8, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29e_armor_ring` (the armour-broken status on an enemy in his aura). Cracked armour: red shards drifting off
  -- him and a broken red ring at his feet; loops.
  E.b29e_armor_break = function(L)
    return L.system({
      name = "NS_gen_b29e_armor_break",
      comment = "B29 armour broken: red shards drifting off, broken red ring at the feet; loops.",
      props = { "Color Tint = (0.9, 0.15, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Crack", comment = "Red crack ring 160 cm at the feet.", material = "gen_crack", life = 0.8, rate = 2.5, loop = "Infinite", face = "ground",
          spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 160.0 * %s };"):format(L.S), L.color(c(RED, 1.0, "0.45 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Shards", comment = "5 red shards a second drifting off.", rate = 5, loop = "Infinite", z = 90, radius = 40, speed = { 30, 80 }, up = 60, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 8, 26 }, color = c(RED, 1.8, L.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29r_morale_glow` (E 士氣提升 aura on allies near him: more attack damage). Morale: gold streaks rising and a
  -- faint gold ring at the feet; light, many units carry it.
  E.b29r_morale = function(L)
    return L.system({
      name = "NS_gen_b29r_morale",
      comment = "B29 morale aura on allies: gold streaks rising, faint gold ring; loops, light.",
      props = { "Color Tint = (1.0, 0.7, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Faint gold ring 160 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 150, to = 165, z = 4,
          color = c(GOLD, 0.8, "0.4 * " .. PULSE) }),
        L.sparks({ name = "NE_Streaks", comment = "5 gold streaks a second rising.", rate = 5, loop = "Infinite", shape = "ring", radius = 45, z = 20, speed = { 5, 20 }, up = 380,
          drag = 1.2, life = { 0.3, 0.45 }, size = { 14, 90 }, color = c(GOLD, 1.6, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29t_strike_fall` (R 大地震撼: each of the strikes falling at random points round the target; each lands with a
  -- wave of 340). A boulder of amber light streaking down, the impact: flash, cracks, a shock ring to the real 340
  -- edge, rocks and dust; 0.9 s. They fall every 0.1 s (effects_roster.lua: a big one cluttered the screen), so each stays lean: no dust, one crack, six rocks.
  E.b29t_rockfall = function(L)
    local fade = L.FADE
    local r = radius(340)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b29t_rockfall",
      comment = "B29 R strike: amber boulder streaking down, flash, cracks, shock to the 340 edge, rocks, 0.8 s; lean, they fall every 0.1 s.",
      props = { "Color Tint = (1.0, 0.35, 0.1, 1.0)" },
      dur = 1.1,
      bounds = ("box(%s, %s, -20.0, %s, %s, 900.0)"):format(-r - 120, -r - 120, r + 120, r + 120),
      emitters = {
        L.emitter({ name = "NE_Fall", comment = "Boulder streak 120 x 600 cm coming down.", material = "gen_streak", life = 0.12, dur = 1.1, camera = 30,
          spawn = { L.pos(0, 0, 400) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(90.0, 520.0 * (1.0 - Particles.NormalizedAge)) * %s };"):format(L.S), L.color(c(AMBER, 1.4, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Impact flash 240 cm.", material = "gen_glow", life = 0.12, at = 0.1, z = 40, from = 200, to = 260, color = c(AMBER, 1.0, fade) }),
        L.emitter({ name = "NE_Cracks", comment = "1 crack.", material = "gen_crack", life = 0.7, count = 1, at = 0.1, dur = 1.1, face = "ground",
          spawn = { L.pos(0, 0, 4), disc(L, r * 0.3), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(r * 0.9), L.S),
            L.color(c(AMBER, 0.6, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Shock", comment = "Shock ring 100 cm -> the 340 edge.", material = "gen_shock", life = 0.28, at = 0.1, from = 100, to = edge, ease = "out", z = 5,
          color = c(AMBER, 0.9, fade) }),
        L.sparks({ name = "NE_Rocks", comment = "6 rocks.", count = 6, at = 0.1, z = 20, radius = 40, speed = { 200, 500 }, up = 500, drag = 1.5, life = { 0.4, 0.6 }, size = { 12, 36 },
          color = L.rgb(1.3, 0.9, 0.6, fade) }),
      },
    })
  end
end
