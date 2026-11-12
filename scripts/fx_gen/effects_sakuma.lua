-- A24 佐久間盛政's own effects (docs/character_pipeline/packages/sakuma_morimasa/v3.lua): 「鬼玄蕃」, the demon who
-- pays for his arts in his own blood and builds it into a blood shield: a slaughter shot, a blood charge, a blood
-- resonance and a bloodbath assault. Scarlet and black-red with a hot orange edge, unlike the dark crimson and bone of
-- 鳥居元忠. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78
-- hero centimetres. The shot's slow keeps the shared slow; the stuns keep the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local SCARLET = { 2.8, 0.2, 0.15 }
  local EDGE = { 2.8, 0.9, 0.3 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function smoke(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_smoke", life = o.life or { 0.6, 0.9 }, count = o.count, rate = o.rate, loop = o.loop, dur = o.dur, camera = 10,
      spawn = { L.pos(0, 0, o.z or 40), ring(L, o.r or 40), ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 50)), SPIN },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from or 60), L.num(o.to or 130), L.S),
        L.color(("float4(0.35, 0.06, 0.05, %s * %s)"):format(L.num(o.alpha or 0.5), PULSE)) } })
  end
  -- A blood burst at the cue out to `edge` (diameter): flash, ring, black-red smoke, blood thrown up.
  local function burst(L, o)
    local fade = L.FADE
    local r = o.edge / 2
    return L.system({
      name = o.name, comment = o.comment,
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 340.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Scarlet flash.", material = "gen_glow", life = 0.18, z = 90, camera = 40, from = o.flash * 0.75, to = o.flash, color = c(SCARLET, 0.9, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.3, from = 80, to = o.edge, ease = "out", z = 5, color = c(SCARLET, 0.9, fade) }),
        L.ground({ name = "NE_Edge", comment = "Hot orange edge ring held.", material = "gen_ring", life = 0.45, at = 0.2, from = o.edge * 0.96, to = o.edge, z = 6,
          color = c(EDGE, 0.8, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.sparks({ name = "NE_Blood", comment = o.blood .. " blood streaks thrown up.", count = o.blood, z = 30, shape = "ring", radius = 40, speed = { 200, 450 }, up = 450, drag = 2.0,
          life = { 0.3, 0.5 }, size = { 6, 44 }, color = c(SCARLET, 1.3, fade), camera = 25 }),
        smoke(L, { name = "NE_Smoke", comment = "5 black-red smoke puffs.", count = 5, dur = 1.0, z = 50, r = 60, up = 60, from = 80, to = 180, alpha = 0.55 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a24d_shield_glow` (D 血盾集陣: sent each time the blood shield grows, stopped when it breaks). The runtime starts
  -- a new instance for every send and a looped one would last 20 s, so with dozens of sends a loop piles up; this is
  -- a one-shot shimmer instead: scarlet shield glints flashing round him and a ring; 0.9 s.
  E.a24d_shield = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a24d_shield",
      comment = "A24 D blood shield grows: scarlet shield glints flashing round him, ring, 0.9 s.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 1.1,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Shields", comment = "4 scarlet shield glints round him.", material = "gen_shield", life = { 0.5, 0.8 }, count = 4, dur = 1.1, camera = 30,
          spawn = { L.pos(0, 0, 100), ring(L, 60) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 55.0 * %s };"):format(L.S), L.color(c(SCARLET, 1.1, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Scarlet ring 120 -> 160 cm.", material = "gen_ring", life = 0.6, from = 120, to = 160, ease = "out", z = 4, color = c(SCARLET, 0.9, fade) }),
      },
    })
  end

  -- `a24_blood_spray` (each art he pays for in blood). Blood spat from him: scarlet drops and a small puff; 0.4 s.
  E.a24_blood_spray = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a24_blood_spray",
      comment = "A24 blood price: scarlet drops sprayed from him, small dark puff, 0.4 s.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 0.8,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.sparks({ name = "NE_Drops", comment = "12 blood drops.", count = 12, z = 110, radius = 25, speed = { 150, 350 }, up = 150, drag = 1.5, life = { 0.3, 0.5 }, size = { 5, 28 },
          color = c(SCARLET, 1.3, fade), camera = 30 }),
        smoke(L, { name = "NE_Puff", comment = "3 dark puffs.", count = 3, dur = 0.8, z = 100, r = 25, up = 40, from = 40, to = 90, alpha = 0.45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a24w_cast` (Q 屠戮彈 fired). A scarlet muzzle flash, a hot star and black-red smoke; 0.5 s.
  E.a24w_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a24w_cast",
      comment = "A24 Q slaughter shot fired: scarlet flash, hot star, sparks, black-red smoke, 0.5 s.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 0.9,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Scarlet flash 150 cm.", material = "gen_glow", life = 0.12, z = 110, camera = 40, from = 110, to = 160, color = c(SCARLET, 0.9, fade) }),
        L.glow({ name = "NE_Star", comment = "Hot star 110 cm.", material = "gen_star", life = 0.12, z = 110, camera = 45, from = 80, to = 120, spin = true, color = c(EDGE, 1.2, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 sparks.", count = 10, z = 110, radius = 10, speed = { 250, 500 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 28 },
          color = c(EDGE, 1.4, fade), camera = 40 }),
        smoke(L, { name = "NE_Smoke", comment = "4 black-red smoke puffs.", count = 4, dur = 0.9, z = 110, r = 20, up = 50, alpha = 0.5 }),
      },
    })
  end

  -- `a24w_blood_shot` (the shot flying). A scarlet bolt with a hot core and a trail of blood; loops.
  E.a24w_shot = function(L)
    return L.system({
      name = "NS_gen_a24w_shot",
      comment = "A24 Q slaughter shot: scarlet bolt, hot core, blood trail left behind; loops.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Bolt", comment = "Scarlet glow 100 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 30, from = 100, to = 100, color = c(SCARLET, 1.0, "1.0") }),
        L.glow({ name = "NE_Core", comment = "Hot core 50 cm.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 35, from = 50, to = 50, spin = true, color = c(EDGE, 1.3, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "18 blood streaks a second left behind.", rate = 18, loop = "Infinite", world = true, z = 90, radius = 20, speed = { 5, 20 }, up = -30, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 6, 34 }, color = c(SCARLET, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a24w_impact` (the shot bursts on a unit, radius 300).
  E.a24w_impact = function(L) return burst(L, { name = "NS_gen_a24w_impact", edge = radius(300) * 2, flash = 220, blood = 14,
    comment = "A24 Q shot burst: scarlet flash, ring to the 300 edge, hot edge ring, blood thrown up, smoke, 0.7 s." }) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a24e_blade_glow` (W 血之突進 windup, on his blade). A scarlet glint running along his weapon: a hot star, a
  -- glow and sparks; 0.6 s.
  E.a24e_blade = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a24e_blade",
      comment = "A24 W blood charge windup: scarlet glow at his weapon, hot star, sparks, 0.6 s.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 0.8,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Scarlet glow 120 cm.", material = "gen_glow", life = 0.5, z = 110, camera = 40, from = 90, to = 130, color = c(SCARLET, 0.8, PULSE) }),
        L.glow({ name = "NE_Star", comment = "Hot star 100 cm.", material = "gen_star", life = 0.3, at = 0.1, z = 120, camera = 45, from = 60, to = 110, spin = true, color = c(EDGE, 1.2, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 110, radius = 30, speed = { 60, 160 }, up = 60, drag = 2.0, life = { 0.2, 0.4 }, size = { 4, 22 },
          color = c(EDGE, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- `a24e_cast` (the charge strikes the target). A scarlet cross cut, a ring and blood; 0.5 s.
  E.a24e_strike = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a24e_strike",
      comment = "A24 W blood charge strike: scarlet cross cut, ring, blood drops, 0.5 s.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Scarlet cross cut 190 cm.", material = "gen_cut_cross", life = 0.2, z = 100, camera = 40, from = 150, to = 200, color = c(SCARLET, 1.1, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 240 cm.", material = "gen_shock", life = 0.25, from = 60, to = 240, ease = "out", z = 4, color = c(EDGE, 0.7, fade) }),
        L.sparks({ name = "NE_Blood", comment = "12 blood drops.", count = 12, z = 100, radius = 20, speed = { 250, 500 }, up = 100, drag = 2.5, life = { 0.2, 0.4 }, size = { 5, 30 },
          color = c(SCARLET, 1.3, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a24r_cast` (E 血之共鳴 cast). The blood answers: a scarlet pulse ring and blood streaks rising round him; 0.7 s.
  E.a24r_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a24r_cast",
      comment = "A24 E blood resonance cast: two scarlet pulse rings, blood streaks rising round him, 0.7 s.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      dur = 0.9,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 320.0)",
      emitters = {
        L.ground({ name = "NE_Pulse1", comment = "Pulse 80 -> 400 cm.", material = "gen_shock", life = 0.35, from = 80, to = 400, ease = "out", z = 4, color = c(SCARLET, 0.9, fade) }),
        L.ground({ name = "NE_Pulse2", comment = "Pulse 80 -> 400 cm, 0.15 s later.", material = "gen_shock", life = 0.35, at = 0.15, from = 80, to = 400, ease = "out", z = 5, color = c(EDGE, 0.6, fade) }),
        L.sparks({ name = "NE_Rise", comment = "14 blood streaks rising.", count = 14, z = 10, shape = "ring", radius = 55, speed = { 5, 20 }, up = 380, drag = 1.5, life = { 0.3, 0.5 },
          size = { 8, 55 }, color = c(SCARLET, 1.3, fade), camera = 20 }),
      },
    })
  end

  -- `a24r_aura` (血之共鳴 buff: faster). Scarlet streaks trailing up off him; loops, lean.
  E.a24r_aura = function(L)
    return L.system({
      name = "NS_gen_a24r_aura",
      comment = "A24 E blood resonance: scarlet streaks rising off him, faint ring; loops, lean.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.sparks({ name = "NE_Streaks", comment = "8 scarlet streaks a second rising.", rate = 8, loop = "Infinite", z = 20, shape = "ring", radius = 45, speed = { 5, 15 }, up = 260, drag = 1.0,
          life = { 0.3, 0.5 }, size = { 6, 40 }, color = c(SCARLET, 1.2, L.FADE), camera = 20 }),
        L.ground({ name = "NE_Ring", comment = "Faint ring 130 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 125, to = 135, z = 4, color = c(SCARLET, 0.7, "0.45 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a24t_slam` (R 浴血侵攻: every enemy within 500 stunned).
  E.a24t_slam = function(L) return burst(L, { name = "NS_gen_a24t_slam", edge = radius(500) * 2, flash = 300, blood = 22,
    comment = "A24 R bloodbath slam: scarlet flash, ring to the 500 edge, hot edge ring, blood thrown up, smoke, 0.8 s." }) end

  -- `a24t_aura` (浴血侵攻 on him for 17 s). Bathed in blood: black-red mist at his feet, scarlet flames licking up,
  -- blood motes; loops.
  E.a24t_aura = function(L)
    return L.system({
      name = "NS_gen_a24t_aura",
      comment = "A24 R bloodbath: black-red mist at his feet, scarlet flames licking up, blood motes; loops.",
      props = { "Color Tint = (1.0, 0.1, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        smoke(L, { name = "NE_Mist", comment = "4 black-red mist puffs a second.", rate = 4, loop = "Infinite", life = { 0.8, 1.1 }, z = 15, r = 50, up = 30, from = 80, to = 150, alpha = 0.55 }),
        L.emitter({ name = "NE_Flames", comment = "10 scarlet flame tongues a second.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 10, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 160.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(80.0, 35.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(SCARLET, 0.9, PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "5 blood motes a second.", rate = 5, loop = "Infinite", z = 100, radius = 40, speed = { 10, 30 }, up = 150, drag = 1.0, life = { 0.4, 0.6 },
          size = { 5, 22 }, color = c(EDGE, 1.2, L.FADE), camera = 30 }),
      },
    })
  end
end
