-- A14 前田利家's own effects (docs/character_pipeline/packages/maeda_toshiie/v3.lua): 「槍の又左」, a spearman who
-- hurls foes away with his spear, strikes through them in a flash and rages wreathed in lightning. Vermilion and
-- gold for his spear, white-gold lightning for his fury. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. Cues with `to` (spear cast, divine strike)
-- are drawn at their own position only. a14w_move_slow keeps the shared slow, a14t_title the shared pop.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local VERM = { 2.8, 0.9, 0.35 }
  local GOLD = { 2.6, 1.9, 0.6 }
  local BOLT = { 2.4, 2.2, 1.4 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a14w_spear_cast` (Q 衝擊槍 at him, toward the target). The thrust: a vermilion flash at his spear height, a gold
  -- star and sparks; 0.4 s.
  E.a14w_thrust = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a14w_thrust",
      comment = "A14 Q spear thrust: vermilion flash, gold star, sparks, short ring, 0.4 s.",
      props = { "Color Tint = (1.0, 0.45, 0.2, 1.0)" },
      dur = 0.6,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Vermilion flash 170 cm.", material = "gen_glow", life = 0.15, z = 110, camera = 40, from = 120, to = 180, color = c(VERM, 0.8, fade) }),
        L.glow({ name = "NE_Star", comment = "Gold star 130 cm.", material = "gen_star", life = 0.15, z = 110, camera = 45, from = 90, to = 140, spin = true, color = c(GOLD, 1.1, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 110, radius = 15, speed = { 250, 500 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 30 },
          color = c(GOLD, 1.4, fade), camera = 40 }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 180 cm.", material = "gen_shock", life = 0.2, from = 60, to = 180, ease = "out", z = 4, color = c(VERM, 0.6, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a14w_impact` (the target lands from the knockback: radius 350). The crash: a vermilion floor crack, a dust ring
  -- out to the real 350 edge, the edge held and debris; 0.7 s.
  E.a14w_impact = function(L)
    local fade = L.FADE
    local r = radius(350)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a14w_impact",
      comment = "A14 Q crash landing: vermilion crack, ring out to the 350 edge, edge held, debris, flash, 0.7 s.",
      props = { "Color Tint = (1.0, 0.45, 0.2, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 200 cm.", material = "gen_glow", life = 0.15, z = 80, camera = 40, from = 150, to = 220, color = c(GOLD, 0.8, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Vermilion crack 0.6 of the edge.", material = "gen_crack", life = 0.6, count = 1, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 0.6), L.S), L.color(c(VERM, 0.6, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.3, from = 100, to = edge, ease = "out", z = 6, color = c(VERM, 0.8, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held.", material = "gen_ring", life = 0.45, at = 0.2, from = edge * 0.96, to = edge, z = 7,
          color = c(VERM, 0.9, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.sparks({ name = "NE_Debris", comment = "16 debris streaks.", count = 16, z = 20, shape = "ring", radius = 50, speed = { 300, 650 }, up = 250, drag = 2.5, life = { 0.3, 0.5 },
          size = { 8, 45 }, color = L.rgb(1.3, 1.0, 0.7, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a14e_hit` (W 神現一擊 strikes the target and stuns it; drawn at the target). A divine cut: a gold cross flash, a
  -- star and sparks; 0.4 s.
  E.a14e_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a14e_hit",
      comment = "A14 W divine strike hit: gold cross cut, white star, sparks, 0.4 s.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Gold cross cut 180 cm.", material = "gen_cut_cross", life = 0.2, z = 100, camera = 40, from = 140, to = 200, color = c(GOLD, 1.1, fade) }),
        L.glow({ name = "NE_Star", comment = "White star 120 cm.", material = "gen_star", life = 0.15, z = 100, camera = 45, from = 80, to = 130, spin = true, color = c(BOLT, 1.1, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "12 sparks.", count = 12, z = 100, radius = 15, speed = { 300, 600 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 30 },
          color = c(GOLD, 1.5, fade), camera = 40 }),
      },
    })
  end

  -- `a14e_blink_sparkles` (he vanishes) and `a14e_arrive` (he appears past the target): a vermilion-gold flash, a
  -- ring (closing when he leaves, opening when he arrives) and sparkles.
  local function blink(L, name, comment, leaving)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (1.0, 0.6, 0.25, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 170 cm.", material = "gen_glow", life = 0.15, z = 100, camera = 40, from = 130, to = 180, color = c(GOLD, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = leaving and "Ring 200 -> 60 cm." or "Ring 60 -> 220 cm.", material = "gen_shock", life = 0.3, from = leaving and 200 or 60,
          to = leaving and 60 or 220, ease = "out", z = 4, color = c(VERM, 0.8, fade) }),
        L.sparks({ name = "NE_Sparkle", comment = "12 gold sparkles.", count = 12, z = 100, radius = leaving and 60 or 20, speed = leaving and { 20, 60 } or { 150, 350 }, up = 120,
          drag = 2.0, life = { 0.25, 0.45 }, size = { 6, 28 }, material = "gen_star", color = c(GOLD, 1.4, fade), camera = 30 }),
      },
    })
  end
  E.a14e_vanish = function(L) return blink(L, "NS_gen_a14e_vanish", "A14 W divine strike leaves: gold flash, ring closing, sparkles, 0.4 s.", true) end
  E.a14e_arrive = function(L) return blink(L, "NS_gen_a14e_arrive", "A14 W divine strike arrives: gold flash, ring opening, sparkles out, 0.4 s.", false) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a14r_stack_hit` (E 疊擊槍術: every attack he lands). Very lean: a small vermilion spark burst; 0.25 s.
  E.a14r_stack = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a14r_stack",
      comment = "A14 E stacked spear hit: small vermilion flash and sparks, 0.25 s; very lean.",
      props = { "Color Tint = (1.0, 0.45, 0.2, 1.0)" },
      dur = 0.4,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 220.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Vermilion flash 90 cm.", material = "gen_glow", life = 0.1, z = 100, camera = 40, from = 70, to = 100, color = c(VERM, 0.8, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "5 sparks.", count = 5, z = 100, radius = 10, speed = { 200, 400 }, drag = 3.0, life = { 0.1, 0.2 }, size = { 4, 22 },
          color = c(GOLD, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a14t_vo` (R 狂怒．槍之又左 cast). Lightning strikes him: a white-gold bolt column, a flash, a ring and sparks; 0.8 s.
  E.a14t_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a14t_cast",
      comment = "A14 R fury cast: lightning column on him, white-gold flash, vermilion ring, sparks, 0.8 s.",
      props = { "Color Tint = (1.0, 0.85, 0.5, 1.0)" },
      dur = 1.0,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 600.0)",
      emitters = {
        L.emitter({ name = "NE_Bolt", comment = "Lightning column 160 x 520 cm, 12 flickers a second for 0.5 s.", material = "gen_bolt", life = 0.08, rate = 12, dur = 0.5, camera = 20, face = "axis",
          spawn = { L.pos(0, 0, 260), "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 20.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(160.0, 520.0) * %s };"):format(L.S), L.color(c(BOLT, 1.2, "1.0")) } }),
        L.glow({ name = "NE_Flash", comment = "White-gold flash 260 cm.", material = "gen_glow", life = 0.2, z = 120, camera = 40, from = 200, to = 280, color = c(BOLT, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Vermilion ring 80 -> 400 cm.", material = "gen_shock", life = 0.35, from = 80, to = 400, ease = "out", z = 5, color = c(VERM, 0.8, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "18 sparks.", count = 18, z = 60, shape = "ring", radius = 40, speed = { 300, 650 }, up = 200, drag = 2.5, life = { 0.2, 0.4 },
          size = { 6, 40 }, color = c(BOLT, 1.4, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a14t_lightning` (狂怒 status: evasion, fixed speed, lightning each second). Wreathed in lightning: short bolts
  -- flickering round him, a vermilion haze at his feet and sparks; loops.
  E.a14t_fury = function(L)
    return L.system({
      name = "NS_gen_a14t_fury",
      comment = "A14 R fury: short lightning bolts flickering round him, vermilion haze at his feet, sparks; loops.",
      props = { "Color Tint = (1.0, 0.85, 0.5, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Bolts", comment = "14 short bolts a second round him.", material = "gen_bolt", life = 0.12, rate = 14, loop = "Infinite", camera = 25, face = "axis",
          spawn = { L.pos(0, 0, 100), "ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = 50.0);",
            "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 60.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 170.0) * %s };"):format(L.S), L.color(c(BOLT, 1.2, "1.0")) } }),
        L.ground({ name = "NE_Haze", comment = "Vermilion haze 170 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", from = 165, to = 175, z = 3,
          color = c(VERM, 0.6, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Sparks", comment = "8 sparks a second.", rate = 8, loop = "Infinite", z = 100, radius = 50, speed = { 100, 250 }, up = 60, drag = 3.0, life = { 0.12, 0.25 },
          size = { 5, 26 }, color = c(BOLT, 1.4, L.FADE), camera = 30 }),
      },
    })
  end
end
