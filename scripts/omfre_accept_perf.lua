-- omfre 一局打完後的效能檢查，取代 verify_moba_local_baseline 的量測部分。
-- 統計用 moba_performance_report。驗收標準是 120 fps（使用者 2026-12-24 決定），門檻在
-- docs/plans/baselines/omfre-120fps-local-two-player-v1.json；四項前端門檻是 60 Hz 舊基準的一半，由團隊按比例訂。
--
--   tools\lua\lua.exe scripts\omfre_accept_perf.lua --run 執行目錄 [--fps 60]
--
-- omfre_run、omfre_run_split 預設就是 120；其他入口要帶 --frame-cap 120，否則停在 60 fps，一定不過。開視窗時另外要
-- --client-arg -om-present=immediate，不然最多到螢幕的更新率。
-- --fps 60 用凍結的舊基準（moba-60hz-local-two-player-v1.json）重看改標準以前、以 60 fps 跑的局。
-- 另外列出整局的 99% 與超標格數（量測），目前不影響判定。
-- 執行目錄是 omfre_run_split.lua 的輸出。只用前端的 4 項門檻判定通過與否；後端、client runtime 與封包大小
-- 的門檻是照舊的「單線、兩位玩家」負載凍結的，omfre 沒有同樣的場次，只列出來參考。
-- 結束碼：0 通過，1 有前端項目不通過或資料讀不出來。報告寫在執行目錄的 omfre-perf-p<編號>.json。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')
local function baseline(name) return path.join(b.root,'docs','plans','baselines',name) end
local M={BASELINES={['120']=baseline('omfre-120fps-local-two-player-v1.json'),['60']=baseline('moba-60hz-local-two-player-v1.json')}}

-- 後端後來多了分段與逐系統的紀錄，moba_performance_report 不認得，會整份判錯；只留它要的整格計算時間。
function M.server_log(text)
  return (text:gsub('[^\n]*\n?',function(line)
    if line:find('OM_PERF {',1,true) and not line:find('"metric":"tick_compute"',1,true) then return '' end
  end))
end

-- 使用者 2026-12-24 要改看 99% 並限制最慢的一格。判定規則確認前只列出來，不影響通過與否。
-- 項目在基準 json 的 reported；兩格的時間是 120 fps 的 16.67 毫秒。
function M.reported(fps) return b.lib('json').decode(path.read(M.BASELINES[fps])).reported or {} end

