-- Shared shapes for the per-hero effects (effects_<hero>.lua): a flight, a one-shot burst, a status on a unit and a
-- wide area. Each takes the generator library L and one table; colours are HDR triples (about 0-3), tint is the
-- system's own Color Tint (the registry row's tint, 0-1). Units are hero centimetres; K.radius turns game units into
-- them (R * 100 / 78). Leave a part out and it is not drawn.
local K = {}
local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
K.PULSE = PULSE

function K.radius(units) return units * 100 / 78 end
function K.c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
local c = K.c
local function tint(t) return { ("Color Tint = (%s, %s, %s, 1.0)"):format(t[1], t[2], t[3]) } end
local function ring_shape(L, r, disc)
  return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s%s);")
    :format(L.num(r), disc and ", DiscCoverage = 1.0" or "")
end
local function box(half, top) return ("box(%s, %s, -20.0, %s, %s, %s)"):format(-half, -half, half, half, top or 300) end

-- Rising flame tongues round the origin. o: n (a second, or a burst count with once), r, size, up, col, k, z, once,
-- disc (spread over the disc, not its rim), dur (spawn for dur seconds instead of looping).
local function flames(L, o)
  return L.emitter({ name = o.name or "NE_Flames", comment = ("%d flame tongues%s."):format(o.n, o.once and "" or " a second"), material = "gen_flame",
    life = { 0.4, 0.6 }, rate = not o.once and o.n or nil, count = o.once and o.n or nil, dur = o.dur or 1.0, loop = not o.once and not o.dur and "Infinite" or nil, camera = 20,
    spawn = { L.pos(0, 0, o.z or 20), ring_shape(L, o.r or 45, o.disc), ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 170)) },
    update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.size or 80), L.num((o.size or 80) * 0.4), L.S),
      L.color(c(o.col, o.k or 1.0, o.once and L.FADE or PULSE)) } })
end
K.flames = flames

-- n sprites orbiting the origin r out at height z. o: n, r, z, size, mat, speed, col, k.
local function orbit(L, o)
  local step = 6.2832 / o.n
  return L.emitter({ name = o.name or "NE_Orbit", comment = ("%d %s orbiting %d cm out."):format(o.n, o.mat, o.r), material = o.mat, life = 1.0, count = o.n, dur = 1.0, loop = "Infinite", camera = 25,
    update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * %s + Particles.Age * %s) * %s, sin(float(Particles.UniqueID) * %s + Particles.Age * %s) * %s, %s) * %s };")
      :format(L.num(step), L.num(o.speed or 4), L.num(o.r), L.num(step), L.num(o.speed or 4), L.num(o.r), L.num(o.z or 100), L.S),
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(o.size or 40), L.S), L.color(c(o.col, o.k or 1.1, "1.0")) } })
end
K.orbit = orbit

-- A flight: a head (o.head = { mat, size, k, spin }), an optional glow (o.glow = size) and a world-space trail
-- (o.trail = { n, size = {a,b}, mat, k, up, radius }). Loops.
function K.flight(L, o)
  local e = {}
  local h = o.head
  e[#e + 1] = L.glow({ name = "NE_Head", comment = ("Head %d cm."):format(h.size), material = h.mat or "gen_glow", life = h.spin and 0.1 or 0.06, rate = 20, loop = "Infinite", z = o.z or 110,
    camera = 35, from = h.size, to = h.size, spin = h.spin, color = c(o.col, h.k or 1.0, "1.0") })
  if o.glow then
    e[#e + 1] = L.glow({ name = "NE_Glow", comment = ("Glow %d cm."):format(o.glow), material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = o.z or 110, camera = 30,
      from = o.glow, to = o.glow, color = c(o.col, 0.45, "1.0") })
  end
  local t = o.trail
  if t then
    e[#e + 1] = L.sparks({ name = "NE_Trail", comment = ("%d a second left behind."):format(t.n), rate = t.n, loop = "Infinite", world = true, z = o.z or 110, radius = t.radius or 12,
      speed = { 5, 15 }, up = t.up, drag = 1.0, life = { 0.2, 0.35 }, size = t.size or { 6, 18 }, material = t.mat, color = c(o.col, t.k or 1.1, L.FADE), camera = 20 })
  end
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint), loop = "Infinite", dur = 1.0, bounds = box(o.bounds or 260), emitters = e })
end

