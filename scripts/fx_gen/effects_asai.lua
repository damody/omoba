-- B08 淺井長政, redesigned 2026-11-13 (docs/character_pipeline/vfx-design/asai.md; the method:
-- docs/character_pipeline/vfx-design-method.md). Direction: one stroke (一刀) — the blade is out and back before you see
-- it; what you see is the wave of its edge and, a beat later, the clean line it left. Moonlit silver-white is the body
-- of every effect, wisteria violet the only accent (his soul, the mana he burns), deep indigo for the dark (kept apart
-- from 上杉謙信's ice blue). Signature: the fang crescent lying flat across its path (gen_shape_crescent) and the
-- straight cut line that appears after the stroke (gen_shape_streak). Every shape is procedural (M_OmFxShape).
--
-- Units: hero centimetres (lib.lua). A radius of R game units is R * 100 / 78 hero centimetres. A fang system faces
-- its motion (registry face = true), so local +X is ahead.
local F = require("fx_gen.forms")

local function radius(units) return units * 100 / 78 end

local SILVER = { 3.6, 3.8, 4.0 } -- moonlit blade light
local WISTERIA = { 2.6, 1.5, 4.0 } -- his soul, the mana he burns
local INDIGO = { 0.04, 0.04, 0.12 } -- the dark

-- The crescent's arc (M_OmFxShape Shape 2, Span 0.45) runs from the sprite's -X round its underside; ROT turns its
-- middle to the sprite's +X, so on a ground-faced sprite in a fang system the bulge leads (old batch: -45 for the
-- texture crescent).
local ROT = 18 -- r4 (review 2026-11-15): 108 and 288 both laid the chord along the path, the bulge sideways; a
-- quarter turn more. r4 records 18 on Q and R and 198 on X's fang (ROT_X) to see which one leads with the bulge.
local ROT_X = ROT -- r5: r4 showed 18 leads with the bulge on Q and R, 198 trailed on X
-- The arc's apex sits about 0.42 of the sprite ahead of its centre: a fang's crescent is drawn that far back so the apex
-- is at the system's origin, the projectile's real position (r1: the hit landed before the wave was seen to touch).
local APEX = 0.42
-- His blade wave texture (gen_asai_fang, r14) bulges toward the image's bottom; a ground sprite's top follows +X, so a
-- half turn leads with the bulge, which sits 0.18 of the sprite ahead of its centre.
local FANG_ROT = 180
local FANG_APEX = 0.18

-- 2026-11-18 (7.6 第 8 條, 巡檢: a white or silver lead colour is no exception): a colour over 1.8 is scaled down as a
-- whole, keeping its hue, so SILVER reads as a cool white (about 1.62 / 1.71 / 1.8), not an overexposed one.
local function rgb(c, a, k)
  k = (k or 1.0) * 0.6
  local r, g, b = c[1] * k, c[2] * k, c[3] * k
  local m = math.max(r, g, b)
  if m > 1.8 then r, g, b = r * 1.8 / m, g * 1.8 / m, b * 1.8 / m end
  local function n(v) return math.floor(v * 1000 + 0.5) / 1000 end
  return ("float4(%s, %s, %s, %s)"):format(n(r), n(g), n(b), a)
end

