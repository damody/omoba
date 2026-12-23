-- 919 個特效的 UE 基準：統計、軌跡、照片。條件見 omfre/docs/spec/ue-dump-requirements.md 第 3、4 節。
--   tools\lua\lua.exe scripts\omfre_export_baseline.lua [--out DIR] [--batch N] [--first-seed N] [--runs N] [--stats-only]
--                                                       [--only 字串] [--limit 批數] [--binaries DIR]
--   tools\lua\lua.exe scripts\omfre_export_baseline.lua --compare A B   兩批平均粒子數的差距，>= 5% 的列出來，有就 exit 1
-- 已有輸出的特效會跳過，所以可以隨時中斷再接著跑。每批各拿一次 live_match 鎖，讓實機局插得進來。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local c=require('omfre_export_common')
local lfs=require('lfs')
local p,json=c.bootstrap.lib('path'),c.bootstrap.lib('json')
local o={}
local i=1
while i<=#arg do
  local name=assert(arg[i]:match('^%-%-(.+)$'),'未知參數 '..arg[i])
  if name=='stats-only' then o[name]=true
  elseif name=='compare' then o.compare={assert(arg[i+1]),assert(arg[i+2])};i=i+2
  else i=i+1;o[name]=assert(arg[i],'--'..name..' 缺少值') end
  i=i+1
end

if o.compare then
  local a,b=o.compare[1],o.compare[2]
  local checked,bad=0,0
  local function total(set)
    local out={}
    for name,e in pairs(set.emitters) do local n=0;for _,row in ipairs(e.count) do n=n+row[1] end;out[name]=n end
    return out
  end
  for file in lfs.dir(b..'/stats') do
    if file:find('%.json$') and p.is_file(a..'/stats/'..file) then
      local x,y=total(json.decode(c.read(a..'/stats/'..file)).sets.A),total(json.decode(c.read(b..'/stats/'..file)).sets.A)
      for name,n in pairs(x) do
        checked=checked+1
        local m=y[name] or 0
        local gap=math.abs(n-m)/math.max(n,m,1e-9)
        if gap>=0.05 then bad=bad+1;print(('%s\t%s\t%.4g\t%.4g\t%.1f%%'):format(file,name,n,m,gap*100)) end
      end
    end
  end
  print(('比對 %d 個發射器，差距 >= 5%% 的 %d 個'):format(checked,bad))
  if bad>0 then os.exit(1) end
  return
end

local out=(p.absolute(o.out or c.path('omfre/target/baseline/ue')):gsub('\\','/'))
local hdr={}
for line in c.read(c.path('omfre/docs/baseline/fx-image-hdr.txt')):gmatch('[^\r\n]+') do if not line:find('^#') then hdr[line]=true end end
local rows={}
local function walk(dir,prefix)
  local names={}
  for name in lfs.dir(dir) do if name~='.' and name~='..' then names[#names+1]=name end end
  table.sort(names)
  for _,name in ipairs(names) do
    local full=dir..'/'..name
    if lfs.attributes(full,'mode')=='directory' then walk(full,prefix..name..'/')
    elseif name:find('%.dfs$') then
      local id=name:sub(1,-5)
      local text=c.read(full)
      -- B 每個系統都有（都宣告了 Tint）；C 只給讀擁有者位置或速度的。
      local sets=o['stats-only'] and 'A' or (text:find('Engine%.Owner%.Velocity') or text:find('Engine%.Owner%.Position')) and 'ABC' or 'AB'
      local done=p.is_file(out..'/stats/'..id..'.json') and (o['stats-only'] or p.is_file(out..'/images/'..id..'.json'))
      if not done and (not o.only or id:find(o.only,1,true)) then
        rows[#rows+1]=('/Game/%s%s.%s\t%s\t%s'):format(prefix,id,id,sets,hdr[prefix..name] and 'hdr' or '')
      end
    end
  end
end
walk(c.root..'/omfue/DFX','')
local size=tonumber(o.batch or 40)
local batches=math.ceil(#rows/size)
print(('[omfre-baseline] 還有 %d 個，分 %d 批'):format(#rows,batches))
local bad=0
for n=1,math.min(batches,tonumber(o.limit or batches)) do
  local list=c.path(('omfre/target/export-log/baseline-%s-%d.list'):format(o['first-seed'] or 0,n))
  c.write(list,table.concat(rows,'\n',(n-1)*size+1,math.min(n*size,#rows))..'\n')
  local args={'-run=OmFreExport','-Mode=baseline','-List='..list,'-Out='..out,'-FirstSeed='..(o['first-seed'] or 0),'-Runs='..(o.runs or 16)}
  if o['stats-only'] then args[#args+1]='-NoPictures' end
  local code=c.commandlet{label=('baseline %d/%d'):format(n,batches),args=args,log=list:gsub('%.list$','.log'),timeout=1700,rhi=true,binaries=o.binaries}
  if code~=0 then bad=bad+1 end
end
if bad>0 then error(('%d 批有失敗，看 omfre/target/export-log'):format(bad),0) end
