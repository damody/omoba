-- C02 明智秀滿's own effects (docs/character_pipeline/packages/akechi_hidemitsu/v3.lua): the lake crossing: a mirage
-- wave, a flash along the lake, mirage strikes and the tempest that ends in an execution. Lake aqua for the mirage and
-- the tempest, steel white for the strikes, execution crimson. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. A `to` cue is drawn at its source.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local LAKE = { 0.8, 2.4, 2.8 }
  local STEEL = { 2.4, 2.6, 2.9 }
  local EXEC = { 2.8, 0.3, 0.35 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function flash(L, name, comment, col, size)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(col[1] / 3, col[2] / 3, col[3] / 3) },
      dur = 0.5,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = ("Flash %d cm."):format(size), material = "gen_glow", life = 0.18, z = 100, camera = 40, from = size * 0.7, to = size, color = c(col, 0.9, fade) }),
        L.glow({ name = "NE_Cut", comment = ("Cut %d cm."):format(size), material = "gen_streak", life = 0.2, z = 100, camera = 40, from = size * 0.8, to = size, spin = true, color = c(col, 1.2, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c02w_mirage_wave` (Q mirage wave in flight, 150 widening to 400). An aqua crescent and a wake of spray; loops.
  E.c02w_wave = function(L)
    local w = radius(275) * 2
    return L.system({
      name = "NS_gen_c02w_wave",
      comment = "C02 Q mirage wave in flight: aqua crescent, glow, wake of spray; loops.",
      props = { "Color Tint = (0.27, 0.8, 0.93, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-500.0, -500.0, -50.0, 500.0, 500.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Crescent", comment = ("Crescent %d cm."):format(math.floor(w)), material = "gen_crescent", life = 0.06, rate = 20, loop = "Infinite", z = 90, camera = 30, from = w, to = w,
          color = c(LAKE, 1.0, "1.0") }),
        L.glow({ name = "NE_Glow", comment = "Glow 200 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 90, camera = 25, from = 200, to = 200, color = c(LAKE, 0.4, "1.0") }),
        L.sparks({ name = "NE_Spray", comment = "14 spray drops a second left behind.", rate = 14, loop = "Infinite", world = true, z = 80, radius = w * 0.3, speed = { 5, 20 }, up = 40, drag = 1.0,
          life = { 0.25, 0.4 }, size = { 6, 18 }, color = c(LAKE, 1.1, L.FADE), camera = 20 }),
      },
    })
  end

  -- `c02w_hit` (each foe the wave passes), `c02w_screen_flash` and `c02r_screen_flash` (a mirage strike). Lean flashes.
  E.c02w_hit = function(L) return flash(L, "NS_gen_c02w_hit", "C02 Q wave hit: aqua flash and cut, 0.3 s; lean.", LAKE, 120) end
  E.c02_mirage_flash = function(L) return flash(L, "NS_gen_c02_mirage_flash", "C02 mirage strike: steel flash and cut, 0.3 s; lean.", STEEL, 140) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c02e_glowing_hands` (W lake-crossing haste on him). Lean: an aqua glow at his hands and drops falling; loops.
  E.c02e_hands = function(L)
    return L.system({
      name = "NS_gen_c02e_hands",
      comment = "C02 W lake crossing: aqua glow at his hands, drops falling; loops, lean.",
      props = { "Color Tint = (0.27, 0.8, 0.93, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 80 cm at his hands.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 100, camera = 40, from = 75, to = 85, color = c(LAKE, 0.8, "0.8 * " .. PULSE) }),
        L.sparks({ name = "NE_Drops", comment = "5 drops a second.", rate = 5, loop = "Infinite", z = 100, radius = 30, speed = { 5, 15 }, up = -80, drag = 1.0, life = { 0.4, 0.6 },
          size = { 4, 12 }, color = c(LAKE, 1.2, L.FADE), camera = 40 }),
      },
    })
  end

  -- `c02e_flash_path` (W the flash along the lake, drawn where he left). A splash of water, an aqua ring and an
  -- afterimage glow; 0.6 s.
  E.c02e_flash = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c02e_flash",
      comment = "C02 W lake flash: afterimage glow, splash, 0.6 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.27, 0.8, 0.93, 1.0)" },
      dur = 0.8,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_After", comment = "Afterimage 300 cm.", material = "gen_glow", life = 0.45, z = 100, camera = 30, from = 300, to = 200, color = c(LAKE, 1.1, fade) }),
        L.sparks({ name = "NE_Splash", comment = "22 drops.", count = 22, z = 20, shape = "ring", radius = 40, speed = { 150, 300 }, up = 300, drag = 2.0, life = { 0.35, 0.55 }, size = { 5, 16 },
          color = c(LAKE, 1.2, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c02t_tempest_buff` (R tempest on him, 30 s, riptides within 400). An aqua ring at the 400 edge and a water swirl
  -- at his feet; loops.
  E.c02t_tempest = function(L)
    local r = radius(400)
    return L.system({
      name = "NS_gen_c02t_tempest",
      comment = "C02 R tempest: water swirl 220 cm at his feet; loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.27, 0.8, 0.93, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 240.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Swirl 220 cm.", material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 240.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 220.0 * %s };"):format(L.S), L.color(c(LAKE, 1.0, "0.8 * " .. PULSE)) } }),
      },
    })
  end

  -- `c02t_riptide` (each foe the tempest strikes). Lean: a water splash and a small ring; 0.4 s.
  E.c02t_riptide = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c02t_riptide",
      comment = "C02 R riptide on a foe: water splash, ring 40 -> 170 cm, 0.4 s; lean.",
      props = { "Color Tint = (0.27, 0.8, 0.93, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.sparks({ name = "NE_Splash", comment = "8 drops.", count = 8, z = 20, shape = "ring", radius = 30, speed = { 80, 160 }, up = 260, drag = 2.0, life = { 0.3, 0.45 }, size = { 5, 15 },
          color = c(LAKE, 1.2, fade), camera = 30 }),
      },
    })
  end

  -- `c02t_execute` (the leaping execution at the target's place) and `c02t_execute_fail` (the leap that does not kill).
  -- A crimson crossed cut and a flash; the failed one smaller and steel.
  local function execute(L, name, comment, col, size)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(col[1] / 3, col[2] / 3, col[3] / 3) },
      dur = 0.8,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Cuts", comment = ("Crossed cuts %d cm."):format(size), material = "gen_cut_cross", life = 0.35, z = 100, camera = 40, from = size * 0.8, to = size, color = c(col, 1.2, fade) }),
        L.glow({ name = "NE_Flash", comment = "Flash.", material = "gen_glow", life = 0.2, z = 100, camera = 40, from = size * 0.5, to = size * 0.7, color = c(col, 0.7, fade) }),
      },
    })
  end
  E.c02t_execute = function(L) return execute(L, "NS_gen_c02t_execute", "C02 R execution: crimson crossed cuts 260 cm, flash, 0.6 s. No ring (vfx shape inventory 2026-11-12).", EXEC, 260) end
  E.c02t_execute_fail = function(L) return execute(L, "NS_gen_c02t_execute_fail", "C02 R leap without a kill: steel crossed cuts 170 cm, flash, 0.6 s. No ring (vfx shape inventory 2026-11-12).", STEEL, 170) end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `c02t_echo_slam_gesture` (T 浩瀚之力: a hit by chance strikes every foe round him, on 秀滿; batch115: no effect, the
  -- white placeholder disc). The lake surging out of him (strength 2): a dark under-glow, a lake-blue ring standing
  -- round him 80 -> 220 cm, a lake flash and 10 droplets flung round; 0.3 s. Standing, not a ground ring. c02 is in
  -- hdr_check.CAPPED.
  E.c02t_surge = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c02t_surge",
      comment = "C02 T vastness proc, on him: dark under-glow, lake-blue standing ring, flash, droplets; 0.3 s, lean.",
      props = { "Color Tint = (0.27, 0.8, 0.93, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 130 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 100, camera = 30, sort = -1, from = 110, to = 130,
          color = ("float4(0.01, 0.04, 0.06, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Ring", comment = "Lake-blue ring standing round him 80 -> 220 cm, 0.22 s.", material = "gen_ring", life = 0.22, z = 100, camera = 35, from = 80, to = 220,
          color = ("float4(0.45, 1.4, 1.75, 0.8 * %s)"):format(fade) }),
        L.glow({ name = "NE_Flash", comment = "Lake flash 60 -> 40 cm, 0.08 s: the peak.", material = "gen_alice_star4", life = 0.08, z = 105, camera = 50, from = 60, to = 40, spin = true,
          color = ("float4(0.6, 1.5, 1.75, 1.0 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Drops", comment = "10 lake droplets flung round.", shape = "ring", count = 10, z = 90, radius = 40, speed = { 160, 300 }, up = 80, drag = 3.0,
          life = { 0.15, 0.28 }, size = { 4, 16 }, material = "gen_alice_spark", color = ("float4(0.5, 1.45, 1.75, 0.85 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

  -- `c02t_leap_gesture` (T execution wind-up, on 秀滿; batch115: no effect, the white placeholder disc). The breath held
  -- before the leap (strength 2; method 4 dark and gather): a dark under-glow, a lake-steel glow drawn in 150 -> 60
  -- cm and 6 steel streaks pulled in; 0.35 s. c02 is in hdr_check.CAPPED.
  E.c02t_gather = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c02t_gather",
      comment = "C02 T wind-up, on him: dark under-glow, lake-steel glow drawn in, steel streaks pulled in; 0.35 s, lean.",
      props = { "Color Tint = (0.27, 0.8, 0.93, 1.0)" },
      dur = 0.5,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 120 cm, 0.32 s.", material = "gen_alice_dark", life = 0.32, z = 100, camera = 30, sort = -1, from = 110, to = 120,
          color = ("float4(0.01, 0.03, 0.06, 0.45 * %s)"):format(fade) }),
        -- batch116 (b115 輕: raw 142, the first frame a big pale ball): starts smaller and lower, the lake hue kept.
        L.glow({ name = "NE_Gather", comment = "Lake-steel glow drawn in 120 -> 50 cm, 0.3 s.", material = "gen_alice_glow", life = 0.3, z = 105, camera = 40, from = 120, to = 50,
          color = ("float4(0.3, 0.95, 1.25, 0.55 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Pull", comment = "6 steel streaks pulled in toward him.", count = 6, z = 105, radius = 90, speed = { -260, -160 }, up = 0, drag = 1.0,
          life = { 0.18, 0.26 }, size = { 4, 50 }, material = "gen_streak", color = ("float4(1.4, 1.6, 1.75, 0.75 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

end
