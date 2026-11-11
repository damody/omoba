-- A04 竹中重治's own effects (docs/character_pipeline/packages/takenaka_shigeharu/v3.lua): an onmyoji of water and
-- frost: a water shikigami, an ice path, a frost shield and a blizzard. Clear water blue for the shikigami, pale ice
-- cyan and white for the frost and snow. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius
-- of R game units is R * 100 / 78 hero centimetres. a04e_frozen takes 阿松's ice block (NS_gen_a34w_ice_block).
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local WATER = { 0.3, 1.2, 2.6 }
  local ICE = { 1.2, 2.2, 2.8 }
  local SNOW = { 2.4, 2.6, 2.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  -- Spots along the path by motion, not by position: in game a written particle position (spawn or update, local
  -- float3) never moved off his feet in the 2026-11-12 recordings, while velocities (sparks, rocks) behave. So step k
  -- of n leaves his feet along +X (where the runtime turns the system, toward the cue's `to`) at DRAG times its
  -- distance and linear drag DRAG settles it there in about a quarter second (distance = speed / drag).
  local SWEEP = 0.25
  local DRAG = 12.0
  local function step_go(L, k, n, len, y)
    local x = (k - 0.5) / n * len
    return ("AddVelocity(VelocityMode = Linear, Velocity = (%s, %s, 0.0));"):format(L.num(x * DRAG), L.num(y * DRAG))
  end
  local STOP = ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(DRAG)
  -- Snowflakes drifting down: o name, comment, rate/count, loop, dur, z, shape, size, life.
  local function flakes(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_star", life = o.life or { 0.6, 0.9 }, rate = o.rate, count = o.count, loop = o.loop, dur = o.dur,
      camera = 20, spawn = { L.pos(0, 0, o.z or 200), o.shape, SPIN, "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -140.0));" },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(o.size or 14), L.S),
        L.color(c(SNOW, 1.0, "0.9 * " .. PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04w_ambient` (the water shikigami's own body; shown to his team). A body of water: blue droplets circling it,
  -- a soft blue glow and a ripple under it; loops.
  E.a04w_spirit = function(L)
    return L.system({
      name = "NS_gen_a04w_spirit",
      comment = "A04 Q water shikigami body: blue droplets circling, soft blue glow, ripple under it; loops.",
      props = { "Color Tint = (0.3, 0.7, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Soft blue glow 110 cm.", material = "gen_glow", life = 0.5, rate = 4, loop = "Infinite", z = 80, camera = 30, from = 100, to = 120,
          color = c(WATER, 0.5, "0.6 * " .. PULSE) }),
        L.emitter({ name = "NE_Drops", comment = "14 droplets a second circling it.", material = "gen_glow", life = { 0.4, 0.6 }, rate = 14, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 80), ring(L, 50),
            ("AddVelocity(VelocityMode = Linear, Velocity = hlsl { (normalize(float3(-Particles.Position.y, Particles.Position.x, 0.001)) * 160.0 + float3(0.0, 0.0, 30.0)) * %s });"):format(L.S) },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 16.0 * %s };"):format(L.S), L.color(c(WATER, 1.4, PULSE)) } }),
        L.ground({ name = "NE_Ripple", comment = "Ripple 60 -> 160 cm.", material = "gen_ring", life = 0.8, rate = 1.5, loop = "Infinite", from = 60, to = 160, z = 4,
          color = c(WATER, 0.8, "0.6 * " .. L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04w_wing_sound` (式神．水 summoned, at him). Water called up: a splash ring, droplets thrown up and a blue
  -- flash; 0.7 s.
  E.a04w_summon = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a04w_summon",
      comment = "A04 Q summon: splash ring, droplets thrown up, blue flash, 0.7 s.",
      props = { "Color Tint = (0.3, 0.7, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 360.0)",
      emitters = {
        L.ground({ name = "NE_Splash", comment = "Splash ring 80 -> 300 cm.", material = "gen_shock", life = 0.35, from = 80, to = 300, ease = "out", z = 4, color = c(WATER, 0.8, fade) }),
        L.glow({ name = "NE_Flash", comment = "Blue flash 200 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 35, from = 150, to = 220, color = c(WATER, 0.8, fade) }),
        L.sparks({ name = "NE_Drops", comment = "22 droplets thrown up.", count = 22, z = 30, shape = "ring", radius = 50, speed = { 80, 220 }, up = 550, drag = 1.0,
          life = { 0.45, 0.7 }, size = { 8, 36 }, color = c(WATER, 1.4, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04w_owner_spell_hint` (on him while the shikigami is out). A water seal flashing at his feet; 0.8 s (a one-shot:
  -- nothing says when a loop on him would end besides the shikigami's death).
  E.a04w_seal = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a04w_seal",
      comment = "A04 Q water seal flashing at his feet, 0.8 s.",
      props = { "Color Tint = (0.3, 0.7, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 200.0)",
      emitters = {
        L.emitter({ name = "NE_Seal", comment = "Water seal 220 cm, turning.", material = "gen_sigil", life = 0.8, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(180.0, 230.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(WATER, 0.9, PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04e_ice_path` (W 凍結術: an ice path from him along his facing, as long as the cast range 730, hit radius
  -- 150 * sqrt 2). Ice bursting up along the path: a frost floor the hit width, ice shards spiking up the whole
  -- length, white frost mist and a frost streak sweeping out; 1 s. The cue carries `to = "point"` (2026-11-12), so
  -- the runtime turns +X toward the target point. Positions along the path come from a box from x = 0 (a hand-written hlsl
  -- position skips the Engine.Owner.Position lib.pos adds, which once put those particles at the world origin).
  E.a04e_ice_path = function(L)
    local fade = L.FADE
    local len = radius(730)
    local w = radius(150 * math.sqrt(2))
    local n = 10
    local emitters = {}
    for k = 1, n do
      local t = SWEEP * (k - 0.5) / n
      local side = ((k % 3) - 1) * w * 0.45
      emitters[#emitters + 1] = L.emitter({ name = ("NE_Frost%d"):format(k), comment = ("Frost patch %d of %d along the path."):format(k, n), material = "gen_glow",
        life = 1.0, count = 1, at = t, dur = 1.4, face = "ground", sort = -1, spawn = { L.pos(0, 0, 3), step_go(L, k, n, len, 0) },
        update = { STOP, SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(w * 0.9), L.S),
          L.color(c(ICE, 0.7, "0.8 * " .. PULSE)) } })
      emitters[#emitters + 1] = L.emitter({ name = ("NE_Shard%d"):format(k), comment = ("Ice shard %d spiking up."):format(k), material = "gen_streak",
        life = 0.8, count = 1, at = t, dur = 1.4, camera = 20, spawn = { L.pos(0, 0, 60), step_go(L, k, n, len, side), ("float Particles.SpriteRotation = %s;"):format(L.num(((k * 37) % 50) - 25)) },
        update = { STOP, SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(48.0, 180.0) * saturate(6.0 * Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(c(ICE, 1.6, "saturate(3.0 * " .. fade .. ")")) } })
    end
    for k = 1, 3 do
      emitters[#emitters + 1] = L.emitter({ name = ("NE_Mist%d"):format(k), comment = ("Frost mist %d along the path."):format(k), material = "gen_smoke",
        life = 0.9, count = 1, at = SWEEP * (k - 0.5) / 3, dur = 1.4, sort = -1, camera = 10, spawn = { L.pos(0, 0, 40), step_go(L, k, 3, len, 0) },
        update = { STOP, SOLVE,
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 220.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color("float4(0.85, 0.92, 1.0, 0.3 * " .. PULSE .. ")") } })
    end
    emitters[#emitters + 1] = L.emitter({ name = "NE_Sweep", comment = "Frost streak sweeping out the length in 0.25 s.", material = "gen_streak", life = SWEEP, count = 1, dur = 1.4,
      face = "axis", camera = 25,
      spawn = { L.pos(0, 0, 30), "Vector Particles.SpriteAlignment = (1.0, 0.0, 0.0);", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
        ("AddVelocity(VelocityMode = Linear, Velocity = (%s, 0.0, 0.0));"):format(L.num(len / SWEEP)) },
      update = {
        SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(60.0, 300.0) * %s };"):format(L.S), L.color(c(SNOW, 1.0, fade)) } })
    return L.system({
      name = "NS_gen_a04e_ice_path",
      comment = "A04 W ice path: frost patches and ice shards popping along the 730 path behind a frost sweep, mist, 1 s.",
      props = { "Color Tint = (0.5, 0.85, 1.0, 1.0)" },
      dur = 1.4,
      bounds = ("box(-100.0, %s, -20.0, %s, %s, 300.0)"):format(-w - 60, len + 100, w + 60),
      emitters = emitters,
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04r_shield_glow` (E 霜之庇護 on the shielded ally, 10 s). A shell of frost: a pale ice sheen glinting over his
  -- skinned body (sampled from the mesh) and ice crystals turning round him; loops.
  E.a04r_frost_shield = function(L)
    return L.system({
      name = "NS_gen_a04r_frost_shield",
      comment = "A04 E frost shield: pale ice sheen glinting over his skinned body, ice crystals turning round him; loops.",
      props = { "Color Tint = (0.5, 0.85, 1.0, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Sheen", comment = "14 ice glints a second on the body.", material = "gen_star", life = { 0.2, 0.35 }, rate = 14, loop = "Infinite", gpu = true,
          camera = 25, sort = 2, spawn = { L.ON_BODY, SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 26.0 * %s };"):format(L.S), L.color(c(ICE, 1.2, PULSE)) } }),
        L.emitter({ name = "NE_Crystals", comment = "6 ice crystals a second turning round him.", material = "gen_streak", life = { 0.6, 0.8 }, rate = 6, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 100), ring(L, 70),
            ("AddVelocity(VelocityMode = Linear, Velocity = hlsl { normalize(float3(-Particles.Position.y, Particles.Position.x, 0.001)) * 120.0 * %s });"):format(L.S) },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(14.0, 40.0) * %s };"):format(L.S), L.color(c(ICE, 1.3, "0.9 * " .. PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04r_crystal_nova` (the shield breaking: enemies within 435 frozen). Ice shards bursting out, a frost ring to
  -- the real 435 edge, a white flash and frost mist; 0.9 s.
  E.a04r_crystal_nova = function(L)
    local fade = L.FADE
    local r = radius(435)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a04r_crystal_nova",
      comment = "A04 E shield breaks: ice shards bursting out, frost ring to the 435 edge, white flash, frost mist, 0.9 s.",
      props = { "Color Tint = (0.5, 0.85, 1.0, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "White flash 260 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 35, from = 200, to = 280, color = c(SNOW, 0.7, fade) }),
        L.ground({ name = "NE_Ring", comment = "Frost ring 120 cm -> the edge.", material = "gen_shock", life = 0.35, from = 120, to = edge, ease = "out", z = 5, color = c(ICE, 0.8, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.5 s.", material = "gen_ring", life = 0.5, at = 0.15, from = edge * 0.95, to = edge, z = 6,
          color = c(ICE, 1.0, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.sparks({ name = "NE_Shards", comment = "24 ice shards bursting out.", count = 24, z = 90, radius = 30, speed = { 500, 900 }, up = 100, drag = 2.5, life = { 0.3, 0.5 },
          size = { 12, 60 }, color = c(ICE, 1.5, fade), camera = 30 }),
        L.emitter({ name = "NE_Mist", comment = "10 frost mist puffs rolling out.", material = "gen_smoke", life = { 0.6, 0.8 }, count = 10, dur = 1.2, sort = -1,
          spawn = { L.pos(0, 0, 40), ring(L, 60),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 300.0, Maximum = 600.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(100.0, 220.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.85, 0.92, 1.0, 0.45 * " .. PULSE .. ")") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04d_frost_glow` (霜雀: his attacks slow for 1 s; frequent). Chilled: a few frost motes and a thin ice ring at
  -- the feet; loops, light.
  E.a04d_chill = function(L)
    return L.system({
      name = "NS_gen_a04d_chill",
      comment = "A04 passive chill: a few frost motes, thin ice ring at the feet; loops, light.",
      props = { "Color Tint = (0.5, 0.85, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Thin ice ring 130 cm.", material = "gen_ring", life = 0.6, rate = 3, loop = "Infinite", from = 125, to = 135, z = 4,
          color = c(ICE, 0.8, "0.5 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "5 frost motes a second.", rate = 5, loop = "Infinite", shape = "ring", radius = 40, z = 40, speed = { 5, 20 }, up = 120, drag = 1.0,
          life = { 0.3, 0.5 }, size = { 6, 22 }, color = c(ICE, 1.5, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04t_frost_status` (吹雪: slowed and chilled 5 s; every enemy in the field). Snow settling on him and a frost
  -- ring at the feet; loops, light.
  E.a04t_snowed = function(L)
    return L.system({
      name = "NS_gen_a04t_snowed",
      comment = "A04 R blizzard chill: snow settling on him, frost ring at the feet; loops, light.",
      props = { "Color Tint = (0.6, 0.9, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 280.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Frost ring 140 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 135, to = 145, z = 4,
          color = c(ICE, 0.8, "0.5 * " .. PULSE) }),
        flakes(L, { name = "NE_Snow", comment = "6 snowflakes a second on him.", rate = 6, loop = "Infinite", z = 200, shape = sphere(L, 45), size = 14 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04t_wind` (R 吹雪 cast, at him: he calls the storm). A pale swirl round him, snow lifting off the floor and a
  -- cold flash; 1 s.
  E.a04t_call = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a04t_call",
      comment = "A04 R cast: pale swirl round him, snow lifting, cold flash, 1 s.",
      props = { "Color Tint = (0.6, 0.9, 1.0, 1.0)" },
      dur = 1.3,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 380.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Swirl 260 cm round him, turning.", material = "gen_swirl", life = 0.9, dur = 1.3, face = "ground", spawn = { L.pos(0, 0, 20) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -360.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(180.0, 280.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(ICE, 0.8, PULSE)) } }),
        L.glow({ name = "NE_Flash", comment = "Cold flash 200 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 35, from = 160, to = 220, color = c(ICE, 0.7, fade) }),
        L.sparks({ name = "NE_Lift", comment = "20 snow streaks lifting.", count = 20, z = 20, shape = "ring", radius = 80, speed = { 30, 100 }, up = 450, drag = 1.2,
          life = { 0.5, 0.8 }, size = { 8, 50 }, color = c(SNOW, 1.2, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04t_snow_field` (R 吹雪 at the point, radius 835). The storm gathering: a frost ring to the real 835 edge, a
  -- pale floor over the field and snow beginning to fall across it; 1.4 s. The field then shows through each
  -- `a04t_explosion` (every 0.7 s while he channels), so nothing lingers if the channel breaks.
  E.a04t_snow_field = function(L)
    local fade = L.FADE
    local r = radius(835)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a04t_snow_field",
      comment = "A04 R blizzard opens: frost ring to the 835 edge, pale floor, snow starting to fall, 1.4 s.",
      props = { "Color Tint = (0.6, 0.9, 1.0, 1.0)" },
      dur = 1.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Frost ring 200 cm -> the edge.", material = "gen_shock", life = 0.5, from = 200, to = edge, ease = "out", z = 5, color = c(ICE, 0.6, "0.7 * " .. fade) }),
        L.ground({ name = "NE_Floor", comment = "Pale floor over the field.", material = "gen_glow", life = 1.4, from = edge * 0.9, to = edge, z = 3, color = c(ICE, 0.35, "0.5 * " .. PULSE) }),
        flakes(L, { name = "NE_Snow", comment = "60 snowflakes falling across the field.", count = 60, dur = 1.8, z = 300, shape = disc(L, r * 0.9), size = 22, life = { 0.9, 1.3 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a04t_explosion` (each blizzard tick, every 0.7 s at the point, radius 835). The gust sweeping the field: snow
  -- streaks whirling round across the area, a faint edge ring and flakes; 1 s, so the ticks run into one another.
  E.a04t_gust = function(L)
    local fade = L.FADE
    local r = radius(835)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a04t_gust",
      comment = "A04 R blizzard tick: snow streaks whirling across the 835 field, faint edge ring, flakes, 1 s.",
      props = { "Color Tint = (0.6, 0.9, 1.0, 1.0)" },
      dur = 1.3,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-r - 150, -r - 150, r + 150, r + 150),
      emitters = {
        L.emitter({ name = "NE_Whirl", comment = "40 snow streaks whirling round across the field.", material = "gen_streak", life = { 0.5, 0.8 }, count = 40, dur = 1.3, face = "velocity",
          camera = 20,
          spawn = { L.pos(0, 0, 60), disc(L, r * 0.9),
            ("AddVelocity(VelocityMode = Linear, Velocity = hlsl { (normalize(float3(-Particles.Position.y, Particles.Position.x, 0.001)) * 700.0 + float3(0.0, 0.0, -40.0)) * %s });"):format(L.S) },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(16.0, 150.0) * %s };"):format(L.S), L.color(c(SNOW, 1.0, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Faint edge ring.", material = "gen_ring", life = 1.0, from = edge * 0.97, to = edge, z = 5, color = c(ICE, 0.7, "0.45 * " .. PULSE) }),
        flakes(L, { name = "NE_Snow", comment = "30 snowflakes across the field.", count = 30, dur = 1.3, z = 260, shape = disc(L, r * 0.9), size = 20, life = { 0.8, 1.1 } }),
        L.emitter({ name = "NE_Mist", comment = "6 cold mist puffs across the field.", material = "gen_smoke", life = { 0.8, 1.0 }, count = 6, dur = 1.3, sort = -1, camera = 10,
          spawn = { L.pos(0, 0, 50), disc(L, r * 0.7), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(260.0, 380.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.85, 0.92, 1.0, 0.25 * " .. PULSE .. ")") } }),
      },
    })
  end
end
