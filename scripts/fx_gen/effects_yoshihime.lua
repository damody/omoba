-- B33 最上義姬's own effects (docs/character_pipeline/packages/mogami_yoshihime/v3.lua): the spider princess: a
-- corrosive arrow, a spider web, miasma blades and a spider that drops on its prey. Miasma violet-green for the arrows
-- and the blades, web silver-white for the web. Same units and rules as effects.lua (hero centimetres, User.Scale). The
-- poison and the spider bite's slow keep the shared looks. A `to` cue is drawn at its source.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local MIASMA = { 1.8, 0.7, 2.6 }
  local VENOM = { 1.0, 2.6, 0.7 }
  local WEB = { 2.4, 2.4, 2.6 }
  -- batch112 (patrol, acceptance batch111: the R web read as flat pure-white strips, no light and dark, no rhythm): R's
  -- web drew cut_cross, four slash blades. It draws fx_spider_web now, a ramp orb web (R heat, G opacity): spokes
  -- brightening to the hub, capture rings widening outward and alternating bright and dim, darker outer rings, dew beads
  -- white at the crossings and a dark outline on every thread; the colour is the ramp tint, pale violet, ≤ 1.0.
  local WEB_T = { 0.55, 0.3, 1.0 } -- h7c: 0.8/0.65 washed every thread to pale lavender; batch113 (acceptance 輕: no light/dark seen): deeper, and drawn at 0.6 (WEB_K) so the dim rings go mid-deep violet while the dew beads stay pale
  local WEB_K = 0.6
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  -- `b33t_spider_attack_gesture` (R 蜘蛛纏身: each bite of the spider, on the spider; it bites every 0.1 s, about 97 a
  -- match; batch114: no effect, the white placeholder disc). Strength 1 and shorter than the 0.1 s between bites
  -- (method 4, periodic cues): a 30 cm venom-green glint and 3 motes, 0.08 s. Every channel <= 1.8.
  E.b33t_bite = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b33t_bite",
      comment = "B33 R spider bite, on the spider: venom-green glint, motes; 0.08 s, tiny (it bites every 0.1 s).",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      dur = 0.2,
      bounds = "box(-80.0, -80.0, -20.0, 80.0, 80.0, 120.0)",
      emitters = {
        L.glow({ name = "NE_Glint", comment = "Venom-green glint 30 cm, 0.08 s.", material = "gen_alice_star4", life = 0.08, z = 40, camera = 40, from = 30, to = 20, spin = true,
          color = c(VENOM, 0.6, fade) }),
        L.sparks({ name = "NE_Motes", comment = "3 venom motes.", count = 3, z = 40, radius = 6, speed = { 60, 120 }, up = 20, drag = 3.0, life = { 0.06, 0.08 }, size = { 2, 8 },
          material = "gen_alice_spark", color = c(VENOM, 0.6, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b33w_bow_glow` / `b33e_bow_glow` (the bow drawn while she aims). Lean: a glow at her hands and motes drawn in;
  -- 0.5 s.
  local function bow(L, name, comment, col)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(col[1] / 3, col[2] / 3, col[3] / 3) },
      dur = 0.7,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 110 cm at her hands.", material = "gen_glow", life = 0.45, z = 120, camera = 60, from = 70, to = 120, color = c(col, 0.9, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "8 motes.", count = 8, z = 120, shape = "ring", radius = 60, speed = { 20, 50 }, up = 20, drag = 1.0, life = { 0.3, 0.45 }, size = { 5, 14 },
          color = c(col, 1.2, fade), camera = 60 }),
      },
    })
  end
  E.b33w_bow = function(L) return bow(L, "NS_gen_b33w_bow", "B33 Q bow drawn: violet glow at her hands, motes, 0.5 s; lean.", MIASMA) end
  E.b33e_bow = function(L) return bow(L, "NS_gen_b33e_bow", "B33 W bow drawn: web-white glow at her hands, motes, 0.5 s; lean.", WEB) end

  -- `b33w_arrow` (Q corrosive arrow in flight). A venom-green head and a dripping violet trail; loops.
  E.b33w_arrow = function(L)
    return L.system({
      name = "NS_gen_b33w_arrow",
      comment = "B33 Q corrosive arrow in flight: venom-green head, violet drip trail; loops.",
      props = { "Color Tint = (0.33, 0.87, 0.23, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Head 70 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 70, to = 70, color = c(VENOM, 1.0, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "14 drops a second left behind.", rate = 14, loop = "Infinite", world = true, z = 110, radius = 10, speed = { 5, 15 }, up = -60, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 6, 18 }, color = c(MIASMA, 1.1, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b33e_web_projectile` (W web in flight). A spinning web disc and silver threads; loops.
  E.b33e_web_bolt = function(L)
    return L.system({
      name = "NS_gen_b33e_web_bolt",
      comment = "B33 W web in flight: spinning web disc, silver threads; loops.",
      props = { "Color Tint = (0.8, 0.8, 0.87, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Web", comment = "Web disc 110 cm.", material = "gen_cut_cross", life = 0.1, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 110, to = 110, spin = true, color = c(WEB, 0.9, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "10 threads a second left behind.", rate = 10, loop = "Infinite", world = true, z = 110, radius = 12, speed = { 5, 15 }, drag = 1.0,
          life = { 0.2, 0.3 }, size = { 5, 14 }, color = c(WEB, 1.0, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b33e_web_fx` (W web root on it). A web spread on the ground at its feet and silver threads round it; loops.
  E.b33e_web = function(L)
    return L.system({
      name = "NS_gen_b33e_web",
      comment = "B33 W web root: web 200 cm on the ground at its feet, loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.8, 0.8, 0.87, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.ground({ name = "NE_Web", comment = "Web 200 cm.", material = "gen_cut_cross", life = 1.0, rate = 1.5, loop = "Infinite", from = 195, to = 205, z = 4, color = c(WEB, 0.8, "0.8 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b33r_orb_projectile` (E miasma blades on her). Three violet orbs circling her and a mist; loops.
  E.b33r_miasma = function(L)
    return L.system({
      name = "NS_gen_b33r_miasma",
      comment = "B33 E miasma illusion: 3 violet orbs circling her, motes; loops.",
      props = { "Color Tint = (0.6, 0.23, 0.87, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Orbs", comment = "3 orbs orbiting 70 cm out.", material = "gen_glow", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 30,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.0) * 70.0, sin(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.0) * 70.0, 100.0) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 45.0 * %s };"):format(L.S), L.color(c(MIASMA, 1.1, "1.0")) } }),
        L.sparks({ name = "NE_Motes", comment = "5 motes a second.", rate = 5, loop = "Infinite", z = 60, radius = 50, speed = { 5, 15 }, up = 80, drag = 1.0, life = { 0.5, 0.8 },
          size = { 6, 16 }, color = c(MIASMA, 1.1, L.FADE), camera = 25 }),
      },
    })
  end

  -- `b33r_splash_projectile` (the miasma splash from the struck foe to each foe within 400, drawn at the struck foe).
  -- Lean: a violet burst and a small ring; 0.4 s.
  E.b33r_splash = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b33r_splash",
      comment = "B33 E miasma splash: violet burst, 0.4 s; lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.6, 0.23, 0.87, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Burst 120 cm.", material = "gen_glow", life = 0.2, z = 100, camera = 40, from = 90, to = 130, color = c(MIASMA, 1.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b33t_web_ground` (R the web cast at her feet). A great web spreading on the ground; 1.5 s.
  E.b33t_web_ground = function(L)
    return L.system({
      name = "NS_gen_b33t_web_ground",
      comment = "B33 R web on the ground: web 120 -> 360 cm, 1.5 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.8, 0.8, 0.87, 1.0)" },
      dur = 1.8,
      bounds = "box(-400.0, -400.0, -20.0, 400.0, 400.0, 200.0)",
      emitters = {
        L.ground({ name = "NE_Web", comment = "Web 120 -> 360 cm.", material = "fx_spider_web", life = 1.5, from = 120, to = 360, ease = "out", z = 4, color = c(WEB_T, WEB_K, PULSE) }),
      },
    })
  end

  -- `b33t_spider_fall` (the spider leaves its prey). A violet-green puff and legs of venom; 0.5 s.
  E.b33t_fall = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b33t_fall",
      comment = "B33 R spider leaves: violet puff, venom drops, 0.5 s.",
      props = { "Color Tint = (0.6, 0.23, 0.87, 1.0)" },
      dur = 0.7,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Puff", comment = "Puff 160 cm.", material = "gen_proc_wind_mist", life = 0.4, z = 80, camera = 30, from = 100, to = 170, color = c(MIASMA, 0.7, fade) }),
        L.sparks({ name = "NE_Drops", comment = "10 venom drops.", count = 10, z = 100, radius = 20, speed = { 100, 220 }, up = 100, drag = 2.0, life = { 0.3, 0.45 }, size = { 5, 16 },
          color = c(VENOM, 1.1, fade), camera = 30 }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `b33e_impact_sound` (E web bolt lands, at the struck unit; batch115: no effect, the red placeholder disc). The web
  -- bursting over it (strength 2; the web left on it stays NS_gen_b33e_web): a dark under-glow, a lavender-white
  -- splat 80 -> 115 cm, 6 thread streaks flung out; 0.3 s. No ring (a hit). b33 is in hdr_check.CAPPED.
  E.b33e_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b33e_hit",
      comment = "B33 E web bolt hit, on the foe: orb web bursting open, small splat core, thread streaks; 0.3 s, lean.",
      props = { "Color Tint = (0.8, 0.8, 0.87, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        -- batch116 (b115 acceptance 中: a dark grey glow bigger than his head, and no web to be seen, raw 373-374): no
        -- dark layer; the web itself is the batch113 orb web (fx_spider_web, WEB_T at WEB_K), bursting open 60 -> 140 cm.
        L.glow({ name = "NE_Web", comment = "Orb web bursting open 60 -> 140 cm, turned at random, 0.28 s.", material = "fx_spider_web", life = 0.28, z = 100, camera = 45, from = 60, to = 140, spin = true,
          color = c(WEB_T, WEB_K * 1.3, fade) }),
        L.glow({ name = "NE_Splat", comment = "Small lavender splat core 45 -> 30 cm, 0.1 s.", material = "gen_alice_flare_01", life = 0.1, z = 100, camera = 50, from = 45, to = 30, spin = true,
          color = ("float4(1.0, 0.8, 1.5, 0.8 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Threads", comment = "6 thread streaks flung out.", count = 6, z = 100, radius = 10, speed = { 200, 360 }, up = 20, drag = 3.0,
          life = { 0.15, 0.25 }, size = { 3, 40 }, material = "gen_streak", color = ("float4(1.3, 1.15, 1.75, 0.8 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

  -- `b33t_spider_run_gesture` (R spiderling running to its victim, on the spider; batch115: no effect, the white
  -- placeholder disc). Tiny (strength 1): 3 violet dust puffs at its feet and 3 venom dots; 0.2 s.
  E.b33t_skitter = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b33t_skitter",
      comment = "B33 R spiderling running, on it: violet dust puffs at its feet, venom dots; 0.2 s, tiny.",
      props = { "Color Tint = (0.6, 0.23, 0.87, 1.0)" },
      dur = 0.3,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.sparks({ name = "NE_Dust", comment = "3 violet dust puffs at its feet.", count = 3, z = 5, radius = 15, speed = { 40, 90 }, up = 15, drag = 3.0,
          life = { 0.15, 0.22 }, size = { 14, 30 }, material = "gen_proc_wind_mist", color = ("float4(0.6, 0.3, 0.8, 0.45 * %s)"):format(fade), camera = 20 }),
        L.sparks({ name = "NE_Dots", comment = "3 venom dots.", count = 3, z = 15, radius = 10, speed = { 40, 100 }, up = 30, drag = 3.0,
          life = { 0.1, 0.18 }, size = { 3, 8 }, material = "gen_alice_spark", color = ("float4(0.6, 1.7, 0.45, 0.8 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

  -- `b33w_impact_sound` (W poison arrow lands, at the struck unit; batch115: no effect, the red placeholder disc). The
  -- venom splashing (strength 2): a dark under-glow, a venom-green flash 50 -> 95 cm, 8 green droplets thrown up
  -- and falling, a small glint; 0.3 s. No ring (a hit). b33 is in hdr_check.CAPPED.
  E.b33w_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b33w_hit",
      comment = "B33 W poison arrow hit, on the foe: dark under-glow, venom-green flash, droplets, glint; 0.3 s, lean.",
      props = { "Color Tint = (0.33, 0.87, 0.23, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 100 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 100, camera = 30, sort = -1, from = 85, to = 100,
          color = ("float4(0.02, 0.06, 0.02, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Flash", comment = "Venom-green flash 50 -> 95 cm, 0.16 s.", material = "gen_alice_glow", life = 0.16, z = 100, camera = 45, from = 50, to = 95,
          color = ("float4(0.6, 1.7, 0.45, 0.85 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Drops", comment = "8 green droplets thrown up and falling.", count = 8, z = 100, radius = 10, speed = { 100, 220 }, up = 160, drag = 1.0,
          life = { 0.22, 0.34 }, size = { 4, 14 }, material = "gen_alice_spark", color = ("float4(0.55, 1.7, 0.4, 0.9 * %s)"):format(fade), camera = 40 }),
        L.glow({ name = "NE_Glint", comment = "Green glint 30 cm, 0.08 s.", material = "gen_alice_star4", life = 0.08, z = 100, camera = 50, from = 30, to = 22, spin = true,
          color = ("float4(0.7, 1.75, 0.5, 1.0 * %s)"):format(fade) }),
      },
    })
  end

end
