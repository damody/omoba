-- 核對：dfx-census.tsv 裡用到的每個模組輸入、動態輸入引數、列舉值，都要能在 frozen/modules.json 找到。
-- 也核對 description 全是空字串：說明文字是 Epic 的原文，不能進公開倉庫。
-- 用法：tools\lua\lua.exe scripts\omfre_export_modules_check.lua；有遺漏或有說明文字時 exit 1。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local c=require('omfre_export_common')
local json=c.bootstrap.lib('json')
-- 比對時只看英數字；列舉顯示名另接受去掉結尾括號說明的寫法，例如 Complete (Let Particles Finish …)。
local function norm(s) return (s:gsub('[^%w]',''):lower()) end
local data=json.decode(c.read(c.path('omfre/docs/spec/frozen/modules.json')))
local enums,modules,described={},{},{}
for _,e in ipairs(data.enums) do
  local set={}
  for _,v in ipairs(e.entries) do set[norm(v.internal)]=true;set[norm(v.display)]=true;set[norm((v.display:gsub('%s*%b()%s*$','')))]=true end
  enums[e.name]=set
end
for _,m in ipairs(data.modules) do
  local inputs={}
  for _,v in ipairs(m.versions) do for _,i in ipairs(v.inputs) do
    if i.description~='' then described[#described+1]=m.name..'.'..i.name end
    local list=inputs[norm(i.name)] or {};inputs[norm(i.name)]=list;list[#list+1]=i
  end end
  modules[norm(m.name)]=inputs
end
local function find(module) return modules[norm((module:gsub('@.*$',''):match('[^/]+$')))] end
local checked,missing={},{}
for line in c.read(c.path('omfre/docs/baseline/dfx-census.tsv')):gmatch('[^\r\n]+') do
  local kind,what=line:match('^([^\t]+)\t([^\t]+)')
  if kind=='module argument' or kind=='dynamic input argument' or kind=='enum value' then
    checked[kind]=(checked[kind] or 0)+1
    local left,right=what:match('^(.-) = (.*)$')
    local module,input=left:match('^([^%.]+)%.(.+)$')
    local rows=module and find(module) and find(module)[norm(input)]
    local ok=rows~=nil
    if ok and kind=='enum value' then
      ok=false
      for _,i in ipairs(rows) do if i.type=='enum' and enums[i.enum][norm(right)] then ok=true end end
    end
    if not ok then missing[#missing+1]=line end
  end
end
for k,n in pairs(checked) do print(k,n) end
print('遺漏 '..#missing);for _,l in ipairs(missing) do print('  '..l) end
print('有說明文字 '..#described);for n=1,math.min(#described,5) do print('  '..described[n]) end
if #missing>0 or #described>0 then os.exit(1) end
