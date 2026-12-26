-- C16 果心居士's own effects (docs/character_pipeline/packages/kashin_koji/v3.lua), made for the FlowHMR motion set:
-- a sorcerer of curses and illusions. Pale blue-green onibi (ghost fire) for souls, violet-black for curses, a
-- spinning eight-gate array for 奇門遁甲. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius
-- of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  local ONIBI = { 0.45, 1.6, 1.5 }  -- pale blue-green ghost fire
  local CURSE = { 1.1, 0.35, 2.2 }  -- violet curse
  local function L_rgb(c, k, a) return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end
  -- Ghost-fire flames (the 4 x 4 flame flipbook in onibi colour) rising: name, comment, spawn table, rate/count, life,
  -- size {from,to}, colour, extra fields.
  local function flames(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_spirit_flare", life = o.life, rate = o.rate, count = o.count, at = o.at,
      dur = o.dur, loop = o.loop, world = o.world, camera = o.camera, sort = o.sort,
      spawn = o.spawn,
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.size[1]), L.num(o.size[2]), L.S),
        L.color(o.color) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c16w_spotlight` (Q 咒術．斷魂, at the target and at the caster: the soul torn from one and drunk by the other).
  -- A thin pale column of light, ghost fires and soul wisps climbing it, a ring of onibi on the floor and a dark
  -- violet core; 0.9 s.
  E.c16w_soul_sever = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c16w_soul_sever",
      comment = "C16 Q soul sever: pale column, ghost fires and soul wisps climbing it, violet core, 0.9 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.3, 1.0, 0.9, 1.0)" },
      dur = 1.1,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 620.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Dark violet core 160 cm.", material = "shade", life = 0.3, z = 100, camera = 30, from = 140, to = 180, sort = -1,
          color = L.rgb(0.03, 0.0, 0.06, "0.7 * " .. fade) }),
        L.emitter({ name = "NE_Column", comment = "Pale column 90 x 560 cm.", material = "gen_glow", life = 0.5, dur = 1.1, camera = 20,
          spawn = { L.pos(0, 0, 280) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(lerp(110.0, 50.0, Particles.NormalizedAge), 560.0) * %s };"):format(L.S),
            L.color(L.rgb(ONIBI[1] * 1.4, ONIBI[2] * 1.4, ONIBI[3] * 1.4, "0.8 * " .. PULSE)) } }),
        flames(L, { name = "NE_Fires", comment = "10 ghost fires climbing the column.", count = 10, dur = 1.1, life = { 0.5, 0.75 },
          spawn = { L.pos(0, 0, 40), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 520.0));", SPIN },
          size = { 90, 30 }, color = L_rgb(ONIBI, 1.0, "0.9 * " .. PULSE), camera = 25 }),
        L.sparks({ name = "NE_Wisps", comment = "14 soul wisps rising.", count = 14, z = 80, radius = 40, speed = { 30, 90 }, up = 600, drag = 1.2,
          life = { 0.5, 0.8 }, size = { 10, 90 }, color = L.rgb(ONIBI[1] * 2.5, ONIBI[2] * 2.5, ONIBI[3] * 2.5, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c16e_curse_orb` (W 咒術．咒影, the dodgeable curse flying at the target; loops while it flies, faces its motion):
  -- a violet-black orb with a pale onibi core, curse wisps and dark fire trailing in the world.
  E.c16e_curse_orb = function(L)
    return L.system({
      name = "NS_gen_c16e_curse_orb",
      comment = "C16 W curse orb: violet-black orb, pale onibi core, curse wisps and dark fire trailing in the world; loops.",
      props = { "Color Tint = (0.55, 0.2, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark shell 150 cm.", material = "shade", life = 0.1, rate = 20, loop = "Infinite", z = 100, camera = 25, from = 150, to = 140,
          sort = -1, color = L.rgb(0.03, 0.0, 0.06, "0.7") }),
        L.glow({ name = "NE_Orb", comment = "Violet orb 130 cm.", material = "gen_glow", life = 0.08, rate = 30, loop = "Infinite", z = 100, camera = 30, from = 130, to = 110,
          color = L.rgb(CURSE[1], CURSE[2], CURSE[3], "1.0") }),
        L.glow({ name = "NE_Core", comment = "Pale onibi core 60 cm.", material = "gen_star", life = 0.07, rate = 25, loop = "Infinite", z = 100, camera = 35, from = 70, to = 45,
          spin = true, color = L.rgb(ONIBI[1] * 2, ONIBI[2] * 2, ONIBI[3] * 2, "1.0") }),
        flames(L, { name = "NE_Trail", comment = "35 dark violet fires a second left behind.", rate = 35, loop = "Infinite", world = true, life = { 0.3, 0.45 },
          spawn = { L.pos(0, 0, 100), sphere(L, 14), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));", SPIN },
          size = { 100, 25 }, color = L_rgb(CURSE, 0.8, "0.85 * " .. L.FADE) }),
        L.sparks({ name = "NE_Wisps", comment = "20 curse wisps a second left behind.", rate = 20, loop = "Infinite", world = true, z = 100, radius = 15,
          speed = { 30, 120 }, up = 70, drag = 2.0, life = { 0.3, 0.5 }, size = { 6, 30 }, color = L.rgb(CURSE[1] * 2, CURSE[2] * 2, CURSE[3] * 2, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c16e_ignite_debuff` (the 咒影 curse status on the struck unit: slowed and burning; loops while it lasts). Dark
  -- violet fire licking at its feet and wisps rising off it (no curse ring on the floor: vfx shape inventory
  -- 2026-11-12).
  E.c16e_curse = function(L)
    return L.system({
      name = "NS_gen_c16e_curse",
      comment = "C16 curse status: dark violet fire at the feet, wisps rising; loops.",
      props = { "Color Tint = (0.55, 0.2, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        flames(L, { name = "NE_Fire", comment = "14 dark violet fires a second at the feet.", rate = 14, loop = "Infinite", life = { 0.4, 0.6 },
          spawn = { L.pos(0, 0, 30), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 140.0));", SPIN },
          size = { 80, 30 }, color = L_rgb(CURSE, 0.8, "0.8 * " .. PULSE), camera = 20 }),
        L.sparks({ name = "NE_Wisps", comment = "8 wisps a second rising off him.", rate = 8, loop = "Infinite", z = 80, radius = 40, speed = { 10, 40 }, up = 220,
          drag = 1.0, life = { 0.4, 0.7 }, size = { 6, 40 }, color = L.rgb(CURSE[1] * 2, CURSE[2] * 2, CURSE[3] * 2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c16r_spirit_glow` (the state of each 行空魂 he sends out; it flies after enemies; loops while it lives): a
  -- will-o'-the-wisp. A pale blue-green ghost fire for a body, a white core and a wispy tail left in the world.
  E.c16r_onibi = function(L)
    return L.system({
      name = "NS_gen_c16r_onibi",
      comment = "C16 E wandering soul: blue-green ghost-fire body, white core, wispy tail in the world; loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.3, 1.0, 0.9, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -50.0, 400.0, 400.0, 400.0)",
      emitters = {
        flames(L, { name = "NE_Body", comment = "18 ghost fires a second, the body.", rate = 18, loop = "Infinite", life = { 0.25, 0.4 },
          spawn = { L.pos(0, 0, 100), sphere(L, 18), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));", SPIN },
          size = { 90, 40 }, color = L_rgb(ONIBI, 1.1, "0.9 * " .. PULSE), camera = 30 }),
        L.glow({ name = "NE_Core", comment = "White core 45 cm.", material = "gen_star", life = 0.1, rate = 12, loop = "Infinite", z = 105, camera = 35, from = 50, to = 35,
          spin = true, color = L.rgb(2.6, 3.2, 3.2, "1.0") }),
        L.sparks({ name = "NE_Tail", comment = "16 wisps a second left behind.", rate = 16, loop = "Infinite", world = true, z = 100, radius = 15, speed = { 10, 40 }, up = 60,
          drag = 1.5, life = { 0.35, 0.6 }, size = { 6, 32 }, color = L.rgb(ONIBI[1] * 2.5, ONIBI[2] * 2.5, ONIBI[3] * 2.5, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c16r_spirit_hit_fx` (a wandering soul striking its target): a burst of ghost fire. A pale flash, a ring of
  -- onibi flames thrown out, wisps and a small floor ring; 0.45 s.
  E.c16r_soul_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c16r_soul_hit",
      comment = "C16 soul strike: pale flash, wisps, 0.45 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.3, 1.0, 0.9, 1.0)" },
      dur = 0.7,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Pale flash 180 cm.", material = "gen_glow", life = 0.14, z = 100, camera = 40, from = 150, to = 220,
          color = L.rgb(ONIBI[1] * 1.5, ONIBI[2] * 1.5, ONIBI[3] * 1.5, fade) }),
        flames(L, { name = "NE_Fires", comment = "8 ghost fires thrown out.", count = 8, dur = 0.7, life = { 0.3, 0.45 },
          spawn = { L.pos(0, 0, 90), sphere(L, 20),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 250.0, Maximum = 500.0));", SPIN },
          size = { 90, 30 }, color = L_rgb(ONIBI, 1.1, "0.9 * " .. fade), camera = 35 }),
        L.sparks({ name = "NE_Wisps", comment = "10 wisps.", count = 10, z = 90, radius = 15, speed = { 200, 450 }, up = 150, drag = 3.0, life = { 0.2, 0.35 },
          size = { 6, 34 }, color = L.rgb(ONIBI[1] * 2.5, ONIBI[2] * 2.5, ONIBI[3] * 2.5, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c16t_split_earth` (R 幻咒之術．奇門遁甲, at the target point: every enemy within 800 is stunned and killing stones
  -- rise). The eight gates open: a violet array the size of the whole area spinning on the floor, an eight-gate ring
  -- turning the other way, a shock to the edge, the earth cracking, dust and stones thrown up, dark fire at the
  -- centre and an edge ring held while they stand stunned; 1.8 s.
  E.c16t_eight_gates = function(L)
    local fade = L.FADE
    local r = radius(800) -- 1026 hero-cm
    local edge = r * 2
    local function hold(a) return ("saturate(5.0 * Particles.NormalizedAge) * saturate(3.0 * (1.0 - Particles.NormalizedAge)) * %s"):format(a) end
    return L.system({
      name = "NS_gen_c16t_eight_gates",
      comment = "C16 R eight gates: area-wide violet array and eight-gate ring spinning, shock to the 800 edge, cracks, dust, stones, dark fire, edge ring, 1.8 s.",
      props = { "Color Tint = (0.55, 0.2, 1.0, 1.0)" },
      dur = 2.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 600.0)"):format(-r - 150, -r - 150, r + 150, r + 150),
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Dark floor under the whole array.", material = "shade", life = 1.8, from = edge * 0.95, to = edge, z = 2, sort = -1,
          color = L.rgb(0.02, 0.0, 0.04, hold("0.5")) }),
        L.emitter({ name = "NE_Array", comment = "Procedural eight-spoke gate wheel across the whole 800 area, spinning.", material = "gen_shape_wheel", life = 1.8, dur = 2.0, face = "ground",
          spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, saturate(Particles.NormalizedAge * 6.0)) * %s };"):format(L.num(edge * 0.6), L.num(edge), L.S),
            L.color(L.rgb(CURSE[1] * 1.3, CURSE[2] * 1.3, CURSE[3] * 1.3, hold("0.9"))) } }),
        L.emitter({ name = "NE_CenterHex", comment = "Central hexagram array 720 cm (within 512 px budget), counter-turning.", material = "gen_arcane", life = 1.75, at = 0.03, dur = 2.0, face = "ground",
          spawn = { L.pos(0, 0, 6) },
          update = { "float Particles.SpriteRotation = hlsl { -Particles.NormalizedAge * 90.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 720.0 * %s };"):format(L.S),
            L.color(L.rgb(CURSE[1] * 1.3, CURSE[2] * 1.3, CURSE[3] * 1.3, hold("0.88"))) } }),
        L.emitter({ name = "NE_Gates", comment = "8 gate seal sigils 360 cm placed at the 8 compass gates.", material = "gen_sigil", life = 1.7, count = 8, at = 0.05, dur = 2.0, face = "ground",
          spawn = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 0.785398) * %s, sin(float(Particles.UniqueID) * 0.785398) * %s, 6.5) * %s };"):format(L.num(r * 0.68), L.num(r * 0.68), L.S) },
          update = { "float Particles.SpriteRotation = hlsl { -Particles.NormalizedAge * 90.0 + float(Particles.UniqueID) * 45.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 360.0 * %s };"):format(L.S),
            L.color(L.rgb(ONIBI[1] * 1.2, ONIBI[2] * 1.2, ONIBI[3] * 1.2, hold("0.8"))) } }),
        L.ground({ name = "NE_Shock", comment = "Violet shock ring 200 cm -> the 800 edge in 0.4 s.", material = "gen_shock", life = 0.4, from = 200, to = edge, ease = "out", z = 7,
          color = L.rgb(CURSE[1] * 1.5, CURSE[2] * 1.5, CURSE[3] * 1.5, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held: the stunned zone.", material = "gen_ring", life = 1.6, at = 0.15, from = edge * 0.96, to = edge, z = 8,
          color = L.rgb(CURSE[1] * 1.6, CURSE[2] * 1.6, CURSE[3] * 1.6, hold("0.9")) }),
        L.emitter({ name = "NE_Cracks", comment = "6 earth cracks across the area.", material = "gen_crack", life = 1.4, count = 6, dur = 2.0, face = "ground",
          spawn = { L.pos(0, 0, 4), disc(L, r * 0.55), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 480.0 * %s };"):format(L.S),
            L.color(L.rgb(CURSE[1] * 1.6, CURSE[2] * 1.6, CURSE[3] * 1.6, hold("0.9"))) } }),
        flames(L, { name = "NE_Fire", comment = "12 dark violet fires climbing at the centre.", count = 12, dur = 2.0, life = { 0.5, 0.8 },
          spawn = { L.pos(0, 0, 40), sphere(L, 60), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 500.0));", SPIN },
          size = { 220, 90 }, color = L_rgb(CURSE, 0.9, "0.85 * " .. PULSE) }),
        L.sparks({ name = "NE_Stones", comment = "30 stones thrown up across the area.", count = 30, z = 30, shape = "ring", radius = r * 0.5, speed = { 100, 400 }, up = 650,
          drag = 1.2, life = { 0.5, 0.8 }, size = { 14, 40 }, color = L.rgb(1.4, 1.1, 1.6, fade) }),
        L.emitter({ name = "NE_Dust", comment = "14 dust puffs over the area.", material = "gen_proc_wind_mist", life = { 0.8, 1.1 }, count = 14, at = 0.1, dur = 2.0,
          spawn = { L.pos(0, 0, 40), disc(L, r * 0.8), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 80.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(200.0, 380.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.3, 0.26, 0.34, 0.5 * " .. PULSE .. ")") } }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `c16r_exorcism_sound` (R 行空魂 on 居士 while the souls wander; batch115: no effect, the green placeholder ring).
  -- Faint: the souls are the show (NS_gen_c16r_onibi). Pale ghost-fire motes rising off him, 4 a second, and a
  -- faint glow at his feet; loops. c16 is in hdr_check.CAPPED.
  -- r2 (b115 raw 440-454, b115b 455-620: nothing read on her white robe): the kit's status shape: a dark teal
  -- glow behind her, 3 ghost-fire souls circling her and 4 rising motes; loops. Still under the wandering souls.
  E.c16r_haunt = function(L) return require("fx_gen.kit").status(L, { name = "NS_gen_c16r_haunt",
    comment = "C16 R wandering souls on her: dark teal glow, 3 ghost-fire souls circling, rising motes; loops, faint.", tint = { 0.3, 1.0, 0.9 }, col = { 0.35, 1.5, 1.35 },
    orbit = { n = 3, r = 70, z = 110, size = 36, mat = "gen_glow", speed = 1.8, k = 1.0 },
    motes = { n = 4, up = 100, size = { 6, 16 }, k = 1.0 },
    extra = { L.glow({ name = "NE_Shade", comment = "Dark teal glow 160 cm behind her so the ghost fire reads on the white robe.", material = "gen_alice_dark", life = 1.0, rate = 1.5,
      loop = "Infinite", z = 100, camera = 10, from = 155, to = 160, color = "float4(0.0, 0.05, 0.05, 0.35)" }) } }) end

end
