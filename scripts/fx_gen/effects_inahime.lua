-- A02 稻姬, redesigned 2026-11-16 (docs/plans/2026-11-13-vfx-design-inahime.md; the method:
-- docs/plans/2026-11-13-vfx-design-method.md). Direction: arrows on the wind — a cold jade wind arrow; with 蠍毒箭 the
-- arrow carries yellow-green venom, in 融影術 it is a dark teal shadow. Jade wind is the body of every effect, venom
-- yellow-green only for Q, shadow teal only for R. Signature: the long horizontal wind arrow (F.tracer, in three
-- colours) and jade wind streaks circling her. No ground pools, no big rings, no glow over her body.
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = require("fx_gen.forms")

local JADE = { 2.4, 3.8, 3.0 } -- jade white: the wind
local DEEP = { 1.0, 3.2, 2.0 } -- deep jade
local VENOM = { 1.8, 3.6, 0.3 } -- yellow-green venom (Q only)
local SHADOW = { 0.25, 0.9, 0.8 } -- dark teal shadow (R only)

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

return function(E)
  local L = require("fx_gen.lib")
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"

  -- Wind streaks circling round her: velocity-aligned thin streaks with a tangential push so they curve round.
  -- o: name, comment, rate, count, loop, at, dur, r, z, up, speed, life, size {w, h}, col, k, a.
  local function wind(o)
    return L.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_shape_streak", life = o.life or { 0.3, 0.45 }, rate = o.rate, count = o.count, loop = o.loop,
      at = o.at, dur = o.dur or 1.2, face = "velocity", camera = 20,
      spawn = { L.pos(0, 0, o.z or 60),
        ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(o.r or 60)),
        ("AddVelocity(VelocityMode = Linear, Velocity = hlsl { (normalize(float3(-Particles.Position.y, Particles.Position.x, 0.001)) * %s + float3(0.0, 0.0, %s)) * %s });"):format(L.num(o.speed or 260), L.num(o.up or 0), L.S) },
      update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (1.0 - 0.5 * Particles.NormalizedAge) * %s };"):format(L.num((o.size or { 10, 100 })[1]), L.num((o.size or { 10, 100 })[2]), L.S),
        L.color(rgb(o.col or JADE, (o.a or "0.8") .. " * " .. F.FADE, o.k or 1.0)) } })
  end
  -- Leaves on the wind: small shards tumbling up round her. o: name, comment, rate, count, loop, at, r, z, up, life, size.
  local function leaves(o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_shard", life = o.life or { 0.6, 0.9 }, rate = o.rate, count = o.count, loop = o.loop, at = o.at,
      dur = 1.2, camera = 25,
      spawn = { L.pos(0, 0, o.z or 40),
        ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(o.r or 50)),
        ("AddVelocity(VelocityMode = Linear, Velocity = hlsl { (normalize(float3(-Particles.Position.y, Particles.Position.x, 0.001)) * 180.0 + float3(0.0, 0.0, %s)) * %s });"):format(L.num(o.up or 160), L.S), SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 1.0, IgnoreMass = true);", F.SOLVE,
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 540.0 };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(0.5, 1.0) * %s * %s };"):format(L.num(o.size or 18), L.S),
        L.color(rgb(DEEP, F.PULSE, 1.0)) } })
  end
  -- Venom drops falling. o: name, comment, rate, count, loop, at, z, r, speed {min, max}, up, life, size.
  local function drops(o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_glow", life = o.life or { 0.4, 0.6 }, rate = o.rate, count = o.count, loop = o.loop, at = o.at,
      dur = o.dur or 1.0, camera = 30,
      spawn = { L.pos(0, 0, o.z or 100),
        ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(o.r or 15)),
        ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num((o.speed or { 0, 20 })[1]), L.num((o.speed or { 0, 20 })[2])),
        ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 0)) },
      update = { "GravityForce(Gravity = (0.0, 0.0, -900.0));", F.SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(0.7, 1.0) * %s * (1.0 - 0.4 * Particles.NormalizedAge) * %s };"):format(L.num(o.size or 12), L.S),
        L.color(rgb(VENOM, F.FADE, 0.9)) } })
  end
  -- A shot from her bow over the attack's whole flight (7.5: an archer's shot must be seen, with a tail).
  local function shot(name, comment, col, head_col, w, head, extra)
    local emitters = {
      F.tracer({ name = "NE_Arrow", comment = comment, x = 50, z = 120, zt = 100, lag = 0.12, w = w, head = head, flight = true, color = rgb(col, "1.0", 0.9), head_color = rgb(head_col, "1.0", 1.0) }),
      F.shape({ name = "NE_Bow", comment = "Small glow 40 cm at the bow, 0.08 s.", material = "gen_shape_glow", x = 50, z = 120, camera = 30, life = 0.08, from = 40, to = 30, color = rgb(head_col, F.FADE, 0.8) }),
    }
    for _, e in ipairs(extra or {}) do emitters[#emitters + 1] = e end
    return L.system({ name = name, comment = comment, props = { "Color Tint = (0.6, 1.0, 0.8, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] }, dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)", emitters = emitters })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- Her attack (fx_swing_inahime, scripts/fx_family.lua): the jade wind arrow; the hit is the shared one (7.5, third
  -- review). With 蠍毒箭 on (status cue a02w_orb_projectile) the venom arrow, in 融影術 (a02t_windrun) the shadow arrow:
  -- the front end plays fx_swing_<status cue> in place of her swing while the status lasts.
  E.a02_shot = function(_)
    return shot("NS_gen_a02_shot", "A02 attack (redesign 2026-11-16): jade-white head 26 cm, deep jade tail 8 cm wide from the bow over the attack's flight.", DEEP, JADE, 8, 26)
  end
  E.a02w_shot = function(_)
    return shot("NS_gen_a02w_shot", "A02 蠍毒箭 attack (redesign 2026-11-16): yellow-green head 32 cm with a violet-black venom core, venom tail 12 cm wide over the flight.", VENOM, VENOM, 12, 32, {
      L.emitter({ name = "NE_Core", comment = "Violet-black venom core 14 cm inside the head.", material = "gen_shape_glow", life = 1.25, count = 1, dur = 1.5, world = true, camera = 22,
        update = { "Position Particles.Position = hlsl { Engine.Owner.Position + ((Engine.Owner.Position + normalize((User.To - Engine.Owner.Position) * float3(1.0, 1.0, 0.0) + float3(0.0001, 0.0, 0.0)) * 50.0 * User.Scale + float3(0.0, 0.0, 120.0) * User.Scale) + ((User.To + float3(0.0, 0.0, 100.0) * User.Scale) - (Engine.Owner.Position + normalize((User.To - Engine.Owner.Position) * float3(1.0, 1.0, 0.0) + float3(0.0001, 0.0, 0.0)) * 50.0 * User.Scale + float3(0.0, 0.0, 120.0) * User.Scale)) * saturate(Particles.Age / lerp(0.1, User.Duration, step(0.01, User.Duration))) - Engine.Owner.Position) };",
          "Vector2 Particles.SpriteSize = hlsl { float2(14.0, 14.0) * User.Scale * (1.0 - step(lerp(0.1, User.Duration, step(0.01, User.Duration)), Particles.Age)) };",
          L.color("float4(0.12, 0.03, 0.14, 0.9)") } }),
    })
  end
  E.a02t_shot = function(_)
    -- r1d (acceptance-inahime-r1c 中 2: in 融影 the arrow read as her plain pale jade one): a dark shadow wake 30 cm wide
    -- under a deep teal tail 14 cm wide, the head deep teal, no jade white.
    return shot("NS_gen_a02t_shot", "A02 融影術 attack (redesign 2026-11-16; r1d): deep teal head 30 cm, teal tail 14 cm over a dark shadow wake 30 cm wide.", { 0.2, 1.6, 1.4 }, { 0.3, 2.2, 1.9 }, 14, 30, {
      F.tracer({ name = "NE_Wake", comment = "A02 融影 shadow wake 30 cm wide under the arrow", tail_material = "gen_shape_dark", x = 50, z = 118, zt = 98, lag = 0.2, w = 30, head = 1, flight = true,
        color = "float4(0.02, 0.08, 0.08, 0.75)", head_color = "float4(0.0, 0.0, 0.0, 0.0)" }),
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02w_orb_projectile` (Q 蠍毒箭 on, on her; quiet, it can stay on for minutes). A faint venom glow at her chest
  -- breathing, three drops a second falling. A status system has no rotation, so nothing in it has a direction.
  E.a02w_venom_bow = function(_)
    return L.system({
      name = "NS_gen_a02w_venom_bow",
      comment = "A02 蠍毒箭 on (redesign 2026-11-16): faint venom glow 40 cm at her chest breathing, 3 venom drops a second falling; loops, quiet.",
      props = { "Color Tint = (0.6, 1.0, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 220.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Faint venom glow 40 cm at her chest, breathing, 35 %.", material = "gen_shape_glow", z = 110, camera = 25, life = 1.0, rate = 2, loop = "Infinite",
          from = 36, to = 44, color = rgb(VENOM, "0.35 * " .. F.PULSE, 0.8) }),
        drops({ name = "NE_Drops", comment = "3 venom drops a second falling from her hands.", rate = 3, loop = "Infinite", z = 110, r = 20, life = { 0.4, 0.55 }, size = 10 }),
      },
    })
  end

  -- `a02w_poison_number` (Q: each venom arrow's hit, on the target; frequent, so small). Yellow-green venom splashing out
  -- and falling, a violet-black venom core in a small yellow-green flash; 0.4 s. No ring. (Before 2026-11-16 in
  -- effects.lua: a 130 cm dark core and a 170 cm splash.)
  E.a02w_poison_number = function(_)
    return L.system({
      name = "NS_gen_a02w_poison_number",
      comment = "A02 venom arrow hit (redesign 2026-11-16; r1h: it stands in for the shared fx_hit, at its size): yellow-green flash 140 cm round a violet-black core 45 cm, 14 venom drops splashing and falling; 0.5 s.",
      props = { "Color Tint = (0.6, 1.0, 0.1, 1.0)" },
      dur = 0.8,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 300.0)",
      emitters = {
        -- r1h (acceptance-inahime-r1g 中 1): with 蠍毒箭 on the splash replaces the shared 150 cm fx_hit star, so it is as big.
        F.shape({ name = "NE_Flash", comment = "Yellow-green flash 140 cm at the chest, 0.15 s.", material = "gen_shape_glow", z = 100, camera = 40, life = 0.15, from = 110, to = 150,
          color = rgb(VENOM, "0.9 * " .. F.FADE, 1.0) }),
        F.shape({ name = "NE_Core", comment = "Violet-black venom core 45 cm, 0.18 s.", material = "gen_shape_dark", z = 100, camera = 42, life = 0.18, from = 40, to = 50,
          color = L.rgb(0.12, 0.03, 0.14, "0.9 * " .. F.HOLD) }),
        drops({ name = "NE_Splash", comment = "14 venom drops splashing out and falling.", count = 14, z = 100, r = 12, speed = { 220, 420 }, up = 200, life = { 0.4, 0.55 }, size = 22 }),
      },
    })
  end

  -- `a02w_poison_glow` (the venom's slow, 4 s, on the struck unit; her own, not the shared down-arrow, 7.5). Venom drips
  -- off the body, a faint yellow-green glow at the chest and small bubbles rising; no ground pool.
  E.a02w_venom = function(_)
    return L.system({
      name = "NS_gen_a02w_venom",
      comment = "A02 poisoned (redesign 2026-11-16): 5 venom drops a second dripping off the body, faint venom glow 50 cm at the chest, 2 bubbles a second rising; loops.",
      props = { "Color Tint = (0.6, 1.0, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Faint venom glow 50 cm at the chest, 30 %.", material = "gen_shape_glow", z = 100, camera = 25, life = 1.0, rate = 2, loop = "Infinite",
          from = 45, to = 55, color = rgb(VENOM, "0.3 * " .. F.PULSE, 0.8) }),
        drops({ name = "NE_Drips", comment = "5 venom drops a second dripping off the body.", rate = 5, loop = "Infinite", z = 110, r = 30, life = { 0.4, 0.6 }, size = 11 }),
        L.emitter({ name = "NE_Bubbles", comment = "2 small venom bubbles a second rising.", material = "gen_shape_ring", life = { 0.5, 0.7 }, rate = 2, loop = "Infinite", dur = 1.0, camera = 25,
          spawn = { L.pos(0, 0, 80), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 30.0);",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));" },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(8.0, 16.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(rgb(VENOM, "0.7 * " .. F.PULSE, 0.9)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02e_cast` (W 風之祈, at her: healed and quickened). A prayer to the wind: jade streaks spiralling up from her feet
  -- over her head, a soft jade-white glow at her chest (the heal), leaves turning up on the wind; 0.8 s.
  E.a02e_wind_prayer = function(_)
    return L.system({
      name = "NS_gen_a02e_wind_prayer",
      comment = "A02 風之祈 (redesign 2026-11-16): 24 jade wind streaks spiralling up round her, jade-white glow 70 cm at the chest, 8 leaves turning up; 0.8 s.",
      props = { "Color Tint = (0.6, 1.0, 0.8, 1.0)" },
      dur = 1.2,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 380.0)",
      emitters = {
        -- r1d (acceptance-inahime-r1c 輕 3: the streaks read white, the jade and the leaves were not seen): deep jade,
        -- bigger leaves.
        wind({ name = "NE_Spiral", comment = "24 deep jade wind streaks spiralling up from her feet (r1d: jade white read white).", count = 24, z = 20, r = 70, up = 380, speed = 300, life = { 0.45, 0.65 }, size = { 10, 110 }, col = DEEP, k = 1.1 }),
        F.shape({ name = "NE_Heal", comment = "Jade-white glow 70 cm at her chest, 0.3 s (the heal).", material = "gen_shape_glow", z = 110, camera = 30, life = 0.3, from = 60, to = 80,
          color = rgb(JADE, "0.6 * " .. F.PULSE, 0.9) }),
        leaves({ name = "NE_Leaves", comment = "8 jade leaves 30 cm turning up on the wind (r1d: 20 cm were not seen).", count = 8, z = 30, r = 60, up = 260, life = { 0.6, 0.8 }, size = 30 }),
      },
    })
  end

  -- `a02e_bow_glow` (W 風之祈 haste, 10 s; quiet). Jade streaks circling her waist, a leaf now and then.
  E.a02e_wind = function(_)
    return L.system({
      name = "NS_gen_a02e_wind",
      comment = "A02 風之祈 haste (redesign 2026-11-16): 6 jade wind streaks a second circling her waist, 2 leaves a second; loops, quiet.",
      props = { "Color Tint = (0.6, 1.0, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        -- 2026-11-16 user review (item 11): the honda crest floating over the head while the buff lasts.
        F.kamon({ clan = "honda", color = { 0.45, 1.0, 0.7 } }),
        wind({ name = "NE_Wind", comment = "6 jade wind streaks a second circling her waist.", rate = 6, loop = "Infinite", z = 70, r = 60, up = 20, a = "0.6", size = { 8, 90 } }),
        leaves({ name = "NE_Leaves", comment = "2 leaves a second lifting.", rate = 2, loop = "Infinite", z = 40, r = 50, up = 120, size = 14 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02r_drift` (E 遊風行身, passive: on her from the moment it is learned; acceptance-inahime-r1c 中 3, method 3: a
  -- passive has a picture). Strength 1, always there, so very quiet: a jade wind streak curling round her feet now and
  -- then, a leaf lifting once in a while.
  E.a02r_drift = function(_)
    return L.system({
      name = "NS_gen_a02r_drift",
      comment = "A02 遊風行身 passive (2026-11-16; r1f: jade green, larger, more opaque): 2.5 jade wind streaks a second curling round her feet, a leaf every 2 s; loops, quiet.",
      props = { "Color Tint = (0.6, 1.0, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 200.0)",
      emitters = {
        -- r1f (acceptance-inahime-r1e 2: almost invisible, and white): the coreless streak (no white centre) in jade green, wider,
        -- longer, more opaque, a little more often.
        -- r1g (acceptance-inahime-r1f 輕 1: one 110 cm streak at a time read as a blade of grass or a cut, not wind round her):
        -- shorter, low at her shins, two or three at once, each flying along the circle round her (the tangent).
        wind({ name = "NE_Drift", comment = "4 jade green wind streaks a second circling her shins along the tangent, 10 x 70 cm (coreless streak).", material = "gen_shape_streak_red", rate = 4, loop = "Infinite",
          z = 18, r = 40, up = 12, speed = 260, a = "0.9", size = { 10, 70 }, col = { 0.15, 1.6, 0.75 }, life = { 0.5, 0.65 } }),
        leaves({ name = "NE_Leaf", comment = "A leaf every 2 s lifting off her feet.", rate = 0.5, loop = "Infinite", z = 10, r = 35, up = 90, size = 16 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a02t_title` (R 融影術 cast, at her): she melts into the shadow. 16 dark teal streaks drawn in toward her, a dark
  -- teal smoke wrapping her and clearing; 0.7 s.
  E.a02t_fade = function(_)
    return L.system({
      name = "NS_gen_a02t_fade",
      comment = "A02 融影術 cast (2026-11-16): 16 dark teal wind streaks drawn in toward her, dark teal smoke 160 cm wrapping her and clearing; 0.7 s.",
      props = { "Color Tint = (0.4, 1.0, 0.9, 1.0)" },
      dur = 1.2,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Inward", comment = "16 dark teal streaks drawn in from 220 cm toward her.", material = "gen_shape_streak", life = 0.25, count = 16, dur = 1.0, face = "velocity", camera = 20,
          spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 220.0);",
            "Vector Particles.Velocity = hlsl { normalize(float3(-Particles.Position.xy, 0.001)) * 850.0 * User.Scale };" },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, 110.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(rgb(SHADOW, F.FADE, 2.0)) } }),
        L.emitter({ name = "NE_Smoke", comment = "10 teal shadow glows 90 -> 140 cm wrapping her, clearing (r1c: the smoke sheet stayed a faint smudge even brightened; a glow reads on the floor).", material = "gen_shape_glow", life = { 0.6, 0.8 }, count = 10, at = 0.15, dur = 1.2, sort = -1,
          spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 40.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 140.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.3, 1.1, 1.0, 0.6 * " .. F.PULSE .. ")") } }),
      },
    })
  end

  -- `a02t_windrun` (R 融影術: invisible, 20-24 s, on her; her own side sees it). Shadow wisps rising off her and dark teal
  -- wind at her feet; loops. (Before 2026-11-16: a haze sampled from her skinned mesh, a GPU emitter compiled at each
  -- game's first play.)
  E.a02t_meld = function(_)
    return L.system({
      name = "NS_gen_a02t_meld",
      comment = "A02 融影術 (redesign 2026-11-16): 10 dark teal shadow wisps a second rising round her body, 6 dark teal wind streaks a second at her feet; loops.",
      props = { "Color Tint = (0.4, 1.0, 0.9, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Wisps", comment = "24 teal shadow wisps a second rising round her body, 20 -> 45 cm glows (r1c: the smoke sheet barely read even brightened).", material = "gen_shape_glow", life = { 0.6, 0.9 }, rate = 24, loop = "Infinite", dur = 1.0, sort = -1,
          spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 45.0);",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));", SPIN },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(20.0, 45.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.3, 1.3, 1.15, 0.8 * " .. F.PULSE .. ")") } }),
        wind({ name = "NE_Wind", comment = "6 dark teal wind streaks a second at her feet.", rate = 6, loop = "Infinite", z = 20, r = 50, up = 10, col = SHADOW, k = 1.8, a = "0.7", size = { 8, 80 } }),
      },
    })
  end
end
