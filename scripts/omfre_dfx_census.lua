-- omfre 的 DreamFX 語料統計：列出 .dfs 用到的每一種構造、模組、輸入、列舉值與 HLSL 函式，
-- 與基準檔比對。出現基準檔沒有的項目時回傳 1，表示 omfre 可能還不支援它。
--
--   tools\lua\lua.exe scripts\omfre_dfx_census.lua [--dfx DIR] [--baseline FILE]
--   tools\lua\lua.exe scripts\omfre_dfx_census.lua --write-baseline
--   tools\lua\lua.exe scripts\omfre_dfx_census.lua --print
--
-- 回傳值：0 沒有新項目（只有次數變動也算 0）；1 有新項目；2 語料無法解析或參數錯誤。
local lfs = require("lfs")

local opts = { dfx = "omfue/DFX", baseline = "omfre/docs/baseline/dfx-census.tsv" }
do
  local i = 1
  while arg[i] do
    local a = arg[i]
    if a == "--dfx" or a == "--baseline" then
      i = i + 1
      opts[a:sub(3)] = arg[i] or error(a .. " needs a value")
    elseif a == "--write-baseline" then opts.write = true
    elseif a == "--print" then opts.print = true
    else io.stderr:write("unknown option: " .. a .. "\n") os.exit(2) end
    i = i + 1
  end
end

-- 統計表：counts[類別][鍵] = 次數；files[類別][鍵] = 第一次出現的檔案（給報告用）
local counts, first_seen, current_file = {}, {}, nil
local function add(category, key, n)
  local c = counts[category]
  if not c then c = {} counts[category] = c first_seen[category] = {} end
  if not c[key] then first_seen[category][key] = current_file end
  c[key] = (c[key] or 0) + (n or 1)
end
local function feature(name) add("construct", name) end

-- ---------------------------------------------------------------- 詞法
local TWO = {}
for s in ("-> += -= *= /= == != <= >= && || ::"):gmatch("%S+") do TWO[s] = true end

local function lex(src)
  local toks, n, pos, len = {}, 0, 1, #src
  local find, sub, byte = string.find, string.sub, string.byte
  local function fail(msg)
    local _, line = sub(src, 1, pos):gsub("\n", "")
    error({ msg = msg, line = line + 1 }, 0)
  end
  local function push(kind, value, from)
    n = n + 1
    toks[n] = { k = kind, v = value, p = from }
  end
  while true do
    pos = find(src, "%S", pos)
    if not pos then break end
    local b = byte(src, pos)
    local s, e = find(src, "^[%a_\128-\255][%w_\128-\255]*", pos)
    if s then
      push("id", sub(src, s, e), s) pos = e + 1
      if toks[n].v == "hlsl" then -- 原樣區塊：掃到配對的右大括號
        local open = find(src, "^%s*{", pos)
        if open then
          open = find(src, "{", pos, true)
          local depth, q = 1, open + 1
          while depth > 0 do
            q = find(src, "[{}\"/]", q)
            if not q then fail("unterminated hlsl block") end
            local ch = sub(src, q, q)
            if ch == "{" then depth = depth + 1 q = q + 1
            elseif ch == "}" then depth = depth - 1 q = q + 1
            elseif ch == '"' then q = (find(src, '"', q + 1, true) or fail("string in hlsl")) + 1
            elseif sub(src, q, q + 1) == "//" then q = find(src, "\n", q, true) or len
            elseif sub(src, q, q + 1) == "/*" then q = (select(2, find(src, "*/", q, true)) or len) + 1
            else q = q + 1 end
          end
          toks[n].k = "hlsl" toks[n].v = sub(src, open + 1, q - 2) pos = q
        end
      end
    elseif b == 47 and sub(src, pos, pos + 1) == "//" then
      pos = find(src, "\n", pos, true) or len + 1
    elseif b == 47 and sub(src, pos, pos + 1) == "/*" then
      feature("block comment")
      pos = (select(2, find(src, "*/", pos + 2, true)) or fail("unterminated comment")) + 1
    elseif find(src, "^%.?%d", pos) then
      s, e = find(src, "^%d*%.?%d*", pos)
      local _, e2 = find(src, "^[eE][+-]?%d+", e + 1)
      if e2 then e = e2 feature("number: exponent") end
      local text = sub(src, s, e)
      if find(src, "^[fF]%f[^%w_]", e + 1) then feature("number: f suffix") text = text .. "f" e = e + 1 end
      push("num", text, s) pos = e + 1
    elseif b == 34 then
      local q = pos + 1
      while true do
        q = find(src, '["\\\n]', q) or fail("unterminated string")
        local ch = sub(src, q, q)
        if ch == '"' then break elseif ch == "\n" then fail("unterminated string") end
        q = q + 2
      end
      push("str", (sub(src, pos + 1, q - 1):gsub("\\(.)", "%1")), pos) pos = q + 1
    elseif b == 96 then
      local q = find(src, "`", pos + 1, true) or fail("unterminated back-quoted name")
      push("id", sub(src, pos + 1, q - 1), pos) toks[n].bq = true
      add("backquoted name", toks[n].v) pos = q + 1
    else
      local two = sub(src, pos, pos + 1)
      if TWO[two] then push(two, two, pos) pos = pos + 2
      else
        local one = sub(src, pos, pos)
        if not find(one, "[{}()%[%]=;,.+%-*/<>:#@?!&|%%]") then fail("unexpected character " .. one) end
        push(one, one, pos) pos = pos + 1
      end
    end
  end
  push("eof", "<eof>", len)
  return toks
