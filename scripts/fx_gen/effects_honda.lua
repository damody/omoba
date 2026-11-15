-- A07 本多忠勝, redesigned 2026-11-13 (docs/plans/2026-11-13-vfx-design-honda.md; the method:
-- docs/plans/2026-11-13-vfx-design-method.md). Direction: iron weight and red thunder falling with the spear 蜻蛉切 —
-- slow to gather, heavy to land, a long rumble after. Red thunder is the body of every effect; gold only for the
-- unbreakable guard (毫髮無傷); the dark is iron-brown, not black. Signature: the jagged red bolt (gen_shape_bolt) and the
-- cracked, shaken floor. Every shape is procedural (M_OmFxShape), so nothing shows its pixels however big it is drawn.
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = require("fx_gen.forms")

local function radius(units) return units * 100 / 78 end

-- Colours. The red thunder takes the cue's tint (registry: ~ (1.0, 0.06, 0.03)); these are the fixed ones.
local IRON = { 0.05, 0.025, 0.02 } -- the dark under everything: iron-brown
local ROCK = { 0.16, 0.07, 0.05 } -- rock chips, alpha-blended
local GOLD = { 4.0, 1.9, 0.2 } -- the guard (r1: 2.4 green read white-yellow)
local WHITE_HOT = { 4.0, 2.2, 1.6 }

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