-- 從前端 log 的累計分布（OM_PERF_HIST）算整局的 99% 與超標格數，不排除任何一格。
-- 分桶寬 0.25 毫秒：p99 是桶的上緣；跨過 BUDGET 的那一桶分不出來，所以 over 是下限、over_at_most 是上限。
-- windows 是最長那格超標的 60 格視窗，時間取自 log（UTC）。讀不到分布回傳 nil。
function M.frame_stats(text,metric,budget)
  local json=b.lib('json')
  local segments,windows,last={},{},nil
  local function field(line) return line:find('"metric":"'..metric..'"',1,true) and json.decode(line:match('{.*}')) end
  for line in text:gmatch('[^\r\n]+') do
    if line:find('OM_PERF_HIST {',1,true) then
      local item=field(line)
      if item then
        -- 樣本變少表示換局歸零：前一段已經印完。
        if not last or item.samples<last.samples then segments[#segments+1]=item else segments[#segments]=item end
        last=item
      end
    elseif line:find('OM_PERF {',1,true) then
      local item=field(line)
      if item and item.max>budget then windows[#windows+1]={time=line:match('%-(%d%d%.%d%d%.%d%d)') or '?',max=item.max} end
    end
  end
  if #segments==0 then return nil end
  local counts,samples,max,width={},0,0,segments[1].bucket_ns
  for _,item in ipairs(segments) do
    max=math.max(max,item.max)
    for bucket,count in item.counts:gmatch('(%d+):(%d+)') do
      bucket,count=math.tointeger(bucket),math.tointeger(count)
      counts[bucket]=(counts[bucket] or 0)+count;samples=samples+count
    end
  end
  local order={}
  for bucket in pairs(counts) do order[#order+1]=bucket end
  table.sort(order)
  local rank,seen,p99,over,at_most=math.ceil(samples*0.99),0,nil,0,0
  for _,bucket in ipairs(order) do
    seen=seen+counts[bucket]
    if not p99 and seen>=rank then p99=math.min((bucket+1)*width,max) end
    if bucket*width>=budget then over=over+counts[bucket] end
    if (bucket+1)*width>budget then at_most=at_most+counts[bucket] end
  end
  return {metric=metric,budget=budget,samples=samples,p99=p99,max=max,over=over,over_at_most=at_most,windows=windows}
end

-- 回傳 是否通過、每項 {player,required,passed,component,metric,statistic,actual,limit}、錯誤文字。
function M.check(run,report,fps)
  local limits=assert(M.BASELINES[fps or '120'],'--fps 只能是 120 或 60')
  report=report or require('moba_performance_report').main
  local server=path.join(run,'omfre-perf-server.log')
  path.write(server,M.server_log(path.read(path.join(run,'server','server.stdout.log'))),true)
  local rows,errors,players={},{},0
  for player=1,10 do
    local dir=path.join(run,'p'..player)
    local log=path.join(dir,'ue-p'..player..'.log')
    if path.is_file(log) then
      players=players+1
      local out=path.join(run,'omfre-perf-p'..player..'.json')
      os.remove(out)
      local _,result=report({'--server',server,'--runtime',path.join(dir,'runtime-p'..player..'.stderr.log'),
        '--unreal',log,'--baseline',limits,'--out',out},{stdout=function() end})
      result=result or {errors={'沒有產生報告'}}
      for _,list in ipairs({result.errors or {},result.missing or {}}) do
        for _,item in ipairs(list) do
          item=type(item)=='table' and b.lib('json').encode(item) or item
          -- 超過門檻也會列成錯誤；那個看下面的逐項結果。
          if not item:find('^baseline comparison failed') then errors[#errors+1]=('p%d %s'):format(player,item) end
        end
      end
      for _,item in ipairs(result.thresholds or {}) do
        rows[#rows+1]={player=player,required=item.component=='unreal',passed=item.pass==true,
          component=item.component,metric=item.metric,direction=item.direction,statistic=item.statistic,actual=item.actual,limit=item.limit}
      end
    end
  end
  if players==0 then errors[#errors+1]='執行目錄裡沒有前端的 log：'..run end
  local passed,required=#errors==0,0
  for _,row in ipairs(rows) do
    if row.required then required=required+1;passed=passed and row.passed end
  end
  return passed and required==players*4,rows,errors
end

if arg and arg[0] and arg[0]:match('omfre_accept_perf%.lua$') then
  local fps=arg[4] or '120'
  assert((#arg==2 or #arg==4 and arg[3]=='--fps' and M.BASELINES[fps]) and arg[1]=='--run',
    '用法：tools/lua/lua.exe scripts/omfre_accept_perf.lua --run 執行目錄 [--fps 60]')
  local passed,rows,errors=M.check(path.absolute(arg[2],b.root),nil,fps)
  for _,row in ipairs(rows) do
    print(('%-6s p%d  %-16s %-20s %-8s %-4s 實際 %s／上限 %s'):format(row.required and (row.passed and 'PASS' or 'FAIL') or (row.passed and '參考' or '參考*'),
      row.player,row.component,row.metric,row.direction or '',row.statistic,tostring(row.actual),tostring(row.limit)))
  end
  for player=1,10 do
    local log=path.join(path.absolute(arg[2],b.root),'p'..player,'ue-p'..player..'.log')
    for _,item in ipairs(path.is_file(log) and M.reported(fps) or {}) do
      local stats=M.frame_stats(path.read(log),item.metric,item.budget)
      if stats then
        local ms=function(ns) return ('%.2f'):format(ns/1e6) end
        local times={}
        for _,window in ipairs(stats.windows) do times[#times+1]=window.time..'='..ms(window.max) end
        print(('量測   p%d  %-20s %d 格，99%% %s、最長 %s 毫秒，超過 %s 毫秒的 %s 格%s'):format(player,item.metric,stats.samples,
          ms(stats.p99),ms(stats.max),ms(stats.budget),stats.over==stats.over_at_most and stats.over or stats.over..'～'..stats.over_at_most,
          #times>0 and '：'..table.concat(times,'、') or ''))
      else print(('量測   p%d  %-20s 沒有分布資料'):format(player,item.metric)) end
    end
  end
  for _,text in ipairs(errors) do print('ERROR  '..text) end
  if #M.reported(fps)>0 then print('（量測：判定規則還沒定案，不列入判定；時間是 log 的 UTC 時間）') end
  print('（參考*：超過凍結基準的上限；不是同一種負載時屬正常，不列入判定）')
  for _,row in ipairs(rows) do
    if fps=='120' and row.metric=='game_frame_interval' and row.statistic=='mean' and (tonumber(row.actual) or 0)>=16000000 then
      print(('p%d 平均只有約 60 fps：跑局時可能沒帶 --frame-cap 120'):format(row.player))
    end
  end
  print('omfre 效能（'..fps..' fps 標準）：'..(passed and '通過' or '不通過'))
  os.exit(passed and 0 or 1)
end
return M
