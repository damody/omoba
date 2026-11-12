-- Specs of the generated effects: id -> function(lib) returning the system's text. One id per cue it replaces
-- (scripts/fx_gen/registry.lua says which cue plays which system and at what scale).
-- Units are hero centimetres (a hero is 180 tall, body centre 90): see scripts/fx_gen/lib.lua.
local E = {}

-- `cast`: drawn at the caster's feet on every cast of every hero (OmUnitActor CatalogCue). Quick and small, so it never
-- stands between the skills: a dark ground disc for contrast, two rings opening from the feet, a short flash at the
-- body and motes rising from the rim. Colour is the cue's Tint (the row's EffectTint, blue by default).
E.cast = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_cast",
    comment = "Every cast: dark disc, two rings opening from the feet, a body flash and rising motes, 0.45 s. Tint = cue colour.",
    props = { "Color Tint = (0.1, 0.45, 0.9, 1.0)" },
    dur = 0.6,
    bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 320.0)",
    emitters = {
      L.ground({ name = "NE_Shade", comment = "Dark disc 240 cm under the rings, for contrast on a bright ground.",
        material = "shade", life = 0.4, from = 200, to = 260, z = 2, sort = -1,
        color = L.rgb(0, 0, 0, "0.75 * " .. fade) }),
      L.ground({ name = "NE_Ring", comment = "Main ring 110 -> 300 cm, eased out.", material = "gen_ring", life = 0.38,
        from = 110, to = 300, ease = "out", z = 4, color = L.tint(3.0, fade .. " * " .. fade) }),
      L.ground({ name = "NE_RingInner", comment = "Thin inner ring 60 -> 200 cm, 0.06 s later.", material = "gen_ring",
        life = 0.3, at = 0.06, from = 60, to = 200, ease = "out", z = 5, color = L.tint(4.0, fade) }),
      L.glow({ name = "NE_Flash", comment = "Body flash 150 -> 210 cm at the body centre, 0.14 s.", material = "gen_glow",
        life = 0.14, z = 90, camera = 45, from = 150, to = 210, color = L.tint(1.6, fade) }),
      L.glow({ name = "NE_Star", comment = "White-hot star core 110 cm, 0.1 s.", material = "gen_star", life = 0.1, z = 90,
        from = 120, to = 70, spin = true, color = L.rgb(3.0, 3.2, 3.4, fade) }),
      L.sparks({ name = "NE_Motes", comment = "24 motes rising from the rim, read from the top-down camera by their length.",
        count = 24, shape = "ring", radius = 75, z = 6, speed = { 40, 140 }, up = 520, drag = 2.0, life = { 0.3, 0.5 },
        size = { 11, 75 }, color = L.tint(6.0, fade) }),
      L.sparks({ name = "NE_Rise", comment = "5 long light streaks rising round the body: the cast's upward release.",
        count = 5, shape = "ring", radius = 35, z = 20, speed = { 10, 30 }, up = 700, drag = 3.5, life = { 0.25, 0.32 },
        size = { 34, 230 }, color = L.tint(2.4, fade) }),
    },
  })
end

-- `fx_hit`: every damage taken, on the struck unit (OmUnitActor::OnDamageCue). The most frequent effect in a fight, so it
-- is small and short (0.25 s), and many of them overlapping must not burn white: a dark core under a warm flash, a
-- camera-facing snap ring and a spray of sparks, at the body centre.
E.fx_hit = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_fx_hit",
    comment = "Every hit taken: dark core, warm flash, snap ring and sparks at the body, 0.25 s.",
    props = { "Color Tint = (1.0, 0.42, 0.08, 1.0)" },
    dur = 0.4,
    bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
    emitters = {
      L.glow({ name = "NE_Core", comment = "Dark core 120 cm: the hit reads on bright and on bright effects.", material = "shade",
        life = 0.12, z = 95, camera = 45, from = 110, to = 130, sort = -1, color = L.rgb(0.02, 0.0, 0.0, "0.75 * " .. fade) }),
      L.glow({ name = "NE_Flash", comment = "Warm flash 90 -> 140 cm, 0.08 s.", material = "gen_glow", life = 0.08, z = 95,
        from = 90, to = 140, color = L.tint(2.2, fade) }),
      L.glow({ name = "NE_Star", comment = "Star 100 cm, random turn.", material = "gen_star", life = 0.09, z = 95, camera = 45, from = 100,
        to = 60, spin = true, color = L.tint(3.0, fade) }),
      L.glow({ name = "NE_Snap", comment = "Snap ring 40 -> 150 cm.", material = "gen_ring", life = 0.16, z = 95, camera = 45, from = 40,
        to = 150, color = L.tint(2.5, fade .. " * " .. fade) }),
      L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 95, camera = 45, radius = 8, speed = { 250, 520 }, drag = 5.0,
        life = { 0.14, 0.24 }, size = { 6, 34 }, color = L.tint(5.0, fade) }),
    },
  })
end

