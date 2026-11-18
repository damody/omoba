-- Each redesigned hero's own cast look (2026-11-15). The front end plays the shared `cast` cue on every ability cast;
-- since the 2026-11-15 VFX redesign it first looks up `cast_<ability id>`, then `cast_<hero code>` (OmUnitActor.cpp
-- CatalogCue). The shared NS_gen_cast — a grey-blue column, white streaks rising and a cyan ring — clashed with every
-- hero's palette (review of 本多, 伊達, 雜賀, 謙信, 淺井). A hero's cast is small, strength 1: the ability's own effect is
-- the picture. A glint at the hands in the hero's main colour, a soft flash and a few motes of the accent; 0.3 s.
local F = require("fx_gen.forms")

local function rgb(c, a, k) k = (k or 1.0) * 0.6 return ("float4(%s, %s, %s, %s)"):format(c[1] * k, c[2] * k, c[3] * k, a) end

-- 2026-11-18 (7.6 第 8 條: every channel ≤ about 1.8, white and silver included): a hero marked `cap` has its main and
-- accent scaled down as a whole (hue kept) so their brightest use here (k 1.1) stays at 1.8. Heroes are moved onto it as
-- they are re-reviewed; the rest are unchanged.
local function capped(c)
  local m = math.max(c[1], c[2], c[3]) * 0.6 * 1.1
  if m <= 1.8 then return c end
  local s = 1.8 / m
  return { c[1] * s, c[2] * s, c[3] * s }
end

-- code: hero code (a07), main, accent: colours, name: hero.
local HEROES = {
  { code = "a07", hero = "本多忠勝", main = { 4.0, 0.3, 0.15 }, accent = { 4.0, 2.2, 1.6 }, cap = true }, -- 2026-11-18: ≤ 1.8
  { code = "b04", hero = "伊達政宗", main = { 4.0, 1.4, 0.25 }, accent = { 4.0, 2.8, 0.6 }, cap = true }, -- 2026-11-18: ≤ 1.8
  { code = "b01", hero = "雜賀孫市", main = { 4.0, 2.4, 0.9 }, accent = { 4.0, 1.2, 0.3 }, cap = true }, -- 2026-11-18: ≤ 1.8
  -- 謙信 (r8 review 2026-11-15): his direction card forbids the four-point star, and after Q / W's teleport the glint
  -- stood over the foe's head. chips: no glint, a few ice chips; his ice is darker (r4: 2-4 read white).
  { code = "b32", hero = "上杉謙信", main = { 0.9, 1.4, 2.1 }, accent = { 1.7, 1.95, 2.2 }, chips = true },
  { code = "b29", hero = "村上義清", main = { 4.0, 1.6, 0.35 }, accent = { 3.2, 0.4, 0.15 } },
  -- 阿市 (r4 review 2026-11-15): her break and E lost their four-point stars; the cast glint goes too.
  { code = "c17", hero = "阿市", main = { 4.0, 1.9, 2.7 }, accent = { 4.0, 3.1, 1.6 }, chips = true },
  -- 玉子 (redesign 2026-11-15): gold-white starlight, amethyst motes; no glint (her four-point glint is kept for hits).
  { code = "c15", hero = "玉子", main = { 4.0, 3.2, 1.7 }, accent = { 2.4, 1.1, 4.0 }, chips = true, cap = true }, -- 2026-11-18: ≤ 1.8
  -- 稻姬 (redesign 2026-11-16): jade-white wind, deep jade; no glint.
  { code = "a02", hero = "稻姬", main = { 2.4, 3.8, 3.0 }, accent = { 1.0, 3.2, 2.0 }, chips = true },
  { code = "b08", hero = "淺井長政", main = { 3.6, 3.8, 4.0 }, accent = { 2.6, 1.5, 4.0 }, cap = true }, -- 2026-11-18: silver ≤ 1.8
  { code = "b06", hero = "真田幸村", main = { 4.0, 0.35, 0.12 }, accent = { 4.0, 2.7, 0.7 }, cap = true }, -- 2026-11-18: ≤ 1.8
  -- 佐佐木 (redesign 2026-11-16): his card forbids the star burst; plain: the soft asagi flash and night-blue motes only.
  { code = "c22", hero = "佐佐木小次郎", main = { 1.2, 2.4, 3.4 }, accent = { 0.6, 1.0, 2.6 }, plain = true },
  -- 阿松 (redesign 2026-11-16): snow white, pale cyan motes; plain (no star: her card forbids the four-point star).
  { code = "a34", hero = "阿松", main = { 2.4, 2.8, 3.2 }, accent = { 0.6, 0.95, 1.2 }, plain = true },
}

