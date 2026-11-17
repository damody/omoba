-- Emitters drawn with the procedural shape materials (M_OmFxShape: gen_shape_*), for the 2026-11-13 character redesign
-- (docs/character_pipeline/vfx-design-method.md). The shapes are computed per pixel, so they stay sharp at any size, and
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
-- A ring shape (M_OmFxShape Shape 1) draws its band at 1 - Width of the sprite's half-size, so a ring sprite of
-- diameter d shows a ring of d * (1 - Width). F.shape takes the diameter the ring should show and sizes the sprite up
-- by 1 / (1 - Width) (2026-11-13 user review: 本多's 赤雷擊 edge read smaller than the skill's real range).
local RING_WIDTH = { gen_shape_ring = 0.14, gen_shape_debug_ring = 0.01 }
F.RING_WIDTH = RING_WIDTH

function F.shape(o)
  local curve = o.ease == "out" and F.EASE_OUT or F.AGE
  local w = RING_WIDTH[o.material]
  if w then
    local k = 1 / (1 - w)
    o = setmetatable({ from = o.from * k, to = (o.to or o.from) * k }, { __index = o })
  end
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
-- "ring"), speed {min, max}, up, drag, gravity, noise (curl noise strength), size {w, h}, life, color, camera, world.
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
  if o.noise then update[#update + 1] = F.noise(o.noise, o.noise_freq or 3) end -- 7.6: wandering instead of flying straight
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
  return F.shape({ name = o.name, comment = o.comment, material = o.material or "gen_shape_dark", life = o.life, -- o.material: gen_shape_scorch is flat-topped (method 6.6) count = o.count, at = o.at,
    rate = o.rate, loop = o.loop, dur = o.dur, face = o.face or "ground", x = o.x, y = o.y, z = o.z or 2, from = o.from, to = o.to, ease = o.ease,
    camera = o.camera, sort = o.sort or -1, color = L.rgb(c[1], c[2], c[3], ("%s * %s"):format(num(o.alpha or 0.6), o.curve or F.HOLD)) })
end

-- The skill's real range, for debugging (2026-11-13 user review: "範圍技在 debug 時要把範圍的圓畫出來"). Built only
-- with OM_FX_DEBUG_RANGE=1: a thin magenta line at exactly `units` game units (world cm = units * 100, the runtime's
-- WorldUnitsToCm), held `life` s, so a recording shows whether the effect's own edge sits on the real range.
-- Returns "" in a normal build. loop: on a looping (status) system.
function F.debug_range(units, life, loop)
  -- OM_FX_DEBUG_RANGE names the heroes whose circles are drawn (their effects_<name>.lua, comma separated:
  -- OM_FX_DEBUG_RANGE=oichi). 2026-11-15: "1" drew every hero's circle and rebuilt passed heroes with it; refused.
  local want = os.getenv("OM_FX_DEBUG_RANGE")
  if not want or want == "" then return "" end
  assert(want ~= "1", "OM_FX_DEBUG_RANGE=1 is gone: name the hero, e.g. OM_FX_DEBUG_RANGE=oichi")
  local file = (debug.getinfo(2, "S").source or ""):match("effects_([%w_]+)%.lua$")
  local hit = false
  for name in want:gmatch("[^,%s]+") do if name == file then hit = true end end
  if not hit then return "" end
  local d = units * 100 / 78 * 2
  return F.shape({ name = "NE_DebugRange", comment = ("DEBUG: the skill's real range, %d units."):format(units), material = "gen_shape_debug_ring", face = "ground",
    -- count, not rate 1, on a looping system: a rate of 1 spawns its first ring only after 1 s (淺井 r5dbg).
    z = 12, life = life or 1.5, count = loop and 1 or nil, loop = loop and "Infinite" or nil, from = d, to = d, color = L.rgb(4.0, 0.0, 4.0, "1.0") })
end

-- A shot flying from the system to User.To (a gun's bullet, 2026-11-13 user review: "彈藥類的普攻要有長長的尾巴特效
-- 跟著子彈"): a bright head travelling the whole way in T seconds and a long tail behind it, from the muzzle to the head,
-- its back end catching up 0.06 s later. T is User.Duration when the runtime sends one (an attack's flight), else
-- `t`. In the world, drawn from the owner each frame, so it needs the system's props F.TRACER_PROPS. o: name, comment,
-- z (muzzle height), zt (height at the target), w (tail width), head (head size), t, lag (how far the tail's back
-- end trails, s), color, head_color.
F.TRACER_PROPS = { "Position To = (400.0, 0.0, 0.0)", "float Duration = 0.0" }
function F.tracer(o)
  local T = ("lerp(%s, User.Duration, step(0.01, User.Duration))"):format(num(o.t or 0.1))
  -- o.speed (hero cm/s): a projectile whose cue carries no flight time flies the distance at its own speed (玉子 Q,
  -- 2026-11-15: one tracer per homing arrow, from the cue at her with the target). Lives as o.flight.
  if o.speed then
    T = ("max(length((User.To - Engine.Owner.Position) * float3(1.0, 1.0, 0.0)) / (%s * User.Scale), 0.05)"):format(num(o.speed))
    o = setmetatable({ flight = true }, { __index = o })
  end
  -- o.flight: an attack's shot flies the attack's whole flight (User.Duration, up to 1.2 s): head and tail live through
  -- it and the head goes out when it gets there (review 2026-11-15, 雜賀: with the fixed 0.12 / 0.45 s lives the ball
  -- went out a third of the way).
  local tail_life = o.flight and 1.4 or (o.t and (o.t + 0.25) or 0.45)
  local head_life = o.flight and 1.25 or (o.t and (o.t + 0.02) or 0.12)
  local head_gate = o.flight and (" * (1.0 - step(%s, Particles.Age))"):format(T) or ""
  local from = ("(Engine.Owner.Position + float3(0.0, 0.0, %s) * User.Scale)"):format(num(o.z or 110))
  if o.x then -- the muzzle: o.x cm from the owner toward User.To, flat (review 2026-11-15: the tail started at the face)
    from = ("(Engine.Owner.Position + normalize((User.To - Engine.Owner.Position) * float3(1.0, 1.0, 0.0) + float3(0.0001, 0.0, 0.0)) * %s * User.Scale + float3(0.0, 0.0, %s) * User.Scale)"):format(num(o.x), num(o.z or 110))
  end
  local to = ("(User.To + float3(0.0, 0.0, %s) * User.Scale)"):format(num(o.zt or 100))
  local b = ("saturate(Particles.Age / %s)"):format(T)
  local a = ("saturate((Particles.Age - %s) / %s)"):format(num(o.lag or 0.06), T)
  local function e(name, comment, material, update)
    return L.emitter({ name = name, comment = comment, material = material, life = tail_life, count = 1, dur = o.flight and 1.5 or 1.0, world = true, camera = 10,
      face = "axis", update = update })
  end
  return table.concat({
    e(o.name .. "Tail", o.comment .. " (the tail)", o.tail_material or "gen_shape_streak", { -- o.tail_material: e.g. gen_shape_dark for a shadow wake (稻姬 融影, 2026-11-16)
      ("Position Particles.Position = hlsl { Engine.Owner.Position + (lerp(%s, %s, (%s + %s) * 0.5) - Engine.Owner.Position) };"):format(from, to, a, b),
      ("Vector Particles.SpriteAlignment = hlsl { normalize(%s - %s + float3(0.0001, 0.0, 0.0)) };"):format(to, from),
      "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
      ("Vector2 Particles.SpriteSize = hlsl { float2(%s * User.Scale, max(length(%s - %s) * (%s - %s), 1.0)) };"):format(num(o.w or 14), to, from, b, a),
      L.color(o.color) }),
    L.emitter({ name = o.name .. "Head", comment = o.comment .. " (the head)", material = "gen_shape_glow", life = head_life, count = 1, dur = o.flight and 1.5 or 1.0, world = true,
      camera = 20, update = {
        ("Position Particles.Position = hlsl { Engine.Owner.Position + (lerp(%s, %s, %s) - Engine.Owner.Position) };"):format(from, to, b),
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * User.Scale%s };"):format(num(o.head or 40), head_gate),
        L.color(o.head_color or o.color) } }),
  })
end

-- A family crest (家紋) floating over a unit's head while a buff lasts (2026-11-16 user review: "buffs can float the
-- hero's crest over the head"; method 3: a buff shows the hero's signature on the body, the crest first). For a status
-- system that loops each second: one crest a loop, stamped in from larger as the buff starts (Emitter.Age is the
-- buff's whole age), bobbing a little, a soft glow behind it. o: clan (gen_kamon_<clan>), color (HDR rgb), z, size.
function F.kamon(o)
  -- r2 (雜賀 r8 review 2026-11-16: an HDR tint read cream white on the grass, the name plate covered its lower third):
  -- higher, a saturated colour near 1 as it is, and a dark disc behind it in place of the glow so its outline reads.
  -- r3 (第二批錄影 2026-11-16: at 255 cm the crest left the top of the spotlight frame for 雜賀, 本多, 謙信, the camera
  -- keeping the hero in the upper third): 225 cm, just above the name plate.
  local z, d, c = o.z or 225, o.size or 62, o.color
  local pop = "saturate(Emitter.Age / 0.25)"
  local at = ("Position Particles.Position = hlsl { float3(0.0, 0.0, %s + 6.0 * sin(Emitter.Age * 2.0)) * User.Scale };"):format(num(z))
  return table.concat({
    L.emitter({ name = "NE_KamonBack", comment = "A dark disc behind the crest, 1.35 x, 55 %.", material = "gen_alice_dark", life = 1.05, count = 1, loop = "Infinite", dur = 1.0, camera = 34,
      spawn = { at }, update = { at, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s * User.Scale };"):format(num(d * 1.35), pop),
        L.color(("float4(0.03, 0.025, 0.03, 0.55 * %s)"):format(pop)) } }),
    L.emitter({ name = "NE_Kamon", comment = ("The crest %d cm over the head, stamped in from 1.5 x."):format(d), material = "gen_kamon_" .. o.clan, life = 1.05, count = 1, loop = "Infinite", dur = 1.0, camera = 36,
      spawn = { at }, update = { at, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * lerp(1.5, 1.0, %s) * User.Scale };"):format(num(d), pop),
        L.color(("float4(%s, %s, %s, 0.95 * %s * (0.9 + 0.1 * sin(Emitter.Age * 3.0)))"):format(num(c[1]), num(c[2]), num(c[3]), pop)) } }),
  })
