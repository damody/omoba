-- B24 秋山信友's own effects (docs/character_pipeline/packages/akiyama_nobutomo/v3.lua): the Takeda "ox" general as a
-- warden of stone: an earth-spirit stele, a taunt, flying stones and a ring of standing rocks. Earth amber for the
-- stone, taunt red for the challenge. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of
-- R game units is R * 100 / 78 hero centimetres. The ring's silence keeps the shared silence.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local EARTH = { 2.4, 1.6, 0.6 }
  local ROCK = { 1.5, 1.1, 0.8 }
  local TAUNT = { 2.7, 0.5, 0.3 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  -- `b24r_gesture` (passive 石之共鳴: when he is struck, by chance, on 信友; batch114: no effect, the white placeholder
  -- disc). The stone answering the blow (strength 2): a dark earth under-glow, an amber pulse ring 60 -> 140 cm round
  -- his body, 5 rock chips knocked off and a small amber glint; 0.3 s. Every channel <= 1.8.
  E.b24r_resonance = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b24r_resonance",
      comment = "B24 passive stone resonance, on him: dark earth under-glow, amber pulse ring, rock chips, amber glint; 0.3 s, lean.",
      props = { "Color Tint = (1.0, 0.65, 0.25, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark earth under-glow 100 -> 115 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 90, camera = 30, sort = -1, from = 100, to = 115,
          color = ("float4(0.1, 0.06, 0.02, 0.5 * %s)"):format(fade) }),
        L.glow({ name = "NE_Pulse", comment = "Amber pulse ring 60 -> 140 cm, 0.22 s.", material = "gen_ring", life = 0.22, z = 90, camera = 35, from = 60, to = 140,
          color = c(EARTH, 0.6, fade) }),
        L.sparks({ name = "NE_Chips", comment = "5 rock chips knocked off.", count = 5, z = 90, radius = 25, speed = { 120, 260 }, up = 120, drag = 2.0, life = { 0.2, 0.3 }, size = { 6, 18 },
          material = "gen_alice_spark", color = c(ROCK, 0.7, fade), camera = 40 }),
        L.glow({ name = "NE_Glint", comment = "Amber glint 40 cm, 0.08 s: the peak.", material = "gen_alice_star4", life = 0.08, z = 95, camera = 50, from = 40, to = 30, spin = true,
          color = c(EARTH, 0.6, fade) }),
      },
    })
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b24w_earth_split` (Q stele raised at the point). Earth splits: a crack, a ring and rubble tossed up; 0.6 s.
  E.b24w_raise = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b24w_raise",
      comment = "B24 Q stele raised: crack, ring 50 -> 260 cm, rubble tossed up, 0.6 s.",
      props = { "Color Tint = (1.0, 0.65, 0.25, 1.0)" },
      dur = 0.8,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.ground({ name = "NE_Crack", comment = "Crack 220 cm.", material = "gen_crack", life = 0.6, from = 210, to = 230, z = 3, color = c(EARTH, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 260 cm.", material = "gen_shock", life = 0.3, from = 50, to = 260, ease = "out", z = 5, color = c(EARTH, 0.8, fade) }),
        L.sparks({ name = "NE_Rubble", comment = "10 rubble chunks tossed up.", count = 10, z = 20, shape = "ring", radius = 40, speed = { 80, 200 }, up = 320, drag = 1.2, life = { 0.35, 0.5 },
          size = { 8, 20 }, color = c(ROCK, 1.0, fade), camera = 20 }),
      },
    })
  end

  -- `b24w_stele_glow` (the stele standing). Lean: an amber glow on the stone and a faint ring at its foot; loops.
  E.b24w_stele = function(L)
    return L.system({
      name = "NS_gen_b24w_stele",
      comment = "B24 Q stele: amber glow on the stone, motes; loops, lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.65, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 110 cm at 150 cm.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 150, camera = 30, from = 100, to = 120, color = c(EARTH, 0.5, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "3 motes a second.", rate = 3, loop = "Infinite", z = 30, shape = "ring", radius = 40, speed = { 5, 15 }, up = 120, drag = 1.0, life = { 0.6, 0.9 },
          size = { 5, 16 }, color = c(EARTH, 1.1, L.FADE), camera = 25 }),
      },
    })
  end

  -- `b24w_missile` (the stele's stone shot in flight) and `b24r_avalanche` (the flying stone thrown back at an
  -- attacker). Lean: a stone glow and a dust trail; loops.
  E.b24w_stone = function(L)
    return L.system({
      name = "NS_gen_b24w_stone",
      comment = "B24 flying stone: amber stone glow, dust trail; loops, lean.",
      props = { "Color Tint = (1.0, 0.65, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Stone", comment = "Stone glow 55 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 55, to = 55, color = c(EARTH, 0.9, "1.0") }),
        L.sparks({ name = "NE_Dust", comment = "10 dust motes a second left behind.", rate = 10, loop = "Infinite", world = true, z = 110, radius = 8, speed = { 5, 15 }, up = -20, drag = 1.0,
          life = { 0.2, 0.3 }, size = { 8, 20 }, material = "gen_proc_earth_ash", color = c(ROCK, 0.7, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b24e_cast` (W taunt at the point, radius 290). The challenge: a red flash and a ring to the 290 edge; 0.5 s.
  E.b24e_taunt = function(L)
    local fade = L.FADE
    local edge = radius(290) * 2
    return L.system({
      name = "NS_gen_b24e_taunt",
      comment = "B24 W taunt: red flash, ring to the 290 edge, 0.5 s.",
      props = { "Color Tint = (1.0, 0.3, 0.2, 1.0)" },
      dur = 0.7,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 150 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 110, to = 160, color = c(TAUNT, 0.7, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 60 cm -> the edge.", material = "gen_shock", life = 0.3, from = 60, to = edge, ease = "out", z = 5, color = c(TAUNT, 0.8, fade) }),
      },
    })
  end

  -- `b24e_target_overhead` (each taunted enemy). Lean: a red mark pulsing over its head; loops.
  E.b24e_mark = function(L)
    return L.system({
      name = "NS_gen_b24e_mark",
      comment = "B24 W taunted: red cross mark pulsing over the head; loops, lean.",
      props = { "Color Tint = (1.0, 0.3, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-100.0, -100.0, -20.0, 100.0, 100.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Mark", comment = "Cross mark 55 cm at 240 cm.", material = "gen_cut_cross", life = 0.6, rate = 2, loop = "Infinite", z = 240, camera = 30, from = 50, to = 60, color = c(TAUNT, 1.1, PULSE) }),
      },
    })
  end

  -- `b24e_strength_glow` (his strength bonus). Lean: amber embers rising round him; loops.
  E.b24e_might = function(L)
    return L.system({
      name = "NS_gen_b24e_might",
      comment = "B24 W strength: amber embers rising round him, loops, lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.65, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-130.0, -130.0, -20.0, 130.0, 130.0, 260.0)",
      emitters = {
        L.sparks({ name = "NE_Embers", comment = "5 embers a second.", rate = 5, loop = "Infinite", z = 20, shape = "ring", radius = 45, speed = { 5, 15 }, up = 150, drag = 1.0, life = { 0.4, 0.7 },
          size = { 5, 16 }, color = c(EARTH, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b24t_echo_slam` (R ring of rocks round him, ring radius 420, silence 500). Rocks rise: a quake ring to the 500
  -- edge, a ring of rock spurs rising at 420 and dust; 0.8 s.
  E.b24t_ring = function(L)
    local fade = L.FADE
    local r = radius(420)
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_b24t_ring",
      comment = "B24 R stone ring: quake ring to the 500 edge, rock spurs rising at 420, dust, 0.8 s.",
      props = { "Color Tint = (1.0, 0.65, 0.25, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the 500 edge.", material = "gen_shock", life = 0.35, from = 100, to = edge, ease = "out", z = 5, color = c(EARTH, 0.8, fade) }),
        L.emitter({ name = "NE_Spurs", comment = "14 rock spurs rising at 420.", material = "gen_streak", life = 0.5, count = 14, dur = 1.0, camera = 15, spawn = { L.pos(0, 0, 50), ring(L, r) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(40.0, 130.0) * saturate(6.0 * Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(ROCK, 1.0, fade)) } }),
        L.sparks({ name = "NE_Dust", comment = "12 dust puffs.", count = 12, z = 20, shape = "ring", radius = r, speed = { 40, 100 }, up = 60, drag = 2.0, life = { 0.4, 0.6 }, size = { 25, 50 },
          material = "gen_proc_earth_ash", color = c(ROCK, 0.5, fade), camera = 15 }),
      },
    })
  end
end
