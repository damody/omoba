-- C07 立花道雪's own effects (docs/character_pipeline/packages/tachibana_dosetsu/v3.lua): the thunder god: falling
-- heaven's thunder, lightning fetters, a lightning burst, the thunder god's wrath and the anti-magic shield. Thunder
-- violet-white throughout, storm blue-grey for the clouds. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. A `to` cue is drawn at its source; the
-- wrath's cloud draws each bolt at the cloud as a column down to the ground.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local THUNDER = { 2.0, 1.8, 3.0 }
  local STORM = { 1.2, 1.4, 2.0 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function bolt(L, name, comment, ring_to, height)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (0.67, 0.6, 1.0, 1.0)" },
      dur = 0.7,
      bounds = ("box(%s, %s, -20.0, %s, %s, %s)"):format(-ring_to / 2 - 80, -ring_to / 2 - 80, ring_to / 2 + 80, ring_to / 2 + 80, height + 100),
      emitters = {
        L.emitter({ name = "NE_Bolt", comment = ("Bolt 70 x %d cm."):format(height), material = "gen_bolt", life = 0.2, count = 1, dur = 1.0, camera = 20, spawn = { L.pos(0, 0, height / 2) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(70.0, %s) * %s };"):format(L.num(height), L.S), L.color(c(THUNDER, 1.3, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 140 cm.", material = "gen_glow", life = 0.2, z = 60, camera = 40, from = 100, to = 150, color = c(THUNDER, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = ("Ring 50 -> %d cm."):format(math.floor(ring_to)), material = "gen_shock", life = 0.3, from = 50, to = ring_to, ease = "out", z = 4, color = c(THUNDER, 1.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c07w_cloud` (Q heaven's thunder, each strike on the area, radius 350). A bolt down, a flash and a ring to the 350
  -- edge; 0.5 s.
  E.c07w_strike = function(L) return bolt(L, "NS_gen_c07w_strike", "C07 Q heaven's thunder strike: bolt down, flash, ring to the 350 edge, 0.5 s.", radius(350) * 2, 420) end

  -- `c07r_bolt` (E lightning burst on each foe within 650, drawn at him) and `c07t_bolt` (R each bolt of the wrath's
  -- cloud, drawn at the cloud). Lean: a bolt and a small ring; 0.4 s.
  E.c07r_bolt = function(L) return bolt(L, "NS_gen_c07r_bolt", "C07 E lightning burst: bolt, flash, ring 50 -> 180 cm, 0.4 s; lean.", 180, 300) end
  E.c07t_bolt = function(L) return bolt(L, "NS_gen_c07t_bolt", "C07 R cloud bolt: bolt column 500 cm, flash, ring 50 -> 220 cm, 0.4 s; lean.", 220, 500) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c07e_beam` (W lightning fetters on the foe, stunned while he channels). Crackling bolts on it and a violet ring at
  -- its feet; loops.
  E.c07e_fetter = function(L)
    return L.system({
      name = "NS_gen_c07e_fetter",
      comment = "C07 W lightning fetters: crackling bolts on it, violet ring at its feet; loops.",
      props = { "Color Tint = (0.67, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Crackle", comment = "Crackle 120 cm.", material = "gen_bolt", life = 0.12, rate = 8, loop = "Infinite", z = 100, camera = 40, from = 100, to = 130, spin = true, color = c(THUNDER, 1.2, L.FADE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 130 cm.", material = "gen_ring", life = 0.5, rate = 3, loop = "Infinite", from = 125, to = 135, z = 4, color = c(THUNDER, 1.0, PULSE) }),
      },
    })
  end

  -- `c07e_spark` (each tick of the fetters). Lean: a violet spark flash; 0.3 s.
  E.c07e_spark = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c07e_spark",
      comment = "C07 W fetter tick: violet spark flash, 0.3 s; lean.",
      props = { "Color Tint = (0.67, 0.6, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Spark", comment = "Spark 120 cm.", material = "gen_star", life = 0.2, z = 110, camera = 40, from = 90, to = 130, spin = true, color = c(THUNDER, 1.3, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c07t_cloud` (R the thundercloud, 15-19 s, strikes within 1000). A dark cloud hanging high, a swirl at its heart
  -- and lightning flickering in it; loops. The area's edge is the spell hint's.
  E.c07t_cloud = function(L)
    return L.system({
      name = "NS_gen_c07t_cloud",
      comment = "C07 R thundercloud: storm smoke 420 cm high up, swirl, flickering bolts; loops.",
      props = { "Color Tint = (0.4, 0.47, 0.67, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -20.0, 400.0, 400.0, 700.0)",
      emitters = {
        L.emitter({ name = "NE_Cloud", comment = "6 storm puffs a second, 420 cm up.", material = "gen_smoke", life = { 1.0, 1.4 }, rate = 6, loop = "Infinite", camera = 10,
          spawn = { L.pos(0, 0, 420), ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(140)) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(180.0, 260.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(STORM, 0.6, "0.8 * " .. PULSE)) } }),
        L.glow({ name = "NE_Flicker", comment = "Flicker 200 cm in the cloud.", material = "gen_bolt", life = 0.1, rate = 3, loop = "Infinite", z = 420, camera = 10, from = 180, to = 220, spin = true, color = c(THUNDER, 1.0, L.FADE) }),
        L.emitter({ name = "NE_Swirl", comment = "Swirl 300 cm on the ground.", material = "gen_swirl", life = 1.0, rate = 1.2, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 180.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 300.0 * %s };"):format(L.S), L.color(c(STORM, 0.9, "0.6 * " .. PULSE)) } }),
      },
    })
  end

  -- `c07t2_static` (R thunder god's static on a foe). Lean: faint sparks crackling on it; loops.
  E.c07t_static = function(L)
    return L.system({
      name = "NS_gen_c07t_static",
      comment = "C07 R static: faint violet sparks crackling on it; loops, lean.",
      props = { "Color Tint = (0.67, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Crackle", comment = "Crackle 70 cm.", material = "gen_bolt", life = 0.12, rate = 3, loop = "Infinite", z = 100, camera = 40, from = 60, to = 80, spin = true, color = c(THUNDER, 0.9, L.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c07d_pose_freeze` (D anti-magic shield on him, magic immune). A violet-white shell and a ring at his feet; loops.
  E.c07d_shield = function(L)
    return L.system({
      name = "NS_gen_c07d_shield",
      comment = "C07 D anti-magic shield: violet-white shell, ring at his feet; loops.",
      props = { "Color Tint = (0.67, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Shell 200 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 195, to = 205, color = c(THUNDER, 1.0, "0.9 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 140 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 135, to = 145, z = 4, color = c(THUNDER, 1.0, "0.8 * " .. PULSE) }),
      },
    })
  end

  -- `c07d_attack_pose` (each blow under the shield). Lean: a violet flash; 0.3 s.
  E.c07d_blow = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c07d_blow",
      comment = "C07 D shield blow: violet flash, 0.3 s; lean.",
      props = { "Color Tint = (0.67, 0.6, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 100 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 70, to = 110, color = c(THUNDER, 0.8, fade) }),
      },
    })
  end
end
