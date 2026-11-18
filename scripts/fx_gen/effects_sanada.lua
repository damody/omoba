-- B06 真田幸村, redesigned 2026-11-15 (docs/character_pipeline/vfx-design/sanada.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: the crimson-lacquered 赤備え charging with the cross spear
-- (十文字槍) — crimson fire and gold. Crimson flame is the body of every effect; gold only for the six coins (六文銭) of
-- his banner, his signature, and the mind's eye; the dark is lacquer-black red. Signature: the six gold coins (a small
-- procedural gold ring each) and the cross-spear X (two crossing streaks). Fire is his own spear flame (gen_sanada_fire, r12 2026-11-16; before, the flame sheet gen_fire), 4 x 4
-- crossfaded, method 6), everything else is procedural (M_OmFxShape).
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

local CRIMSON = { 1.6, 0.04, 0.012 } -- r6: 2.0 on cored streaks still pink; with no white core (gen_shape_*_red) and under 1 after the 0.6 it reads red. lacquer-red fire (r2: 4.0, 0.35, 0.12 read salmon pink; r5: 3.4 still pink — the tone mapper turns bright red pink/orange, keep it near 1)
local FLAME = { 0.95, 0.02, 0.006 } -- r10: back to the added flame sheet (gen_fire) over dark smoke; the procedural tongue read as candles (method 6.4). r8: 0.8 at alpha 0.6 read pale salmon over the floor; deeper and more opaque, over dark smoke on the body. r7: 1.2 with green 0.06 read vermilion (hue 20); now under 1 with almost no green. r6: the fire is now the alpha-blended gen_alice_flame (added on the bright floor it read orange whatever its colour); the flame sheet's colour (r2: green 0.42 read orange cotton; r5: 1.6 still orange — kept under 1)
-- r12 (2026-11-16 user review: "too many fires look the same, no repeats"; method 6.7): his own fire, a tall angular
-- spear flame (gen_sanada_fire, Grok, 4 x 4: blood crimson, a gold core line, cut like lacquered armour), standing
-- upright, tilted a little, in its own colours; before, the shared gen_fire tinted red.
-- r15 (acceptance r13/r14: the spear-head sheet read as red crystal needles, not fire): the same id redrawn as a soft
-- swaying flame (Grok sanada_fire_062427: white-gold core, scarlet body, crimson tips), tinted toward blood red here.
local UPRIGHT = "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 16.0 };"
local GOLD = { 4.0, 1.7, 0.15 } -- the six coins, the mind's eye (r2: green over 0.6 of red read white; r3: still pale)
local LACQUER = { 0.08, 0.01, 0.01 } -- the dark
local HOT = { 4.0, 2.6, 1.4 }

