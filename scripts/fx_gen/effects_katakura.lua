-- B14 片倉景綱's own effects (docs/character_pipeline/packages/katakura_kagetsuna/v3.lua): Date's shadow retainer of
-- the night: an iai slash, shadow warrior tactics and the shadow cut. Steel white with a blood red for the iai, night
-- indigo for the shadow, pale gold for the immunity he takes at night. Same units and rules as effects.lua (hero
-- centimetres, User.Scale). The iai stun keeps the shared stun; the night itself and the crit gesture have no look.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local STEEL = { 2.2, 2.4, 2.8 }
  local BLOOD = { 2.6, 0.3, 0.3 }
  local NIGHT = { 1.1, 0.7, 2.6 }
  local GOLD = { 2.7, 2.2, 0.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b14w_blood` (W 拔刀斬: each enemy cut within 300 of him). Lean: a steel iai cut across it, a red flash and blood
  -- drops; 0.4 s.
  E.b14w_iai = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b14w_iai",
      comment = "B14 W iai slash hit: steel iai cut, red flash, blood drops, 0.4 s; lean.",
      props = { "Color Tint = (0.85, 0.9, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Iai cut 260 cm.", material = "gen_iai", life = 0.22, z = 110, camera = 45, from = 220, to = 280, spin = true, color = c(STEEL, 1.5, fade) }),
        L.glow({ name = "NE_Flash", comment = "Red flash 150 cm.", material = "gen_glow", life = 0.18, z = 110, camera = 40, from = 120, to = 160, color = c(BLOOD, 0.9, fade) }),
        L.sparks({ name = "NE_Blood", comment = "7 blood drops.", count = 7, z = 110, radius = 10, speed = { 120, 260 }, up = 80, drag = 1.5, life = { 0.25, 0.4 }, size = { 5, 16 },
          color = c(BLOOD, 1.1, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b14e_shadow_glow` (E 影武者戰法 on the target, 2.5 s). Shadows clinging to it: an indigo smoke ring at its feet
  -- and dark wisps rising; loops, lean.
  E.b14e_shadow = function(L)
    return L.system({
      name = "NS_gen_b14e_shadow",
      comment = "B14 E shadow warrior tactics: indigo smoke ring at the feet, dark wisps rising; loops, lean.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Smoke ring 130 cm.", material = "gen_ring", life = 0.6, rate = 2.5, loop = "Infinite", from = 125, to = 135, z = 4, color = c(NIGHT, 1.2, PULSE) }),
        L.sparks({ name = "NE_Wisps", comment = "10 wisps a second rising.", rate = 10, loop = "Infinite", z = 15, shape = "ring", radius = 45, speed = { 5, 15 }, up = 140, drag = 1.0,
          life = { 0.4, 0.7 }, size = { 14, 36 }, material = "gen_smoke", color = c(NIGHT, 1.0, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b14e_wine_glow` (the spell immunity he takes at night, 2-3.5 s). A pale gold shell round him; loops.
  E.b14e_immune = function(L)
    return L.system({
      name = "NS_gen_b14e_immune",
      comment = "B14 E night spell immunity: pale gold shell round him, motes; loops.",
      props = { "Color Tint = (1.0, 0.85, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Shell 190 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 185, to = 195, color = c(GOLD, 0.5, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "4 motes a second.", rate = 4, loop = "Infinite", z = 30, shape = "ring", radius = 55, speed = { 5, 15 }, up = 130, drag = 1.0, life = { 0.5, 0.8 },
          size = { 5, 18 }, color = c(GOLD, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b14t_aura` (T 影切 power on him, 20 s). The shadow cut: indigo shadow flames trailing up from him and a dark
  -- ring; loops.
  E.b14t_cut = function(L)
    return L.system({
      name = "NS_gen_b14t_cut",
      comment = "B14 T shadow cut: indigo shadow flames rising round him, dark ring at his feet; loops.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "12 shadow flame tongues a second.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 12, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(110.0, 45.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(NIGHT, 1.3, PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Dark ring 120 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 115, to = 125, z = 4, color = c(NIGHT, 1.0, "0.8 * " .. PULSE) }),
      },
    })
  end
end
