-- C06 石川五右衛門's own effects (docs/character_pipeline/packages/ishikawa_goemon/v3.lua): the great thief: quick
-- hands, sleight of hand, a lavish strike, the plunder mark and the thief's gift. Thief gold for the coins, plunder
-- crimson for the mark. Same units and rules as effects.lua (hero centimetres, User.Scale). The lavish shield keeps
-- a07w5_shield and the stun keeps the shared stun.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local COIN = { 2.8, 2.2, 0.6 }
  local PLUNDER = { 2.7, 0.5, 0.4 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c06w` (Q quick hands on him, 20 s). Lean: gold glints at his hands; loops.
  E.c06w_hands = function(L)
    return L.system({
      name = "NS_gen_c06w_hands",
      comment = "C06 Q quick hands: gold glow at his hands, glints; loops, lean.",
      props = { "Color Tint = (1.0, 0.78, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 70 cm.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 100, camera = 40, from = 65, to = 75, color = c(COIN, 0.6, "0.8 * " .. PULSE) }),
        L.sparks({ name = "NE_Glints", comment = "4 glints a second.", rate = 4, loop = "Infinite", z = 100, radius = 25, speed = { 10, 30 }, up = 40, drag = 1.0, life = { 0.25, 0.4 },
          size = { 5, 14 }, material = "gen_star", color = c(COIN, 1.2, L.FADE), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c06e2_burst` (W sleight of hand on the target), `c06e_burst` (D the thief's gift at him) and `c06t_burst` (R the
  -- plunder on the target). A burst of gold coins and a flash; the plunder crimson-edged.
  local function coins(L, name, comment, edge_col, n)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (1.0, 0.78, 0.2, 1.0)" },
      dur = 0.8,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 220 cm.", material = "gen_glow", life = 0.25, z = 100, camera = 40, from = 160, to = 230, color = c(COIN, 1.1, fade) }),
        L.sparks({ name = "NE_Coins", comment = ("%d coins thrown up."):format(n), count = n, z = 100, radius = 15, speed = { 120, 260 }, up = 250, drag = 1.5, life = { 0.4, 0.6 },
          size = { 18, 30 }, material = "gen_star", color = c(COIN, 1.9, fade), camera = 40 }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 220 cm.", material = "gen_shock", life = 0.35, from = 50, to = 220, ease = "out", z = 4, color = c(edge_col, 1.0, fade) }),
      },
    })
  end
  E.c06e_steal = function(L) return coins(L, "NS_gen_c06e_steal", "C06 W sleight of hand: gold flash, 10 coins thrown up, gold ring, 0.6 s.", COIN, 10) end
  E.c06e_gift = function(L) return coins(L, "NS_gen_c06e_gift", "C06 D thief's gift: gold flash, 14 coins thrown up, gold ring, 0.6 s.", COIN, 14) end
  E.c06t_plunder = function(L) return coins(L, "NS_gen_c06t_plunder", "C06 R plunder: gold flash, 16 coins thrown up, crimson ring, 0.6 s.", PLUNDER, 16) end

  -- `c06t2` (R plunder mark on him, 30 s). A crimson-gold ring at his feet and coins circling; loops.
  E.c06t_mark = function(L)
    return L.system({
      name = "NS_gen_c06t_mark",
      comment = "C06 R plunder mark: crimson ring at his feet, 3 gold coins circling; loops.",
      props = { "Color Tint = (1.0, 0.78, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Ring 140 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 135, to = 145, z = 4, color = c(PLUNDER, 1.0, "0.8 * " .. PULSE) }),
        L.emitter({ name = "NE_Coins", comment = "3 coins orbiting 70 cm out.", material = "gen_star", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 25,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.0) * 70.0, sin(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.0) * 70.0, 110.0) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 32.0 * %s };"):format(L.S), L.color(c(COIN, 1.2, "1.0")) } }),
      },
    })
  end
end
