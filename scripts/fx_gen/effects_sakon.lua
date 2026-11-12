-- A35 島左近's own effects (docs/character_pipeline/packages/shima_sakon/v3.lua): 「治部的鬼左近」, Mitsunari's demon
-- general wreathed in raging flame: a flame raid dash, a sealing blaze and scorching fire pulsing round him. Raging
-- orange-red fire with a crimson base. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R
-- game units is R * 100 / 78 hero centimetres. The seal keeps the shared silence and the stuns the shared stun.
-- a35w_flame_path carries `to`, so its flames are placed by constant velocities along +X (see effects_kuroda.lua).
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local FIRE = { 2.8, 1.0, 0.25 }
  local CRIMSON = { 2.4, 0.3, 0.15 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function flames(L, name, comment, count, r, k)
    return L.emitter({ name = name, comment = comment, material = "gen_flame", life = { 0.4, 0.6 }, count = count, dur = 1.0, camera = 20,
      spawn = { L.pos(0, 0, 20), ring(L, r), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 180.0));" },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(150.0, 60.0, Particles.NormalizedAge) * %s };"):format(L.S),
        L.color("lerp(" .. c(FIRE, k, PULSE) .. ", " .. c(CRIMSON, k * 0.8, PULSE) .. ", Particles.NormalizedAge)") } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a35w_flame_path` (Q 焰襲: sent at the start toward the point as he dashes; up to 900). A burst of flame where he
  -- leaves and four flame spots thrown along the path by constant velocities, settling by drag; 0.9 s.
  E.a35w_path = function(L)
    local DRAG = 10.0
    local STOP = ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(DRAG)
    local len = radius(900)
    local emitters = {
      L.glow({ name = "NE_Flash", comment = "Fire flash 180 cm where he leaves.", material = "gen_glow", life = 0.18, z = 80, camera = 40, from = 140, to = 200, color = c(FIRE, 0.8, L.FADE) }),
    }
    for k = 1, 4 do
      local d = (k - 0.5) / 4 * len
      emitters[#emitters + 1] = L.emitter({ name = ("NE_Path%d"):format(k), comment = ("Spot %d (%d cm out): 5 flame tongues."):format(k, math.floor(d)), material = "gen_flame",
        life = { 0.6, 0.9 }, count = 5, dur = 1.0, camera = 20,
        spawn = { L.pos(0, 0, 25), ("AddVelocity(VelocityMode = Linear, Velocity = (%s, 0.0, 0.0));"):format(L.num(d * DRAG)) },
        update = { STOP, SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(150.0, 60.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color("lerp(" .. c(FIRE, 0.9, PULSE) .. ", " .. c(CRIMSON, 0.7, PULSE) .. ", Particles.NormalizedAge)") } })
    end
    return L.system({
      name = "NS_gen_a35w_path",
      comment = "A35 Q flame raid: fire flash where he leaves, four flame spots thrown along the 900 path by constant velocity, 0.9 s.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      dur = 1.1,
      bounds = ("box(-200.0, -300.0, -20.0, %s, 300.0, 320.0)"):format(len + 300),
      emitters = emitters,
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a35e_blast` (W 熾焰封魔 round him, radius 500). A sealing blaze: a fire flash, a ring to the 500 edge, a ring of
  -- flames and embers thrown out; 0.7 s.
  E.a35e_blaze = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a35e_blaze",
      comment = "A35 W sealing blaze: fire flash, ring to the 500 edge, ring of flames, embers thrown out, 0.7 s.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Fire flash 280 cm.", material = "gen_glow", life = 0.2, z = 100, camera = 40, from = 220, to = 300, color = c(FIRE, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 120 cm -> the edge.", material = "gen_shock", life = 0.35, from = 120, to = edge, ease = "out", z = 5, color = c(FIRE, 0.8, fade) }),
        flames(L, "NE_Flames", "16 flame tongues on a ring at half the radius.", 16, r * 0.5, 0.9),
        L.sparks({ name = "NE_Embers", comment = "16 embers thrown out.", count = 16, z = 80, shape = "ring", radius = 60, speed = { 400, 700 }, up = 120, drag = 2.0, life = { 0.3, 0.5 },
          size = { 6, 30 }, color = c(FIRE, 1.4, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a35t_blast` (R 焦灼之火: each of the five pulses round him, radius 500). Lean, it repeats: a crimson-fire ring to
  -- the 500 edge, flames on a ring round him and a floor glow; 0.8 s.
  E.a35t_pulse = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a35t_pulse",
      comment = "A35 R scorching fire pulse: crimson-fire ring to the 500 edge, ring of flames round him, floor glow, 0.8 s; lean.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Glow", comment = "Floor glow 400 cm.", material = "gen_glow", life = 0.6, from = 300, to = 420, z = 2, color = c(CRIMSON, 0.5, PULSE) }),
        L.ground({ name = "NE_Wave", comment = "Ring 150 cm -> the edge.", material = "gen_shock", life = 0.4, from = 150, to = edge, ease = "out", z = 5, color = c(CRIMSON, 0.9, fade) }),
        flames(L, "NE_Flames", "12 flame tongues on a ring round him.", 12, 90, 0.9),
      },
    })
  end
end
