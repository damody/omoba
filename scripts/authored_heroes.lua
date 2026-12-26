-- authored_heroes.lua 是由各英雄來源（docs/character_pipeline/packages/<英雄>）產生的合成檔。
-- 這支用現在的來源與產生器重做一次，和現有的檔逐項比對，免得來源或產生器改了、合成檔卻沒跟上。
--
--   tools\lua\lua.exe scripts\authored_heroes.lua --check   只比對；有不同就逐項列出並以 1 結束
--   tools\lua\lua.exe scripts\authored_heroes.lua           重做並寫入（會改到對局的欄位要升行為版本）
package.path='scripts/?.lua;tools/lua/?.lua;docs/character_pipeline/tools/?.lua;'..package.path
local lfs=require('lfs')
local v3=require('hero_author.v3')
local cli=require('hero_author.cli')
local generate=require('hero_author.generate')
local OUT='scripts/lua_data/templates/authored_heroes.lua'
local PACKAGES='docs/character_pipeline/packages/'
local M={}

local function read(file) local f=assert(io.open(file,'rb'));local text=f:read('a');f:close();return (text:gsub('\r\n','\n')) end
local function text_of(value) if type(value)~='table' then return tostring(value) end
  local keys={};for k in pairs(value) do keys[#keys+1]=k end;table.sort(keys,function(a,b) return tostring(a)<tostring(b) end)
  local out={};for _,k in ipairs(keys) do out[#out+1]=(type(k)=='number' and '' or k..'=')..text_of(value[k]) end;return '{'..table.concat(out,', ')..'}' end

-- 兩份資料的不同處：{ {path,old,new}, ... }；帶 id 的列用 id 對，不用位置。
function M.differences(old,new)
  local rows={}
  local function walk(a,b,at)
    if type(a)~='table' or type(b)~='table' then if a~=b then rows[#rows+1]={path=at,old=a,new=b} end;return end
    local keys,seen={},{}
    for _,t in ipairs{a,b} do for k in pairs(t) do if not seen[k] then seen[k]=true;keys[#keys+1]=k end end end
    table.sort(keys,function(x,y) if type(x)==type(y) then return x<y end return type(x)=='number' end)
    for _,k in ipairs(keys) do
      local row=a[k]~=nil and a[k] or b[k]
      walk(a[k],b[k],at..'/'..(type(k)=='number' and type(row)=='table' and row.id or tostring(k)))
    end
  end
  walk(old,new,'');return rows
end

-- 以 root 底下的來源重做；回傳現有資料、重做的資料，以及每一招屬於哪個英雄。
function M.regenerate(root)
  local current=read(root..OUT)
  local old,new=generate.load(current),generate.load(current)
  local names={};for _,row in ipairs(new.packages) do names[#names+1]=type(row)=='table' and (row.package or row.id) or row end;table.sort(names)
  assert(#names>0,OUT..' 裡沒有任何英雄')
  local owner={}
  for _,name in ipairs(names) do
    local dir=root..PACKAGES..name
    assert(lfs.attributes(dir,'mode')=='directory','缺少英雄來源 '..dir)
    local entries=generate.package_entries(cli.load_package(dir,root=='' and '.' or root:sub(1,-2)),nil)
    for _,ability in ipairs(entries.abilities) do owner[ability.id]=name end
    new=generate.merge(new,entries)
  end
  return old,new,owner
end

-- 逐項的說明：哪個英雄、哪個項目、兩邊各是什麼。
function M.describe(rows,owner)
  local out={}
  for _,row in ipairs(rows) do
    local id,rest=row.path:match('^/abilities/([^/]+)/(.+)$')
    local name=id and ((owner[id] and owner[id]..' ' or '')..id..' 的 '..rest) or row.path:sub(2)
    out[#out+1]=name..'：現有 '..text_of(row.old)..'，照來源是 '..text_of(row.new)
  end
  return out
end

function M.main(args)
  assert(args[1]==nil or (args[1]=='--check' and args[2]==nil),'用法：tools\\lua\\lua.exe scripts\\authored_heroes.lua [--check]')
  local old,new,owner=M.regenerate('')
  local rows=M.differences(old,new)
  if args[1]=='--check' then
    if #rows==0 then print('ok '..OUT);return 0 end
    for _,line in ipairs(M.describe(rows,owner)) do io.stderr:write(line..'\n') end
    io.stderr:write(OUT..' 和英雄來源有 '..#rows..' 處不同。重做：tools\\lua\\lua.exe scripts\\authored_heroes.lua；會改到對局的先問協調者。\n')
    return 1
  end
  local before=read(OUT);local crlf
  do local f=assert(io.open(OUT,'rb'));crlf=f:read('a'):find('\r\n',1,true);f:close() end
  local text=generate.render(new):gsub('\r\n','\n')
  if text==before then print('unchanged '..OUT);return 0 end
  if crlf then text=text:gsub('\n','\r\n') end
  local f=assert(io.open(OUT,'wb'));f:write(text);f:close();print('wrote '..OUT..'，改了 '..#rows..' 處');return 0
end

if arg and arg[0] and arg[0]:match('authored_heroes%.lua$') then os.exit(M.main(arg)) end
return M
