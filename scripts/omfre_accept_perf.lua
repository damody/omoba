-- omfre 一局打完後的效能檢查，取代 verify_moba_local_baseline 的量測部分。
-- 統計用 moba_performance_report。通過條件：每位玩家整局平均每秒 118 格以上（使用者 2026-12-24 決定，
-- 效能最佳化留到專案最後）；99%、最長一格、前端工作時間照樣列出來，不影響結果。門檻在
-- docs/plans/baselines/omfre-120fps-local-two-player-v1.json。
-- --strict 是最後最佳化階段用的嚴格規則，前端每位玩家五項都要過：間隔平均 9.25、99% 12.5、
-- 最慢一格不超過兩格時間（16.67 毫秒，一格都不行），前端工作平均 1、99% 7.5 毫秒。
--
--   tools\lua\lua.exe scripts\omfre_accept_perf.lua --run 執行目錄 [--strict | --fps 60]
--
-- omfre_run、omfre_run_split 預設就是 120；其他入口要帶 --frame-cap 120，否則停在 60 fps，一定不過。開視窗時另外要
-- --client-arg -om-present=immediate，不然最多到螢幕的更新率。
-- --fps 60 用凍結的舊基準（moba-60hz-local-two-player-v1.json）重看改標準以前、以 60 fps 跑的局。
-- 整局每一格都算，只有載入畫面不在統計裡。另外列出超過兩格時間的格數與時間（量測）。
-- 執行目錄是 omfre_run_split.lua 的輸出。只用前端的數字判定通過與否；後端、client runtime 與封包大小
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

