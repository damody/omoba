-- A22 仙石秀久's own effects (docs/character_pipeline/packages/sengoku_hidehisa/v3.lua): 「不屈的焰心」, the
-- unyielding flame heart: a whirling flame blade storm, a heart-flame bolt, a boiling-blood aura and a torment that
-- makes a foe take more damage. Deep heart red and gold, unlike the orange of the fire strategists. Same units and
-- rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local HEART = { 2.8, 0.45, 0.25 }
  local GOLD = { 2.6, 1.8, 0.5 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a22w_blade_fury` (Q 旋焰斬: he whirls for 4 s, burning enemies within 335). The flame whirl: a red-gold swirl
  -- turning fast under him, flame tongues whirling round the real 335 edge, a held edge ring and embers flung out;
  -- loops while he spins.
  E.a22w_whirl = function(L)
    local r = radius(335)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a22w_whirl",
      comment = "A22 Q flame whirl: red-gold swirl turning fast, flames round the 335 edge, embers flung; loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Procedural swirl 0.9 of the edge, turning fast.", material = "gen_proc_swirl", life = 0.5, rate = 3, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 5), SPIN },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -720.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 0.9), L.S), L.color(c(HEART, 0.6, "0.8 * " .. PULSE)) } }),
        L.emitter({ name = "NE_Flames", comment = "40 flame tongues a second round the edge, whirling.", material = "gen_proc_ember_plume", life = { 0.3, 0.5 }, rate = 40, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 30), ring(L, r * 0.85),
            ("AddVelocity(VelocityMode = Linear, Velocity = hlsl { (normalize(float3(-Particles.Position.y, Particles.Position.x, 0.001)) * 500.0 + float3(0.0, 0.0, 120.0)) * %s });"):format(L.S) },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(160.0, 70.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("lerp(" .. c(GOLD, 1.0, PULSE) .. ", " .. c(HEART, 0.9, PULSE) .. ", Particles.NormalizedAge)") } }),
        L.sparks({ name = "NE_Embers", comment = "14 embers a second flung out.", rate = 14, loop = "Infinite", z = 80, shape = "ring", radius = 60, speed = { 300, 600 }, up = 100, drag = 2.5,
          life = { 0.2, 0.4 }, size = { 5, 32 }, color = c(GOLD, 1.4, L.FADE), camera = 30 }),
      },
    })
  end

  -- `a22w_impact_sound` (each whirl tick on an enemy). A small red-gold slash and sparks; 0.3 s, lean.
  E.a22w_cut = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a22w_cut",
      comment = "A22 Q whirl hit: small red-gold slash, sparks, 0.3 s; lean.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      dur = 0.45,
      bounds = "box(-140.0, -140.0, -20.0, 140.0, 140.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Slash", comment = "Slash 110 cm.", material = "gen_crescent", life = 0.14, z = 100, camera = 40, from = 90, to = 120, spin = true, color = c(GOLD, 1.1, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "5 sparks.", count = 5, z = 100, radius = 10, speed = { 200, 400 }, drag = 3.0, life = { 0.1, 0.2 }, size = { 4, 22 },
          color = c(HEART, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a22e_bolt` (W 焰心鼓動: a fast heart-flame bolt). A red heart of fire with a gold core and a trail of embers;
  -- loops while it flies.
  E.a22e_bolt = function(L)
    return L.system({
      name = "NS_gen_a22e_bolt",
      comment = "A22 W heart-flame bolt: red fire glow, gold core, ember trail left behind; loops.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Heart", comment = "Red fire glow 110 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 30, from = 110, to = 110,
          color = c(HEART, 1.0, "1.0") }),
        L.glow({ name = "NE_Core", comment = "Gold star core 60 cm.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", z = 90, camera = 35, from = 60, to = 60, spin = true,
          color = c(GOLD, 1.3, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "18 embers a second left behind.", rate = 18, loop = "Infinite", world = true, z = 90, radius = 20, speed = { 5, 20 }, up = 40, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 6, 34 }, color = c(HEART, 1.3, L.FADE), camera = 20 }),
      },
    })
  end

  -- `a22e_burning` (焰心鼓動 slow) and `a22r_glow` (沸血靈光 attack cut on enemies near him): many units carry these,
  -- so very lean: a few red embers rising at the feet and a dim red ring; loops.
  E.a22_smoulder = function(L)
    return L.system({
      name = "NS_gen_a22_smoulder",
      comment = "A22 smoulder: a few red embers rising at the feet, loops, very lean. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 220.0)",
      emitters = {
        L.sparks({ name = "NE_Embers", comment = "4 embers a second rising.", rate = 4, loop = "Infinite", z = 15, shape = "ring", radius = 35, speed = { 5, 15 }, up = 140, drag = 1.0,
          life = { 0.4, 0.7 }, size = { 4, 20 }, color = c(HEART, 1.3, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a22t_fire` (R 折磨: the target takes more damage). Tormented: dark red flames clinging to it, a red-gold brand
  -- ring at the feet and embers; loops.
  E.a22t_torment = function(L)
    return L.system({
      name = "NS_gen_a22t_torment",
      comment = "A22 R torment: dark red flames clinging to it, red-gold brand ring at the feet, embers; loops.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "14 dark red flame tongues a second on the body.", material = "gen_proc_ember_plume", life = { 0.4, 0.6 }, rate = 14, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 40), ring(L, 35), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(80.0, 35.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(HEART, 0.9, PULSE)) } }),
        L.emitter({ name = "NE_Brand", comment = "Red-gold brand sigil 150 cm at the feet.", material = "gen_arcane", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 150.0 * %s };"):format(L.S), L.color(c(GOLD, 0.8, "0.7 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "6 embers a second.", rate = 6, loop = "Infinite", z = 100, radius = 35, speed = { 20, 50 }, up = 150, drag = 1.0, life = { 0.3, 0.5 },
          size = { 5, 22 }, color = c(GOLD, 1.4, L.FADE), camera = 30 }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `a22w_spin_gesture` (W 旋風斬 begins, on 秀久; batch115: no effect, the white placeholder disc). The whirl winding up
  -- (strength 2; the whirl itself stays NS_gen_a22w_whirl): a dark under-glow, a red crescent sweeping round his
  -- waist 100 -> 170 cm, 8 gold sparks flung round and a gold glint; 0.3 s. Every channel <= 1.8.
  E.a22w_spinup = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a22w_spinup",
      comment = "A22 W whirl begins, on him: dark under-glow, red crescent sweep, gold sparks flung round, glint; 0.3 s, lean.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 120 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 90, camera = 30, sort = -1, from = 100, to = 120,
          color = ("float4(0.04, 0.02, 0.06, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Sweep", comment = "Red crescent sweep 100 -> 170 cm at the waist, turned at random, 0.22 s.", material = "gen_crescent", life = 0.22, z = 85, camera = 45, from = 100, to = 170, spin = true,
          color = ("float4(1.7, 0.3, 0.15, 1.0 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Sparks", comment = "8 gold sparks flung round off the sweep.", shape = "ring", count = 8, z = 85, radius = 40, speed = { 200, 380 }, up = 40, drag = 3.0,
          life = { 0.15, 0.28 }, size = { 4, 20 }, material = "gen_alice_spark", color = ("float4(1.75, 1.2, 0.35, 0.8 * %s)"):format(fade), camera = 40 }),
        L.glow({ name = "NE_Glint", comment = "Gold glint 40 cm, 0.08 s: the peak.", material = "gen_alice_star4", life = 0.08, z = 90, camera = 50, from = 40, to = 30, spin = true,
          color = ("float4(1.75, 1.2, 0.35, 1.0 * %s)"):format(fade) }),
      },
    })
  end

end
