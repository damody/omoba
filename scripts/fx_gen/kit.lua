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
  return L.emitter({ name = o.name or "NE_Flames", comment = ("%d flame tongues%s."):format(o.n, o.once and "" or " a second"), material = "gen_proc_ember_plume",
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
  if o.v76 then for _, x in ipairs(K.v76_flight(L, o.v76, o)) do e[#e + 1] = x end end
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
  -- (7.6) with o.v76 the untextured flash gives way to the peak (a white-hot core inside the hero's rays)
  if o.flash and not o.v76 then
    e[#e + 1] = L.glow({ name = "NE_Flash", comment = ("Flash %d cm."):format(o.flash), material = "gen_glow", life = 0.2, z = o.z or 90, camera = 40, from = o.flash * 0.75, to = o.flash,
      color = c(o.col, o.flash_k or 0.8, fade) })
  end
  if o.ring then
    -- o.area: the ring is the skill's edge, so it grows to the real radius (User.Radius) and o.ring is only the fallback.
    e[#e + 1] = L.ground({ name = "NE_Ring", comment = ("Ring 50 -> %s cm."):format(o.area and "the skill's radius" or math.floor(o.ring)), material = o.ring_mat or "gen_shock", life = o.ring > 500 and 0.4 or 0.3, from = 50,
      to = o.area and K.area_diameter(o.ring) or o.ring, ease = "out",
      z = 5, color = c(o.ring_col or o.col, o.ring_k or 1.0, fade) })
  end
  if o.crack then
    e[#e + 1] = L.ground({ name = "NE_Crack", comment = ("Crack %d cm."):format(o.crack), material = "gen_crack", life = o.crack_life or 0.6, from = o.crack * 0.85, to = o.crack, z = 4, color = c(o.crack_col or o.col, o.crack_k or 0.8, fade) })
  end
  if o.sparks then
    local s = o.sparks
    e[#e + 1] = L.sparks({ name = "NE_Sparks", comment = ("%d thrown out."):format(s.n), count = s.n, z = s.z or o.z or 90, shape = s.ring and "ring" or nil, radius = s.ring or 15,
      speed = s.speed or { 150, 300 }, up = s.up or 60, drag = 2.0, life = { 0.25, 0.4 }, size = s.size or { 5, 16 }, material = s.mat, color = c(o.col, s.k or 1.2, fade), camera = 35 })
  end
  if o.flames then e[#e + 1] = flames(L, { n = o.flames, once = true, col = o.col, r = o.flame_r or 50, up = 260, size = 100 }) end
  if o.v76 then
    for _, x in ipairs(K.v76_burst(L, o.v76, o.flash or (o.star and o.star.size) or (o.column and o.column.w * 1.5) or 160, o.col, o.z or 90)) do e[#e + 1] = x end
  end
  local reach = o.area and 3000 or math.max(o.ring or 0, (o.crack or 0), 300) / 2 + 80
  local props = tint(o.tint)
  if o.area then props[#props + 1] = K.RADIUS_PROP end
  return L.system({ name = o.name, comment = o.comment, props = props, dur = o.dur or 0.8, bounds = box(reach, o.column and (o.column.h + 100) or 320), emitters = e })
end

-- A status on a unit (loops). o.shell = size (gen_shield); o.ring = diameter at the feet; o.halo = size (a ring
-- behind, high); o.over = { mat, size, z, spin } (a sprite over its head); o.glow = { size, z, k };
-- o.flames = n a second; o.motes = { n, mat, up, size, k }; o.orbit = { n, r, z, size, mat, speed }; o.edge = game-unit
-- radius of an aura's edge ring; o.crackle = { size, n } (gen_bolt flickers); o.drops = n (falling); o.extra = more
-- emitters. A state must not hide the body it is on (S-035, 2026-12-25): use o.foot = { size, k } (a glow on the ground)
-- in place of o.glow, and o.rim = size (a thin contour with short arcs glinting along it) in place of o.shell.
local function peak(col, v)
  local m = v / math.max(col[1], col[2], col[3])
  return { col[1] * m, col[2] * m, col[3] * m }
end
K.peak = peak
-- What a status puts round its owner without covering the body (docs/status/status-cover.md of omfre). `col` is a colour.
function K.foot(L, size, col, k)
  return L.ground({ name = "NE_Foot", comment = ("Glow %d cm on the ground at its feet; the body stays clear."):format(size), material = "gen_glow", life = 1.0, rate = 3, loop = "Infinite",
    from = size - 5, to = size + 5, z = 4, color = c(peak(col, 1.7), k or 1.0, PULSE) })
end
function K.rim(L, size, col)
  return L.glow({ name = "NE_Rim", comment = ("Thin contour %d cm; the body stays clear."):format(size), material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 95, camera = 20,
    from = size - 3, to = size + 3, color = c(peak(col, 1.4), 1.0, "0.42 * " .. PULSE) }),
    L.glow({ name = "NE_RimArc", comment = "Short arcs glinting along the contour.", material = "gen_shape_arc", life = 0.8, rate = 2.5, loop = "Infinite", z = 95, camera = 25, spin = true,
      from = size - 3, to = size + 3, color = c(peak(col, 1.6), 1.0, "0.75 * " .. PULSE) })
end
-- Two sprites that make one drop or bubble: both read the same place and size from their own running number.
local function lot(k) return ("frac(abs(sin(float(Particles.UniqueID) * 7.31 + %s)) * 43758.5453)"):format(k) end
-- Harm that lingers falls: small wet drops beside the body, each with a shine on it.
function K.drips(L, n, col)
  local at = ("Position Particles.Position = hlsl { float3(cos(%s * 6.283) * 62.0, sin(%s * 6.283) * 62.0, 170.0 - 30.0 * %s - 135.0 * Particles.NormalizedAge * (0.55 + 0.45 * Particles.NormalizedAge)) * %s"):format(lot("1.0"), lot("1.0"), lot("2.0"), L.S)
  local fade = "saturate(Particles.NormalizedAge * 8.0) * saturate((1.0 - Particles.NormalizedAge) * 5.0)"
  local function one(name, comment, material, camera, w, h, up, color)
    local place = at .. (" + float3(0.0, 0.0, %s) * %s };"):format(up, L.S)
    return L.emitter({ name = name, comment = comment, material = material, life = 0.7, rate = n, loop = "Infinite", camera = camera, spawn = { place },
      update = { place, ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (0.75 + 0.5 * %s) * %s };"):format(w, h, lot("3.0"), L.S), L.color(color) } })
  end
  return one("NE_Drips", ("%d drops a second falling beside the body."):format(n), "gen_dark_flat", 20, "11.0", "25.0", "0.0", c(col, 1.5, fade)),
    one("NE_DripWet", "The wet shine on each drop.", "gen_shape_glow", 26, "6.0", "9.0", "4.0", c({ 0.9 + col[1], 0.9 + col[2], 0.9 + col[3] }, 1.0, fade))
end
-- Poison also bubbles at the feet: `col` the liquid, `hi` its shine.
function K.bubbles(L, col, hi)
  local at = ("Position Particles.Position = hlsl { float3(cos(%s * 6.283), sin(%s * 6.283), 0.0) * (34.0 + 44.0 * %s) * "):format(lot("4.0"), lot("4.0"), lot("5.0"))
    .. L.S .. " + float3(0.0, 0.0, 8.0 + 34.0 * Particles.NormalizedAge) * " .. L.S .. " };"
  local function one(name, material, camera, color)
    return L.emitter({ name = name, comment = "9 bubbles a second swelling at the feet and popping.", material = material, life = 0.65, rate = 9, loop = "Infinite", camera = camera, spawn = { at },
      update = { at, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(9.0, 27.0, Particles.NormalizedAge) * (0.7 + 0.6 * %s) * %s };"):format(lot("6.0"), L.S),
        L.color(c(color, 1.0, "saturate((1.0 - Particles.NormalizedAge) * 6.0)")) } })
  end
  return one("NE_BubbleBody", "gen_dark_flat", 18, { col[1] * 1.35, col[2] * 1.35, col[3] * 1.35 }), one("NE_Bubbles", "gen_shape_ring", 22, hi)
end
-- Healing rises: four-point lights going up round the body.
function K.heal_lights(L, n, up, col)
  return L.sparks({ name = "NE_Rise", comment = ("%d four-point lights a second rising round the body."):format(n), rate = n, loop = "Infinite", z = 20, shape = "ring", radius = 62, speed = { 2, 8 }, up = up,
    drag = 0.6, life = { 0.7, 1.0 }, size = { 62, 62 }, material = "gen_star", color = c(col, 1.0, "1.6 * saturate(Particles.NormalizedAge * 6.0) * " .. L.FADE), camera = 25 })
end

-- A part of an arrow in flight: its front end is 17 cm ahead of the source, the rest behind; gone when the arrow lands.
function K.flying(L, o)
  local long = o.grow and ("(%s * saturate(Particles.Age / 0.14))"):format(o.long) or tostring(o.long)
  local at = ("Position Particles.Position = hlsl { Engine.Owner.Position + (Engine.Owner.SystemXAxis * (17.0 - %s * 0.5) + float3(0.0, 0.0, 100.0)) * %s };"):format(long, L.S)
  local text = L.emitter({ name = o.name, comment = o.comment, material = o.material, life = 20.0, count = 1, dur = 20.0, world = true, face = "velocity", camera = 10,
    spawn = { at }, update = { at, "Vector Particles.Velocity = hlsl { Engine.Owner.SystemXAxis * 10.0 };",
      ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s };"):format(o.w, long, L.S), L.color(o.color) } })
  return (text:gsub("InactiveResponse = Complete", "InactiveResponse = Kill", 1))
end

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
    local d = K.area_diameter(r * 2)
    e[#e + 1] = L.ground({ name = "NE_Edge", comment = ("Edge ring at the skill's radius (fallback %d)."):format(o.edge), material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite",
      from = d .. " * 0.97", to = d, z = 5,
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
  if o.foot then e[#e + 1] = K.foot(L, o.foot.size, o.col, o.foot.k) end
  if o.rim then
    local ring, arc = K.rim(L, o.rim, o.col)
    e[#e + 1] = ring
    e[#e + 1] = arc
  end
  if o.drips then
    local drop, shine = K.drips(L, o.drips.n, o.drips.col)
    e[#e + 1] = drop
    e[#e + 1] = shine
  end
  if o.bubbles then
    local body, ring = K.bubbles(L, o.bubbles.col, o.bubbles.hi)
    e[#e + 1] = body
    e[#e + 1] = ring
  end
  if o.heal_lights then e[#e + 1] = K.heal_lights(L, o.heal_lights.n, o.heal_lights.up, o.heal_lights.col or o.col) end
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
  if o.v76 then for _, x in ipairs(K.v76_status(L, o.v76, o)) do e[#e + 1] = x end end
  local half = math.max(o.edge and K.radius(o.edge) or 0, 120, (o.shell or 0) / 2, (o.halo or 0) / 2) + 80
  local props = tint(o.tint)
  if o.edge then props[#props + 1] = K.RADIUS_PROP; half = math.max(half, 3000) end
  return L.system({ name = o.name, comment = o.comment, props = props, loop = "Infinite", dur = 1.0, bounds = box(half, 320), emitters = e })
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Shapes by what the cue is (docs/plans/2026-11-12-vfx-shape-inventory.md). Only an area draws a ring, and its edge is
-- the skill's real radius. The runtime turns a cue's system to face from its source to its target (OmUnitActor
-- CatalogCue: Facing = Target - Origin), so local +X is "the way the blow travelled"; a script cue also gets
-- User.Radius (world cm), User.Duration and User.To (the far end).

-- Ground diameter expression (hero cm) of an area: the cue's User.Radius when the runtime sent one, else `fallback`.
function K.area_diameter(fallback)
  return ("lerp(%s, User.Radius * 2.0 / User.Scale, step(1.0, User.Radius))"):format(K.num(fallback))
end
-- The props an area system declares so the runtime's Radius reaches it.
K.RADIUS_PROP = "float Radius = 0.0"
K.TO_PROP = "Position To = (400.0, 0.0, 0.0)"
function K.num(v) if type(v) == "string" then return v end return (("%.4f"):format(v):gsub("0+$", ""):gsub("%.$", ".0")) end

-- An area's edge: one thin ring at the real radius (fallback diameter when none came), and a faint fill of the ground
-- inside it. o: fallback (diameter, hero cm), col, k, fill (alpha of the fill, 0 = none), loop, life.
function K.edge(L, o)
  local d = K.area_diameter(o.fallback or 400)
  local loop = o.loop and "Infinite" or nil
  local fade = o.loop and ("0.6 * " .. PULSE) or L.FADE
  -- o.only_real (batch 177): no edge at all when the runtime sent no radius (a cue on the unit itself, not an area)
  if o.only_real then fade = ("step(1.0, User.Radius) * %s"):format(fade) end
  local e = {}
  e[#e + 1] = L.emitter({ name = "NE_Edge", comment = "Edge ring at the skill's radius (User.Radius).", material = "gen_ring", life = o.life or (o.loop and 1.0 or 0.5),
    rate = o.loop and 1.2 or nil, count = not o.loop and 1 or nil, dur = 1.0, loop = loop, face = "ground", spawn = { L.pos(0, 0, 5) },
    update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(d, L.S), L.color(c(o.col, o.k or 1.0, fade)) } })
  if (o.fill or 0) > 0 then
    e[#e + 1] = L.emitter({ name = "NE_Fill", comment = "Faint fill inside the edge.", material = o.fill_mat or "gen_glow", life = o.life or (o.loop and 1.0 or 0.6),
      rate = o.loop and 1.2 or nil, count = not o.loop and 1 or nil, dur = 1.0, loop = loop, face = "ground", spawn = { L.pos(0, 0, 3) },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(d, L.S), L.color(c(o.col, o.k or 1.0, o.fill .. " * " .. fade)) } })
  end
  return e
end

-- Spray along local +X (the way the blow travelled), spread by `spread` (0-1). o: n, speed {a,b}, spread, size, mat,
-- col, k, z, life.
local function spray(L, o)
  local s = o.speed or { 300, 600 }
  return L.emitter({ name = o.name or "NE_Spray", comment = ("%d thrown forward."):format(o.n), material = o.mat or "gen_streak", life = o.life or { 0.18, 0.32 }, count = o.n, dur = 1.0,
    face = "velocity", camera = 35,
    spawn = { L.pos(0, 0, o.z or 90),
      ("Vector Particles.Velocity = hlsl { float3(lerp(%s, %s, Particles.MaterialRandom), (frac(Particles.MaterialRandom * 13.7) - 0.5) * 2.0 * %s * %s, (frac(Particles.MaterialRandom * 31.3) - 0.3) * %s * %s) * %s };")
        :format(K.num(s[1]), K.num(s[2]), K.num(o.spread or 0.5), K.num(s[2]), K.num(o.spread or 0.5), K.num(s[2]), L.S) },
    update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (1.0 - Particles.NormalizedAge * 0.5) * %s };"):format(K.num((o.size or { 6, 30 })[1]), K.num((o.size or { 6, 30 })[2]), L.S),
      L.color(c(o.col, o.k or 1.3, L.FADE)) } })
end
K.spray = spray

-- A hit on one unit: a cut across the way the blow came (o.cut = { mat, size, k }; mat gen_crescent | gen_cut_cross |
-- gen_iai), sparks thrown on through it (o.spray = { n, speed, spread, size, mat }), a short flash (o.flash = size),
-- optional extra emitters. No ring.
function K.slash(L, o)
  local e = {}
  if o.cut then
    local u = o.cut
    -- A diagonal cut: tilted 25-65 degrees either way, so successive hits do not stack into one shape.
    e[#e + 1] = L.emitter({ name = "NE_Cut", comment = ("%s %d cm, tilted."):format(u.mat or "gen_crescent", u.size), material = u.mat or "gen_crescent", life = u.life or 0.22, count = 1, dur = 1.0, camera = 45,
      spawn = { L.pos(0, 0, o.z or 100), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom > 0.5 ? 1.0 : -1.0) * lerp(25.0, 65.0, frac(Particles.MaterialRandom * 9.1)) };" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 0.55) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(K.num(u.size * 0.7), K.num(u.size), L.S),
        L.color(c(o.col, u.k or 1.4, L.FADE)) } })
  end
  if o.flash then
    e[#e + 1] = L.glow({ name = "NE_Flash", comment = ("Flash %d cm."):format(o.flash), material = "gen_glow", life = 0.15, z = o.z or 100, camera = 40, from = o.flash * 0.8, to = o.flash,
      color = c(o.col, o.flash_k or 0.9, L.FADE) })
  end
  if o.spray then
    local s = o.spray
    e[#e + 1] = spray(L, { n = s.n or 8, speed = s.speed, spread = s.spread, size = s.size, mat = s.mat, col = o.col, k = s.k, z = o.z or 100 })
  end
  for _, x in ipairs(o.extra or {}) do e[#e + 1] = x end
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint), dur = o.dur or 0.5, bounds = box(o.bounds or 320, 320), emitters = e })
end

-- A cast or a lift on the unit itself: a column of light from the feet (o.column = { w, h, k }), motes rising in a
-- tight cylinder (o.motes = { n, r, up, size, mat, k }), a body glow (o.glow = size) and an optional crest over the
-- head (o.crest = { mat, size, k }). One-shot unless o.loop (a buff). No ring.
function K.rise(L, o)
  local e = {}
  local loop = o.loop and "Infinite" or nil
  local a = o.loop and ("0.8 * " .. PULSE) or L.FADE
  if o.column then
    local col = o.column
    e[#e + 1] = L.emitter({ name = "NE_Pillar", comment = ("Pillar %d x %d cm from the feet."):format(col.w, col.h), material = col.mat or "gen_streak", life = col.life or (o.loop and 1.0 or 0.45),
      rate = o.loop and 1.5 or nil, count = not o.loop and 1 or nil, dur = 1.0, loop = loop, camera = 20, spawn = { L.pos(0, 0, col.h / 2) },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s * lerp(0.6, 1.0, Particles.NormalizedAge)) * %s };"):format(K.num(col.w), K.num(col.h), L.S), L.color(c(o.col, col.k or 1.0, a)) } })
  end
  if o.motes then
    local m = o.motes
    e[#e + 1] = L.sparks({ name = "NE_Rise", comment = ("%d rising%s."):format(m.n, o.loop and " a second" or ""), rate = o.loop and m.n or nil, count = not o.loop and m.n or nil,
      loop = loop, z = m.z or 10, shape = "ring", radius = m.r or 35, speed = { 5, 20 }, up = m.up or 320, drag = 0.5, life = { 0.45, 0.75 }, size = m.size or { 6, 18 }, material = m.mat,
      color = c(o.col, m.k or 1.3, L.FADE), camera = 25 })
  end
  if o.glow then
    e[#e + 1] = L.glow({ name = "NE_Body", comment = ("Body glow %d cm."):format(o.glow), material = "gen_glow", life = o.loop and 1.0 or 0.4, rate = o.loop and 1.5 or nil, loop = loop, z = 100, camera = 35,
      from = o.glow * (o.loop and 0.95 or 0.7), to = o.glow, color = c(o.col, o.glow_k or 0.6, a) })
  end
  if o.crest then
    local v = o.crest
    e[#e + 1] = L.glow({ name = "NE_Crest", comment = ("%s %d cm over the head."):format(v.mat, v.size), material = v.mat, life = o.loop and 1.0 or 0.5, rate = o.loop and 2 or nil, loop = loop,
      z = v.z or 230, camera = 30, from = v.size * 0.8, to = v.size, spin = v.spin, color = c(o.col, v.k or 1.2, a) })
  end
  for _, x in ipairs(o.extra or {}) do e[#e + 1] = x end
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint), loop = loop, dur = o.dur or 1.0, bounds = box(200, (o.column and o.column.h or 260) + 120), emitters = e })
end

-- Sprites along the line from the system to User.To (world space). o: n, t (expression for where along, default
-- random), z, w, h, mat, face, col, k, life, jitter (cm), name, comment.
local function along(L, o)
  local t = o.t or "Particles.MaterialRandom"
  local j = o.jitter or 0
  local pos = ("Engine.Owner.Position + (User.To - Engine.Owner.Position) * %s + float3(sin(Particles.MaterialRandom * 173.0) * %s, cos(Particles.MaterialRandom * 241.0) * %s, %s) * User.Scale")
    :format(t, K.num(j), K.num(j), K.num(o.z or 110))
  local spawn = { ("Position Particles.Position = hlsl { %s };"):format(pos) }
  if o.face == "velocity" then spawn[#spawn + 1] = "Vector Particles.Velocity = hlsl { normalize(User.To - Engine.Owner.Position + float3(0.001, 0.0, 0.0)) * 10.0 };" end
  if o.spin then spawn[#spawn + 1] = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" end
  return L.emitter({ name = o.name, comment = o.comment, material = o.mat or "gen_glow", life = o.life or { 0.25, 0.4 }, count = o.n, dur = 1.0, world = true, face = o.face, camera = o.camera or 30,
    spawn = spawn, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (1.0 - Particles.NormalizedAge * 0.6) * User.Scale };"):format(K.num(o.w), K.num(o.h or o.w)),
      L.color(c(o.col, o.k or 1.2, L.FADE)) } })
end
K.along = along
local FAR = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)"
local function end_flare(L, name, at_to, size, col, k, z)
  local p = at_to and "Engine.Owner.Position + (User.To - Engine.Owner.Position) + float3(0.0, 0.0, %s) * User.Scale" or "Engine.Owner.Position + float3(0.0, 0.0, %s) * User.Scale"
  return L.emitter({ name = name, comment = ("Flare %d cm at the %s."):format(size, at_to and "far end" or "source"), material = "gen_glow", life = 0.25, count = 1, dur = 1.0, world = true, camera = 40,
    spawn = { ("Position Particles.Position = hlsl { %s };"):format(p:format(K.num(z or 110))) },
    update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * User.Scale };"):format(K.num(size * 0.7), K.num(size)), L.color(c(col, k or 1.0, L.FADE)) } })
end

-- A beam or chain from the source to User.To: a bright core of glows on the line, a jittered arc round it (o.arc =
-- jitter cm; a chain of lightning wants 20-40), a flare at each end. o: n, w, core_k, mat (arc sprite), flare, z.
function K.beam(L, o)
  local e = {
    along(L, { name = "NE_Core", comment = ("Core: %d glows on the line."):format(o.n or 60), n = o.n or 60, w = o.w or 22, mat = "gen_glow", col = o.col, k = o.core_k or 1.6, z = o.z }),
  }
  if o.arc then
    e[#e + 1] = along(L, { name = "NE_Arc", comment = ("Arc: %d %s jittered %d cm."):format(o.arc_n or 50, o.mat or "gen_bolt", o.arc), n = o.arc_n or 50, w = o.arc_w or 40, mat = o.mat or "gen_bolt",
      spin = true, jitter = o.arc, col = o.col, k = o.arc_k or 1.2, z = o.z, life = 0.18 })
  end
  e[#e + 1] = end_flare(L, "NE_FlareFrom", false, o.flare or 90, o.col, 0.9, o.z)
  e[#e + 1] = end_flare(L, "NE_FlareTo", true, (o.flare or 90) * 1.3, o.col, 1.1, o.z)
  return L.system({ name = o.name, comment = o.comment, props = { tint(o.tint)[1], K.TO_PROP }, dur = o.dur or 0.6, bounds = FAR, emitters = e })
end

-- A dash or blink from where it starts (the system) to where it lands (User.To): afterimage streaks laid along the
-- path, low over the ground, and a puff at each end (o.puff = size, gen_smoke). o: n, w, h, mat, z.
function K.dash(L, o)
  local e = {
    -- Facing the camera: a velocity-aligned streak drew nothing in the game (batch 156, flash ring).
    along(L, { name = "NE_Afterimage", comment = ("Afterimage: %d soft glows along the path."):format(o.n or 24), n = o.n or 24, w = o.w or 30, h = o.h or 140, mat = o.mat or "gen_glow",
      face = o.face, col = o.col, k = o.k or 1.2, z = o.z or 70, life = { 0.3, 0.5 } }),
  }
  if o.puff then
    e[#e + 1] = L.emitter({ name = "NE_PuffFrom", comment = ("Puff %d cm where it started."):format(o.puff), material = o.puff_mat or "gen_proc_earth_ash", life = 0.5, count = 3, dur = 1.0, world = true, camera = 20,
      spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + float3(0.0, 0.0, 60.0) * User.Scale };", "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * User.Scale };"):format(K.num(o.puff * 0.6), K.num(o.puff)), L.color(c(o.col, 0.7, L.FADE)) } })
    e[#e + 1] = end_flare(L, "NE_Land", true, o.puff, o.col, 1.0, 60)
  end
  return L.system({ name = o.name, comment = o.comment, props = { tint(o.tint)[1], K.TO_PROP }, dur = o.dur or 0.7, bounds = FAR, emitters = e })
end

-- A swirl sprite on the ground (loops when loop is true). size in cm, spin degrees over its life.
function K.swirl(L, size, col, k, loop, spin)
  return L.emitter({ name = "NE_Swirl", comment = ("Swirl %d cm."):format(size), material = "gen_swirl", life = 1.0, rate = loop and 1.5 or nil, count = not loop and 1 or nil, dur = 1.0,
    loop = loop and "Infinite" or nil, face = "ground", spawn = { L.pos(0, 0, 6) },
    update = { ("float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * %s };"):format(L.num(spin or 200)),
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(size), L.S), L.color(c(col, k or 1.0, (loop and "0.8 * " or "") .. PULSE)) } })
end

-- ---------------------------------------------------------------------------------------------------------------------
-- ALICE-style shapes (docs/character_pipeline/vfx-alice-reference-map.md): the layers, timings and curves of ALICE_Old's
-- reference systems, drawn with its own textures (fx_family IMAGES alice_*). A punch: the brightness peaks at a fifth of
-- the life (ALICE's ScaleColor curve 1 -> 10 -> 1.4 -> 0), the size grows to full then shrinks (0.5 -> 1 -> 0.05).
local A = "Particles.NormalizedAge"
local function hue(L, col, k, a) if col then return c(col, k, a) end return L.tint(k, a) end
-- batch118 (patrol 2026-11-20, 7.6 rule 8): smoke in the air is a pale wash of the hero's hue, never a dark tone of it;
-- 佐久間 Q's black-red cast puff read as a dark halo. 55 % white + 45 % the colour scaled to its brightest channel, x 0.9.
local function pale(col)
  local m = math.max(col[1], col[2], col[3], 1e-3)
  return { 0.9 * (0.55 + 0.45 * col[1] / m), 0.9 * (0.55 + 0.45 * col[2] / m), 0.9 * (0.55 + 0.45 * col[3] / m) }
end
local SHADOW = { 0.02, 0.03, 0.05 }
local PUNCH = ("(1.0 + 9.0 * exp(-pow((%s - 0.2) / 0.12, 2.0))) * (1.0 - %s)"):format(A, A)
local GROW_SHRINK = ("lerp(0.5, 1.0, saturate(%s / 0.2)) * lerp(1.0, 0.05, saturate((%s - 0.2) / 0.8))"):format(A, A)
local function sprite(L, o)
  -- (no holes in the list: lib.lua walks it with ipairs)
  local spawn = { L.pos(o.x or 0, 0, o.z or 100) }
  if o.sphere then spawn[#spawn + 1] = ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(o.sphere)) end
  if o.spin then spawn[#spawn + 1] = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" end
  return L.emitter({ name = o.name, comment = o.comment, material = o.mat, life = o.life, count = o.count or 1, rate = o.rate, loop = o.loop,
    dur = o.dur or 1.0, at = o.at, camera = o.camera or 40,
    spawn = spawn,
    update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * (%s) * %s };"):format(L.num(o.size), o.curve or "1.0", L.S),
      L.color(hue(L, o.col, o.k or 1.0, o.alpha or L.FADE)) } })
end
K.sprite = sprite

-- A hit on one unit, after ALICE's NS_Basic_Hit: a flare punching out and back (o.flare = { size, mat }), a soft light
-- behind it (1.3 x), a small sharp star growing (Flare_08) and o.sparks streaks flung out and slowed. o: col, tint, k, z.
function K.ahit(L, o)
  local f = o.flare or {}
  local size, z = f.size or 135, o.z or 100
  local e = {
    sprite(L, { name = "NE_Hit", comment = ("Flare %d cm punching out and back."):format(size), mat = f.mat or "gen_alice_flare_01", life = 0.25, size = size,
      curve = GROW_SHRINK, col = o.col, k = (o.k or 1.0) * 0.8, alpha = "1.0", z = z, spin = true }),
    sprite(L, { name = "NE_Light", comment = ("Soft light %d cm."):format(math.floor(size * 1.3)), mat = "gen_alice_glow", life = 0.3, size = size * 1.3,
      curve = "lerp(0.7, 1.1, " .. A .. ")", col = o.col, k = (o.k or 1.0) * 1.5, z = z }),
    sprite(L, { name = "NE_Star", comment = "Small sharp star growing.", mat = "gen_alice_flare_08", life = 0.15, size = size * 0.45,
      curve = "lerp(0.5, 2.0, " .. A .. ")", col = o.col, k = (o.k or 1.0) * 3.0, z = z, spin = true }),
  }
  -- the punch rides on the hit flare's colour: its brightness curve, faded
  e[1] = e[1]:gsub("Color Particles.Color = hlsl { float4%(([^,]+), ([^,]+), ([^,]+), 1.0%) };", function(r, g, b)
    return ("Color Particles.Color = hlsl { float4(%s * %s, %s * %s, %s * %s, 1.0) };"):format(r, PUNCH, g, PUNCH, b, PUNCH) end)
  if o.sparks ~= false then
    local n = o.sparks or 20
    e[#e + 1] = L.sparks({ name = "NE_Sparks", comment = ("%d sparks flung out and slowed."):format(n), count = n, z = z, radius = 10, speed = { 60, 260 }, drag = 3.0,
      life = { 0.2, 0.6 }, size = { 4, 26 }, material = "gen_alice_spark", color = hue(L, o.col, (o.k or 1.0) * 2.0, L.FADE), camera = 40 })
  end
  if o.v76 then for _, x in ipairs(K.v76_burst(L, o.v76, size, o.col, z)) do e[#e + 1] = x end end
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint or { 1.0, 1.0, 1.0 }), dur = o.dur or 0.9, bounds = box(300, 320), emitters = e })
end

