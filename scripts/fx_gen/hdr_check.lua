-- HDR check for generated effect systems (method 7.6 rule 8): the final colour of every particle is the colour
-- expression times the tint the system is played with (the ini EffectTint of the cues that use it, else the
-- system's own Color Tint, else white) times every coefficient, so a channel over 1.8 burns to white on screen.
-- Niagara lights (emitters that set Particles.LightRadius) are left out: their colour is a light intensity.
--
-- M.scan(text, tints) -> worst channel of one .dfs text.
-- M.ini_tints(ini_text) -> { system = { {r, g, b}, ... } } from DefaultGame.ini cue rows.
-- M.LIMIT = 1.8.
local M = {}

M.LIMIT = 1.8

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
            local k = part:match("^%s*User%.Tint%.[rgb]%s*%*%s*([%d%.]+)")
            local v
            if k and tonumber(k) then
              v = 0.0
              for _, c in ipairs(tints) do v = math.max(v, c[i] * tonumber(k)) end
            else
              v = lead(part)
            end
            if v and v > worst then worst = v end
          end
        end
      end
    end
  end
  return worst
end

return M
