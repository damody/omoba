-- 調校覆寫層：生成的特效在寫出 .dfs 之前，最後套上 scripts/fx_gen/tuning/<系統名>.lua 裡的值。
--
-- 調校檔只改值（數字、開關、列舉、向量、運算式裡的數字），不改結構：
--
--   return {
--     system = "NS_gen_x",
--     values = {
--       ["User.Scale"] = 90.0,
--       ["NE_Glow/ParticleSpawn/V2/InitializeParticle.Lifetime"] = 0.8,
--       ["NE_Glow/ParticleUpdate/Particles.SpriteSize#3"] = { value = 120.0, expr = "float2(#, #) * lerp(#, #, Particles.NormalizedAge) * User.Scale" },
--     },
--   }
--
-- 路徑：
--   User.<參數>                                    使用者參數的預設值
--   Settings.<鍵>、<發射器>/Settings.<鍵>          設定
--   <發射器>/<階段>/<模組>.<輸入>[.<內層輸入>]     模組輸入；沒有名稱的引數用序號（.1、.2）
--   <發射器>/<階段>/<變數>                         賦值
--   <發射器>/<渲染器>.<鍵>                         渲染器
--   …#n                                            hlsl { } 裡的第 n 個數字，expr 是把數字換成 # 的運算式
-- 同一段裡第二次出現的同名模組、變數或渲染器加 [2]。
-- 運算式被規格改掉（expr 不同）、發射器或模組不見了，都是孤兒：生成會失敗並指名是哪一列。
--
-- omfre 的編輯服務（crates/om-editor）用 dfx-lang 讀同一組路徑，tests/lua_paths.rs 逐一比對兩邊；改路徑規則要兩邊一起改。
local HDR = require("fx_gen.hdr_check")
local M = {}

M.DIR = "scripts/fx_gen/tuning"
M.MAX = 1e9

-- ---- 讀 .dfs ----

local Reader = {}
Reader.__index = Reader

function Reader:fail(message)
  local _, line = self.text:sub(1, self.at):gsub("\n", "")
  error(("第 %d 行：%s"):format(line + 1, message), 0)
end

