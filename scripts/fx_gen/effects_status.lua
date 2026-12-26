-- Shared states and moments that were only on one machine: the same systems as in the shared-effects redesign, in a file of its
-- own so that the repository can generate them. effects.lua loads it last: these are the ones that count.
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

  -- `fx_disarm`: disarmed: the weapon sealed.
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

  -- `fx_invis_enter`: turning invisible.
  E.invis_enter = function(L)
    local TURN = "(float(Particles.UniqueID) * 1.0472 + Particles.NormalizedAge * 0.9)"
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
        L.emitter({ name = "NE_InwardStreaks", comment = "5 twilight streaks pulled inward into the body.",
          material = "gen_shape_streak", life = 0.32, count = 5, dur = 0.7, face = "velocity", camera = 32,
          spawn = { L.pos(0, 0, 92), ring_loc(L, 125),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = -380.0, Maximum = -280.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 35.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(9.0, 56.0) * %s * %s };"):format(PULSE, L.S),
            L.color(tinted(1.55, PULSE)) } }),
        -- 2026-12-26: the veil was white and hid him for half a second. It closes round his feet now; the body stays clear.
        L.emitter({ name = "NE_DissolveVeil", comment = "6 wide soft banks of mist lying round the feet, long side along the circle, drawn in 88 -> 50 cm and gone by 0.5 s; the body stands on them.",
          material = "gen_proc_mist", life = 0.5, count = 6, dur = 0.7, face = "ground", sort = -1,
          spawn = { L.pos(0, 0, 6) },
          update = {
            ("Position Particles.Position = hlsl { float3(cos(%s), sin(%s), 0.0) * lerp(88.0, 50.0, %s) * %s + float3(0.0, 0.0, 6.0) * %s };"):format(TURN, TURN, A, L.S, L.S),
            ("float Particles.SpriteRotation = hlsl { %s * 57.2958 };"):format(TURN),
            ("Vector2 Particles.SpriteSize = hlsl { float2(250.0, 135.0) * lerp(1.0, 0.7, %s) * %s };"):format(A, L.S),
            L.color(rgba(0.85, 1.0, 1.25, "0.5 * saturate(Particles.Age / 0.06) * saturate((0.5 - Particles.Age) / 0.2)")),
          } }),
        F.shape({ name = "NE_VanishCore", comment = "A small twilight wink 45 -> 12 cm at the chest.",
          material = "gen_shape_glow", z = 95, camera = 42, life = 0.2, count = 1, at = 0.12, dur = 0.7,
          from = 45, to = 12, color = rgba(0.75, 1.4, 1.68, "0.7 * " .. FADE) }),
      },
    })
  end

  -- `fx_invis_exit`: becoming visible again.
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

  -- `fx_invis`: while invisible, for those who can see him.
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

  -- `fx_knockback_land`: landing after a knock-back.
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

  -- `fx_mana`: mana restored.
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

  -- `spell_hint`: an ultimate about to land, enemy side.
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

  -- `spell_hint_self`: the same, own side.
  E.spell_hint_self = function(L)
    local d = K.area_diameter(300)
    local d_ring = ("(%s * 1.0256)"):format(d)
    local r_spawn = ("(%s * 0.48)"):format(d)
    -- No Radius given: not an area skill (method 7.5), so no ring and no motes along it; the pulse on him stays.
    local area = "step(1.0, User.Radius)"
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
            L.color(tinted(1.62, area .. " * saturate(Particles.Age / 0.04) * " .. FADE)),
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
            L.color(tinted(1.55, area .. " * " .. PULSE)),
          } }),
      },
    })
  end
end