-- 使用者 2026-12-24 定案的規則，在基準 json 的 frame_rules；60 fps 舊基準沒有，照舊看平均與最長。
function M.frame_rules(fps) return b.lib('json').decode(path.read(M.BASELINES[fps])).frame_rules or {} end
-- 平均每秒至少幾格，換成間隔的上限（奈秒）；沒有這條規則的基準回傳 nil。
function M.pass_rule(fps)
  local rule=b.lib('json').decode(path.read(M.BASELINES[fps])).pass_rule
  return rule and {metric=rule.metric,statistic=rule.statistic,min_fps=rule.min_fps,limit=1000000000//rule.min_fps}
end
M.TWO_FRAMES=16666667

-- 從前端 log 的累計分布（OM_PERF_HIST）算整局的 99% 與超標格數，不排除任何一格。
-- 分桶寬 0.25 毫秒：p99 是桶的上緣；跨過 BUDGET 的那一桶分不出來，所以 over 是下限、over_at_most 是上限。
-- windows 是最長那格超標的 60 格視窗，時間取自 log（UTC）；seconds 是量到的長度。讀不到分布回傳 nil。
function M.frame_stats(text,metric,budget)
  local json=b.lib('json')
  local segments,windows,last,window_max,sum={},{},nil,0,0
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
      if item then window_max=math.max(window_max,item.max);sum=sum+(item.sum or 0) end
      if item and item.max>budget then windows[#windows+1]={time=line:match('%-(%d%d%.%d%d%.%d%d)') or '?',max=item.max} end
    end
  end
  if #segments==0 then return nil end
  -- 當掉時最後幾百格可能還沒印進分布，最長的那格另外對照每個視窗。
  local counts,samples,max,width={},0,window_max,segments[1].bucket_ns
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
  return {metric=metric,budget=budget,samples=samples,p99=p99,max=max,over=over,over_at_most=at_most,windows=windows,seconds=sum/1e9}
end

-- 回傳 是否通過、每項 {player,required,passed,component,metric,statistic,actual,limit}、錯誤文字。
-- STRICT 用五項嚴格規則；沒給就只看平均。--fps 60 的舊基準沒有平均規則，照舊看它的四項。
-- 執行目錄裡某一方的資料夾：omfre_run_split 分成 server、p1…，omfre_run 全部放在同一層。
function M.side(run,name)
  local dir=path.join(run,name)
  return path.is_directory(dir) and dir or run
end

function M.check(run,report,fps,strict)
  local limits=assert(M.BASELINES[fps or '120'],'--fps 只能是 120 或 60')
  report=report or require('moba_performance_report').main
  local pass_rule=not strict and M.pass_rule(fps or '120') or nil
  local server=path.join(run,'omfre-perf-server.log')
  path.write(server,M.server_log(path.read(path.join(M.side(run,'server'),'server.stdout.log'))),true)
  local rows,errors,players={},{},0
  for player=1,10 do
    local dir=M.side(run,'p'..player)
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
        local row={player=player,required=item.component=='unreal',passed=item.pass==true,
          component=item.component,metric=item.metric,direction=item.direction,statistic=item.statistic,actual=item.actual,limit=item.limit}
        if pass_rule then
          row.required=row.required and item.metric==pass_rule.metric and item.statistic==pass_rule.statistic
          if row.required then row.limit,row.passed=pass_rule.limit,type(item.actual)=='number' and item.actual<=pass_rule.limit end
        end
        rows[#rows+1]=row
      end
    end
  end
  local rules=M.frame_rules(fps or '120')
  for player=1,10 do
    local log=path.join(M.side(run,'p'..player),'ue-p'..player..'.log')
    if #rules>0 and path.is_file(log) then
      local text=path.read(log)
      for _,rule in ipairs(rules) do
        local stats=M.frame_stats(text,rule.metric,rule.limit)
        local actual=stats and assert(({p99=stats.p99,slowest=stats.max})[rule.statistic],'不認得的統計：'..tostring(rule.statistic))
        if not stats and not pass_rule then errors[#errors+1]=('p%d 沒有 %s 的分布資料'):format(player,rule.metric) end
        rows[#rows+1]={player=player,required=not pass_rule,passed=actual~=nil and actual<=rule.limit,component='unreal',
          metric=rule.metric,statistic=rule.statistic,actual=actual,limit=rule.limit}
      end
    end
  end
  if players==0 then errors[#errors+1]='執行目錄裡沒有前端的 log：'..run end
  local passed,required=#errors==0,0
  for _,row in ipairs(rows) do
    if row.required then required=required+1;passed=passed and row.passed end
  end
  return passed and required==players*(pass_rule and 1 or #rules>0 and 2+#rules or 4),rows,errors
end

if arg and arg[0] and arg[0]:match('omfre_accept_perf%.lua$') then
  local fps,strict=arg[4] or '120',#arg==3 and arg[3]=='--strict'
  assert((#arg==2 or strict or #arg==4 and arg[3]=='--fps' and M.BASELINES[fps]) and arg[1]=='--run',
    '用法：tools/lua/lua.exe scripts/omfre_accept_perf.lua --run 執行目錄 [--strict | --fps 60]')
  local passed,rows,errors=M.check(path.absolute(arg[2],b.root),nil,fps,strict)
  for _,row in ipairs(rows) do
    print(('%-6s p%d  %-16s %-20s %-8s %-4s 實際 %s／上限 %s'):format(row.required and (row.passed and 'PASS' or 'FAIL') or (row.passed and '參考' or '參考*'),
      row.player,row.component,row.metric,row.direction or '',row.statistic,tostring(row.actual),tostring(row.limit)))
  end
  for player=1,10 do
    local log=path.join(path.absolute(arg[2],b.root),'p'..player,'ue-p'..player..'.log')
    for _,metric in ipairs(fps=='120' and path.is_file(log) and {'game_frame_interval'} or {}) do
      local stats=M.frame_stats(path.read(log),metric,M.TWO_FRAMES)
      if stats then
        local ms=function(ns) return ('%.2f'):format(ns/1e6) end
        local times={}
        for _,window in ipairs(stats.windows) do times[#times+1]=window.time..'='..ms(window.max) end
        print(('量測   p%d  %-20s %.0f 秒、%d 格，99%% %s、最長 %s 毫秒，超過 %s 毫秒的 %s 格%s'):format(player,metric,stats.seconds,stats.samples,
          ms(stats.p99),ms(stats.max),ms(stats.budget),stats.over==stats.over_at_most and stats.over or stats.over..'～'..stats.over_at_most,
          #times>0 and '：'..table.concat(times,'、') or ''))
      else print(('量測   p%d  %-20s 沒有分布資料'):format(player,metric)) end
    end
  end
  for _,text in ipairs(errors) do print('ERROR  '..text) end
  if fps=='120' then print('（量測的時間是 log 的 UTC 時間）') end
  print('（參考*：超過凍結基準或嚴格規則的上限，不列入判定）')
  for _,row in ipairs(rows) do
    if fps=='120' and row.metric=='game_frame_interval' and row.statistic=='mean' and (tonumber(row.actual) or 0)>=16000000 then
      print(('p%d 平均只有約 60 fps：跑局時可能沒帶 --frame-cap 120'):format(row.player))
    end
  end
  local rule=not strict and M.pass_rule(fps)
  for _,row in ipairs(rule and rows or {}) do
    if row.required and tonumber(row.actual) then print(('p%d 平均每秒 %.1f 格'):format(row.player,1e9/row.actual)) end
  end
  print('omfre 效能（'..(rule and '平均每秒 '..rule.min_fps..' 格以上' or fps..' fps '..(strict and '嚴格規則' or '舊基準'))..'）：'..(passed and '通過' or '不通過'))
  os.exit(passed and 0 or 1)
end
return M
