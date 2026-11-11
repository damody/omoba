-- A13 服部半藏's own effects (docs/character_pipeline/packages/hattori_hanzo/v3.lua), made for the FlowHMR motion
-- set: an Iga ninja of the shadows, so deep indigo smoke and cold violet-white steel. Same units and rules as
-- effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  -- Smoke puffs (the 4 x 4 smoke flipbook): o.name, comment, count/rate, at, dur, life, z, spawn shape line, speed {min,max}
  -- (outward), up, size {from,to}, color expression, sort.
  local function puffs(L, o)
    local spawn = { L.pos(0, 0, o.z or 30), o.shape, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" }
    if o.speed then
      spawn[#spawn + 1] = ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));")
        :format(L.num(o.speed[1]), L.num(o.speed[2]))
    end
    if o.up then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up)) end
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_smoke", life = o.life, count = o.count, rate = o.rate, at = o.at,
      dur = o.dur, sort = o.sort, camera = o.camera, spawn = spawn,
      update = { ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(L.num(o.drag or 2.5)), SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.size[1]), L.num(o.size[2]), L.S),
        L.color(o.color) } })
  end
  local SMOKE = "float4(0.16, 0.13, 0.24, %s)" -- indigo smoke, alpha filled in
  local STEEL = { 1.7, 1.35, 3.4 } -- cold violet-white steel

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a13t_smoke` (R 隱斬: smoke of radius 400 at the target point for 6 s; Hanzo hides and cuts inside it). A burst
  -- of smoke thrown out to the edge, then a thick indigo cloud rolling over the whole area for the full 6 s, a dark
  -- floor under it, a faint edge ring and blade glints flashing inside the smoke; 6.5 s, then clear.
  E.a13t_smoke = function(L)
    local r = radius(400) -- 513 hero-cm
    local hold = 5.0      -- spawning stops here, the last puffs (life <= 1.6 s) are gone by about 6.6 s
    local function steel(a) return L.rgb(STEEL[1], STEEL[2], STEEL[3], a) end
    return L.system({
      name = "NS_gen_a13t_smoke",
      comment = "A13 R hidden slash: smoke burst to the 400 edge, indigo cloud over the area for 6 s, dark floor, edge ring, blade glints in the smoke.",
      props = { "Color Tint = (0.45, 0.35, 0.9, 1.0)" },
      dur = 6.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 420.0)"):format(-r - 200, -r - 200, r + 200, r + 200),
      emitters = {
        L.ground({ name = "NE_Floor", comment = "Dark floor over the whole area, held while the smoke lasts.", material = "shade", life = 1.6, rate = 1.0,
          dur = 6.0, from = r * 1.9, to = r * 2.0, z = 2, sort = -1, color = L.rgb(0.02, 0.01, 0.04, "0.55 * " .. PULSE) }),
        L.ground({ name = "NE_Edge", comment = "Faint violet ring at the 400 edge, breathing.", material = "gen_ring", life = 1.4, rate = 1.0, dur = 6.0,
          from = r * 1.94, to = r * 2.0, z = 5, color = L.tint(1.4, "0.5 * " .. PULSE) }),
        L.ground({ name = "NE_Shock", comment = "Smoke shock ring 100 cm -> the edge in 0.35 s.", material = "gen_shock", life = 0.35, from = 100, to = r * 2.0,
          ease = "out", z = 4, color = L.tint(1.8, L.FADE) }),
        puffs(L, { name = "NE_Burst", comment = "18 puffs thrown out to the edge at once.", count = 18, dur = 1.0, life = { 0.9, 1.3 }, z = 40,
          shape = ring(L, 60), speed = { 900, 1500 }, drag = 2.6, size = { 160, 380 }, color = SMOKE:format("0.85 * " .. PULSE) }),
        puffs(L, { name = "NE_Cloud", comment = "16 big puffs a second rolling over the whole area.", rate = 18, dur = hold, life = { 1.2, 1.6 }, z = 70,
          shape = disc(L, r * 0.82), speed = { 20, 80 }, up = 25, drag = 1.0, size = { 300, 460 }, color = SMOKE:format("0.8 * " .. PULSE) }),
        puffs(L, { name = "NE_Rim", comment = "10 puffs a second boiling along the edge.", rate = 10, dur = hold, life = { 1.1, 1.5 }, z = 50,
          shape = ring(L, r * 0.9), speed = { 30, 90 }, drag = 1.0, size = { 220, 340 }, color = SMOKE:format("0.7 * " .. PULSE) }),
        puffs(L, { name = "NE_Wisps", comment = "8 tall wisps a second curling up out of the cloud.", rate = 8, dur = hold, life = { 0.9, 1.3 }, z = 160,
          shape = disc(L, r * 0.7), up = 120, drag = 0.8, size = { 160, 260 }, color = SMOKE:format("0.55 * " .. PULSE) }),
        L.emitter({ name = "NE_Glints", comment = "5 blade glints a second flashing inside the smoke.", material = "gen_iai", life = 0.14, rate = 5, dur = 5.6,
          camera = 60, sort = 2,
          spawn = { L.pos(0, 0, 110), disc(L, r * 0.75), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(70.0, 300.0) * lerp(0.6, 1.1, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(steel(L.FADE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a13t_crit_dagger` (each 0.3 s tick of R, the guaranteed attack on a random enemy in the smoke) and
  -- `a13t_vendetta_start` (his attacks landing while he hides in it), at the target: an unseen blade. A cold X cut
  -- that flashes open, a dark core, a thin slash line and steel shards, 0.3 s.
  E.a13t_slash = function(L)
    local fade = L.FADE
    local function steel(k, a) return L.rgb(STEEL[1] * k, STEEL[2] * k, STEEL[3] * k, a) end
    return L.system({
      name = "NS_gen_a13t_slash",
      comment = "A13 hidden blade: cold X cut, dark core, slash line, steel shards, 0.3 s.",
      props = { "Color Tint = (0.55, 0.45, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Dark core 150 cm.", material = "shade", life = 0.2, z = 100, camera = 40, from = 140, to = 170, sort = -1,
          color = L.rgb(0.02, 0.01, 0.05, "0.8 * " .. fade) }),
        L.emitter({ name = "NE_Cross", comment = "X cut 260 cm, flashing open.", material = "gen_cut_cross", life = 0.18, dur = 0.5, camera = 55,
          spawn = { L.pos(0, 0, 100), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 90.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(200.0, 280.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(steel(1.0, fade)) } }),
        L.emitter({ name = "NE_Line", comment = "A thin slash line 380 cm across him.", material = "gen_iai", life = 0.12, dur = 0.5, camera = 60,
          spawn = { L.pos(0, 0, 100), "float Particles.SpriteRotation = hlsl { 30.0 + Particles.MaterialRandom * 120.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(60.0, 380.0) * %s };"):format(L.S), L.color(steel(1.3, fade)) } }),
        L.sparks({ name = "NE_Shards", comment = "10 steel shards.", count = 10, z = 100, radius = 10, speed = { 350, 700 }, drag = 5.0,
          life = { 0.12, 0.22 }, size = { 6, 38 }, color = steel(1.6, fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `blink_dagger_start` / `blink_dagger_end` (W 影惑之術: Hanzo and each illusion vanish and appear on the circle):
  -- a ninja's puff of smoke. Smoke thrown out round the feet, a dark pop, a violet flash and leaves of steel light,
  -- 0.8 s.
  E.a13w_poof = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a13w_poof",
      comment = "A13 W vanish / appear: puff of indigo smoke round him, dark pop, violet flash, glints, 0.8 s.",
      props = { "Color Tint = (0.5, 0.4, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Pop", comment = "Violet flash 220 cm.", material = "gen_glow", life = 0.14, z = 90, camera = 40, from = 160, to = 240,
          color = L.tint(2.0, fade) }),
        puffs(L, { name = "NE_Puff", comment = "12 puffs thrown out round him.", count = 12, dur = 1.0, life = { 0.55, 0.8 }, z = 60,
          shape = ring(L, 40), speed = { 350, 650 }, up = 60, drag = 3.0, size = { 120, 260 }, color = SMOKE:format("0.9 * " .. PULSE) }),
        puffs(L, { name = "NE_Column", comment = "4 puffs standing where he was.", count = 4, dur = 1.0, life = { 0.6, 0.8 }, z = 110,
          shape = disc(L, 40), up = 90, drag = 1.5, size = { 180, 280 }, color = SMOKE:format("0.8 * " .. PULSE) }),
        L.sparks({ name = "NE_Glints", comment = "8 violet glints.", count = 8, z = 100, radius = 30, speed = { 250, 500 }, drag = 4.0,
          life = { 0.15, 0.25 }, size = { 6, 30 }, color = L.rgb(STEEL[1], STEEL[2], STEEL[3], fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a13d_vendetta_crit` (D 迷蹤步: the attack out of stealth, its bonus damage on the target): the ambush. A long
  -- diagonal cut through the target, a second cut crossing it, a dark burst, a cold floor ring and steel shards,
  -- 0.45 s.
  E.a13d_ambush = function(L)
    local fade = L.FADE
    local function steel(k, a) return L.rgb(STEEL[1] * k, STEEL[2] * k, STEEL[3] * k, a) end
    local function cut(name, comment, at, rot, len)
      return L.emitter({ name = name, comment = comment, material = "gen_iai", life = 0.16, at = at, dur = 0.6, camera = 60,
        spawn = { L.pos(0, 0, 100), ("float Particles.SpriteRotation = %s;"):format(rot) },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(90.0, %s) * lerp(0.7, 1.0, Particles.NormalizedAge) * %s };"):format(L.num(len), L.S),
          L.color(steel(1.4, fade)) } })
    end
    return L.system({
      name = "NS_gen_a13d_ambush",
      comment = "A13 D ambush out of stealth: two crossing cuts through the target, dark burst, floor ring, shards, 0.45 s.",
      props = { "Color Tint = (0.55, 0.45, 1.0, 1.0)" },
      dur = 0.7,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Dark burst 220 cm.", material = "shade", life = 0.26, z = 100, camera = 40, from = 180, to = 240, sort = -1,
          color = L.rgb(0.02, 0.01, 0.05, "0.85 * " .. fade) }),
        L.glow({ name = "NE_Flash", comment = "Violet flash 260 cm.", material = "gen_glow", life = 0.16, z = 100, camera = 45, from = 200, to = 300,
          color = L.tint(2.2, fade) }),
        cut("NE_CutA", "The ambush cut, 520 cm.", 0.0, "50.0", 520),
        cut("NE_CutB", "The second cut crossing it a beat later, 420 cm.", 0.08, "140.0", 420),
        L.ground({ name = "NE_Ring", comment = "Cold floor ring 80 -> 340 cm.", material = "gen_shock", life = 0.3, from = 80, to = 340, ease = "out", z = 4,
          color = L.tint(2.0, fade) }),
        L.sparks({ name = "NE_Shards", comment = "16 steel shards.", count = 16, z = 100, radius = 15, speed = { 450, 900 }, drag = 4.5,
          life = { 0.16, 0.3 }, size = { 8, 46 }, color = steel(1.6, fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a13r_forge_spirit_explode` (伊賀忍術流: every Nth hit bursts on the target; enemies within 225 take magic damage):
  -- an Iga ninjutsu burst. A ring of blades spinning out to the real 225 edge, a violet flash, a dark core, a floor
  -- ring at the edge and a puff of smoke, 0.55 s.
  E.a13r_iga_burst = function(L)
    local fade = L.FADE
    local edge = radius(225) * 2 -- 577 hero-cm across
    return L.system({
      name = "NS_gen_a13r_iga_burst",
      comment = "A13 passive burst: spinning ring of blades to the 225 edge, violet flash, dark core, edge ring, smoke, 0.55 s.",
      props = { "Color Tint = (0.55, 0.4, 1.0, 1.0)" },
      dur = 0.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 340.0)"):format(-edge / 2 - 60, -edge / 2 - 60, edge / 2 + 60, edge / 2 + 60),
      emitters = {
        L.glow({ name = "NE_Core", comment = "Dark core 170 cm.", material = "shade", life = 0.24, z = 100, camera = 40, from = 150, to = 190, sort = -1,
          color = L.rgb(0.02, 0.01, 0.05, "0.75 * " .. fade) }),
        L.glow({ name = "NE_Flash", comment = "Violet flash 200 -> 300 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 45, from = 200, to = 300,
          color = L.tint(2.4, fade) }),
        L.emitter({ name = "NE_Blades", comment = "Ring of blades spinning out to the 225 edge.", material = "gen_mist_cuts", life = 0.4, dur = 0.8, face = "ground",
          spawn = { L.pos(0, 0, 30) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 300.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, 1.0 - (1.0 - Particles.NormalizedAge) * (1.0 - Particles.NormalizedAge)) * %s };")
              :format(L.num(edge * 0.35), L.num(edge), L.S),
            L.color(L.rgb(STEEL[1], STEEL[2], STEEL[3], fade)) } }),
        L.ground({ name = "NE_Edge", comment = "Ring at the 225 edge.", material = "gen_ring", life = 0.35, at = 0.1, from = edge * 0.94, to = edge, z = 5,
          color = L.tint(2.2, fade) }),
        puffs(L, { name = "NE_Smoke", comment = "6 puffs of indigo smoke.", count = 6, dur = 0.8, life = { 0.45, 0.6 }, z = 70,
          shape = ring(L, 30), speed = { 250, 450 }, drag = 3.0, size = { 100, 220 }, color = SMOKE:format("0.75 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a13d_vendetta_start` (D 迷蹤步 stealth) and `a13t_render_black` (R 隱斬 shadow, in the smoke): statuses on Hanzo,
  -- shown to whoever the status is shown to. A shadow man: indigo smoke curling off his skinned body (sampled from
  -- the mesh like A07's lightning), a faint dark veil and a few violet glints; loops.
  E.a13d_shadow = function(L)
    local function skin(name, comment, rate, life, size, up, color)
      return L.emitter({ name = name, comment = comment, material = "gen_smoke", life = life, rate = rate, loop = "Infinite", gpu = true, camera = 20,
        spawn = { L.ON_BODY, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };",
          ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(up)) },
        update = { SOLVE,
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(size[1]), L.num(size[2]), L.S),
          L.color(color) } })
    end
    return L.system({
      name = "NS_gen_a13d_shadow",
      comment = "A13 stealth / shadow status: indigo smoke curling off his skinned body, dark veil, violet glints; loops.",
      props = { "Color Tint = (0.5, 0.4, 1.0, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 360.0)",
      emitters = {
        skin("NE_SkinSmoke", "22 smoke wisps a second curling off his body.", 22, { 0.6, 0.9 }, { 40, 110 }, 90, SMOKE:format("0.7 * " .. PULSE)),
        skin("NE_SkinShade", "6 dark wisps a second, the shadow on him.", 6, { 0.5, 0.7 }, { 50, 90 }, 40, "float4(0.03, 0.02, 0.06, 0.45 * " .. PULSE .. ")"),
        L.ground({ name = "NE_Veil", comment = "Faint dark pool 200 cm at the feet.", material = "shade", life = 1.2, rate = 1.0, loop = "Infinite", z = 2,
          from = 190, to = 220, sort = -1, color = L.rgb(0.02, 0.01, 0.04, "0.4 * " .. PULSE) }),
        L.sparks({ name = "NE_Glints", comment = "4 violet glints a second.", rate = 4, loop = "Infinite", z = 100, radius = 50, speed = { 20, 60 }, up = 80,
          drag = 1.0, life = { 0.3, 0.5 }, size = { 6, 24 }, color = L.rgb(STEEL[1], STEEL[2], STEEL[3], PULSE), camera = 30 }),
      },
    })
  end
end