-- `fx_attack`: the attacker's blow at the moment of impact (OnAttackPhase Impact) for every unit without a swing of its own
-- (minions, towers, camps, most heroes). Plays at the attacker's feet facing its target (+X): a short forward slash of
-- light at chest height and a puff, 0.2 s; the hit itself is fx_hit on the target.
E.fx_attack = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_fx_attack",
    comment = "Every basic attack's blow: forward light streaks and a puff in front of the attacker, 0.2 s.",
    props = { "Color Tint = (1.0, 0.55, 0.1, 1.0)" },
    dur = 0.35,
    bounds = "box(-100.0, -150.0, -20.0, 260.0, 150.0, 220.0)",
    emitters = {
      L.glow({ name = "NE_Puff", comment = "Puff 70 -> 120 cm, 40 cm ahead.", material = "gen_glow", life = 0.12, x = 45, z = 95,
        from = 70, to = 120, color = L.tint(1.6, fade) }),
      L.emitter({ name = "NE_Thrust", comment = "3 forward streaks.", material = "gen_streak", life = { 0.1, 0.16 }, count = 3,
        dur = 0.35, face = "velocity", camera = 45,
        spawn = { L.pos(30, 0, 95), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 12.0);",
          "AddVelocity(VelocityMode = Linear, Velocity = (900.0, 0.0, 0.0));" },
        update = { "Drag(UseLinearDrag = true, Drag = 8.0, IgnoreMass = true);",
          "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
          ("Vector2 Particles.SpriteSize = hlsl { float2(22.0, 170.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(L.tint(3.5, fade)) } }),
    },
  })
end

-- `fx_impact_ring`: a projectile's impact (OnProjectileImpactCue), on the struck unit: a flat ring and a small burst.
E.fx_impact_ring = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_fx_impact_ring",
    comment = "Projectile impact: camera-facing burst, sparks and a ground ring, 0.3 s.",
    props = { "Color Tint = (1.0, 0.45, 0.04, 1.0)" },
    dur = 0.45,
    bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
    emitters = {
      L.glow({ name = "NE_Burst", comment = "Burst 80 -> 160 cm.", material = "gen_glow", life = 0.12, z = 90, camera = 45, from = 80, to = 160,
        color = L.tint(2.0, fade) }),
      L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 90, camera = 45, radius = 10, speed = { 200, 450 }, drag = 4.0,
        life = { 0.15, 0.28 }, size = { 6, 30 }, color = L.tint(5.0, fade) }),
      L.ground({ name = "NE_Ring", comment = "Ground ring 60 -> 200 cm.", material = "gen_ring", life = 0.28, from = 60, to = 200,
        ease = "out", color = L.tint(2.5, fade .. " * " .. fade) }),
    },
  })
end

-- `fx_crit`: a critical hit on the struck unit (OnCriticalHitCue): bigger and gold, with a cross of two cuts.
E.fx_crit = function(L)
  local fade = L.FADE
  local function cut(name, rot, at)
    return L.emitter({ name = name, comment = "Cut at " .. rot .. " degrees.", material = "gen_streak", life = 0.16, at = at, dur = 0.5, camera = 50,
      spawn = { L.pos(0, 0, 95), ("float Particles.SpriteRotation = %s;"):format(rot) },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(26.0 * (1.0 - Particles.NormalizedAge), 260.0 * saturate(Particles.Age / 0.04)) * %s };"):format(L.S),
        L.color(L.rgb(3.5, 1.6, 0.2, fade)) } })
  end
  return L.system({
    name = "NS_gen_fx_crit",
    comment = "Critical hit: dark core, gold cross of cuts, star and ring, 0.35 s.",
    props = { "Color Tint = (1.0, 0.55, 0.05, 1.0)" },
    dur = 0.5,
    bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 320.0)",
    emitters = {
      L.glow({ name = "NE_Core", comment = "Dark core 170 cm.", material = "shade", life = 0.18, z = 95, camera = 45, from = 160, to = 180,
        sort = -1, color = L.rgb(0.03, 0.0, 0.0, "0.75 * " .. fade) }),
      cut("NE_Cut1", "45.0", 0),
      cut("NE_Cut2", "-45.0", 0.03),
      L.glow({ name = "NE_Star", comment = "Gold star 200 cm.", material = "gen_star", life = 0.14, z = 95, camera = 45, from = 200, to = 120,
        spin = true, color = L.tint(3.0, fade) }),
      L.glow({ name = "NE_Ring", comment = "Ring 60 -> 260 cm.", material = "gen_ring", life = 0.22, z = 95, camera = 45, from = 60, to = 260,
        color = L.tint(2.5, fade .. " * " .. fade) }),
      L.sparks({ name = "NE_Sparks", comment = "16 gold sparks.", count = 16, z = 95, camera = 45, radius = 10, speed = { 350, 750 }, drag = 4.0,
        life = { 0.2, 0.35 }, size = { 8, 46 }, color = L.tint(5.0, fade) }),
    },
  })
end

-- `fx_death`: a unit falls (combat frame: alive -> dead), at its last position. Dark-red soul release: a dark ground stain,
-- a red ring, smoke rising and embers, 1.2 s.
E.fx_death = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_fx_death",
    comment = "Death: dark stain, red ring, rising smoke and embers, 1.2 s.",
    props = { "Color Tint = (0.8, 0.12, 0.08, 1.0)" },
    dur = 1.5,
    bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 400.0)",
    emitters = {
      L.ground({ name = "NE_Stain", comment = "Dark stain 200 -> 260 cm.", material = "shade", life = 1.2, from = 200, to = 260,
        z = 2, sort = -1, color = L.rgb(0, 0, 0, "0.65 * " .. fade) }),
      L.ground({ name = "NE_Ring", comment = "Red ring 80 -> 280 cm.", material = "gen_ring", life = 0.6, from = 80, to = 280,
        ease = "out", z = 4, color = L.tint(3.0, fade) }),
      L.emitter({ name = "NE_Smoke", comment = "6 smoke puffs rising.", material = "gen_smoke", life = { 0.8, 1.1 }, count = 6, dur = 1.5,
        spawn = { L.pos(0, 0, 40), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);",
          "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));",
          "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = { "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 200.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color("float4(0.18, 0.06, 0.06, 0.7 * sin(Particles.NormalizedAge * 3.14159))") } }),
      L.sparks({ name = "NE_Embers", comment = "14 embers rising.", count = 14, shape = "ring", radius = 50, z = 30, speed = { 20, 80 },
        up = 260, drag = 1.2, life = { 0.6, 1.0 }, size = { 8, 30 }, color = L.tint(4.0, fade) }),
    },
  })
