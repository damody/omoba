-- Which cues still draw the runtime placeholder (the white disc of a gesture, the orange disc of an effect, ...), found
-- from the data alone, without opening Unreal (batch114, 2026-11-19: recordings missed most of them, the disc shows for
-- 0.2 s and is often inside the body).
--
--   tools\lua\lua.exe scripts\cue_placeholder_scan.lua [--out FILE.md]
--
-- A cue draws a placeholder when (OmUnitActor.cpp CatalogCue, OmCueCatalog.cpp Resolve/Placeholder):
--   * its kind in the generated catalog (OmCueCatalogData.inl) has a shape: every kind but Sound
--     (Gesture white disc 40 cm, Effect orange disc 90 cm, Impact red disc 70 cm, rings and ribbons for the rest), or a
--     CueOverrides row sets PlaceholderShape; and
--   * no CueOverrides row in omfue/Config/DefaultGame.ini gives it an Effect or a Ground (a row with only a Sound still
--     draws the shape); scripts/fx_gen/registry.lua rows become such Effect rows through fx_family.lua --ini.
-- Each cue is named with its hero (the id prefix, a05w_... -> A05, read from docs/character_pipeline/packages).
local source = debug.getinfo(1, "S").source:sub(2)
local scripts_dir = assert(source:match("^(.*)[/\\]"))
package.path = scripts_dir .. "/?.lua;" .. package.path
local b = require("_bootstrap")
local path = b.lib("path")

local M = {}
M.SHAPES = {
  Gesture = "白色圓盤 40 公分", Effect = "橘色圓盤 90 公分", Impact = "紅色圓盤 70 公分", Projectile = "黃色線條",
  Link = "紫色線條", Area = "藍色圓環 300 公分", Aura = "綠色圓環 110 公分", Summon = "青色圓環 160 公分", Channel = "黃色圓環 140 公分",
}

local function read(file)
  local f = assert(io.open(file, "rb")); local s = f:read("a"); f:close(); return s
end

-- id -> kind from the generated catalog (first row of each id).
function M.catalog(text)
  local kinds, order = {}, {}
  for id, kind in text:gmatch('{ TEXT%("([^"]+)"%), EOmCueKind::(%w+)') do
    if not kinds[id] then kinds[id] = kind; order[#order + 1] = id end
  end
  return kinds, order
end

-- id -> { effect = bool, ground = bool, sound = bool, shape = n } from the CueOverrides line.
function M.overrides(ini)
  local rows = {}
  local line = ini:match("\nCueOverrides=([^\r\n]*)") or ini:match("^CueOverrides=([^\r\n]*)") or ""
  for id, body in line:gmatch('%("([%w_]+)",%((.-)%)%)') do
    rows[id] = { effect = body:find("Effect=\"") ~= nil, ground = body:find("Ground=\"") ~= nil, sound = body:find("Sound=\"") ~= nil,
      shape = tonumber(body:match("PlaceholderShape=(%d)") or "0") }
  end
  return rows
end

-- "A05" -> "酒井忠次" from every package's hero id and zh_TW name.
function M.heroes(root)
  local names = {}
  local lfs = require("lfs")
  for dir in lfs.dir(path.join(root, "docs", "character_pipeline", "packages")) do
    local f = io.open(path.join(root, "docs", "character_pipeline", "packages", dir, "v3.lua"), "rb")
    if f then
      local s = f:read("a"); f:close()
      local id = s:match('kind = "hero", id = "(%u%d%d)"')
      local name = s:match('zh_TW = { name = "([^"]+)"')
      if id and name and not dir:find("_old") then names[id] = names[id] or name end
    end
  end
  return names
end

function M.scan(kinds, order, rows, registry)
  local out = {}
  for _, id in ipairs(order) do
    local kind, row = kinds[id], rows[id]
    local drawn = kind ~= "Sound" or (row and row.shape and row.shape > 0)
    local covered = row and (row.effect or row.ground)
    if drawn and not covered then
      out[#out + 1] = { id = id, kind = kind, sound = row and row.sound or false, in_registry = registry[id] ~= nil }
    end
  end
  return out
end

function M.main(args)
  local outfile
  for i = 1, #args do if args[i] == "--out" then outfile = args[i + 1] end end
  local root = b.root
  local inl = read(path.join(root, "omfue", "Plugins", "OmRuntime", "Source", "OmRuntime", "Private", "OmCueCatalogData.inl"))
  local ini = read(path.join(root, "omfue", "Config", "DefaultGame.ini"))
  local registry = dofile(path.join(root, "scripts", "fx_gen", "registry.lua"))
  local kinds, order = M.catalog(inl)
  local list = M.scan(kinds, order, M.overrides(ini), registry)
  local names = M.heroes(root)
  local by_kind = {}
  for _, r in ipairs(list) do by_kind[r.kind] = (by_kind[r.kind] or 0) + 1 end
  local lines = { "# 還會畫佔位圖形的提示點（scripts/cue_placeholder_scan.lua 產生）", "",
    ("前端提示點目錄共 %d 個；還會畫佔位圖形的 %d 個。"):format(#order, #list), "" }
  local kind_order = { "Gesture", "Effect", "Impact", "Projectile", "Link", "Area", "Aura", "Summon", "Channel", "Sound" }
  for _, k in ipairs(kind_order) do
    if by_kind[k] then lines[#lines + 1] = ("- %s：%d 個（%s）"):format(k, by_kind[k], M.SHAPES[k] or "由設定檔指定形狀") end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "| 提示點 | 種類 | 英雄 | 備註 |"
  lines[#lines + 1] = "|---|---|---|---|"
  for _, r in ipairs(list) do
    local code = r.id:match("^(%a%d%d)")
    local hero = code and names[code:upper()] or "（共用）"
    local note = {}
    if r.sound then note[#note + 1] = "設定檔只有音效" end
    if r.in_registry then note[#note + 1] = "registry 有列，但設定檔沒有（要重跑 fx_family --ini）" end
    lines[#lines + 1] = ("| `%s` | %s | %s | %s |"):format(r.id, r.kind, hero, table.concat(note, "；"))
  end
  local text = table.concat(lines, "\n") .. "\n"
  if outfile then local f = assert(io.open(outfile, "wb")); f:write(text); f:close() end
  print(("cue_placeholder_scan: %d cues, %d still draw a placeholder"):format(#order, #list))
  for _, k in ipairs(kind_order) do if by_kind[k] then print(("  %s %d"):format(k, by_kind[k])) end end
  return 0
end

if not pcall(debug.getlocal, 4, 1) then os.exit(M.main(arg)) end
return M
