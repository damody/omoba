-- B04 伊達政宗's own effects (docs/character_pipeline/packages/date_masamune/v3.lua), made for the FlowHMR motion set:
-- the one-eyed dragon of fire. Deep orange fire with white-gold cores, dark scorch and black-powder smoke for the
-- Tanegashima. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is
-- R * 100 / 78 hero centimetres. b04w_fire_hit / b04e_impact keep NS_gen_b04w_fire_hit, already his.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  local FIRE = { 1.6, 0.3, 0.03 }
  local function fire(k, a) return ("float4(%s, %s, %s, %s)"):format(FIRE[1] * k, FIRE[2] * k, FIRE[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04w_path` (Q 踏火無痕, at the caster as he dashes to the point): he runs on fire. A burst of flame where he
  -- sets off, then flames, embers and a scorched trail left in the world behind him while he dashes; 1.2 s.
  E.b04w_dash = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b04w_dash",
      comment = "B04 Q flame dash: burst where he sets off, flames, embers and scorch left behind in the world, 1.2 s.",
      props = { "Color Tint = (1.0, 0.32, 0.04, 1.0)" },
      dur = 1.4,
      bounds = "box(-1800.0, -1800.0, -50.0, 1800.0, 1800.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Fire burst 260 cm where he sets off, left in the world.", material = "gen_glow", life = 0.2, z = 70, camera = 30,
          world = true, from = 200, to = 300, color = L.tint(2.4, fade) }),
        L.emitter({ name = "NE_Kick", comment = "8 flames kicked up where he sets off.", material = "gen_flame", life = { 0.35, 0.5 }, count = 8, dur = 1.4, world = true,
          spawn = { L.pos(0, 0, 40), sphere(L, 40), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 220.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 50.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(fire(1.0, "0.9 * " .. fade)) } }),
        L.emitter({ name = "NE_Trail", comment = "60 flames a second left behind him for 0.8 s.", material = "gen_flame", life = { 0.35, 0.5 }, rate = 60, dur = 0.8,
          world = true,
          spawn = { L.pos(0, 0, 50), sphere(L, 30), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 140.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(130.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(fire(1.0, "0.85 * " .. fade)) } }),
        L.emitter({ name = "NE_Scorch", comment = "Scorch marks 160 cm on the floor along the path, 25 a second.", material = "shade", life = { 0.9, 1.1 }, rate = 25,
          dur = 0.8, world = true, face = "ground", sort = -1,
          spawn = { L.pos(0, 0, 3), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 160.0 * %s };"):format(L.S),
            L.color("float4(0.04, 0.01, 0.0, 0.5 * " .. fade .. ")") } }),
        L.sparks({ name = "NE_Embers", comment = "40 embers a second flung off the trail.", rate = 40, dur = 0.8, world = true, z = 60, radius = 25,
          speed = { 80, 260 }, up = 200, drag = 2.0, life = { 0.3, 0.55 }, size = { 6, 26 }, color = L.tint(5.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04w_fire` (the homing flame each enemy near the dash path is locked by; loops while it flies, faces its
  -- motion): a little fire dragon. A hot head with a spinning crescent fang, a white-gold core and a long tail of
  -- fire and embers left in the world.
  E.b04w_flame = function(L)
    return L.system({
      name = "NS_gen_b04w_flame",
      comment = "B04 homing flame: hot head, spinning crescent fang, white-gold core, long tail of fire and embers in the world; loops.",
      props = { "Color Tint = (1.0, 0.32, 0.04, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-600.0, -600.0, -50.0, 600.0, 600.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Head glow 190 cm.", material = "gen_glow", life = 0.08, rate = 30, loop = "Infinite", z = 90, camera = 30,
          from = 190, to = 160, color = L.tint(2.8, "1.0") }),
        L.emitter({ name = "NE_Fang", comment = "A crescent fang 150 cm spinning at the head.", material = "gen_crescent", life = 0.12, rate = 12, loop = "Infinite",
          camera = 35, spawn = { L.pos(0, 0, 90) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 260.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 150.0 * %s };"):format(L.S), L.color(L.tint(3.4, L.FADE)) } }),
        L.glow({ name = "NE_Core", comment = "White-gold core 100 cm.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 35,
          from = 110, to = 70, spin = true, color = L.rgb(3.6, 2.6, 1.2, "1.0") }),
        L.emitter({ name = "NE_Tail", comment = "55 flames a second left behind, a long tail.", material = "gen_flame", life = { 0.35, 0.5 }, rate = 55,
          loop = "Infinite", world = true,
          spawn = { L.pos(0, 0, 90), sphere(L, 14), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(130.0, 25.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(fire(1.0, "0.9 * " .. L.FADE)) } }),
        L.sparks({ name = "NE_Embers", comment = "30 embers a second left behind.", rate = 30, loop = "Infinite", world = true, z = 90, radius = 15,
          speed = { 40, 160 }, up = 90, drag = 2.0, life = { 0.3, 0.5 }, size = { 6, 24 }, color = L.tint(5.0, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04e_blast` (W 火焰強襲, at the target point: a great blaze stuns every enemy within 500). The floor of the
  -- whole area catches: a flash, a wall of fire rushing out to the real 500 edge, flame columns erupting all over the
  -- area, a tall pillar at the centre, embers thrown high, a scorched floor and smoke rising after; 1.4 s.
  E.b04e_blaze = function(L)
    local fade = L.FADE
    local r = radius(500) -- 641 hero-cm
    local edge = r * 2
    return L.system({
      name = "NS_gen_b04e_blaze",
      comment = "B04 W fire blast: flash, fire wall to the 500 edge, flame columns all over, centre pillar, embers, scorch, smoke, 1.4 s.",
      props = { "Color Tint = (1.0, 0.32, 0.04, 1.0)" },
      dur = 1.6,
      bounds = ("box(%s, %s, -20.0, %s, %s, 700.0)"):format(-r - 120, -r - 120, r + 120, r + 120),
      emitters = {
        L.ground({ name = "NE_Scorch", comment = "Scorched floor over the whole area.", material = "shade", life = 1.4, from = edge * 0.9, to = edge, z = 2, sort = -1,
          color = L.rgb(0.04, 0.01, 0.0, "0.6 * saturate(3.0 * " .. fade .. ")") }),
        L.ground({ name = "NE_Glow", comment = "Fire glow on the floor of the whole area.", material = "gen_glow", life = 0.7, from = edge * 0.7, to = edge * 1.05, z = 4,
          color = L.tint(1.6, PULSE) }),
        L.ground({ name = "NE_Wave", comment = "Fire shock ring 150 cm -> the 500 edge in 0.3 s.", material = "gen_shock", life = 0.3, from = 150, to = edge, ease = "out", z = 5,
          color = L.tint(3.0, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.6 s: the stunned zone.", material = "gen_ring", life = 0.6, at = 0.15, from = edge * 0.95, to = edge, z = 6,
          color = L.tint(2.6, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.glow({ name = "NE_Flash", comment = "White-hot flash 520 cm.", material = "gen_glow", life = 0.16, z = 80, from = 420, to = 560, color = L.rgb(3.4, 1.8, 0.8, fade) }),
        L.emitter({ name = "NE_Wall", comment = "30 flames racing out to the edge as a wall.", material = "gen_flame", life = { 0.35, 0.5 }, count = 30, dur = 1.6,
          spawn = { L.pos(0, 0, 60), ring(L, 80),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 1500.0, Maximum = 1900.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.2, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(140.0, 260.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(fire(1.1, "0.9 * " .. fade)) } }),
        L.emitter({ name = "NE_Columns", comment = "24 flame columns erupting all over the area.", material = "gen_flame", life = { 0.5, 0.8 }, count = 24, at = 0.05, dur = 1.6,
          spawn = { L.pos(0, 0, 60), disc(L, r * 0.85), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 420.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 1.5, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(200.0, 120.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(fire(1.0, "0.9 * " .. PULSE)) } }),
        L.emitter({ name = "NE_Pillar", comment = "14 flames climbing a pillar 600 cm at the centre.", material = "gen_flame", life = { 0.5, 0.7 }, count = 14, dur = 1.6,
          spawn = { L.pos(0, 0, 40), sphere(L, 50), "AddVelocity(VelocityMode = Linear, RandomnessMode = SimulationDefaults, Velocity = (0.0, 0.0, 900.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 1.8, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(260.0, 150.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(fire(1.2, "0.95 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "40 embers thrown high.", count = 40, z = 80, radius = r * 0.5, speed = { 200, 700 }, up = 700, drag = 1.8,
          life = { 0.5, 0.9 }, size = { 8, 34 }, color = L.tint(5.0, fade) }),
        L.emitter({ name = "NE_Smoke", comment = "10 dark smoke puffs rising after.", material = "gen_smoke", life = { 0.8, 1.1 }, count = 10, at = 0.35, dur = 1.6,
          spawn = { L.pos(0, 0, 120), disc(L, r * 0.6), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(220.0, 420.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.2, 0.15, 0.12, 0.55 * " .. PULSE .. ")") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04t_shot` (R 種子島, each attack fired with the matchlock, at the shooter): a black-powder shot. A big flash and
  -- star ahead of him, a cone of burning powder, and a heavy cloud of grey-white powder smoke hanging a moment; 1.0 s.
  E.b04t_shot = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b04t_shot",
      comment = "B04 Tanegashima shot: big flash and star ahead, cone of burning powder, heavy powder smoke hanging, 1.0 s.",
      props = { "Color Tint = (1.0, 0.6, 0.15, 1.0)" },
      dur = 1.2,
      bounds = "box(-150.0, -300.0, -20.0, 600.0, 300.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 200 cm at 100 cm ahead.", material = "gen_glow", life = 0.09, x = 100, z = 110, camera = 30,
          from = 200, to = 130, color = L.tint(2.8, fade) }),
        L.glow({ name = "NE_Star", comment = "Star 170 cm.", material = "gen_star", life = 0.08, x = 100, z = 110, camera = 35, from = 180, to = 90,
          spin = true, color = L.rgb(3.6, 2.6, 1.3, fade) }),
        L.emitter({ name = "NE_Cone", comment = "16 grains of burning powder flung forward.", material = "gen_streak", life = { 0.14, 0.26 }, count = 16, dur = 0.6,
          face = "velocity", camera = 30,
          spawn = { L.pos(100, 0, 110),
            "AddVelocity(VelocityMode = InCone, RandomnessMode = SimulationDefaults, ConeAngleMode = Degrees, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 600.0, Maximum = 1400.0), ConeAxis = (1.0, 0.0, 0.0), ConeAngle = 22.0);" },
          update = { "Drag(UseLinearDrag = true, Drag = 4.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(9.0, 70.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.tint(5.0, fade)) } }),
        L.emitter({ name = "NE_Smoke", comment = "7 puffs of powder smoke rolling forward and hanging.", material = "gen_smoke", life = { 0.7, 1.0 }, count = 7, dur = 1.2,
          spawn = { L.pos(120, 0, 110), sphere(L, 20), "AddVelocity(VelocityMode = Linear, Velocity = (220.0, 0.0, 40.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(60.0, 200.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.6, 0.58, 0.55, 0.6 * sin(Particles.NormalizedAge * 3.14159))") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b04t_gun_model` (the 種子島 status while he holds the matchlock, 28-36 s): a lit match cord. A small ember glow
  -- at his hands, a thin wisp of smoke and a spark now and then; quiet enough to sit on him for half a minute.
  E.b04t_matchlock = function(L)
    return L.system({
      name = "NS_gen_b04t_matchlock",
      comment = "B04 Tanegashima status: ember glow of the lit match cord at his hands, thin smoke wisp, a spark now and then; loops.",
      props = { "Color Tint = (1.0, 0.45, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Ember", comment = "Ember glow 45 cm at his hands, flickering.", material = "gen_glow", life = 0.3, rate = 6, loop = "Infinite", x = 35, z = 105,
          camera = 40, from = 45, to = 38, color = L.tint(3.0, "0.6 + 0.4 * " .. PULSE) }),
        L.emitter({ name = "NE_Wisp", comment = "3 thin smoke wisps a second rising from the cord.", material = "gen_smoke", life = { 0.9, 1.2 }, rate = 3, loop = "Infinite",
          spawn = { L.pos(35, 0, 115), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 90.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(25.0, 80.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.55, 0.52, 0.5, 0.35 * sin(Particles.NormalizedAge * 3.14159))") } }),
        L.sparks({ name = "NE_Sparks", comment = "3 sparks a second off the cord.", rate = 3, loop = "Infinite", z = 110, radius = 8, speed = { 60, 160 }, up = 120,
          drag = 2.0, life = { 0.2, 0.35 }, size = { 4, 16 }, color = L.tint(5.0, L.FADE), camera = 40 }),
      },
    })
  end
end