end

-- Shared: a fire flipbook burst at the body (impact cues of fire skills).
local function fire_burst(L, o)
  local fade = L.FADE
  return L.emitter({ name = o.name or "NE_Fire", comment = "Fire flipbook puffs.", material = "gen_flame", life = o.life or { 0.35, 0.5 },
    count = o.count or 6, dur = 1.0, camera = 45,
    spawn = { L.pos(0, 0, o.z or 90),
      ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(o.radius or 35)),
      ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));")
        :format(L.num(o.speed and o.speed[1] or 60), L.num(o.speed and o.speed[2] or 180)),
      "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));",
      "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
    update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);",
      "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from or 70), L.num(o.to or 130), L.S),
      L.color(L.rgb(1.7, 0.36, 0.05, "0.85 * saturate(3.0 * " .. fade .. ")")) } })
end

-- `a02w_poison_number` (A02 稻姬 毒矢: the poison orb's attack hit, on the target). Venom green splash with a violet
-- rim, droplets thrown out and falling, a toxic ring at the feet, 0.5 s. Frequent (every orb attack): kept small.
E.a02w_poison_number = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_a02w_poison_number",
    comment = "A02 venom arrow hit: dark core, green splash, falling droplets, toxic ground ring, 0.5 s.",
    props = { "Color Tint = (0.25, 1.0, 0.1, 1.0)" },
    dur = 0.7,
    bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 300.0)",
    emitters = {
      L.glow({ name = "NE_Core", comment = "Dark core 130 cm.", material = "shade", life = 0.18, z = 90, camera = 45, from = 120, to = 140,
        sort = -1, color = L.rgb(0.02, 0.0, 0.03, "0.75 * " .. fade) }),
      L.glow({ name = "NE_Splash", comment = "Green splash 100 -> 170 cm.", material = "gen_glow", life = 0.16, z = 90, camera = 45,
        from = 100, to = 170, color = L.tint(1.8, fade) }),
      L.glow({ name = "NE_Rim", comment = "Violet rim ring 50 -> 170 cm.", material = "gen_ring", life = 0.2, z = 90, camera = 45,
        from = 50, to = 170, color = L.rgb(0.6, 0.05, 1.4, fade .. " * " .. fade) }),
      L.emitter({ name = "NE_Drops", comment = "12 droplets thrown and falling.", material = "gen_glow", life = { 0.35, 0.5 }, count = 12,
        dur = 1.0, camera = 35,
        spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 15.0);",
          "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 150.0, Maximum = 320.0));",
          "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 200.0));" },
        update = { "GravityForce(Gravity = (0.0, 0.0, -1400.0));",
          "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
          ("Vector2 Particles.SpriteSize = hlsl { float2(22.0, 22.0) * (1.0 - 0.6 * Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(L.tint(3.5, fade)) } }),
      L.ground({ name = "NE_Pool", comment = "Toxic ring at the feet 60 -> 190 cm.", material = "gen_ring", life = 0.5, from = 60, to = 190,
        ease = "out", color = L.tint(2.2, fade) }),
    },
  })
end

-- `b04w_fire_hit` (B04 伊達政宗 炎跡衝刺: the burning trail's hit, on the target). Flame burst with embers, 0.5 s.
E.b04w_fire_hit = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_b04w_fire_hit",
    comment = "B04 fire trail hit: dark core, flame burst, embers, scorch ring, 0.5 s.",
    props = { "Color Tint = (1.0, 0.32, 0.04, 1.0)" },
    dur = 0.8,
    bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 350.0)",
    emitters = {
      L.glow({ name = "NE_Core", comment = "Dark core 140 cm.", material = "shade", life = 0.2, z = 90, camera = 45, from = 130, to = 150,
        sort = -1, color = L.rgb(0.03, 0.0, 0.05, "0.75 * " .. fade) }),
      fire_burst(L, { count = 6, from = 70, to = 140 }),
      L.sparks({ name = "NE_Embers", comment = "14 embers.", count = 14, z = 90, radius = 20, speed = { 200, 480 }, up = 150, drag = 3.0,
        life = { 0.25, 0.45 }, size = { 7, 32 }, color = L.tint(5.0, fade), camera = 45 }),
      L.ground({ name = "NE_Scorch", comment = "Scorch ring 70 -> 200 cm.", material = "gen_ring", life = 0.35, from = 70, to = 200,
        ease = "out", color = L.tint(2.5, fade .. " * " .. fade) }),
    },
  })
end

-- `b06e_hit` (B06 真田幸村 炎牙: the flame fang projectile's hit, on the target; it also stuns). A biting flash: two
-- crossing fang streaks closing on the body, a red-orange burst and sparks, 0.4 s.
E.b06e_hit = function(L)
  local fade = L.FADE
  local function fang(name, rot)
    return L.emitter({ name = name, comment = "Fang streak at " .. rot .. " degrees.", material = "gen_streak", life = 0.14, dur = 0.5, camera = 50,
      spawn = { L.pos(0, 0, 95), ("float Particles.SpriteRotation = %s;"):format(rot) },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(30.0 * (1.0 - Particles.NormalizedAge), 210.0 * (1.0 - 0.5 * Particles.NormalizedAge)) * %s };"):format(L.S),
        L.color(L.rgb(3.6, 1.0, 0.15, fade)) } })
  end
  return L.system({
    name = "NS_gen_b06e_hit",
    comment = "B06 flame fang hit: dark core, two crossing fang streaks, fire burst, sparks, 0.4 s.",
    props = { "Color Tint = (1.0, 0.22, 0.03, 1.0)" },
    dur = 0.7,
    bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 320.0)",
    emitters = {
      L.glow({ name = "NE_Core", comment = "Dark core 150 cm.", material = "shade", life = 0.2, z = 95, camera = 45, from = 140, to = 160,
        sort = -1, color = L.rgb(0.0, 0.0, 0.04, "0.75 * " .. fade) }),
      fang("NE_FangA", "30.0"),
      fang("NE_FangB", "-30.0"),
      fire_burst(L, { count = 4, from = 60, to = 120, z = 95, life = { 0.3, 0.42 } }),
      L.sparks({ name = "NE_Sparks", comment = "12 sparks.", count = 12, z = 95, radius = 10, speed = { 300, 600 }, drag = 4.5,
        life = { 0.15, 0.3 }, size = { 7, 36 }, color = L.tint(5.0, fade), camera = 45 }),
    },
  })
