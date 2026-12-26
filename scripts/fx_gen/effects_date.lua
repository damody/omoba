-- B04 伊達政宗, redesigned 2026-11-13 (docs/character_pipeline/vfx-design/date.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: the one-eyed dragon running on fire — fast, wild and showy:
-- fire that licks and climbs, hot white at its heart, on dark scorch. Fire (deep orange to white-hot) is the body of
-- every effect; gold only for his signature, the crescent of his helmet (a thin gold gen_shape_arc) cut through the
-- big moments; grey-white powder smoke for the matchlock. Flames are his own dragon tongues (gen_date_fire, r13 2026-11-16; before, the shared gen_fire), kept
-- within the resolution budget; rings, the crescent, stars and streaks are procedural (M_OmFxShape).
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = require("fx_gen.forms")
local L = require("fx_gen.lib")

local function radius(units) return units * 100 / 78 end

local FIRE = { 4.0, 0.9, 0.08 } -- deep orange-red; the shape's Core brightens its heart (r1: 1.1 green read yellow)
local HOT = { 4.0, 2.6, 1.2 } -- white-hot
local CRESCENT = { 1.3, 0.75, 0.08 } -- the gold crescent (r4: more saturated; r8: 4.0 x 2.6-3.0 tone-mapped to off-white; r11: 1.6 / 1.0 x 1.4 still cream; helmet gold near 1)
local SCORCH = { 0.05, 0.02, 0.01 }
-- A crescent's dark twin: the same shape, alpha-blended near black, 10 % bigger, drawn under the gold one (r10 review:
-- the gold alone read pale yellow on the bright floor). M_OmFxShape is alpha-blended (gen_shape_dark is the same
-- parent), so the crescent material in a near-black colour darkens the floor in the crescent's shape.
local function dark_twin(o)
  local c = { 0.02, 0.008, 0.004 }
  return F.shape({ name = o.name .. "Dark", comment = "Dark twin of " .. o.name .. ", 10 % bigger, under it.", material = "gen_shape_crescent_thick", face = o.face, z = (o.z or 0) - 1,
    camera = o.camera, world = o.world, life = o.life, at = o.at, from = o.from * 1.1, to = o.to * 1.1, ease = o.ease, rot = o.rot, sort = -1,
    color = ("float4(%s, %s, %s, %s * %s)"):format(c[1], c[2], c[3], o.alpha or "0.7", F.FADE) })
end

-- 7.6 第 8 條 (2026-11-18, weapon-shrink re-record): every channel ≤ 1.8; a brighter colour is scaled down as a whole,
-- keeping its hue.
local function rgb(c, a, k)
  k = (k or 1.0) * 0.6
  local r, g, b = c[1] * k, c[2] * k, c[3] * k
  local m = math.max(r, g, b)
  if m > 1.8 then r, g, b = r * 1.8 / m, g * 1.8 / m, b * 1.8 / m end
  local function n(v) return (math.floor(v * 1000 + 0.5) / 1000) end
  return ("float4(%s, %s, %s, %s)"):format(n(r), n(g), n(b), a)
end
local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
local function sphere(r) return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r)) end
local function disc(r) return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r)) end
local function ring(r) return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r)) end

-- Flames: his own dragon-tongue flipbook (gen_date_fire, 4 x 4, crossfaded; r13, before: gen_fire), tilted a little, rising and
-- shrinking, in the fire colour (alpha-blended over the sunny floor, so it keeps its orange). Kept within 190 cm, the
-- resolution budget of a 128 px frame. 2026-11-13 r1/r2: procedural tongues (gen_shape_flame) read as candles.
-- o: name, comment, count, rate, at, loop, dur, life, x, z, where (spawn shape line), out {min, max}, up, from, to,
-- k, a, world, interp, drag, camera
local FLAME = { 1.0, 0.05, 0.01 } -- r8 review: 1.6 read as an even yellow-orange cloud; r10: 1.2 / 0.25 still yellow: red near 1 (7.5)
local SPIN_LINE = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
-- r13 (2026-11-16 user review: "too many fires look the same, no repeats"; method 6.7): his own fire, a dragon tongue
-- crawling the floor (gen_date_fire, Grok, 4 x 4: a low red-orange tongue lunging forward, its head rearing like a
-- dragon's snout, dying into embers), in its own colours; a crawling tongue is tilted a little, never spun round.
local TILT_LINE = "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 24.0 };"
local function tongues(o)
  local spawn = { L.pos(o.x or 0, 0, o.z or 40) }
  if o.where then spawn[#spawn + 1] = o.where end
  if o.out then
    spawn[#spawn + 1] = ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(o.out[1]), L.num(o.out[2]))
  end
  spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 150))
  if not o.face then spawn[#spawn + 1] = TILT_LINE end
  -- o.rot: a fixed sprite turn (a velocity-aligned sheet points its top along the flight; the dragon head is drawn
  -- pointing right, so -90 puts the head first).
  if o.rot then spawn[#spawn + 1] = ("float Particles.SpriteRotation = hlsl { %s };"):format(L.num(o.rot)) end
  -- o.mirror: the dragon head is drawn pointing right; a tongue on the screen's left of the centre is mirrored so its
  -- head points away from the centre too (acceptance-date-r18 中 2; r17's quarter turn of a velocity-aligned sheet did
  -- not show). Screen right is world +Y on the MOBA camera; the side is the particle's world offset along it.
  if o.mirror then o.mirror = "Vector2 Particles.UVScale = hlsl { float2(sign(dot(Particles.Position, float3(Engine.Owner.SystemXAxis.y, Engine.Owner.SystemYAxis.y, Engine.Owner.SystemZAxis.y))) + 0.0001, 1.0) };" end
  local k = o.k or 1.0
  -- o.face = "velocity": the tongue laid along its flight (W's tongues riding the ring out, r15: tilted camera-facing
  -- they all reared the same way, up-right, as if the wind blew them).
  return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_date_flame", life = o.life, count = o.count, rate = o.rate, at = o.at, loop = o.loop,
    dur = o.dur, world = o.world, interp = o.interp, camera = o.camera or 20, face = o.face,
    spawn = spawn,
    update = { ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(L.num(o.drag or 1.5)), F.SOLVE,
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from), L.num(o.to), L.S),
      L.color(("float4(%s, %s, %s, %s * %s)"):format(math.min(1.25 * k, 1.65), math.min(1.25 * k, 1.65), math.min(1.25 * k, 1.65), o.a or "0.92", F.FADE)), o.mirror } })
