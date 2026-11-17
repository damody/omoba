-- B32 上杉謙信, redesigned 2026-11-13 (docs/character_pipeline/vfx-design/kenshin.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: stillness, then one clean, heavy stroke — cold ice and holy
-- gold. Few moves, each one weighty and clean. Ice blue-white is the body of every effect (highlights run to white),
-- pale gold only for the holy part (the brand, the avatar), deep indigo for the dark (never pure black). Signature: the
-- ice shard (gen_shape_shard, sharp at any size) and the gold dharma wheel (gen_shape_wheel). No smoke, no bubbles, no
-- up-arrows (a stun is not a buff). Every shape is procedural (M_OmFxShape).
--
-- r4 (review 2026-11-15, acceptance-kenshin.md): the colours came down (the old ice ran to 1.2-2.4 additive and read
-- white; method 7.5: keep the bright parts near 1 over a dark base), the W path is drawn from where he set off to where
-- he lands (the package plays it at the start now), Q leaves a line on its path (its cast), his attacks have their own
-- cut (and Bishamonten's while the avatar lasts), Q's haste and the rally have their own looks (not the shared arrow),
-- the brand's wheel no longer blinks.
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = require("fx_gen.forms")

-- rgb() multiplies by 0.6: these give ice (0.54, 0.84, 1.26), ice highlight (1.02, 1.17, 1.32), gold (1.14, 0.69, 0.15).
-- r4dbg: (0.72, 1.0, 1.26) ice read white on the bright floor and (1.29, 0.96, 0.36) gold read cream.
local FROST = { 0.9, 1.4, 2.1 } -- ice blue
local ICE = { 1.7, 1.95, 2.2 } -- the white of the ice's highlights
local GOLD = { 1.9, 1.15, 0.25 } -- Bishamonten's gold
local INDIGO = { 0.04, 0.07, 0.16 } -- the dark under the ice

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

return function(E)
  local L = require("fx_gen.lib")

  -- The way from the system to User.To on the floor (world cm) and its length, for the lines drawn along a move or a blow.
  local WAY = "normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0))"
  local function span(lo, hi) return ("clamp(length((User.To - Engine.Owner.Position).xy), %s * User.Scale, %s * User.Scale)"):format(L.num(lo), L.num(hi)) end

  -- A line lying along the way from the owner to User.To (a blade's cut, a dash's trace), drawn in the world. o: name,
  -- comment, material, w (width), lo/hi (the shortest and longest it draws, hero cm), from (where it starts along the
  -- way, 0-1 of the length), z, at, life, grow (s to reach full length), color, camera, sort.
  local function line(o)
    local len = span(o.lo or 60, o.hi or 320)
    local grow = o.grow and ("saturate(Particles.Age / %s)"):format(L.num(o.grow)) or "1.0"
    local from = L.num(o.from or 0)
    local mid = ("Engine.Owner.Position + %s * %s * (%s + (1.0 - %s) * 0.5 * %s) + float3(0.0, 0.0, %s) * User.Scale"):format(WAY, len, from, from, grow, L.num(o.z or 60))
    return L.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_shape_streak", life = o.life, count = 1, at = o.at, dur = o.dur or 0.6,
      world = true, face = "axis", camera = o.camera or 10, sort = o.sort,
      spawn = { ("Position Particles.Position = hlsl { %s };"):format(mid) },
      update = { ("Position Particles.Position = hlsl { float3(0.0, 0.0, 0.0) + %s };"):format(mid),
        ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(WAY), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
        ("Vector2 Particles.SpriteSize = hlsl { float2(%s * User.Scale, %s * (1.0 - %s) * %s) };"):format(L.num(o.w), len, from, grow),
        L.color(o.color) } })
  end

  -- Ice spikes standing round a point: n slots at angles 360/n apart, r out, each a shard h tall leaning out a little,
  -- respawned every `life` and crossfaded, so the crust holds still while the status lasts. o: name, comment, n, r, h,
  -- w, k, rate, life, loop.
  local function crust(o)
    local slot = ("(fmod(float(Particles.UniqueID), %d.0) * %s + Particles.MaterialRandom * 20.0)"):format(o.n, L.num(360 / o.n))
    local hold = "saturate(6.0 * Particles.NormalizedAge) * saturate(6.0 * (1.0 - Particles.NormalizedAge))"
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_shard", life = o.life or 1.0, rate = o.rate, count = o.count, loop = o.loop,
      dur = 1.0, camera = 25,
      spawn = { ("Position Particles.Position = hlsl { float3(cos(radians(%s)) * %s, sin(radians(%s)) * %s, %s) * %s };")
        :format(slot, L.num(o.r), slot, L.num(o.r), L.num(o.h * 0.42), L.S),
        ("float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 36.0 };") },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * lerp(0.75, 1.0, frac(Particles.MaterialRandom * 7.3)) * %s };")
        :format(L.num(o.w or o.h * 0.34), L.num(o.h), L.S),
        L.color(rgb(FROST, (o.loop and hold or F.HOLD), o.k or 1.0)) } })
  end

  -- A burst of ice shards, tumbling out and falling. o: name, comment, count, z, speed, size, k, at.
  local function shatter(o)
    return F.fling({ name = o.name, comment = o.comment, material = "gen_shape_shard", count = o.count, at = o.at, z = o.z, radius = 10,
      speed = o.speed, up = o.up or 120, drag = 2.0, gravity = 900, tumble = 300, keep = true, size = o.size, life = o.life or { 0.3, 0.45 },
      color = rgb(o.col or FROST, F.HOLD, o.k or 0.8), camera = 40 })
  end

  -- The dharma wheel's spokes (r4dbg: gen_shape_wheel alone, a rim of segments and ticks, read as a reticle or a clock
  -- face): 4 streaks across the wheel, 45 degrees apart, 8 spokes, turning with it. o: name, comment, z, camera, sort,
  -- from/to (the wheel's size), ease, life, at, spin (degrees a second), w (spoke width), color.
  local function spokes(o)
    local curve = o.ease == "out" and F.EASE_OUT or F.AGE
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_streak", life = o.life, count = 4, at = o.at, dur = 1.0, camera = o.camera, sort = o.sort,
      spawn = { L.pos(0, 0, o.z) },
      update = { ("float Particles.SpriteRotation = hlsl { fmod(float(Particles.UniqueID), 4.0) * 45.0 + Particles.Age * %s };"):format(L.num(o.spin or 0)),
        ("Vector2 Particles.SpriteSize = hlsl { float2(%s, lerp(%s, %s, %s) * 0.92) * %s };"):format(L.num(o.w or 6), L.num(o.from), L.num(o.to or o.from), curve, L.S),
        L.color(o.color) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32w_frostbite_projectile` (Q 神斬 frost bolt in flight, 5000 speed). Strength 3. An ice lance: a frost tracer along
  -- its motion, a white head and frost motes left behind. No fire, no big glow. (The cast teleports him onto the target
  -- in the same tick, so the bolt is hardly seen: b32w_dash, played where he set off, shows the way.)
  E.b32w_bolt = function(_)
    return L.system({
      name = "NS_gen_b32w_bolt",
      comment = "B32 神斬 frost bolt (redesign 2026-11-13): ice lance tracer along its motion, white head, frost motes left behind; loops.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Lance", comment = "Ice lance 26 x 200 cm along the owner's motion.", material = "gen_shape_shard", life = 0.05, rate = 40, loop = "Infinite",
          face = "axis", camera = 20, spawn = { L.pos(-50, 0, 0) },
          update = { "Vector Particles.SpriteAlignment = hlsl { normalize(Engine.Owner.Velocity + float3(0.0001, 0.0, 0.0)) };",
            "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            ("Vector2 Particles.SpriteSize = hlsl { float2(26.0, 200.0) * %s };"):format(L.S), L.color(rgb(FROST, "1.0", 1.2)) } }),
        F.shape({ name = "NE_Head", comment = "White head 60 cm.", material = "gen_shape_glow", life = 0.05, rate = 30, loop = "Infinite", camera = 25, from = 60, to = 50,
          color = rgb(ICE, "1.0") }),
        F.fling({ name = "NE_Motes", comment = "18 frost motes a second left behind.", rate = 18, loop = "Infinite", world = true, radius = 10, speed = { 10, 60 }, drag = 2.0,
          life = { 0.2, 0.35 }, size = { 4, 16 }, color = rgb(FROST, F.FADE, 1.2) }),
        F.shape({ name = "NE_Trail", comment = "A frost glow 70 cm left behind, 25 a second, 0.3 s (7.6: residue; no smoke for him).", material = "gen_shape_glow", rate = 25, loop = "Infinite",
          world = true, life = 0.3, from = 70, to = 40, camera = 15, color = rgb(FROST, "0.5 * " .. F.FADE, 0.8) }),
      },
    })
  end

  -- `b32w_dash` (Q 神斬: played by the package where he set off, unattached, toward the target). r4 (review
  -- 2026-11-15: Q is a teleport and left nothing on its way, the bolt is hardly seen): the way from where he stood to his
  -- target cut in the air: an ice-white line at chest height drawn out in 0.06 s, a wider ice glow under it, ice shards
  -- left hanging along it, indigo under the line; 0.45 s. r5: as the cast's look (cast_b32_divine_slash) it had no
  -- length: the cast cue plays when he already stands at the target (OM_CUE_CAST_TO from = to).
  E.b32w_dash = function(_)
    local shards = ("Engine.Owner.Position + %s * %s * Particles.MaterialRandom + float3(0.0, 0.0, 40.0 + 60.0 * frac(Particles.MaterialRandom * 9.7)) * User.Scale"):format(WAY, span(60, 900))
    return L.system({
      name = "NS_gen_b32w_dash",
      comment = "B32 神斬 dash (redesign 2026-11-15, r5): the way from where he stood to the target cut in the air: ice-white line, ice glow, ice shards hanging on it, indigo under; 0.45 s.",
      props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)", F.TRACER_PROPS[1] },
      dur = 0.8,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        line({ name = "NE_Shade", comment = "Indigo 160 cm wide on the floor under the way, 0.45 s.", material = "gen_shape_dark", w = 160, lo = 60, hi = 900, z = 4, life = 0.45,
          grow = 0.06, sort = -1, camera = 0, color = L.rgb(INDIGO[1], INDIGO[2], INDIGO[3], "0.45 * " .. F.HOLD) }),
        line({ name = "NE_Glow", comment = "Ice glow 70 cm wide along the way at chest height, 0.3 s.", material = "gen_shape_glow", w = 70, lo = 60, hi = 900, z = 60, life = 0.3,
          grow = 0.06, sort = -1, color = rgb(FROST, "0.5 * " .. F.FADE, 0.8) }),
        line({ name = "NE_Line", comment = "Ice-white line 14 cm wide along the way at chest height, drawn out in 0.06 s, 0.25 s.", w = 14, lo = 60, hi = 900, z = 60, life = 0.25,
          grow = 0.06, color = rgb(ICE, F.FADE, 1.0) }),
        L.emitter({ name = "NE_Shards", comment = "10 ice shards 16-36 cm left hanging along the way, 0.35 s.", material = "gen_shape_shard", life = { 0.25, 0.4 }, count = 10, dur = 0.8,
          world = true, camera = 20,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(shards), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 60.0 };" },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(0.4, 1.0) * lerp(16.0, 36.0, frac(Particles.MaterialRandom * 3.1)) * User.Scale };",
            L.color(rgb(FROST, F.HOLD, 0.9)) } }),
      },
    })
  end

  -- `b32w_frostbite` (Q stun, 0.5-2 s) and `b32e_frozen` (W stun, 0.2-0.8 s). The strike, once: shards bursting out,
  -- a white flash and a cut (gen_shape_arc) 0.08 s. While it lasts: an ice crust of shards standing round the feet,
  -- still; deep indigo pressed under it. No ring: only an area draws one. k scales the whole (W is smaller and thinner).
  local function frozen(name, comment, k)
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        -- The strike (once).
        F.shape({ name = "NE_Flash", comment = "Once: white flash 150-200 cm, peaking 1.5 x (7.6).", material = "gen_shape_glow", z = 100, camera = 40, life = 0.12, from = 150 * k, to = 200 * k,
          color = rgb(ICE, ("%s * %s"):format(F.FADE, F.peak(0.03, 0.5, 0.025))) }),
        F.light({ name = "NE_Light", comment = "Once: an ice light, 0.15 s (7.6).", z = 120, radius = 380 * k, life = 0.15, color = { 0.6, 0.85, 1.0 }, k = 4.0 }),
        F.shape({ name = "NE_Cut", comment = "Once: a clean cut 220 cm across it, 0.09 s.", material = "gen_shape_arc", z = 110, camera = 45, life = 0.09, from = 200 * k,
          to = 240 * k, rot = -35, color = rgb(ICE, F.FADE, 1.2) }),
        shatter({ name = "NE_Shatter", comment = "Once: 8 ice shards bursting out.", count = math.floor(8 * k + 0.5), z = 90, speed = { 220, 420 }, size = { 14 * k, 34 * k } }),
        -- While it lasts.
        F.dark({ name = "NE_Shade", comment = "Deep indigo 190 cm under it.", from = 190 * k, to = 190 * k, life = 1.0, rate = 2, loop = "Infinite", alpha = 0.55, rgb = INDIGO,
          curve = "0.8 + 0.2 * " .. F.PULSE }),
        crust({ name = "NE_Crust", comment = "Ice crust: 5 shards 70-130 cm standing round the feet, held still.", n = 5, r = 46 * k, h = 130 * k, rate = 6, life = 1.0,
          loop = "Infinite", k = 0.85 }),
        F.fling({ name = "NE_Rime", comment = "3 frost glints a second rising off the crust, wandering (7.6: residue).", material = "gen_shape_glow", tumble = 1, rate = 3, loop = "Infinite",
          shape = "ring", radius = 40 * k, z = 30, speed = { 5, 15 }, up = 80, drag = 1.0, noise = 40, life = { 0.6, 0.9 }, size = { 8, 8 }, color = rgb(ICE, F.FADE, 0.9) }),
      },
    })
  end
  E.b32w_frozen = function(_) return frozen("NS_gen_b32w_frozen", "B32 神斬 stun (redesign 2026-11-13): once a cut, flash and ice shards; then an ice crust round the feet, indigo; loops.", 1.0) end
  E.b32e_frozen = function(_) return frozen("NS_gen_b32e_frozen", "B32 神閃 stun (redesign 2026-11-13): once a cut, flash and ice shards; then a thinner ice crust, indigo; loops.", 0.75) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32e_ice_path` (W 神閃: he flashes to the point and the path behind him freezes). Strength 4. Ice spikes thrust up
  -- along the path one after another, from where he set off to where he lands, over 0.3 s (the speed of the flash),
  -- then break and fade; ice spikes and a white flash where he lands; indigo pressed under the path.
  -- r4 (review 2026-11-15: a fixed 900 cm path drawn behind him ran 40 % past where he set off; one row 42 cm wide did not
  -- show the 212-unit path; the landing ring was smaller than its 200 units; the frost glints read as bulbs): the package
  -- plays the cue at the start now (at = "start", unattached, facing the point), so the path is from the system to User.To,
  -- its real length; three rows of spikes across the path's width (its hit radius 212 units = 272 hero cm), the landing
  -- spikes on the landing radius (200 units = 256 hero cm), ice chips for the glints.
  E.b32e_path = function(_)
    local N, ROWS = 30, 3
    local LEN = span(60, 1400)
    local t = ("(floor(float(Particles.UniqueID) / %d.0) / %d.0)"):format(ROWS, N / ROWS - 1)
    local row = ("(fmod(float(Particles.UniqueID), %d.0) - 1.0)"):format(ROWS)
    local function along(z)
      return ("Engine.Owner.Position + %s * %s * saturate(%s + sin(Particles.MaterialRandom * 173.0) * 0.03) + float3(-%s.y, %s.x, 0.0) * (%s * 200.0 + cos(Particles.MaterialRandom * 241.0) * 45.0) * User.Scale + float3(0.0, 0.0, %s) * User.Scale")
        :format(WAY, LEN, t, WAY, WAY, row, L.num(z))
    end
    local grow = ("saturate((Particles.Age - %s * 0.3) / 0.06)"):format(t)
    local land = ("Engine.Owner.Position + %s * %s"):format(WAY, LEN)
    local debug_end = os.getenv("OM_FX_DEBUG_RANGE") == "1" and L.emitter({ name = "NE_DebugLand", comment = "DEBUG: the landing's real radius, 200 units.", material = "gen_shape_debug_ring",
      life = 1.5, count = 1, dur = 1.2, world = true, face = "ground", sort = -1,
      spawn = { ("Position Particles.Position = hlsl { %s + float3(0.0, 0.0, 12.0) * User.Scale };"):format(land) },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * User.Scale };"):format(L.num(200 * 100 / 78 * 2 / (1 - 0.01))), L.color(L.rgb(4.0, 0.0, 4.0, "1.0")) } }) or ""
    return L.system({
      name = "NS_gen_b32e_path",
      comment = "B32 神閃 ice path (redesign 2026-11-13, r4): three rows of ice spikes thrust up along the real path one after another over 0.3 s, then break; indigo under the path; ice spikes on the landing radius and a flash where he lands; 1.1 s.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)", F.TRACER_PROPS[1] },
      loop = "Once", dur = 1.2,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        line({ name = "NE_Shade", comment = "Indigo 540 cm wide (the path's width) under the whole path, 1.0 s.", material = "gen_shape_dark", w = 540, lo = 60, hi = 1400, z = 4,
          life = 1.0, dur = 1.2, sort = -1, camera = 0, color = L.rgb(INDIGO[1], INDIGO[2], INDIGO[3], "0.4 * " .. F.HOLD) }),
        L.emitter({ name = "NE_Spikes", comment = "30 ice spikes 42 x 140 cm in three rows 200 cm apart across the path (its radius 272), rising one after another (0.3 s start to end), held, then gone.", material = "gen_shape_shard",
          life = 0.9, count = N, dur = 1.2, camera = 20, world = true,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(along(55)), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 40.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(42.0, 140.0) * lerp(0.7, 1.0, frac(Particles.MaterialRandom * 5.1)) * %s * User.Scale };"):format(grow),
            L.color(rgb(FROST, "saturate(4.0 * (1.0 - Particles.NormalizedAge))", 0.9)) } }),
        L.emitter({ name = "NE_Chips", comment = "24 ice chips 10-20 cm lying along the path, glinting once (r3: soft glow dots read as bulbs).", material = "gen_shape_shard", life = { 0.25, 0.4 },
          count = 24, dur = 1.2, camera = 15, world = true,
          spawn = { ("Position Particles.Position = hlsl { Engine.Owner.Position + %s * %s * Particles.MaterialRandom + float3(-%s.y, %s.x, 0.0) * sin(Particles.MaterialRandom * 97.0) * 230.0 * User.Scale + float3(0.0, 0.0, 12.0) * User.Scale };")
            :format(WAY, LEN, WAY, WAY), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(0.5, 1.0) * lerp(10.0, 20.0, frac(Particles.MaterialRandom * 4.3)) * User.Scale };",
            L.color(rgb(ICE, F.FADE, 0.7)) } }),
        L.emitter({ name = "NE_Land", comment = "Where he lands, at 0.3 s: 8 ice spikes 40 -> 110 cm thrust up on the landing radius (200 units).", material = "gen_shape_shard", life = 0.5,
          count = 8, at = 0.3, dur = 1.2, camera = 20, world = true,
          spawn = { ("Position Particles.Position = hlsl { %s + float3(cos(float(Particles.UniqueID) * 0.785 + Particles.MaterialRandom * 0.3) * 256.0, sin(float(Particles.UniqueID) * 0.785 + Particles.MaterialRandom * 0.3) * 256.0, 45.0) * User.Scale };"):format(land),
            "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 40.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(0.35, 1.0) * lerp(40.0, 110.0, %s) * User.Scale };"):format(F.EASE_OUT), L.color(rgb(FROST, F.HOLD, 0.9)) } }),
        L.emitter({ name = "NE_LandFlash", comment = "Where he lands, at 0.3 s: white flash 200 cm.", material = "gen_shape_glow", life = 0.14, count = 1, at = 0.3, dur = 1.2, camera = 40, world = true,
          spawn = { ("Position Particles.Position = hlsl { %s + float3(0.0, 0.0, 90.0) * User.Scale };"):format(land) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(170.0, 220.0, Particles.NormalizedAge) * User.Scale };"), L.color(rgb(ICE, F.FADE, 0.9)) } }),
        F.debug_range(212),
        debug_end,
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32r_frost_burst` (神陣: each foe within 650 when he is struck, many at once). Strength 2, lean: a small cold
  -- flash and 4 ice chips; 0.3 s. No ring (there may be ten at once).
  E.b32r_burst = function(_)
    return L.system({
      name = "NS_gen_b32r_burst",
      comment = "B32 神陣 frost burst on each foe (redesign 2026-11-13): small cold flash, 4 ice chips; 0.3 s, lean.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Cold flash 110 cm, peaking 1.4 x (7.6).", material = "gen_shape_glow", z = 100, camera = 40, life = 0.12, from = 90, to = 120,
          color = rgb(FROST, ("%s * %s"):format(F.FADE, F.peak(0.03, 0.4, 0.025)), 1.1) }),
        shatter({ name = "NE_Chips", comment = "4 ice chips.", count = 4, z = 100, speed = { 160, 300 }, size = { 10, 24 }, life = { 0.2, 0.3 } }),
        F.shape({ name = "NE_Frost", comment = "Frost on the floor 150 cm, 0.35 s (7.6: ground).", material = "gen_shape_glow", face = "ground", z = 5, life = 0.35, from = 120, to = 160, ease = "out",
          color = rgb(FROST, "0.6 * " .. F.FADE, 0.8) }),
        F.fling({ name = "NE_Rime", comment = "4 frost glints drifting up (7.6: residue).", material = "gen_shape_glow", tumble = 1, count = 4, z = 80, radius = 30, speed = { 20, 60 }, up = 90,
          drag = 1.5, noise = 40, life = { 0.4, 0.6 }, size = { 8, 8 }, color = rgb(ICE, F.FADE, 0.9) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32d_brand` (X 軍神: the war god's brand on a foe, 5 s: silenced, weaker, slower). Strength 3: who is marked must
  -- read. Once: a gold wheel stamped down over its head. While it lasts: a gold dharma wheel standing behind its head
  -- like a halo, turning slowly, indigo under it (no ring on the floor: only an area draws one).
  -- r4 (review 2026-11-15): the wheel blinked out at 1.3-1.5 s (one particle a second crossfaded, each starting at
  -- angle 0) and stood over the name and the health bar like a reticle, near cream on the bright floor: one wheel now
  -- lives the whole status (count 1, 6 s, 40 degrees a second), behind its body at 105 cm (r4dbg: at 150 it still sat on the bar), gold over an
  -- indigo disc. (Lying flat it is a ring on the floor's plane, which only an area may draw: fx_gen_test.)
  E.b32d_brand = function(_)
    return L.system({
      name = "NS_gen_b32d_brand",
      comment = "B32 軍神 brand (redesign 2026-11-13, r4): once a gold wheel stamped down; then one gold dharma wheel behind its head the whole status, indigo; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 340.0)",
      emitters = {
        F.shape({ name = "NE_Stamp", comment = "Once: gold wheel 220 -> 100 cm stamped down on it, 0.25 s.", material = "gen_shape_wheel", z = 105, camera = -10, sort = -1, life = 0.25,
          from = 220, to = 100, ease = "out", color = rgb(GOLD, F.FADE, 1.1) }),
        -- r12 (acceptance-kenshin-r11 中 2: no peak, the sparks not seen): as the stamp lands (0.25 s) the wheel pops to 1.3 x
        -- and back in 2 frames, gold rays, 8 ice crystals flung off its rim, a gold frost mark at the feet.
        F.shape({ name = "NE_StampPop", comment = "Once: the wheel 130 -> 100 cm in 2 frames as it lands.", material = "gen_shape_wheel", at = 0.25, z = 105, camera = -10, sort = -1, life = 0.07,
          from = 130, to = 100, color = rgb(GOLD, F.FADE, 1.6) }),
        F.flare({ name = "NE_StampFlare", comment = "Once: gold rays 220 cm as it lands, 3 frames.", at = 0.25, z = 105, camera = 30, size = 220, color = { 2.4, 1.5, 0.35 }, k = 0.8 }),
        F.fling({ name = "NE_StampShards", comment = "Once: 8 ice crystals 10-34 cm flung off the rim as it lands, tumbling.", material = "gen_shape_shard", tumble = 540, keep = true, count = 8, at = 0.25,
          z = 105, shape = "ring", radius = 50, speed = { 250, 480 }, up = 60, drag = 3.0, life = { 0.3, 0.45 }, size = { 10, 34 }, color = rgb(ICE, F.FADE, 0.9), camera = 40 }),
        F.shape({ name = "NE_StampMark", comment = "Once: gold frost ferns 220 cm at its feet as it lands, 0.5 s.", material = "gen_kenshin_frost_fern", face = "ground", z = 6, at = 0.25, life = 0.5,
          from = 160, to = 230, ease = "out", rot = "random", color = rgb(GOLD, F.FADE, 1.0) }),
        F.dark({ name = "NE_Shade", comment = "Indigo 150 cm under it.", from = 150, to = 150, life = 1.0, rate = 2, loop = "Infinite", alpha = 0.45, rgb = INDIGO,
          curve = "0.8 + 0.2 * " .. F.PULSE }),
        F.shape({ name = "NE_WheelShade", comment = "Indigo 120 cm behind the wheel, so the gold reads on a bright floor, the whole status.", material = "gen_shape_dark", z = 105, camera = -14,
          count = 1, life = 6.0, from = 120, to = 120, sort = -2, color = L.rgb(INDIGO[1], INDIGO[2], INDIGO[3], "0.35 * saturate(8.0 * Particles.Age)") }),
        F.shape({ name = "NE_Wheel", comment = "One gold dharma wheel 100 cm behind its body the whole status, 40 degrees a second (r3: one a second crossfaded blinked; it stood over the bar).", material = "gen_shape_wheel",
          z = 105, camera = -12, sort = -1, count = 1, life = 6.0, from = 100, to = 100, rot = 0, spin = 240, color = rgb(GOLD, "saturate(8.0 * Particles.Age)", 1.15) }),
        spokes({ name = "NE_Spokes", comment = "Its 8 spokes, turning with it.", z = 105, camera = -13, sort = -1, life = 6.0, from = 100, spin = 40, w = 4,
          color = rgb(GOLD, "0.8 * saturate(8.0 * Particles.Age)", 1.0) }),
      },
    })
  end

  -- `b32d_rally` (X passive: every ally's buff after a hero kill, 5 s, stacking). Strength 1 (it may be on the whole
  -- team): pale gold motes rising round the body, a faint gold breath at the feet. r4 (review 2026-11-15): it showed the
  -- shared up-arrow.
  E.b32d_rally = function(_)
    return L.system({
      name = "NS_gen_b32d_rally",
      comment = "B32 越後之龍 rally (2026-11-15, r4): pale gold motes rising round the body, faint gold at the feet; loops, quiet.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        F.fling({ name = "NE_Motes", comment = "5 gold motes a second rising round the body.", rate = 5, loop = "Infinite", shape = "ring", radius = 50, z = 20, speed = { 5, 15 },
          up = 110, drag = 1.0, life = { 0.6, 0.9 }, size = { 5, 12 }, color = rgb(GOLD, F.FADE, 1.0) }),
        F.shape({ name = "NE_Feet", comment = "Faint gold 120 cm at the feet, breathing.", material = "gen_shape_glow", face = "ground", z = 5, life = 1.0, rate = 2, loop = "Infinite",
          from = 110, to = 130, color = rgb(GOLD, "0.25 * " .. F.PULSE) }),
      },
    })
  end

  -- `b32w_haste` (Q: +attack speed 8 s on him). Strength 1: cold at his sword arm, quick frost motes; quiet (it is
  -- under every attack of the next 8 s). r4 (review 2026-11-15): it showed the shared up-arrow.
  E.b32w_haste = function(_)
    return L.system({
      name = "NS_gen_b32w_haste",
      comment = "B32 神斬 haste (2026-11-15, r4): a faint ice glow at his sword arm, quick frost motes flicking off; loops, quiet.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_Arm", comment = "Faint ice glow 60 cm at the sword arm, breathing.", material = "gen_shape_glow", x = 25, y = 30, z = 95, camera = 30, life = 1.0, rate = 2,
          loop = "Infinite", from = 55, to = 65, color = rgb(FROST, "0.35 * " .. F.PULSE) }),
        F.fling({ name = "NE_Motes", comment = "8 frost motes a second flicking off the arm.", rate = 8, loop = "Infinite", x = 25, y = 30, z = 95, radius = 15, speed = { 60, 140 },
          up = 30, drag = 3.0, life = { 0.15, 0.25 }, size = { 4, 9 }, color = rgb(ICE, F.FADE, 0.9) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- His attack (fx_swing_uesugi_kenshin / fx_strike_uesugi_kenshin, scripts/fx_family.lua). r4 (review 2026-11-15: his
  -- attack had no look). Strength 1: a clean ice-white cut from the hand to the foe at chest height, 0.16 s; the blow a
  -- small ice flash and two chips. Bishamonten's (fx_swing_b32t_orb while the avatar lasts): a wider ice cut with a gold
  -- edge and gold sparks where it lands.
  local function swing(name, comment, k, gold)
    local emitters = {
      line({ name = "NE_Glow", comment = "Ice glow under the cut, same line, 0.2 s.", material = "gen_shape_glow", w = 60 * k, lo = 60, hi = 320, z = 60, at = 0.1, life = 0.2,
        grow = 0.04, sort = -1, camera = 8, dur = 0.5, color = rgb(gold and GOLD or FROST, "0.45 * " .. F.FADE, 0.8) }),
      line({ name = "NE_Cut", comment = "Ice-white cut from the hand to the foe at chest height, growing forward, 0.1 s late (r4: at 0.18 it came 2 frames after the hit), 0.16 s.", w = 20 * k, lo = 60, hi = 320, z = 60, at = 0.1,
        life = 0.16, grow = 0.04, dur = 0.5, color = rgb(ICE, F.FADE, 1.0) }),
    }
    if gold then
      -- r8 (review 2026-11-15, r7: Bishamonten's cut was the same white line, only wider; its gold glow and sparks hid
      -- under the shared fx_hit star): a gold cut 3x the width round the white one, 0.28 s, and the sparks bigger and
      -- longer, thrown out past the star, with a gold afterglow lingering along the cut after the star is gone (r9: a wheel on the foe read as a reticle).
      emitters[#emitters + 1] = line({ name = "NE_GoldCut", comment = "Gold cut 60 cm wide round the white one, 0.28 s.", w = 60, lo = 60, hi = 320, z = 60, at = 0.1,
        life = 0.28, grow = 0.04, dur = 0.6, sort = -1, camera = 9, color = rgb(GOLD, F.FADE, 1.0) })
      -- r9 (review r8: a gold wheel flashed on the foe read as a lock-on reticle): a gold afterglow lingering along the
      -- cut instead, 0.45 s, after the shared star is gone.
      emitters[#emitters + 1] = line({ name = "NE_Afterglow", comment = "Gold afterglow 36 cm wide lingering along the cut, 0.45 s.", material = "gen_shape_glow", w = 36, lo = 60, hi = 320,
        z = 60, at = 0.16, life = 0.45, dur = 0.8, sort = -1, camera = 9, color = rgb(GOLD, "0.7 * " .. F.FADE, 1.0) })
      emitters[#emitters + 1] = L.emitter({ name = "NE_Sparks", comment = "Gold sparks where the cut lands, 12, 0.3-0.45 s, thrown out past the shared star.", material = "gen_shape_glow", life = { 0.3, 0.45 }, count = 12, at = 0.14,
        dur = 0.5, world = true, camera = 30,
        spawn = { ("Position Particles.Position = hlsl { Engine.Owner.Position + %s * %s + float3(0.0, 0.0, 70.0) * User.Scale };"):format(WAY, span(60, 320)),
          "Vector Particles.Velocity = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.6) * lerp(300.0, 600.0, frac(Particles.MaterialRandom * 7.7)) * User.Scale };" },
        update = { F.SOLVE, "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(16.0, 30.0, frac(Particles.MaterialRandom * 3.3)) * (1.0 - Particles.NormalizedAge) * User.Scale };",
          L.color(rgb(GOLD, F.FADE, 1.0)) } })
    end
    return L.system({ name = name, comment = comment, props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)", F.TRACER_PROPS[1] }, dur = 0.5,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)", emitters = emitters })
  end
  E.b32_swing = function(_) return swing("NS_gen_b32_swing", "B32 attack swing (2026-11-15, r4): an ice-white cut from the hand to the foe at chest height, 0.16 s.", 1.0, false) end
  -- 2026-11-16 user review ("近戰不應該有彈道射出"): his plain attack has no look of its own (b32_swing / b32_strike are
  -- no longer played), and Bishamonten's cut no longer runs from the hand to the foe (a line across the gap read as a
  -- shot): a gold crescent and a white one in front of his hand, camera-facing, gold sparks off it; 0.25 s. The front end
  -- plays it at the hand (its XY at his height) while the avatar lasts, without flight.
  E.b32t_swing = function(_)
    local at = ("Position Particles.Position = hlsl { Engine.Owner.Position + %s * 70.0 * User.Scale + float3(0.0, 0.0, 60.0) * User.Scale };"):format(WAY)
    return L.system({
      name = "NS_gen_b32t_swing",
      comment = "B32 毘沙門天 attack swing (2026-11-16): a gold crescent 120 -> 150 cm and a white one in front of his hand, 60 up, gold sparks; 0.25 s. No line to the foe.",
      props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)", F.TRACER_PROPS[1] },
      dur = 0.6,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.shape({ name = "NE_Glint", comment = "An ice glint 70 cm at his hand, peaking 1.5 x (7.6: core).", material = "gen_shape_glow", place = at, world = true, camera = 48, life = 0.1,
          from = 60, to = 70, color = rgb(ICE, ("%s * %s"):format(F.FADE, F.peak(0.025, 0.5, 0.02)), 0.8) }),
        F.shape({ name = "NE_GoldArc", comment = "Gold crescent 120 -> 150 cm before his hand, 0.2 s (review 2026-11-16: 240 cm at 90 up read as a blow on the foe's head).", material = "gen_shape_arc", place = at, world = true, camera = 45, life = 0.2,
          from = 120, to = 150, rot = 35, spin = 30, color = rgb(GOLD, F.FADE, 1.0) }),
        F.shape({ name = "NE_WhiteArc", comment = "White-ice crescent 90 -> 110 cm inside it, 0.14 s.", material = "gen_shape_arc", place = at, world = true, camera = 46, life = 0.14,
          from = 90, to = 110, rot = 35, spin = 30, color = rgb(ICE, F.FADE, 1.0) }),
        L.emitter({ name = "NE_Sparks", comment = "8 gold sparks off the crescent.", material = "gen_shape_glow", life = { 0.2, 0.32 }, count = 8, dur = 0.6, world = true, camera = 30,
          spawn = { at, "Vector Particles.Velocity = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.6) * lerp(250.0, 450.0, frac(Particles.MaterialRandom * 7.7)) * User.Scale };" },
          update = { F.SOLVE, "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(12.0, 22.0, frac(Particles.MaterialRandom * 3.3)) * (1.0 - Particles.NormalizedAge) * User.Scale };",
            L.color(rgb(GOLD, F.FADE, 1.0)) } }),
        L.emitter({ name = "NE_Rime", comment = "4 frost glints left where the cut was, drifting down (7.6: residue).", material = "gen_shape_glow", life = { 0.4, 0.6 }, count = 4, at = 0.06, dur = 0.8,
          world = true, camera = 30,
          spawn = { at, "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);" },
          update = { F.noise(40, 3), "GravityForce(Gravity = (0.0, 0.0, -60.0));", F.SOLVE,
            "Vector2 Particles.SpriteSize = hlsl { float2(8.0, 8.0) * (1.0 - 0.5 * Particles.NormalizedAge) * User.Scale };", L.color(rgb(ICE, F.FADE, 0.9)) } }),
      },
    })
  end
  E.b32_strike = function(_)
    return L.system({
      name = "NS_gen_b32_strike",
      comment = "B32 attack strike (2026-11-15, r4): small ice flash at the chest, two ice chips; 0.2 s.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      dur = 0.4,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Ice flash 60 cm at the chest, 0.08 s.", material = "gen_shape_glow", z = 60, camera = 40, life = 0.08, from = 50, to = 65, color = rgb(ICE, F.FADE, 0.9) }),
        shatter({ name = "NE_Chips", comment = "2 ice chips.", count = 2, z = 60, speed = { 160, 260 }, size = { 8, 16 }, life = { 0.15, 0.25 } }),
        F.shape({ name = "NE_Frost", comment = "A small frost disc 100 cm on the floor, 0.25 s (7.6: ground; quiet, method 7.5 third review).", material = "gen_shape_glow", face = "ground", z = 5,
          life = 0.25, from = 80, to = 110, ease = "out", color = rgb(FROST, "0.45 * " .. F.FADE, 0.8) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32t_orb` (R 毘沙門天: the avatar on him, 30 s). Strength 5 then 2. Once: a gold pillar of light on him, a great
  -- dharma wheel unfolding behind him and closing down, frost running out on the floor. While it lasts (quiet: it is
  -- half a minute in the fight): a small wheel turning at his back, pale gold at his shoulders, frost at his feet.
  -- r4 (review 2026-11-15): the great wheel (520 cm at 170) went into the floor and was cut by a straight line, and the
  -- pillar burnt him white: the wheel is 380 -> 180 cm at 250 (its bottom stays over the floor), the pillar narrower and
  -- dimmer over an indigo press.
  E.b32t_avatar = function(_)
    return L.system({
      name = "NS_gen_b32t_avatar",
      comment = "B32 毘沙門天 avatar (redesign 2026-11-13, r4): once a gold pillar over indigo, great wheel unfolding and closing over the floor, frost out; then small wheel at his back, gold at the shoulders, frost glow at the feet; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -20.0, 500.0, 500.0, 1000.0)",
      emitters = {
        -- 2026-11-16 user review (item 11): the uesugi crest floating over the head while the buff lasts.
        F.kamon({ clan = "uesugi", color = { 0.55, 0.8, 1.0 } }),
        -- The start (once).
        F.dark({ name = "NE_Press", comment = "Once: indigo 300 cm pressed under him, 0.6 s.", from = 280, to = 320, life = 0.6, alpha = 0.55, rgb = INDIGO }),
        L.emitter({ name = "NE_Gather", comment = "Once, the wind-up (前搖): 16 gold streaks drawn into him from 360 cm over 0.12 s (7.6).", material = "gen_shape_streak", life = 0.12, count = 16, dur = 1.0,
          face = "axis", camera = 30, sort = 3,
          spawn = { "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
          update = { "Position Particles.Position = hlsl { float3(cos(frac(abs(sin(float(Particles.UniqueID) * 7.3 + 2.7)) * 43758.5453) * 6.2832), sin(frac(abs(sin(float(Particles.UniqueID) * 7.3 + 2.7)) * 43758.5453) * 6.2832), 0.0) * 360.0 * (1.0 - saturate(Particles.Age / 0.12) * saturate(Particles.Age / 0.12)) * User.Scale + float3(0.0, 0.0, 130.0) * User.Scale };",
            "Vector Particles.SpriteAlignment = hlsl { float3(cos(frac(abs(sin(float(Particles.UniqueID) * 7.3 + 2.7)) * 43758.5453) * 6.2832), sin(frac(abs(sin(float(Particles.UniqueID) * 7.3 + 2.7)) * 43758.5453) * 6.2832), 0.0) };",
            "Vector2 Particles.SpriteSize = hlsl { float2(6.0, 110.0 * (1.0 - 0.6 * saturate(Particles.Age / 0.12))) * User.Scale };",
            L.color(rgb(GOLD, "0.9 * saturate(Particles.Age / 0.03)", 1.0)) } }),
        -- r12 (acceptance-kenshin-r11 中 1-4: the foe and floor were not lit): an ice-blue light 1500 cm, low, 0.45 s.
        F.light({ name = "NE_Light", comment = "Once: the burst lights the ground and the foe ice blue, 1500 cm, 0.45 s (7.6).", at = 0.12, z = 120, radius = 1500, life = 0.45, color = { 0.55, 0.8, 1.0 }, k = 9.0 }),
        F.shape({ name = "NE_Pillar", comment = "Once: gold pillar of light 110 x 900 cm on him at 0.12 s, 0.45 s (r3: 160 cm at full burnt him white).", material = "gen_shape_beam", z = 450, camera = 20,
          at = 0.12, life = 0.45, from = 1.0, to = 1.0, w = 110, h = 900, color = rgb(GOLD, "0.7 * " .. F.HOLD, 1.0) }),
        F.shape({ name = "NE_GreatWheel", comment = "Once: great dharma wheel 160 -> 110 cm behind his chest at 120 cm (r10b), unfolding and closing down, 0.6 s (r3: 520 at 170 went into the floor; r7, r8: 380 at 250 and 300 at 230 ran off the top: the camera puts him high).",
          material = "gen_shape_wheel", z = 120, camera = -20, sort = -1, at = 0.12, life = 0.6, from = 160, to = 110, ease = "out", rot = 0, spin = 60, color = rgb(GOLD, F.HOLD, 1.1) }), -- r10 (acceptance-kenshin-r9 輕 1: at 190 from 220 its top met the frame's top and it covered his name plate): 165, 180 -> 120 still ringed the plate (r10 825-834); r10b: behind his chest at 120, 160 -> 110, its top at 200
        spokes({ name = "NE_GreatSpokes", comment = "Once: the great wheel's 8 spokes, turning with it.", z = 120, camera = -21, sort = -1, at = 0.12, life = 0.6, from = 160, to = 110, ease = "out",
          spin = 100, w = 10, color = rgb(GOLD, F.HOLD, 0.9) }),
        -- r12 (acceptance-kenshin-r11 中 1-3: a white blob on his chest and face 3 frames): a small white core 2 frames inside
        -- gold-white rays with a chipped edge (F.flare), gone in 3 frames.
        F.shape({ name = "NE_Flash", comment = "Once: white core 70 cm at 0.12 s, 2 frames.", material = "gen_shape_glow", at = 0.12, z = 140, camera = 40, life = 0.07, from = 60,
          to = 80, color = rgb({ 2.0, 1.85, 1.4 }, F.FADE) }),
        F.flare({ name = "NE_Flare", comment = "Once: gold-white rays 340 cm at 0.12 s, 3 frames.", at = 0.12, z = 140, camera = 40, size = 340, color = { 2.4, 1.9, 1.0 }, k = 0.8 }),
        F.shape({ name = "NE_FrostOut", comment = "Once: frost spreading on the floor 150 -> 600 cm, a soft disc, 0.5 s.", material = "gen_shape_glow", face = "ground", z = 5, at = 0.12, life = 0.5,
          from = 150, to = 600, ease = "out", color = rgb(FROST, F.FADE, 0.7) }),
        F.shape({ name = "NE_FrostFeet", comment = "Frost on the floor at his feet 200 cm, faint, breathing.", material = "gen_shape_glow", face = "ground", z = 5, life = 1.0, rate = 2,
          loop = "Infinite", from = 190, to = 210, color = rgb(FROST, "0.3 * " .. F.PULSE) }),
        shatter({ name = "NE_Shards", comment = "Once: 10 ice shards thrown out.", count = 10, z = 40, speed = { 250, 450 }, up = 300, size = { 16, 40 } }),
        -- r12 7.6 ground (acceptance-kenshin-r11 中 1-2: only the shared selection ring under him): an ice-blue floor glow
        -- and gold-white frost ferns spreading 200 -> 640 cm from 0.12 s, held to 0.95 s (828 -> 850).
        F.shape({ name = "NE_FernBase", comment = "Once: ice-blue floor glow under the ferns 600 cm, 0.85 s.", material = "gen_shape_glow", face = "ground", z = 6, at = 0.12, life = 0.85,
          from = 300, to = 640, ease = "out", color = rgb(FROST, "0.45 * " .. F.HOLD, 0.8) }),
        F.shape({ name = "NE_Ferns", comment = "Once: gold-white frost ferns 200 -> 640 cm spreading on the floor, 0.85 s.", material = "gen_kenshin_frost_fern", face = "ground", z = 8, at = 0.12, life = 0.85,
          from = 200, to = 640, ease = "out", rot = "random", color = rgb({ 2.2, 2.0, 1.5 }, "saturate(Particles.Age / 0.05) * saturate((1.0 - Particles.NormalizedAge) * 3.0)", 0.9) }),
        -- r12 7.6 residue (中 1-1): 26 ice crystals from the wheel's rim drifting out, tumbling and fading 0.6-1.0 s,
        -- 14-44 cm (big enough at 1:1), dense near the wheel and a few thrown far (two emitters).
        F.fling({ name = "NE_Drift", comment = "Once: 20 ice crystals 14-44 cm drifting out from the wheel's rim, tumbling, 0.6-1.0 s.", material = "gen_shape_shard", tumble = 360, keep = true, noise = 120,
          count = 20, at = 0.16, z = 120, shape = "ring", radius = 80, speed = { 80, 220 }, up = 40, drag = 1.2, life = { 0.6, 1.0 }, size = { 14, 44 },
          color = rgb(ICE, F.FADE, 0.9), camera = 30 }),
        F.fling({ name = "NE_DriftFar", comment = "Once: 6 crystals 10-26 cm thrown wide, sparse.", material = "gen_shape_shard", tumble = 360, keep = true, noise = 160,
          count = 6, at = 0.18, z = 120, shape = "ring", radius = 120, speed = { 250, 420 }, up = 80, drag = 1.2, life = { 0.7, 1.0 }, size = { 10, 26 },
          color = rgb(FROST, F.FADE, 1.0), camera = 30 }),
        -- While it lasts.
        F.shape({ name = "NE_BackWheel", comment = "One small gold wheel 100 cm behind his body the whole avatar (32 s), 30 degrees a second (r4dbg: one a second crossfaded, each from angle 0; r7: 150 cm at 170 sat on his name and bar like a reticle).", material = "gen_shape_wheel",
          z = 115, camera = -25, sort = -1, count = 1, life = 32.0, from = 100, to = 100, rot = 0, spin = 960, color = rgb(GOLD, "0.6 * saturate(4.0 * Particles.Age)", 1.1) }),
        spokes({ name = "NE_BackSpokes", comment = "Its 8 spokes, turning with it.", z = 115, camera = -26, sort = -1, life = 32.0, from = 100, spin = 30, w = 5,
          color = rgb(GOLD, "0.45 * saturate(4.0 * Particles.Age)", 1.0) }),
        F.shape({ name = "NE_Shoulders", comment = "Pale gold glow 150 cm at his shoulders, breathing.", material = "gen_shape_glow", z = 150, camera = 25, life = 1.0, rate = 2,
          loop = "Infinite", from = 140, to = 160, color = rgb(GOLD, "0.4 * " .. F.PULSE) }),
        F.fling({ name = "NE_Rime", comment = "4 frost motes a second rising from his feet.", rate = 4, loop = "Infinite", shape = "ring", radius = 60, z = 10, speed = { 5, 15 },
          up = 120, drag = 1.0, noise = 40, life = { 0.5, 0.8 }, size = { 4, 14 }, color = rgb(FROST, F.FADE, 1.2) }),
      },
    })
  end
end
