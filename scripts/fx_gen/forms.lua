-- Emitters drawn with the procedural shape materials (M_OmFxShape: gen_shape_*), for the 2026-11-13 character redesign
-- (docs/plans/2026-11-13-vfx-design-method.md). The shapes are computed per pixel, so they stay sharp at any size, and
-- a tiling noise distorts and erodes them, different on every particle (its MaterialRandom). Units and scaling as in
-- lib.lua: hero centimetres, everything times User.Scale.
local L = require("fx_gen.lib")
local num = L.num

local F = {}

F.EASE_OUT = "(1.0 - (1.0 - Particles.NormalizedAge) * (1.0 - Particles.NormalizedAge))"
F.AGE = "Particles.NormalizedAge"
F.FADE = L.FADE
-- Bright at once, holding to 3/4 of the life, then gone (ALICE's dark core rule).
F.HOLD = "saturate(4.0 * (1.0 - Particles.NormalizedAge))"
-- In and out.
F.PULSE = "sin(3.1416 * Particles.NormalizedAge)"

local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
F.SOLVE = SOLVE

local function rotation(o)
  if o.rot == "random" then return ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };") end
  if o.rot then return ("float Particles.SpriteRotation = %s;"):format(num(o.rot)) end
end

-- One shape sprite. o: name, comment, material (gen_shape_*), life, count, at, rate, loop, dur, x, y, z, face
-- ("camera" | "ground"), from, to (diameter, hero-cm), w, h (aspect multipliers), ease ("out"), rot (degrees or
-- "random"), spin (degrees turned over its life), camera, sort, color (float4 expression), place (a spawn line that sets
-- the position, instead of x, y, z), spawn (extra spawn lines), world, interp, gpu.
function F.shape(o)
  local curve = o.ease == "out" and F.EASE_OUT or F.AGE
  local spawn = { o.place or L.pos(o.x or 0, o.y or 0, o.z or 0) }
  local r = rotation(o)
  if r and not o.spin then spawn[#spawn + 1] = r end
  for _, l in ipairs(o.spawn or {}) do spawn[#spawn + 1] = l end
  local update = {}
  if o.spin then
    local base = o.rot == "random" and "Particles.MaterialRandom * 360.0" or num(o.rot or 0)
    update[#update + 1] = ("float Particles.SpriteRotation = hlsl { %s + Particles.NormalizedAge * %s };"):format(base, num(o.spin))
  end
  update[#update + 1] = ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * lerp(%s, %s, %s) * %s };")
    :format(num(o.w or 1.0), num(o.h or 1.0), num(o.from), num(o.to or o.from), curve, L.S)
  update[#update + 1] = L.color(o.color)
  return L.emitter({ name = o.name, comment = o.comment, material = o.material, life = o.life, count = o.count, at = o.at, rate = o.rate,
    loop = o.loop, dur = o.dur, face = o.face, camera = o.camera, sort = o.sort, world = o.world, interp = o.interp, gpu = o.gpu,
    spawn = spawn, update = update })
end

-- Upright jagged bolts (gen_shape_bolt) standing on a disc of radius r, h tall and w wide, each tilted a little and
-- flickering twice over its short life. o: name, comment, count, at, r, h, w, life, k (tint gain), color (overrides).
function F.bolts(o)
  local flicker = "saturate(1.6 - 2.0 * Particles.NormalizedAge) * (0.55 + 0.45 * step(0.5, frac(Particles.NormalizedAge * 6.0)))"
  local spawn = { L.pos(0, 0, o.h * 0.5), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 30.0 };" }
  if (o.r or 0) > 0 then
    spawn[#spawn + 1] = ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(num(o.r))
  end
  return L.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_shape_bolt", life = o.life or { 0.16, 0.26 }, count = o.count,
    at = o.at, dur = o.dur or 1.0, camera = o.camera or 20, rate = o.rate, loop = o.loop,
    spawn = spawn,
    update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (1.0 + 0.2 * Particles.NormalizedAge) * %s };"):format(num(o.w or o.h * 0.25), num(o.h), L.S),
      L.color(o.color or L.tint(o.k or 6.0, flicker)) } })
end

-- Things flung out from a point: velocity-aligned streaks (gen_shape_streak, sparks), or tumbling pieces (shards, chips:
-- o.tumble) that fall with gravity. o: name, comment, material, count, at, rate, loop, dur, z, radius, shape ("sphere" |
-- "ring"), speed {min, max}, up, drag, gravity, size {w, h}, life, color, camera, world.
function F.fling(o)
  local spawn = { L.pos(o.x or 0, o.y or 0, o.z or 0) }
  if o.shape == "ring" then
    spawn[#spawn + 1] = ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(num(o.radius or 40))
  else
    spawn[#spawn + 1] = ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(num(o.radius or 10))
  end
  spawn[#spawn + 1] = ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));")
    :format(num(o.speed[1]), num(o.speed[2]))
  if o.up then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(num(o.up)) end
  if o.tumble then spawn[#spawn + 1] = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" end
  local update = { ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(num(o.drag or 3.0)) }
  if o.gravity then update[#update + 1] = ("GravityForce(Gravity = (0.0, 0.0, %s));"):format(num(-o.gravity)) end
  update[#update + 1] = SOLVE
  if o.tumble then
    update[#update + 1] = ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * %s };"):format(num(o.tumble))
  end
  local shrink = o.keep and "1.0" or "(1.0 - Particles.NormalizedAge)"
  update[#update + 1] = ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * lerp(0.6, 1.0, frac(Particles.MaterialRandom * 9.7)) * %s * %s };")
    :format(num(o.size[1]), num(o.size[2]), shrink, L.S)
  update[#update + 1] = L.color(o.color)
  return L.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_shape_streak", life = o.life, count = o.count, at = o.at,
    rate = o.rate, loop = o.loop, dur = o.dur, face = o.tumble and "camera" or "velocity", camera = o.camera, world = o.world,
    spawn = spawn, update = update })
end

-- A dark, alpha-blended soft disc (gen_shape_glow at near-black): presses the sunny ground down under a bright effect.
-- o: name, comment, face ("ground" default), z, from, to, life, at, alpha (0..1), rgb {r, g, b} (below 1), rate, loop,
-- camera, sort.
function F.dark(o)
  local c = o.rgb or { 0.03, 0.02, 0.02 }
  return F.shape({ name = o.name, comment = o.comment, material = "gen_shape_dark", life = o.life, count = o.count, at = o.at,
    rate = o.rate, loop = o.loop, dur = o.dur, face = o.face or "ground", z = o.z or 2, from = o.from, to = o.to, ease = o.ease,
    camera = o.camera, sort = o.sort or -1, color = L.rgb(c[1], c[2], c[3], ("%s * %s"):format(num(o.alpha or 0.6), o.curve or F.HOLD)) })
end

return F
