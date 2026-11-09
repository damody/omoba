-- Effects that get in each other's way on one unit (vfx inventory, batch 12): in a recorded run, the cues that start on
-- the same unit in the same rendered frame, with the system and tint each one's CueOverrides row gives.
--
--   tools\lua\lua.exe scripts\fx_overlap_check.lua --log RUN\p1\ue-p1.log [--ini omfue\Config\DefaultGame.ini] [--hero NAME]
--
-- Flags per frame and unit:
--   same_system  two cues draw the same Niagara system at once: one blob where two effects were meant.
--   hue_clash    two cues from different sources (a shared cue such as the generic cast `cast`, a status look `fx_*`, or
--                another ability's prefix) in near the same colour (hue within 25 degrees, both saturated): the shared one
--                blurs the skill's own look. Layers of one ability (same prefix, e.g. b26e_) sharing a colour are its theme.
--   pale_stack   two near-white tints from different sources at once: additive light stacks to white.
--   crowded      five or more effects start at once: the body disappears under them.
-- Only drawn effects count (art=effect, or a status cue with art=1); sounds and ground-only rows do not.
local source = debug.getinfo(1, "S").source:sub(2)
local dir = assert(source:match("^(.*)[/\\]"))
package.path = dir .. "/?.lua;" .. package.path
local b = require("_bootstrap")
local path = b.lib("path")

local M = {}

-- cue -> {system=, tint={r,g,b}} from the CueOverrides line of an ini (one row per cue).
function M.rows(text)
  local rows = {}
  for id, body in text:gmatch('%("([%w_]+)",%((.-)%)%)[,%)]') do
    local system = body:match('Effect="[^"]-/([%w_]+)%.[%w_]+"')
    if system then
      local r, g, bl = body:match("EffectTint=%(R=([%d%.]+),G=([%d%.]+),B=([%d%.]+)")
      rows[id] = { system = system, tint = r and { tonumber(r), tonumber(g), tonumber(bl) } or { 1, 1, 1 } }
    end
  end
  return rows
end

-- Hue in degrees and saturation of a tint (values above 1 are brightness, only the ratios matter).
function M.hue(t)
  local mx, mn = math.max(t[1], t[2], t[3]), math.min(t[1], t[2], t[3])
  if mx <= 0 then return 0, 0 end
  local s, d = (mx - mn) / mx, mx - mn
  if d == 0 then return 0, 0 end
  local h
  if mx == t[1] then h = ((t[2] - t[3]) / d) % 6 elseif mx == t[2] then h = (t[3] - t[1]) / d + 2 else h = (t[1] - t[2]) / d + 4 end
  return h * 60, s
end

-- Groups of drawn cues on one unit in one frame, from the log's lines.
function M.groups(lines)
  local groups, order = {}, {}
  for _, line in ipairs(lines) do
    local frame = line:match("^%[[^%]]+%]%[%s*(%d+)%]")
    local cue, unit, art = line:match("OM_CUE ability=%S+ cue=([%w_]+) unit=(%d+) art=(%w+)")
    if not cue then
      cue, unit, art = line:match("OM_STATUS_CUE buff=%S+ cue=([%w_]+) unit=(%d+) art=(%w+)")
      if art == "1" then art = "effect" end
    end
    if frame and cue and art == "effect" then
      local key = frame .. ":" .. unit
      if not groups[key] then groups[key] = { frame = tonumber(frame), unit = unit, cues = {} }; order[#order + 1] = key end
      local seen = false
      for _, c in ipairs(groups[key].cues) do if c == cue then seen = true end end
      if not seen then table.insert(groups[key].cues, cue) end
    end
  end
  local out = {}
  for _, key in ipairs(order) do if #groups[key].cues > 1 then out[#out + 1] = groups[key] end end
  return out
end

-- The source of a cue: an ability's own cues share their prefix (a12w_, b26e_), everything else is shared.
function M.source(cue)
  return cue:match("^(%a%d%d%a)_") or "shared:" .. cue
end

function M.flags(group, rows)
  local flags, drawn = {}, {}
  for _, cue in ipairs(group.cues) do if rows[cue] then drawn[#drawn + 1] = cue end end
  for i = 1, #drawn do
    for j = i + 1, #drawn do
      local a, c = rows[drawn[i]], rows[drawn[j]]
      if a.system == c.system then
        flags[#flags + 1] = ("same_system %s+%s (%s)"):format(drawn[i], drawn[j], a.system)
      elseif M.source(drawn[i]) ~= M.source(drawn[j]) then
        local ha, sa = M.hue(a.tint)
        local hc, sc = M.hue(c.tint)
        local gap = math.abs(ha - hc); gap = math.min(gap, 360 - gap)
        if sa > 0.35 and sc > 0.35 and gap < 25 then
          flags[#flags + 1] = ("hue_clash %s+%s (%d deg)"):format(drawn[i], drawn[j], math.floor(gap))
        elseif sa < 0.2 and sc < 0.2 then
          flags[#flags + 1] = ("pale_stack %s+%s"):format(drawn[i], drawn[j])
        end
      end
    end
  end
  if #drawn >= 5 then flags[#flags + 1] = ("crowded %d effects"):format(#drawn) end
  return flags, drawn
end

function M.main(args)
  local options = { ini = "omfue/Config/DefaultGame.ini" }
  local i = 1
  while i <= #args do
    local key, value = args[i], args[i + 1]
    assert(key:match("^%-%-") and value, "usage: fx_overlap_check.lua --log LOG [--ini INI] [--hero NAME]")
    options[key:sub(3)] = value
    i = i + 2
  end
  assert(options.log, "--log required")
  local rows = M.rows(path.read(path.join(b.root, options.ini)))
  local lines = {}
  for line in path.read(options.log):gmatch("[^\r\n]+") do lines[#lines + 1] = line end
  local count, seen = 0, {}
  for _, group in ipairs(M.groups(lines)) do
    local flags = M.flags(group, rows)
    for _, flag in ipairs(flags) do
      -- One line per distinct finding and unit; a repeated proc says the same thing every time.
      local key = group.unit .. " " .. flag
      if not seen[key] then
        seen[key] = true
        count = count + 1
        print(("%s\tframe=%d\tunit=%s\t%s"):format(options.hero or "-", group.frame, group.unit, flag))
      end
    end
  end
  return count
end

if not FX_OVERLAP_AS_MODULE then
  M.main(arg)
end
return M
