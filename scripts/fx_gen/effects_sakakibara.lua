-- A08 榊原康政's own effects (docs/character_pipeline/packages/sakakibara_yasumasa/v3.lua): 德川四天王, a heavy
-- hitter who roars his enemies into a stun and stands as an unbreakable general. Steel blue and silver white for his
-- blows and his guard, warm white for the roar, a little green for its healing. Same units and rules as effects.lua
-- (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. His statuses have no
-- look of their own, so the casts carry it.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local STEEL = { 1.2, 1.8, 2.8 }
  local SILVER = { 2.3, 2.4, 2.6 }
  local ROAR = { 2.6, 2.2, 1.4 }
  local HEAL = { 0.8, 2.6, 0.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a08w_impact_sound` (Q 碎顱打擊 lands on the target). A skull-crushing blow: a steel-white impact star, a crack
  -- in the floor under him, sparks and a short shock ring; 0.5 s.
  E.a08w_crush = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a08w_crush",
      comment = "A08 Q skull-crushing blow: steel-white impact star, floor crack, sparks, shock ring, 0.5 s.",
      props = { "Color Tint = (0.6, 0.8, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Impact star 180 cm.", material = "gen_star", life = 0.16, z = 120, camera = 40, from = 130, to = 200, spin = true, color = c(SILVER, 1.0, fade) }),
        L.glow({ name = "NE_Flash", comment = "Steel flash 160 cm.", material = "gen_glow", life = 0.12, z = 110, camera = 40, from = 120, to = 170, color = c(STEEL, 0.8, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Floor crack 170 cm.", material = "gen_crack", life = 0.5, count = 1, dur = 0.8, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 170.0 * %s };"):format(L.S), L.color(c(STEEL, 0.8, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.sparks({ name = "NE_Sparks", comment = "14 sparks.", count = 14, z = 110, radius = 15, speed = { 300, 650 }, up = 150, drag = 3.0, life = { 0.15, 0.3 }, size = { 5, 36 },
          color = c(SILVER, 1.5, fade), camera = 40 }),
        L.ground({ name = "NE_Ring", comment = "Shock ring 60 -> 200 cm.", material = "gen_shock", life = 0.25, from = 60, to = 200, ease = "out", z = 5, color = c(STEEL, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a08e_roar` (W 檄文怒嗥: he heals and stuns enemies within 550). The roar: three warm-white sound rings rolling out
  -- to the real 550 edge one after another, the edge held, dust kicked up and green healing glints rising off him;
  -- 1.1 s.
  E.a08e_roar = function(L)
    local fade = L.FADE
    local r = radius(550)
    local edge = r * 2
    local waves = {}
    for k = 1, 3 do
      waves[k] = L.ground({ name = "NE_Wave" .. k, comment = "Sound ring " .. k .. ": 120 cm -> the edge.", material = "gen_shock", life = 0.4, at = (k - 1) * 0.12, from = 120, to = edge,
        ease = "out", z = 4 + k, color = c(ROAR, 0.9 - 0.2 * (k - 1), fade) })
    end
    return L.system({
      name = "NS_gen_a08e_roar",
      comment = "A08 W roar: three sound rings to the 550 edge, edge ring, dust, green healing glints, 1.1 s.",
      props = { "Color Tint = (1.0, 0.9, 0.6, 1.0)" },
      dur = 1.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        waves[1], waves[2], waves[3],
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.5 s.", material = "gen_ring", life = 0.5, at = 0.3, from = edge * 0.95, to = edge, z = 8,
          color = c(ROAR, 1.0, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.glow({ name = "NE_Flash", comment = "Warm flash 220 cm on him.", material = "gen_glow", life = 0.15, z = 130, camera = 40, from = 170, to = 240, color = c(ROAR, 0.8, fade) }),
        L.sparks({ name = "NE_Dust", comment = "20 dust streaks kicked out.", count = 20, z = 15, shape = "ring", radius = 80, speed = { 400, 800 }, up = 80, drag = 2.5, life = { 0.3, 0.5 },
          size = { 10, 60 }, color = L.rgb(1.2, 1.1, 0.9, fade) }),
        L.sparks({ name = "NE_Heal", comment = "12 green healing glints rising off him.", count = 12, at = 0.1, z = 40, shape = "ring", radius = 45, speed = { 5, 20 }, up = 260,
          drag = 1.0, life = { 0.5, 0.8 }, size = { 8, 40 }, color = c(HEAL, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a08t_vo` (R 剛毅大將 cast, on him: the unbreakable general; the guard has no status look). Steel set: a silver
  -- sheen sweeping over his skinned body (sampled from the mesh), a steel ring bursting out and silver glints rising;
  -- 0.9 s.
  E.a08t_guard = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a08t_guard",
      comment = "A08 R unbreakable general: silver sheen over his skinned body, steel ring burst, silver glints, 0.9 s.",
      props = { "Color Tint = (0.6, 0.8, 1.0, 1.0)", L.BODY_MESH },
      dur = 1.1,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 340.0)",
      emitters = {
        L.emitter({ name = "NE_Sheen", comment = "40 silver glints a second over the body for 0.6 s.", material = "gen_star", life = { 0.15, 0.3 }, rate = 40, dur = 0.6, gpu = true,
          camera = 25, sort = 2, spawn = { L.ON_BODY, SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 30.0 * %s };"):format(L.S), L.color(c(SILVER, 1.1, PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Steel ring 80 -> 320 cm.", material = "gen_shock", life = 0.35, from = 80, to = 320, ease = "out", z = 4, color = c(STEEL, 0.9, fade) }),
        L.emitter({ name = "NE_Shields", comment = "6 steel shield glints rising round him.", material = "gen_shield", life = { 0.5, 0.7 }, count = 6, dur = 1.1, camera = 30,
          spawn = { L.pos(0, 0, 40), ring(L, 60), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 50.0 * %s };"):format(L.S), L.color(c(STEEL, 1.4, PULSE)) } }),
      },
    })
  end
end
