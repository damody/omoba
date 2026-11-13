-- B01 雜賀孫市, redesigned 2026-11-13 (docs/plans/2026-11-13-vfx-design-saika.md; the method:
-- docs/plans/2026-11-13-vfx-design-method.md). Direction: the cool marksman — a shot is an instant, sharp and certain,
-- and the powder smoke drifts thin after it. Amber-white gunfire is the body of every effect, his crimson only for the
-- three ranks (三段), grey powder smoke for what lingers. Signature: the four-point muzzle star (two crossed
-- gen_shape_shard) and a thin drift of powder smoke. Every shape but the smoke is procedural (M_OmFxShape).
local F = require("fx_gen.forms")

local FIRE = { 4.0, 2.5, 0.8 } -- amber-white gunfire
local AMBER = { 4.0, 1.7, 0.25 } -- saturated amber for what lies on the ground (r1: the gunfire colour read white there)
local CRIMSON = { 3.6, 0.35, 0.25 }
local POWDER = "float4(0.5, 0.48, 0.46, %s)" -- grey powder smoke, alpha-blended

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

return function(E)
  local L = require("fx_gen.lib")
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"

  -- A four-point muzzle star: two shards crossed, at x, z, size d, life t, at time at.
  local function star(name, comment, x, z, d, t, at, col, k)
    return table.concat({
      F.shape({ name = name .. "V", comment = comment, material = "gen_shape_shard", x = x, z = z, camera = 50, at = at, life = t, from = d, to = d * 0.6,
        w = 0.55, h = 1.0, rot = 0, color = rgb(col, F.FADE, k) }),
      F.shape({ name = name .. "H", comment = comment .. " (the crossing arm)", material = "gen_shape_shard", x = x, z = z, camera = 50, at = at, life = t,
        from = d * 0.75, to = d * 0.45, w = 0.55, h = 1.0, rot = 90, color = rgb(col, F.FADE, k) }),
    })
  end
  -- Powder smoke puffs (ALICE T_Smoke_01, 4 x 4 crossfaded), alpha-blended grey, drifting.
  local function powder(name, comment, count, at, x, z, r, speed, from, to, life, a)
    return L.emitter({ name = name, comment = comment, material = "gen_alice_smoke", life = life, count = count, at = at, dur = 1.6, sort = -1,
      spawn = { L.pos(x, 0, z), ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r)),
        ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(speed[1]), L.num(speed[2])),
        "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 50.0));", SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(from), L.num(to), L.S),
        L.color(POWDER:format(L.num(a) .. " * " .. F.PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01w_sniper_stance` (Q 狙擊模式, 12 s: more attack and range). Strength 2, it sits on him for 12 s. A fine reticle
  -- on the floor turning slowly (a segmented wheel with ticks), a thin aim line running ahead from the gun (the status
  -- turns with him: +X is where he faces) and a cross glint at the eye now and then; loops.
  E.b01w_sniper = function(_)
    return L.system({
      name = "NS_gen_b01w_sniper",
      comment = "B01 狙擊模式 (redesign 2026-11-13): fine reticle wheel turning on the floor, thin aim line ahead from the gun, cross glint at the eye; loops.",
      props = { "Color Tint = (1.0, 0.7, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 640.0, 260.0, 320.0)",
      emitters = {
        F.shape({ name = "NE_Reticle", comment = "Reticle wheel 230 cm, 4 segments with ticks, turning 40 degrees a life.", material = "gen_shape_reticle", face = "ground", z = 6,
          life = 1.0, rate = 2.0, loop = "Infinite", from = 230, to = 230, spin = 40, color = rgb(AMBER, "0.6 * " .. F.PULSE) }),
        F.shape({ name = "NE_Aim", comment = "Aim line 8 x 460 cm lying ahead along +X at gun height, breathing.", material = "gen_shape_streak", face = "ground", x = 300, z = 130,
          life = 1.0, rate = 2.0, loop = "Infinite", from = 460, to = 460, w = 0.035, h = 1.0, rot = 0, color = rgb(AMBER, "0.6 * " .. F.PULSE) }),
        star("NE_Glint", "Cross glint 60 cm at the eye, about once a second.", 30, 150, 60, 0.22, 0, { 4.0, 3.6, 2.4 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01e_summon` (W 雜賀眾, at the point where a gunner is called in): he arrives in a smoke bomb. Strength 3. A
  -- flash, the floor pressed dark, a puff of powder smoke thrown out, an amber ring running out on the floor and
  -- sparks; 1.0 s. (Batch 173 used ALICE's light column, a holy shape that is not his.)
  E.b01e_muster = function(_)
    return L.system({
      name = "NS_gen_b01e_muster",
      comment = "B01 雜賀眾 called in (redesign 2026-11-13): flash, dark floor, powder smoke bomb, amber ring running out, sparks; 1.0 s.",
      props = { "Color Tint = (1.0, 0.6, 0.2, 1.0)" },
      dur = 1.6,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 380.0)",
      emitters = {
        F.dark({ name = "NE_Shade", comment = "Floor pressed dark 260 cm.", from = 240, to = 270, life = 0.8, alpha = 0.55, rgb = { 0.05, 0.04, 0.03 } }),
        F.shape({ name = "NE_Flash", comment = "Flash 220 cm, 0.1 s.", material = "gen_shape_glow", z = 90, camera = 40, life = 0.1, from = 180, to = 240, color = rgb(FIRE, F.FADE) }),
        F.shape({ name = "NE_Ring", comment = "Amber ring 80 -> 300 cm running out, eroding.", material = "gen_shape_ring", face = "ground", z = 5, life = 0.4, from = 80, to = 300,
          ease = "out", rot = "random", color = rgb(AMBER, F.FADE) }),
        powder("NE_Bomb", "8 puffs of the smoke bomb thrown out, 1.0 s.", 8, 0.02, 0, 70, 30, { 120, 300 }, 110, 190, { 0.8, 1.1 }, 0.75),
        F.fling({ name = "NE_Sparks", comment = "12 amber sparks.", count = 12, z = 80, radius = 20, speed = { 400, 900 }, drag = 4.0, life = { 0.18, 0.32 }, size = { 6, 50 },
          color = rgb(FIRE, F.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01r_hit` (E 雨鐵炮 passive: every attack that lands, on the target). Strength 1, it plays on every shot: a dark
  -- pinpoint, the muzzle star small on the body, 5 sparks and one wisp of powder smoke; 0.3 s.
  E.b01r_ball_hit = function(_)
    return L.system({
      name = "NS_gen_b01r_ball_hit",
      comment = "B01 雨鐵炮 shot landing (redesign 2026-11-13): dark pinpoint, small four-point star, 5 sparks, a wisp of powder smoke; 0.3 s.",
      props = { "Color Tint = (1.0, 0.6, 0.2, 1.0)" },
      dur = 0.8,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        F.dark({ name = "NE_Pin", comment = "Dark pinpoint 80 cm.", face = "camera", z = 100, camera = 35, from = 70, to = 90, life = 0.14, alpha = 0.7, rgb = { 0.05, 0.04, 0.03 } }),
        star("NE_Star", "Four-point star 100 cm, 0.09 s.", 0, 100, 100, 0.09, 0, FIRE),
        F.fling({ name = "NE_Sparks", comment = "5 sparks.", count = 5, z = 100, radius = 8, speed = { 300, 600 }, drag = 5.0, life = { 0.1, 0.18 }, size = { 4, 34 },
          color = rgb(FIRE, F.FADE), camera = 40 }),
        powder("NE_Wisp", "One wisp of powder smoke.", 1, 0.02, 0, 100, 8, { 20, 60 }, 50, 120, { 0.4, 0.55 }, 0.45),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01t_flame_aura` (R 三段: the three-rank volley, more attack damage while it lasts). Strength 4 at the start, 2
  -- while it lasts. Once: three muzzle stars ahead of him one after another, 0.12 s apart, each with its puff of smoke
  -- (the three ranks firing: the signature picture). Then, looping: three match-cord flames circling him at chest
  -- height, a faint crimson ring on the floor and embers.
  E.b01t_three_ranks = function(_)
    local function rank(name, phase)
      local angle = ("(Emitter.Age * 2.2 + %s)"):format(L.num(phase))
      return F.shape({ name = name, comment = "A match-cord flame circling him, phase " .. phase .. " (the fire flipbook; r1/r2 the procedural tongue read as a candle).",
        material = "gen_fire", life = { 0.3, 0.4 }, rate = 14, loop = "Infinite", camera = 25, from = 60, to = 30, rot = "random", color = "float4(1.6, 0.45, 0.06, 0.9 * (1.0 - Particles.NormalizedAge))",
        place = ("Position Particles.Position = hlsl { float3(cos(%s) * 75.0, sin(%s) * 75.0, 125.0) * %s };"):format(angle, angle, L.S) })
    end
    local function volley(i)
      local at = (i - 1) * 0.12
      return table.concat({
        star("NE_Volley" .. i, "Once: muzzle star " .. i .. " of the three ranks, 150 cm ahead.", 120 + i * 20, 125, 150, 0.08, at, FIRE, 1.2),
        powder("NE_Smoke" .. i, "Once: its puff of powder smoke.", 3, at + 0.02, 130 + i * 20, 125, 15, { 60, 160 }, 70, 170, { 0.6, 0.9 }, 0.6),
      })
    end
    return L.system({
      name = "NS_gen_b01t_three_ranks",
      comment = "B01 三段 (redesign 2026-11-13): once three muzzle stars 0.12 s apart with smoke; then three match-cord flames circling, faint crimson ring, embers; loops.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-280.0, -280.0, -20.0, 420.0, 280.0, 360.0)",
      emitters = {
        volley(1), volley(2), volley(3),
        F.shape({ name = "NE_Ring", comment = "Faint crimson ring 230 cm.", material = "gen_shape_ring", face = "ground", z = 4, life = 1.0, rate = 1.5, loop = "Infinite",
          from = 220, to = 235, rot = "random", color = rgb(CRIMSON, "0.5 * " .. F.PULSE) }),
        rank("NE_RankA", 0.0),
        rank("NE_RankB", 2.094),
        rank("NE_RankC", 4.189),
        F.fling({ name = "NE_Embers", comment = "6 embers a second rising.", rate = 6, loop = "Infinite", z = 60, shape = "ring", radius = 70, speed = { 10, 40 }, up = 200,
          drag = 1.0, life = { 0.4, 0.7 }, size = { 4, 26 }, color = rgb(FIRE, F.FADE), camera = 25 }),
      },
    })
  end
end