return function(E)
  local L = require("fx_gen.lib")
  for _, h in ipairs(HEROES) do
    if h.cap then h = { code = h.code, hero = h.hero, main = capped(h.main), accent = capped(h.accent), chips = h.chips } end
    E["cast_" .. h.code] = function(_)
      return L.system({
        name = "NS_gen_cast_" .. h.code,
        comment = ("%s cast (2026-11-15): a small glint at the hands in his own colour, a soft flash, a few accent motes; 0.3 s. Replaces the shared cast look."):format(h.hero),
        props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)" },
        dur = 0.6,
        bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 250.0)",
        emitters = {
          F.shape({ name = "NE_Flash", comment = "Soft flash 110 cm at the hands.", material = "gen_shape_glow", x = 30, z = 100, camera = 40, life = 0.12, from = 90, to = 130,
            color = rgb(h.main, F.FADE, 0.6) }),
          h.plain and "" or h.chips and F.fling({ name = "NE_Chips", comment = "4 ice chips 10-22 cm off the hands (no glint).", material = "gen_shape_shard", count = 4, x = 30, z = 100, radius = 10,
            speed = { 120, 240 }, up = 60, drag = 2.0, gravity = 600, tumble = 300, keep = true, life = { 0.2, 0.3 }, size = { 10, 22 }, color = rgb(h.main, F.FADE, 1.0) }) or
          F.shape({ name = "NE_GlintV", comment = "Four-point glint 70 cm, upright arm.", material = "gen_shape_shard", x = 30, z = 100, camera = 50, life = 0.12, from = 70, to = 40,
            w = 0.35, rot = 90, color = rgb(h.main, F.FADE, 1.1) }),
          (h.chips or h.plain) and "" or F.shape({ name = "NE_GlintH", comment = "Its crossing arm.", material = "gen_shape_shard", x = 30, z = 100, camera = 50, life = 0.12, from = 55, to = 30, w = 0.35, rot = 0,
            color = rgb(h.main, F.FADE, 1.1) }),
          F.fling({ name = "NE_Motes", comment = "5 accent motes.", count = 5, x = 30, z = 100, radius = 15, speed = { 80, 200 }, up = 60, drag = 3.0, life = { 0.2, 0.3 }, size = { 5, 20 },
            color = rgb(h.accent, F.FADE) }),
        },
      })
    end
  end

  -- 伊達 R 種子島 (r10 review 2026-11-15): the hero cast's gold glint landed on his head and stole the ult's start
  -- picture (b04t_awake). cast_<ability id> is looked up first: a faint orange glow at the waist only, no glint.
  E.cast_b04_tanegashima = function(_)
    return L.system({
      name = "NS_gen_cast_b04_tanegashima",
      comment = "伊達政宗 R cast (2026-11-15): a faint orange glow at the waist only, so b04t_awake is the one picture; 0.1 s.",
      props = { "Color Tint = (1.0, 1.0, 1.0, 1.0)" },
      dur = 0.4,
      bounds = "box(-100.0, -100.0, -20.0, 100.0, 100.0, 200.0)",
      emitters = {
        F.shape({ name = "NE_Glow", comment = "Faint orange glow 60 cm at the waist, 0.1 s.", material = "gen_shape_glow", z = 55, camera = 30, life = 0.1, from = 50, to = 60,
          color = rgb({ 1.2, 0.35, 0.05 }, "0.5 * " .. F.FADE) }),
      },
    })
  end
end
