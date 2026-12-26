-- 對局中關掉再開 omfre 前端的驗收：後端與 client runtime 不動，前端開三次。
--   第 1 次打到一半按視窗的關閉鈕（離屏時沒有視窗，改成直接中止）；第 2 次直接中止，模擬當掉；第 3 次正常關閉。
--   每次重開都要接回同一局、時間往前走，而且新的移動與另一種操作被後端接受。
-- 做法：啟動程序把「前端」換成這支腳本的 --child 模式，由它開關真正的 om-client；其他流程與鎖和一般的局相同。
-- 對應 omfue 的 ue_renderer_reconnect.lua。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,time,json=b.lib('path'),b.lib('process'),b.lib('time'),b.lib('json')
local M={}

M.OPENS=3
M.READY_MS,M.CLOSE_MS,M.PLAY_MS,M.AWAY_MS=150000,15000,8000,3000
-- 沒寫的參數用這些。地圖是玩家玩的信長圖（使用者 2026-12-26：不再用快速圖）。
M.DEFAULTS={{'--recipe','scripts/lua_data/moba_single_player.lua'},{'--autopilot','lane_v0'},{'--round-time-box-seconds','540'}}

-- 每次開啟用自己的資料夾，舊的紀錄才不會被當成新的證據。
function M.arguments(args,folder,player)
  local out={}
  for _,value in ipairs(args) do
    if value:match('^%-om%-log=') then value='-om-log='..path.join(folder,'client.log')
    elseif value:match('^%-om%-autopilot%-trace=') then value='-om-autopilot-trace='..path.join(folder,'autopilot-p'..player..'.jsonl')
    elseif value:match('^%-om%-loading%-screenshot=') then value='-om-loading-screenshot='..path.join(folder,'loading.png')
    elseif value:match('^%-om%-loading%-map%-screenshot=') then value='-om-loading-map-screenshot='..path.join(folder,'loading-map.png') end
    out[#out+1]=value
  end
  return out
end

-- 一次開啟的證據。log 是前端 log，trace 是 autopilot 紀錄。
function M.observe(log,trace,player)
  local seen={dismissed=log:find('OM_LOADING_SCREEN dismissed',1,true)~=nil,
    economy=log:find('OM_OWNER_ECONOMY player='..player..' ',1,true)~=nil,
    terminated=log:match('OM_SESSION_TERMINATED reason=(%S+)'),moves=0,others=0,rejected=0,last_tick=0}
  for line in log:gmatch('[^\r\n]+') do
    local phase,tick=line:match('OM_MATCH_STATE player='..player..' phase=(%d+) .-tick=(%d+)')
    if phase=='1' and not seen.first_tick then seen.first_tick=tonumber(tick) end
  end
  for line in trace:gmatch('([^\n]+)\n') do
    local ok,row=pcall(json.decode,line)
    if ok and type(row)=='table' then
      seen.last_tick=math.max(seen.last_tick,tonumber(row.tick) or 0)
      if row.event=='authority' then
        local intent=tostring(row.autopilot_intent)
        if row.ack_result~='accepted' then seen.rejected=seen.rejected+1
        elseif intent:match('^move_') or intent=='minimap_move' then seen.moves=seen.moves+1
        else seen.others=seen.others+1 end
      end
    end
  end
  seen.playing=seen.dismissed and seen.economy and seen.first_tick~=nil and seen.moves>0 and seen.others>0
  return seen
end

-- opens 是每次開啟的紀錄。回傳逐項結果與是否全部通過。
function M.verdict(opens,expected)
  local rows,ok={},true
  local function row(pass,name,detail) rows[#rows+1]={ok=pass,name=name,detail=detail};ok=ok and pass end
  row(#opens==expected,'開啟次數',('%d／%d'):format(#opens,expected))
  for index,open in ipairs(opens) do
    local seen,name=open.seen,'第 '..index..' 次'
    row(seen.playing==true,name..'可以操作',('載入完成=%s 移動 %d、其他操作 %d、被拒 %d'):format(tostring(seen.dismissed),seen.moves,seen.others,seen.rejected))
    row(seen.terminated==nil,name..'沒有被結束',seen.terminated or '')
    row(open.closed==true,name..'關得掉',open.how..(open.exit_text and '，代碼 '..open.exit_text or ''))
    -- 直接中止的代碼是我們給的，不看；其他結束方式都該是 0。
    if open.how~='直接中止' and (open.exit_code or open.exit_error) then
      row(open.exit_code==0,name..'結束代碼正常',open.exit_text or '讀不到：'..open.exit_error)
    end
    local before=opens[index-1]
    if before then
      row((seen.first_tick or 0)>before.seen.last_tick,name..'接回同一局',
        ('重開前 tick %d，重開後從 %s 開始'):format(before.seen.last_tick,tostring(seen.first_tick)))
    end
  end
  return rows,ok
end

local function read(file)
  local handle=io.open(file,'rb')
  if not handle then return '' end
  local text=handle:read('a');handle:close()
  return text or ''
end

function M.child(file)
  local spec,session=json.read(file),require('moba_session_process')
  -- 用父程序的登記來登記每一個前端，鎖才會等它們真的結束。
  local lock <close> = assert(require('match_slots').join(b.root),'找不到父程序登記的場次')
  local opens={}
  local function save() path.write(path.join(spec.output,'reconnect-opens.json'),json.encode(opens),true) end
  for index=1,M.OPENS do
    local folder=path.mkdir_p(path.join(spec.output,'open-'..index))
    -- 由等候程序握著，結束代碼才留得下來。
    local entry=session.spawn('om-client-'..index,{exe=spec.exe,args=M.arguments(spec.args,folder,spec.player),cwd=spec.cwd,
      stdout=path.join(folder,'client.stdout.log'),stderr=path.join(folder,'client.stderr.log')},
      path.join(folder,'process'),process,time,function(owned,label) lock:attach(owned,label) end)
    local record=entry.child
    local function observe()
      return M.observe(read(path.join(folder,'client.log')),read(path.join(folder,'autopilot-p'..spec.player..'.jsonl')),spec.player)
    end
    local began=time.monotonic_ms()
    local seen=observe()
    while not seen.playing and process.owned_alive(record) and time.monotonic_ms()-began<M.READY_MS do
      time.sleep_ms(1000);seen=observe()
    end
    local open={index=index,pid=record.pid,ready_ms=time.monotonic_ms()-began,seen=seen}
    opens[index]=open
    if seen.playing then time.sleep_ms(M.PLAY_MS) end
    local alive=process.owned_alive(record)
    local graceful=index~=2 and alive and process.close_window_owned(record)>0
    open.how=not alive and '自己結束了' or graceful and '按視窗關閉' or '直接中止'
    if alive and not graceful then process.stop_owned(record) end
    open.closed=alive and process.wait_owned(record,M.CLOSE_MS)
    if not open.closed and process.owned_alive(record) then process.stop_owned(record);process.wait_owned(record,M.CLOSE_MS) end
    local ended,exit=pcall(session.exit,entry,process)
    if ended then open.exit_code,open.exit_text=exit.exit_code,require('omfre_exit_codes').describe(exit.exit_code) else open.exit_error=tostring(exit) end
    open.seen=observe()
    save()
    print(('[omfre-reconnect] 第 %d 次：%s，%s'):format(index,open.seen.playing and '可以操作' or '不能操作',open.how))
    if not open.seen.playing or not open.closed then return end
    if index<M.OPENS then time.sleep_ms(M.AWAY_MS) end
  end
end

if arg and arg[0] and arg[0]:match('omfre_reconnect%.lua$') then
  if arg[1]=='--child' then M.child(arg[2]) return end
  if arg[1]=='--help' then
    print('用法：tools/lua/lua.exe scripts/omfre_reconnect.lua [--offscreen] [omfre_run.lua 的參數]')
    print('  預設用信長圖（moba_single_player.lua）、autopilot lane_v0，整局上限 540 秒。')
    print('  會開一個不搶焦點的視窗，才驗得到「按視窗關閉」；--offscreen 不開視窗，關閉都改成直接中止。')
    return
  end
  local series=require('omfre_run_series')
  local args,given,offscreen={},{},false
  for _,value in ipairs(arg) do
    if value=='--offscreen' then offscreen=true else args[#args+1]=value;given[value]=true end
  end
  for _,pair in ipairs(M.DEFAULTS) do
    if not given[pair[1]] then args[#args+1]=pair[1];args[#args+1]=pair[2] end
  end
  local run=series.options(args)
  local options=run.options
  assert(not options.managed_rounds and not options.connect and not options.server_only and not options.prepare_only,'這個驗收只打一局，而且後端要在這台電腦')
  process.supervise_workflow(source,arg)
  series.build(run)
  local output=options.output and path.absolute(options.output,b.root) or series.reserve(path.join(b.root,'target','omfre-reconnect'))
  assert(not path.exists(output),'輸出目錄已存在：'..output)
  local final={}
  for index,value in ipairs(run.args) do if value~='--output' and run.args[index-1]~='--output' then final[#final+1]=value end end
  final[#final+1]='--output';final[#final+1]=output
  series.round(run,final,'omfre_reconnect',function(plan,lock)
    assert(#plan.clients==1,'這個驗收只支援一位玩家')
    local spec=plan.clients[1].unreal
    local list={}
    for _,value in ipairs(spec.args) do if value~='-om-offscreen' then list[#list+1]=value end end
    if offscreen then list[#list+1]='-om-offscreen' end
    local file=path.join(output,'reconnect.json')
    path.write(file,json.encode({output=output,exe=spec.exe,cwd=spec.cwd,args=list,player=plan.clients[1].player_id}),true)
    plan.packaged_game=b.lib('platform').lua_executable
    spec.args={source,'--child',file}
    for key,value in pairs(lock:env()) do spec.env[key]=value end
  end)
  local file=path.join(output,'reconnect-opens.json')
  local rows,ok=M.verdict(path.is_file(file) and json.read(file) or {},M.OPENS)
  for _,row in ipairs(rows) do print(('%s %s  %s'):format(row.ok and 'PASS' or 'FAIL',row.name,row.detail)) end
  print('重開前端驗收：'..(ok and '通過' or '失敗')..'；紀錄在 '..output)
  os.exit(ok and 0 or 1,true)
end
return M
