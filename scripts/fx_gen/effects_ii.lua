-- A06 井伊直政's own effects (docs/character_pipeline/packages/ii_naomasa/v3.lua): 井伊の赤備え, the red devil:
-- red-oni strength, a red meteor, breath of fire and a fury of flame. Bright scarlet and flame orange, hotter and
-- more fiery than 兒島's crimson or 酒井's blood red. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. a06e_stunned_overhead keeps the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local SCARLET = { 2.8, 0.45, 0.12 }
  local FLAME = { 2.9, 1.2, 0.25 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a06w_red_greevil_glow` (Q 赤鬼之力: faster attacks and steps; casts stack). The red oni's strength: scarlet
  -- flames licking off his skinned body (sampled from the mesh) and embers rising; loops.
  E.a06w_oni = function(L)
    return L.system({
      name = "NS_gen_a06w_oni",
      comment = "A06 Q red oni strength: scarlet flames off his skinned body, embers rising; loops.",
      props = { "Color Tint = (1.0, 0.3, 0.08, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Fire", comment = "20 scarlet flames a second off his body.", material = "gen_flame", life = { 0.25, 0.4 }, rate = 20, loop = "Infinite", gpu = true,
          camera = 25, sort = 1, spawn = { L.ON_BODY, SPIN, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(36.0, 14.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(SCARLET, 1.1, "0.85 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "8 embers a second rising.", rate = 8, loop = "Infinite", shape = "ring", radius = 45, z = 40, speed = { 5, 20 }, up = 300, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 6, 26 }, color = c(FLAME, 1.5, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a06e_meteor` (W 赤流星: the red meteor flying at the target). A blazing scarlet head, a flame tail streaming
  -- behind and embers shed; loops while it flies.
  E.a06e_meteor = function(L)
    return L.system({
      name = "NS_gen_a06e_meteor",
      comment = "A06 W red meteor: blazing scarlet head, flame tail streaming behind, embers shed; loops.",
      props = { "Color Tint = (1.0, 0.35, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Blazing head 90 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 35, from = 90, to = 80,
          color = c(FLAME, 1.1, "1.0") }),
        L.glow({ name = "NE_Halo", comment = "Scarlet halo 170 cm.", material = "gen_glow", life = 0.08, rate = 20, loop = "Infinite", z = 100, camera = 25, from = 170, to = 150,
          color = c(SCARLET, 0.6, "0.8") }),
        L.emitter({ name = "NE_Tail", comment = "40 flames a second left behind as the tail.", material = "gen_flame", life = { 0.2, 0.35 }, rate = 40, loop = "Infinite", world = true,
          camera = 25, spawn = { L.pos(0, 0, 100), sphere(L, 20), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 20.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(SCARLET, 1.1, "0.9 * " .. L.FADE)) } }),
        L.sparks({ name = "NE_Embers", comment = "20 embers a second shed.", rate = 20, loop = "Infinite", world = true, z = 100, radius = 20, speed = { 20, 80 }, up = 60, drag = 1.0,
          life = { 0.25, 0.4 }, size = { 5, 24 }, color = c(FLAME, 1.5, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a06e_explosion` (the meteor strikes: enemies within 300 of the target stunned). The impact: a scarlet flash,
  -- a fire ring to the real 300 edge, the edge held, flames and embers thrown and a scorch; 0.9 s.
  E.a06e_impact = function(L)
    local fade = L.FADE
    local r = radius(300)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a06e_impact",
      comment = "A06 W meteor impact: scarlet flash, fire ring to the 300 edge, edge ring, flames, embers, scorch, 0.9 s.",
      props = { "Color Tint = (1.0, 0.35, 0.08, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 400.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Scarlet flash 280 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 40, from = 220, to = 300, color = c(FLAME, 0.9, fade) }),
        L.ground({ name = "NE_Scorch", comment = "Scorch 300 cm.", material = "shade", life = 0.9, from = 280, to = 320, z = 2, sort = -1,
          color = L.rgb(0.06, 0.01, 0.0, "0.6 * saturate(3.0 * " .. fade .. ")") }),
        L.ground({ name = "NE_Wave", comment = "Fire ring 100 cm -> the edge.", material = "gen_shock", life = 0.3, from = 100, to = edge, ease = "out", z = 5, color = c(FLAME, 0.9, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.5 s.", material = "gen_ring", life = 0.5, at = 0.1, from = edge * 0.95, to = edge, z = 6,
          color = c(SCARLET, 1.1, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.emitter({ name = "NE_Flames", comment = "14 flames thrown up.", material = "gen_flame", life = { 0.3, 0.45 }, count = 14, dur = 1.2,
          spawn = { L.pos(0, 0, 50), sphere(L, 40),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 200.0, Maximum = 450.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 250.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(80.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(SCARLET, 1.1, "0.9 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "20 embers.", count = 20, z = 60, radius = 30, speed = { 300, 700 }, up = 300, drag = 2.0, life = { 0.3, 0.55 }, size = { 6, 34 },
          color = c(FLAME, 1.5, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a06d_breathe_fire` (D 釋放怒焰: a cone of fire, 575 long, widening 135 -> 300). The breath rolling forward:
  -- a wall of flame across the start width, scarlet glow and embers; loops while it travels (it widens as the runtime
  -- carries it; the flames are drawn at the start width so they never overstate it).
  E.a06d_breath = function(L)
    local w = radius(135)
    return L.system({
      name = "NS_gen_a06d_breath",
      comment = "A06 D breath of fire: wall of flame the 135 start width, scarlet glow, embers; loops.",
      props = { "Color Tint = (1.0, 0.35, 0.08, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(-400.0, %s, -50.0, 400.0, %s, 360.0)"):format(-w - 200, w + 200),
      emitters = {
        L.emitter({ name = "NE_Wall", comment = "50 flames a second across the width.", material = "gen_flame", life = { 0.2, 0.35 }, rate = 50, loop = "Infinite", camera = 25,
          spawn = { L.pos(0, 0, 70), ("ShapeLocation(ShapePrimitive = Box/Plane, ApplyToParticlePosition = Apply, BoxSize = (80.0, %s, 60.0));"):format(L.num(w * 2)), SPIN,
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(110.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(FLAME, 1.0, "0.9 * " .. PULSE)) } }),
        L.glow({ name = "NE_Glow", comment = "Scarlet glow across it.", material = "gen_glow", life = 0.1, rate = 20, loop = "Infinite", z = 60, camera = 20, from = w * 2.2, to = w * 2.0,
          color = c(SCARLET, 0.5, "0.7") }),
        L.sparks({ name = "NE_Embers", comment = "25 embers a second.", rate = 25, loop = "Infinite", world = true, z = 80, radius = w * 0.8, speed = { 30, 120 }, up = 200, drag = 1.0,
          life = { 0.3, 0.5 }, size = { 6, 28 }, color = c(FLAME, 1.5, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a06t_cast_sound` (R 赤炎之怒 cast: the fury takes him). A pillar of flame bursting up round him, a fire ring and
  -- embers; 0.8 s (the fury itself has no status look, so this marks the moment).
  E.a06t_ignite = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a06t_ignite",
      comment = "A06 R fury ignites: pillar of flame bursting up round him, fire ring, embers, 0.8 s.",
      props = { "Color Tint = (1.0, 0.35, 0.08, 1.0)" },
      dur = 1.0,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 460.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Fire ring 80 -> 320 cm.", material = "gen_shock", life = 0.35, from = 80, to = 320, ease = "out", z = 4, color = c(FLAME, 0.9, fade) }),
        L.emitter({ name = "NE_Pillar", comment = "18 flames bursting up round him.", material = "gen_flame", life = { 0.35, 0.5 }, count = 18, dur = 1.0,
          spawn = { L.pos(0, 0, 30), ring(L, 50), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 550.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 25.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(SCARLET, 1.1, "0.9 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "20 embers thrown up.", count = 20, z = 60, shape = "ring", radius = 50, speed = { 80, 220 }, up = 650, drag = 1.2,
          life = { 0.5, 0.8 }, size = { 6, 30 }, color = c(FLAME, 1.5, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a06t_hit_sound` (each hit under 赤炎之怒, at him: the blow splashes fire round the target). A short burst of
  -- flame round his arms and a few sparks, centred (a cue with no far point gets no reliable facing); 0.35 s.
  E.a06t_flare = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a06t_flare",
      comment = "A06 R fury hit: short burst of flame at his weapon, sparks, 0.35 s.",
      props = { "Color Tint = (1.0, 0.35, 0.08, 1.0)" },
      dur = 0.6,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Burst", comment = "6 flames at the weapon.", material = "gen_flame", life = { 0.18, 0.3 }, count = 6, dur = 0.6, camera = 30,
          spawn = { L.pos(0, 0, 110), sphere(L, 45), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(60.0, 20.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(FLAME, 1.1, "0.9 * " .. fade)) } }),
        L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 110, radius = 20, speed = { 200, 450 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 26 },
          color = c(FLAME, 1.6, fade), camera = 35 }),
      },
    })
  end
end