end

-- `fx_respawn`: a hero returns (combat frame: dead -> alive), at the fountain. A column of cyan light coming down, a ring
-- opening at the feet and motes rising, 0.9 s.
E.fx_respawn = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_fx_respawn",
    comment = "Respawn: light column, opening ring, rising motes, 0.9 s.",
    props = { "Color Tint = (0.15, 0.75, 1.0, 1.0)" },
    dur = 1.2,
    bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 600.0)",
    emitters = {
      L.ground({ name = "NE_Shade", comment = "Dark disc 260 cm.", material = "shade", life = 0.8, from = 240, to = 280, z = 2, sort = -1,
        color = L.rgb(0, 0, 0, "0.5 * " .. fade) }),
      L.emitter({ name = "NE_Column", comment = "Column of light 120 x 520 cm, standing on the feet.", material = "gen_glow", life = 0.6,
        dur = 1.2, face = "velocity", camera = 25,
        spawn = { L.pos(0, 0, 250), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 1.0));" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(130.0 * (1.0 - 0.7 * Particles.NormalizedAge), 520.0) * %s };"):format(L.S),
          L.color(L.tint(2.2, fade)) } }),
      L.ground({ name = "NE_Ring", comment = "Ring 80 -> 320 cm.", material = "gen_ring", life = 0.6, from = 80, to = 320, ease = "out", z = 4,
        color = L.tint(3.0, fade) }),
      L.sparks({ name = "NE_Motes", comment = "20 motes rising.", count = 20, shape = "ring", radius = 80, z = 10, speed = { 20, 60 }, up = 450,
        drag = 1.5, life = { 0.5, 0.8 }, size = { 9, 50 }, color = L.tint(5.0, fade) }),
    },
  })
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Batch 2: statuses (looping on the unit until the status ends, AOmUnitActor::SyncStatusCue: on the root at world scale
-- 1, from the feet), the B06 flame fang flight, and the heavy ultimate hit.

-- A pulse that rises and falls over a particle's life (0 at birth and death, 1 halfway).
local PULSE = "sin(3.1416 * Particles.NormalizedAge)"

-- `fx_stun` and every package's *_stunned: three gold stars circling over the head, a halo ring and a soft glow, looping.
E.stun = function(L)
  local orbit = "(float(Particles.UniqueID) * 2.0944 + Particles.Age * 6.2832)"
  return L.system({
    name = "NS_gen_stun",
    comment = "Stun: three stars circling over the head, halo ring, soft glow; loops until the status ends.",
    props = { "Color Tint = (1.0, 0.75, 0.15, 1.0)" },
    loop = "Infinite", dur = 1.0,
    bounds = "box(-150.0, -150.0, 80.0, 150.0, 150.0, 260.0)",
    emitters = {
      L.glow({ name = "NE_Shade", comment = "Dark disc 130 cm behind the stars.", material = "shade", life = 0.5, rate = 4, loop = "Infinite",
        z = 165, from = 130, to = 130, sort = -1, color = L.rgb(0.0, 0.0, 0.0, "0.35 * " .. PULSE) }),
      L.emitter({ name = "NE_Stars", comment = "3 stars per second, each a full turn: a third of a turn apart they read as one ring of three.",
        material = "gen_star", life = 1.0, count = 3, dur = 1.0, loop = "Infinite",
        spawn = { L.pos(0, 0, 165), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = {
          ("Position Particles.Position = hlsl { float3(cos(%s) * 48.0, sin(%s) * 48.0, 165.0 + 8.0 * sin(2.0 * %s)) * %s };"):format(orbit, orbit, orbit, L.S),
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * (34.0 + 8.0 * sin(Particles.Age * 18.0)) * %s };"):format(L.S),
          L.color(L.tint(4.0, "1.0")) } }),
      L.ground({ name = "NE_Halo", comment = "Halo ring 70 -> 110 cm at head height, two pulses a second.", material = "gen_ring", life = 0.5,
        rate = 2, loop = "Infinite", z = 160, from = 70, to = 110, color = L.tint(2.2, PULSE) }),
      L.glow({ name = "NE_Glow", comment = "Soft glow 110 cm at the head.", material = "gen_glow", life = 0.5, rate = 4, loop = "Infinite",
        z = 165, from = 110, to = 110, color = L.tint(0.8, "0.6 * " .. PULSE) }),
    },
  })
end

