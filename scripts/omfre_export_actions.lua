-- 每位英雄一張動作圖（UE 基準）：格式和 omfre 的 `shot check` 相同，上排全身、下排握武器的手，最多 6 個動作。
--   tools\lua\lua.exe scripts\omfre_export_actions.lua [--out DIR] [--only 名稱,名稱] [--batch N]
-- 已有輸出的英雄會跳過；要重拍請換輸出資料夾。每批各拿一次 live_match 鎖。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local c=require('omfre_export_common')
local lfs=require('lfs')
local p=c.bootstrap.lib('path')
local o={}
for i=1,#arg,2 do o[assert(arg[i]:match('^%-%-(%w+)$'),'未知參數 '..arg[i])]=assert(arg[i+1],arg[i]..' 缺少值') end
local out=p.absolute(o.out or c.path('omfre/target/baseline/ue-actions')):gsub('\\','/')
local only
if o.only then only={};for name in o.only:gmatch('[^,]+') do only[name]=true end end
local rows={}
for file in lfs.dir(c.path('omfre/target/export/data/units')) do
  local class=file:match('^(OmHero.+)%.json$')
  if class then
    local name=class:sub(7):gsub('(%l)(%u)','%1_%2'):gsub('(%d)(%u)','%1_%2'):lower()
    if (not only or only[name]) and not p.is_file(out..'/'..name..'.json') then rows[#rows+1]=name..'\t/Script/OmGenerated.'..class end
  end
end
table.sort(rows)
local size=tonumber(o.batch or 50)
local batches=math.ceil(#rows/size)
print(('[omfre-actions] %d 位，分 %d 批'):format(#rows,batches))
local bad=0
for n=1,batches do
  local list=c.path(('omfre/target/export-log/actions-%d.list'):format(n))
  c.write(list,table.concat(rows,'\n',(n-1)*size+1,math.min(n*size,#rows))..'\n')
  local code=c.commandlet{label=('actions %d/%d'):format(n,batches),args={'-run=OmFreExport','-Mode=actions','-List='..list,'-Out='..out},log=list:gsub('%.list$','.log'),timeout=1700,rhi=true}
  if code~=0 then bad=bad+1 end
end
if bad>0 then error(('%d 批有失敗，看 omfre/target/export-log'):format(bad),0) end
