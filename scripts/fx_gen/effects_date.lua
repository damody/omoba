-- B04 伊達政宗, redesigned 2026-11-13 (docs/plans/2026-11-13-vfx-design-date.md; the method:
-- docs/plans/2026-11-13-vfx-design-method.md). Direction: the one-eyed dragon running on fire — fast, wild and showy:
-- fire that licks and climbs, hot white at its heart, on dark scorch. Fire (deep orange to white-hot) is the body of
-- every effect; gold only for his signature, the crescent of his helmet (a thin gold gen_shape_arc) cut through the
-- big moments; grey-white powder smoke for the matchlock. Flames are the fire flipbook crossfaded (gen_fire), kept
-- within the resolution budget; rings, the crescent, stars and streaks are procedural (M_OmFxShape).
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = require("fx_gen.forms")
local L = require("fx_gen.lib")

local function radius(units) return units * 100 / 78 end

local FIRE = { 4.0, 0.9, 0.08 } -- deep orange-red; the shape's Core brightens its heart (r1: 1.1 green read yellow)
local HOT = { 4.0, 2.6, 1.2 } -- white-hot
local CRESCENT = { 4.0, 2.6, 0.5 } -- the gold crescent (r4: more saturated so it holds on bright ground)
local SCORCH = { 0.05, 0.02, 0.01 }

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end
local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
local function sphere(r) return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r)) end
local function disc(r) return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r)) end
local function ring(r) return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r)) end

