-- C08 加藤段藏's own effects (docs/character_pipeline/packages/kato_danzo/v3.lua): the demon ninja: a vanishing
-- step, the blood hunt, a scattering of blades, the kite-chain hook and the demon swallow. Ninja dusk-violet for the
-- step, blood crimson for the hunt, blade steel for the scattering and the chain. Same units and rules as effects.lua
-- (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. A `to` cue is drawn at its
-- source. The step is a stealth: its look is a faint wisp only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local DUSK = { 1.4, 0.8, 2.2 }
  local BLOOD = { 2.6, 0.3, 0.3 }
  local STEEL = { 2.2, 2.4, 2.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function hit(L, name, comment, col, size, n)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(col[1] / 3, col[2] / 3, col[3] / 3) },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Cut", comment = ("Cut %d cm."):format(size), material = "gen_cut_cross", life = 0.25, z = 100, camera = 40, from = size * 0.8, to = size, color = c(col, 1.2, fade) }),
        L.sparks({ name = "NE_Spray", comment = ("%d drops."):format(n), count = n, z = 100, radius = 10, speed = { 120, 240 }, up = 60, drag = 2.5, life = { 0.2, 0.3 }, size = { 4, 12 },
          color = c(col, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c08d_vendetta_start` (D vanishing step on him, a stealth). Lean: a faint dusk wisp at his feet; loops.
  E.c08d_step = function(L)
    return L.system({
      name = "NS_gen_c08d_step",
      comment = "C08 D vanishing step: faint dusk wisps at his feet; loops, lean.",
      props = { "Color Tint = (0.47, 0.27, 0.73, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 200.0)",
      emitters = {
        L.sparks({ name = "NE_Wisps", comment = "3 wisps a second.", rate = 3, loop = "Infinite", z = 20, radius = 30, speed = { 5, 15 }, up = 50, drag = 1.0, life = { 0.5, 0.8 },
          size = { 15, 30 }, material = "gen_proc_gunpowder_haze", color = c(DUSK, 0.5, L.FADE), camera = 20 }),
      },
    })
  end

  -- `c08d_vendetta_crit` (D the blow out of the step, drawn at him). A dusk-violet crossed cut; 0.4 s.
  E.c08d_crit = function(L) return hit(L, "NS_gen_c08d_crit", "C08 D step blow: dusk-violet crossed cut 150 cm, 6 sparks, 0.4 s.", DUSK, 150, 6) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c08w_vendetta` (W blood hunt on the target and each tick). Lean: a crimson cut and drops; 0.4 s.
  E.c08w_hunt = function(L) return hit(L, "NS_gen_c08w_hunt", "C08 W blood hunt: crimson crossed cut 120 cm, 6 drops, 0.4 s; lean.", BLOOD, 120, 6) end

  -- `c08w_poison` (W blood hunt bleed on the foe, 10.5 s). Lean: blood drops falling from it and a crimson ring; loops.
  E.c08w_bleed = function(L)
    return L.system({
      name = "NS_gen_c08w_bleed",
      comment = "C08 W bleed: blood drops falling, loops, lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.87, 0.1, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-130.0, -130.0, -20.0, 130.0, 130.0, 240.0)",
      emitters = {
        L.sparks({ name = "NE_Drops", comment = "5 drops a second.", rate = 5, loop = "Infinite", z = 100, radius = 30, speed = { 5, 15 }, up = -120, drag = 0.5, life = { 0.4, 0.6 },
          size = { 4, 12 }, color = c(BLOOD, 1.1, L.FADE), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c08e_quill_spray` (E scattering blades at him, radius 500). Steel blades flung out to the 500 edge and a ring;
  -- 0.6 s.
  E.c08e_spray = function(L)
    local fade = L.FADE
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_c08e_spray",
      comment = "C08 E scattering blades: 20 steel blades flung out, 0.6 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.73, 0.8, 0.93, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.sparks({ name = "NE_Blades", comment = "20 blades flung out.", count = 20, z = 90, shape = "ring", radius = 40, speed = { 900, 1200 }, drag = 1.5, life = { 0.3, 0.4 },
          size = { 6, 40 }, color = c(STEEL, 1.3, fade), camera = 30 }),
      },
    })
  end

  -- `c08e_explosion` (each foe the blades strike). Lean: a steel crossed cut; 0.4 s.
  E.c08e_hit = function(L) return hit(L, "NS_gen_c08e_hit", "C08 E blade hit: steel crossed cut 110 cm, 5 sparks, 0.4 s; lean.", STEEL, 110, 5) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c08r_hook_throw` (R the hook thrown, at him) and `c08r_chain` (each link of the chain, drawn at its start). Lean:
  -- a steel glint and a short streak; 0.3 s.
  E.c08r_chain = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c08r_chain",
      comment = "C08 R kite chain: steel glint, short streak, 0.3 s; lean.",
      props = { "Color Tint = (0.73, 0.8, 0.93, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Glint", comment = "Glint 70 cm.", material = "gen_star", life = 0.2, z = 100, camera = 40, from = 50, to = 80, spin = true, color = c(STEEL, 1.2, fade) }),
        L.glow({ name = "NE_Streak", comment = "Streak 90 cm.", material = "gen_streak", life = 0.2, z = 100, camera = 40, from = 70, to = 90, spin = true, color = c(STEEL, 1.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c08t_cheese` (T the demon swallow, drawn at him). A dark violet maw: a swirl, smoke drawn in and a flash; 0.8 s.
  E.c08t_swallow = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c08t_swallow",
      comment = "C08 T demon swallow: dark violet swirl, smoke drawn in, flash, 0.8 s.",
      props = { "Color Tint = (0.47, 0.27, 0.73, 1.0)" },
      dur = 1.0,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Maw", comment = "Swirl 240 -> 100 cm.", material = "gen_swirl", life = 0.6, z = 110, camera = 30, from = 240, to = 100, spin = true, color = c(DUSK, 1.1, PULSE) }),
        L.glow({ name = "NE_Smoke", comment = "Smoke 220 -> 120 cm.", material = "gen_proc_gunpowder_haze", life = 0.6, z = 100, camera = 25, from = 220, to = 120, color = c(DUSK, 0.5, PULSE) }),
        L.glow({ name = "NE_Flash", comment = "Flash 140 cm at 0.5 s.", material = "gen_glow", life = 0.2, at = 0.5, z = 110, camera = 40, from = 110, to = 150, color = c(DUSK, 0.9, fade) }),
      },
    })
  end

  -- `c08t_no_draw` (T the swallowed foe, hidden inside him). Lean: a faint violet glow at his belly; loops.
  E.c08t_inside = function(L)
    return L.system({
      name = "NS_gen_c08t_inside",
      comment = "C08 T swallowed: faint violet glow 90 cm; loops, lean.",
      props = { "Color Tint = (0.47, 0.27, 0.73, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 90 cm.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 90, camera = 30, from = 85, to = 95, color = c(DUSK, 0.6, "0.8 * " .. PULSE) }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `c08r_cast_gesture` (R hook wind-up, on 段藏; batch115: no effect, the white placeholder disc). The hook swung back
  -- before the throw (strength 2; the chain stays NS_gen_c08r_chain): a dark under-glow, a dusk-violet glow drawn in
  -- 120 -> 60 cm and a steel glint at his hand; 0.3 s. c08 is in hdr_check.CAPPED.
  E.c08r_windup = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c08r_windup",
      comment = "C08 R hook wind-up, on him: dark under-glow, dusk glow drawn in, steel glint at the hand; 0.3 s, lean.",
      props = { "Color Tint = (0.47, 0.27, 0.73, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 105 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 110, camera = 30, sort = -1, from = 90, to = 105,
          color = ("float4(0.03, 0.02, 0.06, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Gather", comment = "Dusk-violet glow drawn in 120 -> 60 cm, 0.25 s.", material = "gen_alice_glow", life = 0.25, z = 110, camera = 40, from = 120, to = 60,
          color = ("float4(1.0, 0.55, 1.6, 0.6 * %s)"):format(fade) }),
        L.glow({ name = "NE_Glint", comment = "Steel glint 35 cm at his hand, 0.1 s.", material = "gen_alice_star4", life = 0.1, z = 120, camera = 50, from = 35, to = 25, x = 30, spin = true,
          color = ("float4(1.4, 1.5, 1.75, 1.0 * %s)"):format(fade) }),
      },
    })
  end

end
