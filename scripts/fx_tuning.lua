-- 特效調校覆寫的命令列（格式與路徑規則在 scripts/fx_gen/tune.lua）。輸出一律是 JSON。
--
--   tools\lua\lua.exe scripts\fx_tuning.lua --list                       有調校檔的特效與其中的問題（有問題時結束碼 1）
--   tools\lua\lua.exe scripts\fx_tuning.lua --systems                    全部生成的特效：系統名 -> 規格代號
--   tools\lua\lua.exe scripts\fx_tuning.lua --nodes SYSTEM               可以調的路徑與值
--   tools\lua\lua.exe scripts\fx_tuning.lua --render SYSTEM [--edit FILE]
--                                                                        規格、套上現有調校的文字；有 --edit 時再加上改過之後的文字與新的調校檔
--   共用：--dir DIR 換掉調校檔的資料夾
--
--   --edit 是 JSON：{"set": {路徑: 值}, "clear": [路徑], "replace": 調校檔路徑}，都可以省略。replace 先換成那份調校檔的內容
--   （空字串是清光），再清 clear、再設 set。設成和規格相同的值等於清掉。
--
-- 只讀不寫。寫入由 omfre 的編輯服務做（tools\lua\lua.exe scripts\omfre_editor.lua），或手改調校檔後跑 fx_gen.lua --write。
local source = debug.getinfo(1, "S").source:sub(2)
package.path = assert(source:match("^(.*)[/\\]")) .. "/?.lua;" .. package.path
local b = require("_bootstrap")
local json = b.lib("json")
local GEN, TUNE = require("fx_gen"), require("fx_gen.tune")
local EFFECTS, L = require("fx_gen.effects"), require("fx_gen.lib")

local M = {}

-- 系統名 -> 規格代號。
function M.ids()
  local out = {}
  for id, build in pairs(EFFECTS) do
    out[assert(build(L):match('System%(Name="[^"]-/([^/"]+)"'), id)] = id
  end
  return out
end

-- 不含調校的文字。
function M.spec(system)
  -- 多數規格代號就是系統名去掉 NS_gen_；不是的才全部找一遍。
  local id = system:match("^NS_gen_(.+)$")
  if not (EFFECTS[id] and EFFECTS[id](L):find("/" .. system .. '"', 1, true)) then
    id = assert(M.ids()[system], "沒有這個生成的特效：" .. system)
  end
  return GEN.files({ id }, true)[GEN.DFX .. "/" .. system .. ".dfs"], id
end

function M.nodes(text)
  local out = {}
  for i, n in ipairs(TUNE.nodes(text)) do out[i] = { path = n.path, kind = n.kind, value = n.value, integer = n.integer, expr = n.expr } end
  return out
end

-- 現有的調校值照 edit 改過之後。
function M.edited(system, spec, values, edit)
  local out = {}
  if edit.replace then values = edit.replace ~= "" and TUNE.load(edit.replace, system) or {} end
  for path, value in pairs(values) do out[path] = value end
  for _, path in ipairs(edit.clear or {}) do out[path] = nil end
  for path, value in pairs(edit.set or {}) do out[path] = value end
  for _, node in ipairs(TUNE.nodes(spec)) do
    local value = out[node.path]
    if type(value) == "table" and value.expr then value = value.expr == node.expr and value.value or nil end
    if value ~= nil and TUNE.same(value, node.value) then out[node.path] = nil end
  end
  return out
end

local function side(system, spec, values)
  local text, problems = TUNE.apply(spec, values, GEN.tints(system))
  return { text = text, values = json.object(values), problems = problems,
    tuning = next(values) and TUNE.serialize(system, values, spec) or json.null }
end

function M.render(system, edit)
  local spec, id = M.spec(system)
  local values = TUNE.read(b.root, system) or {}
  local out = { id = id, system = system, spec = spec, current = side(system, spec, values) }
  if edit then out.edited = side(system, spec, M.edited(system, spec, values, edit)) end
  return out
end

function M.list()
  local out = {}
  for _, system in ipairs(TUNE.systems(b.root)) do
    local row = { system = system }
    local ok, result = pcall(M.render, system)
    if ok then row.values, row.problems = result.current.values, result.current.problems
    else row.values, row.problems = json.object({}), { { path = "", reason = tostring(result), orphan = true } } end
    out[#out + 1] = row
  end
  return out
end

if arg and arg[0] and arg[0]:match("fx_tuning%.lua$") then
  local mode, system, edit_file
  local i = 1
  while i <= #arg do
    local a = arg[i]
    if a == "--list" or a == "--systems" then mode = a
    elseif a == "--nodes" or a == "--render" then mode = a; i = i + 1; system = assert(arg[i], a .. " 要給系統名")
    elseif a == "--edit" then i = i + 1; edit_file = assert(arg[i], "--edit 要給檔案")
    elseif a == "--dir" then i = i + 1; TUNE.DIR = assert(arg[i], "--dir 要給資料夾")
    else io.stderr:write("不認得的參數：" .. a .. "\n"); os.exit(2) end
    i = i + 1
  end
  local out, bad = nil, false
  if mode == "--list" then
    out = M.list()
    for _, row in ipairs(out) do bad = bad or #row.problems > 0 end
  elseif mode == "--systems" then out = json.object(M.ids())
  elseif mode == "--nodes" then out = M.nodes((M.spec(system)))
  elseif mode == "--render" then out = M.render(system, edit_file and json.read(edit_file))
  else io.stderr:write("用法見檔頭\n"); os.exit(2) end
  print(json.encode(out))
  os.exit(bad and 1 or 0)
end
return M