-- A debuff on a unit (loops), after ALICE's NS_Debuff_Chill / NS_Debuff_Poison: a slow smoke flipbook round the body
-- (o.smoke_k), small flares flickering on it, and fine motes drifting (o.drift = up speed, negative falls). o: col, tint.
function K.adebuff(L, o)
  local e = {
    -- (batch 168) the ground round the unit pressed down first, so the colour reads on a sunny map (alice-vfx 通則).
    L.ground({ name = "NE_Dark", comment = "Dark soft shadow 300 cm on the ground under the unit, 90 %.", material = "gen_alice_dark", life = 0.1, rate = 10,
      loop = "Infinite", from = 300, to = 300, z = 3, color = c(o.dark or SHADOW, 1.0, "0.9") }),
    L.emitter({ name = "NE_Smoke", comment = "Smoke flipbook round the body, 3 a second.", material = "gen_proc_earth_ash", life = { 1.0, 1.4 }, rate = 3, loop = "Infinite",
      camera = 20, spawn = { L.pos(0, 0, 80), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);",
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };", ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.smoke_up or 20)) },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 130.0, %s) * %s };"):format(A, L.S),
        L.color(hue(L, o.col, o.smoke_k or 0.5, "0.8 * " .. PULSE)) } }),
    sprite(L, { name = "NE_Flares", comment = "Small flares flickering on the body, 10 a second.", mat = o.flare_mat or "gen_alice_flare_03", life = 0.25, count = false, rate = 10, loop = "Infinite",
      size = o.flare_size or 60, curve = PULSE, col = o.col, k = (o.k or 1.0) * 4.0, alpha = "1.0", z = o.flare_z or 100, sphere = 50, spin = o.flare_mat ~= nil }),
    L.sparks({ name = "NE_Drift", comment = "12 fine motes a second drifting.", rate = 12, loop = "Infinite", shape = "ring", radius = 45, z = o.drift and o.drift < 0 and 190 or 30,
      speed = { 5, 15 }, up = o.drift or 80, drag = 0.5, life = { 0.6, 1.0 }, size = { 8, 16 }, material = "gen_alice_glow", color = hue(L, o.col, (o.k or 1.0) * 4.0, L.FADE), camera = 25 }),
  }
  -- batch112 (巡檢裁決, after batch107's silence): no ground shadow by default -- the untextured 300 cm disc read as a dark
  -- plate on the river (最上 W/E, 武田 Q); the smoke, flares and motes carry the status. o.dark_disc = true keeps it.
  if not o.dark_disc then table.remove(e, 1) end -- NE_Dark
  -- batch112 (巡檢: where a status no longer reads on bright grass without the disc, a low-alpha ground glow in its own
  -- colour instead, never the dark disc back): o.ground_glow = the colour scale (stun, poison); o.ground_col,
  -- o.ground_alpha, o.ground_rate, o.ground_size (the stun: amber, 0.7, 2.5 a second, 220-260 cm -- gold at 0.45 and 170 cm hardly
  -- showed on the yellow-green grass; the glow texture's core is small).
  -- batch113 (acceptance batch112 輕: still faint at game distance): steady instead of breathing (each one fades in and out
  -- in its first and last sixth, three overlapping), and larger and denser (stun 260-300 cm 0.75, poison 200-240 cm 0.6).
  if o.ground_glow then
    e[#e + 1] = L.ground({ name = "NE_GroundGlow", comment = "Low-alpha glow 170 cm on the ground in the status colour, breathing.", material = "gen_alice_glow",
      life = 1.2, rate = o.ground_rate or 1.5, loop = "Infinite", from = o.ground_size and o.ground_size[1] or 150, to = o.ground_size and o.ground_size[2] or 180, z = 4,
      color = hue(L, o.ground_col or o.col, o.ground_glow, ("%s * saturate(3.0 * %s)"):format(L.num(o.ground_alpha or 0.45), PULSE)) })
  end
  for _, x in ipairs(o.extra or {}) do e[#e + 1] = x end
  if o.symbol then
    -- (batch 175) symbols from above the head, 3 a second: falling for a slow (chevrons down), rising for o.symbol_up
    local up = o.symbol_up
    -- batch110 (acceptance-batch108 中: 武藏's crosses stacked into one patch): o.symbol_size may be { min, max } (each
    -- symbol its own size), o.symbol_ring the spawn ring radius, o.symbol_rate how many a second, o.symbol_k their colour gain (3); defaults unchanged.
    local size = o.symbol_size or 36
    local size_expr = type(size) == "table" and ("lerp(%s, %s, frac(Particles.MaterialRandom * 7.13))"):format(L.num(size[1]), L.num(size[2])) or L.num(size)
    local rate = o.symbol_rate or 3
    e[#e + 1] = L.emitter({ name = "NE_Symbols", comment = ("Symbols %s round the body, %s a second, fading in and out."):format(up and "rising" or "falling", tostring(rate)), material = o.symbol,
      life = 0.9, rate = rate, loop = "Infinite", camera = 40,
      spawn = { L.pos(0, 0, up and 40 or 200), ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(o.symbol_ring or 50)),
        ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(up and "110.0" or "-110.0") },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(size_expr, L.S), L.color(hue(L, o.col, (o.k or 1.0) * (o.symbol_k or 3.0), PULSE)) } })
  end
  if o.v76 then for _, x in ipairs(K.v76_status(L, o.v76, o)) do e[#e + 1] = x end end
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint or { 1.0, 1.0, 1.0 }), loop = "Infinite", dur = 1.0, bounds = box(160, 260), emitters = e })
end

