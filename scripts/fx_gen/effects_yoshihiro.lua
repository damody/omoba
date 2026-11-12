-- C03 島津義弘's own effects (docs/character_pipeline/packages/shimazu_yoshihiro/v3.lua): the demon Shimazu: an iron
-- body that grows, a thunder clap, thunder on his blows and the war hammer rolling forward. Iron orange-gold for the
-- body and the hammer, thunder violet-white for the clap and the blows. Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The clap's slow keeps the
-- shared slow. A `to` cue is drawn at its source.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local IRON = { 2.7, 1.5, 0.5 }
  local THUNDER = { 2.0, 1.8, 3.0 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c03w_iron_glow` (Q iron body on him, 6 s). An iron-orange shell and a ring at his feet; loops.
  E.c03w_iron = function(L)
    return L.system({
      name = "NS_gen_c03w_iron",
      comment = "C03 Q iron body: iron-orange shell, ring at his feet; loops.",
      props = { "Color Tint = (0.9, 0.5, 0.17, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Shell 210 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 110, camera = 30, from = 205, to = 215, color = c(IRON, 1.0, "0.9 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 140 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 135, to = 145, z = 4, color = c(IRON, 1.0, "0.8 * " .. PULSE) }),
      },
    })
  end

  -- `c03w_grow` (Q he grows). An iron-gold column, a ground ring and sparks; 0.8 s.
  E.c03w_grow = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c03w_grow",
      comment = "C03 Q iron body cast: iron-gold column, ring 80 -> 280 cm, sparks rising, 0.8 s.",
      props = { "Color Tint = (0.9, 0.5, 0.17, 1.0)" },
      dur = 1.0,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 500.0)",
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Column 140 x 420 cm.", material = "gen_streak", life = 0.4, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 210) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(140.0, 420.0) * %s };"):format(L.S), L.color(c(IRON, 0.8, fade)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 -> 280 cm.", material = "gen_shock", life = 0.35, from = 80, to = 280, ease = "out", z = 4, color = c(IRON, 0.9, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "12 sparks rising.", count = 12, z = 20, shape = "ring", radius = 60, speed = { 20, 60 }, up = 320, drag = 1.0, life = { 0.4, 0.6 },
          size = { 5, 16 }, color = c(IRON, 1.2, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c03e_thunder_clap` (W thunder clap at him, radius 400). A violet-white flash, a shock ring to the 400 edge, a
  -- ground crack and sparks; 0.7 s.
  E.c03e_clap = function(L)
    local fade = L.FADE
    local edge = radius(400) * 2
    return L.system({
      name = "NS_gen_c03e_clap",
      comment = "C03 W thunder clap: violet-white flash, ring to the 400 edge, crack, sparks, 0.7 s.",
      props = { "Color Tint = (0.67, 0.6, 1.0, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 200 cm.", material = "gen_glow", life = 0.2, z = 60, camera = 40, from = 150, to = 210, color = c(THUNDER, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.35, from = 100, to = edge, ease = "out", z = 5, color = c(THUNDER, 1.0, fade) }),
        L.ground({ name = "NE_Crack", comment = "Crack 280 cm.", material = "gen_crack", life = 0.6, from = 240, to = 290, z = 4, color = c(IRON, 0.8, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "14 sparks thrown out.", count = 14, z = 40, shape = "ring", radius = 40, speed = { 500, 800 }, up = 60, drag = 2.5, life = { 0.25, 0.4 },
          size = { 6, 20 }, color = c(THUNDER, 1.3, fade), camera = 30 }),
      },
    })
  end

  -- `c03r_thunder` (E thunder on a struck foe). Lean: a bolt, a flash and a small ring; 0.4 s.
  E.c03r_thunder = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c03r_thunder",
      comment = "C03 E thunder on a foe: bolt, flash, ring 40 -> 170 cm, 0.4 s; lean.",
      props = { "Color Tint = (0.67, 0.6, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 400.0)",
      emitters = {
        L.emitter({ name = "NE_Bolt", comment = "Bolt 60 x 300 cm.", material = "gen_bolt", life = 0.18, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 150) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(60.0, 300.0) * %s };"):format(L.S), L.color(c(THUNDER, 1.3, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 120 cm.", material = "gen_glow", life = 0.18, z = 90, camera = 40, from = 90, to = 130, color = c(THUNDER, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 40 -> 170 cm.", material = "gen_shock", life = 0.3, from = 40, to = 170, ease = "out", z = 4, color = c(THUNDER, 1.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c03t_hammer` (R the war hammer setting off, drawn at its start). A spinning iron-gold hammer glow and dust; 1 s.
  E.c03t_hammer = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c03t_hammer",
      comment = "C03 R war hammer sets off: spinning iron-gold crescent, glow, dust thrown up, 1 s.",
      props = { "Color Tint = (0.9, 0.5, 0.17, 1.0)" },
      dur = 1.2,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Hammer", comment = "Hammer crescent 180 cm, spinning.", material = "gen_crescent", life = 0.1, rate = 20, dur = 1.0, z = 100, camera = 35, from = 180, to = 180, spin = true,
          color = c(IRON, 1.0, "1.0") }),
        L.glow({ name = "NE_Glow", comment = "Glow 220 cm.", material = "gen_glow", life = 1.0, z = 100, camera = 30, from = 220, to = 200, color = c(IRON, 0.5, fade) }),
        L.sparks({ name = "NE_Dust", comment = "12 dust puffs.", count = 12, z = 20, shape = "ring", radius = 60, speed = { 150, 300 }, up = 80, drag = 2.0, life = { 0.4, 0.6 },
          size = { 20, 45 }, material = "gen_smoke", color = c(IRON, 0.6, fade), camera = 20 }),
      },
    })
  end

  -- `c03t_hammer_hit` (each strike of the hammer, radius 500). An iron shock ring to the 500 edge, a crack and a
  -- flash; 0.7 s.
  E.c03t_hit = function(L)
    local fade = L.FADE
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_c03t_hit",
      comment = "C03 R hammer strike: iron flash, ring to the 500 edge, crack, 0.7 s.",
      props = { "Color Tint = (0.9, 0.5, 0.17, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 220 cm.", material = "gen_glow", life = 0.2, z = 60, camera = 40, from = 170, to = 230, color = c(IRON, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.4, from = 100, to = edge, ease = "out", z = 5, color = c(IRON, 1.0, fade) }),
        L.ground({ name = "NE_Crack", comment = "Crack 300 cm.", material = "gen_crack", life = 0.6, from = 260, to = 310, z = 4, color = c(IRON, 0.8, fade) }),
      },
    })
  end
end
