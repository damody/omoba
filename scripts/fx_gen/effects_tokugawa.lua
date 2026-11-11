-- A01 德川家康's own effects (docs/character_pipeline/packages/tokugawa_ieyasu/v3.lua): 三河的天下人, a lord of
-- divine favour (東照權現), a binding net, a thunder blade and the Mikawa war banner. Warm gold and white light for
-- his blessings, rope gold for the net, blue-white lightning for the thunder blade. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The net's
-- radius grows by level (300-450) and the runtime only sizes ground decals by it, so the net is drawn inside 300.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local GOLD = { 2.6, 1.9, 0.7 }
  local WHITE = { 2.4, 2.3, 2.0 }
  local ROPE = { 2.2, 1.4, 0.45 }
  local VOLT = { 0.9, 1.6, 3.0 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function motes(L, o)
    return L.sparks({ name = o.name, comment = o.comment, rate = o.rate, count = o.count, loop = o.rate and "Infinite" or nil, z = o.z or 20, shape = o.shape or "ring",
      radius = o.radius or 45, speed = { 5, 20 }, up = o.up or 200, drag = 1.0, life = o.life or { 0.5, 0.8 }, size = o.size or { 6, 26 },
      color = c(o.col or GOLD, 1.6, L.FADE), camera = 25 })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01d_restore` (天下之勢: after every hit he takes, mana and a little health back). It plays on every hit, so it
  -- is tiny: a few gold and blue motes rising off him; 0.5 s.
  E.a01d_restore = function(L)
    return L.system({
      name = "NS_gen_a01d_restore",
      comment = "A01 passive restore: a few gold and blue motes rising off him, 0.5 s; tiny, it plays on every hit.",
      props = { "Color Tint = (1.0, 0.85, 0.45, 1.0)" },
      dur = 0.8,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        motes(L, { name = "NE_Gold", comment = "5 gold motes.", count = 5, z = 60, radius = 35, up = 220, life = { 0.4, 0.6 }, size = { 10, 40 } }),
        motes(L, { name = "NE_Mana", comment = "4 blue motes.", count = 4, z = 80, radius = 30, up = 260, life = { 0.4, 0.6 }, size = { 10, 40 }, col = VOLT }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01w_holy_bolt` (Q 東照權現 cast, radius 600: allies healed and quickened). Divine light: a white-gold flash on
  -- him, sun rays turning, a gold wave to the real 600 edge, the edge held a moment and motes rising across the area;
  -- 1 s.
  E.a01w_divine = function(L)
    local fade = L.FADE
    local r = radius(600)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a01w_divine",
      comment = "A01 Q divine light: white-gold flash, sun rays, gold wave to the 600 edge, edge ring, motes over the area, 1 s.",
      props = { "Color Tint = (1.0, 0.85, 0.45, 1.0)" },
      dur = 1.3,
      bounds = ("box(%s, %s, -20.0, %s, %s, 420.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "White-gold flash 260 cm on him.", material = "gen_glow", life = 0.2, z = 110, from = 200, to = 280, camera = 40, color = c(WHITE, 0.8, fade) }),
        L.emitter({ name = "NE_Rays", comment = "Sun rays 420 cm on the floor, turning.", material = "gen_star", life = 0.7, dur = 1.3, face = "ground", spawn = { L.pos(0, 0, 6) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 40.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(260.0, 440.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(GOLD, 0.7, PULSE)) } }),
        L.ground({ name = "NE_Wave", comment = "Gold wave 120 cm -> the edge.", material = "gen_shock", life = 0.4, from = 120, to = edge, ease = "out", z = 5, color = c(GOLD, 0.9, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.5 s.", material = "gen_ring", life = 0.5, at = 0.15, from = edge * 0.95, to = edge, z = 6,
          color = c(GOLD, 1.0, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.sparks({ name = "NE_Motes", comment = "24 gold motes rising across the area.", count = 24, at = 0.1, z = 20, shape = "ring", radius = r * 0.6, speed = { 5, 20 }, up = 260,
          drag = 1.0, life = { 0.5, 0.8 }, size = { 8, 40 }, color = c(GOLD, 1.5, fade), camera = 25 }),
        motes(L, { name = "NE_Pillar", comment = "12 white motes rising round him.", count = 12, z = 30, radius = 50, up = 500, size = { 8, 60 }, col = WHITE }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01w_healing_ring` (東照權現 haste on each ally; every cast stacks a new one, so it is lean). A faint gold ring
  -- at the feet and a gold mote now and then; loops.
  E.a01w_favour = function(L)
    return L.system({
      name = "NS_gen_a01w_favour",
      comment = "A01 Q haste on allies: faint gold ring at the feet, a few gold motes; loops, lean (it stacks).",
      props = { "Color Tint = (1.0, 0.85, 0.45, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Faint gold ring 140 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 130, to = 145, z = 4,
          color = c(GOLD, 0.6, "0.35 * " .. PULSE) }),
        motes(L, { name = "NE_Motes", comment = "3 gold motes a second.", rate = 3, radius = 40, up = 220 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01e_net_land` (W 天羅地網 lands at the point: every enemy inside is rooted). The net thrown down: gold rope
  -- lines criss-crossing in a diamond mesh that draws in tight, a flash and a dust ring; 0.9 s. Kept inside the
  -- level-1 radius 300 (see the header).
  E.a01e_net_land = function(L)
    local fade = L.FADE
    local r = radius(300)
    return L.system({
      name = "NS_gen_a01e_net_land",
      comment = "A01 W net lands: gold rope lines in a diamond mesh drawing in, flash, dust ring, 0.9 s; inside radius 300.",
      props = { "Color Tint = (1.0, 0.7, 0.3, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 60, -r - 60, r + 60, r + 60),
      emitters = {
        L.emitter({ name = "NE_Ropes", comment = "16 rope lines across the net, at +-45 degrees, drawing in.", material = "gen_streak", life = 0.9, count = 16, dur = 1.2, face = "ground",
          spawn = { L.pos(0, 0, 5), disc(L, r * 0.45),
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom > 0.5 ? 45.0 : -45.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, %s * lerp(1.15, 1.0, saturate(6.0 * Particles.NormalizedAge))) * %s };"):format(L.num(r * 1.1), L.S),
            L.color(c(ROPE, 1.0, "saturate(5.0 * " .. fade .. ")")) } }),
        L.ground({ name = "NE_Shade", comment = "Shadow of the net 2r.", material = "shade", life = 0.9, from = r * 2.1, to = r * 1.9, z = 2, sort = -1,
          color = L.rgb(0.05, 0.03, 0.0, "0.35 * saturate(4.0 * " .. fade .. ")") }),
        L.ground({ name = "NE_Ring", comment = "Rope ring at r, drawing in.", material = "gen_ring", life = 0.9, from = r * 2.1, to = r * 1.95, ease = "out", z = 6,
          color = c(ROPE, 0.6, "0.6 * saturate(4.0 * " .. fade .. ")") }),
        L.glow({ name = "NE_Flash", comment = "Gold flash 220 cm.", material = "gen_glow", life = 0.15, z = 40, from = 180, to = 240, color = c(GOLD, 0.8, fade) }),
        L.sparks({ name = "NE_Dust", comment = "14 dust streaks kicked up at the rim.", count = 14, z = 10, shape = "ring", radius = r * 0.9, speed = { 60, 160 }, up = 200, drag = 2.0,
          life = { 0.3, 0.5 }, size = { 10, 40 }, color = L.rgb(1.2, 1.0, 0.7, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01e_net` (the root status on an enemy caught in the net). Bound: gold ropes crossed over him and a rope ring at
  -- his feet; loops.
  E.a01e_bound = function(L)
    return L.system({
      name = "NS_gen_a01e_bound",
      comment = "A01 W rooted: gold ropes crossed over him, rope ring at the feet; loops.",
      props = { "Color Tint = (1.0, 0.7, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Ropes", comment = "Ropes 160 cm crossed over his body.", material = "gen_streak", life = 0.5, rate = 6, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 80), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom > 0.5 ? 40.0 : -40.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(14.0, 170.0) * %s };"):format(L.S), L.color(c(ROPE, 1.6, PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Rope ring 140 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 135, to = 145, z = 4,
          color = c(ROPE, 0.9, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01r_lightning` (E 雷霆刃: the strike on each enemy hit, at cast and on its procs). A blue-white bolt down onto
  -- him, a hot flash, sparks thrown and a small scorch ring; 0.45 s.
  E.a01r_strike = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a01r_strike",
      comment = "A01 E lightning strike: blue-white bolt down onto him, flash, sparks, scorch ring, 0.45 s.",
      props = { "Color Tint = (0.4, 0.65, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 720.0)",
      emitters = {
        L.emitter({ name = "NE_Bolt", comment = "Bolt 110 x 640 cm from the sky.", material = "gen_bolt", life = 0.12, count = 2, dur = 0.8, camera = 30,
          spawn = { L.pos(0, 0, 330), (SPIN:gsub("360.0", "20.0")) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(110.0, 640.0) * %s };"):format(L.S), L.color(c(VOLT, 1.3, L.FADE)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 220 cm.", material = "gen_glow", life = 0.14, z = 90, from = 180, to = 240, camera = 40, color = c(VOLT, 0.9, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "14 sparks thrown out.", count = 14, z = 60, radius = 15, speed = { 250, 600 }, up = 150, drag = 3.0, life = { 0.15, 0.3 },
          size = { 5, 36 }, color = c(VOLT, 1.6, fade), camera = 40 }),
        L.ground({ name = "NE_Scorch", comment = "Scorch ring 60 -> 180 cm.", material = "gen_shock", life = 0.25, from = 60, to = 180, ease = "out", z = 4, color = c(VOLT, 0.7, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01r_thunder_sound` (雷霆刃 proc, on him). His blade crackles: a quick spray of small blue bolts and sparks at
  -- his hands; 0.3 s.
  E.a01r_crackle = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a01r_crackle",
      comment = "A01 E proc: small blue bolts and sparks crackling at his hands, 0.3 s.",
      props = { "Color Tint = (0.4, 0.65, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Bolts", comment = "5 small bolts 50 x 110 cm.", material = "gen_bolt", life = { 0.12, 0.22 }, count = 6, dur = 0.6, camera = 35,
          spawn = { L.pos(35, 0, 110), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 30.0);", SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 110.0) * %s };"):format(L.S), L.color(c(VOLT, 1.4, "1.0")) } }),
        L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 110, radius = 15, speed = { 150, 350 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 4, 26 },
          color = c(VOLT, 1.6, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01r_vo` (E 雷霆刃 cast, on him). The blade takes the storm: blue lightning running over his skinned body
  -- (sampled from the mesh) and a spark ring at his feet; 0.7 s.
  E.a01r_charge = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a01r_charge",
      comment = "A01 E cast: blue lightning over his skinned body, spark ring at the feet, 0.7 s.",
      props = { "Color Tint = (0.4, 0.65, 1.0, 1.0)", L.BODY_MESH },
      dur = 0.9,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Arcs", comment = "30 blue bolts a second over the body for 0.6 s.", material = "gen_bolt", life = { 0.07, 0.13 }, rate = 30, dur = 0.6, gpu = true,
          camera = 30, sort = 2, spawn = { L.ON_BODY, SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(30.0, 70.0) * %s };"):format(L.S), L.color(c(VOLT, 1.3, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Spark ring 80 -> 260 cm.", material = "gen_shock", life = 0.3, from = 80, to = 260, ease = "out", z = 4, color = c(VOLT, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01t_banner` (R 三河之勇: his war banner aura, radius 800, 7 s). The Mikawa standard: a gold seal turning at
  -- his feet, the real 800 edge shown faintly, and gold streaks rising off him; loops.
  E.a01t_banner = function(L)
    local r = radius(800)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a01t_banner",
      comment = "A01 R war banner: gold seal turning at his feet, faint ring at the 800 edge, gold streaks rising; loops.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 60, -r - 60, r + 60, r + 60),
      emitters = {
        L.emitter({ name = "NE_Seal", comment = "Gold seal 260 cm, turning slowly.", material = "gen_sigil", life = 0.8, rate = 2.5, loop = "Infinite", face = "ground",
          spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 30.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 260.0 * %s };"):format(L.S), L.color(c(GOLD, 0.9, "0.5 * " .. PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Faint ring at the 800 edge.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = edge * 0.97, to = edge, z = 5,
          color = c(GOLD, 0.7, "0.3 * " .. PULSE) }),
        L.sparks({ name = "NE_Streaks", comment = "5 gold streaks a second rising off him.", rate = 5, loop = "Infinite", shape = "ring", radius = 50, z = 20, speed = { 5, 20 }, up = 420,
          drag = 1.2, life = { 0.35, 0.5 }, size = { 14, 100 }, color = c(GOLD, 1.6, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a01t_ring` (三河之勇／三河鼓舞 armour on allies in the banner; many units carry it). Steadfast: a faint gold
  -- shield ring at the feet and a glint rising now and then; loops, light.
  E.a01t_steadfast = function(L)
    return L.system({
      name = "NS_gen_a01t_steadfast",
      comment = "A01 R armour on allies: faint gold ring at the feet, a glint rising now and then; loops, light.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Faint gold ring 150 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 145, to = 155, z = 4,
          color = c(GOLD, 0.7, "0.4 * " .. PULSE) }),
        motes(L, { name = "NE_Glint", comment = "2 gold glints a second.", rate = 2, radius = 40, up = 260, size = { 10, 50 } }),
      },
    })
  end
end
