-- 合成檔檢查：現有的檔要和英雄來源一致；少一個欄位、多一個欄位、數值不同都要抓得到。
package.path='scripts/?.lua;tools/lua/?.lua;docs/character_pipeline/tools/?.lua;'..package.path
local heroes=require('authored_heroes')
local old,new,owner=heroes.regenerate('')
assert(#heroes.differences(old,new)==0,'合成檔和來源不同；執行 tools\\lua\\lua.exe scripts\\authored_heroes.lua --check 看是哪幾處')

local function copy(value) if type(value)~='table' then return value end;local out={};for k,v in pairs(value) do out[k]=copy(v) end;return out end
local function ability(data,id) for _,row in ipairs(data.abilities) do if row.id==id then return row end end;error('沒有 '..id) end
local function only(change,want)
  local broken=copy(new);change(broken)
  local lines=heroes.describe(heroes.differences(broken,new),owner)
  assert(#lines==1 and lines[1]:find(want,1,true),want..'：'..table.concat(lines,' | '))
end
only(function(data) ability(data,'a07_rouse_free').requires_status=nil end,'honda_tadakatsu a07_rouse_free 的 requires_status：現有 nil')
only(function(data) ability(data,'a07_rouse_free').requires_status='x' end,'現有 x，照來源是 a07t_strongest')
only(function(data) ability(data,'a07_rouse_free').extra=true end,'照來源是 nil')
print('authored_heroes_test ok')
