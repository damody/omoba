-- HDR check for generated effect systems (method 7.6 rule 8): the final colour of every particle is the colour
-- expression times the tint the system is played with (the ini EffectTint of the cues that use it, else the
-- system's own Color Tint, else white) times every coefficient, so a channel over 1.8 burns to white on screen.
-- Niagara lights (emitters that set Particles.LightRadius) are left out: their colour is a light intensity.
--
-- M.scan(text, tints) -> worst channel of one .dfs text.
-- M.ini_tints(ini_text) -> { system = { {r, g, b}, ... } } from DefaultGame.ini cue rows.
-- M.LIMIT = 1.8.
-- M.cap(text, tints) -> the text with every colour over the limit scaled down whole, for the heroes in M.CAPPED.
local M = {}

M.LIMIT = 1.8

-- Heroes whose systems fx_gen.lua builds through M.cap (HDR fix batches, 2026-11-18): 阿松 a34, 長宗我部親泰 c10,
-- 大友宗麟 c12, 柳生宗矩 c24, 上杉謙信 b32, 阿市 c17 (batches 1-2). Each one also leaves KNOWN_OVER in tests/fx_gen_test.lua.
M.CAPPED = { a34 = true, c10 = true, c12 = true, c24 = true, b32 = true, c17 = true,
  -- batch 3: 立花誾千代 c09, 立花宗茂 c11, 龍造寺隆信 c13.
  c09 = true, c11 = true, c13 = true,
  -- batch 4: 果心居士 c16, 長宗我部元親 c20, 宮本武藏 c21.
  c16 = true, c20 = true, c21 = true,
  -- batch 5: 小早川隆景 c18, 松姬 c19, 加藤清正 c23, 茶茶 c25.
  c18 = true, c19 = true, c23 = true, c25 = true,
  -- batch 6 (batch111): 最上義姬 b33, 武田勝賴 b34, 上泉信綱 b35, 直江兼續 b36.
  b33 = true, b34 = true, b35 = true, b36 = true,
  -- batch 7 (batch112): 明智光秀 c01, 明智秀滿 c02, 島津義弘 c03, 出雲阿國 c04.
  c01 = true, c02 = true, c03 = true, c04 = true,
  -- batch 8 (batch113): 前田慶次 c05, 石川五右衛門 c06, 立花道雪 c07, 加藤段藏 c08, 齋藤義龍 c14.
  c05 = true, c06 = true, c07 = true, c08 = true, c14 = true,
  -- 2026-12-20 procedural single-texture redesign: 本多忠勝 a07, 雜賀孫市 b01, 伊達政宗 b04.
  a07 = true, b01 = true, b04 = true }

-- Shared systems (not one hero's) built through M.cap, checked by name in tests/fx_gen_test.lua: the silence look
-- (batch107; fx_silence, a15w_seal and a35e_seal_flame all play it, each in its own tint).
M.CAPPED_SYSTEMS = { NS_gen_silence = true,
  -- 2026-12-20 Section 3 shared global VFX redesign (effects_shared.lua): all 19 shared systems capped <= 1.8.
  NS_gen_fx_hit = true, NS_gen_fx_impact_ring = true, NS_gen_fx_crit = true, NS_gen_aura_motes = true,
  NS_gen_slow = true, NS_gen_stun = true, NS_gen_root = true, NS_gen_disarm = true,
  NS_gen_magic_immune = true, NS_gen_invulnerable = true, NS_gen_invis = true, NS_gen_invis_enter = true,
  NS_gen_invis_exit = true, NS_gen_spell_hint = true, NS_gen_spell_hint_self = true, NS_gen_heal = true,
  NS_gen_mana = true, NS_gen_level_up = true, NS_gen_fx_death = true, NS_gen_fx_respawn = true,
  NS_gen_knockback_land = true,
  -- batch114: the placeholder fixes of heroes not yet in CAPPED (酒井 a05, 森蘭丸 a31, 柴田 a27, 織田 a25, 片倉 b14, 菊姬 b11, 秋山 b24).
  NS_gen_a05w_surge = true, NS_gen_a31t_loose = true, NS_gen_a27r_windup = true,
  NS_gen_a25r_windup = true, NS_gen_b14r_windup = true, NS_gen_b11t_windup = true, NS_gen_b24r_resonance = true,
  -- batch115: 仙石 a22, 秀吉 a28, 蘭丸 a31, 瀧川 a32, 本多正信 a33, 三好 b10, the brave ring item.
  NS_gen_a22w_spinup = true, NS_gen_a28r_beckon = true, NS_gen_a31w_volley = true, NS_gen_a32w_takeoff = true,
  NS_gen_a33t_order = true, NS_gen_b10e_hit = true, NS_gen_b10w_haunt = true, NS_gen_item_brave_ring = true,
  -- batch116 (2026-12-26): the item states and the serpent of 毛利 b28, whose files were already built to the limit.
  NS_gen_b28t_serpent = true, NS_gen_item_burn_armor = true, NS_gen_item_darkarmor = true, NS_gen_item_fubuki_armor = true,
  NS_gen_item_immune = true, NS_gen_item_jitte_shield = true, NS_gen_item_meiso_regen = true, NS_gen_item_minion_buff = true,
  NS_gen_item_phys_amp = true, NS_gen_item_sake = true, NS_gen_item_silver_aura = true, NS_gen_item_wine = true,
  NS_gen_item_zimbabwe = true }

local function lead(expr)
  local first, rest = expr:match("^%s*([%d%.]+)(.*)$")
  local v = first and tonumber(first)
  if not v then return nil end
  while true do
    local k, more = rest:match("^%s*%*%s*([%d%.]+)(.*)$")
    if not k or not tonumber(k) then break end
    v, rest = v * tonumber(k), more
  end
  return v
end

-- The first three top-level arguments of a float4(...) argument list.
local function args(list)
  local parts, depth, cur = {}, 0, {}
  for ch in list:gmatch(".") do
    if ch == "," and depth == 0 then
      parts[#parts + 1] = table.concat(cur); cur = {}
    else
      if ch == "(" then depth = depth + 1 elseif ch == ")" then depth = depth - 1 end
      cur[#cur + 1] = ch
    end
  end
  parts[#parts + 1] = table.concat(cur)
  return parts
end

-- One channel's value: User.Tint.x * k with the strongest tint, else the leading literal product, else nil.
function M.channel(part, i, tints)
  local k = part:match("^%s*User%.Tint%.[rgb]%s*%*%s*([%d%.]+)")
  if k and tonumber(k) then
    local v = 0.0
    for _, c in ipairs(tints) do v = math.max(v, c[i] * tonumber(k)) end
    return v
  end
  return lead(part)
end

function M.ini_tints(ini)
  local t = {}
  for sys, r, g, b in ini:gmatch('%("[%w_]+",%(Effect="[^"]*/(NS_gen_[%w_]+)%.[^"]*",EffectTint=%(R=([%d%.]+),G=([%d%.]+),B=([%d%.]+)') do
    t[sys] = t[sys] or {}
    table.insert(t[sys], { tonumber(r), tonumber(g), tonumber(b) })
  end
  return t
end

function M.scan(text, tints)
  if not tints then
    local r, g, b = text:match("Color Tint = %(([%d%.]+), ([%d%.]+), ([%d%.]+)")
    tints = { r and { tonumber(r), tonumber(g), tonumber(b) } or { 1.0, 1.0, 1.0 } }
  end
  local worst = 0.0
  -- Split on emitters: the text before the first one is the system header.
  local blocks, start = {}, 1
  while true do
    local s = text:find("Emitter NE_", start + 1, true)
    blocks[#blocks + 1] = text:sub(start, (s or 0) - 1)
    if not s then break end
    start = s
  end
  for _, block in ipairs(blocks) do
    if not block:find("LightRadius", 1, true) then
      for list in block:gmatch("Particles%.Color = hlsl { float4%(([^\n]*)%) };") do
        local parts = args(list)
        for i = 1, 3 do
          local part = parts[i]
          if part then
            local v = M.channel(part, i, tints)
            if v and v > worst then worst = v end
          end
        end
      end
    end
  end
  return worst
end

local function fmt(v)
  local t = ("%.4f"):format(v):gsub("0+$", "")
  if t:sub(-1) == "." then t = t .. "0" end
  return t
end

-- M.cap(text, tints) -> text with every particle colour over the limit scaled down as a whole (all three channels by
-- the same factor, so the hue stays and nothing turns grey) until its strongest channel is M.LIMIT. A channel is
-- "User.Tint.x * k" (k scaled), a leading literal product (the product scaled) or any other expression (multiplied).
function M.cap(text, tints)
  if not tints then
    local r, g, b = text:match("Color Tint = %(([%d%.]+), ([%d%.]+), ([%d%.]+)")
    tints = { r and { tonumber(r), tonumber(g), tonumber(b) } or { 1.0, 1.0, 1.0 } }
  end
  local out, start = {}, 1
  while true do
    local s = text:find("Emitter NE_", start + 1, true)
    local block = text:sub(start, (s or 0) - 1)
    if not block:find("LightRadius", 1, true) then
      block = block:gsub("(Particles%.Color = hlsl { float4%()([^\n]*)(%) };)", function(head, list, tail)
        local parts = args(list)
        if #parts < 4 then return nil end
        local worst = 0.0
        for i = 1, 3 do
          local v = M.channel(parts[i], i, tints)
          if v and v > worst then worst = v end
        end
        if worst <= M.LIMIT + 1e-9 then return nil end
        local f = M.LIMIT / worst
        for i = 1, 3 do
          local part = parts[i]
          local pre, k, rest = part:match("^(%s*User%.Tint%.[rgb]%s*%*%s*)([%d%.]+)(.*)$")
          if k and tonumber(k) then
            parts[i] = pre .. fmt(tonumber(k) * f) .. rest
          else
            local sp, lit, more = part:match("^(%s*)([%d%.]+)(.*)$")
            if lit and tonumber(lit) then
              local v = tonumber(lit)
              while true do
                local k2, tail2 = more:match("^%s*%*%s*([%d%.]+)(.*)$")
                if not k2 or not tonumber(k2) then break end
                v, more = v * tonumber(k2), tail2
              end
              parts[i] = sp .. fmt(v * f) .. more
            else
              parts[i] = " " .. fmt(f) .. " * (" .. part:gsub("^%s+", "") .. ")"
            end
          end
        end
        return head .. table.concat(parts, ",") .. tail
      end)
    end
    out[#out + 1] = block
    if not s then break end
    start = s
  end
  return table.concat(out)
end

return M
