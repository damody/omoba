-- Shared disarm and invisible states (`fx_disarm`, `fx_invis`): the same systems as in the shared-effects redesign, in a file of its own
-- so that the repository can generate it. effects.lua loads it last: these are the ones that count.
local F = require("fx_gen.forms")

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
end
