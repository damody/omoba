-- Lines between two units (S-026, S-031, S-044, S-049, 2026-12-25): a line whose ends both move with their units. Every
-- piece finds its place again each frame from the system's owner and User.To (the far end, a world position the runtime
-- sends), so the line stays on both of them. Lengths are hero cm. See scripts/fx_gen/kit.lua for K.beam, a straight one.
local K = require("fx_gen.kit")
local num = K.num
local LINK = {}

local OWNER = "Engine.Owner.Position"
local FAR = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)"
-- LINK.MAYBE: for a system that is also played with no far end (a hit on one unit; Unreal's statuses). To then keeps
-- this value, or omfre gives it the system's own place; either way LINK.SEEN, which goes in the line's alpha, is 0 and
-- LINK.ALONE is 1. It also fades a line whose ends are nearly together.
LINK.MAYBE = "Position To = (0.0, 0.0, -100000.0)"
LINK.SEEN = ("(step(-50000.0, User.To.z) * saturate((length(User.To - %s) / User.Scale - 40.0) / 60.0))"):format(OWNER)
LINK.ALONE = "(1.0 - " .. LINK.SEEN .. ")"

local function rgba(c, a) return ("float4(%s, %s, %s, %s)"):format(c[1], c[2], c[3], a) end
LINK.rgba = rgba
local UP100 = "float3(0.0, 0.0, 100.0) * User.Scale"
-- Sideways from the line, level.
LINK.SIDE = ("normalize(cross(User.To - %s + float3(0.01, 0.0, 0.0), float3(0.0, 0.0, 1.0)))"):format(OWNER)
-- A shape: how far the line is from straight at TT (0 at the owner, 1 at the far end). This one hangs cm low in the middle.
function LINK.sag(cm) return ("float3(0.0, 0.0, -1.0) * TT * (1.0 - TT) * 4.0 * %s * User.Scale"):format(num(cm)) end

-- The line itself, in o.n pieces end to end. o: name, comment, n, w (width), over (how much longer each piece is than its
-- share, so soft ends join), life, loop, shape (TT, and KK the joint's number), color, camera, sort, mat.
function LINK.line(L, o)
  local function joint(k)
    local t = ("(%s / %s)"):format(k, num(o.n))
    return ("(lerp(%s + %s, User.To + %s, %s) + %s)"):format(OWNER, UP100, UP100, t, (o.shape:gsub("KK", k):gsub("TT", t)))
  end
  local i = ("(float(Particles.UniqueID) - %s * floor(float(Particles.UniqueID) / %s))"):format(num(o.n), num(o.n))
  local a, b = joint(i), joint("(" .. i .. " + 1.0)")
  return L.emitter({ name = o.name, comment = o.comment, material = o.mat or "gen_glow", life = o.life, count = o.n, dur = o.life, loop = o.loop, world = true, face = "velocity",
    camera = o.camera or 30, sort = o.sort,
    spawn = { ("Position Particles.Position = hlsl { %s };"):format(a) },
    update = { ("Position Particles.Position = hlsl { (%s + %s) * 0.5 };"):format(a, b),
      ("Vector Particles.Velocity = hlsl { normalize(%s - %s) * 10.0 };"):format(b, a),
      ("Vector2 Particles.SpriteSize = hlsl { float2(%s * User.Scale, length(%s - %s) * %s) };"):format(num(o.w), b, a, num(o.over or 2.4)), L.color(o.color) } })
end

-- Things on the line. o.t: where each is, 0..1; ID is its own share (n of them evenly spread). TT in shape and color is
-- that place. o: as LINK.line, and h, spin, grow, along (turned along the line).
function LINK.dots(L, o)
  local t = o.t:gsub("ID", ("frac(float(Particles.UniqueID) / %s)"):format(num(o.n)))
  local at = ("Position Particles.Position = hlsl { lerp(%s + %s, User.To + %s, %s) + %s };"):format(OWNER, UP100, UP100, t, (o.shape:gsub("TT", t)))
  local update = { at }
  if o.along then update[#update + 1] = ("Vector Particles.Velocity = hlsl { normalize(User.To - %s) * 10.0 };"):format(OWNER) end
  if o.spin then update[#update + 1] = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 120.0 };" end
  update[#update + 1] = ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s * User.Scale };"):format(num(o.w), num(o.h or o.w), o.grow or "1.0")
  update[#update + 1] = L.color((o.color:gsub("TT", t)))
  return L.emitter({ name = o.name, comment = o.comment, material = o.mat or "gen_glow", life = o.life, count = o.n, dur = o.dur or o.life, loop = o.loop, world = true,
    face = o.along and "velocity" or nil, camera = o.camera or 32, sort = o.sort, spawn = { at }, update = update })
end

-- A flash at one end; far = at User.To. o: name, far, size, col, life, a (more alpha).
function LINK.flare(L, o)
  return L.emitter({ name = o.name, comment = ("Flash %d cm at the %s end."):format(o.size, o.far and "far" or "near"), material = "gen_flare_rays", life = o.life, count = 1, dur = 1.0, world = true, camera = 45,
    spawn = { ("Position Particles.Position = hlsl { %s + %s };"):format(o.far and "User.To" or OWNER, UP100) },
    update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * User.Scale };"):format(num(o.size * 0.7), num(o.size)),
      L.color(rgba(o.col, L.FADE .. (o.a and " * " .. o.a or ""))) } })
end

-- o: name, comment, tint, dur, loop, maybe (LINK.MAYBE), emitters.
function LINK.system(L, o)
  return L.system({ name = o.name, comment = o.comment, props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(o.tint[1], o.tint[2], o.tint[3]), o.maybe and LINK.MAYBE or K.TO_PROP },
    dur = o.dur, loop = o.loop, bounds = FAR, emitters = o.emitters })
end

-- A jagged bolt from the owner to the far end, its shape new every 0.05 s, a wilder thread beside it and a flash at both
-- ends; 0.32 s. o: name, comment, tint, body, glow (rgb), amp (how far it jumps, cm).
function LINK.lightning(L, o)
  local function hash(seed) return ("(frac(sin((KK + floor(Particles.Age * 20.0) * 7.0 + frac(Engine.Owner.Position.x * 0.013) * 31.0) * %s) * 43758.5) - 0.5)"):format(seed) end
  local function jag(amp)
    return ("(%s * %s + float3(0.0, 0.0, 1.0) * %s) * saturate(TT * 8.0) * saturate((1.0 - TT) * 8.0) * %s * User.Scale"):format(LINK.SIDE, hash("12.9898"), hash("78.233"), num(amp))
  end
  local fade = "pow(1.0 - Particles.NormalizedAge, 0.6)"
  return LINK.system(L, { name = o.name, comment = o.comment, tint = o.tint, dur = 0.6, emitters = {
    LINK.line(L, { name = "NE_BoltGlow", comment = "Coloured body of the jagged bolt, 14 pieces.", n = 14, life = 0.32, w = 52, over = 2.3, shape = jag(o.amp), color = rgba(o.glow, "0.75 * " .. fade), camera = 24 }),
    LINK.line(L, { name = "NE_BoltCore", comment = "White-hot core on the same path.", n = 14, life = 0.28, w = 15, over = 2.2, shape = jag(o.amp), color = rgba(o.body, fade), camera = 30, sort = 2 }),
    LINK.line(L, { name = "NE_Branch", comment = "A second, wilder thread.", n = 10, life = 0.2, w = 14, over = 2.1, shape = jag(o.amp * 2.0), color = rgba(o.glow, "0.8 * " .. fade), camera = 26, sort = 1 }),
    LINK.flare(L, { name = "NE_From", size = 130, col = o.glow, life = 0.16 }),
    LINK.flare(L, { name = "NE_To", far = true, size = 210, col = o.glow, life = 0.22 }),
  } })
end

return LINK