local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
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

  -- The draw before a burst (7.6 rhythm, as honda's): n streaks drawn into the centre from r cm over t s, in the
  -- system's Color Tint times k. o: name, comment, n, r, z, t, len, k, dur.
  local function gather(o)
    local a = "(frac(abs(sin(float(Particles.UniqueID) * 7.3 + 2.7)) * 43758.5453) * 6.2832)"
    local g = ("saturate(Particles.Age / %s)"):format(L.num(o.t))
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_streak_red", life = o.t, count = o.n, dur = o.dur or 1.0, face = "axis", camera = 30, sort = 3,
      spawn = { "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
      update = { ("Position Particles.Position = hlsl { float3(cos(%s), sin(%s), 0.0) * %s * (1.0 - %s * %s) * User.Scale + float3(0.0, 0.0, %s) * User.Scale };")
          :format(a, a, L.num(o.r), g, g, L.num(o.z or 100)),
        ("Vector Particles.SpriteAlignment = hlsl { float3(cos(%s), sin(%s), 0.0) };"):format(a, a),
        ("Vector2 Particles.SpriteSize = hlsl { float2(6.0, %s * (1.0 - 0.6 * %s)) * User.Scale };"):format(L.num(o.len or 110), g),
        L.color(L.tint(o.k or 1.0, ("saturate(Particles.Age / 0.03) * (1.0 - %s * %s)"):format(g, g))) } })
  end

  -- Flames of the flame sheet rising from a place. o: name, comment, count | rate, loop, life, z, where (spawn line),
  -- up, from, to, k, world, at.
  local function flames(o)
    local spawn = { L.pos(o.x or 0, 0, o.z or 0) }
    if o.where then spawn[#spawn + 1] = o.where end
    spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 160))
    spawn[#spawn + 1] = UPRIGHT
    if o.burst then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(o.burst[1]), L.num(o.burst[2])) end
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_sanada_fire", life = o.life, count = o.count, rate = o.rate, loop = o.loop, at = o.at,
      dur = o.dur or 1.0, world = o.world, interp = o.interp, camera = o.camera or 25, gpu = o.gpu,
      spawn = spawn,
      update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", o.noise and F.noise(o.noise, 3) or "", F.SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from), L.num(o.to), L.S),
        L.color(("float4(%s, %s, %s, %s)"):format(1.3 * (o.k or 1.0), 0.38 * (o.k or 1.0), 0.12 * (o.k or 1.0), F.FADE)) } }) -- r12: his own spear flames; r15: the new swaying flame sheet (orange-gold) pressed to blood red, gold left in the core
  end

  -- Lacquer-dark smoke under a fire (r10: an added flame reads red only over something dark; on the sunny floor it read
  -- coral or orange). r11: the smoke flipbook (Gain 0.7) never darkened the floor; now the dark disc (gen_shape_dark, as
  -- F.dark), facing the camera, bigger than the fire, sorted behind it, held at 0.8 most of its life.
  local function smoke(o)
    local spawn = o.body and { L.ON_BODY } or { L.pos(0, 0, o.z or 40), ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(o.radius or 40)) }
    spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 40))
    spawn[#spawn + 1] = SPIN
    return L.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_shape_dark", life = o.life, count = o.count, rate = o.rate, loop = o.loop, at = o.at,
      dur = o.dur or 1.0, gpu = o.body, camera = 10, sort = -1, spawn = spawn,
      update = { F.noise(o.noise or 120, 3), F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from), L.num(o.to), L.S),
        L.color(("float4(%s, %s * saturate(3.0 * sin(Particles.NormalizedAge * 3.14159)))"):format(o.rgb or "0.07, 0.005, 0.004", L.num(o.alpha or 0.8))) } })
  end

  -- A gold coin of 六文銭: a thick soft ring (gen_shape_coin: a thick ring with no white core, r3) facing the camera (r2: the thin
  -- gen_shape_ring read as soap bubbles). o: name, comment, spawn, update, life, rate | count, loop, at, material.
  local function coins(o)
    return L.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_shape_coin", life = o.life, rate = o.rate, count = o.count, loop = o.loop, at = o.at,
      dur = o.dur or 1.0, camera = o.camera or 40, world = o.world, sort = o.sort,
      spawn = o.spawn,
      update = { table.unpack(o.update or {}) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06w_war_cry` (Q 真田勇士, at him: allies within 500 rallied). Strength 3, an area: a war cry — a crimson
  -- shock ring racing to the real 500 edge, the floor lit crimson, six gold coins flung up round him and falling,
  -- flames rising off him, the edge held 0.5 s; 0.9 s.
  E.b06w_war_cry = function(_)
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_b06w_war_cry",
      comment = "B06 真田勇士 war cry (redesign 2026-11-15): crimson shock ring to the 500 edge, crimson floor, six gold coins flung up and falling, flames off him, held edge; 0.9 s.",
      props = { "Color Tint = (1.0, 0.1, 0.04, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        F.debug_range(500),
        F.dark({ name = "NE_Shade", comment = "Lacquer dark under him 300 cm.", from = 280, to = 320, life = 0.7, alpha = 0.6, rgb = LACQUER }),
        F.shape({ name = "NE_Floor", comment = "The floor lit crimson out to the edge, 0.5 s.", material = "gen_shape_glow", face = "ground", z = 4, life = 0.5, from = edge * 0.3,
          to = edge, ease = "out", color = rgb(CRIMSON, F.FADE .. " * 0.35") }),
        F.shape({ name = "NE_Shock", comment = "Crimson shock ring to the 500 edge in 0.3 s.", material = "gen_shape_ring_red", face = "ground", z = 6, life = 0.3, from = 150, to = edge,
          ease = "out", rot = "random", color = rgb(CRIMSON, F.FADE, 1.1) }),
        F.shape({ name = "NE_Edge", comment = "Edge ring held 0.5 s: who is rallied.", material = "gen_shape_ring_red", face = "ground", z = 7, at = 0.25, life = 0.55, from = edge * 0.97,
          to = edge, rot = "random", color = rgb(CRIMSON, "saturate(4.0 * " .. F.FADE .. ") * " .. F.FADE, 0.8) }),
        -- 7.6 (acceptance-honda-r14 中 1, 巡檢 2026-11-16): no untextured white peak; a small core 2 frames inside rays (F.flare).
        F.shape({ name = "NE_Core", comment = "White-hot core 50 cm at his chest, 2 frames.", material = "gen_shape_glow", z = 110, camera = 40, life = 0.07, from = 45, to = 55,
          color = rgb(HOT, F.FADE, 0.8) }),
        F.flare({ name = "NE_Flare", comment = "Crimson rays 240 cm at his chest as he cries, 3 frames.", z = 110, camera = 40, size = 240, color = { 1.0, 0.03, 0.01 } }),
        smoke({ name = "NE_FireSmoke", comment = "8 dark smoke puffs 110-160 cm at his waist under the flames, wandering (n1 2026-11-18, acceptance batch92 輕 1: the untextured dark-red disc 1.5 m behind him read as a smudge; now the textured smoke sheet, lacquer red).", material = "gen_alice_smoke", rgb = "0.11, 0.025, 0.018", alpha = 0.6, noise = 120, count = 8, life = { 0.5, 0.7 }, z = 50, radius = 40, up = 60, from = 110, to = 160 }),
        flames({ name = "NE_Fire", comment = "6 flames rising and spreading off him, waist to chest (r11: 10 of 110 cm blurred into one red cloud).", count = 6, life = { 0.4, 0.6 }, z = 30, burst = { 80, 160 },
          where = "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 50.0);",
          up = 150, from = 75, to = 35 }), -- r8: rising 280 they sat on his head
        coins({ name = "NE_Coins", comment = "Six gold coins 48 cm flung out low round him, landing near his feet (r2: thrown up they piled on the health bar).", count = 6, life = 0.8,
          -- r6: from one point at 110 they bunched at his chest under the name plate; now a ring of 120 at the waist from the first frame
          spawn = { "Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 1.0472) * 120.0, sin(float(Particles.UniqueID) * 1.0472) * 120.0, 70.0) * User.Scale };",
            "Vector Particles.Velocity = hlsl { float3(cos(float(Particles.UniqueID) * 1.0472) * 220.0, sin(float(Particles.UniqueID) * 1.0472) * 220.0, 200.0) * User.Scale };" },
          update = { "GravityForce(Gravity = (0.0, 0.0, -1200.0));", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 48.0 * %s };"):format(L.S), L.color(rgb(GOLD, F.HOLD, 1.6)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06w_rally_glow` (真田勇士 status on every rallied ally, 12 s). Strength 1, many at once: a war spirit — crimson
  -- streaks rising off them, one gold coin glinting now and then. No ring, no chevrons.
  E.b06w_rally = function(_)
    return L.system({
      name = "NS_gen_b06w_rally",
      comment = "B06 真田勇士 status (redesign 2026-11-15): crimson streaks rising, a gold coin glinting now and then; loops, light.",
      props = { "Color Tint = (1.0, 0.1, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        -- 2026-11-16 user review (item 11): the sanada crest floating over the head while the buff lasts.
        F.kamon({ clan = "sanada", z = 250, size = 54, color = { 1.0, 0.65, 0.1 } }), -- r14 (acceptance-sanada-r13: at 225 the name plate hid the lower row, three coins not six): higher, smaller, deeper gold
        F.fling({ name = "NE_Streaks", comment = "10 crimson streaks a second rising (r2: 6 thin ones could not be seen).", rate = 10, loop = "Infinite", shape = "ring", radius = 45, z = 20,
          speed = { 5, 20 }, up = 400, drag = 1.2, life = { 0.3, 0.45 }, size = { 16, 120 }, color = rgb(CRIMSON, F.FADE, 1.4) }),
        coins({ name = "NE_Coin", comment = "A gold coin 40 cm glinting at the waist, 0.8 a second (r7: at 120 it lay on the face).", rate = 0.8, loop = "Infinite", life = 0.5,
          spawn = { L.pos(0, 0, 60), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 40.0 * %s };"):format(L.S), L.color(rgb(GOLD, F.PULSE, 1.6)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06e_flame_bolt` (W 連牙炎突: the fire bolt from the spear tip, tracking, bouncing up to 5 times). Strength 2, it
  -- flies: a white-hot core in a crimson head, fire and embers left behind in the world (the projectile is stepped
  -- each server frame, so nothing is drawn along its velocity: method 7.5 "bullets fly level, no velocity streak").
  -- w5: the lead is the front end's: LaunchFromTip (seconds) draws the whole system from the caster's held spear tip and
  -- closes it onto the projectile over 0.15 s (w2-w4 tried leads inside the effect: the projectile is placed, not
  -- moved, each frame, so Engine.Owner.Velocity is 0 and its turn comes only after it has moved).
  E.b06e_fang_bolt = function(_)
    return L.system({
      name = "NS_gen_b06e_fang_bolt",
      comment = "B06 連牙炎突 bolt (redesign 2026-11-18, n1: a textured fire ball, leaves the 1.22 spear tip through LaunchFromTip): white-hot core in a crimson head, fire and embers left behind in the world; loops while it flies.",
      props = { "Color Tint = (1.0, 0.25, 0.04, 1.0)", "float LaunchFromTip = 0.15" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-600.0, -600.0, -50.0, 600.0, 600.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Head", comment = "Crimson halo 80 cm over the projectile, faint (n1 2026-11-18, acceptance batch94 輕: the 150 cm untextured glow read as a plain red blob; the fire ball is the body now). From w5 the system leaves the spear tip by LaunchFromTip.", material = "gen_shape_glow", z = 90, camera = 30, life = 0.08, rate = 30, loop = "Infinite", from = 80, to = 70,
          color = rgb(CRIMSON, "0.5", 0.9) }),
        flames({ name = "NE_FireBall", comment = "The bolt's body (n1): 45 flames a second of the flame sheet 90 -> 50 cm, churning on the projectile (local), so it reads as a ball of fire.", rate = 45, loop = "Infinite", life = { 0.1, 0.15 }, z = 85,
          where = "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 14.0);", up = 30, noise = 200, camera = 34, from = 90, to = 50 }),
        F.shape({ name = "NE_Core", comment = "White-hot core 40 cm inside the fire ball.", material = "gen_shape_glow", z = 90, camera = 36, life = 0.06, rate = 30, loop = "Infinite", from = 40, to = 34,
          color = rgb(HOT, "1.0") }),
        flames({ name = "NE_Trail", comment = "70 small flames a second left behind in the world (r2: 40 of 110 cm read as separate cotton balls).", rate = 70, loop = "Infinite",
          world = true, interp = true, life = { 0.2, 0.3 }, z = 90,
          where = "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 10.0);", up = 40, from = 60, to = 20 }),
        F.fling({ name = "NE_Embers", comment = "25 embers a second left behind, wandering (7.6 noise).", rate = 25, loop = "Infinite", world = true, z = 90, radius = 15, speed = { 40, 140 }, up = 80, drag = 2.0, noise = 150, noise_freq = 4,
          life = { 0.25, 0.45 }, size = { 5, 22 }, color = rgb(HOT, F.FADE) }),
      },
    })
  end

  -- `b06e_hit` (連牙炎突 hitting: damage and a 0.5-1.4 s stun; bounces on). Strength 3, a control hit: the cross spear's
  -- X burning on the foe, a fire burst, a dark core, gold sparks; 0.45 s.
  E.b06e_fang_hit = function(_)
    return L.system({
      name = "NS_gen_b06e_fang_hit",
      comment = "B06 連牙炎突 hit (redesign 2026-11-15): crimson X of the cross spear, fire burst, lacquer core, gold sparks; 0.45 s.",
      props = { "Color Tint = (1.0, 0.25, 0.04, 1.0)" },
      dur = 0.8,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 320.0)",
      emitters = {
        F.dark({ name = "NE_Core", comment = "Lacquer core 120 cm (r7: 170 left a dark patch at his feet).", face = "camera", z = 80, camera = 40, from = 100, to = 130, life = 0.15, alpha = 0.6, rgb = LACQUER }),
        -- 7.6 (acceptance-honda-r14 中 1, 巡檢 2026-11-16): no untextured white peak; a small core 2 frames inside rays (F.flare).
        F.shape({ name = "NE_Flash", comment = "White-hot core 50 cm, 2 frames.", material = "gen_shape_glow", z = 95, camera = 45, life = 0.07, from = 45, to = 55,
          color = rgb(HOT, F.FADE) }),
        F.flare({ name = "NE_Flare", comment = "Crimson rays 220 cm, 3 frames.", z = 95, camera = 45, size = 220, color = { 1.0, 0.03, 0.01 } }),
        F.light({ name = "NE_Light", comment = "Crimson hit light 300 cm, 0.2 s (k 0.6: red near 1).", z = 100, radius = 300, life = 0.2, color = { 1.0, 0.1, 0.04 }, k = 0.6 }),
        smoke({ name = "NE_Smoke", comment = "The after: 2 dark smoke puffs 80 -> 120 cm, wandering.", count = 2, at = 0.06, life = { 0.35, 0.45 }, z = 70, radius = 20, up = 50, from = 80, to = 120, noise = 120, alpha = 0.6 }),
        F.fling({ name = "NE_Sink", comment = "The after: 6 lacquer-red embers sinking 0.5 s, wandering.", count = 6, at = 0.05, z = 90, radius = 30, speed = { 30, 80 }, up = -60, drag = 1.5,
          life = { 0.4, 0.55 }, size = { 5, 12 }, noise = 120, color = rgb(CRIMSON, F.FADE, 0.9), camera = 40 }),
        F.shape({ name = "NE_CutA", comment = "Crimson cut 16 x 260 cm.", material = "gen_shape_streak_red", z = 95, camera = 55, life = 0.2, from = 1.0, to = 1.0, w = 16, h = 260, rot = 45,
          color = rgb(CRIMSON, F.HOLD, 1.3) }),
        F.shape({ name = "NE_CutB", comment = "The crossing cut, 0.03 s after: the X of the cross spear.", material = "gen_shape_streak_red", at = 0.03, z = 95, camera = 55, life = 0.18,
          from = 1.0, to = 1.0, w = 16, h = 260, rot = -45, color = rgb(CRIMSON, F.HOLD, 1.3) }),
        flames({ name = "NE_Burst", comment = "3 small flames bursting out at the chest (r11: 6 of 110 cm became a fire ball over his head).", count = 3, life = { 0.25, 0.35 }, z = 60, burst = { 200, 380 }, up = 40, from = 60, to = 25 }),
        F.fling({ name = "NE_Sparks", comment = "12 gold sparks.", count = 12, z = 95, radius = 10, speed = { 350, 700 }, drag = 4.5, life = { 0.14, 0.26 }, size = { 6, 40 },
          color = rgb(GOLD, F.FADE, 1.2), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06r_guard_glow` (E 心眼: targeted by an enemy spell, 3 s of magic resistance). Strength 2: the mind's eye opens —
  -- a gold glint at the brow breathing, a faint gold shell round him.
  E.b06r_mind_eye = function(_)
    return L.system({
      name = "NS_gen_b06r_mind_eye",
      comment = "B06 心眼 guard (redesign 2026-11-15): gold glint at the brow, faint gold shell; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 340.0)",
      emitters = {
        F.shape({ name = "NE_Shell", comment = "Gold shell 250 cm, breathing.", material = "gen_shape_shell", z = 100, camera = 35, life = 0.8, rate = 2.5, loop = "Infinite", from = 245,
          to = 255, rot = "random", color = rgb(GOLD, "0.45 * " .. F.PULSE) }),
        F.shape({ name = "NE_EyeV", comment = "Gold glint 60 cm at the brow.", material = "gen_shape_shard", z = 165, camera = 60, life = 0.4, rate = 2.5, loop = "Infinite", from = 70,
          to = 40, w = 0.4, rot = 90, color = rgb(GOLD, F.PULSE, 1.3) }),
        F.shape({ name = "NE_EyeH", comment = "Its crossing arm.", material = "gen_shape_shard", z = 165, camera = 60, life = 0.4, rate = 2.5, loop = "Infinite", from = 50, to = 30,
          w = 0.4, rot = 0, color = rgb(GOLD, F.PULSE, 1.3) }),
        F.fling({ name = "NE_Motes", comment = "3 gold motes a second round him at 120 cm, wandering (7.6: a fourth layer; gold is allowed on the mind's eye).", rate = 3, loop = "Infinite", shape = "ring", radius = 120, z = 60,
          speed = { 5, 15 }, up = 60, drag = 1.0, life = { 0.8, 1.1 }, size = { 6, 10 }, noise = 80, color = rgb(GOLD, F.FADE, 0.9), camera = 30 }),
      },
    })
  end

  -- `b06r_cooldown_tint` (心眼 spent: it cannot fire again for a while). Strength below 1: a dim lacquer-red smoulder
  -- over the head and embers sinking, so an enemy who looks can tell the guard is down.
  E.b06r_spent = function(_)
    return L.system({
      name = "NS_gen_b06r_spent",
      comment = "B06 心眼 spent (redesign 2026-11-15): dim red smoulder over the head, embers sinking; loops, barely there.",
      props = { "Color Tint = (0.6, 0.1, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Smoulder", comment = "Dim red smoulder 70 cm over the head.", material = "gen_shape_glow", z = 215, camera = 30, life = 1.0, rate = 1.5, loop = "Infinite",
          from = 65, to = 75, color = rgb(CRIMSON, "0.3 * " .. F.PULSE, 0.6) }),
        F.fling({ name = "NE_Sink", comment = "3 embers a second sinking, wandering.", noise = 60, rate = 3, loop = "Infinite", z = 215, radius = 20, speed = { 5, 10 }, up = -80, drag = 0.5,
          life = { 0.6, 0.9 }, size = { 4, 12 }, color = rgb(CRIMSON, F.FADE, 0.8), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06t_strafe` (R 日本第一武士 on him, 40-60 s: method 7.5 "an ult is worn on the body"). The start, once (strength 5,
  -- the signature picture): a pillar of crimson fire bursting up through him, the floor pressed lacquer-dark, six gold
  -- coins flung out in a ring and falling. While it lasts (strength 2-3): crimson fire burning off his skinned body
  -- (sampled from the mesh), the six coins circling his waist, embers rising.
  E.b06t_first_warrior = function(_)
    local emitters = {
      -- While it lasts.
      -- r8/r10 (review 2026-11-15): the smoke round his middle could not be seen; now on his body, below the shoulders,
      -- bigger than the fire, alpha 0.85, sorted behind it.
      -- r19 (acceptance-sanada-r18 中 2: 742-752 a textureless dark red-brown haze over 800 px round him and on his armour):
      -- neutral smoke-black, smaller and thinner, pushed behind him (camera -40) so it backs the fire spears, never over him.
      L.emitter({ name = "NE_BodySmoke", comment = "10 smoke-black discs a second behind his body below the shoulders, 90-130 cm, alpha 0.45 (r11: the smoke flipbook never darkened the floor).", material = "gen_shape_dark",
        life = { 0.5, 0.8 }, rate = 10, loop = "Infinite", gpu = true, camera = -40, sort = -1,
        spawn = { L.ON_BODY, "Position Particles.Position = hlsl { float3(Particles.Position.xy, min(Particles.Position.z, 90.0 * User.Scale)) };",
          "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 40.0));", SPIN }, -- r14: up to the chest, behind the taller fire
        update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 130.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color("float4(0.05, 0.04, 0.035, 0.45 * saturate(3.0 * sin(Particles.NormalizedAge * 3.14159)))") } }),
      -- r10 (review 2026-11-15): the procedural tongue read as pink candles (method 6.4 forbids it). The added flame sheet
      -- again, deep red, on his body below the shoulders (local space, z clamped to 45 over the actor), over the smoke.
      -- r13 (acceptance-sanada-r12: 50-80 px red spikes over his red armour read as red grass, not fire): fewer and
      -- bigger (130 -> 60 cm, 14 a second), up to the shoulders so they lick out past his outline over the floor, warmer
      -- at the root (an orange-gold tint on the crimson sheet).
      -- r14 (acceptance-sanada-r13: smaller, brighter, shorter read as red needles and gold threads flashing over his red
      -- armour, the coins the brightest thing): the other way. Bigger (100 -> 130 cm, half again as tall as wide), up past
      -- his shoulders (z to 160) so they lick out of his outline over the floor, living longer (0.6-0.9 s) and more of
      -- them (18 a second) so he burns without a flicker, the root warmed orange-gold.
      -- r16 (acceptance-sanada-r15b: the soft tongues had Tamako's shape; 巡檢: 赤備えの焰槍): straight pointed fire spears
      -- rising off him (gen_sanada_fire redrawn a third time), each over a dark wine-red shade a little wider (the dark
      -- layer, method 6.4), gold coin-shaped sparks drifting up. Shape, material and motion all differ from Tamako's.
      -- r21 (acceptance-sanada-r20 中 2-a: 742-756 this textureless wine-red shade dyed his head, shoulders and white
      -- sleeves red-brown, R -26 % / G -57 % / B -62 %): removed; the fire spears carry the dark fire alone.
      L.emitter({ name = "NE_BodyFire", comment = "8 blood-red fire spears a second on his body up past the shoulders, 75 -> 95 cm tall (the spear fills a third of its cell: 1.6 wide), 0.6-0.9 s, warm root (r12: his own flipbook; r14: bigger, slower, steady; r15: the flipbook redrawn as soft swaying fire, the spear-head one read as red crystal needles; r15b: the new sheet at 18 a second and 130 cm buried him in orange: 8 a second, 85 cm, pressed to blood red).", material = "gen_sanada_fire",
        life = { 0.6, 0.9 }, rate = 8, loop = "Infinite", gpu = true, camera = 25,
        spawn = { L.ON_BODY, "Position Particles.Position = hlsl { float3(Particles.Position.xy, min(Particles.Position.z, 160.0 * User.Scale)) };",
          "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 110.0));", UPRIGHT },
        update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.6, 1.0) * lerp(75.0, 95.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(("float4(lerp(1.5, 1.2, Particles.NormalizedAge), lerp(0.42, 0.28, Particles.NormalizedAge), 0.12, 0.95 * saturate(4.0 * Particles.NormalizedAge) * saturate(3.0 * (1.0 - Particles.NormalizedAge)))")) } }),
      -- r3 (review 2026-11-15): the crimson shell read as a pink ring round him, like an area: dropped.
      -- r16: the sparks are little gold coins (六文銭) drifting up, his banner in the fire.
      F.fling({ material = "gen_shape_coin", tumble = 180, noise = 80, name = "NE_Embers", comment = "6 small gold coin sparks a second drifting up off him, 10-14 cm.", rate = 6, loop = "Infinite", z = 40, shape = "ring", radius = 60, speed = { 10, 40 }, up = 220, drag = 1.0,
        life = { 0.6, 0.9 }, size = { 10, 14 }, color = rgb(GOLD, F.FADE, 0.8), camera = 25 }),
    }
    -- r2: one lasting particle a coin, moved every frame (rate 20 of 0.12 s stacked two or three blurred rings), in two
    -- rings (waist 95, chest 140) so they do not all lie over his body from above (r3: the lacquer disc behind each read as grey dirt, dropped).
    for i = 0, 5 do
      local angle = ("(Emitter.Age * 1.8 + %s)"):format(L.num(i * 1.0472))
      -- r7 (review 2026-11-15): two rings at 95 and 140 read as three pairs, the far one on his name plate; one ring at the waist
      local place = ("Position Particles.Position = hlsl { float3(cos(%s) * 95.0, sin(%s) * 95.0, 75.0) * %s };"):format(angle, angle, L.S) -- r9: 115 lay on the spear
      emitters[#emitters + 1] = coins({ name = "NE_Coin" .. i, comment = "Gold coin " .. (i + 1) .. " of six, 40 cm, circling him.", count = 1, at = 0.5, loop = "Infinite", life = 1.0, -- r6: 0.5 s after the start's ring
        spawn = { place },
        update = { place, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 40.0 * %s };"):format(L.S), L.color(rgb(GOLD, "1.0", 0.55)) } }) -- r13: 30 % dimmer; r14: 40 cm and 0.55 (they were still the brightest thing over a thin fire)
    end
    return L.system({
      name = "NS_gen_b06t_first_warrior",
      comment = "B06 日本第一武士 status (redesign 2026-11-15, r2): fire off his skinned body over a dark smoke, a crimson shell, six gold coins circling him in two rings, embers; loops. The start burst is b06t_title.",
      props = { "Color Tint = (1.0, 0.1, 0.04, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 400.0)",
      emitters = emitters,
    })
  end


  -- `b06t_title` (R 日本第一武士, the moment he casts: the ult's signature picture, strength 5). r2 (review 2026-11-15):
  -- the burst moved out of the looping status, which compiled late and showed 1.6 s after the cast. The floor pressed
  -- lacquer-dark, a white-hot flash, a crimson pillar standing up from his feet, flames bursting up and out, six gold
  -- coins flung out in a ring and falling; 0.9 s.
  E.b06t_awake = function(_)
    return L.system({
      name = "NS_gen_b06t_awake",
      comment = "B06 日本第一武士 start (redesign 2026-11-15, r2): lacquer floor, white-hot flash, crimson pillar from his feet, flames bursting, six coins flung out; 0.9 s.",
      props = { "Color Tint = (1.0, 0.1, 0.04, 1.0)" },
      dur = 1.4,
      bounds = "box(-500.0, -500.0, -20.0, 500.0, 500.0, 700.0)",
      emitters = {
      -- 7.6 (2026-11-16): a draw before the burst, a peak, a light, a floor shock and embers after.
      -- r19 (acceptance-sanada-r18 中 2: the lacquer shade, disc and scorch dyed 800 px of floor a textureless red-brown
      -- that read as a stain): the press neutral black-brown and smaller, the scorch a neutral multiply 320 cm with
      -- cracks, no dust (not seen).
      F.dark({ name = "NE_AwakeShade", comment = "floor pressed black-brown 300 cm, from the first frame (the draw).", from = 260, to = 320, life = 1.0, alpha = 0.5, rgb = { 0.05, 0.04, 0.035 } }),
      -- r18 (self-check of r17: the draw, the rays and the floor shock were not seen): longer brighter streaks, rays over a
      -- lacquer disc so the red reads, a brighter low light, a scorch multiplied into the floor, dust pushed out, far embers.
      gather({ name = "NE_AwakeGather", comment = "The draw: 20 crimson streaks drawn into his waist from 320 cm over 0.12 s.", n = 20, r = 320, z = 80, t = 0.12, len = 140, k = 1.6 }),
      -- 7.6 (acceptance-honda-r14 中 1, 巡檢 2026-11-16): no untextured white peak; a small core 2 frames inside rays (F.flare).
      -- r19 (acceptance-sanada-r18 中 1: an 80 px orange-white ball, the rays not found at 1:1): the core 50 cm for 2
      -- frames, no lacquer disc, the rays at Honda's strength (gen-cue-fx_flare_rays) in deep crimson, 440 cm, in front.
      F.shape({ name = "NE_AwakeFlash", comment = "white-hot core 50 cm at 0.12 s, 2 frames.", material = "gen_shape_glow", at = 0.12, z = 90, camera = 40, life = 0.066, from = 45, to = 55,
        color = rgb(HOT, F.FADE) }),
      F.flare({ name = "NE_AwakeFlare", comment = "Deep crimson rays 440 cm round the core, up in a frame, gone in 3.", at = 0.12, z = 90, camera = 120, size = 440, color = { 4.0, 0.28, 0.1 }, k = 0.9 }),
      F.light({ name = "NE_AwakeLight", comment = "Crimson light 800 cm, low so the foe is lit, 0.3 s.", at = 0.12, z = 80, radius = 800, life = 0.3, color = { 1.0, 0.1, 0.04 }, k = 4.0 }),
      L.ground({ name = "NE_AwakeScorch", comment = "The floor scorched black-brown (multiply) 320 cm, 1.3 s.", material = "gen_dark_flat", life = 1.3, count = 1, at = 0.12, dur = 1.4,
        from = 310, to = 320, z = 7, sort = -2, color = L.rgb(0.55, 0.5, 0.46, "saturate(Particles.Age / 0.05) * saturate((1.0 - Particles.NormalizedAge) * 2.5)") }),
      -- r21 (中 2-b: the smooth branching lines read as roots or tentacles): angular quake cracks, 300 cm, 1.0 s, with
      -- embers glowing in them for the first half second.
      -- r23 (acceptance-sanada-r22 中 2-b: T_fx_crack_quake still read as roots): the cracks are T_fx_crack_scorch (via
      -- dark_quake / crack_quake), 5 main cracks radiating as sharp-cornered polylines, wide inside, thin outside, short side cracks.
      L.ground({ name = "NE_AwakeFissures", comment = "Burnt angular cracks multiplied into the scorch, 280 -> 300 cm, 1.0 s.", material = "gen_dark_quake", life = 1.0, count = 1, at = 0.12, dur = 1.4,
        from = 280, to = 300, z = 8, sort = -1, ease = "out", rot = "hlsl { Particles.MaterialRandom * 360.0 }", color = L.rgb(0.3, 0.26, 0.23, "saturate(Particles.Age / 0.05) * saturate((1.0 - Particles.NormalizedAge) * 2.5)") }), -- r23b: 0.45 read faint
      L.ground({ name = "NE_AwakeFissureGlow", comment = "Embers glowing in the cracks, crimson-orange, 280 -> 300 cm, 0.5 s.", material = "gen_crack_quake", life = 0.5, count = 1, at = 0.12, dur = 1.4,
        from = 280, to = 300, z = 9, sort = 0, ease = "out", rot = "hlsl { Particles.MaterialRandom * 360.0 }", color = L.rgb(1.4, 0.25, 0.06, "saturate(Particles.Age / 0.04) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
      F.fling({ name = "NE_AwakeEmbersFar", comment = "The after: 6 embers 4-10 cm thrown wide, sparse.", count = 6, at = 0.16, z = 50, shape = "ring", radius = 200, speed = { 100, 220 }, up = 160, drag = 1.0,
        life = { 0.7, 1.0 }, size = { 4, 10 }, noise = 180, tumble = 180, color = rgb(CRIMSON, F.FADE, 0.9), camera = 25, dur = 1.4 }),
      F.shape({ name = "NE_AwakeShock", comment = "A crimson floor shock (soft glow, no ring: not an area) 150 -> 520 cm in 0.25 s.", material = "gen_shape_glow", face = "ground", at = 0.12, z = 6, life = 0.25,
        from = 150, to = 520, ease = "out", color = rgb(CRIMSON, F.FADE .. " * 0.45") }),
      -- r6 (review 2026-11-15): the crimson pillar read as a pink beam through him to his feet: dropped.
      -- r22 (self-check r21, frames 742/746: the dark red mass over his body stayed with the floor layers flat on the
      -- floor; acceptance-sanada-r20 中 2): it was these 8 camera-facing dark red smoke puffs 180-240 cm at his waist,
      -- alpha 0.8: removed. The dark is the floor's alone (NE_AwakeShade, NE_AwakeScorch, NE_AwakeFissures).
      flames({ name = "NE_AwakeFire", comment = "10 flames bursting out sideways at the waist (r10: up 220 they covered his face).", count = 10, at = 0.12, life = { 0.3, 0.45 }, z = 30, burst = { 220, 360 }, up = 60, from = 120, to = 40, dur = 1.4,
        where = "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);" }),
      F.fling({ name = "NE_AwakeEmbers", comment = "The after: 10 lacquer-red embers drifting up 0.8 s, wandering.", count = 10, at = 0.3, z = 60, shape = "ring", radius = 80, speed = { 20, 60 }, up = 180, drag = 1.0,
        life = { 0.7, 0.9 }, size = { 6, 14 }, noise = 150, tumble = 180, color = rgb(CRIMSON, F.FADE, 0.9), camera = 25, dur = 1.4 }),
      coins({ name = "NE_AwakeCoins", comment = "six gold coins 50 cm flung out in a ring and falling.", count = 6, at = 0.12, life = 0.9, dur = 1.4,
        -- r6: a ring of 120 at the waist from the first frame (from one point they bunched at his chest)
        spawn = { "Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 1.0472) * 120.0, sin(float(Particles.UniqueID) * 1.0472) * 120.0, 70.0) * User.Scale };",
          "Vector Particles.Velocity = hlsl { float3(cos(float(Particles.UniqueID) * 1.0472) * 140.0, sin(float(Particles.UniqueID) * 1.0472) * 140.0, 200.0) * User.Scale };" },
        update = { "GravityForce(Gravity = (0.0, 0.0, -1200.0));", F.SOLVE,
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 50.0 * %s };"):format(L.S), L.color(rgb(GOLD, F.FADE, 1.4)) } }), -- r3: nearer, fading before they land
      },
    })
  end

  -- `b06t_hit_shake` (each attack landing while R lasts: method 7.5 "an ult that changes the attack has an ult hit").
  -- Strength 2-3, every attack at double speed: the cross spear's X in crimson fire with a gold coin glint at its
  -- crossing, a fire burst, a lacquer core, gold sparks; 0.4 s.
  E.b06t_cross_hit = function(_)
    return L.system({
      name = "NS_gen_b06t_cross_hit",
      comment = "B06 日本第一武士 hit (redesign 2026-11-15): crimson X of the cross spear, gold coin glint at its crossing, fire burst, lacquer core, gold sparks; 0.4 s.",
      props = { "Color Tint = (1.0, 0.1, 0.04, 1.0)" },
      dur = 0.6,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 300.0)",
      emitters = {
        F.dark({ name = "NE_Core", comment = "Lacquer core 160 cm.", face = "camera", z = 100, camera = 40, from = 140, to = 180, life = 0.2, alpha = 0.75, rgb = LACQUER }),
        F.shape({ name = "NE_CutA", comment = "Crimson cut 20 x 300 cm.", material = "gen_shape_streak_red", z = 100, camera = 55, life = 0.18, from = 1.0, to = 1.0, w = 20, h = 300, rot = 45,
          color = rgb(CRIMSON, F.HOLD, 1.5) }),
        F.shape({ name = "NE_CutB", comment = "The crossing cut.", material = "gen_shape_streak_red", at = 0.02, z = 100, camera = 55, life = 0.16, from = 1.0, to = 1.0, w = 20, h = 300,
          rot = -45, color = rgb(CRIMSON, F.HOLD, 1.5) }),
        coins({ name = "NE_Coin", comment = "A gold coin 60 cm at the crossing.", count = 1, life = 0.2,
          spawn = { L.pos(0, 0, 100) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 70.0, Particles.NormalizedAge) * %s * %s };"):format(L.S, F.peak(0.02, 0.5, 0.02)), L.color(rgb(GOLD, F.FADE, 1.4)) } }),
        F.light({ name = "NE_Light", comment = "Crimson hit light 250 cm, 0.12 s, k 0.5 (every attack at double speed: short and small).", z = 100, radius = 250, life = 0.12, color = { 1.0, 0.1, 0.04 }, k = 0.5 }),
        smoke({ name = "NE_Smoke", comment = "The after: 2 dark smoke puffs 80 -> 120 cm, 0.35 s, wandering.", count = 2, at = 0.05, life = { 0.3, 0.4 }, z = 80, radius = 20, up = 50, from = 80, to = 120, noise = 120, alpha = 0.6 }),
        flames({ name = "NE_Fire", comment = "3 small flames bursting at the chest (r11: 5 of 100 cm hid his head and the coin).", count = 3, life = { 0.18, 0.26 }, z = 60, burst = { 200, 380 }, up = 30, from = 50, to = 20 }),
        F.fling({ name = "NE_Sparks", comment = "10 gold sparks.", count = 10, z = 100, radius = 10, speed = { 350, 750 }, drag = 4.5, life = { 0.14, 0.26 }, size = { 6, 40 },
          color = rgb(GOLD, F.FADE, 1.2), camera = 45 }),
      },
    })
  end

  -- `b06t_haste_glow` (R 全軍 haste on every ally on the map, 15 s). Strength 1, many: the red army on the march —
  -- crimson wind streaks low at the feet, left behind in the world. No ring.
  E.b06t_army_haste = function(_)
    return L.system({
      name = "NS_gen_b06t_army_haste",
      comment = "B06 日本第一武士 army haste (redesign 2026-11-15): crimson wind streaks low at the feet, left behind; loops, light.",
      props = { "Color Tint = (1.0, 0.1, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -20.0, 400.0, 400.0, 200.0)",
      emitters = {
        F.fling({ name = "NE_Wind", comment = "10 crimson wind streaks a second at the feet, left behind.", rate = 10, loop = "Infinite", world = true, shape = "ring", radius = 35, z = 25,
          speed = { 5, 20 }, up = 30, drag = 1.0, life = { 0.25, 0.4 }, size = { 8, 60 }, color = rgb(CRIMSON, F.FADE, 1.2) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b06_thrust` / `b06_strike` (his attack: the family rows fx_swing_sanada_yukimura / fx_strike_sanada_yukimura play
  -- these through `also`). Strength 1: the thrust a crimson streak forward along the spear, 0.12 s; the strike a
  -- small crimson X and gold sparks on the foe, 0.2 s.
  E.b06_thrust = function(_)
    return L.system({
      name = "NS_gen_b06_thrust",
      comment = "B06 attack thrust (redesign 2026-11-15, r2): crimson streak toward the foe, 0.12 s.",
      props = { "Color Tint = (1.0, 0.1, 0.04, 1.0)", F.TRACER_PROPS[1] },
      dur = 0.4,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        -- r8: it grew both ways from the middle (a floating stub first); now from the hand. r9: at 40 it lay at the knee
        -- (the system's Z is the actor's, about the knee); 55 is the spear. A near-black hard line under pure red.
        -- r7 (review 2026-11-15): thin and see-through on the yellow-green grass it read orange; it ended over his head and
        -- ran 150 px past him; lit only 3 frames. Now from the hand to the foe (its length the way there) at spear height 60,
        -- a lacquer-black line under a crimson one, 0.18 s, 0.03 s late.
        -- r10: the near-black under-line never read darker than 0.85 of the grass; dropped (the pure red line reads red alone).
        L.emitter({ name = "NE_Thrust", comment = "Pure red line 36 cm from the hand to the foe at spear height, growing forward (r9: CRIMSON read orange).", material = "gen_shape_streak_red", life = 0.18, count = 1, at = 0.05, dur = 0.4,
          world = true, face = "axis", camera = 10,
          spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) * clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 400.0 * User.Scale) * 0.5 * saturate(Particles.Age / 0.05) + float3(0.0, 0.0, 55.0) * User.Scale };" },
          update = { "Position Particles.Position = hlsl { float3(0.0, 0.0, 0.0) + Engine.Owner.Position + normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) * clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 400.0 * User.Scale) * 0.5 * saturate(Particles.Age / 0.05) + float3(0.0, 0.0, 55.0) * User.Scale };", "Vector Particles.SpriteAlignment = hlsl { normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) };", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            "Vector2 Particles.SpriteSize = hlsl { float2(36.0 * User.Scale, clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 400.0 * User.Scale) * saturate(Particles.Age / 0.05)) };", L.color(L.rgb(0.9, 0.0, 0.0, F.HOLD)) } }),
      },
    })
  end
  E.b06_strike = function(_)
    return L.system({
      name = "NS_gen_b06_strike",
      comment = "B06 attack strike (redesign 2026-11-15): small crimson X, flash, gold sparks; 0.2 s.",
      props = { "Color Tint = (1.0, 0.1, 0.04, 1.0)" },
      dur = 0.4,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Flash 90 cm.", material = "gen_shape_glow", z = 100, camera = 40, life = 0.08, from = 80, to = 100, color = rgb(HOT, F.FADE) }),
        F.shape({ name = "NE_CutA", comment = "Crimson cut 10 x 160 cm.", material = "gen_shape_streak_red", z = 100, camera = 55, life = 0.14, from = 1.0, to = 1.0, w = 10, h = 160, rot = 45,
          color = rgb(CRIMSON, F.HOLD, 1.2) }),
        F.shape({ name = "NE_CutB", comment = "The crossing cut.", material = "gen_shape_streak_red", z = 100, camera = 55, life = 0.14, from = 1.0, to = 1.0, w = 10, h = 160, rot = -45,
          color = rgb(CRIMSON, F.HOLD, 1.2) }),
        F.fling({ name = "NE_Sparks", comment = "5 gold sparks.", count = 5, z = 100, radius = 8, speed = { 300, 550 }, drag = 5.0, life = { 0.1, 0.18 }, size = { 5, 30 },
          color = rgb(GOLD, F.FADE, 1.2), camera = 45 }),
      },
    })
  end
end