-- Shield / guard statuses (`b06r_guard_glow`, `a07w_shield`): a shell of light round the body, a rim, a ground ring and
-- motes rising, looping.
E.guard = function(L)
  return L.system({
    name = "NS_gen_guard",
    comment = "Guard: shell of light round the body, rim, ground ring, rising motes; loops.",
    props = { "Color Tint = (1.0, 0.7, 0.2, 1.0)" },
    loop = "Infinite", dur = 1.0,
    bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
    emitters = {
      L.glow({ name = "NE_Shell", comment = "Shell 230 cm at the body, three overlapping pulses.", material = "gen_glow", life = 0.9, rate = 3.3,
        loop = "Infinite", z = 90, camera = 30, from = 220, to = 240, color = L.tint(0.7, "0.55 * " .. PULSE) }),
      L.glow({ name = "NE_Rim", comment = "Rim ring 200 -> 235 cm.", material = "gen_ring", life = 0.9, rate = 1.6, loop = "Infinite", z = 90,
        camera = 30, from = 200, to = 235, color = L.tint(1.8, "0.8 * " .. PULSE) }),
      L.ground({ name = "NE_Ground", comment = "Ground ring 170 -> 190 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite",
        from = 170, to = 190, color = L.tint(1.6, "0.7 * " .. PULSE) }),
      L.sparks({ name = "NE_Motes", comment = "8 motes a second rising round the body.", rate = 8, loop = "Infinite", shape = "ring", radius = 70,
        z = 10, speed = { 5, 20 }, up = 240, drag = 0.5, life = { 0.6, 0.9 }, size = { 7, 34 }, color = L.tint(4.0, L.FADE) }),
    },
  })
end

-- Empowering statuses (`b06w_rally_glow` rally, `a02e_bow_glow` haste, `b06r_cooldown_tint`): rings opening from the feet
-- and light streaks rising, looping. Lighter than the guard: it is on many units at once.
E.buff_aura = function(L)
  return L.system({
    name = "NS_gen_buff_aura",
    comment = "Empower: rings opening from the feet, rising streaks; loops.",
    props = { "Color Tint = (1.0, 0.35, 0.08, 1.0)" },
    loop = "Infinite", dur = 1.0,
    bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
    emitters = {
      L.ground({ name = "NE_Shade", comment = "Faint dark disc 180 cm.", material = "shade", life = 1.0, rate = 2, loop = "Infinite", z = 2,
        from = 180, to = 180, sort = -1, color = L.rgb(0, 0, 0, "0.3 * " .. PULSE) }),
      L.ground({ name = "NE_Ring", comment = "Ring 60 -> 210 cm, 1.4 a second.", material = "gen_ring", life = 0.7, rate = 1.4, loop = "Infinite",
        from = 60, to = 210, ease = "out", z = 4, color = L.tint(3.6, L.FADE) }),
      L.glow({ name = "NE_Body", comment = "Body glow 170 cm, pulsing.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", z = 80,
        camera = 30, from = 160, to = 180, color = L.tint(0.8, "0.6 * " .. PULSE) }),
      L.sparks({ name = "NE_Rise", comment = "14 streaks a second rising round the body.", rate = 14, loop = "Infinite", shape = "ring", radius = 55,
        z = 10, speed = { 5, 25 }, up = 420, drag = 1.0, life = { 0.4, 0.6 }, size = { 16, 110 }, color = L.tint(5.0, L.FADE) }),
    },
  })
end

-- Poison statuses (`a02w_poison_glow`): bubbles rising round the body, drops falling, a sickly glow, looping.
E.poison_status = function(L)
  return L.system({
    name = "NS_gen_poison_status",
    comment = "Poison: rising bubbles, falling drops, sickly glow; loops.",
    props = { "Color Tint = (0.25, 1.0, 0.1, 1.0)" },
    loop = "Infinite", dur = 1.0,
    bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
    emitters = {
      L.glow({ name = "NE_Shade", comment = "Dark violet core 160 cm at the body.", material = "shade", life = 0.8, rate = 2.5, loop = "Infinite",
        z = 90, camera = 30, from = 160, to = 160, sort = -1, color = L.rgb(0.04, 0.0, 0.06, "0.35 * " .. PULSE) }),
      L.glow({ name = "NE_Glow", comment = "Green glow 170 cm.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", z = 90,
        camera = 30, from = 170, to = 200, color = L.tint(1.0, "0.8 * " .. PULSE) }),
      L.emitter({ name = "NE_Bubbles", comment = "6 bubbles a second rising from the body.", material = "gen_ring", life = { 0.5, 0.8 }, rate = 6,
        loop = "Infinite", dur = 1.0, camera = 30,
        spawn = { L.pos(0, 0, 60), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 45.0);",
          "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 110.0));" },
        update = { "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(20.0, 46.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(L.tint(3.0, PULSE)) } }),
      L.emitter({ name = "NE_Drops", comment = "4 drops a second falling from the body.", material = "gen_glow", life = { 0.4, 0.6 }, rate = 4,
        loop = "Infinite", dur = 1.0, camera = 30,
        spawn = { L.pos(0, 0, 110), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 40.0);" },
        update = { "GravityForce(Gravity = (0.0, 0.0, -600.0));",
          "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
          ("Vector2 Particles.SpriteSize = hlsl { float2(24.0, 24.0) * %s };"):format(L.S),
          L.color(L.tint(3.0, L.FADE)) } }),
    },
  })
end

-- Frost statuses (`a34e_frost` slow, `a34r_frost` frostbite, `a34w_frozen` freeze): an icy ground disc, glints flashing
-- on the body, cold mist and snow drifting down, looping.
E.frost_status = function(L)
  return L.system({
    name = "NS_gen_frost_status",
    comment = "Frost: icy ground disc and ring, glints on the body, cold mist, falling snow; loops.",
    props = { "Color Tint = (0.35, 0.75, 1.0, 1.0)" },
    loop = "Infinite", dur = 1.0,
    bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
    emitters = {
      L.ground({ name = "NE_Ice", comment = "Icy disc 190 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 3,
        from = 190, to = 190, color = L.tint(1.3, "0.8 * " .. PULSE) }),
      L.ground({ name = "NE_Ring", comment = "Frost ring 175 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 4,
        from = 170, to = 180, color = L.tint(2.0, PULSE) }),
      L.glow({ name = "NE_Mist", comment = "Cold mist 200 cm at the legs.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 50,
        camera = 30, from = 190, to = 210, color = L.rgb(0.55, 0.75, 0.95, "0.35 * " .. PULSE) }),
      L.emitter({ name = "NE_Glints", comment = "6 glints a second flashing on the body.", material = "gen_star", life = 0.3, rate = 6,
        loop = "Infinite", dur = 1.0, camera = 30,
        spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 60.0);",
          "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 75.0 * %s * %s };"):format(PULSE, L.S),
          L.color(L.rgb(2.6, 3.2, 3.6, "1.0")) } }),
      L.sparks({ name = "NE_Snow", comment = "8 flakes a second drifting down round the body.", rate = 8, loop = "Infinite", shape = "ring", radius = 70,
        z = 200, speed = { 5, 20 }, up = -90, drag = 0.2, life = { 0.8, 1.2 }, size = { 14, 22 }, material = "gen_glow",
        color = L.tint(4.0, L.FADE) }),
    },
  })
