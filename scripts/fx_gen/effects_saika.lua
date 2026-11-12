-- B01 雜賀孫市's own effects (docs/character_pipeline/packages/saika_magoichi/v3.lua), made for the FlowHMR motion set:
-- the Saika gunners' captain. Black powder, amber muzzle fire and a touch of crimson. Same units and rules as
-- effects.lua (hero centimetres, User.Scale).
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local AMBER = { 2.2, 1.1, 0.25 }
  local function amber(k, a) return ("float4(%s, %s, %s, %s)"):format(AMBER[1] * k, AMBER[2] * k, AMBER[3] * k, a) end
  local SMOKE = "float4(0.55, 0.52, 0.5, %s)"

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01w_sniper_stance` (Q 狙擊模式 status, 12 s: more attack and range). A marksman taking aim: a dotted sight line
  -- running ahead from the gun (the status turns with him: +X is where he faces), four reticle ticks on the floor and a
  -- lens glint at eye height now and then; no ring (vfx shape inventory 2026-11-12).
  E.b01w_sniper = function(L)
    local function tick(name, rot, x, y)
      return L.emitter({ name = name, comment = "Reticle tick at " .. rot .. " degrees.", material = "gen_iai", life = 1.0, rate = 2.0, loop = "Infinite", face = "ground",
        spawn = { L.pos(x, y, 5), ("float Particles.SpriteRotation = %s;"):format(rot) },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(22.0, 90.0) * %s };"):format(L.S), L.color(amber(1.8, "0.8 * " .. PULSE)) } })
    end
    return L.system({
      name = "NS_gen_b01w_sniper",
      comment = "B01 Q sniper stance: dotted sight line ahead from the gun, four reticle ticks on the floor, lens glint at eye height; loops. No ring.",
      props = { "Color Tint = (1.0, 0.75, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 320.0)",
      emitters = {
        tick("NE_TickN", "0.0", 100, 0),
        tick("NE_TickS", "0.0", -100, 0),
        tick("NE_TickE", "90.0", 0, 100),
        tick("NE_TickW", "90.0", 0, -100),
        L.emitter({ name = "NE_Sight", comment = "Sight line: 10 amber dots a second along +X, 60 -> 520 cm ahead at gun height.", material = "gen_glow", life = 0.6, rate = 10,
          loop = "Infinite", camera = 40, spawn = { "Position Particles.Position = hlsl { float3(lerp(60.0, 520.0, Particles.MaterialRandom), 0.0, 130.0) * User.Scale };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 26.0 * %s };"):format(L.S), L.color(amber(2.2, "sin(3.1416 * Particles.NormalizedAge)")) } }),
        L.glow({ name = "NE_Glint", comment = "Lens glint 70 cm at eye height ahead, about once a second.", material = "gen_star", life = 0.25, rate = 1.2, loop = "Infinite",
          x = 30, z = 150, camera = 50, from = 20, to = 80, spin = true, color = L.rgb(3.0, 2.6, 1.6, "sin(3.1416 * Particles.NormalizedAge)") }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01e_summon` (W 雜賀眾, at the point where a gunner is called in): he arrives in a smoke bomb. A flash, a puff
  -- of powder smoke thrown out, an amber ring on the floor and sparks; 0.9 s.
  E.b01e_muster = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b01e_muster",
      comment = "B01 W gunner called in: flash, powder smoke puff thrown out, amber floor ring, sparks, 0.9 s.",
      props = { "Color Tint = (1.0, 0.6, 0.2, 1.0)" },
      dur = 1.1,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 220 cm.", material = "gen_glow", life = 0.14, z = 90, camera = 30, from = 180, to = 260, color = L.tint(2.4, fade) }),
        L.ground({ name = "NE_Ring", comment = "Amber floor ring 100 -> 300 cm.", material = "gen_ring", life = 0.45, from = 100, to = 300, ease = "out", z = 4,
          color = L.rgb(AMBER[1] * 1.2, AMBER[2] * 1.2, AMBER[3] * 1.2, fade) }),
        L.emitter({ name = "NE_Smoke", comment = "12 puffs of powder smoke thrown out.", material = "gen_smoke", life = { 0.6, 0.9 }, count = 12, dur = 1.1,
          spawn = { L.pos(0, 0, 70), ring(L, 40),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 300.0, Maximum = 600.0));",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 80.0));", SPIN },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 280.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(SMOKE:format("0.75 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Sparks", comment = "14 amber sparks.", count = 14, z = 80, radius = 20, speed = { 300, 650 }, up = 200, drag = 3.0, life = { 0.2, 0.35 },
          size = { 6, 34 }, color = L.rgb(AMBER[1] * 2, AMBER[2] * 2, AMBER[3] * 2, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01r_hit` (E 雨鐵炮 passive: every attack that lands, on the target). It plays on every shot, so it stays small:
  -- a ball striking home, a small star, a few sparks and a wisp of powder smoke; 0.3 s.
  E.b01r_ball_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b01r_ball_hit",
      comment = "B01 passive shot landing: small star, a few sparks, wisp of powder smoke, 0.3 s; light, it plays on every hit.",
      props = { "Color Tint = (1.0, 0.45, 0.08, 1.0)" },
      dur = 0.6,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Star 110 cm.", material = "gen_star", life = 0.09, z = 100, camera = 40, from = 120, to = 60, spin = true,
          color = L.rgb(3.2, 2.0, 0.8, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "6 sparks.", count = 6, z = 100, radius = 8, speed = { 250, 500 }, drag = 5.0, life = { 0.1, 0.18 }, size = { 5, 26 },
          color = L.rgb(AMBER[1] * 2, AMBER[2] * 2, AMBER[3] * 2, fade), camera = 40 }),
        L.emitter({ name = "NE_Wisp", comment = "2 wisps of powder smoke.", material = "gen_smoke", life = { 0.3, 0.45 }, count = 2, dur = 0.6,
          spawn = { L.pos(0, 0, 100), sphere(L, 10), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(40.0, 110.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(SMOKE:format("0.5 * " .. PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01t_flame_aura` (R 三段 status: the three-rank volley, more attack damage; loops while it lasts). Three lit
  -- match-cord fires circling him at chest height (the three ranks), a faint burning ring on the floor and embers.
  E.b01t_three_ranks = function(L)
    local function rank(name, phase)
      local angle = ("(Emitter.Age * 2.2 + %s)"):format(L.num(phase))
      return L.emitter({ name = name, comment = "A match-cord fire circling him, phase " .. phase .. ".", material = "gen_flame", life = { 0.25, 0.35 }, rate = 22, loop = "Infinite",
        camera = 25,
        spawn = { ("Position Particles.Position = hlsl { float3(cos(%s) * 75.0, sin(%s) * 75.0, 120.0) * %s };"):format(angle, angle, L.S),
          "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 90.0));", SPIN },
        update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(55.0, 20.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(amber(0.9, "0.9 * " .. L.FADE)) } })
    end
    return L.system({
      name = "NS_gen_b01t_three_ranks",
      comment = "B01 R three ranks: three match-cord fires circling him at chest height, faint burning floor ring, embers; loops.",
      props = { "Color Tint = (1.0, 0.35, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 340.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Faint burning ring 220 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 210, to = 225, z = 4,
          color = L.tint(1.8, "0.5 * " .. PULSE) }),
        rank("NE_RankA", 0.0),
        rank("NE_RankB", 2.094),
        rank("NE_RankC", 4.189),
        L.sparks({ name = "NE_Embers", comment = "8 embers a second rising.", rate = 8, loop = "Infinite", z = 60, shape = "ring", radius = 70, speed = { 10, 40 }, up = 200,
          drag = 1.0, life = { 0.4, 0.7 }, size = { 5, 22 }, color = L.tint(5.0, L.FADE), camera = 25 }),
      },
    })
  end
end
