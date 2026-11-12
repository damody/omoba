-- A30 丹羽長秀's own effects (docs/character_pipeline/packages/niwa_nagahide/v3.lua): 「米五郎左」 the steady
-- general, here a caller of wolf spirits, earth fangs and fire: the wolf hunt's mark, a fang of earth, a sea of fire
-- under his attacks and Red Fuji, a volcano raining lava. Spirit blue for the wolves, earth brown for the fangs, fire
-- orange-red and lava for the rest. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R
-- game units is R * 100 / 78 hero centimetres. Both stuns keep the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local SPIRIT = { 0.7, 1.3, 2.6 }
  local EARTH = { 1.6, 1.05, 0.55 }
  local FIRE = { 2.8, 0.9, 0.2 }
  local LAVA = { 2.8, 1.4, 0.3 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a30w_wolf_howl` (Q 狼狩之印 cast on the caster). A spirit howl: a blue flash, two rings and spirit wisps rising;
  -- 0.7 s.
  E.a30w_howl = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a30w_howl",
      comment = "A30 Q wolf howl: blue flash, two rings, spirit wisps rising, 0.7 s.",
      props = { "Color Tint = (0.47, 0.65, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Blue flash 160 cm.", material = "gen_glow", life = 0.18, z = 140, camera = 40, from = 120, to = 180, color = c(SPIRIT, 0.8, fade) }),
        L.ground({ name = "NE_Ring1", comment = "Ring 60 -> 300 cm.", material = "gen_shock", life = 0.3, from = 60, to = 300, ease = "out", z = 4, color = c(SPIRIT, 0.8, fade) }),
        L.ground({ name = "NE_Ring2", comment = "Second ring 0.15 s later.", material = "gen_shock", life = 0.3, at = 0.15, from = 60, to = 260, ease = "out", z = 5, color = c(SPIRIT, 0.6, fade) }),
        L.sparks({ name = "NE_Wisps", comment = "12 spirit wisps rising.", count = 12, z = 40, shape = "ring", radius = 60, speed = { 20, 60 }, up = 260, drag = 1.0, life = { 0.5, 0.7 },
          size = { 8, 30 }, color = c(SPIRIT, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- `a30w_call_bird` (the hunted target, while its wolves live). The wolf hunt's mark: a blue spirit sigil turning
  -- above its head and a faint ring at its feet; loops.
  E.a30w_mark = function(L)
    return L.system({
      name = "NS_gen_a30w_mark",
      comment = "A30 Q hunt mark: blue sigil turning above the head, faint ring at the feet; loops.",
      props = { "Color Tint = (0.47, 0.65, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Sigil", comment = "Sigil 70 cm above the head.", material = "gen_arcane", life = 1.0, rate = 1.5, loop = "Infinite", camera = 30, spawn = { L.pos(0, 0, 240) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 90.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 70.0 * %s };"):format(L.S), L.color(c(SPIRIT, 1.0, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Faint ring 120 cm.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = 115, to = 125, z = 4, color = c(SPIRIT, 0.6, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a30e_soil_rupture` (W 地之牙: the fang running along the ground). Earth fangs bursting up behind it and dust,
  -- with a brown glow at its head; loops.
  E.a30e_fang = function(L)
    return L.system({
      name = "NS_gen_a30e_fang",
      comment = "A30 W earth fang running: rock fangs bursting up behind it, dust, brown head glow; loops.",
      props = { "Color Tint = (1.0, 0.7, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -50.0, 400.0, 400.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Head", comment = "Earth glow 160 cm at the ground.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 30, camera = 20, from = 160, to = 160, color = c(EARTH, 1.1, "1.0") }),
        L.emitter({ name = "NE_Fangs", comment = "30 rock fangs a second left behind, rising then sinking.", material = "gen_streak", life = { 0.35, 0.5 }, rate = 30, loop = "Infinite", world = true, camera = 10,
          spawn = { L.pos(0, 0, 30), "ShapeLocation(ShapePrimitive = Sphere, SphereRadius = 40.0, ApplyToParticlePosition = Apply);" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(0.45, 1.0) * 200.0 * %s * %s };"):format(PULSE, L.S), L.color(c(EARTH, 1.4, "1.0")) } }),
        L.sparks({ name = "NE_Dust", comment = "12 dust puffs a second.", rate = 12, loop = "Infinite", world = true, z = 15, radius = 40, speed = { 30, 80 }, up = 80, drag = 2.0,
          life = { 0.3, 0.5 }, size = { 20, 50 }, material = "gen_smoke", color = L.rgb(1.1, 0.95, 0.75, "0.6 * " .. L.FADE) }),
      },
    })
  end

  -- `a30e_toss` (the fang throws a unit up, stun). An earth burst: a crack, a ring, rocks thrown up and dust; 0.6 s.
  E.a30e_toss = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a30e_toss",
      comment = "A30 W toss: floor crack, ring, rocks thrown up, dust, 0.6 s.",
      props = { "Color Tint = (1.0, 0.7, 0.35, 1.0)" },
      dur = 0.9,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        L.emitter({ name = "NE_Crack", comment = "Crack 180 cm.", material = "gen_crack", life = 0.55, count = 1, dur = 0.9, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 180.0 * %s };"):format(L.S), L.color(c(EARTH, 0.7, "saturate(4.0 * " .. L.FADE .. ") * " .. L.FADE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 220 cm.", material = "gen_shock", life = 0.25, from = 50, to = 220, ease = "out", z = 5, color = c(EARTH, 0.8, fade) }),
        L.sparks({ name = "NE_Rocks", comment = "10 rocks thrown up.", count = 10, z = 20, radius = 30, speed = { 80, 200 }, up = 450, drag = 1.5, life = { 0.35, 0.55 }, size = { 10, 30 },
          color = c(EARTH, 1.1, fade), camera = 25 }),
        L.sparks({ name = "NE_Dust", comment = "10 dust streaks.", count = 10, z = 15, shape = "ring", radius = 40, speed = { 200, 400 }, up = 120, drag = 2.5, life = { 0.25, 0.45 },
          size = { 8, 36 }, color = L.rgb(1.2, 1.05, 0.85, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a30r_burning_ground` (E 火海術: each tick of the sea of fire, radius 475, every second for 4 s; on every attack,
  -- so many at once). Lean: flame tongues across the area, an ember-red floor glow and a faint edge ring; 1.1 s.
  E.a30r_fire_sea = function(L)
    local r = radius(475)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a30r_fire_sea",
      comment = "A30 E sea of fire tick: flame tongues across the area, ember floor glow, faint edge ring, 1.1 s; lean.",
      props = { "Color Tint = (1.0, 0.32, 0.05, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Glow", comment = "Faint ember floor glow (1.2 x the edge; many can overlap, so kept dim).", material = "gen_glow", life = 1.1, from = edge * 1.15, to = edge * 1.2, z = 2,
          color = c(FIRE, 0.15, "0.5 * " .. PULSE) }),
        L.emitter({ name = "NE_Flames", comment = "14 flame tongues a second across the area.", material = "gen_flame", life = { 0.4, 0.6 }, rate = 14, dur = 0.8, camera = 20,
          spawn = { L.pos(0, 0, 20), disc(L, r * 0.85), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 140.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(120.0, 50.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(FIRE, 0.9, PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Faint edge ring.", material = "gen_ring", life = 1.1, from = edge * 0.97, to = edge, z = 5, color = c(FIRE, 0.8, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a30t_volcano` (R 紅富士 cast at the point, radius 400; sent once, the channel lasts 9-12.5 s). The volcano: a
  -- lava-red ground glow and edge ring, a smoke column and lava sparks spat up for 9 s.
  E.a30t_volcano = function(L)
    local r = radius(400)
    local edge = r * 2
    local hold = "saturate(10.0 * Particles.NormalizedAge) * saturate(10.0 * (1.0 - Particles.NormalizedAge))"
    return L.system({
      name = "NS_gen_a30t_volcano",
      comment = "A30 R red fuji volcano: lava ground glow, edge ring, smoke column, lava spat up, 9 s.",
      props = { "Color Tint = (1.0, 0.45, 0.1, 1.0)" },
      dur = 9.5,
      bounds = ("box(%s, %s, -20.0, %s, %s, 900.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.ground({ name = "NE_Glow", comment = "Lava glow 1.2 x the edge held 9 s.", material = "gen_glow", life = 9.0, from = edge * 1.2, to = edge * 1.2, z = 2, color = c(LAVA, 0.4, hold) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 9 s.", material = "gen_ring", life = 9.0, from = edge * 0.97, to = edge, z = 5, color = c(FIRE, 0.8, "0.7 * " .. hold) }),
        L.emitter({ name = "NE_Smoke", comment = "Smoke column, 3 puffs a second for 9 s.", material = "gen_smoke", life = { 1.5, 2.0 }, rate = 3, dur = 9.0, camera = 10,
          spawn = { L.pos(0, 0, 80), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 220.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(150.0, 360.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.rgb(0.5, 0.4, 0.35, "0.6 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Spit", comment = "8 lava sparks a second spat up for 9 s.", rate = 8, dur = 9.0, z = 60, radius = 40, speed = { 60, 160 }, up = 600, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 8, 30 }, color = c(LAVA, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a30t_eruption` (each lava wave, every 0.5 s, on the 400 area). Lean, it repeats fast: five lava blobs falling into
  -- the area and a flash ring; 0.6 s.
  E.a30t_lava = function(L)
    local fade = L.FADE
    local r = radius(400)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a30t_lava",
      comment = "A30 R lava wave: 5 lava blobs falling into the area, flash ring, 0.6 s; lean.",
      props = { "Color Tint = (1.0, 0.45, 0.1, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 700.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Blobs", comment = "5 lava blobs falling from 600 cm.", material = "gen_streak", life = 0.3, count = 5, dur = 0.8, camera = 20, face = "velocity",
          spawn = { L.pos(0, 0, 600), disc(L, r * 0.75), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -2000.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(60.0, 220.0) * %s };"):format(L.S), L.color(c(LAVA, 1.2, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 0.6 -> 1.0 x the edge at the landing.", material = "gen_shock", life = 0.3, at = 0.28, from = edge * 0.6, to = edge, ease = "out", z = 5,
          color = c(FIRE, 0.6, fade) }),
      },
    })
  end
end
