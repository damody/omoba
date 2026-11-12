-- B03 齋藤朝信's own effects (docs/character_pipeline/packages/saito_tomonobu/v3.lua): 「越後の鍾馗」, the demon-queller
-- of Echigo: the Zhong Kui strike that splits the earth, the Echigo vajra that turns blows aside, heavy blows and the
-- judgment hammers. Vajra gold, Zhong Kui crimson and earth bronze. Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. Stuns keep the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local GOLD = { 2.7, 2.0, 0.6 }
  local CRIMSON = { 2.6, 0.35, 0.25 }
  local EARTH = { 1.6, 1.1, 0.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b03w_split_earth` (W 鍾馗一擊, near/mid/far, at the point; radius 400, stun). The earth splits: a gold flash, a
  -- crack, a ring to the 400 edge and rocks thrown up; 0.7 s.
  E.b03w_split = function(L)
    local fade = L.FADE
    local r = radius(400)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b03w_split",
      comment = "B03 W zhong kui strike: gold flash, crack, ring to the 400 edge, rocks thrown up, 0.7 s.",
      props = { "Color Tint = (1.0, 0.6, 0.25, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 240 cm.", material = "gen_glow", life = 0.18, z = 60, camera = 40, from = 180, to = 260, color = c(GOLD, 0.8, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Crack 360 cm.", material = "gen_crack", life = 0.6, count = 1, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 360.0 * %s };"):format(L.S), L.color(c(EARTH, 0.7, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Wave", comment = "Ring 120 cm -> the edge.", material = "gen_shock", life = 0.35, from = 120, to = edge, ease = "out", z = 5, color = c(GOLD, 0.8, fade) }),
        L.sparks({ name = "NE_Rocks", comment = "14 rocks thrown up.", count = 14, z = 20, shape = "ring", radius = 60, speed = { 120, 300 }, up = 450, drag = 1.5, life = { 0.4, 0.6 },
          size = { 10, 34 }, color = c(EARTH, 1.1, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b03e_vajra` (E 越後金剛: a blow negated; passive, often). Lean: a gold vajra flash round him and a ring; 0.4 s.
  E.b03e_vajra = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b03e_vajra",
      comment = "B03 E echigo vajra: gold shield flash round him, ring, 0.4 s; lean.",
      props = { "Color Tint = (1.0, 0.85, 0.3, 1.0)" },
      dur = 0.6,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shield", comment = "Gold shield 190 cm.", material = "gen_shield", life = 0.25, z = 100, camera = 30, from = 170, to = 200, color = c(GOLD, 0.9, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 180 cm.", material = "gen_shock", life = 0.25, from = 60, to = 180, ease = "out", z = 4, color = c(GOLD, 0.7, fade) }),
      },
    })
  end

  -- `b03r_blood` (R 沉重打擊: every attack that lands). Lean: a crimson impact burst and a few droplets; 0.3 s.
  E.b03r_blow = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b03r_blow",
      comment = "B03 R heavy blow: crimson impact burst, droplets, 0.3 s; lean.",
      props = { "Color Tint = (1.0, 0.15, 0.15, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Crimson burst 110 cm.", material = "gen_glow", life = 0.12, z = 100, camera = 40, from = 80, to = 120, color = c(CRIMSON, 0.9, fade) }),
        L.sparks({ name = "NE_Drops", comment = "7 droplets.", count = 7, z = 100, radius = 10, speed = { 150, 320 }, up = 100, drag = 3.0, life = { 0.15, 0.3 }, size = { 5, 22 },
          color = c(CRIMSON, 1.3, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b03t_glow` (T 鍾馗之審判 on him). Judgment: gold-crimson flames licking round him, a gold sigil at his feet and
  -- embers; loops.
  E.b03t_judgment = function(L)
    return L.system({
      name = "NS_gen_b03t_judgment",
      comment = "B03 T judgment: gold-crimson flames round him, gold sigil at his feet, embers; loops.",
      props = { "Color Tint = (1.0, 0.85, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "10 flame tongues a second round him.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 10, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 50), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(90.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("lerp(" .. c(GOLD, 0.9, PULSE) .. ", " .. c(CRIMSON, 0.8, PULSE) .. ", Particles.NormalizedAge)") } }),
        L.emitter({ name = "NE_Sigil", comment = "Gold sigil 190 cm.", material = "gen_sigil", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 45.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 190.0 * %s };"):format(L.S), L.color(c(GOLD, 0.7, "0.7 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "6 embers a second.", rate = 6, loop = "Infinite", z = 120, radius = 45, speed = { 20, 50 }, up = 150, drag = 1.0, life = { 0.3, 0.5 },
          size = { 5, 22 }, color = c(GOLD, 1.3, L.FADE), camera = 30 }),
      },
    })
  end

  -- `b03t_hammer` (each judgment hammer in flight). A spinning gold crescent over a gold glow and a spark trail; loops.
  E.b03t_hammer = function(L)
    return L.system({
      name = "NS_gen_b03t_hammer",
      comment = "B03 T judgment hammer in flight: spinning gold crescent, gold glow, spark trail; loops.",
      props = { "Color Tint = (1.0, 0.85, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Gold glow 100 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 30, from = 100, to = 100, color = c(GOLD, 0.9, "1.0") }),
        L.glow({ name = "NE_Spin", comment = "Spinning crescent 110 cm.", material = "gen_crescent", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 35, from = 110, to = 110, spin = true,
          color = c(GOLD, 1.2, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "12 sparks a second left behind.", rate = 12, loop = "Infinite", world = true, z = 100, radius = 20, speed = { 10, 30 }, drag = 1.0,
          life = { 0.15, 0.3 }, size = { 5, 26 }, color = c(GOLD, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b03t_hit_sound` (a hammer lands, stun). A gold-crimson burst: a flash, a ring and sparks; 0.5 s.
  E.b03t_impact = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b03t_impact",
      comment = "B03 T hammer impact: gold flash, crimson ring, sparks, 0.5 s.",
      props = { "Color Tint = (1.0, 0.6, 0.25, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 170 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 40, from = 130, to = 180, color = c(GOLD, 0.9, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 220 cm.", material = "gen_shock", life = 0.25, from = 50, to = 220, ease = "out", z = 4, color = c(CRIMSON, 0.8, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 90, radius = 15, speed = { 250, 500 }, up = 100, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 28 },
          color = c(GOLD, 1.4, fade), camera = 40 }),
      },
    })
  end
end
