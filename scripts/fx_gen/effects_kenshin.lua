-- B32 上杉謙信, redesigned 2026-11-13 (docs/plans/2026-11-13-vfx-design-kenshin.md; the method:
-- docs/plans/2026-11-13-vfx-design-method.md). Direction: stillness, then one clean, heavy stroke — cold ice and holy
-- gold. Few moves, each one weighty and clean. Ice blue-white is the body of every effect (highlights run to white),
-- pale gold only for the holy part (the brand, the avatar), deep indigo for the dark (never pure black). Signature: the
-- ice shard (gen_shape_shard, sharp at any size) and the gold dharma wheel (gen_shape_wheel). No smoke, no bubbles, no
-- up-arrows (a stun is not a buff). Every shape is procedural (M_OmFxShape).
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres. The kill message has
-- no place and no look.
local F = require("fx_gen.forms")

local FROST = { 2.0, 3.0, 4.0 } -- ice blue-white
local ICE = { 3.4, 3.8, 4.0 } -- the white of the ice's highlights
local GOLD = { 4.0, 3.0, 1.1 } -- Bishamonten's pale gold
local INDIGO = { 0.04, 0.07, 0.16 } -- the dark under the ice

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

return function(E)
  local L = require("fx_gen.lib")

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
      color = rgb(FROST, F.HOLD, o.k or 0.8), camera = 40 })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32w_frostbite_projectile` (Q 神斬 frost bolt in flight, 5000 speed). Strength 3. An ice lance: a frost tracer along
  -- its motion, a white head and frost motes left behind. No fire, no big glow.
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
        F.shape({ name = "NE_Flash", comment = "Once: white flash 180 cm.", material = "gen_shape_glow", z = 100, camera = 40, life = 0.12, from = 150 * k, to = 200 * k,
          color = rgb(ICE, F.FADE) }),
        F.shape({ name = "NE_Cut", comment = "Once: a clean cut 220 cm across it, 0.08 s.", material = "gen_shape_arc", z = 110, camera = 45, life = 0.09, from = 200 * k,
          to = 240 * k, rot = -35, color = rgb(ICE, F.FADE, 1.4) }),
        shatter({ name = "NE_Shatter", comment = "Once: 8 ice shards bursting out.", count = math.floor(8 * k + 0.5), z = 90, speed = { 220, 420 }, size = { 14 * k, 34 * k } }),
        -- While it lasts.
        F.dark({ name = "NE_Shade", comment = "Deep indigo 190 cm under it.", from = 190 * k, to = 190 * k, life = 1.0, rate = 2, loop = "Infinite", alpha = 0.5, rgb = INDIGO,
          curve = "0.8 + 0.2 * " .. F.PULSE }),
        crust({ name = "NE_Crust", comment = "Ice crust: 5 shards 70-130 cm standing round the feet, held still.", n = 5, r = 46 * k, h = 130 * k, rate = 6, life = 1.0,
          loop = "Infinite", k = 0.7 }),
      },
    })
  end
  E.b32w_frozen = function(_) return frozen("NS_gen_b32w_frozen", "B32 神斬 stun (redesign 2026-11-13): once a cut, flash and ice shards; then an ice crust round the feet, indigo; loops.", 1.0) end
  E.b32e_frozen = function(_) return frozen("NS_gen_b32e_frozen", "B32 神閃 stun (redesign 2026-11-13): once a cut, flash and ice shards; then a thinner ice crust, indigo; loops.", 0.75) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32e_ice_path` (W 神閃: he flashes to the point and the path behind him freezes). Strength 4. Ice spikes thrust up
  -- along the path one after another, from where he set off to where he lands, over 0.3 s (the speed of the flash),
  -- then break and fade; ice spikes and a white flash where he lands; indigo pressed under the path.
  -- The path: the runtime teleports him in the same tick the cue is sent, so the system (attached to him) already
  -- stands at the point when it spawns, and User.To - Owner is ~0 (r1: every spike stood at the landing). The system
  -- still faces the way he flashed (CatalogCue: Facing = Target - Origin, absolute rotation), so the path is drawn in
  -- local space along -X behind him, PATH hero-cm long (the cast reaches 1000 units = 1282 hero-cm; the cue carries
  -- no start, so the length is fixed).
  E.b32e_path = function(_)
    local N, PATH = 18, 900
    local t = ("(float(Particles.UniqueID) / %d.0)"):format(N - 1)
    local jitter = "sin(Particles.MaterialRandom * 173.0) * 35.0"
    local function along(z) return ("float3(-%s * (1.0 - %s) + %s, cos(Particles.MaterialRandom * 241.0) * 45.0, %s) * User.Scale"):format(L.num(PATH), t, jitter, L.num(z)) end
    local grow = ("saturate((Particles.Age - %s * 0.3) / 0.06)"):format(t)
    return L.system({
      name = "NS_gen_b32e_path",
      comment = "B32 神閃 ice path (redesign 2026-11-13): ice spikes thrust up along the path behind him one after another over 0.3 s, then break; indigo under the path; ice spikes and flash where he lands; 1.1 s.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)", "Position To = (400.0, 0.0, 0.0)" },
      loop = "Once", dur = 1.2,
      bounds = ("box(%s, -300.0, -20.0, 300.0, 300.0, 400.0)"):format(L.num(-PATH - 300)),
      emitters = {
        L.emitter({ name = "NE_Shade", comment = "Indigo pressed under the path: 10 soft dark discs 220 cm along it, 1.0 s.", material = "gen_shape_dark", life = 1.0, count = 10, dur = 1.2,
          face = "ground", sort = -1,
          spawn = { ("Position Particles.Position = hlsl { float3(-%s * (1.0 - float(Particles.UniqueID) / 9.0), 0.0, 2.0) * User.Scale };"):format(L.num(PATH)) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 220.0 * User.Scale };"),
            L.color(L.rgb(INDIGO[1], INDIGO[2], INDIGO[3], "0.4 * " .. F.HOLD)) } }),
        L.emitter({ name = "NE_Spikes", comment = "18 ice spikes 42 x 140 cm along the path, rising one after another (0.3 s start to end), held, then gone.", material = "gen_shape_shard",
          life = 0.9, count = N, dur = 1.2, camera = 20,
          spawn = { ("Position Particles.Position = hlsl { %s };"):format(along(55)), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 40.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(42.0, 140.0) * lerp(0.7, 1.0, frac(Particles.MaterialRandom * 5.1)) * %s * User.Scale };"):format(grow),
            L.color(rgb(FROST, "saturate(4.0 * (1.0 - Particles.NormalizedAge))", 0.75)) } }),
        L.emitter({ name = "NE_Frost", comment = "30 frost glints along the path.", material = "gen_shape_glow", life = { 0.25, 0.4 }, count = 30, dur = 1.2, camera = 20,
          spawn = { ("Position Particles.Position = hlsl { float3(-%s * Particles.MaterialRandom, 0.0, 10.0) * User.Scale };"):format(L.num(PATH)) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 60.0 * (1.0 - Particles.NormalizedAge) * User.Scale };"),
            L.color(rgb(ICE, F.FADE, 0.6)) } }),
        L.emitter({ name = "NE_Land", comment = "Where he lands, at 0.3 s: 6 ice spikes 40 -> 110 cm thrust up round him.", material = "gen_shape_shard", life = 0.5, count = 6, at = 0.3, dur = 1.2,
          camera = 20,
          spawn = { "Position Particles.Position = hlsl { float3(cos(Particles.MaterialRandom * 6.2832) * 80.0, sin(Particles.MaterialRandom * 6.2832) * 80.0, 45.0) * User.Scale };",
            "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 40.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(0.35, 1.0) * lerp(40.0, 110.0, %s) * User.Scale };"):format(F.EASE_OUT), L.color(rgb(FROST, F.HOLD, 0.8)) } }),
        F.shape({ name = "NE_LandFlash", comment = "Where he lands, at 0.3 s: white flash 200 cm.", material = "gen_shape_glow", at = 0.3, life = 0.14, z = 90, camera = 40, from = 170, to = 220,
          color = rgb(ICE, F.FADE) }),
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
        F.shape({ name = "NE_Flash", comment = "Cold flash 110 cm.", material = "gen_shape_glow", z = 100, camera = 40, life = 0.12, from = 90, to = 120, color = rgb(FROST, F.FADE, 1.1) }),
        shatter({ name = "NE_Chips", comment = "4 ice chips.", count = 4, z = 100, speed = { 160, 300 }, size = { 10, 24 }, life = { 0.2, 0.3 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32d_brand` (X 軍神: the war god's brand on a foe, 5 s: silenced, weaker, slower). Strength 3: who is marked must
  -- read. Once: a gold wheel stamped down over its head. While it lasts: the gold dharma wheel turning slowly over its
  -- head, indigo under it (no ring: only an area draws one).
  E.b32d_brand = function(_)
    return L.system({
      name = "NS_gen_b32d_brand",
      comment = "B32 軍神 brand (redesign 2026-11-13): once a gold wheel stamped down; then a gold dharma wheel turning over its head, indigo; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 340.0)",
      emitters = {
        F.shape({ name = "NE_Stamp", comment = "Once: gold wheel 260 -> 130 cm stamped down over its head, 0.25 s.", material = "gen_shape_wheel", z = 190, camera = 40, life = 0.25,
          from = 260, to = 130, ease = "out", color = rgb(GOLD, F.FADE, 1.4) }),
        F.shape({ name = "NE_StampFlash", comment = "Once: gold flash 150 cm.", material = "gen_shape_glow", z = 190, camera = 40, life = 0.14, from = 130, to = 170,
          color = rgb(GOLD, F.FADE) }),
        F.dark({ name = "NE_Shade", comment = "Indigo 150 cm under it.", from = 150, to = 150, life = 1.0, rate = 2, loop = "Infinite", alpha = 0.4, rgb = INDIGO,
          curve = "0.8 + 0.2 * " .. F.PULSE }),
        F.shape({ name = "NE_Wheel", comment = "Gold dharma wheel 120 cm over its head, turning 40 degrees a second.", material = "gen_shape_wheel", z = 190, camera = 30, life = 1.0,
          rate = 2, loop = "Infinite", from = 120, to = 120, rot = 0, spin = 40, color = rgb(GOLD, "saturate(6.0 * Particles.NormalizedAge) * saturate(6.0 * (1.0 - Particles.NormalizedAge))", 1.5) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32t_orb` (R 毘沙門天: the avatar on him, 30 s). Strength 5 then 2. Once: a gold pillar of light on him, a great
  -- dharma wheel unfolding behind him and closing down, frost running out on the floor. While it lasts (quiet: it is
  -- half a minute in the fight): a small wheel turning at his back, pale gold at his shoulders, frost at his feet.
  E.b32t_avatar = function(_)
    return L.system({
      name = "NS_gen_b32t_avatar",
      comment = "B32 毘沙門天 avatar (redesign 2026-11-13): once a gold pillar, great wheel unfolding and closing, frost ring out; then small wheel at his back, gold at the shoulders, frost glow at the feet; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -20.0, 500.0, 500.0, 1000.0)",
      emitters = {
        -- The start (once).
        F.shape({ name = "NE_Pillar", comment = "Once: gold pillar of light 160 x 900 cm on him, 0.45 s.", material = "gen_shape_beam", z = 450, camera = 20, life = 0.45,
          from = 1.0, to = 1.0, w = 160, h = 900, color = rgb(GOLD, F.HOLD, 1.0) }),
        F.shape({ name = "NE_GreatWheel", comment = "Once: great dharma wheel 520 -> 200 cm behind him, unfolding and closing down, 0.6 s.", material = "gen_shape_wheel", z = 170,
          camera = -20, sort = -1, life = 0.6, from = 520, to = 200, ease = "out", rot = 0, spin = 60, color = rgb(GOLD, F.HOLD, 1.3) }),
        F.shape({ name = "NE_Flash", comment = "Once: white-gold flash 320 cm.", material = "gen_shape_glow", z = 140, camera = 40, life = 0.16, from = 260, to = 360,
          color = rgb({ 4.0, 3.8, 3.0 }, F.FADE) }),
        F.shape({ name = "NE_FrostOut", comment = "Once: frost spreading on the floor 150 -> 600 cm, a soft disc, 0.5 s.", material = "gen_shape_glow", face = "ground", z = 5, life = 0.5,
          from = 150, to = 600, ease = "out", color = rgb(FROST, F.FADE, 0.9) }),
        F.shape({ name = "NE_FrostFeet", comment = "Frost on the floor at his feet 200 cm, faint, breathing.", material = "gen_shape_glow", face = "ground", z = 5, life = 1.0, rate = 2,
          loop = "Infinite", from = 190, to = 210, color = rgb(FROST, "0.3 * " .. F.PULSE) }),
        shatter({ name = "NE_Shards", comment = "Once: 10 ice shards thrown out.", count = 10, z = 40, speed = { 250, 450 }, up = 300, size = { 16, 40 } }),
        -- While it lasts.
        F.shape({ name = "NE_BackWheel", comment = "Small gold wheel 150 cm at his back, turning slowly.", material = "gen_shape_wheel", z = 170, camera = -15, sort = -1,
          life = 1.0, rate = 2, loop = "Infinite", from = 150, to = 150, rot = 0, spin = 30,
          color = rgb(GOLD, "0.55 * saturate(6.0 * Particles.NormalizedAge) * saturate(6.0 * (1.0 - Particles.NormalizedAge))") }),
        F.shape({ name = "NE_Shoulders", comment = "Pale gold glow 150 cm at his shoulders, breathing.", material = "gen_shape_glow", z = 150, camera = 25, life = 1.0, rate = 2,
          loop = "Infinite", from = 140, to = 160, color = rgb(GOLD, "0.35 * " .. F.PULSE) }),
        F.fling({ name = "NE_Rime", comment = "4 frost motes a second rising from his feet.", rate = 4, loop = "Infinite", shape = "ring", radius = 60, z = 10, speed = { 5, 15 },
          up = 120, drag = 1.0, life = { 0.5, 0.8 }, size = { 4, 14 }, color = rgb(FROST, F.FADE, 1.2) }),
      },
    })
  end
end