function Reader:skip()
  local text = self.text
  while true do
    local _, blank = text:find("^%s+", self.at)
    if blank then self.at = blank + 1 end
    if text:sub(self.at, self.at + 1) == "//" then self.at = (text:find("\n", self.at, true) or #text) + 1
    elseif text:sub(self.at, self.at + 1) == "/*" then self.at = select(2, text:find("*/", self.at, true)) + 1
    elseif not blank then return end
  end
end

function Reader:peek(symbol)
  self:skip()
  return self.text:sub(self.at, self.at + #symbol - 1) == symbol
end

function Reader:eat(symbol)
  local hit = self:peek(symbol)
  if hit then self.at = self.at + #symbol end
  return hit
end

function Reader:expect(symbol)
  if not self:eat(symbol) then self:fail("要有 " .. symbol .. "，看到 " .. self.text:sub(self.at, self.at + 20)) end
end

-- 名稱：a.b、V2/X、`有特殊字元的`。
function Reader:name()
  self:skip()
  local quoted, stop = self.text:match("^`([^`]*)`()", self.at)
  if quoted then self.at = stop; return quoted end
  local name, after = self.text:match("^(/?[%a_][%w_%./]*)()", self.at)
  if name then self.at = after end
  return name
end

function Reader:need_name() return self:name() or self:fail("要有名稱，看到 " .. self.text:sub(self.at, self.at + 20)) end

-- 跳過成對的括號；self.at 在開括號上。回傳裡面的範圍。
function Reader:block(open, close)
  self:expect(open)
  local from, depth = self.at, 1
  while depth > 0 do
    self:skip()
    local c = self.text:sub(self.at, self.at)
    if c == "" then self:fail("括號沒有結束") end
    if c == '"' then self:string() else
      if c == open then depth = depth + 1 elseif c == close then depth = depth - 1 end
      self.at = self.at + 1
    end
  end
  return from, self.at - 2
end

function Reader:string()
  self.at = self.at + 1
  while true do
    local at = self.text:find('["\\]', self.at) or self:fail("字串沒有結束")
    if self.text:sub(at, at) == '"' then self.at = at + 1; return end
    self.at = at + 2
  end
end

-- hlsl { } 裡的數字與把數字換成 # 的運算式。
function M.literals(text, base)
  local found, shape, at = {}, {}, 1
  while at <= #text do
    local word = text:match("^[%a_][%w_%.]*", at)
    local digits = not word and (text:match("^%d+%.?%d*", at) or text:match("^%.%d+", at))
    if word then shape[#shape + 1] = word; at = at + #word
    elseif digits then
      digits = digits .. (text:match("^[eE][%+%-]?%d+", at + #digits) or "")
      found[#found + 1] = { from = base + at - 1, to = base + at + #digits - 2, value = tonumber(digits), integer = digits:match("^%d+$") ~= nil }
      shape[#shape + 1] = "#"; at = at + #digits
    else shape[#shape + 1] = text:sub(at, at); at = at + 1 end
  end
  return found, (table.concat(shape):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- 讀一個值，把可以調的部分加進 self.nodes。path 是 nil 時只跳過。
function Reader:value(path)
  self:skip()
  local text, from = self.text, self.at
  local first = #self.nodes
  local function add(kind, value, extra)
    if not path then return end
    local node = { path = path, kind = kind, from = from, to = self.at - 1, value = value }
    for k, v in pairs(extra or {}) do node[k] = v end
    self.nodes[#self.nodes + 1] = node
  end
  local c = text:sub(from, from)
  local number = text:match("^%-?%s*%d+%.?%d*[eE][%+%-]?%d+", from) or text:match("^%-?%s*%d+%.?%d*", from) or text:match("^%-?%s*%.%d+", from)
  if number then
    self.at = from + #number
    add("number", tonumber((number:gsub("%s", ""))), { integer = number:match("^%-?%s*%d+$") ~= nil })
  elseif c == '"' then self:string()
  elseif c == "[" then self:block("[", "]")
  elseif c == "(" then
    self.at = from + 1
    local parts, inner = {}, self.nodes
    self.nodes = {}
    repeat self:value("") until not self:eat(",")
    self:expect(")")
    parts, self.nodes = self.nodes, inner
    local numbers = {}
    for i, part in ipairs(parts) do numbers[i] = part.kind == "number" and part.value or nil end
    local commas = select(2, text:sub(from, self.at - 1):gsub(",", ""))
    if #parts > 1 and #numbers == #parts and commas == #parts - 1 then add("vector", numbers) end
  else
    local name = self:name()
    if not name then self:fail("要有值，看到 " .. text:sub(from, from + 20)) end
    if name == "hlsl" and self:peek("{") then
      local start, stop = self:block("{", "}")
      if path then
        local found, shape = M.literals(text:sub(start, stop), start)
        for i, item in ipairs(found) do
          item.path, item.kind, item.expr = path .. "#" .. i, "literal", shape
          self.nodes[#self.nodes + 1] = item
        end
      end
    elseif name == "curve" and self:peek("{") then self:block("{", "}")
    elseif self:peek("(") or self:peek("@") then
      if self:eat("@") then self.at = select(2, text:find("^[%w_%.]+", self.at)) + 1 end
      self:arguments(path)
    elseif name == "true" or name == "false" then add("bool", name == "true")
    elseif not name:find(".", 1, true) then add("enum", name) end
  end
  -- 不在 hlsl 裡的加減乘除：整個值不能調。
  if self:peek("+") or self:peek("-") or self:peek("*") or self:peek("/") or self:peek("%") then
    while not (self:peek(",") or self:peek(";") or self:peek(")")) do
      if self:peek("(") then self:block("(", ")") else self.at = self.at + 1 end
    end
    for i = #self.nodes, first + 1, -1 do self.nodes[i] = nil end
  end
end

function Reader:arguments(path)
  self:expect("(")
  local position = 0
  while not self:eat(")") do
    local start = self.at
    local name = self:name()
    if name and self:eat("=") then self:value(path and path .. "." .. name)
    else
      self.at, position = start, position + 1
      self:value(path and path .. "." .. position)
    end
    self:eat(",")
  end
end

local function unique(seen, name)
  seen[name] = (seen[name] or 0) + 1
  return seen[name] == 1 and name or ("%s[%d]"):format(name, seen[name])
end

function Reader:attributes() if self:peek("[") then self:block("[", "]") end end

function Reader:properties(prefix)
  self:expect("{")
  while not self:eat("}") do
    local name = self:need_name()
    if name == "Bind" then
      self:need_name(); self:expect("->"); self:need_name()
    else
      self:expect("="); self:value(prefix .. name)
    end
    self:expect(";")
  end
end

function Reader:parameters()
  self:expect("{")
  while not self:eat("}") do
    self:need_name()
    if self:peek("<") then self:block("<", ">") end
    local name = self:need_name()
    self:attributes()
    if self:eat("=") then self:value("User." .. name) end
    self:attributes()
    self:expect(";")
  end
end

function Reader:statements(prefix)
  self:expect("{")
  local seen = {}
  while not self:eat("}") do
    local name = self:need_name()
    if self:eat("@") then self.at = select(2, self.text:find("^[%w_%.]+", self.at)) + 1 end
    if self:peek("(") then
      self:arguments(prefix .. unique(seen, name))
      local at = self.at
      if self:name() == "as" then self:need_name() else self.at = at end
    else
      if not self:peek("=") then name = self:need_name() end
      self:expect("=")
      self:value(prefix .. unique(seen, name))
    end
    self:expect(";")
  end
end

local STACKS = { SystemSpawn = true, SystemUpdate = true, EmitterSpawn = true, EmitterUpdate = true, ParticleSpawn = true, ParticleUpdate = true }

function Reader:body(prefix)
  self:expect("{")
  local seen = {}
  while not self:eat("}") do
    local name = self:need_name()
    if name == "Emitter" then self:body(self:need_name() .. "/")
    elseif self:eat("=") then
      if name == "Settings" then self:properties(prefix .. "Settings.")
      elseif name == "Properties" then self:parameters()
      elseif STACKS[name] then self:statements(prefix .. name .. "/")
      else self:fail("不認得的段落 " .. name) end
    else self:properties(prefix .. unique(seen, name) .. ".") end
  end
end

-- 一個特效裡所有可以調的值，照出現順序：{path, kind, value, from, to[, integer][, expr]}。
function M.nodes(text)
  local reader = setmetatable({ text = text, at = 1, nodes = {} }, Reader)
  if reader:name() ~= "System" then reader:fail("不是 System") end
  reader:block("(", ")")
  reader:body("")
  return reader.nodes
end

-- ---- 套用 ----

local function finite(v) return type(v) == "number" and v == v and math.abs(v) <= M.MAX end

local function write_number(v, integer)
  if integer then return ("%d"):format(math.tointeger(v)) end
  local text = ("%.7g"):format(v)
  if text:find("e", 1, true) then text = ("%.10f"):format(v):gsub("0+$", "") end
  if not text:find(".", 1, true) then text = text .. ".0" end
  return (text:gsub("%.$", ".0"))
end

-- 要寫進檔案的文字；不能用就回傳 nil 與原因。
local function replacement(node, value)
  if node.kind == "number" or node.kind == "literal" then
    if node.kind == "literal" and type(value) == "table" then
      if value.expr ~= node.expr then return nil, ("運算式已經不同（調校時是 %s，現在是 %s）"):format(tostring(value.expr), node.expr) end
      value = value.value
    end
    if not finite(value) then return nil, "要是數字" end
    if node.kind == "literal" and value < 0 then return nil, "運算式裡的數字不能是負的" end
    if node.kind == "number" and node.integer and not math.tointeger(value) then return nil, "要是整數" end
    return write_number(value, node.integer and math.tointeger(value) ~= nil)
  elseif node.kind == "bool" then
    if type(value) ~= "boolean" then return nil, "要是 true 或 false" end
    return tostring(value)
  elseif node.kind == "enum" then
    if type(value) ~= "string" or not value:match("^[%a_][%w_/]*$") then return nil, "要是列舉名稱" end
    return value:find("/", 1, true) and "`" .. value .. "`" or value
  end
  if type(value) ~= "table" or #value ~= #node.value then return nil, ("要是 %d 個數字"):format(#node.value) end
  local parts = {}
  for i, v in ipairs(value) do
    if not finite(v) then return nil, "每一項都要是數字" end
    parts[i] = write_number(v)
  end
  return "(" .. table.concat(parts, ", ") .. ")"
end

local function sorted(t) local k = {} for n in pairs(t) do k[#k + 1] = n end table.sort(k) return k end

-- 兩個值相同（容許寫進檔案時的捨入）。
function M.same(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) == "number" then return math.abs(a - b) <= 1e-6 * math.max(1.0, math.abs(a)) end
  if type(a) ~= "table" then return a == b end
  if #a ~= #b then return false end
  for i = 1, #a do if not M.same(a[i], b[i]) then return false end end
  return true
end

-- 套上 values（路徑 -> 值）。回傳新文字與問題清單 {path, reason[, orphan]}；有問題的那幾列不套。
function M.apply(text, values, tints)
  local problems, by_path = {}, {}
  for _, node in ipairs(M.nodes(text)) do by_path[node.path] = node end
  local edits = {}
  for _, path in ipairs(sorted(values)) do
    local node = by_path[path]
    local new, reason
    if node then new, reason = replacement(node, values[path]) else reason = "特效裡沒有這個值" end
    if new then edits[#edits + 1] = { from = node.from, to = node.to, text = new }
    else problems[#problems + 1] = { path = path, reason = reason, orphan = not node or type(values[path]) == "table" and values[path].expr ~= nil and values[path].expr ~= node.expr } end
  end
  table.sort(edits, function(a, b) return a.from < b.from end)
  local out, at = {}, 1
  for _, edit in ipairs(edits) do
    out[#out + 1] = text:sub(at, edit.from - 1); out[#out + 1] = edit.text
    at = edit.to + 1
  end
  out[#out + 1] = text:sub(at)
  local tuned = table.concat(out)
  -- 亮度上限和生成時相同；調校不替使用者縮小，直接拒絕。
  if #edits > 0 then
    local before, after = HDR.scan(text, tints), HDR.scan(tuned, tints)
    if after > HDR.LIMIT + 0.001 and after > before + 0.001 then
      problems[#problems + 1] = { path = "", reason = ("粒子顏色最高 %.3f，超過上限 %.1f"):format(after, HDR.LIMIT) }
    end
  end
  return tuned, problems
end

-- ---- 調校檔 ----

local path_lib = require("tools.lua.lib.path")

function M.file(root, system) return path_lib.join(path_lib.is_absolute(M.DIR) and M.DIR or path_lib.join(root, M.DIR), system .. ".lua") end

-- 這個特效的調校值；沒有調校檔就是 nil。
function M.read(root, system)
  local file = M.file(root, system)
  return path_lib.is_file(file) and M.load(file, system) or nil
end

function M.load(file, system)
  local chunk, reason = load(path_lib.read(file, true), "@" .. file, "t", {})
  assert(chunk, reason)
  local ok, data = pcall(chunk)
  assert(ok and type(data) == "table" and data.system == system and type(data.values) == "table", file .. "：格式不對（要有 system 與 values，system 要是 " .. system .. "）")
  for key in pairs(data) do assert(key == "system" or key == "values", file .. "：不認得的欄位 " .. tostring(key)) end
  for key in pairs(data.values) do assert(type(key) == "string", file .. "：values 的鍵要是路徑") end
  return data.values
end

local function lua_value(v)
  if type(v) == "table" then
    if v.expr then return ("{ value = %s, expr = %q }"):format(lua_value(v.value), v.expr) end
    local parts = {}
    for i, x in ipairs(v) do parts[i] = lua_value(x) end
    return "{ " .. table.concat(parts, ", ") .. " }"
  elseif type(v) == "number" then return math.tointeger(v) and math.type(v) == "integer" and ("%d"):format(v) or write_number(v)
  elseif type(v) == "string" then return ("%q"):format(v) end
  return tostring(v)
end

-- 調校檔的文字。運算式裡的數字補上 expr；整數輸入寫成整數。
function M.serialize(system, values, spec)
  local by_path = {}
  for _, node in ipairs(M.nodes(spec)) do by_path[node.path] = node end
  local lines = {
    "-- 特效 " .. system .. " 的調校覆寫：生成時最後套上。格式與路徑見 scripts/fx_gen/tune.lua。",
    "return {", ("  system = %q,"):format(system), "  values = {",
  }
  for _, path in ipairs(sorted(values)) do
    local value, node = values[path], by_path[path]
    if node and node.kind == "literal" and type(value) == "number" then value = { value = value, expr = node.expr } end
    if node and node.kind == "number" and node.integer then value = math.tointeger(value) or value end
    lines[#lines + 1] = ("    [%q] = %s,"):format(path, lua_value(value))
  end
  lines[#lines + 1] = "  },"
  lines[#lines + 1] = "}\n"
  return table.concat(lines, "\n")
end

-- fx_gen 用：有調校檔就套上，問題寫進 problems（文字）。
function M.tuned(root, system, text, tints, problems)
  local ok, values = pcall(M.read, root, system)
  if not ok then problems[#problems + 1] = tostring(values); return text end
  if not values then return text end
  local tuned, found = M.apply(text, values, tints)
  for _, p in ipairs(found) do problems[#problems + 1] = ("調校 %s：%s：%s"):format(system, p.path, p.reason) end
  return tuned
end

-- 有調校檔的系統名。
function M.systems(root)
  local dir, out = path_lib.parent(M.file(root, "x")), {}
  if path_lib.is_directory(dir) then
    for name in require("lfs").dir(dir) do out[#out + 1] = name:match("^(.+)%.lua$") end
  end
  table.sort(out)
  return out
end

return M