end

-- `b06e_flame_bolt` (B06 真田幸村 炎牙: the fang's flight; on the projectile, turned toward its motion): a burning head
-- with a white-hot core, and fire and embers left behind in the world.
E.b06e_flame_bolt = function(L)
  return L.system({
    name = "NS_gen_b06e_flame_bolt",
    comment = "B06 flame fang flight: burning head, white-hot core, fire and embers trailing in the world; loops while it flies.",
    props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
    loop = "Infinite", dur = 1.0,
    bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
    emitters = {
      L.glow({ name = "NE_Head", comment = "Head glow 170 cm.", material = "gen_glow", life = 0.08, rate = 30, loop = "Infinite", z = 90,
        camera = 30, from = 170, to = 150, color = L.tint(2.6, "1.0") }),
      L.glow({ name = "NE_Core", comment = "White-hot core 90 cm.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", z = 90,
        camera = 30, from = 100, to = 70, spin = true, color = L.rgb(3.4, 2.4, 1.2, "1.0") }),
      L.emitter({ name = "NE_Trail", comment = "Fire left behind, 40 a second, shrinking.", material = "gen_flame", life = { 0.25, 0.35 }, rate = 40,
        loop = "Infinite", dur = 1.0, world = true,
        spawn = { L.pos(0, 0, 90), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 12.0);",
          "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));",
          "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = { "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(110.0, 30.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(L.rgb(1.7, 0.36, 0.05, "0.85 * " .. L.FADE)) } }),
      L.sparks({ name = "NE_Embers", comment = "Embers left behind, 25 a second.", rate = 25, loop = "Infinite", world = true, z = 90, radius = 15,
        speed = { 40, 140 }, up = 80, drag = 2.0, life = { 0.25, 0.45 }, size = { 6, 22 }, color = L.tint(5.0, L.FADE) }),
    },
  })
end

-- Heavy ultimate hit (`b06t_hit_shake`, `a07t_cleave`, and `b08w_hit_sound` in steel blue): two crossing cleave arcs, a
-- shock ring on the ground, a dark core and shards, 0.45 s. Bigger than fx_hit: the ultimate's blows must read as heavier.
E.heavy_hit = function(L)
  local fade = L.FADE
  local function cleave(name, rot, at)
    return L.emitter({ name = name, comment = "Cleave streak at " .. rot .. " degrees.", material = "gen_streak", life = 0.16, at = at, dur = 0.6,
      camera = 45, spawn = { L.pos(0, 0, 95), ("float Particles.SpriteRotation = %s;"):format(rot) },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(48.0 * (1.0 - Particles.NormalizedAge), 300.0 * saturate(Particles.Age / 0.04)) * %s };"):format(L.S),
        L.color(L.tint(3.5, fade)) } })
  end
  return L.system({
    name = "NS_gen_heavy_hit",
    comment = "Heavy hit: dark core, two crossing cleave arcs, flash, ground shock ring, shards, 0.45 s.",
    props = { "Color Tint = (1.0, 0.4, 0.06, 1.0)" },
    dur = 0.7,
    bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 320.0)",
    emitters = {
      L.glow({ name = "NE_Core", comment = "Dark core 190 cm.", material = "shade", life = 0.22, z = 95, camera = 45, from = 180, to = 200,
        sort = -1, color = L.rgb(0.02, 0.0, 0.02, "0.75 * " .. fade) }),
      cleave("NE_CleaveA", "50.0", 0),
      cleave("NE_CleaveB", "-40.0", 0.05),
      L.glow({ name = "NE_Flash", comment = "Flash 150 -> 230 cm.", material = "gen_glow", life = 0.14, z = 95, camera = 45, from = 150, to = 230,
        color = L.tint(2.0, fade) }),
      L.ground({ name = "NE_Shock", comment = "Shock ring 100 -> 340 cm.", material = "gen_ring", life = 0.4, from = 100, to = 340, ease = "out",
        color = L.tint(2.6, fade .. " * " .. fade) }),
      L.sparks({ name = "NE_Shards", comment = "18 shards.", count = 18, z = 95, radius = 12, speed = { 380, 800 }, drag = 4.0,
        life = { 0.2, 0.35 }, size = { 9, 48 }, color = L.tint(5.0, fade), camera = 45 }),
    },
  })
end

