-- Section 3 Shared Global VFX (docs/character_pipeline/vfx-requirements-all-heroes.md section 3,
-- docs/character_pipeline/vfx-design/shared-global.md; redesign 2026-11-13 / redesign 2026-12-20).
--
-- Core rule (2026-12-20 user directive): "不要用序列圖，應該要用一張圖加程序計算"
-- Every system here uses ONLY single-frame 512x512 textures (Cols = 1) combined with procedural calculation
-- (M_OmFxProc dual-octave scrolling/twisting/eroding noise, M_OmFxShape per-pixel distance fields, M_OmFxDark
-- flat-top scene modulate, curl noise, velocity alignment). Zero flipbooks. All final HDR channels <= 1.8.
local F = require("fx_gen.forms")
local K = require("fx_gen.kit")

return function(E)
  local A = "Particles.NormalizedAge"
  local PULSE = "sin(3.14159 * Particles.NormalizedAge)"
  local FADE = "(1.0 - Particles.NormalizedAge)"
  local SOLVE = F.SOLVE
  local SPIN_SPAWN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"

  -- Safe literal HDR float4 helper: caps max RGB channel to 1.72 so final colour x tint never exceeds 1.8.
  local function rgba(r, g, b, a)
    local m = math.max(r, g, b, 0.001)
    if m > 1.72 then
      local s = 1.72 / m
      r, g, b = r * s, g * s, b * s
    end
    return ("float4(%.4g, %.4g, %.4g, %s)"):format(r, g, b, a or "1.0")
  end

  -- Tint-driven float4 helper: User.Tint * k where k <= 1.72 (so even with a 1.0 tint channel, final <= 1.72 <= 1.8).
  local function tinted(k, a)
    if k > 1.72 then k = 1.72 end
    local ks = ("%.4g"):format(k)
    return ("float4(User.Tint.r * %s, User.Tint.g * %s, User.Tint.b * %s, %s)"):format(ks, ks, ks, a or "1.0")
  end

  local function ring_loc(L, r, disc)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s%s);")
      :format(L.num(r), disc and ", DiscCoverage = 1.0" or "")
  end

  local function sphere_loc(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end

  -- Procedural single-texture billowing / swirling / eroding sprite emitter (M_OmFxProc instances: gen_proc_*).
  local function proc_puffs(L, o)
    local spawn = { L.pos(o.x or 0, o.y or 0, o.z or 80) }
    if o.ring then spawn[#spawn + 1] = ring_loc(L, o.ring, o.disc)
    elseif o.sphere then spawn[#spawn + 1] = sphere_loc(L, o.sphere) end
    if o.speed then
      spawn[#spawn + 1] = ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));")
        :format(L.num(o.speed[1]), L.num(o.speed[2]))
    end
    if o.up then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up)) end
    spawn[#spawn + 1] = SPIN_SPAWN
    local update = {}
    if o.drag then update[#update + 1] = ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(L.num(o.drag)) end
    if o.noise then update[#update + 1] = F.noise(o.noise, o.noise_freq or 3) end
    if o.speed or o.up or o.noise or o.drag then update[#update + 1] = SOLVE end
    local turn = o.turn or 75
    update[#update + 1] = ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * lerp(%s, %s, frac(Particles.MaterialRandom * 5.7)) };")
      :format(L.num(-turn), L.num(turn))
    local w_mul = L.num(o.w or 1.0)
    local h_mul = L.num(o.h or 1.0)
    update[#update + 1] = ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * lerp(%s, %s, %s) * %s };")
      :format(w_mul, h_mul, L.num(o.from), L.num(o.to or o.from), o.ease == "out" and F.EASE_OUT or A, L.S)
    update[#update + 1] = L.color(o.color)
    return L.emitter({
      name = o.name, comment = o.comment, material = o.material or "gen_proc_mist",
      life = o.life or 0.7, count = o.count, rate = o.rate, loop = o.loop, at = o.at, dur = o.dur or 1.0,
      face = o.face or "camera", camera = o.camera or 25, sort = o.sort,
      spawn = spawn, update = update,
    })
  end

  -- ===================================================================================================================
  -- 1. Basic Attack Hit (`fx_hit` -> `NS_gen_fx_hit`) & Ranged Projectile Hit (`fx_impact_ring` -> `NS_gen_fx_impact_ring`)
  -- Strength 1, <= 0.28 s, dark contrast core so multiple hits never burn white, zero rings, zero flipbooks.
  E.fx_hit = function(L)
    return L.system({
      name = "NS_gen_fx_hit",
      comment = "Shared melee/damage hit (redesign 2026-11-13 / 2026-12-20, zero flipbooks): dark core, hot core, textured rays, velocity sparks, procedural eroding mist, 0.28 s.",
      props = { "Color Tint = (1.0, 0.42, 0.08, 1.0)" },
      dur = 0.45,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_DarkCore", comment = "Dark contrast cushion 125 cm so stacked hits do not wash white.",
          material = "gen_alice_dark", z = 95, camera = 38, life = 0.16, count = 1, dur = 0.45, from = 115, to = 130, sort = -1,
          color = rgba(0.04, 0.02, 0.02, "0.52 * " .. FADE) }),
        F.shape({ name = "NE_Core", comment = "Compact hot core 30 cm, 2 frames.",
          material = "gen_shape_glow", z = 95, camera = 52, life = 0.065, count = 1, dur = 0.45, from = 32, to = 20, sort = 3,
          color = rgba(1.7, 1.35, 0.85, FADE) }),
        F.shape({ name = "NE_Rays", comment = "Textured chipped flare rays 125 cm, spinning slightly, 0.11 s.",
          material = "gen_flare_rays", z = 95, camera = 46, life = 0.11, count = 1, dur = 0.45, from = 95, to = 130, ease = "out",
          rot = "random", spin = 28, sort = 2, color = tinted(1.65, "saturate(Particles.Age / 0.012) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        F.fling({ name = "NE_Sparks", comment = "10 velocity-stretched sparks flung out and braked.",
          material = "gen_shape_streak", count = 10, dur = 0.45, z = 95, radius = 8, speed = { 240, 520 }, drag = 5.0,
          noise = 110, size = { 5, 28 }, life = { 0.12, 0.24 }, camera = 44, color = tinted(1.7, FADE) }),
        proc_puffs(L, { name = "NE_Mist", comment = "Single-texture procedural eroding impact puff 105 cm, 0.26 s.",
          material = "gen_proc_mist", count = 2, dur = 0.45, z = 95, sphere = 10, from = 65, to = 110, ease = "out",
          life = { 0.2, 0.27 }, camera = 34, color = tinted(1.1, "0.65 * " .. FADE) }),
      },
    })
  end

  E.fx_impact_ring = function(L)
    return L.system({
      name = "NS_gen_fx_impact_ring",
      comment = "Shared ranged projectile hit (redesign 2026-11-13 / 2026-12-20, zero flipbooks): dark core, procedural crescent snap, star core, sparks, procedural mist, 0.28 s. No ground ring.",
      props = { "Color Tint = (1.0, 0.45, 0.04, 1.0)" },
      dur = 0.45,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_DarkCore", comment = "Dark contrast core 120 cm.",
          material = "gen_alice_dark", z = 92, camera = 38, life = 0.15, count = 1, dur = 0.45, from = 110, to = 125, sort = -1,
          color = rgba(0.04, 0.02, 0.02, "0.5 * " .. FADE) }),
        F.shape({ name = "NE_SnapStar", comment = "Four-point crisp star 95 -> 48 cm.",
          material = "gen_alice_star4", z = 92, camera = 50, life = 0.1, count = 1, dur = 0.45, from = 95, to = 48,
          rot = "random", spin = 45, sort = 3, color = rgba(1.7, 1.35, 0.75, FADE) }),
        F.shape({ name = "NE_ImpactArc", comment = "Procedural crescent deflection arc 115 cm.",
          material = "gen_shape_arc", z = 92, camera = 46, life = 0.14, count = 1, dur = 0.45, from = 75, to = 118, ease = "out",
          rot = "random", spin = 55, sort = 2, color = tinted(1.65, FADE) }),
        F.fling({ name = "NE_Sparks", comment = "9 sparks flung radially.",
          material = "gen_shape_streak", count = 9, dur = 0.45, z = 92, radius = 8, speed = { 220, 480 }, drag = 4.5,
          noise = 100, size = { 5, 26 }, life = { 0.13, 0.24 }, camera = 44, color = tinted(1.7, FADE) }),
        proc_puffs(L, { name = "NE_Wisp", comment = "Procedural eroding puff 95 cm.",
          material = "gen_proc_mist", count = 2, dur = 0.45, z = 92, sphere = 8, from = 55, to = 98, ease = "out",
          life = 0.24, camera = 34, color = tinted(1.05, "0.6 * " .. FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 2. Critical Hit (`fx_crit` -> `NS_gen_fx_crit`)
  -- Strength 2, <= 0.36 s: crisper and one tier larger than fx_hit, never ultimate-sized (7.5 third review).
  E.fx_crit = function(L)
    local function cut(name, deg, at)
      return F.shape({
        name = name, comment = ("Procedural slash beam 165 cm at %s deg."):format(deg),
        material = "gen_shape_beam", z = 96, camera = 50, life = 0.14, count = 1, at = at, dur = 0.5,
        from = 165, to = 175, w = 0.13, h = 1.0, rot = deg, sort = 2,
        color = rgba(1.72, 1.15, 0.25, "saturate(Particles.Age / 0.015) * pow(1.0 - Particles.NormalizedAge, 1.6)"),
      })
    end
    return L.system({
      name = "NS_gen_fx_crit",
      comment = "Shared critical hit (redesign 2026-11-13 / 2026-12-20, zero flipbooks): dark core, hot core, twin procedural cross-cuts, textured flare, near/far sparks, eroding gold mist, 0.36 s.",
      props = { "Color Tint = (1.0, 0.55, 0.05, 1.0)" },
      dur = 0.5,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 280.0)",
      emitters = {
        F.shape({ name = "NE_DarkCore", comment = "Dark contrast core 165 cm.",
          material = "gen_alice_dark", z = 96, camera = 38, life = 0.2, count = 1, dur = 0.5, from = 150, to = 170, sort = -1,
          color = rgba(0.05, 0.025, 0.02, "0.62 * " .. FADE) }),
        F.shape({ name = "NE_Core", comment = "Hot gold-white core 40 cm, 2 frames.",
          material = "gen_shape_glow", z = 96, camera = 54, life = 0.07, count = 1, dur = 0.5, from = 42, to = 24, sort = 4,
          color = rgba(1.72, 1.52, 0.98, FADE) }),
        cut("NE_CutA", 42, 0),
        cut("NE_CutB", -42, 0.025),
        F.shape({ name = "NE_Flare", comment = "Textured gold flare rays 185 cm, 0.12 s.",
          material = "gen_flare_rays", z = 96, camera = 48, life = 0.12, count = 1, dur = 0.5, from = 140, to = 190, ease = "out",
          rot = "random", spin = 32, sort = 3, color = tinted(1.68, "saturate(Particles.Age / 0.012) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        F.fling({ name = "NE_SparksNear", comment = "10 dense short sparks near impact.",
          material = "gen_shape_streak", count = 10, dur = 0.5, z = 96, radius = 10, speed = { 220, 440 }, drag = 4.5,
          noise = 130, size = { 6, 24 }, life = { 0.14, 0.25 }, camera = 46, color = tinted(1.7, FADE) }),
        F.fling({ name = "NE_SparksFar", comment = "4 longer fast gold streaks (7.6 near-dense / far-sparse).",
          material = "gen_shape_streak", count = 4, dur = 0.5, z = 96, radius = 14, speed = { 520, 780 }, drag = 3.5,
          size = { 8, 46 }, life = { 0.18, 0.3 }, camera = 46, color = rgba(1.72, 1.28, 0.42, FADE) }),
        proc_puffs(L, { name = "NE_Afterglow", comment = "Procedural eroding amber-gold mist 140 cm, 0.32 s.",
          material = "gen_proc_mist", count = 2, dur = 0.5, z = 96, sphere = 12, from = 85, to = 142, ease = "out",
          life = 0.32, camera = 34, color = tinted(1.15, "0.62 * " .. FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 3. Generic Buff (`fx_buff_generic` -> `NS_gen_aura_motes`)
  -- Strength <= 1.5, champagne tint, subtle rising chevrons + single-texture procedural wisps, zero flipbooks.
  E.aura_motes = function(L)
    return L.system({
      name = "NS_gen_aura_motes",
      comment = "Shared generic buff (redesign 2026-11-13 / 2026-12-20, zero flipbooks): onset flare, soft ground glow, procedural rising wisps, chevrons and curl-noise motes; loops.",
      props = { "Color Tint = (1.0, 0.88, 0.7, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 280.0)",
      emitters = {
        -- Onset peak: fires only when Emitter.Age < 0.2 s via alpha gate so looping status still has a crisp start!
        F.shape({ name = "NE_OnsetRays", comment = "Onset flare rays 145 cm on buff application (gated to first loop).",
          material = "gen_flare_rays", z = 95, camera = 42, life = 0.16, count = 1, loop = "Infinite", dur = 1.0,
          from = 110, to = 150, ease = "out", rot = "random", spin = 25,
          color = tinted(1.45, "(1.0 - step(0.25, Emitter.Age)) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        L.ground({ name = "NE_GroundGlow", comment = "Soft breathing glow 155 cm under the feet (not a ring).",
          material = "gen_alice_glow", life = 1.1, rate = 1.6, loop = "Infinite", z = 4, from = 145, to = 165,
          color = tinted(0.95, "0.42 * " .. PULSE) }),
        proc_puffs(L, { name = "NE_ProcWisps", comment = "Procedural rising aura mist round the legs, 2.5 a second.",
          material = "gen_proc_wisp", rate = 2.5, loop = "Infinite", z = 35, ring = 42, up = 55,
          from = 65, to = 95, life = { 0.85, 1.15 }, camera = 18, color = tinted(0.85, "0.48 * " .. PULSE) }),
        L.emitter({ name = "NE_Chevrons", comment = "Rising buff chevrons, 3.2 a second.",
          material = "gen_alice_chevrons", life = 0.9, rate = 3.2, loop = "Infinite", camera = 36,
          spawn = { L.pos(0, 0, 32), ring_loc(L, 50), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 105.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(26.0, 36.0, %s) * %s };"):format(A, L.S),
            L.color(tinted(1.45, PULSE)) } }),
        F.fling({ name = "NE_Motes", comment = "7 gentle wandering motes a second rising round the body.",
          material = "gen_shape_glow", rate = 7, loop = "Infinite", z = 28, shape = "ring", radius = 48,
          speed = { 6, 22 }, up = 135, drag = 1.2, noise = 95, tumble = 90, keep = true,
          size = { 10, 16 }, life = { 0.65, 0.95 }, camera = 30, color = tinted(1.5, PULSE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 4. Generic Move Slow (`move_slow` & `fx_slow` -> `NS_gen_slow`)
  -- Strength 1.5: dragging procedural mire around the legs/feet + downward chevrons + heavy falling drops.
  E.slow = function(L)
    return L.system({
      name = "NS_gen_slow",
      comment = "Shared move slow (redesign 2026-11-13 / 2026-12-20, zero flipbooks): procedural swirling mire at the ankles, downward chevrons, heavy dragging drops, cold glints; loops.",
      props = { "Color Tint = (0.35, 0.55, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-170.0, -170.0, -20.0, 170.0, 170.0, 240.0)",
      emitters = {
        proc_puffs(L, { name = "NE_AnkleMire", comment = "Procedural swirling deep-indigo drag mire at the feet (ground-aligned, not a ring).",
          material = "gen_proc_swirl", face = "ground", rate = 2.5, loop = "Infinite", z = 6, ring = 18,
          from = 155, to = 190, life = 1.0, turn = 115, color = rgba(0.06, 0.18, 0.62, "0.86 * " .. PULSE) }),
        proc_puffs(L, { name = "NE_LegHaze", comment = "Procedural eroding cold indigo haze clinging to the legs, 2.6 a second.",
          material = "gen_proc_mist", rate = 2.6, loop = "Infinite", z = 48, ring = 36, up = -28,
          from = 78, to = 112, life = { 0.85, 1.15 }, camera = 22, color = rgba(0.12, 0.32, 0.78, "0.74 * " .. PULSE) }),
        L.emitter({ name = "NE_ChevronsDown", comment = "Downward chevrons sinking past the waist and knees, 3.8 a second.",
          material = "gen_alice_chevrons_down", life = 0.85, rate = 3.8, loop = "Infinite", camera = 38,
          spawn = { L.pos(0, 0, 142), ring_loc(L, 50), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -118.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(36.0, 46.0, %s) * %s };"):format(A, L.S),
            L.color(rgba(0.38, 1.18, 1.7, PULSE)) } }),
        F.fling({ name = "NE_DragDrops", comment = "11 heavy velocity-stretched droplets pulled downward.",
          material = "gen_shape_streak", rate = 11, loop = "Infinite", z = 118, shape = "ring", radius = 46,
          speed = { 5, 18 }, up = -165, gravity = 240, drag = 1.0,
          size = { 7, 36 }, life = { 0.45, 0.65 }, camera = 32, color = rgba(0.42, 1.15, 1.7, FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 5. Generic Stun (`generic_stunned` & `fx_stun` -> `NS_gen_stun`)
  -- Strength 2: 3 orbiting stars over head + procedural swirling dizzy ribbon + star glints + amber ground glow.
  E.stun = function(L)
    local step = 6.283185 / 3
    return L.system({
      name = "NS_gen_stun",
      comment = "Shared stun (redesign 2026-11-13 / 2026-12-20, zero flipbooks): onset star burst, 3 orbiting stars over head, procedural dizzy swirl, flickering glints, amber ground glow; loops.",
      props = { "Color Tint = (1.0, 0.85, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 280.0)",
      emitters = {
        F.shape({ name = "NE_OnsetSnap", comment = "Initial stun star flare 145 cm at head height (first loop only).",
          material = "gen_flare_rays", z = 200, camera = 44, life = 0.16, count = 1, loop = "Infinite", dur = 1.0,
          from = 105, to = 148, ease = "out", rot = "random", spin = 40,
          color = tinted(1.65, "(1.0 - step(0.25, Emitter.Age)) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        L.emitter({ name = "NE_OrbitStars", comment = "3 crisp four-point stars orbiting 46 cm out at z=202 cm.",
          material = "gen_alice_star4", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 34,
          update = {
            ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * %.4f + Emitter.Age * 6.2832) * 46.0, sin(float(Particles.UniqueID) * %.4f + Emitter.Age * 6.2832) * 46.0, 202.0 + 5.0 * sin(Emitter.Age * 9.0 + float(Particles.UniqueID) * 2.1)) * %s };"):format(step, step, L.S),
            "float Particles.SpriteRotation = hlsl { Emitter.Age * 180.0 + float(Particles.UniqueID) * 60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 44.0 * %s };"):format(L.S),
            L.color(tinted(1.7, "1.0")),
          } }),
        proc_puffs(L, { name = "NE_DizzySwirl", comment = "Procedural polar-swirled dizzy wisp flattened slightly at head height.",
          material = "gen_proc_wisp", rate = 3.0, loop = "Infinite", z = 198, from = 95, to = 115, w = 1.15, h = 0.62,
          life = 0.75, turn = 160, camera = 26, color = tinted(1.25, "0.62 * " .. PULSE) }),
        F.fling({ name = "NE_StarDust", comment = "8 wandering star glints a second shedding from the orbit.",
          material = "gen_alice_star4", rate = 8, loop = "Infinite", z = 198, shape = "ring", radius = 44,
          speed = { 12, 42 }, up = 20, drag = 1.8, noise = 120, tumble = 180, keep = true,
          size = { 14, 22 }, life = { 0.35, 0.55 }, camera = 36, color = tinted(1.65, PULSE) }),
        L.ground({ name = "NE_GroundGlow", comment = "Warm amber breathing ground glow 230 cm so stun reads on bright grass.",
          material = "gen_alice_glow", life = 1.1, rate = 2.0, loop = "Infinite", z = 4, from = 215, to = 240,
          color = rgba(1.55, 0.88, 0.14, "0.52 * " .. PULSE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 6. Generic Silence (`fx_silence` -> `NS_gen_silence`)
  -- Strength 2: violet seal cross stamped over head + procedural eroding seal mist + sinking rune motes.
  E.silence = function(L)
    return L.system({
      name = "NS_gen_silence",
      comment = "Shared silence (redesign 2026-11-13 / 2026-12-20, zero flipbooks): overhead seal cross stamp, secondary sinking crosses, procedural violet mist, falling rune motes; loops.",
      props = { "Color Tint = (0.65, 0.3, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-170.0, -170.0, -20.0, 170.0, 170.0, 290.0)",
      emitters = {
        -- Main overhead seal cross bobbing gently above nameplate (z=218), stamped in at onset from 1.45x
        L.emitter({ name = "NE_OverheadSeal", comment = "Primary forbidden-speech seal cross 62 cm above the head.",
          material = "fx_seal_cross", life = 1.05, count = 1, loop = "Infinite", dur = 1.0, camera = 38,
          spawn = { L.pos(0, 0, 218) },
          update = {
            ("Position Particles.Position = hlsl { float3(0.0, 0.0, 218.0 + 4.0 * sin(Emitter.Age * 3.1416)) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 62.0 * lerp(1.45, 1.0, saturate(Emitter.Age / 0.22)) * %s };"):format(L.S),
            L.color(rgba(0.42, 0.14, 0.88, "0.92 * (0.85 + 0.15 * sin(Emitter.Age * 4.5))")),
          } }),
        L.emitter({ name = "NE_SinkingSeals", comment = "Smaller seal crosses drifting down round the shoulders, 1.8 a second.",
          material = "fx_seal_cross", life = 0.9, rate = 1.8, loop = "Infinite", camera = 36,
          spawn = { L.pos(0, 0, 190), ring_loc(L, 48), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -95.0));" },
          update = { SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(34.0, 48.0, frac(Particles.MaterialRandom * 7.13)) * %s };"):format(L.S),
            L.color(rgba(0.36, 0.12, 0.78, PULSE)) } }),
        proc_puffs(L, { name = "NE_SealMist", comment = "Procedural eroding deep-violet seal mist around upper torso and head.",
          material = "gen_proc_mist", rate = 2.6, loop = "Infinite", z = 145, sphere = 32, up = -25,
          from = 75, to = 108, life = { 0.85, 1.15 }, camera = 22, color = rgba(0.24, 0.06, 0.52, "0.82 * " .. PULSE) }),
        F.fling({ name = "NE_SealMotes", comment = "9 violet motes a second sinking with curl noise.",
          material = "gen_alice_star4", rate = 9, loop = "Infinite", z = 185, shape = "ring", radius = 45,
          speed = { 6, 20 }, up = -110, drag = 1.2, noise = 95, tumble = 140, keep = true,
          size = { 12, 20 }, life = { 0.55, 0.85 }, camera = 32, color = rgba(1.02, 0.48, 1.58, FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 7. Generic Root (`fx_root` -> `NS_gen_root`)
  -- Strength 2: 5 procedural angled binding stakes clamping around the ankles + modulate ground shadow + procedural
  -- creeping wisp tendrils + upward binding sparks. Zero ground rings.
  E.root = function(L)
    local ang = "(float(Particles.UniqueID) * 1.25664)"
    return L.system({
      name = "NS_gen_root",
      comment = "Shared root (redesign 2026-11-13 / 2026-12-20, zero flipbooks): onset snap, dark ground anchor, 5 procedural binding stakes around ankles, procedural creeping wisps, root sparks; loops. No ring.",
      props = { "Color Tint = (0.4, 0.9, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-170.0, -170.0, -20.0, 170.0, 170.0, 220.0)",
      emitters = {
        F.shape({ name = "NE_OnsetSnap", comment = "Initial root clamp flare at ankle height (first loop only).",
          material = "gen_flare_rays", z = 38, camera = 40, life = 0.18, count = 1, loop = "Infinite", dur = 1.0,
          from = 100, to = 155, ease = "out", rot = "random", spin = -30,
          color = tinted(1.6, "(1.0 - step(0.25, Emitter.Age)) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        F.dark({ name = "NE_AnchorShade", comment = "Flat-top modulate dark patch 135 cm anchoring the feet.",
          material = "gen_dark_flat", rgb = { 0.52, 0.44, 0.34 }, alpha = 0.52, life = 1.05, count = 1,
          loop = "Infinite", dur = 1.0, from = 132, to = 138, curve = "1.0" }),
        L.emitter({ name = "NE_BindStakes", comment = "5 procedural pointed shards clamping inward around the legs.",
          material = "gen_shape_shard", life = 1.0, count = 5, dur = 1.0, loop = "Infinite", camera = 28,
          spawn = {
            ("Position Particles.Position = hlsl { float3(cos(%s) * 62.0, sin(%s) * 62.0, 52.0) * %s };"):format(ang, ang, L.S),
          },
          update = {
            "float Particles.SpriteRotation = hlsl { (frac(float(Particles.UniqueID) * 0.37) - 0.5) * 34.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(42.0, 128.0) * (0.9 + 0.12 * %s) * %s };"):format(PULSE, L.S),
            L.color(tinted(1.55, "0.75 + 0.25 * " .. PULSE)),
          } }),
        proc_puffs(L, { name = "NE_BindWisps", comment = "Procedural creeping tendrils wrapping the ankles, 3 a second.",
          material = "gen_proc_wisp", rate = 3.0, loop = "Infinite", z = 36, ring = 44, up = 20,
          from = 75, to = 105, life = { 0.75, 1.0 }, turn = 95, camera = 24, color = tinted(1.3, "0.62 * " .. PULSE) }),
        F.fling({ name = "NE_RootSparks", comment = "8 binding motes a second rising from the shackles.",
          material = "gen_shape_streak", rate = 8, loop = "Infinite", z = 20, shape = "ring", radius = 56,
          speed = { 8, 25 }, up = 140, drag = 1.8, noise = 100,
          size = { 6, 26 }, life = { 0.4, 0.65 }, camera = 30, color = tinted(1.65, FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 8. Generic Disarm (`fx_disarm` -> `NS_gen_disarm`, NEW!)
  -- Declares `Position MuzzleAt = (0.0, 0.0, 95.0)`: AOmUnitActor::HangStatusFxOnWeapon automatically attaches it
  -- onto the held weapon's tip/blade (with local (0,0,95)*Scale placed right on the weapon tip!), or leaves it on the
  -- unit root (where z=95 sits at weapon/hand height) when the unit has no weapon mesh!
  E.disarm = function(L)
    local function lock_bar(name, deg)
      return F.shape({
        name = name, comment = ("Crossed weapon-seal bar at %d deg."):format(deg),
        material = "gen_shape_beam", z = 95, camera = 42, life = 1.0, count = 1, loop = "Infinite", dur = 1.0,
        from = 96, to = 104, w = 0.16, h = 1.0, rot = deg, sort = 2,
        color = tinted(1.62, "0.72 + 0.28 * " .. PULSE),
      })
    end
    return L.system({
      name = "NS_gen_disarm",
      comment = "Shared disarm on weapon (redesign 2026-11-13 / 2026-12-20, zero flipbooks): MuzzleAt weapon seal, onset lock flare, crossed seal bars, procedural shackle chains, falling iron sparks; loops.",
      props = { "Color Tint = (0.95, 0.28, 0.22, 1.0)", "Position MuzzleAt = (0.0, 0.0, 95.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -40.0, 160.0, 160.0, 240.0)",
      emitters = {
        F.shape({ name = "NE_OnsetLock", comment = "Initial crimson weapon-lock flare 135 cm (first loop only).",
          material = "gen_flare_rays", z = 95, camera = 46, life = 0.18, count = 1, loop = "Infinite", dur = 1.0,
          from = 95, to = 138, ease = "out", rot = "random", spin = 35,
          color = tinted(1.68, "(1.0 - step(0.25, Emitter.Age)) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        lock_bar("NE_LockBarA", 48),
        lock_bar("NE_LockBarB", -48),
        proc_puffs(L, { name = "NE_ShackleChains", comment = "Procedural twisting chain seal 82 cm around the weapon.",
          material = "gen_proc_chains", rate = 2.0, loop = "Infinite", z = 95, from = 76, to = 88,
          life = 1.0, turn = 65, camera = 38, color = tinted(1.45, "0.78 * " .. PULSE) }),
        proc_puffs(L, { name = "NE_SealMist", comment = "Procedural eroding dark-crimson seal haze 78 cm.",
          material = "gen_proc_mist", rate = 2.4, loop = "Infinite", z = 95, sphere = 14,
          from = 58, to = 82, life = 0.85, camera = 28, color = rgba(0.32, 0.04, 0.05, "0.8 * " .. PULSE) }),
        F.fling({ name = "NE_IronSparks", comment = "7 sealed-weapon sparks a second dropping under gravity.",
          material = "gen_shape_streak", rate = 7, loop = "Infinite", z = 95, radius = 16,
          speed = { 18, 55 }, up = -40, gravity = 260, drag = 1.5,
          size = { 5, 22 }, life = { 0.35, 0.55 }, camera = 40, color = rgba(1.68, 0.85, 0.45, FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 9. Generic Magic Immunity (`fx_magic_immune` -> `NS_gen_magic_immune`, NEW!)
  -- A thin cyan contour with glinting arcs and 3 runes outside the shoulders. The body stays clear, also under
  -- invulnerable's contour, which is larger (S-035, 2026-12-25: a state must not hide the body it is on).
  E.magic_immune = function(L)
    local step = 6.283185 / 3
    return L.system({
      name = "NS_gen_magic_immune",
      comment = "Shared magic immunity (2026-12-25): thin cyan contour 166 cm with glinting arcs, 3 runes orbiting outside the shoulders, onset rays; the body stays clear; loops. No ground ring.",
      props = { "Color Tint = (0.3, 0.88, 0.95, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-190.0, -190.0, -20.0, 190.0, 190.0, 270.0)",
      emitters = {
        F.shape({ name = "NE_OnsetFlare", comment = "Activation rays 175 cm (first loop only).",
          material = "gen_flare_rays", z = 98, camera = 46, life = 0.18, count = 1, loop = "Infinite", dur = 1.0,
          from = 125, to = 178, ease = "out", rot = "random", spin = 30,
          color = rgba(0.5, 1.4, 1.65, "(1.0 - step(0.25, Emitter.Age)) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        L.glow({ name = "NE_Contour", comment = "Thin contour 166 cm; the middle is empty.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 98, camera = 20,
          from = 163, to = 169, color = rgba(0.425, 1.19, 1.4025, "0.45 * " .. PULSE) }),
        L.glow({ name = "NE_Arcs", comment = "Short arcs glinting along the contour.", material = "gen_shape_arc", life = 0.8, rate = 3, loop = "Infinite", z = 98, camera = 25, spin = true,
          from = 163, to = 169, color = rgba(0.5, 1.4, 1.65, "0.8 * " .. PULSE) }),
        L.emitter({ name = "NE_WardRunes", comment = "3 runes orbiting outside the shoulders.", material = "gen_proc_rune", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 10,
          update = {
            ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * %.4f + Emitter.Age * 2.0944) * 74.0, sin(float(Particles.UniqueID) * %.4f + Emitter.Age * 2.0944) * 74.0, 98.0) * %s };"):format(step, step, L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 30.0 * %s };"):format(L.S),
            L.color(rgba(0.5, 1.4, 1.65, "0.9")),
          } }),
      },
    })
  end

  -- ===================================================================================================================
  -- 10. Generic Invulnerability (`fx_invulnerable` -> `NS_gen_invulnerable`, NEW!)
  -- A thin gold contour outside magic immunity's, a dark contrast base, the 8-segment wheel over the head and light
  -- streaks rising outside the body, which stays clear (S-035, 2026-12-25).
  E.invulnerable = function(L)
    return L.system({
      name = "NS_gen_invulnerable",
      comment = "Shared invulnerable (2026-12-25): thin gold contour 176 cm (outside the magic immunity one) with glinting arcs, dark contrast base on the ground, crown wheel over the head, light streaks rising outside the body, onset rays; the body stays clear; loops. No ground ring.",
      props = { "Color Tint = (1.0, 0.72, 0.14, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        F.dark({ name = "NE_AegisShade", comment = "Warm dark cushion 148 cm, so the gold stays rich on bright grass.",
          material = "gen_dark_flat", rgb = { 0.46, 0.36, 0.24 }, alpha = 0.45, life = 1.05, count = 1,
          loop = "Infinite", dur = 1.0, from = 144, to = 150, curve = "1.0" }),
        F.shape({ name = "NE_OnsetAegis", comment = "Golden burst rays 210 cm (first loop only).",
          material = "gen_flare_rays", z = 102, camera = 48, life = 0.2, count = 1, loop = "Infinite", dur = 1.0,
          from = 145, to = 212, ease = "out", rot = "random", spin = 28,
          color = rgba(1.72, 1.22, 0.2, "(1.0 - step(0.25, Emitter.Age)) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        L.glow({ name = "NE_Contour", comment = "Gold contour 176 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 20,
          from = 173, to = 179, color = rgba(1.72, 1.22, 0.2, "0.6 * " .. PULSE) }),
        L.glow({ name = "NE_Arcs", comment = "Gold arcs glinting along the contour.", material = "gen_shape_arc", life = 0.8, rate = 3, loop = "Infinite", z = 100, camera = 25, spin = true,
          from = 173, to = 179, color = rgba(1.72, 1.22, 0.2, "0.9 * " .. PULSE) }),
        F.shape({ name = "NE_CrownWheel", comment = "8-segment golden wheel 74 cm turning above the head (camera-facing).",
          material = "gen_shape_wheel", z = 212, camera = 40, life = 1.05, count = 1, loop = "Infinite", dur = 1.0,
          from = 72, to = 74, rot = 0, spin = 45,
          color = rgba(1.72, 1.22, 0.2, "0.92 * (0.88 + 0.12 * sin(Emitter.Age * 4.0))") }),
        F.fling({ name = "NE_SacredFeathers", comment = "8 golden light streaks a second rising outside the body.",
          material = "gen_shape_streak", rate = 8, loop = "Infinite", z = 20, shape = "ring", radius = 76,
          speed = { 4, 12 }, up = 220, drag = 1.5,
          size = { 9, 46 }, life = { 0.45, 0.7 }, camera = 5, color = rgba(1.72, 1.22, 0.2, FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 11. Generic Invisibility (`fx_invis_enter`, `fx_invis_exit`, `fx_invis` -> `NS_gen_invis_*`, NEW!)
  -- Enter (0.55 s): inward-gathering shadow streaks + procedural dissolving twilight veil.
  -- Exit (0.5 s): crisp reveal glint + outward-parting procedural mist + scattered cyan shards.
  -- Looping status (`fx_invis`): ultra-subtle ally-visible drifting wisps paired with M_OmStealthOverlay.dss.
  E.invis_enter = function(L)
    return L.system({
      name = "NS_gen_invis_enter",
      comment = "Shared stealth enter transition (redesign 2026-11-13 / 2026-12-20, zero flipbooks): inward-collapsing streaks, dissolving phantom veil, core dim, subtle ground shadow, 0.55 s.",
      props = { "Color Tint = (0.42, 0.82, 0.96, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        F.dark({ name = "NE_ShadowDip", comment = "Brief ground shadow 155 -> 85 cm contracting as the unit vanishes.",
          material = "gen_dark_flat", rgb = { 0.42, 0.52, 0.62 }, alpha = 0.48, life = 0.4, count = 1, dur = 0.7,
          from = 155, to = 85 }),
        L.emitter({ name = "NE_InwardStreaks", comment = "14 twilight streaks pulled inward into the body.",
          material = "gen_shape_streak", life = 0.32, count = 14, dur = 0.7, face = "velocity", camera = 32,
          spawn = { L.pos(0, 0, 92), ring_loc(L, 125),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = -380.0, Maximum = -280.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 35.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(9.0, 56.0) * %s * %s };"):format(PULSE, L.S),
            L.color(tinted(1.55, PULSE)) } }),
        proc_puffs(L, { name = "NE_DissolveVeil", comment = "Procedural noise-eroded stealth veil 165 -> 95 cm folding inward.",
          material = "gen_proc_wisp", count = 4, dur = 0.7, z = 92, sphere = 22,
          from = 165, to = 95, life = { 0.38, 0.52 }, turn = 130, camera = 34, color = tinted(1.3, "0.72 * " .. FADE) }),
        F.shape({ name = "NE_VanishCore", comment = "Soft twilight wink 90 -> 20 cm at chest.",
          material = "gen_shape_glow", z = 95, camera = 42, life = 0.25, count = 1, at = 0.12, dur = 0.7,
          from = 90, to = 20, color = rgba(0.75, 1.4, 1.68, FADE) }),
      },
    })
  end

  E.invis_exit = function(L)
    return L.system({
      name = "NS_gen_invis_exit",
      comment = "Shared stealth exit reveal (redesign 2026-11-13 / 2026-12-20, zero flipbooks): reveal star snap, parting procedural mist, outward cyan glints, ground shadow fade, 0.5 s.",
      props = { "Color Tint = (0.42, 0.82, 0.96, 1.0)" },
      dur = 0.65,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        F.dark({ name = "NE_RevealShade", comment = "Ground shadow 95 -> 160 cm expanding as the unit reappears.",
          material = "gen_dark_flat", rgb = { 0.45, 0.52, 0.58 }, alpha = 0.42, life = 0.35, count = 1, dur = 0.65,
          from = 95, to = 160, ease = "out" }),
        F.shape({ name = "NE_RevealRays", comment = "Crisp reveal rays 155 cm at chest, 0.12 s.",
          material = "gen_flare_rays", z = 95, camera = 46, life = 0.12, count = 1, dur = 0.65,
          from = 105, to = 158, ease = "out", rot = "random", spin = 30,
          color = rgba(0.85, 1.48, 1.7, "saturate(Particles.Age / 0.012) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        proc_puffs(L, { name = "NE_PartingMist", comment = "4 procedural mist wisps flung outward and eroding.",
          material = "gen_proc_mist", count = 4, dur = 0.65, z = 90, ring = 24, speed = { 90, 210 }, drag = 2.5,
          from = 75, to = 135, ease = "out", life = { 0.32, 0.48 }, camera = 28, color = tinted(1.2, "0.65 * " .. FADE) }),
        F.fling({ name = "NE_RevealGlints", comment = "12 velocity-stretched cyan glints scattering outward.",
          material = "gen_shape_streak", count = 12, dur = 0.65, z = 95, radius = 16, speed = { 200, 440 }, drag = 4.0,
          noise = 110, size = { 6, 28 }, life = { 0.18, 0.34 }, camera = 40, color = tinted(1.65, FADE) }),
      },
    })
  end

  E.invis = function(L)
    return L.system({
      name = "NS_gen_invis",
      comment = "Shared stealth ambient status for allies (redesign 2026-11-13 / 2026-12-20, zero flipbooks): quiet procedural phantom wisps and subtle twilight motes; loops.",
      props = { "Color Tint = (0.42, 0.82, 0.96, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 240.0)",
      emitters = {
        proc_puffs(L, { name = "NE_PhantomWisps", comment = "Quiet procedural eroding veil wisps round the body, 2.5 a second.",
          material = "gen_proc_wisp", rate = 2.5, loop = "Infinite", z = 82, sphere = 34, up = 32,
          from = 68, to = 96, life = { 0.85, 1.15 }, turn = 70, camera = 20, color = tinted(0.9, "0.38 * " .. PULSE) }),
        F.fling({ name = "NE_ShadowMotes", comment = "5 subtle drifting motes a second.",
          material = "gen_shape_glow", rate = 5, loop = "Infinite", z = 65, shape = "ring", radius = 44,
          speed = { 5, 16 }, up = 65, drag = 1.2, noise = 85, tumble = 60, keep = true,
          size = { 9, 15 }, life = { 0.65, 0.95 }, camera = 26, color = tinted(1.15, "0.55 * " .. PULSE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 12 & 13. Cast Area Range Hints (`spell_hint` -> `NS_gen_spell_hint`, `spell_hint_self` -> `NS_gen_spell_hint_self`)
  -- Pure procedural SDF + flat-top modulate so ANY User.Radius (150 to 1500 game units) renders razor-sharp!
  -- gen_shape_ring_fine has Width = 0.025, so multiplying diameter by 1 / 0.975 = 1.0256 places the ring band on the
  -- exact User.Radius boundary (7.5 rule 1).
  E.spell_hint = function(L)
    local d = K.area_diameter(400)
    local d_ring = ("(%s * 1.0256)"):format(d)
    local d_inner = ("(%s * 0.92)"):format(d)
    local r_spawn = ("(%s * 0.48)"):format(d)
    local ang = "(Particles.MaterialRandom * 6.283185)"
    return L.system({
      name = "NS_gen_spell_hint",
      comment = "Shared target-area cast windup hint (redesign 2026-11-13 / 2026-12-20, zero flipbooks): dark gathering floor, exact User.Radius SDF edge ring, turning procedural reticle ticks, inward-gathering streaks, 0.8 s.",
      props = { "Color Tint = (1.0, 0.36, 0.08, 1.0)", K.RADIUS_PROP },
      dur = 0.95,
      bounds = "box(-3200.0, -3200.0, -30.0, 3200.0, 3200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_DarkGather", comment = "Subtle modulate ground darkening across the target radius (windup = dark & gather).",
          material = "gen_dark_flat", life = 0.75, count = 1, dur = 0.95, face = "ground", sort = -1,
          spawn = { L.pos(0, 0, 2) },
          update = {
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(d, L.S),
            L.color(rgba(0.58, 0.46, 0.4, "0.34 * " .. PULSE)),
          } }),
        L.emitter({ name = "NE_ExactEdge", comment = "Crisp procedural ring sitting on exact User.Radius.",
          material = "gen_shape_ring_fine", life = 0.78, count = 1, dur = 0.95, face = "ground", sort = 2,
          spawn = { L.pos(0, 0, 5) },
          update = {
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(d_ring, L.S),
            L.color(tinted(1.68, "saturate(Particles.Age / 0.05) * " .. FADE)),
          } }),
        L.emitter({ name = "NE_ReticleWheel", comment = "Inner procedural 8-segment tick wheel turning slowly inside the edge.",
          material = "gen_shape_wheel", life = 0.75, count = 1, dur = 0.95, face = "ground", sort = 1,
          spawn = { L.pos(0, 0, 4) },
          update = {
            "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 28.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(d_inner, L.S),
            L.color(tinted(1.35, "0.68 * " .. PULSE)),
          } }),
        L.emitter({ name = "NE_InwardStreaks", comment = "16 energy streaks drawn inward from the perimeter toward the centre.",
          material = "gen_shape_streak", life = 0.55, count = 16, dur = 0.95, face = "axis",
          spawn = {
            "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
          },
          update = {
            ("Position Particles.Position = hlsl { float3(cos(%s), sin(%s), 0.0) * (%s * lerp(0.98, 0.25, Particles.NormalizedAge)) * %s + float3(0.0, 0.0, 8.0) * %s };"):format(ang, ang, r_spawn, L.S, L.S),
            ("Vector Particles.SpriteAlignment = hlsl { float3(-cos(%s), -sin(%s), 0.0) };"):format(ang, ang),
            ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, 58.0) * %s * %s };"):format(PULSE, L.S),
            L.color(tinted(1.6, PULSE)),
          } }),
      },
    })
  end

  E.spell_hint_self = function(L)
    local d = K.area_diameter(300)
    local d_ring = ("(%s * 1.0256)"):format(d)
    local r_spawn = ("(%s * 0.48)"):format(d)
    local ang = "(Particles.MaterialRandom * 6.283185)"
    return L.system({
      name = "NS_gen_spell_hint_self",
      comment = "Shared self-centred range hint (redesign 2026-11-13 / 2026-12-20, zero flipbooks): body-sized dark contrast, exact User.Radius fine SDF ring (no screen-filling disc on 1000-radius casts), caster pulse, perimeter motes, 0.75 s.",
      props = { "Color Tint = (0.38, 0.72, 1.0, 1.0)", K.RADIUS_PROP },
      dur = 0.9,
      bounds = "box(-3200.0, -3200.0, -30.0, 3200.0, 3200.0, 320.0)",
      emitters = {
        F.dark({ name = "NE_CasterShade", comment = "Body-sized 175 cm modulate contrast under the caster only.",
          material = "gen_dark_flat", rgb = { 0.48, 0.52, 0.62 }, alpha = 0.4, life = 0.65, count = 1, dur = 0.9,
          from = 165, to = 180 }),
        L.emitter({ name = "NE_ExactEdge", comment = "Crisp fine SDF boundary ring at exact User.Radius.",
          material = "gen_shape_ring_fine", life = 0.75, count = 1, dur = 0.9, face = "ground", sort = 2,
          spawn = { L.pos(0, 0, 5) },
          update = {
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(d_ring, L.S),
            L.color(tinted(1.62, "saturate(Particles.Age / 0.04) * " .. FADE)),
          } }),
        F.shape({ name = "NE_CasterPulse", comment = "Soft gather glow 150 cm at the caster's chest.",
          material = "gen_flare_rays", z = 85, camera = 38, life = 0.22, count = 1, dur = 0.9,
          from = 110, to = 155, ease = "out", rot = "random", spin = 24,
          color = tinted(1.45, FADE) }),
        L.emitter({ name = "NE_PerimeterMotes", comment = "14 motes rising along the skill's boundary ring.",
          material = "gen_shape_streak", life = 0.5, count = 14, dur = 0.9, camera = 25,
          update = {
            ("Position Particles.Position = hlsl { (float3(cos(%s), sin(%s), 0.0) * %s + float3(0.0, 0.0, 8.0 + 75.0 * Particles.NormalizedAge)) * %s };"):format(ang, ang, r_spawn, L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, 48.0) * %s * %s };"):format(PULSE, L.S),
            L.color(tinted(1.55, PULSE)),
          } }),
      },
    })
  end

  -- ===================================================================================================================
  -- 14. Generic Heal (`fx_heal` -> `NS_gen_heal`)
  -- Strength 2, 0.85 s: emerald-jade procedural upward light column + floating heal crosses + wandering vitality motes.
  E.heal = function(L)
    return L.system({
      name = "NS_gen_heal",
      comment = "Shared heal (redesign 2026-11-13 / 2026-12-20, zero flipbooks): chest onset flare, procedural upward light column, rising heal crosses, curl-noise vitality motes, soft ground glow, 0.85 s.",
      props = { "Color Tint = (0.3, 1.0, 0.45, 1.0)" },
      dur = 1.1,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 360.0)",
      emitters = {
        L.ground({ name = "NE_GroundGlow", comment = "Soft emerald ground glow 175 cm (no ring).",
          material = "gen_alice_glow", life = 0.7, count = 1, dur = 1.1, z = 4, from = 150, to = 185,
          color = tinted(1.05, "0.48 * " .. PULSE) }),
        F.shape({ name = "NE_OnsetRays", comment = "Gentle emerald-gold peak rays 145 cm at chest, 0.14 s.",
          material = "gen_flare_rays", z = 95, camera = 44, life = 0.14, count = 1, dur = 1.1,
          from = 105, to = 148, ease = "out", rot = "random", spin = 22,
          color = rgba(0.65, 1.68, 0.82, "saturate(Particles.Age / 0.015) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        L.emitter({ name = "NE_VitalColumn", comment = "Procedural scrolling emerald light column 135 x 290 cm.",
          material = "gen_proc_pillar", life = 0.62, count = 1, dur = 1.1, camera = 24,
          spawn = { L.pos(0, 0, 145) },
          update = {
            ("Vector2 Particles.SpriteSize = hlsl { float2(135.0 * (1.0 - 0.45 * %s), 290.0 * lerp(0.7, 1.05, %s)) * %s };"):format(A, A, L.S),
            L.color(tinted(1.35, PULSE)),
          } }),
        L.emitter({ name = "NE_HealCrosses", comment = "6 healing cross symbols rising round the body.",
          material = "gen_alice_cross", life = { 0.55, 0.8 }, count = 6, dur = 1.1, camera = 38,
          spawn = { L.pos(0, 0, 45), ring_loc(L, 52), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 145.0));" },
          update = { SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(28.0, 38.0, frac(Particles.MaterialRandom * 5.3)) * %s * %s };"):format(PULSE, L.S),
            L.color(rgba(0.55, 1.7, 0.78, "1.0")) } }),
        F.fling({ name = "NE_VitalMotes", comment = "16 curl-noise emerald-gold motes rising.",
          material = "gen_shape_streak", count = 16, dur = 1.1, z = 25, shape = "ring", radius = 55,
          speed = { 12, 45 }, up = 260, drag = 1.6, noise = 140,
          size = { 8, 42 }, life = { 0.5, 0.85 }, camera = 32, color = rgba(0.72, 1.7, 0.75, FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 15. Generic Mana Restore (`fx_mana` -> `NS_gen_mana`, NEW!)
  -- Strength 2, 0.85 s: sapphire-azure inward-spiraling mana vortex + arcane mana runes + converging streaks.
  E.mana = function(L)
    return L.system({
      name = "NS_gen_mana",
      comment = "Shared mana restore (redesign 2026-11-13 / 2026-12-20, zero flipbooks): sapphire star snap, procedural swirling mana stream, rising arcane runes, inward-converging streaks, soft azure glow, 0.85 s.",
      props = { "Color Tint = (0.28, 0.58, 1.0, 1.0)" },
      dur = 1.1,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 340.0)",
      emitters = {
        F.shape({ name = "NE_ManaStar", comment = "Crisp sapphire star core 125 cm at chest, 0.14 s.",
          material = "gen_alice_star4", z = 98, camera = 48, life = 0.14, count = 1, dur = 1.1,
          from = 125, to = 65, rot = "random", spin = 60,
          color = rgba(0.72, 1.25, 1.72, FADE) }),
        proc_puffs(L, { name = "NE_ManaSwirl", comment = "Procedural polar-swirled sapphire vortex 165 -> 110 cm drawing into the chest.",
          material = "gen_proc_swirl", count = 2, dur = 1.1, z = 95, from = 165, to = 108,
          life = 0.6, turn = 180, camera = 32, color = tinted(1.45, "0.78 * " .. PULSE) }),
        L.emitter({ name = "NE_ManaRunes", comment = "5 arcane mana runes rising round the torso.",
          material = "gen_proc_rune", life = { 0.55, 0.8 }, count = 5, dur = 1.1, camera = 38,
          spawn = { L.pos(0, 0, 52), ring_loc(L, 54), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 135.0));", SPIN_SPAWN },
          update = { SOLVE,
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 90.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 38.0 * %s * %s };"):format(PULSE, L.S),
            L.color(tinted(1.6, "1.0")) } }),
        L.emitter({ name = "NE_ConvergeStreaks", comment = "14 sapphire streaks drawn inward and upward.",
          material = "gen_shape_streak", life = { 0.4, 0.62 }, count = 14, dur = 1.1, face = "velocity", camera = 34,
          spawn = { L.pos(0, 0, 75), ring_loc(L, 105),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = -220.0, Maximum = -140.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 210.0));" },
          update = { F.noise(110, 3), SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(8.0, 48.0) * %s * %s };"):format(PULSE, L.S),
            L.color(rgba(0.55, 1.15, 1.72, PULSE)) } }),
        F.shape({ name = "NE_LingerGlow", comment = "Calm sapphire chest glow 140 cm lingering.",
          material = "gen_shape_glow", z = 96, camera = 28, life = 0.65, count = 1, at = 0.08, dur = 1.1,
          from = 125, to = 145, color = tinted(1.05, "0.52 * " .. FADE) }),
      },
    })
  end

  -- ===================================================================================================================
  -- 16. Hero Level Up (`fx_level_up` -> `NS_gen_level_up`)
  -- Strength 3, 1.2 s: modulate ground cushion + hot core & textured golden peak rays + procedural scrolling golden
  -- pillar + 3 staggered ascending star crests + near/far golden motes + 0.25 s dynamic light. Zero rings, zero flipbooks.
  E.level_up = function(L)
    local function star_rise(name, at, size)
      return L.emitter({
        name = name, comment = ("Ascending golden star crest %d cm."):format(size),
        material = "gen_alice_star4", life = 0.72, count = 1, at = at, dur = 1.5, camera = 38,
        spawn = { L.pos(0, 0, 22), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 310.0));" },
        update = { SOLVE,
          "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 140.0 };",
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, %s) * %s };"):format(L.num(size), L.num(size * 0.58), A, L.S),
          L.color(rgba(1.72, 1.42, 0.55, FADE)) },
      })
    end
    return L.system({
      name = "NS_gen_level_up",
      comment = "Shared hero level-up (redesign 2026-11-13 / 2026-12-20, zero flipbooks): modulate ground contrast, hot core, textured golden rays, procedural ascending pillar, 3 rising star crests, curl-noise motes, short dynamic light, 1.2 s.",
      props = { "Color Tint = (1.0, 0.78, 0.25, 1.0)" },
      dur = 1.5,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 500.0)",
      emitters = {
        F.dark({ name = "NE_GroundContrast", comment = "Warm modulate ground contrast 190 cm, 0.85 s.",
          material = "gen_dark_flat", rgb = { 0.52, 0.42, 0.3 }, alpha = 0.58, life = 0.85, count = 1, dur = 1.5,
          from = 170, to = 195, ease = "out" }),
        F.shape({ name = "NE_Core", comment = "Compact white-gold core 46 cm, 2 frames.",
          material = "gen_shape_glow", z = 95, camera = 52, life = 0.07, count = 1, dur = 1.5,
          from = 46, to = 28, sort = 4, color = rgba(1.72, 1.62, 1.15, FADE) }),
        F.shape({ name = "NE_PeakRays", comment = "Textured golden glory rays 235 cm, 0.14 s.",
          material = "gen_flare_rays", z = 95, camera = 46, life = 0.14, count = 1, dur = 1.5,
          from = 175, to = 238, ease = "out", rot = "random", spin = 26, sort = 3,
          color = tinted(1.68, "saturate(Particles.Age / 0.012) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        L.emitter({ name = "NE_AscendPillar", comment = "Procedural upward-streaming golden column 145 x 420 cm.",
          material = "gen_proc_pillar", life = 0.88, count = 1, dur = 1.5, camera = 24,
          spawn = { L.pos(0, 0, 210) },
          update = {
            ("Vector2 Particles.SpriteSize = hlsl { float2(145.0 * (1.0 - 0.55 * %s), 420.0 * lerp(0.65, 1.05, %s)) * %s };"):format(A, F.EASE_OUT, L.S),
            L.color(tinted(1.42, PULSE)),
          } }),
        star_rise("NE_StarCrest1", 0.0, 102),
        star_rise("NE_StarCrest2", 0.14, 88),
        star_rise("NE_StarCrest3", 0.28, 74),
        F.fling({ name = "NE_GoldStreaks", comment = "14 fast ascending golden streaks.",
          material = "gen_shape_streak", count = 14, dur = 1.5, z = 14, shape = "ring", radius = 62,
          speed = { 15, 48 }, up = 440, drag = 1.4,
          size = { 10, 62 }, life = { 0.5, 0.85 }, camera = 32, color = tinted(1.68, FADE) }),
        F.fling({ name = "NE_LingeringMotes", comment = "14 curl-noise golden sparkles lingering.",
          material = "gen_alice_star4", count = 14, at = 0.08, dur = 1.5, z = 85, shape = "ring", radius = 68,
          speed = { 20, 75 }, up = 155, drag = 1.6, noise = 150, tumble = 180, keep = true,
          size = { 16, 28 }, life = { 0.65, 1.05 }, camera = 36, color = rgba(1.72, 1.48, 0.68, PULSE) }),
        F.light({ name = "NE_Light", comment = "Short golden dynamic light 0.24 s.",
          z = 90, radius = 360, life = 0.24, dur = 1.5, color = { 1.0, 0.78, 0.25 }, k = 2.4 }),
      },
    })
  end

  -- ===================================================================================================================
  -- 17. Hero Death (`fx_death` -> `NS_gen_fx_death`) & Hero Respawn (`fx_respawn` -> `NS_gen_fx_respawn`)
  -- Zero flipbooks: replaces gen_smoke flipbook & invisible translucent shade with M_OmFxDark + M_OmFxProc!
  E.fx_death = function(L)
    return L.system({
      name = "NS_gen_fx_death",
      comment = "Shared death (redesign 2026-11-13 / 2026-12-20, zero flipbooks): flat-top modulate dark-ash ground shadow, soul collapse flash, procedural rising soul pillar, eroding soul mist & wisps, drifting crimson embers, 1.5 s.",
      props = { "Color Tint = (0.86, 0.14, 0.18, 1.0)" },
      dur = 1.8,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 420.0)",
      emitters = {
        F.dark({ name = "NE_DarkStain", comment = "Flat-top modulate charcoal-violet shadow 225 cm (method 6.6: cool dark shadow on grass).",
          material = "gen_dark_flat", rgb = { 0.26, 0.22, 0.32 }, alpha = 0.84, life = 1.55, count = 1, dur = 1.8,
          from = 195, to = 235, ease = "out" }),
        F.shape({ name = "NE_SoulCollapse", comment = "Collapsing crimson soul flash 175 -> 40 cm at chest, 0.26 s.",
          material = "gen_flare_rays", z = 82, camera = 44, life = 0.26, count = 1, dur = 1.8,
          from = 175, to = 40, rot = "random", spin = -45,
          color = rgba(1.65, 0.24, 0.28, FADE) }),
        L.emitter({ name = "NE_SoulPillar", comment = "Procedural departing soul column 118 x 290 cm rising and thinning.",
          material = "gen_proc_pillar", life = 1.25, count = 1, dur = 1.8, camera = 26,
          spawn = { L.pos(0, 0, 145) },
          update = {
            ("Vector2 Particles.SpriteSize = hlsl { float2(118.0 * (1.0 - 0.55 * %s), 290.0 * lerp(0.65, 1.15, %s)) * %s };"):format(A, A, L.S),
            L.color(rgba(0.56, 0.05, 0.12, "0.82 * " .. PULSE)),
          } }),
        proc_puffs(L, { name = "NE_SoulMist", comment = "8 single-texture procedural eroding dark-crimson soul mist puffs rising and breaking apart.",
          material = "gen_proc_mist", count = 8, dur = 1.8, z = 52, sphere = 36, speed = { 18, 60 }, up = 135, drag = 1.2,
          noise = 120, from = 100, to = 190, ease = "out", life = { 1.05, 1.45 }, camera = 26,
          color = rgba(0.32, 0.03, 0.07, "0.9 * " .. PULSE) }),
        proc_puffs(L, { name = "NE_SoulWisps", comment = "5 swirling deep-crimson tendrils ascending.",
          material = "gen_proc_wisp", count = 5, dur = 1.8, z = 68, ring = 34, up = 165,
          from = 82, to = 148, life = { 0.95, 1.38 }, turn = 135, camera = 30,
          color = rgba(0.64, 0.06, 0.14, "0.86 * " .. PULSE) }),
        F.fling({ name = "NE_Embers", comment = "18 fading soul embers drifting upward with curl noise.",
          material = "gen_shape_streak", count = 18, dur = 1.8, z = 32, shape = "ring", radius = 48,
          speed = { 18, 70 }, up = 235, drag = 1.4, noise = 145,
          size = { 8, 38 }, life = { 0.85, 1.38 }, camera = 34, color = rgba(1.7, 0.38, 0.16, FADE) }),
      },
    })
  end

  E.fx_respawn = function(L)
    return L.system({
      name = "NS_gen_fx_respawn",
      comment = "Shared respawn (redesign 2026-11-13 / 2026-12-20, zero flipbooks): arrival flare, descending procedural sky column, swirling light veil, rising motes and stars, short cyan light, 1.0 s.",
      props = { "Color Tint = (0.15, 0.75, 1.0, 1.0)" },
      dur = 1.3,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 560.0)",
      emitters = {
        L.ground({ name = "NE_ArrivalGlow", comment = "Soft cyan arrival glow 210 cm on the ground (no ring).",
          material = "gen_alice_glow", life = 0.75, count = 1, dur = 1.3, z = 4, from = 175, to = 220,
          color = tinted(1.2, "0.55 * " .. PULSE) }),
        F.shape({ name = "NE_ArrivalRays", comment = "Crisp cyan-white arrival flare 225 cm, 0.14 s.",
          material = "gen_flare_rays", z = 95, camera = 48, life = 0.14, count = 1, dur = 1.3,
          from = 160, to = 228, ease = "out", rot = "random", spin = 28,
          color = rgba(0.65, 1.48, 1.72, "saturate(Particles.Age / 0.012) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        L.emitter({ name = "NE_SkyColumn", comment = "Procedural descending sky column 140 x 500 cm narrowing as it settles.",
          material = "gen_proc_pillar", life = 0.72, count = 1, dur = 1.3, camera = 24,
          spawn = { L.pos(0, 0, 250) },
          update = {
            ("Vector2 Particles.SpriteSize = hlsl { float2(140.0 * (1.0 - 0.65 * %s), 500.0) * %s };"):format(A, L.S),
            L.color(tinted(1.52, FADE)),
          } }),
        proc_puffs(L, { name = "NE_LightVeil", comment = "3 procedural swirling cyan light wisps wrapping the hero.",
          material = "gen_proc_wisp", count = 3, dur = 1.3, z = 90, ring = 30, up = 120,
          from = 95, to = 150, life = 0.65, turn = 140, camera = 32, color = tinted(1.35, "0.65 * " .. PULSE) }),
        F.fling({ name = "NE_RisingMotes", comment = "18 awakening motes rising with curl noise.",
          material = "gen_shape_streak", count = 18, dur = 1.3, z = 14, shape = "ring", radius = 70,
          speed = { 16, 55 }, up = 410, drag = 1.5, noise = 130,
          size = { 9, 52 }, life = { 0.5, 0.85 }, camera = 32, color = tinted(1.68, FADE) }),
        F.light({ name = "NE_Light", comment = "Short cyan dynamic light 0.24 s.",
          z = 95, radius = 350, life = 0.24, dur = 1.3, color = { 0.2, 0.8, 1.0 }, k = 2.3 }),
      },
    })
  end

  -- ===================================================================================================================
  -- 18. Knockback / Knockup Landing Dust (`fx_knockback_land` -> `NS_gen_knockback_land`, NEW!)
  -- Strength 2, 0.65 s: modulate cracked earth shadow + ground thud flash + radial procedural dust billows + tumbling
  -- earth slabs under gravity + lingering fine dust. Zero rings, zero flipbooks.
  E.knockback_land = function(L)
    return L.system({
      name = "NS_gen_knockback_land",
      comment = "Shared knockback/knockup landing dust (redesign 2026-11-13 / 2026-12-20, zero flipbooks): modulate quake shadow, ground thud flash, radial procedural dust billows, tumbling earth chips, curl-noise dust, 0.65 s.",
      props = { "Color Tint = (0.88, 0.72, 0.5, 1.0)" },
      dur = 0.85,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 240.0)",
      emitters = {
        F.dark({ name = "NE_QuakeShade", comment = "Modulate cracked earth shadow 195 cm under the landing point.",
          material = "gen_dark_quake", rgb = { 0.45, 0.35, 0.25 }, alpha = 0.82, life = 0.6, count = 1, dur = 0.85,
          from = 155, to = 198, ease = "out" }),
        F.shape({ name = "NE_ThudFlash", comment = "Compact dusty impact flash 130 cm at the feet, 0.1 s.",
          material = "gen_flare_rays", z = 18, camera = 36, life = 0.1, count = 1, dur = 0.85,
          from = 95, to = 135, ease = "out", rot = "random", spin = 20,
          color = rgba(1.45, 1.18, 0.82, FADE) }),
        proc_puffs(L, { name = "NE_DustBillows", comment = "8 single-texture procedural earth-dust puffs thrown flat along the floor and eroding.",
          material = "gen_proc_mist", count = 8, dur = 0.85, z = 22, ring = 38, speed = { 160, 320 }, up = 35, drag = 3.2,
          from = 68, to = 138, ease = "out", life = { 0.42, 0.64 }, camera = 22,
          color = rgba(0.46, 0.35, 0.22, "0.86 * " .. PULSE) }),
        F.fling({ name = "NE_EarthChips", comment = "12 procedural earth slabs flung up and falling back with gravity.",
          material = "gen_shape_slab", count = 12, dur = 0.85, z = 16, shape = "ring", radius = 28,
          speed = { 180, 390 }, up = 280, gravity = 920, drag = 1.6, tumble = 320, keep = true,
          size = { 16, 22 }, life = { 0.35, 0.55 }, camera = 30, color = rgba(0.78, 0.6, 0.42, FADE) }),
        F.fling({ name = "NE_FineDust", comment = "10 fine dust motes lingering low.",
          material = "gen_shape_glow", count = 10, dur = 0.85, z = 20, shape = "ring", radius = 46,
          speed = { 45, 120 }, up = 65, drag = 2.2, noise = 125, tumble = 90, keep = true,
          size = { 12, 20 }, life = { 0.45, 0.7 }, camera = 24, color = tinted(1.15, "0.55 * " .. FADE) }),
      },
    })
  end
end
