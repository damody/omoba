-- B35 上泉信綱's own effects (docs/character_pipeline/packages/kamiizumi_nobutsuna/v3.lua): the sword saint: a focused
-- spirit, a sword wave, a disarming counter that drinks life and the Hiten pierce. Sword silver-azure throughout, life
-- green-white for the drink. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game
-- units is R * 100 / 78 hero centimetres. The wave's slow keeps the shared slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SWORD = { 1.6, 2.2, 3.0 }
  local LIFE = { 1.4, 2.8, 1.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  -- `b35r_attack_gesture` (E 無刀取: the counter when he is struck, on 信綱; batch114: no effect, the white placeholder
  -- disc). The sword saint turning the blow aside (strength 2; the drink that follows stays NS_gen_b35r_drink): a dark
  -- under-glow, a silver-azure parry flash 60 -> 100 cm, a thin parry arc and 5 silver chips; 0.25 s. b35 is in
  -- hdr_check.CAPPED; drawn under 1.8 anyway.
  E.b35r_parry = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b35r_parry",
      comment = "B35 E disarming counter, on him: dark under-glow, silver-azure parry flash, parry arc, silver chips; 0.25 s, lean.",
      props = { "Color Tint = (0.6, 0.8, 1.0, 1.0)" },
      dur = 0.4,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 90 cm, 0.22 s.", material = "gen_alice_dark", life = 0.22, z = 105, camera = 30, sort = -1, from = 90, to = 85,
          color = ("float4(0.02, 0.04, 0.08, 0.45 * %s)"):format(fade) }),
        -- r2 (b114c raw 576-577: the flash over his chest read as a plain white blob, method 7.6 rule 7): dimmer and bluer.
        -- batch115 (b114 acceptance 輕: the azure was lost under the hit flash and his E drink glow, all on his chest): the
        -- flash and the arc 40 cm forward, out on his blade, off the struck point.
        L.glow({ name = "NE_Flash", comment = "Azure parry flash 60 -> 100 cm, 40 cm forward on the blade, 0.12 s: the peak.", material = "gen_alice_star4", life = 0.12, x = 40, z = 110, camera = 50, from = 60, to = 100, spin = true,
          color = ("float4(0.35, 0.75, 1.5, %s)"):format(fade) }),
        L.glow({ name = "NE_Arc", comment = "Thin parry arc 90 -> 120 cm, 40 cm forward, turned at random, 0.16 s.", material = "gen_crescent", life = 0.16, x = 40, z = 110, camera = 45, from = 90, to = 120, spin = true,
          color = c(SWORD, 0.5, fade) }),
        L.sparks({ name = "NE_Chips", comment = "5 silver chips.", count = 5, z = 110, radius = 10, speed = { 150, 300 }, up = 40, drag = 3.0, life = { 0.12, 0.22 }, size = { 3, 14 },
          color = c(SWORD, 0.55, fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b35w_aura_fx` (Q focus on him, 20 s, stacks). Lean: an azure ring at his feet and motes rising; loops.
  E.b35w_focus = function(L)
    return L.system({
      name = "NS_gen_b35w_focus",
      comment = "B35 Q sword focus: azure ring at his feet, motes rising; loops, lean.",
      props = { "Color Tint = (0.53, 0.73, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 280.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Ring 140 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 135, to = 145, z = 4, color = c(SWORD, 0.9, "0.8 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "6 motes a second.", rate = 6, loop = "Infinite", z = 20, shape = "ring", radius = 55, speed = { 5, 15 }, up = 150, drag = 1.0, life = { 0.6, 0.9 },
          size = { 5, 15 }, color = c(SWORD, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b35e_sword_wave` (W sword wave in flight, width 150). A silver crescent and a short wake; loops.
  E.b35e_wave = function(L)
    local w = radius(150) * 2
    return L.system({
      name = "NS_gen_b35e_wave",
      comment = "B35 W sword wave in flight: silver-azure crescent, glow, short wake; loops.",
      props = { "Color Tint = (0.53, 0.73, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Crescent", comment = ("Crescent %d cm."):format(math.floor(w)), material = "gen_crescent", life = 0.06, rate = 20, loop = "Infinite", z = 100, camera = 30, from = w, to = w,
          color = c(SWORD, 1.1, "1.0") }),
        L.glow({ name = "NE_Glow", comment = "Glow 150 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 100, camera = 25, from = 150, to = 150, color = c(SWORD, 0.4, "1.0") }),
        L.sparks({ name = "NE_Wake", comment = "12 slivers a second left behind.", rate = 12, loop = "Infinite", world = true, z = 100, radius = w * 0.3, speed = { 5, 15 }, drag = 1.0,
          life = { 0.15, 0.25 }, size = { 5, 16 }, color = c(SWORD, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b35e_explosion` (the wave bursts on the first foe, radius 500). Crossed cuts, a flash and a ring to the 500 edge;
  -- 0.6 s.
  E.b35e_burst = function(L)
    local fade = L.FADE
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_b35e_burst",
      comment = "B35 W sword wave burst: crossed cuts, flash, 0.6 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.53, 0.73, 1.0, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Cuts", comment = "Crossed cuts 220 cm.", material = "gen_cut_cross", life = 0.3, z = 100, camera = 40, from = 180, to = 240, color = c(SWORD, 1.2, fade) }),
        L.glow({ name = "NE_Flash", comment = "Flash 160 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 120, to = 170, color = c(SWORD, 0.7, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b35r_lifesteal` (E the counter drinks a blow). Lean: a green-white heal rising and a small ring; 0.5 s.
  E.b35r_drink = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b35r_drink",
      comment = "B35 E life drink: green-white glow, motes rising, 0.5 s; lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.47, 0.93, 0.53, 1.0)" },
      dur = 0.7,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 130 cm.", material = "gen_glow", life = 0.3, z = 100, camera = 40, from = 100, to = 140, color = c(LIFE, 0.8, fade) }),
        L.sparks({ name = "NE_Motes", comment = "10 motes rising.", count = 10, z = 30, shape = "ring", radius = 45, speed = { 10, 30 }, up = 250, drag = 1.0, life = { 0.35, 0.5 },
          size = { 5, 15 }, color = c(LIFE, 1.2, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b35t_ribbons` (R Hiten crits on him, 8 s). Silver ribbons circling him and a glint; loops.
  E.b35t_ribbons = function(L)
    return L.system({
      name = "NS_gen_b35t_ribbons",
      comment = "B35 R Hiten: 3 silver ribbons circling him, glow; loops.",
      props = { "Color Tint = (0.53, 0.73, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Ribbons", comment = "3 ribbon streaks orbiting 75 cm out.", material = "gen_streak", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 20,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 2.0944 + Particles.Age * 5.0) * 75.0, sin(float(Particles.UniqueID) * 2.0944 + Particles.Age * 5.0) * 75.0, 60.0 + 50.0 * sin(Particles.Age * 3.0 + float(Particles.UniqueID))) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(18.0, 90.0) * %s };"):format(L.S), L.color(c(SWORD, 1.2, "1.0")) } }),
        L.glow({ name = "NE_Glow", comment = "Glow 160 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 20, from = 155, to = 165, color = c(SWORD, 0.35, "0.8 * " .. PULSE) }),
      },
    })
  end
end
