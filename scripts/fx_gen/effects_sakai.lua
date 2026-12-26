-- A05 酒井忠次's own effects (docs/character_pipeline/packages/sakai_tadatsugu/v3.lua): 德川四天王之首, a warrior of
-- raw strength, Mikawa courage, a flaming counter, a feigned death and a sworn duel. Blood red for his power, warm
-- gold for his courage, flame orange for the counter, pale white for the feigned death. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local RED = { 2.4, 0.3, 0.15 }
  local GOLD = { 2.6, 1.7, 0.5 }
  local FIRE = { 2.8, 1.0, 0.2 }
  local PALE = { 2.2, 2.3, 2.5 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a05w_red_aura` (Q 強悍之力, 4 s: every hit stuns). Strength welling up: a red glow glinting over his skinned body
  -- (sampled from the mesh) and red streaks rising off him; loops.
  E.a05w_might = function(L)
    return L.system({
      name = "NS_gen_a05w_might",
      comment = "A05 Q might: red glow glinting over his skinned body, red streaks rising; loops.",
      props = { "Color Tint = (1.0, 0.2, 0.1, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Glow", comment = "30 red glows a second on the body.", material = "gen_glow", life = { 0.2, 0.35 }, rate = 30, loop = "Infinite", gpu = true,
          camera = 20, sort = 1, spawn = { L.ON_BODY },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 50.0 * %s };"):format(L.S), L.color(c(RED, 1.2, PULSE)) } }),
        L.sparks({ name = "NE_Streaks", comment = "12 red streaks a second rising off him.", rate = 12, loop = "Infinite", shape = "ring", radius = 45, z = 30, speed = { 5, 20 }, up = 380,
          drag = 1.2, life = { 0.3, 0.45 }, size = { 12, 80 }, color = c(RED, 1.5, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a05w_slam_gesture` (each hit during 強悍之力, on 酒井 himself; batch114: it had no effect and drew the white
  -- placeholder disc over his head every hit). His might surging out with the blow, in the aura's own motif (red
  -- streaks rising off him): a dark under-glow, a red pulse at the chest, 8 red streaks shooting up and a few embers;
  -- 0.35 s, small (method 4: a frequent per-attack trigger, strength <= 2). Red kept near 1 (7.5: red over ~2 goes
  -- pink), every channel <= 1.8 (hdr_check.CAPPED_SYSTEMS).
  E.a05w_surge = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a05w_surge",
      comment = "A05 Q each hit, on him: dark under-glow, red chest pulse, short red streaks, orange-gold fist flare with a core, embers; 0.35 s.",
      props = { "Color Tint = (1.0, 0.2, 0.1, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 90 cm at the chest so the red reads on bright ground, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 95, camera = 30,
          sort = -1, from = 80, to = 95, color = ("float4(0.12, 0.02, 0.02, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Pulse", comment = "Red pulse 50 -> 100 cm at the chest, 0.15 s: the burst's peak.", material = "gen_alice_glow", life = 0.15, z = 100, camera = 40,
          from = 50, to = 100, color = c(RED, 0.45, fade) }),
        -- batch115 (b114 acceptance 輕: streaks the colour of his Q aura, the fist flare a small orange dot): the streaks
        -- shorter so the fist is the focus.
        L.sparks({ name = "NE_Surge", comment = "8 short red streaks shooting up off him.", count = 8, shape = "ring", radius = 30, z = 60, speed = { 20, 60 }, up = 360, drag = 2.0,
          life = { 0.16, 0.24 }, size = { 12, 60 }, color = c(RED, 0.6, fade), camera = 30 }),
        -- r2 (b114 1:1: the surge on his body read as his Q aura, red on red): the blow itself, out at his fist toward the foe
        -- (the system faces the cue's target). batch115: twice as big (140 -> 260 cm), orange-gold apart from the red aura,
        -- with a bright core.
        L.glow({ name = "NE_Fist", comment = "Orange-gold ray flare 140 -> 260 cm at his fist, 60 cm toward the foe, 0.16 s: the blow's peak.", material = "gen_flare_rays", life = 0.16, x = 60, z = 100,
          camera = 50, from = 140, to = 260, spin = true, color = ("float4(1.1, 0.42, 0.06, %s)"):format(fade) }), -- r3 (b115b raw 130-133: r2 1.75/0.8/0.18 still pale yellow): lower, so the tonemapper keeps the orange
        L.glow({ name = "NE_FistCore", comment = "Pale gold core 45 -> 30 cm at the fist, 0.08 s.", material = "gen_alice_glow", life = 0.08, x = 60, z = 100,
          camera = 55, from = 45, to = 30, color = ("float4(1.3, 0.75, 0.25, %s)"):format(fade) }),
        L.sparks({ name = "NE_Embers", comment = "5 orange embers flicked off.", count = 5, z = 100, radius = 15, speed = { 120, 260 }, up = 80, drag = 3.0, life = { 0.2, 0.35 },
          size = { 4, 10 }, material = "gen_alice_spark", color = c(FIRE, 0.55, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a05w_crit_sound` (each hit during 強悍之力, at the struck unit: stunned). A heavy blow: a red burst, a short
  -- cross of sparks and a floor ring; 0.4 s.
  E.a05w_blow = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a05w_blow",
      comment = "A05 Q stunning blow: red burst, sparks, 0.4 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.2, 0.1, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Red burst 150 cm.", material = "gen_star", life = 0.15, z = 100, camera = 40, from = 110, to = 170, spin = true, color = c(RED, 1.1, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "12 sparks.", count = 12, z = 100, radius = 15, speed = { 300, 600 }, up = 100, drag = 3.0, life = { 0.15, 0.3 }, size = { 5, 34 },
          color = c(FIRE, 1.5, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a05e_strafe_glow` (W 三河之勇: faster attacks, less damage taken). Steadfast: a gold ring at the feet and gold
  -- shield glints rising round him; loops, light.
  E.a05e_courage = function(L)
    return L.system({
      name = "NS_gen_a05e_courage",
      comment = "A05 W Mikawa courage: gold glints rising round him; loops, light. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.7, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Glints", comment = "6 gold shield glints a second rising round him.", material = "gen_shield", life = { 0.5, 0.7 }, rate = 6, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 40), ring(L, 60), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 50.0 * %s };"):format(L.S), L.color(c(GOLD, 1.5, PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a05r_flames` (E 反擊態勢: enemies within 400 burned and stunned). The counter blazes out: flames erupting round
  -- him, a fire ring to the real 400 edge, the edge held a moment, a flash and embers; 0.9 s.
  E.a05r_counter = function(L)
    local fade = L.FADE
    local r = radius(400)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a05r_counter",
      comment = "A05 E counter: flames erupting round him, fire ring to the 400 edge, edge ring, flash, embers, 0.9 s.",
      props = { "Color Tint = (1.0, 0.4, 0.08, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 380.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Fire flash 260 cm.", material = "gen_glow", life = 0.15, z = 80, camera = 35, from = 200, to = 280, color = c(FIRE, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Fire ring 120 cm -> the edge.", material = "gen_shock", life = 0.32, from = 120, to = edge, ease = "out", z = 5, color = c(FIRE, 0.9, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.5 s.", material = "gen_ring", life = 0.5, at = 0.12, from = edge * 0.95, to = edge, z = 6,
          color = c(FIRE, 1.0, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.emitter({ name = "NE_Flames", comment = "20 flames thrown out round him.", material = "gen_proc_ember_plume", life = { 0.3, 0.45 }, count = 20, dur = 1.2,
          spawn = { L.pos(0, 0, 40), ring(L, 60),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 500.0, Maximum = 900.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 150.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(FIRE, 1.0, "0.9 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "18 embers.", count = 18, z = 50, shape = "ring", radius = 70, speed = { 200, 500 }, up = 300, drag = 1.5, life = { 0.4, 0.7 },
          size = { 6, 30 }, color = c(FIRE, 1.5, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a05d_die_gesture` (忠之極意: the feigned death, 2 s, invulnerable). Playing dead: pale wisps rising off his
  -- skinned body (sampled from the mesh) like a soul half gone, and a dim pale ring; loops.
  E.a05d_feign = function(L)
    return L.system({
      name = "NS_gen_a05d_feign",
      comment = "A05 passive feigned death: pale wisps rising off his skinned body, loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.85, 0.9, 1.0, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Wisps", comment = "12 pale wisps a second off his body.", material = "gen_proc_earth_ash", life = { 0.6, 0.9 }, rate = 12, loop = "Infinite", gpu = true,
          camera = 15, spawn = { L.ON_BODY, SPIN, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 90.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(30.0, 70.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(PALE, 0.5, "0.5 * " .. PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a05t_aura` (R 誓伐狀: on both the sworn enemy's mark and his own oath). The duel: a crimson oath ring with a pulse at
  -- the feet (a turning seal read too faint on the grass), a faint crimson column over the unit and motes drifting up; loops. The same look on both ends pairs them.
  E.a05t_oath = function(L)
    return L.system({
      name = "NS_gen_a05t_oath",
      comment = "A05 R sworn duel: crimson oath ring and pulse at the feet, faint crimson column, motes rising; loops (on both ends).",
      props = { "Color Tint = (1.0, 0.2, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 420.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Crimson oath ring 190 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 180, to = 200, z = 4,
          color = c(RED, 1.4, "0.9 * " .. PULSE) }),
        L.ground({ name = "NE_Pulse", comment = "Crimson pulse 80 -> 220 cm, about once a second.", material = "gen_shock", life = 0.6, rate = 1.2, loop = "Infinite", from = 80, to = 220,
          ease = "out", z = 5, color = c(RED, 1.0, L.FADE) }),
        L.emitter({ name = "NE_Column", comment = "Faint crimson column 130 x 340 cm.", material = "gen_streak", life = 0.6, rate = 3, loop = "Infinite", camera = 10, sort = -1,
          spawn = { L.pos(0, 0, 170) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(130.0, 340.0) * %s };"):format(L.S), L.color(c(RED, 0.9, "0.5 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "4 crimson motes a second rising.", rate = 4, loop = "Infinite", shape = "ring", radius = 50, z = 20, speed = { 5, 20 }, up = 260,
          drag = 1.0, life = { 0.5, 0.8 }, size = { 6, 30 }, color = c(RED, 1.5, L.FADE), camera = 25 }),
      },
    })
  end
end
