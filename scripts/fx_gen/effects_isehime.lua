-- B23 伊勢姬's own effects (docs/character_pipeline/packages/ise_hime/v3.lua): a shrine princess who calls the dead:
-- wandering ghosts, a gathering of spirit fire, spirit missiles and two channels of victory that heal and protect.
-- Ghost violet for the ghosts and the fire, spirit blue for the missiles, shrine jade-gold for the victory channels.
-- Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero
-- centimetres. The missiles' slow keeps the shared slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local GHOST = { 1.5, 0.8, 2.6 }
  local SPIRIT = { 0.9, 1.3, 2.9 }
  local JADE = { 0.8, 2.5, 1.5 }
  local GOLD = { 2.6, 2.1, 0.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b23d_ghost_blink` (a ghost rises or moves) and `b23d_ghost_death` (a ghost fades). A violet wisp puff and a
  -- faint ring; 0.5 s.
  E.b23d_ghost = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b23d_ghost",
      comment = "B23 D ghost rises / fades: violet wisp puff, faint ring, 0.5 s.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Glow 120 cm.", material = "gen_glow", life = 0.2, z = 90, camera = 40, from = 90, to = 130, color = c(GHOST, 0.6, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 40 -> 160 cm.", material = "gen_shock", life = 0.3, from = 40, to = 160, ease = "out", z = 4, color = c(GHOST, 0.6, fade) }),
        L.sparks({ name = "NE_Wisps", comment = "8 wisps rising.", count = 8, z = 30, shape = "ring", radius = 35, speed = { 20, 50 }, up = 200, drag = 1.0, life = { 0.35, 0.5 },
          size = { 12, 30 }, material = "gen_smoke", color = c(GHOST, 0.6, fade), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b23w_dark_rift` (W spirit fire gathered at the point, radius 450, 30 s). Violet ghost flames flickering over the
  -- area and a faint edge ring; loops for its duration, lean.
  E.b23w_fire = function(L)
    local r = radius(450)
    return L.system({
      name = "NS_gen_b23w_fire",
      comment = "B23 W spirit fire: violet ghost flames flickering over the area, faint edge ring; loops, lean.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.94, to = r * 2, z = 5, color = c(GHOST, 0.6, "0.5 * " .. PULSE) }),
        L.emitter({ name = "NE_Flames", comment = "8 ghost flames a second over the area.", material = "gen_flame", life = { 0.5, 0.7 }, rate = 8, loop = "Infinite", camera = 15,
          spawn = { L.pos(0, 0, 20), disc(L, r * 0.85), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(80.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(GHOST, 0.9, PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b23e_bolt` (E spirit missile in flight, one from her and one from each ghost). Lean: a blue spirit wisp and a
  -- short trail; loops.
  E.b23e_bolt = function(L)
    return L.system({
      name = "NS_gen_b23e_bolt",
      comment = "B23 E spirit missile in flight: blue wisp, short trail; loops, lean.",
      props = { "Color Tint = (0.4, 0.55, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Wisp 70 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 70, to = 70, color = c(SPIRIT, 0.9, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "12 wisps a second left behind.", rate = 12, loop = "Infinite", world = true, z = 110, radius = 10, speed = { 5, 15 }, drag = 1.0,
          life = { 0.2, 0.3 }, size = { 6, 20 }, material = "gen_smoke", color = c(SPIRIT, 0.7, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b23r_victory_aura` (R healing channel on her, radius 800, 4 s). A jade sigil turning under her, a faint ring to
  -- the 800 edge and green motes rising; loops while she channels.
  E.b23r_heal = function(L)
    local r = radius(800)
    return L.system({
      name = "NS_gen_b23r_heal",
      comment = "B23 R healing channel: jade sigil under her, faint ring to the 800 edge, green motes rising; loops.",
      props = { "Color Tint = (0.3, 1.0, 0.55, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Sigil", comment = "Sigil 260 cm.", material = "gen_sigil", life = 1.0, rate = 2, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 260.0 * %s };"):format(L.S), L.color(c(JADE, 0.7, "0.7 * " .. PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.95, to = r * 2, z = 5, color = c(JADE, 0.5, "0.5 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "8 motes a second rising.", rate = 8, loop = "Infinite", z = 20, shape = "ring", radius = 100, speed = { 5, 15 }, up = 160, drag = 1.0,
          life = { 0.6, 0.9 }, size = { 6, 20 }, color = c(JADE, 1.1, L.FADE), camera = 25 }),
      },
    })
  end

  -- `b23t_victory_anim` (T protection channel on her, radius 550-850). A gold sigil under her, a gold dome over her
  -- and a faint ring at the 700 edge; loops while she channels.
  E.b23t_ward = function(L)
    local r = radius(700)
    return L.system({
      name = "NS_gen_b23t_ward",
      comment = "B23 T protection channel: gold sigil under her, gold dome, faint ring at the 700 edge; loops.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Sigil", comment = "Sigil 300 cm.", material = "gen_sigil", life = 1.0, rate = 2, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 300.0 * %s };"):format(L.S), L.color(c(GOLD, 0.6, "0.7 * " .. PULSE)) } }),
        L.glow({ name = "NE_Dome", comment = "Dome 240 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 110, camera = 30, from = 235, to = 245, color = c(GOLD, 0.45, "0.6 * " .. PULSE) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.95, to = r * 2, z = 5, color = c(GOLD, 0.5, "0.5 * " .. PULSE) }),
      },
    })
  end
end