-- A flight, after ALICE's NS_Shibako_SubProjectile_Ice / _Fire and NS_Mob_CommonProjectile (batch 168): a darkening glow
-- under it (an alpha-blended dark glow: ALICE's MI_ModulateGlow_02 multiplies, which did not show in omoba's renderer), a bright core, a crisp four-point star, a glowing trail and sparks left in the
-- world, and o.flame (a flipbook material) licking behind. o.streak = cm: an unbroken tail behind it, along its own velocity, instead of the trail.
-- o: col, tint, k, z, head (size), dark (multiply colour). Loops.
function K.aflight(L, o)
  local z, k, head = o.z or 110, o.k or 1.0, o.head or 70
  local e = {}
  -- redesign 2026-11-18 (7.6 第 8 條, acceptance-k76-k5 中 2: 宗麟 R 光線頭部 800／826／830 的深藏青暗球): in the air a
  -- dark glow only reads as a black ball, so a 7.6 flight (o.v76) has none; older flights keep it unless o.no_dark
  -- (batch116: 最上 E's web bolt, b115 acceptance 中: a dark grey glow bigger than the struck head, raw 373-374).
  if not o.v76 and not o.no_dark then
    e[1] = sprite(L, { name = "NE_Dark", comment = ("Dark soft shadow %d cm under the flight, 60 %%."):format(math.floor(head * 2.6)), mat = "gen_alice_dark", life = 0.06, rate = 25, loop = "Infinite",
      size = head * 2.6, col = o.dark or SHADOW, alpha = "0.6", z = z, camera = 0 })
  end
  for _, x in ipairs({
    sprite(L, { name = "NE_Core", comment = ("Core %d cm."):format(head), mat = "gen_alice_glow", life = 0.06, rate = 25, loop = "Infinite", size = head,
      col = o.col, k = k * 3.0, alpha = "1.0", z = z, camera = 30 }),
    sprite(L, { name = "NE_Star", comment = ("Four-point star %d cm, turning."):format(math.floor(head * 1.4)), mat = "gen_alice_star4", life = 0.08, rate = 25, loop = "Infinite",
      size = head * 1.4, col = o.col, k = k * 2.5, alpha = "1.0", z = z, camera = 35, spin = true }),
  }) do e[#e + 1] = x end
  -- The way it flies: the owner's own velocity (Niagara's, from its position frame to frame). A flight lerped from end
  -- to end has no holder to turn it (OmCombatVisualSubsystem TrackFlightFx) and User.To is not always its far end, so
  -- neither its rotation nor To can be trusted; how it moved can. Standing still the tail shrinks away (SPEED).
  local DIR = "normalize(Engine.Owner.Velocity * float3(1.0, 1.0, 0.0) + float3(0.001, 0.0, 0.0))"
  local SPEED = "saturate(length(Engine.Owner.Velocity * float3(1.0, 1.0, 0.0)) / 600.0)"
  local function along(name, comment, mat, w, len, kk, cam)
    -- lying flat along the flight, from the head back len cm (world space: placed and aligned by DIR each spawn)
    return L.emitter({ name = name, comment = comment, material = mat, life = 0.06, rate = 25, loop = "Infinite", face = "axis", camera = cam, world = true,
      spawn = { ("Position Particles.Position = hlsl { Engine.Owner.Position + (%s * %s * %s + float3(0.0, 0.0, %s)) * %s };"):format(DIR, L.num(-len / 2), SPEED, L.num(z), L.S),
        ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(DIR), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s * %s) * %s };"):format(L.num(w), L.num(len), SPEED, L.S), L.color(hue(L, o.col, kk, "1.0")) } })
  end
  if o.streak then
    -- a faced flight: an unbroken tail behind it however fast it goes (a world-space trail breaks into beads, one a frame)
    e[#e + 1] = along("NE_Tail", ("Soft tail %d x %d cm behind."):format(math.floor(head * 1.2), o.streak), "gen_alice_glow", head * 1.2, o.streak, k * 1.2, 15)
    e[#e + 1] = along("NE_Streak", ("Bright streak %d x %d cm behind."):format(math.floor(head * 0.35), math.floor(o.streak * 0.7)), "gen_alice_spark", head * 0.35, o.streak * 0.7, k * 3.0, 20)
    -- and a trail that needs no velocity: interpolated spawning lays it along the frame's movement (batch 174: the
    -- velocity is sometimes 0 for a flight lerped by the runtime, and the tail above then shrinks away)
    e[#e + 1] = L.glow({ name = "NE_Path", comment = "Glow trail along the path, 300 a second, interpolated.", material = "gen_alice_glow", life = 0.15, rate = 300, loop = "Infinite",
      z = z, from = head * 0.7, to = 4, world = true, interp = true, color = hue(L, o.col, k * 1.2, L.FADE) })
  else
    e[#e + 1] = L.glow({ name = "NE_Trail", comment = "Glowing trail left behind, 120 a second.", material = "gen_alice_glow", life = 0.25, rate = 120, loop = "Infinite", z = z,
      from = head * 0.8, to = 5, world = true, color = hue(L, o.col, k * 1.4, L.FADE) })
  end
  local more = {
    L.sparks({ name = "NE_Sparks", comment = "Sparks shed behind, 40 a second.", rate = 40, loop = "Infinite", world = true, z = z, radius = 10, speed = { 20, 90 }, drag = 2.0,
      life = { 0.2, 0.4 }, size = { 3, 16 }, material = "gen_alice_spark", color = hue(L, o.col, k * 3.0, L.FADE), camera = 20 }),
  }
  for _, m in ipairs(more) do e[#e + 1] = m end
  if o.flame then
    e[#e + 1] = L.emitter({ name = "NE_Flame", comment = "Flames licking behind, 18 a second.", material = o.flame, life = { 0.3, 0.45 }, rate = 18, loop = "Infinite", world = true,
      camera = 25, spawn = { L.pos(0, 0, z), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };", "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));" },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, %s) * %s };"):format(L.num(head * 0.8), L.num(head * 1.2), A, L.S),
        L.color(hue(L, o.col, k * 1.6, L.FADE)) } })
  end
  local props = tint(o.tint or { 1.0, 1.0, 1.0 })
  if o.v76 then for _, x in ipairs(K.v76_flight(L, o.v76, o)) do e[#e + 1] = x end end
  local comment = o.v76 and (o.comment .. " (redesign 2026-11-18: no dark glow in the air, 7.6)") or o.comment
  return L.system({ name = o.name, comment = comment, props = props, loop = "Infinite", dur = 1.0, bounds = box(o.streak and 1200 or 600, 300), emitters = e })
end

-- A cut on a unit, after ALICE's NS_WG_Slash_Hitmark (batch 169): per cut a dark line under, a bright line on it and a
-- flare line, each shooting out along the cut (length 0.1 -> 1 with a fast ease-out, width 0.5 -> 1, ALICE's 5 -> 50),
-- then 5 dots flung. The lines face the camera and are turned on the screen (o.rots, degrees), so the cut reads the same
-- whichever way the blow came. o: col, tint, k, z, len (cm), rots (list; default one cut at 35), dur.
function K.aslash(L, o)
  local z, k, len = o.z or 100, o.k or 1.0, o.len or 260
  local GROW = ("(1.0 - pow(1.0 - saturate(%s / 0.35), 3.0))"):format(A)
  local HOLD = ("(1.0 - saturate((%s - 0.5) / 0.5))"):format(A)
  local e = {}
  local function line(name, comment, mat, life, w, l, col, kk, alpha, rot, cam)
    return L.emitter({ name = name, comment = comment, material = mat, life = life, count = 1, dur = 1.0, camera = cam,
      spawn = { L.pos(0, 0, z), ("float Particles.SpriteRotation = %s;"):format(L.num(rot)) },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s * lerp(0.5, 1.0, %s), %s * lerp(0.1, 1.0, %s)) * %s };"):format(L.num(w), A, L.num(l), GROW, L.S),
        L.color(col and c(col, kk, alpha) or L.tint(kk, alpha)) } })
  end
  for i, rot in ipairs(o.rots or { 35 }) do
    e[#e + 1] = line("NE_Dark" .. i, ("Dark line %d cm under cut %d."):format(len, i), "gen_alice_round", 0.3, 34, len * 1.05, SHADOW, 1.0, "0.6 * " .. HOLD, rot, 30)
    e[#e + 1] = line("NE_Line" .. i, ("Bright line %d cm, cut %d."):format(math.floor(len * 0.95), i), "gen_alice_round", 0.275, 12, len * 0.95, o.col, k * 4.0, HOLD, rot, 35)
    e[#e + 1] = line("NE_Flare" .. i, ("Flare line %d cm, cut %d."):format(math.floor(len * 0.6), i), "gen_alice_flare_02", 0.2, 70, len * 0.6, o.col, k * 2.0, HOLD, rot, 40)
  end
  e[#e + 1] = L.sparks({ name = "NE_Dots", comment = "5 dots flung from the cut.", count = 5, z = z, radius = 40, speed = { 60, 180 }, drag = 3.0, life = { 0.2, 0.4 },
    size = { 16, 32 }, material = "gen_alice_glow", color = hue(L, o.col, k * 3.0, L.FADE), camera = 40 })
  if o.v76 then for _, x in ipairs(K.v76_burst(L, o.v76, len * 0.6, o.col, z)) do e[#e + 1] = x end end
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint or { 1.0, 1.0, 1.0 }), dur = o.dur or 0.6, bounds = box(320, 320), emitters = e })
end