-- A one-shot burst. o.flash = size; o.star = { mat, size, spin }; o.ring = diameter (a shock ring from 50 cm out to
-- it); o.crack = size; o.column = { w, h, mat }; o.sparks = { n, speed = {a,b}, up, size, mat, ring = r };
-- o.flames = n (rising, once). o.life scales the whole thing (default 0.6 s).
function K.burst(L, o)
  local fade = L.FADE
  local e = {}
  if o.column then
    local col = o.column
    e[#e + 1] = L.emitter({ name = "NE_Column", comment = ("Column %d x %d cm."):format(col.w, col.h), material = col.mat or "gen_streak", life = col.life or 0.35, count = 1, dur = 1.0, camera = 20,
      spawn = { L.pos(0, 0, col.h / 2) }, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s };"):format(L.num(col.w), L.num(col.h), L.S), L.color(c(o.col, col.k or 1.0, fade)) } })
  end
  if o.star then
    e[#e + 1] = L.glow({ name = "NE_Star", comment = ("%s %d cm."):format(o.star.mat, o.star.size), material = o.star.mat, life = 0.25, z = o.z or 100, camera = 40, from = o.star.size * 0.75,
      to = o.star.size, spin = o.star.spin, color = c(o.col, o.star.k or 1.2, fade) })
  end
  if o.flash then
    e[#e + 1] = L.glow({ name = "NE_Flash", comment = ("Flash %d cm."):format(o.flash), material = "gen_glow", life = 0.2, z = o.z or 90, camera = 40, from = o.flash * 0.75, to = o.flash,
      color = c(o.col, o.flash_k or 0.8, fade) })
  end
  if o.ring then
    e[#e + 1] = L.ground({ name = "NE_Ring", comment = ("Ring 50 -> %d cm."):format(math.floor(o.ring)), material = "gen_shock", life = o.ring > 500 and 0.4 or 0.3, from = 50, to = o.ring, ease = "out",
      z = 5, color = c(o.ring_col or o.col, o.ring_k or 1.0, fade) })
  end
  if o.crack then
    e[#e + 1] = L.ground({ name = "NE_Crack", comment = ("Crack %d cm."):format(o.crack), material = "gen_crack", life = 0.6, from = o.crack * 0.85, to = o.crack, z = 4, color = c(o.col, 0.8, fade) })
  end
  if o.sparks then
    local s = o.sparks
    e[#e + 1] = L.sparks({ name = "NE_Sparks", comment = ("%d thrown out."):format(s.n), count = s.n, z = s.z or o.z or 90, shape = s.ring and "ring" or nil, radius = s.ring or 15,
      speed = s.speed or { 150, 300 }, up = s.up or 60, drag = 2.0, life = { 0.25, 0.4 }, size = s.size or { 5, 16 }, material = s.mat, color = c(o.col, s.k or 1.2, fade), camera = 35 })
  end
  if o.flames then e[#e + 1] = flames(L, { n = o.flames, once = true, col = o.col, r = o.flame_r or 50, up = 260, size = 100 }) end
  local reach = math.max(o.ring or 0, (o.crack or 0), 300) / 2 + 80
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint), dur = o.dur or 0.8, bounds = box(reach, o.column and (o.column.h + 100) or 320), emitters = e })
end

