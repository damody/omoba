-- C04 出雲阿國's own effects (docs/character_pipeline/packages/izumo_no_okuni/v3.lua): the kabuki dancer: a swift
-- dance, a withering dance step, a gathering dance and the bewitching dance. Dance rose-pink for the swift dance and the
-- bewitching dance, withering green-grey for the step, gathering violet for the ray. Same units and rules as effects.lua
-- (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local ROSE = { 2.8, 1.0, 1.8 }
  local WITHER = { 1.4, 2.0, 1.0 }
  local GATHER = { 1.8, 0.9, 2.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c04w_wind` (Q swift dance on her, 3-6 s). Lean: rose petals swirling round her feet; loops.
  E.c04w_dance = function(L)
    return L.system({
      name = "NS_gen_c04w_dance",
      comment = "C04 Q swift dance: 3 rose petals circling her, a ring at her feet; loops, lean.",
      props = { "Color Tint = (0.93, 0.33, 0.6, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.emitter({ name = "NE_Petals", comment = "3 petals orbiting 65 cm out.", material = "gen_star", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 25,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 2.0944 + Particles.Age * 6.0) * 65.0, sin(float(Particles.UniqueID) * 2.0944 + Particles.Age * 6.0) * 65.0, 40.0 + 30.0 * Particles.NormalizedAge) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 30.0 * %s };"):format(L.S), L.color(c(ROSE, 1.1, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 120 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 115, to = 125, z = 4, color = c(ROSE, 0.8, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c04e_steam` (W withering dance on her while toggled, strikes within 500). A green-grey ring at the 500 edge and
  -- wisps round her; loops.
  E.c04e_wither = function(L)
    local r = radius(500)
    return L.system({
      name = "NS_gen_c04e_wither",
      comment = "C04 W withering dance: green-grey ring at the 500 edge, wisps round her; loops.",
      props = { "Color Tint = (0.47, 0.67, 0.33, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.94, to = r * 2, z = 4, color = c(WITHER, 0.9, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Wisps", comment = "6 wisps a second.", rate = 6, loop = "Infinite", z = 30, shape = "ring", radius = 80, speed = { 10, 30 }, up = 90, drag = 1.0, life = { 0.6, 0.9 },
          size = { 20, 40 }, material = "gen_smoke", color = c(WITHER, 0.7, L.FADE), camera = 20 }),
      },
    })
  end

  -- `c04e_steam_debuff` (W withering slow on a foe). Lean: a green-grey wisp; loops.
  E.c04e_withered = function(L)
    return L.system({
      name = "NS_gen_c04e_withered",
      comment = "C04 W withered: green-grey wisps rising off it; loops, lean.",
      props = { "Color Tint = (0.47, 0.67, 0.33, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.sparks({ name = "NE_Wisps", comment = "4 wisps a second.", rate = 4, loop = "Infinite", z = 60, radius = 30, speed = { 5, 15 }, up = 70, drag = 1.0, life = { 0.5, 0.8 },
          size = { 15, 30 }, material = "gen_smoke", color = c(WITHER, 0.7, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c04r_weave_ray` (E gathering dance at the point, radius 450-600). A violet ring drawing in from the 600 edge, a
  -- flash and motes pulled to the centre; 0.8 s.
  E.c04r_gather = function(L)
    local fade = L.FADE
    local edge = radius(600) * 2
    return L.system({
      name = "NS_gen_c04r_gather",
      comment = "C04 E gathering dance: violet ring from the 600 edge inward, flash, ring burst, 0.8 s.",
      props = { "Color Tint = (0.6, 0.3, 0.93, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.ground({ name = "NE_Gather", comment = "Ring the edge -> 80 cm.", material = "gen_ring", life = 0.45, from = edge, to = 80, z = 5, color = c(GATHER, 1.0, PULSE) }),
        L.glow({ name = "NE_Flash", comment = "Flash 200 cm at 0.4 s.", material = "gen_glow", life = 0.25, at = 0.4, z = 80, camera = 40, from = 150, to = 210, color = c(GATHER, 0.8, fade) }),
        L.ground({ name = "NE_Burst", comment = "Ring 60 -> 300 cm at 0.4 s.", material = "gen_shock", life = 0.35, at = 0.4, from = 60, to = 300, ease = "out", z = 4, color = c(GATHER, 1.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c04t_music` (R bewitching dance cast at her). A rose flash and notes of light rising; 0.7 s.
  E.c04t_music = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c04t_music",
      comment = "C04 R bewitching dance cast: rose flash, ring 60 -> 260 cm, motes rising, 0.7 s.",
      props = { "Color Tint = (0.93, 0.33, 0.6, 1.0)" },
      dur = 0.9,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 180 cm.", material = "gen_glow", life = 0.25, z = 100, camera = 40, from = 130, to = 190, color = c(ROSE, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 -> 260 cm.", material = "gen_shock", life = 0.4, from = 60, to = 260, ease = "out", z = 4, color = c(ROSE, 1.0, fade) }),
        L.sparks({ name = "NE_Motes", comment = "12 motes rising.", count = 12, z = 40, shape = "ring", radius = 60, speed = { 20, 50 }, up = 250, drag = 1.0, life = { 0.45, 0.65 },
          size = { 6, 16 }, material = "gen_star", color = c(ROSE, 1.2, fade), camera = 30 }),
      },
    })
  end

  -- `c04t_shield` (R the bewitched foe, stunned while she dances). A rose spiral over it and a ring at its feet; loops.
  E.c04t_trance = function(L)
    return L.system({
      name = "NS_gen_c04t_trance",
      comment = "C04 R bewitched: rose swirl over its head, ring at its feet; loops.",
      props = { "Color Tint = (0.93, 0.33, 0.6, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Swirl", comment = "Swirl 110 cm over its head.", material = "gen_swirl", life = 1.0, rate = 2, loop = "Infinite", z = 220, camera = 30, from = 105, to = 115, spin = true,
          color = c(ROSE, 1.0, "0.9 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 130 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 125, to = 135, z = 4, color = c(ROSE, 1.0, "0.8 * " .. PULSE) }),
      },
    })
  end

  -- `c04t_zap` (each tick of the dance's damage on the foe). Lean: a rose flash; 0.3 s.
  E.c04t_zap = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c04t_zap",
      comment = "C04 R dance tick: rose star flash, 0.3 s; lean.",
      props = { "Color Tint = (0.93, 0.33, 0.6, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Star 110 cm.", material = "gen_star", life = 0.22, z = 110, camera = 40, from = 80, to = 120, spin = true, color = c(ROSE, 1.2, fade) }),
      },
    })
  end
end