-- An area going off, after ALICE's NS_Lea_ElectricBall_Explosion and NS_Mob_013_Virus_Explosion (batch 170): the ground
-- of the area pressed dark first, a huge short light (0.1 s) and a star flare (0.15 s, ALICE's Flare_15 is our
-- flare_08), bubble clusters swelling as they are flung out toward the edge, sparks, and the edge ring at the skill's
-- real radius (User.Radius; o.fallback diameter, hero cm). o: col, tint, k, z, bubbles (n), dur, tick (s: the cue repeats
-- this often, so every layer dies inside one interval instead of stacking).
function K.aarea(L, o)
  local z, k = o.z or 80, o.k or 1.0
  local t = o.tick
  local shadow_life, bubble_life = t and 0.9 * t or 0.7, t and { 0.5 * t, 0.85 * t } or { 0.45, 0.65 }
  local spark_max, edge_life = t and math.min(0.5, 0.9 * t) or 0.5, t and math.min(0.5, 0.9 * t) or 0.5
  local d = K.area_diameter(o.fallback or 500)
  local e = {
    L.emitter({ name = "NE_Shadow", comment = "The area's ground pressed dark, 80 % fading.", material = "gen_alice_dark", life = shadow_life, count = 1, dur = 1.0, face = "ground",
      spawn = { L.pos(0, 0, 3) }, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * 1.1 * %s };"):format(d, L.S), L.color(c(SHADOW, 1.0, "0.8 * " .. L.FADE)) } }),
    L.emitter({ name = "NE_Light", comment = "Huge light the size of the area, 0.1 s.", material = "gen_alice_glow", life = 0.12, count = 1, dur = 1.0, camera = 30,
      spawn = { L.pos(0, 0, z) }, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(d, L.S), L.color(hue(L, o.col, k * 1.2, L.FADE)) } }),
    sprite(L, { name = "NE_Star", comment = "Star flare 320 cm, 0.15 s.", mat = "gen_alice_flare_08", life = 0.15, size = 320, curve = GROW_SHRINK, col = o.col, k = k * 3.0, z = z, spin = true }),
    L.emitter({ name = "NE_Bubbles", comment = ("%d bubble clusters flung out toward the edge, swelling and popping."):format(o.bubbles or 16), material = "gen_proc_venom_glob",
      life = bubble_life, count = o.bubbles or 16, dur = 1.0, camera = 30,
      spawn = { L.pos(0, 0, z), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 30.0);",
        -- flat out from the centre (FromPoint would aim them up: they start above it): with drag 1.0 they stop near the edge
        ("Vector Particles.Velocity = hlsl { float3(normalize(Particles.Position.xy + float2(0.001, 0.0)), 0.15) * %s * 0.5 * lerp(0.75, 1.15, frac(Particles.MaterialRandom * 5.3)) * 2.2 * %s };"):format(d, L.S),
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
      update = { "Drag(UseLinearDrag = true, Drag = 1.0, IgnoreMass = true);", SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(60.0, 120.0, %s) * %s };"):format(A, L.S), L.color(hue(L, o.col, k * 2.0, L.FADE)) } }),
    L.sparks({ name = "NE_Sparks", comment = "24 sparks flung out.", count = 24, z = z, radius = 20, speed = { 300, 700 }, drag = 3.0, life = { 0.25, spark_max }, size = { 6, 36 },
      material = "gen_alice_spark", color = hue(L, o.col, k * 3.0, L.FADE), camera = 30 }),
  }
  for _, edge in ipairs(K.edge(L, { fallback = o.fallback or 500, col = o.edge_col or o.col or { 1.0, 1.0, 1.0 }, k = (o.k or 1.0) * 1.2, life = edge_life, only_real = o.only_real })) do e[#e + 1] = edge end
  return L.system({ name = o.name, comment = o.comment, props = { tint(o.tint or { 1.0, 1.0, 1.0 })[1], K.RADIUS_PROP }, dur = o.dur or 0.8, bounds = box(1200, 600), emitters = e })
end

-- A buff on a unit (loops), after ALICE's NS_Item132_Heal and NS_SmokeBuff_L (batch 171): a dark disc and a soft glow on
-- the ground under it, a slow smoke at the feet, o.symbol (a material: gen_alice_cross for a heal, gen_alice_chevrons
-- for a haste or power) rising from round the feet and fading, and small flares twinkling on the body. o: col, tint, k.
function K.abuff(L, o)
  local k = o.k or 1.0
  local RISE = ("(sin(3.1416 * %s))"):format(A)
  local e = {
    L.ground({ name = "NE_Dark", comment = "Dark disc 280 cm under the unit, 85 %.", material = "gen_alice_dark", life = 0.1, rate = 10, loop = "Infinite",
      from = 280, to = 280, z = 3, color = c(SHADOW, 1.0, "0.85") }),
    L.ground({ name = "NE_Glow", comment = "Soft glow 170 cm on the ground, breathing.", material = "gen_alice_glow", life = 1.2, rate = 1.5, loop = "Infinite",
      from = 150, to = 180, z = 4, color = hue(L, o.col, k * 1.2, "0.6 * " .. PULSE) }),
    L.emitter({ name = "NE_Smoke", comment = "Slow smoke at the feet, 2.5 a second.", material = "gen_proc_earth_ash", life = { 1.0, 1.4 }, rate = 2.5, loop = "Infinite", camera = 10,
      spawn = { L.pos(0, 0, 20), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 45.0);",
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };", "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 25.0));" },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(60.0, 90.0, %s) * %s };"):format(A, L.S), L.color(hue(L, o.col, k * 0.5, "0.5 * " .. PULSE)) } }),
    L.emitter({ name = "NE_Symbols", comment = "Symbols rising from round the feet, 4 a second, fading in and out.", material = o.symbol or "gen_alice_chevrons", life = 0.9, rate = 4,
      loop = "Infinite", camera = 40,
      spawn = { L.pos(0, 0, 30), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 55.0);",
        "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 110.0));" },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(30.0, 42.0, %s) * %s };"):format(A, L.S), L.color(hue(L, o.col, k * 3.0, RISE)) } }),
    sprite(L, { name = "NE_Flares", comment = "Small flares twinkling on the body, 6 a second.", mat = "gen_alice_flare_03", life = 0.3, count = false, rate = 6, loop = "Infinite",
      size = 50, curve = PULSE, col = o.col, k = k * 3.0, alpha = "1.0", z = 100, sphere = 50 }),
  }
  -- batch112 (巡檢裁決): no dark disc under a buff by default (it read as a dark plate on the river); the breathing glow
  -- stays. o.dark_disc = true keeps it.
  if not o.dark_disc then table.remove(e, 1) end -- NE_Dark
  if o.v76 then for _, x in ipairs(K.v76_status(L, o.v76, o)) do e[#e + 1] = x end end
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint or { 1.0, 1.0, 1.0 }), loop = "Infinite", dur = 1.0, bounds = box(200, 300), emitters = e })
end

