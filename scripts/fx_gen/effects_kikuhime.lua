-- B11 菊姬's own effects (docs/character_pipeline/packages/kikuhime/v3.lua): a kunoichi of cherry blossom and crow:
-- the cherry rain, breath control, the interception and the crow raid. Sakura pink for her arts, crow black-violet for
-- the raid and the interception, soft green for the breath's healing. Same units and rules as effects.lua (hero
-- centimetres, User.Scale).
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SAKURA = { 2.6, 1.1, 1.7 }
  local CROW = { 1.1, 0.6, 1.8 }
  local HEAL = { 0.9, 2.5, 1.2 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  -- `b11t_echo_slam_gesture` (R 極限體術・鴉襲: the wind-up of her critical, on 菊姬; batch114: no effect, the white
  -- placeholder disc, lost on her white robe). The crow gathering (method 4: dark and drawing in; strength <= 2): a crow
  -- black-violet under-glow, a violet halo closing 140 -> 50 cm, 5 dark feathers flicked off and a small sakura glint;
  -- 0.3 s. Dark first, so it reads on her white robe. Every channel <= 1.8.
  E.b11t_windup = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b11t_windup",
      comment = "B11 R crow-raid crit wind-up, on her: crow under-glow, violet halo closing in, dark feathers, sakura glint; 0.3 s, lean.",
      props = { "Color Tint = (0.6, 0.35, 1.0, 1.0)" },
      dur = 0.45,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Crow black-violet under-glow 110 cm, 0.28 s.", material = "gen_alice_dark", life = 0.28, z = 110, camera = 30, sort = -1, from = 110, to = 95,
          color = ("float4(0.05, 0.02, 0.09, 0.55 * %s)"):format(fade) }),
        L.glow({ name = "NE_Gather", comment = "Violet halo closing 140 -> 50 cm, 0.25 s.", material = "gen_alice_glow", life = 0.25, z = 115, camera = 35, from = 140, to = 50,
          color = c(CROW, 0.6, PULSE) }),
        L.sparks({ name = "NE_Feathers", comment = "5 dark crow feathers flicked off.", count = 5, z = 120, radius = 20, speed = { 120, 240 }, up = 60, drag = 2.5, life = { 0.2, 0.3 }, size = { 8, 30 },
          color = ("float4(0.15, 0.08, 0.25, %s)"):format(fade), camera = 45 }),
        L.glow({ name = "NE_Glint", comment = "Sakura glint 35 cm, 0.08 s: the peak.", material = "gen_alice_star4", life = 0.08, z = 120, camera = 50, from = 35, to = 25, spin = true,
          color = c(SAKURA, 0.6, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b11w_spray` (Q 櫻雨 on her: every visible enemy in range is struck). A storm of petals bursting out round her,
  -- a pink flash and a ring; 0.8 s.
  E.b11w_rain = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b11w_rain",
      comment = "B11 Q cherry rain at her: storm of petals bursting out, pink flash, ring, 0.8 s.",
      props = { "Color Tint = (1.0, 0.45, 0.7, 1.0)" },
      dur = 1.1,
      bounds = "box(-500.0, -500.0, -20.0, 500.0, 500.0, 400.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Pink flash 200 cm.", material = "gen_glow", life = 0.2, z = 110, camera = 40, from = 150, to = 220, color = c(SAKURA, 0.7, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 -> 400 cm.", material = "gen_shock", life = 0.35, from = 80, to = 400, ease = "out", z = 4, color = c(SAKURA, 0.7, fade) }),
        L.sparks({ name = "NE_Petals", comment = "30 petals thrown out and drifting.", count = 30, z = 120, shape = "ring", radius = 40, speed = { 250, 550 }, up = 120, drag = 2.0,
          life = { 0.5, 0.8 }, size = { 10, 30 }, material = "gen_star", color = c(SAKURA, 1.2, fade), camera = 30 }),
      },
    })
  end

  -- `b11w_hit` (each enemy struck by the cherry rain). Lean: a pink cut flash and a few petals; 0.35 s.
  E.b11w_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b11w_hit",
      comment = "B11 Q cherry rain hit: pink cut flash, petals, 0.35 s; lean.",
      props = { "Color Tint = (1.0, 0.45, 0.7, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Cut 140 cm.", material = "gen_cut_cross", life = 0.18, z = 100, camera = 45, from = 110, to = 150, spin = true, color = c(SAKURA, 1.1, fade) }),
        L.sparks({ name = "NE_Petals", comment = "6 petals.", count = 6, z = 100, radius = 15, speed = { 120, 260 }, up = 60, drag = 2.5, life = { 0.25, 0.4 }, size = { 8, 22 },
          material = "gen_star", color = c(SAKURA, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b11e_shell` (E 調息 channel on her). Breath control: a faint pink shell round her and petals drifting up; loops.
  E.b11e_breath = function(L)
    return L.system({
      name = "NS_gen_b11e_breath",
      comment = "B11 E breath control: faint pink shell round her, petals drifting up; loops.",
      props = { "Color Tint = (0.75, 0.35, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Shell 180 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 175, to = 185, color = c(SAKURA, 0.5, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Petals", comment = "5 petals a second drifting up.", rate = 5, loop = "Infinite", z = 20, shape = "ring", radius = 50, speed = { 5, 15 }, up = 120, drag = 1.0,
          life = { 0.6, 0.9 }, size = { 8, 20 }, material = "gen_star", color = c(SAKURA, 1.1, L.FADE), camera = 25 }),
      },
    })
  end

  -- `b11e_troll_priest_heal` (the breath's healing on her). A soft green-pink glow rising and motes; 0.8 s.
  E.b11e_heal = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b11e_heal",
      comment = "B11 E breath heal: soft green glow rising, pink and green motes, 0.8 s.",
      props = { "Color Tint = (0.3, 1.0, 0.4, 1.0)" },
      dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Green glow 150 cm.", material = "gen_glow", life = 0.6, z = 100, camera = 30, from = 120, to = 160, color = c(HEAL, 0.5, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "12 motes rising.", count = 12, z = 30, shape = "ring", radius = 50, speed = { 10, 30 }, up = 220, drag = 1.0, life = { 0.5, 0.8 },
          size = { 6, 22 }, color = c(HEAL, 1.2, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b11r_viper_poison_debuff` (R 截殺術: the target held for 0.75 s). Crow feathers pinning it: a dark violet ring and
  -- feathers turning at its feet; loops.
  E.b11r_pin = function(L)
    return L.system({
      name = "NS_gen_b11r_pin",
      comment = "B11 R interception pin: crow feathers turning at its feet; loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.5, 0.3, 0.9, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 200.0)",
      emitters = {
        L.emitter({ name = "NE_Feathers", comment = "3 feathers orbiting 60 cm out.", material = "gen_crescent", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 20,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 2.0944 + Particles.Age * 5.0) * 60.0, sin(float(Particles.UniqueID) * 2.0944 + Particles.Age * 5.0) * 60.0, 30.0) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 45.0 * %s };"):format(L.S), L.color(c(CROW, 1.1, "1.0")) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b11f_blade_glow` (F 鴉襲 wind-up, attached to her). A dark blade glint at her hand; 0.4 s.
  E.b11f_glint = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b11f_glint",
      comment = "B11 F crow raid wind-up: dark violet blade glint at her hand, 0.4 s.",
      props = { "Color Tint = (0.5, 0.3, 0.9, 1.0)" },
      dur = 0.6,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Glint", comment = "Glint star 80 cm.", material = "gen_star", life = 0.3, z = 110, camera = 40, from = 50, to = 90, spin = true, color = c(CROW, 1.3, fade) }),
      },
    })
  end

  -- `b11f_cast_sounds` (the crow raid blink). A burst of crow feathers scattering where she leaves; 0.5 s.
  E.b11f_crows = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b11f_crows",
      comment = "B11 F crow raid blink: crow feathers scattering, dark violet flash, 0.5 s.",
      props = { "Color Tint = (0.5, 0.3, 0.9, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Dark flash 150 cm.", material = "gen_glow", life = 0.16, z = 100, camera = 40, from = 110, to = 160, color = c(CROW, 0.8, fade) }),
        L.sparks({ name = "NE_Feathers", comment = "14 feathers scattering.", count = 14, z = 100, radius = 30, speed = { 200, 400 }, up = 120, drag = 2.0, life = { 0.35, 0.55 },
          size = { 12, 34 }, material = "gen_crescent", color = c(CROW, 1.1, fade), camera = 30 }),
      },
    })
  end
end
