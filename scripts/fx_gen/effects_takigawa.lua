-- A32 瀧川一益's own effects (docs/character_pipeline/packages/takigawa_kazumasu/v3.lua): 「進退皆瀧川」, the Oda
-- ninja general: a vengeful spirits' leaping slash, a soul siphon, the void of the phantom blade and the Asura blade
-- wave that swallows the world. Vengeful violet throughout, with a cold white edge on the blades. Same units and rules
-- as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. Both stuns
-- and the wave's slow keep the shared looks. a32e_siphon_beam carries `to`: it runs from him to the foe.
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
  -- `a32e_siphon_beam` (W 忍法．魂: the soul siphon, sent at the caster toward the target for its duration, User.To).
  -- A violet stream of souls drawn from the foe into him (S-049, 2026-12-25), nothing on his chest; loops.
  E.a32e_siphon = function(L)
    local LINK = require("fx_gen.links")
    local SOUL, DEEP = { 0.95, 0.45, 1.7 }, { 0.5, 0.12, 1.3 }
    local sway = ("(%s * sin(TT * 9.0 + Particles.Age * 5.0) * 12.0) * saturate(TT * 6.0) * saturate((1.0 - TT) * 6.0) * User.Scale"):format(LINK.SIDE)
    return LINK.system(L, {
      name = "NS_gen_a32e_siphon",
      comment = "A32 W soul siphon: a violet stream of souls drawn from the foe into him; loops. Nothing on his chest.",
      tint = { 0.6, 0.3, 1.0 }, loop = "Infinite", dur = 1.0,
      emitters = {
        LINK.line(L, { name = "NE_Stream", comment = "The stream, swaying.", n = 16, life = 1.0, loop = "Infinite", w = 36, shape = sway, color = LINK.rgba(DEEP, "0.7"), camera = 22 }),
        LINK.line(L, { name = "NE_Thread", comment = "Bright thread in it.", n = 16, life = 1.0, loop = "Infinite", w = 10, shape = sway, color = LINK.rgba(SOUL, "0.9"), camera = 26, sort = 1 }),
        LINK.dots(L, { name = "NE_Souls", comment = "8 souls flowing from the foe to him.", mat = "gen_proc_spirit_flare", n = 8, life = 1.0, loop = "Infinite", t = "frac(ID - Particles.Age * 1.0 + 1.0)", shape = sway,
          w = 58, spin = true, color = LINK.rgba(SOUL, "saturate(TT * 8.0) * saturate((1.0 - TT) * 8.0)"), sort = 2 }),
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
        require("fx_gen.kit").foot(L, 130, SPIRIT),
        L.ground({ name = "NE_Hole", comment = "The hole itself: a dark disc 140 cm.", material = "gen_dark_flat", life = 1.0, rate = 3, loop = "Infinite", from = 136, to = 144, z = 3, color = "float4(0.10, 0.02, 0.20, 0.92 * " .. PULSE .. ")" }),
        L.emitter({ name = "NE_Swirl", comment = "Arms of the hole closing in, 215 -> 80 cm, turning (2026-12-26: told from the other violet states by shape).", material = "gen_swirl", life = 0.9, rate = 3, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -240.0 + Particles.MaterialRandom * 360.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(215.0, 80.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(require("fx_gen.kit").peak(SPIRIT, 1.8), 1.0, PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "6 motes a second.", rate = 6, loop = "Infinite", z = 30, radius = 45, speed = { 5, 15 }, up = 150, drag = 1.0, life = { 0.5, 0.8 },
          size = { 5, 20 }, color = c(require("fx_gen.kit").peak(SPIRIT, 1.8), 1.0, L.FADE), camera = 25 }),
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
          life = { 0.25, 0.4 }, size = { 30, 60 }, material = "gen_proc_gunpowder_haze", color = ("float4(0.35, 0.3, 0.35, 0.5 * %s)"):format(fade), camera = 20 }),
      },
    })
  end

end
