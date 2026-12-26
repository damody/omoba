-- B21 馬場信房's own effects (docs/character_pipeline/packages/baba_nobufusa/v3.lua): the "demon of Mino", a Takeda
-- general who never took a wound: a sky-splitting wave, unleashed killing intent, a retaliating body and a fury that
-- grows as he bleeds. Sky steel-blue for the wave, black-red for the killing intent and the fury. Same units and rules
-- as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The
-- scream's stun keeps the shared stun. b21r_return carries `to` and fires on every hit he takes, so it is drawn at him
-- and very lean.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SKY = { 1.2, 1.9, 2.9 }
  local INTENT = { 2.6, 0.4, 0.4 }
  local DARK = { 1.4, 0.3, 0.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b21w_wave` (Q 破空波 in flight, width 200). A steel-blue crescent wave, a glow behind it and a wake of wind
  -- streaks; loops.
  E.b21w_wave = function(L)
    local w = radius(200) * 2
    return L.system({
      name = "NS_gen_b21w_wave",
      comment = "B21 Q sky-splitting wave in flight: steel-blue crescent, glow, wake of wind streaks; loops.",
      props = { "Color Tint = (0.25, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-350.0, -350.0, -50.0, 350.0, 350.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Crescent", comment = ("Crescent %d cm."):format(math.floor(w)), material = "gen_crescent", life = 0.06, rate = 20, loop = "Infinite", z = 90, camera = 30, from = w, to = w,
          color = c(SKY, 1.1, "1.0") }),
        L.glow({ name = "NE_Glow", comment = "Glow 160 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 90, camera = 25, from = 160, to = 160, color = c(SKY, 0.5, "1.0") }),
        L.sparks({ name = "NE_Wake", comment = "14 wind streaks a second left behind.", rate = 14, loop = "Infinite", world = true, z = 90, radius = w * 0.4, speed = { 5, 15 }, drag = 1.0,
          life = { 0.2, 0.3 }, size = { 8, 24 }, color = c(SKY, 1.0, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b21w_impact` (each enemy struck by the wave). Lean: a blue cut and sparks; 0.35 s.
  E.b21w_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b21w_hit",
      comment = "B21 Q wave hit: blue cut, sparks, 0.35 s; lean.",
      props = { "Color Tint = (0.25, 0.6, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Cut 140 cm.", material = "gen_cut_cross", life = 0.16, z = 100, camera = 45, from = 110, to = 150, spin = true, color = c(SKY, 1.1, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "6 sparks.", count = 6, z = 100, radius = 10, speed = { 120, 260 }, up = 60, drag = 2.5, life = { 0.18, 0.3 }, size = { 4, 16 },
          color = c(SKY, 1.3, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b21e_scream` (W killing intent unleashed round him, stun radius 500). A blood-red roar: a dark red flash, a ring
  -- to the 500 edge and red shards thrown out; 0.6 s.
  E.b21e_scream = function(L)
    local fade = L.FADE
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_b21e_scream",
      comment = "B21 W killing intent roar: dark red flash, ring to the 500 edge, red shards thrown out, 0.6 s.",
      props = { "Color Tint = (1.0, 0.2, 0.2, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 220 cm.", material = "gen_glow", life = 0.2, z = 110, camera = 40, from = 170, to = 230, color = c(INTENT, 0.7, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.35, from = 80, to = edge, ease = "out", z = 5, color = c(INTENT, 0.8, fade) }),
        L.sparks({ name = "NE_Shards", comment = "16 red shards thrown out.", count = 16, z = 110, shape = "ring", radius = 40, speed = { 400, 700 }, up = 60, drag = 2.5, life = { 0.25, 0.4 },
          size = { 6, 22 }, color = c(INTENT, 1.2, fade), camera = 30 }),
      },
    })
  end

  -- `b21e_black_flame` (the killing intent buff on him). Black-red flames licking round him; loops.
  E.b21e_intent = function(L)
    return L.system({
      name = "NS_gen_b21e_intent",
      comment = "B21 W killing intent buff: black-red flames rising round him; loops.",
      props = { "Color Tint = (1.0, 0.2, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "8 flame tongues a second.", material = "gen_proc_ember_plume", life = { 0.4, 0.6 }, rate = 8, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(85.0, 35.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("lerp(" .. c(INTENT, 0.9, PULSE) .. ", " .. c(DARK, 0.8, PULSE) .. ", Particles.NormalizedAge)") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b21r_return` (E retaliation, on every physical hit he takes). Very lean: a small red spark burst at him; 0.25 s.
  E.b21r_return = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b21r_return",
      comment = "B21 E retaliation at him: small red spark burst, 0.25 s; very lean.",
      props = { "Color Tint = (1.0, 0.2, 0.2, 1.0)" },
      dur = 0.4,
      bounds = "box(-100.0, -100.0, -20.0, 100.0, 100.0, 220.0)",
      emitters = {
        L.sparks({ name = "NE_Sparks", comment = "5 sparks.", count = 5, z = 110, radius = 20, speed = { 100, 200 }, up = 40, drag = 2.5, life = { 0.15, 0.25 }, size = { 4, 14 },
          color = c(INTENT, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b21t_aura` (R fury stacks as he bleeds). Lean: a dark red ring at his feet and red motes rising; loops.
  E.b21t_fury = function(L)
    return L.system({
      name = "NS_gen_b21t_fury",
      comment = "B21 R fury: dark red ring at his feet, red motes rising; loops, lean.",
      props = { "Color Tint = (1.0, 0.2, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-130.0, -130.0, -20.0, 130.0, 130.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Ring 120 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 115, to = 125, z = 4, color = c(INTENT, 0.6, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "4 motes a second.", rate = 4, loop = "Infinite", z = 20, shape = "ring", radius = 45, speed = { 5, 15 }, up = 140, drag = 1.0, life = { 0.5, 0.8 },
          size = { 5, 16 }, color = c(INTENT, 1.1, L.FADE), camera = 25 }),
      },
    })
  end
end
