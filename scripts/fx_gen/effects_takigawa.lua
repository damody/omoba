-- A32 瀧川一益's own effects (docs/character_pipeline/packages/takigawa_kazumasu/v3.lua): 「進退皆瀧川」, the Oda
-- ninja general: a vengeful spirits' leaping slash, a soul siphon, the void of the phantom blade and the Asura blade
-- wave that swallows the world. Vengeful violet throughout, with a cold white edge on the blades. Same units and rules
-- as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. Both stuns
-- and the wave's slow keep the shared looks. a32e_siphon_beam carries `to`, so it is drawn at the caster only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local SPIRIT = { 1.5, 0.6, 2.7 }
  local EDGE = { 2.2, 2.0, 2.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a32w_thunderclap` (Q 怨靈飛翔斬, both leaps, where he lands; radius 300, stun). A spirit slam: a violet flash, a
  -- crack, a ring to the real 300 edge and vengeful wisps thrown up; 0.6 s.
  E.a32w_slam = function(L)
    local fade = L.FADE
    local edge = radius(300) * 2
    return L.system({
      name = "NS_gen_a32w_slam",
      comment = "A32 Q spirit leap landing: violet flash, crack, ring to the 300 edge, vengeful wisps thrown up, 0.6 s.",
      props = { "Color Tint = (0.6, 0.3, 1.0, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Violet flash 220 cm.", material = "gen_glow", life = 0.18, z = 90, camera = 40, from = 170, to = 240, color = c(SPIRIT, 0.8, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Crack 260 cm.", material = "gen_crack", life = 0.55, count = 1, dur = 0.9, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 260.0 * %s };"):format(L.S), L.color(c(SPIRIT, 0.7, "saturate(4.0 * " .. L.FADE .. ") * " .. L.FADE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.3, from = 80, to = edge, ease = "out", z = 5, color = c(SPIRIT, 0.8, fade) }),
        L.sparks({ name = "NE_Wisps", comment = "14 wisps thrown up.", count = 14, z = 30, shape = "ring", radius = 50, speed = { 150, 320 }, up = 350, drag = 2.0, life = { 0.35, 0.55 },
          size = { 8, 34 }, color = c(SPIRIT, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a32e_siphon_beam` (W 忍法．魂: the soul siphon, sent at the caster toward the target for its duration). Drawn at
  -- the caster: violet soul wisps drawn into him and a violet glow at his chest; loops for the cue's duration.
  E.a32e_siphon = function(L)
    return L.system({
      name = "NS_gen_a32e_siphon",
      comment = "A32 W soul siphon at the caster: violet soul wisps drawn into him, chest glow; loops.",
      props = { "Color Tint = (0.6, 0.3, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Chest glow 100 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 110, camera = 35, from = 90, to = 110, color = c(SPIRIT, 0.6, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Souls", comment = "10 soul wisps a second drawn in.", rate = 10, loop = "Infinite", z = 110, shape = "ring", radius = 160, speed = { -320, -220 }, drag = 0.3,
          life = { 0.45, 0.6 }, size = { 8, 26 }, color = c(SPIRIT, 1.2, PULSE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a32r_void_glow` (E 幽魄刀: the void, on an ally or enemy). A ghostly violet shroud: a dim violet body glow, a void
  -- swirl at the feet and motes drifting up; loops.
  E.a32r_void = function(L)
    return L.system({
      name = "NS_gen_a32r_void",
      comment = "A32 E void: dim violet body glow, void swirl at the feet, motes drifting up; loops.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-140.0, -140.0, -20.0, 140.0, 140.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shroud", comment = "Body glow 160 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 150, to = 170,
          color = c(SPIRIT, 0.45, "0.7 * " .. PULSE) }),
        L.emitter({ name = "NE_Swirl", comment = "Void swirl 150 cm.", material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -160.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 150.0 * %s };"):format(L.S), L.color(c(SPIRIT, 0.7, "0.7 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "6 motes a second.", rate = 6, loop = "Infinite", z = 30, radius = 45, speed = { 5, 15 }, up = 150, drag = 1.0, life = { 0.5, 0.8 },
          size = { 5, 20 }, color = c(SPIRIT, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a32t_sonic_wave` (R 修羅吞世刀: the blade wave, widening from 100 to 500 as it flies 1200). A wide violet blade
  -- crescent with a cold white edge, spirit wisps torn off behind it; loops.
  E.a32t_wave = function(L)
    local width = radius(300) * 2
    return L.system({
      name = "NS_gen_a32t_wave",
      comment = "A32 R asura blade wave: wide violet crescent with a white edge, spirit wisps torn off behind; loops.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -50.0, %s, %s, 400.0)"):format(-width, -width, width, width),
      emitters = {
        L.emitter({ name = "NE_Blade", comment = ("Violet crescent %d cm wide, flat over the floor."):format(math.floor(width)), material = "gen_crescent", life = 0.06, rate = 25, loop = "Infinite",
          face = "ground", spawn = { L.pos(0, 0, 60), "float Particles.SpriteRotation = -90.0;" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(width), L.S), L.color(c(SPIRIT, 1.0, "1.0")) } }),
        L.emitter({ name = "NE_Edge", comment = "White edge, a slightly smaller crescent ahead.", material = "gen_crescent", life = 0.06, rate = 25, loop = "Infinite", face = "ground",
          spawn = { L.pos(20, 0, 62), "float Particles.SpriteRotation = -90.0;" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(0.85, 0.85) * %s * %s };"):format(L.num(width), L.S), L.color(c(EDGE, 0.8, "1.0")) } }),
        L.sparks({ name = "NE_Wisps", comment = "24 wisps a second torn off behind.", rate = 24, loop = "Infinite", world = true, z = 80, shape = "ring", radius = width * 0.35, speed = { 10, 40 },
          up = 120, drag = 1.0, life = { 0.3, 0.5 }, size = { 8, 30 }, color = c(SPIRIT, 1.2, L.FADE), camera = 20 }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `a32w_leap_gesture` (W leap takes off, on 一益; batch115: no effect, the white placeholder disc). The spring off the
  -- ground (strength 2; the landing stays NS_gen_a32w_slam): a dark glow at his feet, a violet spirit flash low,
  -- 10 violet streaks shooting up round him and 5 dust puffs kicked out; 0.3 s. Every channel <= 1.8.
  E.a32w_takeoff = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a32w_takeoff",
      comment = "A32 W leap takeoff, on him: dark glow at the feet, violet flash, violet streaks up, dust puffs; 0.3 s, lean.",
      props = { "Color Tint = (0.6, 0.3, 1.0, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 110 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 30, camera = 30, sort = -1, from = 90, to = 110,
          color = ("float4(0.04, 0.02, 0.06, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Flash", comment = "Violet spirit flash 60 -> 110 cm low at his feet, 0.15 s.", material = "gen_alice_glow", life = 0.15, z = 35, camera = 45, from = 60, to = 110,
          color = ("float4(0.75, 0.22, 1.3, 1.0 * %s)"):format(fade) }), -- batch116 (b115 輕: pale): lower so the violet stays
        L.sparks({ name = "NE_Lift", comment = "10 violet streaks shooting up round him.", shape = "ring", count = 10, z = 15, radius = 35, speed = { 20, 60 }, up = 700, drag = 1.5,
          life = { 0.2, 0.3 }, size = { 8, 80 }, material = "gen_streak", color = ("float4(0.7, 0.25, 1.25, 1.0 * %s)"):format(fade), camera = 40 }),
        L.sparks({ name = "NE_Dust", comment = "5 dust puffs kicked out at the feet.", shape = "ring", count = 5, z = 8, radius = 30, speed = { 120, 220 }, up = 20, drag = 3.0,
          life = { 0.25, 0.4 }, size = { 30, 60 }, material = "gen_smoke", color = ("float4(0.35, 0.3, 0.35, 0.5 * %s)"):format(fade), camera = 20 }),
      },
    })
  end

end
