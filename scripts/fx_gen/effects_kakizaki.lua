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
        L.emitter({ name = "NE_Flames", comment = "10 flame tongues a second.", material = "gen_proc_ember_plume", life = { 0.35, 0.5 }, rate = 10, loop = "Infinite", camera = 20,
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
      comment = "B30 Q reverse shield: steel-blue shell, loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.4, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        require("fx_gen.kit").foot(L, 190, STEEL),
        require("fx_gen.kit").rim(L, 176, STEEL)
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
    local R = radius(500) -- what it hits: this circle, carried 1700
    -- It turns to its path once it has moved; until then it is not drawn.
    local SEEN = "saturate((Particles.Age - 0.05) * 30.0)"
    -- It opens out of him to the full circle in 0.12 s: the cast itself hits everyone in that circle round him.
    -- An arc of the circle round the source, size times R across, back R behind.
    local function front(name, comment, material, size, back, z, sort, color)
      local open = "(0.3 + 0.7 * saturate((Particles.Age - 0.05) / 0.12))"
      local at = ("Position Particles.Position = hlsl { float3(%s * %s, 0.0, %s) * %s };"):format(L.num(-R * back), open, L.num(z), L.S)
      return L.emitter({ name = name, comment = comment, material = material, life = 1.0, count = 1, loop = "Infinite", face = "ground", sort = sort,
        spawn = { at, "float Particles.SpriteRotation = hlsl { 18.0 };" },
        update = { at, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s * %s };"):format(L.num(R * size), open, L.S), L.color(color) } })
    end
    return L.system({
      name = "NS_gen_b30t_slash",
      comment = "B30 R purgatory slash in flight: crimson-orange crescent, glow, wake of flame; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-950.0, -950.0, -50.0, 950.0, 950.0, 320.0)",
      emitters = {
        -- 2026-12-26: the crescent faced the camera, 900 cm of it mostly off the screen, and only its round glow was seen
        -- to move. Now it lies flat: the front half of the circle the slash hits in, fire left on the path.
        front("NE_Crescent", "The slash lying flat; its outer edge is the circle.", "gen_shape_crescent_thick", 2.17, 0, 90, 2, c(PURGE, 0.62, SEEN)),
        front("NE_Edge", "The bright edge, on the circle.", "gen_shape_crescent", 2 / 0.93, 0, 94, 3, c({ 1.8, 1.25, 0.55 }, 1.0, SEEN)),
        front("NE_Ghost", "Its afterimage behind.", "gen_shape_crescent_thick", 1.95, 0.35, 86, 1, c(PURGE, 0.55, "0.55 * " .. SEEN)),
        front("NE_Ghost2", "A fainter one further behind.", "gen_shape_crescent_thick", 1.7, 0.75, 82, 0, c(PURGE, 0.5, "0.3 * " .. SEEN)),
        L.sparks({ name = "NE_Wake", comment = "150 flames a second left burning on the path (0.57 s of flight).", rate = 150, loop = "Infinite", world = true, z = 45, radius = R * 0.85, speed = { 5, 20 }, up = 90, drag = 1.0,
          life = { 0.55, 0.9 }, size = { 48, 92 }, material = "gen_proc_ember_plume", color = c(PURGE, 0.62, L.FADE), camera = 20 }),
      },
    })
  end
end
