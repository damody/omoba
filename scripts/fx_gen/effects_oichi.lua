-- C17 阿市, redesigned 2026-11-13 (docs/character_pipeline/vfx-design/oichi.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: a prayer made light — soft, clear and beautiful; it heals
-- and blesses more than it strikes, and when it strikes it dazzles rather than burns. Pale sakura light is the body
-- of every effect (highlights to white), white-gold for the blessing, the aurora's teal only in her ultimate.
-- Signature: the chain of light beads (a string of small glows) and falling light petals (gen_shape_shard, small,
-- tumbling). Every shape is procedural (M_OmFxShape). No ring but an area's edge.
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres.
local F = require("fx_gen.forms")

local function radius(units) return units * 100 / 78 end

local SAKURA = { 4.0, 1.9, 2.7 } -- pale sakura light
local WHITE = { 4.0, 3.7, 3.6 } -- the white of the light
local GOLD = { 4.0, 3.1, 1.6 } -- the blessing's white-gold
local TEAL = { 1.4, 3.8, 3.0 } -- the aurora
local PLUM = { 0.08, 0.03, 0.06 } -- the rare dark

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

return function(E)
  local L = require("fx_gen.lib")

  -- 7.6 精緻度 re-review (2026-11-17, design doc "自評"): her peaks drawn as rays, not untextured white. A small white
  -- core 2 frames (20 % of the rays) inside rays in her colour (F.flare), up in a frame, gone in 3.
  local function peak(sfx, at, z, size, col, k)
    return table.concat({
      F.shape({ name = "NE_Core" .. sfx, comment = ("White core %d cm, 2 frames (7.6: 20 %% of the rays)."):format(math.floor(size * 0.2)), material = "gen_shape_glow", at = at, z = z, camera = 50,
        life = 0.066, from = size * 0.2, to = size * 0.24, color = rgb(WHITE, F.FADE, 1.0) }),
      F.flare({ name = "NE_Rays" .. sfx, comment = ("Rays %d cm in her light, up in a frame, gone in 3."):format(size), at = at, z = z, camera = 60, size = size, color = col, k = k or 0.7 }),
    })
  end
  -- Petals that land and lie on the floor, then fade (7.6 residue on the ground). o: name, count, at, r, life, size, dur.
  local function settled(o)
    return L.emitter({ name = o.name, comment = ("%d sakura petals %d cm lying on the floor over %d cm, settling in, then fading, %s s."):format(o.count, o.size, math.floor(o.r), o.life),
      material = "gen_oichi_sakura", life = o.life, count = o.count, at = o.at, dur = o.dur or 2.4, face = "ground", sort = -1,
      spawn = { ("Position Particles.Position = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.0) * sqrt(frac(Particles.MaterialRandom * 7.7)) * %s + float3(0.0, 0.0, 5.0) };"):format(L.num(o.r)),
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * (0.7 + 0.6 * frac(Particles.MaterialRandom * 9.1)) * %s };"):format(L.num(o.size), L.S),
        L.color(rgb(SAKURA, "saturate(Particles.Age / 0.2) * saturate((1.0 - Particles.NormalizedAge) * 3.0)", 0.4)) } })
  end

  -- Light petals: small sakura tumbling as they drift down (r8, acceptance-oichi-r7: shards read as broken glass; the
  -- sakura sprite keeps its own pink, the HDR colours are scaled to 0.4 on it). o: name, comment, rate/count, at, loop, dur, z, r (disc
  -- radius they start over), fall, life, size, col, k, alpha.
  local function petals(o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_oichi_sakura", life = o.life or { 0.9, 1.3 }, rate = o.rate, count = o.count, at = o.at,
      dur = o.dur or 1.6, loop = o.loop, camera = 30,
      spawn = { L.pos(0, 0, o.z or 200),
        ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(o.r or 60)),
        ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(-(o.fall or 90))),
        o.burst and not o.flat and ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(o.burst[1]), L.num(o.burst[2])) or nil,
        -- r3: flat, out along the floor only (no upward part).
        o.flat and ("Vector Particles.Velocity = hlsl { Particles.Velocity + float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.0) * lerp(%s, %s, frac(Particles.MaterialRandom * 5.3)) * User.Scale };"):format(L.num(o.burst[1]), L.num(o.burst[2])) or nil },
      update = { "Drag(UseLinearDrag = true, Drag = 1.5, IgnoreMass = true);", F.SOLVE,
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 300.0 * (Particles.MaterialRandom - 0.5) };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * (0.7 + 0.6 * frac(Particles.MaterialRandom * 9.1)) * %s };"):format(L.num(o.size or 22), L.S),
        L.color(rgb(o.col or SAKURA, (o.alpha or "1.0") .. " * " .. F.PULSE, (o.k or 1.0) * 0.4)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_chain` (光鍊: the tether from her to its target, 3 s; the runtime replays the cue every 0.5 s with User.To
  -- at the far end). r3 (review 2026-11-15: the shared runtime_tether arc played): the front end plays
  -- runtime_tether_<hero content id> first, the registry row runtime_tether_oichi is this system. Strength 2: a string of light beads from her to it, a fine bright line through them and a light
  -- petal falling off now and then; each pulse 0.6 s, so the pulses overlap into a steady chain.
  E.c17w_chain = function(_)
    -- r6 (2026-11-16 user review: "the chain of light is poor"; method 3: a linking skill follows its target every
    -- frame): a real chain. A fine bright core from her hand to it, 16 interlocking links of light along it (each link
    -- lying flat, the next standing, like a chain), light running along it from her to the target, a petal falling off
    -- now and then. Every position is worked out each frame from where the system is and User.To, which the front end
    -- moves with both units (AOmUnitActor::FollowLinkFx), so the chain stays on them while they move. Each play is
    -- 0.6 s, replayed every 0.5 s: the plays overlap, so every layer is full from 0.05 s to 0.5 s (no breathing seam).
    -- r8 (acceptance-oichi-r7: the near end sat on her face for the whole 3 s): it starts 45 cm in front of her toward
    -- the target at 90 cm, at her reaching hand, not in her head.
    -- r11b (acceptance-oichi-r11 中 1: the chain grew from the target back to her): the front end plays the runtime fact
    -- at the target and sets User.To to her (AOmUnitActor: At is the target, To the origin), so she is User.To and the
    -- target is the system's owner. Every earlier round had the two ends swapped (r9's "near end on her face" was the
    -- far end's 95 cm on her).
    local fwd = "float3(normalize((Engine.Owner.Position - User.To).xy + float2(0.0001, 0.0)), 0.0)"
    -- r9 (acceptance-oichi-r8 中 1: at 90 cm up and 45 ahead the top-down camera still put the first link and its glow on
    -- her face): 65 cm up (her hand held out), 60 cm ahead.
    local from = ("(User.To + (float3(0.0, 0.0, 65.0) + %s * 60.0) * User.Scale)"):format(fwd)
    local to = "(Engine.Owner.Position + float3(0.0, 0.0, 95.0) * User.Scale)"
    local dir = ("normalize(%s - %s + float3(0.0001, 0.0, 0.0))"):format(to, from)
    local at = ("Position Particles.Position = hlsl { Engine.Owner.Position + (lerp(%s, %s, %%s) - Engine.Owner.Position) };"):format(from, to)
    -- r11 (acceptance-oichi-r10 中 2: at the cast the whole chain was already out to the target while her hand was still at
    -- her face, its first link and glow on her face): each play draws the chain out from her hand to the target over
    -- 0.25 s (R), so the first one reaches the target as her arm does; a play lives 0.85 s against the 0.5 s replay, so
    -- a new play grows under one still full and the replays never show a seam. The first links fade in off her hand.
    local hold = "(saturate(Particles.Age / 0.05) * saturate((0.85 - Particles.Age) / 0.1))"
    local R = "saturate(Particles.Age / 0.25)"
    local link = "(float(Particles.UniqueID) + 0.5) / 16.0"
    local side = ("normalize(cross(%s, float3(0.0, 0.0, 1.0)) + float3(0.0, 0.0001, 0.0))"):format(dir)
    return L.system({
      name = "NS_gen_c17w_chain",
      comment = "C17 光鍊 (redesign 2026-11-13; r6 2026-11-16: a real chain following both ends): a bright core line, 16 interlocking links of light, light running along it, petals; one 0.85 s play (drawn out from her hand over 0.25 s) replayed every 0.5 s.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)", "Position To = (400.0, 0.0, 0.0)" },
      loop = "Once", dur = 0.95,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        L.emitter({ name = "NE_Core", comment = "The fine bright core 6 cm wide from her hand to the target.", material = "gen_shape_streak", life = 0.85, count = 1, dur = 0.95, world = true, face = "axis", camera = 18,
          update = { at:format("0.5 * " .. R), ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(dir), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            ("Vector2 Particles.SpriteSize = hlsl { float2(6.0 * User.Scale, max(length(%s - %s) * %s, 1.0)) };"):format(to, from, R), L.color(rgb(WHITE, "0.9 * " .. hold)) } }),
        L.emitter({ name = "NE_Glow", comment = "A soft sakura band 30 cm wide round the core.", material = "gen_shape_streak", life = 0.85, count = 1, dur = 0.95, world = true, face = "axis", camera = 16,
          update = { at:format("0.5 * " .. R), ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(dir), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            ("Vector2 Particles.SpriteSize = hlsl { float2(30.0 * User.Scale, max(length(%s - %s) * %s, 1.0)) };"):format(to, from, R), L.color(rgb(SAKURA, "0.45 * " .. hold, 0.8)) } }),
        L.emitter({ name = "NE_Links", comment = "16 links of light 34 x 20 cm along it, every other one lying flat, the rest standing: a chain.", material = "gen_shape_link", life = 0.85, count = 16, dur = 0.95, world = true, face = "axis", camera = 20,
          update = { at:format(link), ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(dir),
            ("Vector Particles.SpriteFacing = hlsl { lerp(float3(0.0, 0.0, 1.0), %s, fmod(float(Particles.UniqueID), 2.0)) };"):format(side),
            "Vector2 Particles.SpriteSize = hlsl { float2(20.0, 34.0) * User.Scale };",
            L.color(rgb(SAKURA, ("%s * step(%s, %s) * saturate(%s * 5.0)"):format(hold, link, R, link), 0.9)) } }), -- r7: at 1.4 the links washed white
        L.emitter({ name = "NE_Run", comment = "4 bright motes 16 cm running along it from her to the target, 0.5 s a run, fading in off her hand (r9: 26 cm at 1.2 glowed on her face at the start).", material = "gen_shape_glow", life = 0.85, count = 4, dur = 0.95, world = true, camera = 24,
          update = { at:format(R .. " * frac(Particles.Age * 2.0 + float(Particles.UniqueID) * 0.25)"), "Vector2 Particles.SpriteSize = hlsl { float2(16.0, 16.0) * User.Scale };",
            L.color(rgb(WHITE, hold .. " * saturate(frac(Particles.Age * 2.0 + float(Particles.UniqueID) * 0.25) / 0.15)", 1.0)) } }),
        L.emitter({ name = "NE_Hold", comment = "A sakura glow 70 cm where it holds the target.", material = "gen_shape_glow", life = 0.85, count = 1, dur = 0.95, world = true, camera = 20,
          update = { at:format("1.0"), "Vector2 Particles.SpriteSize = hlsl { float2(70.0, 70.0) * User.Scale };", L.color(rgb(SAKURA, "0.6 * " .. hold .. " * saturate((" .. R .. " - 0.9) * 10.0)")) } }),
        L.emitter({ name = "NE_Petals", comment = "3 sakura falling off the chain each play.", material = "gen_oichi_sakura", life = { 0.6, 0.8 }, count = 3, dur = 0.95, world = true, camera = 25,
          spawn = { at:format("Particles.MaterialRandom"), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, -90.0));" },
          update = { "Drag(UseLinearDrag = true, Drag = 1.5, IgnoreMass = true);", F.SOLVE,
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 200.0 };",
            "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 22.0 * User.Scale };", L.color(rgb(SAKURA, F.PULSE, 0.4)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_break` (光鍊 breaking on a foe: the distance damage and the root). r3: the generator folded the tether into the
  -- host's native one and dropped the package's on_expire cue; now the tether payload carries it (tether::LOOK_KEY) and
  -- the host plays it on the target at settlement. Strength 3: the chain snaps — a white
  -- flash, a four-point glint, the beads scattering out and falling as petals; 0.5 s.
  E.c17w_break = function(_)
    return L.system({
      name = "NS_gen_c17w_break",
      comment = "C17 光鍊 snapping on a foe (redesign 2026-11-13): white flash, four-point glint, beads scattering into petals; 0.5 s.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      dur = 1.0,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 300.0)",
      emitters = {
        -- r12 (7.6 re-review): the untextured flash became the peak in sakura rays; a short sakura light.
        peak("", 0, 110, 200, SAKURA, 0.7),
        F.light({ name = "NE_Light", comment = "Sakura light 350 cm, 0.15 s.", z = 80, radius = 350, life = 0.15, color = { 1.0, 0.55, 0.75 }, k = 2.0 }),
        F.fling({ name = "NE_Beads", comment = "16 chain beads scattering out bright, then fading (r4: in place of a four-point glint).", material = "gen_shape_glow", tumble = 0, keep = true, count = 16, z = 110, radius = 10, speed = { 220, 420 },
          drag = 3.0, life = { 0.3, 0.5 }, size = { 24, 24 }, color = rgb(SAKURA, F.FADE, 1.5) }),
        petals({ name = "NE_Petals", comment = "8 petals blown out, drifting down.", count = 8, z = 110, r = 20, burst = { 120, 260 }, fall = 60, life = { 0.5, 0.8 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_root_glow` (光鍊: a foe rooted, 0.3-5.4 s). Strength 2: held in light — four bars of light standing round
  -- its feet leaning in like a cage, breathing; plum pressed under it. Loops until the root ends.
  E.c17w_light_bind = function(_)
    local slot = "(fmod(float(Particles.UniqueID), 4.0) * 90.0 + 45.0)"
    return L.system({
      name = "NS_gen_c17w_light_bind",
      comment = "C17 光鍊 root (redesign 2026-11-13): four bars of light leaning in round the feet like a cage, breathing; plum under it; loops.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        F.dark({ name = "NE_Shade", comment = "Plum 160 cm under it.", from = 160, to = 160, life = 1.0, rate = 2, loop = "Infinite", alpha = 0.35, rgb = PLUM, curve = "0.8 + 0.2 * " .. F.PULSE }),
        L.emitter({ name = "NE_Bars", comment = "4 bars of light 22 x 150 cm standing round the feet, leaning in, held.", material = "gen_shape_beam", life = 1.0, rate = 5, loop = "Infinite",
          dur = 1.0, camera = 15,
          spawn = { ("Position Particles.Position = hlsl { float3(cos(radians(%s)) * 55.0, sin(radians(%s)) * 55.0, 70.0) * User.Scale };"):format(slot, slot),
            ("float Particles.SpriteRotation = hlsl { (fmod(float(Particles.UniqueID), 2.0) - 0.5) * 30.0 };") },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(22.0, 150.0) * %s };"):format(L.S),
            L.color(rgb(SAKURA, "0.75 * saturate(6.0 * Particles.NormalizedAge) * saturate(6.0 * (1.0 - Particles.NormalizedAge))")) } }),
        F.fling({ name = "NE_Motes", comment = "4 light motes a second drifting up off it.", material = "gen_shape_glow", rate = 4, loop = "Infinite", z = 40, radius = 50, speed = { 5, 15 }, up = 80,
          drag = 1.0, tumble = 0, keep = false, life = { 0.5, 0.8 }, size = { 14, 14 }, color = rgb(WHITE, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_guard_glow` (光鍊 on an ally: less damage taken, 3 s). Strength 2: a soft sakura shell breathing round it
  -- and a petal falling now and then. Loops until the guard ends.
  E.c17w_guard = function(_)
    return L.system({
      name = "NS_gen_c17w_guard",
      comment = "C17 光鍊 guard on an ally (redesign 2026-11-13): soft sakura shell breathing round it, petals falling; loops.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Shell", comment = "Sakura shell 230 cm round it, breathing.", material = "gen_shape_shell", z = 100, camera = 20, life = 1.0, rate = 2, loop = "Infinite",
          from = 225, to = 235, rot = "random", color = rgb(SAKURA, "0.55 * saturate(5.0 * Particles.NormalizedAge) * saturate(5.0 * (1.0 - Particles.NormalizedAge))") }),
        petals({ name = "NE_Petals", comment = "2 petals a second falling round it.", rate = 2, loop = "Infinite", dur = 1.0, z = 220, r = 80, fall = 90, life = { 1.2, 1.6 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17e_cast` (祈勝: the moment the blessing lands on an ally anywhere on the map). Strength 3: light comes down on
  -- it — a thin white-gold beam from above 0.35 s, a flash at the chest and petals bursting out.
  E.c17e_bless_cast = function(_)
    return L.system({
      name = "NS_gen_c17e_bless_cast",
      comment = "C17 祈勝 landing (redesign 2026-11-13): thin white-gold beam from above, chest flash, petals bursting out; 0.9 s.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      dur = 1.4,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 900.0)",
      emitters = {
        F.shape({ name = "NE_Beam", comment = "White-gold beam 70 x 800 cm from above, 0.35 s.", material = "gen_shape_beam", z = 400, camera = 15, life = 0.35, from = 1.0, to = 1.0,
          w = 70, h = 800, color = rgb(GOLD, F.HOLD) }),
        -- r12 (7.6 re-review): the untextured chest flash became the peak in white-gold rays; a gold light.
        peak("", 0.02, 110, 210, GOLD, 0.6),
        F.light({ name = "NE_Light", comment = "White-gold light 450 cm, 0.2 s.", z = 90, radius = 450, life = 0.2, color = { 1.0, 0.8, 0.45 }, k = 2.5 }),
        F.shape({ name = "NE_Floor", comment = "Soft gold light on the floor 220 cm, 0.6 s.", material = "gen_shape_glow", face = "ground", z = 4, life = 0.6, from = 200, to = 240,
          color = rgb(GOLD, "0.5 * " .. F.FADE) }),
        petals({ name = "NE_Petals", comment = "12 petals bursting out.", count = 12, z = 120, r = 20, burst = { 150, 300 }, fall = 60, life = { 0.6, 0.9 }, col = SAKURA }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17e_blessing_glow` (祈勝 on the ally, 16 s: armour, damage, regeneration). Strength 1, 16 s on it: a faint
  -- white-gold glow at the chest breathing and one petal falling now and then.
  E.c17e_blessing = function(_)
    return L.system({
      name = "NS_gen_c17e_blessing",
      comment = "C17 祈勝 on the ally (redesign 2026-11-13): faint white-gold glow at the chest breathing, a petal now and then; loops, quiet.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 300.0)",
      emitters = {
        -- 2026-11-16 user review (item 11): the oda crest floating over the head while the buff lasts.
        F.kamon({ clan = "oda", color = { 1.0, 0.8, 0.35 } }),
        F.shape({ name = "NE_Glow", comment = "Gold glow 70 cm at the chest, breathing, 2 s each (r3: 120 cm read as a grey-white blur over the body).", material = "gen_shape_glow", z = 110, camera = 45, life = 2.0, rate = 0.8,
          loop = "Infinite", from = 64, to = 76, color = rgb({ 4.0, 2.6, 0.7 }, "0.6 * " .. F.PULSE) }),
        L.emitter({ name = "NE_Orbit", comment = "4 gold motes 16 cm circling the body at 60 cm, chest high (r3).", material = "gen_shape_glow", life = 1.0, rate = 4, loop = "Infinite", dur = 1.0, camera = 45,
          spawn = { L.pos(0, 0, 110) },
          update = { "Position Particles.Position = hlsl { float3(cos(Particles.Age * 4.0 + float(Particles.UniqueID) * 1.5708) * 60.0, sin(Particles.Age * 4.0 + float(Particles.UniqueID) * 1.5708) * 60.0, 110.0) * User.Scale };",
            "Vector2 Particles.SpriteSize = hlsl { float2(16.0, 16.0) * User.Scale };", L.color(rgb({ 4.0, 2.6, 0.7 }, "0.9 * " .. F.PULSE)) } }),
        petals({ name = "NE_Petals", comment = "1.5 sakura-gold petals a second falling round it from shoulder height, 40 cm (r3: barely seen; r5: from 220 they crossed the health bar).", rate = 1.5, loop = "Infinite", dur = 1.0, z = 150, r = 70, fall = 80, life = { 1.2, 1.6 }, col = { 4.0, 2.4, 1.6 }, k = 1.3, size = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17r_flash` (眩光: a blinding flash at a point, radius 200). Strength 3: it dazzles — a big white flash, a
  -- four-point star, rays of light out, the light running to the real 200 edge (an area: the edge may be drawn),
  -- petals blown out; 0.6 s. No fire, no dark crater.
  E.c17r_flash = function(_)
    local edge = radius(200) * 2
    return L.system({
      name = "NS_gen_c17r_flash",
      comment = "C17 眩光 (redesign 2026-11-13): white flash, four-point star, rays, light to the 200 edge, petals blown out; 0.6 s.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -20.0, %s, %s, 500.0)"):format(-edge / 2 - 150, -edge / 2 - 150, edge / 2 + 150, edge / 2 + 150),
      emitters = {
        F.debug_range(200),
        -- r12 (7.6 re-review): the 280 cm untextured flash and 130 cm white core became the peak, a 50 cm core 2 frames
        -- inside sakura rays 250 cm; a sakura light; petals landing on the floor.
        peak("Peak", 0, 110, 250, SAKURA, 0.7),
        F.light({ name = "NE_Glare", comment = "Sakura light 600 cm, 0.2 s.", z = 80, radius = 600, life = 0.2, color = { 1.0, 0.55, 0.75 }, k = 3.0 }),
        settled({ name = "NE_Settled", count = 10, at = 0.35, r = edge * 0.4, life = 1.0, size = 22, dur = 1.6 }),
        -- r5 (review 2026-11-15: with the star gone the rays read as white needles up through the health bar): no rays.
        F.shape({ name = "NE_Light", comment = "Sakura light on the floor of the area, 0.4 s, peaking after the flash (r3).", material = "gen_shape_glow", face = "ground", z = 3, at = 0.08, life = 0.4, from = edge * 0.8,
          to = edge, color = rgb(SAKURA, "0.45 * " .. F.PULSE) }),
        F.shape({ name = "NE_Edge", comment = "Light running to the 200 edge in 0.25 s.", material = "gen_shape_ring", face = "ground", z = 5, life = 0.3, from = 100, to = edge,
          ease = "out", rot = "random", color = rgb(SAKURA, F.FADE, 0.9) }),
        F.shape({ name = "NE_Hold", comment = "Edge at the real 200, held 0.35 s (r4: the running ring faded at 87 % of it).", material = "gen_shape_ring", face = "ground", z = 6, at = 0.2, life = 0.35,
          from = edge * 0.97, to = edge, rot = "random", color = rgb(SAKURA, "0.7 * " .. F.HOLD, 0.9) }),
        petals({ name = "NE_Petals", comment = "16 petals blown out low and falling (r3: they flew up into the health bars).", count = 16, z = 50, r = 20, burst = { 250, 480 }, flat = true, fall = 60, life = { 0.6, 0.9 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17t_aurora` (極光: at the point after her 1 s cast, radius 800; hurts foes, heals allies a share of their life).
  -- Strength 5, her signature: curtains of aurora rising all round the real 800 edge — tall teal and sakura beams,
  -- swaying, held 1.4 s; the floor softly lit; the light running out to the edge and the edge held; a white flash at
  -- the centre; light motes rising and petals drifting down over the whole area. 1.8 s.
  E.c17t_aurora = function(_)
    -- r6 (2026-11-16 user review: "the aurora is poor"; r5 was a thick white ring running out and pale bars washing the
    -- screen): a real aurora. Her own aurora curtain (gen_oichi_aurora, Grok, mint-teal lower edge, lavender and sakura
    -- rays above) stands as a crown of 18 walls round the real 800 edge, each upright and along the circle (so from the
    -- camera above the near walls lie low along the edge instead of over the area), rising from the floor in 0.35 s,
    -- swaying and shimmering for 1.6 s; light rain falling over the area (the heal and the hurt), the floor faintly lit,
    -- a thin teal edge at the real 800; a soft flash at the centre and petals drifting.
    local r = radius(800)
    local edge = r * 2
    local n = 18
    local a = ("(float(Particles.UniqueID) * %s + 0.3 * sin(Particles.Age * 1.7 + float(Particles.UniqueID)))"):format(L.num(2 * math.pi / n))
    -- r8 (acceptance-oichi-r7: rising side-on the walls read as planks across the screen, the near ones as pink smears
    -- over the captions): the crown is low (260 cm) and faint, it shows only once it has half risen, and the sky
    -- curtains carry the aurora.
    local wall_w, wall_h = 2 * math.pi * r * 0.95 / n * 1.25, 260
    local rise = "saturate(Particles.Age / 0.35)"
    local shimmer = "(0.8 + 0.2 * sin(Particles.Age * 6.0 + float(Particles.UniqueID) * 2.3))"
    local a7 = "(float(Particles.UniqueID) * 0.8976 + 0.25 * sin(Particles.Age * 1.5 + float(Particles.UniqueID)))"
    return L.system({
      name = "NS_gen_c17t_aurora",
      comment = "C17 極光 (redesign 2026-11-13; r6 2026-11-16: her own aurora): a crown of 18 aurora walls rising round the real 800 edge, swaying and shimmering 1.6 s; light rain over the area; faint floor light; thin teal edge; soft centre flash; petals.",
      props = { "Color Tint = (0.6, 1.0, 0.85, 1.0)" },
      dur = 2.8,
      bounds = ("box(%s, %s, -20.0, %s, %s, 900.0)"):format(-r - 300, -r - 300, r + 300, r + 300),
      emitters = {
        F.debug_range(800, 2.0),
        F.shape({ name = "NE_Floor", comment = "Faint teal light over the floor, 1.6 s.", material = "gen_shape_glow", face = "ground", z = 3, life = 1.6, from = edge * 0.9, to = edge,
          color = rgb(TEAL, "0.22 * " .. F.PULSE) }),
        -- r12 (7.6 re-review): the untextured centre flash became the peak, a core inside sakura-teal rays; a teal light
        -- low over the area; petals that land and lie on the floor; a thin teal mist lying on the floor (alice_smoke_a).
        peak("", 0, 150, 380, { 2.6, 3.4, 3.4 }, 1.2), -- r12b: 0.7 was lost on the bright floor
        F.light({ name = "NE_Light", comment = "Aurora-teal light 1200 cm low over the area, 0.3 s.", z = 80, radius = 1200, life = 0.3, color = { 0.45, 1.0, 0.85 }, k = 8.0 }), -- r12b: 4 did not show on the foe
        settled({ name = "NE_Settled", count = 40, at = 0.5, r = r * 0.6, life = 2.0, size = 32, dur = 2.8 }), -- r12b: 24 of 26 cm for 1.4 s were few
        L.emitter({ name = "NE_MistFlat", comment = "20 puffs of teal mist 120 -> 180 cm lying on the floor over the area, alpha 0.6, 1.2-1.6 s (2026-12-20: single-frame 512x512 procedural mist, zero flipbooks).", material = "gen_proc_wind_mist", life = { 1.2, 1.6 }, count = 20, at = 0.3,
          dur = 2.4, face = "ground", sort = -2,
          spawn = { ("Position Particles.Position = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.0) * sqrt(frac(Particles.MaterialRandom * 7.7)) * %s + float3(0.0, 0.0, 18.0) };"):format(L.num(r * 0.7)),
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 20.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 180.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.55, 1.0, 0.88, 0.6 * " .. F.PULSE .. ")") } }), -- r12b: 0.35 pale never read on the floor
        F.shape({ name = "NE_Edge", comment = "A thin teal edge at the real 800, held 1.6 s (r7: gen_shape_ring was 140 cm thick at 800).", material = "gen_shape_ring_fine", face = "ground", z = 6, life = 1.6, at = 0.1, from = edge * 0.985, to = edge,
          rot = "random", color = rgb(TEAL, "0.55 * saturate(Particles.Age / 0.2) * saturate(5.0 * (1.0 - Particles.NormalizedAge))", 0.8) }),
        L.emitter({ name = "NE_Aurora", comment = ("%d low faint aurora walls %d x %d cm upright along the 800 edge, rising in 0.35 s and showing from half risen, swaying and shimmering, 1.6 s."):format(n, math.floor(wall_w), wall_h),
          material = "gen_oichi_aurora", life = 1.6, count = n, at = 0.05, dur = 2.2, face = "axis", sort = -1,
          update = { ("Position Particles.Position = hlsl { float3(cos(%s) * %s, sin(%s) * %s, %s * %s) * User.Scale };"):format(a, L.num(r * 0.95), a, L.num(r * 0.95), L.num(wall_h * 0.5), rise),
            "Vector Particles.SpriteAlignment = (0.0, 0.0, 1.0);",
            ("Vector Particles.SpriteFacing = hlsl { float3(cos(%s), sin(%s), 0.0) };"):format(a, a),
            ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s * %s) * User.Scale };"):format(L.num(wall_w), L.num(wall_h), rise),
            L.color(("float4(1.4, 1.4, 1.4, 0.5 * %s * saturate((Particles.Age - 0.15) / 0.25) * saturate(4.0 * (1.0 - Particles.NormalizedAge)))"):format(shimmer)) } }),
        -- r7 (r6 recording: the 800 edge is wider than the camera sees, the crown stood off screen): the aurora in the sky
        -- too, 7 curtains hanging over the middle of the area from 380 cm up, along a circle of 0.3 of the radius,
        -- rising and swaying, so the camera sees an aurora over the fight.
        L.emitter({ name = "NE_Sky", comment = "7 aurora curtains 520 x 480 cm hanging from 380 cm over the middle, rising in 0.4 s, swaying, 1.6 s.", material = "gen_oichi_aurora", life = 1.6, count = 7, at = 0.1,
          dur = 2.2, face = "axis", sort = -1,
          update = { ("Position Particles.Position = hlsl { float3(cos(%s) * %s, sin(%s) * %s, 380.0 + 240.0 * saturate(Particles.Age / 0.4)) * User.Scale };"):format(a7, L.num(r * 0.3), a7, L.num(r * 0.3)),
            "Vector Particles.SpriteAlignment = (0.0, 0.0, 1.0);", ("Vector Particles.SpriteFacing = hlsl { float3(cos(%s), sin(%s), 0.0) };"):format(a7, a7),
            "Vector2 Particles.SpriteSize = hlsl { float2(520.0, 480.0 * saturate(Particles.Age / 0.4)) * User.Scale };",
            L.color(("float4(1.3, 1.3, 1.3, 0.75 * %s * saturate((Particles.Age - 0.1) / 0.3) * saturate(4.0 * (1.0 - Particles.NormalizedAge)))"):format(shimmer)) } }),
        L.emitter({ name = "NE_Rain", comment = "70 drops of light falling over the area from 650 cm, teal or sakura.", material = "gen_shape_streak", life = { 0.45, 0.6 }, rate = 55, dur = 1.3, at = 0.2, face = "velocity", camera = 15,
          spawn = { ("Position Particles.Position = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.0) * sqrt(frac(Particles.MaterialRandom * 7.7)) * %s * User.Scale + float3(0.0, 0.0, 650.0) * User.Scale };"):format(L.num(r * 0.85)),
            "Vector Particles.Velocity = hlsl { float3(0.0, 0.0, -1300.0) * User.Scale };" },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(6.0, 90.0) * %s };"):format(L.S),
            L.color(("float4(lerp(%s, %s, step(0.5, frac(Particles.MaterialRandom * 3.1))), lerp(%s, %s, step(0.5, frac(Particles.MaterialRandom * 3.1))), lerp(%s, %s, step(0.5, frac(Particles.MaterialRandom * 3.1))), 0.9)")
              :format(TEAL[1] * 0.6, SAKURA[1] * 0.6, TEAL[2] * 0.6, SAKURA[2] * 0.6, TEAL[3] * 0.6, SAKURA[3] * 0.6)) } }),
        petals({ name = "NE_Petals", comment = "20 petals drifting down over the area.", count = 20, at = 0.3, z = 420, r = r * 0.8, fall = 220, life = { 1.4, 1.9 }, dur = 2.4 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17d_heal` (至誠, passive: each ally within 800 healed when she uses an ability or item). Strength 1, many at
  -- once: a soft sakura glow at the chest and three light motes rising; 0.6 s.
  E.c17d_devotion = function(_)
    return L.system({
      name = "NS_gen_c17d_devotion",
      comment = "C17 至誠 heal on each ally (redesign 2026-11-13): soft sakura glow at the chest, 3 motes rising; 0.6 s, lean.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)" },
      dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Soft sakura glow 65 cm below the chest, at most 35 % (r4: 130 cm blurred heads at every cast).", material = "gen_shape_glow", z = 80, camera = 30, life = 0.4, from = 55, to = 75,
          color = rgb(SAKURA, "0.35 * " .. F.PULSE) }),
        F.fling({ name = "NE_Motes", comment = "3 light motes rising.", material = "gen_shape_glow", count = 3, z = 60, shape = "ring", radius = 40, speed = { 5, 15 }, up = 200,
          drag = 1.0, life = { 0.5, 0.7 }, size = { 18, 18 }, color = rgb(WHITE, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17t_charge` / `c17t_pray` (極光's 1 s cast, r3; review 2026-11-15: she stood still and the point showed nothing).
  -- At the point: teal light drawing in from the 800 edge, the floor slowly lit; on her: a sakura prayer light gathering
  -- at her hands, motes rising. Both 1.0 s, ending as the aurora rises. Strength 3 (the wind-up of her strength 5).
  E.c17t_charge = function(_)
    local r = radius(800)
    return L.system({
      name = "NS_gen_c17t_charge",
      comment = "C17 極光 cast at the point (2026-11-15, r3): teal motes drawing in from the 800 edge, the floor slowly lit teal; 1.0 s.",
      props = { "Color Tint = (0.6, 1.0, 0.85, 1.0)" },
      dur = 1.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 400.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        F.shape({ name = "NE_Floor", comment = "Teal floor light growing over the area, 1.0 s.", material = "gen_shape_glow", face = "ground", z = 3, life = 1.0, from = r * 1.2, to = r * 1.6,
          color = rgb(TEAL, "0.25 * Particles.NormalizedAge") }),
        L.emitter({ name = "NE_Draw", comment = "40 teal motes drawn in from the edge to the centre over 0.9 s.", material = "gen_shape_glow", life = 0.9, count = 40, dur = 1.4, camera = 20,
          spawn = { ("Position Particles.Position = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.0) * %s * User.Scale + float3(0.0, 0.0, 40.0) * User.Scale };"):format(L.num(r)) },
          update = { ("Position Particles.Position = hlsl { float3(cos(Particles.MaterialRandom * 6.2832), sin(Particles.MaterialRandom * 6.2832), 0.0) * %s * (1.0 - Particles.NormalizedAge * Particles.NormalizedAge) * User.Scale + float3(0.0, 0.0, 40.0 + 80.0 * Particles.NormalizedAge) * User.Scale };"):format(L.num(r)),
            "Vector2 Particles.SpriteSize = hlsl { float2(22.0, 22.0) * User.Scale };", L.color(rgb(TEAL, "0.9 * saturate(Particles.Age / 0.15)")) } }),
        F.shape({ name = "NE_Core", comment = "A teal light gathering 60 -> 160 cm at the centre.", material = "gen_shape_glow", z = 100, camera = 30, life = 1.0, from = 60, to = 160,
          color = rgb(TEAL, "0.5 * Particles.NormalizedAge") }),
      },
    })
  end
  E.c17t_pray = function(_)
    return L.system({
      name = "NS_gen_c17t_pray",
      comment = "C17 極光 cast on her (2026-11-15, r3): sakura light gathering at her hands 30 -> 90 cm, 8 motes rising round her; 1.0 s.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)" },
      dur = 1.4,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Hands", comment = "Sakura light at her hands, 30 -> 90 cm over 1.0 s.", material = "gen_shape_glow", x = 25, z = 120, camera = 40, life = 1.0, from = 30, to = 90,
          color = rgb(SAKURA, "0.8 * Particles.NormalizedAge") }),
        F.fling({ name = "NE_Rise", comment = "8 small light motes rising round her.", material = "gen_shape_glow", count = 8, z = 20, shape = "ring", radius = 60, speed = { 5, 15 }, up = 160,
          drag = 0.8, tumble = 0, keep = false, life = { 0.8, 1.0 }, size = { 14, 14 }, color = rgb(WHITE, F.PULSE) }),
      },
    })
  end

  -- `c17t_hint` (極光's range warning for every team during the 1 s cast, r5; review 2026-11-15: the shared spell_hint
  -- drew a low-resolution fire-orange ring, and orange is forbidden on her card). A thin teal ring at the real 800,
  -- fading in, held to the aurora (1.2 s), at 35 %. An area: its edge is drawn.
  E.c17t_hint = function(_)
    local edge = radius(800) * 2
    return L.system({
      name = "NS_gen_c17t_hint",
      comment = "C17 極光 range warning (2026-11-15, r5): a thin teal ring at the real 800, fading in, held 1.2 s, 35 %.",
      props = { "Color Tint = (0.6, 1.0, 0.85, 1.0)" },
      dur = 1.6,
      bounds = ("box(%s, %s, -20.0, %s, %s, 200.0)"):format(-edge / 2 - 100, -edge / 2 - 100, edge / 2 + 100, edge / 2 + 100),
      emitters = {
        -- r9 (acceptance-oichi-r8 中 2: gen_shape_ring is ~140 cm thick at 800, an opaque teal band swept the frame as the
        -- aurora opened): the fine ring, as the aurora's own edge.
        F.shape({ name = "NE_Ring", comment = "Thin teal ring at the real 800, 1.2 s.", material = "gen_shape_ring_fine", face = "ground", z = 6, life = 1.2, from = edge * 0.98, to = edge,
          rot = "random", color = rgb(TEAL, "0.35 * saturate(Particles.Age / 0.2) * saturate(8.0 * (1.0 - Particles.NormalizedAge))", 0.8) }),
      },
    })
  end

  -- `c17d_wave` (至誠, r3; review 2026-11-15: her passive never showed — the generator folds the routine into the host's
  -- ally_area_restore and drops the per-unit cue; the package sends this on her when she uses an ability). Strength 1:
  -- a soft sakura light running out from her to the 800 reach (an area: its edge may be drawn), a glow at her chest,
  -- motes rising round her; 0.7 s. Quiet: it plays with every cast.
  E.c17d_wave = function(_)
    -- r6 (2026-11-16 user review: "her passive should have an effect"; r5 was a faint glow at the waist no one saw;
    -- method 3: a passive shows once as it triggers, quiet, strength at most 2). Strength 2: a five-petal sakura of
    -- light blooms flat on the floor under her (90 cm, opening and turning a little, 0.8 s) and 8 petals spiral up
    -- round her; it plays with every cast, so it stays low and small. No 800 ring (r4: it crossed every skill's area).
    local petal = "radians(float(Particles.UniqueID) * 72.0 + Particles.Age * 40.0)"
    local open = "(1.0 - (1.0 - saturate(Particles.Age / 0.25)) * (1.0 - saturate(Particles.Age / 0.25)))"
    return L.system({
      name = "NS_gen_c17d_wave",
      comment = "C17 至誠 on her (2026-11-15, r3; r6 2026-11-16: a sakura blooming under her): five light petals opening flat under her and turning, 8 petals spiralling up; 0.8 s.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)" },
      dur = 1.2,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Bloom", comment = "One flat sakura 50 -> 120 cm opening under her feet and turning, sakura pink, 0.8 s (r8, acceptance-oichi-r7: five shard petals read as broken glass).", material = "gen_oichi_sakura", life = 0.8, count = 1, dur = 1.0, face = "ground", sort = -1,
          spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.Age * 60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(50.0, 120.0, %s) * User.Scale };"):format(F.EASE_OUT),
            L.color("float4(1.0, 0.72, 0.85, 0.95 * saturate(3.0 * (1.0 - Particles.NormalizedAge)))") } }),
        F.shape({ name = "NE_Heart", comment = "A white heart 30 cm in the sakura.", material = "gen_shape_glow", face = "ground", z = 5, life = 0.6, from = 26, to = 34, color = rgb(WHITE, "0.7 * " .. F.PULSE) }),
        L.emitter({ name = "NE_Spiral", comment = "8 small sakura 24 cm spiralling up round her from the bloom (r8: sakura in place of shards).", material = "gen_oichi_sakura", life = { 0.6, 0.8 }, count = 8, dur = 1.0, camera = 25,
          update = { ("Position Particles.Position = hlsl { float3(cos(radians(float(Particles.UniqueID) * 45.0 + Particles.Age * 400.0)), sin(radians(float(Particles.UniqueID) * 45.0 + Particles.Age * 400.0)), 0.0) * lerp(30.0, 60.0, Particles.NormalizedAge) * User.Scale + float3(0.0, 0.0, lerp(10.0, 180.0, Particles.NormalizedAge)) * User.Scale };"),
            "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 300.0 };",
            "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 24.0 * User.Scale };", L.color("float4(1.0, 0.72, 0.85, " .. F.PULSE .. ")") } }),
      },
    })
  end

  -- Her attack (fx_swing_oichi / fx_strike_oichi, fx_family.lua). r3 (review 2026-11-15: nothing flew from her to the
  -- foe, only the shared gold star at the hit). Strength 1: a sakura light bead from her hand to the foe over the
  -- attack's flight, a short tail; the hit: a small sakura-white flash and 3 petals.
  E.c17_shot = function(_)
    return L.system({
      name = "NS_gen_c17_shot",
      comment = "C17 attack (2026-11-15, r3): a sakura light bead 34 cm with a short tail from her hand over the attack's flight; a small glow at her hand.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Bead", comment = "Sakura bead 34 cm, a tail 10 cm wide, from her hand over the attack's whole flight (User.Duration).", x = 50, z = 120, zt = 100, lag = 0.08, w = 10, head = 34, flight = true,
          color = rgb(SAKURA, "0.8"), head_color = rgb(WHITE, "1.0") }),
        F.shape({ name = "NE_Hand", comment = "Sakura glow 60 cm at her hand.", material = "gen_shape_glow", x = 50, z = 120, camera = 30, life = 0.12, from = 60, to = 40, color = rgb(SAKURA, F.FADE) }),
      },
    })
  end
  E.c17_strike = function(_)
    return L.system({
      name = "NS_gen_c17_strike",
      comment = "C17 attack hit (2026-11-15, r3): small sakura-white flash 90 cm at the chest, 3 petals; 0.5 s.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)" },
      dur = 0.8,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 250.0)",
      emitters = {
        -- r12 (7.6 re-review): the untextured flash became a small peak in sakura rays (an attack stays light).
        peak("", 0, 100, 100, SAKURA, 0.6),
        petals({ name = "NE_Petals", comment = "3 petals blown out low.", count = 3, z = 90, r = 10, burst = { 100, 200 }, flat = true, fall = 60, life = { 0.4, 0.6 } }),
      },
    })
  end
end
