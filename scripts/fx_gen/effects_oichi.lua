-- C17 阿市, redesigned 2026-11-13 (docs/plans/2026-11-13-vfx-design-oichi.md; the method:
-- docs/plans/2026-11-13-vfx-design-method.md). Direction: a prayer made light — soft, clear and beautiful; it heals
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

  -- Light petals: small shards tumbling as they drift down. o: name, comment, rate/count, at, loop, dur, z, r (disc
  -- radius they start over), fall, life, size, col, k, alpha.
  local function petals(o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_shard", life = o.life or { 0.9, 1.3 }, rate = o.rate, count = o.count, at = o.at,
      dur = o.dur or 1.6, loop = o.loop, camera = 30,
      spawn = { L.pos(0, 0, o.z or 200),
        ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(o.r or 60)),
        ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(-(o.fall or 90))),
        o.burst and ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));"):format(L.num(o.burst[1]), L.num(o.burst[2])) or nil },
      update = { "Drag(UseLinearDrag = true, Drag = 1.5, IgnoreMass = true);", F.SOLVE,
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * 300.0 * (Particles.MaterialRandom - 0.5) };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(0.6, 1.0) * %s * (0.7 + 0.6 * frac(Particles.MaterialRandom * 9.1)) * %s };"):format(L.num(o.size or 22), L.S),
        L.color(rgb(o.col or SAKURA, (o.alpha or "1.0") .. " * " .. F.PULSE, o.k or 1.0)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_chain` (光鍊: the tether from her to its target, 3 s; the runtime replays the cue every 0.5 s with User.To
  -- at the far end). Strength 2: a string of light beads from her to it, a fine bright line through them and a light
  -- petal falling off now and then; each pulse 0.6 s, so the pulses overlap into a steady chain.
  E.c17w_chain = function(_)
    local along = "Engine.Owner.Position + (User.To - Engine.Owner.Position) * %s + float3(0.0, 0.0, 120.0) * User.Scale"
    local function line(name, comment, o)
      return L.emitter({ name = name, comment = comment, material = o.material, life = o.life, count = o.count, dur = 0.7, world = true, camera = o.camera or 20, sort = o.sort,
        spawn = { ("Position Particles.Position = hlsl { %s };"):format(along:format(o.t)) },
        update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s * User.Scale };"):format(L.num(o.w), L.num(o.h or o.w), o.size or "1.0"), L.color(o.color) } })
    end
    local bead = "(float(Particles.UniqueID) / 23.0)"
    return L.system({
      name = "NS_gen_c17w_chain",
      comment = "C17 光鍊 (redesign 2026-11-13): 24 light beads from her to User.To, a fine bright line, a petal falling off; one 0.6 s pulse, replayed every 0.5 s.",
      props = { "Color Tint = (1.0, 0.6, 0.85, 1.0)", "Position To = (400.0, 0.0, 0.0)" },
      loop = "Once", dur = 0.7,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        line("NE_Beads", "24 light beads 30 cm evenly along the chain, breathing.", { material = "gen_shape_glow", life = 0.6, count = 24, t = bead, w = 30,
          size = "(0.8 + 0.3 * sin(Particles.Age * 12.0 + float(Particles.UniqueID)))", color = rgb(SAKURA, F.PULSE, 1.2) }),
        line("NE_Core", "40 small white motes on the line between the beads.", { material = "gen_shape_glow", life = 0.6, count = 40, t = "Particles.MaterialRandom", w = 12,
          color = rgb(WHITE, "0.8 * " .. F.PULSE) }),
        line("NE_EndA", "A soft glow 70 cm where it leaves her.", { material = "gen_shape_glow", life = 0.6, count = 1, t = "0.0", w = 70, color = rgb(SAKURA, "0.6 * " .. F.PULSE) }),
        line("NE_EndB", "A soft glow 90 cm where it holds the target.", { material = "gen_shape_glow", life = 0.6, count = 1, t = "1.0", w = 90, color = rgb(SAKURA, "0.7 * " .. F.PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17w_break` (光鍊 breaking on a foe: the distance damage and the root). Strength 3: the chain snaps — a white
  -- flash, a four-point glint, the beads scattering out and falling as petals; 0.5 s.
  E.c17w_break = function(_)
    return L.system({
      name = "NS_gen_c17w_break",
      comment = "C17 光鍊 snapping on a foe (redesign 2026-11-13): white flash, four-point glint, beads scattering into petals; 0.5 s.",
      props = { "Color Tint = (1.0, 0.55, 0.8, 1.0)" },
      dur = 1.0,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "White flash 200 cm.", material = "gen_shape_glow", z = 110, camera = 40, life = 0.12, from = 170, to = 230, color = rgb(WHITE, F.FADE) }),
        F.shape({ name = "NE_GlintV", comment = "Four-point glint 240 cm (upright arm).", material = "gen_shape_shard", z = 110, camera = 50, life = 0.12, from = 240, to = 140, w = 0.35,
          rot = 0, color = rgb(WHITE, F.FADE, 1.2) }),
        F.shape({ name = "NE_GlintH", comment = "Four-point glint (crossing arm).", material = "gen_shape_shard", z = 110, camera = 50, life = 0.12, from = 180, to = 110, w = 0.35,
          rot = 90, color = rgb(WHITE, F.FADE, 1.2) }),
        F.fling({ name = "NE_Beads", comment = "10 beads scattering out.", material = "gen_shape_glow", tumble = 0, keep = true, count = 10, z = 110, radius = 10, speed = { 200, 380 },
          drag = 3.0, life = { 0.25, 0.4 }, size = { 22, 22 }, color = rgb(SAKURA, F.FADE, 1.2) }),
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
        F.shape({ name = "NE_Flash", comment = "Flash 200 cm at the chest.", material = "gen_shape_glow", z = 110, camera = 40, life = 0.14, from = 170, to = 230, color = rgb(WHITE, F.FADE) }),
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
        F.shape({ name = "NE_Glow", comment = "White-gold glow 120 cm at the chest, breathing, 2 s each.", material = "gen_shape_glow", z = 110, camera = 25, life = 2.0, rate = 0.8,
          loop = "Infinite", from = 110, to = 130, color = rgb(GOLD, "0.75 * " .. F.PULSE) }),
        petals({ name = "NE_Petals", comment = "1 petal a second falling round it.", rate = 1, loop = "Infinite", dur = 1.0, z = 220, r = 70, fall = 80, life = { 1.2, 1.6 }, col = GOLD, k = 1.3, size = 30 }),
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
        F.shape({ name = "NE_Flash", comment = "Blinding flash 480 cm, 0.16 s.", material = "gen_shape_glow", z = 110, camera = 40, life = 0.16, from = 400, to = 520, color = rgb(WHITE, F.FADE) }),
        F.shape({ name = "NE_StarV", comment = "Four-point star 460 cm (upright arm).", material = "gen_shape_shard", z = 110, camera = 50, life = 0.16, from = 460, to = 200, w = 0.3,
          rot = 0, color = rgb(WHITE, F.FADE, 1.3) }),
        F.shape({ name = "NE_StarH", comment = "Four-point star (crossing arm).", material = "gen_shape_shard", z = 110, camera = 50, life = 0.16, from = 360, to = 160, w = 0.3,
          rot = 90, color = rgb(WHITE, F.FADE, 1.3) }),
        F.fling({ name = "NE_Rays", comment = "14 rays of light thrown out.", count = 14, z = 110, radius = 10, speed = { 600, 1100 }, drag = 5.0, life = { 0.14, 0.24 },
          size = { 10, 90 }, color = rgb(SAKURA, F.FADE, 1.2) }),
        F.shape({ name = "NE_Light", comment = "Sakura light on the floor of the area, 0.4 s.", material = "gen_shape_glow", face = "ground", z = 3, life = 0.4, from = edge * 0.8,
          to = edge, color = rgb(SAKURA, "0.45 * " .. F.PULSE) }),
        F.shape({ name = "NE_Edge", comment = "Light running to the 200 edge in 0.25 s.", material = "gen_shape_ring", face = "ground", z = 5, life = 0.3, from = 100, to = edge,
          ease = "out", rot = "random", color = rgb(SAKURA, F.FADE, 0.9) }),
        petals({ name = "NE_Petals", comment = "16 petals blown out.", count = 16, z = 110, r = 20, burst = { 250, 480 }, fall = 60, life = { 0.6, 0.9 } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `c17t_aurora` (極光: at the point after her 1 s cast, radius 800; hurts foes, heals allies a share of their life).
  -- Strength 5, her signature: curtains of aurora rising all round the real 800 edge — tall teal and sakura beams,
  -- swaying, held 1.4 s; the floor softly lit; the light running out to the edge and the edge held; a white flash at
  -- the centre; light motes rising and petals drifting down over the whole area. 1.8 s.
  E.c17t_aurora = function(_)
    local r = radius(800)
    local edge = r * 2
    local function curtain(name, comment, col, n, rr, h, at, phase)
      local a = ("radians(float(Particles.UniqueID) * %s + %s)"):format(L.num(360 / n), L.num(phase))
      return L.emitter({ name = name, comment = comment, material = "gen_shape_beam", life = 1.4, count = n, at = at, dur = 2.2, camera = 10,
        spawn = { ("Position Particles.Position = hlsl { float3(cos(%s) * %s, sin(%s) * %s, %s) * User.Scale };"):format(a, L.num(rr), a, L.num(rr), L.num(h * 0.5)) },
        update = { ("float Particles.SpriteRotation = hlsl { sin(Particles.Age * 2.5 + float(Particles.UniqueID)) * 6.0 };"),
          ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s * saturate(Particles.Age / 0.3)) * %s };"):format(L.num(h * 0.34), L.num(h), L.S),
          L.color(rgb(col, "0.55 * saturate(4.0 * (1.0 - Particles.NormalizedAge))", 0.8)) } })
    end
    return L.system({
      name = "NS_gen_c17t_aurora",
      comment = "C17 極光 (redesign 2026-11-13): teal and sakura aurora curtains rising round the 800 edge, swaying; floor light, light to the edge and held, centre flash, motes, petals; 1.8 s.",
      props = { "Color Tint = (0.6, 1.0, 0.85, 1.0)" },
      dur = 2.4,
      bounds = ("box(%s, %s, -20.0, %s, %s, 900.0)"):format(-r - 200, -r - 200, r + 200, r + 200),
      emitters = {
        F.debug_range(800, 2.0),
        F.shape({ name = "NE_Floor", comment = "Soft teal light over the whole floor, 1.6 s.", material = "gen_shape_glow", face = "ground", z = 3, life = 1.6, from = edge * 0.85, to = edge,
          color = rgb(TEAL, "0.3 * " .. F.PULSE) }),
        F.shape({ name = "NE_Flash", comment = "White flash 500 cm at the centre.", material = "gen_shape_glow", z = 150, camera = 40, life = 0.2, from = 400, to = 560, color = rgb(WHITE, F.FADE) }),
        F.shape({ name = "NE_Run", comment = "Light running from 300 cm to the 800 edge in 0.45 s.", material = "gen_shape_ring", face = "ground", z = 5, life = 0.45, from = 300, to = edge,
          ease = "out", rot = "random", color = rgb(WHITE, F.FADE, 0.8) }),
        F.shape({ name = "NE_Edge", comment = "Edge at the real 800, held 1.5 s.", material = "gen_shape_ring", face = "ground", z = 6, life = 1.5, at = 0.2, from = edge * 0.97, to = edge,
          rot = "random", color = rgb(TEAL, F.HOLD, 0.8) }),
        curtain("NE_CurtainTeal", "16 teal aurora curtains 240 x 700 cm rising round the edge, swaying.", TEAL, 16, r * 0.88, 700, 0.1, 0),
        curtain("NE_CurtainPink", "12 sakura curtains 190 x 560 cm between them, a beat later.", SAKURA, 12, r * 0.8, 560, 0.2, 15),
        F.fling({ name = "NE_Motes", comment = "40 light motes rising over the area.", material = "gen_shape_glow", count = 40, at = 0.1, z = 20, shape = "ring", radius = r * 0.6,
          speed = { 10, 40 }, up = 260, drag = 0.8, life = { 0.9, 1.4 }, size = { 24, 24 }, color = rgb(WHITE, F.FADE) }),
        petals({ name = "NE_Petals", comment = "30 petals drifting down over the area.", count = 30, at = 0.2, z = 420, r = r * 0.8, fall = 220, life = { 1.4, 1.9 }, dur = 2.4 }),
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
        F.shape({ name = "NE_Glow", comment = "Soft sakura glow 130 cm at the chest.", material = "gen_shape_glow", z = 110, camera = 30, life = 0.4, from = 110, to = 150,
          color = rgb(SAKURA, "0.6 * " .. F.PULSE) }),
        F.fling({ name = "NE_Motes", comment = "3 light motes rising.", material = "gen_shape_glow", count = 3, z = 60, shape = "ring", radius = 40, speed = { 5, 15 }, up = 200,
          drag = 1.0, life = { 0.5, 0.7 }, size = { 18, 18 }, color = rgb(WHITE, F.FADE) }),
      },
    })
  end
end
