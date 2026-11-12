-- B20 山縣昌景's own effects (docs/character_pipeline/packages/yamagata_masakage/v3.lua): the red-armoured Takeda
-- vanguard as a mountain breaker: hurled rocks, a ground slam that drags the enemy in, a stubborn body and the red
-- charge that shakes the earth. Akazonae red with earth brown for the stone. Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The stuns and the slow keep
-- the shared looks. b20w_rock carries `to`, so it is drawn at him only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local RED = { 2.7, 0.5, 0.3 }
  local EARTH = { 2.2, 1.4, 0.6 }
  local ROCK = { 1.5, 1.1, 0.8 }
  local HEAL = { 0.9, 2.5, 1.2 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b20w_rock` (Q each rock hurled, at him). Lean: dust and pebbles where he tears it up; 0.4 s.
  E.b20w_throw = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b20w_throw",
      comment = "B20 Q rock hurled at him: dust and pebbles torn up, 0.4 s; lean.",
      props = { "Color Tint = (1.0, 0.6, 0.25, 1.0)" },
      dur = 0.6,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.sparks({ name = "NE_Dust", comment = "6 dust puffs.", count = 6, z = 20, radius = 30, speed = { 60, 140 }, up = 40, drag = 2.0, life = { 0.3, 0.45 }, size = { 25, 50 },
          material = "gen_smoke", color = c(EARTH, 0.5, fade), camera = 15 }),
        L.sparks({ name = "NE_Pebbles", comment = "6 pebbles tossed up.", count = 6, z = 20, radius = 20, speed = { 60, 120 }, up = 300, drag = 1.0, life = { 0.3, 0.45 }, size = { 6, 16 },
          color = c(ROCK, 1.0, fade), camera = 20 }),
      },
    })
  end

  -- `b20w_rock_land` (each rock lands, radius 400). The rock smashes in: a cracked floor, a ring to the 400 edge,
  -- rubble thrown out and a red flash; 0.6 s.
  E.b20w_land = function(L)
    local fade = L.FADE
    local r = radius(400)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b20w_land",
      comment = "B20 Q rock landing: cracked floor, ring to the 400 edge, rubble thrown out, red flash, 0.6 s.",
      props = { "Color Tint = (1.0, 0.6, 0.25, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Red flash 180 cm.", material = "gen_glow", life = 0.16, z = 60, camera = 40, from = 140, to = 190, color = c(RED, 0.6, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Crack 280 cm.", material = "gen_crack", life = 0.6, count = 1, dur = 0.8, face = "ground", spawn = { L.pos(0, 0, 3),
          "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 280.0 * %s };"):format(L.S), L.color(c(EARTH, 0.8, fade)) } }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.3, from = 80, to = edge, ease = "out", z = 5, color = c(EARTH, 0.8, fade) }),
        L.sparks({ name = "NE_Rubble", comment = "12 rubble chunks thrown out.", count = 12, z = 20, shape = "ring", radius = 40, speed = { 250, 450 }, up = 250, drag = 1.5, life = { 0.35, 0.5 },
          size = { 8, 22 }, color = c(ROCK, 1.0, fade), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b20e_burrow` and `b20e_thunderclap` (W ground slam round him, radius 600, dragging enemies in). The slam: a red
  -- flash and a ring rushing in from the 600 edge, dust drawn in to him; 0.7 s.
  E.b20e_slam = function(L)
    local fade = L.FADE
    local r = radius(600)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b20e_slam",
      comment = "B20 W ground slam: red flash, ring rushing in from the 600 edge, dust drawn in, 0.7 s.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Red flash 220 cm.", material = "gen_glow", life = 0.2, z = 80, camera = 40, from = 170, to = 230, color = c(RED, 0.7, fade) }),
        L.ground({ name = "NE_Pull", comment = "Ring the edge -> 100 cm.", material = "gen_shock", life = 0.4, from = edge, to = 100, ease = "in", z = 5, color = c(RED, 0.8, fade) }),
        L.sparks({ name = "NE_Dust", comment = "16 dust puffs drawn in.", count = 16, z = 20, shape = "ring", radius = r * 0.9, speed = { -700, -450 }, up = 20, drag = 0.5, life = { 0.4, 0.55 },
          size = { 20, 45 }, material = "gen_smoke", color = c(EARTH, 0.5, fade), camera = 15 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b20r_restore` (E passive restore whenever he casts). Very lean: a soft green glow and a few motes; 0.5 s.
  E.b20r_restore = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b20r_restore",
      comment = "B20 E stubborn body restore: soft green glow, motes, 0.5 s; very lean.",
      props = { "Color Tint = (0.3, 1.0, 0.4, 1.0)" },
      dur = 0.7,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 120 cm.", material = "gen_glow", life = 0.4, z = 100, camera = 30, from = 100, to = 130, color = c(HEAL, 0.4, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "5 motes rising.", count = 5, z = 30, shape = "ring", radius = 40, speed = { 10, 25 }, up = 180, drag = 1.0, life = { 0.35, 0.5 },
          size = { 5, 16 }, color = c(HEAL, 1.1, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b20t_epicenter` (R red charge: each ground pound round him, radius 600). Lean: a red-brown quake ring to the 600
  -- edge and stones jumping across the area; 0.5 s.
  E.b20t_quake = function(L)
    local fade = L.FADE
    local r = radius(600)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b20t_quake",
      comment = "B20 R red charge pound: red-brown quake ring to the 600 edge, stones jumping across the area, 0.5 s; lean.",
      props = { "Color Tint = (1.0, 0.4, 0.2, 1.0)" },
      dur = 0.7,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.35, from = 100, to = edge, ease = "out", z = 5, color = c(RED, 0.7, fade) }),
        L.emitter({ name = "NE_Stones", comment = "10 stones jumping across the area.", material = "gen_glow", life = 0.35, count = 10, dur = 0.7, camera = 15,
          spawn = { L.pos(0, 0, 10), disc(L, r * 0.85), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 280.0));" },
          update = { "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 18.0 * %s };"):format(L.S), L.color(c(EARTH, 1.0, fade)) } }),
      },
    })
  end
end
