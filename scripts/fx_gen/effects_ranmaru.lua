-- A31 森蘭丸's own effects (docs/character_pipeline/packages/mori_ranmaru/v3.lua): Nobunaga's young page as a fleet
-- archer: an echoing rain of arrows, a flash step, a storm arrow and 「五月雨」, the early-summer rain of split arrows.
-- Sky blue for his arrows, blossom pink for the flash step. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The rain's slow and the storm arrow's stun
-- keep the shared looks; spell_hint marks the storm's area as for everyone.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SKY = { 0.6, 1.5, 2.8 }
  local PINK = { 2.6, 0.9, 1.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a31w_arrow_rain` (Q 響雨 at the point, radius 700, for its 5 s duration). The rain: blue arrow streaks falling
  -- across the area, small splashes where they land and a faint edge ring; loops for the cue's duration.
  E.a31w_rain = function(L)
    local r = radius(700)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a31w_rain",
      comment = "A31 Q echoing rain: blue arrow streaks falling across the area, landing splashes, faint edge ring; loops.",
      props = { "Color Tint = (0.25, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Arrows", comment = "28 arrow streaks a second falling from 600 cm.", material = "gen_streak", life = 0.3, rate = 28, loop = "Infinite", camera = 20, face = "velocity",
          spawn = { L.pos(0, 0, 600), disc(L, r * 0.9), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -2000.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(36.0, 230.0) * %s };"):format(L.S), L.color(c(SKY, 1.4, "1.0")) } }),
        L.emitter({ name = "NE_Splash", comment = "18 small ring splashes a second on the floor.", material = "gen_ring", life = 0.3, rate = 18, loop = "Infinite", face = "ground",
          spawn = { L.pos(0, 0, 4), disc(L, r * 0.9) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(30.0, 100.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(SKY, 0.9, L.FADE)) } }),
        L.ground({ name = "NE_Edge", comment = "Faint edge ring.", material = "gen_ring", life = 1.0, rate = 2.5, loop = "Infinite", from = edge * 0.97, to = edge, z = 5, color = c(SKY, 0.7, "0.4 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a31e_blink_start` (W 瞬步, where he leaves). Blossom pink: a flash, a ring and petals scattered; 0.45 s.
  E.a31e_leave = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a31e_leave",
      comment = "A31 W flash step leave: pink flash, petals scattered, 0.45 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.45, 0.8, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Pink flash 160 cm.", material = "gen_glow", life = 0.16, z = 100, camera = 40, from = 130, to = 170, color = c(PINK, 0.8, fade) }),
        L.sparks({ name = "NE_Petals", comment = "14 petals scattered.", count = 14, z = 100, radius = 40, speed = { 150, 320 }, up = 80, drag = 2.5, life = { 0.35, 0.5 }, size = { 8, 24 },
          material = "gen_star", color = c(PINK, 1.2, fade), camera = 35 }),
      },
    })
  end

  -- `a31e_blink_end` (where he arrives). A pink flash, a ring drawn inward and petals drifting down; 0.5 s.
  E.a31e_arrive = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a31e_arrive",
      comment = "A31 W flash step arrive: pink flash, petals drifting down, 0.5 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.45, 0.8, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Pink flash 150 cm.", material = "gen_glow", life = 0.16, z = 100, camera = 40, from = 170, to = 120, color = c(PINK, 0.8, fade) }),
        L.sparks({ name = "NE_Petals", comment = "16 petals drifting down round him.", count = 16, z = 260, shape = "ring", radius = 70, speed = { 10, 40 }, up = -120, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 14, 36 }, material = "gen_star", color = c(PINK, 1.2, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a31r_arrow` (E 嵐矢: the storm arrow in flight). A long sky-blue streak with a bright head and a trail of wind
  -- glints; loops.
  E.a31r_arrow = function(L)
    return L.system({
      name = "NS_gen_a31r_arrow",
      comment = "A31 E storm arrow in flight: long sky-blue streak, bright head, wind glint trail; loops.",
      props = { "Color Tint = (0.4, 0.7, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Shaft", comment = "Streak 40 x 220 cm along the flight.", material = "gen_streak", life = 0.06, rate = 25, loop = "Infinite", face = "axis",
          spawn = { L.pos(0, 0, 100) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(40.0, 220.0) * %s };"):format(L.S), L.color(c(SKY, 1.2, "1.0")) } }),
        L.glow({ name = "NE_Head", comment = "Head glow 80 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 30, from = 80, to = 80, color = c(SKY, 1.0, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "16 wind glints a second left behind.", rate = 16, loop = "Infinite", world = true, z = 100, radius = 20, speed = { 10, 30 }, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 5, 24 }, material = "gen_star", color = c(SKY, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a31r_impact` (the storm arrow hits, stun). A blue burst: a flash, a ring and wind streaks; 0.45 s.
  E.a31r_impact = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a31r_impact",
      comment = "A31 E storm arrow hit: blue flash, wind streaks, 0.45 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.4, 0.7, 1.0, 1.0)" },
      dur = 0.7,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Blue flash 160 cm.", material = "gen_glow", life = 0.15, z = 100, camera = 40, from = 120, to = 170, color = c(SKY, 0.9, fade) }),
        L.sparks({ name = "NE_Wind", comment = "12 wind streaks.", count = 12, z = 100, radius = 15, speed = { 300, 600 }, up = 60, drag = 3.0, life = { 0.15, 0.3 }, size = { 5, 34 },
          color = c(SKY, 1.3, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a31t_arrow_storm` (R 五月雨 channel at the point, radius 600, for the channel). Lean: a sky-blue edge ring and
  -- blue glints rising across the area; loops for the cue's duration (the arrows are a31t_split_arrow).
  E.a31t_storm = function(L)
    local r = radius(600)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a31t_storm",
      comment = "A31 R samidare channel: sky-blue edge ring, blue glints rising across the area; loops, lean.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = edge * 0.97, to = edge, z = 5, color = c(SKY, 0.8, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Glints", comment = "10 glints a second rising across the area.", rate = 10, loop = "Infinite", z = 20, shape = "ring", radius = r * 0.6, speed = { 5, 20 }, up = 150,
          drag = 1.0, life = { 0.5, 0.8 }, size = { 6, 22 }, material = "gen_star", color = c(SKY, 1.1, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a31t_split_arrow` (every split arrow: on each attack and each volley, so many at once). Lean: a blue streak and
  -- a head glow; loops.
  -- A part of an arrow in flight: its front end is 17 cm ahead of the source, the rest behind; gone when the arrow lands.
  local function flying(L, o)
    local long = o.grow and ("(%s * saturate(Particles.Age / 0.14))"):format(o.long) or tostring(o.long)
    local at = ("Position Particles.Position = hlsl { Engine.Owner.Position + (Engine.Owner.SystemXAxis * (17.0 - %s * 0.5) + float3(0.0, 0.0, 100.0)) * %s };"):format(long, L.S)
    local text = L.emitter({ name = o.name, comment = o.comment, material = o.material, life = 20.0, count = 1, dur = 20.0, world = true, face = "velocity", camera = 10,
      spawn = { at }, update = { at, "Vector Particles.Velocity = hlsl { Engine.Owner.SystemXAxis * 10.0 };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s };"):format(o.w, long, L.S), L.color(o.color) } })
    return (text:gsub("InactiveResponse = Complete", "InactiveResponse = Kill", 1))
  end
  E.a31t_split_arrow = function(L)
    return L.system({
      name = "NS_gen_a31t_split_arrow",
      comment = "A31 R split arrow in flight: blue streak, head glow; loops, lean.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 300.0)",
      emitters = {
        -- 2026-12-26: up to 5 leave him on every attack and a full streak ran through his body. One particle a part, so
        -- the streak grows out behind the head (0.14 s), like his own arrow (om-cue NS_omfre_arrow).
        flying(L, { name = "NE_Shaft", comment = "Streak 16 x 130 cm behind the head.", material = "gen_streak", w = 16, long = 130, grow = true, color = c(SKY, 1.0, "1.0") }),
        flying(L, { name = "NE_Head", comment = "Slim head 18 x 34 cm.", material = "gen_glow", w = 18, long = 34, color = c(SKY, 1.0, "1.0") }),
      },
    })
  end

  -- `a31t_attack_gesture` (each attack during 五月雨, on 蘭丸; batch114: it had no effect and drew the white placeholder
  -- disc over his head every shot). The rain loosed: a soft dark under-glow, a sky-blue release flash at the bow
  -- (chest height), a four-point glint and 5 blue motes; 0.25 s, small (method 4: every attack, strength <= 2). Every
  -- channel <= 1.8 (hdr_check.CAPPED_SYSTEMS).
  E.a31t_loose = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a31t_loose",
      comment = "A31 R each attack, on him: dark under-glow, sky-blue release flash, four-point glint, motes; 0.25 s, small.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      dur = 0.4,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 60 cm, 0.2 s.", material = "gen_alice_dark", life = 0.2, z = 105, camera = 30, sort = -1, from = 55, to = 65,
          color = ("float4(0.02, 0.05, 0.12, 0.4 * %s)"):format(fade) }),
        -- r2 (b114 1:1: at his chest it read as nothing): out at the bow, 45 cm toward the target (the system faces it), larger.
        L.glow({ name = "NE_Flash", comment = "Release flash 50 -> 90 cm at the bow, 45 cm toward the target, 0.12 s: the shot's peak.", material = "gen_alice_glow", life = 0.12, x = 45, z = 110,
          camera = 40, from = 50, to = 90, color = c(SKY, 0.6, fade) }),
        L.glow({ name = "NE_Glint", comment = "Four-point glint 70 cm at the bow, turned at random, 0.14 s.", material = "gen_alice_star4", life = 0.14, x = 45, z = 110, camera = 45, from = 70, to = 50,
          spin = true, color = c(SKY, 0.6, fade) }),
        L.sparks({ name = "NE_Motes", comment = "5 blue motes.", count = 5, z = 110, radius = 8, speed = { 100, 220 }, up = 30, drag = 3.0, life = { 0.12, 0.25 }, size = { 3, 12 },
          material = "gen_alice_spark", color = c(SKY, 0.6, fade), camera = 40 }),
      },
    })
  end

  -- `a31t_split_hit` (a split arrow hits). Lean: a small blue flash and a few glints; 0.3 s.
  E.a31t_split_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a31t_split_hit",
      comment = "A31 R split arrow hit: small blue flash, glints, 0.3 s; lean.",
      props = { "Color Tint = (0.26, 0.72, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 220.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Blue flash 90 cm.", material = "gen_glow", life = 0.12, z = 100, camera = 40, from = 70, to = 100, color = c(SKY, 0.9, fade) }),
        L.sparks({ name = "NE_Glints", comment = "6 glints.", count = 6, z = 100, radius = 10, speed = { 150, 300 }, up = 40, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 22 },
          material = "gen_star", color = c(SKY, 1.3, fade), camera = 40 }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `a31w_cast_gesture` (W 響雨 cast, on 蘭丸; batch115: no effect, the white placeholder disc). The volley loosed up
  -- into the sky before the rain falls at the point (strength 2; the rain stays NS_gen_a31w_rain): a dark
  -- under-glow, 7 sky-blue streaks shooting up off the bow, a sky flash at the bow; 0.3 s. Every channel <= 1.8.
  E.a31w_volley = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a31w_volley",
      comment = "A31 W arrow rain cast, on him: dark under-glow, sky-blue streaks shot up off the bow, bow flash; 0.3 s, lean.",
      props = { "Color Tint = (0.25, 0.6, 1.0, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 95 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 120, camera = 30, sort = -1, from = 80, to = 95,
          color = ("float4(0.02, 0.04, 0.08, 0.45 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Volley", comment = "7 sky-blue arrow streaks shooting up off the bow.", count = 7, z = 130, radius = 15, speed = { 20, 60 }, up = 900, drag = 1.0,
          life = { 0.22, 0.32 }, size = { 16, 120 }, material = "gen_streak", color = ("float4(0.1, 0.42, 1.15, 1.0 * %s)"):format(fade), camera = 40 }),
        -- r2 (b115 raw 96-106: the streaks read as the shared cast's white ones): thicker and deeper blue, a bigger flash.
        L.glow({ name = "NE_Flash", comment = "Sky flash 90 -> 50 cm at the bow, 0.12 s: the loose.", material = "gen_alice_star4", life = 0.12, z = 130, camera = 50, from = 90, to = 50, x = 30, spin = true,
          color = ("float4(0.4, 1.0, 1.75, 1.0 * %s)"):format(fade) }),
      },
    })
  end

end
