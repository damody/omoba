-- A11 齋藤道三's own effects (docs/character_pipeline/packages/saito_dosan/v3.lua): the viper of Mino, a sorcerer
-- of vortex, gaze and forbidden arts. Venom green and dusk violet throughout. Same units and rules as effects.lua
-- (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The vortex fires once a
-- tick and stacks, so each one is a one-second pulse; the evil gaze cue carries `to`, so it is drawn at him only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local VENOM = { 0.9, 2.6, 0.5 }
  local DUSK = { 1.5, 0.6, 2.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a11w_vortex` (Q 漩渦 at the point, radius 500; fired once a second for five pulses and stacking). One pulse: a
  -- violet-green swirl filling the area turning, a faint edge ring at the real 500 edge and motes drawn inward; 1.1 s.
  E.a11w_vortex = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a11w_vortex",
      comment = "A11 Q vortex pulse: violet-green swirl over the area, edge ring at 500, motes drawn in, 1.1 s.",
      props = { "Color Tint = (0.6, 1.0, 0.4, 1.0)" },
      dur = 1.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Swirl 1.5 x the edge (its texture fades out well inside), turning.", material = "gen_swirl", life = 1.1, count = 1, dur = 1.4, face = "ground", spawn = { L.pos(0, 0, 6) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -300.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 1.5), L.S), L.color(c(DUSK, 0.7, "0.8 * " .. PULSE)) } }),
        L.emitter({ name = "NE_Core", comment = "Green inner swirl 0.7 x the edge, turning faster.", material = "gen_swirl", life = 1.0, count = 1, dur = 1.4, face = "ground", spawn = { L.pos(0, 0, 8) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -520.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 0.7), L.S), L.color(c(VENOM, 0.6, PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, from = edge * 0.97, to = edge, z = 5, color = c(VENOM, 0.6, "0.5 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "14 motes drawn inward.", count = 14, z = 30, shape = "ring", radius = r * 0.85, speed = { -350, -200 }, up = 60, drag = 0.5,
          life = { 0.6, 0.9 }, size = { 8, 40 }, color = c(VENOM, 1.2, fade), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a11e_rope` (W 陰邪凝視 cast: he fixes his gaze on the target; played at him with the target as `to`). The gaze
  -- at him: a violet eye flash at his head, a dusk ring at his feet and violet motes; 0.8 s.
  E.a11e_gaze = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a11e_gaze",
      comment = "A11 W evil gaze cast: violet flash at his head, dusk ring at his feet, motes, 0.8 s.",
      props = { "Color Tint = (0.75, 0.45, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Eye", comment = "Violet flash 140 cm at his head.", material = "gen_glow", life = 0.25, z = 170, camera = 50, from = 100, to = 160, color = c(DUSK, 0.9, fade) }),
        L.glow({ name = "NE_Star", comment = "Green glint 90 cm.", material = "gen_star", life = 0.2, z = 170, camera = 55, from = 60, to = 110, spin = true, color = c(VENOM, 1.2, fade) }),
        L.ground({ name = "NE_Ring", comment = "Dusk ring 60 -> 220 cm.", material = "gen_shock", life = 0.35, from = 60, to = 220, ease = "out", z = 4, color = c(DUSK, 0.7, fade) }),
        L.sparks({ name = "NE_Motes", comment = "12 violet motes.", count = 12, z = 120, radius = 30, speed = { 80, 220 }, up = 80, drag = 2.0, life = { 0.3, 0.5 }, size = { 6, 28 },
          color = c(DUSK, 1.4, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a11e_fatal_bonds_sound` (the gaze takes the target). Bound: a venom-green ring snapping shut on him, a violet
  -- flash and drips; 0.6 s.
  E.a11e_bind = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a11e_bind",
      comment = "A11 W gaze takes hold: green ring snapping shut on him, violet flash, drips, 0.6 s.",
      props = { "Color Tint = (0.6, 1.0, 0.4, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 280.0)",
      emitters = {
        L.ground({ name = "NE_Snap", comment = "Green ring 240 -> 90 cm.", material = "gen_ring", life = 0.3, from = 240, to = 90, ease = "out", z = 4, color = c(VENOM, 1.0, fade) }),
        L.glow({ name = "NE_Flash", comment = "Violet flash 150 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 110, to = 170, color = c(DUSK, 0.8, fade) }),
        L.sparks({ name = "NE_Drips", comment = "10 green drips.", count = 10, z = 130, radius = 40, speed = { 30, 90 }, up = -60, drag = 1.0, life = { 0.3, 0.5 }, size = { 6, 26 },
          color = c(VENOM, 1.3, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a11e_rope_flames` (陰邪凝視 status on the target while he is drawn in). Spellbound: violet-green ghost flames at
  -- his feet and a slow dusk ring; loops.
  E.a11e_spellbound = function(L)
    return L.system({
      name = "NS_gen_a11e_spellbound",
      comment = "A11 W spellbound: violet-green ghost flames at his feet, slow dusk ring; loops.",
      props = { "Color Tint = (0.75, 0.45, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "14 ghost flames a second round his feet.", material = "gen_flame", life = { 0.45, 0.65 }, rate = 14, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 10), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 140.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.7, 1.0) * lerp(60.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("lerp(" .. c(VENOM, 0.9, PULSE) .. ", " .. c(DUSK, 0.9, PULSE) .. ", Particles.NormalizedAge)") } }),
        L.ground({ name = "NE_Ring", comment = "Dusk ring 140 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = 135, to = 145, z = 4,
          color = c(DUSK, 0.9, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a11t3` (R 邪妖萬化 aura on him, radius 1000). The forbidden art held: a dusk haze at his feet, green motes
  -- rising off him and a faint edge ring at the real 1000 edge breathing; loops, lean.
  E.a11t_aura = function(L)
    local r = radius(1000)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a11t_aura",
      comment = "A11 R myriad forms aura: dusk haze at his feet, green motes rising, faint edge ring at 1000; loops.",
      props = { "Color Tint = (0.6, 1.0, 0.4, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.ground({ name = "NE_Haze", comment = "Dusk haze 260 cm.", material = "gen_glow", life = 1.2, rate = 2, loop = "Infinite", from = 250, to = 270, z = 3,
          color = c(DUSK, 0.5, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "10 green motes a second rising.", rate = 10, loop = "Infinite", z = 30, shape = "ring", radius = 60, speed = { 5, 20 }, up = 180,
          drag = 1.0, life = { 0.6, 0.9 }, size = { 8, 34 }, color = c(VENOM, 1.2, L.FADE), camera = 25 }),
        L.ground({ name = "NE_Edge", comment = "Faint edge ring.", material = "gen_ring", life = 2.0, rate = 0.6, loop = "Infinite", from = edge * 0.98, to = edge, z = 5,
          color = c(VENOM, 0.5, "0.35 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a11t2` (邪妖萬化 slow on each enemy in the aura). Lean, many carry it: a small green venom ring and a few drips
  -- at the feet; loops.
  E.a11t_venom = function(L)
    return L.system({
      name = "NS_gen_a11t_venom",
      comment = "A11 R aura slow: small green venom ring, a few drips at the feet; loops, lean.",
      props = { "Color Tint = (0.6, 1.0, 0.4, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 160.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Venom ring 110 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 105, to = 115, z = 3,
          color = c(VENOM, 0.8, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Drips", comment = "4 drips a second.", rate = 4, loop = "Infinite", z = 60, radius = 35, speed = { 5, 15 }, up = -50, drag = 1.0, life = { 0.4, 0.6 },
          size = { 5, 20 }, color = c(VENOM, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a11t5b` (each aura tick strikes up to a few enemies). A viper's bite: a green fang flash and a small dusk
  -- puff; 0.35 s, lean.
  E.a11t_bite = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a11t_bite",
      comment = "A11 R aura strike: green fang flash, small dusk puff, 0.35 s; lean.",
      props = { "Color Tint = (0.6, 1.0, 0.4, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Fang", comment = "Green fang cut 110 cm.", material = "gen_cut_cross", life = 0.16, z = 100, camera = 40, from = 90, to = 130, color = c(VENOM, 1.1, fade) }),
        L.glow({ name = "NE_Puff", comment = "Dusk puff 120 cm.", material = "gen_glow", life = 0.25, z = 90, camera = 30, from = 80, to = 140, color = c(DUSK, 0.6, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "6 green sparks.", count = 6, z = 100, radius = 15, speed = { 150, 350 }, drag = 3.0, life = { 0.12, 0.22 }, size = { 5, 22 },
          color = c(VENOM, 1.4, fade), camera = 40 }),
      },
    })
  end
end