return function(E)
  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07e_slam` (赤雷擊: the spear smashed into the floor, every enemy within 525 hit and slowed). Strength 4.
  -- 0-0.05 s the floor pressed dark and the white-hot strike at the spear; the great bolt down the spear; 6 + 5 bolts
  -- over the area a beat apart (the thunder rolling on); a shock ring racing out to the real 525 edge in 0.3 s; cracks
  -- of red light lying on the floor; rock chips thrown up and falling; dust rolling low; the edge ring held 0.8 s so
  -- the slowed zone reads. 1.2 s.
  E.a07e_red_thunder = function(L)
    local edge = radius(525) * 2 -- 1346 hero-cm across
    return L.system({
      name = "NS_gen_a07e_red_thunder",
      comment = "A07 赤雷擊 (redesign 2026-11-13): dark floor, white-hot strike, great bolt, rolling bolts over 525, shock ring to the edge, floor cracks, rock chips, dust, held edge ring; 1.2 s.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)" },
      dur = 1.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        F.debug_range(525),
        F.dark({ z = 22, name = "NE_Shade", comment = "The whole area pressed iron-dark, 55 %, 1.0 s.", from = edge * 0.95, to = edge, life = 1.0, alpha = 0.55, rgb = IRON }),
        F.dark({ name = "NE_Crater", comment = "Crater 380 cm at the spear, 85 %, 1.2 s.", from = 340, to = 400, life = 1.2, alpha = 0.85, rgb = IRON, z = 23 }),
        F.shape({ name = "NE_Shock", comment = "Shock ring 140 cm -> the 525 edge in 0.3 s, eroding.", material = "gen_shape_ring", face = "ground", z = 26, life = 0.32,
          from = 140, to = edge, ease = "out", rot = "random", color = L.tint(3.0, F.FADE) }),
        F.shape({ name = "NE_Edge", comment = "Edge ring at the border, held 0.8 s: the slowed zone.", material = "gen_shape_ring", face = "ground", z = 27, life = 0.85,
          at = 0.12, from = edge * 0.96, to = edge, ease = "out", rot = "random", color = L.tint(2.2, "saturate(4.0 * " .. F.FADE .. ") * " .. F.FADE) }),
        F.shape({ name = "NE_Cracks", comment = "5 cracks of red light lying on the floor through the spear, half the area long, 0.6 s (r2: full-length thin cracks read as scribbles).", material = "gen_shape_bolt", face = "ground",
          z = 25, count = 5, life = { 0.45, 0.65 }, from = edge * 0.28, to = edge * 0.32, w = 0.18, h = 1.0, rot = "random", color = L.tint(2.2, F.FADE .. " * " .. F.FADE) }),
        F.shape({ name = "NE_Strike", comment = "White-hot strike 300 -> 440 cm at the spear, 0.14 s, pulled 160 toward the camera (r10: its lower half went into the ground as a straight edge).", material = "gen_shape_glow", z = 40, camera = 160, life = 0.14,
          from = 300, to = 440, color = rgb(WHITE_HOT, F.FADE) }),
        F.bolts({ name = "NE_BoltMain", comment = "The great bolt down the spear, 760 cm tall.", count = 1, h = 760, w = 200, k = 3.9 }),
        F.bolts({ name = "NE_BoltsA", comment = "6 bolts striking over the area at once.", count = 6, at = 0.02, r = radius(525) * 0.85, h = 520, w = 140, k = 3.3 }),
        F.bolts({ name = "NE_BoltsB", comment = "5 more a beat later, the thunder rolling on.", count = 5, at = 0.14, r = radius(525) * 0.85, h = 440, w = 120, k = 2.8 }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Sparks", comment = "10 short red sparks thrown out low (r2: long fast ones crossed the screen).", count = 10, z = 30, radius = 40, speed = { 600, 1200 }, up = 200, drag = 5.0,
          life = { 0.18, 0.3 }, size = { 24, 24 }, color = L.tint(5.0, F.FADE) }),
        F.fling({ name = "NE_Chips", comment = "10 rock chips thrown up, tumbling and falling.", material = "gen_shape_shard", tumble = 720, keep = true, count = 10, z = 20, radius = 50,
          speed = { 250, 550 }, up = 450, drag = 0.8, gravity = 2200, life = { 0.45, 0.65 }, size = { 16, 26 }, color = rgb(ROCK, "1.0 * " .. F.HOLD) }),
        L.emitter({ name = "NE_Dust", comment = "10 dust puffs rolling out low (ALICE T_Smoke_01, 4 x 4 crossfaded).", material = "gen_alice_smoke", life = { 0.7, 1.0 }, count = 10,
          at = 0.05, dur = 1.4, sort = -1,
          spawn = { L.pos(0, 0, 25), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 90.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 300.0, Maximum = 520.0));",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(100.0, 190.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.32, 0.22, 0.2, 0.55 * sin(Particles.NormalizedAge * 3.14159))") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07r_crit` (碎擊槍 crit, at the struck target; the FlowHMR crits thrust, rip up and smash down, so no direction).
  -- Strength 3. An iron-dark core holding 3/4 of its life, two crossing crescent cuts opening, a red bolt stub on the
  -- body (the signature), a white-hot flash and white-gold metal sparks; 0.4 s.
  E.a07r_crit = function(L)
    local function cut(name, rot)
      return F.shape({ name = name, comment = "Crescent cut 360 -> 460 cm at " .. rot .. " degrees, eroding as it opens (r3: 300 cm read weak).", material = "gen_shape_arc", z = 100, camera = 50,
        life = 0.24, from = 360, to = 460, rot = rot, spin = 25, color = L.tint(6.5, F.FADE) })
    end
    return L.system({
      name = "NS_gen_a07r_crit",
      comment = "A07 crit (redesign 2026-11-13): iron-dark core, two crossing crescent cuts, red bolt stub, white-hot flash, metal sparks; 0.4 s.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)" },
      dur = 0.6,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 420.0)",
      emitters = {
        F.dark({ name = "NE_Core", comment = "Iron-dark core 200 cm on the body.", face = "camera", z = 100, camera = 45, from = 190, to = 210, life = 0.24, alpha = 0.8, rgb = IRON }),
        cut("NE_CutA", 35),
        cut("NE_CutB", 145),
        F.bolts({ name = "NE_Bolt", comment = "A red bolt stub 260 cm through the body.", count = 1, h = 260, w = 80, k = 3.6, camera = 55, life = { 0.12, 0.16 } }),
        F.shape({ name = "NE_Flash", comment = "White-hot flash 150 -> 230 cm, 0.1 s.", material = "gen_shape_glow", z = 100, camera = 60, life = 0.1, from = 150, to = 230,
          color = rgb(WHITE_HOT, F.FADE) }),
        F.shape({ name = "NE_StarV", comment = "White-gold star burst 320 cm, 0.12 s: the crit reads at a glance (r3 review).", material = "gen_shape_shard", z = 100, camera = 65,
          life = 0.12, from = 320, to = 200, w = 0.32, h = 1.0, rot = 20, color = rgb({ 4.0, 2.8, 1.0 }, F.FADE, 1.2) }),
        F.shape({ name = "NE_StarH", comment = "The star's crossing arm, 260 cm.", material = "gen_shape_shard", z = 100, camera = 65, life = 0.12, from = 260, to = 160,
          w = 0.32, h = 1.0, rot = 110, color = rgb({ 4.0, 2.8, 1.0 }, F.FADE, 1.2) }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Metal", comment = "18 white-gold metal sparks all round.", count = 18, z = 100, radius = 15, speed = { 500, 1100 }, drag = 4.5,
          life = { 0.18, 0.32 }, size = { 28, 28 }, color = rgb({ 4.0, 3.0, 1.4 }, F.FADE), camera = 45 }),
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
      comment = "A07 戰國最強 chaos thunder blast on each attack (redesign 2026-11-13, r7): dark chaos core, fireball and blast shell, 5 red bolts bursting, scorch, dust blown low toward the splash range, debris, smoke, sparks; 0.6 s.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)" },
      dur = 0.6,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-reach / 2 - 80, -reach / 2 - 80, reach / 2 + 80, reach / 2 + 80),
      emitters = {
        F.debug_range(365, 0.6),
        F.dark({ name = "NE_Core", comment = "Dark chaos core 200 cm at the body, 0.25 s.", face = "camera", z = 100, camera = 40, from = 170, to = 230, life = 0.25, alpha = 0.8, rgb = IRON }),
        F.shape({ name = "NE_Flash", comment = "Hot red flash 160 -> 220 cm, 0.07 s (r7: the blast's first frame; review 2026-11-15: 360 white covered the foe).", material = "gen_shape_glow", z = 100, camera = 45, life = 0.07,
          from = 160, to = 220, color = rgb(WHITE_HOT, F.FADE, 0.8) }),
        -- r7 (2026-11-14 user review: "混沌擴散要有爆破感"): a fireball blowing out of the struck foe, a scorch and dust
        -- blown low over the floor toward the splash range, debris and dark smoke thrown out.
        F.shape({ name = "NE_Fireball", comment = "Fireball 120 -> 320 cm blowing out, red-orange, 0.2 s (review 2026-11-15: 460 hid the foe).", material = "gen_shape_glow", z = 100, camera = 35, life = 0.2,
          from = 120, to = 320, ease = "out", color = rgb({ 4.0, 0.9, 0.2 }, F.FADE .. " * " .. F.FADE, 1.2) }),
        F.shape({ name = "NE_Blast", comment = "Hot red blast shell 120 -> 340 cm, eroding as it grows, 0.2 s.", material = "gen_shape_shell", z = 100, camera = 38, life = 0.2,
          from = 120, to = 340, ease = "out", rot = "random", color = L.tint(5.0, F.FADE) }),
        F.dark({ z = 22, name = "NE_Scorch", comment = "Blast scorch 260 cm under the foe, 75 %, 0.6 s (a hit is no area: no ring).", from = 220, to = 280, life = 0.6, alpha = 0.75,
          rgb = IRON }),
        F.fling({ name = "NE_Dustwave", comment = "12 dust puffs blown out low over the floor toward the splash range.", material = "gen_alice_smoke", tumble = 90, count = 12,
          z = 25, shape = "ring", radius = 60, speed = { reach * 0.9, reach * 1.4 }, drag = 4.0, life = { 0.35, 0.5 }, size = { 90, 90 },
          color = "float4(0.3, 0.2, 0.17, 0.5 * sin(Particles.NormalizedAge * 3.14159))" }),
        F.fling({ name = "NE_Debris", comment = "8 rock chips blown up and out, tumbling and falling.", material = "gen_shape_rock", tumble = 720, keep = true, count = 8, z = 40,
          radius = 30, speed = { 400, 750 }, up = 380, drag = 1.0, gravity = 2400, life = { 0.4, 0.55 }, size = { 18, 28 }, color = rgb(ROCK, "1.0 * " .. F.HOLD) }),
        L.emitter({ name = "NE_Smoke", comment = "6 puffs of dark blast smoke thrown out and rising (ALICE T_Smoke_01, crossfaded).", material = "gen_alice_smoke", life = { 0.45, 0.6 },
          count = 6, at = 0.04, dur = 0.8, sort = -1,
          spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);",
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 250.0, Maximum = 450.0));",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 180.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.22, 0.1, 0.08, 0.6 * sin(Particles.NormalizedAge * 3.14159))") } }),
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
      comment = "A07 赤雷擊 slow on a foe (2026-11-14): dim red floor glow breathing, small red bolts crackling at the feet; loops.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 200.0)",
      emitters = {
        F.dark({ z = 20, name = "NE_Shade", comment = "Iron-dark disc 260 cm under the foe, alpha 0.5 (r11: the red glow alone never read on grass; at z 45 it rose to the waist: the system's Z is the actor's).", from = 250, to = 270, life = 1.0, rate = 1.5, loop = "Infinite",
          alpha = 0.5, rgb = IRON, curve = F.PULSE }),
        F.shape({ name = "NE_Floor", comment = "Dim red floor glow 230 cm on the dark disc, breathing.", material = "gen_shape_glow", face = "ground", z = 22, life = 0.8, rate = 2.5, loop = "Infinite",
          from = 220, to = 240, color = L.tint(1.2, F.PULSE) }),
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
      comment = "A07 毫髮無傷 conversion status (2026-11-14): a few gold motes rising, no chevrons; loops.",
      props = { "Color Tint = (1.0, 0.65, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 300.0)",
      emitters = {
        F.fling({ name = "NE_Motes", comment = "3 gold motes a second rising.", rate = 3, loop = "Infinite", shape = "ring", radius = 35, z = 40, speed = { 5, 15 }, up = 240,
          drag = 1.0, life = { 0.5, 0.8 }, size = { 8, 40 }, color = rgb(GOLD, F.FADE) }),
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
      comment = "A07 奮起 (redesign 2026-11-13): dark floor, two crescents sweeping on the floor, one round the body, flash, rising embers; 0.7 s.",
      props = { "Color Tint = (1.0, 0.08, 0.03, 1.0)" }, -- r11: (1.0, 0.38, 0.06) in the registry read gold-orange; the main red
      dur = 0.9,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 400.0)",
      emitters = {
        F.dark({ z = 22, name = "NE_Shade", comment = "Floor pressed dark 320 cm.", from = 300, to = 330, life = 0.6, alpha = 0.55, rgb = IRON }),
        sweep("NE_SweepA", "Crescent 380 cm sweeping round on the floor.", 0, 380, 26, "ground"),
        sweep("NE_SweepB", "The second crescent, opposite.", 180, 380, 27, "ground"),
        sweep("NE_SweepBody", "Crescent 320 cm round the body, facing the camera.", 90, 320, 100, nil),
        F.shape({ name = "NE_Flash", comment = "Body flash 160 -> 240 cm, 0.16 s.", material = "gen_shape_glow", z = 100, camera = 45, life = 0.16, from = 160, to = 240,
          color = L.tint(2.4, F.FADE) }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Embers", comment = "18 red embers rising round him.", count = 18, at = 0.1, shape = "ring", radius = 80, z = 20, speed = { 20, 80 }, up = 560,
          drag = 1.8, life = { 0.35, 0.6 }, size = { 24, 24 }, color = L.tint(2.4, F.FADE) }), -- r11: 5.0 x the tint read gold
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07d_glow` (奮起's status: attack speed while it lasts). Strength 1, it sits on him for seconds: a faint red heat
  -- ring breathing at the feet and an ember now and then; loops. Before 2026-11-13 the shared NS_gen_buff_aura.
  E.a07d_roused = function(L)
    return L.system({
      name = "NS_gen_a07d_roused",
      comment = "A07 奮起 status (redesign 2026-11-13): faint red heat ring breathing at the feet, rising embers; loops.",
      props = { "Color Tint = (1.0, 0.08, 0.03, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 320.0)",
      emitters = {
        F.dark({ z = 22, name = "NE_Shade", comment = "Feet pressed dark 280 cm, past the team ring, so the red reads on a sunny floor (r11: 200 at 0.4 never read).", from = 270, to = 290, life = 1.2, rate = 1.2, loop = "Infinite",
          alpha = 0.6, rgb = IRON, curve = F.PULSE }),
        F.shape({ name = "NE_Heat", comment = "Red heat glowing on the floor 210 cm, breathing, 1.2 s each (r5: a soft disc, not a ring: only an area draws a ring).", material = "gen_shape_glow",
          face = "ground", z = 24, life = 1.2, rate = 1.6, loop = "Infinite", from = 270, to = 290, color = L.tint(1.4, F.PULSE) }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Embers", comment = "14 red embers a second rising.", rate = 14, loop = "Infinite", shape = "ring", radius = 60, z = 20, speed = { 5, 20 }, up = 320,
          drag = 1.0, life = { 0.5, 0.8 }, size = { 26, 26 }, color = L.tint(2.4, F.FADE) }),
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
      comment = "A07 毫髮無傷 cast (redesign 2026-11-13): upright gold spear light, shell closing, floor ring closing, brace flash, glancing sparks; 0.6 s.",
      props = { "Color Tint = (1.0, 0.65, 0.2, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 420.0)",
      emitters = {
        F.dark({ z = 22, name = "NE_Shade", comment = "Floor pressed dark 280 cm.", from = 270, to = 290, life = 0.6, alpha = 0.5, rgb = IRON }),
        F.shape({ name = "NE_Spear", comment = "Upright gold bar 60 x 380 cm at the spear.", material = "gen_shape_beam", x = 20, z = 190, camera = 45, life = 0.32,
          from = 380, to = 360, w = 0.16, h = 1.0, color = rgb(GOLD, F.FADE) }),
        F.shape({ name = "NE_Shell", comment = "Thick gold shell 330 -> 250 cm closing on the body and held, 0.8 s (r3: a thin 0.5 s ring read as nothing).", material = "gen_shape_shell",
          z = 100, camera = 35, life = 0.8, from = 330, to = 250, ease = "out", rot = "random", color = rgb(GOLD, "0.9 * " .. F.HOLD) }),
        F.shape({ name = "NE_ShellFill", comment = "Faint gold inside the shell, 250 cm, 0.8 s.", material = "gen_shape_glow", z = 100, camera = 30, life = 0.8, from = 300, to = 250,
          color = rgb(GOLD, "0.3 * " .. F.HOLD, 0.6) }),
        F.shape({ name = "NE_Ring", comment = "Floor ring 320 -> 150 cm, closing.", material = "gen_shape_ring", face = "ground", z = 24, life = 0.4, from = 320, to = 150,
          ease = "out", rot = "random", color = rgb(GOLD, F.FADE) }),
        F.shape({ name = "NE_Brace", comment = "Gold flash 200 -> 100 cm at the brace.", material = "gen_shape_glow", at = 0.18, z = 110, camera = 45, life = 0.12, from = 200, to = 100,
          color = rgb({ 4.0, 2.2, 0.5 }, F.FADE, 0.7) }),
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
      comment = "A07 毫髮無傷 status (redesign 2026-11-13): the body shining gold, rising gold motes, glints; loops.",
      props = { "Color Tint = (1.0, 0.65, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 340.0)",
      emitters = {
        F.shape({ name = "NE_Shell", comment = "Gold shell 250 cm round him, breathing, while the guard lasts (r3: without it the guard could not be seen).", material = "gen_shape_shell",
          z = 100, camera = 35, life = 1.2, rate = 1.6, loop = "Infinite", from = 245, to = 255, rot = "random", color = rgb(GOLD, "0.55 * " .. F.PULSE) }),
        golden_body(L, { k = 1.0 }),
        F.fling({ material = "gen_shape_glow", name = "NE_Motes", comment = "10 round gold motes a second drifting up off the body (review 2026-11-15: fast and velocity-stretched they read as the generic buff's white rising lines).", rate = 10, loop = "Infinite", shape = "ring", radius = 45, z = 20, speed = { 5, 20 },
          up = 120, drag = 1.0, tumble = 1, life = { 0.5, 0.8 }, size = { 10, 10 }, color = rgb(GOLD, F.FADE) }),
        F.shape({ name = "NE_Glints", comment = "6 small gold four-point glints a second on the body (review 2026-11-15: the shard read as opaque white diamonds).", material = "gen_alice_star4", rate = 6, loop = "Infinite", life = 0.2, z = 100,
          camera = 55, from = 30, to = 30, w = 1.0, h = 1.0, rot = "random", color = rgb(GOLD, "0.8 * " .. F.PULSE),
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
    local function eye(name, y)
      return F.shape({ name = name, comment = "Eye glow 34 cm, flickering.", material = "gen_shape_glow", life = 0.25, rate = 8, loop = "Infinite", x = 14, y = y,
        z = 105, camera = 60, from = 30, to = 20, color = rgb({ 4.0, 0.5, 0.25 }, F.PULSE) })
    end
    local function skin(name, comment, material, rate, life, w, h, camera, sort, color)
      return L.emitter({ name = name, comment = comment, material = material, life = life, rate = rate, loop = "Infinite", gpu = true,
        camera = camera, sort = sort,
        spawn = { L.ON_BODY, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (0.6 + 0.8 * frac(Particles.MaterialRandom * 13.7)) * %s };"):format(w, h, L.S),
          L.color(color) } })
    end
    return L.system({
      name = "NS_gen_a07t_strongest",
      comment = "A07 戰國最強 (redesign 2026-11-13): once a great bolt crashing on him with a shock ring; then red bolts crawling on his body, burning eyes, rising war aura, dark pulse; loops.",
      props = { "Color Tint = (1.0, 0.06, 0.03, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -20.0, 500.0, 500.0, 900.0)",
      emitters = {
        -- The start (emitters that play once inside the looping system).
        F.dark({ z = 22, name = "NE_AwakeShade", comment = "Once: floor pressed dark 600 cm.", from = 560, to = 620, life = 0.9, alpha = 0.6, rgb = IRON }),
        F.bolts({ name = "NE_AwakeBolt", comment = "Once: a great red bolt 900 cm crashing down on him.", count = 1, h = 900, w = 240, k = 4.1, life = { 0.22, 0.26 } }),
        F.bolts({ name = "NE_AwakeBolts", comment = "Once: 4 smaller bolts round him a beat later.", count = 4, at = 0.1, r = 200, h = 500, w = 130, k = 3.0 }),
        F.shape({ name = "NE_AwakeFloor", comment = "Once: the floor lit red 160 -> 700 cm in 0.35 s (r5: a soft disc, not a shock ring: a buff is not an area).", material = "gen_shape_glow",
          face = "ground", z = 45, life = 0.35, from = 160, to = 700, ease = "out", color = L.tint(2.4, F.FADE) }), -- r10: at 26 the grass covered it
        F.shape({ name = "NE_AwakeFlash", comment = "Once: white-hot flash 360 cm on him, pulled 160 toward the camera (r10: cut by the ground).", material = "gen_shape_glow", z = 120, camera = 160, life = 0.16, from = 300, to = 400,
          color = rgb(WHITE_HOT, F.FADE) }),
        -- While it lasts.
        F.dark({ z = 22, name = "NE_Shade", comment = "Dark pulse 230 cm at the feet.", from = 210, to = 250, life = 1.0, rate = 2, loop = "Infinite", alpha = 0.45, rgb = IRON,
          curve = F.PULSE }),
        F.fling({ name = "NE_Aura", comment = "6 red streaks a second rising off him.", rate = 6, loop = "Infinite", shape = "ring", radius = 50, z = 20, speed = { 5, 25 },
          up = 560, drag = 1.2, life = { 0.35, 0.55 }, size = { 20, 160 }, color = L.tint(6.0, F.FADE) }),
        skin("NE_SkinArcs", "24 red bolts a second on the body surface, flickering.", "gen_shape_bolt", 24, { 0.07, 0.13 }, 36, 80, 30, 2,
          L.tint(7.0, "step(0.3, frac(Particles.NormalizedAge * 2.0 + Particles.MaterialRandom))")),
        skin("NE_SkinBolts", "5 big bolts a second across the body, white-hot red.", "gen_shape_bolt", 5, { 0.1, 0.16 }, 70, 160, 40, 3,
          L.tint(9.0, "step(0.25, frac(Particles.NormalizedAge * 1.6 + 0.1)) * (1.0 - Particles.NormalizedAge * 0.5)")),
        eye("NE_EyeL", 7),
        eye("NE_EyeR", -7),
      },
    })
  end
end