end

-- ---------------------------------------------------------------- HLSL 運算式
local NAMESPACE = {}
for s in ("Particles Emitter System User Engine Module Transient StackContext Local Output Parameters DataInstance"):gmatch("%S+") do NAMESPACE[s] = true end

local function census_hlsl(text)
  feature("value: hlsl")
  local pos, prev = 1, nil
  while true do
    pos = text:find("%S", pos)
    if not pos then break end
    local s, e = text:find("^[%a_][%w_]*", pos)
    if s then
      local name = text:sub(s, e)
      while true do -- 命名空間參數與分量
        local s2, e2 = text:find("^%.[%a_][%w_]*", e + 1)
        if not s2 then break end
        e = e2
      end
      local full = text:sub(s, e)
      if prev == "." then add("hlsl swizzle", full)
      elseif text:find("^%s*%(", e + 1) then
        -- 引數個數
        local depth, args, q = 0, 1, text:find("(", e + 1, true)
        local empty = text:find("^%(%s*%)", q)
        while q do
          q = text:find("[(),]", q)
          if not q then break end
          local ch = text:sub(q, q)
          if ch == "(" then depth = depth + 1
          elseif ch == ")" then depth = depth - 1 if depth == 0 then break end
          elseif depth == 1 then args = args + 1 end
          q = q + 1
        end
        add("hlsl function", ("%s/%d"):format(full, empty and 0 or args))
      elseif full:find(".", 1, true) then
        local parts = {}
        for p in full:gmatch("[^.]+") do parts[#parts + 1] = p end
        if NAMESPACE[parts[1]] then
          if #parts > 2 and parts[#parts]:find("^[xyzwrgba]+$") then
            add("hlsl swizzle", table.remove(parts))
          end
          add("hlsl parameter", table.concat(parts, "."))
        else add("hlsl identifier", full) end
      elseif name == "true" or name == "false" then add("hlsl token", name)
      elseif prev == "(" and text:find("^%s*%)", e + 1) then add("hlsl cast", full)
      else add("hlsl identifier", full) end
      prev = "id" pos = e + 1
    else
      s, e = text:find("^%d*%.?%d*[eE][+-]?%d+", pos)
      if not s then s, e = text:find("^%d+%.?%d*", pos) end
      if not s then s, e = text:find("^%.%d+", pos) end
      if s then
        local lit = text:sub(s, e)
        local suffix = text:match("^[fFuUhH]", e + 1)
        add("hlsl token", (lit:find("[eE]") and "literal: exponent") or (lit:find(".", 1, true) and "literal: float") or "literal: integer")
        if suffix then add("hlsl token", "literal suffix " .. suffix) e = e + 1 end
        prev = "num" pos = e + 1
      else
        local op = text:sub(pos, pos + 1)
        if not (TWO[op] or op == "<<" or op == ">>" or op == "++" or op == "--") then op = text:sub(pos, pos) end
        if op == "-" and (prev == nil or (prev ~= "id" and prev ~= "num" and prev ~= ")")) then
          add("hlsl token", "unary -")
        elseif op ~= "(" and op ~= ")" and op ~= "," then add("hlsl token", op) end
        prev = op pos = pos + #op
      end
    end
  end
end

-- ---------------------------------------------------------------- JSON 鍵（資料介面、Meshes…）
local function json_keys(owner, text)
  for key in text:gmatch('"([^"]+)"%s*:') do add("json key", owner .. "." .. key) end
end

-- ---------------------------------------------------------------- 語法
local STACKS = { SystemSpawn = 1, SystemUpdate = 1, EmitterSpawn = 1, EmitterUpdate = 1, ParticleSpawn = 1, ParticleUpdate = 1 }
local BUILTIN = {}
for s in ("int normalize saturate clamp lerp frac min max abs floor ceil pow sqrt dot cross length"):gmatch("%S+") do BUILTIN[s] = true end

local function parse(src)
  local toks, i = lex(src), 1
  local T = toks[1]
  local function fail(msg)
    local _, line = src:sub(1, T.p):gsub("\n", "")
    error({ msg = msg .. ", found '" .. tostring(T.v) .. "'", line = line + 1 }, 0)
  end
  local function nxt() local t = T i = i + 1 T = toks[i] or toks[#toks] return t end
  local function peek(n) return toks[i + (n or 1)] or toks[#toks] end
  local function accept(k) if T.k == k then return nxt() end end
  local function expect(k) if T.k ~= k then fail("expected '" .. k .. "'") end return nxt() end
  local function word(w) return T.k == "id" and not T.bq and T.v == w end

  local function qualified()
    local parts = {}
    if accept("/") then parts[1] = "/" feature("name: absolute path") end
    parts[#parts + 1] = expect("id").v
    -- 絕對路徑的資料夾名稱可以用數字開頭（/Boss/001/…、/001_Alice/…），詞法會切成數字和名稱兩塊。
    local absolute = parts[1] == "/"
    while (T.k == "." or T.k == "/") and (peek().k == "id" or absolute and T.k == "/" and peek().k == "num") do
      parts[#parts + 1] = nxt().v
      local digits = T.k == "num" and T
      parts[#parts + 1] = nxt().v
      if digits and T.k == "id" and T.p == digits.p + #digits.v then parts[#parts + 1] = nxt().v end
    end
    return table.concat(parts)
  end
  local function version(owner)
    if accept("@") then
      local v = nxt().v
      if T.k == "." then nxt() v = v .. "." .. nxt().v end
      feature("version pin")
      add("version pin", owner .. "@" .. v)
    end
  end
  local function type_name()
    local t = expect("id").v
    if accept("<") then t = t .. "<" .. expect("id").v .. ">" expect(">") end
    return t
  end

  local value
  local function args(owner, category)
    expect("(")
    while T.k ~= ")" do
      if T.k == "id" and peek().k == "=" then
        local name = nxt().v
        nxt()
        local kind, detail = value(owner .. "." .. name)
        add(category, owner .. "." .. name .. " = " .. kind)
        if kind == "name" then add("enum value", owner .. "." .. name .. " = " .. detail) end
      else fail("positional argument to " .. owner) end
      if not accept(",") then break end
    end
    expect(")")
  end

  local function curve(owner)
    nxt() expect("{")
    feature("value: curve")
    local keys = 0
    while not accept("}") do
      accept("-") expect("num") expect("->") accept("-") expect("num")
      keys = keys + 1
      if accept("[") then
        while not accept("]") do
          local key = expect("id").v
          expect("=")
          if accept("-") then expect("num") add("curve attribute", key .. " = number")
          elseif accept("num") then add("curve attribute", key .. " = number")
          else add("curve attribute", key .. " = " .. expect("id").v) end
          if not accept(";") then accept(",") end
        end
      else add("curve attribute", "(none)") end
      accept(";")
    end
    add("curve owner", owner)
    add("curve key count", tostring(keys))
  end

  local function primary(owner)
    if T.k == "num" then
      local t = nxt().v
      return t:find("^%d+$") and "int" or "float"
    elseif T.k == "str" then
      local s = nxt().v
      if s:find("^%s*[%[{]") then json_keys(owner, s) feature("value: json string") return "json" end
      feature("value: string")
      if not s:find("^/Game/Omoba/") then add("asset outside /Game/Omoba", s) end
      return s == "" and "empty string" or "string"
    elseif T.k == "hlsl" then census_hlsl(nxt().v) return "hlsl"
    elseif T.k == "[" then
      nxt() feature("value: array")
      while T.k ~= "]" do value(owner) if not accept(",") then break end end
      expect("]") return "array"
    elseif T.k == "(" then
      nxt() local n = 0
      repeat value(owner) n = n + 1 until not accept(",")
      expect(")")
      if n == 1 then feature("value: parentheses") return "expression" end
      feature("value: vector" .. n) return "vector" .. n
    elseif word("true") or word("false") then nxt() return "bool"
    elseif word("curve") and peek().k == "{" then curve(owner) return "curve"
    elseif T.k == "id" or T.k == "/" then
      local name = qualified()
      if T.k == "@" or T.k == "(" then
        version(name)
        if name == "box" then
          feature("value: box") nxt() local n = 0
          repeat value(owner) n = n + 1 until not accept(",")
          expect(")") return "box" .. n
        elseif BUILTIN[name] then
          feature("value: inline function") add("inline function", name) nxt()
          repeat value(owner) until not accept(",")
          expect(")") return "expression"
        end
        feature("value: dynamic input") add("dynamic input", name)
        args(name, "dynamic input argument")
        return "dynamic input"
      end
      local ns = name:match("^(%a+)%.")
      if ns and NAMESPACE[ns] then feature("value: link") add("link", name) return "link" end
      feature("value: name") return "name", name
    end
    fail("expected a value")
  end
  local function unary(owner)
    if T.k == "-" then
      nxt() local kind = unary(owner)
      if kind == "int" or kind == "float" then return kind end
      feature("value: negate") return "expression"
    elseif T.k == "+" then nxt() feature("value: unary +") return unary(owner) end
    return primary(owner)
  end
  local function binary(owner, level)
    local ops = level == 1 and { ["+"] = 1, ["-"] = 1 } or { ["*"] = 1, ["/"] = 1, ["%"] = 1 }
    local function operand() if level == 1 then return binary(owner, 2) end return unary(owner) end
    local kind, detail = operand()
    while ops[T.k] do
      feature("value: operator " .. nxt().k) operand() kind, detail = "expression", nil
    end
    return kind, detail
  end
  function value(owner) return binary(owner, 1) end

  local function statements(stack)
    expect("{")
    feature("stack: " .. stack)
    while not accept("}") do
      if accept("#") then
        feature("#" .. expect("id").v) accept("str")
      else
        if word("disabled") and (peek().k == "id" or peek().k == "/") then nxt() feature("statement: disabled") end
        local typed
        if T.k == "id" and (peek().k == "id" or peek().k == "<") then typed = type_name() end
        local name = qualified()
        version(name)
        if T.k == "(" then
          feature("statement: module call")
          add("module", name) add("module in stack", stack .. ": " .. name)
          args(name, "module argument")
          if word("as") then nxt() expect("id") feature("statement: as") end
        else
          expect("=")
          local kind = value(stack .. " assignment")
          feature("statement: " .. (typed and "typed assignment" or "assignment"))
          add("assignment", ("%s: %s%s = %s"):format(stack, typed and typed .. " " or "", name, kind))
        end
        accept(";")
      end
    end
  end

  local function settings(scope)
    expect("{")
    while not accept("}") do
      local key = expect("id").v
      expect("=")
      local from = T
      local kind, detail = value(scope .. " setting " .. key)
      local shown = kind
      if kind == "name" then shown = detail
      elseif kind == "bool" or kind == "int" or kind == "float" then shown = src:sub(from.p, T.p - 1):gsub("[;%s]+$", "")
      end
      add("setting", ("%s.%s = %s"):format(scope, key, shown))
      accept(";")
    end
  end

  local function parameters(scope)
    expect("{")
    while not accept("}") do
      if word("Group") and peek().k == "(" then
        feature("parameter group") nxt() nxt() expect("str") expect(")") parameters(scope) accept(";")
      else
        local t = type_name()
        local name = expect("id").v
        local kind = "no default"
        if accept("=") then kind = value(t .. " parameter") end
        if accept("[") then
          while not accept("]") do
            feature("parameter attribute: " .. expect("id").v)
            if accept("=") then nxt() end
            if not accept(";") then accept(",") end
          end
        end
        add("parameter", ("%s %s = %s"):format(t, name, kind))
        accept(";")
      end
    end
  end

  local function renderer(kind)
    add("renderer", kind)
    if T.k == "id" then nxt() feature("renderer: named") else feature("renderer: unnamed") end
    expect("{")
    while not accept("}") do
      if word("Bind") and peek().k == "id" then
        nxt() local slot = nxt().v expect("->")
        add("bind", ("%s.%s -> %s"):format(kind, slot, qualified()))
      elseif word("MaterialParam") and peek().k == "id" then
        nxt() nxt() expect("=") value(kind .. " MaterialParam") feature("renderer: MaterialParam")
      else
        local key = expect("id").v
        expect("=")
        local from = T
        local vk, detail = value(kind .. "." .. key)
        local shown = vk
        if vk == "name" then shown = detail
        elseif vk == "bool" or vk == "int" or vk == "float" then shown = src:sub(from.p, T.p - 1):gsub("[;%s]+$", "") end
        add("renderer property", ("%s.%s = %s"):format(kind, key, shown))
      end
      accept(";")
    end
  end

  local function header_args(what)
    expect("(")
    while not accept(")") do
      local key = expect("id").v
      expect("=") local v = nxt().v
      add("header", what .. "." .. key .. ((key == "Root" or what ~= "System") and " = " .. v or ""))
      accept(",")
    end
  end

  local kind = expect("id").v
  add("document", kind)
  header_args(kind)
  expect("{")

  -- omoba 目前沒有 .dfe 與 .dfm；出現時「document」類別就是新項目，內容不再往下統計
  if kind ~= "System" then return end

  local function emitter_body()
    while not accept("}") do
      local w = expect("id").v
      if w == "Settings" then expect("=") feature("section: Emitter Settings") settings("Emitter")
      elseif w == "Defaults" then expect("=") statements("Defaults")
      elseif w == "OnEvent" then
        feature("section: OnEvent") nxt()
        while not accept(")") do
          local key = expect("id").v expect("=")
          local neg = accept("-") and "-" or ""
          local v = nxt().v
          add("event argument", key .. ((key == "Source") and "" or " = " .. neg .. v)) accept(",")
        end
        expect("=") statements("OnEvent")
      elseif w == "Stage" then
        feature("section: Stage") expect("id")
        if accept("(") then local depth = 1 while depth > 0 do local t = nxt() if t.k == "(" then depth = depth + 1 elseif t.k == ")" then depth = depth - 1 elseif t.k == "id" and T.k == "=" then add("stage argument", t.v) end end end
        expect("=") statements("Stage")
      elseif STACKS[w] then expect("=") statements(w)
      else renderer(w) end
      accept(";")
    end
  end

  while not accept("}") do
    local w = expect("id").v
    if w == "Settings" then expect("=") feature("section: System Settings") settings("System")
    elseif w == "Properties" then expect("=") feature("section: Properties") parameters("User")
    elseif STACKS[w] then expect("=") statements(w)
    elseif w == "Emitter" then
      expect("id")
      add("total", "emitters")
      if word("from") then nxt() expect("str") feature("emitter: from")
      elseif word("inherits") then
        nxt() expect("str") feature("emitter: inherits")
        if word("version") then nxt() expect("str") feature("emitter: inherits version") end
      else feature("emitter: plain") end
      expect("{") emitter_body()
    elseif w == "DynamicMesh" then
      feature("section: DynamicMesh") expect("id") expect("{")
      local depth = 1 while depth > 0 do local t = nxt() if t.k == "{" then depth = depth + 1 elseif t.k == "}" then depth = depth - 1 end end
    else fail("unknown section " .. w) end
    accept(";")
  end
  if T.k ~= "eof" then fail("text after the document") end
end

-- ---------------------------------------------------------------- 走訪
local list = {}
local function walk(dir)
  for name in lfs.dir(dir) do
    if name ~= "." and name ~= ".." then
      local p = dir .. "/" .. name
      local mode = lfs.attributes(p, "mode")
      if mode == "directory" then walk(p)
      elseif name:find("%.df[sem]$") then list[#list + 1] = p end
    end
  end
end
if lfs.attributes(opts.dfx, "mode") ~= "directory" then io.stderr:write("no such folder: " .. opts.dfx .. "\n") os.exit(2) end
walk(opts.dfx)
table.sort(list)

local bad = 0
for _, file in ipairs(list) do
  current_file = file
  local f = assert(io.open(file, "rb"))
  local src = f:read("a"):gsub("^\239\187\191", "")
  f:close()
  add("total", "files ." .. file:match("%.(%w+)$"))
  add("folder", file:sub(#opts.dfx + 2):match("^(.*)/") or ".")
  local ok, err = pcall(parse, src)
  if not ok then
    bad = bad + 1
    if type(err) == "table" then io.stderr:write(("%s(%d): %s\n"):format(file, err.line, err.msg))
    else io.stderr:write(file .. ": " .. tostring(err) .. "\n") end
  end
end
if bad > 0 or #list == 0 then io.stderr:write(("%d of %d files could not be parsed\n"):format(bad, #list)) os.exit(2) end

-- ---------------------------------------------------------------- 輸出與比對
local function sorted(t) local k = {} for key in pairs(t) do k[#k + 1] = key end table.sort(k) return k end
local lines = { "# category\tkey\tcount（由 scripts/omfre_dfx_census.lua --write-baseline 產生，不要手改）" }
for _, c in ipairs(sorted(counts)) do
  for _, k in ipairs(sorted(counts[c])) do
    lines[#lines + 1] = ("%s\t%s\t%d"):format(c, (k:gsub("[\t\r\n]", " ")), counts[c][k])
  end
end
if opts.print then print(table.concat(lines, "\n")) end
if opts.write then
  local f = assert(io.open(opts.baseline, "wb"))
  f:write(table.concat(lines, "\n"), "\n") f:close()
  print(("寫入 %s：%d 個檔，%d 項"):format(opts.baseline, #list, #lines - 1))
  os.exit(0)
end

local f = io.open(opts.baseline, "rb")
if not f then io.stderr:write("no baseline: " .. opts.baseline .. "\n") os.exit(2) end
local base = {}
for line in f:lines() do
  local c, k, n = line:gsub("\r$", ""):match("^([^#\t][^\t]*)\t([^\t]*)\t(%d+)$")
  if c then base[c .. "\t" .. k] = tonumber(n) end
end
f:close()

-- 這些類別的鍵隨內容增減，不代表新的語言能力，只報告不判失敗
local INFORMATIONAL = { ["folder"] = true, ["curve key count"] = true, ["total"] = true }
local new, gone, changed = 0, 0, 0
for i = 2, #lines do
  local c, k, n = lines[i]:match("^([^\t]*)\t([^\t]*)\t(%d+)$")
  local key = c .. "\t" .. k
  local old = base[key]
  if not old then
    if INFORMATIONAL[c] then changed = changed + 1
    else
      new = new + 1
      print(("新項目  %s：%s（%s 次，第一次在 %s）"):format(c, k, n, first_seen[c][k] or "?"))
    end
  elseif old ~= tonumber(n) then changed = changed + 1 end
  base[key] = nil
end
for key in pairs(base) do gone = gone + 1 end
print(("%d 個檔；新項目 %d，消失 %d，次數變動 %d"):format(#list, new, gone, changed))
os.exit(new > 0 and 1 or 0)
