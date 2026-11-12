-- B30 柿崎景家's own effects (docs/character_pipeline/packages/kakizaki_kageie/v3.lua): Uesugi's vanguard: a shield
-- that turns blows into life and bursts, a soul-breaking cut and a purgatory slash. Steel blue for the shield, soul
-- violet for the soul breaker's burn, purgatory crimson-orange for the slash. Same units and rules as effects.lua
-- (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The slows keep the shared
-- slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local STEEL = { 1.2, 1.8, 2.8 }
  local SOUL = { 1.6, 0.6, 2.6 }
  local PURGE = { 2.8, 0.7, 0.2 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function burn(L, name, comment, col)
    return L.system({
      name = name, comment = comment,
      props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(col[1] / 3, col[2] / 3, col[3] / 3) },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "10 flame tongues a second.", material = "gen_flame", life = { 0.35, 0.5 }, rate = 10, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 40), ring(L, 35), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 150.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(80.0, 32.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(col, 1.2, PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b30w_shield_glow` (Q reverse shield on him, 3 s). A steel-blue shell and a ring at his feet; loops.
  E.b30w_shield = function(L)
    return L.system({
      name = "NS_gen_b30w_shield",
      comment = "B30 Q reverse shield: steel-blue shell, ring at his feet; loops.",
      props = { "Color Tint = (0.4, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Shell 230 cm, white-steel so it stands out on his dark armour.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 225, to = 235, color = c({ 2.6, 2.8, 3.0 }, 1.0, "1.0 * " .. PULSE) }),
        L.glow({ name = "NE_Glow", comment = "Steel glow 200 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 25, from = 195, to = 205, color = c(STEEL, 0.6, "0.8 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 130 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 125, to = 135, z = 4, color = c(STEEL, 1.6, "1.0 * " .. PULSE) }),
      },
    })
  end

  -- `b30w_blast` (the shield bursts at its end, radius 600). A steel-blue blast: flash, ring to the 600 edge, shards;
  -- 0.7 s.
  E.b30w_blast = function(L)
    local fade = L.FADE
    local edge = radius(600) * 2
    return L.system({
      name = "NS_gen_b30w_blast",
      comment = "B30 Q shield burst: steel-blue flash, ring to the 600 edge, shards thrown out, 0.7 s.",
      props = { "Color Tint = (0.4, 0.6, 1.0, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 220 cm.", material = "gen_glow", life = 0.2, z = 100, camera = 40, from = 170, to = 230, color = c(STEEL, 0.7, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.35, from = 100, to = edge, ease = "out", z = 5, color = c(STEEL, 0.9, fade) }),
        L.sparks({ name = "NE_Shards", comment = "16 shards thrown out.", count = 16, z = 100, shape = "ring", radius = 40, speed = { 500, 800 }, up = 60, drag = 2.5, life = { 0.25, 0.4 },
          size = { 6, 22 }, color = c(STEEL, 1.3, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b30e_burn` (W soul breaker on the target, 8 s) and `b30t_burn` (R purgatory burn). Lean flames; loops.
  E.b30e_burn = function(L) return burn(L, "NS_gen_b30e_burn", "B30 W soul breaker burn: soul-violet flames on it; loops, lean.", SOUL) end
  E.b30t_burn = function(L) return burn(L, "NS_gen_b30t_burn", "B30 R purgatory burn: crimson-orange flames on it; loops, lean.", PURGE) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b30t_slash` (R purgatory slash in flight, radius 500). A great crimson-orange crescent, a glow and a wake of
  -- flame; loops.
  E.b30t_slash = function(L)
    local w = radius(500) * 1.4
    return L.system({
      name = "NS_gen_b30t_slash",
      comment = "B30 R purgatory slash in flight: crimson-orange crescent, glow, wake of flame; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Crescent", comment = ("Crescent %d cm."):format(math.floor(w)), material = "gen_crescent", life = 0.06, rate = 20, loop = "Infinite", z = 100, camera = 30, from = w, to = w,
          color = c(PURGE, 1.0, "1.0") }),
        L.glow({ name = "NE_Glow", comment = "Glow 220 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 100, camera = 25, from = 220, to = 220, color = c(PURGE, 0.5, "1.0") }),
        L.sparks({ name = "NE_Wake", comment = "16 flames a second left behind.", rate = 16, loop = "Infinite", world = true, z = 90, radius = w * 0.35, speed = { 5, 20 }, up = 40, drag = 1.0,
          life = { 0.25, 0.4 }, size = { 15, 40 }, material = "gen_flame", color = c(PURGE, 0.9, L.FADE), camera = 20 }),
      },
    })
  end
end
