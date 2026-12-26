-- C15 玉子, redesigned 2026-11-15 (docs/character_pipeline/vfx-design/tamako.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: the starlight bow — an arrow is a long thin line of gold-white
-- light trailing amethyst star dust; quick, fine and certain. Only the burst arrow really burns. Gold-white starlight is
-- the body of every effect, amethyst (her dress, her arrows' crystal) for tails, dust and the deadly arrows' glow, her
-- own starfire flipbook (gen_tamako_fire: gold-white core, amethyst edges; 2026-11-16, no fire repeated across heroes)
-- only for 爆裂箭. Signature: the long horizontal light arrow (F.tracer) and a small
-- four-point glint (two crossed gen_shape_shard) at the instant of a hit, never as the body of an effect.
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = setmetatable({
  -- 7.6 第 8 條 (2026-11-18): this hero's flares too keep every channel ≤ 1.8 (colour × k scaled down as a whole).
  flare = function(o)
    local k = o.k or 1.0
    local m = math.max(o.color[1], o.color[2], o.color[3]) * k
    if m > 1.8 then o.k = k * 1.8 / m end
    return require("fx_gen.forms").flare(o)
  end,
}, { __index = require("fx_gen.forms") })

local function radius(units) return units * 100 / 78 end

local STAR = { 4.0, 3.2, 1.7 } -- gold-white starlight
local WHITE = { 4.0, 3.8, 3.4 } -- the white of a hit
local VIOLET = { 2.4, 1.1, 4.0 } -- amethyst: her dress, her arrows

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
  -- -----------------------------------------------------------------------------------------------------------------
  -- Her attack (fx_swing_tamako / fx_strike_tamako, scripts/fx_family.lua). `c15_shot`: a gold-white arrow head with a
  -- long amethyst tail from her hand over the attack's whole flight (7.5: an archer's shot must be seen, with a tail).
  -- `c15_strike`: a small four-point glint, a gold-white glow and a little amethyst dust.
  E.c15_shot = function(_)
    return L.system({
      name = "NS_gen_c15_shot",
      comment = "C15 attack (redesign 2026-11-15): gold-white arrow head 36 cm, amethyst tail 14 cm wide from her hand over the attack's flight; a glint at the bow.",
      -- B 2026-12-16: MuzzleAt names where the bow is drawn (50 / 120); the front end moves the shot so that point sits
      -- on the hand holding her bow (a crouched or lunging shot flew off the upper tip). No bow in hand: as drawn.
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2], "Position MuzzleAt = (50.0, 0.0, 120.0)" },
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
      -- B 2026-12-16: MuzzleAt names where the bow is drawn (50 / 120); the front end moves the shot so that point sits
      -- on the hand holding her bow (a crouched or lunging shot flew off the upper tip). No bow in hand: as drawn.
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2], "Position MuzzleAt = (50.0, 0.0, 120.0)" },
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
      comment = "C15 Q area (new 2026-11-15; r6 7.6: star dust settling after): 12 lines of starlight falling into it, the real 275 edge as a thin gold ring, faint amethyst floor glow.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 1.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-edge / 2 - 100, -edge / 2 - 100, edge / 2 + 300, edge / 2 + 100),
      emitters = {
        F.debug_range(275),
        fall("NE_FallA", 0), fall("NE_FallB", 0.08), fall("NE_FallC", 0.16),
        F.shape({ name = "NE_Edge", comment = "Gold ring at the real 275, fading in 0.1 s, held, 0.7 s; 35 %, a saturated gold (r2: 0.6 of the starlight read as a thick white halo).", material = "gen_shape_ring", face = "ground", z = 8, life = 0.7, from = edge * 0.98, to = edge,
          rot = "random", color = rgb({ 4.0, 2.2, 0.5 }, "0.35 * saturate(Particles.Age / 0.1) * " .. F.HOLD, 0.6) }),
        F.shape({ name = "NE_Floor", comment = "Faint amethyst glow over the area, 30 %, 0.8 s.", material = "gen_shape_glow", face = "ground", z = 6, life = 0.8, from = edge * 0.9, to = edge,
          color = rgb(VIOLET, "0.3 * " .. F.PULSE, 0.7) }),
        -- r6 (7.6 re-review): what stays after the fall, gold and amethyst star dust drifting down over the area.
        dust({ name = "NE_Settle", comment = "16 star motes drifting down over the area after the fall, 1.0-1.4 s.", count = 16, at = 0.3, z = 160, r = edge * 0.4, speed = { 10, 40 }, life = { 1.0, 1.4 }, size = 12, dur = 1.8 }),
      },
    })
  end

  -- `c15w_impact` (each arrow landing; the target is stunned by the shared stun, a built-in buff): a four-point glint,
  -- a gold-white glow, amethyst dust thrown out and falling; 0.4 s. No ring.
  E.c15w_star_impact = function(_)
    return L.system({
      name = "NS_gen_c15w_star_impact",
      comment = "C15 Q arrow lands (redesign 2026-11-15; r6 7.6): four-point glint 150 cm, white core in gold rays 150 cm, gold light, 8 amethyst motes, a violet-dark mark on the floor 1 s. No ring.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 1.2,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 300.0)",
      emitters = {
        glint("NE_Glint", "Four-point glint 150 cm, 0.1 s.", 150, 0.1, 100, WHITE, 1.1),
        -- r6 (7.6 re-review): the untextured glow became the peak, a white core 2 frames inside gold rays; a short gold
        -- light; the floor marked a little darker and violet where it struck, 1 s.
        F.shape({ name = "NE_Core", comment = "White core 30 cm, 2 frames (7.6: 20 % of the rays).", material = "gen_shape_glow", z = 100, camera = 45, life = 0.066, from = 30, to = 34,
          color = rgb(WHITE, F.FADE, 1.2) }),
        F.flare({ name = "NE_Rays", comment = "Gold rays 150 cm, up in a frame, gone in 3.", z = 100, camera = 55, size = 150, color = STAR, k = 1.1 }),
        F.light({ name = "NE_Light", comment = "Gold light 300 cm, 0.12 s.", z = 120, radius = 300, life = 0.12, color = { 1.0, 0.75, 0.35 }, k = 1.0 }),
        dust({ name = "NE_Dust", comment = "8 amethyst motes thrown out and falling.", count = 8, z = 100, r = 10, speed = { 150, 300 }, life = { 0.4, 0.7 }, size = 16 }),
        L.ground({ name = "NE_Mark", comment = "The floor marked a little darker and violet (multiply, flat-topped) 200 cm, 1.0 s.", material = "gen_dark_flat", life = 1.0, count = 1, at = 0.03,
          from = 190, to = 200, z = 3, sort = -2, color = L.rgb(0.8, 0.7, 0.88, "saturate(Particles.Age / 0.05) * saturate((1.0 - Particles.NormalizedAge) * 2.5)") }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- 爆裂箭 r4 (2026-11-16 user review: "no sense of bursting, no feel of the floor burning"; method 3 burst type: flash,
  -- shock wave, flung debris and sparks, then the floor burning; 6.7 no repeats: her own fire, not the shared gen_fire).
  -- Her fire is starfire: her own flipbook (gen_tamako_fire, gold-white core, amethyst edges, a star spark as it lights,
  -- violet embers as it dies), slender tongues that burst up in a chain racing along the line, then stand in place on
  -- scorched, cracked ground glowing gold. No smoke (her card forbids it); Date's fire crawls the floor red-orange,
  -- Saika's is a powder flash with black smoke.
  --
  -- `c15e_burst_arrow` (W 爆裂箭 loosed, at her to the point). The fire is laid a segment every 0.03 s, 200 to 2600
  -- ahead in 0.75 s; the burning head flies the same way in 0.78 s, and as it passes the line bursts behind it: 14
  -- bursts a second, each a gold-white flash, a blast of light over the floor, a starfire fireball, debris and sparks flung up
  -- and falling. World space, along her flat direction to User.To; each burst is placed where the head is when it spawns
  -- (Emitter.Age).
  E.c15e_burst_launch = function(_)
    local D = radius(2600)
    local dir = "normalize((User.To - Engine.Owner.Position) * float3(1.0, 1.0, 0.0) + float3(0.0001, 0.0, 0.0))"
    local head = ("Engine.Owner.Position + %s * lerp(60.0, %s, saturate(Particles.Age / 0.78)) * User.Scale + float3(0.0, 0.0, 110.0) * User.Scale"):format(dir, L.num(D))
    -- Where the head is as a burst spawns, z above the floor, spread at random.
    local function at_head(z, spread)
      return ("Position Particles.Position = hlsl { Engine.Owner.Position + %s * lerp(%s, %s, saturate(Emitter.Age / 0.78)) * User.Scale + float3((frac(Particles.MaterialRandom * 13.7) - 0.5) * %s, (frac(Particles.MaterialRandom * 29.3) - 0.5) * %s, %s) * User.Scale };")
        :format(dir, L.num(radius(200)), L.num(D), L.num(spread), L.num(spread), L.num(z))
    end
    -- Flung up and out at random (debris, sparks, motes): out speed min, max, up min, max.
    local function fling(o1, o2, u1, u2)
      return ("Vector Particles.Velocity = hlsl { float3(cos(Particles.MaterialRandom * 40.0), sin(Particles.MaterialRandom * 40.0), 0.0) * lerp(%s, %s, frac(Particles.MaterialRandom * 7.1)) * User.Scale + float3(0.0, 0.0, lerp(%s, %s, frac(Particles.MaterialRandom * 3.3))) * User.Scale };")
        :format(L.num(o1), L.num(o2), L.num(u1), L.num(u2))
    end
    local burnt = "saturate(Particles.NormalizedAge * 2.0)"
    local function near_burst(i, d, t)
      local at = ("Position Particles.Position = hlsl { Engine.Owner.Position + %s * %s * User.Scale + float3(0.0, 0.0, %%s) * User.Scale };"):format(dir, L.num(d))
      return table.concat({
        -- r6 (7.6 re-review): the 200 cm white blob became a white-hot core 70 cm, 2 frames, inside gold rays 340 cm (the
        -- untextured gold flash); a short gold light so the floor and the foes round it are lit.
        L.emitter({ name = "NE_NearCore" .. i, comment = ("White-hot core 70 cm, burst %d at %d cm, 2 frames (7.6: 20 %% of the rays)."):format(i, d), material = "gen_shape_glow", life = 0.066, count = 1, at = t, dur = 1.0, world = true, camera = 90,
          spawn = { at:format("120.0") }, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 60.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(WHITE, F.FADE, 2.0)) } }),
        L.emitter({ name = "NE_NearFlash" .. i, comment = ("Gold rays 340 cm, burst %d, up in a frame, gone in 3 (r4h: a 480 cm glow at 90 cm cut the floor in a hard straight edge)."):format(i), material = "gen_flare_rays", life = 0.1, count = 1, at = t, dur = 1.0, world = true, camera = 150, sort = 2,
          spawn = { at:format("140.0"), SPIN }, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(290.0, 390.0, %s) * %s };"):format(F.EASE_OUT, L.S),
            ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 25.0 };"),
            L.color(("float4(%s, %s, %s, saturate(Particles.Age / 0.012) * pow(1.0 - Particles.NormalizedAge, 2.0))"):format(STAR[1] * 0.45, STAR[2] * 0.45, STAR[3] * 0.45)) } }),
        L.emitter({ name = "NE_NearLight" .. i, comment = ("Gold light 500 cm, burst %d, 0.15 s."):format(i), light = true, material = "gen_shape_glow", life = 0.15, count = 1, at = t, dur = 1.0, world = true,
          spawn = { at:format("140.0"), "float Particles.LightExponent = 2.0;" },
          update = { "float Particles.LightRadius = hlsl { 500.0 * lerp(1.0, 0.7, Particles.NormalizedAge) * User.Scale };",
            L.color("float4(1.8 * (1.0 - Particles.NormalizedAge) * (1.0 - Particles.NormalizedAge), 1.35 * (1.0 - Particles.NormalizedAge) * (1.0 - Particles.NormalizedAge), 0.63 * (1.0 - Particles.NormalizedAge) * (1.0 - Particles.NormalizedAge), 1.0)") } }),
        -- A ring is an area's edge only (method; fx_gen_test): the shock is a bright gold blast spreading over the floor.
        L.emitter({ name = "NE_NearShock" .. i, comment = ("Bright gold blast 90 -> 490 cm spreading over the floor, burst %d, 0.25 s (r4h: it must read as spreading, 巡檢)."):format(i), material = "gen_shape_glow", life = 0.25, count = 1, at = t, dur = 1.0, world = true, face = "ground", camera = 10,
          spawn = { at:format("8.0") }, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 490.0, %s) * %s };"):format(F.EASE_OUT, L.S), L.color(rgb(STAR, F.FADE, 2.0)) } }),
        -- r4h (acceptance-tamako-r4g 第 5 條: the blast must read as spreading out; a ring is an area's edge only and this is a
        -- line skill, method 7.5): 18 gold streaks flung flat out from the burst, 900 cm/s, 0.25 s.
        L.emitter({ name = "NE_NearSpray" .. i, comment = ("18 gold streaks flung flat out from burst %d, 0.25 s."):format(i), material = "gen_shape_streak", life = 0.25, count = 18, at = t, dur = 1.0, world = true, face = "velocity", camera = 20,
          spawn = { at:format("30.0"), "Vector Particles.Velocity = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.05) * 900.0 * User.Scale };" },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(14.0, lerp(60.0, 140.0, Particles.NormalizedAge)) * %s };"):format(L.S),
            L.color(rgb(STAR, F.FADE, 1.6)) } }),
      })
    end
    return L.system({
      name = "NS_gen_c15e_burst_launch",
      comment = "C15 W burst arrow (redesign 2026-11-15; r4 2026-11-16: her own starfire, a chain of bursts): flash at the bow, a burning head trailing starfire 2600 ahead in 0.78 s, the line bursting behind it 14 times a second (flash, floor blast, fireball, debris, sparks).",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.8,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.shape({ name = "NE_Bow", comment = "Gold-white flash 120 cm at the bow, 0.12 s.", material = "gen_shape_glow", x = 60, z = 120, camera = 30, life = 0.12, from = 100, to = 130,
          color = rgb(STAR, F.FADE) }),
        L.emitter({ name = "NE_HeadCore", comment = "Gold-white core 50 cm of the burning head.", material = "gen_shape_glow", life = 0.8, count = 1, dur = 1.6, world = true, camera = 20,
          update = { ("Position Particles.Position = hlsl { %s };"):format(head), "Vector2 Particles.SpriteSize = hlsl { float2(50.0, 50.0) * User.Scale * (1.0 - step(0.78, Particles.Age)) };",
            L.color(rgb(WHITE, "1.0")) } }),
        L.emitter({ name = "NE_HeadHalo", comment = "Amethyst halo 120 cm round the head.", material = "gen_shape_glow", life = 0.8, count = 1, dur = 1.6, world = true, camera = 18,
          update = { ("Position Particles.Position = hlsl { %s };"):format(head), "Vector2 Particles.SpriteSize = hlsl { float2(120.0, 120.0) * User.Scale * (1.0 - step(0.78, Particles.Age)) };",
            L.color(rgb(VIOLET, "0.8", 0.8)) } }),
        L.emitter({ name = "NE_Tail", comment = "Gold tail 30 cm wide from 0.12 s behind the head to the head.", material = "gen_shape_streak", life = 0.8, count = 1, dur = 1.6, world = true, camera = 12, face = "axis",
          update = { ("Position Particles.Position = hlsl { Engine.Owner.Position + %s * lerp(60.0, %s, saturate((Particles.Age - 0.06) / 0.78)) * User.Scale + float3(0.0, 0.0, 110.0) * User.Scale };"):format(dir, L.num(D)),
            ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(dir), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            ("Vector2 Particles.SpriteSize = hlsl { float2(30.0 * User.Scale, max((saturate(Particles.Age / 0.78) - saturate((Particles.Age - 0.12) / 0.78)) * %s * User.Scale, 1.0)) * (1.0 - step(0.84, Particles.Age)) };"):format(L.num(D - 60)),
            L.color(rgb(STAR, "1.0", 0.8)) } }),
        L.emitter({ name = "NE_HeadTrail", comment = "Starfire licks 85 -> 45 cm streaming off the head, 45 a second, 0.3 s each (2026-12-20: single-frame 512x512 T_fx_tamako_amethyst_fire + M_OmFxProc).", material = "gen_proc_tamako_fire", life = { 0.25, 0.35 }, rate = 45, dur = 0.78, world = true, camera = 15,
          spawn = { at_head(110, 20), SPIN, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.85, 1.05) * lerp(85.0, 45.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color("float4(1.35, 1.35, 1.4, saturate(Particles.Age / 0.03) * (1.0 - 0.55 * Particles.NormalizedAge))") } }),
        -- The bursts.
        -- r4b (r4 recording: the flash and the floor blast did not read on the bright floor, the fireballs began as the
        -- flipbook's small spark): a white-hot core 160 cm under a gold flash 380 cm, and the tongues born big.
        -- r6 (7.6 re-review): the untextured gold flash became gold rays, the 160 cm white core 55 cm for 2 frames.
        L.emitter({ name = "NE_BurstFlash", comment = "Gold rays 260 -> 340 cm at each burst, up in a frame, gone in 3.", material = "gen_flare_rays", life = 0.1, rate = 14, dur = 0.78, world = true, camera = 40, sort = 2,
          spawn = { at_head(90, 30), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(260.0, 340.0, %s) * %s };"):format(F.EASE_OUT, L.S),
            ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 25.0 };"),
            L.color(("float4(%s, %s, %s, saturate(Particles.Age / 0.012) * pow(1.0 - Particles.NormalizedAge, 2.0))"):format(STAR[1] * 0.45, STAR[2] * 0.45, STAR[3] * 0.45)) } }),
        L.emitter({ name = "NE_BurstCore", comment = "A white-hot core 55 cm at each burst, 2 frames (7.6: 20 % of the rays).", material = "gen_shape_glow", life = 0.066, rate = 14, dur = 0.78, world = true, camera = 45,
          spawn = { at_head(90, 30) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(55.0, 48.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(WHITE, F.FADE, 1.6)) } }),
        -- r4f (acceptance-tamako-r4e 嚴 2: no frame read the flash or the shock; the head runs 4270 cm a second, so only
        -- two or three of the 14 a second burst in the camera, each small against the bright floor): three big bursts
        -- where the camera sees them, 300, 550 and 800 cm ahead, as the head passes (0.07, 0.13, 0.19 s): a white-hot
        -- core 200 cm, a gold flash 460 cm held two frames, and a hard gold shock ring running out over the floor.
        near_burst(1, 300, 0.07), near_burst(2, 550, 0.13), near_burst(3, 800, 0.19),
        -- The shock: a blast of light spreading over the floor, not a ring (a flat ring reads as an area's edge).
        L.emitter({ name = "NE_BurstShock", comment = "A gold blast spreading over the floor at each burst, 60 -> 320 cm in 0.3 s.", material = "gen_shape_glow", life = 0.3, rate = 14, dur = 0.78, world = true, face = "ground",
          spawn = { at_head(6, 20) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(80.0, 420.0, %s) * %s };"):format(F.EASE_OUT, L.S), L.color(rgb(STAR, F.FADE, 1.3)) } }),
        L.emitter({ name = "NE_Fireball", comment = "6 starfire tongues 190 -> 230 cm at each burst, bursting up, 0.6 s (2026-12-20: single-frame 512x512 T_fx_tamako_amethyst_fire + M_OmFxProc).", material = "gen_proc_tamako_fire", life = { 0.45, 0.6 }, rate = 84, dur = 0.78, world = true, camera = 20,
          spawn = { at_head(70, 90), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 260.0));", "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 30.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(0.85, 1.05) * lerp(190.0, 230.0, %s) * %s };"):format(F.EASE_OUT, L.S), L.color("float4(1.45, 1.45, 1.5, saturate(Particles.Age / 0.04) * saturate(2.4 * (1.0 - Particles.NormalizedAge)))") } }),
        L.emitter({ name = "NE_Debris", comment = "Burnt chips flung up and out, 8 a burst, tumbling and falling, glowing gold then burnt dark, 0.7 s.", material = "gen_shape_rock", life = { 0.55, 0.8 }, rate = 112, dur = 0.78, world = true, camera = 15,
          spawn = { at_head(40, 40), fling(250, 600, 450, 800), SPIN },
          update = { "GravityForce(Gravity = (0.0, 0.0, -1800.0));", F.SOLVE,
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 720.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(12.0, 24.0, frac(Particles.MaterialRandom * 5.7)) * %s };"):format(L.S),
            -- r4b: at half the starlight they read white (gen_shape_rock has no core to colour): ember orange to burnt.
            L.color(("float4(lerp(1.3, 0.12, %s), lerp(0.55, 0.05, %s), lerp(0.08, 0.1, %s), %s)"):format(burnt, burnt, burnt, F.HOLD)) } }),
        L.emitter({ name = "NE_Sparks", comment = "Gold-white sparks flung up and out, 12 a burst, falling, 0.45 s.", material = "gen_shape_streak", life = { 0.35, 0.5 }, rate = 168, dur = 0.78, world = true, face = "velocity", camera = 25,
          spawn = { at_head(60, 30), fling(350, 900, 300, 900) },
          update = { "GravityForce(Gravity = (0.0, 0.0, -1400.0));", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(5.0, 46.0) * (1.0 - 0.5 * Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(STAR, F.FADE, 1.0)) } }),
        L.emitter({ name = "NE_Stars", comment = "Amethyst star motes, 6 a burst, drifting up, 0.8 s.", material = "gen_shape_glow", life = { 0.6, 0.9 }, rate = 84, dur = 0.78, world = true, camera = 25,
          spawn = { at_head(80, 80), fling(40, 140, 80, 200) },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 14.0 * %s };"):format(L.S), L.color(rgb(VIOLET, F.PULSE, 1.0)) } }),
      },
    })
  end

  -- `c15e_fire` (each of the 25 burning segments, radius 170, 15 s; loops). The floor burning (r4, 2026-11-16 user
  -- review: "no feel of the floor burning"): flat-topped scorch, cool violet-black (method 6.6: a flat-top mask, 0.92,
  -- a hue apart from the sand and grass), glowing gold cracks in it breathing, her starfire tongues standing in place
  -- (each lights, peaks and dies over its life), gold and amethyst embers rising.
  E.c15e_fire_patch = function(_)
    local r = radius(170)
    local breathe = "(0.75 + 0.25 * sin(Engine.Time * 5.0 + Particles.MaterialRandom * 6.28))"
    local pick = "step(0.5, frac(Particles.MaterialRandom * 9.1))"
    return L.system({
      name = "NS_gen_c15e_fire_patch",
      comment = "C15 W burning segment (redesign 2026-11-15; r4 2026-11-16: the floor burning, her own fire): flat violet-black scorch, glowing gold cracks, 8 starfire tongues a second, rising gold and amethyst embers; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        F.debug_range(170, nil, true),
        -- r4b (r4 recording: the beam-shaped scorch had hard square sides, it read as purple tiles): the soft round dark
        -- (gen_alice_dark: its opacity saturates over most of the disc, a flat top with a soft edge), round, overlapping.
        L.emitter({ name = "NE_Scorch", comment = "Two round violet-black scorch patches 1.5 x the segment, flat-topped, 92 %, the segment's 15 s, fading at the end.", material = "gen_alice_dark", life = 15.0, count = 2, dur = 16.0, face = "ground", sort = -2,
          spawn = { L.pos(0, 0, 3), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 0.85) * %s * %s };"):format(L.num(r * 1.5), L.S),
            L.color("float4(0.035, 0.015, 0.05, 0.92 * saturate(Particles.Age * 6.0) * saturate((1.0 - Particles.NormalizedAge) * 10.0))") } }),
        -- r4f (acceptance-tamako-r4e 中 1: one pink-peach glow in the middle of each segment, evenly spaced, read as a row
        -- of lamps): 10 small embers 20-40 cm scattered at random in the scorch, each flickering on its own, ember
        -- red-orange under 1.2 (a burnt rim would be a ring, an area's only).
        L.emitter({ name = "NE_Embers15", comment = "10 smouldering embers 20-40 cm at random in the scorch, each flickering, red-orange, 15 s (r4c-r4e: cracks, then one glow, read as roots or lamps).", material = "gen_shape_glow", life = 15.0, count = 10, dur = 16.0, face = "ground",
          spawn = { ("Position Particles.Position = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.0) * sqrt(frac(Particles.MaterialRandom * 7.31)) * %s * User.Scale + float3(0.0, 0.0, 5.0) * User.Scale };"):format(L.num(r * 0.85)) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(20.0, 40.0, frac(Particles.MaterialRandom * 3.7)) * %s };"):format(L.S),
            L.color("float4(1.0, 0.25, 0.05, 0.9 * saturate(0.3 + 0.7 * abs(sin(Engine.Time * (3.0 + 5.0 * frac(Particles.MaterialRandom * 11.3)) + Particles.MaterialRandom * 40.0))) * saturate(Particles.Age * 3.0) * saturate((1.0 - Particles.NormalizedAge) * 12.0))") } }),
        L.emitter({ name = "NE_Flames", comment = "8 starfire tongues a second, 110 -> 150 cm, standing within 0.75 of the segment, 0.8 s each (2026-12-20: single-frame procedural starfire).", material = "gen_proc_tamako_fire", life = { 0.7, 0.95 }, rate = 8, loop = "Infinite", dur = 1.0, camera = 20,
          spawn = { L.pos(0, 0, 55),
            ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r * 0.75)),
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 40.0));", "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 20.0 };" },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.85, 1.05) * lerp(110.0, 150.0, %s) * %s };"):format(F.EASE_OUT, L.S), L.color("float4(1.35, 1.35, 1.4, saturate(Particles.Age / 0.06) * saturate(2.2 * (1.0 - Particles.NormalizedAge)))") } }),
        F.fling({ name = "NE_Embers", comment = "5 embers a second rising, gold or amethyst.", material = "gen_shape_glow", tumble = 0, keep = true, rate = 5, loop = "Infinite", z = 60, radius = r * 0.6, speed = { 10, 40 },
          up = 220, drag = 1.0, life = { 0.6, 0.9 }, size = { 10, 10 },
          color = ("float4(lerp(%s, %s, %s), lerp(%s, %s, %s), lerp(%s, %s, %s), %s)"):format(STAR[1] * 0.6, VIOLET[1] * 0.6, pick, STAR[2] * 0.6, VIOLET[2] * 0.6, pick, STAR[3] * 0.6, VIOLET[3] * 0.6, pick, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c15t_release` (R 百箭齊發 loosed, at her): a four-point glint before the bow, 12 lines of light shooting up (the
  -- hundred arrows loosed at the sky), a soft amethyst glow; 0.6 s.
  local LOOSE = 0.0 -- 2026-12-26: the R29 take looses on the release tick; the 0.33 s wait was for the older bow take
  E.c15t_release = function(_)
    return L.system({
      name = "NS_gen_c15t_release",
      comment = "C15 R release (redesign 2026-11-15; r1: smaller, lower; r8 2026-11-17: at the loose; r9 2026-11-18: glow and light before the bow): four-point glint 60 cm before the bow, 12 light lines shooting up, amethyst glow; 0.6 s.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 1.0,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 900.0)",
      emitters = {
        -- r1 (2026-11-15): 160 cm at 130 up covered her head; r2 review: 90 cm at her waist still lay over her body:
        -- 60 cm before the bow (60 ahead), 0.1 s.
        -- r8 (2026-11-17, the new bow take c4dfba44): the server's release tick comes as she starts to raise the bow; she
        -- looses about 10 frames later (r7 624 -> 634), so every layer waits LOOSE s.
        glint("NE_Glint", "Four-point glint 60 cm before the bow, 0.1 s, at the loose.", 60, 0.1, 100, WHITE, 1.0, LOOSE, 60),
        -- r9 2026-11-18 (acceptance-tamako-r8 輕 1, r6 輕 4): the glow and light sat on her (z 120-150, 160 cm / 400 cm)
        -- and dyed her hair violet while the bow stayed dark; both now 45-50 cm before the bow, low and small.
        F.shape({ name = "NE_Glow", comment = "Amethyst glow 100 cm, 45 cm before the bow, 0.4 s, at the loose.", material = "gen_shape_glow", x = 45, z = 105, camera = 30, at = LOOSE, life = 0.4, from = 85, to = 110, color = rgb(VIOLET, "0.6 * " .. F.PULSE) }),
        F.light({ name = "NE_Light", comment = "r9: amethyst light 200 cm, 50 cm before the bow and low, 0.25 s: the bow and hands lit, not her hair.", at = LOOSE, x = 50, z = 90, radius = 200, life = 0.25, color = { 0.7, 0.4, 1.0 }, k = 2.0 }),
        F.fling({ name = "NE_Up", comment = "12 gold-white lines shooting up, at the loose.", at = LOOSE, count = 12, z = 140, radius = 40, speed = { 40, 120 }, up = 1800, drag = 1.0, life = { 0.25, 0.4 },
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

  -- `c15t_arrow_hit` (each deadly arrow's hit, at the arrow beside the struck unit (r5b: at the target the ten of a tick showed as one); 2026-11-17 user: "玉子的大招攻擊到敵人時要有攻擊跟傷害
  -- 特效"). Ten arrows strike about once a second each, so one hit is modest and the ten together read as a volley.
  -- Three beats (7.6): the strike (frame 0-3: a white core 2 frames inside gold rays, a short gold light so the foe is
  -- lit), the arrow breaking (amethyst crystal shards tumbling down, gold sparks flung), what stays (amethyst star dust
  -- drifting down, a faint violet-black star scar on the floor under the foe, 1.2 s).
  E.c15t_arrow_hit = function(_)
    return L.system({
      name = "NS_gen_c15t_arrow_hit",
      comment = "C15 R deadly arrow hit (2026-11-17): white core 24 cm 2 frames in gold rays 130 cm; gold light 260 cm 0.12 s; 4 amethyst crystal shards and 6 gold sparks; 5 amethyst motes; violet-black scar 70 cm on the floor 1.2 s.",
      props = { "Color Tint = (1.0, 0.8, 0.45, 1.0)" },
      dur = 1.4,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Core", comment = "White core 24 cm, 2 frames (7.6: 20 % of the rays).", material = "gen_shape_glow", z = 100, camera = 45, life = 0.066, from = 24, to = 28,
          color = rgb(WHITE, F.FADE, 1.2) }),
        F.flare({ name = "NE_Rays", comment = "Gold rays 110 cm, up in a frame, gone in 3 (r5b: ten play at once, one at each arrow).", z = 100, camera = 55, size = 110, color = STAR, k = 0.9 }),
        F.light({ name = "NE_Light", comment = "Gold light 260 cm, 0.12 s, so the struck foe is lit (r5b: 0.5, ten add up; r6 輕 5: 0.25, a white spot on the river).", z = 120, radius = 260, life = 0.12, color = { 1.0, 0.75, 0.35 }, k = 0.25 }),
        -- r6 (acceptance-tamako-r5d 輕 2: thin white tangled lines at 1:1): 3 broad amethyst crystal shards, darker.
        F.fling({ name = "NE_Shards", comment = "3 broad amethyst crystal shards of the arrow 16 x 24 cm, tumbling and falling.", material = "gen_shape_rock", tumble = 700, keep = true, count = 3, z = 100, radius = 8,
          speed = { 220, 420 }, up = 250, drag = 1.2, gravity = 1400, life = { 0.4, 0.6 }, size = { 16, 24 }, camera = 30, color = rgb({ 1.3, 0.55, 2.2 }, F.HOLD, 1.0) }),
        F.fling({ name = "NE_Sparks", comment = "6 gold sparks flung out, 0.2 s.", count = 6, z = 100, radius = 6, speed = { 500, 800 }, drag = 4.0, gravity = 600, life = { 0.14, 0.24 },
          size = { 3, 26 }, camera = 30, color = rgb(STAR, F.FADE, 1.0) }),
        dust({ name = "NE_Dust", comment = "5 amethyst motes drifting down after the hit.", count = 5, at = 0.05, z = 100, r = 20, speed = { 40, 110 }, life = { 0.7, 1.0 }, size = 11, dur = 1.4 }),
        -- r6 (acceptance-tamako-r5d 輕 3: inside the selection ring, a deep blue disc on the river): twice the ring, fainter.
        L.ground({ name = "NE_Scar", comment = "The floor round the foe darkened a little toward violet (multiply, flat-topped) 300 -> 320 cm (twice the selection ring, method 6), 1.2 s; the ten hits of a volley lay it about two thirds as bright.", material = "gen_dark_flat", life = 1.2, count = 1, at = 0.03, dur = 1.4,
          from = 300, to = 320, z = 3, sort = -2, color = L.rgb(0.96, 0.93, 0.97, "saturate(Particles.Age / 0.05) * saturate((1.0 - Particles.NormalizedAge) * 2.5)") }),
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
