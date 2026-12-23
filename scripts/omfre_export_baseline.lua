-- 919 個特效的 UE 基準：統計、軌跡、照片。條件見 omfre/docs/spec/ue-dump-requirements.md 第 3、4 節。
--   tools\lua\lua.exe scripts\omfre_export_baseline.lua [--out DIR] [--batch N] [--first-seed N] [--runs N] [--stats-only]
--                                                       [--only 字串] [--limit 批數] [--binaries DIR]
--   tools\lua\lua.exe scripts\omfre_export_baseline.lua --compare A B   兩批平均粒子數的差距，>= 5% 的列出來，有就 exit 1
--   tools\lua\lua.exe scripts\omfre_export_baseline.lua --summary FILE [--out DIR]   每個發射器一列的摘要表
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
if o.summary then
  -- 每欄都由統計檔算出：平均粒子數的峰值與它的時刻、16 次裡最少與最多、最後還有粒子的時刻、總粒子秒數。
  local names,out_rows={},{'effect\tset\temitter\tend_seconds\tpeak\tpeak_seconds\tpeak_min\tpeak_max\tlast_seconds\tparticle_seconds\tforced_cpu'}
  for file in lfs.dir(out..'/stats') do if file:find('%.json$') then names[#names+1]=file end end
  table.sort(names)
  for _,file in ipairs(names) do
    local j=json.decode(c.read(out..'/stats/'..file))
    for _,set in ipairs{'A','B','C'} do
      local s=j.sets[set]
      -- 16 次裡最晚的一次；有任何一次 5 秒內沒結束就是 -1。
      local finish=0
      for _,v in ipairs(s and s.endSeconds or {}) do if type(v)~='number' or v<0 or finish<0 then finish=-1 else finish=math.max(finish,v) end end
      local emitters={}
      for name in pairs(s and s.emitters or {}) do emitters[#emitters+1]=name end
      table.sort(emitters)
      for _,name in ipairs(emitters) do
        local e=s.emitters[name]
        local peak,at,low,high,last,area,before=0,0,0,0,0,0,0
        for i,row in ipairs(e.count) do
          local t=e.ticks[i]*j.deltaSeconds
          if row[1]>peak then peak,at,low,high=row[1],t,row[2],row[3] end
          if row[3]>0 then last=t end
          area=area+row[1]*(t-before);before=t
        end
        out_rows[#out_rows+1]=('%s\t%s\t%s\t%.4g\t%.5g\t%.4g\t%.5g\t%.5g\t%.4g\t%.5g\t%d'):format(j.name,set,name,finish,peak,at,low,high,last,area,e.forcedCpu and 1 or 0)
      end
    end
  end
  c.write(c.path(o.summary),table.concat(out_rows,'\n')..'\n')
  print(('%d 個特效、%d 列 → %s'):format(#names,#out_rows-1,o.summary))
  return
end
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