-- A blink or dodge where it leaves or lands, after ALICE's NS_Shibako_Dodge (batch 172): a dark disc pressed on the
-- ground, a wide stretched flare burst (600 x 500, 0.2 s), a soft glow, 15 sparks, a puff of smoke and a few small star
-- twinkles lingering. o: col, tint, k, z, dur.
function K.adodge(L, o)
  local z, k = o.z or 90, o.k or 1.0
  local e = {
    L.ground({ name = "NE_Dark", comment = "Dark disc 240 cm on the ground, 85 % fading.", material = "gen_alice_dark", life = 0.5, count = 1, from = 200, to = 260, z = 3,
      color = c(SHADOW, 1.0, "0.85 * " .. L.FADE) }),
    L.emitter({ name = "NE_Burst", comment = "Wide flare burst 600 x 500 cm, 0.2 s.", material = "gen_alice_flare_02", life = 0.2, count = 1, dur = 1.0, camera = 40,
      spawn = { L.pos(0, 0, z), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(600.0, 500.0) * %s * %s };"):format(GROW_SHRINK, L.S), L.color(hue(L, o.col, k * 2.5, L.FADE)) } }),
    sprite(L, { name = "NE_Glow", comment = "Soft glow 200 cm, 0.35 s.", mat = "gen_alice_glow", life = 0.35, size = 200, curve = "lerp(0.8, 1.2, " .. A .. ")", col = o.col, k = k * 1.5, z = z }),
    L.sparks({ name = "NE_Sparks", comment = "15 sparks flung.", count = 15, z = z, radius = 20, speed = { 200, 500 }, drag = 3.0, life = { 0.25, 0.45 }, size = { 5, 30 },
      material = "gen_alice_spark", color = hue(L, o.col, k * 3.0, L.FADE), camera = 40 }),
    L.emitter({ name = "NE_Smoke", comment = "A puff of smoke, 0.6 s.", material = "gen_proc_earth_ash", life = 0.6, count = 3, dur = 1.0, camera = 20,
      spawn = { L.pos(0, 0, z - 30), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 30.0);",
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 150.0, %s) * %s };"):format(A, L.S), L.color(hue(L, o.col, k * 0.6, "0.7 * " .. L.FADE)) } }),
    L.sparks({ name = "NE_Twinkles", comment = "4 star twinkles lingering.", count = 4, z = z, radius = 60, speed = { 10, 40 }, drag = 1.0, life = { 0.4, 0.7 }, size = { 30, 30 },
      material = "gen_alice_star4", color = hue(L, o.col, k * 3.0, PULSE), camera = 45 }),
  }
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint or { 1.0, 1.0, 1.0 }), dur = o.dur or 0.8, bounds = box(400, 350), emitters = e })
end

