-- A09 蜂須賀正勝's own effects (docs/character_pipeline/packages/hachisuka_masakatsu/v3.lua): a master of the forest:
-- treants summoned from the ground, a hex that turns a foe into a sapling, a forest pulse and deep tentacles that
-- poison. Forest green and leaf light, wood brown for bark and splinters, toxic green-violet for the poisons. Same
-- units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero
-- centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local LEAF = { 0.7, 2.4, 0.5 }
  local TOXIC = { 1.2, 2.4, 0.4 }
  local VIOLET = { 1.3, 0.5, 2.0 }
  local WOOD = "float4(0.45, 0.6, 0.15, %s)"  -- moss-lit bark: gen_crack adds light, so a dark brown would not show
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
  -- Leaves: small green stars (the leaf light) turning as they drift; o name, comment, rate/count, loop, dur, z,
  -- shape, up, life, size.
  local function leaves(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_star", life = o.life or { 0.5, 0.8 }, rate = o.rate, count = o.count, loop = o.loop, dur = o.dur,
      camera = 25, spawn = { L.pos(0, 0, o.z or 40), o.shape, SPIN,
        ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 150)) },
      update = { "Drag(UseLinearDrag = true, Drag = 1.5, IgnoreMass = true);", SOLVE,
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 240.0 };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(o.size or 20), L.S), L.color(c(LEAF, 1.2, PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a09w_grow_sound` / `a09t_ward_sound` (a treant or a tentacle rising from the ground). Roots breaking the soil: a
  -- green ring, wood splinters and soil thrown up and leaves bursting out; 0.7 s.
  E.a09w_sprout = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a09w_sprout",
      comment = "A09 treant or tentacle rising: green ring, wood splinters and soil thrown up, leaves bursting out, 0.7 s.",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 320.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Green ring 60 -> 240 cm.", material = "gen_shock", life = 0.35, from = 60, to = 240, ease = "out", z = 4, color = c(LEAF, 0.8, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Root crack 200 cm.", material = "gen_crack", life = 0.7, count = 1, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 3), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 200.0 * %s };"):format(L.S), L.color(WOOD:format("0.7 * saturate(4.0 * " .. fade .. ")")) } }),
        L.sparks({ name = "NE_Splinters", comment = "12 wood splinters thrown up.", count = 12, z = 20, radius = 30, speed = { 100, 260 }, up = 380, drag = 1.6, life = { 0.4, 0.6 },
          size = { 8, 30 }, color = L.rgb(0.9, 0.6, 0.3, fade) }),
        leaves(L, { name = "NE_Leaves", comment = "14 leaves bursting out.", count = 14, dur = 1.0, z = 50, shape = sphere(L, 40), up = 220, size = 22 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a09w_poison_burst` (a treant's hit poisons; frequent). A small puff of green spores; 0.4 s.
  E.a09w_spores = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a09w_spores",
      comment = "A09 treant poison hit: small puff of green spores, 0.4 s.",
      props = { "Color Tint = (0.6, 1.0, 0.2, 1.0)" },
      dur = 0.7,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Puff", comment = "Spore puff 90 cm.", material = "gen_glow", life = 0.2, z = 90, camera = 35, from = 50, to = 100, color = c(TOXIC, 0.7, fade) }),
        L.sparks({ name = "NE_Spores", comment = "10 spores.", count = 10, z = 90, radius = 20, speed = { 60, 160 }, up = 60, drag = 2.0, life = { 0.25, 0.4 }, size = { 6, 18 },
          color = c(TOXIC, 1.4, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a09e_hex` (W 木化術 lands: the foe becomes a sapling). Bark closing on him: a green flash, leaves swirling in,
  -- wood splinters and a ring of roots; 0.7 s.
  E.a09e_hex = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a09e_hex",
      comment = "A09 W lignify hex: green flash, leaves swirling in, wood splinters, root ring, 0.7 s.",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      dur = 1.0,
      bounds = "box(-240.0, -240.0, -20.0, 240.0, 240.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Green flash 200 cm.", material = "gen_glow", life = 0.15, z = 100, camera = 35, from = 150, to = 220, color = c(LEAF, 0.8, fade) }),
        L.emitter({ name = "NE_Swirl", comment = "Leaf swirl 220 -> 100 cm, closing in.", material = "gen_swirl", life = 0.5, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 30) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 300.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(220.0, 100.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(LEAF, 0.9, PULSE)) } }),
        leaves(L, { name = "NE_Leaves", comment = "16 leaves rising round him.", count = 16, dur = 1.0, z = 30, shape = ring(L, 70), up = 260, size = 22 }),
        L.sparks({ name = "NE_Splinters", comment = "10 wood splinters.", count = 10, z = 80, radius = 25, speed = { 150, 320 }, up = 150, drag = 2.0, life = { 0.3, 0.5 }, size = { 8, 26 },
          color = L.rgb(0.9, 0.6, 0.3, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a09e_treant_model` (木化 status: he is a sapling). Bark and leaf: a wood-brown root ring at his feet, a few
  -- leaves drifting round him and a faint green glow; loops.
  E.a09e_sapling = function(L)
    return L.system({
      name = "NS_gen_a09e_sapling",
      comment = "A09 W lignified: wood-brown root ring at the feet, leaves drifting round him, faint green glow; loops.",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Roots", comment = "Root ring 170 cm.", material = "gen_crack", life = 0.8, rate = 2.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 3), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 170.0 * %s };"):format(L.S), L.color(WOOD:format("0.7 * " .. PULSE)) } }),
        L.glow({ name = "NE_Glow", comment = "Faint green glow 120 cm.", material = "gen_glow", life = 0.6, rate = 3, loop = "Infinite", z = 80, camera = 25, from = 110, to = 130,
          color = c(LEAF, 0.4, "0.5 * " .. PULSE) }),
        leaves(L, { name = "NE_Leaves", comment = "6 leaves a second drifting round him.", rate = 6, loop = "Infinite", z = 60, shape = ring(L, 55), up = 80, size = 18 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a09r_glow` (林脈層數 on him: charges for the next pulse). Gathered sap: a soft green glow at his hands and leaf
  -- light rising; loops, light.
  E.a09r_sap = function(L)
    return L.system({
      name = "NS_gen_a09r_sap",
      comment = "A09 E pulse charges: soft green glow, leaf light rising, faint ring; loops, light.",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Green glow 60 cm at the chest.", material = "gen_glow", life = 0.5, rate = 4, loop = "Infinite", z = 110, camera = 40, from = 55, to = 65,
          color = c(LEAF, 0.8, "0.6 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Faint green ring 140 cm.", material = "gen_ring", life = 0.8, rate = 2.5, loop = "Infinite", from = 135, to = 145, z = 4,
          color = c(LEAF, 0.6, "0.4 * " .. PULSE) }),
        leaves(L, { name = "NE_Leaves", comment = "4 leaves a second rising.", rate = 4, loop = "Infinite", z = 40, shape = ring(L, 40), up = 200, size = 16 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a09r_spring` (E 林脈衝擊 at the point, radius 300). The forest pulse: roots cracking the ground across the area,
  -- a green wave to the real 300 edge, the edge held, leaves erupting and splinters thrown; 1 s.
  E.a09r_pulse = function(L)
    local fade = L.FADE
    local r = radius(300)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a09r_pulse",
      comment = "A09 E forest pulse: root cracks across the area, green wave to the 300 edge, edge ring, leaves, splinters, 1 s.",
      props = { "Color Tint = (0.4, 1.0, 0.3, 1.0)" },
      dur = 1.3,
      bounds = ("box(%s, %s, -20.0, %s, %s, 400.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.emitter({ name = "NE_Roots", comment = "5 root cracks across the area.", material = "gen_crack", life = 0.9, count = 5, dur = 1.3, face = "ground",
          spawn = { L.pos(0, 0, 3), disc(L, r * 0.5), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(r * 0.9), L.S), L.color(WOOD:format("0.45 * saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.ground({ name = "NE_Wave", comment = "Green wave 100 cm -> the edge.", material = "gen_shock", life = 0.32, from = 100, to = edge, ease = "out", z = 5, color = c(LEAF, 0.9, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held 0.5 s.", material = "gen_ring", life = 0.5, at = 0.12, from = edge * 0.95, to = edge, z = 6,
          color = c(LEAF, 1.0, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.glow({ name = "NE_Flash", comment = "Green flash 260 cm.", material = "gen_glow", life = 0.15, z = 50, from = 200, to = 280, color = c(LEAF, 0.7, fade) }),
        leaves(L, { name = "NE_Leaves", comment = "24 leaves erupting across the area.", count = 24, dur = 1.3, z = 20, shape = disc(L, r * 0.7), up = 350, size = 24 }),
        L.sparks({ name = "NE_Splinters", comment = "16 splinters thrown up.", count = 16, z = 20, shape = "ring", radius = r * 0.4, speed = { 150, 400 }, up = 450, drag = 1.6,
          life = { 0.4, 0.7 }, size = { 8, 30 }, color = L.rgb(0.9, 0.6, 0.3, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a09t_poison_burst` (a tentacle's hit: a stack of poison). A toxic splash: green-violet droplets thrown and a
  -- short glow; 0.45 s.
  E.a09t_venom_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a09t_venom_hit",
      comment = "A09 R tentacle poison hit: green-violet toxic splash, glow, 0.45 s.",
      props = { "Color Tint = (0.7, 1.0, 0.4, 1.0)" },
      dur = 0.7,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Violet glow 110 cm.", material = "gen_glow", life = 0.18, z = 90, camera = 35, from = 80, to = 120, color = c(VIOLET, 0.7, fade) }),
        L.sparks({ name = "NE_Splash", comment = "12 toxic droplets thrown.", count = 12, z = 90, radius = 20, speed = { 150, 350 }, up = 120, drag = 2.5, life = { 0.2, 0.35 },
          size = { 6, 26 }, color = c(TOXIC, 1.4, fade), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a09t_poison_debuff` (觸手毒素, stacking). Deep poison: violet stain at the feet, toxic bubbles rising off him and
  -- drips; loops.
  E.a09t_venom = function(L)
    return L.system({
      name = "NS_gen_a09t_venom",
      comment = "A09 R tentacle poison: violet stain at the feet, toxic bubbles rising, drips; loops.",
      props = { "Color Tint = (0.7, 1.0, 0.4, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-170.0, -170.0, -20.0, 170.0, 170.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Stain", comment = "Violet stain 140 cm.", material = "gen_glow", life = 0.8, rate = 2.5, loop = "Infinite", from = 130, to = 145, z = 3,
          color = c(VIOLET, 0.7, "0.7 * " .. PULSE) }),
        L.emitter({ name = "NE_Bubbles", comment = "6 toxic bubbles a second.", material = "gen_ring", life = { 0.4, 0.6 }, rate = 6, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 60), sphere(L, 40), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 110.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(10.0, 28.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(TOXIC, 1.2, "0.8 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Drips", comment = "4 drips a second.", rate = 4, loop = "Infinite", z = 100, radius = 30, speed = { 5, 15 }, up = -220, drag = 0.3, life = { 0.3, 0.45 },
          size = { 5, 18 }, color = c(VIOLET, 1.4, L.FADE), camera = 30 }),
      },
    })
  end
end
