-- C22 佐佐木小次郎, redesigned 2026-11-16 (docs/character_pipeline/vfx-design/sasaki.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: one long thin stroke of light turning back on itself into a
-- swallow's tail (燕返し) — too fast to see the blade, you see a swallow pass and the mist part. Asagi (a cyan, blue at
-- least green, hue ~195°) is the light of the blade and the swallows' bright side; night-blue haze (夜藍霞) is the
-- second main colour, the mist of the nest and of the dream; no greens (稻姬, 阿市), no wisteria (淺井), no gold.
-- Signature: the V cut (two long thin strokes meeting at a point, gen_shape_streak lying flat), his own swallow
-- silhouette (gen_sasaki_swallow, Grok) and his own night mist flipbook (gen_sasaki_mist, Grok).
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres. A cast cue's +X is the
-- cast direction; a flight faces its motion (registry face = true); statuses have no direction.
local F = require("fx_gen.forms")

local function radius(units) return units * 100 / 78 end

local ASAGI = { 1.2, 2.4, 3.4 } -- the blade light, the swallows' bright side (HDR)
local WHITE = { 3.4, 3.7, 4.0 } -- the stroke's core
local YORU = { 0.02, 0.13, 0.28 } -- night-blue haze leaning teal, alpha-blended (r1: 0.12, 0.2, 0.55 and r1b: 0.04, 0.08, 0.3
-- both read violet over the yellow sand and grass; more green holds it on the blue side)
-- 7.6 第 8 條 (redesign 2026-11-17): a white that still reads asagi; × rgb's 0.6 and k ≤ 1.2 every channel stays ≤ 1.8.
local ASAGI_HUE = { 1.1, 2.0, 2.5 }
local SWALLOW = { 0.5, 1.4, 2.6 } -- the nest swallows: cyan, held under white (r1b: asagi at 1.3 read white)
local YORU_MUL = { 0.18, 0.24, 0.45 } -- the dream's floor, a multiplier (M_OmFxDark, before tone mapping: r1c 0.62, 0.68, 0.9 took
-- 6-11 % off the ground on screen, r1d 0.5, 0.58, 0.8 took 11-18 %; r1e 0.3, 0.38, 0.62 took 14-21 %: the multiply comes before tone mapping, so ~0.24 in luminance)

-- r2c 2026-11-18 (7.6 第 8 條: every channel ≤ about 1.8, the hue still reads): a colour over 1.8 is scaled down as a
-- whole, keeping its hue, so no layer of his washes white (r2b found 2.0-2.9 in Q, the W flight, X and the crit).
local function rgb(c, a, k)
  k = (k or 1.0) * 0.6
  local r, g, b = c[1] * k, c[2] * k, c[3] * k
  local m = math.max(r, g, b)
  if m > 1.8 then r, g, b = r * 1.8 / m, g * 1.8 / m, b * 1.8 / m end
  local function n(v) return (math.floor(v * 1000 + 0.5) / 1000) end
  return ("float4(%s, %s, %s, %s)"):format(n(r), n(g), n(b), a)
end
-- redesign 2026-11-17 (7.6 第 8 條, 巡檢: R 收尾 1215 的暗弧改成帶主色的殘痕): the haze lifting from night blue to a pale
-- asagi as it ages, so what is left at the edge reads as the dream thinning, not a dark arc.
local YORU_TAIL = { 0.22, 0.5, 0.68 }
local function tail_haze(a)
  local t = "Particles.NormalizedAge"
  return ("float4(lerp(%s, %s, %s), lerp(%s, %s, %s), lerp(%s, %s, %s), %s * lerp(1.0, 0.6, %s))"):format(YORU[1], YORU_TAIL[1], t, YORU[2], YORU_TAIL[2], t, YORU[3], YORU_TAIL[3], t, a, t)
end
local function haze(a) return ("float4(%s, %s, %s, %s)"):format(YORU[1], YORU[2], YORU[3], a) end

-- Per-particle hashes (the same UniqueID gives the same value in every emitter with the same count). abs(): the CPU VM
-- frac() of a negative keeps its sign, so sqrt() of it read 0 and half the R cuts piled up on him (r1, a starburst).
local ID = "float(Particles.UniqueID)"
local SPIN_RANDOM = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
local function hash(k) return ("frac(abs(sin(%s * %s + %s)) * 43758.5453)"):format(ID, k, k * 0.37) end

