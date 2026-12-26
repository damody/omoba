-- B29 村上義清, redesigned 2026-11-13 (docs/character_pipeline/vfx-design/murakami.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: the great axe that splits the earth — the ground breaks,
-- heaves up in slabs and rolls out in dust. Weight above all; no thunder (that is 本多's), no fire. Brown rock and dust
-- are the body of every effect, amber light only in the broken seams (the earth's heat, not flame), rust red for the
-- armour-breaking aura, banner gold for morale. Signature: rock slabs heaving up round the blow (dark gen_shape_shard,
-- alpha over the ground, with an amber seam behind each) and dust rolling low. Every shape but the dust is
-- procedural (M_OmFxShape). b29w_stunned keeps the shared stun. r3 (review 2026-11-15): b29e_move_slow has its own
-- look (the ground sinking under the foe: 7.5, a hero's own skill never shows the shared arrow), the seams are wedge
-- cracks (gen_shape_bolt read as lightning, his card forbids thunder), the slabs sit on the floor, R channels in his own
-- look (fx_channel_murakami_yoshikiyo), his attack has a cut and a blow, W leaves cracks along its leap.
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = require("fx_gen.forms")

local function radius(units) return units * 100 / 78 end

local ROCK = { 0.13, 0.085, 0.05 } -- rock slabs and chips, alpha over the ground
local DARK = { 0.06, 0.04, 0.02 } -- the broken ground
local AMBER = { 4.0, 1.6, 0.35 } -- light in the seams
local RUST = { 3.2, 0.4, 0.15 } -- armour broken
local BANNER = { 4.0, 2.7, 0.7 } -- morale
local DUST = "float4(0.45, 0.37, 0.28, %s)" -- alpha-blended

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end
-- r5 (acceptance-murakami-r4 中 2, method 6.6): his dark layers never showed: gen_shape_dark's soft mask averages ~0.21.
-- Every broken-ground layer is the flat-topped gen_dark_flat (as 伊達's scorch, seen), 90 % or more, a cooler near
-- black so it parts from the warm floor; an area-wide shade keeps its own lighter alpha (o.light).
-- r5e (acceptance-murakami-r5d 中 1: blue-grey, his forbidden colour): gen_dark_flat now multiplies the floor
-- (M_OmFxDark), so SCORCHED is a warm scorched-brown multiplier, not a near-black colour.
local SCORCHED = { 0.5, 0.36, 0.24 }
local function dark(o)
  o.material = o.material or "gen_dark_flat"
  o.rgb = SCORCHED
  if not o.light then o.alpha = math.max(o.alpha or 0.9, 0.9) end
  return F.dark(o)
end

return function(E)
  local L = require("fx_gen.lib")
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"

  -- Per-slot fixed randoms (the same slot gets the same angle and height in every emitter that uses them, so a slab
  -- and its amber seam stand in one place). id: an hlsl expression of the particle's slot.
  local function hash(id, k) return ("frac(sin(float(%s) * %s) * 43758.5453)"):format(id, k) end

  -- Rock slabs heaving up on a ring: n slots at 360/n (jittered), r out, each a shard h tall (varied), rising in 0.07 s,
  -- held, sinking at the end of its life. o: name, comment, n, r, h, w, at, life, color, grow (size multiplier: the
  -- amber seam drawn behind is the same slab, larger), sort, camera.
  local function slabs(o)
    local id = "Particles.UniqueID"
    local a = ("radians(float(%s) * %s + %s * 25.0)"):format(id, L.num(360 / o.n), hash(id, "12.9898"))
    local hk = ("lerp(0.65, 1.0, %s)"):format(hash(id, "78.233"))
    local rise = "saturate(Particles.Age / 0.07) * saturate(5.0 * (1.0 - Particles.NormalizedAge))"
    -- r3 (review 2026-11-15: they floated at every height like paper darts): the centre rises with the size, so each
    -- slab's foot stays on the floor as it heaves up and sinks.
    return L.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_shape_slab", life = o.life, count = o.n, at = o.at, dur = o.dur or 1.6,
      camera = o.camera or 10, sort = o.sort,
      spawn = { ("Position Particles.Position = hlsl { float3(cos(%s) * %s, sin(%s) * %s, 0.0) * User.Scale };"):format(a, L.num(o.r), a, L.num(o.r)),
        ("float Particles.SpriteRotation = hlsl { (%s - 0.5) * 44.0 };"):format(hash(id, "39.346")) },
      update = { ("Position Particles.Position = hlsl { float3(cos(%s) * %s, sin(%s) * %s, %s * %s * %s) * User.Scale };"):format(a, L.num(o.r), a, L.num(o.r), L.num(o.h * 0.4), hk, rise),
        ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s * %s * %s * User.Scale };"):format(L.num(o.w or o.h * 0.8), L.num(o.h), hk, L.num(o.grow or 1.0), rise),
        L.color(o.color) } })
  end

  -- Short seams of amber light lying on the broken floor, radiating out: n slots, centred r out, len long. r3 (review
  -- 2026-11-15: gen_shape_bolt is a lightning zigzag, and his card forbids thunder): a wedge crack (gen_shape_shard
  -- lying flat), wide and short, dim, a dark wedge under it.
  local function seams(o)
    local id = "Particles.UniqueID"
    local deg = ("(float(%s) * %s + %s * 30.0)"):format(id, L.num(360 / o.n), hash(id, "4.898"))
    local function crack(name, comment, material, z, w, l, color, sort)
      return L.emitter({ name = name, comment = comment, material = material, life = o.life, count = o.n, at = o.at, dur = o.dur or 1.6, face = "ground", sort = sort,
        spawn = { ("Position Particles.Position = hlsl { float3(cos(radians(%s)) * %s, sin(radians(%s)) * %s, %s) * User.Scale };"):format(deg, L.num(o.r), deg, L.num(o.r), L.num(z)),
          ("float Particles.SpriteRotation = hlsl { %s + 90.0 };"):format(deg) },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * User.Scale };"):format(L.num(w), L.num(l)), L.color(color) } })
    end
    -- r3b (r3dbg: gen_shape_shard has a white core, the cracks read as gold crystals): the gap is a dark rock wedge
    -- (gen_shape_rock, no core) and only a thin amber seam glows down its middle.
    return table.concat({
      crack(o.name .. "Gap", o.comment .. " (the dark gap)", "gen_shape_rock", 12, o.len * 0.6, o.len, L.rgb(DARK[1], DARK[2], DARK[3], "0.85 * saturate(4.0 * (1.0 - Particles.NormalizedAge))"), -1),
      crack(o.name, o.comment, "gen_shape_streak_red", 13, o.len * 0.07, o.len * 0.8, rgb(AMBER, "saturate(4.0 * (1.0 - Particles.NormalizedAge)) * saturate(Particles.Age / 0.05)", 0.4 * (o.k or 1.0))),
    })
  end

  -- Dust rolling out low (ALICE T_Smoke_01, 4 x 4 crossfaded), alpha-blended.
  local function dust(o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_murakami_dust", life = o.life or { 0.8, 1.1 }, count = (not o.rate) and o.count or nil, rate = o.rate, loop = o.loop, at = o.at, dur = o.dur or 1.6, sort = -1,
      spawn = { L.pos(0, 0, o.z or 30), ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(o.r or 80)),
        ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(o.speed[1]), L.num(o.speed[2])),
        SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", F.SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from), L.num(o.to), L.S),
        L.color(DUST:format(L.num(o.alpha or 0.7) .. " * " .. F.PULSE)) } })
  end

  -- Rock chips thrown up, tumbling, falling.
  local function chips(o)
    return F.fling({ name = o.name, comment = o.comment, material = "gen_shape_rock", tumble = 720, keep = true, count = o.count, at = o.at, z = 20, radius = o.r or 50,
      shape = "ring", speed = o.speed or { 200, 500 }, up = o.up or 400, drag = 0.8, gravity = 2200, life = { 0.5, 0.75 }, size = o.size or { 18, 30 },
      color = rgb(ROCK, F.HOLD, 1.0 / 0.6) })
  end

  -- 7.6 精緻度 re-review (2026-11-17, design doc "自評"): the slam's peak drawn as amber rays round a small hot core (the
  -- earth's heat, never white fire), up in a frame, gone in 3; a short amber light low so the foes are lit; the air
  -- shaken round the shock (distort_ring, inner 0.55 masked); a far, sparse set of small chips (7.6: near dense, far
  -- sparse, sizes 3-4 x apart); dust that hangs low and settles after the blow (residue).
  local function peak(sfx, at, z, size, k)
    return table.concat({
      F.shape({ name = "NE_Core" .. sfx, comment = ("Hot amber core %d cm, 2 frames (7.6: 20 %% of the rays)."):format(math.floor(size * 0.2)), material = "gen_shape_glow", at = at, z = z, camera = 40,
        life = 0.066, from = size * 0.2, to = size * 0.24, color = rgb({ 4.0, 2.6, 1.2 }, F.FADE, k) }),
      F.flare({ name = "NE_Rays" .. sfx, comment = ("Amber rays %d cm, up in a frame, gone in 3."):format(size), at = at, z = z, camera = 50, size = size, color = AMBER, k = 1.5 * k }), -- r6b: 0.7 did not read on the light floor
    })
  end
  local function far_chips(o)
    return F.fling({ name = o.name, comment = ("%d small chips 6-12 cm flung far, tumbling (7.6: far and sparse)."):format(o.count), material = "gen_shape_rock", tumble = 900, keep = true, count = o.count, at = o.at,
      z = 20, radius = o.r or 40, shape = "ring", speed = { 600, 900 }, up = 500, drag = 0.6, gravity = 2200, life = { 0.6, 0.85 }, size = { 6, 12 },
      color = rgb(ROCK, F.HOLD, 1.0 / 0.6) })
  end
  local function settle(o)
    return dust({ name = o.name, comment = ("%d puffs of dust hanging low after the blow and settling, %d -> %d cm, 1.2-1.6 s."):format(o.count, o.from, o.to), count = o.count, at = o.at or 0.3,
      r = o.r, speed = { 20, 60 }, from = o.from, to = o.to, life = { 1.2, 1.6 }, alpha = 0.55, z = 20, dur = 2.4 })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- An earth slam at the system's origin, the real radius r (hero-cm): the floor broken dark, amber seams radiating,
  -- rock slabs heaving up on a ring (an amber seam glowing behind each), a dust ring rolling out to the edge, chips
  -- thrown up, the shock ring to the edge and the edge held (an area may draw its edge). n: slabs.
  local function quake(name, comment, r, n, k)
    local edge = r * 2
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      dur = 2.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 600.0)"):format(-r - 200, -r - 200, r + 200, r + 200),
      emitters = {
        F.debug_range(math.floor(r * 78 / 100 + 0.5)),
        dark({ name = "NE_Broken", comment = "The floor broken dark round the axe, 75 %, 1.3 s.", from = r * 0.9, to = r * 1.0, life = 1.3, alpha = 0.75, rgb = DARK, z = 12 }),
        dark({ name = "NE_Shade", light = true, comment = "The whole area pressed darker, 50 %, 0.9 s (r5: 35 % never read).", from = edge * 0.95, to = edge, life = 0.9, alpha = 0.5, rgb = DARK, z = 12 }),
        seams({ name = "NE_Seams", comment = "7 short seams of amber light radiating from the axe, 0.9 s (r1: half-radius-long ones read as lightning).", n = 7, r = r * 0.16, len = r * 0.24, life = 0.9, k = 0.7 * k }),
        -- r6 (7.6 re-review): the untextured strike flash became the peak, a hot core inside amber rays; a short amber
        -- light; the air shaken round the shock.
        peak("", 0, 40, 340, k),
        F.light({ name = "NE_Light", comment = "Amber earth-light, low, so the foes in the area are lit, 0.2 s.", z = 60, radius = r * 1.6, life = 0.2, color = { 1.0, 0.55, 0.2 }, k = 3.0 * k }),
        F.shape({ name = "NE_Heat", comment = "The air shaken round the slam (inner 0.55 masked), 260 -> 560 cm, 0.25 s.", material = "gen_distort_ring", z = 40, life = 0.25, count = 1,
          from = 260, to = 560, ease = "out", camera = 20, color = "float4(1.0, 1.0, 1.0, " .. F.PULSE .. ")" }),
        slabs({ name = "NE_Slabs", comment = ("%d rock slabs 140 cm heaving up out of the floor on a ring half-way out, held, sinking, 0.9 s (r2: amber shards behind them read as darts)."):format(n), n = n, r = r * 0.5, h = 140, life = 0.9, sort = 2,
          color = rgb(ROCK, "1.0", 1.0 / 0.6) }),
        F.shape({ name = "NE_Shock", comment = "Shock ring 150 cm -> the edge in 0.32 s.", material = "gen_shape_ring", face = "ground", z = 6, life = 0.32, from = 150, to = edge,
          ease = "out", rot = "random", color = rgb(AMBER, F.FADE, 0.8 * k) }),
        F.shape({ name = "NE_Edge", comment = "Edge ring at the real radius, held 0.7 s.", material = "gen_shape_ring", face = "ground", z = 7, life = 0.7, at = 0.15, from = edge * 0.97,
          to = edge, rot = "random", color = rgb(AMBER, F.HOLD, 0.7 * k) }),
        dust({ name = "NE_Dust", comment = "14 dust puffs rolling out low to the edge.", count = 14, at = 0.04, r = 90, speed = { r * 0.9, r * 1.4 }, from = 150, to = 190 }),
        chips({ name = "NE_Chips", comment = "12 rock chips thrown up, tumbling and falling.", count = 12, r = r * 0.4 }),
        far_chips({ name = "NE_ChipsFar", count = 6, r = r * 0.3 }),
        settle({ name = "NE_Settle", count = 10, r = r * 0.6, from = 160, to = 190 }),
      },
    })
  end
  E.b29w_earthshock = function(_) return quake("NS_gen_b29w_earthshock",
    "B29 動地斧 (redesign 2026-11-13): broken dark floor, amber seams, 12 rock slabs heaving up, shock and edge at 550, dust rolling out, chips; 1.3 s.", radius(550), 12, 1.0) end
  E.b29e_quake = function(_) return quake("NS_gen_b29e_quake",
    "B29 震地斧 landing (redesign 2026-11-13): broken dark floor, amber seams, 10 rock slabs heaving up, shock and edge at 500, dust rolling out, chips; 1.3 s.", radius(500), 10, 0.85) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29e_thunderclap` (W 震地斧: the take-off; he lands 0.15 s later and slams 0.2 s after take-off). Strength 2: the
  -- ground pushed away under his feet — a dust kick, a small dark scuff and a few chips. No light: the slam is the beat.
  -- r3 (review 2026-11-15: a leap must leave something on its way; the scuff and kick were not seen): the package plays
  -- it at the start now, unattached, toward the landing (User.To): 3 cracked footfalls along the way, a bigger, darker
  -- scuff and kick.
  E.b29e_leap = function(_)
    local WAY = "normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0))"
    local LEN = "length((User.To - Engine.Owner.Position).xy)"
    local step = ("Engine.Owner.Position + %s * %s * (0.25 + 0.25 * fmod(float(Particles.UniqueID), 3.0)) + float3(0.0, 0.0, %%s) * User.Scale"):format(WAY, LEN)
    return L.system({
      name = "NS_gen_b29e_leap",
      comment = "B29 震地斧 take-off (redesign 2026-11-13, r3): dark scuff and dust kicked out where he pushed off, 3 cracked footfalls along the leap; 0.8 s. No light: the landing slam is the beat.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)", F.TRACER_PROPS[1] },
      dur = 1.2,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        dark({ name = "NE_Scuff", comment = "Dark scuff 260 cm where he pushed off, 0.9 s.", from = 240, to = 280, life = 0.9, alpha = 0.75, rgb = DARK, z = 12 }),
        dust({ name = "NE_Kick", comment = "12 dust puffs kicked out from his feet.", count = 12, r = 50, speed = { 300, 560 }, from = 130, to = 190, life = { 0.7, 0.9 }, alpha = 0.8 }),
        L.emitter({ name = "NE_Steps", comment = "3 cracked footfalls 150 cm along the leap, dark, 0.9 s (r5: flat-topped gen_dark_flat, 92 %, 6.6).", material = "gen_dark_flat", life = 0.9, count = 3, dur = 1.2, world = true, face = "ground", sort = -1,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(step:format("12.0")), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 150.0 * User.Scale };", L.color(L.rgb(SCORCHED[1], SCORCHED[2], SCORCHED[3], "0.92 * " .. F.HOLD)) } }),
        L.emitter({ name = "NE_StepCracks", comment = "A thin amber seam in each footfall (r3b: a shard read as a gold crystal).", material = "gen_shape_streak_red", life = 0.7, count = 3, dur = 1.2, world = true, face = "ground",
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(step:format("13.0")), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(8.0, 80.0) * User.Scale };", L.color(rgb(AMBER, "0.5 * " .. F.HOLD, 0.6)) } }),
        chips({ name = "NE_Chips", comment = "6 chips.", count = 6, r = 30, speed = { 150, 350 }, up = 380, size = { 14, 24 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29e_aura_glow` (破軍靈光 on him, 8 s: foes within 800 lose armour). Strength 2, 8 s on him: an aura, so its
  -- edge may be drawn at the real 800 — a faint rust ring; at his feet rust seams breathing; a rust mote rising now and
  -- then. Quiet: it rides along with every fight he jumps into.
  E.b29e_breaker = function(_)
    local edge = radius(800) * 2
    return L.system({
      name = "NS_gen_b29e_breaker",
      comment = "B29 破軍靈光 on him (redesign 2026-11-13): faint rust edge at the real 800, rust seams breathing at his feet, rust motes; loops.",
      props = { "Color Tint = (1.0, 0.25, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        F.debug_range(800, 1.0, true),
        F.shape({ name = "NE_Edge", comment = "Faint rust edge at the aura's real radius (800), breathing.", material = "gen_shape_ring", face = "ground", z = 5, life = 1.0, rate = 1.5,
          loop = "Infinite", from = edge * 0.99, to = edge, rot = "random", color = rgb(RUST, "0.35 * " .. F.PULSE) }),
        dark({ name = "NE_Shade", light = true, comment = "Dark 240 cm at his feet, 60 % (r5: 35 % never read; a passive, so not full).", from = 240, to = 240, life = 1.0, rate = 2, loop = "Infinite", alpha = 0.6, rgb = DARK, z = 12, curve = "0.8 + 0.2 * " .. F.PULSE }),
        L.emitter({ name = "NE_Seams", comment = "Rust wedge cracks at his feet, 6 a second, breathing (r3: bolts read as lightning; r3b: thin seams, no white core).", material = "gen_shape_streak_red", life = 0.9, rate = 6, loop = "Infinite", dur = 1.0, face = "ground",
          spawn = { L.pos(0, 0, 4), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 60.0, DiscCoverage = 1.0);", SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(7.0, 60.0) * %s };"):format(L.S), L.color(rgb(RUST, "0.6 * " .. F.PULSE)) } }),
        F.fling({ name = "NE_Motes", comment = "3 rust motes a second rising.", rate = 3, loop = "Infinite", shape = "ring", radius = 60, z = 10, speed = { 5, 15 }, up = 140, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 5, 22 }, color = rgb(RUST, F.FADE, 1.2) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29e_armor_ring` (the armour broken on each foe in his aura; refreshed every 0.5 s, gone 1 s after it leaves).
  -- Strength 1, many at once: its armour cracking — two rust shards splitting apart at the chest now and then, dark
  -- chips falling off. No ring (it is on a unit).
  E.b29e_armor_break = function(_)
    return L.system({
      name = "NS_gen_b29e_armor_break",
      comment = "B29 armour broken (redesign 2026-11-13): rust shards splitting at the chest, dark chips falling off; loops, lean. No ring.",
      props = { "Color Tint = (0.9, 0.15, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_SplitL", comment = "Rust shard 60 cm tilted left, about once a second.", material = "gen_shape_shard", life = 0.5, rate = 1.0, loop = "Infinite", x = 0, y = 12,
          z = 110, camera = 40, from = 60, to = 60, w = 0.5, rot = -20,
          color = rgb(RUST, F.HOLD) }),
        F.shape({ name = "NE_SplitR", comment = "Rust shard 60 cm tilted right.", material = "gen_shape_shard", life = 0.5, rate = 1.0, loop = "Infinite", x = 0, y = -12, z = 110,
          camera = 40, from = 60, to = 60, w = 0.5, rot = 20, color = rgb(RUST, F.HOLD) }),
        F.fling({ name = "NE_Chips", comment = "3 dark chips a second falling off.", material = "gen_shape_rock", tumble = 400, keep = true, rate = 3, loop = "Infinite", z = 110, radius = 25,
          speed = { 30, 90 }, up = 40, drag = 1.0, gravity = 900, life = { 0.4, 0.6 }, size = { 10, 18 }, color = rgb(ROCK, F.HOLD, 1.0 / 0.6) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29r_morale_glow` (士氣提升: every ally within 600 of him, always). Strength 1 and less: it never ends and sits
  -- on the whole team. A faint banner-gold breath at the feet and one gold mote rising now and then.
  E.b29r_morale = function(_)
    return L.system({
      name = "NS_gen_b29r_morale",
      comment = "B29 士氣提升 on allies (redesign 2026-11-13): faint gold breath at the feet, a gold mote now and then; loops, the leanest. No ring.",
      props = { "Color Tint = (1.0, 0.7, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 300.0)",
      emitters = {
        -- 2026-11-16 user review (item 11): the murakami crest floating over the head while the buff lasts.
        F.kamon({ clan = "murakami", z = 255, size = 68, color = { 1.0, 0.5, 0.1 } }), -- r5 (acceptance-murakami-r4 中 1: at 225 the name plate hid its lower half, thin on the stone road): higher, bigger
        F.shape({ name = "NE_Breath", comment = "Gold glow 150 cm on the floor, breathing, 2 s each.", material = "gen_shape_glow", face = "ground", z = 4, life = 2.0, rate = 0.8,
          loop = "Infinite", from = 140, to = 160, color = rgb(BANNER, "0.4 * " .. F.PULSE) }),
        F.fling({ name = "NE_Motes", comment = "1.5 gold motes a second rising.", rate = 1.5, loop = "Infinite", shape = "ring", radius = 45, z = 30, speed = { 5, 15 }, up = 160,
          drag = 1.0, life = { 0.6, 0.9 }, size = { 4, 20 }, color = rgb(BANNER, F.FADE, 1.2) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29t_strike_fall` (R 大地震撼: one of 45-59 strikes, every 0.1 s at a random point round the target; it lands
  -- 0.45 s after the cue with a wave of 340). Strength 2 each, ten in the air at once. 0-0.45 s: a rock coming down
  -- with an amber streak behind it and its shadow growing on the floor; 0.45 s: the landing — amber flash, 5 slabs
  -- heaving, 3 dust puffs, the shock ring to the real 340 edge. (The old one landed at 0.1 s, 0.35 s before the hit.)
  E.b29t_rockfall = function(_)
    local r = radius(340)
    local edge = r * 2
    local T = 0.45
    local fall = ("saturate(Particles.Age / %s)"):format(L.num(T))
    return L.system({
      name = "NS_gen_b29t_rockfall",
      comment = "B29 大地震撼 strike (redesign 2026-11-13): rock falling 0.45 s with an amber streak and growing shadow; landing: flash, 5 slabs, dust, shock to the 340 edge; 1.2 s, lean.",
      props = { "Color Tint = (1.0, 0.35, 0.1, 1.0)" },
      dur = 2.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 1000.0)"):format(-r - 150, -r - 150, r + 150, r + 150),
      emitters = {
        F.debug_range(340, 1.2),
        -- The fall.
        -- r5e (acceptance-murakami-r5d 中 2: ten strikes in the air at once laid a falling shadow and a broken floor each,
        -- ~11 dark discs over the whole screen): no falling shadow; the broken floor is short (below).
        L.emitter({ name = "NE_Rock", comment = "A rock 90 cm falling from 800 cm, landing at 0.45 s.", material = "gen_shape_rock", life = T, count = 1, dur = 1.4, camera = 20, sort = 2,
          spawn = { L.pos(0, 0, 800), SPIN },
          update = { ("Position Particles.Position = hlsl { float3(0.0, 0.0, 800.0 * (1.0 - %s * %s) + 40.0) * User.Scale };"):format(fall, fall),
            ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 400.0 };"),
            ("Vector2 Particles.SpriteSize = hlsl { float2(70.0, 90.0) * %s };"):format(L.S), L.color(rgb(ROCK, "1.0", 1.0 / 0.6)) } }),
        L.emitter({ name = "NE_Streak", comment = "Amber streak 40 x 180 cm above the falling rock.", material = "gen_shape_streak", life = T, count = 1, dur = 1.4, camera = 15, sort = 1,
          spawn = { L.pos(0, 0, 900) },
          update = { ("Position Particles.Position = hlsl { float3(0.0, 0.0, 800.0 * (1.0 - %s * %s) + 130.0) * User.Scale };"):format(fall, fall),
            ("Vector2 Particles.SpriteSize = hlsl { float2(40.0, 180.0) * %s };"):format(L.S), L.color(rgb(AMBER, "0.6 * " .. fall, 0.8)) } }),
        -- The landing.
        -- r6 (7.6 re-review): the untextured landing flash became the peak; a short amber light; far chips; dust settling.
        peak("", T, 30, 260, 1.0), -- r6b: 200 / 0.85 did not read
        F.light({ name = "NE_Light", comment = "Landing: amber light 400 cm, 0.15 s.", at = T, z = 60, radius = 400, life = 0.15, color = { 1.0, 0.55, 0.2 }, k = 2.0 }),
        dark({ name = "NE_Broken", comment = "Landing: broken floor 180 cm, 0.3 s (r5e: 260 cm for 0.7 s, about 3 at once).", at = T, from = 170, to = 190, life = 0.3, alpha = 0.6, rgb = DARK, z = 12 }),
        slabs({ name = "NE_Slabs", comment = "Landing: 2 rock slabs heaving up out of the floor (r2: 5 with amber shards, ten strikes at once filled the screen).", n = 2, r = 70, h = 100, at = T, life = 0.6, sort = 2, color = rgb(ROCK, "1.0", 1.0 / 0.6) }),
        F.shape({ name = "NE_Shock", comment = "Landing: shock ring 100 cm -> the 340 edge in 0.25 s.", material = "gen_shape_ring", face = "ground", z = 5, at = T, life = 0.25,
          from = 100, to = edge, ease = "out", rot = "random", color = rgb(AMBER, F.FADE, 0.6) }),
        dust({ name = "NE_Dust", comment = "Landing: 3 dust puffs.", count = 3, at = T, r = 40, speed = { 200, 380 }, from = 110, to = 160, life = { 0.6, 0.8 }, alpha = 0.6 }),
        far_chips({ name = "NE_ChipsFar", count = 3, at = T, r = 30 }),
        settle({ name = "NE_Settle", count = 2, at = T + 0.2, r = 60, from = 130, to = 170 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b29e_move_slow` (W 震地斧's slow on each foe). r3 (review 2026-11-15: the shared down-arrows in blue; 7.5: a hero's
  -- own skill never shows the shared arrow). Strength 1, while it lasts: the ground sunk under its feet — a dark
  -- broken patch, a rock chip settling now and then, a low breath of dust. No arrow, no blue.
  E.b29e_sink = function(_)
    return L.system({
      name = "NS_gen_b29e_sink",
      comment = "B29 震地斧 slow on a foe (2026-11-15, r3): the ground sunk under its feet, dark broken patch, chips settling, low dust; loops.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 200.0)",
      emitters = {
        -- r3b: gen_shape_dark discs in this loop did not show on the unit; the soft dark the shared slow uses does.
        L.ground({ name = "NE_Sunk", comment = "Dark sunk ground 280 cm under its feet, 85 % (r3b: 170 hid under the selection ring).", material = "gen_dark_flat", life = 0.1, rate = 10, -- r5: flat-topped, 92 %, cooler (6.6)
          loop = "Infinite", dur = 1.0, from = 300, to = 300, z = 12, sort = -1, color = L.rgb(SCORCHED[1], SCORCHED[2], SCORCHED[3], "0.92") }),
        F.fling({ name = "NE_Chips", comment = "2 rock chips a second settling round the feet.", material = "gen_shape_rock", tumble = 300, keep = true, rate = 3, loop = "Infinite", z = 40,
          radius = 70, shape = "ring", speed = { 10, 40 }, up = 60, drag = 1.0, gravity = 900, life = { 0.4, 0.6 }, size = { 16, 26 }, color = rgb(ROCK, F.HOLD, 1.0 / 0.6) }),
        dust({ name = "NE_Dust", comment = "2 low puffs of dust a second.", rate = 2, loop = "Infinite", dur = 1.0, r = 60, speed = { 20, 60 }, from = 110, to = 160, life = { 0.8, 1.0 }, alpha = 0.5, z = 15 }),
      },
    })
  end

  -- `fx_channel_murakami_yoshikiyo` (R 大地震撼's channel on him; the front end looks up fx_channel_<hero> first). r3
  -- (review 2026-11-15: the shared teal channel glow sat on his chest). Strength 2, while he channels: amber light in
  -- the seams at his axe hands, the ground at his feet breaking dark, dust rising low, wedge cracks opening round him.
  E.b29t_channel = function(_)
    return L.system({
      name = "NS_gen_b29t_channel",
      comment = "B29 大地震撼 channel on him (2026-11-15, r3; r5): amber seams cracking open over his whole body on a dark of their own, rock chips lifting off the ground round him, amber glow at the axe hands, the ground broken dark at his feet, low dust, wedge cracks opening; loops.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 300.0)",
      emitters = {
        -- r5 (acceptance-murakami-r4 中 3, 7.5: the ultimate on him is his alone; r3-r4 only a glow at the hands): the earth's
        -- light breaking out of him as out of the ground, on a dark of its own, and the ground's rocks rising round him.
        L.emitter({ name = "NE_BodyShade", comment = "10 dark patches a second on his body, 45 cm, 60 %: the dark the seams read on.", material = "gen_shape_dark", life = { 0.35, 0.5 },
          rate = 10, loop = "Infinite", gpu = true, camera = 22, sort = 1,
          spawn = { L.ON_BODY, SPIN }, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(45.0, 45.0) * %s };"):format(L.S),
            L.color("float4(0.04, 0.03, 0.03, 0.6 * sin(Particles.NormalizedAge * 3.14159))") } }),
        L.emitter({ name = "NE_BodySeams", comment = "22 amber seams a second cracking open over his body, 8 x 44 cm, flickering out.", material = "gen_shape_streak_red", life = { 0.25, 0.4 },
          rate = 22, loop = "Infinite", gpu = true, camera = 26, sort = 2,
          spawn = { L.ON_BODY, SPIN }, update = { ("Vector2 Particles.SpriteSize = hlsl { float2(8.0, 44.0) * (0.6 + 0.8 * frac(Particles.MaterialRandom * 13.7)) * %s };"):format(L.S),
            L.color(rgb(AMBER, "saturate(3.0 * (1.0 - Particles.NormalizedAge))", 0.8)) } }),
        F.fling({ name = "NE_Lift", comment = "5 rock chips a second lifting off the ground round him, hanging, 18-30 cm.", material = "gen_shape_rock", tumble = 120, keep = true, rate = 5, loop = "Infinite",
          shape = "ring", radius = 120, z = 10, speed = { 5, 20 }, up = 160, drag = 2.0, life = { 0.9, 1.2 }, size = { 18, 30 }, color = rgb(ROCK, F.HOLD, 1.0 / 0.6) }),
        F.shape({ name = "NE_Hands", comment = "Amber glow 80 cm at the axe hands, breathing.", material = "gen_shape_glow", x = 30, z = 100, camera = 30, life = 1.0, rate = 2, loop = "Infinite",
          from = 80, to = 100, color = rgb(AMBER, "0.55 * " .. F.PULSE) }),
        L.ground({ name = "NE_Broken", comment = "Ground broken dark 460 cm at his feet, 75 % (r3b: 300 hid under the channel ring; gen_shape_dark did not show in the loop).", material = "gen_dark_flat", life = 0.1, rate = 10, -- r5: flat-topped, 92 %, cooler (6.6)
          loop = "Infinite", dur = 1.0, from = 460, to = 460, z = 12, sort = -1, color = L.rgb(SCORCHED[1], SCORCHED[2], SCORCHED[3], "0.92") }),
        L.emitter({ name = "NE_Cracks", comment = "Thin amber seams opening round his feet, 3 a second.", material = "gen_shape_streak_red", life = 0.8, rate = 3, loop = "Infinite", dur = 1.0, face = "ground",
          spawn = { L.pos(0, 0, 4), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 170.0, DiscCoverage = 0.3);", SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(7.0, 70.0) * %s };"):format(L.S), L.color(rgb(AMBER, "0.5 * " .. F.PULSE, 0.6)) } }),
        dust({ name = "NE_Dust", comment = "2 low dust puffs a second.", rate = 2, loop = "Infinite", dur = 1.0, r = 90, speed = { 30, 80 }, from = 110, to = 160, life = { 0.8, 1.0 }, alpha = 0.4, z = 15 }),
      },
    })
  end

  -- His attack (fx_swing_murakami_yoshikiyo / fx_strike_murakami_yoshikiyo, fx_family.lua). r3 (review 2026-11-15: his
  -- attack had no look). Strength 1: the axe's heavy arc from the hand to the foe, dust-brown with an amber edge; the
  -- blow: the floor broken dark at the foe, 3 chips, a low dust puff, a small amber flash.
  E.b29_swing = function(_)
    local WAY = "normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0))"
    local LEN = "clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 300.0 * User.Scale)"
    local function arc(name, comment, material, w, life, color, sort)
      local mid = ("Engine.Owner.Position + %s * %s * 0.5 * saturate(Particles.Age / 0.05) + float3(0.0, 0.0, 70.0) * User.Scale"):format(WAY, LEN)
      return L.emitter({ name = name, comment = comment, material = material, life = life, count = 1, at = 0.1, dur = 0.5, world = true, face = "axis", camera = 10, sort = sort,
        spawn = { ("Position Particles.Position = hlsl { %s };"):format(mid) },
        update = { ("Position Particles.Position = hlsl { float3(0.0, 0.0, 0.0) + %s };"):format(mid), ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(WAY),
          "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);", ("Vector2 Particles.SpriteSize = hlsl { float2(%s * User.Scale, %s * saturate(Particles.Age / 0.05)) };"):format(L.num(w), LEN), L.color(color) } })
    end
    return L.system({
      name = "NS_gen_b29_swing",
      comment = "B29 attack swing (2026-11-15, r3): the axe's heavy arc from the hand to the foe, dust brown with an amber edge, 0.1 s late, 0.2 s.",
      props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)", F.TRACER_PROPS[1] },
      dur = 0.5,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        arc("NE_Dust", "Dust-brown band 60 cm wide along the blow, 0.25 s.", "gen_shape_streak", 60, 0.25, L.rgb(0.35, 0.27, 0.18, "0.7 * " .. F.FADE), -1),
        arc("NE_Edge", "Amber edge 14 cm on it, 0.18 s.", "gen_shape_streak", 14, 0.18, rgb(AMBER, F.FADE, 0.55)),
      },
    })
  end
  E.b29_strike = function(_)
    return L.system({
      name = "NS_gen_b29_strike",
      comment = "B29 attack strike (2026-11-15, r3): floor broken dark at the foe, 3 chips, a low dust puff, small amber flash; 0.5 s.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      dur = 0.8,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        dark({ name = "NE_Broken", comment = "Floor broken dark 240 cm, 0.5 s (r3b: 150 hid under the selection ring).", from = 230, to = 250, life = 0.5, alpha = 0.7, rgb = DARK, z = 12 }),
        -- r6 (7.6 re-review): the untextured flash became a small peak in amber rays (an attack stays light).
        peak("", 0, 70, 90, 0.6),
        chips({ name = "NE_Chips", comment = "3 chips.", count = 3, r = 30, speed = { 120, 260 }, up = 300, size = { 12, 20 } }),
        dust({ name = "NE_Dust", comment = "2 low dust puffs.", count = 2, r = 30, speed = { 100, 200 }, from = 90, to = 130, life = { 0.5, 0.7 }, alpha = 0.55, z = 15 }),
      },
    })
  end
end
