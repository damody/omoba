-- 招式與道具每一筆傷害的算式，給前端的測試用事件視窗展開公式（使用者 2026-12-30）。
--
--   tools\lua\lua.exe scripts\gen_damage_formulas.lua [--check] [--out FILE]
--
-- 讀每份 v3 文件（docs/character_pipeline/packages/*/v3.lua、items/*.lua），把每個 `damage` 動作的
-- `amount` 照原文抄出來，鍵和伺服器替傷害貼的標籤一樣：技能或道具 id → 效果路徑（v3_rust.lua 的
-- effect_paths）。只影響顯示，伺服器不讀。--check 只檢查檔案是不是最新的。
local source=debug.getinfo(1,'S').source:sub(2)
local scripts=assert(source:match('^(.*)[/\\]'))
package.path=scripts..'/?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')
local M={}
M.OUT='client/crates/om-content/data/damage-formulas.json'

local function quote(text) return '"'..text:gsub('\\','\\\\'):gsub('"','\\"')..'"' end

local function sorted(t)
  local keys={}
  for key in pairs(t) do keys[#keys+1]=key end
  table.sort(keys)
  return keys
end

-- 算式裡的區域變數（`let`）換成它的內容；同名寫過兩次以上、不知道是哪一個的留著原名。
local function locals(node,into)
  if type(node)~='table' then return into end
  if node.op=='let' and type(node.name)=='string' then
    into[node.name]=into[node.name]==nil and tostring(node.value) or false
  end
  for _,value in pairs(node) do locals(value,into) end
  return into
end

local function expand(text,lets)
  for _=1,4 do
    local done=true
    text=(' '..text):gsub('([^%w_%.$])([%a_][%w_]*)(%s*%(?)',function(before,name,after)
      local value=not after:find('(',1,true) and lets[name]
      if not value then return end
      done=false
      return before..(value:match('^[%w_%.$]+$') and value or '('..value..')')..after
    end):sub(2)
    if done then break end
  end
  return text
end

-- `list` 裡直接的傷害動作；`into` 是 路徑 → 算式。
local function damages(paths,into,lets)
  for list,at in pairs(paths) do
    if type(list[1])=='table' and list[1].op then
      for i,action in ipairs(list) do
        if action.op=='damage' and action.amount~=nil then into[at..'['..i..']']=expand(tostring(action.amount),lets) end
      end
    end
  end
end

function M.build(root)
  local tools=root..'/docs/character_pipeline/tools'
  PACKAGE_V3_AS_MODULE=true
  local validator=dofile(tools..'/package_v3.lua')
  PACKAGE_V3_AS_MODULE=nil
  local rust,sources=dofile(tools..'/v3_rust.lua'),dofile(tools..'/v3_sources.lua')
  local files={}
  for _,hero in ipairs(sources.heroes(root)) do files[#files+1]=hero.path end
  for _,file in ipairs(sources.items(root)) do files[#files+1]=file end
  local out={}
  for _,file in ipairs(files) do
    local doc=assert(validator.load_file(file))
    for _,kind in ipairs{'abilities','items','statuses'} do
      for _,entry in ipairs(doc[kind] or {}) do
        out[entry.id]=out[entry.id] or {}
        damages(rust.effect_paths(entry,''),out[entry.id],locals(entry,{}))
      end
    end
    for name,routine in pairs(doc.routines or {}) do
      local owner=routine.owner or name
      out[owner]=out[owner] or {}
      damages(rust.effect_paths(routine,'routines.'..name),out[owner],locals(routine,{}))
    end
  end
  local lines={}
  for _,id in ipairs(sorted(out)) do
    if next(out[id]) then
      local rows={}
      for _,at in ipairs(sorted(out[id])) do rows[#rows+1]=quote(at)..': '..quote(out[id][at]) end
      lines[#lines+1]='  '..quote(id)..': {'..table.concat(rows,', ')..'}'
    end
  end
  return '{\n'..table.concat(lines,',\n')..'\n}\n',#lines
end

function M.main(argv)
  local check,out=false,path.join(b.root,M.OUT)
  local i=1
  while argv[i] do
    if argv[i]=='--check' then check=true
    elseif argv[i]=='--out' then i=i+1;out=assert(argv[i],'--out 後面要給檔名')
    else error('看不懂的參數：'..argv[i]) end
    i=i+1
  end
  local text,count=M.build(b.root)
  if check then
    local now=path.is_file(out) and path.read(out):gsub('\r\n','\n') or ''
    assert(now==text,'傷害算式過期了，請跑 tools\\lua\\lua.exe scripts\\gen_damage_formulas.lua')
  else path.write(out,text,true) end
  print(('傷害算式：%d 個招式與道具'):format(count))
end

if arg and arg[0] and arg[0]:match('gen_damage_formulas%.lua$') then M.main(arg) end
return M