return function(E)
  local L = require("fx_gen.lib")

  -- 7.6 精緻度 re-review (2026-11-17, design doc "自評"): his peaks drawn as rays with a short light, chips near and far,
  -- and a little silver mist left where the blade passed through (local +X from x0 to x1).
  -- r19f (巡檢 2026-11-17: 7.6 point 7, an ult without residue and ground reads plain): short slash marks multiplied
  -- into the floor on the wave's path, lying flat, the burnt-crack texture squeezed into a strip (textured, never a
  -- soft grey band), fading in after the wave has passed, held 1.5 s, fading out.
  local function slash(name, at, x, y, len, w, deg)
    local r = math.rad(deg)
    return L.emitter({ name = name, comment = ("A slash mark %d x %d cm multiplied into the floor %d cm ahead, %d degrees across the path, fading in after the wave, held 1.5 s."):format(w, len, x, deg),
      material = "gen_dark_quake", life = 1.9, count = 1, at = at, dur = 2.4, face = "axis", sort = -2,
      spawn = { L.pos(x, y, 6), ("Vector Particles.SpriteAlignment = (%s, %s, 0.0);"):format(L.num(math.cos(r)), L.num(math.sin(r))), "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s };"):format(L.num(w), L.num(len), L.S),
        L.color(L.rgb(0.42, 0.42, 0.48, "saturate(Particles.Age / 0.12) * saturate((1.9 - Particles.Age) / 0.3)")) } })
  end
  -- r19g (acceptance-asai-r19f 中 1: the camera-facing mist covered the foe's lower body): silver-white mist lying on the
  -- floor 22 cm up (face ground, round soft puffs), only on the path from him to 150 cm short of the aim point (User.To),
  -- never round the foe; alpha 0.4, 1.0-1.5 s.
  local function flatmist(name, at, n)
    local reach = "max(80.0, length((User.To - Engine.Owner.Position).xy) / User.Scale - 150.0)"
    return L.emitter({ name = name, comment = ("%d puffs of silver-white mist lying on the floor on the path from him to 150 cm short of the aim, 120 -> 200 cm, alpha 0.4, 1.0-1.5 s."):format(n),
      material = "gen_proc_wind_mist", life = { 1.0, 1.5 }, count = n, at = at, dur = 2.4, face = "ground", sort = -1,
      spawn = { ("Position Particles.Position = hlsl { float3(lerp(60.0, %s, frac(Particles.MaterialRandom * 5.3)), (frac(Particles.MaterialRandom * 11.7) - 0.5) * 100.0, 22.0) };"):format(reach),
        "Vector Particles.Velocity = hlsl { float3(lerp(20.0, 50.0, frac(Particles.MaterialRandom * 3.1)), 0.0, 0.0) * User.Scale };",
        "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
      update = { F.SOLVE, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 + Particles.NormalizedAge * 25.0 };",
        ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 200.0, Particles.NormalizedAge) * %s };"):format(L.S),
        L.color("float4(0.82, 0.84, 0.95, 0.4 * " .. F.PULSE .. ")") } })
  end
  -- A peak: a small white core 2 frames (20 % of the rays) inside his rays (F.flare, silver touched with wisteria).
  local PEAK = { 2.4, 2.0, 4.0 } -- r19g (acceptance-asai-r19f 中 2: near-white rays): moonlit silver leaning to his wisteria
  local function peak(sfx, at, x, z, size, k)
    return table.concat({
      F.shape({ name = "NE_Core" .. sfx, comment = ("White core %d cm, 2 frames (7.6: 20 %% of the rays)."):format(math.floor(size * 0.2)), material = "gen_shape_glow", at = at, x = x, z = z, camera = 50,
        life = 0.066, from = size * 0.2, to = size * 0.24, color = rgb(SILVER, F.FADE, 1.2) }),
      F.flare({ name = "NE_Rays" .. sfx, comment = ("Silver rays touched with wisteria %d cm, up in a frame, gone in 3."):format(size), at = at, x = x, z = z, camera = 60, size = size, color = PEAK, k = math.min(k or 0.8, 0.45) }), -- 2026-11-18 (7.6 第 8 條): PEAK × k ≤ 1.8
    })
  end

  -- A flying fang wave, w hero-cm across its path (r14, 2026-11-16 user review: "一刀牙、一刀空牙 not cool enough"; the
  -- thin procedural arcs were gone in a blink, the R barely bigger than the Q). His own blade wave (gen_asai_fang, Grok:
  -- a razor silver edge, wisteria speed streaks) lying flat, its bulge leading, with afterimages trailing behind it;
  -- indigo pressed under it so the silver reads on the bright floor; the clean cut line drawn on the floor behind it
  -- (his signature: the line left after the stroke); wind tearing off both horns; motes and wind left in the world.
  -- o: name, comment, w, k (strength), units (debug radius), ghosts (afterimages), line (cut line width), rot.
  local function fang(o)
    local w, k = o.w, o.k
    -- His texture is 512 px: past about 760 cm (the method's resolution budget) the blade and its afterimages are the
    -- procedural thick crescent, sharp at any size, and his texture is the body's speed streaks at 760 cm in the middle.
    local big = w > 760
    local function blade(name, comment, back, scale, alpha, z)
      if big then
        return F.shape({ name = name, comment = comment .. " (procedural: past the texture's resolution)", material = "gen_shape_crescent_thick", face = "ground", x = -w * (APEX + back), z = z,
          life = 1.0, count = 1, loop = "Infinite", from = w * scale, to = w * scale, rot = ROT, color = rgb(SILVER, ("0.45 * %s"):format(alpha), 1.3 * k) }) -- r18 (acceptance-asai-r17 嚴 1, 嚴 2): the soft thick crescent was the white fog; under half, silver afterimages
      end
      return F.shape({ name = name, comment = comment, material = "gen_asai_fang", face = "ground", x = -w * (FANG_APEX + back), z = z, life = 1.0, count = 1,
        loop = "Infinite", from = w * scale, to = w * scale, rot = o.rot or FANG_ROT, color = ("float4(%s, %s, %s, %s * 0.32)"):format(1.2 * k, 1.2 * k, 1.25 * k, alpha) }) -- r18 (acceptance-asai-r17 嚴 2: its wisteria feathers outweighed the silver edge): 0.7 -> 0.32
    end
    -- r16 (acceptance-asai-r15 嚴 2: soft serrated wisteria feathers, no razor edge; wisteria is his soul's only, the
    -- blade is moonlit silver): a hard silver edge line, the procedural thin crescent, HDR, leading the wave; the
    -- texture under it at 70 % and less bright, a body of speed streaks behind the edge.
    local emitters = {
      F.debug_range(o.units, 1.0, true),
      F.shape({ name = "NE_Edge", comment = ("The razor edge: a hard silver crescent line %d cm across leading the wave (r16)."):format(math.floor(w + 0.5)), material = "gen_shape_crescent", face = "ground",
        x = -w * APEX, z = 64, life = 1.0, count = 1, loop = "Infinite", from = w, to = w, rot = ROT, sort = 2, color = rgb(SILVER, "1.0", 1.7 * math.min(k, 1.0)) }),
      -- r18 (acceptance-asai-r17 嚴 2: the body should read "one silver blade line and a faint silver afterimage"): a second
      -- hard silver line just behind the edge, fainter; wisteria is left to the texture's thin trace at a third.
      F.shape({ name = "NE_Edge2", comment = "A fainter hard silver line 6 % behind the edge: the edge's afterimage (r18).", material = "gen_shape_crescent", face = "ground",
        x = -w * (APEX + 0.06), z = 63, life = 1.0, count = 1, loop = "Infinite", from = w * 0.97, to = w * 0.97, rot = ROT, sort = 2, color = rgb(SILVER, "0.55", 1.3 * math.min(k, 1.0)) }),
      -- r16 (acceptance-asai-r15 中 3: the soft round indigo dragged bruise-blue smudges over the grass): dropped.
      blade("NE_Blade", ("His blade wave %d cm across, flat, its bulge leading at the origin, one particle."):format(math.floor(w + 0.5)), 0, 1.0, "1.0", 62),
    }
    if big then
      emitters[#emitters + 1] = F.shape({ name = "NE_Body", comment = "His blade wave 760 cm in the middle of the huge crescent: its speed streaks and wisteria.", material = "gen_asai_fang", face = "ground",
        x = -760 * FANG_APEX, z = 61, life = 1.0, count = 1, loop = "Infinite", from = 760, to = 760, rot = FANG_ROT, color = ("float4(%s, %s, %s, 0.18)"):format(1.1 * k, 1.1 * k, 1.1 * k) }) -- r16: a fog band at 1.0 (acceptance-asai-r15), halved; r18 (r17 嚴 1): 0.45 -> 0.18
    end
    for i = 1, o.ghosts do
      -- r16: 22 % apart (14 % ran them into one smear), fainter (0.35 / i).
      emitters[#emitters + 1] = blade("NE_Ghost" .. i, ("Afterimage %d of the wave, %d %% behind, fainter."):format(i, math.floor(i * 22)), i * 0.22, 1.0 - i * 0.04, L.num(0.35 / i), 60 - i)
    end
    -- r16 (acceptance-asai-r15 中 2: 2.4 x read as a laser line across the frame): 1.3 x; r18 (acceptance-asai-r17 中 2:
    -- R's 1.3 x still crossed the whole frame): a fixed 320 cm whatever the wave's width, fading back.
    local tail = 320
    emitters[#emitters + 1] = L.emitter({ name = "NE_CutLine", comment = ("The clean cut line %d cm wide drawn on the floor behind the wave, %d cm long, bright at the wave, fading back."):format(o.line, math.floor(tail)),
      material = "gen_shape_streak", life = 0.06, rate = 30, loop = "Infinite", dur = 1.0, face = "axis", sort = -1,
      spawn = { L.pos(-tail * 0.5, 0, 5), "Vector Particles.SpriteAlignment = (1.0, 0.0, 0.0);", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
      update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s };"):format(L.num(math.min(o.line, 24)), L.num(tail), L.S), L.color(rgb(SILVER, "0.6", 1.0 * math.min(k, 1.0))) } })
    for side = -1, 1, 2 do
      emitters[#emitters + 1] = L.emitter({ name = side < 0 and "NE_HornL" or "NE_HornR", comment = "Wind tearing off the horn, streaks thrown out and back.", material = "gen_shape_streak",
        life = { 0.15, 0.25 }, rate = 30 * k, loop = "Infinite", dur = 1.0, face = "velocity", camera = 15,
        spawn = { L.pos(-w * 0.32, side * w * 0.42, 60),
          ("Vector Particles.Velocity = hlsl { float3(-0.6, %s, 0.2) * lerp(500.0, 900.0, Particles.MaterialRandom) * User.Scale };"):format(L.num(side * 0.8)) },
        update = { "Drag(UseLinearDrag = true, Drag = 4.0, IgnoreMass = true);", F.SOLVE,
          ("Vector2 Particles.SpriteSize = hlsl { float2(6.0, %s) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.num(math.min(w * 0.12, 110)), L.S), L.color(rgb(SILVER, F.FADE, 1.1)) } }) -- r16: at most 200 cm (long ones scratched across the foe); r18 (r17 中 2: still 500-600 px across him): 110
    end
    emitters[#emitters + 1] = F.fling({ name = "NE_Wake", comment = "Wind streaks left behind in the world across its width.", rate = 40 * k, loop = "Infinite", world = true, z = 60, radius = w * 0.3, speed = { 20, 80 },
      drag = 2.0, life = { 0.18, 0.28 }, size = { 6, math.min(w * 0.18, 110) }, color = rgb(SILVER, F.FADE, 0.9) }) -- r18: at most 110 cm
    emitters[#emitters + 1] = F.fling({ name = "NE_Motes", comment = "Violet motes left behind in the world.", material = "gen_shape_glow", tumble = 0, rate = 18 * k, loop = "Infinite", world = true, z = 60,
      radius = w * 0.3, speed = { 10, 40 }, drag = 2.0, life = { 0.25, 0.4 }, size = { 14, 14 }, color = rgb(WISTERIA, F.FADE) })
    return L.system({ name = o.name, comment = o.comment, props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" }, loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -50.0, %s, %s, 300.0)"):format(-tail - 300, -w - 300, w + 300, w + 300), emitters = emitters })
  end
  E.b08w_fang = function(_) return fang({ name = "NS_gen_b08w_fang", comment = "B08 一刀．牙 fang wave (redesign 2026-11-13; r14 2026-11-16: his own blade wave): blade wave 450 cm flat, two afterimages, indigo under it, the cut line behind, wind off the horns, wake and motes; loops.",
    w = radius(175) * 2, k = 1.0, units = 175, ghosts = 1, line = 16 }) end -- r16: one afterimage
  E.b08d_fang = function(_) return fang({ name = "NS_gen_b08d_fang", comment = "B08 連牙斷空 fang (redesign 2026-11-13; r14: his own blade wave): one of 18, blade wave 450 cm, one afterimage, lean; loops.",
    w = radius(175) * 2, k = 0.6, units = 175, ghosts = 1, line = 10 }) end

  -- `b08t_sky_fang` (R 一刀．空牙: a huge fang, 1282 hero-cm across, 3000 far). Strength 5, his signature: the same wave,
  -- huge — three afterimages, the floor pressed indigo, a cut line 48 cm wide behind it, a long wake.
  E.b08t_sky_fang = function(_)
    return fang({ name = "NS_gen_b08t_sky_fang", comment = "B08 一刀．空牙 (redesign 2026-11-13; r14 2026-11-16: his own blade wave, huge): blade wave 1282 cm, three afterimages, indigo under it, a 48 cm cut line behind, wind off the horns, long wake; loops.",
      w = radius(500) * 2, k = 1.4, units = 500, ghosts = 2, line = 40 }) -- r16: two afterimages
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08_blade_glow` (as Q, W or R begins, 0.1 s before the stroke: his hand on the hilt). Strength 1: a thin silver
  -- glint drawn across at the hip, 0.15 s, and the smallest flash.
  E.b08_iai_draw = function(_)
    return L.system({
      name = "NS_gen_b08_iai_draw",
      comment = "B08 iai draw (redesign 2026-11-18: the 0.46 sword, glint 240 -> 115 cm, flash 90 -> 50 cm): thin silver glint across at the hip, small flash; 0.2 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 250.0)",
      emitters = {
        F.shape({ name = "NE_Glint", comment = "Thin glint 8 x 115 cm across at the hip, the length of his 0.46 sword (使用者 2026-11-18「縮小遊戲武器」; was 240 for the 0.95 one), 0.15 s.", material = "gen_shape_streak", z = 90, camera = 50, life = 0.15, from = 1.0, to = 1.0,
          w = 8, h = 115, rot = 80, color = rgb(SILVER, F.FADE, 1.3) }),
        F.shape({ name = "NE_Flash", comment = "Flash 50 cm at the hilt.", material = "gen_shape_glow", z = 90, camera = 40, life = 0.1, from = 40, to = 60, color = rgb(SILVER, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08w_hit_sound` / `b08d_hit_sound` (a fang cutting through a unit). Strength 2: one clean stroke — the cut line
  -- 260 cm through it a beat after (0.04 s), a silver flash, four steel chips; 0.3 s.
  E.b08_cut_hit = function(_)
    return L.system({
      name = "NS_gen_b08_cut_hit",
      comment = "B08 fang cuts through (redesign 2026-11-13): silver flash, the cut line a beat after, steel chips; 0.3 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        -- r19 (7.6 re-review): the untextured flash became the peak (core inside silver rays) with a short light.
        peak("Peak", 0, 0, 100, 170, 0.6),
        F.light({ name = "NE_Light", comment = "Silver light 350 cm on the foe, 0.12 s.", z = 70, radius = 350, life = 0.12, color = { 0.8, 0.82, 1.0 }, k = 2.0 }),
        F.shape({ name = "NE_Cut", comment = "Cut line 14 x 260 cm through it, 0.04 s after, held then gone, 0.2 s.", material = "gen_shape_streak", at = 0.04, z = 100, camera = 55,
          life = 0.2, from = 1.0, to = 1.0, w = 14, h = 260, rot = -60, color = rgb(SILVER, F.HOLD, 1.4) }),
        F.fling({ name = "NE_ChipsNear", comment = "5 steel chips 8-24 cm, near and dense.", count = 5, z = 100, radius = 10, speed = { 300, 550 }, drag = 5.0, life = { 0.12, 0.2 }, size = { 8, 24 },
          color = rgb(SILVER, F.FADE, 1.2) }),
        F.fling({ name = "NE_ChipsFar", comment = "2 thin chips 3-7 cm flung far, wandering.", count = 2, z = 100, radius = 10, speed = { 700, 950 }, drag = 3.0, noise = 120, life = { 0.16, 0.26 }, size = { 3, 7 },
          color = rgb(SILVER, F.FADE, 1.0) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08e_mana_burn` (W 一刀．閃瞬: he blinks to the foe and strikes; stun 0.3 s, mana burned and dealt again). Strength
  -- 3: an X of two cut lines, indigo pressed at the core, the burned mana torn up out of it as violet motes; 0.5 s.
  E.b08e_flash_cut = function(_)
    return L.system({
      name = "NS_gen_b08e_flash_cut",
      comment = "B08 一刀．閃瞬 strike (redesign 2026-11-13): X of two cut lines, indigo core, violet mana torn up; 0.5 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 400.0)",
      emitters = {
        F.shape({ name = "NE_Core", comment = "Indigo core 110 cm at the chest, alpha-blended (r2: 170 cm at 0.7 read as a dark disc).", material = "gen_shape_dark", z = 110, camera = 45,
          sort = -1, life = 0.25, from = 100, to = 120, color = L.rgb(INDIGO[1], INDIGO[2], INDIGO[3], "0.45 * " .. F.HOLD) }),
        F.shape({ name = "NE_CutA", comment = "Cut line 16 x 320 cm.", material = "gen_shape_streak", z = 100, camera = 55, life = 0.22, from = 1.0, to = 1.0, w = 16, h = 320, rot = 40,
          color = rgb(SILVER, F.HOLD, 1.5) }),
        F.shape({ name = "NE_CutB", comment = "Crossing cut line 0.05 s later.", material = "gen_shape_streak", at = 0.05, z = 100, camera = 55, life = 0.2, from = 1.0, to = 1.0, w = 16,
          h = 300, rot = -40, color = rgb(SILVER, F.HOLD, 1.5) }),
        -- r19 (7.6 re-review): the untextured flash became the peak with a short light; chips off both ends of the X.
        peak("Peak", 0, 0, 100, 220, 0.7),
        F.light({ name = "NE_Light", comment = "Silver light 450 cm on the foe, 0.15 s.", z = 70, radius = 450, life = 0.15, color = { 0.8, 0.82, 1.0 }, k = 2.5 }),
        F.fling({ name = "NE_ChipsNear", comment = "6 steel chips 8-24 cm, near and dense.", count = 6, z = 100, radius = 20, speed = { 300, 550 }, drag = 5.0, life = { 0.12, 0.2 }, size = { 8, 24 },
          color = rgb(SILVER, F.FADE, 1.2) }),
        F.fling({ name = "NE_ChipsFar", comment = "3 thin chips 3-7 cm flung far, wandering.", count = 3, z = 100, radius = 20, speed = { 700, 950 }, drag = 3.0, noise = 120, life = { 0.16, 0.26 }, size = { 3, 7 },
          color = rgb(SILVER, F.FADE, 1.0) }),
        -- r19g (acceptance-asai-r19f 中 2: the violet-white haze of these motes covered the new peak): 2 frames later,
        -- 14 cm, under half as bright, so the rays read first.
        F.fling({ name = "NE_Mana", comment = "14 violet motes of burned mana torn up, 14 cm, 2 frames after the peak.", material = "gen_shape_glow", tumble = 0, count = 14, at = 0.066, z = 110, radius = 30, speed = { 60, 160 },
          up = 280, drag = 2.0, life = { 0.35, 0.55 }, size = { 14, 14 }, color = rgb(WISTERIA, F.FADE, 0.5) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08r_soul_shield` (活心．魂, 8 s after each ability or item: more attack, less damage taken; stacks). Strength 1:
  -- a violet wisp rising off him now and then and a faint violet breath at the chest. No ring, no shell (it is on him
  -- through every fight).
  E.b08r_soul = function(_)
    return L.system({
      name = "NS_gen_b08r_soul",
      comment = "B08 活心．魂 (redesign 2026-11-13): violet wisps rising off him, faint violet breath at the chest; loops, quiet.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 320.0)",
      emitters = {
        -- 2026-11-16 user review (item 11): the azai crest floating over the head while the buff lasts.
        F.kamon({ clan = "azai", color = { 0.85, 0.88, 1.0 } }),
        F.shape({ name = "NE_Breath", comment = "Violet glow 120 cm at the chest, 2 s each.", material = "gen_shape_glow", z = 110, camera = 25, life = 2.0, rate = 0.8, loop = "Infinite",
          from = 110, to = 130, color = rgb(WISTERIA, "0.45 * " .. F.PULSE) }),
        F.fling({ name = "NE_Wisps", comment = "3 violet wisps a second rising.", rate = 3, loop = "Infinite", shape = "ring", radius = 40, z = 60, speed = { 5, 15 }, up = 220, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 8, 60 }, color = rgb(WISTERIA, F.FADE, 1.2) }),
      },
    })
  end

  -- `b08r_soul_shield_burst` (the moment the soul stacks again). Strength 1: a violet flash and wisps flung out, 0.35 s.
  E.b08r_soul_burst = function(_)
    return L.system({
      name = "NS_gen_b08r_soul_burst",
      comment = "B08 活心．魂 burst (redesign 2026-11-13): violet flash, wisps flung out; 0.35 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 300.0)",
      emitters = {
        -- r19h (acceptance-asai-r19f 中 2: with W he lands by the foe, and this 180 cm untextured violet flash was the
        -- violet-white haze over the new peak): 2 frames later, 110 cm, under half as bright.
        F.shape({ name = "NE_Flash", comment = "Violet flash 110 cm, 2 frames after the cast.", material = "gen_shape_glow", at = 0.066, z = 100, camera = 40, life = 0.12, from = 90, to = 130, color = rgb(WISTERIA, F.FADE, 0.45) }),
        F.fling({ name = "NE_Wisps", comment = "10 wisps flung out.", count = 10, z = 100, radius = 20, speed = { 250, 500 }, up = 80, drag = 3.5, life = { 0.2, 0.32 }, size = { 8, 50 },
          color = rgb(WISTERIA, F.FADE, 1.2) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08d_afterimage` (D 連牙斷空: one of 18 spots round the target, 0.1 s apart, he blinks to each and a fang flies in).
  -- Strength 2, many: an afterimage — a pale silver flash his height, a short cut line, a wisp of violet; 0.3 s.
  E.b08d_afterimage = function(_)
    return L.system({
      name = "NS_gen_b08d_afterimage",
      comment = "B08 連牙斷空 afterimage (redesign 2026-11-13): pale silver flash his height, short cut line, violet wisp; 0.3 s, lean.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        F.shape({ name = "NE_Ghost", comment = "Pale silver flash 90 x 190 cm, his height.", material = "gen_shape_glow", z = 100, camera = 30, life = 0.16, from = 1.0, to = 1.0, w = 90,
          h = 190, color = rgb(SILVER, "0.45 * " .. F.FADE) }), -- r5: 0.6 left white fog blobs round the ring; r9: 0.3 could not be seen
        F.shape({ name = "NE_Cut", comment = "Short cut line 10 x 200 cm.", material = "gen_shape_streak", z = 100, camera = 45, life = 0.12, from = 1.0, to = 1.0, w = 10, h = 200,
          rot = "random", color = rgb(SILVER, F.HOLD, 1.3) }),
        F.fling({ name = "NE_Wisp", comment = "3 violet wisps.", count = 3, z = 100, radius = 20, speed = { 60, 140 }, up = 60, drag = 2.0, life = { 0.2, 0.3 }, size = { 8, 40 },
          color = rgb(WISTERIA, F.FADE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08e_path` (W 一刀．閃瞬: from where he stood, User.To, to the foe; method 7.5 "a dash leaves something along its
  -- path"). Strength 2: the blink is too fast to see, so what is seen is what it left — one clean silver cut line
  -- along the floor from start to foe (F.tracer, 0.06 s, its tail held 0.3 s), five pale afterimages of him along it
  -- fading one after another, violet motes; 0.6 s. The package records `start` before the teleport.
  E.b08e_path = function(_)
    local N = 5
    local t = ("((float(Particles.UniqueID) + 0.5) / %d.0)"):format(N)
    return L.system({
      name = "NS_gen_b08e_path",
      comment = "B08 一刀．閃瞬 path (2026-11-14): a silver cut line from where he stood to the foe, five afterimages along it fading in turn, violet motes; 0.6 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 1.0,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        F.tracer({ name = "NE_Line", comment = "Silver cut line from start to foe in 0.06 s, its tail held 0.3 s.", z = 20, zt = 20, w = 26, head = 70, t = 0.06, lag = 0.3,
          color = rgb(SILVER, "1.0", 1.3), head_color = rgb(SILVER, "1.0", 1.6) }),
        L.emitter({ name = "NE_Ghosts", comment = "5 pale afterimages 90 x 190 cm along the path, fading one after another.", material = "gen_shape_glow", life = 0.45, count = N,
          dur = 1.0, world = true, camera = 25,
          spawn = { ("Position Particles.Position = hlsl { Engine.Owner.Position + (User.To - Engine.Owner.Position) * %s + float3(0.0, 0.0, 100.0) * User.Scale };"):format(t) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(90.0, 190.0) * %s };"):format(L.S),
            L.color(("float4(%s, %s, %s, 0.55 * saturate(1.0 - Particles.NormalizedAge * (2.2 - %s)))"):format(SILVER[1] * 0.45, SILVER[2] * 0.45, SILVER[3] * 0.45, t)) } }), -- ≤ 1.8 (7.6 第 8 條)
        L.emitter({ name = "NE_Motes", comment = "16 violet motes along the path, rising.", material = "gen_shape_glow", life = { 0.35, 0.55 }, count = 16, dur = 1.0, world = true,
          camera = 25,
          spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + (User.To - Engine.Owner.Position) * Particles.MaterialRandom + float3(0.0, 0.0, 60.0) * User.Scale };",
            "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));" },
          update = { F.SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 20.0 * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(WISTERIA, F.FADE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08r_soul_cut` (活心．魂 while it lasts: every attack hits harder, +15; method 7.5 "an attack-modifier skill shows
  -- on the attacks"). Strength 1-2, every attack: a violet cut line crossing the silver one and a small violet flash
  -- on the foe; 0.25 s.
  E.b08r_soul_cut = function(_)
    return L.system({
      name = "NS_gen_b08r_soul_cut",
      comment = "B08 活心．魂 attack (2026-11-14): violet cut line through the foe, small violet flash, wisps; 0.25 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Violet flash 90 cm (r19h: 120 cm at 1.2 hazed over the W peak).", material = "gen_shape_glow", z = 100, camera = 40, life = 0.1, from = 75, to = 105, color = rgb(WISTERIA, F.FADE, 0.6) }),
        F.shape({ name = "NE_Cut", comment = "Violet cut line 12 x 230 cm, 0.03 s after.", material = "gen_shape_streak", at = 0.03, z = 100, camera = 55, life = 0.18, from = 1.0, to = 1.0,
          w = 12, h = 230, rot = 50, color = rgb(WISTERIA, F.HOLD, 1.5) }),
        F.fling({ name = "NE_Wisps", comment = "4 violet wisps.", count = 4, z = 100, radius = 10, speed = { 200, 400 }, up = 60, drag = 4.0, life = { 0.14, 0.22 }, size = { 6, 40 },
          color = rgb(WISTERIA, F.FADE, 1.2) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08_swing` / `b08_strike` (his attack: the family rows fx_swing_asai_nagamasa / fx_strike_asai_nagamasa play
  -- these through `also`). Strength 1: the swing a silver cut from his hand to the foe at chest height (r9); the strike
  -- a silver cut line across the blow at the foe's chest and two chips, 0.2 s.
  E.b08_swing = function(_)
    return L.system({
      name = "NS_gen_b08_swing",
      comment = "B08 attack swing (redesign 2026-11-14, r9): a silver cut from the hand to the foe at chest height, growing forward, over a wisteria glow; 0.18 s late, 0.16 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)", F.TRACER_PROPS[1] },
      dur = 0.4,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        -- r7 (review 2026-11-15): a camera-facing sprite turned by a fixed screen angle pointed up and over the foe, and
        -- the crescent sat over his head. r8: +85 over the hand put it at head height, and it grew both ways from the
        -- middle. r9: the system's Z is the actor's (about the knee: PlayAttackFx puts it at the hand's XY only), so 0
        -- lay on the floor; +60 is the chest, level (no slope: it put the far end on the floor), 0.18 s late (the blade
        -- falls 2-4 frames after the swing event). The cut lies along hand -> foe (face = "axis", lying flat, so its picture on
        -- screen is that way whatever the camera), from the hand to the foe's chest, level.
        L.emitter({ name = "NE_Cut", comment = "Silver cut 22 cm wide from the hand to the foe at chest height, level, growing forward, 0.18 s late, 0.16 s.", material = "gen_shape_streak",
          life = 0.16, count = 1, at = 0.18, dur = 0.4, world = true, face = "axis", camera = 10,
          spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) * clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 320.0 * User.Scale) * 0.5 * saturate(Particles.Age / 0.04) + float3(0.0, 0.0, 60.0) * User.Scale };" },
          update = { "Position Particles.Position = hlsl { float3(0.0, 0.0, 0.0) + Engine.Owner.Position + normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) * clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 320.0 * User.Scale) * 0.5 * saturate(Particles.Age / 0.04) + float3(0.0, 0.0, 60.0) * User.Scale };", "Vector Particles.SpriteAlignment = hlsl { normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) };", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            "Vector2 Particles.SpriteSize = hlsl { float2(22.0 * User.Scale, clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 320.0 * User.Scale) * saturate(Particles.Age / 0.04)) };", L.color(rgb(SILVER, F.FADE, 1.3)) } }),
        L.emitter({ name = "NE_Glow", comment = "Wisteria glow 70 cm wide under the cut, same line, 0.2 s: the cut's air.", material = "gen_shape_glow",
          life = 0.2, count = 1, at = 0.18, dur = 0.4, world = true, face = "axis", camera = 8, sort = -1,
          spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) * clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 320.0 * User.Scale) * 0.5 * saturate(Particles.Age / 0.04) + float3(0.0, 0.0, 60.0) * User.Scale };" },
          update = { "Position Particles.Position = hlsl { float3(0.0, 0.0, 0.0) + Engine.Owner.Position + normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) * clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 320.0 * User.Scale) * 0.5 * saturate(Particles.Age / 0.04) + float3(0.0, 0.0, 60.0) * User.Scale };", "Vector Particles.SpriteAlignment = hlsl { normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) };", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            "Vector2 Particles.SpriteSize = hlsl { float2(70.0 * User.Scale, clamp(length((User.To - Engine.Owner.Position).xy), 60.0 * User.Scale, 320.0 * User.Scale) * saturate(Particles.Age / 0.04)) };", L.color(rgb(WISTERIA, "0.5 * " .. F.FADE, 0.9)) } }),
      },
    })
  end
  E.b08_strike = function(_)
    return L.system({
      name = "NS_gen_b08_strike",
      comment = "B08 attack strike (2026-11-14, r8): silver cut line flat across the blow through the foe, small flash, two chips; 0.2 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)", F.TRACER_PROPS[1] },
      dur = 0.4,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        F.shape({ name = "NE_Flash", comment = "Silver flash 60 cm at the chest, 0.1 s late: after the blade line (r10; r11: at 100 it sat on the helmet).", material = "gen_shape_glow", at = 0.1, z = 60, camera = 40, life = 0.08, from = 50, to = 65, color = rgb(SILVER, F.FADE) }),
        -- r8 (review 2026-11-15): a fixed screen angle (-55) crossed the swing as a second, unrelated cut. Now flat along
        -- the blow (User.To lies 100 cm past the foe, away from the attacker), turned 20 deg across it (r9: 60 read as a
        -- second cut), 130 cm, at the chest (+60: the system's Z is the actor's, about the knee). r10: 0.12 s late, after the blade line.
        L.emitter({ name = "NE_Cut", comment = "Silver cut 10 x 130 cm through the foe's chest, flat, 20 deg across the blow (r9: 60 deg on the floor read as a second cut).", material = "gen_shape_streak", life = 0.15, count = 1, at = 0.12,
          dur = 0.4, world = true, face = "axis", camera = 15,
          spawn = { "Position Particles.Position = hlsl { Engine.Owner.Position + float3(0.0, 0.0, 60.0) * User.Scale };" },
          update = { "Vector Particles.SpriteAlignment = hlsl { normalize(normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)) * 0.94 + float3(-normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)).y, normalize(float3((User.To - Engine.Owner.Position).xy, 0.0) + float3(0.001, 0.0, 0.0)).x, 0.0) * 0.34) };", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);",
            "Vector2 Particles.SpriteSize = hlsl { float2(10.0, 130.0) * User.Scale };", L.color(rgb(SILVER, F.HOLD, 1.3)) } }),
        F.fling({ name = "NE_Chips", comment = "2 steel chips at the chest.", count = 2, at = 0.1, z = 60, radius = 8, speed = { 300, 500 }, drag = 5.0, life = { 0.1, 0.16 }, size = { 5, 30 },
          color = rgb(SILVER, F.FADE, 1.2) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08t_draw` (R 一刀．空牙, the moment he draws: the ult's signature picture; User.To = the aim point, so +X faces it).
  -- Strength 5: the floor pressed indigo ahead of him, a huge silver crescent drawn across the aim 400 -> 1100 cm in
  -- 0.12 s, a violet one behind it, a white flash at the hilt, wind streaks blown forward; 0.6 s.
  E.b08t_draw = function(_)
    return L.system({
      name = "NS_gen_b08t_draw",
      comment = "B08 一刀．空牙 draw (2026-11-14; r14 2026-11-16: the iai line; r19 2026-11-17 7.6: rays, light, shimmer): indigo floor ahead, a white iai line across the aim, his blade wave flaring, huge silver crescent drawn across the aim, violet echo, white flash, wind blown forward; 0.6 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)", "Position To = (400.0, 0.0, 0.0)" },
      dur = 2.2,
      bounds = "box(-800.0, -800.0, -50.0, 1400.0, 800.0, 500.0)",
      emitters = {
        F.dark({ name = "NE_Shade", comment = "Indigo pressed 900 cm ahead of him, 0.5 s.", x = 300, from = 800, to = 950, life = 0.5, alpha = 0.5, rgb = INDIGO }),
        -- r5 (review 2026-11-15): the draw's two crescents with the fang's two read as a row of concentric arcs; the
        -- crescent is the fang's alone.
        -- r19 (7.6 re-review): the untextured flash became the peak, a white core 2 frames inside silver rays; a moonlit
        -- light low ahead, the air shaken round the hilt.
        peak("", 0, 90, 100, 320, 0.8),
        F.light({ name = "NE_Light", comment = "Moonlit silver light 900 cm, low (z 60) ahead of him so the foe is lit, 0.25 s.", x = 300, z = 60, radius = 900, life = 0.25, color = { 0.8, 0.82, 1.0 }, k = 4.0 }),
        F.shape({ name = "NE_Heat", comment = "The air shaken round the hilt (inner 0.55 masked), 120 -> 260 cm, 0.2 s.", material = "gen_distort_ring", x = 90, z = 100, life = 0.2, count = 1,
          from = 120, to = 260, ease = "out", camera = 20, color = "float4(1.0, 1.0, 1.0, " .. F.PULSE .. ")" }),
        -- r19-r19d (self-check): a floor scar along the aim read as a grey band through the foe to the frame edge, the
        -- dust and mist as white puffs over both men's feet. r19f (巡檢: an ult needs its ground and residue, done so they
        -- read): three short slash marks on the path, silver shavings falling; r19g: the mist lies on the floor, short of the foe.
        slash("NE_SlashA", 0.12, 320, -40, 320, 34, 28),
        slash("NE_SlashB", 0.16, 520, 50, 260, 28, -32),
        slash("NE_SlashC", 0.2, 700, -20, 220, 22, 20),
        flatmist("NE_MistFlat", 0.15, 8),
        F.fling({ name = "NE_Shavings", comment = "10 silver shavings 4-12 cm falling slowly along the path after the wave, turning.", material = "gen_shape_glow", tumble = 200, count = 10, at = 0.15,
          x = 450, z = 120, radius = 250, speed = { 10, 40 }, drag = 1.0, gravity = 120, life = { 0.8, 1.2 }, size = { 4, 12 }, color = rgb(SILVER, F.FADE, 1.1), dur = 2.4 }),
        -- r14 (2026-11-16 user review: 一刀．空牙 not cool enough): the iai flash, one white line 1400 cm across the aim in
        -- front of him, 0.12 s, the instant the blade is out; his blade wave flaring at the hilt.
        L.emitter({ name = "NE_Iai", comment = "One white iai line 14 x 520 cm across the aim at the waist, 150 cm ahead, flat, 0.12 s (r18, acceptance-asai-r17 嚴 1: 1400 cm ran top to bottom of the frame).", material = "gen_shape_streak", life = 0.12, count = 1, dur = 1.0,
          face = "axis", camera = 30, spawn = { L.pos(150, 0, 90), "Vector Particles.SpriteAlignment = (0.0, 1.0, 0.0);", "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(14.0, 520.0 * (0.6 + 0.4 * Particles.NormalizedAge)) * %s };"):format(L.S), L.color(rgb(SILVER, F.HOLD, 1.3)) } }),
        F.shape({ name = "NE_Flare", comment = "His blade wave 240 cm flaring flat 300 cm ahead of the hilt, 0.15 s, 30 % (r16: 500 at the hilt at 1.6 whited him out; r18, acceptance-asai-r17 嚴 1: 420 at 60 % still washed both of them white).", material = "gen_asai_fang", face = "ground", x = 300, z = 80, life = 0.15, from = 180, to = 240,
          rot = FANG_ROT, ease = "out", color = ("float4(1.0, 1.0, 1.05, 0.3 * %s)"):format(F.FADE) }),
        L.emitter({ name = "NE_Wind", comment = "16 wind streaks blown forward in a 12-degree cone (r2: 24 in 25 degrees scattered up the screen).", material = "gen_shape_streak",
          life = { 0.12, 0.2 }, count = 16, dur = 1.0, face = "velocity", camera = 20,
          spawn = { L.pos(60, 0, 70), "ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = 120.0);",
            "AddVelocity(VelocityMode = InCone, RandomnessMode = SimulationDefaults, ConeAngleMode = Degrees, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = 1500.0, Maximum = 2600.0), ConeAxis = (1.0, 0.0, 0.0), ConeAngle = 12.0);" },
          update = { "Drag(UseLinearDrag = true, Drag = 5.0, IgnoreMass = true);", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(6.0, 100.0) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.S), L.color(rgb(SILVER, F.FADE, 1.0)) } }), -- r18: 180 -> 100 cm
      },
    })
  end

  -- `b08t_hit` (R 空牙 cutting through a foe). Strength 3: a long silver cut line 420 cm, a violet one crossing, indigo
  -- core, flash; 0.4 s.
  E.b08t_hit = function(_)
    return L.system({
      name = "NS_gen_b08t_hit",
      comment = "B08 一刀．空牙 hit (2026-11-14): long silver cut line, violet crossing line, indigo core, flash; 0.4 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      dur = 2.2,
      bounds = "box(-300.0, -300.0, -20.0, 300.0, 300.0, 400.0)",
      emitters = {
        F.shape({ name = "NE_Core", comment = "Indigo core 200 cm.", material = "gen_shape_dark", z = 100, camera = 30, sort = -1, life = 0.25, from = 180, to = 220,
          color = L.rgb(INDIGO[1], INDIGO[2], INDIGO[3], "0.7 * " .. F.HOLD) }),
        -- r19 (7.6 re-review): the untextured flash became the peak; a short light on the foe; chips near and far. r19g
        -- (acceptance-asai-r19f 中 1): no mist at the foe (it covered his lower body).
        peak("Peak", 0, 0, 100, 260, 0.7), -- NE_CorePeak: NE_Core is the indigo core
        F.light({ name = "NE_Light", comment = "Silver light 500 cm on the foe, 0.15 s.", z = 70, radius = 500, life = 0.15, color = { 0.8, 0.82, 1.0 }, k = 3.0 }),
        F.fling({ name = "NE_ChipsNear", comment = "8 steel chips 6-20 cm, near and dense, stretched along their flight.", count = 8, z = 100, radius = 15, speed = { 250, 500 }, drag = 5.0,
          life = { 0.12, 0.2 }, size = { 6, 20 }, color = rgb(SILVER, F.FADE, 1.2) }),
        F.fling({ name = "NE_ChipsFar", comment = "3 thin chips 4-8 cm flung far, wandering.", count = 3, z = 100, radius = 15, speed = { 700, 1000 }, drag = 3.0, noise = 120,
          life = { 0.18, 0.28 }, size = { 4, 8 }, color = rgb(SILVER, F.FADE, 1.0) }),
        F.shape({ name = "NE_Cut", comment = "Silver cut line 18 x 420 cm.", material = "gen_shape_streak", z = 100, camera = 55, life = 0.25, from = 1.0, to = 1.0, w = 18, h = 420, rot = 75,
          color = rgb(SILVER, F.HOLD, 1.6) }),
        F.shape({ name = "NE_CutV", comment = "Violet line crossing it, 0.04 s after.", material = "gen_shape_streak", at = 0.04, z = 100, camera = 55, life = 0.2, from = 1.0, to = 1.0, w = 12,
          h = 300, rot = 15, color = rgb(WISTERIA, F.HOLD, 1.4) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08_sheathe` (the 0.1 s lock after 一刀．牙 and 一刀．閃瞬: he sheathes the blade). 2026-11-14: not the shared buff
  -- chevrons. Strength 1: one small silver glint at the hip and a click of light; the status is gone in 0.1 s, so the
  -- system lives on its own 0.25 s (it loops only while the status lasts).
  E.b08_sheathe = function(_)
    return L.system({
      name = "NS_gen_b08_sheathe",
      comment = "B08 收刀 (2026-11-14): one small silver glint at the hip, a short streak along the scabbard; 0.25 s.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 220.0)",
      emitters = {
        F.shape({ name = "NE_Glint", comment = "Small silver glint 60 cm at the hip, once.", material = "gen_shape_shard", y = 25, z = 90, camera = 50, count = 1, life = 0.18,
          from = 60, to = 30, w = 0.5, rot = 45, color = rgb(SILVER, F.FADE, 1.3) }),
        F.shape({ name = "NE_Streak", comment = "Short streak 8 x 120 cm along the scabbard, once.", material = "gen_shape_streak", y = 25, z = 85, camera = 45, count = 1, life = 0.12,
          from = 1.0, to = 1.0, w = 8, h = 120, rot = 100, color = rgb(SILVER, F.FADE, 1.2) }),
      },
    })
  end

  -- `b08d_veil` (連牙斷空: 2.2 s untouchable while he blinks round the ring). Strength 2: a wisteria glow, silver cut
  -- lines and violet motes on his body; loops while it lasts. No ring, no chevrons.
  E.b08d_veil = function(_)
    -- r7 (review 2026-11-15): on the actor it lay beside him while he blinked (the model trails the actor), a dark puddle
    -- on the floor. Now every layer is spawned on his skinned body (L.ON_BODY), so it is on the model he is seen as.
    local function body(o)
      return L.emitter({ name = o.name, comment = o.comment, material = o.material, life = o.life, rate = o.rate, loop = "Infinite", gpu = true,
        camera = o.camera or 25, sort = o.sort,
        spawn = { L.ON_BODY, o.vel or "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 40.0));", o.spin or "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
        update = { F.SOLVE, o.size, L.color(o.color) } })
    end
    return L.system({
      name = "NS_gen_b08d_veil",
      comment = "B08 連牙斷空 untouchable (redesign 2026-11-14, r12): a wisteria glow, silver cut lines and violet motes all on his skinned body; loops.",
      props = { "Color Tint = (0.85, 0.85, 1.0, 1.0)", L.BODY_MESH },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -50.0, 400.0, 400.0, 400.0)",
      emitters = {
        -- r12 (review 2026-11-15): three tries at an indigo shade (a soft disc, the smoke sheet, a big disc in front) never
        -- darkened him; the dark particles stayed as grey smudges where he blinked from. Dropped: the veil is the wisteria
        -- glow, the cut lines and the motes on his body (the indigo "half gone" waits on a model-material darkening).
        body({ name = "NE_Glow", comment = "40 wisteria glows a second on his body, 50 cm, 0.12 s.", material = "gen_shape_glow", life = 0.12, rate = 40, camera = 30,
          size = ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 50.0) * lerp(1.0, 0.6, Particles.NormalizedAge) * %s };"):format(L.S),
          color = rgb(WISTERIA, F.FADE, 0.9) }),
        body({ name = "NE_Cut", comment = "6 silver cut lines a second through his body, 12 x 200 cm: the blade never resting.", material = "gen_shape_streak", life = 0.1, rate = 6, camera = 45,
          vel = "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 0.0));",
          size = ("Vector2 Particles.SpriteSize = hlsl { float2(12.0, 200.0) * %s };"):format(L.S), color = rgb(SILVER, F.HOLD, 1.4) }),
        body({ name = "NE_Motes", comment = "20 violet motes a second peeling off his body, rising.", material = "gen_shape_glow", life = 0.4, rate = 20, camera = 30,
          vel = "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 120.0));",
          size = ("Vector2 Particles.SpriteSize = hlsl { float2(14.0, 14.0) * %s };"):format(L.S), color = rgb(WISTERIA, F.FADE, 1.3) }),
      },
    })
  end
end
