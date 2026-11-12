-- B17 霧隱才藏's own effects (docs/character_pipeline/packages/kirigakure_saizo/v3.lua): the ninja of the mist: a
-- mist ward that bursts, a poison dart, a mist step and a vanishing ambush. Mist white-grey for the mist, poison green
-- for the dart, shadow violet for the ambush. Same units and rules as effects.lua (hero centimetres, User.Scale); a
-- radius of R game units is R * 100 / 78 hero centimetres. The dart's poison keeps the shared poison status, the
-- ward's stun the shared stun. b17t_vendetta_crit carries `to`, so it is drawn at him only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local MIST = { 1.9, 2.1, 2.3 }
  local POISON = { 0.9, 2.6, 0.5 }
  local SHADOW = { 1.3, 0.6, 2.4 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b17w_burst` (W ward triggers, stun radius 300). The mist bursts: a white flash, a mist ring to the 300 edge and
  -- mist puffs rolling out; 0.7 s.
  E.b17w_burst = function(L)
    local fade = L.FADE
    local edge = radius(300) * 2
    return L.system({
      name = "NS_gen_b17w_burst",
      comment = "B17 W mist ward burst: white flash, mist ring to the 300 edge, mist puffs rolling out, 0.7 s.",
      props = { "Color Tint = (0.85, 0.9, 1.0, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 280.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 160 cm.", material = "gen_glow", life = 0.18, z = 80, camera = 40, from = 120, to = 170, color = c(MIST, 0.6, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 60 cm -> the edge.", material = "gen_shock", life = 0.3, from = 60, to = edge, ease = "out", z = 5, color = c(MIST, 0.6, fade) }),
        L.sparks({ name = "NE_Mist", comment = "14 mist puffs rolling out.", count = 14, z = 30, shape = "ring", radius = 40, speed = { 250, 450 }, up = 30, drag = 2.5, life = { 0.4, 0.6 },
          size = { 30, 70 }, material = "gen_smoke", color = c(MIST, 0.45, fade), camera = 15 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b17e_dart` (E poison dart in flight). Lean: a green dart glint and a short poison trail; loops.
  E.b17e_dart = function(L)
    return L.system({
      name = "NS_gen_b17e_dart",
      comment = "B17 E poison dart in flight: green glint, short poison trail; loops, lean.",
      props = { "Color Tint = (0.3, 1.0, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Glint", comment = "Dart glint 50 cm.", material = "gen_star", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 50, to = 50, spin = true, color = c(POISON, 1.1, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "12 drops a second left behind.", rate = 12, loop = "Infinite", world = true, z = 110, radius = 8, speed = { 5, 15 }, up = -30, drag = 1.0,
          life = { 0.15, 0.25 }, size = { 5, 14 }, color = c(POISON, 1.1, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b17r_blink_out` (R mist step leaves). A puff of mist where he was; 0.5 s.
  E.b17r_out = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b17r_out",
      comment = "B17 R mist step out: mist puff, faint flash, 0.5 s.",
      props = { "Color Tint = (0.85, 0.9, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 110 cm.", material = "gen_glow", life = 0.14, z = 90, camera = 40, from = 90, to = 120, color = c(MIST, 0.5, fade) }),
        L.sparks({ name = "NE_Mist", comment = "9 mist puffs.", count = 9, z = 60, radius = 30, speed = { 60, 140 }, up = 50, drag = 2.0, life = { 0.4, 0.55 }, size = { 30, 60 },
          material = "gen_smoke", color = c(MIST, 0.5, fade), camera = 20 }),
      },
    })
  end

  -- `b17r_arrive` (R mist step lands, radius 300). A mist cut: a white cross cut, a ring to the 300 edge and mist
  -- thrown out; 0.6 s.
  E.b17r_arrive = function(L)
    local fade = L.FADE
    local edge = radius(300) * 2
    return L.system({
      name = "NS_gen_b17r_arrive",
      comment = "B17 R mist step arrival: white cross cut, ring to the 300 edge, mist thrown out, 0.6 s.",
      props = { "Color Tint = (0.85, 0.9, 1.0, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 280.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Mist cuts 220 cm.", material = "gen_mist_cuts", life = 0.22, z = 100, camera = 40, from = 190, to = 240, spin = true, color = c(MIST, 1.0, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 60 cm -> the edge.", material = "gen_shock", life = 0.3, from = 60, to = edge, ease = "out", z = 5, color = c(MIST, 0.6, fade) }),
        L.sparks({ name = "NE_Mist", comment = "10 mist puffs thrown out.", count = 10, z = 30, shape = "ring", radius = 40, speed = { 200, 380 }, up = 30, drag = 2.5, life = { 0.35, 0.5 },
          size = { 25, 55 }, material = "gen_smoke", color = c(MIST, 0.45, fade), camera = 15 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b17t_vendetta_start` (T vanishing, on him while invisible). Faint: violet mist trailing from him; loops, lean.
  E.b17t_vanish = function(L)
    return L.system({
      name = "NS_gen_b17t_vanish",
      comment = "B17 T vanishing: faint violet mist trailing from him; loops, lean.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.sparks({ name = "NE_Mist", comment = "6 mist wisps a second trailing.", rate = 6, loop = "Infinite", world = true, z = 60, radius = 35, speed = { 5, 15 }, up = 30, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 20, 45 }, material = "gen_smoke", color = c(SHADOW, 0.4, L.FADE), camera = 15 }),
      },
    })
  end

  -- `b17t_vendetta_crit` (the ambush strike out of invisibility). Drawn at him: a violet cross cut and a flash;
  -- 0.4 s.
  E.b17t_ambush = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b17t_ambush",
      comment = "B17 T ambush strike at him: violet cross cut, flash, shards, 0.4 s.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Cross cut 180 cm.", material = "gen_cut_cross", life = 0.18, z = 110, camera = 45, from = 150, to = 200, spin = true, color = c(SHADOW, 1.2, fade) }),
        L.glow({ name = "NE_Flash", comment = "Flash 120 cm.", material = "gen_glow", life = 0.15, z = 110, camera = 40, from = 100, to = 130, color = c(SHADOW, 0.7, fade) }),
        L.sparks({ name = "NE_Shards", comment = "8 shards.", count = 8, z = 110, radius = 10, speed = { 150, 300 }, up = 60, drag = 2.5, life = { 0.2, 0.35 }, size = { 5, 18 },
          color = c(SHADOW, 1.3, fade), camera = 40 }),
      },
    })
  end
end
