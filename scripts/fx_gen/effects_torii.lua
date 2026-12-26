-- A16 鳥居元忠's own effects (docs/character_pipeline/packages/torii_mototada/v3.lua): the blood guardian of
-- Fushimi: a grasp that takes strength from a foe, a blood link that guards an ally, and a decree whose blood souls
-- burst in a line. Crimson and dark blood throughout, a little bone white for the flashes. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The decree's
-- buildup cue carries `to`, so it is drawn at its origin only (its bursts mark the line).
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local BLOOD = { 2.6, 0.25, 0.3 }
  local BONE = { 2.5, 2.2, 1.9 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a16w_glow` (Q 血腥之攫: on him as the empower and on the target as the weaken; one cue for both). Blood mist
  -- curling at the feet and crimson motes; loops, lean.
  E.a16w_blood = function(L)
    return L.system({
      name = "NS_gen_a16w_blood",
      comment = "A16 Q bloody grasp: crimson mist curling at the feet, crimson motes; loops, lean.",
      props = { "Color Tint = (1.0, 0.15, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.emitter({ name = "NE_Mist", comment = "6 crimson mist puffs a second.", material = "gen_proc_earth_ash", life = { 0.6, 0.9 }, rate = 6, loop = "Infinite", camera = 15,
          spawn = { L.pos(0, 0, 12), ring(L, 40), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 50.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(50.0, 90.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(BLOOD, 0.9, "0.8 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "8 crimson motes a second rising.", rate = 8, loop = "Infinite", z = 30, shape = "ring", radius = 45, speed = { 5, 15 }, up = 140, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 6, 26 }, color = c(BLOOD, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a16w_hit_sound` (the grasp seizes the target). A crimson claw: a cross cut, a dark-red flash and blood drops;
  -- 0.4 s.
  E.a16w_grasp = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a16w_grasp",
      comment = "A16 Q grasp: crimson claw cut, bone-white flash, blood drops, 0.4 s.",
      props = { "Color Tint = (1.0, 0.15, 0.15, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Claw", comment = "Crimson claw cut 170 cm.", material = "gen_mist_cuts", life = 0.22, z = 100, camera = 40, from = 140, to = 180, spin = true, color = c(BLOOD, 1.1, fade) }),
        L.glow({ name = "NE_Flash", comment = "Bone-white flash 120 cm.", material = "gen_glow", life = 0.12, z = 100, camera = 40, from = 90, to = 130, color = c(BONE, 0.6, fade) }),
        L.sparks({ name = "NE_Drops", comment = "10 blood drops.", count = 10, z = 100, radius = 20, speed = { 150, 350 }, up = 80, drag = 2.0, life = { 0.2, 0.4 }, size = { 5, 26 },
          color = c(BLOOD, 1.3, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a16e_vo` (W 血魄連結 cast at him). Blood drawn up: a crimson ring closing at his feet, blood streaks rising and a
  -- flash; 0.7 s.
  E.a16e_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a16e_cast",
      comment = "A16 W blood link cast: blood streaks rising, flash, 0.7 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.15, 0.15, 1.0)" },
      dur = 0.9,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        L.sparks({ name = "NE_Rise", comment = "14 blood streaks rising.", count = 14, z = 10, shape = "ring", radius = 55, speed = { 5, 20 }, up = 380, drag = 1.5, life = { 0.3, 0.5 },
          size = { 8, 55 }, color = c(BLOOD, 1.3, fade), camera = 20 }),
        L.glow({ name = "NE_Flash", comment = "Crimson flash 150 cm.", material = "gen_glow", life = 0.15, z = 110, camera = 40, from = 110, to = 160, color = c(BLOOD, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a16e_status_effect` (血魄之護: damage reduction on the guarded unit). Guarded: crimson shield glints turning round
  -- him and a steady crimson ring; loops.
  E.a16e_ward = function(L)
    return L.system({
      name = "NS_gen_a16e_ward",
      comment = "A16 W blood guard: crimson shield glints round him, loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.15, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Shields", comment = "3 shield glints a second round him.", material = "gen_shield", life = { 0.6, 0.8 }, rate = 3, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 90), ring(L, 60) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 55.0 * %s };"):format(L.S), L.color(c(BLOOD, 1.2, "0.8 * " .. PULSE)) } }),
      },
    })
  end

  -- `a16e_link_aura` (血魄連結 on the linked enemy: its hurt heals him). A blood sigil at its feet and a blood tether to
  -- him with drops running along it (S-049, 2026-12-25); loops. omfre finds the far end; without one, the sigil alone.
  E.a16e_link = function(L)
    local LINK = require("fx_gen.links")
    local BRIGHT, DEEP = { 1.6, 0.06, 0.08 }, { 0.75, 0.02, 0.03 }
    local hang = LINK.sag(34)
    return LINK.system(L, {
      name = "NS_gen_a16e_link",
      comment = "A16 W blood link: sigil at the feet, a blood tether to Mototada with drops running to him; loops.",
      tint = { 1.0, 0.15, 0.15 }, loop = "Infinite", dur = 1.0, maybe = true,
      emitters = {
        L.emitter({ name = "NE_Sigil", comment = "Blood sigil 140 cm.", material = "gen_arcane", life = 1.0, rate = 1, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 60.0 };", L.size(140), L.color(LINK.rgba({ 1.6, 0.1, 0.1 }, "0.9 * " .. PULSE)) } }),
        LINK.line(L, { name = "NE_Tether", comment = "Blood tether to Mototada, sagging.", n = 16, life = 1.0, loop = "Infinite", w = 32, shape = hang, color = LINK.rgba(DEEP, "0.85 * " .. LINK.SEEN), camera = 22 }),
        LINK.line(L, { name = "NE_Vein", comment = "Bright vein in it, pulsing.", n = 16, life = 1.0, loop = "Infinite", w = 10, shape = hang,
          color = LINK.rgba(BRIGHT, "(0.7 + 0.3 * sin(Particles.Age * 12.566)) * " .. LINK.SEEN), camera = 26, sort = 1 }),
        LINK.dots(L, { name = "NE_Flow", comment = "7 drops of blood running from the foe to him.", n = 7, life = 1.0, loop = "Infinite", t = "frac(ID + Particles.Age * 1.0)", shape = hang, w = 30,
          color = LINK.rgba(BRIGHT, "saturate(TT * 8.0) * saturate((1.0 - TT) * 8.0) * " .. LINK.SEEN), sort = 2 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a16t_crack_buildup` (R 闇血敕令 windup, 1.26 s, at where he stood; carries `to`, so it is drawn here only).
  -- Blood gathering: a dark crimson swirl tightening, blood motes drawn in and a crack spreading at the feet.
  E.a16t_buildup = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a16t_buildup",
      comment = "A16 R decree windup: crimson swirl tightening, blood motes drawn in, crack spreading, 1.3 s.",
      props = { "Color Tint = (1.0, 0.15, 0.15, 1.0)" },
      dur = 1.5,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Swirl 420 -> 160 cm.", material = "gen_swirl", life = 1.3, count = 1, dur = 1.5, face = "ground", spawn = { L.pos(0, 0, 6) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -360.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(420.0, 160.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(BLOOD, 0.7, PULSE)) } }),
        L.emitter({ name = "NE_Crack", comment = "Crack 100 -> 300 cm.", material = "gen_crack", life = 1.3, count = 1, dur = 1.5, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(100.0, 300.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(BLOOD, 0.6, PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "18 motes a second drawn in for 1.2 s.", rate = 18, dur = 1.2, z = 30, shape = "ring", radius = 200, speed = { -300, -180 }, up = 40, drag = 0.5,
          life = { 0.4, 0.6 }, size = { 6, 30 }, color = c(BLOOD, 1.3, fade), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a16t_split_earth_sound` (each of the seven blood-soul bursts, radius 300, 0.18 s apart along the line). A burst:
  -- a crimson eruption flash, a ring out to the real 300 edge, a crack, blood spray and bone-white skull glints;
  -- 0.6 s, lean (seven in a row).
  E.a16t_burst = function(L)
    local fade = L.FADE
    local r = radius(300)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a16t_burst",
      comment = "A16 R blood soul burst: crimson eruption, ring to the 300 edge, crack, blood spray, 0.6 s; lean.",
      props = { "Color Tint = (1.0, 0.15, 0.15, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Crimson flash 260 cm.", material = "gen_glow", life = 0.18, z = 80, camera = 40, from = 200, to = 280, color = c(BLOOD, 0.9, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Crack 0.7 of the edge.", material = "gen_crack", life = 0.55, count = 1, dur = 0.9, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 0.7), L.S), L.color(c(BLOOD, 0.7, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.28, from = 80, to = edge, ease = "out", z = 6, color = c(BLOOD, 0.9, fade) }),
        L.sparks({ name = "NE_Spray", comment = "14 blood streaks thrown up.", count = 14, z = 15, shape = "ring", radius = 40, speed = { 150, 350 }, up = 500, drag = 2.0, life = { 0.3, 0.5 },
          size = { 8, 50 }, color = c(BLOOD, 1.3, fade), camera = 20 }),
        L.sparks({ name = "NE_Souls", comment = "4 bone-white soul glints rising.", count = 4, z = 60, radius = 60, speed = { 10, 30 }, up = 220, drag = 1.0, life = { 0.4, 0.6 },
          size = { 10, 34 }, material = "gen_star", color = c(BONE, 1.0, fade), camera = 30 }),
      },
    })
  end
end
