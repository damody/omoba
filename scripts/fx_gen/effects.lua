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
        color = L.rgb(0, 0, 0, "0.55 * " .. fade) }),
      L.ground({ name = "NE_Ring", comment = "Main ring 110 -> 300 cm, eased out.", material = "gen_ring", life = 0.38,
        from = 110, to = 300, ease = "out", z = 4, color = L.tint(3.0, fade .. " * " .. fade) }),
      L.ground({ name = "NE_RingInner", comment = "Thin inner ring 60 -> 200 cm, 0.06 s later.", material = "gen_ring",
        life = 0.3, at = 0.06, from = 60, to = 200, ease = "out", z = 5, color = L.tint(4.0, fade) }),
      L.glow({ name = "NE_Flash", comment = "Body flash 150 -> 210 cm at the body centre, 0.14 s.", material = "gen_glow",
        life = 0.14, z = 90, camera = 90, from = 150, to = 210, color = L.tint(1.6, fade) }),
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
        life = 0.12, z = 95, camera = 90, from = 110, to = 130, sort = -1, color = L.rgb(0.02, 0.0, 0.0, "0.55 * " .. fade) }),
      L.glow({ name = "NE_Flash", comment = "Warm flash 90 -> 140 cm, 0.08 s.", material = "gen_glow", life = 0.08, z = 95,
        from = 90, to = 140, color = L.tint(2.2, fade) }),
      L.glow({ name = "NE_Star", comment = "Star 100 cm, random turn.", material = "gen_star", life = 0.09, z = 95, camera = 90, from = 100,
        to = 60, spin = true, color = L.tint(3.0, fade) }),
      L.glow({ name = "NE_Snap", comment = "Snap ring 40 -> 150 cm.", material = "gen_ring", life = 0.16, z = 95, camera = 90, from = 40,
        to = 150, color = L.tint(2.5, fade .. " * " .. fade) }),
      L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 95, camera = 90, radius = 8, speed = { 250, 520 }, drag = 5.0,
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
        dur = 0.35, face = "velocity", camera = 90,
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
      L.glow({ name = "NE_Burst", comment = "Burst 80 -> 160 cm.", material = "gen_glow", life = 0.12, z = 90, camera = 90, from = 80, to = 160,
        color = L.tint(2.0, fade) }),
      L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 90, camera = 90, radius = 10, speed = { 200, 450 }, drag = 4.0,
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
    return L.emitter({ name = name, comment = "Cut at " .. rot .. " degrees.", material = "gen_streak", life = 0.16, at = at, dur = 0.5, camera = 100,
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
      L.glow({ name = "NE_Core", comment = "Dark core 170 cm.", material = "shade", life = 0.18, z = 95, camera = 90, from = 160, to = 180,
        sort = -1, color = L.rgb(0.03, 0.0, 0.0, "0.6 * " .. fade) }),
      cut("NE_Cut1", "45.0", 0),
      cut("NE_Cut2", "-45.0", 0.03),
      L.glow({ name = "NE_Star", comment = "Gold star 200 cm.", material = "gen_star", life = 0.14, z = 95, camera = 90, from = 200, to = 120,
        spin = true, color = L.tint(3.0, fade) }),
      L.glow({ name = "NE_Ring", comment = "Ring 60 -> 260 cm.", material = "gen_ring", life = 0.22, z = 95, camera = 90, from = 60, to = 260,
        color = L.tint(2.5, fade .. " * " .. fade) }),
      L.sparks({ name = "NE_Sparks", comment = "16 gold sparks.", count = 16, z = 95, camera = 90, radius = 10, speed = { 350, 750 }, drag = 4.0,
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
    count = o.count or 6, dur = 1.0, camera = 90,
    spawn = { L.pos(0, 0, o.z or 90),
      ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(o.radius or 35)),
      ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));")
        :format(L.num(o.speed and o.speed[1] or 60), L.num(o.speed and o.speed[2] or 180)),
      "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));",
      "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
    update = { "Drag(UseLinearDrag = true, Drag = 2.5, IgnoreMass = true);",
      "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from or 70), L.num(o.to or 130), L.S),
      L.color(L.rgb(2.4, 0.75, 0.12, "0.85 * saturate(3.0 * " .. fade .. ")")) } })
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
      L.glow({ name = "NE_Core", comment = "Dark core 130 cm.", material = "shade", life = 0.18, z = 90, camera = 90, from = 120, to = 140,
        sort = -1, color = L.rgb(0.02, 0.0, 0.03, "0.6 * " .. fade) }),
      L.glow({ name = "NE_Splash", comment = "Green splash 100 -> 170 cm.", material = "gen_glow", life = 0.16, z = 90, camera = 90,
        from = 100, to = 170, color = L.tint(1.8, fade) }),
      L.glow({ name = "NE_Rim", comment = "Violet rim ring 50 -> 170 cm.", material = "gen_ring", life = 0.2, z = 90, camera = 90,
        from = 50, to = 170, color = L.rgb(0.6, 0.05, 1.4, fade .. " * " .. fade) }),
      L.emitter({ name = "NE_Drops", comment = "12 droplets thrown and falling.", material = "gen_glow", life = { 0.35, 0.5 }, count = 12,
        dur = 1.0, camera = 60,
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

-- `a07r_crit` (A07 本多忠勝 蜻蛉切: the crit chance on the attack windup, on the caster facing its target). A spear
-- thrust of red-gold light far ahead, a flare at the tip and a burst of shards, 0.35 s.
E.a07r_crit = function(L)
  local fade = L.FADE
  return L.system({
    name = "NS_gen_a07r_crit",
    comment = "A07 crit thrust: long red-gold spear streak ahead, tip flare, shards, 0.35 s.",
    props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
    dur = 0.5,
    bounds = "box(-100.0, -200.0, -20.0, 450.0, 200.0, 260.0)",
    emitters = {
      L.emitter({ name = "NE_Spear", comment = "Spear streak 380 cm along +X, flat.", material = "gen_streak", life = 0.18, dur = 0.5, camera = 60,
        face = "axis",
        spawn = { L.pos(180, 0, 100), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);", "Vector Particles.SpriteAlignment = (1.0, 0.0, 0.0);" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(70.0 * (1.0 - 0.5 * Particles.NormalizedAge), 380.0 * saturate(Particles.Age / 0.05)) * %s };"):format(L.S),
          L.color(L.tint(4.0, fade)) } }),
      L.emitter({ name = "NE_SpearChain", comment = "The thrust as a chain of 10 short segments from 40 to 400 cm ahead (a long sprite is a hairline seen along it).",
        material = "gen_glow", life = 0.2, count = 10, dur = 0.5, camera = 60,
        spawn = { ("Position Particles.Position = hlsl { float3(40.0 + 360.0 * Particles.MaterialRandom, 0.0, 100.0) * %s };"):format(L.S) },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(85.0, 30.0, Particles.NormalizedAge) * saturate((Particles.Age * 2400.0 - Particles.Position.x / %s + 40.0) / 40.0) * %s };"):format(L.S, L.S),
          L.color(L.tint(3.0, fade)) } }),
      L.glow({ name = "NE_Tip", comment = "Tip flare 160 cm at 370 cm ahead.", material = "gen_star", life = 0.14, at = 0.04, x = 370, z = 100,
        camera = 60, from = 170, to = 90, spin = true, color = L.rgb(3.5, 1.8, 0.3, fade) }),
      L.sparks({ name = "NE_Shards", comment = "14 shards from the tip.", count = 14, z = 100, radius = 10, speed = { 300, 700 }, drag = 4.0,
        at = 0.04, life = { 0.18, 0.3 }, size = { 8, 40 }, color = L.tint(5.0, fade), camera = 60 }),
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
      L.glow({ name = "NE_Core", comment = "Dark core 140 cm.", material = "shade", life = 0.2, z = 90, camera = 90, from = 130, to = 150,
        sort = -1, color = L.rgb(0.03, 0.0, 0.05, "0.6 * " .. fade) }),
      fire_burst(L, { count = 6, from = 70, to = 140 }),
      L.sparks({ name = "NE_Embers", comment = "14 embers.", count = 14, z = 90, radius = 20, speed = { 200, 480 }, up = 150, drag = 3.0,
        life = { 0.25, 0.45 }, size = { 7, 32 }, color = L.tint(5.0, fade), camera = 90 }),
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
    return L.emitter({ name = name, comment = "Fang streak at " .. rot .. " degrees.", material = "gen_streak", life = 0.14, dur = 0.5, camera = 100,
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
      L.glow({ name = "NE_Core", comment = "Dark core 150 cm.", material = "shade", life = 0.2, z = 95, camera = 90, from = 140, to = 160,
        sort = -1, color = L.rgb(0.0, 0.0, 0.04, "0.6 * " .. fade) }),
      fang("NE_FangA", "30.0"),
      fang("NE_FangB", "-30.0"),
      fire_burst(L, { count = 4, from = 60, to = 120, z = 95, life = { 0.3, 0.42 } }),
      L.sparks({ name = "NE_Sparks", comment = "12 sparks.", count = 12, z = 95, radius = 10, speed = { 300, 600 }, drag = 4.5,
        life = { 0.15, 0.3 }, size = { 7, 36 }, color = L.tint(5.0, fade), camera = 90 }),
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
        dur = 1.2, face = "velocity", camera = 40,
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

return E
