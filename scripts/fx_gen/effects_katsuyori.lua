-- B34 武田勝賴's own effects (docs/character_pipeline/packages/takeda_katsuyori/v3.lua): a wrathful axe, a wall of
-- spikes, a frenzy and the Tenmoku howl. Wrath red for the axe and the frenzy, iron grey-amber for the spikes and the
-- howl. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78
-- hero centimetres. The howl's slow keeps the shared slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local WRATH = { 2.8, 0.5, 0.3 }
  local IRON = { 2.4, 1.6, 0.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b34w_wild_axe` (Q axe in flight). A spinning red crescent, a glow and sparks thrown off; loops.
  E.b34w_axe = function(L)
    return L.system({
      name = "NS_gen_b34w_axe",
      comment = "B34 Q wrath axe in flight: spinning red crescent, glow, sparks; loops.",
      props = { "Color Tint = (1.0, 0.18, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Axe", comment = "Axe crescent 120 cm, spinning.", material = "gen_crescent", life = 0.1, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 120, to = 120, spin = true,
          color = c(WRATH, 1.0, "1.0") }),
        L.glow({ name = "NE_Glow", comment = "Glow 140 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 30, from = 140, to = 140, color = c(WRATH, 0.5, "1.0") }),
        L.sparks({ name = "NE_Sparks", comment = "14 sparks a second left behind.", rate = 14, loop = "Infinite", world = true, z = 110, radius = 20, speed = { 20, 60 }, drag = 1.5,
          life = { 0.2, 0.3 }, size = { 5, 14 }, color = c(WRATH, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b34e_spike_fx` (W each spike post of the wall, 16 s, spikes within 140). Lean: iron spikes thrusting up and a ring
  -- at the 140 edge; loops.
  E.b34e_spike = function(L)
    local r = radius(140)
    return L.system({
      name = "NS_gen_b34e_spike",
      comment = "B34 W spike post: iron spikes thrusting up, ring at the 140 edge; loops, lean.",
      props = { "Color Tint = (0.8, 0.53, 0.27, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Spikes", comment = "4 spikes a second.", material = "gen_streak", life = { 0.5, 0.7 }, rate = 4, loop = "Infinite", camera = 15,
          spawn = { L.pos(0, 0, 50), ring(L, 30) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(22.0, 110.0) * %s };"):format(L.S), L.color(c(IRON, 1.0, PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.9, to = r * 2, z = 4, color = c(IRON, 0.6, "0.4 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b34r_howl_glow` (E frenzy on him, 15 s). Red wrath flames round him and a glow; loops.
  E.b34r_frenzy = function(L)
    return L.system({
      name = "NS_gen_b34r_frenzy",
      comment = "B34 E frenzy: red wrath flames round him, glow; loops.",
      props = { "Color Tint = (1.0, 0.18, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "34 flame tongues a second shooting up round his feet to the hip: the body stays clear (2026-12-26). They grow as they rise, so the floor never cuts a tongue flat.", material = "gen_proc_ember_plume", life = { 0.4, 0.6 }, rate = 34, loop = "Infinite", camera = 6,
          spawn = { L.pos(0, 0, 34), ring(L, 78), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 70.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.8, 1.25) * lerp(60.0, 100.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(WRATH, 1.0, PULSE)) } }),
        L.sparks({ name = "NE_Sparks", comment = "12 sparks a second flying up outside him.", rate = 12, loop = "Infinite", z = 15, shape = "ring", radius = 80, speed = { 5, 25 }, up = 280, drag = 1.0, life = { 0.4, 0.7 }, size = { 7, 30 }, color = c(WRATH, 1.0, L.FADE), camera = 15 }),
        require("fx_gen.kit").foot(L, 200, WRATH),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b34t_slam` (D Tenmoku howl at him whenever he casts, radius 500). An amber shock ring to the 500 edge, a ground
  -- crack and dust; 0.7 s.
  E.b34t_slam = function(L)
    local fade = L.FADE
    local edge = radius(500) * 2
    return L.system({
      name = "NS_gen_b34t_slam",
      comment = "B34 D Tenmoku howl: amber shock ring to the 500 edge, ground crack, dust, 0.7 s.",
      props = { "Color Tint = (0.8, 0.53, 0.27, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.ground({ name = "NE_Wave", comment = "Ring 100 cm -> the edge, faint: it plays on every cast.", material = "gen_shock", life = 0.3, from = 100, to = edge, ease = "out", z = 5, color = c(IRON, 0.45, fade) }),
        L.ground({ name = "NE_Crack", comment = "Crack 200 cm.", material = "gen_crack", life = 0.5, from = 170, to = 210, z = 4, color = c(IRON, 0.8, fade) }),
        L.sparks({ name = "NE_Dust", comment = "8 dust puffs.", count = 8, z = 30, shape = "ring", radius = 60, speed = { 300, 500 }, up = 40, drag = 2.5, life = { 0.3, 0.5 },
          size = { 20, 45 }, material = "gen_proc_earth_ash", color = c(IRON, 0.6, fade), camera = 20 }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `b34w_hit_sound` (W thrown axe lands, at the struck unit, stunned; batch115: no effect, the red placeholder disc).
  -- The axe biting (strength 2): a dark under-glow, a wrath-red crescent cut 110 -> 150 cm, a short iron-orange ray
  -- flare and 10 iron sparks; 0.3 s. No ring (a hit). b34 is in hdr_check.CAPPED.
  E.b34w_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b34w_hit",
      comment = "B34 W axe hit, on the foe: dark under-glow, wrath-red cut, iron flare, sparks; 0.3 s, lean.",
      props = { "Color Tint = (1.0, 0.18, 0.1, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 130 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 100, camera = 30, sort = -1, from = 110, to = 130,
          color = ("float4(0.08, 0.02, 0.01, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Cut", comment = "Wrath-red crescent cut 110 -> 150 cm, turned at random, 0.18 s.", material = "gen_crescent", life = 0.18, z = 100, camera = 45, from = 110, to = 150, spin = true,
          color = ("float4(1.75, 0.35, 0.2, 1.0 * %s)"):format(fade) }),
        L.glow({ name = "NE_Flare", comment = "Iron-orange ray flare 70 -> 100 cm, 0.1 s: the peak.", material = "gen_flare_rays", life = 0.1, z = 100, camera = 50, from = 70, to = 100, spin = true,
          color = ("float4(1.6, 1.05, 0.5, 0.8 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Sparks", comment = "10 iron sparks.", count = 10, z = 100, radius = 12, speed = { 200, 400 }, up = 60, drag = 3.0,
          life = { 0.15, 0.28 }, size = { 4, 20 }, material = "gen_alice_spark", color = ("float4(1.6, 1.05, 0.5, 0.85 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

end
