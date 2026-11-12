-- B18 小井姬's own effects (docs/character_pipeline/packages/koihime/v3.lua): a princess of the earth: an earth
-- assault, an echoing quake and the earth demon claw. Amber earth for the spikes and the quake, a dull red glow in the
-- cracks of the claw. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is
-- R * 100 / 78 hero centimetres. The assault's stun keeps the shared stun. All three cues repeat, so all are lean.
local function radius(units) return units * 100 / 78 end

return function(E)
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local EARTH = { 2.4, 1.5, 0.6 }
  local ROCK = { 1.5, 1.1, 0.8 }
  local EMBER = { 2.7, 0.8, 0.3 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b18w_spikes` (Q 地襲 at the point, the first shock and each spike tick; radius 265-385 + 50). Lean: a cracked
  -- floor, a ring to the edge and earth spikes jutting up across the area; 0.6 s.
  E.b18w_spikes = function(L)
    local fade = L.FADE
    local r = radius(345)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b18w_spikes",
      comment = "B18 Q earth assault: cracked floor, ring to the edge, earth spikes jutting up across the area, 0.6 s; lean.",
      props = { "Color Tint = (1.0, 0.6, 0.25, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Crack", comment = ("Crack %d cm."):format(math.floor(r * 1.4)), material = "gen_crack", life = 0.6, count = 1, dur = 0.8, face = "ground", spawn = { L.pos(0, 0, 3),
          "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(r * 1.4), L.S), L.color(c(EARTH, 0.7, fade)) } }),
        L.ground({ name = "NE_Wave", comment = "Ring 0.4 -> 1.0 x the edge.", material = "gen_shock", life = 0.3, from = edge * 0.4, to = edge, ease = "out", z = 5, color = c(EARTH, 0.7, fade) }),
        L.emitter({ name = "NE_Spikes", comment = "8 earth spikes jutting up across the area.", material = "gen_streak", life = 0.4, count = 8, dur = 0.8, camera = 15,
          spawn = { L.pos(0, 0, 50), disc(L, r * 0.85) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(36.0, 130.0) * saturate(6.0 * Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(ROCK, 1.0, fade)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b18e_spike` (W 迴響 pulse under a random enemy, radius 200). Lean: a small quake ring to the 200 edge and stones
  -- tossed up; 0.5 s.
  E.b18e_quake = function(L)
    local fade = L.FADE
    local edge = radius(200) * 2
    return L.system({
      name = "NS_gen_b18e_quake",
      comment = "B18 W echo pulse: small quake ring to the 200 edge, stones tossed up, 0.5 s; lean.",
      props = { "Color Tint = (1.0, 0.6, 0.25, 1.0)" },
      dur = 0.7,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        L.ground({ name = "NE_Wave", comment = "Ring 40 cm -> the edge.", material = "gen_shock", life = 0.3, from = 40, to = edge, ease = "out", z = 5, color = c(EARTH, 0.8, fade) }),
        L.sparks({ name = "NE_Stones", comment = "7 stones tossed up.", count = 7, z = 10, radius = 30, speed = { 60, 140 }, up = 320, drag = 1.0, life = { 0.3, 0.45 }, size = { 8, 20 },
          color = c(ROCK, 1.0, fade), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b18t_spikes` (T the earth demon claw strikes). Lean: three claw rakes from the floor with a red glow, dust; 0.5 s.
  E.b18t_claw = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b18t_claw",
      comment = "B18 T earth demon claw strike: claw crescent, red crack glow, stones, 0.5 s; lean.",
      props = { "Color Tint = (1.0, 0.45, 0.2, 1.0)" },
      dur = 0.7,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Rake", comment = "Claw crescent 170 cm.", material = "gen_crescent", life = 0.2, z = 80, camera = 40, from = 140, to = 180, spin = true, color = c(EARTH, 1.1, fade) }),
        L.ground({ name = "NE_Glow", comment = "Red crack glow 150 cm.", material = "gen_crack", life = 0.4, from = 140, to = 160, z = 4, color = c(EMBER, 0.8, fade) }),
        L.sparks({ name = "NE_Stones", comment = "6 stones.", count = 6, z = 30, radius = 20, speed = { 100, 220 }, up = 200, drag = 1.5, life = { 0.25, 0.4 }, size = { 7, 18 },
          color = c(ROCK, 1.0, fade), camera = 30 }),
      },
    })
  end
end
