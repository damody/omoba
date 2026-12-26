-- A27 柴田勝家's own effects (docs/character_pipeline/packages/shibata_katsuie/v3.lua): 「鬼柴田」, the demon of
-- the Oda vanguard: illusions that advance, the Shibata war banner, the way of the warrior's crits, a tyrant's hammer
-- and the demon Shibata. Gold for the banner, heavy bronze for the hammer and crits, oni red-violet for the demon
-- form. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78
-- hero centimetres. The hammer's stun keeps the shared stun.
local function radius(units) return units * 100 / 78 end

local F = require("fx_gen.forms")

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local GOLD = { 2.6, 1.9, 0.6 }
  local BRONZE = { 2.4, 1.3, 0.55 }
  local ONI = { 2.3, 0.3, 0.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a27ee_gold_shine` (W 柴田家戰旗: allies near the banner attack faster; many carry it). Lean: gold glints rising
  -- round the ally and a faint gold ring; loops.
  E.a27e_banner = function(L)
    return L.system({
      name = "NS_gen_a27e_banner",
      comment = "A27 W war banner haste: gold glints rising round the ally, loops, lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.sparks({ name = "NE_Glints", comment = "5 gold glints a second rising.", rate = 5, loop = "Infinite", z = 20, shape = "ring", radius = 45, speed = { 5, 15 }, up = 160, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 6, 26 }, material = "gen_star", color = c(GOLD, 1.1, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a27r_crit_sound` (E 武者之道 crit on the target). A heavy cleave: a bronze crescent, a crack-ring on the floor and
  -- sparks; 0.45 s.
  E.a27r_cleave = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a27r_cleave",
      comment = "A27 E warrior crit: heavy bronze crescent, sparks, 0.45 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.55, 0.25, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cleave", comment = "Bronze crescent 200 cm.", material = "gen_crescent", life = 0.2, z = 100, camera = 40, from = 160, to = 210, spin = true, color = c(BRONZE, 1.1, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "12 sparks.", count = 12, z = 100, radius = 15, speed = { 250, 550 }, up = 80, drag = 3.0, life = { 0.12, 0.28 }, size = { 5, 30 },
          color = c(GOLD, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a27r_echo_slam_gesture` (E 武者之道: the wind-up of a critical, on 柴田; batch114: it had no effect and drew the
  -- white placeholder disc over his head). The blow gathering before it lands (method 4: wind-up is dark and drawing
  -- in; a passive trigger, strength <= 2): a dark under-glow, a bronze halo closing 150 -> 60 cm, a bronze crescent
  -- where the weapon is raised and a few gold glints; 0.3 s. Every channel <= 1.8 (hdr_check.CAPPED_SYSTEMS); the
  -- crit on the foe stays NS_gen_a27r_cleave.
  E.a27r_windup = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a27r_windup",
      comment = "A27 E crit wind-up, on him: dark under-glow, bronze halo closing in, raised bronze crescent, gold glints; 0.3 s, lean.",
      props = { "Color Tint = (1.0, 0.55, 0.25, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 110 cm, 0.28 s.", material = "gen_alice_dark", life = 0.28, z = 110, camera = 30, sort = -1, from = 110, to = 95,
          color = ("float4(0.1, 0.05, 0.02, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Gather", comment = "Bronze halo closing 150 -> 60 cm, 0.25 s: the blow drawing in.", material = "gen_alice_glow", life = 0.25, z = 110, camera = 35, from = 150, to = 60,
          color = c(BRONZE, 0.5, PULSE) }),
        L.glow({ name = "NE_Raise", comment = "Bronze crescent 80 -> 110 cm where the weapon is raised, turned at random, 0.22 s.", material = "gen_crescent", life = 0.22, z = 140, camera = 45,
          from = 80, to = 110, spin = true, color = c(BRONZE, 0.6, fade) }),
        L.sparks({ name = "NE_Glints", comment = "6 gold glints.", count = 6, z = 130, radius = 25, speed = { 60, 140 }, up = 60, drag = 3.0, life = { 0.15, 0.28 }, size = { 4, 14 },
          material = "gen_alice_spark", color = c(GOLD, 0.6, fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a27d_hammer` (D 暴虐之鎚: the hammer thrown at a target). A spinning bronze hammer glow with a gold rim and a
  -- trail of sparks; loops while it flies.
  E.a27d_hammer = function(L)
    return L.system({
      name = "NS_gen_a27d_hammer",
      comment = "A27 D tyrant hammer in flight: spinning bronze glow with a gold rim, spark trail; loops.",
      props = { "Color Tint = (1.0, 0.55, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Bronze glow 110 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 30, from = 110, to = 110, color = c(BRONZE, 1.0, "1.0") }),
        L.glow({ name = "NE_Spin", comment = "Spinning gold crescent 120 cm.", material = "gen_crescent", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 35, from = 120, to = 120, spin = true,
          color = c(GOLD, 1.2, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "14 sparks a second left behind.", rate = 14, loop = "Infinite", world = true, z = 100, radius = 20, speed = { 10, 30 }, drag = 1.0,
          life = { 0.15, 0.3 }, size = { 5, 30 }, color = c(GOLD, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a27d_impact` (the hammer lands: stun). A crushing hammer blow: a bronze flash, a floor crack, a ring and dust;
  -- 0.6 s.
  E.a27d_impact = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a27d_impact",
      comment = "A27 D hammer impact: bronze flash, floor crack, dust, sparks, 0.6 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.55, 0.25, 1.0)" },
      dur = 0.9,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Bronze flash 200 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 40, from = 150, to = 220, color = c(BRONZE, 0.9, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Crack 220 cm.", material = "gen_crack", life = 0.55, count = 1, dur = 0.9, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 220.0 * %s };"):format(L.S), L.color(c(BRONZE, 0.7, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.sparks({ name = "NE_Dust", comment = "14 dust streaks.", count = 14, z = 15, shape = "ring", radius = 40, speed = { 250, 500 }, up = 200, drag = 2.5, life = { 0.25, 0.45 },
          size = { 8, 40 }, color = L.rgb(1.2, 1.05, 0.85, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 gold sparks.", count = 10, z = 80, radius = 15, speed = { 300, 600 }, up = 120, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 28 },
          color = c(GOLD, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a27t_aura` (R 鬼柴田: the demon form for 20-28 s). Oni: red-violet flames licking up round him, a dark oni sigil
  -- at his feet and embers; loops.
  E.a27t_oni = function(L)
    return L.system({
      name = "NS_gen_a27t_oni",
      comment = "A27 R oni shibata: red-violet flames round him, dark oni sigil at his feet, embers; loops.",
      props = { "Color Tint = (1.0, 0.15, 0.4, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "12 red-violet flame tongues a second.", material = "gen_proc_ember_plume", life = { 0.4, 0.6 }, rate = 12, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 50), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(90.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(ONI, 0.9, PULSE)) } }),
        L.emitter({ name = "NE_Sigil", comment = "Oni sigil 200 cm.", material = "gen_arcane", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -45.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 200.0 * %s };"):format(L.S), L.color(c(ONI, 0.8, "0.7 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "6 embers a second.", rate = 6, loop = "Infinite", z = 120, radius = 45, speed = { 20, 50 }, up = 150, drag = 1.0, life = { 0.3, 0.5 },
          size = { 5, 22 }, color = c(ONI, 1.4, L.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a27e_banner_broken` / `a27e_banner_expired` (W 柴田家戰旗: the end of the banner; coordinator 2026-12-26: it used to
  -- vanish between two frames). The banner itself is a model that om-cue's topple.rs keeps drawing: struck down it falls
  -- over toward +y in 0.28 s, run out it sinks straight down. Here only the dust, the splinters and the scraps of cloth;
  -- no flash, so neither reads as a spell. The two motions differ, not the colours.
  local LAST = "saturate((1.0 - Particles.NormalizedAge) * 3.0)"
  local PUFF = "saturate(Particles.NormalizedAge * 8.0) * saturate(1.6 * pow(1.0 - Particles.NormalizedAge, 1.2))"
  local DOWN = 0.26 -- 旗子碰地

  -- 貼地的塵土；at 是什麼時候揚起，y 是往倒下的方向多遠，radius 是散開多大。
  local function dust(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_mist", life = o.life, count = o.count, at = o.at, dur = 0.85, camera = 6,
      spawn = { L.pos(-0.35 * (o.y or 0), o.y or 0, 14),
        ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %d.0, DiscCoverage = 1.0);"):format(o.radius),
        ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %d.0, Maximum = %d.0));"):format(o.speed * 0.4, o.speed) },
      update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", F.SOLVE,
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * lerp(-40.0, 40.0, frac(Particles.MaterialRandom * 5.7)) };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 0.75) * lerp(%d.0, %d.0, sqrt(Particles.NormalizedAge)) * %s };"):format(o.size[1], o.size[2], L.S),
        L.color(("float4(0.2, 0.148, 0.092, %s * %s)"):format(o.alpha, PUFF)) } })
  end
  E.a27e_banner_broken = function(L)
    return L.system({
      name = "NS_gen_a27e_banner_broken",
      comment = "A27 W war banner struck down (the banner itself topples, a model): black splinters where the pole snaps, scraps of the cloth, a puff at the foot and dust along it as it hits the ground at 0.26 s; the dust gone by 0.8 s, no flash.",
      dur = 0.85, bounds = "box(-350.0, -350.0, -20.0, 350.0, 400.0, 420.0)",
      emitters = {
        dust(L, { name = "NE_Foot", comment = "16 puffs where the pole breaks out of the ground.", count = 16, radius = 26, speed = 150, size = { 100, 180 }, life = { 0.4, 0.55 }, alpha = "1.0" }),
        dust(L, { name = "NE_Fall", comment = "46 puffs round the banner as it lands.", at = DOWN, count = 46, y = 125, radius = 105, speed = 130, size = { 120, 210 }, life = { 0.4, 0.55 }, alpha = "1.0" }),
        F.fling({ name = "NE_Splinters", comment = "16 black splinters from the break near the foot.", material = "gen_shape_rock", count = 16, dur = 0.85, z = 45, radius = 12, speed = { 200, 460 }, up = 210, gravity = 1000, drag = 1.2,
          keep = true, size = { 13, 42 }, life = { 0.35, 0.5 }, camera = 12, color = ("float4(0.035, 0.028, 0.022, %s)"):format(LAST) }),
        F.fling({ name = "NE_Cloth", comment = "6 scraps of the cream cloth, slow and turning.", material = "gen_shape_rock", count = 6, dur = 0.85, z = 170, radius = 30, speed = { 80, 200 }, up = 120, gravity = 420, drag = 2.2,
          tumble = 260, keep = true, size = { 24, 30 }, life = { 0.45, 0.6 }, camera = 12, color = ("float4(float3(0.4, 0.31, 0.17) * lerp(0.7, 1.1, frac(Particles.MaterialRandom * 5.3)), %s)"):format(LAST) }),
      },
    })
  end

  E.a27e_banner_expired = function(L)
    return L.system({
      name = "NS_gen_a27e_banner_expired",
      comment = "A27 W war banner run out after 20 s (the banner itself sinks straight down, a model): a thin ring of dust at the foot, nothing breaks; 0.5 s.",
      dur = 0.85, bounds = "box(-350.0, -350.0, -20.0, 350.0, 350.0, 420.0)",
      emitters = {
        dust(L, { name = "NE_Foot", comment = "14 thin puffs at the foot as it sinks.", count = 14, radius = 34, speed = 90, size = { 90, 150 }, life = { 0.4, 0.55 }, alpha = "0.6" }),
      },
    })
  end
end
