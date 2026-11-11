-- A10 平手政秀's own effects (docs/character_pipeline/packages/hirate_masahide/v3.lua): the Oda house's old guardian,
-- a mystic of space and stone: a blink that returns, a phase that turns a unit into a gold statue, an array of sword
-- waves, a swap of places and a channelled quake. Indigo-violet for his space arts, gold for the statue, steel gold
-- for the sword waves, earth amber for the quake. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. a10t_move_slow keeps the shared slow.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local INDIGO = { 1.0, 0.7, 2.6 }
  local GOLD = { 2.6, 1.9, 0.6 }
  local STEEL = { 2.4, 2.1, 1.2 }
  local AMBER = { 2.6, 1.3, 0.35 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end

  -- A fold of space at him: an indigo swirl, a flash and violet motes; `inward` pulls them in (leaving), else they
  -- burst out (arriving). Used by the blink, its return and the swap.
  local function fold(L, name, comment, inward)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (0.55, 0.4, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Indigo swirl on the floor.", material = "gen_swirl", life = 0.4, dur = 0.8, face = "ground", spawn = { L.pos(0, 0, 10) },
          update = { ("float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * %s };"):format(inward and "-400.0" or "400.0"),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(inward and "240.0" or "80.0", inward and "60.0" or "240.0", L.S),
            L.color(c(INDIGO, 0.9, PULSE)) } }),
        L.glow({ name = "NE_Flash", comment = "Violet flash 170 cm.", material = "gen_glow", life = 0.15, z = 100, camera = 40, from = 130, to = 190, color = c(INDIGO, 0.8, fade) }),
        L.sparks({ name = "NE_Motes", comment = "16 violet motes.", count = 16, z = 90, radius = inward and 90 or 20, speed = inward and { 20, 60 } or { 150, 350 },
          up = 60, drag = 2.0, life = { 0.3, 0.5 }, size = { 6, 30 }, color = c(INDIGO, 1.5, fade), camera = 30 }),
      },
    })
  end
  E.a10d_blink_out = function(L) return fold(L, "NS_gen_a10d_blink_out", "A10 blink leaves: indigo swirl closing in, violet flash, motes drawn in, 0.5 s.", true) end
  E.a10d_blink_in = function(L) return fold(L, "NS_gen_a10d_blink_in", "A10 blink arrives: indigo swirl opening, violet flash, motes bursting out, 0.5 s.", false) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a10w_freeze_animation` (Q 相移 cast on the target: frozen in place). The phase takes hold: a gold flash, a ring
  -- of gold glyph light closing on him and sparkles; 0.6 s.
  E.a10w_phase_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a10w_phase_cast",
      comment = "A10 Q phase cast: gold flash, gold glyph ring closing on him, sparkles, 0.6 s.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      dur = 0.9,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 200 cm.", material = "gen_glow", life = 0.15, z = 100, camera = 40, from = 150, to = 220, color = c(GOLD, 0.8, fade) }),
        L.emitter({ name = "NE_Glyph", comment = "Gold glyph ring 260 -> 150 cm, closing.", material = "gen_sigil", life = 0.45, dur = 0.9, face = "ground", spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 90.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(260.0, 150.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(GOLD, 1.1, PULSE)) } }),
        L.sparks({ name = "NE_Sparkle", comment = "12 gold sparkles.", count = 12, z = 90, radius = 50, speed = { 20, 80 }, up = 120, drag = 1.5, life = { 0.3, 0.5 }, size = { 6, 26 },
          material = "gen_star", color = c(GOLD, 1.4, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a10w_gold_statue` (相移 status: stunned and invulnerable, a gold statue). Gilded: a gold sheen glinting over his
  -- skinned body (sampled from the mesh), a gold ring at the feet and slow sparkles; loops.
  E.a10w_statue = function(L)
    return L.system({
      name = "NS_gen_a10w_statue",
      comment = "A10 Q gold statue: gold sheen over his skinned body, gold ring at the feet, sparkles; loops.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Sheen", comment = "36 gold glows a second over the body.", material = "gen_glow", life = { 0.2, 0.35 }, rate = 36, loop = "Infinite", gpu = true,
          camera = 20, sort = 1, spawn = { L.ON_BODY },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 40.0 * %s };"):format(L.S), L.color(c(GOLD, 1.0, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Gold ring 160 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 155, to = 165, z = 4,
          color = c(GOLD, 1.0, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Sparkle", comment = "4 sparkles a second.", rate = 4, loop = "Infinite", z = 120, radius = 50, speed = { 5, 20 }, up = 60, drag = 1.0, life = { 0.4, 0.6 },
          size = { 8, 30 }, material = "gen_star", color = c(GOLD, 1.5, L.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a10e_sword_wave` (E 荒殺陣: one of many sword waves flying forward). A thin steel-gold crescent of light with a
  -- short streak behind; loops while it flies, lean (several a second).
  E.a10e_sword_wave = function(L)
    return L.system({
      name = "NS_gen_a10e_sword_wave",
      comment = "A10 E sword wave: thin steel-gold crescent, short streak behind; loops, lean.",
      props = { "Color Tint = (1.0, 0.9, 0.55, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -50.0, 400.0, 400.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Crescent", comment = "Steel-gold crescent 150 cm, flat across the flight.", material = "gen_crescent", life = 0.06, rate = 25, loop = "Infinite",
          face = "ground", spawn = { L.pos(0, 0, 70), "float Particles.SpriteRotation = -90.0;" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 150.0 * %s };"):format(L.S), L.color(c(STEEL, 1.1, "1.0")) } }),
        L.sparks({ name = "NE_Trail", comment = "12 streaks a second left behind.", rate = 12, loop = "Infinite", world = true, z = 70, radius = 30, speed = { 5, 20 }, drag = 1.0,
          life = { 0.15, 0.25 }, size = { 8, 50 }, color = c(STEEL, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a10e_hit_burst` (a sword wave bursts on a unit: splash 200). A cut flash, a short ring to the real 200 splash
  -- edge and sparks; 0.4 s, lean (many land).
  E.a10e_hit_burst = function(L)
    local fade = L.FADE
    local edge = radius(200) * 2
    return L.system({
      name = "NS_gen_a10e_hit_burst",
      comment = "A10 E sword wave burst: cut flash, ring to the 200 splash edge, sparks, 0.4 s; lean.",
      props = { "Color Tint = (1.0, 0.9, 0.55, 1.0)" },
      dur = 0.6,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        L.glow({ name = "NE_Cut", comment = "Cut flash 150 cm.", material = "gen_cut_cross", life = 0.18, z = 100, camera = 40, from = 120, to = 170, color = c(STEEL, 1.1, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 60 cm -> the splash edge.", material = "gen_shock", life = 0.22, from = 60, to = edge, ease = "out", z = 4, color = c(STEEL, 0.6, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 100, radius = 15, speed = { 250, 500 }, drag = 3.0, life = { 0.12, 0.25 }, size = { 5, 26 },
          color = c(STEEL, 1.5, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a10r_fade_bolt` (R 移形換位: he and the target trade places; played at him with the target as `to`). A fold of
  -- space at him, drawn at him only (a cue with `to` would not hold written particle positions in game, see the
  -- inventory's 48th batch notes).
  E.a10r_swap = function(L) return fold(L, "NS_gen_a10r_swap", "A10 R swap: indigo swirl opening at him, violet flash, motes bursting out, 0.5 s.", false) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a10t_quake_particles` (R 震盪: each tick of the channelled quake at the point, radius 500). The ground trembling:
  -- amber cracks flickering across the area, a faint wave to the real 500 edge and dust kicked up; 0.9 s, lean,
  -- it repeats while he channels.
  E.a10t_quake = function(L)
    local fade = L.FADE
    local r = radius(500)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a10t_quake",
      comment = "A10 R quake tick: amber cracks flickering across the area, faint wave to the 500 edge, dust, 0.9 s; lean.",
      props = { "Color Tint = (1.0, 0.55, 0.15, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.emitter({ name = "NE_Cracks", comment = "4 amber cracks across the area.", material = "gen_crack", life = 0.7, count = 4, dur = 1.2, face = "ground",
          spawn = { L.pos(0, 0, 3), disc(L, r * 0.6), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(r * 0.7), L.S), L.color(c(AMBER, 0.45, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Wave", comment = "Faint wave 200 cm -> the edge.", material = "gen_shock", life = 0.45, from = 200, to = edge, ease = "out", z = 5, color = c(AMBER, 0.5, "0.7 * " .. fade) }),
        L.ground({ name = "NE_Edge", comment = "Faint edge ring.", material = "gen_ring", life = 0.8, from = edge * 0.97, to = edge, z = 6, color = c(AMBER, 0.7, "0.45 * " .. PULSE) }),
        L.sparks({ name = "NE_Dust", comment = "14 dust streaks kicked up across the area.", count = 14, z = 10, shape = "ring", radius = r * 0.6, speed = { 20, 60 }, up = 250, drag = 2.0,
          life = { 0.3, 0.5 }, size = { 10, 50 }, color = L.rgb(1.2, 1.0, 0.75, fade) }),
      },
    })
  end
end
