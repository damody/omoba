-- A23 宇喜多秀家's own effects (docs/character_pipeline/packages/ukita_hideie/v3.lua): 「備前的鬼術師」, a sorcerer
-- of demon arts: a blood curse that bursts, a soul chain bound to a ward, falling ghost fire and the forbidden flame
-- of Yomi. Crimson violet for the blood curse and chain, teal ghost fire for the meteors, pale underworld blue-white
-- for the Yomi flame. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is
-- R * 100 / 78 hero centimetres. The curse's stun keeps the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local CURSE = { 2.4, 0.3, 1.1 }
  local GHOST = { 0.4, 2.3, 1.7 }
  local YOMI = { 1.6, 2.1, 2.7 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  -- Rising flame tongues of colour `col`: o name, comment, rate/count, loop, dur, z, shape, up, size {from, to}, life, k.
  local function flames(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_flame", life = o.life or { 0.4, 0.6 }, rate = o.rate, count = o.count, loop = o.loop, dur = o.dur,
      camera = 20, spawn = { L.pos(0, 0, o.z or 20), o.shape, ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 150)) },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.size[1]), L.num(o.size[2]), L.S),
        L.color(c(o.col, o.k or 0.9, PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a23w_inject` (Q 惡血咒 cast on the target). The curse goes in: a crimson-violet flash, a ring snapping in and
  -- dark blood drops; 0.4 s.
  E.a23w_inject = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a23w_inject",
      comment = "A23 Q blood curse cast: crimson-violet flash, ring snapping in, blood drops, 0.4 s.",
      props = { "Color Tint = (1.0, 0.15, 0.45, 1.0)" },
      dur = 0.7,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Crimson-violet flash 130 cm.", material = "gen_glow", life = 0.18, z = 110, camera = 40, from = 100, to = 140, color = c(CURSE, 0.9, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 200 -> 70 cm.", material = "gen_ring", life = 0.3, from = 200, to = 70, ease = "out", z = 4, color = c(CURSE, 1.0, fade) }),
        L.sparks({ name = "NE_Drops", comment = "8 blood drops.", count = 8, z = 110, radius = 25, speed = { 60, 150 }, up = -40, drag = 1.5, life = { 0.25, 0.45 }, size = { 5, 24 },
          color = c(CURSE, 1.3, fade), camera = 30 }),
      },
    })
  end

  -- `a23w_burst` (the curse bursts after the delay; stuns within 300 when the target was soul-bound). A blood
  -- eruption: a crimson flash, a ring to the real 300 edge, a dark sigil and blood thrown up; 0.6 s.
  E.a23w_burst = function(L)
    local fade = L.FADE
    local r = radius(300)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a23w_burst",
      comment = "A23 Q curse burst: crimson flash, ring to the 300 edge, dark sigil, blood thrown up, 0.6 s.",
      props = { "Color Tint = (1.0, 0.15, 0.45, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Crimson flash 220 cm.", material = "gen_glow", life = 0.18, z = 90, camera = 40, from = 160, to = 240, color = c(CURSE, 0.9, fade) }),
        L.emitter({ name = "NE_Sigil", comment = "Dark curse sigil 0.6 of the edge.", material = "gen_arcane", life = 0.6, count = 1, dur = 0.9, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 0.6), L.S), L.color(c(CURSE, 0.8, PULSE)) } }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.28, from = 80, to = edge, ease = "out", z = 6, color = c(CURSE, 0.9, fade) }),
        L.sparks({ name = "NE_Blood", comment = "14 blood streaks thrown up.", count = 14, z = 30, shape = "ring", radius = 30, speed = { 150, 350 }, up = 450, drag = 2.0, life = { 0.3, 0.5 },
          size = { 6, 40 }, color = c(CURSE, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a23e_chain` (W 靈魂鎖縛 on the bound enemy). Soul-chained: crimson-violet shackle rings turning round its waist
  -- and its feet, chain glints; loops.
  E.a23e_chain = function(L)
    return L.system({
      name = "NS_gen_a23e_chain",
      comment = "A23 W soul bind: crimson-violet shackle rings round its waist and feet, chain glints; loops.",
      props = { "Color Tint = (1.0, 0.15, 0.45, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Waist", comment = "Shackle ring 120 cm at the waist.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = 115, to = 125, z = 90,
          color = c(CURSE, 1.0, "0.7 * " .. PULSE) }),
        L.ground({ name = "NE_Feet", comment = "Shackle ring 140 cm at the feet.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = 135, to = 145, z = 4,
          color = c(CURSE, 0.9, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Links", comment = "6 chain glints a second round it.", rate = 6, loop = "Infinite", z = 90, shape = "ring", radius = 60, speed = { 20, 50 }, up = 0, drag = 1.0,
          life = { 0.3, 0.5 }, size = { 6, 24 }, material = "gen_star", color = c(CURSE, 1.3, L.FADE), camera = 30 }),
      },
    })
  end

  -- `a23e_ward` (the ward the chain is bound to, at where he stood, for the bind's duration). A crimson-violet seal on
  -- the ground turning slowly, a soft glow and motes rising; loops.
  E.a23e_ward = function(L)
    return L.system({
      name = "NS_gen_a23e_ward",
      comment = "A23 W soul ward: crimson-violet seal turning on the ground, soft glow, motes rising; loops.",
      props = { "Color Tint = (1.0, 0.15, 0.45, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Seal", comment = "Seal 220 cm.", material = "gen_arcane", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 45.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 220.0 * %s };"):format(L.S), L.color(c(CURSE, 1.0, "0.8 * " .. PULSE)) } }),
        L.glow({ name = "NE_Glow", comment = "Soft glow 120 cm.", material = "gen_glow", life = 0.8, rate = 2, loop = "Infinite", z = 60, camera = 20, from = 110, to = 130, color = c(CURSE, 0.5, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "6 motes a second rising.", rate = 6, loop = "Infinite", z = 10, shape = "ring", radius = 70, speed = { 5, 15 }, up = 180, drag = 1.0,
          life = { 0.6, 0.9 }, size = { 6, 26 }, color = c(CURSE, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- `a23e_chain_break` (the bind was purged: the chain snaps). Shards of the chain flung out and a flash; 0.4 s.
  E.a23e_break = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a23e_break",
      comment = "A23 W chain break: crimson-violet flash, chain shards flung out, 0.4 s.",
      props = { "Color Tint = (1.0, 0.15, 0.45, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 140 cm.", material = "gen_glow", life = 0.15, z = 90, camera = 40, from = 100, to = 150, color = c(CURSE, 0.9, fade) }),
        L.sparks({ name = "NE_Shards", comment = "12 chain shards.", count = 12, z = 90, radius = 40, speed = { 250, 500 }, up = 60, drag = 2.5, life = { 0.2, 0.35 }, size = { 6, 30 },
          material = "gen_star", color = c(CURSE, 1.4, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a23r_meteor_rain` (E 墜火 channel: one wave of ghost fire falling into a 350 area, repeated while he channels).
  -- Lean: six teal ghost-fire streaks falling into the area, a ring to the real 350 edge and ghost flames licking
  -- up; 0.8 s.
  E.a23r_meteors = function(L)
    local fade = L.FADE
    local r = radius(350)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a23r_meteors",
      comment = "A23 E falling fire wave: 6 ghost-fire streaks falling into the area, ring to the 350 edge, ghost flames, 0.8 s; lean.",
      props = { "Color Tint = (0.25, 1.0, 0.75, 1.0)" },
      dur = 1.1,
      bounds = ("box(%s, %s, -20.0, %s, %s, 700.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Fall", comment = "6 ghost-fire streaks falling from 600 cm.", material = "gen_streak", life = 0.3, count = 6, dur = 1.1, camera = 20, face = "velocity",
          spawn = { L.pos(0, 0, 600), disc(L, r * 0.7), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -2000.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 240.0) * %s };"):format(L.S), L.color(c(GHOST, 1.2, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.3, at = 0.28, from = 80, to = edge, ease = "out", z = 5, color = c(GHOST, 0.8, fade) }),
        flames(L, { name = "NE_Flames", comment = "10 ghost flame tongues across the area.", count = 10, dur = 1.1, z = 15, shape = disc(L, r * 0.75), up = 140, size = { 110, 50 }, col = GHOST }),
      },
    })
  end

  -- `a23r_burn_fx` (墜火燃燒, stackable). Small teal ghost flames at the feet; loops, lean.
  E.a23r_burn = function(L)
    return L.system({
      name = "NS_gen_a23r_burn",
      comment = "A23 E ghost-fire burn: small teal ghost flames at the feet, embers; loops, lean.",
      props = { "Color Tint = (0.25, 1.0, 0.75, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        flames(L, { name = "NE_Flames", comment = "8 ghost flame tongues a second.", rate = 8, loop = "Infinite", z = 15, shape = ring(L, 35), up = 130, size = { 60, 25 }, col = GHOST }),
        L.sparks({ name = "NE_Embers", comment = "4 embers a second.", rate = 4, loop = "Infinite", z = 60, radius = 35, speed = { 10, 30 }, up = 150, drag = 1.0, life = { 0.4, 0.6 },
          size = { 4, 18 }, color = c(GHOST, 1.3, L.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a23t_cast` (R 黃泉之焰 cast on the target). The gate of Yomi opens on it: a pale underworld pillar, a dark ring
  -- and pale wisps; 0.8 s.
  E.a23t_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a23t_cast",
      comment = "A23 R yomi flame cast: pale underworld pillar, ring, pale wisps rising, 0.8 s.",
      props = { "Color Tint = (0.6, 0.8, 1.0, 1.0)" },
      dur = 1.1,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 520.0)",
      emitters = {
        L.emitter({ name = "NE_Pillar", comment = "Pale pillar 200 x 440 cm.", material = "gen_streak", life = 0.5, count = 1, dur = 1.1, camera = 20, face = "axis", spawn = { L.pos(0, 0, 220) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(200.0 * (1.0 - 0.6 * Particles.NormalizedAge), 440.0) * %s };"):format(L.S), L.color(c(YOMI, 1.0, PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 260 cm.", material = "gen_shock", life = 0.35, from = 60, to = 260, ease = "out", z = 5, color = c(YOMI, 0.8, fade) }),
        flames(L, { name = "NE_Wisps", comment = "12 pale flame wisps rising.", count = 12, dur = 1.1, z = 20, shape = ring(L, 50), up = 260, size = { 90, 40 }, col = YOMI }),
      },
    })
  end

  -- `a23t_burn_fx` (黃泉之焰: silenced, muted, broken and burning for 6 s). Burning in Yomi's flame: pale underworld
  -- flames wrapping the body, dark violet mist at the feet and pale motes; loops.
  E.a23t_yomi = function(L)
    return L.system({
      name = "NS_gen_a23t_yomi",
      comment = "A23 R yomi flame: pale underworld flames wrapping the body, dark violet mist at the feet, pale motes; loops.",
      props = { "Color Tint = (0.6, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 320.0)",
      emitters = {
        flames(L, { name = "NE_Flames", comment = "16 pale flame tongues a second on the body.", rate = 16, loop = "Infinite", z = 30, shape = ring(L, 35), up = 180, size = { 90, 40 }, col = YOMI }),
        L.emitter({ name = "NE_Mist", comment = "4 dark violet mist puffs a second.", material = "gen_smoke", life = { 0.7, 1.0 }, rate = 4, loop = "Infinite", camera = 10,
          spawn = { L.pos(0, 0, 15), ring(L, 40), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 30.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(70.0, 130.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color("float4(0.35, 0.2, 0.5, 0.5 * " .. PULSE .. ")") } }),
        L.sparks({ name = "NE_Motes", comment = "5 pale motes a second.", rate = 5, loop = "Infinite", z = 120, radius = 40, speed = { 10, 30 }, up = 120, drag = 1.0, life = { 0.4, 0.6 },
          size = { 5, 22 }, color = c(YOMI, 1.3, L.FADE), camera = 30 }),
      },
    })
  end
end
