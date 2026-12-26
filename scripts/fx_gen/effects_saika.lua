-- B01 雜賀孫市, redesigned 2026-11-13 (docs/character_pipeline/vfx-design/saika.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: the cool marksman — a shot is an instant, sharp and certain,
-- and the powder smoke drifts thin after it. Amber-white gunfire is the body of every effect, his crimson only for the
-- three ranks (三段), grey powder smoke for what lingers. Signature: the four-point muzzle star (two crossed
-- gen_shape_shard) and a thin drift of powder smoke. Every shape but the smoke is procedural (M_OmFxShape).
local F = require("fx_gen.forms")

local FIRE = { 4.0, 2.5, 0.8 } -- amber-white gunfire
local AMBER = { 4.0, 1.7, 0.25 } -- saturated amber for what lies on the ground (r1: the gunfire colour read white there)
local CRIMSON = { 1.1, 0.08, 0.04 } -- review 2026-11-15: 3.6 / 0.35 added on the bright floor read pink (7.5: red near 1, a dark base)
local POWDER = "float4(0.5, 0.48, 0.46, %s)" -- grey powder smoke, alpha-blended

-- 2026-11-18 (7.6 第 8 條, 巡檢: every channel ≤ about 1.8): a colour over 1.8 is scaled down as a whole, keeping its
-- hue, so his amber reads amber, not a yellow-white sun (w2 measured up to 3.12 in the volley's stars).
local function rgb(c, a, k)
  k = (k or 1.0) * 0.6
  local r, g, b = c[1] * k, c[2] * k, c[3] * k
  local m = math.max(r, g, b)
  if m > 1.8 then r, g, b = r * 1.8 / m, g * 1.8 / m, b * 1.8 / m end
  local function n(v) return math.floor(v * 1000 + 0.5) / 1000 end
  return ("float4(%s, %s, %s, %s)"):format(n(r), n(g), n(b), a)
end

-- 2026-11-18 使用者「縮小遊戲武器」: his matchlock 1.0 -> 0.44 (grip -0.30 -> -0.09), so the muzzle came in from 150 to
-- about 85 cm ahead of him (redesign 2026-11-18, w1 frames 734-752: the stars stood a body's width past the barrel).
local MUZZLE_X = 85

return function(E)
  local L = require("fx_gen.lib")
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"

  -- A four-point muzzle star: two shards crossed, at x, z, size d, life t, at time at.
  -- pk (optional): a size peak (F.peak) multiplied in, 7.6: the burst's 1-3 frames spike and fall back.
  local function star(name, comment, x, z, d, t, at, col, k, pk)
    local function sz(v) return pk and ("%s * %s"):format(L.num(v), pk) or v end
    return table.concat({
      F.shape({ name = name .. "V", comment = comment, material = "gen_shape_shard", x = x, z = z, camera = 50, at = at, life = t, from = sz(d), to = sz(d * 0.6),
        w = 0.68, h = 1.0, rot = 0, color = rgb(col, F.FADE, k) }),
      F.shape({ name = name .. "H", comment = comment .. " (the crossing arm)", material = "gen_shape_shard", x = x, z = z, camera = 50, at = at, life = t,
        from = sz(d * 0.78), to = sz(d * 0.48), w = 0.68, h = 1.0, rot = 90, color = rgb(col, F.FADE, k) }),
    })
  end
  -- 7.6 secondary pieces: like F.fling, but size = {min, max} (3-4 x apart) and an optional forward push (vx, Linear +X).
  -- Velocity-aligned streaks (gen_shape_streak, aspect {0.35, 1.6} of the size) unless o.tumble (camera-facing, turning).
  -- o: name, comment, material, count, at, dur, x, z, radius, speed {min, max}, vx, up, drag, gravity, noise, size, life,
  -- color, camera, aspect {w, h} (streaks, default {0.35, 1.6}).
  local function bits(o)
    local spawn = { L.pos(o.x or 0, 0, o.z or 0),
      ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(o.radius or 10)),
      ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(o.speed[1]), L.num(o.speed[2])) }
    if o.vx or o.up then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (%s, 0.0, %s));"):format(L.num(o.vx or 0), L.num(o.up or 0)) end
    if o.tumble then spawn[#spawn + 1] = SPIN end
    local update = { ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(L.num(o.drag or 3.0)) }
    if o.gravity then update[#update + 1] = ("GravityForce(Gravity = (0.0, 0.0, %s));"):format(L.num(-o.gravity)) end
    if o.noise then update[#update + 1] = F.noise(o.noise, o.noise_freq or 3) end
    update[#update + 1] = F.SOLVE
    if o.tumble then update[#update + 1] = ("float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * %s };"):format(L.num(o.tumble)) end
    local a = o.tumble and { 1.0, 1.0 } or o.aspect or { 0.35, 1.6 }
    update[#update + 1] = ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * lerp(%s, %s, frac(Particles.MaterialRandom * 9.7)) * (1.0 - 0.5 * Particles.NormalizedAge) * %s };")
      :format(L.num(a[1]), L.num(a[2]), L.num(o.size[1]), L.num(o.size[2]), L.S)
    update[#update + 1] = L.color(o.color)
    return L.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_shape_streak", life = o.life, count = o.count, at = o.at, dur = o.dur or 1.6,
      face = o.tumble and "camera" or "velocity", camera = o.camera or 30, spawn = spawn, update = update })
  end
  -- Powder smoke puffs (single-frame 512x512 T_fx_saika_smoke_bomb + M_OmFxProc dual-octave scrolling/eroding noise, zero flipbooks).
  local function powder(name, comment, count, at, x, z, r, speed, from, to, life, a, rate, o)
    o = o or {}
    return L.emitter({ name = name, comment = comment, material = "gen_proc_saika_smoke", life = life, count = count, at = at, rate = rate, loop = rate and "Infinite" or nil,
      dur = rate and 1.0 or 1.6, sort = -1,
      spawn = { L.pos(x, 0, z), ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r)),
        ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(speed[1]), L.num(speed[2])),
        ("AddVelocity(VelocityMode = Linear, Velocity = (%s, 0.0, %s));"):format(L.num(o.vx or 0), L.num(o.up or 50)), SPIN },
      update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", o.noise and F.noise(o.noise[1], o.noise[2]) or "", F.SOLVE,
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(from), L.num(to), L.S),
        L.color((o.col or POWDER):format(L.num(a) .. " * " .. (o.curve or F.PULSE))) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01w_sniper_stance` (Q 狙擊模式, 12 s: more attack and range). Strength 2, 5 zero-flipbook layers: onset lock-on reticle,
  -- subtle modulate ground contrast so amber reads on pale floors, turning reticle wheel, scope cross glint, thin barrel smoke.
  E.b01w_sniper = function(_)
    return L.system({
      name = "NS_gen_b01w_sniper",
      comment = "B01 狙擊模式 (redesign 2026-11-13 / 2026-12-20, zero flipbooks): onset reticle lock, modulate floor contrast, fine reticle wheel turning on the floor, cross glint at the eye, thin barrel wisp; loops.",
      props = { "Color Tint = (1.0, 0.7, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 320.0)",
      emitters = {
        F.dark({ name = "NE_ReticleShade", comment = "Subtle modulate floor contrast 235 cm so the amber reticle reads on bright grass and river.",
          material = "gen_dark_flat", z = 20, rgb = { 0.5, 0.42, 0.32 }, alpha = 0.34, life = 1.05, count = 1, loop = "Infinite", dur = 1.0, from = 230, to = 236, curve = "1.0" }),
        F.shape({ name = "NE_OnsetLock", comment = "Onset sniper lock-on reticle snapping 330 -> 230 cm (first loop only).", material = "gen_shape_reticle", face = "ground", z = 27,
          life = 0.24, count = 1, loop = "Infinite", dur = 1.0, from = 330, to = 230, ease = "out", spin = -90,
          color = rgb(AMBER, "(1.0 - step(0.25, Emitter.Age)) * " .. F.FADE) }),
        F.shape({ name = "NE_Reticle", comment = "Reticle wheel 230 cm, 4 segments with ticks, turning 40 degrees a life; 26 cm up, alpha 0.42.", material = "gen_shape_reticle", face = "ground", z = 26,
          life = 1.0, rate = 2.0, loop = "Infinite", from = 230, to = 230, spin = 40, color = rgb(AMBER, "0.42 * " .. F.PULSE) }),
        star("NE_Glint", "Cross glint 60 cm at the eye, about once a second.", 30, 150, 60, 0.22, 0, { 4.0, 3.6, 2.4 }),
        powder("NE_BarrelWisp", "Quiet wisp of barrel heat/smoke rising while sighted in, 1.5 a second.", nil, nil, 35, 118, 6, { 4, 15 }, 26, 68, { 0.7, 1.0 }, 0.28, 1.5, { noise = { 45, 2 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01e_summon` (W 雜賀眾, at the point where a gunner is called in): he arrives in a smoke bomb. Strength 3.
  E.b01e_muster = function(_)
    return L.system({
      name = "NS_gen_b01e_muster",
      comment = "B01 雜賀眾 called in (redesign 2026-11-13 / 2026-12-20, zero flipbooks): muzzle star, dark floor, single-texture procedural gunpowder flash & thick charcoal smoke bomb, tight amber ring, sparks; 1.2 s.",
      props = { "Color Tint = (1.0, 0.6, 0.2, 1.0)" },
      dur = 1.6,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 380.0)",
      emitters = {
        F.dark({ name = "NE_Shade", comment = "Floor pressed dark 280 cm, smoke-brown, alpha 0.85, drawn over the floor.", z = 30, sort = 1, from = 260, to = 290, life = 1.1, alpha = 0.85, rgb = { 0.06, 0.045, 0.035 } }),
        star("NE_Flash", "His four-point muzzle star 140 cm as the gunner lands, 0.1 s.", 0, 90, 140, 0.1, 0, FIRE, 1.0),
        F.shape({ name = "NE_PowderPop", comment = "Single-texture procedural black-powder deflagration 150 -> 215 cm bursting as the smoke bomb pops.",
          material = "gen_proc_saika_burst", z = 68, camera = 34, life = 0.42, from = 150, to = 215, ease = "out", rot = "random",
          color = "float4(1.3, 1.3, 1.3, 0.95 * (1.0 - Particles.NormalizedAge * 0.55))" }),
        F.shape({ name = "NE_Ring", comment = "Amber ring 60 -> 125 cm under the gunner only.", material = "gen_shape_ring", face = "ground", z = 25, life = 0.3, from = 60, to = 125,
          ease = "out", rot = "random", color = rgb(AMBER, F.FADE) }),
        powder("NE_Bomb", "16 dense procedural smoke-bomb clouds round the gunner, full from frame 0 and eroding cleanly.", 16, 0, 0, 38, 88, { 24, 68 }, 135, 205, { 1.0, 1.35 }, 0.92, nil,
          { curve = F.HOLD, up = 18, noise = { 55, 2 }, col = "float4(0.22, 0.19, 0.17, %s)" }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Sparks", comment = "12 round amber sparks.", count = 12, z = 80, radius = 20, speed = { 400, 900 }, drag = 4.0, life = { 0.18, 0.32 }, size = { 14, 14 },
          color = rgb(FIRE, F.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01r_hit` (E 雨鐵炮 passive: every attack that lands, on the target). Strength 1.
  E.b01r_ball_hit = function(_)
    return L.system({
      name = "NS_gen_b01r_ball_hit",
      comment = "B01 雨鐵炮 shot landing (redesign 2026-11-13 / 2026-12-20, zero flipbooks): dark pinpoint, small four-point star peaking, stretched sparks near and far, procedural powder wisp, small amber light; 0.3 s.",
      props = { "Color Tint = (1.0, 0.6, 0.2, 1.0)" },
      dur = 0.8,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        F.dark({ name = "NE_Pin", comment = "Dark pinpoint 80 cm.", face = "camera", z = 100, camera = 35, from = 70, to = 90, life = 0.14, alpha = 0.7, rgb = { 0.05, 0.04, 0.03 } }),
        -- r11 (7.6 精緻度, audit 2026-11-16): the star peaks 1.4 x in its first frames; the round sparks became stretched
        -- streaks in two sets (dense near, sparse far, 3-12 cm); the wisp wanders (curl noise); a small short amber light.
        star("NE_Star", "Four-point star 60 cm, 0.09 s, peaking 1.4 x (7.6; r12: 100 cm read bigger than the shot).", 0, 100, 60, 0.09, 0, FIRE, nil, F.peak(0.015, 0.4, 0.015)),
        bits({ name = "NE_SparksNear", comment = "4 amber sparks 4-12 cm stretched along their flight, near (7.6: two sets, sizes 3 x apart).", count = 4, z = 100, radius = 8, speed = { 300, 600 }, drag = 5.0,
          life = { 0.1, 0.18 }, size = { 4, 12 }, color = rgb(FIRE, F.FADE), camera = 40 }),
        bits({ name = "NE_SparksFar", comment = "2 thin amber sparks 3-6 cm flung far.", count = 2, z = 100, radius = 8, speed = { 700, 900 }, drag = 4.0,
          life = { 0.12, 0.2 }, size = { 3, 6 }, color = rgb(FIRE, F.FADE), camera = 40 }),
        powder("NE_Wisp", "One wisp of powder smoke, wandering (7.6: curl noise).", 1, 0.02, 0, 100, 8, { 20, 60 }, 50, 120, { 0.4, 0.55 }, 0.45, nil, { noise = { 60, 2 } }),
        F.light({ name = "NE_Light", comment = "A small amber light 200 cm, 0.08 s (every shot plays it: small and short, 7.6).", z = 90, radius = 200, life = 0.08, color = { 1.0, 0.55, 0.15 }, k = 0.4 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b01t_flame_aura` (R 三段: the three-rank volley, more attack damage while it lasts). 2026-11-13 user review: an
  -- ultimate is worn on the body, his own and no one else's, not drawn on the floor like a buff; and the attacks it
  -- strengthens must show it (b01t_volley). Strength 4 at the start, 3 while it lasts (r5; r1-r4 drew a ring and
  -- circling flames on the floor). Once: three muzzle stars ahead of him one after another, 0.12 s apart, each with
  -- its puff of smoke (the three ranks firing). Then, on him: crimson match-fire crawling over his body (GPU, on the
  -- mesh), the gun hand glowing red-hot, crimson heat streaks rising off him and a thin smoke curling up.
  -- What one shot of 三段 leaves behind (acceptance-saika-r15e 中 2, r16b 中 1-3), on every rank: the cast's three and
  -- every volley of the status (b01t_volley; r16b: it was on the cast alone, ranks 2-9 had none). sfx names the emitters.
  -- 1. 3 wisps of powder smoke stretched along the barrel, warm grey, alpha 0.48 at most, 0.4-0.8 s, in ALICE smoke whose
  --    opacity is its density (alice_smoke_a, never the flat grey blob of r14-r15d).
  -- 2. 10 amber embers 10-16 cm drifting down from the muzzle with a short tail (velocity-aligned streaks).
  -- 3. A small ring of dust (or spray, on the river) kicked out along the floor under the muzzle, 0.45 s (r16b: a
  --    multiplied burn mark read as a puddle on the river).
  local function residue(sfx, at, x, z)
    return table.concat({
      bits({ name = "NE_Wisp" .. sfx, comment = "4 wisps of powder smoke 70-120 cm long stretched along the barrel, warm grey, single-texture procedural (gen_proc_saika_smoke, zero flipbooks).", material = "gen_proc_saika_smoke", count = 4, at = at + 0.02,
        x = x + 10, z = z, radius = 8, speed = { 10, 30 }, vx = 140, drag = 1.2, noise = 25, life = { 0.4, 0.8 }, size = { 70, 120 }, aspect = { 0.7, 1.6 },
        color = "float4(0.46, 0.42, 0.38, 0.56 * " .. F.PULSE .. ")", camera = 15 }),
      bits({ name = "NE_Embers" .. sfx, comment = "10 amber embers 10-16 cm scattered from the muzzle and drifting down with a short tail, wandering, 0.6-0.9 s.", count = 10, at = at + 0.03,
        x = x - 20, z = z, radius = 25, speed = { 90, 220 }, up = 40, drag = 1.5, gravity = 150, noise = 60, life = { 0.6, 0.9 }, size = { 10, 16 }, aspect = { 0.4, 1.3 },
        color = rgb(AMBER, F.FADE, 1.3), camera = 30 }),
      F.fling({ name = "NE_Dust" .. sfx, comment = "6 single-texture procedural puffs of dust 32 -> 48 cm kicked out in a ring along the floor under the muzzle, sand-grey, 0.45 s.", material = "gen_proc_saika_smoke", tumble = 60, keep = true,
        count = 6, at = at, x = x, z = 12, shape = "ring", radius = 15, speed = { 120, 220 }, up = 20, drag = 4.0, life = { 0.35, 0.45 }, size = { 32, 48 },
        color = "float4(0.68, 0.62, 0.54, 0.52 * " .. F.PULSE .. ")", camera = 10 }),
    })
  end

  E.b01t_three_ranks = function(_)
    local function skin(name, comment, material, rate, life, w, h, color, sort)
      return L.emitter({ name = name, comment = comment, material = material, life = life, rate = rate, loop = "Infinite", gpu = true, camera = 25, sort = sort or 2,
        spawn = { L.ON_BODY, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (0.6 + 0.8 * frac(Particles.MaterialRandom * 13.7)) * %s };"):format(w, h, L.S),
          L.color(color) } })
    end
    return L.system({
      name = "NS_gen_b01t_three_ranks",
      comment = "B01 三段 (redesign 2026-11-13 / 2026-12-20, zero flipbooks): Yatagarasu kamon, smoke-brown dark on his body, small hard crimson sparks, charcoal powder smoke, match-cord ember at the gun hand, heat motes, procedural smoke curl; loops.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 400.0)",
      emitters = {
        -- 2026-11-16 user review (item 11): the saika crest floating over the head while the buff lasts.
        F.kamon({ clan = "saika", color = { 0.95, 0.42, 0.04 } }), -- r9b (acceptance-saika-r9 中 2: pale cream-amber on the grass): deeper amber; the crest redrawn as a three-legged crow
        -- review 2026-11-15: the crimson glows read as pink bubbles on the bright floor: a dark under them, the reds near 1.
        skin("NE_SkinShade", "12 smoke-brown patches a second on his body, 40 cm, alpha 0.45: the dark the crimson reads on.", "gen_shape_dark", 12, { 0.3, 0.45 }, 40, 40,
          "float4(0.06, 0.03, 0.02, 0.45 * sin(Particles.NormalizedAge * 3.14159))", 1),
        skin("NE_SkinFire", "30 small hard crimson sparks a second crawling over his body, 12 cm, flickering.", "gen_shape_glow", 30, { 0.15, 0.25 }, 12, 12,
          rgb({ 1.6, 0.12, 0.05 }, "saturate(4.0 * (1.0 - Particles.NormalizedAge))")),
        -- r8 (2026-11-16 user review: "Saika's ultimate fire looks the same as everyone's, too many identical fires, no
        -- repeats"; method 6.7): no shared flame licks (gen_fire) on his body; his own black powder flaring off him, a
        -- starburst rolling into a ragged amber ball and charcoal smoke (gen_saika_fire), 3 a second, quick.
        -- r8b (review acceptance-saika-r8: a flare sometimes burst over his face; the charcoal smoke of the flipbook did
        -- not read, its opacity follows its brightness): the flares kept below the chest, and a dark powder smoke of
        -- their own rolling off him.
        -- r10f (acceptance-saika-r10e 中 1): the gunpowder flares off his body (NE_SkinPowder, gen_saika_fire, 3 a second at
        -- 50-95 cm) burst as a gold star at his waist with every volley and took the picture from the muzzle stars:
        -- removed; the stars are the muzzle's alone. His body keeps the crimson sparks, the powder smoke and the heat motes.
        -- r9b (acceptance-saika-r9 中 1: gen_alice_smoke's opacity follows its brightness, the charcoal never read): the
        -- dark disc sanada's smoke proved visible with (gen_shape_dark).
        L.emitter({ name = "NE_SkinSmoke", comment = "3 puffs of charcoal powder smoke a second rolling off him below the chest, 80 -> 130 cm, 0.8 s (gen_shape_dark).", material = "gen_shape_dark",
          life = { 0.7, 0.9 }, rate = 3, loop = "Infinite", gpu = true, camera = 15, sort = 1,
          spawn = { L.ON_BODY, "Position Particles.Position = hlsl { float3(Particles.Position.xy, clamp(Particles.Position.z, 60.0 * User.Scale, 110.0 * User.Scale)) };",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));", "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(80.0, 130.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.12, 0.10, 0.09, 0.9 * sin(Particles.NormalizedAge * 3.14159))") } }),
        F.shape({ name = "NE_Hand", comment = "The match-cord ember at the trigger wrist, 20 cm, dim and flickering (review 2026-11-15: a 90 cm glow read as a pink bubble by his face; r10h, 巡檢 2026-11-16: at 115 cm it sat by his cheek: down to the wrist, smaller and dimmer).", material = "gen_shape_glow", x = 30, z = 85, camera = 40, life = 0.25,
          rate = 8, loop = "Infinite", from = 18, to = 22, color = rgb({ 1.6, 0.25, 0.04 }, "0.45 * " .. F.PULSE, 1 / 0.6) }),
        F.fling({ material = "gen_shape_glow", tumble = 1, name = "NE_Heat", comment = "8 crimson heat motes a second rising off him.", rate = 8, loop = "Infinite", z = 80, shape = "ring", radius = 35, speed = { 5, 20 }, up = 260,
          drag = 1.0, life = { 0.35, 0.55 }, size = { 12, 12 }, color = rgb(CRIMSON, F.FADE, 1 / 0.6), camera = 25 }),
        powder("NE_Curl", "A thin curl of smoke rising off the gun, 2 a second.", nil, nil, 0, 130, 8, { 5, 20 }, 30, 90, { 0.8, 1.1 }, 0.3, 2),
      },
    })
  end

  -- `cast_b01_three_stage` (R 三段 cast; the front end looks up cast_<ability id> before cast_<hero code>). Strength 4:
  -- the three ranks firing ahead of him, a muzzle star each 0.12 s apart with its puff of smoke. A cast faces where
  -- he casts; in the status (r1-r6) the volley stood along the world +X, over his allies' heads (review 2026-11-15).
  E.cast_b01_three_stage = function(_)
    local function volley(i)
      -- r8b (review: the three flares 20 cm apart read as one, over his gunner): 80, 150, 220 cm ahead, 0.18 s apart.
      -- r9b (acceptance-saika-r9 中 3: the third at 220 cm burst on his gunner standing ahead): 60, 120, 180 cm.
      local at = 0.07 + (i - 1) * 0.18
      -- r10 (B 36d845c3: one gunner firing his gun three times, recoils at 0.086 / 0.257 / 0.429 s): the 60 / 120 cm
      -- ones burst on his body and mid-barrel; all three at the muzzle, 170 cm ahead at gun height.
      -- r10e (r10d frames: 170 / 110 stood a little past and over the muzzle): 150 / 95, the tip of the held gun.
      local x, z = MUZZLE_X, 95
      -- r11 (7.6 精緻度, audit 2026-11-16; r10i 送件說明 2: the third star read milk white and too big): the stars amber,
      -- 110 / 100 / 90 cm, peaking 1.4 x in their first frames, with amber rays (F.flare) and a short amber light low
      -- enough to light the foes ahead. Burning powder grains thrown forward in two sets (near and dense, far and
      -- sparse), the floor under the muzzle pressed smoke-brown with dust blown forward by the blast, the smoke drifting
      -- forward and wandering (r10i 送件說明 3: it drifted back over his head), embers falling, the air at the muzzle
      -- shimmering (distort_ring, inner 0.55 masked).
      local d = ({ 80, 70, 65 })[i] -- 2026-11-18: 0.7 x with the 0.44 gun (were 110 / 100 / 90)
      return table.concat({
        star("NE_Volley" .. i, "Muzzle star " .. i .. " of the three shots, at the muzzle, " .. d .. " cm, amber, peaking 1.4 x (7.6).", x, z, d, 0.08, at, AMBER, 1.0, F.peak(0.02, 0.4, 0.02)),
        F.flare({ name = "NE_Flare" .. i, comment = "Rank " .. i .. "'s amber rays 130 cm round the star, up in a frame, gone in 3 (7.6).", at = at, x = x, z = z, camera = 52, size = 95, life = 0.08, color = AMBER, k = 0.45 }),
        F.light({ name = "NE_Light" .. i, comment = "Rank " .. i .. "'s amber light 700 cm, 0.1 s, low (z 70) so the foes ahead are lit (7.6).", at = at, x = x, z = 70, radius = 700, life = 0.1, color = { 1.0, 0.55, 0.15 }, k = 4.0 }),
        bits({ name = "NE_Grains" .. i, comment = "8 burning powder grains 5-20 cm thrown forward, stretched along their flight (7.6: near, dense).", count = 8, at = at, x = x, z = z, radius = 10,
          speed = { 200, 400 }, vx = 600, drag = 5.0, life = { 0.15, 0.25 }, size = { 5, 20 }, color = rgb(FIRE, F.FADE), camera = 35 }),
        bits({ name = "NE_GrainsFar" .. i, comment = "3 thin grains 3-8 cm flung far forward, wandering (7.6: far, sparse).", count = 3, at = at, x = x, z = z, radius = 10,
          speed = { 100, 300 }, vx = 1000, drag = 2.0, noise = 150, life = { 0.2, 0.3 }, size = { 3, 8 }, color = rgb(AMBER, F.FADE), camera = 35 }),
        -- r15e (self-check r15d, frames 739-756: the grey blob 80 cm past the muzzle stayed after the dust went; it was
        -- the powder smoke itself, gen_alice_smoke's opacity following its brightness, so every version's smoke there -
        -- r14 soot, r15 fume, r15d plume - read as one textureless grey blob not joined to the muzzle; acceptance-saika-r14
        -- 中 1): no smoke puff of its own past the muzzle; the smoke is the charcoal tail of his own gunpowder flipbook
        -- (NE_Powder, gen_saika_fire) on the muzzle, and the curl off his gun (NE_Curl, b01t_three_ranks).
        residue(tostring(i), at, x, z),
        F.shape({ name = "NE_Heat" .. i, comment = "The air shimmering round the muzzle (inner 0.55 masked), 100 -> 180 cm, 0.25 s (distort_ring).", material = "gen_distort_ring", at = at, x = x, z = z, life = 0.25, count = 1,
          from = 100, to = 180, ease = "out", camera = 20, color = "float4(1.0, 1.0, 1.0, " .. F.PULSE .. ")" }),
        -- 2026-12-20 zero-flipbook upgrade: each rank's shot flares in his single-frame 512x512 gunpowder deflagration (gen_proc_saika_burst), expanding radially and eroding over 0.48 s.
        F.shape({ name = "NE_Powder" .. i, comment = "Rank " .. i .. "'s single-texture procedural gunpowder flash 125 cm, 0.48 s (zero flipbooks).", material = "gen_proc_saika_burst", x = x, z = z, camera = 30,
          at = at, life = 0.48, from = 105, to = 138, ease = "out", rot = "random", color = "float4(1.3, 1.3, 1.3, 0.95 * (1.0 - Particles.NormalizedAge * 0.55))" }),
      })
    end
    return L.system({
      name = "NS_gen_cast_b01_three_stage",
      comment = "B01 三段 cast (redesign 2026-11-15 / 2026-12-20, zero flipbooks): an amber reticle closing on the muzzle, then three amber muzzle stars with rays, light and single-texture procedural gunpowder burst at 0.07 / 0.25 / 0.43 s; 1.4 s.",
      -- r10c: no MuzzleAt (the r10b log: the cast cue comes before the gun is raised, its tip then 47 cm off the floor);
      -- B's StageVolley holds the gun straight ahead, so 170 cm ahead at 110 is the muzzle all three shots.
      props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)" },
      dur = 1.4,
      bounds = "box(-200.0, -250.0, -20.0, 700.0, 250.0, 320.0)",
      emitters = {
        -- r11 (7.6 rhythm: a wind-up): an amber reticle closing 80 -> 40 cm on the muzzle over 0.07 s, then the first rank fires.
        F.shape({ name = "NE_Aim", comment = "Wind-up: an amber reticle 80 -> 40 cm closing on the muzzle, turning back 90 degrees, 0.07 s, alpha 0.5.", material = "gen_shape_reticle", x = MUZZLE_X, z = 95, camera = 45,
          life = 0.07, from = 80, to = 40, spin = -90, color = rgb(AMBER, "0.5 * saturate(Particles.Age / 0.015)") }),
        volley(1), volley(2), volley(3) },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- His shot (2026-11-13 user review: "彈藥類的普攻要有長長的尾巴特效跟著子彈，並且子彈沒看到投射物"). `b01_shot`, a
  -- layer of his basic attack (fx_swing_saika_magoichi, fx_family.lua: from the hand to the target over the flight):
  -- an amber-white ball with a long tail. `b01t_volley` (every attack in 三段, at him with the target, package
  -- trigger on_attack_launch): the ultimate's shot — a thick crimson tracer, a white-hot head, three muzzle stars
  -- stacked at the barrel and a crimson flash where it lands.
  E.b01_shot = function(_)
    return L.system({
      name = "NS_gen_b01_shot",
      comment = "B01 basic shot (redesign 2026-11-18 / 2026-12-20, zero flipbooks): amber-white ball with a long tail flying to the target over the attack's flight; crisp muzzle flash, spark and thin procedural powder puff.",
      -- g4 (2026-11-23, 巡檢: the shot left the barrel's middle, ~40 cm short of his muzzle): MuzzleAt names where the
      -- muzzle is drawn (30 / 125), and the front end moves the shot so that point sits on his held gun's far end
      -- (AOmUnitActor::GetHeldWeaponTip), as 伊達's b04t_shot; with no gun in hand it stays where drawn.
      props = { "Color Tint = (1.0, 0.7, 0.25, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2], "Position MuzzleAt = (30.0, 0.0, 125.0)" },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Ball", comment = "Amber-white ball 36 cm, a tail 12 cm wide, from the muzzle (w4: 30 cm toward the target, 125 cm up: the raised gun's tip; w3 at 70 cm the first light hung 1.3 m ahead of it. r6: from his feet, r8: from his face) over the attack's whole flight (User.Duration). r8-r10: it stopped at his own gunner: the front end aimed at the nearest unit ahead, ally or not (OmUnitActor, 2026-11-15).", x = 30, z = 125, zt = 100, lag = 0.1, w = 12, head = 36, flight = true, color = rgb(FIRE, "1.0", 1.1),
          head_color = rgb({ 4.0, 3.6, 3.0 }, "1.0") }),
        F.shape({ name = "NE_Muzzle", comment = "Muzzle flash 50 cm at the muzzle (r8: no z, it lit his feet; w4: on the raised gun's tip, 30 / 125).", material = "gen_shape_glow", x = 30, z = 125, camera = 30, life = 0.06, from = 50, to = 40, color = rgb(FIRE, F.FADE) }),
        F.shape({ name = "NE_MuzzleSpark", comment = "w4 (acceptance batch86 中 1): a white-hot spark 25 cm right on the muzzle, 2 frames, so the shot reads as leaving the gun.", material = "gen_shape_glow", x = 30, z = 125, camera = 34, life = 0.06, from = 25, to = 20, color = rgb({ 4.0, 3.6, 3.0 }, F.FADE) }),
        powder("NE_MuzzleWisp", "One thin procedural powder wisp 35 -> 75 cm drifting forward from the muzzle.", 1, 0.01, 32, 125, 4, { 15, 45 }, 35, 75, { 0.35, 0.5 }, 0.38, nil, { vx = 90, up = 25, noise = { 45, 2 } }),
      },
    })
  end
  E.b01t_shot = function(_)
    return L.system({
      name = "NS_gen_b01t_shot",
      comment = "B01 三段 shot (redesign 2026-11-15 / 2026-12-20, zero flipbooks): thick crimson tracer with a white-hot head over the attack's flight, in place of his amber shot; a small amber-white core at the muzzle.",
      -- g4 (2026-11-23): its muzzle (MUZZLE_X / 95) on his held gun's far end, as b01_shot.
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2], ("Position MuzzleAt = (%s, 0.0, 95.0)"):format(L.num(MUZZLE_X)) },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Ball", comment = "Crimson tracer 22 cm wide, white-hot head 50 cm, from the muzzle over the attack's whole flight (User.Duration), landing when the hit does. r8-r10: it stopped at his own gunner (the front end aimed at the nearest unit ahead, ally or not).", x = MUZZLE_X, z = 95, zt = 100, lag = 0.1, w = 22, head = 50, flight = true,
          color = rgb({ 1.4, 0.1, 0.04 }, "1.0", 1 / 0.6), head_color = rgb({ 4.0, 3.4, 2.6 }, "1.0") }),
        -- r11 (7.6 第 7 條, audit 2026-11-16): the untextured 80 cm crimson glow under b01t_volley's three stars became a
        -- 25 cm amber-white core at the stars' centre, 2 frames (renamed NE_MuzzleCore: its life changed).
        F.shape({ name = "NE_MuzzleCore", comment = "Amber-white core 25 cm at the muzzle, the white centre of the volley's stars, 0.035 s (2 frames).", material = "gen_shape_glow", x = MUZZLE_X, z = 95, camera = 52, life = 0.035, from = 25, to = 20,
          color = rgb(FIRE, F.FADE, 0.8) }),
      },
    })
  end
  E.b01t_volley = function(_)
    return L.system({
      name = "NS_gen_b01t_volley",
      comment = "B01 三段 volley (redesign 2026-11-13 / 2026-12-20, zero flipbooks): three muzzle stars stacked at the barrel with procedural gunpowder residue; the tracer is b01t_shot.",
      props = { "Color Tint = (1.0, 0.25, 0.1, 1.0)" },
      dur = 1.0,
      bounds = "box(-100.0, -250.0, -20.0, 450.0, 250.0, 300.0)",
      emitters = {
        star("NE_StarA", "Muzzle star 1 of 3, at the muzzle (r10e: 90-130 cm lit his hand and chest; the gun's tip is MUZZLE_X ahead).", MUZZLE_X, 95, 80, 0.07, 0, FIRE, 1.0),
        star("NE_StarB", "Muzzle star 2, a beat later.", MUZZLE_X + 15, 95, 70, 0.07, 0.04, { 1.6, 0.15, 0.05 }, 1 / 0.6),
        star("NE_StarC", "Muzzle star 3.", MUZZLE_X + 30, 95, 60, 0.07, 0.08, { 1.6, 0.15, 0.05 }, 1 / 0.6),
        residue("", 0, MUZZLE_X, 95),
      },
    })
  end

end
