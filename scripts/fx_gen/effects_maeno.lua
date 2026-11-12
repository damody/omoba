-- A36 前野長康's own effects (docs/character_pipeline/packages/maeno_nagayasu/v3.lua): a shadow of the Hashiba
-- vanguard: a shadow step into stealth, hidden spike traps, a bitter brew that keeps him standing and killing blows.
-- Shadow grey-green for the stealth, earth and iron for the spikes, blood red for the brew and the blows. Same units
-- and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
-- The spikes' slow and the blow's stun keep the shared looks; the hidden mine itself shows nothing.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local SHADOW = { 0.7, 1.4, 1.0 }
  local IRON = { 1.6, 1.3, 1.0 }
  local BLOOD = { 2.6, 0.25, 0.25 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a36w_windwalk` (Q 潛影術: he fades into stealth). A shadow step: dark smoke puffs swallowing him, grey-green wind
  -- wisps whipped round and a faint ring; 0.7 s.
  E.a36w_fade = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a36w_fade",
      comment = "A36 Q shadow step: dark smoke puffs swallowing him, grey-green wind wisps, faint ring, 0.7 s.",
      props = { "Color Tint = (0.55, 1.0, 0.75, 1.0)" },
      dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Smoke", comment = "8 dark smoke puffs.", material = "gen_smoke", life = { 0.5, 0.8 }, count = 8, dur = 1.0, camera = 20,
          spawn = { L.pos(0, 0, 80), "ShapeLocation(ShapePrimitive = Sphere, SphereRadius = 50.0, ApplyToParticlePosition = Apply);", SPIN,
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 50.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 200.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.rgb(0.3, 0.35, 0.32, "0.8 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Wind", comment = "12 wind wisps whipped round.", count = 12, z = 90, shape = "ring", radius = 70, speed = { 150, 300 }, up = 60, drag = 2.0, life = { 0.3, 0.5 },
          size = { 6, 30 }, color = c(SHADOW, 1.1, fade), camera = 30 }),
        L.ground({ name = "NE_Ring", comment = "Faint ring 60 -> 200 cm.", material = "gen_shock", life = 0.3, from = 60, to = 200, ease = "out", z = 4, color = c(SHADOW, 0.6, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a36e_explosion` (W 地刺陷阱: a mine bursts, radius 500). Iron spikes and earth erupt: a crack, a ring to the 500
  -- edge, spikes thrust up across the area and dust; 0.7 s.
  E.a36e_spikes = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a36e_spikes",
      comment = "A36 W spike trap burst: crack, ring to the 500 edge, iron spikes thrust up across the area, dust, 0.7 s.",
      props = { "Color Tint = (1.0, 0.85, 0.6, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Crack", comment = "Crack 300 cm.", material = "gen_crack", life = 0.6, count = 1, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 300.0 * %s };"):format(L.S), L.color(c(IRON, 0.6, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Wave", comment = "Ring 120 cm -> the edge.", material = "gen_shock", life = 0.35, from = 120, to = edge, ease = "out", z = 5, color = c(IRON, 0.7, fade) }),
        L.emitter({ name = "NE_Spikes", comment = "18 iron spikes thrust up across the area.", material = "gen_streak", life = { 0.35, 0.5 }, count = 18, dur = 1.0, camera = 15,
          spawn = { L.pos(0, 0, 40), disc(L, r * 0.8) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(0.3, 1.0) * 150.0 * saturate(5.0 * Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(IRON, 1.1, "saturate(3.0 * (1.0 - Particles.NormalizedAge))")) } }),
        L.sparks({ name = "NE_Dust", comment = "14 dust streaks.", count = 14, z = 15, shape = "ring", radius = 60, speed = { 300, 550 }, up = 150, drag = 2.5, life = { 0.3, 0.5 },
          size = { 10, 40 }, color = L.rgb(1.2, 1.05, 0.85, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a36r_armlet_glow` (E 苦楚秘釀: faster attacks, and he cannot fall below a share of his life). A bitter brew:
  -- blood-red veins of glow on him, red bubbles rising and a faint red ring; loops.
  E.a36r_brew = function(L)
    return L.system({
      name = "NS_gen_a36r_brew",
      comment = "A36 E bitter brew: blood-red body glow, red bubbles rising, faint red ring; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Red glow 130 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 120, to = 140, color = c(BLOOD, 0.45, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Bubbles", comment = "6 red bubbles a second.", rate = 6, loop = "Infinite", z = 40, radius = 40, speed = { 5, 15 }, up = 140, drag = 1.0, life = { 0.5, 0.8 },
          size = { 8, 20 }, material = "gen_ring", color = c(BLOOD, 1.1, L.FADE), camera = 25 }),
        L.ground({ name = "NE_Ring", comment = "Red ring 130 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 125, to = 135, z = 4, color = c(BLOOD, 0.7, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- `a36t_blood_impact` (R 奪命攻擊: the killing blow lands, stun). A blood-red cut: a cross slash, a flash and blood
  -- droplets; 0.45 s.
  E.a36t_blow = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a36t_blow",
      comment = "A36 R killing blow: blood-red cross slash, flash, droplets, 0.45 s.",
      props = { "Color Tint = (1.0, 0.15, 0.15, 1.0)" },
      dur = 0.7,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Red flash 140 cm.", material = "gen_glow", life = 0.15, z = 100, camera = 40, from = 110, to = 150, color = c(BLOOD, 0.8, fade) }),
        L.glow({ name = "NE_Cut", comment = "Cross slash 200 cm.", material = "gen_cut_cross", life = 0.22, z = 100, camera = 45, from = 170, to = 210, spin = true, color = c(BLOOD, 1.2, fade) }),
        L.sparks({ name = "NE_Drops", comment = "12 blood droplets.", count = 12, z = 100, radius = 15, speed = { 200, 450 }, up = 120, drag = 2.5, life = { 0.2, 0.4 }, size = { 6, 26 },
          color = c(BLOOD, 1.3, fade), camera = 40 }),
      },
    })
  end
end