return function(E)
  local L = require("fx_gen.lib")
  local num = L.num

  -- The V cut (燕返し): two long thin strokes lying flat at height z, meeting at their tip, the second 0.04 s after the
  -- first (down, then back up). o: name, comment, len (each stroke, cm), open (half angle, degrees), z, x, at, life, k
  -- (strength), core (white core width), glow (asagi width), n (cuts scattered over a disc of radius r, each its own
  -- heading), r, silver (crit: no asagi glow, all white), hue (the core in ASAGI_HUE, not white: 7.6 第 8 條).
  local function vcut(o)
    local len, half, life, k = o.len, math.rad(o.open or 16), o.life or 0.16, o.k or 1.0
    local n = o.n or 1
    local base, tip
    if n > 1 then
      local ang = hash(1.7) .. " * 6.2832"
      local rr = ("sqrt(%s) * %s"):format(hash(3.1), num(o.r))
      tip = ("float3(cos(%s) * %s, sin(%s) * %s, %s)"):format(ang, rr, ang, rr, num(o.z or 100))
      base = hash(5.3) .. " * 6.2832"
    else
      tip = ("float3(%s, 0.0, %s)"):format(num(o.x or 0), num(o.z or 100))
      base = "0.0"
    end
    local fade = ("saturate(3.0 * (1.0 - Particles.NormalizedAge)) * saturate(Particles.Age / 0.02)")
    local grow = "lerp(0.55, 1.0, saturate(Particles.Age / 0.05))"
    local out = {}
    for s = 1, 2 do
      local sign = s == 1 and 1 or -1
      -- The stroke's direction from the tip back along one arm of the V (the V opens behind its tip).
      local dir = ("float3(-cos(%s + %s), -sin(%s + %s), 0.0)"):format(base, num(sign * half), base, num(sign * half))
      local at = (o.at or 0) + (s - 1) * 0.04
      local function stroke(suffix, comment, width, color)
        return L.emitter({ name = o.name .. suffix .. s, comment = comment, material = "gen_shape_streak", life = life, count = n, at = at, dur = o.dur or 1.0,
          face = "axis", camera = o.camera or 25, sort = o.sort or 3,
          spawn = { ("Position Particles.Position = hlsl { (%s + %s * %s * 0.5) * User.Scale };"):format(tip, dir, num(len)),
            "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            ("Vector Particles.SpriteAlignment = hlsl { %s };"):format(dir) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s * %s) * User.Scale };"):format(num(width), num(len), grow), L.color(color) } })
      end
      if not o.silver then
        out[#out + 1] = stroke("Glow", ("V cut stroke %d: an asagi glow %d cm wide."):format(s, o.glow or 30), o.glow or 30, rgb(o.hue and ASAGI_HUE or ASAGI, ("0.45 * %s"):format(fade), k))
      end
      out[#out + 1] = stroke("Core", ("V cut stroke %d: the white core %d cm wide, %d cm long."):format(s, o.core or 7, len), o.core or 7, rgb(o.hue and ASAGI_HUE or WHITE, fade, k))
    end
    return table.concat(out)
  end

  -- Swallows: his silhouette (head up in the texture, so a ground-faced sprite leads with it along +X).
  local function swallows_orbit(o)
    -- o: name, comment, n, r, z, size, speed (degrees a second), loop, life, alpha.
    local a = ("radians(%s * 360.0 / %s + Particles.Age * %s + Emitter.Age * %s)"):format(ID, num(o.n), num(o.speed), num(o.speed))
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_sasaki_swallow", life = o.life or 1.05, count = o.n, loop = o.loop or "Infinite", dur = 1.0,
      face = "axis", camera = o.camera or 20, sort = 2,
      spawn = { "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
      update = { ("Position Particles.Position = hlsl { float3(cos(%s) * %s, sin(%s) * %s, %s + 12.0 * sin(%s * 3.0)) * User.Scale };"):format(a, num(o.r), a, num(o.r), num(o.z), a),
        ("Vector Particles.SpriteAlignment = hlsl { float3(-sin(%s), cos(%s), 0.0) * %s };"):format(a, a, o.speed >= 0 and "1.0" or "-1.0"),
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * User.Scale };"):format(num(o.size)),
        L.color(rgb(SWALLOW, ("%s * %s"):format(num(o.alpha or 0.9), o.fade or "saturate(Emitter.Age / 0.2)"), o.k or 1.0)) } })
  end

  -- Night mist puffs (his flipbook), alpha-blended night blue. o: name, comment, count, rate, loop, at, r, z, from, to,
  -- life, alpha, dur, up.
  local function mist(o)
    local spawn = { L.pos(0, 0, o.z or 60), SPIN_RANDOM }
    if o.r then spawn[#spawn + 1] = ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(num(o.r)) end
    if o.up then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(num(o.up)) end
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_sasaki_mist", life = o.life or { 0.8, 1.1 }, count = o.count, rate = o.rate, loop = o.loop, at = o.at,
      dur = o.dur or 1.0, camera = o.camera, sort = o.sort or -1, spawn = spawn, world = o.world, face = o.face,
      -- 7.6 (精緻度): each puff turns slowly over its life and wanders on curl noise, so the mist rolls instead of scaling.
      update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", F.noise(o.noise or 60, 2), F.SOLVE,
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.Age * (Particles.MaterialRandom * 50.0 - 25.0) };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, %s) * User.Scale };"):format(num(o.from), num(o.to), F.EASE_OUT),
        L.color(o.tail and tail_haze(("%s * %s"):format(num(o.alpha or 0.45), F.PULSE)) or haze(("%s * %s"):format(num(o.alpha or 0.45), F.PULSE))) } })
  end

  -- Feather glints: fine asagi streaks flung out and stretched along their motion (7.6: secondary element, velocity
  -- stretch). o: name, comment, count, at, x, z, radius, speed {min, max}, life, size {w, h}, k, shape, up, dur.
  local function feathers(o)
    return F.fling({ name = o.name, comment = o.comment, count = o.count, at = o.at, dur = o.dur, x = o.x, z = o.z or 100, radius = o.radius or 15, shape = o.shape,
      speed = o.speed or { 300, 600 }, up = o.up, drag = o.drag or 4, size = o.size or { 4, 40 }, life = o.life or { 0.2, 0.34 }, camera = 25,
      color = rgb(o.silver and WHITE or (o.hue and ASAGI_HUE or ASAGI), F.FADE, o.k or 1.1) })
  end

  -- The draw (前搖): n thin asagi streaks drawn in from radius r to the centre over t s, then gone (7.6 rhythm: a wind-up
  -- before the burst). o: name, comment, n, r, z, t, len.
  local function gather(o)
    local a = ("(%s * 6.2832)"):format(hash(7.3))
    local k = ("saturate(Particles.Age / %s)"):format(num(o.t))
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_shape_streak", life = o.t, count = o.n, dur = o.dur or 1.6, face = "axis", camera = 20, sort = 3,
      spawn = { "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
      update = { ("Position Particles.Position = hlsl { float3(cos(%s), sin(%s), 0.0) * %s * (1.0 - %s * %s) * User.Scale + float3(0.0, 0.0, %s) * User.Scale };")
          :format(a, a, num(o.r), k, k, num(o.z or 110)),
        ("Vector Particles.SpriteAlignment = hlsl { float3(cos(%s), sin(%s), 0.0) };"):format(a, a),
        ("Vector2 Particles.SpriteSize = hlsl { float2(4.0, %s * (1.0 - 0.6 * %s)) * User.Scale };"):format(num(o.len or 90), k),
        L.color(rgb(ASAGI_HUE, ("0.8 * saturate(Particles.Age / 0.03) * (1.0 - %s * %s)"):format(k, k), 1.0)) } })
  end

  -- A small night-blue press on the floor under a hit (7.6: ground). o: name, comment, d, at, life.
  local function press(o)
    return L.ground({ name = o.name, comment = o.comment, material = "gen_dark_flat", life = o.life or 0.5, count = 1, at = o.at, dur = o.dur,
      from = o.d * 0.8, to = o.d, z = 6, sort = -2, ease = "out",
      color = L.rgb(YORU_MUL[1], YORU_MUL[2], YORU_MUL[3], "0.8 * saturate(Particles.Age / 0.04) * saturate((1.0 - Particles.NormalizedAge) * 2.0)") })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- W 飛燕 `c22e_voice` (the cast: he cuts and lets the swallow go; +X toward the target). Strength 2: a short V cut
  -- off the blade tip 90 cm ahead, and the swallow's flight line drawn from him to the target (method 7.5, second
  -- review: the trail comes from the firing cue, the projectile itself is only the swallow).
  E.c22e_voice = function(_)
    return L.system({
      name = "NS_gen_c22e_voice",
      -- r2c 2026-11-18 (使用者「縮小遊戲武器」: his sword 1.15 -> 0.41): the tip came in from 120 to 70 cm, the V cut
      -- 110 -> 60 cm, the flight line from 90 -> 60 cm.
      comment = "C22 飛燕 cast (redesign 2026-11-18): a short V cut off the blade tip 70 cm ahead, the flight line to the target; 0.4 s.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 0.6,
      bounds = "box(-2000.0, -2000.0, -50.0, 2000.0, 2000.0, 400.0)",
      emitters = {
        F.shape({ name = "NE_Glint", comment = "A glint at the blade tip 45 cm, peaking 1.5 x at 0.03 s (7.6).", material = "gen_shape_glow", x = 70, z = 110, life = 0.12, count = 1,
          from = 38, to = 45, camera = 30, color = rgb(WHITE, ("%s * %s"):format(F.FADE, F.peak(0.03, 0.5, 0.025)), 0.7) }),
        vcut({ name = "NE_Cut", comment = "", len = 60, open = 18, x = 70, z = 110, life = 0.16, k = 1.0, hue = true }),
        feathers({ name = "NE_Feathers", comment = "5 feather glints off the cut.", count = 5, x = 70, z = 110, hue = true, speed = { 200, 400 }, size = { 3, 30 } }),
        F.tracer({ name = "NE_Line", comment = "The swallow's flight line, 6 cm, asagi", x = 60, z = 110, zt = 100, t = 0.22, w = 6, head = 0,
          color = rgb(ASAGI, "0.7 * (1.0 - Particles.NormalizedAge)", 1.0) }),
      },
    })
  end

  -- W 飛燕 `c22e_swallow` (in flight, homing; faces its motion). Strength 2: the swallow itself 90 cm, lying flat, head
  -- ahead, with two thin wind streaks off its wing tips and a faint asagi glow under it.
  E.c22e_swallow = function(_)
    return L.system({
      name = "NS_gen_c22e_swallow",
      comment = "C22 飛燕 flight (redesign 2026-11-16): his swallow 90 cm head ahead, wing-tip wind, glow; loops.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Asagi glow 120 cm under it.", material = "gen_shape_glow", z = 95, life = 1.05, count = 1, loop = "Infinite", from = 120, to = 120,
          color = rgb(ASAGI, "0.35", 1.0) }),
        F.shape({ name = "NE_Swallow", comment = "The swallow 90 cm, flat, head along +X.", material = "gen_sasaki_swallow", face = "ground", z = 100, life = 1.05, count = 1, loop = "Infinite",
          from = 90, to = 90, camera = 20, color = rgb(ASAGI, "1.0", 1.4) }),
        L.emitter({ name = "NE_Wind", comment = "Wing-tip wind: 20 thin streaks a second left behind, 0.25 s.", material = "gen_shape_streak", life = 0.25, rate = 20, loop = "Infinite",
          dur = 1.0, world = true, face = "axis", camera = 15,
          spawn = { ("Position Particles.Position = hlsl { Engine.Owner.Position + float3(-20.0, (step(0.5, Particles.MaterialRandom) * 2.0 - 1.0) * 38.0, 100.0) * User.Scale };"),
            "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);", "Vector Particles.SpriteAlignment = (1.0, 0.0, 0.0);" },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(4.0, 70.0) * (1.0 - Particles.NormalizedAge) * User.Scale };", L.color(rgb(WHITE, "0.6 * (1.0 - Particles.NormalizedAge)", 0.8)) } }),
        mist({ name = "NE_Wisps", comment = "Night mist wisps left behind: 10 a second, 70 -> 130 cm, 30 %.", rate = 10, loop = "Infinite", world = true, z = 95, from = 70, to = 130,
          life = { 0.4, 0.6 }, alpha = 0.3, noise = 40 }),
      },
    })
  end

  -- W 飛燕 `c22e_impact` (on the struck foe). Strength 3: the V cut across it (燕返し, the second stroke 0.04 s later),
  -- a white flash, fine feather glints thrown off. The stun itself stays the shared fx_stun (method 7.5).
  -- redesign 2026-11-17 (7.6 第 8 條, Session A 檢查): the 150 cm white flash washed the foe's upper body white (r1i
  -- 315～316) and the cut read pure white. Now: a 36 cm asagi-white core 2 frames inside 180 cm asagi rays (20 %), the
  -- cut's core in ASAGI_HUE.
  E.c22e_impact = function(_)
    return L.system({
      name = "NS_gen_c22e_impact",
      comment = "C22 飛燕 hit (redesign 2026-11-17): the V cut 200 cm across the foe, flash, feather glints; 0.4 s.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Asagi-white core 36 cm, 2 frames (20 % of the rays).", material = "gen_shape_glow", z = 100, life = 0.07, count = 1, from = 32, to = 40,
          camera = 30, color = rgb(ASAGI_HUE, F.FADE, 0.9) }),
        F.flare({ name = "NE_Flare", comment = "Asagi rays 180 cm, 3 frames (7.6 peak).", z = 100, camera = 30, size = 180, color = { 0.36, 0.87, 1.62 }, k = 1.0 }),
        F.light({ name = "NE_Light", comment = "A short asagi light 450 cm, 0.15 s (7.6).", z = 120, radius = 450, life = 0.15, color = { 0.4, 0.8, 1.0 }, k = 6.0 }),
        press({ name = "NE_Press", comment = "Night-blue press 220 cm under the foe, 0.5 s.", d = 220 }),
        vcut({ name = "NE_Cut", comment = "", len = 200, open = 16, x = 100, z = 100, life = 0.18, k = 1.2, core = 8, glow = 36, hue = true }),
        mist({ name = "NE_Mist", comment = "3 night mist puffs 120 -> 220 cm left after the cut.", count = 3, at = 0.05, r = 30, z = 70, from = 120, to = 220, life = { 0.5, 0.7 }, alpha = 0.4 }),
        -- r2b 2026-11-18 (7.6 第 8 條 HDR ≤ 1.8, 巡檢): the cut's glow (B 2.45) and these glints (B 2.24) were over; ASAGI_HUE.
        F.fling({ name = "NE_Feathers", comment = "10 feather glints thrown off, 0.3 s.", count = 10, z = 100, radius = 12, speed = { 260, 520 }, drag = 4, size = { 4, 34 },
          life = { 0.2, 0.32 }, camera = 25, color = rgb(ASAGI_HUE, F.FADE, 1.1) }),
      },
    })
  end

  -- E 燕閃 `c22r_crit_sound` (a crit while 嚴流 holds; method 7.5 third review: a passive's strike stays short). Strength
  -- 2: a smaller pure silver-white V cut on the foe, 0.15 s, and a small flash.
  E.c22r_crit = function(_)
    return L.system({
      name = "NS_gen_c22r_crit",
      comment = "C22 燕閃 crit (redesign 2026-11-16): a silver-white V cut 150 cm on the foe, small flash; 0.3 s.",
      props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)" },
      dur = 0.4,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Silver flash 100 cm, peaking 1.4 x (7.6).", material = "gen_shape_glow", z = 100, life = 0.07, count = 1, from = 90, to = 110, camera = 30,
          color = rgb(WHITE, ("%s * %s"):format(F.FADE, F.peak(0.025, 0.4, 0.02)), 0.7) }),
        F.light({ name = "NE_Light", comment = "A short white light 300 cm, 0.1 s.", z = 120, radius = 300, life = 0.1, color = { 0.9, 0.95, 1.0 }, k = 4.0 }),
        vcut({ name = "NE_Cut", comment = "", len = 150, open = 14, x = 75, z = 100, life = 0.15, k = 1.1, core = 7, silver = true }),
        feathers({ name = "NE_Feathers", comment = "6 silver glints off the cut.", count = 6, x = 75, z = 100, speed = { 250, 450 }, size = { 3, 28 }, silver = true, k = 0.9 }),
      },
    })
  end

  -- Q 燕巢 `c22w_voice` (the cast at him: he goes into the nest). Strength 3: he scatters into night mist (6 puffs rolling
  -- out 200 -> 360 cm) and 8 swallows burst off him out to the nest's edge.
  E.c22w_voice = function(_)
    local edge = radius(435)
    return L.system({
      name = "NS_gen_c22w_voice",
      comment = "C22 燕巢 cast (redesign 2026-11-16): he scatters into night mist, 8 swallows burst out to the 435 edge; 0.9 s.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      dur = 1.2,
      bounds = ("box(%s, %s, -50.0, %s, %s, 500.0)"):format(-edge - 150, -edge - 150, edge + 150, edge + 150),
      emitters = {
        F.shape({ name = "NE_Flash", comment = "An asagi flash 160 cm as he goes, peaking 1.4 x (7.6).", material = "gen_shape_glow", z = 110, life = 0.14, count = 1, from = 120, to = 180, camera = 30,
          color = rgb(ASAGI, ("0.7 * %s * %s"):format(F.FADE, F.peak(0.03, 0.4, 0.025)), 0.8) }),
        press({ name = "NE_Press", comment = "Night-blue press 320 cm under him, 0.7 s.", d = 320, life = 0.7 }),
        mist({ name = "NE_Mist", comment = "He scatters: 6 night mist puffs 200 -> 360 cm.", count = 6, r = 60, z = 90, from = 200, to = 360, life = { 0.8, 1.0 }, alpha = 0.55, up = 30 }),
        feathers({ name = "NE_Feathers", comment = "12 feather glints burst out with the swallows.", count = 12, z = 110, radius = 30, shape = "ring", speed = { 400, 700 }, size = { 3, 40 } }),
        F.fling({ name = "NE_Swallows", comment = "8 swallows bursting out toward the edge.", material = "gen_sasaki_swallow", count = 8, z = 110, radius = 30, shape = "ring",
          speed = { edge * 1.6, edge * 2.0 }, drag = 2.5, size = { 70, 70 }, keep = true, life = { 0.45, 0.55 }, camera = 20, color = rgb(ASAGI, F.FADE, 1.3) }),
      },
    })
  end

  -- Q 燕巢 `c22w_swallow_ring` (the nest round him while he channels, radius 435). Strength 3, a status: 12 swallows
  -- circling at the 435 edge (two flocks, one each way), now and then one cutting across; a faint night haze over the
  -- nest (no bright ring: the edge is the swallows).
  E.c22w_nest = function(_)
    local edge = radius(435)
    return L.system({
      name = "NS_gen_c22w_nest",
      comment = "C22 燕巢 (redesign 2026-11-16): 12 swallows circling the 435 edge, swallows cutting across, night haze; loops.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -50.0, %s, %s, 400.0)"):format(-edge - 150, -edge - 150, edge + 150, edge + 150),
      emitters = {
        L.ground({ name = "NE_Floor", comment = "The nest's floor: a faint night press over the 435, held (one particle, no loop seam).", material = "gen_dark_flat", life = 999, count = 1,
          loop = "Once", from = edge * 2.0, to = edge * 2.0, z = 5, sort = -2,
          color = L.rgb(0.62, 0.7, 0.86, "0.8 * saturate(Particles.Age / 0.3)") }),
        L.emitter({ name = "NE_Heart", comment = "A faint asagi heart 200 cm at the nest's centre, breathing slowly.", material = "gen_shape_glow", life = 999, count = 1, loop = "Once", camera = 10,
          spawn = { L.pos(0, 0, 60) },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * (200.0 + 20.0 * sin(Particles.Age * 2.0)) * User.Scale };",
            L.color(rgb(ASAGI, "0.18 * saturate(Particles.Age / 0.3) * (0.8 + 0.2 * sin(Particles.Age * 2.0))", 0.7)) } }),
        swallows_orbit({ name = "NE_FlockA", comment = "8 swallows circling the edge counter-clockwise, 115 cm.", n = 8, r = edge, z = 120, size = 115, speed = 70 }),
        swallows_orbit({ name = "NE_FlockB", comment = "4 swallows circling a little inside, the other way, 90 cm.", n = 4, r = edge * 0.82, z = 160, size = 90, speed = -95, alpha = 0.8 }),
        L.emitter({ name = "NE_Across", comment = "A swallow cutting across the nest every 0.5 s, 100 cm, 0.4 s.", material = "gen_sasaki_swallow", life = 0.4, rate = 2, loop = "Infinite",
          dur = 1.0, face = "axis", camera = 20, sort = 2,
          spawn = { "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
          update = { ("Position Particles.Position = hlsl { float3(cos((Particles.MaterialRandom * 6.2832)), sin((Particles.MaterialRandom * 6.2832)), 0.0) * lerp(-%s, %s, Particles.NormalizedAge) * User.Scale + float3(0.0, 0.0, 140.0) * User.Scale };"):format(num(edge * 0.9), num(edge * 0.9)),
            "Vector Particles.SpriteAlignment = hlsl { float3(cos((Particles.MaterialRandom * 6.2832)), sin((Particles.MaterialRandom * 6.2832)), 0.0) };",
            "Vector2 Particles.SpriteSize = hlsl { float2(100.0, 100.0) * User.Scale };", L.color(rgb(SWALLOW, "0.85 * " .. F.PULSE, 1.0)) } }),
        mist({ name = "NE_Haze", comment = "Night haze over the nest: 3 puffs a second, 300 -> 420 cm, 35 %.", rate = 3, loop = "Infinite", r = edge * 0.7, z = 30, from = 300, to = 420,
          life = { 1.2, 1.5 }, alpha = 0.35 }),
      },
    })
  end

  -- Q 燕巢 `c22w_hide_model` (on him while he is hidden in the nest). Strength 2: a slow night mist where he stands and
  -- two swallows circling it close.
  E.c22w_hidden = function(_)
    return L.system({
      name = "NS_gen_c22w_hidden",
      comment = "C22 燕巢 hidden (redesign 2026-11-16): night mist where he stands, 2 swallows circling close; loops.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 400.0)",
      emitters = {
        mist({ name = "NE_Mist", comment = "4 night mist puffs a second, 140 -> 220 cm, rising.", rate = 4, loop = "Infinite", r = 40, z = 70, from = 140, to = 220, life = { 0.9, 1.2 }, alpha = 0.4, up = 50 }),
        swallows_orbit({ name = "NE_Close", comment = "2 swallows circling him close, 50 cm.", n = 2, r = 90, z = 130, size = 50, speed = 160, alpha = 0.75 }),
      },
    })
  end

  -- Q 燕巢 channel `fx_channel_sasaki_kojiro` (the front end plays fx_channel_<hero> before the shared fx_channel while he
  -- channels; acceptance-sasaki-r1c 中 2: the shared one's chest core is a star, which his card forbids). Strength 1:
  -- the nest is the picture, so only a faint asagi glow at the chest, 20 %.
  E.c22w_channel = function(_)
    return L.system({
      name = "NS_gen_c22w_channel",
      comment = "C22 燕巢 channel (redesign 2026-11-16): a faint asagi glow at the chest, no star; loops.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 250.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Faint asagi glow 90 cm at the chest, 20 %.", material = "gen_shape_glow", z = 110, life = 1.05, count = 1, loop = "Infinite", from = 90, to = 90, camera = 30,
          color = rgb(ASAGI, "0.2 * saturate(Emitter.Age / 0.2)", 0.6) }),
      },
    })
  end

  -- R 滅剎夢霞 `c22t_thunder_clap` (at him, radius 750; the stun and the life-share damage). Strength 5, his signature
  -- picture: a flash as the blade comes out; the dream mist rolling over the whole 750 (the floor pressed night blue,
  -- M_OmFxDark, and 20 mist puffs); 36 V cuts lit at once inside it, each its own heading (a thousand swallow returns);
  -- 0.12 s later they break into 24 swallows flying out; the mist thins over 0.9 s. The edge is the mist's, no ring.
  E.c22t_clap = function(_)
    local r = radius(750)
    return L.system({
      name = "NS_gen_c22t_clap",
      comment = "C22 滅剎夢霞 (redesign 2026-11-17): flash; night mist over the 750; 36 V cuts at once; 24 swallows flying out; 1.2 s.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      dur = 1.8,
      bounds = ("box(%s, %s, -50.0, %s, %s, 600.0)"):format(-r - 300, -r - 300, r + 300, r + 300),
      emitters = {
        F.debug_range(750, 1.2),
        gather({ name = "NE_Gather", comment = "The draw (前搖): 18 asagi streaks drawn into him from 320 cm over 0.12 s (7.6 rhythm).", n = 18, r = 320, z = 110, t = 0.12, len = 100 }),
        -- 7.6 (acceptance-honda-r14 中 1, 巡檢 2026-11-16): no untextured white peak; a small core 2 frames inside rays (F.flare).
        F.shape({ name = "NE_Flash", comment = "The burst: white core 70 cm at 0.12 s, 2 frames.", material = "gen_shape_glow", at = 0.12, z = 110, life = 0.07, count = 1, from = 60, to = 80,
          camera = 40, color = rgb(WHITE, F.FADE, 0.75) }), -- r2b (7.6 第 8 條): 1.53 / 1.66 / 1.8
        F.flare({ name = "NE_Flare", comment = "The burst: asagi rays 340 cm, 3 frames.", at = 0.12, z = 110, camera = 40, size = 340, color = { 0.5, 1.4, 2.6 }, k = 0.6 }),
        F.light({ name = "NE_Light", comment = "The burst lights the field: asagi 1300 cm, 0.3 s.", at = 0.12, z = 200, radius = 1300, life = 0.3, color = { 0.4, 0.8, 1.0 }, k = 5.0 }),
        L.ground({ name = "NE_Shock", comment = "The air shock: a distortion disc 300 -> 1900 cm in 0.35 s (M_OmFxDistort, trial).", material = "gen_distort_ring", at = 0.12, life = 0.35, count = 1, dur = 1.6,
          from = 300, to = r * 2.0, z = 30, ease = "out", color = "float4(1.0, 1.0, 1.0, saturate(1.5 * (1.0 - Particles.NormalizedAge)))" }),
        -- T_fx_dark_disc is flat to 0.7 of its radius and gone by 0.9: 2.2 r puts its fall on the 750 edge.
        L.ground({ name = "NE_Floor", comment = "The floor pressed night blue over the 750, 1.3 s (M_OmFxDark multiply).", material = "gen_dark_flat", life = 1.3, count = 1, at = 0.1, dur = 1.6,
          from = r * 2.2, to = r * 2.25, z = 8, sort = -2, color = L.rgb(YORU_MUL[1], YORU_MUL[2], YORU_MUL[3], "saturate(Particles.Age / 0.08) * saturate((1.0 - Particles.NormalizedAge) * 2.5)") }),
        -- r1f measured −20 to −32 %: one multiply sits before tonemapping, so a second, same-sized press squares it (巡檢: ≥ −30 %).
        L.ground({ name = "NE_Floor2", comment = "Second night press over the 750 (multiplies with NE_Floor).", material = "gen_dark_flat", life = 1.3, count = 1, at = 0.1, dur = 1.6,
          from = r * 2.2, to = r * 2.25, z = 9, sort = -1, color = L.rgb(YORU_MUL[1], YORU_MUL[2], YORU_MUL[3], "saturate(Particles.Age / 0.08) * saturate((1.0 - Particles.NormalizedAge) * 2.5)") }),
        -- r1i (acceptance-sasaki-r1h 中: the camera-facing 700 cm puffs cut into the floor in straight horizontal edges, a
        -- floor of square patches): the mist lies on the floor (face ground, no intersection), renamed so DreamFX rebuilds it.
        mist({ name = "NE_MistFlat", face = "ground", comment = "The dream mist lying on the floor: 30 puffs over the 750, 450 -> 700 cm, 70 %.", count = 30, at = 0.12, r = r * 0.85, z = 22,
          from = 450, to = 700, life = { 1.0, 1.4 }, alpha = 0.7, dur = 1.6, tail = true }),
        -- r2b 2026-11-18 (7.6 第 8 條, 巡檢: HDR ≤ 1.8): the 36 cuts' white cores (2.24-2.64) and asagi glows (B 2.24) read
        -- white over the dream; both now ASAGI_HUE, so the field of cuts reads asagi.
        vcut({ name = "NE_Cuts", comment = "", n = 36, r = r * 0.9, len = 170, open = 15, z = 90, at = 0.16, life = 0.16, k = 1.1, core = 7, glow = 28, dur = 1.6, hue = true }),
        feathers({ name = "NE_Glints", comment = "40 feather glints thrown off as the cuts break (7.6: velocity stretch).", count = 40, at = 0.24, z = 100, radius = r * 0.8, shape = "ring",
          speed = { 200, 500 }, size = { 4, 50 }, life = { 0.3, 0.5 }, dur = 1.6, hue = true }),
        F.fling({ name = "NE_Swallows", comment = "14 swallows 120 cm flying out of the cuts (r1c: 24 at 70 cm read as 20 px lines).", material = "gen_sasaki_swallow", count = 14, at = 0.28, z = 120,
          radius = r * 0.5, speed = { 700, 1100 }, drag = 1.5, size = { 120, 120 }, keep = true, life = { 0.55, 0.75 }, camera = 25, color = rgb(SWALLOW, F.FADE, 1.15) }),
      },
    })
  end

  -- X 嚴流 `c22d_cast_sound` (at him as it starts). Strength 3: his blade light flashing up the length of the long
  -- sword (a 260 cm asagi stroke ahead of him, held 0.2 s) and 6 swallows flying off it round him once.
  -- X blade line (r2f): r2e 456-457 the blade still rises, 458-461 it is held level at his waist (hands x 30, z 60, the
  -- point ~5 deg up). The line lights at 0.09 s, on that held blade, so it never crosses his head or chest
  -- -> centre (55, 0, 62) along (0.995, 0, 0.1).
  -- r2g: r2f 460-461 the line ran parallel but 20-25 cm above the blade, tipped up while the blade points a
  -- little down -> centre (55, 0, 40) along (0.995, 0, -0.1).
  local BLADE_POS = L.pos(55, 0, 40)
  local BLADE_DIR = "Vector Particles.Velocity = (0.995, 0.0, -0.1);"
  -- r2h (acceptance batch90 中 1: 459-460 the blade still points ~20 deg up and the level line ran 45-65 px under it):
  -- lit from 0.2 s (r2h at 0.15 s still drew at 459-460: X fires at 455, the blade is level at 461), so 459-460 draw nothing.
  local BLADE_IN = "saturate((Particles.Age - 0.2) / 0.03)"
  -- r2j (acceptance batch99 中: the line stays where it was lit, so with life 0.46 / 0.41 it was still at his waist
  -- 465-467 after the blade had swung away): lit 0.2-0.29 s only (462-464), gone over the last 0.04 s.
  local BLADE_OUT = "saturate((0.29 - Particles.Age) / 0.04)"
  E.c22d_cast = function(_)
    return L.system({
      name = "NS_gen_c22d_cast",
      comment = "C22 嚴流 start (redesign 2026-11-18, r2c: the sword 1.15 -> 0.41; r2h: blade light on the held blade at his waist, lit once it is level at 0.2 s; r2j: out by 0.29 s as the blade swings away): flash, light, a 55 cm blade light, feathers, night press, 6 swallows round him once; 0.8 s.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-400.0, -400.0, -50.0, 400.0, 400.0, 400.0)",
      emitters = {
        L.emitter({ name = "NE_BladeGlow", comment = "Blade light: an asagi stroke 16 x 55 cm along the held 0.41 sword, lit 0.2-0.29 s (velocity-aligned, facing the camera; no solve, so it stays put).", material = "gen_shape_streak", life = 0.3, count = 1, dur = 1.0,
          face = "velocity", camera = 25, sort = 3,
          spawn = { BLADE_POS, BLADE_DIR },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(16.0, 55.0) * lerp(0.3, 1.0, saturate((Particles.Age - 0.2) / 0.04)) * User.Scale };",
            L.color(rgb(ASAGI_HUE, "0.6 * " .. BLADE_IN .. " * " .. BLADE_OUT, 1.1)) } }),
        L.emitter({ name = "NE_BladeCore", comment = "Blade light core 5 x 55 cm, same line, lit 0.2-0.29 s.", material = "gen_shape_streak", life = 0.3, count = 1, dur = 1.0, face = "velocity", camera = 26, sort = 4,
          spawn = { BLADE_POS, BLADE_DIR },
          update = { "Vector2 Particles.SpriteSize = hlsl { float2(5.0, 55.0) * lerp(0.3, 1.0, saturate((Particles.Age - 0.2) / 0.04)) * User.Scale };",
            L.color(rgb(ASAGI_HUE, BLADE_IN .. " * " .. BLADE_OUT, 1.2)) } }),
        F.shape({ name = "NE_Flash", comment = "An asagi flash 50 cm at the hands / blade root, peaking 1.5 x (7.6; r2c 455-459: 110 cm sat over his head and chest with the 0.41 sword; r2d: x 30 z 100 still sat on his shoulder, the hands are at x 45 z 92 at 455).", material = "gen_shape_glow", x = 45, z = 92, life = 0.1, count = 1, from = 40, to = 55,
          camera = 30, color = rgb(ASAGI, ("0.8 * %s * %s"):format(F.FADE, F.peak(0.03, 0.5, 0.025)), 0.8) }),
        F.light({ name = "NE_Light", comment = "A short asagi light 400 cm, 0.15 s.", z = 130, radius = 400, life = 0.15, color = { 0.4, 0.8, 1.0 }, k = 4.0 }),
        press({ name = "NE_Press", comment = "Night-blue press 260 cm under him, 0.5 s.", d = 260 }),
        feathers({ name = "NE_Feathers", comment = "10 feather glints off the blade.", count = 10, x = 60, z = 85, radius = 25, hue = true, speed = { 200, 450 }, up = 80, size = { 3, 36 } }),
        swallows_orbit({ name = "NE_Swallows", comment = "6 swallows round him once, 55 cm, 0.7 s.", n = 6, r = 130, z = 130, size = 55, speed = 420, loop = "Once", life = 0.7,
          fade = "(1.0 - Particles.NormalizedAge) * saturate(Particles.Age / 0.08)" }),
      },
    })
  end

  -- X 嚴流 `c22d_hand_glow` (on him while it holds, 4 s). Strength 2, low: two small swallows circling his blade hand at
  -- chest height, a faint asagi glow and thin wind threads off him.
  E.c22d_glow = function(_)
    return L.system({
      name = "NS_gen_c22d_glow",
      comment = "C22 嚴流 (redesign 2026-11-18, r2f: glow at the blade root): 2 small swallows circling at his chest, faint glow, wind threads; loops, low.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 400.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Faint asagi glow 60 cm at his hands / blade root (r2e: 120 cm at the chest read as a haze behind his head and shoulder).", material = "gen_shape_glow", x = 30, z = 70, life = 1.05, count = 1, loop = "Infinite", from = 60, to = 60, camera = 10,
          color = rgb(ASAGI, "0.26", 1.0) }),
        swallows_orbit({ name = "NE_Swallows", comment = "2 swallows 40 cm circling his chest.", n = 2, r = 70, z = 120, size = 40, speed = 200, alpha = 0.8 }),
        F.fling({ name = "NE_Wind", comment = "Wind threads off him: 6 a second, rising.", rate = 6, loop = "Infinite", z = 80, radius = 40, shape = "ring", speed = { 60, 120 }, up = 140,
          drag = 1.5, size = { 3, 50 }, life = { 0.4, 0.6 }, color = rgb(ASAGI, "0.6 * " .. F.FADE, 0.9) }),
      },
    })
  end

  -- X 嚴流 `c22d_return_projectile` (a stunned foe pulled back to him; drawn at the foe). Strength 2: a short V cut on
  -- it and a thin asagi streak.
  E.c22d_return = function(_)
    return L.system({
      name = "NS_gen_c22d_return",
      comment = "C22 嚴流 pull (redesign 2026-11-16, 7.6 r1e): flash, a short V cut, feathers, mist on the foe; 0.4 s.",
      props = { "Color Tint = (0.4, 0.8, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Asagi flash 100 cm, peaking 1.4 x.", material = "gen_shape_glow", z = 100, life = 0.08, count = 1, from = 80, to = 110, camera = 30,
          color = rgb(ASAGI, ("0.8 * %s * %s"):format(F.FADE, F.peak(0.025, 0.4, 0.02)), 0.8) }),
        vcut({ name = "NE_Cut", comment = "", len = 110, open = 18, x = 55, z = 100, life = 0.14, k = 0.9, core = 6, glow = 24 }),
        feathers({ name = "NE_Feathers", comment = "6 feather glints.", count = 6, x = 55, z = 100, speed = { 200, 400 }, size = { 3, 28 } }),
        mist({ name = "NE_Mist", comment = "2 night mist puffs 100 -> 180 cm.", count = 2, r = 20, z = 70, from = 100, to = 180, life = { 0.4, 0.55 }, alpha = 0.35 }),
      },
    })
  end
end