end

-- Method 7.6 (精緻度, 2026-11-16 user: "太簡陋了").
-- A short dynamic light (Niagara light renderer): a hit or an ult lights the unit and the ground for <= 0.3 s. Never in a
-- status loop (hot path). o: name, comment, at, life, dur, x, y, z, radius (hero cm), color (HDR rgb table), k.
function F.light(o)
  local fade = "saturate(Particles.Age / 0.02) * (1.0 - Particles.NormalizedAge) * (1.0 - Particles.NormalizedAge)"
  local k = num(o.k or 1.0)
  local function ch(c) return ("%s * %s * %s"):format(num(c), k, fade) end
  return L.emitter({ name = o.name, comment = o.comment, light = true, material = "gen_shape_glow", life = o.life or 0.2, count = 1, at = o.at, dur = o.dur,
    spawn = { L.pos(o.x or 0, o.y or 0, o.z or 120), "float Particles.LightExponent = 2.0;" },
    update = { ("float Particles.LightRadius = hlsl { %s * lerp(1.0, 0.7, Particles.NormalizedAge) * User.Scale };"):format(num(o.radius or 400)),
      L.color(("float4(%s, %s, %s, 1.0)"):format(ch(o.color[1]), ch(o.color[2]), ch(o.color[3]))) } })
