-- Batch 9: variants of the two shapes the rule-mapped cues fell back on most (fx_gen/auto.lua: nova 169, buff_aura 142),
-- so different heroes' skills in one match read apart. Same units and rules as effects.lua (hero centimetres scaled by
-- User.Scale, colour from Tint). auto.lua picks one by the cue's words, else by the hero.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local function sphere(r) return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(r) end
  local function ring(r) return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(r) end
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local function up(v) return ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(v) end
  local function drag(d) return ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(d) end

  -- -------------------------------------------------------------------------------------------------------------------
  -- One-shot variants of the nova.

  -- Pillar: a column of light erupting from the ground, streaks shooting up, ring at the feet, 0.7 s. Self buffs, a
  -- single target's blessing.
  E.nova_pillar = function(L)
    return L.system({
      name = "NS_gen_nova_pillar",
      comment = "Pillar: column of light erupting, streaks shooting up, ground ring, 0.7 s.",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)" },
      dur = 0.9,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 600.0)",
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Column 150 x 640 cm, rising out of the ground.", material = "gen_glow", life = 0.5, count = 1,
          face = "velocity", camera = 20,
          spawn = { L.pos(0, 0, 200), up(1.0) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(lerp(260.0, 120.0, Particles.NormalizedAge), lerp(260.0, 760.0, sqrt(Particles.NormalizedAge))) * %s };"):format(L.S),
            L.color(L.tint(3.0, L.FADE)) } }),
        L.glow({ name = "NE_Base", comment = "Flash at the base 300 cm.", material = "gen_glow", life = 0.25, z = 30, camera = 30, from = 300, to = 160,
          color = L.tint(2.6, L.FADE) }),
        L.ground({ name = "NE_Ring", comment = "Ground ring 80 -> 360 cm.", material = "gen_ring", life = 0.5, from = 80, to = 360, ease = "out",
          color = L.tint(3.0, L.FADE) }),
        L.sparks({ name = "NE_Up", comment = "18 streaks shooting up.", count = 18, shape = "ring", radius = 40, z = 10, speed = { 10, 40 }, up = 900,
          drag = 2.0, life = { 0.35, 0.55 }, size = { 12, 120 }, color = L.tint(4.5, L.FADE) }),
      },
    })
  end

  -- Shards: a flash and streaks thrown flat along the ground in every direction, a wide fast ring, 0.6 s. Wide areas,
  -- shockwaves, bursts.
  E.nova_shards = function(L)
    return L.system({
      name = "NS_gen_nova_shards",
      comment = "Shards: flash, streaks thrown flat outward, wide fast ground ring, dark scorch, 0.6 s.",
      props = { "Color Tint = (1.0, 0.5, 0.2, 1.0)" },
      dur = 0.8,
      bounds = "box(-450.0, -450.0, -20.0, 450.0, 450.0, 250.0)",
      emitters = {
        L.ground({ name = "NE_Scorch", comment = "Dark disc 260 cm.", material = "shade", life = 0.6, from = 200, to = 260, sort = -1,
          color = L.rgb(0, 0, 0, "0.45 * " .. L.FADE) }),
        L.glow({ name = "NE_Flash", comment = "Flash 80 -> 300 cm.", material = "gen_glow", life = 0.15, z = 40, camera = 30, from = 80, to = 300,
          color = L.tint(2.6, L.FADE) }),
        L.ground({ name = "NE_Ring", comment = "Ground ring 100 -> 420 cm, fast.", material = "gen_ring", life = 0.3, from = 100, to = 420, ease = "out",
          color = L.tint(3.2, L.FADE) }),
        L.sparks({ name = "NE_Shards", comment = "28 streaks thrown flat outward.", count = 28, shape = "ring", radius = 25, z = 25,
          speed = { 700, 1200 }, drag = 4.5, life = { 0.25, 0.45 }, size = { 14, 140 }, color = L.tint(5.0, L.FADE) }),
      },
    })
  end

  -- Fountain: motes thrown up and out from the feet like a spring, a soft glow, a ring, 0.9 s. Wind, water, spirits.
  E.nova_fountain = function(L)
    return L.system({
      name = "NS_gen_nova_fountain",
      comment = "Fountain: motes thrown up and out from the feet, glow, ground ring, 0.9 s.",
      props = { "Color Tint = (0.3, 0.8, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 400.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 140 -> 220 cm.", material = "gen_glow", life = 0.35, z = 70, camera = 30, from = 140, to = 220,
          color = L.tint(1.6, L.FADE) }),
        L.ground({ name = "NE_Ring", comment = "Ground ring 80 -> 260 cm.", material = "gen_ring", life = 0.5, from = 80, to = 260, ease = "out",
          color = L.tint(2.6, L.FADE) }),
        L.emitter({ name = "NE_Motes", comment = "30 round motes thrown up and out, falling back.", material = "gen_glow", life = { 0.6, 0.9 }, count = 30,
          camera = 20,
          spawn = { L.pos(0, 0, 20), ring(30),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 120.0, Maximum = 260.0));",
            up(650) },
          update = { "GravityForce(CoordinateSpace = World, Gravity = (0.0, 0.0, -1100.0));", drag(0.8), SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(30.0, 30.0) * (1.0 - Particles.NormalizedAge * 0.5) * %s };"):format(L.S),
            L.color(L.tint(3.6, L.FADE)) } }),
      },
    })
  end

  -- Petals: glints drifting down onto the spot from above, a soft flash, a ring, 1.0 s. Blessings, rain, stars.
  E.nova_petals = function(L)
    return L.system({
      name = "NS_gen_nova_petals",
      comment = "Petals: spinning glints drifting down from above, soft flash, ground ring, 1.0 s.",
      props = { "Color Tint = (1.0, 0.5, 0.8, 1.0)" },
      dur = 1.2,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 450.0)",
      emitters = {
        L.emitter({ name = "NE_Petals", comment = "26 spinning glints falling from 330 cm.", material = "gen_star", life = { 0.7, 1.0 }, count = 26,
          spawn = { L.pos(0, 0, 330), sphere(130), SPIN, up(-380) },
          update = { drag(0.4), SOLVE, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 220.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(34.0, 34.0) * %s * %s };"):format(PULSE, L.S),
            L.color(L.tint(3.6, "1.0")) } }),
        L.glow({ name = "NE_Flash", comment = "Soft flash 220 cm.", material = "gen_glow", life = 0.5, at = 0.3, z = 60, camera = 30, from = 160, to = 240,
          color = L.tint(1.4, PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ground ring 100 -> 240 cm.", material = "gen_ring", life = 0.6, at = 0.25, from = 100, to = 240, ease = "out",
          color = L.tint(2.6, L.FADE) }),
      },
    })
  end

  -- Pulse: a tight bright glint, a small ring and a few motes, 0.4 s. A single target, a mark, a tick.
  E.nova_pulse = function(L)
    return L.system({
      name = "NS_gen_nova_pulse",
      comment = "Pulse: tight glint, small rim ring, a few motes, 0.4 s.",
      props = { "Color Tint = (0.75, 0.4, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 250.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Glint 150 -> 40 cm.", material = "gen_star", life = 0.25, z = 100, camera = 45, from = 150, to = 40, spin = true,
          color = L.tint(3.4, L.FADE) }),
        L.glow({ name = "NE_Rim", comment = "Rim ring 40 -> 170 cm.", material = "gen_ring", life = 0.25, z = 100, camera = 45, from = 40, to = 170,
          color = L.tint(2.6, L.FADE) }),
        L.sparks({ name = "NE_Motes", comment = "10 motes.", count = 10, z = 100, radius = 10, speed = { 200, 420 }, drag = 4.0, camera = 45,
          life = { 0.2, 0.35 }, size = { 8, 30 }, color = L.tint(4.5, L.FADE) }),
      },
    })
  end

  -- -------------------------------------------------------------------------------------------------------------------
  -- Looping variants of the buff aura (on the unit's root, from the feet).

  -- Halo: a ring of light floating over the head, glints falling from it, faint body glow. Blessings, divine favour.
  E.aura_halo = function(L)
    return L.system({
      name = "NS_gen_aura_halo",
      comment = "Halo: ring floating over the head, glints falling from it, faint body glow; loops.",
      props = { "Color Tint = (1.0, 0.85, 0.4, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 280.0)",
      emitters = {
        L.ground({ name = "NE_Halo", comment = "Halo 80 cm at 205 cm, steady.", material = "gen_ring", life = 0.6, rate = 4, loop = "Infinite", z = 205,
          from = 78, to = 84, color = L.tint(3.4, PULSE) }),
        L.sparks({ name = "NE_Fall", comment = "8 glints a second falling from the halo.", rate = 8, loop = "Infinite", shape = "ring", radius = 38, z = 200,
          speed = { 2, 8 }, up = -150, drag = 0.3, life = { 0.6, 0.9 }, size = { 6, 22 }, color = L.tint(4.0, L.FADE) }),
        L.glow({ name = "NE_Body", comment = "Faint body glow 150 cm.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", z = 90,
          camera = 30, from = 140, to = 160, color = L.tint(0.7, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- Motes: soft lights drifting round the body and a soft body glow (no ring: vfx shape inventory 2026-11-12). Spirits,
  -- calm and lasting buffs; also every buff's own cue, fx_buff_generic.
  E.aura_motes = function(L)
    return L.system({
      name = "NS_gen_aura_motes",
      comment = "Motes: soft lights drifting round the body, soft body glow; loops.",
      props = { "Color Tint = (0.4, 0.9, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Motes", comment = "14 motes a second drifting up round the body.", material = "gen_glow", life = { 1.0, 1.5 }, rate = 14,
          loop = "Infinite", camera = 25,
          spawn = { L.pos(0, 0, 70), sphere(75),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 10.0, Maximum = 30.0));",
            up(45) },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(22.0, 22.0) * %s * %s };"):format(PULSE, L.S), L.color(L.tint(2.2, PULSE)) } }),
        L.glow({ name = "NE_Body", comment = "Soft glow 150 cm on the body, pulsing.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 100, camera = 30,
          from = 145, to = 155, color = L.tint(0.6, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- Flame: wisps rising off the body like a fire of the tint's colour, a dark disc at the feet. Rage, power, strength.
  E.aura_flame = function(L)
    return L.system({
      name = "NS_gen_aura_flame",
      comment = "Flame: wisps rising off the body in the tint's colour, dark disc at the feet; loops.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 320.0)",
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Faint dark disc 170 cm.", material = "shade", life = 1.0, rate = 2, loop = "Infinite", z = 2,
          from = 170, to = 170, sort = -1, color = L.rgb(0, 0, 0, "0.35 * " .. PULSE) }),
        L.emitter({ name = "NE_Wisps", comment = "22 wisps a second rising off the body.", material = "gen_flame", life = { 0.6, 0.9 }, rate = 22,
          loop = "Infinite", camera = 25, face = "velocity",
          spawn = { L.pos(0, 0, 30), ring(45), SPIN, up(460) },
          update = { drag(0.6), SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(46.0, 130.0) * (1.0 - Particles.NormalizedAge * 0.7) * %s };"):format(L.S),
            L.color(L.tint(2.4, L.FADE)) } }),
      },
    })
  end

  -- Sigil: a slowly turning star mark and ring on the ground under the unit, dots rising from it. Stances, fields.
  E.aura_sigil = function(L)
    return L.system({
      name = "NS_gen_aura_sigil",
      comment = "Sigil: star mark and ring on the ground under the unit, dots rising; loops.",
      props = { "Color Tint = (0.6, 0.45, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 220.0)",
      emitters = {
        L.ground({ name = "NE_Mark", comment = "Star mark 190 cm, pulsing.", material = "gen_star", life = 1.0, rate = 2, loop = "Infinite", z = 3,
          from = 185, to = 195, rot = "hlsl { Particles.MaterialRandom * 360.0 }", color = L.tint(3.0, PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 220 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 4, from = 215, to = 225,
          color = L.tint(2.4, PULSE) }),
        L.sparks({ name = "NE_Dots", comment = "8 dots a second rising from the mark.", rate = 8, loop = "Infinite", shape = "ring", radius = 80, z = 5,
          speed = { 2, 8 }, up = 220, drag = 0.5, life = { 0.5, 0.8 }, size = { 8, 30 }, color = L.tint(4.0, L.FADE) }),
      },
    })
  end

  -- Sparkle: glints twinkling round the body. Focus, luck, keen eyes, quickness.
  E.aura_sparkle = function(L)
    return L.system({
      name = "NS_gen_aura_sparkle",
      comment = "Sparkle: glints twinkling round the body; loops.",
      props = { "Color Tint = (1.0, 0.95, 0.5, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Glints", comment = "16 glints a second round the body.", material = "gen_star", life = { 0.35, 0.55 }, rate = 16,
          loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 95), sphere(80), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(56.0, 56.0) * %s * %s };"):format(PULSE, L.S), L.color(L.tint(5.0, "1.0")) } }),
        L.glow({ name = "NE_Body", comment = "Faint body glow 150 cm.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", z = 90,
          camera = 30, from = 140, to = 160, color = L.tint(0.6, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- -------------------------------------------------------------------------------------------------------------------
  -- Spikes (`a25e_spikes` Oda's calamity thorns): blades of the tint's colour shooting out of the ground over the area
  -- and stopping short, a dark scorch, a crack ring and dust, 0.8 s.
  local function spikes(L, name, k)
    local function r(v) return v * k end
    return L.system({
      name = name,
      comment = "Spikes: blades shooting out of the ground and stopping short, dark scorch, crack ring, dust, 0.8 s.",
      props = { "Color Tint = (1.0, 0.15, 0.2, 1.0)" },
      dur = 1.0,
      bounds = ("box(%.1f, %.1f, -20.0, %.1f, %.1f, 400.0)"):format(-r(300), -r(300), r(300), r(300)),
      emitters = {
        L.ground({ name = "NE_Scorch", comment = "Dark disc 300 cm.", material = "shade", life = 0.8, from = r(260), to = r(300), sort = -1,
          color = L.rgb(0, 0, 0, "0.55 * " .. L.FADE) }),
        L.ground({ name = "NE_Crack", comment = "Crack ring 120 -> 320 cm.", material = "gen_ring", life = 0.35, from = r(120), to = r(320), ease = "out",
          color = L.tint(3.0, L.FADE) }),
        L.sparks({ name = "NE_Spikes", comment = "14 blades shooting up over the area, stopped by heavy drag.", count = math.floor(14 * k), shape = "ring", radius = r(110),
          z = 0, speed = { 0, 40 }, up = 1500, drag = 9.0, life = { 0.45, 0.6 }, size = { 55, 240 }, color = L.tint(3.6, "1.0 - Particles.NormalizedAge * Particles.NormalizedAge") }),
        L.sparks({ name = "NE_Core", comment = "6 tall blades in the middle.", count = math.floor(6 * k), shape = "ring", radius = r(40), z = 0, speed = { 0, 20 },
          up = 2000, drag = 9.0, life = { 0.5, 0.65 }, size = { 70, 330 }, color = k > 1 and L.tint(3.2, "1.0 - Particles.NormalizedAge * Particles.NormalizedAge")
            or L.rgb(2.6, 2.2, 2.2, "1.0 - Particles.NormalizedAge * Particles.NormalizedAge") }),
        L.emitter({ name = "NE_Dust", comment = "8 dust puffs.", material = "gen_smoke", life = { 0.5, 0.8 }, count = math.floor(8 * k), sort = -1,
          spawn = { L.pos(0, 0, 20), ring(r(90)), SPIN, up(60) },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 140.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.rgb(0.15, 0.08, 0.08, "0.6 * " .. L.FADE)) } }),
      },
    })
  end
  E.spikes = function(L) return spikes(L, "NS_gen_spikes", 1) end
  -- Wide spikes: the same over a 600-unit cast round the caster (德川 E 雷霆刃), 2.6x the spread and count.
  E.spikes_wide = function(L) return spikes(L, "NS_gen_spikes_wide", 2.6) end

  -- Channel (`fx_channel`, #17): while a unit channels, motes drawn in from a ring round it to the body and a pulsing
  -- glow; the cyan ring growing with the progress stays (UOmCombatVisualSubsystem::SetChannel). Loops until it ends.
  E.channel = function(L)
    return L.system({
      name = "NS_gen_channel",
      comment = "Channel: motes drawn in from a ring to the body, pulsing body glow; loops.",
      props = { "Color Tint = (0.3, 1.0, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Inward", comment = "24 motes a second drawn in from a 150 cm ring.", material = "gen_streak", life = 0.45, rate = 24,
          loop = "Infinite", face = "velocity",
          spawn = { L.pos(0, 0, 60), ring(150),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = -330.0, Maximum = -290.0));",
            up(60) },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, 60.0) * %s * %s };"):format(PULSE, L.S), L.color(L.tint(4.4, PULSE)) } }),
        L.glow({ name = "NE_Body", comment = "Body glow 130 cm, pulsing.", material = "gen_glow", life = 0.6, rate = 3, loop = "Infinite", z = 90,
          camera = 30, from = 110, to = 150, color = L.tint(1.4, PULSE) }),
        L.glow({ name = "NE_Core", comment = "Bright core 50 cm at the chest.", material = "gen_star", life = 0.3, rate = 6, loop = "Infinite", z = 110,
          camera = 40, from = 60, to = 30, spin = true, color = L.tint(3.0, PULSE) }),
      },
    })
  end
end
