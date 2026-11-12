-- B19 宇佐美定滿's own effects (docs/character_pipeline/packages/usami_sadamitsu/v3.lua): the Uesugi strategist of
-- water and ice: a leaping water dragon, an ice spear fence, the Echigo art that restores the whole army. Water blue
-- for the dragon, ice white-cyan for the fence, soft moon gold for the healing. Same units and rules as effects.lua
-- (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. b19w_bolt carries `to`,
-- so it is drawn at its source only; b19r_moonlight lands on every ally on the map at once, so it is very lean; the
-- cavalry charge's channel keeps its placeholder.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local WATER = { 0.5, 1.6, 2.8 }
  local ICE = { 1.6, 2.4, 2.9 }
  local MOON = { 2.6, 2.2, 1.1 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b19w_bolt` (Q 水龍攻 thrown, then leaping from each struck enemy). Lean: a water burst at the source, a splash
  -- ring and droplets; 0.5 s.
  E.b19w_water = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b19w_water",
      comment = "B19 Q water dragon at its source: water burst, splash ring, droplets, 0.5 s; lean.",
      props = { "Color Tint = (0.25, 0.65, 1.0, 1.0)" },
      dur = 0.7,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Water burst 140 cm.", material = "gen_swirl", life = 0.22, z = 110, camera = 40, from = 110, to = 160, spin = true, color = c(WATER, 0.9, fade) }),
        L.ground({ name = "NE_Splash", comment = "Splash ring 50 -> 200 cm.", material = "gen_shock", life = 0.28, from = 50, to = 200, ease = "out", z = 4, color = c(WATER, 0.8, fade) }),
        L.sparks({ name = "NE_Drops", comment = "10 droplets.", count = 10, z = 110, radius = 15, speed = { 150, 300 }, up = 150, drag = 1.5, life = { 0.25, 0.4 }, size = { 5, 16 },
          color = c(WATER, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b19e_spike_ring` (E 冰茅圍籬 at the point, radius 400 + 50, for the stun). The ice fence: a ring of ice spears
  -- rising round the 450 edge, a frost flash and a frost ring; held for the stun, about 1.5 s.
  E.b19e_fence = function(L)
    local fade = L.FADE
    local r = radius(450)
    local edge = r * 2
    local hold = "saturate(6.0 * Particles.NormalizedAge) * saturate(4.0 * (1.0 - Particles.NormalizedAge))"
    return L.system({
      name = "NS_gen_b19e_fence",
      comment = "B19 E ice spear fence: ice spears rising round the 450 edge, frost flash, frost ring, ~1.5 s.",
      props = { "Color Tint = (0.45, 0.8, 1.0, 1.0)" },
      dur = 1.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Frost flash 220 cm.", material = "gen_glow", life = 0.2, z = 80, camera = 40, from = 170, to = 230, color = c(ICE, 0.6, fade) }),
        L.ground({ name = "NE_Ring", comment = "Frost ring at the edge, held.", material = "gen_ring", life = 1.5, from = edge * 0.96, to = edge, z = 5, color = c(ICE, 0.8, "0.8 * " .. hold) }),
        L.emitter({ name = "NE_Spears", comment = "18 ice spears round the edge, held.", material = "gen_streak", life = 1.5, count = 18, dur = 1.8, camera = 15,
          spawn = { L.pos(0, 0, 60), ring(L, r * 0.96) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(34.0, 150.0) * saturate(8.0 * Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(ICE, 1.0, hold)) } }),
      },
    })
  end

  -- `b19e_frozen` (each enemy frozen by the fence). An ice shell round it and frost motes; loops, lean.
  E.b19e_frozen = function(L)
    return L.system({
      name = "NS_gen_b19e_frozen",
      comment = "B19 E frozen: ice shell round it, frost motes; loops, lean.",
      props = { "Color Tint = (0.45, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Ice shell 170 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 165, to = 175, color = c(ICE, 0.6, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Frost", comment = "4 frost motes a second.", rate = 4, loop = "Infinite", z = 40, shape = "ring", radius = 50, speed = { 5, 15 }, up = 90, drag = 1.0, life = { 0.5, 0.8 },
          size = { 5, 16 }, color = c(ICE, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b19r_moonlight` (R 越後流兵法 on every ally on the map). Very lean: a soft gold glow rising and a few motes;
  -- 0.6 s.
  E.b19r_restore = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b19r_restore",
      comment = "B19 R Echigo art: soft gold glow rising, motes, 0.6 s; very lean.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      dur = 0.8,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 130 cm.", material = "gen_glow", life = 0.5, z = 100, camera = 30, from = 110, to = 140, color = c(MOON, 0.5, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "6 motes rising.", count = 6, z = 30, shape = "ring", radius = 45, speed = { 10, 25 }, up = 200, drag = 1.0, life = { 0.4, 0.6 },
          size = { 5, 18 }, color = c(MOON, 1.2, fade), camera = 25 }),
      },
    })
  end
end
