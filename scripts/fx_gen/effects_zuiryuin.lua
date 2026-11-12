-- A21 瑞龍院日秀's own effects (docs/character_pipeline/packages/zuiryuin_nisshu/v3.lua): the nun who steals mana,
-- presses energy out of a foe, raises a pearl disc that shoots and heals, and spreads false intelligence that sends
-- an enemy walking home. Pearl white and lotus pink, mana blue for the steal and press, a dusky violet for the false
-- intel. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78
-- hero centimetres. The disc's cast stun keeps the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local PEARL = { 2.5, 2.3, 2.4 }
  local LOTUS = { 2.6, 1.2, 1.7 }
  local MANA = { 0.6, 1.2, 2.8 }
  local DUSK = { 1.5, 0.7, 2.4 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a21d_mana_burn_number` (D 竊魔 at the target: mana taken). Mana drawn out: a blue flash, a ring snapping in and
  -- blue motes rising off it; 0.5 s.
  E.a21d_steal = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a21d_steal",
      comment = "A21 D mana steal: blue flash, ring snapping in, blue motes rising, 0.5 s.",
      props = { "Color Tint = (0.3, 0.55, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Blue flash 130 cm.", material = "gen_glow", life = 0.18, z = 110, camera = 40, from = 100, to = 140, color = c(MANA, 0.9, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 200 -> 70 cm.", material = "gen_ring", life = 0.3, from = 200, to = 70, ease = "out", z = 4, color = c(MANA, 1.0, fade) }),
        L.sparks({ name = "NE_Motes", comment = "10 blue motes rising.", count = 10, z = 60, shape = "ring", radius = 40, speed = { 5, 20 }, up = 260, drag = 1.0, life = { 0.4, 0.6 },
          size = { 6, 30 }, color = c(MANA, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a21w_attack_projectile` (Q 半刃擊 toggled on: her attacks bite mana). Half blade ready: a lotus-pink glow at her
  -- hands and pearl glints drifting off; loops, lean.
  E.a21w_half_blade = function(L)
    return L.system({
      name = "NS_gen_a21w_half_blade",
      comment = "A21 Q half blade on: lotus-pink glow at her hands, pearl glints drifting off; loops, lean.",
      props = { "Color Tint = (1.0, 0.5, 0.7, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Lotus glow 70 cm at hand height.", material = "gen_glow", life = 0.5, rate = 4, loop = "Infinite", z = 100, camera = 40, from = 60, to = 75,
          color = c(LOTUS, 0.8, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Glints", comment = "4 pearl glints a second.", rate = 4, loop = "Infinite", z = 100, radius = 30, speed = { 10, 30 }, up = 60, drag = 1.0, life = { 0.3, 0.5 },
          size = { 5, 20 }, material = "gen_star", color = c(PEARL, 1.1, L.FADE), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a21e_burst` (W 能量壓迫 on the target: its mana pressed out as damage to enemies within 350). The press: a blue
  -- ring crushing in on it, then a burst flash and a ring out to the real 350 edge, mana shards thrown out; 0.7 s.
  E.a21e_press = function(L)
    local fade = L.FADE
    local r = radius(350)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a21e_press",
      comment = "A21 W energy press: blue ring crushing in, burst flash, ring out to the 350 edge, mana shards, 0.7 s.",
      props = { "Color Tint = (0.3, 0.55, 1.0, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Crush", comment = "Ring 260 -> 60 cm in 0.15 s.", material = "gen_ring", life = 0.15, from = 260, to = 60, z = 4, color = c(MANA, 1.1, "1.0") }),
        L.glow({ name = "NE_Flash", comment = "Pearl-blue flash 200 cm.", material = "gen_glow", life = 0.18, at = 0.14, z = 100, camera = 40, from = 150, to = 220, color = c(MANA, 0.9, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.3, at = 0.14, from = 80, to = edge, ease = "out", z = 5, color = c(MANA, 0.9, fade) }),
        L.sparks({ name = "NE_Shards", comment = "14 mana shards thrown out.", count = 14, at = 0.14, z = 90, radius = 20, speed = { 300, 600 }, up = 80, drag = 2.5, life = { 0.2, 0.4 },
          size = { 6, 34 }, color = c(PEARL, 1.3, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a21r_pearl` (E 珍珠圓盤: each pearl the disc shoots). A pearl of light with a lotus halo and a short trail;
  -- loops while it flies, lean.
  E.a21r_pearl = function(L)
    return L.system({
      name = "NS_gen_a21r_pearl",
      comment = "A21 E pearl shot: pearl of light with a lotus halo, short trail left behind; loops, lean.",
      props = { "Color Tint = (1.0, 0.5, 0.7, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Pearl", comment = "Pearl 50 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 35, from = 50, to = 50, color = c(PEARL, 1.3, "1.0") }),
        L.glow({ name = "NE_Halo", comment = "Lotus halo 100 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 30, from = 100, to = 100, color = c(LOTUS, 0.6, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "12 glints a second left behind.", rate = 12, loop = "Infinite", world = true, z = 90, radius = 15, speed = { 5, 15 }, drag = 1.0,
          life = { 0.15, 0.25 }, size = { 5, 24 }, color = c(PEARL, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a21r_natures_attendants` (the disc's aura: allies within 500 regenerate). Soothed: lotus petals of light rising
  -- softly round the ally and a faint pink ring; loops, lean.
  E.a21r_regen = function(L)
    return L.system({
      name = "NS_gen_a21r_regen",
      comment = "A21 E disc regen: lotus glints rising round the ally, faint pink ring; loops, lean.",
      props = { "Color Tint = (1.0, 0.5, 0.7, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.sparks({ name = "NE_Petals", comment = "5 lotus glints a second rising.", rate = 5, loop = "Infinite", z = 20, shape = "ring", radius = 45, speed = { 5, 15 }, up = 120, drag = 1.0,
          life = { 0.6, 0.9 }, size = { 8, 28 }, material = "gen_star", color = c(LOTUS, 1.1, L.FADE), camera = 25 }),
        L.ground({ name = "NE_Ring", comment = "Pink ring 130 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 125, to = 135, z = 4, color = c(LOTUS, 0.7, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a21t_overhead` (R 偽情報 on the deceived enemy walking home). Deceived: a dusky violet swirl turning over its
  -- head and violet motes drifting down; loops.
  E.a21t_deceived = function(L)
    return L.system({
      name = "NS_gen_a21t_deceived",
      comment = "A21 R false intel: dusky violet swirl turning over its head, violet motes drifting down; loops.",
      props = { "Color Tint = (0.7, 0.4, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Violet swirl 100 cm over the head.", material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", camera = 30, spawn = { L.pos(0, 0, 230) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 360.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 100.0 * %s };"):format(L.S), L.color(c(DUSK, 0.9, "0.8 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "5 violet motes a second drifting down.", rate = 5, loop = "Infinite", z = 220, radius = 40, speed = { 5, 15 }, up = -100, drag = 0.5,
          life = { 0.6, 0.9 }, size = { 5, 22 }, color = c(DUSK, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- `a21t_sad_bone` (R cast at her). The rumour spread: a dusky violet smoke puff, a pearl flash and glints; 0.7 s.
  E.a21t_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a21t_cast",
      comment = "A21 R false intel cast: violet smoke puff, pearl flash, glints, 0.7 s.",
      props = { "Color Tint = (0.7, 0.4, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Pearl flash 150 cm.", material = "gen_glow", life = 0.15, z = 120, camera = 40, from = 110, to = 160, color = c(PEARL, 0.7, fade) }),
        L.emitter({ name = "NE_Smoke", comment = "6 violet smoke puffs.", material = "gen_smoke", life = { 0.6, 0.9 }, count = 6, dur = 1.0, camera = 10,
          spawn = { L.pos(0, 0, 100), ring(L, 40), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(60.0, 140.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(DUSK, 0.5, "0.5 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Glints", comment = "10 violet glints.", count = 10, z = 120, radius = 30, speed = { 80, 200 }, up = 80, drag = 2.0, life = { 0.3, 0.5 }, size = { 6, 26 },
          material = "gen_star", color = c(DUSK, 1.3, fade), camera = 30 }),
      },
    })
  end
end
