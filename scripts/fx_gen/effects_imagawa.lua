-- B15 今川義元's own effects (docs/character_pipeline/packages/imagawa_yoshimoto/v3.lua): the lord of Tokai as a giant
-- archer: the giant of Tokai, flame arrows, a multishot and a roaring bluff. Court jade for the giant, flame orange for
-- the arrows, gold for the roar. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game
-- units is R * 100 / 78 hero centimetres. The roar stun keeps the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local JADE = { 0.7, 2.4, 2.2 }
  local FLAME = { 2.8, 1.2, 0.3 }
  local GOLD = { 2.7, 2.1, 0.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b15w_model_grow` (W 東海巨人 cast at him). He grows: a jade column of light, a ground ring and motes rising;
  -- 0.8 s.
  E.b15w_grow = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b15w_grow",
      comment = "B15 W giant of Tokai cast: jade light column, motes rising, 0.8 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.3, 0.95, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 500.0)",
      emitters = {
        L.emitter({ name = "NE_Column", comment = "Light column 140 x 450 cm.", material = "gen_streak", life = 0.45, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, 220) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(140.0, 450.0) * %s };"):format(L.S), L.color(c(JADE, 0.8, fade)) } }),
        L.sparks({ name = "NE_Motes", comment = "14 motes rising.", count = 14, z = 20, shape = "ring", radius = 70, speed = { 20, 60 }, up = 320, drag = 1.0, life = { 0.5, 0.8 },
          size = { 6, 22 }, color = c(JADE, 1.2, fade), camera = 25 }),
      },
    })
  end

  -- `b15w_giant_aura` (the giant, with spell immunity). A faint jade shell round him and motes rising; loops.
  E.b15w_giant = function(L)
    return L.system({
      name = "NS_gen_b15w_giant",
      comment = "B15 W giant of Tokai: faint jade shell round him, motes rising; loops.",
      props = { "Color Tint = (0.3, 0.95, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Shell 220 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 120, camera = 30, from = 215, to = 225, color = c(JADE, 0.45, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "5 motes a second rising.", rate = 5, loop = "Infinite", z = 20, shape = "ring", radius = 60, speed = { 5, 15 }, up = 150, drag = 1.0,
          life = { 0.6, 0.9 }, size = { 6, 20 }, color = c(JADE, 1.1, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b15e_searing_arrow_projectile` (E 烈焰箭 toggled on him and on his illusions). Very lean: flame embers at his bow
  -- hand; loops.
  E.b15e_bow = function(L)
    return L.system({
      name = "NS_gen_b15e_bow",
      comment = "B15 E flame arrows: flame embers at his bow hand, small glow; loops, very lean.",
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 60 cm at the hand.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 130, camera = 50, from = 55, to = 65, color = c(FLAME, 0.6, PULSE) }),
        L.sparks({ name = "NE_Embers", comment = "5 embers a second.", rate = 5, loop = "Infinite", z = 130, radius = 20, speed = { 10, 30 }, up = 90, drag = 1.0, life = { 0.3, 0.5 },
          size = { 4, 14 }, color = c(FLAME, 1.2, L.FADE), camera = 50 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b15d_split_arrow` (D 多重箭: each split arrow in flight). Lean: a flame arrow head and a short ember trail; loops.
  E.b15d_arrow = function(L)
    local fly = require("fx_gen.kit").flying
    return L.system({
      name = "NS_gen_b15d_arrow",
      comment = "B15 D multishot arrow in flight: pale shaft, flame streak, embers; loops, lean.",
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        -- 2026-12-26: only a round orange glow was seen flying. An arrow now: his own (om-cue NS_omfre_arrow), thinner, burning.
        fly(L, { name = "NE_Fire", comment = "Flame-orange streak 24 x 135 cm behind the head.", material = "gen_streak", w = 24, long = 135, grow = true, color = c({ 1.7, 0.5, 0.04 }, 1.0, "0.9") }),
        fly(L, { name = "NE_Shaft", comment = "Pale gold shaft 8 x 90 cm.", material = "gen_streak", w = 8, long = 90, grow = true, color = c({ 1.8, 1.55, 0.9 }, 1.0, "1.0") }),
        fly(L, { name = "NE_Head", comment = "Bright head 16 x 32 cm.", material = "gen_glow", w = 16, long = 32, color = c({ 1.8, 1.6, 1.1 }, 1.0, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "24 embers a second left behind.", rate = 24, loop = "Infinite", world = true, z = 100, radius = 8, speed = { 5, 15 }, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 6, 18 }, color = c({ 1.8, 0.7, 0.12 }, 1.0, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b15d_split_hit` (each split arrow lands). Lean: a small flame burst; 0.3 s.
  E.b15d_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b15d_hit",
      comment = "B15 D multishot hit: small flame burst, embers, 0.3 s; lean.",
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)" },
      dur = 0.5,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 220.0)",
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Burst 90 cm.", material = "gen_glow", life = 0.14, z = 100, camera = 40, from = 70, to = 100, color = c(FLAME, 0.8, fade) }),
        L.sparks({ name = "NE_Embers", comment = "5 embers.", count = 5, z = 100, radius = 10, speed = { 100, 220 }, up = 60, drag = 2.5, life = { 0.18, 0.3 }, size = { 4, 14 },
          color = c(FLAME, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b15t_roar` (T 虛張聲勢 round him, radius 500). The bluff roar: a gold flash, two shock rings to the 500 edge and
  -- dust thrown out; 0.7 s.
  E.b15t_roar = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b15t_roar",
      comment = "B15 T bluff roar: gold flash, two shock rings to the 500 edge, dust thrown out, 0.7 s.",
      props = { "Color Tint = (1.0, 0.8, 0.3, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 240 cm.", material = "gen_glow", life = 0.2, z = 130, camera = 40, from = 180, to = 260, color = c(GOLD, 0.8, fade) }),
        L.ground({ name = "NE_Wave1", comment = "Ring 100 cm -> the edge.", material = "gen_shock", life = 0.35, from = 100, to = edge, ease = "out", z = 5, color = c(GOLD, 0.9, fade) }),
        L.ground({ name = "NE_Wave2", comment = "Second ring 0.12 s later.", material = "gen_shock", life = 0.35, at = 0.12, from = 100, to = edge * 0.85, ease = "out", z = 6, color = c(GOLD, 0.6, fade) }),
        L.sparks({ name = "NE_Dust", comment = "18 dust puffs thrown out.", count = 18, z = 20, shape = "ring", radius = 80, speed = { 500, 900 }, up = 40, drag = 2.5, life = { 0.3, 0.5 },
          size = { 14, 36 }, material = "gen_proc_earth_ash", color = c(GOLD, 0.5, fade), camera = 20 }),
      },
    })
  end
end
