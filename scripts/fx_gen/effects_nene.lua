-- A15 寧寧's own effects (docs/character_pipeline/packages/nene/v3.lua): the kunoichi of the shadow moon: a stealth
-- step, a sealing jutsu, moon beams raining on an area, bouncing shuriken and a secret art that splits them. Pale
-- moonlight blue for the moon, shadow indigo for the stealth. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. a15w_seal keeps the shared silence (a
-- readable convention); the ambush cue carries `to`, so it is drawn at her only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local MOON = { 1.6, 1.9, 2.8 }
  local SHADE = { 0.7, 0.55, 1.6 }
  local BLOOD = { 2.4, 0.5, 0.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a15d_vendetta_start` (D 迷蹤步 status: faster, the next attack strikes harder). Shadow step: indigo wisps
  -- drifting off her feet and a faint moon glint; loops, lean.
  E.a15d_shadow = function(L)
    return L.system({
      name = "NS_gen_a15d_shadow",
      comment = "A15 D shadow step: indigo wisps drifting off her feet, faint moon glints; loops, lean.",
      props = { "Color Tint = (0.55, 0.5, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.emitter({ name = "NE_Wisps", comment = "8 indigo wisps a second.", material = "gen_smoke", life = { 0.5, 0.8 }, rate = 8, loop = "Infinite", camera = 15,
          spawn = { L.pos(0, 0, 15), ring(L, 35), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 80.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(SHADE, 0.6, "0.5 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Glints", comment = "3 moon glints a second.", rate = 3, loop = "Infinite", z = 90, radius = 40, speed = { 5, 15 }, up = 30, drag = 1.0, life = { 0.3, 0.5 },
          size = { 6, 20 }, material = "gen_star", color = c(MOON, 1.2, L.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a15d_vendetta_crit` (the step's ambush strike; at her toward the target). A shadow cut: an indigo crescent
  -- slash, a moon flash and sparks; 0.4 s.
  E.a15d_ambush = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a15d_ambush",
      comment = "A15 D ambush strike: moon crescent slash, indigo flash, sparks, 0.4 s.",
      props = { "Color Tint = (0.55, 0.5, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Slash", comment = "Moon crescent 190 cm.", material = "gen_crescent", life = 0.18, z = 100, camera = 40, from = 150, to = 200, spin = true, color = c(MOON, 1.1, L.FADE) }),
        L.glow({ name = "NE_Flash", comment = "Indigo flash 150 cm.", material = "gen_glow", life = 0.15, z = 100, camera = 35, from = 110, to = 160, color = c(SHADE, 0.9, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 100, radius = 15, speed = { 250, 500 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 28 },
          color = c(MOON, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a15e_moonfall` (W 月擊: one moon beam, radius 180, falling every 0.1 s while she channels). Very lean: a pale
  -- beam dropping, a ring at the real 180 edge and a puff; 0.4 s.
  E.a15e_moonbeam = function(L)
    local fade = L.FADE
    local edge = radius(180) * 2
    return L.system({
      name = "NS_gen_a15e_moonbeam",
      comment = "A15 W moon beam: pale beam dropping, ring at the 180 edge, glow puff, 0.4 s; very lean.",
      props = { "Color Tint = (0.6, 0.75, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 600.0)",
      emitters = {
        L.emitter({ name = "NE_Beam", comment = "Pale beam 240 x 520 cm (the streak texture is narrow).", material = "gen_streak", life = 0.22, count = 1, dur = 0.6, camera = 20, face = "axis", spawn = { L.pos(0, 0, 260) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(240.0 * (1.0 - Particles.NormalizedAge), 520.0) * %s };"):format(L.S), L.color(c(MOON, 1.0, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 cm -> the edge.", material = "gen_ring", life = 0.3, from = 80, to = edge, ease = "out", z = 4, color = c(MOON, 0.9, fade) }),
        L.glow({ name = "NE_Puff", comment = "Moon glow 160 cm on the ground.", material = "gen_glow", life = 0.2, z = 20, camera = 20, from = 120, to = 170, color = c(MOON, 0.6, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a15r_glaive` (E 影風車 bouncing shuriken) and `a15t_split_arrow` (R's split shuriken): a spinning moon-steel
  -- star with an indigo trail; loops while it flies.
  E.a15r_shuriken = function(L)
    return L.system({
      name = "NS_gen_a15r_shuriken",
      comment = "A15 E shuriken: spinning moon-steel star, indigo trail left behind; loops.",
      props = { "Color Tint = (0.6, 0.75, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Star", comment = "Spinning star 70 cm.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", camera = 30, spawn = { L.pos(0, 0, 80) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 70.0 * %s };"):format(L.S), L.color(c(MOON, 1.3, "1.0")) } }),
        L.sparks({ name = "NE_Trail", comment = "14 indigo streaks a second left behind.", rate = 14, loop = "Infinite", world = true, z = 80, radius = 15, speed = { 5, 15 }, drag = 1.0,
          life = { 0.15, 0.25 }, size = { 6, 36 }, color = c(SHADE, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a15t_split_hit_sound` (a split shuriken hits). A small moon flash and sparks; 0.3 s, lean.
  E.a15t_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a15t_hit",
      comment = "A15 R split shuriken hit: small moon flash, sparks, 0.3 s; lean.",
      props = { "Color Tint = (0.6, 0.75, 1.0, 1.0)" },
      dur = 0.45,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 220.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Moon star 90 cm.", material = "gen_star", life = 0.12, z = 90, camera = 40, from = 70, to = 100, spin = true, color = c(MOON, 1.2, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "5 sparks.", count = 5, z = 90, radius = 10, speed = { 200, 400 }, drag = 3.0, life = { 0.1, 0.2 }, size = { 4, 22 },
          color = c(MOON, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a15t_glow` (R 影月攻勢 status: the shadow moon over her). A pale crescent moon floating above her, moon motes
  -- drifting down and a faint indigo ring; loops.
  E.a15t_moon = function(L)
    return L.system({
      name = "NS_gen_a15t_moon",
      comment = "A15 R shadow moon assault: pale crescent moon above her, moon motes drifting down, faint indigo ring; loops.",
      props = { "Color Tint = (0.6, 0.75, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Moon", comment = "Crescent moon 110 cm at 260 cm.", material = "gen_crescent", life = 1.0, rate = 2, loop = "Infinite", z = 260, camera = 20, from = 110, to = 110,
          color = c(MOON, 0.9, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "6 moon motes a second drifting down.", rate = 6, loop = "Infinite", z = 240, radius = 60, speed = { 5, 15 }, up = -120, drag = 0.5,
          life = { 0.8, 1.2 }, size = { 6, 22 }, color = c(MOON, 1.2, L.FADE), camera = 25 }),
        L.ground({ name = "NE_Ring", comment = "Indigo ring 150 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = 145, to = 155, z = 4, color = c(SHADE, 0.9, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- `a15t_lifesteal` (a split shuriken heals her). A small crimson-violet glint rising; 0.4 s, lean.
  E.a15t_drain = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a15t_drain",
      comment = "A15 R lifesteal: small crimson-violet glint, motes rising, 0.4 s; lean.",
      props = { "Color Tint = (1.0, 0.3, 0.5, 1.0)" },
      dur = 0.6,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Crimson glow 90 cm.", material = "gen_glow", life = 0.2, z = 100, camera = 40, from = 70, to = 100, color = c(BLOOD, 0.8, fade) }),
        L.sparks({ name = "NE_Motes", comment = "5 motes rising.", count = 5, z = 80, radius = 30, speed = { 10, 30 }, up = 160, drag = 1.0, life = { 0.3, 0.5 }, size = { 5, 20 },
          color = c(BLOOD, 1.3, fade), camera = 30 }),
      },
    })
  end
end