end

return function(E)
  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04w_path` (Q 踏火無痕, as he dashes to the point at 1500; since 2026-11-13 the cue carries the point, User.To).
  -- Strength 4. 2026-11-13 user review: "地板要有一排火飛過去" — a row of fire runs along the floor from where he sets off
  -- to where he lands, catching one after another in 0.35 s (faster than he moves: the fire flies ahead), burning
  -- 0.9 s and dying back; a scorched line under it and embers off it. Where he sets off: the gold crescent cut on the
  -- floor and a white-hot flash. (r1-r4 spawned the fire on him: the runtime moves his root in a few frames, so the
  -- fire all stood at the end.)
  E.b04w_dash = function(_)
    -- r15 (acceptance-date-r14 嚴 1: 22 tongues of 130 cm over 0.6-0.8 s, the 16-frame flipbook crossfading fast, read as
    -- a blurred orange band): 15 apart, living 1.0-1.2 s so the flipbook turns slowly, 110 cm.
    local N = 15
    local t = ("(float(Particles.UniqueID) / %d.0)"):format(N - 1)
    local along = "Engine.Owner.Position + (User.To - Engine.Owner.Position) * %s + float3(sin(Particles.MaterialRandom * 173.0) * 15.0, cos(Particles.MaterialRandom * 241.0) * 15.0, %s) * User.Scale"
    local catch = ("saturate((Particles.Age - %s * 0.35) / 0.06)"):format(t)
    return L.system({
      name = "NS_gen_b04w_dash",
      comment = "B04 踏火無痕 (redesign 2026-11-13 / 2026-12-20, zero flipbooks): a row of single-texture procedural dragon flames running along the floor to User.To in 0.35 s and burning 0.9 s, scorched line, embers; gold crescent and flash where he sets off; 1.4 s.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)", "Position To = (400.0, 0.0, 0.0)" },
      dur = 1.6,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        dark_twin({ name = "NE_Crescent", z = 70, camera = 60, world = true, life = 0.4, from = 220, to = 260, ease = "out", rot = -20 }),
        F.shape({ name = "NE_Crescent", comment = "Thick gold crescent 240 cm at the waist where he sets off, facing the camera, in front of the fire, over its dark twin, 0.4 s (r7: the thin one read as a pale line; r10: flat 360 under the fire read as a faint thread).", material = "gen_shape_crescent_thick",
          z = 70, camera = 60, world = true, life = 0.4, from = 220, to = 260, ease = "out", rot = -20, sort = 1, color = rgb(CRESCENT, F.FADE, 1.1) }),
        F.shape({ name = "NE_Flash", comment = "Hot flash 130 cm where he sets off (r11: 300 with the kicked flames read as a fire cloud before the row).", material = "gen_shape_glow", z = 70, camera = 30, world = true, life = 0.1, from = 100,
          to = 130, color = rgb(HOT, F.FADE, 0.8) }),
        L.emitter({ name = "NE_FireRow", comment = "15 single-texture procedural dragon flames 120 cm in a row along the path (T_fx_date_dragon_tongue + M_OmFxProc, zero flipbooks), catching one after another in 0.35 s.", material = "gen_proc_date_flame",
          life = { 1.0, 1.2 }, count = N, dur = 2.0, world = true, camera = 20,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(along:format(t, "12.0")), TILT_LINE,
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 145.0));" },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(125.0, 95.0, Particles.NormalizedAge) * %s * User.Scale };"):format(catch),
            L.color(("float4(1.25, 1.25, 1.25, 0.95 * saturate(2.0 * %s))"):format(F.FADE)) } }),
        L.emitter({ name = "NE_Scorch", comment = "Scorched line: 22 dark discs 90 cm along the path, one under each flame, catching with it, alpha 0.55, 0.75 s (r8/r10: hidden by the fire; r11: 1.3 s at 0.8 stayed as a row of shadows).", material = "gen_shape_dark", life = 0.75, count = 22, dur = 1.6, world = true,
          face = "ground", sort = -1,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(along:format("(float(Particles.UniqueID) / 21.0)", "23.0")) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 90.0 * saturate((Particles.Age - float(Particles.UniqueID) / 21.0 * 0.35) / 0.06) * User.Scale };"),
            L.color(rgb(SCORCH, "0.55 * " .. F.HOLD, 1 / 0.6)) } }),
        L.emitter({ name = "NE_Embers", comment = "30 round orange embers off the row of fire (review 2026-11-15: white velocity streaks read as rain).", material = "gen_shape_glow", life = { 0.4, 0.7 }, count = 30, dur = 1.6, world = true,
          camera = 20,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(along:format("Particles.MaterialRandom", "50.0")),
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.noise(150, 3), F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(12.0, 12.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb({ 4.0, 1.4, 0.2 }, F.FADE)) } }),
        tongues({ name = "NE_Kick", comment = "4 flame tongues 75 cm kicked up where he sets off, the size of the row's (r11: 9 of 150 cm made a cloud).", count = 4, life = { 0.35, 0.5 }, dur = 1.4, world = true, z = 40, where = sphere(30),
          up = 260, from = 75, to = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04w_fire` (the homing flame each enemy near the dash path is locked by; loops while it flies, faces its
  -- motion). Strength 3: a little fire dragon. A white-hot head, the gold crescent fang spinning at it, flame tongues
  -- and embers trailing in the world.
  E.b04w_flame = function(_)
    return L.system({
      name = "NS_gen_b04w_flame",
      comment = "B04 homing flame (redesign 2026-11-13 / 2026-12-20, zero flipbooks): white-hot head, gold crescent fang spinning, procedural dragon flame tongues and embers trailing in the world; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-600.0, -600.0, -50.0, 600.0, 600.0, 320.0)",
      emitters = {
        F.shape({ name = "NE_Head", comment = "Head glow 65 cm at 60 cm (r8: 170 covered his face; r10: at 90 on his face; r11: 110 still a cloud on him as it set off).", material = "gen_shape_glow", life = 0.08, rate = 30, loop = "Infinite", z = 60, camera = 30, from = 65, to = 60,
          color = rgb(FIRE, "1.0", 0.8) }),
        F.shape({ name = "NE_Core", comment = "White-hot core 55 cm.", material = "gen_shape_glow", life = 0.06, rate = 25, loop = "Infinite", z = 60, camera = 35, from = 60, to = 50,
          color = rgb(HOT, "1.0") }),
        F.shape({ name = "NE_Fang", comment = "Gold crescent fang 150 cm spinning at the head.", material = "gen_shape_crescent", life = 0.14, rate = 10, loop = "Infinite", z = 60,
          camera = 35, from = 100, to = 100, rot = "random", spin = 260, color = rgb(CRESCENT, F.FADE, 1.2) }),
        tongues({ name = "NE_Tail", comment = "40 flame tongues 70 cm a second left behind, a long tail (r11: 130 cm made a cloud).", rate = 40, loop = "Infinite", life = { 0.3, 0.45 }, world = true, interp = true,
          z = 60, where = sphere(14), up = 80, from = 70, to = 20 }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Embers", comment = "24 embers a second left behind, wandering.", noise = 150, noise_freq = 4, rate = 24, loop = "Infinite", world = true, z = 90, radius = 15, speed = { 40, 160 }, up = 90,
          drag = 2.0, life = { 0.3, 0.5 }, size = { 11, 11 }, color = rgb({ 4.0, 1.4, 0.2 }, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04w_fire_hit` / `b04e_impact` (the homing flame and the blaze landing on a foe). Strength 2: a scorch-dark core,
  -- flame tongues bursting out round the body, a hot flash and embers; 0.45 s. (Before 2026-11-13 the ALICE hit type
  -- of effects.lua, batch 175.)
  E.b04w_fire_hit = function(_)
    return L.system({
      name = "NS_gen_b04w_fire_hit",
      comment = "B04 fire hit (redesign 2026-11-13 / 2026-12-20, zero flipbooks): scorch-dark core, procedural dragon flame tongues bursting round the body, hot flash, procedural wisp, embers; 0.45 s.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        F.dark({ name = "NE_Core", comment = "Scorch-dark core 90 cm on the body (r12: 160 at 100 dyed his head black).", face = "camera", z = 70, camera = 40, from = 80, to = 100, life = 0.2, alpha = 0.75, rgb = SCORCH }),
        tongues({ name = "NE_Burst", comment = "5 flame tongues 65 cm bursting out sideways round the body (r12: 7 of 120 cm rising 220 gathered into a 2 m cloud over his head).", count = 5, life = { 0.2, 0.3 }, dur = 0.7, z = 70, where = sphere(25), out = { 200, 350 },
          up = 70, from = 65, to = 25, drag = 3.0, camera = 45 }),
        F.shape({ name = "NE_Flash", comment = "Orange flash 90 -> 130 cm, 0.08 s (review 2026-11-15: a white 200 cm star hid the fire).", material = "gen_shape_glow", z = 70, camera = 50, life = 0.08, from = 80, to = 110,
          color = rgb(FIRE, ("%s * %s"):format(F.FADE, F.peak(0.02, 0.5, 0.02))) }),
        F.light({ name = "NE_Light", comment = "7.6: fire-orange hit light 300 cm, 0.15 s.", z = 80, radius = 300, life = 0.15, color = { 1.0, 0.32, 0.04 }, k = 0.6 }),
        L.emitter({ name = "NE_Smoke", comment = "7.6 after: 2 single-texture procedural scorch-dark wisps 75 -> 130 cm, 0.42 s, wandering (zero flipbooks).", material = "gen_proc_date_wisp", life = { 0.36, 0.48 }, count = 2, at = 0.05, dur = 0.7, sort = -1, camera = 20,
          spawn = { L.pos(0, 0, 80), sphere(20), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 65.0));", SPIN },
          update = { F.noise(120, 3), F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(75.0, 130.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.14, 0.08, 0.06, 0.65 * " .. F.PULSE .. ")") } }),
        F.fling({ material = "gen_shape_glow", tumble = 1, noise = 150, name = "NE_Embers", comment = "12 embers, wandering.", count = 12, z = 70, radius = 15, speed = { 250, 600 }, up = 200, drag = 3.0, life = { 0.25, 0.45 }, size = { 13, 13 },
          color = rgb({ 4.0, 1.4, 0.2 }, F.FADE), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04e_blast` (W 火焰強襲, at the target point: a great blaze stuns every enemy within 500). Strength 5, his big
  -- picture. 0 s: the gold crescent cut across the centre and a white-hot flash; the floor scorched; a fire shock ring
  -- racing to the real 500 edge in 0.3 s with a wall of flame tongues riding it; flame tongues erupting all over the
  -- area; a tall pillar of fire at the centre; embers thrown high; the edge ring held 0.6 s (the stunned zone); smoke
  -- rising after; 1.4 s.
  E.b04e_blaze = function(_)
    local r = radius(500) -- 641 hero-cm
    local edge = r * 2
    return L.system({
      name = "NS_gen_b04e_blaze",
      comment = "B04 火焰強襲 (redesign 2026-11-13 / 2026-12-20, zero flipbooks): gold crescent cut, flash, scorched floor, fire ring and procedural dragon-flame wall to the 500 edge, eruptions, centre pillar, embers, held edge, procedural wisps; 1.4 s.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
      dur = 1.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-r - 150, -r - 150, r + 150, r + 150),
      emitters = {
        F.debug_range(500),
        -- r15 (acceptance-date-r14 中 4: the floor darkened 2-7 %, method 6.6 asks 35 %): 95 %, and the floor glow over it
        -- at half, so the scorch is not washed back out.
        -- r16 (acceptance-date-r16 3: still 3-10 % darker; the soft dark disc fades out long before its edge): two layers,
        -- the second a third smaller so the middle of the area stacks dark, held 1.8 s.
        F.dark({ name = "NE_Scorch", comment = "Scorched floor over the whole area, 95 %, 1.8 s.", z = 22, from = edge * 1.05, to = edge * 1.1, life = 1.8, alpha = 0.95, rgb = SCORCH }),
        F.dark({ name = "NE_Scorch2", comment = "Second scorch layer, two thirds of the area, 95 %, 1.8 s.", z = 23, from = edge * 0.7, to = edge * 0.75, life = 1.8, alpha = 0.95, rgb = SCORCH }),
        F.shape({ name = "NE_Glow", comment = "Fire glow on the floor of the area, in and out over 0.7 s, 30 % (r15: 60 % washed the scorch out).", material = "gen_shape_glow", face = "ground", z = 24, life = 0.7,
          from = edge * 0.7, to = edge * 1.05, color = rgb(FIRE, "0.3 * " .. F.PULSE) }),
        dark_twin({ name = "NE_Crescent", face = "ground", z = 28, life = 0.35, from = 360, to = 420, ease = "out", rot = -30 }),
        F.shape({ name = "NE_Crescent", comment = "Thick gold crescent 400 cm cut flat on the floor at the centre, 0.35 s; the fire comes 0.08 s after (r7: hidden by the fire; r8: 700 facing the camera read as a vertical bar through him).", material = "gen_shape_crescent_thick",
          face = "ground", z = 29, life = 0.35, from = 360, to = 420, ease = "out", rot = -30, sort = 1, color = rgb(CRESCENT, F.FADE, 1.2) }),
        F.dark({ name = "NE_Press", comment = "A dark press 400 cm on the floor the first 0.12 s, before the flash, drawn over the floor glow (r8: 0.06 s at 0.6, r10: facing the camera, never seen).", z = 30, sort = 2, from = 380, to = 420, life = 0.12, alpha = 0.8, rgb = SCORCH }),
        F.shape({ name = "NE_Flash", comment = "White-hot flash 380 cm at 0.08 s, 0.1 s, after the press (r7: no white-hot moment; r8: 560 washed the foe white).", material = "gen_shape_glow", at = 0.08, z = 80, camera = 30, life = 0.07, from = 90, to = 110,
          color = rgb(HOT, F.FADE, 1.3) }),
        -- 7.6 (acceptance-honda-r14 中 1, 巡檢 2026-11-16): no untextured white peak; a small core 2 frames inside rays (F.flare).
        F.flare({ name = "NE_Flare", comment = "Fire-orange rays 450 cm at 0.08 s round a 100 cm white core, 3 frames.", at = 0.08, z = 80, camera = 30, size = 450, color = { 1.6, 0.5, 0.06 } }),
        F.light({ name = "NE_Light", comment = "7.6: fire-orange light 900 cm at 0.08 s, 0.3 s.", at = 0.08, z = 150, radius = 900, life = 0.3, color = { 1.0, 0.32, 0.04 }, k = 0.8 }),
        L.emitter({ name = "NE_Heat", comment = "7.6: a heat shimmer in a ring 350 -> 550 cm round the centre 0.4 s (distort_ring: never on the bodies' middle).", material = "gen_distort_ring", life = 0.4, count = 1, at = 0.1, dur = 1.8, camera = 20,
          spawn = { L.pos(0, 0, 120) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(350.0, 550.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color("float4(1.0, 1.0, 1.0, " .. F.FADE .. ")") } }),
        F.shape({ name = "NE_Wave", comment = "Fire shock ring 150 cm -> the 500 edge in 0.3 s.", material = "gen_shape_ring", face = "ground", z = 25, life = 0.3, from = 150,
          to = edge, ease = "out", rot = "random", color = rgb(FIRE, F.FADE, 0.9) }),
        F.shape({ name = "NE_Edge", comment = "Edge ring held 0.6 s: the stunned zone.", material = "gen_shape_ring", face = "ground", z = 26, life = 0.6, at = 0.15,
          from = edge * 0.96, to = edge, rot = "random", color = rgb(FIRE, "saturate(4.0 * " .. F.FADE .. ") * " .. F.FADE, 0.8) }),
        tongues({ name = "NE_Wall", comment = "22 flame tongues riding the ring out to the edge, each laid along its own way out (r15; r16: turned a quarter so the dragon head, drawn pointing right, leads the way out, acceptance-date-r16 2).", count = 22, at = 0.08, a = "0.75", life = { 0.3, 0.45 }, dur = 1.8, z = 30, where = ring(80),
          out = { 1500, 1900 }, up = 60, mirror = true, from = 120, to = 170, drag = 2.2 }), -- r18: facing the camera, mirrored by side (the quarter turn did not show)
        tongues({ name = "NE_Erupt", comment = "12 flame tongues erupting over the area, low and see-through (review 2026-11-15: they hid both bodies); r18: heads mirrored to point away from the centre.", mirror = true, count = 12, at = 0.1, a = "0.6", life = { 0.5, 0.8 }, dur = 1.8, z = 30, where = disc(r * 0.85),
          up = 300, from = 130, to = 60 }),
        tongues({ name = "NE_Pillar", comment = "5 big flame tongues climbing a 700 cm pillar at the centre (review 2026-11-15: 10 read as a ball).", count = 5, at = 0.08, life = { 0.6, 0.8 }, dur = 1.8, z = 60, where = sphere(25),
          up = 1000, from = 190, to = 120, drag = 1.2, k = 1.1 }),
        F.fling({ material = "gen_shape_glow", tumble = 200, noise = 250, name = "NE_Embers", comment = "28 embers thrown high, wandering (7.6).", count = 28, z = 80, radius = r * 0.5, speed = { 200, 700 }, up = 750, drag = 1.8, life = { 0.5, 0.9 },
          size = { 16, 16 }, color = rgb({ 4.0, 1.4, 0.2 }, F.FADE) }),
        L.emitter({ name = "NE_Smoke", comment = "8 single-texture procedural dark smoke wisps rising after (T_fx_date_flint_wisp + M_OmFxProc, zero flipbooks).", material = "gen_proc_date_wisp", life = { 0.85, 1.15 }, count = 8,
          at = 0.35, dur = 1.8, sort = -1, spawn = { L.pos(0, 0, 120), disc(r * 0.6), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 165.0));", SPIN },
          update = { F.noise(120, 2), F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(130.0, 210.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.18, 0.13, 0.11, 0.6 * " .. F.PULSE .. ")") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04r_swift` (E 炎之迅捷, passive: on him from the moment it is learned; acceptance-date-r14 中 2, method 3: a passive
  -- has a picture). Strength 1, always there: a small dragon tongue of his own fire darting out over the floor at his
  -- feet now and then, laid along its way (his signature, small and see-through).
  E.b04r_swift = function(_)
    return L.system({
      name = "NS_gen_b04r_swift",
      comment = "B04 炎之迅捷 passive (redesign 2026-11-16 / 2026-12-20, zero flipbooks): 1.8 small procedural dragon flames a second darting out at his feet with subtle ankle embers; loops, quiet.",
      props = { "Color Tint = (1.0, 0.32, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 200.0)",
      emitters = {
        tongues({ name = "NE_Dart", comment = "1.8 small procedural dragon tongues a second darting out from his feet, 58 -> 38 cm.", rate = 1.8, loop = "Infinite", dur = 1.0, z = 14, where = ring(32),
          out = { 85, 145 }, up = 24, from = 58, to = 38, life = { 0.38, 0.55 }, a = "0.9", k = 1.2, drag = 2.0, face = "velocity", rot = -90 }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_AnkleEmbers", comment = "3 subtle orange dragon-sparks a second drifting up from his steps.", rate = 3, loop = "Infinite",
          shape = "ring", radius = 34, z = 16, speed = { 12, 35 }, up = 95, drag = 1.5, noise = 70, life = { 0.35, 0.55 }, size = { 9, 11 }, color = rgb({ 4.0, 1.4, 0.2 }, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04t_shot` (R 種子島: each attack fired with the matchlock, at the shooter). Strength 2: it plays on every shot.
  -- A muzzle star and flash ahead of him, a short cone of burning powder grains, a puff of grey-white smoke drifting
  -- forward; 0.6 s (before 2026-11-13 a heavy 1.0 s cloud on every shot).
  E.b04t_shot = function(_)
    return L.system({
      name = "NS_gen_b04t_shot",
      comment = "B04 種子島 shot (redesign 2026-11-18 / 2026-12-20, zero flipbooks; MuzzleFollow 0.1 s): white-hot bullet with a long tail flying to its target (User.To), muzzle star and flash, burning powder, procedural flintlock smoke wisp; 0.6 s.",
      -- r15 (acceptance-date-r14 中 3: the tracer and star left 90 px under a raised barrel): MuzzleAt names where the
      -- muzzle is drawn (155 ahead, 115 up); the front end moves the whole shot so that point sits on his held gun's
      -- far end (AOmUnitActor::GetHeldWeaponTip), and leaves it here when he holds none.
      -- w3 (acceptance batch88 中 1: the first shot fired while the gun was still being raised from the swap; the
      -- star stayed 95 px off as the gun came level): MuzzleFollow keeps it on the tip for 0.1 s.
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2], "Position MuzzleAt = (155.0, 0.0, 115.0)", "float MuzzleFollow = 0.1" },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Bullet", comment = "2026-11-13 user review: the bullet flies to its target with a long tail (0.1 s), from the muzzle (r8: from his face).", x = 155, z = 115, zt = 100, w = 18, head = 45,
          t = 0.12, lag = 0.1, color = rgb(HOT, "1.0", 1.2), head_color = rgb({ 4.0, 3.6, 3.0 }, "1.0") }),
        F.shape({ name = "NE_Flash", comment = "Orange flash 110 cm at the muzzle (r11: 160 white).", material = "gen_shape_glow", x = 155, z = 115, camera = 30, life = 0.07, from = 110, to = 80,
          color = rgb({ 1.2, 0.35, 0.05 }, ("%s * %s"):format(F.FADE, F.peak(0.015, 0.4, 0.015)), 1 / 0.6) }),
        F.shape({ name = "NE_StarV", comment = "Muzzle star, the long arm 130 cm along the barrel (rot 90 lies across), orange-hot.", material = "gen_shape_shard", x = 155, z = 115, camera = 35, life = 0.07, from = 130, to = 80, w = 0.55,
          rot = 90, color = rgb({ 1.2, 0.35, 0.05 }, F.FADE, 1 / 0.6) }), -- r12: (2.0, 0.9, 0.2) read pale gold
        F.shape({ name = "NE_StarH", comment = "Muzzle star, the short upright arm 50 cm (rot 0 stands up), orange near 1 (r8-r11: this was the 130 cm white-hot spike).", material = "gen_shape_shard", x = 155, z = 115, camera = 35, life = 0.07, from = 50, to = 30,
          w = 0.55, rot = 0, color = rgb({ 1.2, 0.35, 0.05 }, F.FADE, 1 / 0.6) }),
        L.emitter({ name = "NE_Cone", comment = "12 grains of burning powder flung forward.", material = "gen_shape_streak", life = { 0.12, 0.22 }, count = 12, dur = 0.6,
          face = "velocity", camera = 30,
          spawn = { L.pos(155, 0, 115),
            "AddVelocity(VelocityMode = InCone, RandomnessMode = SimulationDefaults, ConeAngleMode = Degrees, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 600.0, Maximum = 1300.0), ConeAxis = (1.0, 0.0, 0.0), ConeAngle = 20.0);" },
          update = { "Drag(UseLinearDrag = true, Drag = 4.0, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(7.0, 60.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(HOT, F.FADE)) } }),
        L.emitter({ name = "NE_Smoke", comment = "4 single-texture procedural flintlock smoke wisps drifting forward (zero flipbooks).", material = "gen_proc_date_wisp", life = { 0.45, 0.62 },
          count = 4, dur = 1.0, sort = -1,
          spawn = { L.pos(120, 0, 115), sphere(15), "AddVelocity(VelocityMode = Linear, Velocity = (200.0, 0.0, 40.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", F.noise(80, 3), F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(55.0, 155.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.62, 0.6, 0.57, 0.62 * " .. F.PULSE .. ")") } }),
        -- review 2026-11-15 (7.5: an ult that changes the attack has its own hit): where the ball lands (User.To), when
        -- the tracer's head gets there (0.12 s): an orange flash, a puff of powder smoke, a few sparks; 0.3 s.
        L.emitter({ name = "NE_HitFlash", comment = "Orange flash 110 cm where the ball lands, 0.08 s.", material = "gen_shape_glow", life = 0.08, count = 1, at = 0.12, dur = 1.0,
          world = true, camera = 40, spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + (User.To - Engine.Owner.Position) + float3(0.0, 0.0, 90.0) * User.Scale };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(110.0, 70.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(FIRE, ("%s * %s"):format(F.FADE, F.peak(0.015, 0.4, 0.015)))) } }),
        L.emitter({ name = "NE_HitLight", comment = "7.6: a small fire-orange light 220 cm where the ball lands, 0.1 s (every shot: small and short).", light = true, material = "gen_shape_glow", life = 0.1, count = 1, at = 0.12, dur = 1.0,
          world = true, spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + (User.To - Engine.Owner.Position) + float3(0.0, 0.0, 110.0) * User.Scale };", "float Particles.LightExponent = 2.0;" },
          update = { "float Particles.LightRadius = hlsl { 220.0 * User.Scale };",
            L.color("float4(0.5, 0.16, 0.02, 1.0) * (1.0 - Particles.NormalizedAge) * (1.0 - Particles.NormalizedAge)") } }),
        L.emitter({ name = "NE_HitSmoke", comment = "2 single-texture procedural powder wisps where the ball lands (zero flipbooks).", material = "gen_proc_date_wisp", life = { 0.32, 0.44 }, count = 2, at = 0.12, dur = 1.0,
          world = true, camera = 20, sort = -1, spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + (User.To - Engine.Owner.Position) + float3(0.0, 0.0, 90.0) * User.Scale };", SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(55.0, 118.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.58, 0.55, 0.52, 0.58 * " .. F.PULSE .. ")") } }),
        L.emitter({ name = "NE_HitSparks", comment = "6 orange sparks where the ball lands.", material = "gen_shape_glow", life = { 0.12, 0.2 }, count = 6, at = 0.12, dur = 1.0,
          world = true, camera = 40, spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + (User.To - Engine.Owner.Position) + float3(0.0, 0.0, 90.0) * User.Scale };",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 200.0, Maximum = 450.0));" },
          update = { "Drag(UseLinearDrag = true, Drag = 4.0, IgnoreMass = true);", F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, 10.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(rgb({ 4.0, 1.4, 0.2 }, F.FADE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04t_bullet` (R 種子島: the ball in flight; faces its motion). Strength 1: a white-hot tracer streak with a small
  -- hot head and a few sparks left behind. Before 2026-11-13 the shared NS_gen_bullet.
  E.b04t_bullet = function(_)
    return L.system({
      name = "NS_gen_b04t_bullet",
      comment = "B04 種子島 ball (redesign 2026-11-13 / 2026-12-20, zero flipbooks): small hot head, sparks left behind (the tail is b04t_shot's tracer); loops.",
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 250.0)",
      emitters = {
        -- r7 (2026-11-14 user review: "種子島的特效怎麼是垂直彈道"): the velocity-aligned NE_Tracer is gone. The
        -- projectile root is stepped per server frame, so Engine.Owner.Velocity is zero between steps and the streak
        -- stood along a fixed axis, reading as vertical lines; b04t_shot draws the real tail (F.tracer) to User.To.
        F.shape({ name = "NE_Head", comment = "Hot head 35 cm at the tracer's height (r8: on the floor it read as a second path).", material = "gen_shape_glow", life = 0.05, rate = 30, loop = "Infinite", z = 95, camera = 25, from = 35, to = 30,
          color = rgb(HOT, "1.0") }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Sparks", comment = "15 sparks a second left behind.", rate = 15, loop = "Infinite", world = true, z = 95, radius = 6, speed = { 30, 120 }, drag = 3.0,
          life = { 0.12, 0.22 }, size = { 8, 8 }, color = rgb({ 4.0, 1.4, 0.2 }, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04t_title` (R 種子島, the moment he takes up the matchlock; review 2026-11-15: the ult had no signature picture,
  -- only the gun model appearing). Strength 5: the thick gold crescent of his helmet slashed across him, the match
  -- cord catching — a white-hot flash at the lock and a ring of flame tongues bursting out at the waist, a radial
  -- scorch on the floor, orange sparks running out; 0.7 s.
  E.b04t_awake = function(_)
    return L.system({
      name = "NS_gen_b04t_awake",
      comment = "B04 種子島 start (redesign 2026-11-15 / 2026-12-20, zero flipbooks): thick gold crescent slashed across him, flash at the lock, procedural dragon flame tongues bursting at the feet, scorch, procedural flintlock wisps, sparks; 0.7 s.",
      props = { "Color Tint = (1.0, 0.45, 0.1, 1.0)" },
      dur = 1.4,
      bounds = "box(-400.0, -400.0, -20.0, 400.0, 400.0, 400.0)",
      emitters = {
        -- 7.6 (2026-11-16): the draw (the floor pressed, the cord catching in two blinks) 0-0.1 s, then the burst at 0.1 s
        -- with a peak and a light, and thin powder wisps after (once, not each shot's cloud).
        F.dark({ name = "NE_Press", comment = "The draw: the floor pressed dark 200 cm, 0-0.12 s.", z = 21, from = 180, to = 220, life = 0.12, alpha = 0.7, rgb = SCORCH }),
        F.shape({ name = "NE_Catch", comment = "The draw: the cord catching, a spark 30 cm at the lock blinking twice in 0.1 s.", material = "gen_shape_glow", z = 100, x = 40, camera = 60, life = 0.1, from = 30, to = 30,
          color = rgb(HOT, "step(frac(Particles.NormalizedAge * 2.0), 0.5)", 0.9) }),
        F.dark({ name = "NE_Scorch", comment = "Radial scorch 360 cm on the floor, 0.7 s.", at = 0.1, z = 22, from = 320, to = 380, life = 0.7, alpha = 0.6, rgb = SCORCH }),
        dark_twin({ name = "NE_Crescent", at = 0.1, z = 105, camera = 70, life = 0.35, from = 115, to = 130, ease = "out", rot = 135 }),
        F.shape({ name = "NE_Crescent", comment = "Thick gold crescent 130 cm on his chest, top right to bottom left, in front, over its dark twin, 0.35 s (r8: off-white, behind him; r10: 300, r11: 200 went round him to the knees).", material = "gen_shape_crescent_thick", at = 0.1, z = 105, camera = 75, life = 0.35,
          from = 115, to = 130, ease = "out", rot = 135, sort = 1, color = rgb(CRESCENT, F.FADE, 1.2) }),
        F.shape({ name = "NE_Flash", comment = "Hot flash 110 cm at the waist, 0.1 s (r8: 200 cm washed him white).", material = "gen_shape_glow", at = 0.1, z = 55, camera = 50, life = 0.07, from = 50, to = 60,
          color = rgb(HOT, F.FADE, 1.0) }),
        F.flare({ name = "NE_Flare", comment = "7.6: fire-orange rays 260 cm at the waist, 3 frames.", at = 0.1, z = 55, camera = 50, size = 260, color = { 1.6, 0.5, 0.06 } }),
        F.light({ name = "NE_Light", comment = "7.6: fire-orange light 500 cm at 0.1 s, 0.25 s.", at = 0.1, z = 120, radius = 500, life = 0.25, color = { 1.0, 0.32, 0.04 }, k = 0.8 }),
        L.emitter({ name = "NE_Smoke", comment = "7.6 after: 3 thin grey-white procedural flintlock wisps 65 -> 150 cm from 0.25 s, wandering (zero flipbooks).", material = "gen_proc_date_wisp", life = { 0.7, 0.9 }, count = 3, at = 0.25, dur = 1.4, sort = -1, camera = 20,
          spawn = { L.pos(40, 0, 100), sphere(20), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 75.0));", SPIN },
          update = { F.noise(100, 2), F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(65.0, 150.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.62, 0.6, 0.57, 0.5 * " .. F.PULSE .. ")") } }),
        tongues({ name = "NE_Burst", comment = "12 flame tongues 60 cm bursting out at his feet, off him in 0.1 s: a ring of fire running out (r8: 110 cm at the waist covered him).", count = 12, at = 0.12, life = { 0.3, 0.45 }, dur = 1.4, z = 15, where = ring(40),
          out = { 400, 700 }, up = 40, from = 65, to = 30, drag = 2.0 }),
        F.fling({ material = "gen_shape_streak", face = "velocity", name = "NE_Sparks", comment = "16 orange sparks running out, stretched along their way (7.6).", count = 16, at = 0.12, dur = 1.4, z = 50, radius = 20, speed = { 300, 700 },
          up = 80, drag = 3.0, life = { 0.25, 0.45 }, size = { 7, 45 }, color = rgb({ 4.0, 1.4, 0.2 }, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04t_gun_model` (the 種子島 status while he holds the gun, 28-36 s). Strength 1-2, half a minute on him.
  -- f1 (2026-11-23, 巡檢: 伊達 holds a flintlock in his left hand at all times, katana2h): a flintlock has no lit cord,
  -- so the match-cord ember and tongues are gone. The system sits on the gun itself: MuzzleAt names where the muzzle
  -- is drawn (LOCK_TO_MUZZLE ahead of the lock, which is the system's origin), and the front end hangs a status that
  -- declares it on the held weapon (OmUnitActor status cues), turned along the barrel, so it follows his hand. With no
  -- weapon in hand it stays on the unit as before. What it shows: the pan flashing once as he takes the gun up (the
  -- status's peak), then flint on steel — a few hard white-gold sparks off the lock every 1.6 s — a faint warm glint
  -- at the pan and a thin wisp of light grey smoke. No dark layer (7.6 第 8 條).
  -- NOTE for every status effect: declaring `Position MuzzleAt` on a status system means "hang me on the held weapon"
  -- (acceptance-b121 3). Do not declare it on a status for any other reason, or it moves onto his weapon.
  local LOCK_TO_MUZZLE = 26 -- hero cm from the lock to the muzzle (f1 recording: 40 put the glint on the stock, behind the lock)
  E.b04t_matchlock = function(_)
    local SPARK = { 3.0, 2.2, 1.1 } -- flint spark: white-gold, hotter than his orange fire
    return L.system({
      name = "NS_gen_b04t_matchlock",
      comment = "B04 種子島 status (f1 2026-11-23 / redesign 2026-12-20, zero flipbooks, flintlock): on the held gun; pan flash once, flint sparks every 1.6 s, a faint glint at the pan, procedural flintlock smoke wisps; loops.",
      props = { "Color Tint = (1.0, 0.45, 0.1, 1.0)", ("Position MuzzleAt = (%s, 0.0, 0.0)"):format(L.num(LOCK_TO_MUZZLE)) },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -200.0, 300.0, 300.0, 300.0)",
      emitters = {
        -- The peak (7.6 第 2 條: a status's first moment has its own peak): the priming pan flashing as he takes the gun up.
        F.flare({ name = "NE_PanFlash", comment = "Pan flash once, rays 45 cm in his orange, 0.12 s.", x = 0, z = 0, size = 45, color = { 1.6, 0.6, 0.1 }, life = 0.12, camera = 25 }),
        F.shape({ name = "NE_PanCore", comment = "White-hot core 10 cm (20 % of the flash), 2 frames.", material = "gen_shape_glow", count = 1, life = 0.07, z = 0, camera = 26,
          from = 10, to = 8, color = rgb(HOT, F.FADE) }),
        L.emitter({ name = "NE_PanPuff", comment = "3 single-texture procedural wisps of light grey powder smoke from the pan flash, drifting up (zero flipbooks).", material = "gen_proc_date_wisp", life = { 0.6, 0.8 }, count = 3,
          world = true, sort = -1, spawn = { L.pos(0, 0, 0), sphere(5), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.noise(60, 3), F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(24.0, 76.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.82, 0.8, 0.77, 0.52 * " .. F.PULSE .. ")") } }),
        -- Flint on steel: a few hard sparks every 1.6 s, flung up and forward off the lock, falling (world: they stay behind).
        F.fling({ name = "NE_Strike", comment = "7 flint sparks every 1.6 s off the lock, velocity streaks, falling (f2: f1's 5 at 2.5 x 11 cm were hairlines at 1:1).", count = 7, at = 0.5, loop = "Infinite", dur = 1.6,
          x = 2, z = 3, radius = 2, speed = { 140, 280 }, up = 100, drag = 1.5, gravity = 380, life = { 0.2, 0.32 }, size = { 3.5, 15 },
          color = rgb(SPARK, F.FADE), camera = 30, world = true }),
        F.shape({ name = "NE_StrikeGlint", comment = "A 12 cm glint with each strike, 2 frames.", material = "gen_shape_glow", count = 1, at = 0.5, loop = "Infinite", dur = 1.6,
          life = 0.07, x = 2, z = 3, camera = 28, from = 12, to = 8, color = rgb(SPARK, F.FADE, 0.8) }),
        L.emitter({ name = "NE_StrikePuff", comment = "2 small light grey procedural wisps off the pan with each strike (zero flipbooks).", material = "gen_proc_date_wisp", life = { 0.45, 0.6 }, count = 2,
          at = 0.52, loop = "Infinite", dur = 1.6, world = true, sort = -1, spawn = { L.pos(2, 0, 3), sphere(3), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.noise(50, 3), F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(18.0, 48.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.82, 0.8, 0.77, 0.48 * " .. F.PULSE .. ")") } }),
        -- Ready: a faint warm glint at the pan, breathing; small enough not to read as an ember.
        F.shape({ name = "NE_Glint", comment = "Faint warm glint 9 cm at the pan, breathing.", material = "gen_shape_glow", life = 0.4, rate = 4, loop = "Infinite", z = 1,
          camera = 24, from = 9, to = 7, color = rgb(FIRE, "0.22 + 0.12 * " .. F.PULSE) }),
        L.emitter({ name = "NE_Wisp", comment = "1.5 thin light grey procedural wisps a second off the pan (world: they trail as he moves; zero flipbooks).", material = "gen_proc_date_wisp", life = { 0.8, 1.1 }, rate = 1.5, loop = "Infinite",
          world = true, sort = -1, spawn = { L.pos(0, 0, 2), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 80.0));", SPIN },
          update = { F.noise(50, 2), F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(16.0, 52.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.78, 0.76, 0.73, 0.4 * " .. F.PULSE .. ")") } }),
      },
    })
  end
end
