-- A28 羽柴秀吉's own effects (docs/character_pipeline/packages/hashiba_hideyoshi/v3.lua): a trickster sorcerer who
-- turns foes into frogs, bounces a wave of creation between them, sinks them in a binding swamp, summons a phoenix
-- and calls down heaven's fire. Sun gold for his arts, phoenix orange-gold fire, frog green and murky swamp brown.
-- Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero
-- centimetres. a28e_wave carries `to`, so each bounce is drawn at its source only; the swamp slow keeps the shared
-- slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local SUN = { 2.6, 2.0, 0.6 }
  local PHOENIX = { 2.8, 1.2, 0.3 }
  local FROG = { 0.8, 2.6, 0.6 }
  local MUD = { 0.9, 0.75, 0.35 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a28w_frog_sound` (Q 邪法 at the point: every enemy within 500 becomes a frog). The hex: a green-gold flash, a
  -- ring to the real 500 edge, green puffs of magic smoke and gold glints; 0.8 s.
  E.a28w_hex = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a28w_hex",
      comment = "A28 Q evil art: green-gold flash, green magic puffs, gold glints, 0.8 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      dur = 1.1,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 260 cm.", material = "gen_glow", life = 0.16, z = 80, camera = 40, from = 200, to = 280, color = c(SUN, 0.8, fade) }),
        L.emitter({ name = "NE_Puffs", comment = "10 green magic puffs across the area.", material = "gen_proc_earth_ash", life = { 0.6, 0.9 }, count = 10, dur = 1.1, camera = 10,
          spawn = { L.pos(0, 0, 40), disc(L, r * 0.75), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(80.0, 170.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FROG, 0.45, "0.6 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Glints", comment = "16 gold glints.", count = 16, z = 60, shape = "ring", radius = r * 0.5, speed = { 30, 90 }, up = 200, drag = 1.5, life = { 0.4, 0.6 },
          size = { 6, 28 }, material = "gen_star", color = c(SUN, 1.3, fade), camera = 30 }),
      },
    })
  end

  -- `a28w_frog_model` (the frog status). Frog: a small green swirl at its feet and bubbles rising; loops, lean.
  E.a28w_frog = function(L)
    return L.system({
      name = "NS_gen_a28w_frog",
      comment = "A28 Q frog: small green swirl at its feet, bubbles rising; loops, lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 220.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Green swirl 120 cm.", material = "gen_swirl", life = 1.0, rate = 1.2, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 200.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 120.0 * %s };"):format(L.S), L.color(c(FROG, 0.7, "0.7 * " .. PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a28e_wave` (W 創念: a wave of creation bouncing from unit to unit; each bounce is sent where it leaves, toward the
  -- next, User.To). A gold beam from one to the next with a flare at each end; 0.45 s, lean (a bounce is a link, not
  -- a ring: vfx shape inventory 2026-11-12).
  E.a28e_wave = function(L) return require("fx_gen.kit").beam(L, { name = "NS_gen_a28e_wave", comment = "A28 W creation bounce: gold beam to the next unit, flares; 0.45 s, lean.",
    tint = { 1.0, 0.8, 0.3 }, col = SUN, n = 40, w = 22, core_k = 1.6, arc = 14, arc_w = 30, mat = "gen_star", arc_k = 1.2, flare = 110, dur = 0.6 }) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a28r_swamp` (E 縛足之沼: each tick of the swamp at the point, radius 500). Lean, it repeats: murky mud bubbles
  -- popping across the area, a dark mud sheen and a faint edge ring; 1.0 s.
  E.a28r_swamp = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a28r_swamp",
      comment = "A28 E binding swamp tick: mud bubbles popping across the area, murky sheen, faint edge ring, 1.0 s; lean.",
      props = { "Color Tint = (0.6, 0.55, 0.25, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 200.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Sheen", comment = "Murky sheen (1.6 x the edge, the glow fades well inside).", material = "gen_glow", life = 1.0, from = edge * 1.55, to = edge * 1.6, z = 2,
          color = c(MUD, 0.35, "0.6 * " .. PULSE) }),
        L.emitter({ name = "NE_Bubbles", comment = "20 mud bubbles across the area, growing then popping.", material = "gen_ring", life = { 0.4, 0.7 }, count = 20, dur = 1.2, face = "ground",
          spawn = { L.pos(0, 0, 4), disc(L, r * 0.85) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 140.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(MUD, 1.5, fade)) } }),
        L.ground({ name = "NE_Edge", comment = "Faint edge ring.", material = "gen_ring", life = 1.0, from = edge * 0.97, to = edge, z = 5, color = c(MUD, 0.9, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a28tw_fire_projectile` (the phoenix's spreading fire bolts). A phoenix-fire bolt with a gold core and a trail of
  -- embers; loops.
  E.a28tw_fire = function(L)
    return L.system({
      name = "NS_gen_a28tw_fire",
      comment = "A28 R phoenix fire bolt: orange-gold fire glow, gold core, ember trail; loops.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 400.0)",
      emitters = {
        L.glow({ name = "NE_Fire", comment = "Fire glow 100 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 120, camera = 30, from = 100, to = 100, color = c(PHOENIX, 1.0, "1.0") }),
        L.glow({ name = "NE_Core", comment = "Flame core 70 cm.", material = "gen_proc_ember_plume", life = 0.08, rate = 25, loop = "Infinite", z = 120, camera = 35, from = 70, to = 70, spin = true, color = c(SUN, 1.2, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "16 embers a second left behind.", rate = 16, loop = "Infinite", world = true, z = 120, radius = 20, speed = { 5, 20 }, up = 30, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 5, 32 }, color = c(PHOENIX, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a28t_phoenix_death` (the phoenix burns out). A burst of phoenix fire: a gold-orange flash, a ring, fire feathers
  -- thrown out and rising embers; 0.8 s.
  E.a28t_phoenix_end = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a28t_phoenix_end",
      comment = "A28 R phoenix burns out: gold-orange flash, fire feathers thrown out, rising embers, 0.8 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      dur = 1.1,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 400.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold-orange flash 260 cm.", material = "gen_glow", life = 0.2, z = 150, camera = 40, from = 200, to = 280, color = c(PHOENIX, 0.9, fade) }),
        L.sparks({ name = "NE_Feathers", comment = "16 fire feathers thrown out.", count = 16, z = 150, radius = 40, speed = { 300, 600 }, up = 100, drag = 2.5, life = { 0.3, 0.5 },
          size = { 10, 60 }, color = c(SUN, 1.3, fade), camera = 30 }),
        L.sparks({ name = "NE_Embers", comment = "14 embers rising.", count = 14, z = 60, shape = "ring", radius = 60, speed = { 10, 40 }, up = 300, drag = 1.0, life = { 0.5, 0.8 },
          size = { 5, 26 }, color = c(PHOENIX, 1.4, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a28te_meteors` (天火 channel: each wave of heaven's fire on the point, radius 700-900; the smallest is drawn).
  -- Lean, it repeats: eight fire streaks falling into the area, a ring to the 700 edge and flames licking up; 1.0 s.
  E.a28te_meteors = function(L)
    local fade = L.FADE
    local r = radius(700)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a28te_meteors",
      comment = "A28 R heaven fire wave: 8 fire streaks falling into the area, ring to the 700 edge, flames, 1.0 s; lean.",
      props = { "Color Tint = (1.0, 0.5, 0.15, 1.0)" },
      dur = 1.3,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Fall", comment = "8 fire streaks falling from 700 cm.", material = "gen_streak", life = 0.35, count = 8, dur = 1.3, camera = 20, face = "velocity",
          spawn = { L.pos(0, 0, 700), disc(L, r * 0.7), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -2000.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(70.0, 300.0) * %s };"):format(L.S), L.color(c(PHOENIX, 1.2, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 120 cm -> the edge.", material = "gen_shock", life = 0.35, at = 0.33, from = 120, to = edge, ease = "out", z = 5, color = c(PHOENIX, 0.8, fade) }),
        L.emitter({ name = "NE_Flames", comment = "12 flame tongues across the area.", material = "gen_proc_ember_plume", life = { 0.4, 0.6 }, count = 12, dur = 1.3, camera = 20,
          spawn = { L.pos(0, 0, 20), disc(L, r * 0.75), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 150.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(130.0, 60.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(PHOENIX, 0.9, PULSE)) } }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `a28r_gesture` (R 沼澤 cast, on 秀吉; batch115: no effect, the white placeholder disc). Calling the swamp up
  -- (strength 2; the swamp stays NS_gen_a28r_swamp at the point): a dark mud under-glow, a sun-gold flash at his
  -- raised hand 50 -> 110 cm, 6 mud drops falling off it and a gold glint; 0.3 s. Every channel <= 1.8.
  E.a28r_beckon = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a28r_beckon",
      comment = "A28 R swamp cast, on him: dark mud under-glow, sun-gold hand flash, falling mud drops, glint; 0.3 s, lean.",
      props = { "Color Tint = (0.6, 0.55, 0.25, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 110 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 110, camera = 30, sort = -1, from = 90, to = 110,
          color = ("float4(0.08, 0.06, 0.02, 0.45 * %s)"):format(fade) }),
        -- r2 (b115 raw 435-437: a small gold dot under the shared cast flash): bigger, a deeper sun orange, a ray flare.
        L.glow({ name = "NE_Flash", comment = "Sun-orange flash 80 -> 150 cm at his raised hand, 0.2 s.", material = "gen_alice_glow", life = 0.2, z = 130, camera = 45, from = 80, to = 150, x = 25,
          color = ("float4(1.75, 1.05, 0.22, 1.0 * %s)"):format(fade) }),
        L.glow({ name = "NE_Rays", comment = "Sun ray flare 70 -> 130 cm, turned at random, 0.14 s.", material = "gen_flare_rays", life = 0.14, z = 130, camera = 50, from = 70, to = 130, x = 25, spin = true,
          color = ("float4(1.75, 1.2, 0.3, 0.9 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Mud", comment = "6 mud drops shaken off, falling.", count = 6, z = 140, radius = 20, speed = { 60, 140 }, up = -200, drag = 1.0,
          life = { 0.2, 0.32 }, size = { 5, 14 }, material = "gen_alice_spark", color = ("float4(0.75, 0.6, 0.28, 0.9 * %s)"):format(fade), camera = 40 }),
        L.glow({ name = "NE_Glint", comment = "Gold glint 35 cm, 0.08 s: the peak.", material = "gen_alice_star4", life = 0.08, z = 140, camera = 50, from = 35, to = 25, x = 25, spin = true,
          color = ("float4(1.75, 1.35, 0.45, 1.0 * %s)"):format(fade) }),
      },
    })
  end

end
