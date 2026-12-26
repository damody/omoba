-- A34 阿松: the old batch 167-174 ice shell, kept only for 前田利家's a04e_frozen (registry.lua), which still plays it.
-- 阿松's own effects were redesigned 2026-11-16 in effects_omatsu_snow.lua. Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

local K = require("fx_gen.kit")

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local ICE = { 0.9, 1.9, 2.8 }
  local SNOW = { 2.6, 2.9, 3.2 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local MIST = "float4(0.7, 0.85, 1.0, %s)"
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  -- Snow sparkles: small four-point stars that twinkle.
  local function sparkles(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_star", life = o.life or { 0.3, 0.5 }, rate = o.rate, count = o.count, at = o.at, dur = o.dur,
      loop = o.loop, world = o.world, camera = 30,
      spawn = { L.pos(0, 0, o.z or 100), o.shape, ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 30)), SPIN },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * (0.6 + 0.8 * frac(Particles.MaterialRandom * 7.7)) * %s };"):format(L.num(o.size or 26), L.S),
        L.color(c(SNOW, 1.0, PULSE)) } })
  end
  local function mist(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_omatsu_snow", life = o.life or { 0.6, 0.9 }, rate = o.rate, count = o.count, at = o.at, dur = o.dur,
      loop = o.loop, world = o.world, sort = -1,
      spawn = { L.pos(0, 0, o.z or 40), o.shape, o.vel or "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 40.0));", SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.size[1]), L.num(o.size[2]), L.S),
        L.color(MIST:format((o.alpha or "0.5") .. " * " .. PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- (old) `a34w_frozen`, now only a04e_frozen. Frozen solid: a tall pale ice shell round him, a frost ring
  -- at the feet, cold mist creeping out and snow sparkles; loops while he is frozen.
  E.a34w_ice_block = function(L)
    return L.system({
      name = "NS_gen_a34w_ice_block",
      comment = "A34 Q freeze: tall pale ice shell, cold mist, snow sparkles; loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.5, 0.85, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 340.0)",
      emitters = {
        L.emitter({ name = "NE_Shell", comment = "Tall ice shell 200 x 300 cm.", material = "gen_shield", life = 0.6, rate = 4, loop = "Infinite", camera = -10,
          spawn = { L.pos(0, 0, 110) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(200.0, 300.0) * %s };"):format(L.S), L.color(c(ICE, 0.55, "0.6 * " .. PULSE)) } }),
        mist(L, { name = "NE_Mist", comment = "4 cold mist puffs a second creeping out.", rate = 4, loop = "Infinite", z = 25, shape = ring(L, 60), size = { 80, 160 }, alpha = "0.45" }),
        sparkles(L, { name = "NE_Sparkles", comment = "6 sparkles a second.", rate = 6, loop = "Infinite", z = 110, shape = sphere(L, 70), up = 10 }),
      },
    })
  end

end