end

-- Curl noise for an update list (before F.SOLVE): smoke, sparks, snow that wander instead of flying straight.
function F.noise(strength, frequency)
  return ("Forces/CurlNoiseForce(`NoiseQuality/Cost` = NewEnumerator1, WritetoIntrinsicParameters = true, MaskCurlNoise = false, NoiseStrength = %s, NoiseFrequency = %s);")
    :format(num(strength or 200), num(frequency or 4))
end

-- The burst's peak: 1 + k at age t (seconds), back within w (method 7.6: brightness or size spikes over 1-3 frames).
-- Multiply a size or a colour by it.
function F.peak(t, k, w)
  return ("(1.0 + %s * exp(-pow((Particles.Age - %s) / %s, 2.0)))"):format(num(k or 0.4), num(t or 0.04), num(w or 0.03))
end

-- The burst's peak drawn as rays (7.6; acceptance-honda-r14 / kenshin-r11 中 1: an untextured white blob over the hero
-- read "brighter, not finer"). Rays of uneven length and a chipped edge (gen_flare_rays, Mono) in the hero's own colour,
-- up in the first frame and gone in 2-3 (life 0.1 s), spinning a little. The white core is a separate small glow (20 %
-- of this, 2 frames) the caller keeps. o: name, comment, at, x, y, z, size (cm), color {r, g, b}, k, life, camera, dur.
function F.flare(o)
  local k = o.k or 1.0
  local c = o.color
  return F.shape({ name = o.name, comment = o.comment, material = "gen_flare_rays", at = o.at, x = o.x, y = o.y, z = o.z or 100, camera = o.camera or 45,
    life = o.life or 0.1, dur = o.dur, from = o.size * 0.85, to = o.size * 1.15, ease = "out", rot = "random", spin = o.spin or 25, sort = 2,
    color = ("float4(%s, %s, %s, saturate(Particles.Age / 0.012) * pow(1.0 - Particles.NormalizedAge, 2.0))"):format(num(c[1] * k), num(c[2] * k), num(c[3] * k)) })
end

return F
