-- A34 阿松's own effects (docs/character_pipeline/packages/omatsu/v3.lua): a frost sorceress of the Maeda house.
-- Pale ice blue and white, snow sparkles, cold mist, ice crystals. Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local ICE = { 0.9, 1.9, 2.8 }
  local SNOW = { 2.6, 2.9, 3.2 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local MIST = "float4(0.7, 0.85, 1.0, %s)"
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  -- Snow sparkles: small four-point stars that twinkle.
  local function sparkles(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_star", life = o.life or { 0.3, 0.5 }, rate = o.rate, count = o.count, at = o.at, dur = o.dur,
      loop = o.loop, world = o.world, camera = 30,
      spawn = { L.pos(0, 0, o.z or 100), o.shape, ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 30)), SPIN },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * (0.6 + 0.8 * frac(Particles.MaterialRandom * 7.7)) * %s };"):format(L.num(o.size or 26), L.S),
        L.color(c(SNOW, 1.0, PULSE)) } })
  end
  local function mist(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_smoke", life = o.life or { 0.6, 0.9 }, rate = o.rate, count = o.count, at = o.at, dur = o.dur,
      loop = o.loop, world = o.world, sort = -1,
      spawn = { L.pos(0, 0, o.z or 40), o.shape, o.vel or "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 40.0));", SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.size[1]), L.num(o.size[2]), L.S),
        L.color(MIST:format((o.alpha or "0.5") .. " * " .. PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a34w_frozen` (Q 寒霜彈 freeze on the struck unit). Frozen solid: a tall pale ice shell round him, a frost ring
  -- at the feet, cold mist creeping out and snow sparkles; loops while he is frozen.
  E.a34w_ice_block = function(L)
    return L.system({
      name = "NS_gen_a34w_ice_block",
      comment = "A34 Q freeze: tall pale ice shell, frost ring, cold mist, snow sparkles; loops.",
      props = { "Color Tint = (0.5, 0.85, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 340.0)",
      emitters = {
        L.emitter({ name = "NE_Shell", comment = "Tall ice shell 200 x 300 cm.", material = "gen_shield", life = 0.6, rate = 4, loop = "Infinite", camera = -10,
          spawn = { L.pos(0, 0, 110) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(200.0, 300.0) * %s };"):format(L.S), L.color(c(ICE, 0.55, "0.6 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Frost ring 200 cm.", material = "gen_ring", life = 0.7, rate = 3, loop = "Infinite", from = 190, to = 205, z = 4,
          color = c(ICE, 1.0, "0.7 * " .. PULSE) }),
        mist(L, { name = "NE_Mist", comment = "4 cold mist puffs a second creeping out.", rate = 4, loop = "Infinite", z = 25, shape = ring(L, 60), size = { 80, 160 }, alpha = "0.45" }),
        sparkles(L, { name = "NE_Sparkles", comment = "6 sparkles a second.", rate = 6, loop = "Infinite", z = 110, shape = sphere(L, 70), up = 10 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a34w_bolt` (Q 寒霜彈 flying at the target; loops, faces its motion). An ice shard: a white-blue core and glow,
  -- snowflakes and cold mist trailing in the world.
  E.a34w_frost_shard = function(L)
    return L.system({
      name = "NS_gen_a34w_frost_shard",
      comment = "A34 Q frost shard: white-blue core and glow, snowflakes and cold mist trailing in the world; loops.",
      props = { "Color Tint = (0.45, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Ice glow 140 cm.", material = "gen_glow", life = 0.08, rate = 30, loop = "Infinite", z = 100, camera = 30, from = 140, to = 120,
          color = c(ICE, 0.9, "1.0") }),
        L.glow({ name = "NE_Core", comment = "White core 80 cm.", material = "gen_star", life = 0.07, rate = 25, loop = "Infinite", z = 100, camera = 35, from = 90, to = 60, spin = true,
          color = c(SNOW, 1.1, "1.0") }),
        sparkles(L, { name = "NE_Flakes", comment = "25 snowflakes a second left behind.", rate = 25, loop = "Infinite", world = true, z = 100, shape = sphere(L, 20), up = -20, size = 22 }),
        mist(L, { name = "NE_Mist", comment = "10 cold mist puffs a second left behind.", rate = 10, loop = "Infinite", world = true, z = 100, shape = sphere(L, 10),
          size = { 50, 110 }, life = { 0.3, 0.45 }, alpha = "0.5" }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a34w_cast` / `a34r_cast` / `a34t_refresher` (at the caster as Q, the breath or the refresh goes off). Cold
  -- gathered at her hands: a pale flash, a puff of frost mist, a ring and snowflakes bursting; 0.5 s.
  E.a34_frost_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a34_frost_cast",
      comment = "A34 frost cast: pale flash at her hands, frost mist puff, ring, snowflakes bursting, 0.5 s.",
      props = { "Color Tint = (0.45, 0.8, 1.0, 1.0)" },
      dur = 0.9,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Pale flash 150 cm at her hands.", material = "gen_glow", life = 0.14, x = 40, z = 110, camera = 40, from = 110, to = 170, color = c(ICE, 0.9, fade) }),
        L.ground({ name = "NE_Ring", comment = "Frost ring 80 -> 240 cm.", material = "gen_ring", life = 0.35, from = 80, to = 240, ease = "out", z = 4, color = c(ICE, 1.0, fade) }),
        mist(L, { name = "NE_Mist", comment = "5 mist puffs.", count = 5, dur = 0.9, z = 100, shape = sphere(L, 25), size = { 60, 150 }, life = { 0.4, 0.6 }, alpha = "0.55",
          vel = "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 80.0, Maximum = 180.0));" }),
        sparkles(L, { name = "NE_Flakes", comment = "12 snowflakes bursting.", count = 12, dur = 0.9, z = 110, shape = sphere(L, 60), up = 60 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a34e_iceberg` (W 冰山之襲, at the target: an iceberg strikes it, everyone within 335 takes damage and is
  -- slowed). The iceberg comes down: a tall pale shard of light falling onto him, an icy flash, ice chips thrown up,
  -- a frost ring out to the real 335 edge and a wave of cold mist; 1.0 s.
  E.a34e_iceberg = function(L)
    local fade = L.FADE
    local r = radius(335)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a34e_iceberg",
      comment = "A34 W iceberg: tall pale shard falling, icy flash, ice chips, frost ring to the 335 edge, cold mist wave, 1.0 s.",
      props = { "Color Tint = (0.45, 0.8, 1.0, 1.0)" },
      dur = 1.3,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-r - 150, -r - 150, r + 150, r + 150),
      emitters = {
        L.emitter({ name = "NE_Fall", comment = "Ice shard 180 x 520 cm coming down.", material = "gen_glow", life = 0.14, dur = 1.3, camera = 20, spawn = { L.pos(0, 0, 360) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(180.0, 520.0 * (1.0 - 0.6 * Particles.NormalizedAge)) * %s };"):format(L.S),
            ("Position Particles.Position = hlsl { float3(0.0, 0.0, lerp(360.0, 120.0, Particles.NormalizedAge)) * %s };"):format(L.S), L.color(c(ICE, 1.1, "1.0")) } }),
        L.glow({ name = "NE_Flash", comment = "Icy flash 340 cm.", material = "gen_glow", life = 0.18, at = 0.12, z = 60, from = 280, to = 380, color = c(SNOW, 0.9, fade) }),
        L.ground({ name = "NE_Shock", comment = "Frost ring 120 cm -> the 335 edge.", material = "gen_shock", life = 0.32, at = 0.12, from = 120, to = edge, ease = "out", z = 5, color = c(ICE, 1.1, fade) }),
        L.ground({ name = "NE_Frost", comment = "Frosted floor over the area.", material = "gen_glow", life = 0.9, at = 0.12, from = edge * 0.7, to = edge * 0.95, z = 3, color = c(ICE, 0.5, PULSE) }),
        L.sparks({ name = "NE_Chips", comment = "20 ice chips thrown up.", count = 20, at = 0.12, z = 40, radius = 40, speed = { 250, 650 }, up = 500, drag = 1.6, life = { 0.4, 0.7 },
          size = { 10, 40 }, color = c(SNOW, 1.0, fade) }),
        mist(L, { name = "NE_Mist", comment = "10 cold mist puffs rolling out.", count = 10, at = 0.12, dur = 1.3, z = 30, shape = ring(L, 60), size = { 140, 300 }, life = { 0.6, 0.9 }, alpha = "0.55",
          vel = "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 400.0, Maximum = 700.0));" }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a34e_frost` (W slow) and `a34r_frost` (the breath's frostbite damage over time) on the enemy: frostbitten. Frost
  -- creeping at the feet, cold mist round the legs and a snow sparkle now and then; loops.
  E.a34_frostbite = function(L)
    return L.system({
      name = "NS_gen_a34_frostbite",
      comment = "A34 frostbite status: frost at the feet, cold mist round the legs, snow sparkles; loops.",
      props = { "Color Tint = (0.35, 0.75, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Frost", comment = "Frost patch 170 cm at the feet.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", from = 160, to = 175, z = 3,
          color = c(ICE, 0.6, "0.55 * " .. PULSE) }),
        mist(L, { name = "NE_Mist", comment = "3 mist puffs a second round the legs.", rate = 3, loop = "Infinite", z = 30, shape = ring(L, 45), size = { 60, 130 }, alpha = "0.4" }),
        sparkles(L, { name = "NE_Sparkles", comment = "4 sparkles a second.", rate = 4, loop = "Infinite", z = 70, shape = sphere(L, 55), up = 20, size = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a34r_breath` (E 冰霜之息: a linear spray widening from 150 to 500 as it flies; loops, faces its motion). A wall
  -- of frost: cold mist and snow streaks left in the world, a pale glow at its front, puffs growing as they drift.
  E.a34r_breath = function(L)
    return L.system({
      name = "NS_gen_a34r_breath",
      comment = "A34 E frost breath: pale glow at the front, cold mist and snow left in the world, growing as they drift; loops.",
      props = { "Color Tint = (0.55, 0.85, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-1500.0, -1500.0, -50.0, 1500.0, 1500.0, 400.0)",
      emitters = {
        L.glow({ name = "NE_Front", comment = "Pale glow 300 cm at the front.", material = "gen_glow", life = 0.08, rate = 25, loop = "Infinite", z = 80, camera = 20, from = 300, to = 280,
          color = c(ICE, 0.6, "0.8") }),
        mist(L, { name = "NE_Mist", comment = "30 mist puffs a second left behind, growing.", rate = 30, loop = "Infinite", world = true, z = 70, shape = sphere(L, 120),
          size = { 150, 420 }, life = { 0.5, 0.75 }, alpha = "0.55",
          vel = "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 60.0, Maximum = 160.0));" }),
        sparkles(L, { name = "NE_Snow", comment = "30 snowflakes a second left behind.", rate = 30, loop = "Infinite", world = true, z = 80, shape = sphere(L, 160), up = -30, size = 24 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a34t_godray` (R 急速冷卻 status on her: her skills come back fast). Winter around her: a slow ring of frost marks
  -- turning at her feet, snow falling round her and a cold glow; loops.
  E.a34t_rapid_cool = function(L)
    return L.system({
      name = "NS_gen_a34t_rapid_cool",
      comment = "A34 R rapid cooling: frost-mark ring turning at her feet, snow falling round her, cold glow; loops.",
      props = { "Color Tint = (0.5, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 360.0)",
      emitters = {
        L.emitter({ name = "NE_Marks", comment = "Frost-mark ring 240 cm, turning.", material = "gen_sigil", life = 0.7, rate = 3, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 40.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 240.0 * %s };"):format(L.S), L.color(c(ICE, 0.9, "0.5 * " .. PULSE)) } }),
        L.glow({ name = "NE_Glow", comment = "Cold glow 220 cm.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", z = 100, camera = -30, from = 210, to = 230,
          color = c(ICE, 0.45, "0.5 * " .. PULSE) }),
        sparkles(L, { name = "NE_Snow", comment = "10 snowflakes a second falling round her.", rate = 10, loop = "Infinite", z = 280, shape = disc(L, 110), up = -150, size = 22,
          life = { 0.9, 1.3 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a34t_debuff` (R magic-resistance shred stacks on enemies she hits). Brittle with cold: pale violet-blue ice
  -- shards drifting off him and a faint ring; loops, small.
  E.a34t_brittle = function(L)
    return L.system({
      name = "NS_gen_a34t_brittle",
      comment = "A34 R resist shred: pale violet-blue ice shards drifting off, faint ring; loops, small.",
      props = { "Color Tint = (0.45, 0.35, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Faint ring 150 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 145, to = 155, z = 4,
          color = L.rgb(1.0, 1.0, 2.6, "0.45 * " .. PULSE) }),
        L.sparks({ name = "NE_Shards", comment = "4 ice shards a second drifting off.", rate = 4, loop = "Infinite", z = 90, radius = 40, speed = { 30, 80 }, up = 50, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 8, 26 }, color = L.rgb(1.6, 1.6, 3.4, L.FADE), camera = 30 }),
      },
    })
  end
end
