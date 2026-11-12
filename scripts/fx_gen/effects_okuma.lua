-- B26 大熊朝秀's own effects (docs/character_pipeline/packages/okuma_tomohide/v3.lua): a berserker who charges up a
-- burning wave, flies into a blood fury and becomes unstoppable. Charge orange-red for the wave, blood red for the
-- fury, ember gold for the unstoppable wings. Same units and rules as effects.lua (hero centimetres, User.Scale); a
-- radius of R game units is R * 100 / 78 hero centimetres. The wave's slow keeps the shared slow; the tick cues
-- repeat every second, so they are lean.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local FIRE = { 2.8, 0.9, 0.2 }
  local BLOOD = { 2.6, 0.2, 0.15 }
  local EMBER = { 2.8, 1.8, 0.5 }
  local HEAL = { 0.9, 2.5, 1.2 }
  local THUNDER = { 1.0, 1.3, 2.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function flames(L, col, rate, size)
    return L.emitter({ name = "NE_Flames", comment = ("%d flame tongues a second."):format(rate), material = "gen_flame", life = { 0.4, 0.6 }, rate = rate, loop = "Infinite", camera = 20,
      spawn = { L.pos(0, 0, 20), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(size), L.num(size * 0.4), L.S),
        L.color(c(col, 0.9, PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b26w_charge_fire` (Q charging, on him up to 12 s). Flames licking round him and a slow fire ring; loops.
  E.b26w_charge = function(L)
    return L.system({
      name = "NS_gen_b26w_charge",
      comment = "B26 Q charging wave: flames round him, fire ring at his feet; loops.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        flames(L, FIRE, 8, 85),
        L.ground({ name = "NE_Ring", comment = "Fire ring 140 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 135, to = 145, z = 4, color = c(FIRE, 0.7, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- `b26w_charge_pulse` (each charge tick round him, radius 500). Lean: a fire ring to the 500 edge; 0.4 s.
  E.b26w_pulse = function(L)
    local fade = L.FADE
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_b26w_pulse",
      comment = "B26 Q charge tick: fire ring to the 500 edge, 0.4 s; lean.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      dur = 0.6,
      bounds = ("box(%s, %s, -20.0, %s, %s, 60.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        L.ground({ name = "NE_Wave", comment = "Ring 120 cm -> the edge.", material = "gen_shock", life = 0.35, from = 120, to = edge, ease = "out", z = 5, color = c(FIRE, 0.6, fade) }),
      },
    })
  end

  -- `b26w_fire_explode` (each enemy burned by a tick). Lean: a small fire burst; 0.3 s.
  E.b26w_burn = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b26w_burn",
      comment = "B26 Q tick burn on an enemy: small fire burst, embers, 0.3 s; lean.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      dur = 0.5,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 220.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Burst 90 cm.", material = "gen_flame", life = 0.2, z = 90, camera = 40, from = 70, to = 100, spin = true, color = c(FIRE, 0.9, fade) }),
        L.sparks({ name = "NE_Embers", comment = "5 embers.", count = 5, z = 90, radius = 10, speed = { 100, 200 }, up = 80, drag = 2.5, life = { 0.18, 0.3 }, size = { 4, 14 },
          color = c(FIRE, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- `b26w_shockwave` (the charge released round him, radius 500). A fire blast: a flash, a ring to the 500 edge and
  -- flames thrown out; 0.7 s.
  E.b26w_release = function(L)
    local fade = L.FADE
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_b26w_release",
      comment = "B26 Q charge released: fire flash, ring to the 500 edge, flames thrown out, 0.7 s.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 220 cm.", material = "gen_glow", life = 0.2, z = 90, camera = 40, from = 170, to = 230, color = c(FIRE, 0.7, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.35, from = 100, to = edge, ease = "out", z = 5, color = c(FIRE, 0.9, fade) }),
        L.sparks({ name = "NE_Flames", comment = "16 flames thrown out.", count = 16, z = 60, shape = "ring", radius = 40, speed = { 500, 800 }, up = 60, drag = 2.5, life = { 0.3, 0.45 },
          size = { 20, 50 }, material = "gen_flame", color = c(FIRE, 0.9, fade), camera = 25 }),
      },
    })
  end

  -- `b26d_thunder_clap` (D release, or the charge's end). A blue thunder clap at him; 0.4 s.
  E.b26d_clap = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b26d_clap",
      comment = "B26 D thunder clap at him: blue flash, bolt, ring, 0.4 s.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 150 cm.", material = "gen_glow", life = 0.16, z = 100, camera = 40, from = 120, to = 160, color = c(THUNDER, 0.8, fade) }),
        L.glow({ name = "NE_Bolt", comment = "Bolt 160 cm.", material = "gen_bolt", life = 0.14, z = 110, camera = 45, from = 150, to = 170, spin = true, color = c(THUNDER, 1.2, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 220 cm.", material = "gen_shock", life = 0.3, from = 50, to = 220, ease = "out", z = 4, color = c(THUNDER, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b26e_model_scale_up` (W blood fury: he swells). A blood flash and a ring; 0.5 s.
  E.b26e_swell = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b26e_swell",
      comment = "B26 W blood fury cast: blood flash, ring, red shards, 0.5 s.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 180 cm.", material = "gen_glow", life = 0.2, z = 110, camera = 40, from = 140, to = 190, color = c(BLOOD, 0.7, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 240 cm.", material = "gen_shock", life = 0.3, from = 60, to = 240, ease = "out", z = 4, color = c(BLOOD, 0.8, fade) }),
        L.sparks({ name = "NE_Shards", comment = "10 shards.", count = 10, z = 110, radius = 20, speed = { 200, 380 }, up = 60, drag = 2.5, life = { 0.2, 0.35 }, size = { 5, 18 },
          color = c(BLOOD, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- `b26e_status_effect` (the blood fury on him, 18 s). Blood-red flames round him; loops.
  E.b26e_fury = function(L)
    return L.system({
      name = "NS_gen_b26e_fury",
      comment = "B26 W blood fury: blood-red flames round him; loops.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = { flames(L, BLOOD, 8, 80) },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b26r_restore` (E passive restore when hit). Very lean: a soft green glow; 0.4 s.
  E.b26r_restore = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b26r_restore",
      comment = "B26 E valor restore: soft green glow, motes, 0.4 s; very lean.",
      props = { "Color Tint = (0.3, 1.0, 0.4, 1.0)" },
      dur = 0.6,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 110 cm.", material = "gen_glow", life = 0.35, z = 100, camera = 30, from = 95, to = 120, color = c(HEAL, 0.4, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "4 motes.", count = 4, z = 30, shape = "ring", radius = 40, speed = { 10, 25 }, up = 160, drag = 1.0, life = { 0.3, 0.45 }, size = { 5, 14 },
          color = c(HEAL, 1.1, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b26t_burst` (R unstoppable cast). An ember-gold roar: flash, ring and embers thrown up; 0.6 s.
  E.b26t_burst = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b26t_burst",
      comment = "B26 R unstoppable cast: ember-gold flash, ring, embers thrown up, 0.6 s.",
      props = { "Color Tint = (1.0, 0.6, 0.15, 1.0)" },
      dur = 0.8,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 200 cm.", material = "gen_glow", life = 0.2, z = 110, camera = 40, from = 150, to = 210, color = c(EMBER, 0.7, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 280 cm.", material = "gen_shock", life = 0.3, from = 60, to = 280, ease = "out", z = 4, color = c(EMBER, 0.8, fade) }),
        L.sparks({ name = "NE_Embers", comment = "16 embers thrown up.", count = 16, z = 40, shape = "ring", radius = 50, speed = { 60, 160 }, up = 400, drag = 1.2, life = { 0.4, 0.6 },
          size = { 5, 20 }, color = c(EMBER, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- `b26t_wings` (the unstoppable buff, 11-19 s). Ember wings: two fans of ember flames rising behind his shoulders;
  -- loops, lean.
  local function wing(L, name, side)
    return L.emitter({ name = name, comment = "5 ember flames a second from one shoulder, fanning out.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 5, loop = "Infinite", camera = 25,
      spawn = { L.pos(0, 35 * side, 170), ("AddVelocity(VelocityMode = Linear, Velocity = (-40.0, %s, 120.0));"):format(L.num(160 * side)) },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(70.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(EMBER, 1.0, PULSE)) } })
  end
  E.b26t_wings = function(L)
    return L.system({
      name = "NS_gen_b26t_wings",
      comment = "B26 R unstoppable: ember flames rising from both shoulders like wings; loops, lean.",
      props = { "Color Tint = (1.0, 0.6, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 360.0)",
      emitters = {
        wing(L, "NE_WingL", 1), wing(L, "NE_WingR", -1),
      },
    })
  end
end
