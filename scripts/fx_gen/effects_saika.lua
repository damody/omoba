-- B01 雜賀孫市, redesigned 2026-11-13 (docs/plans/2026-11-13-vfx-design-saika.md; the method:
-- docs/plans/2026-11-13-vfx-design-method.md). Direction: the cool marksman — a shot is an instant, sharp and certain,
-- and the powder smoke drifts thin after it. Amber-white gunfire is the body of every effect, his crimson only for the
-- three ranks (三段), grey powder smoke for what lingers. Signature: the four-point muzzle star (two crossed
-- gen_shape_shard) and a thin drift of powder smoke. Every shape but the smoke is procedural (M_OmFxShape).
local F = require("fx_gen.forms")

local FIRE = { 4.0, 2.5, 0.8 } -- amber-white gunfire
local AMBER = { 4.0, 1.7, 0.25 } -- saturated amber for what lies on the ground (r1: the gunfire colour read white there)
local CRIMSON = { 3.6, 0.35, 0.25 }
local POWDER = "float4(0.5, 0.48, 0.46, %s)" -- grey powder smoke, alpha-blended

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

return function(E)
  local L = require("fx_gen.lib")
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"

  -- A four-point muzzle star: two shards crossed, at x, z, size d, life t, at time at.
  local function star(name, comment, x, z, d, t, at, col, k)
    return table.concat({
      F.shape({ name = name .. "V", comment = comment, material = "gen_shape_shard", x = x, z = z, camera = 50, at = at, life = t, from = d, to = d * 0.6,
        w = 0.55, h = 1.0, rot = 0, color = rgb(col, F.FADE, k) }),
      F.shape({ name = name .. "H", comment = comment .. " (the crossing arm)", material = "gen_shape_shard", x = x, z = z, camera = 50, at = at, life = t,
        from = d * 0.75, to = d * 0.45, w = 0.55, h = 1.0, rot = 90, color = rgb(col, F.FADE, k) }),
    })
  end
  -- Powder smoke puffs (ALICE T_Smoke_01, 4 x 4 crossfaded), alpha-blended grey, drifting.
  local function powder(name, comment, count, at, x, z, r, speed, from, to, life, a, rate)
    return L.emitter({ name = name, comment = comment, material = "gen_alice_smoke", life = life, count = count, at = at, rate = rate, loop = rate and "Infinite" or nil,
      dur = rate and 1.0 or 1.6, sort = -1,
      spawn = { L.pos(x, 0, z), ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r)),
        ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(speed[1]), L.num(speed[2])),
        "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 50.0));", SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(from), L.num(to), L.S),
        L.color(POWDER:format(L.num(a) .. " * " .. F.PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01w_sniper_stance` (Q 狙擊模式, 12 s: more attack and range). Strength 2, it sits on him for 12 s. A fine reticle
  -- on the floor turning slowly (a segmented wheel with ticks) and a cross glint at the eye now and then; loops. (r4: the
  -- aim line along +X went: the front end attaches status systems with no rotation, so it pointed one fixed way.)
  E.b01w_sniper = function(_)
    return L.system({
      name = "NS_gen_b01w_sniper",
      comment = "B01 狙擊模式 (redesign 2026-11-13): fine reticle wheel turning on the floor, cross glint at the eye; loops.",
      props = { "Color Tint = (1.0, 0.7, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 320.0)",
      emitters = {
        F.shape({ name = "NE_Reticle", comment = "Reticle wheel 230 cm, 4 segments with ticks, turning 40 degrees a life.", material = "gen_shape_reticle", face = "ground", z = 6,
          life = 1.0, rate = 2.0, loop = "Infinite", from = 230, to = 230, spin = 40, color = rgb(AMBER, "0.6 * " .. F.PULSE) }),
        star("NE_Glint", "Cross glint 60 cm at the eye, about once a second.", 30, 150, 60, 0.22, 0, { 4.0, 3.6, 2.4 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01e_summon` (W 雜賀眾, at the point where a gunner is called in): he arrives in a smoke bomb. Strength 3. A
  -- flash, the floor pressed dark, a puff of powder smoke thrown out, an amber ring running out on the floor and
  -- sparks; 1.0 s. (Batch 173 used ALICE's light column, a holy shape that is not his.)
  E.b01e_muster = function(_)
    return L.system({
      name = "NS_gen_b01e_muster",
      comment = "B01 雜賀眾 called in (redesign 2026-11-13): flash, dark floor, powder smoke bomb, amber ring running out, sparks; 1.0 s.",
      props = { "Color Tint = (1.0, 0.6, 0.2, 1.0)" },
      dur = 1.6,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 380.0)",
      emitters = {
        F.dark({ name = "NE_Shade", comment = "Floor pressed dark 260 cm.", from = 240, to = 270, life = 0.8, alpha = 0.55, rgb = { 0.05, 0.04, 0.03 } }),
        F.shape({ name = "NE_Flash", comment = "Flash 220 cm, 0.1 s.", material = "gen_shape_glow", z = 90, camera = 40, life = 0.1, from = 180, to = 240, color = rgb(FIRE, F.FADE) }),
        F.shape({ name = "NE_Ring", comment = "Amber ring 80 -> 300 cm running out, eroding.", material = "gen_shape_ring", face = "ground", z = 5, life = 0.4, from = 80, to = 300,
          ease = "out", rot = "random", color = rgb(AMBER, F.FADE) }),
        powder("NE_Bomb", "8 puffs of the smoke bomb thrown out, 1.0 s.", 8, 0.02, 0, 70, 30, { 120, 300 }, 110, 190, { 0.8, 1.1 }, 0.75),
        F.fling({ name = "NE_Sparks", comment = "12 amber sparks.", count = 12, z = 80, radius = 20, speed = { 400, 900 }, drag = 4.0, life = { 0.18, 0.32 }, size = { 6, 50 },
          color = rgb(FIRE, F.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01r_hit` (E 雨鐵炮 passive: every attack that lands, on the target). Strength 1, it plays on every shot: a dark
  -- pinpoint, the muzzle star small on the body, 5 sparks and one wisp of powder smoke; 0.3 s.
  E.b01r_ball_hit = function(_)
    return L.system({
      name = "NS_gen_b01r_ball_hit",
      comment = "B01 雨鐵炮 shot landing (redesign 2026-11-13): dark pinpoint, small four-point star, 5 sparks, a wisp of powder smoke; 0.3 s.",
      props = { "Color Tint = (1.0, 0.6, 0.2, 1.0)" },
      dur = 0.8,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        F.dark({ name = "NE_Pin", comment = "Dark pinpoint 80 cm.", face = "camera", z = 100, camera = 35, from = 70, to = 90, life = 0.14, alpha = 0.7, rgb = { 0.05, 0.04, 0.03 } }),
        star("NE_Star", "Four-point star 100 cm, 0.09 s.", 0, 100, 100, 0.09, 0, FIRE),
        F.fling({ name = "NE_Sparks", comment = "5 sparks.", count = 5, z = 100, radius = 8, speed = { 300, 600 }, drag = 5.0, life = { 0.1, 0.18 }, size = { 4, 34 },
          color = rgb(FIRE, F.FADE), camera = 40 }),
        powder("NE_Wisp", "One wisp of powder smoke.", 1, 0.02, 0, 100, 8, { 20, 60 }, 50, 120, { 0.4, 0.55 }, 0.45),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01t_flame_aura` (R 三段: the three-rank volley, more attack damage while it lasts). 2026-11-13 user review: an
  -- ultimate is worn on the body, his own and no one else's, not drawn on the floor like a buff; and the attacks it
  -- strengthens must show it (b01t_volley). Strength 4 at the start, 3 while it lasts (r5; r1-r4 drew a ring and
  -- circling flames on the floor). Once: three muzzle stars ahead of him one after another, 0.12 s apart, each with
  -- its puff of smoke (the three ranks firing). Then, on him: crimson match-fire crawling over his body (GPU, on the
  -- mesh), the gun hand glowing red-hot, crimson heat streaks rising off him and a thin smoke curling up.
  E.b01t_three_ranks = function(_)
    local function volley(i)
      local at = (i - 1) * 0.12
      return table.concat({
        star("NE_Volley" .. i, "Once: muzzle star " .. i .. " of the three ranks, 150 cm ahead.", 120 + i * 20, 125, 150, 0.08, at, FIRE, 1.2),
        powder("NE_Smoke" .. i, "Once: its puff of powder smoke.", 3, at + 0.02, 130 + i * 20, 125, 15, { 60, 160 }, 70, 170, { 0.6, 0.9 }, 0.6),
      })
    end
    local function skin(name, comment, material, rate, life, w, h, k, alpha)
      return L.emitter({ name = name, comment = comment, material = material, life = life, rate = rate, loop = "Infinite", gpu = true, camera = 25, sort = 2,
        spawn = { L.ON_BODY, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (0.6 + 0.8 * frac(Particles.MaterialRandom * 13.7)) * %s };"):format(w, h, L.S),
          L.color(rgb(CRIMSON, alpha, k)) } })
    end
    return L.system({
      name = "NS_gen_b01t_three_ranks",
      comment = "B01 三段 (redesign 2026-11-13, r5): once three muzzle stars 0.12 s apart with smoke; then crimson match-fire crawling on his body, red-hot gun hand, heat streaks, smoke; loops.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-280.0, -280.0, -20.0, 420.0, 280.0, 400.0)",
      emitters = {
        volley(1), volley(2), volley(3),
        skin("NE_SkinFire", "30 crimson sparks a second crawling over his body, flickering.", "gen_shape_glow", 30, { 0.15, 0.25 }, 22, 22, 1.3,
          "saturate(4.0 * (1.0 - Particles.NormalizedAge))"),
        skin("NE_SkinEmbers", "10 crimson flame licks a second on his body (the fire flipbook).", "gen_fire", 10, { 0.25, 0.35 }, 45, 45, 1.0, "0.9 * " .. F.FADE),
        F.shape({ name = "NE_Hand", comment = "The gun hand red-hot: crimson glow 90 cm at the muzzle side, flickering.", material = "gen_shape_glow", x = 40, z = 115, camera = 40, life = 0.25,
          rate = 8, loop = "Infinite", from = 80, to = 100, color = rgb(CRIMSON, "0.8 * " .. F.PULSE, 1.2) }),
        F.fling({ name = "NE_Heat", comment = "8 crimson heat streaks a second rising off him.", rate = 8, loop = "Infinite", z = 80, shape = "ring", radius = 35, speed = { 5, 20 }, up = 320,
          drag = 1.0, life = { 0.35, 0.55 }, size = { 6, 70 }, color = rgb(CRIMSON, F.FADE, 1.2), camera = 25 }),
        powder("NE_Curl", "A thin curl of smoke rising off the gun, 2 a second.", nil, nil, 40, 130, 8, { 5, 20 }, 30, 90, { 0.8, 1.1 }, 0.3, 2),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- His shot (2026-11-13 user review: "彈藥類的普攻要有長長的尾巴特效跟著子彈，並且子彈沒看到投射物"). `b01_shot`, a
  -- layer of his basic attack (fx_swing_saika_magoichi, fx_family.lua: from the hand to the target over the flight):
  -- an amber-white ball with a long tail. `b01t_volley` (every attack in 三段, at him with the target, package
  -- trigger on_attack_launch): the ultimate's shot — a thick crimson tracer, a white-hot head, three muzzle stars
  -- stacked at the barrel and a crimson flash where it lands.
  E.b01_shot = function(_)
    return L.system({
      name = "NS_gen_b01_shot",
      comment = "B01 basic shot (redesign 2026-11-13, r5): amber-white ball with a long tail flying to the target over the attack's flight; small muzzle flash.",
      props = { "Color Tint = (1.0, 0.7, 0.25, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Ball", comment = "Amber-white ball 36 cm, a tail 12 cm wide, from gun height (r6: it left from his feet).", z = 120, zt = 100, lag = 0.1, w = 12, head = 36, color = rgb(FIRE, "1.0", 1.1),
          head_color = rgb({ 4.0, 3.6, 3.0 }, "1.0") }),
        F.shape({ name = "NE_Muzzle", comment = "Muzzle flash 70 cm at the hand.", material = "gen_shape_glow", camera = 30, life = 0.06, from = 70, to = 50, color = rgb(FIRE, F.FADE) }),
      },
    })
  end
  E.b01t_volley = function(_)
    return L.system({
      name = "NS_gen_b01t_volley",
      comment = "B01 三段 shot (redesign 2026-11-13, r5): thick crimson tracer with a white-hot head to the target, three muzzle stars stacked at the barrel, crimson flash where it lands; 0.5 s.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Ball", comment = "Crimson tracer 24 cm wide, white-hot head 60 cm, 0.1 s to the target.", z = 120, zt = 100, w = 24, head = 60, t = 0.1,
          color = rgb(CRIMSON, "1.0", 1.3), head_color = rgb({ 4.0, 3.4, 2.6 }, "1.0") }),
        star("NE_StarA", "Muzzle star 1 of 3, at the barrel.", 90, 120, 130, 0.07, 0, FIRE, 1.2),
        star("NE_StarB", "Muzzle star 2, a beat later.", 110, 120, 110, 0.07, 0.04, CRIMSON, 1.2),
        star("NE_StarC", "Muzzle star 3.", 130, 120, 90, 0.07, 0.08, CRIMSON, 1.0),
        L.emitter({ name = "NE_Land", comment = "Crimson flash 150 cm where it lands, at 0.1 s.", material = "gen_shape_glow", life = 0.12, count = 1, at = 0.1, dur = 1.0, world = true, camera = 40,
          spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + (User.To - Engine.Owner.Position) + float3(0.0, 0.0, 100.0) * User.Scale };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 150.0 * User.Scale };"), L.color(rgb(CRIMSON, F.FADE, 1.3)) } }),
      },
    })
  end

end