-- Batch 3: the rest of the default bot roster (effects_roster.lua).
require("fx_gen.effects_roster")(E)
-- Batch 9: variants of the nova and the buff aura (effects_variants.lua).
require("fx_gen.effects_variants")(E)
-- A07 本多忠勝 for the FlowHMR motion set: E red thunder, crit, D rouse, W unscathed, R strongest (effects_honda.lua).
require("fx_gen.effects_honda")(E)
-- A13 服部半藏 for the FlowHMR motion set: R smoke and hidden blade, W poof, D ambush and shadow, passive burst (effects_hanzo.lua).
require("fx_gen.effects_hanzo")(E)
-- B04 伊達政宗 for the FlowHMR motion set: Q flame dash and homing flame, W blaze, R matchlock shot and status (effects_date.lua).
require("fx_gen.effects_date")(E)
-- C16 果心居士 for the FlowHMR motion set: Q soul sever, W curse orb and curse, E onibi souls, R eight gates (effects_kashin.lua).
require("fx_gen.effects_kashin")(E)
-- B01 雜賀孫市 for the FlowHMR motion set: Q sniper, W muster, E ball hit, R three ranks (effects_saika.lua).
require("fx_gen.effects_saika")(E)
-- B06 真田幸村: W rally, E mind's eye, R greatest warrior, its hits and the army haste (effects_sanada.lua).
require("fx_gen.effects_sanada")(E)
-- C17 阿市: sakura light, petals, the aurora (effects_oichi.lua).
require("fx_gen.effects_oichi")(E)
-- B08 淺井長政: one-stroke iai, cold blue fang waves (effects_asai.lua).
require("fx_gen.effects_asai")(E)
-- B29 村上義清: the great axe that breaks the earth (effects_murakami.lua).
require("fx_gen.effects_murakami")(E)
-- A34 阿松: ice crystals, snow and cold mist (effects_omatsu.lua).
require("fx_gen.effects_omatsu")(E)
-- C15 玉子: arrows of starlight, the burst arrow's fire (effects_tamako.lua).
require("fx_gen.effects_tamako")(E)
-- A02 稻姬: scorpion venom and the wind (effects_inahime.lua).
require("fx_gen.effects_inahime")(E)
-- B27 兒島貞興 鬼武者：赤紅烈焰、投斧 (effects_kojima.lua).
require("fx_gen.effects_kojima")(E)
-- A01 德川家康 天下人：神光金、網、雷霆刃、三河軍旗 (effects_tokugawa.lua).
require("fx_gen.effects_tokugawa")(E)
-- A03 石川數正 蠱術：蠱蟲、蜘蛛化、蟲群 (effects_ishikawa.lua).
require("fx_gen.effects_ishikawa")(E)
-- A04 竹中重治 陰陽師：水式神、冰道、霜盾、吹雪 (effects_takenaka.lua).
require("fx_gen.effects_takenaka")(E)
-- A05 酒井忠次 四天王之首：血紅、三河金、反擊烈焰、假死、誓伐 (effects_sakai.lua).
require("fx_gen.effects_sakai")(E)
-- A06 井伊直政 赤備え：赤鬼、赤流星、怒焰、赤炎之怒 (effects_ii.lua).
require("fx_gen.effects_ii")(E)
-- A08 榊原康政 四天王：碎顱、怒嗥、剛毅大將 (effects_sakakibara.lua).
require("fx_gen.effects_sakakibara")(E)
-- A09 蜂須賀正勝 林：樹鬼、木化、林脈、深邃節觸 (effects_hachisuka.lua).
require("fx_gen.effects_hachisuka")(E)
-- A10 平手政秀 dedicated (effects_hirate.lua).
require("fx_gen.effects_hirate")(E)
-- A11 齋藤道三 dedicated (effects_saito.lua).
require("fx_gen.effects_saito")(E)
-- A12 大谷吉繼 dedicated (effects_otani.lua).
require("fx_gen.effects_otani")(E)
-- A14 前田利家 dedicated (effects_maeda.lua).
require("fx_gen.effects_maeda")(E)
-- A15 寧寧 dedicated (effects_nene.lua).
require("fx_gen.effects_nene")(E)
-- A16 鳥居元忠 dedicated (effects_torii.lua).
require("fx_gen.effects_torii")(E)
-- A17 佐佐成政 dedicated (effects_sassa.lua).
require("fx_gen.effects_sassa")(E)
-- A18 稻葉一鐵 dedicated (effects_inaba.lua).
require("fx_gen.effects_inaba")(E)
-- A19 黑田孝高 dedicated (effects_kuroda.lua).
require("fx_gen.effects_kuroda")(E)
-- A20 九鬼嘉隆 dedicated (effects_kuki.lua).
require("fx_gen.effects_kuki")(E)
-- A21 瑞龍院日秀 dedicated (effects_zuiryuin.lua).
require("fx_gen.effects_zuiryuin")(E)
-- A22 仙石秀久 dedicated (effects_sengoku.lua).
require("fx_gen.effects_sengoku")(E)
-- A23 宇喜多秀家 dedicated (effects_ukita.lua).
require("fx_gen.effects_ukita")(E)
-- A24 佐久間盛政 dedicated (effects_sakuma.lua).
require("fx_gen.effects_sakuma")(E)
-- A25 織田信長 dedicated (effects_nobunaga.lua).
require("fx_gen.effects_nobunaga")(E)
-- A26 濃姬 dedicated (effects_nohime.lua).
require("fx_gen.effects_nohime")(E)
-- A27 柴田勝家 dedicated (effects_shibata.lua).
require("fx_gen.effects_shibata")(E)
-- A28 羽柴秀吉 dedicated (effects_hideyoshi.lua).
require("fx_gen.effects_hideyoshi")(E)
-- A29 石田三成 dedicated (effects_ishida.lua).
require("fx_gen.effects_ishida")(E)
-- A30 丹羽長秀 dedicated (effects_niwa.lua).
require("fx_gen.effects_niwa")(E)
-- A31 森蘭丸 dedicated (effects_ranmaru.lua).
require("fx_gen.effects_ranmaru")(E)
-- A32 瀧川一益 dedicated (effects_takigawa.lua).
require("fx_gen.effects_takigawa")(E)
-- A33 本多正信 dedicated (effects_masanobu.lua).
require("fx_gen.effects_masanobu")(E)
-- A35 島左近 dedicated (effects_sakon.lua).
require("fx_gen.effects_sakon")(E)
-- A36 前野長康 dedicated (effects_maeno.lua).
require("fx_gen.effects_maeno")(E)
-- B02 風魔小太郎 dedicated (effects_fuma.lua).
require("fx_gen.effects_fuma")(E)
-- B03 齋藤朝信 dedicated (effects_tomonobu.lua).
require("fx_gen.effects_tomonobu")(E)
-- B05 毛利元就 dedicated (effects_motonari.lua).
require("fx_gen.effects_motonari")(E)
-- B07 足利義昭 dedicated (effects_yoshiaki.lua).
require("fx_gen.effects_yoshiaki")(E)
-- B09 真田昌幸 dedicated (effects_masayuki.lua).
require("fx_gen.effects_masayuki")(E)
-- B10 三好長慶 dedicated (effects_miyoshi.lua).
require("fx_gen.effects_miyoshi")(E)
-- B11 菊姬 dedicated (effects_kikuhime.lua).
require("fx_gen.effects_kikuhime")(E)
-- B12 山本勘助 dedicated (effects_kansuke.lua).
require("fx_gen.effects_kansuke")(E)
-- B13 百地三太夫 dedicated (effects_momochi.lua).
require("fx_gen.effects_momochi")(E)
-- B14 片倉景綱 dedicated (effects_katakura.lua).
require("fx_gen.effects_katakura")(E)
-- B15 今川義元 dedicated (effects_imagawa.lua).
require("fx_gen.effects_imagawa")(E)
-- B16 望月千代女 dedicated (effects_chiyome.lua).
require("fx_gen.effects_chiyome")(E)
-- B17 霧隱才藏 dedicated (effects_saizo.lua).
require("fx_gen.effects_saizo")(E)
-- B18 小井姬 dedicated (effects_koihime.lua).
require("fx_gen.effects_koihime")(E)
-- B19 宇佐美定滿 dedicated (effects_usami.lua).
require("fx_gen.effects_usami")(E)
-- B20 山縣昌景 dedicated (effects_yamagata.lua).
require("fx_gen.effects_yamagata")(E)
-- B21 馬場信房 dedicated (effects_baba.lua).
require("fx_gen.effects_baba")(E)
-- B22 太原雪齋 dedicated (effects_sessai.lua).
require("fx_gen.effects_sessai")(E)
-- B23 伊勢姬 dedicated (effects_isehime.lua).
require("fx_gen.effects_isehime")(E)
-- B24 秋山信友 dedicated (effects_akiyama.lua).
require("fx_gen.effects_akiyama")(E)
-- B25 本願寺顯如 dedicated (effects_kennyo.lua).
require("fx_gen.effects_kennyo")(E)
-- B26 大熊朝秀 dedicated (effects_okuma.lua).
require("fx_gen.effects_okuma")(E)
-- B28 松永久秀 dedicated (effects_matsunaga.lua).
require("fx_gen.effects_matsunaga")(E)
-- B30 柿崎景家 dedicated (effects_kakizaki.lua).
require("fx_gen.effects_kakizaki")(E)
-- B31 武田信玄 dedicated (effects_shingen.lua).
require("fx_gen.effects_shingen")(E)
-- B32 上杉謙信 dedicated (effects_kenshin.lua).
require("fx_gen.effects_kenshin")(E)
-- B33 最上義姬 dedicated (effects_yoshihime.lua).
require("fx_gen.effects_yoshihime")(E)
-- B34 武田勝賴 dedicated (effects_katsuyori.lua).
require("fx_gen.effects_katsuyori")(E)
-- B35 上泉信綱 dedicated (effects_nobutsuna.lua).
require("fx_gen.effects_nobutsuna")(E)
-- B36 直江兼續 dedicated (effects_kanetsugu.lua).
require("fx_gen.effects_kanetsugu")(E)
-- C01 明智光秀 dedicated (effects_mitsuhide.lua).
require("fx_gen.effects_mitsuhide")(E)
-- C02 明智秀滿 dedicated (effects_hidemitsu.lua).
require("fx_gen.effects_hidemitsu")(E)
-- C03 島津義弘 dedicated (effects_yoshihiro.lua).
require("fx_gen.effects_yoshihiro")(E)
-- C04 出雲阿國 dedicated (effects_okuni.lua).
require("fx_gen.effects_okuni")(E)
-- C05 前田慶次 dedicated (effects_keiji.lua).
require("fx_gen.effects_keiji")(E)
-- C06 石川五右衛門 dedicated (effects_goemon.lua).
require("fx_gen.effects_goemon")(E)
-- C07 立花道雪 dedicated (effects_dosetsu.lua).
require("fx_gen.effects_dosetsu")(E)
-- C08 加藤段藏 dedicated (effects_danzo.lua).
require("fx_gen.effects_danzo")(E)
-- C09 立花誾千代 dedicated (effects_ginchiyo.lua).
require("fx_gen.effects_ginchiyo")(E)
-- C10 香宗我部親泰 dedicated (effects_chikayasu.lua).
require("fx_gen.effects_chikayasu")(E)
-- C11 立花宗茂 dedicated (effects_muneshige.lua).
require("fx_gen.effects_muneshige")(E)
-- C12 大友宗麟 dedicated (effects_sorin.lua).
require("fx_gen.effects_sorin")(E)
-- C13 龍造寺隆信 dedicated (effects_takanobu.lua).
require("fx_gen.effects_takanobu")(E)
-- C14 齋藤義龍 dedicated (effects_yoshitatsu.lua).
require("fx_gen.effects_yoshitatsu")(E)
-- C25 茶茶 dedicated (effects_chacha.lua).
require("fx_gen.effects_chacha")(E)
-- Items batch 1 dedicated (effects_items_1.lua).
require("fx_gen.effects_items_1")(E)
-- C18～C24 dedicated (effects_c18_c24.lua).
require("fx_gen.effects_c18_c24")(E)

return E
