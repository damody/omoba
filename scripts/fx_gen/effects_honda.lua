-- A07 本多忠勝, redesigned 2026-11-13 (docs/character_pipeline/vfx-design/honda.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: iron weight and red thunder falling with the spear 蜻蛉切 —
-- slow to gather, heavy to land, a long rumble after. Red thunder is the body of every effect; gold only for the
-- unbreakable guard (毫髮無傷); the dark is iron-brown, not black. Signature: the jagged red bolt (gen_shape_bolt) and the
-- cracked, shaken floor. Every shape is procedural (M_OmFxShape), so nothing shows its pixels however big it is drawn.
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

-- w9 (acceptance batch106 輕: 775-786 one long red line crossed his ankles): the cracks were placed 270-280 cm out without
-- User.Scale while their length had it, so their inner ends reached his feet, and two cracks on near-opposite spokes read
-- as one line through him. Now n cracks (n odd: no two opposite) on evenly spaced spokes turned by a per-cast phase
-- (hashed from where it lands) with a small jitter, each starting `inner` cm out (outside his selection ring), all in
-- User.Scale. `len` is the longest the crack grows to.
local function spokes(n, inner, len)
  local a = ("(6.2832 * ((float(Particles.UniqueID) + 0.12 * (Particles.MaterialRandom - 0.5)) / %d.0 + frac(sin(dot(Engine.Owner.Position.xy, float2(12.9898, 78.233))) * 43758.5453)))"):format(n)
  local dir = ("float3(cos(%s), sin(%s), 0.0)"):format(a, a)
  return ("Position Particles.Position = hlsl { %s * %s * User.Scale + float3(0.0, 0.0, 25.0) };"):format(dir, ("%.1f"):format(inner + len / 2)),
    { ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(dir), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" }
end

-- Colours. The red thunder takes the cue's tint (registry: ~ (1.0, 0.06, 0.03)); these are the fixed ones.
local IRON = { 0.05, 0.025, 0.02 } -- the dark under everything: iron-brown
local ROCK = { 0.16, 0.07, 0.05 } -- rock chips, alpha-blended
local GOLD = { 4.0, 1.9, 0.2 } -- the guard (r1: 2.4 green read white-yellow)
local WHITE_HOT = { 4.0, 2.2, 1.6 }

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

-- 7.6 (精緻度, 2026-11-16 re-review): red streaks drawn in to the centre over t s before the burst (前搖).
local function gather(L, o)
  local a = "(frac(abs(sin(float(Particles.UniqueID) * 7.3 + 2.7)) * 43758.5453) * 6.2832)"
  local k = ("saturate(Particles.Age / %s)"):format(L.num(o.t))
  return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_streak", life = o.t, count = o.n, dur = o.dur or 1.0, face = "axis", camera = 30, sort = 3,
    spawn = { "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
    -- o.stop (w5, acceptance batch91 輕 2): the streaks end this far out instead of crossing his body at knee height.
    update = { ("Position Particles.Position = hlsl { float3(cos(%s), sin(%s), 0.0) * (%s + (%s - %s) * (1.0 - %s * %s)) * User.Scale + float3(0.0, 0.0, %s) * User.Scale };")
        :format(a, a, L.num(o.stop or 0), L.num(o.r), L.num(o.stop or 0), k, k, L.num(o.z or 100)),
      ("Vector Particles.SpriteAlignment = hlsl { float3(cos(%s), sin(%s), 0.0) };"):format(a, a),
      ("Vector2 Particles.SpriteSize = hlsl { float2(6.0, %s * (1.0 - 0.6 * %s)) * User.Scale };"):format(L.num(o.len or 110), k),
      L.color(L.tint(o.k or 4.0, ("saturate(Particles.Age / 0.03) * (1.0 - %s * %s)"):format(k, k))) } })
end

return function(E)
  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07e_slam` (赤雷擊: the spear smashed into the floor, every enemy within 525 hit and slowed). Strength 4.
  -- 0-0.05 s the floor pressed dark and the white-hot strike at the spear; the great bolt down the spear; 6 + 5 bolts
  -- over the area a beat apart (the thunder rolling on); a shock ring racing out to the real 525 edge in 0.3 s; cracks
  -- of red light lying on the floor; rock chips thrown up and falling; dust rolling low; the edge ring held 0.8 s so
  -- the slowed zone reads. 1.2 s.
  E.a07e_red_thunder = function(L)
    local edge = radius(525) * 2 -- 1346 hero-cm across
    -- batch108 (acceptance-batch107 輕: the cracks started too far out to read as bursting from under him): inner end
    -- 70 cm, at his feet; spokes stay odd and evenly spaced, so no two of them make one line through him.
    local crack_place, crack_spawn = spokes(5, 70, edge * 0.32)
    return L.system({
      name = "NS_gen_a07e_red_thunder",
      comment = "A07 赤雷擊 (redesign 2026-11-13 / 2026-12-20, zero flipbooks): dark floor, burnt quake cracks, white-hot strike, great bolt, rolling bolts over 525, shock ring to the edge, floor cracks, rock chips, procedural shockwave dust, held edge ring; 1.2 s.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)" },
      dur = 1.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        F.debug_range(525),
        F.dark({ z = 22, name = "NE_Shade", comment = "The whole area pressed iron-dark, 55 %, 1.0 s.", from = edge * 0.95, to = edge, life = 1.0, alpha = 0.55, rgb = IRON }),
        F.dark({ name = "NE_Crater", comment = "Crater 380 cm at the spear, 85 %, 1.2 s.", from = 340, to = 400, life = 1.2, alpha = 0.85, rgb = IRON, z = 23 }),
        L.ground({ name = "NE_QuakeScorch", comment = "Angular burnt quake cracks multiplied into the floor 580 cm, 1.15 s.", material = "gen_dark_quake", life = 1.15, count = 1, dur = 1.4,
          from = 520, to = 585, z = 24, sort = -1, color = L.rgb(0.38, 0.26, 0.24, "saturate(Particles.Age / 0.04) * saturate((1.0 - Particles.NormalizedAge) * 2.2)") }),
        F.shape({ name = "NE_Shock", comment = "Shock ring 140 cm -> the 525 edge in 0.3 s, eroding.", material = "gen_shape_ring", face = "ground", z = 26, life = 0.32,
          from = 140, to = edge, ease = "out", rot = "random", color = L.tint(3.0, F.FADE) }),
        F.shape({ name = "NE_Edge", comment = "Edge ring at the border, held 0.8 s: the slowed zone.", material = "gen_shape_ring", face = "ground", z = 27, life = 0.85,
          at = 0.12, from = edge * 0.96, to = edge, ease = "out", rot = "random", color = L.tint(2.2, "saturate(4.0 * " .. F.FADE .. ") * " .. F.FADE) }),
        -- w7 (acceptance batch101 輕: centred on the slam at a random turn, 778-786 still drew long level lines across his
        -- ankles): each crack lies along its own spoke, centred 280 cm out, so it runs out from 65-90 cm round the slam.
        F.shape({ name = "NE_Cracks", comment = "5 cracks of red light on evenly spaced spokes from 70 cm round the slam, 380-430 cm long, 0.6 s (r2: full-length thin cracks read as scribbles; w9: never one line through him).", material = "gen_shape_bolt", face = "axis",
          place = crack_place, spawn = crack_spawn,
          count = 5, life = { 0.45, 0.65 }, from = edge * 0.28, to = edge * 0.32, w = 0.18, h = 1.0, color = L.tint(2.2, F.FADE .. " * " .. F.FADE) }),
        -- r15 (acceptance-honda-r14 中 1: an untextured white blob is "brighter, not finer"): a small white-hot core (2 frames)
        -- inside red rays with a chipped edge (F.flare).
        F.shape({ name = "NE_Strike", comment = "White-hot core 90 cm at the spear, 2 frames, pulled 160 toward the camera.", material = "gen_shape_glow", z = 40, camera = 160, life = 0.07,
          from = 80, to = 100, color = rgb(WHITE_HOT, F.FADE) }),
        F.flare({ name = "NE_Flare", comment = "Red rays 420 cm at the strike, up in a frame, gone in 3.", z = 60, camera = 160, size = 420, color = { 4.0, 0.45, 0.22 }, k = 0.9 }),
        F.light({ name = "NE_Light", comment = "The strike lights the area red, 1400 cm, 0.3 s, low so the foe is lit (r14 輕 2: not seen on him).", z = 110, radius = 1400, life = 0.3, color = { 1.0, 0.1, 0.05 }, k = 9.0 }),
        F.bolts({ name = "NE_BoltMain", comment = "The great bolt down the spear, 760 cm tall.", count = 1, h = 760, w = 200, k = 3.9 }),
        F.bolts({ name = "NE_BoltsA", comment = "6 bolts striking over the area at once.", count = 6, at = 0.02, r = radius(525) * 0.85, h = 520, w = 140, k = 3.3 }),
        F.bolts({ name = "NE_BoltsB", comment = "5 more a beat later, the thunder rolling on.", count = 5, at = 0.14, r = radius(525) * 0.85, h = 440, w = 120, k = 2.8 }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Sparks", comment = "10 short red sparks thrown out low (r2: long fast ones crossed the screen).", count = 10, z = 30, radius = 40, speed = { 600, 1200 }, up = 200, drag = 5.0,
          life = { 0.18, 0.3 }, size = { 24, 24 }, color = L.tint(5.0, F.FADE) }),
        F.fling({ name = "NE_Chips", comment = "10 rock chips thrown up, tumbling and falling.", material = "gen_shape_shard", tumble = 720, keep = true, count = 10, z = 20, radius = 50,
          speed = { 250, 550 }, up = 450, drag = 0.8, gravity = 2200, life = { 0.45, 0.65 }, size = { 16, 26 }, color = rgb(ROCK, "1.0 * " .. F.HOLD) }),
        L.emitter({ name = "NE_Dust", comment = "10 single-texture procedural shockwave dust plumes rolling out low (T_fx_honda_quake_dust + M_OmFxProc, zero flipbooks).", material = "gen_proc_honda_dust", life = { 0.75, 1.05 }, count = 10,
          at = 0.05, dur = 1.4, sort = -1,
          spawn = { L.pos(0, 0, 26), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 90.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 300.0, Maximum = 520.0));",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", F.noise(80, 2), F.SOLVE,
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 40.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(110.0, 205.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.28, 0.19, 0.17, 0.74 * sin(Particles.NormalizedAge * 3.14159))") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07r_crit` (碎擊槍 crit, at the struck target; the FlowHMR crits thrust, rip up and smash down, so no direction).
  -- 2026-11-16 user review: "本多沒開大時的普攻特效太炫了" — his plain attacks, crits included, stay quiet; the big look is
  -- 戰國最強's alone (a07t_cleave). One short crescent cut, a small white-hot flash and a few metal sparks; 0.25 s.
  -- (r3-r12: an iron-dark core, two crossing 360-460 cm cuts, a red bolt stub and a 320 cm four-point star burst.)
  E.a07r_crit = function(L)
    return L.system({
      name = "NS_gen_a07r_crit",
      comment = "A07 crit (redesign 2026-11-13 / 2026-12-20, zero flipbooks; quiet 2026-11-16): one short crescent cut 180 cm, compact red bolt jolt, small white-hot flash, 6 metal sparks; 0.25 s.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)" },
      dur = 0.5,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Cut", comment = "One crescent cut 160 -> 200 cm, eroding as it opens, 0.16 s.", material = "gen_shape_arc", z = 100, camera = 50,
          life = 0.16, from = 160, to = 200, rot = 35, spin = 20, color = L.tint(3.0, F.FADE) }),
        F.bolts({ name = "NE_CritJolt", comment = "Compact red thunder jolt 135 cm at the spear blow, 0.09 s.", count = 1, h = 135, w = 46, k = 3.0, camera = 48, life = { 0.08, 0.1 } }),
        F.shape({ name = "NE_Flash", comment = "Small white-hot flash 70 cm, 0.08 s, peaking 1.4 x (7.6).", material = "gen_shape_glow", z = 100, camera = 50, life = 0.08, from = 60, to = 80,
          color = rgb(WHITE_HOT, ("0.8 * %s * %s"):format(F.FADE, F.peak(0.025, 0.4, 0.02))) }),
        F.dark({ z = 22, name = "NE_Scar", comment = "A small iron-dark scar 140 cm under the foe, 0.35 s (7.6: ground, quiet).", from = 120, to = 150, life = 0.35, alpha = 0.6, rgb = IRON }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Metal", comment = "6 small metal sparks.", count = 6, z = 100, radius = 10, speed = { 300, 600 }, drag = 4.5,
          life = { 0.12, 0.22 }, size = { 14, 14 }, color = rgb({ 4.0, 3.0, 1.4 }, F.FADE), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07t_cleave` (戰國最強: every attack while it lasts splashes on the foes within 365 of him; the cue plays once at
  -- the main target). 2026-11-13 user review: "開大後的普攻因為有混沌擴散，應該要有混沌雷爆" — the splash is chaos
  -- thunder bursting out of the struck foe. Strength 3, every attack (his attack speed is multiplied): a dark chaos
  -- core, five red bolts bursting round it, the floor lit red out toward the splash range (a soft disc: a hit is no
  -- area, no ring), crackling sparks; 0.4 s. Before 2026-11-13 the shared NS_gen_heavy_hit, then a small bolt.
  E.a07t_cleave = function(L)
    local reach = radius(365) * 2 -- the splash range, drawn round the struck foe
    return L.system({
      name = "NS_gen_a07t_cleave",
      comment = "A07 戰國最強 chaos thunder blast on each attack (redesign 2026-11-13 / 2026-12-20, zero flipbooks): dark chaos core, fireball and blast shell, 5 red bolts bursting, scorch, procedural shockwave dust & dark blast smoke, debris, sparks; 0.6 s.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)" },
      dur = 0.6,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-reach / 2 - 80, -reach / 2 - 80, reach / 2 + 80, reach / 2 + 80),
      emitters = {
        F.debug_range(365, 0.6),
        F.dark({ name = "NE_Core", comment = "Dark chaos core 200 cm at the body, 0.25 s.", face = "camera", z = 100, camera = 40, from = 170, to = 230, life = 0.25, alpha = 0.8, rgb = IRON }),
        F.shape({ name = "NE_Flash", comment = "Hot red flash 160 -> 220 cm, 0.07 s (r7: the blast's first frame; review 2026-11-15: 360 white covered the foe).", material = "gen_shape_glow", z = 100, camera = 45, life = 0.07,
          from = 160, to = 220, color = rgb(WHITE_HOT, ("%s * %s"):format(F.FADE, F.peak(0.025, 0.5, 0.02)), 0.8) }),
        F.light({ name = "NE_Light", comment = "The blast lights the foes red-orange, 500 cm, 0.18 s (7.6).", z = 140, radius = 500, life = 0.18, color = { 1.0, 0.25, 0.08 }, k = 5.0 }),
        -- r7 (2026-11-14 user review: "混沌擴散要有爆破感"): a fireball blowing out of the struck foe, a scorch and dust
        -- blown low over the floor toward the splash range, debris and dark smoke thrown out.
        F.shape({ name = "NE_Fireball", comment = "Fireball 120 -> 320 cm blowing out, red-orange, 0.2 s (review 2026-11-15: 460 hid the foe).", material = "gen_shape_glow", z = 100, camera = 35, life = 0.2,
          from = 120, to = 320, ease = "out", color = rgb({ 4.0, 0.9, 0.2 }, F.FADE .. " * " .. F.FADE, 1.2) }),
        F.shape({ name = "NE_Blast", comment = "Hot red blast shell 120 -> 340 cm, eroding as it grows, 0.2 s.", material = "gen_shape_shell", z = 100, camera = 38, life = 0.2,
          from = 120, to = 340, ease = "out", rot = "random", color = L.tint(5.0, F.FADE) }),
        F.dark({ z = 22, name = "NE_Scorch", comment = "Blast scorch 260 cm under the foe, 75 %, 0.6 s (a hit is no area: no ring).", from = 220, to = 280, life = 0.6, alpha = 0.75,
          rgb = IRON }),
        F.fling({ name = "NE_Dustwave", comment = "12 single-texture procedural dust plumes blown out low over the floor toward the splash range.", material = "gen_proc_honda_dust", tumble = 90, count = 12,
          z = 25, shape = "ring", radius = 60, speed = { reach * 0.9, reach * 1.4 }, drag = 4.0, life = { 0.35, 0.5 }, size = { 96, 96 },
          color = "float4(0.28, 0.18, 0.15, 0.68 * sin(Particles.NormalizedAge * 3.14159))" }),
        F.fling({ name = "NE_Debris", comment = "8 rock chips blown up and out, tumbling and falling.", material = "gen_shape_rock", tumble = 720, keep = true, count = 8, z = 40,
          radius = 30, speed = { 400, 750 }, up = 380, drag = 1.0, gravity = 2400, life = { 0.4, 0.55 }, size = { 18, 28 }, color = rgb(ROCK, "1.0 * " .. F.HOLD) }),
        L.emitter({ name = "NE_Smoke", comment = "6 single-texture procedural dark blast smoke puffs thrown out and rising (zero flipbooks).", material = "gen_proc_honda_dust", life = { 0.45, 0.62 },
          count = 6, at = 0.04, dur = 0.8, sort = -1,
          spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 250.0, Maximum = 450.0));",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", F.noise(80, 2), F.SOLVE,
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 50.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(95.0, 185.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.22, 0.08, 0.06, 0.76 * sin(Particles.NormalizedAge * 3.14159))") } }),
        F.bolts({ name = "NE_Burst", comment = "5 red bolts 260 cm bursting round it.", count = 5, r = 110, h = 260, w = 80, k = 3.6, life = { 0.12, 0.18 } }),
        F.bolts({ name = "NE_Centre", comment = "One bolt 300 cm through the body.", count = 1, h = 300, w = 90, k = 4.0, camera = 50, life = { 0.1, 0.14 } }),
        F.shape({ name = "NE_Floor", comment = "Red light on the floor out toward the splash range, 0.3 s (a soft disc, not a ring).", material = "gen_shape_glow", face = "ground", z = 24,
          life = 0.3, from = reach * 0.4, to = reach, ease = "out", color = L.tint(1.6, F.FADE) }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Sparks", comment = "20 red-hot sparks blown out (r7: 10 slower ones read as crackle, not a blast).", count = 20, z = 100, radius = 20, speed = { 700, 1300 }, drag = 5.0,
          life = { 0.16, 0.26 }, size = { 30, 30 }, color = L.tint(5.0, F.FADE), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07e_jolt` (赤雷擊's slow on each foe hit, 2-3 s). 2026-11-14 user review: "敵人也不要有下箭頭，這招不是通用技" —
  -- not the shared slow's down chevrons but his red thunder still crackling at the foe's feet: a dim red floor glow
  -- breathing and a few small red bolts a second. Strength 1 (it is on every foe in 525); no ring, no arrows; loops.
  E.a07e_jolt = function(L)
    return L.system({
      name = "NS_gen_a07e_jolt",
      comment = "A07 赤雷擊 slow on a foe (redesign 2026-11-14 / 2026-12-20, zero flipbooks): dim red floor glow breathing, small red bolts crackling at the feet; loops.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 200.0)",
      emitters = {
        F.dark({ z = 20, name = "NE_Shade", comment = "Iron-dark disc 260 cm under the foe, alpha 0.5 (r11: the red glow alone never read on grass; at z 45 it rose to the waist: the system's Z is the actor's).", from = 250, to = 270, life = 1.0, rate = 1.5, loop = "Infinite",
          alpha = 0.5, rgb = IRON, curve = F.PULSE }),
        F.shape({ name = "NE_Floor", comment = "Dim red floor glow 230 cm on the dark disc, breathing.", material = "gen_shape_glow", face = "ground", z = 22, life = 0.8, rate = 2.5, loop = "Infinite",
          from = 220, to = 240, color = L.tint(1.2, F.PULSE) }),
        F.shape({ name = "NE_Core", comment = "A small red core 60 cm at the feet, flickering (7.6: core).", material = "gen_shape_glow", z = 30, camera = 20, life = 0.3, rate = 4, loop = "Infinite",
          from = 50, to = 70, color = L.tint(2.0, "(0.6 + 0.4 * step(0.5, frac(Particles.NormalizedAge * 3.0))) * " .. F.PULSE) }),
        F.shape({ name = "NE_Scars", comment = "Red thunder scars lying on the floor, 2 a second, 0.6 s (7.6: residue).", material = "gen_shape_bolt", face = "ground", z = 23, rate = 2, loop = "Infinite",
          life = 0.6, from = 120, to = 130, w = 0.18, h = 1.0, rot = "random", color = L.tint(1.6, F.FADE .. " * " .. F.FADE) }),
        F.bolts({ name = "NE_Crackle", comment = "8 small low red bolts a second over the disc (r11: 6 at the feet only).", rate = 8, loop = "Infinite", r = 100, h = 60, w = 36, k = 4.0, life = { 0.08, 0.12 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07w_convert` (毫髮無傷's damage conversion, the visible half of the skill; the guard's gold, a07w_shield, already
  -- covers him for the same time). 2026-11-14: not the shared buff chevrons — only a few gold motes rising; loops.
  E.a07w_convert = function(L)
    return L.system({
      name = "NS_gen_a07w_convert",
      comment = "A07 毫髮無傷 conversion status (redesign 2026-11-14 / 2026-12-20, zero flipbooks): onset gold rays, procedural golden aegis wave, inward-absorbing vital gold threads, rising gold motes (no generic chevrons); loops.",
      props = { "Color Tint = (1.0, 0.65, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_OnsetRays", comment = "Initial golden guard flare 185 cm (first loop only).", material = "gen_flare_rays", z = 98, camera = 44,
          life = 0.18, count = 1, loop = "Infinite", dur = 1.0, from = 135, to = 185, ease = "out", rot = "random", spin = 24,
          color = rgb(GOLD, "(1.0 - step(0.25, Emitter.Age)) * pow(1.0 - Particles.NormalizedAge, 2.0)") }),
        L.emitter({ name = "NE_AegisWave", comment = "Single-texture procedural golden conversion membrane 182 cm breathing softly.", material = "gen_proc_aegis",
          life = 1.0, rate = 1.6, loop = "Infinite", dur = 1.0, camera = 32,
          spawn = { L.pos(0, 0, 98), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = {
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 24.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(192.0, 176.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(rgb(GOLD, "0.34 * " .. F.PULSE, 0.85)),
          } }),
        L.emitter({ name = "NE_AbsorbThreads", comment = "6 golden threads a second drawn inward to the chest (absorbing incoming damage into health).",
          material = "gen_shape_streak", life = 0.45, rate = 6, loop = "Infinite", dur = 1.0, face = "velocity", camera = 34,
          spawn = { L.pos(0, 0, 95),
            "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 110.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = -220.0, Maximum = -150.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 45.0));" },
          update = { F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(7.0, 36.0) * %s * %s };"):format(F.PULSE, L.S),
            L.color(rgb(GOLD, "0.85 * " .. F.PULSE)) } }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Motes", comment = "6 round gold motes a second rising.", rate = 6, loop = "Infinite", shape = "ring", radius = 40, z = 35, speed = { 5, 18 }, up = 160,
          drag = 1.0, noise = 65, life = { 0.55, 0.85 }, size = { 10, 12 }, color = rgb(GOLD, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07d_cast` (奮起: he whirls the spear in a figure eight, heals and is roused). Strength 3. Two crescents sweeping
  -- 540 degrees round him on the floor and one round the body, the floor pressed dark, a flash and red embers rising;
  -- 0.7 s.
  E.a07d_rouse = function(L)
    local function sweep(name, comment, offset, size, z, face)
      return F.shape({ name = name, comment = comment, material = "gen_shape_arc", face = face, z = z, camera = face == nil and 40 or nil, life = 0.45,
        from = size * 0.9, to = size, rot = offset, spin = 540, color = L.tint(2.2, F.PULSE) }) -- r9: 4.0 read faint; r10: 6.0 read gold-orange (7.5: keep red near 1, a dark floor under it)
    end
    return L.system({
      name = "NS_gen_a07d_rouse",
      comment = "A07 奮起 (redesign 2026-11-13 / 2026-12-20, zero flipbooks): dark floor, two crescents sweeping on the floor, one round the body, flash, procedural battle-steam dust, rising embers; 0.7 s.",
      props = { "Color Tint = (1.0, 0.08, 0.03, 1.0)" }, -- r11: (1.0, 0.38, 0.06) in the registry read gold-orange; the main red
      dur = 0.9,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 400.0)",
      emitters = {
        F.dark({ z = 22, name = "NE_Shade", comment = "Floor pressed dark 320 cm.", from = 300, to = 330, life = 0.6, alpha = 0.55, rgb = IRON }),
        sweep("NE_SweepA", "Crescent 380 cm sweeping round on the floor.", 0, 380, 26, "ground"),
        sweep("NE_SweepB", "The second crescent, opposite.", 180, 380, 27, "ground"),
        sweep("NE_SweepBody", "Crescent 320 cm round the body, facing the camera.", 90, 320, 100, nil),
        F.shape({ name = "NE_Flash", comment = "Body flash 160 -> 240 cm, 0.16 s, peaking 1.5 x (7.6).", material = "gen_shape_glow", z = 100, camera = 45, life = 0.16, from = 160, to = 240,
          color = L.tint(2.4, ("%s * %s"):format(F.FADE, F.peak(0.03, 0.5, 0.025))) }),
        F.light({ name = "NE_Light", comment = "A red light 450 cm as he is roused, 0.25 s.", z = 150, radius = 450, life = 0.25, color = { 1.0, 0.1, 0.05 }, k = 5.0 }),
        -- r15 (acceptance-honda-r14 嚴 1: at Strength 1 over his whole body it tore his helmet and spear apart): the ring
        -- mask (nothing inside 0.55 of the radius, so never on him) at Strength 0.12, the air round him only.
        F.shape({ name = "NE_Heat", comment = "Heat shimmer in a ring round him (inner 0.55 masked), 360 -> 440 cm, 0.7 s (distort_ring).", material = "gen_distort_ring", z = 110, life = 0.7, count = 1,
          from = 360, to = 440, camera = 20, color = "float4(1.0, 1.0, 1.0, " .. F.PULSE .. ")" }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Embers", comment = "18 red embers rising round him.", count = 18, at = 0.1, shape = "ring", radius = 80, z = 20, speed = { 20, 80 }, up = 560,
          drag = 1.8, noise = 120, life = { 0.35, 0.6 }, size = { 24, 24 }, color = L.tint(2.4, F.FADE) }), -- r11: 5.0 x the tint read gold
        L.emitter({ name = "NE_RouseDust", comment = "5 single-texture procedural red-iron battle-steam puffs kicked out low by the spear whirl.", material = "gen_proc_honda_dust",
          life = { 0.45, 0.65 }, count = 5, at = 0.05, dur = 0.9, sort = -1,
          spawn = { L.pos(0, 0, 32), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 75.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 120.0, Maximum = 240.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 95.0));", "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(85.0, 150.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.38, 0.1, 0.07, 0.6 * sin(Particles.NormalizedAge * 3.14159))") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07d_glow` (奮起's status: attack speed while it lasts). Strength 1, it sits on him for seconds: a faint red heat
  -- ring breathing at the feet and an ember now and then; loops. Before 2026-11-13 the shared NS_gen_buff_aura.
  E.a07d_roused = function(L)
    return L.system({
      name = "NS_gen_a07d_roused",
      comment = "A07 奮起 status (redesign 2026-11-13 / 2026-12-20, zero flipbooks): faint red heat disc breathing at the feet, rising embers, crackling bolts; loops.",
      props = { "Color Tint = (1.0, 0.08, 0.03, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 320.0)",
      emitters = {
        F.dark({ z = 22, name = "NE_Shade", comment = "Feet pressed dark 280 cm, past the team ring, so the red reads on a sunny floor (r11: 200 at 0.4 never read).", from = 270, to = 290, life = 1.2, rate = 1.2, loop = "Infinite",
          alpha = 0.6, rgb = IRON, curve = F.PULSE }),
        F.shape({ name = "NE_Heat", comment = "Red heat glowing on the floor 210 cm, breathing, 1.2 s each (r5: a soft disc, not a ring: only an area draws a ring).", material = "gen_shape_glow",
          face = "ground", z = 24, life = 1.2, rate = 1.6, loop = "Infinite", from = 270, to = 290, color = L.tint(1.4, F.PULSE) }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Embers", comment = "14 red embers a second rising.", rate = 14, loop = "Infinite", shape = "ring", radius = 60, z = 20, speed = { 5, 20 }, up = 320,
          drag = 1.0, noise = 80, life = { 0.5, 0.8 }, size = { 26, 26 }, color = L.tint(2.4, F.FADE) }),
        F.bolts({ name = "NE_Sparks", comment = "A small red bolt at the feet now and then (1.5 a second), the thunder still in him.", rate = 1.5, loop = "Infinite",
          r = 50, h = 140, w = 50, k = 3.0, life = { 0.08, 0.12 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- 毫髮無傷: gold over the whole body, the one place gold is used. A halo drawn behind him (pushed away from the
  -- camera) so he stands dark against it, and a faint deep-gold layer in front. once: one burst (the cast), else a
  -- steady glow (the status).
  local function golden_body(L, o)
    local k = o.k or 1.0
    local function alpha(a) return o.once and (a .. " * " .. F.FADE) or (a .. " * " .. F.PULSE) end
    local function layer(name, comment, z, size, camera, gain, a)
      return F.shape({ name = name, comment = comment, material = "gen_shape_glow", life = o.life or 0.8, count = o.once and 1 or nil,
        rate = (not o.once) and 2.5 or nil, loop = (not o.once) and "Infinite" or nil, z = z, camera = camera, from = size, to = size * 1.1,
        color = rgb({ GOLD[1] * gain * k, GOLD[2] * gain * k, GOLD[3] * gain * k }, alpha(a)) })
    end
    return table.concat({
      layer("NE_GoldHalo", "Gold halo 320 cm behind the body.", 100, 320, -60, 0.45, "0.9"),
      layer("NE_GoldAura", "Gold aura 230 cm behind the body.", 110, 230, -30, 0.5, "0.9"),
      layer("NE_GoldSkin", "Faint deep gold 170 cm over the body.", 100, 170, 25, 0.3, "0.35"),
    })
  end

  -- `a07w_cast` (毫髮無傷: he plants the spear upright in an unbreakable guard). Strength 3. An upright bar of gold
  -- light where the spear stands, a shell closing in on the body as he braces, a floor ring closing, a flash at the
  -- brace and sparks glancing off; 0.6 s.
  E.a07w_unscathed = function(L)
    return L.system({
      name = "NS_gen_a07w_unscathed",
      comment = "A07 毫髮無傷 cast (redesign 2026-11-13 / 2026-12-20, zero flipbooks): upright gold spear light, procedural golden aegis dome & shell closing, floor ring closing, brace flash, glancing sparks; 0.6 s.",
      props = { "Color Tint = (1.0, 0.65, 0.2, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 420.0)",
      emitters = {
        F.dark({ z = 22, name = "NE_Shade", comment = "Floor pressed dark 280 cm.", from = 270, to = 290, life = 0.6, alpha = 0.5, rgb = IRON }),
        F.shape({ name = "NE_Spear", comment = "Upright gold bar 60 x 380 cm at the spear.", material = "gen_shape_beam", x = 20, z = 190, camera = 45, life = 0.32,
          from = 380, to = 360, w = 0.16, h = 1.0, color = rgb(GOLD, F.FADE) }),
        F.shape({ name = "NE_Shell", comment = "Thick gold shell 330 -> 250 cm closing on the body and held, 0.8 s (r3: a thin 0.5 s ring read as nothing).", material = "gen_shape_shell",
          z = 100, camera = 35, life = 0.8, from = 330, to = 250, ease = "out", rot = "random", spin = 60, color = rgb(GOLD, "0.9 * " .. F.HOLD) }),
        F.shape({ name = "NE_ProcDome", comment = "Single-texture procedural golden plate membrane 310 -> 246 cm closing with flowing noise.", material = "gen_proc_aegis",
          z = 100, camera = 33, life = 0.78, from = 310, to = 246, ease = "out", rot = "random", spin = -25, color = rgb(GOLD, "0.75 * " .. F.HOLD, 0.9) }),
        F.shape({ name = "NE_ShellFill", comment = "Faint gold inside the shell, 250 cm, 0.8 s.", material = "gen_shape_glow", z = 100, camera = 30, life = 0.8, from = 300, to = 250,
          color = rgb(GOLD, "0.3 * " .. F.HOLD, 0.6) }),
        F.shape({ name = "NE_Ring", comment = "Floor ring 320 -> 150 cm, closing.", material = "gen_shape_ring", face = "ground", z = 24, life = 0.4, from = 320, to = 150,
          ease = "out", rot = "random", color = rgb(GOLD, F.FADE) }),
        F.shape({ name = "NE_Brace", comment = "Gold flash 200 -> 100 cm at the brace, peaking 1.5 x (7.6).", material = "gen_shape_glow", at = 0.18, z = 110, camera = 45, life = 0.12, from = 200, to = 100,
          color = rgb({ 4.0, 2.2, 0.5 }, ("%s * %s"):format(F.FADE, F.peak(0.03, 0.5, 0.025)), 0.7) }),
        F.light({ name = "NE_Light", comment = "A gold light 400 cm at the brace, 0.2 s.", at = 0.18, z = 140, radius = 400, life = 0.2, color = { 1.0, 0.65, 0.2 }, k = 4.0 }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Glance", comment = "12 round gold sparks glancing off the shell.", count = 12, at = 0.18, z = 100, radius = 110, speed = { 250, 550 }, drag = 4.0,
          life = { 0.18, 0.3 }, size = { 18, 18 }, color = rgb(GOLD, F.FADE), camera = 40 }),
        golden_body(L, { life = 0.7, k = 1.1, once = true }),
      },
    })
  end

  -- `a07w_shield` (毫髮無傷's guard while it lasts; shown to Honda's own team, the status is hidden). Strength 2: gold
  -- all over, a few motes rising and glints across the body; loops.
  E.a07w_golden = function(L)
    return L.system({
      name = "NS_gen_a07w_golden",
      comment = "A07 毫髮無傷 status (redesign 2026-11-13 / 2026-12-20, zero flipbooks): the body shining gold, procedural golden ward shell, rising gold motes, glints; loops.",
      props = { "Color Tint = (1.0, 0.65, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 340.0)",
      emitters = {
        F.shape({ name = "NE_Shell", comment = "Gold shell 250 cm round him, breathing, while the guard lasts (r3: without it the guard could not be seen).", material = "gen_shape_shell",
          z = 100, camera = 35, life = 1.2, rate = 1.6, loop = "Infinite", from = 245, to = 255, rot = "random", color = rgb(GOLD, "0.55 * " .. F.PULSE) }),
        golden_body(L, { k = 1.0 }),
        F.fling({ material = "gen_shape_glow", name = "NE_Motes", comment = "10 round gold motes a second drifting up off the body (review 2026-11-15: fast and velocity-stretched they read as the generic buff's white rising lines).", rate = 10, loop = "Infinite", shape = "ring", radius = 45, z = 20, speed = { 5, 20 },
          up = 120, drag = 1.0, tumble = 1, noise = 60, life = { 0.5, 0.8 }, size = { 10, 10 }, color = rgb(GOLD, F.FADE) }),
        F.shape({ name = "NE_Glints", comment = "6 small gold four-point glints a second on the body (review 2026-11-15: the shard read as opaque white diamonds).", material = "gen_alice_star4", rate = 6, loop = "Infinite", life = 0.2, z = 100,
          camera = 55, from = 30, to = 30, w = 1.0, h = 1.0, rot = "random", spin = 90, color = rgb(GOLD, "0.8 * " .. F.PULSE),
          spawn = { "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 55.0);" } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07t_eyes` (戰國最強, the status while it lasts). Strength 5 at the start, 3 while it lasts. The start, once: a
  -- great red bolt crashing down on him, a shock ring and the floor pressed dark (the signature picture of the ult).
  -- Then, looping: red bolts crawling over his skinned body (sampled from the mesh surface), red eyes burning under
  -- the helmet, a war aura of red streaks rising, a dark pulse at the feet. Ground layers sit 20 cm up (review
  -- 2026-11-15: at 2-7 cm uneven terrain cut them into straight edges). The eyes: the system's Z is the actor's, not
  -- the floor (r: at 166 they floated over the helmet); the face is about 105 over it.
  E.a07t_strongest = function(L)
    local awake_place, awake_spawn = spokes(3, 70, 420) -- batch108: from his feet (70 cm), still never one line
    local function eye(name, y)
      return F.shape({ name = name, comment = "Eye glow 34 cm, flickering.", material = "gen_shape_glow", life = 0.25, rate = 8, loop = "Infinite", x = 14, y = y,
        z = 105, camera = 60, from = 30, to = 20, color = rgb({ 4.0, 0.5, 0.25 }, F.PULSE) })
    end
    local function skin(name, comment, material, rate, life, w, h, camera, sort, color)
      return L.emitter({ name = name, comment = comment, material = material, life = life, rate = rate, loop = "Infinite", gpu = true,
        camera = camera, sort = sort,
        -- w4 (2026-11-18): upright +-20 deg, crawling up the armour; at any angle (w3 772/786/799) the diagonal and
        -- level ones crossed his back and still read as cuts on himself.
        spawn = { L.ON_BODY, "float Particles.SpriteRotation = hlsl { (frac(Particles.MaterialRandom * 7.1) - 0.5) * 40.0 };" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (0.6 + 0.8 * frac(Particles.MaterialRandom * 13.7)) * %s };"):format(w, h, L.S),
          L.color(color) } })
    end
    return L.system({
      name = "NS_gen_a07t_strongest",
      comment = "A07 戰國最強 (redesign 2026-11-18 / 2026-12-20, zero flipbooks; HDR <= 1.8): once a great bolt crashing on him with burnt cracks and procedural scorch smoke/dust; then red bolts crawling on his body, burning eyes, Honda kamon, rising war aura, dark pulse; loops.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -20.0, 500.0, 500.0, 900.0)",
      emitters = {
        -- 2026-11-16 user review (item 11): the honda crest floating over the head while the buff lasts.
        F.kamon({ clan = "honda", color = { 1.0, 0.7, 0.15 } }),
        -- The start (emitters that play once inside the looping system).
        gather(L, { name = "NE_AwakeGather", comment = "Once, the wind-up (前搖): 20 red streaks drawn into him from 420 cm over 0.15 s (7.6); w5: 90 cm long, stopping 70 cm out (batch91 輕 2: they crossed his legs as thin level lines).", n = 20, r = 420, z = 110, t = 0.15, len = 90, stop = 70 }),
        -- w7 (acceptance batch91 / batch101 輕: a large untextured dark-brown glow behind him 772-799): the 600 cm pressed
        -- dark disc is gone, and the scorch below is the burnt cracks (T_fx_crack_scorch, multiplied) instead of a flat disc.
        F.bolts({ name = "NE_AwakeBolt", comment = "Once: a great red bolt 900 cm crashing down on him at 0.15 s.", count = 1, at = 0.15, h = 900, w = 240, k = 4.1, life = { 0.22, 0.26 } }),
        F.bolts({ name = "NE_AwakeBolts", comment = "Once: 4 smaller bolts round him a beat later.", count = 4, at = 0.25, r = 200, h = 500, w = 130, k = 3.0 }),
        F.light({ name = "NE_AwakeLight", comment = "Once: the strike lights the ground red, 1100 cm, 0.3 s (7.6).", at = 0.15, z = 250, radius = 1100, life = 0.3, color = { 1.0, 0.1, 0.05 }, k = 7.0 }),
        -- r15 (acceptance-honda-r14 中 1: 8 dark puffs of 90-180 cm at 0.22 were not seen 772-800): 14 scorch-red puffs
        -- 120 -> 260 cm, warmer and lighter than the pressed floor so they read over it, 1.2-1.6 s, rolling out then rising.
        L.emitter({ name = "NE_AwakeScorchSmoke", comment = "Once: 16 single-texture procedural scorch-red smoke plumes 105 -> 195 cm rolling out and rising after the strike, 1.2-1.6 s (T_fx_honda_quake_dust + M_OmFxProc, zero flipbooks).", material = "gen_proc_honda_dust",
          life = { 1.2, 1.6 }, count = 16, at = 0.2, dur = 1.8, sort = -1,
          spawn = { L.pos(0, 0, 40), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 110.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 150.0, Maximum = 320.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));", "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 1.6, IgnoreMass = true);", F.noise(110, 2), F.SOLVE,
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 40.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(105.0, 195.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.42, 0.1, 0.08, 0.74 * saturate(Particles.NormalizedAge * 6.0) * (1.0 - Particles.NormalizedAge))") } }),
        -- r15 7.6 ground: a scorch multiplied into the floor (M_OmFxDark), red cracks of light on it, rock dust pushed out.
        L.ground({ name = "NE_AwakeScorch", comment = "Once: the floor scorched with burnt cracks (multiply) 520 cm, 1.6 s (w7: was a flat disc).", material = "gen_dark_quake", life = 1.6, count = 1, at = 0.15, dur = 1.8,
          from = 500, to = 520, z = 21, sort = -2, color = L.rgb(0.42, 0.3, 0.28, "saturate(Particles.Age / 0.05) * saturate((1.0 - Particles.NormalizedAge) * 2.5)") }),
        -- w6 (self-check of w5, 771-782: centred on him at a random turn, the cracks ran under his knees as long level
        -- red lines, batch91 輕 2): each crack now lies along its own spoke, centred 270 cm out, so its inner end stays
        -- 60-120 cm from his feet and the 7 read as cracks running out from where he stands.
        -- w8 (acceptance batch105 輕: 775-781 the red thunder's 5 cracks and these 7 piled into one knot): 4 cracks, at
        -- 0.35 s, as the thunder's fade, so the two sets come one after the other.
        -- w9 (acceptance batch106 輕): 3 cracks on spokes 120 degrees apart (never one line through him), from 140 cm out.
        F.shape({ name = "NE_AwakeCracks", comment = "Once at 0.35 s: 3 cracks of red light running out on the floor from 70 cm round his feet, 300-420 cm long, cooling over 0.9 s.", material = "gen_shape_bolt", face = "axis",
          place = awake_place, spawn = awake_spawn,
          count = 3, at = 0.35, life = { 0.7, 0.95 }, dur = 1.8, from = 300, to = 420, w = 0.16, h = 1.0, color = L.tint(2.4, F.FADE .. " * " .. F.FADE) }),
        L.emitter({ name = "NE_AwakeDust", comment = "Once: 10 single-texture procedural rock-dust plumes pushed out low by the strike (zero flipbooks).", material = "gen_proc_honda_dust", life = { 0.6, 0.9 }, count = 10,
          at = 0.16, dur = 1.8, sort = -1,
          spawn = { L.pos(0, 0, 22), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 80.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 400.0, Maximum = 650.0));",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", F.noise(80, 2), F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(88.0, 180.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.28, 0.2, 0.17, 0.7 * sin(Particles.NormalizedAge * 3.14159))") } }),
        F.fling({ name = "NE_AwakeChips", comment = "Once: 8 rock chips 10-34 cm thrown up, tumbling and falling (sizes uneven).", material = "gen_shape_shard", tumble = 720, keep = true, count = 8, at = 0.15, dur = 1.8,
          z = 20, radius = 60, speed = { 250, 600 }, up = 500, drag = 0.8, gravity = 2200, life = { 0.5, 0.75 }, size = { 10, 34 }, color = rgb(ROCK, "1.0 * " .. F.HOLD) }),
        -- r15 7.6 residue: red embers drifting up and wandering, dense near him and sparse out wide (two emitters).
        F.fling({ material = "gen_shape_glow", tumble = 200, noise = 160, name = "NE_AwakeEmbers", comment = "Once: 16 red embers 5-20 cm near him drifting up 1.0-1.4 s.", count = 16, at = 0.2, dur = 1.8,
          shape = "ring", radius = 70, z = 40, speed = { 30, 120 }, up = 260, drag = 1.2, life = { 1.0, 1.4 }, size = { 5, 20 }, color = L.tint(3.0, F.FADE) }),
        F.fling({ material = "gen_shape_glow", tumble = 200, noise = 200, name = "NE_AwakeEmbersFar", comment = "Once: 6 embers 4-12 cm thrown wide, sparse.", count = 6, at = 0.22, dur = 1.8,
          shape = "ring", radius = 220, z = 30, speed = { 80, 200 }, up = 200, drag = 1.2, life = { 0.8, 1.2 }, size = { 4, 12 }, color = L.tint(2.4, F.FADE) }),
        F.shape({ name = "NE_AwakeFloor", comment = "Once: the floor lit red 160 -> 700 cm in 0.35 s (r5: a soft disc, not a shock ring: a buff is not an area).", material = "gen_shape_glow",
          face = "ground", z = 45, at = 0.15, life = 0.35, from = 160, to = 700, ease = "out", color = L.tint(2.4, F.FADE) }), -- r10: at 26 the grass covered it
        -- r15 (acceptance-honda-r14 中 1: a 300 px white blob hid him 4 frames): a white-hot core 90 cm, 2 frames, inside red
        -- rays 400 cm with a chipped edge, up in a frame and gone in 3, so he is seen again from 768.
        F.shape({ name = "NE_AwakeFlash", comment = "Once: white-hot core 90 cm on him at 0.15 s, 2 frames, pulled 160 toward the camera.", material = "gen_shape_glow", at = 0.15, z = 120, camera = 160,
          life = 0.07, from = 80, to = 100, color = rgb(WHITE_HOT, F.FADE) }),
        F.flare({ name = "NE_AwakeFlare", comment = "Once: red rays 400 cm round the core at 0.15 s, 3 frames.", at = 0.15, z = 130, camera = 160, size = 400, color = { 4.0, 0.45, 0.22 }, k = 0.9 }),
        -- While it lasts.
        F.dark({ z = 22, name = "NE_Shade", comment = "Dark pulse 230 cm at the feet.", from = 210, to = 250, life = 1.0, rate = 2, loop = "Infinite", alpha = 0.45, rgb = IRON,
          curve = F.PULSE }),
        F.fling({ name = "NE_Aura", comment = "6 red streaks a second rising off him.", rate = 6, loop = "Infinite", shape = "ring", radius = 50, z = 20, speed = { 5, 25 },
          up = 560, drag = 1.2, life = { 0.35, 0.55 }, size = { 20, 160 }, color = L.tint(6.0, F.FADE) }),
        skin("NE_SkinArcs", "24 red bolts a second on the body surface, flickering.", "gen_shape_bolt", 24, { 0.07, 0.13 }, 36, 80, 30, 2,
          L.tint(7.0, "step(0.3, frac(Particles.NormalizedAge * 2.0 + Particles.MaterialRandom))")),
        skin("NE_SkinBolts", "5 bolts a second crawling on the body, white-hot red (w3 2026-11-18: 70 x 160 cm crossed his chest and head and read as a cut on himself; 30 x 75 cm stays on the armour as lightning).", "gen_shape_bolt", 5, { 0.1, 0.16 }, 30, 75, 40, 3,
          L.tint(9.0, "step(0.25, frac(Particles.NormalizedAge * 1.6 + 0.1)) * (1.0 - Particles.NormalizedAge * 0.5)")),
        eye("NE_EyeL", 7),
        eye("NE_EyeR", -7),
      },
    })
  end
  -- HDR (method 7.6 8, 2026-11-18): the final colour, User.Tint x k, stays <= 1.8. Every Honda tint's strongest channel is
  -- 1.0, so L.tint's gained k is capped at 1.8 while his systems are built (R strongest was 5.4, cleave and red thunder 3.0).
  for id, build in pairs(E) do
    if type(id) == "string" and id:match("^a07") and type(build) == "function" then
      E[id] = function(L, ...)
        local tint = L.tint
        L.tint = function(k, a) return tint(math.min(k, 1.8 / L.GAIN), a) end
        local ok, result = pcall(build, L, ...)
        L.tint = tint
        if not ok then error(result, 0) end
        return result
      end
    end
  end
end
