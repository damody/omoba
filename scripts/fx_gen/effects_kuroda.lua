-- A19 黑田孝高's own effects (docs/character_pipeline/packages/kuroda_yoshitaka/v3.lua): the strategist of fire:
-- a sea of flame at a point, a chain fire bolt that spreads on impact, and three walls of fire that burn forward for
-- thirteen seconds. Fire orange and crimson with dark smoke. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The fire walls cue carries `to`, so its
-- spots are placed by velocity and linear drag (distance = speed / drag), never by written positions (inventory
-- batch 48 notes). His passive 火焰返響 has no cue of its own.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local FIRE = { 2.8, 1.1, 0.25 }
  local CRIMSON = { 2.6, 0.45, 0.2 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  -- Rising flame tongues: o name, comment, rate/count, loop, dur, z, shape, up, size {from, to}, life, color.
  local function flames(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_spirit_flare", life = o.life or { 0.4, 0.7 }, rate = o.rate, count = o.count, loop = o.loop, dur = o.dur, at = o.at,
      camera = 20, spawn = { L.pos(0, 0, o.z or 20), o.shape, ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 150)) },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.size[1]), L.num(o.size[2]), L.S),
        L.color(o.color or ("lerp(" .. c(FIRE, 1.0, PULSE) .. ", " .. c(CRIMSON, 0.8, PULSE) .. ", Particles.NormalizedAge)")) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a19w_fire_field` (Q 鬼謀．火攻 at the point, radius 450: two blasts a second apart, then embers). The sea of fire:
  -- a blast flash and fire ring to the real 450 edge at 0 and 1 s, flames across the area for 2.6 s, smoke, and the
  -- edge ring held.
  E.a19w_field = function(L)
    local fade = L.FADE
    local r = radius(450)
    local edge = r * 2
    local function blast(k, t)
      return {
        L.glow({ name = "NE_Flash" .. k, comment = "Blast " .. k .. " flash 300 cm.", material = "gen_glow", life = 0.18, at = t, z = 80, camera = 40, from = 220, to = 320, color = c(FIRE, 0.9, fade) }),
        L.ground({ name = "NE_Ring" .. k, comment = "Blast " .. k .. " fire ring 100 cm -> the edge.", material = "gen_shock", life = 0.3, at = t, from = 100, to = edge, ease = "out", z = 5 + k,
          color = c(FIRE, 0.9, fade) }),
      }
    end
    local b1, b2 = blast(1, 0), blast(2, 1.0)
    return L.system({
      name = "NS_gen_a19w_field",
      comment = "A19 Q sea of fire: two blasts with fire rings to the 450 edge, flames across the area for 2.6 s, smoke, edge ring, 3 s.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      dur = 3.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        b1[1], b1[2], b2[1], b2[2],
        flames(L, { name = "NE_Flames", comment = "30 flame tongues a second across the area for 2.6 s.", rate = 30, dur = 2.6, z = 15, shape = disc(L, r * 0.9), up = 120, size = { 150, 60 } }),
        L.emitter({ name = "NE_Smoke", comment = "5 dark smoke puffs a second.", material = "gen_proc_wind_mist", life = { 1.0, 1.4 }, rate = 5, dur = 2.6, camera = 10,
          spawn = { L.pos(0, 0, 60), disc(L, r * 0.7), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(140.0, 260.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.3, 0.27, 0.25, 0.4 * " .. PULSE .. ")") } }),
        L.ground({ name = "NE_Edge", comment = "Edge fire ring held 2.8 s.", material = "gen_ring", life = 2.8, from = edge * 0.97, to = edge, z = 8,
          color = c(FIRE, 0.8, "saturate(8.0 * " .. fade .. ") * saturate(8.0 * (1.0 - " .. fade .. ")) * 0.7") }),
      },
    })
  end

  -- `a19w_burn_glow` (餘火: an ember that bursts on the unit shortly after) and `a19e_burn_glow` (連環火: armor cut,
  -- slow and burn): small flames licking up at the feet and embers; loops, lean.
  E.a19_burn = function(L)
    return L.system({
      name = "NS_gen_a19_burn",
      comment = "A19 burn: small flames licking up at the feet, embers; loops, lean.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        flames(L, { name = "NE_Flames", comment = "10 flame tongues a second at the feet.", rate = 10, loop = "Infinite", z = 15, shape = ring(L, 35), up = 130, size = { 80, 35 } }),
        L.sparks({ name = "NE_Embers", comment = "5 embers a second.", rate = 5, loop = "Infinite", z = 60, radius = 35, speed = { 10, 30 }, up = 160, drag = 1.0, life = { 0.4, 0.6 },
          size = { 4, 18 }, color = c(FIRE, 1.4, L.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a19e_fire_bolt` (W 連環火 tracking bolt). A fireball with a flame core and a trail of embers and smoke left
  -- behind; loops while it flies.
  E.a19e_bolt = function(L)
    return L.system({
      name = "NS_gen_a19e_bolt",
      comment = "A19 W chain fire bolt: fireball with a flame core, ember and smoke trail left behind; loops.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Ball", comment = "Fire glow 110 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 30, from = 110, to = 110,
          color = c(FIRE, 1.1, "1.0") }),
        L.glow({ name = "NE_Core", comment = "Flame core 80 cm.", material = "gen_proc_spirit_flare", life = 0.08, rate = 25, loop = "Infinite", z = 90, camera = 35, from = 80, to = 80, spin = true,
          color = c(FIRE, 1.2, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "18 embers a second left behind.", rate = 18, loop = "Infinite", world = true, z = 90, radius = 25, speed = { 5, 20 }, up = 40, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 6, 36 }, color = c(FIRE, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a19t_fire_walls` (R 籠城之火: three walls of fire, straight ahead and 30 degrees to each side, from 100 in front
  -- of him to about 2900, for 13 s; the cue holds them). Each wall is five burning spots, each a flame emitter whose
  -- particles fly along +X turned by the wall's angle (the runtime turns the system toward `to`) at a constant velocity
  -- and settle there by linear drag; loops.
  E.a19t_walls = function(L)
    local DRAG = 12.0
    local STOP = ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(DRAG)
    local len = radius(2800)
    local spots = 5
    local spread = len / spots * 0.5
    local emitters = {}
    for line, deg in ipairs({ 0, 30, -30 }) do
      local a = math.rad(deg)
      for k = 1, spots do
        local d = (k - 0.5) / spots * len
        -- A constant velocity per spot: in game a velocity computed in hlsl (even from MaterialRandom) stayed at the
        -- cue's feet on this `to` cue, like written positions; only constant velocities moved (2026-11-12, b61).
        local go = ("AddVelocity(VelocityMode = Linear, Velocity = (%s, %s, 0.0));"):format(L.num(d * math.cos(a) * DRAG), L.num(d * math.sin(a) * DRAG))
        emitters[#emitters + 1] = L.emitter({ name = ("NE_FlameL%dS%d"):format(line, k), comment = ("Wall %d spot %d (%d cm out): 12 flame tongues a second over %d cm."):format(line, k, math.floor(d), math.floor(spread)),
          material = "gen_proc_spirit_flare", life = { 0.6, 0.9 }, rate = 12, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 25), ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(spread)), go },
          update = { STOP, SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(140.0, 60.0, Particles.NormalizedAge) * saturate(6.0 * Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("lerp(" .. c(FIRE, 0.9, "0.85 * " .. PULSE) .. ", " .. c(CRIMSON, 0.7, "0.85 * " .. PULSE) .. ", Particles.NormalizedAge)") } })
      end
    end
    return L.system({
      name = "NS_gen_a19t_walls",
      comment = "A19 R siege fire: three walls of fire (0 and +/-30 degrees) out to about 2900, five burning spots each placed by constant velocity; loops.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(-200.0, %s, -20.0, %s, %s, 400.0)"):format(-len * 0.6, len + 300, len * 0.6),
      emitters = emitters,
    })
  end
end