-- A status on a unit (loops). o.shell = size (gen_shield); o.ring = diameter at the feet; o.halo = size (a ring
-- behind, high); o.over = { mat, size, z, spin } (a sprite over its head); o.glow = { size, z, k };
-- o.flames = n a second; o.motes = { n, mat, up, size, k }; o.orbit = { n, r, z, size, mat, speed }; o.edge = game-unit
-- radius of an aura's edge ring; o.crackle = { size, n } (gen_bolt flickers); o.drops = n (falling); o.extra = more
-- emitters.
function K.status(L, o)
  local e = {}
  local a = o.alpha or 0.9
  if o.shell then
    e[#e + 1] = L.glow({ name = "NE_Shell", comment = ("Shell %d cm."):format(o.shell), material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = o.shell_z or 100, camera = 30,
      from = o.shell - 5, to = o.shell + 5, color = c(o.col, o.shell_k or 1.0, a .. " * " .. PULSE) })
  end
  if o.ring then
    e[#e + 1] = L.ground({ name = "NE_Ring", comment = ("Ring %d cm."):format(o.ring), material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = o.ring - 5, to = o.ring + 5, z = 4,
      color = c(o.ring_col or o.col, o.ring_k or 1.0, (a - 0.1) .. " * " .. PULSE) })
  end
  if o.edge then
    local r = K.radius(o.edge)
    e[#e + 1] = L.ground({ name = "NE_Edge", comment = ("Edge ring at %d."):format(o.edge), material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.94, to = r * 2, z = 5,
      color = c(o.edge_col or o.col, o.edge_k or 0.9, "0.6 * " .. PULSE) })
  end
  if o.halo then
    e[#e + 1] = L.glow({ name = "NE_Halo", comment = ("Halo %d cm."):format(o.halo), material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 170, camera = 20, from = o.halo - 5,
      to = o.halo + 5, color = c(o.halo_col or o.col, o.halo_k or 1.0, "0.8 * " .. PULSE) })
  end
  if o.over then
    local v = o.over
    e[#e + 1] = L.glow({ name = "NE_Over", comment = ("%s %d cm over it."):format(v.mat, v.size), material = v.mat, life = 1.0, rate = 2, loop = "Infinite", z = v.z or 220, camera = 30,
      from = v.size - 5, to = v.size + 5, spin = v.spin, color = c(o.col, v.k or 1.0, a .. " * " .. PULSE) })
  end
  if o.glow then
    local g = o.glow
    e[#e + 1] = L.glow({ name = "NE_Glow", comment = ("Glow %d cm."):format(g.size), material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = g.z or 100, camera = 35,
      from = g.size - 5, to = g.size + 5, color = c(o.col, g.k or 0.6, "0.8 * " .. PULSE) })
  end
  if o.flames then e[#e + 1] = flames(L, { n = o.flames, col = o.flame_col or o.col, k = o.flame_k, r = 45 }) end
  if o.motes then
    local m = o.motes
    e[#e + 1] = L.sparks({ name = "NE_Motes", comment = ("%d a second."):format(m.n), rate = m.n, loop = "Infinite", z = m.z or 30, shape = "ring", radius = m.r or 50, speed = { 5, 15 },
      up = m.up or 120, drag = 1.0, life = { 0.5, 0.8 }, size = m.size or { 5, 15 }, material = m.mat, color = c(o.col, m.k or 1.2, L.FADE), camera = 25 })
  end
  if o.drops then
    e[#e + 1] = L.sparks({ name = "NE_Drops", comment = ("%d drops a second."):format(o.drops), rate = o.drops, loop = "Infinite", z = 100, radius = 30, speed = { 5, 15 }, up = -120, drag = 0.5,
      life = { 0.4, 0.6 }, size = { 4, 12 }, color = c(o.col, 1.1, L.FADE), camera = 40 })
  end
  if o.crackle then
    e[#e + 1] = L.glow({ name = "NE_Crackle", comment = ("Crackle %d cm."):format(o.crackle.size), material = "gen_bolt", life = 0.12, rate = o.crackle.n or 5, loop = "Infinite", z = 100,
      camera = 40, from = o.crackle.size * 0.85, to = o.crackle.size * 1.1, spin = true, color = c(o.col, 1.1, L.FADE) })
  end
  if o.orbit then
    local b = o.orbit
    e[#e + 1] = orbit(L, { n = b.n, r = b.r, z = b.z, size = b.size, mat = b.mat or "gen_glow", speed = b.speed, col = o.col, k = b.k })
  end
  for _, x in ipairs(o.extra or {}) do e[#e + 1] = x end
  local half = math.max(o.edge and K.radius(o.edge) or 0, 120, (o.shell or 0) / 2, (o.halo or 0) / 2) + 80
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint), loop = "Infinite", dur = 1.0, bounds = box(half, 320), emitters = e })
end

-- A swirl sprite on the ground (loops when loop is true). size in cm, spin degrees over its life.
function K.swirl(L, size, col, k, loop, spin)
  return L.emitter({ name = "NE_Swirl", comment = ("Swirl %d cm."):format(size), material = "gen_swirl", life = 1.0, rate = loop and 1.5 or nil, count = not loop and 1 or nil, dur = 1.0,
    loop = loop and "Infinite" or nil, face = "ground", spawn = { L.pos(0, 0, 6) },
    update = { ("float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * %s };"):format(L.num(spin or 200)),
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(size), L.S), L.color(c(col, k or 1.0, (loop and "0.8 * " or "") .. PULSE)) } })
end

return K
