-- C15 玉子, redesigned 2026-11-15 (docs/plans/2026-11-13-vfx-design-tamako.md; the method:
-- docs/plans/2026-11-13-vfx-design-method.md). Direction: the starlight bow — an arrow is a long thin line of gold-white
-- light trailing amethyst star dust; quick, fine and certain. Only the burst arrow really burns. Gold-white starlight is
-- the body of every effect, amethyst (her dress, her arrows' crystal) for tails, dust and the deadly arrows' glow, the
-- fire flipbook (red near 1, rule 7.5) only for 爆裂箭. Signature: the long horizontal light arrow (F.tracer) and a small
-- four-point glint (two crossed gen_shape_shard) at the instant of a hit, never as the body of an effect.
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = require("fx_gen.forms")

local function radius(units) return units * 100 / 78 end

local STAR = { 4.0, 3.2, 1.7 } -- gold-white starlight
local WHITE = { 4.0, 3.8, 3.4 } -- the white of a hit
local VIOLET = { 2.4, 1.1, 4.0 } -- amethyst: her dress, her arrows
local FLAME = { 1.0, 0.05, 0.01 } -- the fire flipbook: red near 1 (7.5)
local EMBER = { 1.3, 0.35, 0.04 }

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

return function(E)
  local L = require("fx_gen.lib")
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"

  -- Her four-point glint: two shards crossed, size d, life t, at height z.
  local function glint(name, comment, d, t, z, col, k, at, x)
    return table.concat({
      F.shape({ name = name .. "V", comment = comment, material = "gen_shape_shard", x = x, z = z, camera = 50, at = at, life = t, from = d, to = d * 0.55,
        w = 0.4, rot = 0, color = rgb(col, F.FADE, k) }),
      F.shape({ name = name .. "H", comment = comment .. " (the crossing arm)", material = "gen_shape_shard", x = x, z = z, camera = 50, at = at, life = t,
        from = d * 0.7, to = d * 0.4, w = 0.4, rot = 90, color = rgb(col, F.FADE, k) }),
    })
  end
  -- Amethyst star dust: small round motes drifting down. o: name, comment, count, rate, loop, at, z, r, speed, life,
  -- size, world, k, col.
  local function dust(o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_glow", life = o.life or { 0.5, 0.8 }, count = o.count, rate = o.rate, loop = o.loop,
      at = o.at, dur = o.dur or 1.2, world = o.world, camera = 30,
      spawn = { L.pos(o.x or 0, 0, o.z or 100),
        ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(o.r or 10)),
        ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num((o.speed or { 0, 0 })[1]), L.num((o.speed or { 0, 0 })[2])) },
      update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", "GravityForce(Gravity = (0.0, 0.0, -120.0));", F.SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * lerp(0.6, 1.0, frac(Particles.MaterialRandom * 7.3)) * %s };"):format(L.num(o.size or 14), L.S),
        L.color(rgb(o.col or VIOLET, F.PULSE, o.k or 1.0)) } })
  end
  -- Flames of the fire flipbook (gen_fire, 4 x 4 crossfaded), within 190 cm (the 128 px frame budget).
  local function flames(o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_fire", life = o.life, count = o.count, rate = o.rate, loop = o.loop, dur = o.dur or 1.0, camera = 20,
      spawn = { L.pos(0, 0, o.z or 40),
        ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(o.r)),
        ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 140)), SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 1.5, IgnoreMass = true);", F.SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(math.min(o.from, 190)), L.num(math.min(o.to, 190)), L.S),
        -- r2 review (2026-11-16): they faded to salmon pink, and came in as pale peach puffs: full at once, held, the
        -- colour darkening toward deep red as they go (alpha-blended: a dark colour stays red, not pink).
        L.color(("float4(%s * lerp(1.0, 0.6, Particles.NormalizedAge), %s, %s, %s * %s)"):format(FLAME[1], FLAME[2], FLAME[3], o.a or "0.95", F.HOLD)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- Her attack (fx_swing_tamako / fx_strike_tamako, scripts/fx_family.lua). `c15_shot`: a gold-white arrow head with a
  -- long amethyst tail from her hand over the attack's whole flight (7.5: an archer's shot must be seen, with a tail).
  -- `c15_strike`: a small four-point glint, a gold-white glow and a little amethyst dust.
  E.c15_shot = function(_)
    return L.system({
      name = "NS_gen_c15_shot",
      comment = "C15 attack (redesign 2026-11-15): gold-white arrow head 36 cm, amethyst tail 14 cm wide from her hand over the attack's flight; a glint at the bow.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Arrow", comment = "Gold-white head 36 cm, amethyst tail 14 cm wide trailing 0.14 s (r1: 8 cm read as a hair; r2: at 1.3 the amethyst read pale pink, 0.9), from the bow (50 cm toward the target, 120 up) over the attack's whole flight (User.Duration).",
          x = 50, z = 120, zt = 100, lag = 0.14, w = 14, head = 36, flight = true, color = rgb(VIOLET, "1.0", 0.9), head_color = rgb(STAR, "1.0", 1.2) }),
        F.shape({ name = "NE_Bow", comment = "Gold-white glow 50 cm at the bow, 0.1 s.", material = "gen_shape_glow", x = 50, z = 120, camera = 30, life = 0.1, from = 50, to = 35,
          color = rgb(STAR, F.FADE) }),
      },
    })
  end
  E.c15_strike = function(_)
    return L.system({
      name = "NS_gen_c15_strike",
      comment = "C15 attack hit (redesign 2026-11-15): four-point glint 70 cm, gold-white glow 60 cm at the chest, 4 amethyst motes falling; 0.5 s.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 0.8,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 250.0)",
      emitters = {
        glint("NE_Glint", "Four-point glint 70 cm at the chest, 0.08 s.", 70, 0.08, 100, WHITE, 1.0),
        F.shape({ name = "NE_Glow", comment = "Gold-white glow 60 cm, 0.1 s.", material = "gen_shape_glow", z = 100, camera = 40, life = 0.1, from = 50, to = 65, color = rgb(STAR, "0.8 * " .. F.FADE) }),
        dust({ name = "NE_Dust", comment = "4 amethyst motes thrown out and falling.", count = 4, z = 100, r = 8, speed = { 80, 160 }, life = { 0.4, 0.6 }, size = 12 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15w_frost_arrow` (Q 亂射: a homing arrow at each enemy in the area; loops). r1 (2026-11-15): its light bar along
  -- the system's X stood upright on screen (the projectile jumps each server frame, 7.5); the tail is now drawn by
  -- `c15w_volley` (at her with the target, one per arrow), the projectile keeps a small head and dust.
  -- `c15w_volley`: a gold-white head and a long gold tail flying her to the target at the arrow's 1500 speed.
  E.c15w_volley = function(_)
    return L.system({
      name = "NS_gen_c15w_volley",
      comment = "C15 Q arrow tail (2026-11-15, r2): gold-white head 40 cm, gold tail 14 cm wide, from her bow to the target at 1500 a second.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Arrow", comment = "Gold-white head 40 cm, gold tail 14 cm wide trailing 0.15 s, from the bow over the distance at 1500 a second.",
          x = 50, z = 120, zt = 100, lag = 0.15, w = 14, head = 40, speed = radius(1500), color = rgb(STAR, "0.9"), head_color = rgb(WHITE, "1.0") }),
      },
    })
  end
  E.c15w_star_arrow = function(_)
    return L.system({
      name = "NS_gen_c15w_star_arrow",
      comment = "C15 Q arrow (redesign 2026-11-15; r2: the bar went, c15w_volley draws the tail): gold-white head 40 cm, amethyst dust left behind; loops.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Head", comment = "Gold-white head 40 cm.", material = "gen_shape_glow", z = 100, camera = 25, life = 0.06, rate = 30, loop = "Infinite", from = 40, to = 40,
          color = rgb(WHITE, "1.0") }),
        dust({ name = "NE_Dust", comment = "40 amethyst motes a second left in the world.", rate = 40, loop = "Infinite", world = true, z = 100, r = 6, life = { 0.3, 0.5 }, size = 12 }),
      },
    })
  end

  -- `c15w_starfall` (Q 亂射 at the point, radius 275; new 2026-11-15: the area had no look). 12 lines of starlight
  -- falling slant into the area, the real 275 edge as a thin gold ring held 0.5 s, a faint amethyst glow on the floor.
  E.c15w_starfall = function(_)
    local edge = radius(275) * 2
    local function fall(name, at)
      return L.emitter({ name = name, comment = "4 lines of starlight 10 x 160 cm falling slant into the area.", material = "gen_shape_streak", life = 0.25, count = 4, at = at, dur = 1.0,
        face = "velocity", camera = 15,
        spawn = { L.pos(180, 0, 680),
          ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(edge * 0.4)),
          "AddVelocity(VelocityMode = Linear, Velocity = (-720.0, 0.0, -2600.0));" },
        update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, 160.0) * %s };"):format(L.S), L.color(rgb({ 4.0, 2.4, 0.7 }, F.HOLD, 0.8)) } }) -- r1: the starlight read white; a saturated gold
    end
    return L.system({
      name = "NS_gen_c15w_starfall",
      comment = "C15 Q area (new 2026-11-15): 12 lines of starlight falling into it, the real 275 edge as a thin gold ring, faint amethyst floor glow.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-edge / 2 - 100, -edge / 2 - 100, edge / 2 + 300, edge / 2 + 100),
      emitters = {
        F.debug_range(275),
        fall("NE_FallA", 0), fall("NE_FallB", 0.08), fall("NE_FallC", 0.16),
        F.shape({ name = "NE_Edge", comment = "Gold ring at the real 275, fading in 0.1 s, held, 0.7 s; 35 %, a saturated gold (r2: 0.6 of the starlight read as a thick white halo).", material = "gen_shape_ring", face = "ground", z = 8, life = 0.7, from = edge * 0.98, to = edge,
          rot = "random", color = rgb({ 4.0, 2.2, 0.5 }, "0.35 * saturate(Particles.Age / 0.1) * " .. F.HOLD, 0.6) }),
        F.shape({ name = "NE_Floor", comment = "Faint amethyst glow over the area, 30 %, 0.8 s.", material = "gen_shape_glow", face = "ground", z = 6, life = 0.8, from = edge * 0.9, to = edge,
          color = rgb(VIOLET, "0.3 * " .. F.PULSE, 0.7) }),
      },
    })
  end

  -- `c15w_impact` (each arrow landing; the target is stunned by the shared stun, a built-in buff): a four-point glint,
  -- a gold-white glow, amethyst dust thrown out and falling; 0.4 s. No ring.
  E.c15w_star_impact = function(_)
    return L.system({
      name = "NS_gen_c15w_star_impact",
      comment = "C15 Q arrow lands (redesign 2026-11-15): four-point glint 150 cm, gold-white glow 120 cm, 8 amethyst motes; 0.4 s. No ring.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 0.9,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 300.0)",
      emitters = {
        glint("NE_Glint", "Four-point glint 150 cm, 0.1 s.", 150, 0.1, 100, WHITE, 1.1),
        F.shape({ name = "NE_Glow", comment = "Gold-white glow 120 cm, 0.14 s.", material = "gen_shape_glow", z = 100, camera = 40, life = 0.14, from = 100, to = 130, color = rgb(STAR, "0.8 * " .. F.FADE) }),
        dust({ name = "NE_Dust", comment = "8 amethyst motes thrown out and falling.", count = 8, z = 100, r = 10, speed = { 150, 300 }, life = { 0.4, 0.7 }, size = 16 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15e_burst_arrow` (W 爆裂箭 loosed, at her to the point). The fire is laid a segment every 0.03 s, 200 to 2600
  -- ahead in 0.75 s; the burning head flies the same way in 0.78 s so the fire reads as lit by the arrow, and 60 small
  -- flames along the path flare up only as the head passes. World space, along her flat direction to User.To.
  E.c15e_burst_launch = function(_)
    local D = radius(2600)
    local dir = "normalize((User.To - Engine.Owner.Position) * float3(1.0, 1.0, 0.0) + float3(0.0001, 0.0, 0.0))"
    local head = ("Engine.Owner.Position + %s * lerp(60.0, %s, saturate(Particles.Age / 0.78)) * User.Scale + float3(0.0, 0.0, 110.0) * User.Scale"):format(dir, L.num(D))
    local t = "((float(Particles.UniqueID) + 0.5) / 60.0)"
    local gate = ("(Particles.Age - %s * 0.78)"):format(t)
    return L.system({
      name = "NS_gen_c15e_burst_launch",
      comment = "C15 W burst arrow (redesign 2026-11-15; r3 a fire tail): flash at the bow, a burning head with a fire tail flying 2600 ahead in 0.78 s with the fire, flames flaring along the path as it passes.",
      props = { "Color Tint = (1.0, 0.4, 0.06, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.6,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.shape({ name = "NE_Bow", comment = "Gold-white flash 120 cm at the bow, 0.12 s.", material = "gen_shape_glow", x = 60, z = 120, camera = 30, life = 0.12, from = 100, to = 130,
          color = rgb(STAR, F.FADE) }),
        L.emitter({ name = "NE_HeadCore", comment = "Gold-white core 50 cm of the burning head.", material = "gen_shape_glow", life = 0.8, count = 1, dur = 1.6, world = true, camera = 20,
          update = { ("Position Particles.Position = hlsl { %s };"):format(head), ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 50.0) * User.Scale * (1.0 - step(0.78, Particles.Age)) };"),
            L.color(rgb(WHITE, "1.0")) } }),
        -- r2 review (2026-11-16: the head read as a white dot): fire 140 cm round it, fully opaque, and a fire tail 30 x up
        -- to 320 cm trailing 0.12 s behind it along the path.
        L.emitter({ name = "NE_HeadFire", comment = "Fire glow 140 cm round the head.", material = "gen_fire", life = 0.8, count = 1, dur = 1.6, world = true, camera = 15,
          spawn = { SPIN },
          update = { ("Position Particles.Position = hlsl { %s };"):format(head), ("Vector2 Particles.SpriteSize = hlsl { float2(140.0, 140.0) * User.Scale * (1.0 - step(0.78, Particles.Age)) };"),
            L.color(("float4(%s, %s, %s, 1.0)"):format(1.2, 0.3, 0.03)) } }),
        L.emitter({ name = "NE_Tail", comment = "Fire tail 30 cm wide from 0.12 s behind the head to the head.", material = "gen_shape_streak", life = 0.8, count = 1, dur = 1.6, world = true, camera = 12, face = "axis",
          update = { ("Position Particles.Position = hlsl { Engine.Owner.Position + %s * lerp(60.0, %s, saturate((Particles.Age - 0.06) / 0.78)) * User.Scale + float3(0.0, 0.0, 110.0) * User.Scale };"):format(dir, L.num(D)),
            ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(dir), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            ("Vector2 Particles.SpriteSize = hlsl { float2(30.0 * User.Scale, max((saturate(Particles.Age / 0.78) - saturate((Particles.Age - 0.12) / 0.78)) * %s * User.Scale, 1.0)) * (1.0 - step(0.84, Particles.Age)) };"):format(L.num(D - 60)),
            L.color(("float4(%s, %s, %s, 1.0)"):format(1.4, 0.35, 0.04)) } }),
        L.emitter({ name = "NE_Path", comment = "60 small flames 70 -> 40 cm along the path, each flaring for 0.55 s as the head passes.", material = "gen_fire", life = 1.4, count = 60, dur = 1.6, world = true, camera = 15,
          spawn = { ("Position Particles.Position = hlsl { Engine.Owner.Position + %s * lerp(%s, %s, %s) * User.Scale + float3(0.0, 0.0, 50.0) * User.Scale };"):format(dir, L.num(radius(200)), L.num(D), t), SPIN },
          update = { ("Position Particles.Position = hlsl { Particles.Position + float3(0.0, 0.0, 140.0) * Engine.DeltaTime * User.Scale * step(0.0, %s) };"):format(gate),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 40.0, saturate(%s / 0.55)) * User.Scale };"):format(gate),
            -- r2 review: it faded to a salmon pink; the colour darkens with the alpha (red near 1, then deep red).
            L.color(("float4(%s * lerp(1.0, 0.6, saturate(%s / 0.55)), %s, %s, step(0.0, %s) * saturate(1.0 - %s / 0.55))"):format(FLAME[1], gate, FLAME[2], FLAME[3], gate, gate)) } }),
      },
    })
  end

  -- `c15e_fire` (each of the 25 burning segments, radius 170, 15 s; loops). Flames of the flipbook within 0.7 of the
  -- half-width, embers rising, a faint deep-red glow on the floor. No scorch (7.5 dark-layer rule: without a flat-top
  -- mask it would not be seen).
  E.c15e_fire_patch = function(_)
    local r = radius(170)
    return L.system({
      name = "NS_gen_c15e_fire_patch",
      comment = "C15 W burning segment (redesign 2026-11-15; r3 denser, darkening): 9 flames a second over the 170 segment (red near 1), embers, faint deep-red floor glow; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        F.debug_range(170, nil, true),
        flames({ name = "NE_Flames", comment = "9 flames a second, 110 -> 60 cm, rising (r2 review: 6 left gaps between segments).", rate = 9, loop = "Infinite", r = r * 0.8, z = 40, life = { 0.6, 0.85 }, from = 110, to = 60 }),
        F.fling({ name = "NE_Embers", comment = "4 embers a second rising.", material = "gen_shape_glow", tumble = 0, keep = true, rate = 4, loop = "Infinite", z = 60, radius = r * 0.5, speed = { 10, 40 },
          up = 220, drag = 1.0, life = { 0.5, 0.8 }, size = { 10, 10 }, color = rgb(EMBER, F.FADE, 1 / 0.6) }),
        F.shape({ name = "NE_Glow", comment = "Faint deep-red glow over the segment, 25 %.", material = "gen_shape_glow", face = "ground", z = 6, life = 1.0, rate = 2, loop = "Infinite",
          from = r * 1.6, to = r * 1.8, color = rgb(FLAME, "0.25 * " .. F.PULSE, 1 / 0.6) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15t_release` (R 百箭齊發 loosed, at her): a four-point glint before the bow, 12 lines of light shooting up (the
  -- hundred arrows loosed at the sky), a soft amethyst glow; 0.6 s.
  E.c15t_release = function(_)
    return L.system({
      name = "NS_gen_c15t_release",
      comment = "C15 R release (redesign 2026-11-15; r1: smaller, lower): four-point glint 60 cm before the bow, 12 light lines shooting up, amethyst glow; 0.6 s.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 1.0,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 900.0)",
      emitters = {
        -- r1 (2026-11-15): 160 cm at 130 up covered her head; r2 review: 90 cm at her waist still lay over her body:
        -- 60 cm before the bow (60 ahead), 0.1 s.
        glint("NE_Glint", "Four-point glint 60 cm before the bow, 0.1 s.", 60, 0.1, 100, WHITE, 1.0, nil, 60),
        F.shape({ name = "NE_Glow", comment = "Amethyst glow 160 cm, 0.4 s.", material = "gen_shape_glow", z = 120, camera = 30, life = 0.4, from = 130, to = 170, color = rgb(VIOLET, "0.6 * " .. F.PULSE) }),
        F.fling({ name = "NE_Up", comment = "12 gold-white lines shooting up.", count = 12, z = 140, radius = 40, speed = { 40, 120 }, up = 1800, drag = 1.0, life = { 0.25, 0.4 },
          size = { 10, 150 }, color = rgb(STAR, F.FADE, 1.1), camera = 15 }),
      },
    })
  end

  -- `c15t_arrow_glow` (the status of each deadly arrow, on the arrow's body: the fx_arcane_arrow mesh since 2026-11-15;
  -- 10 at once for 10 s, so quiet). An amethyst glow breathing on the arrow and gold-white motes left in the world as it
  -- chases. A status system is attached with no rotation, so nothing in it has a direction.
  E.c15t_deadly_arrow = function(_)
    return L.system({
      name = "NS_gen_c15t_deadly_arrow",
      comment = "C15 R deadly arrow (redesign 2026-11-15): amethyst glow 90 cm breathing on the arrow, gold-white motes left behind; loops.",
      props = { "Color Tint = (0.7, 0.45, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Amethyst glow 90 cm on the arrow, breathing.", material = "gen_shape_glow", z = 80, camera = 20, life = 1.0, rate = 2, loop = "Infinite",
          from = 80, to = 100, color = rgb(VIOLET, "0.5 * " .. F.PULSE) }),
        dust({ name = "NE_Trail", comment = "10 gold-white motes a second left in the world.", rate = 10, loop = "Infinite", world = true, z = 80, r = 15, life = { 0.4, 0.7 }, size = 10, col = STAR, k = 0.9 }),
      },
    })
  end

  -- `c15t_arrow_attack` (each deadly arrow's blow, at the arrow; ten arrows, once a second each): small.
  E.c15t_arrow_shot = function(_)
    return L.system({
      name = "NS_gen_c15t_arrow_shot",
      comment = "C15 R deadly arrow blow (redesign 2026-11-15): gold-white flash 60 cm and a four-point glint 60 cm, 0.06 s; small, it is frequent.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 0.4,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Gold-white flash 60 cm.", material = "gen_shape_glow", z = 90, camera = 35, life = 0.08, from = 50, to = 65, color = rgb(STAR, "0.8 * " .. F.FADE) }),
        glint("NE_Glint", "Four-point glint 60 cm, 0.06 s.", 60, 0.06, 90, WHITE, 1.0),
      },
    })
  end
end