-- Something called in, after ALICE's NS_Lea_Drone_Spawn and NS_Mob_Appear (batch 173): a dark disc and a glow pressed on
-- the ground, a column of light standing where it appears (ALICE's cylinder mesh, here a tall soft round sprite
-- shrinking in width), a short bright glow (180 cm, 0.2 s), star twinkles rising up the column and a burst of sparks.
-- o: col, tint, k, h (column height, cm), dur.
function K.asummon(L, o)
  local k, h = o.k or 1.0, o.h or 360
  local e = {
    L.ground({ name = "NE_Dark", comment = "Dark disc 240 cm on the ground, 85 % fading.", material = "gen_alice_dark", life = 0.8, count = 1, from = 220, to = 260, z = 3,
      color = c(SHADOW, 1.0, "0.85 * " .. L.FADE) }),
    L.ground({ name = "NE_Glow", comment = "Glow 200 cm on the ground.", material = "gen_alice_glow", life = 0.7, count = 1, from = 160, to = 220, z = 4,
      color = hue(L, o.col, k * 1.5, L.FADE) }),
    L.emitter({ name = "NE_Column", comment = ("Column of light %d cm tall, narrowing as it fades, 0.75 s."):format(h), material = "gen_alice_round", life = 0.75, count = 1, dur = 1.0, camera = 30,
      spawn = { L.pos(0, 0, h / 2) },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(lerp(150.0, 40.0, %s), %s * lerp(0.6, 1.1, saturate(%s / 0.3))) * %s };"):format(A, L.num(h), A, L.S),
        L.color(hue(L, o.col, k * 1.6, L.FADE)) } }),
    sprite(L, { name = "NE_Light", comment = "Bright glow 180 cm, 0.2 s.", mat = "gen_alice_glow", life = 0.2, size = 180, curve = GROW_SHRINK, col = o.col, k = k * 3.0, z = 100 }),
    L.emitter({ name = "NE_Stars", comment = "Star twinkles rising up the column, 15 a second for 0.6 s and 6 at once.", material = "gen_alice_star4", life = { 0.4, 0.7 }, rate = 15, dur = 0.6,
      camera = 40, spawn = { L.pos(0, 0, 30), "ShapeLocation(ShapePrimitive = Cylinder, ApplyToParticlePosition = Apply, CylinderHeight = 200.0, CylinderRadius = 50.0);",
        "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));" },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 34.0 * %s * %s };"):format(PULSE, L.S), L.color(hue(L, o.col, k * 3.0, "1.0")) } }),
    L.sparks({ name = "NE_Sparks", comment = "16 sparks flung up and out.", count = 16, z = 60, radius = 30, speed = { 150, 400 }, up = 250, drag = 2.5, life = { 0.3, 0.6 }, size = { 5, 28 },
      material = "gen_alice_spark", color = hue(L, o.col, k * 3.0, L.FADE), camera = 30 }),
  }
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint or { 1.0, 1.0, 1.0 }), dur = o.dur or 1.0, bounds = box(300, h + 200), emitters = e })
end

