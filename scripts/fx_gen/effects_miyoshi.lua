-- B10 三好長慶's own effects (docs/character_pipeline/packages/miyoshi_nagayoshi/v3.lua): 「天下人前夜」, the ruler
-- before the unifiers, here a lord of the dead: spirits that hunt, a black flame, a demonic war spirit and the power of
-- the abyss. Pale ghost violet for the spirits, black-violet fire with a magenta core for the flame and the abyss.
-- Same units and rules as effects.lua (hero centimetres, User.Scale). The spirits' slow keeps the shared slow and the
-- flame's stun the shared stun.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local GHOST = { 1.4, 1.1, 2.6 }
  local ABYSS = { 1.6, 0.35, 2.2 }
  local CORE = { 2.6, 0.6, 2.0 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b10w_spirit_glow` (Q 亡靈之怒: each spirit, many at once). Lean: a pale violet wisp glow and a short trail; loops.
  E.b10w_spirit = function(L)
    return L.system({
      name = "NS_gen_b10w_spirit",
      comment = "B10 Q spirit: pale violet wisp glow, short trail; loops, lean.",
      props = { "Color Tint = (0.6, 0.45, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Body", comment = "Wisp glow 80 cm.", material = "gen_glow", life = 0.08, rate = 15, loop = "Infinite", z = 120, camera = 30, from = 80, to = 80, color = c(GHOST, 0.8, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "8 wisps a second left behind.", rate = 8, loop = "Infinite", world = true, z = 120, radius = 15, speed = { 5, 15 }, drag = 1.0,
          life = { 0.25, 0.4 }, size = { 8, 24 }, material = "gen_proc_wind_mist", color = c(GHOST, 0.6, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b10w_spirit_hit_fx` (a spirit strikes). Lean: a pale violet burst and wisps; 0.35 s.
  E.b10w_spirit_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b10w_spirit_hit",
      comment = "B10 Q spirit strike: pale violet burst, wisps, 0.35 s; lean.",
      props = { "Color Tint = (0.6, 0.45, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Burst 110 cm.", material = "gen_glow", life = 0.15, z = 100, camera = 40, from = 80, to = 120, color = c(GHOST, 0.8, fade) }),
        L.sparks({ name = "NE_Wisps", comment = "7 wisps.", count = 7, z = 100, radius = 10, speed = { 120, 260 }, up = 60, drag = 2.5, life = { 0.2, 0.35 }, size = { 5, 22 },
          color = c(GHOST, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b10e_black_flame` (W 亡骸之襲: the black flame in flight). A black-violet fireball with a magenta core and a trail
  -- of dark flame; loops.
  E.b10e_flame = function(L)
    return L.system({
      name = "NS_gen_b10e_flame",
      comment = "B10 W black flame in flight: black-violet fire with a magenta core, dark flame trail; loops.",
      props = { "Color Tint = (0.6, 0.2, 0.9, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 400.0)",
      emitters = {
        L.glow({ name = "NE_Fire", comment = "Dark fire glow 110 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 110, camera = 30, from = 110, to = 110, color = c(ABYSS, 0.8, "1.0") }),
        L.glow({ name = "NE_Core", comment = "Magenta flame core 70 cm.", material = "gen_proc_spirit_flare", life = 0.08, rate = 25, loop = "Infinite", z = 110, camera = 35, from = 70, to = 70, spin = true, color = c(CORE, 1.1, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "16 dark flames a second left behind.", rate = 16, loop = "Infinite", world = true, z = 110, radius = 20, speed = { 5, 20 }, up = 30, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 8, 30 }, color = c(ABYSS, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b10r_buff_ring` (E 魔性戰魂 aura on allies within 800). Very lean: a few violet wisps rising round the body; loops.
  E.b10r_aura = function(L)
    return L.system({
      name = "NS_gen_b10r_aura",
      comment = "B10 E demonic war spirit aura: violet wisps rising; loops, very lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.6, 0.2, 0.9, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        L.sparks({ name = "NE_Wisps", comment = "4 violet wisps a second rising round the body.", rate = 4, loop = "Infinite", shape = "ring", radius = 40, z = 30, speed = { 5, 15 }, up = 170, drag = 0.8,
          life = { 0.5, 0.8 }, size = { 6, 18 }, color = L.tint(2.4, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b10t_ring` (R 深淵之力: armour cut on enemies within 700). Lean: dark violet motes sinking round it; loops.
  E.b10t_pressure = function(L)
    return L.system({
      name = "NS_gen_b10t_pressure",
      comment = "B10 R abyssal pressure: dark violet motes sinking round it; loops, lean.",
      props = { "Color Tint = (0.6, 0.2, 0.9, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.sparks({ name = "NE_Sink", comment = "4 motes a second sinking.", rate = 4, loop = "Infinite", z = 170, radius = 45, speed = { 5, 10 }, up = -130, drag = 0.5, life = { 0.6, 0.9 },
          size = { 6, 20 }, color = c(ABYSS, 1.1, L.FADE), camera = 25 }),
      },
    })
  end

  -- `b10t_abyss_fx` (the power of the abyss on him, 22 s). Black-violet flames licking round him, an abyss swirl at
  -- his feet and magenta embers; loops.
  E.b10t_abyss = function(L)
    return L.system({
      name = "NS_gen_b10t_abyss",
      comment = "B10 R power of the abyss: black-violet flames round him, abyss swirl at his feet, magenta embers; loops.",
      props = { "Color Tint = (0.6, 0.2, 0.9, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "10 dark flame tongues a second.", material = "gen_proc_spirit_flare", life = { 0.4, 0.6 }, rate = 10, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 50), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(90.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(ABYSS, 0.9, PULSE)) } }),
        L.emitter({ name = "NE_Swirl", comment = "Abyss swirl 190 cm.", material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -160.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 190.0 * %s };"):format(L.S), L.color(c(ABYSS, 0.7, "0.7 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "6 magenta embers a second.", rate = 6, loop = "Infinite", z = 120, radius = 45, speed = { 20, 50 }, up = 150, drag = 1.0, life = { 0.3, 0.5 },
          size = { 5, 22 }, color = c(CORE, 1.3, L.FADE), camera = 30 }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `b10e_hit_sound` (E black flame lands, at the struck unit, stunned; batch115: no effect, the red placeholder disc).
  -- The black flame bursting on it (strength 2): a dark violet under-glow, a violet flare 90 -> 130 cm, 10 violet
  -- sparks and a deep core; 0.35 s. No ring (a hit). Every channel <= 1.8.
  E.b10e_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b10e_hit",
      comment = "B10 E black flame hit, on the foe: dark violet under-glow, violet flare, sparks, core; 0.35 s, lean.",
      props = { "Color Tint = (0.6, 0.2, 0.9, 1.0)" },
      dur = 0.5,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 130 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 100, camera = 30, sort = -1, from = 110, to = 130,
          color = ("float4(0.05, 0.0, 0.08, 0.55 * %s)"):format(fade) }),
        L.glow({ name = "NE_Flare", comment = "Violet flare 90 -> 130 cm, turned at random, 0.2 s.", material = "gen_alice_flare_01", life = 0.2, z = 100, camera = 45, from = 90, to = 130, spin = true,
          color = ("float4(1.4, 0.3, 1.75, 0.9 * %s)"):format(fade) }),
        L.glow({ name = "NE_Core", comment = "Deep violet core 50 -> 30 cm, 0.1 s.", material = "gen_alice_glow", life = 0.1, z = 100, camera = 50, from = 50, to = 30,
          color = ("float4(1.75, 0.5, 1.6, 1.0 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 violet sparks.", count = 10, z = 100, radius = 12, speed = { 150, 320 }, up = 60, drag = 3.0,
          life = { 0.15, 0.3 }, size = { 4, 18 }, material = "gen_alice_spark", color = ("float4(1.3, 0.35, 1.75, 0.85 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

  -- `b10w_exorcism_sound` (W 亡靈之怒 on 長慶 while the spirits hunt; batch115: no effect, the green placeholder ring).
  -- Faint: the spirits are the show (NS_gen_b10w_spirit). Pale violet wisps rising off him, 5 a second, and a
  -- faint glow at his feet; loops. Every channel <= 1.8.
  -- r2 (b115 raw 101-114: the faint wisps did not read at all): the kit's status shape, which reads in the game: a
  -- soft violet glow on him, 3 pale wisps circling him and 4 rising motes; loops. Still under his spirits.
  -- 3 will-o'-the-wisps with long tails circling him (2026-12-26: told from the other violet states by shape). Particle
  -- i is bead floor(i / 3) of 10 of wisp i mod 3: the beads follow the head, smaller and fainter.
  local function will_o_wisps(L)
    local id = "float(Particles.UniqueID)"
    local bead = ("(floor(%s / 3.0) - 10.0 * floor(%s / 30.0))"):format(id, id)
    local turn = ("(%s * 2.0944 + Emitter.Age * 2.0944 - %s * 0.15)"):format(id, bead)
    return L.emitter({ name = "NE_Wisps", comment = "3 pale wisps circling 86 cm out, each with a tail of 9 beads, bobbing.", material = "gen_glow", life = 1.0, count = 30, dur = 1.0, loop = "Infinite", camera = 10,
      update = { ("Position Particles.Position = hlsl { float3(cos(%s) * 86.0, sin(%s) * 86.0, 92.0 + 16.0 * sin(%s * 3.0)) * %s };"):format(turn, turn, turn, L.S),
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(58.0, 16.0, %s / 9.0) * %s };"):format(bead, L.S),
        L.color(("float4(0.95, 0.8, 1.75, lerp(1.0, 0.25, %s / 9.0))"):format(bead)) } })
  end
  E.b10w_haunt = function(L) return require("fx_gen.kit").status(L, { name = "NS_gen_b10w_haunt",
    comment = "B10 W exorcism on him: soft violet glow, 3 pale wisps circling, rising motes; loops, faint.", tint = { 0.6, 0.45, 1.0 }, col = { 0.9, 0.75, 1.7 },
    foot = { size = 180 }, extra = { will_o_wisps(L) },
    motes = { n = 4, up = 100, size = { 6, 16 }, k = 0.9 } }) end

end
