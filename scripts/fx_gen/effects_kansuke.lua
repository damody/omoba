-- B12 山本勘助's own effects (docs/character_pipeline/packages/yamamoto_kansuke/v3.lua): the one-eyed strategist of
-- Takeda: a slip between worlds, 「浮世一生」, a scheming offense and a mad heart. Jade for the slip, violet for its
-- mana void, gold for the floating world, crimson-gold for the mad heart. Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The scheming slow keeps the
-- shared slow; b12w_aoe_hint is shown to his own team only, as the data says.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local JADE = { 0.7, 2.6, 1.6 }
  local VOID = { 1.5, 0.6, 2.7 }
  local GOLD = { 2.7, 2.0, 0.7 }
  local CRIMSON = { 2.6, 0.5, 0.3 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b12w_aoe_hint` (Q 實界滑移 area for his own team, radius 300). A faint jade edge ring; 1.0 s.
  E.b12w_hint = function(L)
    local edge = radius(300) * 2
    return L.system({
      name = "NS_gen_b12w_hint",
      comment = "B12 Q slip area hint (own team): faint jade edge ring, 1.0 s.",
      props = { "Color Tint = (0.3, 1.0, 0.55, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 60.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        L.ground({ name = "NE_Edge", comment = "Edge ring.", material = "gen_ring", life = 1.0, from = edge * 0.97, to = edge, z = 5, color = c(JADE, 0.7, "0.6 * " .. PULSE) }),
      },
    })
  end

  -- `b12w_ground_symbol` (the slip's sigil at the point until it fires). A jade sigil turning on the floor; loops for
  -- the cue's duration.
  E.b12w_sigil = function(L)
    return L.system({
      name = "NS_gen_b12w_sigil",
      comment = "B12 Q slip sigil: jade sigil turning on the floor, rising motes; loops.",
      props = { "Color Tint = (0.3, 1.0, 0.55, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-450.0, -450.0, -20.0, 450.0, 450.0, 200.0)",
      emitters = {
        L.emitter({ name = "NE_Sigil", comment = ("Sigil %d cm."):format(math.floor(radius(300) * 1.6)), material = "gen_sigil", life = 1.0, rate = 2, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(radius(300) * 1.6), L.S), L.color(c(JADE, 0.8, "0.7 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "6 motes a second rising.", rate = 6, loop = "Infinite", z = 10, shape = "ring", radius = radius(300) * 0.6, speed = { 5, 15 }, up = 120,
          drag = 1.0, life = { 0.5, 0.8 }, size = { 5, 20 }, color = c(JADE, 1.1, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b12w_mana_void` (the slip fires at the point, radius 300). A violet void blast: a flash, a ring to the 300 edge
  -- and motes drawn in; 0.6 s.
  E.b12w_void = function(L)
    local fade = L.FADE
    local edge = radius(300) * 2
    return L.system({
      name = "NS_gen_b12w_void",
      comment = "B12 Q slip blast: violet flash, ring to the 300 edge, motes drawn in, 0.6 s.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 280.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Violet flash 220 cm.", material = "gen_glow", life = 0.2, z = 80, camera = 40, from = 160, to = 240, color = c(VOID, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.3, from = 80, to = edge, ease = "out", z = 5, color = c(VOID, 0.8, fade) }),
        L.sparks({ name = "NE_Motes", comment = "14 motes drawn in.", count = 14, z = 60, shape = "ring", radius = edge * 0.45, speed = { -400, -250 }, drag = 0.5, life = { 0.35, 0.5 },
          size = { 6, 24 }, color = c(VOID, 1.3, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b12e_echo_slam` (E 浮世一生 round him, radius 700). The floating world: a gold flash, two rings to the 700 edge and
  -- gold motes rising; 0.8 s.
  E.b12e_world = function(L)
    local fade = L.FADE
    local r = radius(700)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b12e_world",
      comment = "B12 E floating world: gold flash, two rings to the 700 edge, gold motes rising, 0.8 s.",
      props = { "Color Tint = (1.0, 0.6, 0.25, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 260 cm.", material = "gen_glow", life = 0.2, z = 100, camera = 40, from = 200, to = 280, color = c(GOLD, 0.8, fade) }),
        L.ground({ name = "NE_Wave1", comment = "Ring 150 cm -> the edge.", material = "gen_shock", life = 0.4, from = 150, to = edge, ease = "out", z = 5, color = c(GOLD, 0.8, fade) }),
        L.ground({ name = "NE_Wave2", comment = "Second ring 0.15 s later.", material = "gen_shock", life = 0.4, at = 0.15, from = 150, to = edge * 0.8, ease = "out", z = 6, color = c(GOLD, 0.6, fade) }),
        L.sparks({ name = "NE_Motes", comment = "16 gold motes rising round him.", count = 16, z = 30, shape = "ring", radius = 120, speed = { 30, 80 }, up = 250, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 6, 24 }, material = "gen_star", color = c(GOLD, 1.2, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b12t_sacred_light` (T 狂心 on him, 10-22 s). The mad heart: crimson-gold flames licking round him and embers;
  -- loops.
  E.b12t_frenzy = function(L)
    return L.system({
      name = "NS_gen_b12t_frenzy",
      comment = "B12 T mad heart: crimson-gold flames round him, embers; loops.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "10 flame tongues a second.", material = "gen_proc_ember_plume", life = { 0.4, 0.6 }, rate = 10, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(90.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("lerp(" .. c(GOLD, 0.9, PULSE) .. ", " .. c(CRIMSON, 0.8, PULSE) .. ", Particles.NormalizedAge)") } }),
        L.sparks({ name = "NE_Embers", comment = "6 embers a second.", rate = 6, loop = "Infinite", z = 120, radius = 45, speed = { 20, 50 }, up = 150, drag = 1.0, life = { 0.3, 0.5 },
          size = { 5, 22 }, color = c(CRIMSON, 1.3, L.FADE), camera = 30 }),
      },
    })
  end
end