-- A cast on the caster, after ALICE's NS_Shibako_CastSpell: a bright light (250 cm, 0.5 s), a wide flare (300 cm,
-- 0.25 s), 20 sparks thrown up, a puff of smoke and a faint wide light lingering. o: col, tint, k, z.
function K.acast(L, o)
  local z = o.z or 100
  local e = {
    sprite(L, { name = "NE_Light", comment = "Bright light 250 cm, 0.5 s.", mat = "gen_alice_glow", life = 0.5, size = 250, curve = "lerp(0.8, 1.1, " .. A .. ")",
      col = o.col, k = (o.k or 1.0) * 2.5, z = z }),
    sprite(L, { name = "NE_Flare", comment = "Wide flare 300 cm, 0.25 s.", mat = "gen_alice_flare_02", life = 0.25, size = 300, curve = GROW_SHRINK,
      col = o.col, k = (o.k or 1.0) * 3.0, z = z, spin = true }),
    L.sparks({ name = "NE_Sparks", comment = "20 sparks thrown up and out.", count = 20, z = z - 40, radius = 20, speed = { 120, 320 }, up = 260, drag = 2.5,
      life = { 0.3, 0.6 }, size = { 5, 30 }, material = "gen_alice_spark", color = hue(L, o.col, (o.k or 1.0) * 2.0, L.FADE), camera = 40 }),
    L.emitter({ name = "NE_Smoke", comment = "A puff of smoke 120 cm, 0.6 s.", material = "gen_proc_earth_ash", life = 0.6, count = 2, dur = 1.0, camera = 30,
      spawn = { L.pos(0, 0, z - 20), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 140.0, %s) * %s };"):format(A, L.S), L.color(o.col and c(pale(o.col), 1.0, "0.7 * " .. L.FADE) or L.tint(1.0, "0.7 * " .. L.FADE)) } }), -- batch118: pale, not col x 0.5
    sprite(L, { name = "NE_Linger", comment = "Faint wide light 300 cm lingering, 0.45 s.", mat = "gen_alice_glow", life = 0.45, at = 0.1, size = 300, col = o.col,
      k = (o.k or 1.0) * 0.6, z = z }),
  }
  if o.v76 then for _, x in ipairs(K.v76_burst(L, o.v76, 250, o.col, z)) do e[#e + 1] = x end end
  return L.system({ name = o.name, comment = o.comment, props = tint(o.tint or { 1.0, 1.0, 1.0 }), dur = o.dur or 1.0, bounds = box(320, 420), emitters = e })
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Method 7.6 (精緻度, 2026-11-17 patrol: lift the 13 heroes drawn only with K.burst / K.status / K.flight). Opt-in: a
-- call passes o.v76 = V (the hero's own look) and gets the 7.6 layers on top of its old ones; without it nothing
-- changes (items and the other heroes on this kit stay as they were). V:
--   ground  multiply colour of the floor under it (gen_dark_flat, below 1: scorch brown, frost blue, ...)
--   ground_mat  the floor layer's material instead of the untextured gen_dark_flat (e.g. gen_dark_quake, burnt cracks;
--           acceptance batch105: 元親 R, 武藏 Q read as untextured dark discs); no_ground: a status draws no floor layer
--   burn_mat  (scorch) the glowing cracks' material, with the same cracks multiplied dark under them; burn_col their colour
--   ember   material of the lingering motes (default gen_alice_spark), ember_col (default the call's col), ember_k
--   smoke   (unused since batch118: an ult's slow smoke is a pale wash of the call's col, 7.6 rule 8)
--   light   false: no dynamic light (a hit that lands many times a second)
-- per call: V.ult (an ult or a signature skill: smoke, the air shaken, a far set of motes, a bigger peak), V.rays (cm).
-- Build one per call with K.v(V, { ult = true, rays = 420 }).
local F_ = nil
local function forms() F_ = F_ or require("fx_gen.forms") return F_ end
function K.v(base, more)
  local t = {}
  for k, v in pairs(base) do t[k] = v end
  for k, v in pairs(more or {}) do t[k] = v end
  return t
end
local function unit(col)
  local m = math.max(col[1], col[2], col[3], 0.001)
  return { col[1] / m, col[2] / m, col[3] / m }
end
-- The glowing cracks' colour (V.burn_col times 0.45). Without burn_mat: the old hold-and-fade. With it (batch108: a
-- long linear fade left 元親's cracks half see-through, orange over the cyan river mixed to peach; batch111, acceptance
-- batch108/109 輕: still pale peach-white as they faded, and yellowish, not glowing red-hot): they cool instead of
-- fading, opaque, dimming to a dark red (green drops faster than red) from 30 % of their life, and only the last ~0.1 s
-- fades out.
local function burn_color(V)
  local col = V.burn_col or V.cinder or { 2.2, 0.8, 0.2 }
  if not V.burn_mat then return c(col, 0.45, forms().HOLD .. " * (1.0 - Particles.NormalizedAge)") end
  -- batch111 b3 (self-check: a dark red half see-through on the cyan river still read grey-pink): it cools opaque to a
  -- near-black red (0.12) by 90 % of its life, and only then fades, over the dark lines under it (NE_VBurnShade).
  -- batch113 (acceptance batch112b 輕: 964 still a little grey-violet on the river: the last dark red, half faded, over the
  -- dark teal): it cools further, to 0.05, and fades faster (the last 5 %).
  local cool = "lerp(1.0, 0.05, saturate((Particles.NormalizedAge - 0.3) / 0.6))"
  local function n(v) return ("%.4g"):format(v * 0.45) end
  return ("float4(%s * %s, %s * %s * %s, %s * %s * %s, saturate(20.0 * (1.0 - Particles.NormalizedAge)))"):format(
    n(col[1]), cool, n(col[2]), cool, cool, n(col[3]), cool, cool)
end
K.burn_color = burn_color
-- The hot core inside the glowing cracks (batch112, acceptance batch111 輕: 元親's deep red at 955-960 had no glow in
-- the middle): the same cracks with only their centre lines (V.burn_core's higher Black), orange-yellow cooling to a
-- red-orange more slowly than the rim, so the cracks read hot inside red; gone at 93 % of the life, before the rim fades.
local function burn_core_color()
  local hk = "lerp(1.0, 0.35, saturate((Particles.NormalizedAge - 0.3) / 0.6))"
  -- batch112b (acceptance batch112 中: at 930-945 the yellow-white core (1.8, 1.44, 0.36) pushed the fresh cracks to pale
  -- cream): a bright orange (G 0.6, B 0.1), and it only fades in once the rim has turned red (50-62 % of the life; b112 h8 at 35-50 % already
  -- read yellow-orange at 945).
  return ("float4(1.8 * %s, 0.6 * %s * %s, 0.1 * %s * %s * %s, saturate((Particles.NormalizedAge - 0.5) / 0.12) * saturate(14.0 * (0.93 - Particles.NormalizedAge)))"):format(hk, hk, hk, hk, hk, hk)
end

-- Motes lingering and wandering (curl noise) after the burst, near dense and small, far sparse and 3-4 x bigger
-- (7.6 secondary elements). o: name, n, r (spawn radius), size {a, b}, up, life {a, b}, mat, col, k, loop (rate), z.
local function embers(L, o)
  local F = forms()
  local spawn = { L.pos(0, 0, o.z or 60),
    ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(o.r or 40)),
    ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));")
      :format(L.num((o.speed or { 40, 160 })[1]), L.num((o.speed or { 40, 160 })[2])),
    ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 90)),
    "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" }
  local s = o.size or { 5, 18 }
  return L.emitter({ name = o.name, comment = o.comment, material = o.mat or "gen_alice_glow", life = o.life or { 0.8, 1.4 }, count = (not o.loop) and o.n or nil,
    rate = o.loop and o.n or nil, loop = o.loop and "Infinite" or nil, at = o.at, dur = 1.0, camera = o.camera or 30, world = o.world, spawn = spawn,
    update = { "Drag(UseLinearDrag = true, Drag = 1.8, IgnoreMass = true);", F.noise(o.noise or 160, 3), SOLVE,
      "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * lerp(-220.0, 220.0, frac(Particles.MaterialRandom * 7.3)) };",
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, pow(frac(Particles.MaterialRandom * 5.1), 2.0)) * (1.0 - 0.5 * Particles.NormalizedAge) * %s };")
        :format(L.num(s[1]), L.num(s[2]), L.S),
      L.color(c(o.col, o.k or 1.6, "saturate(Particles.Age / 0.05) * (1.0 - Particles.NormalizedAge)")) } })
