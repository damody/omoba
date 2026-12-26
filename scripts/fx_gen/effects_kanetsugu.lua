-- B36 直江兼續's own effects (docs/character_pipeline/packages/naoe_kanetsugu/v3.lua): the 愛 helmet: the Naoe seal,
-- the heart fence shield, the seven spears and Aizen Myoo. Aizen crimson for the seal, the spears and Aizen, 愛 gold
-- for the shield. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is
-- R * 100 / 78 hero centimetres. The seal's slow keeps the shared slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local AIZEN = { 2.8, 0.4, 0.5 }
  local GOLD = { 2.8, 2.1, 0.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b36w_seal` (Q Naoe seal at the point, 5 s, strikes within 400). A crimson sigil turning on the ground and a ring at
  -- the 400 edge; loops.
  E.b36w_seal = function(L)
    local r = radius(400)
    return L.system({
      name = "NS_gen_b36w_seal",
      comment = "B36 Q Naoe seal: crimson sigil 260 cm turning on the ground, ring at the 400 edge; loops.",
      props = { "Color Tint = (1.0, 0.13, 0.17, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 200.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Sigil", comment = "Sigil 260 cm.", material = "gen_sigil", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 90.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 260.0 * %s };"):format(L.S), L.color(c(AIZEN, 1.0, "0.9 * " .. PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.94, to = r * 2, z = 4, color = c(AIZEN, 0.9, "0.7 * " .. PULSE) }),
      },
    })
  end

  -- `b36w_strike` (the seal strikes, radius 400). A crimson column, a flash and a ring to the 400 edge; 0.6 s.
  E.b36w_strike = function(L)
    local fade = L.FADE
    local edge = radius(400) * 2
    return L.system({
      name = "NS_gen_b36w_strike",
      comment = "B36 Q seal strike: crimson column, flash, ring to the 400 edge, 0.6 s.",
      props = { "Color Tint = (1.0, 0.13, 0.17, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Column 140 x 420 cm.", material = "gen_streak", life = 0.35, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 210) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(140.0, 420.0) * %s };"):format(L.S), L.color(c(AIZEN, 0.9, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 200 cm.", material = "gen_glow", life = 0.2, z = 60, camera = 40, from = 150, to = 210, color = c(AIZEN, 0.7, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.35, from = 100, to = edge, ease = "out", z = 5, color = c(AIZEN, 1.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b36e_cast` (W heart fence cast at him, radius 400). A gold wave to the 400 edge and a flash; 0.6 s.
  E.b36e_cast = function(L)
    local fade = L.FADE
    local edge = radius(400) * 2
    return L.system({
      name = "NS_gen_b36e_cast",
      comment = "B36 W heart fence cast: gold flash, ring to the 400 edge, 0.6 s.",
      props = { "Color Tint = (1.0, 0.75, 0.27, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 200 cm.", material = "gen_glow", life = 0.22, z = 100, camera = 40, from = 150, to = 210, color = c(GOLD, 0.7, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.4, from = 100, to = edge, ease = "out", z = 5, color = c(GOLD, 1.0, fade) }),
      },
    })
  end

  -- `b36e_shield_fx` (W shield on each ally, 4 s). A gold shell and a ring at the feet; loops.
  E.b36e_shield = function(L)
    return L.system({
      name = "NS_gen_b36e_shield",
      comment = "B36 W heart fence shield: gold shell, loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.75, 0.27, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        require("fx_gen.kit").foot(L, 185, GOLD),
        require("fx_gen.kit").rim(L, 174, GOLD)
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b36r_strike` (E seven spears on each foe within 300). Lean: a crimson spear thrust, a flash and a small ring;
  -- 0.4 s.
  E.b36r_strike = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b36r_strike",
      comment = "B36 E spear strike: crimson thrust streak, flash, 0.4 s; lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.13, 0.17, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Thrust", comment = "Thrust 30 x 200 cm.", material = "gen_streak", life = 0.2, count = 1, dur = 1.0, camera = 30, spawn = { L.pos(0, 0, 110) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(30.0, 200.0) * %s };"):format(L.S), L.color(c(AIZEN, 1.2, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 110 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 80, to = 120, color = c(AIZEN, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b36t_aura_fx` (R Aizen Myoo on him, 25 s). Crimson flames round him, a gold halo behind him; loops.
  E.b36t_aizen = function(L)
    return L.system({
      name = "NS_gen_b36t_aizen",
      comment = "B36 R Aizen Myoo: crimson flames round him, gold halo; loops.",
      props = { "Color Tint = (1.0, 0.13, 0.17, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "12 flame tongues a second.", material = "gen_proc_spirit_flare", life = { 0.4, 0.6 }, rate = 12, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(80.0, 32.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(AIZEN, 1.5, PULSE)) } }),
        -- 2026-12-26: z 170 put its middle over his head and its lower edge across his waist. A halo stands behind the head.
        L.glow({ name = "NE_Halo", comment = "Halo 120 cm behind his head.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 138, camera = -45, from = 117, to = 123, color = c(GOLD, 1.3, PULSE) }),
        L.glow({ name = "NE_HaloLight", comment = "Soft gold inside the halo, behind him.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 138, camera = -50, from = 125, to = 130, color = c(GOLD, 0.5, "0.45 * " .. PULSE) }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `b36r_attack_gesture` (R throws every foe round him up, on 兼續; batch115: no effect, the white placeholder disc). The
  -- shock going out of him (strength 3; each foe keeps NS_gen_b36r_strike): a dark under-glow, an aizen-red ring
  -- standing round his body 80 -> 220 cm, a red pulse and 12 gold sparks thrown up; 0.35 s. Standing, not a ground
  -- ring. b36 is in hdr_check.CAPPED.
  E.b36r_roar = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b36r_roar",
      comment = "B36 R shock, on him: dark under-glow, aizen-red standing ring, red pulse, gold sparks up; 0.35 s.",
      props = { "Color Tint = (1.0, 0.13, 0.17, 1.0)" },
      dur = 0.5,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 150 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 100, camera = 30, sort = -1, from = 120, to = 150,
          color = ("float4(0.08, 0.01, 0.02, 0.5 * %s)"):format(fade) }),
        L.glow({ name = "NE_Ring", comment = "Aizen-red ring standing round him 80 -> 220 cm, 0.25 s.", material = "gen_ring", life = 0.25, z = 100, camera = 35, from = 80, to = 220,
          color = ("float4(1.75, 0.25, 0.3, 0.8 * %s)"):format(fade) }),
        L.glow({ name = "NE_Pulse", comment = "Red pulse 60 -> 120 cm, 0.12 s: the peak.", material = "gen_alice_glow", life = 0.12, z = 100, camera = 40, from = 60, to = 120,
          color = ("float4(1.75, 0.3, 0.3, 0.75 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Sparks", comment = "12 gold sparks thrown up round him.", shape = "ring", count = 12, z = 60, radius = 40, speed = { 120, 260 }, up = 300, drag = 2.0,
          life = { 0.2, 0.34 }, size = { 4, 20 }, material = "gen_alice_spark", color = ("float4(1.75, 1.3, 0.5, 0.85 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

end
