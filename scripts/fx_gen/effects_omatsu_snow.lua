-- A34 阿松, redesigned 2026-11-16 (docs/character_pipeline/vfx-design/omatsu.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: a quiet snowfall. Six-armed snow crystals open at her hands,
-- snow drifts down, whatever she touches frosts over. Snow white leaning pale cyan, ringed with a pale cyan edge so the
-- white parts from her white kimono; Kaga plum red only for R and her crest (雪中梅); deep indigo floors (her sash).
-- Signature: the dendritic snow crystal (gen_omatsu_flake), the scalloped snow ring 雪輪 on the ground in place of any
-- ring on an area (gen_omatsu_yukiwa; statuses and her own cast lay a frost crystal flat instead), her snowfall flipbook (gen_omatsu_snow), the snow-capped iceberg (gen_omatsu_iceberg) and
-- the 加賀梅鉢 crest (gen_kamon_omatsu). Element fingerprint against 謙信 (ice): no sharp shards, no spears, no wheel.
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres. A cast cue's +X is the
-- cast direction; a flight faces its motion (registry face = true); statuses have no direction.
local F = require("fx_gen.forms")

local function radius(units) return units * 100 / 78 end

local SNOW = { 2.4, 2.8, 3.2 } -- the crystals, the snow (HDR)
local EDGE = { 0.6, 0.95, 1.2 } -- the pale cyan edge that parts the white from her kimono
local PLUM = { 1.6, 0.22, 0.42 } -- Kaga plum red (R only)
-- 7.6 第 8 條 (redesign 2026-11-17): an ice white that still reads cold blue; × rgb's 0.6 and k ≤ 1.1 stays ≤ 1.8.
local ICE_HUE = { 1.2, 2.0, 2.7 }
local INDIGO_MUL = { 0.5, 0.55, 0.72 } -- the floor under her frost, a multiplier (M_OmFxDark)

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

-- Per-particle hashes. abs(): the CPU VM's frac() keeps a negative's sign (佐佐木 r1).
local ID = "float(Particles.UniqueID)"
local function hash(k) return ("frac(abs(sin(%s * %s + %s)) * 43758.5453)"):format(ID, k, k * 0.37) end

return function(E)
  local L = require("fx_gen.lib")
  local num = L.num

  -- One snow crystal opening: from -> to (diameter) eased out over `open` s, turning `spin` degrees over its life, held
  -- and fading out. o: name, comment, x, y, z, from, to, open, life, at, count, spin, color (rgb table), k, alpha, edge
  -- (also the pale cyan crystal 1.25 x behind it), hold (no fade: a status held each loop), face, camera, loop, rate, place, sort.
  local function crystal(o)
    local open = o.open or 0.2
    local grow = ("lerp(%s, %s, 1.0 - (1.0 - saturate(Particles.Age / %s)) * (1.0 - saturate(Particles.Age / %s)))"):format(num(o.from), num(o.to), num(open), num(open))
    local fade = o.hold and (o.alpha or "1.0") or ("saturate(Particles.Age / 0.04) * saturate(2.5 * (1.0 - Particles.NormalizedAge)) * %s"):format(o.alpha or "1.0")
    local spin = ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 60.0 + Particles.NormalizedAge * %s };"):format(num(o.spin or 30))
    local function one(suffix, comment, scale, col, k, sort)
      local spawn = { o.place or L.pos(o.x or 0, o.y or 0, o.z or 100) }
      if o.face == "ground" then spawn[#spawn + 1] = "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" end
      local update = { spin, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s * User.Scale };"):format(grow, num(scale)), L.color(rgb(col, fade, k)) }
      if o.face == "ground" then update[#update + 1] = "Vector Particles.SpriteAlignment = hlsl { float3(cos(radians(Particles.SpriteRotation)), sin(radians(Particles.SpriteRotation)), 0.0) };" end
      return L.emitter({ name = o.name .. suffix, comment = comment, material = "gen_omatsu_flake", life = o.life or 0.5, count = o.count, at = o.at, rate = o.rate,
        loop = o.loop, dur = o.dur or 1.0, face = o.face == "ground" and "axis" or nil, camera = o.camera or 30, sort = sort, spawn = spawn, update = update })
    end
    local out = {}
    if o.edge then out[#out + 1] = one("Edge", o.comment .. " (its pale cyan edge, 1.25 x)", 1.25, EDGE, 1.0, (o.sort or 0) - 1) end
    out[#out + 1] = one("", o.comment, 1.0, o.color or SNOW, o.k or 1.0, o.sort or 0)
    return table.concat(out)
  end

  -- Snow powder puffs (her flipbook), alpha-blended white. o: name, comment, count, rate, loop, at, r (disc), z, from,
  -- to, life, alpha, up, color, world, place, dur, face ("ground": lying on the floor, o1g -- a camera-facing puff low
  -- down goes into the floor and is cut in a straight line).
  local function powder(o)
    local spawn = { o.place or L.pos(0, 0, o.z or 60), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" }
    if o.r then spawn[#spawn + 1] = ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s%s);"):format(num(o.r), o.ring and "" or ", DiscCoverage = 1.0") end -- o.ring: on the ring only, none in the middle
    if o.up then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(num(o.up)) end
    if o.out then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(num(o.out[1]), num(o.out[2])) end
    local c = o.color or { 0.92, 0.96, 1.0 }
    local flat = o.face == "ground"
    if flat then spawn[#spawn + 1] = "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" end
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_omatsu_snow", life = o.life or { 0.7, 1.0 }, count = o.count, rate = o.rate, loop = o.loop, at = o.at,
      dur = o.dur or 1.0, world = o.world, camera = o.camera, sort = o.sort or -1, spawn = spawn, face = flat and "axis" or nil,
      update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", "GravityForce(Gravity = (0.0, 0.0, -40.0));", F.noise(o.noise or 50, 2), F.SOLVE,
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * (Particles.MaterialRandom * 60.0 - 30.0) };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, %s) * User.Scale };"):format(num(o.from), num(o.to), F.EASE_OUT),
        L.color(("float4(%s, %s, %s, %s * %s)"):format(c[1], c[2], c[3], num(o.alpha or 0.5), F.PULSE)),
        flat and "Vector Particles.SpriteAlignment = hlsl { float3(cos(radians(Particles.SpriteRotation)), sin(radians(Particles.SpriteRotation)), 0.0) };" or "" } })
  end

  -- Snowflakes falling: small crystals drifting down from z0, swaying. o: name, comment, rate, count, loop, r, z, size
  -- {min, max}, fall (cm/s), life, alpha, world, dur, at.
  local function snowfall(o)
    local spawn = { L.pos(0, 0, o.z or 220),
      ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(num(o.r or 100)),
      ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(num(-(o.fall or 60))) }
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_omatsu_flake", life = o.life or { 1.2, 1.6 }, rate = o.rate, count = o.count, loop = o.loop, at = o.at,
      dur = o.dur or 1.0, world = o.world, camera = 20, spawn = spawn,
      update = { F.noise(30, 3), F.SOLVE,
        ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * %s };"):format("(Particles.MaterialRandom * 120.0 - 60.0)"),
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, frac(Particles.MaterialRandom * 9.7)) * User.Scale };"):format(num(o.size[1]), num(o.size[2])),
        L.color(rgb(SNOW, ("%s * %s"):format(num(o.alpha or 0.85), F.PULSE), 0.9)) } })
  end

  -- The snow ring 雪輪 lying on the ground: from -> to (diameter), turning slowly. o: name, comment, from, to, life,
  -- at, count, rate, loop, dur, z, alpha (expression), k, color, ease, turn (degrees over its life).
  local function yukiwa(o)
    local curve = o.ease == "out" and F.EASE_OUT or F.AGE
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_omatsu_yukiwa", life = o.life, count = o.count, at = o.at, rate = o.rate, loop = o.loop,
      dur = o.dur or 1.0, face = "axis", sort = o.sort or 1,
      spawn = { L.pos(0, 0, o.z or 6), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
      update = {
        ("float Particles.SpriteRotation = hlsl { %s };"):format(o.turn_expr or ("Particles.NormalizedAge * " .. num(o.turn or 15))),
        "Vector Particles.SpriteAlignment = hlsl { float3(cos(radians(Particles.SpriteRotation)), sin(radians(Particles.SpriteRotation)), 0.0) };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, %s) * User.Scale };"):format(num(o.from), num(o.to or o.from), o.size_expr and ("(1.0 - (1.0 - %s) * (1.0 - %s))"):format(o.size_expr, o.size_expr) or curve),
        L.color(rgb(o.color or EDGE, o.alpha, o.k or 1.0)) } })
  end

  -- The floor under her frost pressed deep indigo (M_OmFxDark multiply). o: name, comment, d, life, at, count, rate,
  -- loop, dur, curve.
  local function floor(o)
    return L.ground({ name = o.name, comment = o.comment, material = "gen_dark_flat", life = o.life, count = o.count, at = o.at, rate = o.rate, loop = o.loop, dur = o.dur,
      from = o.d, to = o.d * (o.grow or 1.05), z = 3, sort = -2,
      color = L.rgb(INDIGO_MUL[1], INDIGO_MUL[2], INDIGO_MUL[3], o.curve or "0.85 * saturate(Particles.Age / 0.08) * saturate((1.0 - Particles.NormalizedAge) * 3.0)") })
  end

  -- A cold glint: a pale white glow peaking 1.5 x over the first frames (7.6: core, burst peak). o: name, comment, x, z,
  -- d (diameter), life, at, k.
  local function glint(o)
    return F.shape({ name = o.name, comment = o.comment, material = "gen_shape_glow", x = o.x, z = o.z or 110, at = o.at, life = o.life or 0.12, count = 1, from = o.d * 0.85,
      to = o.d, camera = 35, color = rgb(o.color or SNOW, ("%s * %s"):format(F.FADE, F.peak(0.03, 0.5, 0.025)), o.k or 0.6) })
  end

  -- The wind-up (前搖): n snow flakes drawn in from radius r to (x, z) over t s. o: name, comment, n, r, x, z, t, size.
  local function gather(o)
    local a = ("(%s * 6.2832)"):format(hash(6.1))
    local h = ("(%s - 0.5)"):format(hash(8.3))
    local k = ("saturate(Particles.Age / %s)"):format(num(o.t))
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_omatsu_flake", life = o.t, count = o.n, dur = o.dur or 1.4, camera = 30,
      update = { ("Position Particles.Position = hlsl { (float3(%s, 0.0, %s) + float3(cos(%s), sin(%s), %s) * %s * (1.0 - %s * %s)) * User.Scale };")
          :format(num(o.x or 0), num(o.z or 110), a, a, h, num(o.r), k, k),
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 300.0 };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * (1.0 - 0.5 * %s) * User.Scale };"):format(num(o.size or 26), k),
        L.color(rgb(SNOW, ("0.9 * saturate(Particles.Age / 0.04)"), 0.9)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- Q 寒霜彈 `a34w_cast` (at her as the bolt goes; +X toward the target). Strength 2: a snow crystal opening at her hand
  -- (40 -> 90 cm, 0.15 s), its pale cyan edge, a few flakes thrown forward; and the bolt's thin snow line from her hand
  -- to the target (method 7.5, second review: the trail comes from the firing cue).
  E.a34w_cast = function(_)
    return L.system({
      name = "NS_gen_a34w_cast",
      comment = "A34 寒霜彈 cast (redesign 2026-11-16): a snow crystal opening at her hand, flakes thrown forward, the snow line to the target; 0.5 s.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.6,
      bounds = "box(-2000.0, -2000.0, -50.0, 2000.0, 2000.0, 400.0)",
      emitters = {
        glint({ name = "NE_Glint", comment = "A cold glint 80 cm at her hand, peaking 1.5 x.", x = 45, z = 115, d = 80 }),
        crystal({ name = "NE_Crystal", comment = "The crystal at her hand, 40 -> 90 cm.", x = 45, z = 115, from = 40, to = 90, open = 0.15, life = 0.45, spin = 40, edge = true, k = 1.0 }),
        powder({ name = "NE_Puff", comment = "2 snow puffs 70 -> 130 cm left at her hand, 35 %.", count = 2, place = L.pos(50, 0, 110), from = 70, to = 130, life = { 0.4, 0.55 }, alpha = 0.35, dur = 1.6 }),
        F.fling({ name = "NE_Flakes", comment = "6 small flakes thrown forward.", material = "gen_omatsu_flake", count = 6, x = 60, z = 115, radius = 15, speed = { 120, 260 }, up = 40, drag = 3.0,
          tumble = 200, keep = true, life = { 0.35, 0.5 }, size = { 14, 24 }, camera = 25, color = rgb(SNOW, F.FADE, 0.9) }),
        F.tracer({ name = "NE_Line", comment = "The bolt's snow line, 6 cm, pale cyan", x = 60, z = 115, zt = 100, speed = radius(2000), w = 6, head = 0,
          color = rgb(EDGE, "0.8 * saturate(1.0 - Particles.Age / 0.6)", 1.6) }),
      },
    })
  end

  -- Q 寒霜彈 `a34w_bolt` (in flight, homing; faces its motion). Strength 2: a turning snow crystal 60 cm for its head,
  -- a pale cyan glow round it, and fine snow left behind in the world.
  E.a34w_bolt = function(_)
    return L.system({
      name = "NS_gen_a34w_bolt",
      comment = "A34 寒霜彈 flight (redesign 2026-11-16): a turning snow crystal 60 cm, pale cyan glow, snow left behind; loops.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Pale cyan glow 110 cm.", material = "gen_shape_glow", z = 100, life = 1.05, count = 1, loop = "Infinite", from = 110, to = 110, camera = 10,
          color = rgb(EDGE, "0.55", 1.0) }),
        L.emitter({ name = "NE_Crystal", comment = "The crystal 60 cm, turning a full turn a second.", material = "gen_omatsu_flake", life = 1.05, count = 1, loop = "Infinite", dur = 1.0, camera = 20,
          spawn = { L.pos(0, 0, 100) },
          update = { "float Particles.SpriteRotation = hlsl { Emitter.Age * 360.0 };", "Vector2 Particles.SpriteSize = hlsl { float2(60.0, 60.0) * User.Scale };", L.color(rgb(SNOW, "1.0", 1.0)) } }),
        L.emitter({ name = "NE_Snow", comment = "30 snow flakes a second left behind, drifting down, 0.5 s.", material = "gen_omatsu_flake", life = { 0.4, 0.6 }, rate = 30, loop = "Infinite",
          dur = 1.0, world = true, camera = 15,
          spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + float3(0.0, 0.0, 100.0) * User.Scale };",
            "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 22.0);",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -50.0));", "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { F.SOLVE, "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(10.0, 20.0, frac(Particles.MaterialRandom * 9.7)) * (1.0 - Particles.NormalizedAge * 0.5) * User.Scale };",
            L.color(rgb(SNOW, "0.8 * (1.0 - Particles.NormalizedAge)", 0.9)) } }),
        powder({ name = "NE_Wisps", comment = "Frost wisps left behind: 12 a second, 60 -> 120 cm, 30 %.", rate = 12, loop = "Infinite", world = true, place = L.pos(0, 0, 100), from = 60, to = 120,
          life = { 0.35, 0.5 }, alpha = 0.3, noise = 40 }),
      },
    })
  end

  -- Q 結凍 `a34w_frozen` (a one-shot cue on the struck unit as it freezes: the freeze itself is the shared runtime stun,
  -- whose stars stay; this lays her frost over them. 2026-11-16 巡檢: a script cue, `duration = "$freeze"`, so it ends
  -- with the freeze, User.Duration; without one it lasts the shortest freeze, 1 s). Strength 3: a crystal opening over
  -- the whole body (60 -> 200 cm, white, 0.12 s); a frost crystal lying at the feet on an indigo floor, a frost shell
  -- of 7 crystals round the body (not a board: each crystal fixed in its place, half seen), snow falling on it. All of
  -- it fades over 0.25 s ending 0.05 s before the freeze does (better short than long: no frost on a unit that moves).
  -- redesign 2026-11-17 (7.6 第 8 條, Session A 檢查: o1h 98 a white glow over the struck body, 1～2 frames): the glint is
  -- a 40 cm ice-blue core inside 200 cm ice-blue rays (20 %), the opening crystal in ICE_HUE, not white.
  E.a34w_frozen = function(_)
    local D = "lerp(1.0, User.Duration, step(0.01, User.Duration))"
    local vis = ("saturate((%s - 0.05 - Emitter.Age) / 0.25)"):format(D)
    local LIFE, DUR = 2.6, 2.6 -- the longest freeze is 2.5 s
    return L.system({
      name = "NS_gen_a34w_frozen",
      comment = "A34 結凍 (redesign 2026-11-17): one-shot over the shared stun, a crystal opening over the body, frost crystal on indigo, a shell of crystals, snow; ends with User.Duration.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)", "float Duration = 0.0" },
      dur = DUR + 0.2,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 360.0)",
      emitters = {
        F.light({ name = "NE_Light", comment = "A short cold light 380 cm as it freezes, 0.15 s (7.6).", z = 120, radius = 380, life = 0.15, color = { 0.75, 0.9, 1.0 }, k = 4.0 }),
        glint({ name = "NE_Glint", comment = "An ice-blue core 40 cm over the body, 2 frames (20 % of the rays).", z = 110, d = 40, life = 0.07, color = ICE_HUE, k = 0.9 }),
        F.flare({ name = "NE_Flare", comment = "Ice-blue rays 200 cm, 3 frames (7.6 peak).", z = 110, camera = 35, size = 200, color = { 0.3, 0.9, 1.8 }, k = 0.8 }),
        crystal({ name = "NE_Start", comment = "As it freezes: an ice-blue crystal 60 -> 200 cm over the body.", z = 110, from = 60, to = 200, open = 0.12, life = 0.35, count = 1,
          spin = 30, k = 1.0, color = ICE_HUE, camera = 50, dur = DUR }),
        floor({ name = "NE_Floor", comment = "Indigo floor 230 cm under the frost.", d = 230, grow = 1.0, life = LIFE, count = 1, dur = DUR,
          curve = ("0.8 * saturate(Emitter.Age / 0.15) * %s"):format(vis) }),
        crystal({ name = "NE_Frost", comment = "A frost crystal 200 cm lying at the feet, turning slowly (no ring: not an area, vfx shape inventory 2026-11-12).", hold = true, face = "ground", z = 6,
          from = 200, to = 200, life = LIFE, count = 1, dur = DUR, spin = 8, color = EDGE, k = 1.4, alpha = ("0.85 * saturate(Emitter.Age / 0.15) * %s"):format(vis), sort = 1 }),
        L.emitter({ name = "NE_Shell", comment = "The frost shell: 7 crystals 70-105 cm fixed round the body, 45 %.", material = "gen_omatsu_flake", life = LIFE, count = 7,
          dur = DUR, camera = 45,
          spawn = { ("Position Particles.Position = hlsl { float3(cos(%s * 6.2832) * 42.0, sin(%s * 6.2832) * 42.0, 40.0 + %s * 140.0) * User.Scale };"):format(hash(1.3), hash(1.3), hash(2.9)) },
          update = { ("float Particles.SpriteRotation = hlsl { %s * 360.0 + Emitter.Age * 6.0 };"):format(hash(4.1)),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 105.0, frac(Particles.MaterialRandom * 17.3)) * User.Scale };"),
            L.color(rgb(SNOW, ("0.45 * saturate(Emitter.Age / 0.2) * %s"):format(vis), 0.8)) } }),
        snowfall({ name = "NE_Fall", comment = "5 flakes a second falling on it.", rate = 5, dur = DUR, r = 70, z = 230, size = { 10, 20 }, fall = 70, life = { 1.0, 1.3 },
          alpha = ("0.85 * %s"):format(vis) }),
      },
    })
  end

  -- W 冰山之襲 `a34e_iceberg` (at the target; radius 335). Strength 4: a round, snow-capped iceberg 260 cm comes down
  -- from 300 cm above in 0.2 s and stands 0.35 s; as it lands a white flash, crystals thrown out to the 335 edge, the
  -- snow ring of frost spreading to the edge on an indigo floor (on the ground, not a bright ring), snow dust rising
  -- and settling.
  E.a34e_iceberg = function(_)
    local edge = radius(335)
    local land = 0.2
    return L.system({
      name = "NS_gen_a34e_iceberg",
      comment = "A34 冰山之襲 (redesign 2026-11-16): the iceberg comes down, flash, crystals to the 335 edge, snow ring frost, snow dust; 1.2 s.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)" },
      dur = 1.6,
      bounds = ("box(%s, %s, -50.0, %s, %s, 600.0)"):format(-edge - 200, -edge - 200, edge + 200, edge + 200),
      emitters = {
        F.debug_range(335, 1.2),
        L.emitter({ name = "NE_Iceberg", comment = "The iceberg 260 cm: 420 -> 130 cm high in 0.2 s, stands, sinks and fades by 0.8 s.", material = "gen_omatsu_iceberg", life = 0.8, count = 1,
          dur = 1.6, camera = 30, sort = 2,
          update = { ("Position Particles.Position = hlsl { float3(0.0, 0.0, lerp(420.0, 130.0, saturate(Particles.Age / %s) * saturate(Particles.Age / %s)) - 50.0 * saturate((Particles.Age - 0.55) / 0.25)) * User.Scale };"):format(num(land), num(land)),
            "Vector2 Particles.SpriteSize = hlsl { float2(260.0, 260.0) * User.Scale };",
            "Color Particles.Color = hlsl { float4(1.0, 1.0, 1.0, saturate(Particles.Age / 0.05) * saturate((0.8 - Particles.Age) / 0.25)) };" } }),
        powder({ name = "NE_Gather", comment = "The wind-up: 4 snow puffs gathering 300 cm above, 120 -> 220 cm, as it forms (7.6 rhythm).", count = 4, place = L.pos(0, 0, 380), r = 60,
          from = 220, to = 120, life = { 0.22, 0.28 }, alpha = 0.45, dur = 1.6 }),
        F.shape({ name = "NE_Flash", comment = "White flash 260 cm as it lands, peaking 1.5 x.", material = "gen_shape_glow", at = land, z = 70, life = 0.12, count = 1, from = 220, to = 300, camera = 40,
          color = rgb(SNOW, ("%s * %s"):format(F.FADE, F.peak(0.03, 0.5, 0.025)), 0.6) }),
        F.light({ name = "NE_Light", comment = "The landing lights the ground: cold white 700 cm, 0.25 s.", at = land, z = 150, radius = 700, life = 0.25, color = { 0.75, 0.9, 1.0 }, k = 5.0 }),
        floor({ name = "NE_Floor", comment = "The indigo floor over the 335, 0.9 s.", d = edge * 2, at = land, life = 0.9, count = 1, dur = 1.6 }),
        -- o1h (acceptance-omatsu-o1g 中 3: at 280 the ring was wider than the screen, under her own feet, twice the
        -- iceberg's area read): edge * 1.0, out in its first 30 % and held there while it fades.
        yukiwa({ name = "NE_Ring", comment = "The snow ring of frost spreading out in 0.25 s, held, fading.", from = edge * 0.4, to = edge * 1.0, at = land, life = 0.85, count = 1,
          ease = "out", turn = 20, alpha = "0.9 * saturate(3.0 * (1.0 - Particles.NormalizedAge))", k = 1.5,
          size_expr = "saturate(Particles.NormalizedAge / 0.3)" }),
        F.fling({ name = "NE_Crystals", comment = "14 crystals thrown out to the edge, tumbling.", material = "gen_omatsu_flake", count = 14, at = land, z = 60, radius = 40, shape = "ring",
          speed = { edge * 1.6, edge * 2.4 }, up = 80, drag = 3.0, tumble = 240, keep = true, life = { 0.45, 0.6 }, size = { 34, 60 }, camera = 25, color = rgb(SNOW, F.FADE, 1.0) }),
        powder({ name = "NE_Dust", comment = "Snow dust: 7 puffs 150 -> 280 cm rising and settling, 35 % (o1: 60 % hid the target).", count = 7, at = land, r = edge * 0.45, z = 40, from = 150, to = 280, life = { 0.8, 1.1 },
          alpha = 0.35, up = 70, dur = 1.6 }),
      },
    })
  end

  -- W 緩速 `a34e_frost` (status on the slowed; loops). Strength 2, its own look (method 7.5, second review: no shared down
  -- arrows): a small snow ring of frost at the feet, two crystals a second drifting down the body.
  E.a34e_slow = function(_)
    return L.system({
      name = "NS_gen_a34e_slow",
      comment = "A34 冰山之襲 slow (redesign 2026-11-16): a small snow ring of frost at the feet, crystals drifting down; loops.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        crystal({ name = "NE_Frost", comment = "A frost crystal 120 cm lying at the feet, 60 % (no ring: a status).", hold = true, face = "ground", z = 6, from = 120, to = 120, life = 1.05, count = 1,
          loop = "Infinite", spin = 12, color = EDGE, k = 1.2, alpha = "0.6 * saturate(Emitter.Age / 0.2)", sort = 1 }),
        snowfall({ name = "NE_Fall", comment = "2 crystals a second drifting down the body.", rate = 2, loop = "Infinite", r = 45, z = 170, size = { 16, 26 }, fall = 90, life = { 1.2, 1.5 }, alpha = 0.8 }),
      },
    })
  end

  -- E 冰霜之息 `a34r_cast` (at her; +X the breath's way). Strength 2: cold gathering between her hands: a pale cyan
  -- crystal 50 -> 80 cm and 4 snow puffs.
  E.a34r_cast = function(_)
    return L.system({
      name = "NS_gen_a34r_cast",
      comment = "A34 冰霜之息 cast (redesign 2026-11-16): a crystal and snow puffs gathering between her hands; 0.5 s.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 300.0)",
      emitters = {
        glint({ name = "NE_Glint", comment = "A cold glint 90 cm between her hands, peaking 1.5 x.", x = 50, z = 110, d = 90 }),
        crystal({ name = "NE_Crystal", comment = "The crystal between her hands, 50 -> 80 cm.", x = 50, z = 110, from = 50, to = 80, open = 0.12, life = 0.4, spin = 50, edge = true }),
        F.fling({ name = "NE_Flakes", comment = "8 flakes thrown forward.", material = "gen_omatsu_flake", count = 8, x = 60, z = 110, radius = 20, speed = { 150, 320 }, drag = 3.0,
          tumble = 200, keep = true, life = { 0.3, 0.45 }, size = { 12, 22 }, camera = 25, color = rgb(SNOW, F.FADE, 0.9) }),
        powder({ name = "NE_Puffs", comment = "4 snow puffs 80 -> 140 cm at her hands, 45 %.", count = 4, place = L.pos(60, 0, 105), from = 80, to = 140, life = { 0.4, 0.55 }, alpha = 0.45, dur = 0.8 }),
      },
    })
  end

  -- E 冰霜之息 `a34r_breath` (the spray flying; faces its motion; 1200 at 1250 a second, its half width 150 -> 500 game
  -- units over the flight). Strength 3: a wall of snow the breath's width: snow puffs rolling at its front, a row of
  -- crystals tumbling at the front edge, snow left hanging behind, and a strip of frost crystals on the ground behind it
  -- (0.8 s).
  E.a34r_breath = function(_)
    local half = ("lerp(%s, %s, saturate(Emitter.Age / 0.96))"):format(num(radius(150)), num(radius(500)))
    local across = ("(Particles.MaterialRandom * 2.0 - 1.0) * %s"):format(half)
    local world_at = function(z) return ("Position Particles.Position = hlsl { Engine.Owner.Position + Engine.Owner.SystemYAxis * %s * User.Scale + float3(0.0, 0.0, %s) * User.Scale };"):format(across, num(z)) end
    return L.system({
      name = "NS_gen_a34r_breath",
      comment = "A34 冰霜之息 (redesign 2026-11-16): a widening wall of snow, crystals tumbling at the front, snow behind, frost on the ground; loops.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-1500.0, -1500.0, -50.0, 1500.0, 1500.0, 400.0)",
      emitters = {
        -- o1g (self-check of o1f, acceptance-omatsu-o1d 中 1 still there: 458-484 a white veil over the top of the screen cut
        -- by a straight line across it at y 688): the camera-facing glow, 900 cm wide, went into the floor. It lies on the
        -- floor now (renamed so DreamFX rebuilds it), and the snow puffs are lifted so their lower half stays above it.
        L.emitter({ name = "NE_GlowFlat", comment = "A pale cyan glow on the floor at the front, as wide as the breath, 30 %.", material = "gen_shape_glow", life = 1.05, count = 1, loop = "Infinite", dur = 1.0,
          face = "ground", spawn = { L.pos(30, 0, 12) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * 1.4 * User.Scale };"):format(half), L.color(rgb(EDGE, "0.3", 1.2)) } }),
        L.emitter({ name = "NE_Front", comment = "The front: 45 snow puffs a second across the width, 160 -> 280 cm, 0.3 s.", material = "gen_omatsu_snow", life = { 0.25, 0.35 }, rate = 45, loop = "Infinite",
          dur = 1.0, sort = -1,
          spawn = { ("Position Particles.Position = hlsl { float3(20.0, %s, 145.0) * User.Scale };"):format(across), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(160.0, 280.0, Particles.NormalizedAge) * User.Scale };",
            L.color(("float4(0.92, 0.96, 1.0, 0.45 * %s)"):format(F.PULSE)) } }),
        L.emitter({ name = "NE_Crystals", comment = "The front edge: 16 crystals a second tumbling, 40-70 cm, 0.3 s.", material = "gen_omatsu_flake", life = { 0.25, 0.35 }, rate = 16, loop = "Infinite",
          dur = 1.0, camera = 30,
          spawn = { ("Position Particles.Position = hlsl { float3(50.0, %s, 90.0) * User.Scale };"):format(across) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 220.0 };",
            "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 70.0, frac(Particles.MaterialRandom * 9.7)) * User.Scale };",
            L.color(rgb(SNOW, F.PULSE, 1.0)) } }),
        L.emitter({ name = "NE_Behind", comment = "Snow left hanging behind: 30 puffs a second, 200 -> 360 cm, 0.6 s, 35 %.", material = "gen_omatsu_snow", life = { 0.5, 0.7 }, rate = 30, loop = "Infinite",
          dur = 1.0, world = true, sort = -2,
          spawn = { world_at(185), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { F.noise(60, 2), F.SOLVE, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 30.0 };",
            "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(200.0, 360.0, Particles.NormalizedAge) * User.Scale };",
            L.color(("float4(0.92, 0.96, 1.0, 0.25 * %s)"):format(F.PULSE)) } }),
        L.emitter({ name = "NE_Frost", comment = "Frost on the ground behind: 24 crystals a second lying flat, 90-150 cm, 0.8 s.", material = "gen_omatsu_flake", life = 0.8, rate = 24, loop = "Infinite",
          dur = 1.0, world = true, face = "axis", sort = 1,
          spawn = { world_at(5), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);", "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Vector Particles.SpriteAlignment = hlsl { float3(cos(radians(Particles.SpriteRotation)), sin(radians(Particles.SpriteRotation)), 0.0) };",
            "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 150.0, frac(Particles.MaterialRandom * 9.7)) * User.Scale };",
            L.color(rgb(EDGE, "0.7 * saturate(Particles.Age / 0.05) * saturate(2.0 * (1.0 - Particles.NormalizedAge))", 1.5)) } }),
      },
    })
  end

  -- E 凍傷 `a34r_frost` (status on the frostbitten, damage each second; loops each second). Strength 2: each second one
  -- small crystal opening somewhere on the body (20 -> 50 cm) and a light snow on it.
  E.a34r_frostbite = function(_)
    return L.system({
      name = "NS_gen_a34r_frostbite",
      comment = "A34 凍傷 (redesign 2026-11-16): a small crystal opening on the body each second, light snow; loops.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        crystal({ name = "NE_Bloom", comment = "A crystal 20 -> 50 cm opening on the body each second.", count = 1, loop = "Infinite", from = 20, to = 50, open = 0.15, life = 0.6, spin = 40, edge = true,
          place = ("Position Particles.Position = hlsl { float3(cos(%s * 6.2832) * 30.0, sin(%s * 6.2832) * 30.0, 60.0 + %s * 100.0) * User.Scale };"):format(hash(1.9), hash(1.9), hash(3.7)),
          camera = 45 }),
        snowfall({ name = "NE_Fall", comment = "2 flakes a second falling on it.", rate = 2, loop = "Infinite", r = 40, z = 200, size = { 8, 16 }, fall = 70, life = { 1.4, 1.8 }, alpha = 0.7 }),
      },
    })
  end

  -- R 急速冷卻 `a34t_refresher` (at her as it starts). Strength 5: a big snow ring spreading under her (100 -> 520 cm)
  -- on an indigo floor, seven crystals opening one after another up her body, a white flash, crystals thrown up.
  E.a34t_refresher = function(_)
    return L.system({
      name = "NS_gen_a34t_refresher",
      comment = "A34 急速冷卻 start (redesign 2026-11-17): a big snow ring under her, crystals opening up her body, flash, crystals thrown up; 1.0 s.",
      props = { "Color Tint = (0.8, 0.92, 1.0, 1.0)" },
      dur = 1.4,
      bounds = "box(-400.0, -400.0, -20.0, 400.0, 400.0, 400.0)",
      emitters = {
        -- redesign 2026-11-17 (7.6 第 8 條, 巡檢: o1h 579～582 the floor read as a grey halo off to one side): fainter.
        floor({ name = "NE_Floor", comment = "Indigo floor 560 cm, 1.0 s, faint (45 %).", d = 560, life = 1.0, count = 1, dur = 1.4,
          curve = "0.45 * saturate(Particles.Age / 0.08) * saturate((1.0 - Particles.NormalizedAge) * 3.0)" }),
        crystal({ name = "NE_Frost", comment = "A big frost crystal opening under her, 100 -> 480 cm in 0.35 s (no ring: a self cast).", face = "ground", z = 6, from = 100, to = 480,
          open = 0.35, life = 1.0, count = 1, spin = 30, color = EDGE, k = 1.6, sort = 1, dur = 1.4 }),
        L.emitter({ name = "NE_Rise", comment = "7 crystals 50-110 cm opening one after another up her body, 0.06 s apart.", material = "gen_omatsu_flake", life = 0.8, count = 7, dur = 1.4, camera = 50,
          spawn = { ("Position Particles.Position = hlsl { float3(cos(%s * 1.8) * 85.0, sin(%s * 1.8) * 85.0, 30.0 + %s * 30.0) * User.Scale };"):format(ID, ID, ID) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 60.0 + Particles.NormalizedAge * 40.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(20.0, 50.0 + 10.0 * %s, saturate((Particles.Age - %s * 0.06) / 0.12)) * User.Scale };"):format(ID, ID),
            L.color(rgb(EDGE, ("step(%s * 0.06, Particles.Age) * saturate(2.5 * (1.0 - Particles.NormalizedAge))"):format(ID), 1.6)) } }),
        gather({ name = "NE_Gather", comment = "The wind-up: 16 flakes drawn into her chest from 260 cm over 0.35 s (7.6 rhythm).", n = 16, r = 260, z = 120, t = 0.35, size = 26 }),
        -- o1e (acceptance-omatsu-o1d 中 2: 590-612 a white fog covered her white kimono): the flash smaller and pale cyan, the
        -- powder pushed out past her and low, cyan-tinted and thinner, the rising crystals pale cyan and further out.
        F.shape({ name = "NE_Flash", comment = "Pale cyan flash 160 cm at 0.4 s, peaking 1.5 x.", material = "gen_shape_glow", at = 0.4, z = 120, life = 0.1, count = 1, from = 130, to = 170, camera = 40,
          color = rgb(EDGE, ("%s * %s"):format(F.FADE, F.peak(0.03, 0.5, 0.025)), 1.2) }),
        F.light({ name = "NE_Light", comment = "Cold white light 600 cm at the burst, 0.3 s.", at = 0.4, z = 160, radius = 600, life = 0.3, color = { 0.75, 0.9, 1.0 }, k = 5.0 }),
        powder({ name = "NE_PowderFlat", face = "ground", comment = "8 pale cyan snow puffs rolling out on the floor past her, 140 -> 260 cm, 22 % (o1g: lying flat; camera-facing at 15 cm they were cut by the floor, 604).", count = 8, at = 0.4, place = L.pos(0, 0, 12), r = 230, ring = true, from = 140, to = 260,
          life = { 0.7, 1.0 }, alpha = 0.22, out = { 150, 260 }, color = { 0.72, 0.88, 1.0 }, dur = 1.4 }),
        F.fling({ name = "NE_Up", comment = "12 crystals thrown up and out.", material = "gen_omatsu_flake", count = 12, at = 0.4, z = 150, radius = 30, speed = { 200, 380 }, up = 250, drag = 2.5,
          gravity = 300, tumble = 200, keep = true, life = { 0.6, 0.8 }, size = { 24, 44 }, camera = 25, color = rgb(SNOW, F.FADE, 1.0) }),
      },
    })
  end

  -- R 急速冷卻 `a34t_godray` (status on her for 22 s; loops). Strength 2: the 加賀梅鉢 crest in plum red over her head
  -- (method 7.5: a buff floats the crest), snow falling slowly round her, a small crystal turning at each hand.
  E.a34t_rapid_cool = function(_)
    return L.system({
      name = "NS_gen_a34t_rapid_cool",
      comment = "A34 急速冷卻 status (redesign 2026-11-16): the 加賀梅鉢 crest in plum red, slow snow round her, a crystal at each hand; loops.",
      props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 360.0)",
      emitters = {
        F.kamon({ clan = "omatsu", color = { 0.45, 0.0, 0.07 }, size = 64 }), -- o1: (0.95, 0.16, 0.3) and o1b: (0.72, 0.03, 0.12) read pink
        snowfall({ name = "NE_Fall", comment = "5 flakes a second falling slowly round her.", rate = 5, loop = "Infinite", r = 130, z = 250, size = { 10, 22 }, fall = 50, life = { 2.4, 3.0 }, alpha = 0.75 }),
        L.emitter({ name = "NE_Hands", comment = "A crystal 28 cm turning at each hand, pale cyan edged.", material = "gen_omatsu_flake", life = 1.05, count = 2, loop = "Infinite", dur = 1.0, camera = 40,
          spawn = { ("Position Particles.Position = hlsl { float3(20.0, (%s * 2.0 - 1.0) * 38.0, 105.0) * User.Scale };"):format("fmod(" .. ID .. ", 2.0)") },
          update = { "float Particles.SpriteRotation = hlsl { Emitter.Age * 60.0 };", "Vector2 Particles.SpriteSize = hlsl { float2(28.0, 28.0) * User.Scale };",
            L.color(rgb(SNOW, "0.9 * saturate(Emitter.Age / 0.3)", 1.0)) } }),
      },
    })
  end

  -- R 魔抗削減 `a34t_debuff` (status on an enemy she hit; loops). Strength 2: a small plum-red crystal circling the body
  -- at chest height (the status carries no stack count to the front end, so one crystal for any stacks).
  E.a34t_brittle = function(_)
    return L.system({
      name = "NS_gen_a34t_brittle",
      comment = "A34 魔抗削減 (redesign 2026-11-16): a small plum-red crystal circling the body; loops.",
      props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Plum", comment = "A plum-red crystal 34 cm circling at 60 cm, a turn each 2 s.", material = "gen_omatsu_flake", life = 1.05, count = 1, loop = "Infinite", dur = 1.0, camera = 40,
          update = { "Position Particles.Position = hlsl { float3(cos(Emitter.Age * 3.1416) * 60.0, sin(Emitter.Age * 3.1416) * 60.0, 140.0) * User.Scale };",
            "float Particles.SpriteRotation = hlsl { Emitter.Age * 90.0 };", "Vector2 Particles.SpriteSize = hlsl { float2(34.0, 34.0) * User.Scale };",
            L.color(rgb(PLUM, "0.95 * saturate(Emitter.Age / 0.2)", 1.0)) } }),
      },
    })
  end
end