end
K.embers = embers
-- The 7.6 layers for a one-shot burst. size: the old flash or star (cm); col: the call's colour.
local function v76_burst(L, V, size, col, z)
  local F = forms()
  local ult = V.ult
  local rays = V.rays or math.max(size * 1.5, 180) * (ult and 1.3 or 1.0)
  -- V.ray_col: the rays (and the light) in an accent when the hero's own colour is near white (acceptance-k76-k2 中 1)
  local rc = V.ray_col or col
  local hot = { 0.55 + rc[1] * 0.25, 0.55 + rc[2] * 0.25, 0.55 + rc[3] * 0.25 }
  -- the core: 20 % of the rays; 12 % on an ult (acceptance-k76-k2 輕 1: 元親 R's core read head-sized)
  local cf = V.core or (ult and 0.12 or 0.2)
  -- k1 self-check (元親 R read as a 9 m brown blob): body-sized, capped; a hit lighter than an ult
  local ground = V.ground_size or math.min(rays * (ult and 0.8 or 0.7), ult and 380 or 220)
  local e = {
    -- core: white-hot, 20 % of the rays, 2 frames
    F.shape({ name = "NE_VCore", comment = ("White-hot core %d cm, 2 frames (7.6 peak, redesign 2026-11-17)."):format(math.floor(rays * cf)), material = "gen_shape_glow", z = z, camera = 50, life = 0.066, count = 1,
      from = rays * cf, to = rays * cf * 0.8, sort = 3, color = c(hot, 1.6, "1.0") }),
    -- rays in the hero's colour, gone in 3 frames
    F.flare({ name = "NE_VRays", comment = ("Rays %d cm in the hero's colour, back within 3 frames (7.6 peak)."):format(math.floor(rays)), z = z, size = rays, color = rc, k = V.ray_k or 1.0 }),
    -- the floor pressed under it, held then fading (ground)
    F.dark({ name = "NE_VGround", comment = ("Floor multiplied %d cm under it, held, gone by %.1f s (7.6 ground)."):format(math.floor(ground), ult and 1.2 or 0.8), material = V.ground_mat or "gen_dark_flat",
      rgb = V.ground or { 0.55, 0.5, 0.5 }, alpha = V.scorch and (V.scorch_alpha or 0.85) or (ult and 0.8 or 0.55), from = ground * (V.scorch and 0.6 or 0.85), to = ground * (V.scorch and 0.65 or 1.0), ease = "out",
      life = V.ground_life or (V.scorch and 1.6 or (ult and 1.2 or 0.8)) }),
    -- motes lingering near it (residual)
    embers(L, { name = "NE_VEmbers", comment = "Motes lingering and wandering near it (7.6 residual, near and dense).", n = ult and 18 or 10, r = 40, size = { 4, 14 },
      speed = { 40, 160 }, up = 80, mat = V.ember, col = V.ember_col or col, k = V.ember_k or 1.6, z = z * 0.6 }),
  }
  -- batch119 (acceptance-b118): V.no_ground drops the untextured floor press (香宗我部 R read it as a dark disc).
  if V.no_ground then table.remove(e, 3) end -- NE_VGround
  if V.light ~= false then
    e[#e + 1] = F.light({ name = "NE_VLight", comment = "Short light in the hero's colour, low so the foes are lit, 0.2 s (7.6 light).", z = 60, radius = rays * 1.6,
      life = 0.2, color = unit(rc), k = ult and 3.0 or 2.0 })
  end
  if V.scorch then
    -- (acceptance-k76-k2 輕 2: 元親 R's floor read as a soft dirty shadow, 6-20 % darker) a burn with a broken edge: a
    -- deep centre and patches scattered round it, held, and dark-orange cinders glowing along that edge
    local F2 = forms()
    e[#e + 1] = F2.shape({ name = "NE_VScorchPatches", comment = ("9 scorch patches %d cm round the centre: the burn's broken edge, held 1.4 s (7.6 ground; k4: smaller and tighter, k3 read as shadows to one side)."):format(math.floor(ground * 0.3)),
      material = V.ground_mat or "gen_dark_flat", face = "ground", z = 2, life = V.ground_life or 1.4, count = 9, from = ground * 0.28, to = ground * 0.32, rot = "random", sort = -1,
      spawn = { ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(ground * 0.3)) },
      color = L.rgb(V.ground[1], V.ground[2], V.ground[3], ("%s * %s"):format(L.num(V.scorch_alpha or 0.85), F2.HOLD)) })
    -- V.burn_mat (batch107, acceptance batch106 輕: 元親's glowing cracks went near white on a bright floor, nothing dark
    -- under them): the glowing cracks in that material, and the same cracks multiplied dark under them (V.ground_mat's
    -- colour) at the same size and turn (hashed from where it lands, so both emitters agree), in V.burn_col.
    local burn_rot = V.burn_mat and "hlsl { frac(sin(dot(Engine.Owner.Position.xy, float2(12.9898, 78.233))) * 43758.5453) * 360.0 }" or "Particles.MaterialRandom * 360.0"
    if V.burn_mat then
      -- batch111 b2: it outlives the glow by half (2.1 s against 1.4 s), so the glow fades out over dark lines, not over
      -- the bare floor (dark red half see-through on the cyan river read grey), and what is left reads as cooled scorch.
      e[#e + 1] = L.ground({ name = "NE_VBurnShade", comment = "The glowing cracks' own lines multiplied dark under them, outliving the glow by half (batch107: orange reads on a bright floor).", material = V.ground_mat,
        life = (V.ground_life or 1.4) * 1.5, count = 1, from = ground * 0.75, to = ground * 0.8, z = 3, rot = burn_rot,
        -- batch112 (962 still read grey-violet): it stays near opaque (1 - 0.3 age) while the glow fades over it.
        color = L.rgb(V.ground[1] * 0.6, V.ground[2] * 0.6, V.ground[3] * 0.6, F2.HOLD .. " * (1.0 - 0.3 * Particles.NormalizedAge)") })
    end
    e[#e + 1] = L.ground({ name = "NE_VBurnCracks", comment = "Cracks glowing dark orange in the burn, fading over 1.4 s (k4: the burn reads as burnt, not a hole).", material = V.burn_mat or "gen_crack",
      life = V.ground_life or 1.4, count = 1, from = ground * 0.75, to = ground * 0.8, z = 4, rot = burn_rot, color = burn_color(V) })
    if V.burn_core then
      e[#e + 1] = L.ground({ name = "NE_VBurnCore", comment = "The cracks' centre lines glowing orange-yellow inside the red, cooling slower than the rim (batch112).", material = V.burn_core,
        life = V.ground_life or 1.4, count = 1, from = ground * 0.75, to = ground * 0.8, z = 5, rot = burn_rot, color = burn_core_color() })
    end
    e[#e + 1] = embers(L, { name = "NE_VCinders", comment = "Dark-orange cinders glowing on the burn's edge, 1.2-1.8 s (7.6 residual on the ground; k4: more, bigger).", n = 26, r = ground * 0.4, size = { 8, 22 },
      speed = { 5, 25 }, up = 15, mat = "gen_alice_glow", col = V.cinder or { 2.2, 0.8, 0.2 }, k = 1.4, z = 6, life = { 1.2, 1.8 }, noise = 40 })
  end
  if ult then
    e[#e + 1] = embers(L, { name = "NE_VEmbersFar", comment = "Far, sparse, 3-4 x bigger motes (7.6 near dense / far sparse).", n = 6, r = rays * 0.3, size = { 12, 30 },
      speed = { 160, 360 }, up = 120, mat = V.ember, col = V.ember_col or col, k = (V.ember_k or 1.6) * 0.8, z = z * 0.6, life = { 1.0, 1.6 } })
    e[#e + 1] = L.emitter({ name = "NE_VSmoke", comment = "Slow smoke rising and wandering, 7 puffs up to 180 cm (the flipbook's 128 px frame), 1.6 s (7.6 residual, flipbook and curl noise).", material = "gen_proc_earth_ash", life = { 1.2, 1.7 }, count = 7,
      dur = 1.0, sort = -1, camera = 10,
      spawn = { L.pos(0, 0, 50), ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(rays * 0.25)),
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };", "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 45.0));" },
      update = { forms().noise(60, 2), SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(math.min(rays * 0.35, 110)), L.num(math.min(rays * 0.6, 180)), L.S),
        L.color(c(pale(col), 1.0, "0.75 * " .. PULSE)) } }) -- batch118: pale, V.smoke (a dark tone) no longer used
    e[#e + 1] = forms().shape({ name = "NE_VHeat", comment = "The air shaken round it (inner masked), 0.25 s (7.6 distortion).", material = "gen_distort_ring", z = 40, life = 0.25, count = 1,
      from = math.min(rays * 0.8, 330), to = math.min(rays * 1.7, 700), ease = "out", camera = 20, color = "float4(1.0, 1.0, 1.0, " .. PULSE .. ")" })
  end
  return e
end
K.v76_burst = v76_burst

-- The 7.6 layers for a status (loops): a peak when it lands (once: core and rays; no light, a status is the hot path),
-- the floor under the unit pressed a little (looping), and motes wandering off it (residual). V.rays: the landing rays (cm).
function K.v76_status(L, V, o)
  local F = forms()
  local col = o.col
  local rays = V.rays or 150
  local hot = { 0.55 + col[1] * 0.25, 0.55 + col[2] * 0.25, 0.55 + col[3] * 0.25 }
  local z = (o.glow and o.glow.z) or 100
  local e = {
    F.shape({ name = "NE_VCore", comment = ("White-hot core %d cm when it lands, 2 frames, once (7.6: a status starts with a peak; redesign 2026-11-17)."):format(math.floor(rays * 0.2)), material = "gen_shape_glow",
      z = z, camera = 50, life = 0.066, count = 1, from = rays * 0.2, to = rays * 0.16, sort = 3, color = c(hot, 1.4, "1.0") }),
    F.flare({ name = "NE_VRays", comment = ("Rays %d cm when it lands, once."):format(math.floor(rays)), z = z, size = rays, color = V.ray_col or col, k = V.ray_k or 0.9 }),
    F.dark({ name = "NE_VGround", comment = "Floor under the unit multiplied lightly, 140 cm, looping (7.6 ground).", material = V.ground_mat or "gen_dark_flat", rgb = V.ground or { 0.6, 0.55, 0.55 },
      alpha = 0.4, from = V.under or 140, to = V.under or 140, life = 0.1, rate = 10, loop = "Infinite", curve = "1.0" }),
    embers(L, { name = "NE_VEmbers", comment = "Motes wandering off it, 5 a second (7.6 residual).", n = V.rate or 5, loop = true, r = 45, size = { 4, 16 }, speed = { 10, 50 }, up = 70,
      mat = V.ember, col = V.ember_col or col, k = (V.ember_k or 1.6) * 0.9, z = 60, life = { 0.8, 1.2 } }),
  }
  if V.no_ground then table.remove(e, 3) end -- NE_VGround
  if V.ult then
    -- an ult's form or field: the landing also lights the ground once (0.25 s, not looping) and shakes the air
    e[#e + 1] = F.light({ name = "NE_VLight", comment = "Short light when it lands, once, 0.25 s (7.6 light; never looping).", z = 60, radius = rays * 1.8, life = 0.25,
      color = unit(col), k = 3.0 })
    e[#e + 1] = F.shape({ name = "NE_VHeat", comment = "The air shaken round it when it lands (inner masked), once, 0.25 s (7.6 distortion).", material = "gen_distort_ring", z = 40, life = 0.25,
      count = 1, from = math.min(rays * 0.8, 330), to = math.min(rays * 1.7, 700), ease = "out", camera = 20, color = "float4(1.0, 1.0, 1.0, " .. PULSE .. ")" })
    e[#e + 1] = embers(L, { name = "NE_VEmbersFar", comment = "Far, sparse, 3-4 x bigger motes, 2 a second (7.6 near dense / far sparse).", n = 2, loop = true, r = 120, size = { 12, 30 },
      speed = { 20, 80 }, up = 90, mat = V.ember, col = V.ember_col or col, k = (V.ember_k or 1.6) * 0.7, z = 60, life = { 1.0, 1.5 } })
  end
  return e
end

-- The 7.6 layers for a flight (loops): rays turning round the head
-- (texture instead of one soft glow) and motes shed into the world, wandering (residual).
function K.v76_flight(L, V, o)
  local F = forms()
  local z = o.z or 110
  local head = type(o.head) == "table" and o.head.size or o.head or 60
  return {
    -- k4 (batch74 self-check: 宗麟's heads read as black balls in the air) no shadow: an ALICE flight has its own dark
    F.shape({ name = "NE_VRays", comment = ("Rays %d cm turning round the head."):format(math.floor(head * 1.7)), material = "gen_flare_rays", z = z, camera = 40, life = 0.08, rate = 20,
      loop = "Infinite", from = head * 1.5, to = head * 1.8, rot = "random", spin = 60, sort = 2, color = c(o.col, V.ray_k or 0.9, F.PULSE) }),
    embers(L, { name = "NE_VEmbers", comment = "Motes shed into the world behind it, 30 a second, wandering (7.6 residual).", n = 30, loop = true, r = head * 0.3, size = { 3, 13 },
      speed = { 10, 50 }, up = 40, mat = V.ember, col = V.ember_col or o.col, k = V.ember_k or 1.6, z = z, life = { 0.5, 0.9 }, world = true }),
  }
end

return K
