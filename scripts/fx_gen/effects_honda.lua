-- A07 本多忠勝's own effects, made for the FlowHMR motion set (target/flowhmr/sets/honda_tadakatsu): three crits that
-- thrust, rip upward and smash down; E slams the spear into the floor; R stamps and roars; D whirls the spear in a
-- figure eight; W plants it upright in a guard. Same units and rules as effects.lua (hero centimetres, User.Scale).
--
-- Area sizes follow the content (docs/character_pipeline/packages/honda_tadakatsu/v3.lua): a game unit is 100 cm
-- (OmWorldBridgeActor WorldUnitsToCm) and a hero centimetre is 78 cm (lib.lua HERO_SCALE), so a radius of R units is
-- R * 100 / 78 hero centimetres.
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

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07e_slam` (E 赤雷: the spear slammed into the floor, at the caster; every enemy within 525 is hit and slowed).
  -- Red lightning strikes all over the area, a white-hot impact at the spear, a shock ring that runs out to the
  -- real edge of the area and an edge ring that stays a moment so the slowed zone reads, cracks of red light along
  -- the floor, crater and rock chips, 0.9 s.
  E.a07e_red_thunder = function(L)
    local fade = L.FADE
    local edge = radius(525) * 2 -- 1346 hero-cm across
    local function bolts(name, comment, count, at, r, h)
      return L.emitter({ name = name, comment = comment, material = "gen_bolt", life = { 0.16, 0.26 }, count = count, at = at, dur = 1.0,
        camera = 20,
        spawn = { L.pos(0, 0, h * 0.5), disc(L, r),
          "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 30.0 };" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (1.0 + 0.25 * Particles.NormalizedAge) * %s };"):format(L.num(h * 0.5), L.num(h), L.S),
          -- Flickers: two hard flashes over its life, as lightning does.
          L.color(L.tint(7.0, "saturate(1.6 - 2.0 * Particles.NormalizedAge) * (0.55 + 0.45 * step(0.5, frac(Particles.NormalizedAge * 6.0)))")) } })
    end
    return L.system({
      name = "NS_gen_a07e_red_thunder",
      comment = "A07 E red thunder: lightning over the 525 area, impact flash, shock ring to the edge, lingering edge ring, floor cracks, chips, 0.9 s.",
      props = { "Color Tint = (1.0, 0.05, 0.03, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 600.0)"):format(-edge / 2 - 40, -edge / 2 - 40, edge / 2 + 40, edge / 2 + 40),
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Dark disc over the whole area, for contrast.", material = "shade", life = 0.9, from = edge * 0.9,
          to = edge, z = 2, sort = -1, color = L.rgb(0.02, 0.0, 0.0, "0.45 * " .. fade) }),
        L.ground({ name = "NE_Crater", comment = "Crater stain 360 cm at the spear.", material = "shade", life = 1.0, from = 320, to = 380, z = 3, sort = -1,
          color = L.rgb(0.03, 0.0, 0.0, "0.75 * " .. fade) }),
        L.ground({ name = "NE_Shock", comment = "Shock ring 120 cm -> the area's edge in 0.3 s.", material = "gen_shock", life = 0.32, from = 120, to = edge,
          ease = "out", z = 5, color = L.tint(2.4, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring at the area's border, held 0.8 s: the slowed zone.", material = "gen_ring", life = 0.8, at = 0.12,
          from = edge * 0.95, to = edge, ease = "out", z = 6, color = L.tint(2.4, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.glow({ name = "NE_Impact", comment = "White-hot flash 300 -> 420 cm at the spear.", material = "gen_glow", life = 0.14, z = 30,
          from = 300, to = 420, color = L.rgb(3.4, 1.6, 1.4, fade) }),
        L.glow({ name = "NE_Star", comment = "Star 260 cm at the spear.", material = "gen_star", life = 0.12, z = 40, camera = 30, from = 280, to = 140,
          spin = true, color = L.rgb(3.6, 2.6, 2.4, fade) }),
        bolts("NE_BoltMain", "The big bolt on the spear, 640 cm tall.", 1, 0.0, 10, 640),
        bolts("NE_BoltsA", "6 bolts striking across the area at once.", 6, 0.02, radius(525) * 0.85, 460),
        bolts("NE_BoltsB", "5 more a beat later, the thunder rolling on.", 5, 0.12, radius(525) * 0.85, 400),
        L.sparks({ name = "NE_Cracks", comment = "18 red cracks of light racing out along the floor.", count = 18, shape = "ring", radius = 60, z = 6,
          speed = { 1500, 2600 }, drag = 5.0, life = { 0.22, 0.32 }, size = { 22, 210 }, color = L.tint(4.0, fade) }),
        L.sparks({ name = "NE_Chips", comment = "18 rock chips thrown up.", count = 18, z = 20, radius = 40, speed = { 300, 700 }, up = 450, drag = 2.0,
          life = { 0.3, 0.5 }, size = { 9, 34 }, color = L.rgb(3.0, 1.2, 0.9, fade) }),
        L.emitter({ name = "NE_Dust", comment = "10 dust puffs low over the floor.", material = "gen_smoke", life = { 0.5, 0.8 }, count = 10, dur = 1.2, sort = -1,
          spawn = { L.pos(0, 0, 20), ring(L, 80),
            "AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 250.0, Maximum = 450.0));",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "Drag(UseLinearDrag = true, Drag = 3.0, IgnoreMass = true);", SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(90.0, 200.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.3, 0.2, 0.18, 0.5 * sin(Particles.NormalizedAge * 3.14159))") } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07r_crit` (蜻蛉切 crit, at the struck target). The three FlowHMR crits come from three directions (a thrust, a
  -- rising rip, a leap-down smash), so the effect has no direction: a burst on the body, two crossing slash arcs, a
  -- star, a shock ring on the floor and shards all round, 0.4 s. Bigger and hotter than the generic crit.
  E.a07r_crit = function(L)
    local fade = L.FADE
    local function arc(name, rot)
      return L.emitter({ name = name, comment = "Slash arc 330 cm at " .. rot .. " degrees, opening.", material = "gen_crescent", life = 0.2, dur = 0.6,
        camera = 50,
        spawn = { L.pos(0, 0, 100), ("float Particles.SpriteRotation = %s;"):format(rot) },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(260.0, 360.0, Particles.NormalizedAge) * %s };"):format(L.S),
          L.color(L.tint(4.0, fade)) } })
    end
    return L.system({
      name = "NS_gen_a07r_crit",
      comment = "A07 crit: dark core, body burst, two crossing slash arcs, star, floor shock ring, shards, 0.4 s; no direction.",
      props = { "Color Tint = (1.0, 0.3, 0.04, 1.0)" },
      dur = 0.6,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 340.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Dark core 190 cm.", material = "shade", life = 0.22, z = 100, camera = 45, from = 180, to = 200, sort = -1,
          color = L.rgb(0.03, 0.0, 0.0, "0.8 * " .. fade) }),
        L.glow({ name = "NE_Burst", comment = "Burst 180 -> 320 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 45, from = 180, to = 320,
          color = L.tint(2.2, fade .. " * " .. fade) }),
        arc("NE_ArcA", "35.0"),
        arc("NE_ArcB", "125.0"),
        L.glow({ name = "NE_Star", comment = "White-gold star 280 -> 120 cm.", material = "gen_star", life = 0.15, z = 100, camera = 55, from = 280, to = 120,
          spin = true, color = L.rgb(3.6, 2.4, 0.9, fade) }),
        L.ground({ name = "NE_Shock", comment = "Floor shock ring 80 -> 380 cm.", material = "gen_shock", life = 0.3, from = 80, to = 380, ease = "out", z = 4,
          color = L.tint(2.8, fade) }),
        L.sparks({ name = "NE_Shards", comment = "22 shards all round.", count = 22, z = 100, radius = 15, speed = { 400, 900 }, drag = 4.0,
          life = { 0.2, 0.35 }, size = { 9, 50 }, color = L.tint(5.0, fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07d_cast` (D 奮起, at the caster: he whirls the spear in a figure eight, heals and is roused). Two crescents of
  -- light sweeping round him on the floor and one round the body, a swirl, a flash and embers rising, 0.7 s.
  E.a07d_rouse = function(L)
    local fade = L.FADE
    local function sweep(name, comment, offset, size, z, face)
      local camera = nil
      if face == nil then camera = 40 end
      return L.emitter({ name = name, comment = comment, material = "gen_crescent", life = 0.45, dur = 0.8, face = face, camera = camera,
        spawn = { L.pos(0, 0, z) },
        update = { ("float Particles.SpriteRotation = hlsl { %s + Particles.NormalizedAge * 540.0 };"):format(L.num(offset)),
          ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * (0.85 + 0.15 * Particles.NormalizedAge) * %s };"):format(L.num(size), L.S),
          L.color(L.tint(3.6, PULSE)) } })
    end
    return L.system({
      name = "NS_gen_a07d_rouse",
      comment = "A07 D rouse: two crescents sweeping round on the floor, one round the body, swirl, flash, rising embers, 0.7 s.",
      props = { "Color Tint = (1.0, 0.45, 0.1, 1.0)" },
      dur = 0.9,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 360.0)",
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Dark disc 300 cm.", material = "shade", life = 0.6, from = 280, to = 320, z = 2, sort = -1,
          color = L.rgb(0, 0, 0, "0.5 * " .. fade) }),
        L.ground({ name = "NE_Swirl", comment = "Swirl 220 -> 320 cm turning.", material = "gen_swirl", life = 0.6, from = 220, to = 320, z = 3,
          rot = "hlsl { Particles.MaterialRandom * 360.0 }", color = L.tint(2.0, PULSE) }),
        sweep("NE_SweepA", "Crescent 360 cm sweeping round on the floor.", 0, 360, 6, "ground"),
        sweep("NE_SweepB", "The second crescent, opposite.", 180, 360, 7, "ground"),
        sweep("NE_SweepBody", "Crescent 260 cm round the body, facing the camera.", 90, 260, 100, nil),
        L.glow({ name = "NE_Flash", comment = "Body flash 160 -> 230 cm.", material = "gen_glow", life = 0.16, z = 100, camera = 45, from = 160, to = 230,
          color = L.tint(1.8, fade) }),
        L.sparks({ name = "NE_Embers", comment = "20 embers rising round him.", count = 20, at = 0.1, shape = "ring", radius = 80, z = 20, speed = { 20, 80 },
          up = 520, drag = 1.8, life = { 0.35, 0.6 }, size = { 10, 70 }, color = L.tint(5.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07w_cast` (W 毫髮無傷, at the caster: he plants the spear upright in an unbreakable guard). An upright bar of
  -- light where the spear stands, a shield shell closing in on the body as he braces, a ring closing on the floor
  -- and sparks glancing off, 0.6 s.
  -- Gold over the whole body. A big halo drawn behind him (pushed away from the camera), so he stands out dark against
  -- the gold instead of being washed out, and a faint deep-gold layer over the body in front. once: a single burst
  -- (the cast), else a steady glow (the status). 2026-11-11 in game: front glows at full strength hid the body.
  local function golden_body(L, o)
    local k = o.k or 1.0
    local function alpha(a) return o.once and (a .. " * " .. L.FADE) or (a .. " * " .. PULSE) end
    local function layer(name, comment, z, size, camera, gain, a)
      return L.glow({ name = name, comment = comment, material = "gen_glow", life = o.life or 0.8,
        count = o.once and 1 or nil, rate = (not o.once) and 2.5 or nil, loop = (not o.once) and "Infinite" or nil, z = z, camera = camera,
        from = size, to = size * 1.1, color = L.rgb(2.6 * gain * k, 1.5 * gain * k, 0.15 * gain * k, alpha(a)) })
    end
    return table.concat({
      layer("NE_GoldHalo", "Gold halo 320 cm behind the body.", 100, 320, -60, 1.2, "0.9"),
      layer("NE_GoldAura", "Gold aura 230 cm behind the body.", 110, 230, -30, 1.4, "0.9"),
      layer("NE_GoldSkin", "Faint deep gold 170 cm over the body.", 100, 170, 25, 0.8, "0.35"),
    })
  end

  E.a07w_unscathed = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a07w_unscathed",
      comment = "A07 W unscathed: upright spear light, shield shell closing on the body, floor ring closing, glancing sparks, 0.6 s.",
      props = { "Color Tint = (1.0, 0.8, 0.3, 1.0)" },
      dur = 0.8,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 380.0)",
      emitters = {
        L.emitter({ name = "NE_Spear", comment = "Upright bar 44 x 340 cm at the body, facing the camera.", material = "gen_glow", life = 0.3, dur = 0.8, camera = 45,
          spawn = { L.pos(20, 0, 170) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(44.0 * (1.0 - 0.5 * Particles.NormalizedAge), 340.0) * %s };"):format(L.S),
            L.color(L.rgb(3.2, 2.8, 1.8, fade)) } }),
        L.glow({ name = "NE_Shell", comment = "Shield shell 300 -> 230 cm closing on the body.", material = "gen_shield", life = 0.5, z = 100, camera = 35,
          from = 300, to = 230, color = L.tint(2.4, PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Floor ring 300 -> 150 cm, closing.", material = "gen_ring", life = 0.4, from = 300, to = 150, z = 4,
          color = L.tint(3.2, fade) }),
        L.glow({ name = "NE_Flash", comment = "Flash 140 cm at the brace.", material = "gen_star", life = 0.12, at = 0.18, z = 110, camera = 45, from = 180,
          to = 90, spin = true, color = L.rgb(3.2, 3.0, 2.4, fade) }),
        L.sparks({ name = "NE_Glance", comment = "12 sparks glancing off the shell.", count = 12, at = 0.18, z = 100, radius = 110, speed = { 250, 500 },
          drag = 4.0, life = { 0.18, 0.3 }, size = { 8, 40 }, color = L.tint(5.0, fade), camera = 40 }),
        golden_body(L, { life = 0.7, k = 1.1, once = true }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07w_shield` (W 毫髮無傷, the guard status while it lasts; shown to Honda's own team, the status is hidden): he
  -- shines gold all over, gold motes rising off him and glints across the body; loops.
  E.a07w_golden = function(L)
    return L.system({
      name = "NS_gen_a07w_golden",
      comment = "A07 W unscathed status: the whole body shining gold, rising gold motes, glints, gold ring at the feet; loops.",
      props = { "Color Tint = (1.0, 0.78, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        golden_body(L, { k = 1.0 }),
        L.ground({ name = "NE_Ring", comment = "Gold ring 150 -> 190 cm at the feet, breathing.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite",
          from = 150, to = 190, z = 4, color = L.tint(3.0, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "22 gold motes a second rising off the body.", rate = 22, loop = "Infinite", shape = "ring", radius = 45, z = 20,
          speed = { 5, 20 }, up = 380, drag = 1.0, life = { 0.4, 0.7 }, size = { 12, 70 }, color = L.rgb(4.0, 3.0, 1.2, L.FADE) }),
        L.emitter({ name = "NE_Glints", comment = "8 glints a second across the body.", material = "gen_star", life = 0.2, rate = 8, loop = "Infinite", camera = 55,
          spawn = { L.pos(0, 0, 100), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 55.0);",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 46.0 * sin(3.1416 * Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(L.rgb(4.0, 3.6, 2.4, PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a07t_eyes` (R 戰國最強, the status on Honda while it lasts). Red eyes burning under the helmet, a war aura of red
  -- streaks rising off him, a dark pulse at the feet and a faint ring at the cleave radius (365: his hits splash on
  -- every other enemy inside it); loops.
  E.a07t_strongest = function(L)
    local cleave = radius(365) * 2 -- 936 hero-cm across
    local function eye(name, y)
      return L.glow({ name = name, comment = "Eye glow 30 cm, flickering.", material = "gen_star", life = 0.25, rate = 8, loop = "Infinite", x = 14, y = y,
        z = 166, camera = 60, from = 34, to = 22, color = L.rgb(4.0, 0.6, 0.3, PULSE) })
    end
    return L.system({
      name = "NS_gen_a07t_strongest",
      comment = "A07 R strongest: red lightning crackling over the whole body, burning red eyes, rising war aura, dark pulse at the feet, faint ring at the 365 cleave radius; loops.",
      props = { "Color Tint = (1.0, 0.12, 0.05, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-cleave / 2 - 20, -cleave / 2 - 20, cleave / 2 + 20, cleave / 2 + 20),
      emitters = {
        L.ground({ name = "NE_Shade", comment = "Dark pulse 220 cm at the feet.", material = "shade", life = 1.0, rate = 2, loop = "Infinite", z = 2,
          from = 200, to = 240, sort = -1, color = L.rgb(0.02, 0.0, 0.0, "0.45 * " .. PULSE) }),
        L.ground({ name = "NE_Cleave", comment = "Faint ring at the cleave radius, breathing.", material = "gen_ring", life = 1.2, rate = 1, loop = "Infinite",
          from = cleave * 0.97, to = cleave, z = 4, color = L.tint(1.6, "0.45 * " .. PULSE) }),
        L.ground({ name = "NE_Pulse", comment = "Ring 80 -> 240 cm from the feet, once a second.", material = "gen_ring", life = 0.7, rate = 1, loop = "Infinite",
          from = 80, to = 240, ease = "out", z = 5, color = L.tint(3.0, L.FADE) }),
        L.glow({ name = "NE_Body", comment = "Red body glow 180 cm, pulsing.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", z = 90,
          camera = 30, from = 170, to = 210, color = L.tint(1.8, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Aura", comment = "28 red streaks a second rising off him.", rate = 28, loop = "Infinite", shape = "ring", radius = 50, z = 20,
          speed = { 5, 25 }, up = 560, drag = 1.2, life = { 0.35, 0.55 }, size = { 26, 180 }, color = L.tint(7.0, L.FADE) }),
        L.emitter({ name = "NE_BodyBolts", comment = "70 short red bolts a second crackling all over the body, drawn in front of W's gold (R casts W too) so they show for the whole duration.", material = "gen_bolt", life = { 0.07, 0.13 },
          rate = 70, loop = "Infinite", camera = 90, sort = 2,
          spawn = { L.pos(0, 0, 95), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 60.0);",
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(65.0, 150.0) * (0.7 + 0.6 * frac(Particles.MaterialRandom * 13.7)) * %s };"):format(L.S),
            L.color(L.rgb(5.5, 1.1, 0.6, "0.55 + 0.45 * step(0.35, frac(Particles.NormalizedAge * 3.0 + Particles.MaterialRandom))")) } }),
        L.emitter({ name = "NE_Arcs", comment = "6 long arcs a second leaping off him to the floor.", material = "gen_bolt", life = { 0.08, 0.14 }, rate = 6,
          loop = "Infinite", camera = 80, sort = 2,
          spawn = { L.pos(0, 0, 60), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 70.0);",
            "float Particles.SpriteRotation = hlsl { (Particles.MaterialRandom - 0.5) * 120.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(70.0, 220.0) * %s };"):format(L.S), L.color(L.tint(6.0, L.FADE)) } }),
        L.sparks({ name = "NE_Crackle", comment = "24 sparks a second spat from the body.", rate = 24, loop = "Infinite", z = 95, radius = 55, speed = { 200, 450 },
          drag = 5.0, life = { 0.1, 0.2 }, size = { 6, 30 }, color = L.rgb(4.0, 1.4, 0.8, L.FADE), camera = 40 }),
        eye("NE_EyeL", 7),
        eye("NE_EyeR", -7),
      },
    })
  end
end
