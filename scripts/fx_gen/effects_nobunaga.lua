-- A25 織田信長's own effects (docs/character_pipeline/packages/oda_nobunaga/v3.lua): 「第六天魔王」, the demon
-- king: a lure of lightning that pierces a line, calamity thorns, a pressing crit, a crimson barrier whirlwind that
-- throws off small tornadoes, and Tenka Fubu when he kills a hero. Crimson and black for the demon king, violet-white
-- for his lightning, gold for Tenka Fubu. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius
-- of R game units is R * 100 / 78 hero centimetres. The small tornado cue carries `to`, so it moves by a constant
-- velocity only (inventory batches 48 and 61). a25d_message (sent to everyone, no position) and a25t_title keep their
-- shared looks; the thorns' stun keeps the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local CRIMSON = { 2.6, 0.2, 0.3 }
  local VOLT = { 1.9, 1.5, 2.8 }
  local GOLD = { 2.6, 1.9, 0.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  -- `a25r_slam_gesture` (passive 壓切: the wind-up of his pressing critical, on 信長; batch114: no effect, the white
  -- placeholder disc). The demon king bearing down (method 4: wind-up is dark and drawing in; a passive trigger,
  -- strength <= 2): a dark crimson under-glow, a crimson halo closing 150 -> 60 cm, a crimson crescent where the blade
  -- is raised and a few violet-white sparks of his lightning; 0.3 s. Red kept near 1 (7.5), every channel <= 1.8.
  E.a25r_windup = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a25r_windup",
      comment = "A25 passive pressing-crit wind-up, on him: dark crimson under-glow, crimson halo closing in, raised crescent, violet-white sparks; 0.3 s, lean.",
      props = { "Color Tint = (1.0, 0.1, 0.15, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark crimson under-glow 110 cm, 0.28 s.", material = "gen_alice_dark", life = 0.28, z = 110, camera = 30, sort = -1, from = 110, to = 95,
          color = ("float4(0.12, 0.01, 0.02, 0.5 * %s)"):format(fade) }),
        L.glow({ name = "NE_Gather", comment = "Crimson halo closing 150 -> 60 cm, 0.25 s.", material = "gen_alice_glow", life = 0.25, z = 110, camera = 35, from = 150, to = 60,
          color = c(CRIMSON, 0.4, PULSE) }),
        L.glow({ name = "NE_Raise", comment = "Crimson crescent 80 -> 110 cm where the blade is raised, turned at random, 0.22 s.", material = "gen_crescent", life = 0.22, z = 140, camera = 45,
          from = 80, to = 110, spin = true, color = c(CRIMSON, 0.42, fade) }),
        L.sparks({ name = "NE_Volt", comment = "6 violet-white sparks.", count = 6, z = 130, radius = 25, speed = { 80, 180 }, up = 60, drag = 3.0, life = { 0.12, 0.25 }, size = { 4, 16 },
          material = "gen_alice_spark", color = c(VOLT, 0.6, fade), camera = 45 }),
      },
    })
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a25w_cast` (Q 導雷 cast). Lightning gathered in his hand: a violet-white flash, short bolts crackling and sparks;
  -- 0.5 s.
  E.a25w_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a25w_cast",
      comment = "A25 Q lightning lure cast: violet-white flash, short crackling bolts, sparks, 0.5 s.",
      props = { "Color Tint = (0.75, 0.6, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Violet flash 100 cm at the hand (a 160 cm one hid his head in game).", material = "gen_glow", life = 0.12, z = 100, camera = 40, from = 70, to = 100, color = c(VOLT, 0.5, fade) }),
        L.emitter({ name = "NE_Bolts", comment = "Short bolts, 20 a second for 0.3 s.", material = "gen_bolt", life = 0.08, rate = 20, dur = 0.3, camera = 30, face = "axis",
          spawn = { L.pos(0, 0, 120), ring(L, 40), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 120.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(40.0, 120.0) * %s };"):format(L.S), L.color(c(VOLT, 1.2, "1.0")) } }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 120, radius = 15, speed = { 200, 400 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 4, 26 },
          color = c(VOLT, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- `a25w_bolt` (the lure flying a long line, piercing). A ball of violet lightning with bolts flickering off it and
  -- a crackling trail; loops.
  E.a25w_bolt = function(L)
    return L.system({
      name = "NS_gen_a25w_bolt",
      comment = "A25 Q lightning lure in flight: violet lightning ball, flickering bolts, crackling trail; loops.",
      props = { "Color Tint = (0.75, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Ball", comment = "Violet glow 110 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 30, from = 110, to = 110, color = c(VOLT, 1.0, "1.0") }),
        L.emitter({ name = "NE_Bolts", comment = "12 bolts a second flickering off it.", material = "gen_bolt", life = 0.06, rate = 12, loop = "Infinite", camera = 35, face = "axis",
          spawn = { L.pos(0, 0, 90), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(40.0, 130.0) * %s };"):format(L.S), L.color(c(VOLT, 1.3, "1.0")) } }),
        L.sparks({ name = "NE_Trail", comment = "16 crackles a second left behind.", rate = 16, loop = "Infinite", world = true, z = 90, radius = 25, speed = { 10, 40 }, drag = 1.0,
          life = { 0.12, 0.25 }, size = { 5, 30 }, color = c(VOLT, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a25w_hit` (the lure strikes each unit it passes). A bolt from the sky onto it, a violet flash and sparks; 0.4 s.
  E.a25w_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a25w_hit",
      comment = "A25 Q lightning lure hit: bolt from above onto it, violet flash, sparks, 0.4 s.",
      props = { "Color Tint = (0.75, 0.6, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 560.0)",
      emitters = {
        L.emitter({ name = "NE_Bolt", comment = "Bolt 110 x 480 cm, 3 flickers.", material = "gen_bolt", life = 0.07, count = 3, dur = 0.6, camera = 20, face = "axis",
          spawn = { L.pos(0, 0, 240), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 16.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(110.0, 480.0) * %s };"):format(L.S), L.color(c(VOLT, 1.2, "1.0")) } }),
        L.glow({ name = "NE_Flash", comment = "Violet flash 160 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 40, from = 120, to = 170, color = c(VOLT, 0.8, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 60, radius = 15, speed = { 250, 450 }, up = 80, drag = 3.0, life = { 0.12, 0.25 }, size = { 4, 24 },
          color = c(VOLT, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a25e_spikes` (W 厄災之棘 at the point, radius 265-385 by level; the smallest is drawn). Calamity thorns: dark
  -- crimson spikes thrust up across the area, a crack, a ring to the edge and dark dust; 0.8 s.
  E.a25e_thorns = function(L)
    local fade = L.FADE
    local r = radius(265)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a25e_thorns",
      comment = "A25 W calamity thorns: crimson spikes thrust up across the area, crack, ring to the 265 edge, dark dust, 0.8 s.",
      props = { "Color Tint = (1.0, 0.1, 0.15, 1.0)" },
      dur = 1.1,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Spikes", comment = "12 crimson spikes 50 x 220 cm thrust up.", material = "gen_streak", life = 0.6, count = 12, dur = 1.1, camera = 20, face = "axis",
          spawn = { L.pos(0, 0, 90), disc(L, r * 0.85), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 30.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 220.0) * saturate(6.0 * Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(CRIMSON, 1.0, "saturate(3.0 * (1.0 - Particles.NormalizedAge))")) } }),
        L.emitter({ name = "NE_Crack", comment = "Crack 0.8 of the edge.", material = "gen_crack", life = 0.7, count = 1, dur = 1.1, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 0.8), L.S), L.color(c(CRIMSON, 0.7, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.28, from = 80, to = edge, ease = "out", z = 6, color = c(CRIMSON, 0.9, fade) }),
        L.sparks({ name = "NE_Dust", comment = "14 dark dust streaks.", count = 14, z = 15, shape = "ring", radius = r * 0.5, speed = { 100, 250 }, up = 300, drag = 2.0, life = { 0.3, 0.5 },
          size = { 8, 40 }, color = L.rgb(0.6, 0.35, 0.35, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a25r_crit_sound` (E 壓切 crit on the target). A pressing cut: a crimson cross slash, a dark flash and sparks;
  -- 0.4 s.
  E.a25r_crit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a25r_crit",
      comment = "A25 E heshikiri crit: crimson cross slash, dark flash, sparks, 0.4 s.",
      props = { "Color Tint = (1.0, 0.1, 0.15, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Crimson cross slash 190 cm.", material = "gen_cut_cross", life = 0.2, z = 100, camera = 40, from = 150, to = 200, color = c(CRIMSON, 1.1, fade) }),
        L.glow({ name = "NE_Star", comment = "Pale star 100 cm.", material = "gen_star", life = 0.12, z = 100, camera = 45, from = 70, to = 110, spin = true, color = c(VOLT, 1.0, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 100, radius = 15, speed = { 250, 500 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 28 },
          color = c(CRIMSON, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a25t_model_scale` (R 深紅障壁 cast: he swells; attached for the duration, drawn once). A crimson surge: a dark
  -- red pillar, a ring and motes; 0.9 s.
  E.a25t_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a25t_cast",
      comment = "A25 R crimson barrier cast: crimson pillar, ring, motes rising, 0.9 s.",
      props = { "Color Tint = (1.0, 0.1, 0.15, 1.0)" },
      dur = 1.2,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 520.0)",
      emitters = {
        L.emitter({ name = "NE_Pillar", comment = "Crimson pillar 220 x 460 cm.", material = "gen_streak", life = 0.5, count = 1, dur = 1.2, camera = 20, face = "axis", spawn = { L.pos(0, 0, 230) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(220.0 * (1.0 - 0.6 * Particles.NormalizedAge), 460.0) * %s };"):format(L.S), L.color(c(CRIMSON, 1.0, PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 -> 360 cm.", material = "gen_shock", life = 0.35, from = 80, to = 360, ease = "out", z = 5, color = c(CRIMSON, 0.8, fade) }),
        L.sparks({ name = "NE_Motes", comment = "16 motes rising.", count = 16, z = 30, shape = "ring", radius = 70, speed = { 10, 40 }, up = 360, drag = 1.0, life = { 0.4, 0.7 },
          size = { 6, 34 }, color = c(CRIMSON, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- `a25t_victory_spin` (深紅障壁 status: spell immune and silenced). The crimson barrier: crimson shield glints
  -- turning round him; loops, lean (the whirlwind carries the area).
  E.a25t_barrier = function(L)
    return L.system({
      name = "NS_gen_a25t_barrier",
      comment = "A25 R crimson barrier: crimson shield glints round him, loops, lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.1, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Shields", comment = "4 crimson shield glints a second.", material = "gen_shield", life = { 0.5, 0.7 }, rate = 4, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 110), ring(L, 65) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 60.0 * %s };"):format(L.S), L.color(c(CRIMSON, 1.1, "0.8 * " .. PULSE)) } }),
      },
    })
  end

  -- `a25t_tornado` (the whirlwind round him, radius 500, following him for 7 s). A crimson storm: a dark crimson
  -- swirl turning under him, crimson streaks whirling round the real 500 edge, the edge ring and black dust; loops.
  E.a25t_tornado = function(L)
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a25t_tornado",
      comment = "A25 R crimson whirlwind: dark crimson swirl, streaks whirling round the 500 edge, edge ring, dark dust; loops.",
      props = { "Color Tint = (1.0, 0.1, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Swirl 0.95 of the edge, turning.", material = "gen_swirl", life = 0.6, rate = 3, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 5), SPIN },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -540.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 0.95), L.S), L.color(c(CRIMSON, 0.55, "0.8 * " .. PULSE)) } }),
        L.emitter({ name = "NE_Streaks", comment = "30 crimson streaks a second whirling round the edge.", material = "gen_streak", life = { 0.25, 0.4 }, rate = 30, loop = "Infinite", camera = 20,
          face = "velocity", spawn = { L.pos(0, 0, 60), ring(L, r * 0.9),
            ("AddVelocity(VelocityMode = Linear, Velocity = hlsl { (normalize(float3(-Particles.Position.y, Particles.Position.x, 0.001)) * 900.0 + float3(0.0, 0.0, 150.0)) * %s });"):format(L.S) },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 220.0) * %s };"):format(L.S), L.color(c(CRIMSON, 1.4, PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 0.5, rate = 4, loop = "Infinite", from = edge * 0.97, to = edge, z = 6, color = c(CRIMSON, 0.9, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Dust", comment = "10 dark dust streaks a second.", rate = 10, loop = "Infinite", z = 20, shape = "ring", radius = r * 0.6, speed = { 100, 250 }, up = 200, drag = 2.0,
          life = { 0.3, 0.5 }, size = { 8, 40 }, color = L.rgb(0.55, 0.3, 0.3, L.FADE) }),
      },
    })
  end

  -- `a25t_small_tornado` (a small tornado drifting off him: 350 game units in 7 s, radius 150; carries `to`). Every
  -- particle is born at the cue with a constant velocity along +X (the runtime turns the system toward `to`) at the
  -- tornado's 64 cm/s and lives the 7 s, so the whole small tornado drifts together.
  E.a25t_small_tornado = function(L)
    local speed = radius(350) / 7.0
    local go = ("AddVelocity(VelocityMode = Linear, Velocity = (%s, 0.0, 0.0));"):format(L.num(speed))
        return L.system({
      name = "NS_gen_a25t_small_tornado",
      comment = "A25 R small tornado: crimson swirls drifting along +X at 64 cm/s for 7 s, all born at once.",
      props = { "Color Tint = (1.0, 0.1, 0.15, 1.0)" },
      dur = 7.3,
      bounds = ("box(-200.0, -250.0, -20.0, %s, 250.0, 300.0)"):format(speed * 7 + 250),
      emitters = {
        L.emitter({ name = "NE_Body", comment = "Camera-facing swirl 220 cm, the funnel (a ground-facing swirl did not drift in preview, so only this one).", material = "gen_swirl", life = 7.0, count = 1, dur = 7.3, camera = 20, spawn = { go },
          update = { SOLVE, "float Particles.SpriteRotation = hlsl { Particles.Age * 600.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 220.0 * %s };"):format(L.S),
            L.color(c(CRIMSON, 1.0, "0.8 * saturate(6.0 * Particles.NormalizedAge) * saturate(6.0 * (1.0 - Particles.NormalizedAge))")) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a25d_press_cast` (D 天下布武: he kills a hero and every ally gains speed). Tenka Fubu: a gold-crimson burst, two
  -- rings and gold motes rising; 0.9 s.
  E.a25d_tenka = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a25d_tenka",
      comment = "A25 D tenka fubu: gold flash, gold and crimson rings, gold motes rising, 0.9 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)" },
      dur = 1.2,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 240 cm.", material = "gen_glow", life = 0.2, z = 120, camera = 40, from = 180, to = 260, color = c(GOLD, 0.8, fade) }),
        L.sparks({ name = "NE_Motes", comment = "18 gold motes rising.", count = 18, z = 30, shape = "ring", radius = 70, speed = { 10, 40 }, up = 380, drag = 1.0, life = { 0.5, 0.8 },
          size = { 6, 34 }, color = c(GOLD, 1.3, fade), camera = 25 }),
      },
    })
  end
end