-- Flames: the fire flipbook (gen_fire: T_fx_flame_sheet 4 x 4, crossfaded), each turned at random, rising and
-- shrinking, in the fire colour (alpha-blended over the sunny floor, so it keeps its orange). Kept within 190 cm, the
-- resolution budget of a 128 px frame. 2026-11-13 r1/r2: procedural tongues (gen_shape_flame) read as candles.
-- o: name, comment, count, rate, at, loop, dur, life, x, z, where (spawn shape line), out {min, max}, up, from, to,
-- k, a, world, interp, drag, camera
local FLAME = { 1.6, 0.3, 0.03 }
local SPIN_LINE = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
local function tongues(o)
  local spawn = { L.pos(o.x or 0, 0, o.z or 40) }
  if o.where then spawn[#spawn + 1] = o.where end
  if o.out then
    spawn[#spawn + 1] = ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(o.out[1]), L.num(o.out[2]))
  end
  spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 150))
  spawn[#spawn + 1] = SPIN_LINE
  local k = o.k or 1.0
  return L.emitter({ name = o.name, comment = o.comment, material = "gen_fire", life = o.life, count = o.count, rate = o.rate, at = o.at, loop = o.loop,
    dur = o.dur, world = o.world, interp = o.interp, camera = o.camera or 20,
    spawn = spawn,
    update = { ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(L.num(o.drag or 1.5)), F.SOLVE,
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(math.min(o.from, 190)), L.num(math.min(o.to, 190)), L.S),
      L.color(("float4(%s, %s, %s, %s * %s)"):format(FLAME[1] * k, FLAME[2] * k, FLAME[3] * k, o.a or "0.9", F.FADE)) } })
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
    local N = 30
    local t = ("(float(Particles.UniqueID) / %d.0)"):format(N - 1)
    local along = "Engine.Owner.Position + (User.To - Engine.Owner.Position) * %s + float3(sin(Particles.MaterialRandom * 173.0) * 30.0, cos(Particles.MaterialRandom * 241.0) * 30.0, %s) * User.Scale"
    local catch = ("saturate((Particles.Age - %s * 0.35) / 0.06)"):format(t)
    return L.system({
      name = "NS_gen_b04w_dash",
      comment = "B04 踏火無痕 (redesign 2026-11-13, r5): a row of fire running along the floor to User.To in 0.35 s and burning 0.9 s, scorched line, embers; gold crescent and flash where he sets off; 1.4 s.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)", "Position To = (400.0, 0.0, 0.0)" },
      dur = 1.6,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.shape({ name = "NE_Crescent", comment = "Gold crescent 320 cm cut flat on the floor where he sets off, left in the world, 0.3 s.", material = "gen_shape_crescent",
          face = "ground", z = 6, world = true, life = 0.3, from = 280, to = 340, ease = "out", rot = "random", color = rgb(CRESCENT, F.FADE, 2.2) }),
        F.shape({ name = "NE_Flash", comment = "White-hot flash 260 cm where he sets off.", material = "gen_shape_glow", z = 70, camera = 30, world = true, life = 0.14, from = 220,
          to = 300, color = rgb(HOT, F.FADE) }),
        L.emitter({ name = "NE_FireRow", comment = "30 flames 150 cm in a row along the path, catching one after another in 0.35 s, burning, dying back; 1.2 s.", material = "gen_fire",
          life = { 1.0, 1.2 }, count = N, dur = 1.6, world = true, camera = 20,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(along:format(t, "60.0")), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(150.0, 70.0, Particles.NormalizedAge) * %s * User.Scale };"):format(catch),
            L.color(("float4(%s, %s, %s, 0.95 * %s)"):format(FLAME[1], FLAME[2], FLAME[3], F.FADE)) } }),
        L.emitter({ name = "NE_Scorch", comment = "Scorched line: 16 dark discs 170 cm along the path, 1.3 s.", material = "gen_shape_dark", life = 1.3, count = 16, dur = 1.6, world = true,
          face = "ground", sort = -1,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(along:format("(float(Particles.UniqueID) / 15.0)", "3.0")) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 170.0 * saturate((Particles.Age - float(Particles.UniqueID) / 15.0 * 0.35) / 0.06) * User.Scale };"),
            L.color(rgb(SCORCH, "0.6 * " .. F.HOLD, 1 / 0.6)) } }),
        L.emitter({ name = "NE_Embers", comment = "40 embers off the row of fire.", material = "gen_shape_streak", life = { 0.4, 0.7 }, count = 40, dur = 1.6, world = true, face = "velocity",
          camera = 20,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(along:format("Particles.MaterialRandom", "50.0")),
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 260.0));" },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(5.0, 30.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(HOT, F.FADE)) } }),
        tongues({ name = "NE_Kick", comment = "9 flame tongues kicked up where he sets off.", count = 9, life = { 0.35, 0.5 }, dur = 1.4, world = true, z = 40, where = sphere(45),
          up = 260, from = 150, to = 70 }),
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
      comment = "B04 homing flame (redesign 2026-11-13): white-hot head, gold crescent fang spinning, flame tongues and embers trailing in the world; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-600.0, -600.0, -50.0, 600.0, 600.0, 320.0)",
      emitters = {
        F.shape({ name = "NE_Head", comment = "Head glow 170 cm.", material = "gen_shape_glow", life = 0.08, rate = 30, loop = "Infinite", z = 90, camera = 30, from = 170, to = 150,
          color = rgb(FIRE, "1.0", 0.8) }),
        F.shape({ name = "NE_Core", comment = "White-hot core 80 cm.", material = "gen_shape_glow", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 35, from = 90, to = 70,
          color = rgb(HOT, "1.0") }),
        F.shape({ name = "NE_Fang", comment = "Gold crescent fang 150 cm spinning at the head.", material = "gen_shape_crescent", life = 0.14, rate = 10, loop = "Infinite", z = 90,
          camera = 35, from = 150, to = 150, rot = "random", spin = 260, color = rgb(CRESCENT, F.FADE, 1.8) }),
        tongues({ name = "NE_Tail", comment = "40 flame tongues a second left behind, a long tail.", rate = 40, loop = "Infinite", life = { 0.3, 0.45 }, world = true, interp = true,
          z = 90, where = sphere(14), up = 80, from = 130, to = 30 }),
        F.fling({ name = "NE_Embers", comment = "24 embers a second left behind.", rate = 24, loop = "Infinite", world = true, z = 90, radius = 15, speed = { 40, 160 }, up = 90,
          drag = 2.0, life = { 0.3, 0.5 }, size = { 5, 26 }, color = rgb(HOT, F.FADE) }),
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
      comment = "B04 fire hit (redesign 2026-11-13): scorch-dark core, flame tongues bursting round the body, hot flash, embers; 0.45 s.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        F.dark({ name = "NE_Core", comment = "Scorch-dark core 160 cm on the body.", face = "camera", z = 100, camera = 40, from = 150, to = 170, life = 0.2, alpha = 0.75, rgb = SCORCH }),
        tongues({ name = "NE_Burst", comment = "7 flame tongues bursting out round the body.", count = 7, life = { 0.25, 0.4 }, dur = 0.7, z = 90, where = sphere(30), out = { 150, 320 },
          up = 220, from = 120, to = 50, drag = 3.0, camera = 45 }),
        F.shape({ name = "NE_Flash", comment = "Hot flash 140 -> 200 cm, 0.1 s.", material = "gen_shape_glow", z = 100, camera = 50, life = 0.1, from = 140, to = 200,
          color = rgb(HOT, F.FADE) }),
        F.fling({ name = "NE_Embers", comment = "12 embers.", count = 12, z = 100, radius = 15, speed = { 250, 600 }, up = 200, drag = 3.0, life = { 0.25, 0.45 }, size = { 5, 30 },
          color = rgb(HOT, F.FADE), camera = 40 }),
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
      comment = "B04 火焰強襲 (redesign 2026-11-13): gold crescent cut, flash, scorched floor, fire ring and flame wall to the 500 edge, eruptions, centre pillar, embers, held edge, smoke; 1.4 s.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
      dur = 1.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-r - 150, -r - 150, r + 150, r + 150),
      emitters = {
        F.debug_range(500),
        F.dark({ name = "NE_Scorch", comment = "Scorched floor over the whole area, 65 %, 1.4 s.", from = edge * 0.9, to = edge, life = 1.4, alpha = 0.65, rgb = SCORCH }),
        F.shape({ name = "NE_Glow", comment = "Fire glow on the floor of the area, in and out over 0.7 s.", material = "gen_shape_glow", face = "ground", z = 4, life = 0.7,
          from = edge * 0.7, to = edge * 1.05, color = rgb(FIRE, "0.6 * " .. F.PULSE) }),
        F.shape({ name = "NE_Crescent", comment = "Gold crescent 700 cm cut across the centre, 0.25 s.", material = "gen_shape_crescent", z = 90, camera = 40, life = 0.25,
          from = 640, to = 760, ease = "out", rot = -30, color = rgb(CRESCENT, F.FADE, 2.6) }),
        F.shape({ name = "NE_Flash", comment = "White-hot flash 380 cm, 0.16 s.", material = "gen_shape_glow", z = 80, camera = 30, life = 0.16, from = 320, to = 420,
          color = rgb(HOT, F.FADE) }),
        F.shape({ name = "NE_Wave", comment = "Fire shock ring 150 cm -> the 500 edge in 0.3 s.", material = "gen_shape_ring", face = "ground", z = 5, life = 0.3, from = 150,
          to = edge, ease = "out", rot = "random", color = rgb(FIRE, F.FADE, 0.9) }),
        F.shape({ name = "NE_Edge", comment = "Edge ring held 0.6 s: the stunned zone.", material = "gen_shape_ring", face = "ground", z = 6, life = 0.6, at = 0.15,
          from = edge * 0.96, to = edge, rot = "random", color = rgb(FIRE, "saturate(4.0 * " .. F.FADE .. ") * " .. F.FADE, 0.8) }),
        tongues({ name = "NE_Wall", comment = "22 flame tongues riding the ring out to the edge.", count = 22, life = { 0.3, 0.45 }, dur = 1.8, z = 50, where = ring(80),
          out = { 1500, 1900 }, up = 120, from = 120, to = 170, drag = 2.2 }),
        tongues({ name = "NE_Erupt", comment = "16 flame tongues erupting all over the area.", count = 16, at = 0.05, life = { 0.5, 0.8 }, dur = 1.8, z = 60, where = disc(r * 0.85),
          up = 380, from = 180, to = 90 }),
        tongues({ name = "NE_Pillar", comment = "10 flame tongues climbing a 600 cm pillar at the centre.", count = 10, life = { 0.5, 0.7 }, dur = 1.8, z = 40, where = sphere(50),
          up = 800, from = 220, to = 110, drag = 1.6, k = 1.1 }),
        F.fling({ name = "NE_Embers", comment = "28 embers thrown high.", count = 28, z = 80, radius = r * 0.5, speed = { 200, 700 }, up = 750, drag = 1.8, life = { 0.5, 0.9 },
          size = { 6, 36 }, color = rgb(HOT, F.FADE) }),
        L.emitter({ name = "NE_Smoke", comment = "7 dark smoke puffs rising after (ALICE T_Smoke_01, crossfaded).", material = "gen_alice_smoke", life = { 0.8, 1.1 }, count = 7,
          at = 0.35, dur = 1.8, sort = -1, spawn = { L.pos(0, 0, 120), disc(r * 0.6), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));", SPIN },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 190.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.16, 0.12, 0.1, 0.45 * " .. F.PULSE .. ")") } }),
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
      comment = "B04 種子島 shot (redesign 2026-11-13, r5): white-hot bullet with a long tail flying to its target (User.To), muzzle star and flash, burning powder, smoke puff; 0.6 s.",
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Bullet", comment = "2026-11-13 user review: the bullet flies to its target with a long tail (0.1 s).", z = 110, zt = 100, w = 18, head = 45,
          t = 0.12, lag = 0.1, color = rgb(HOT, "1.0", 1.2), head_color = rgb({ 4.0, 3.6, 3.0 }, "1.0") }),
        F.shape({ name = "NE_Flash", comment = "Flash 160 cm at 100 cm ahead.", material = "gen_shape_glow", x = 100, z = 110, camera = 30, life = 0.07, from = 160, to = 110,
          color = rgb(HOT, F.FADE) }),
        F.shape({ name = "NE_StarV", comment = "Muzzle star 150 cm.", material = "gen_shape_shard", x = 100, z = 110, camera = 35, life = 0.07, from = 150, to = 90, w = 0.55,
          rot = 90, color = rgb(HOT, F.FADE) }),
        F.shape({ name = "NE_StarH", comment = "Muzzle star, the crossing arm.", material = "gen_shape_shard", x = 100, z = 110, camera = 35, life = 0.07, from = 110, to = 70,
          w = 0.55, rot = 0, color = rgb(HOT, F.FADE) }),
        L.emitter({ name = "NE_Cone", comment = "12 grains of burning powder flung forward.", material = "gen_shape_streak", life = { 0.12, 0.22 }, count = 12, dur = 0.6,
          face = "velocity", camera = 30,
          spawn = { L.pos(100, 0, 110),
            "AddVelocity(VelocityMode = InCone, RandomnessMode = SimulationDefaults, ConeAngleMode = Degrees, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 600.0, Maximum = 1300.0), ConeAxis = (1.0, 0.0, 0.0), ConeAngle = 20.0);" },
          update = { "Drag(UseLinearDrag = true, Drag = 4.0, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(7.0, 60.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(HOT, F.FADE)) } }),
        L.emitter({ name = "NE_Smoke", comment = "4 puffs of powder smoke drifting forward (ALICE T_Smoke_01, crossfaded).", material = "gen_alice_smoke", life = { 0.45, 0.6 },
          count = 4, dur = 1.0, sort = -1,
          spawn = { L.pos(120, 0, 110), sphere(15), "AddVelocity(VelocityMode = Linear, Velocity = (200.0, 0.0, 40.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(50.0, 150.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.6, 0.58, 0.55, 0.5 * " .. F.PULSE .. ")") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04t_bullet` (R 種子島: the ball in flight; faces its motion). Strength 1: a white-hot tracer streak with a small
  -- hot head and a few sparks left behind. Before 2026-11-13 the shared NS_gen_bullet.
  E.b04t_bullet = function(_)
    return L.system({
      name = "NS_gen_b04t_bullet",
      comment = "B04 種子島 ball (redesign 2026-11-13): white-hot tracer along its motion, small hot head, sparks left behind; loops.",
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 250.0)",
      emitters = {
        L.emitter({ name = "NE_Tracer", comment = "Tracer 14 x 170 cm along the owner's motion, behind the ball.", material = "gen_shape_streak", life = 0.05, rate = 40, loop = "Infinite",
          face = "axis", camera = 20,
          spawn = { L.pos(-60, 0, 0) },
          update = { "Vector Particles.SpriteAlignment = hlsl { normalize(Engine.Owner.Velocity + float3(0.0001, 0.0, 0.0)) };",
            "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            ("Vector2 Particles.SpriteSize = hlsl { float2(14.0, 170.0) * %s };"):format(L.S), L.color(rgb(HOT, "1.0")) } }),
        F.shape({ name = "NE_Head", comment = "Hot head 50 cm.", material = "gen_shape_glow", life = 0.05, rate = 30, loop = "Infinite", camera = 25, from = 50, to = 45,
          color = rgb(HOT, "1.0") }),
        F.fling({ name = "NE_Sparks", comment = "15 sparks a second left behind.", rate = 15, loop = "Infinite", world = true, radius = 6, speed = { 30, 120 }, drag = 3.0,
          life = { 0.12, 0.22 }, size = { 3, 18 }, color = rgb(HOT, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04t_gun_model` (the 種子島 status while he holds the matchlock, 28-36 s). Strength 1, half a minute on him: the
  -- lit match cord — a small ember breathing at his hands, a thin wisp of smoke and a spark now and then.
  E.b04t_matchlock = function(_)
    return L.system({
      name = "NS_gen_b04t_matchlock",
      comment = "B04 種子島 status (redesign 2026-11-13): ember of the match cord breathing at his hands, thin smoke wisp, a spark now and then; loops.",
      props = { "Color Tint = (1.0, 0.45, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 340.0)",
      emitters = {
        F.shape({ name = "NE_Ember", comment = "Ember 40 cm at his hands, breathing.", material = "gen_shape_glow", life = 0.3, rate = 6, loop = "Infinite", x = 35, z = 105,
          camera = 40, from = 42, to = 36, color = rgb(FIRE, "0.6 + 0.4 * " .. F.PULSE) }),
        L.emitter({ name = "NE_Wisp", comment = "2 thin smoke wisps a second rising from the cord.", material = "gen_alice_smoke", life = { 0.9, 1.2 }, rate = 2, loop = "Infinite",
          sort = -1, spawn = { L.pos(35, 0, 115), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 90.0));", SPIN },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(25.0, 80.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.55, 0.52, 0.5, 0.3 * " .. F.PULSE .. ")") } }),
        F.fling({ name = "NE_Sparks", comment = "3 sparks a second off the cord.", rate = 3, loop = "Infinite", z = 110, radius = 8, speed = { 60, 160 }, up = 120, drag = 2.0,
          life = { 0.2, 0.35 }, size = { 3, 16 }, color = rgb(HOT, F.FADE), camera = 40 }),
      },
    })
  end
end
