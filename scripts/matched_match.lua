-- 配對系統的一場對局：開選角房間 → 用選角結果開後端 → 等結果。由對局代理（omoba-match-agent）每場開一支。
--
--   tools\lua\lua.exe scripts\matched_match.lua --match FILE.json --output 新資料夾 [--recipe 配方] [--bind 本機或區網IP]
--       [--selection-seconds 90] [--profile release|debug] [--parent PID] [--standby FILE]
--
-- FILE.json：{"schema_version":1,"match_id":"…","teams":[{"players":["代碼",…],"bots":[等級,…]},{…}],"tickets":{"代碼":"64 個十六進位字"}}
--   隊伍 0、1 是遊戲的隊伍 1、2；每隊真人依序坐進配方裡那一隊的位子，其餘是機器人。機器人等級目前只記錄，遊戲只有一級。
--
-- 進度寫在 OUTPUT/events.jsonl，一行一則，代理照順序讀。檔案裡有每個人的憑證，只留在這台主機：
--   {"event":"selection","endpoint":"IP:埠","players":{"代碼":"選角邀請原文"}}
--   {"event":"match","endpoint":"IP:埠","players":{"代碼":"進場憑證"}}
--   {"event":"finished","outcome":"won|draw|no_contest","team":0,"leavers":["代碼"],"reason":"…"}
--   {"event":"rejected","reason":"…"}     選角房間還沒開成就失敗，可以換一台主機
-- 最後一則一定是 finished 或 rejected；行程結束卻沒有這兩則，就是這支腳本自己壞了。finished 在結果一出來就寫，後端再過幾秒才關。
-- 建立 OUTPUT/cancel 就停掉這一場。每一步花多久印在標準輸出。
-- --standby 給檔名時先待命：把每場都一樣的準備做完，等 --match 的檔案出現才開始，期間把「目前的空位數 遊戲版本」寫進那個檔。
-- --parent 給代理的行程編號，它不在了也會停。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local M={SELECTION_PORT=80,FREE_MS=3000,CANCELLED='配對系統取消了這一場',
  LINGER_SECONDS=30} -- 結束後後端最多再開多久，讓跑得慢的裝置看到勝負；真人都離開就提早關

function M.options(args)
  local options={recipe='scripts/lua_data/moba_role_match.lua',bind='127.0.0.1',selection_seconds=90,profile='release'}
  local known={match=true,output=true,recipe=true,bind=true,selection_seconds=true,profile=true,parent=true,standby=true}
  local i=1
  while i<=#args do
    local key=args[i]:match('^%-%-([%l%-]+)$')
    key=key and key:gsub('%-','_')
    assert(known[key],'不認得的參數：'..args[i])
    options[key]=assert(args[i+1],args[i]..' 需要一個值')
    i=i+2
  end
  assert(options.match and options.output,'需要 --match 與 --output；用法見檔案開頭')
  options.selection_seconds=assert(math.tointeger(tonumber(options.selection_seconds)),'--selection-seconds 要是整數')
  if options.parent then options.parent=assert(math.tointeger(tonumber(options.parent)),'--parent 要是整數') end
  require('moba_network_launch').local_ipv4(options.bind)
  return options
end

-- 把配對結果排進配方的座位。回傳對局計畫，以及「遊戲裡的玩家編號 → erps 代碼、隊伍」。
function M.seat(recipe,match)
  assert(match.schema_version==1 and type(match.match_id)=='string' and #(match.teams or {})==2,'配對內容不完整')
  local plan=json.decode(json.encode(recipe))
  local people={}
  for index,team in ipairs(match.teams) do
    local seats={}
    for _,player in ipairs(plan.players) do if player.team_id==index then seats[#seats+1]=player end end
    table.sort(seats,function(x,y) return x.player_id<y.player_id end)
    local players=team.players or {}
    assert(#players+#(team.bots or {})==#seats,('隊伍 %d 有 %d 人加 %d 個機器人，地圖要 %d 個座位'):format(index-1,#players,#(team.bots or {}),#seats))
    for at,seat in ipairs(seats) do
      seat.bot=players[at]==nil
      if players[at] then
        local ticket=tostring((match.tickets or {})[players[at]])
        assert(#ticket==64 and ticket:match('^[%da-f]+$'),'每位真人要有一張入場憑證')
        people[seat.player_id]={id=players[at],team=index,ticket=ticket}
      end
    end
  end
  assert(next(people),'一場至少要有一位真人')
  plan.showcase=nil
  return plan,people
end

-- 展示用：機器人只能用哪些英雄（逗號分隔）。選角主機讀同一個環境變數。
function M.bot_heroes(text)
  if not text or text=='' then return nil end
  local heroes={}
  for hero in text:gmatch('[^,]+') do heroes[#heroes+1]=hero end
  return heroes
end

-- 後端寫的結果 → 給 erps 的結果。
function M.outcome(result,people)
  assert(result.schema_version==1 and result.scope=='match-result','看不懂的結果檔')
  local leavers={}
  for _,id in ipairs(result.leavers or {}) do leavers[#leavers+1]=assert(people[id],'結果檔裡有不認得的玩家').id end
  if result.outcome=='won' then
    assert(result.winner_team==1 or result.winner_team==2,'結果檔沒有勝隊')
    return {event='finished',outcome='won',team=result.winner_team-1,leavers=leavers}
  elseif result.outcome=='draw' then return {event='finished',outcome='draw',leavers=leavers} end
  local why=({abandoned='真人都離開了',no_show='開局時有人沒有進場'})[result.outcome]
  return {event='finished',outcome='no_contest',leavers=leavers,reason=assert(why,'看不懂的結果：'..tostring(result.outcome))}
end

-- 每場都有一份遊戲模組的副本，約 340 MB，隨時能從建置再複製；打完就刪，紀錄留著查錯。
function M.drop_modules(match)
  local lfs,folder=require('lfs'),path.join(match,'artifacts','scripts')
  if not path.is_directory(folder) then return end
  local names={}
  for name in lfs.dir(folder) do if name:lower():match('%.dll$') then names[#names+1]=name end end
  for _,name in ipairs(names) do os.remove(path.join(folder,name)) end
end

function M.run(options,deps)
  deps=deps or {}
  local process,time=deps.process or b.lib('process'),deps.time or b.lib('time')
  local launch,slots=require('moba_role_launch'),deps.slots or require('match_slots')
  local artifacts=deps.artifacts or require('run_artifacts')
  local output=path.absolute(options.output,b.root)
  assert(not path.exists(output),'--output 要是新的資料夾：'..output)
  path.mkdir_p(output)
  local events=path.join(output,'events.jsonl')
  local opened,closed=false,false
  local function say(event)
    if event.event=='selection' then opened=true end
    closed=closed or event.event=='finished' or event.event=='rejected'
    path.append(events,json.encode(event)..'\n')
  end
  local parent=options.parent and process.inspect(options.parent)
  local next_look=0
  local function check()
    if path.exists(path.join(output,'cancel')) then error(M.CANCELLED,0) end
    local now=time.monotonic_ms()
    if options.parent and now>=next_look then
      next_look=now+3000
      local alive=process.inspect(options.parent)
      if not parent or not alive or alive.path~=parent.path then error('對局代理已經不在，停掉這一場',0) end
    end
  end

  local host -- 選角主機；後端開好後就不需要了
  local function stop_host()
    if host and process.owned_alive(host) then process.stop_owned(host) end
    host=nil
  end
  local before=time.monotonic_ms()
  local function step(name)
    local at=time.monotonic_ms()
    print(('%s %-6s %.1f 秒'):format(os.date('%H:%M:%S'),name,(at-before)/1000));io.stdout:flush()
    before=at
  end
  local ok,why=xpcall(function()
    local config=require('moba_config_command')
    local settings={profile=options.profile,recipe=options.recipe}
    local request=path.absolute(options.match,b.root)
    local recipe=launch.load_recipe({recipe=options.recipe,hero_selections={}})
    if options.standby then
      -- 這裡做過的檢查與複製，開場時只要確認沒有變。
      artifacts.stage_binaries(b.root,{{name='moba-config.exe',source=config.resolve(settings)}})
      local version=config.run(settings,{'--game-version'},process).stdout:match('^%s*(%d+:%x+)%s*$')
      assert(version,'moba-config 沒有說明遊戲版本')
      step('待命')
      local file=path.absolute(options.standby,b.root)
      repeat
        check()
        path.write(file,('%d %s\n'):format(slots.free(b.root),version),true)
      until time.wait_file(request,M.FREE_MS)
      before=time.monotonic_ms()
    end
    local match=json.read(request)
    local seated,people=M.seat(recipe,match)
    -- 場次滿了只等一下就說，讓配對系統找別台或稍後再試。上一層已經登記好一場（測試用）就直接用它的。
    local slot <close> = slots.enter(b.root,{run=output,label='配對 '..match.match_id,wait_seconds=12})
    -- 場次放掉之前會等自己的程序結束，所以選角主機要先停（後宣告的先關）。
    local _host <close> = setmetatable({},{__close=function() pcall(stop_host) end})
    step('場次')
    local candidate=path.join(output,'candidate.json')
    path.write(candidate,json.encode(seated))
    local locked=json.decode(config.run(settings,{'--lock-plan',candidate},process).stdout)
    assert(locked.scope=='host-prepared-selection','對局計畫檢查沒有過')
    step('計畫')
    local exe=artifacts.stage_binaries(b.root,{{name='moba-config.exe',source=config.resolve(settings)}}).files['moba-config.exe']

    local room=path.join(output,'selection')
    local address=options.bind..':'..(slot.block+M.SELECTION_PORT)
    local _,record=process.spawn_owned(exe,{'--selection-host',candidate,address,room},{cwd=b.root,
      env={OMB_LUA_CONTENT='0',OMB_LUA_HOT_RELOAD='0',OMB_SELECTION_SECONDS=tostring(options.selection_seconds)},
      stdout=path.join(output,'selection.stdout.log'),stderr=path.join(output,'selection.stderr.log')})
    host=record;slot:attach(record,'selection-host')
    step('主機')
    -- 等檔案出現；主機先結束就回傳 nil。
    local function wait_for(names,seconds)
      local deadline=time.monotonic_ms()+seconds*1000
      while true do
        check()
        local alive=process.owned_alive(host)
        for _,name in ipairs(names) do
          if path.is_file(path.join(room,name)) then return name,json.read(path.join(room,name)) end
        end
        if not alive then return nil end
        assert(time.monotonic_ms()<deadline,'選角主機沒有回應')
        time.sleep_ms(100)
      end
    end
    local _,ready=wait_for({'ready.json'},30)
    assert(ready and ready.address==address,'選角主機沒有開起來，見 selection.stderr.log')
    local invitations={}
    for id,person in pairs(people) do invitations[person.id]=path.read(path.join(room,'player-'..id..'.json')) end
    say({event='selection',endpoint=address,players=invitations})
    step('房間')

    -- 主機自己會在時限內定案，或列出誰沒鎖定；多給的時間只防它卡住。
    local name,final=wait_for({'finalized-plan.json','expired.json'},options.selection_seconds+30)
    assert(name,'選角主機中途結束，見 selection.stderr.log')
    if name=='expired.json' then
      local late={}
      for _,id in ipairs(final.unlocked_player_ids) do late[#late+1]=assert(people[id]).id end
      say({event='finished',outcome='no_contest',leavers=late,reason='選角時間到，有人沒有鎖定'})
      return
    end
    step('選角')
    launch.assert_final_roster(locked.plan,final.plan,{bot_heroes=M.bot_heroes(os.getenv('OMB_SELECTION_HEROES'))})
    local chosen=path.join(output,'chosen-plan.json')
    path.write(chosen,json.encode(launch.omit_empty_summoner_loadouts(final.plan)))

    -- 後端：和其他局同一套準備與啟動，多一份入場憑證與結果檔的設定。
    local server=launch.options({'--server-only','--recipe',chosen,'--profile',options.profile,'--server-bind',options.bind,
      '--port',tostring(slot.port),'--output',path.join(output,'match')})
    server.cpu_share=slot.share
    local plan=launch.prepare(server,process)
    step('準備')
    check()
    local result=path.join(output,'match','result.json')
    local tickets,entries={},{}
    for id,person in pairs(people) do
      tickets[tostring(id)]=person.ticket
      entries[person.id]=json.encode({schema_version=1,scope='match-entry',server=plan.server_address,player_id=id,team_id=person.team,
        content_hash=plan.content_hash,ticket=person.ticket})
    end
    local setup=path.join(output,'match-host.json')
    path.write(setup,json.encode({schema_version=1,tickets=tickets,result=result,wait_seconds=options.wait_seconds,
      linger_seconds=M.LINGER_SECONDS}))
    plan.server.env.OMB_MATCH_HOST=setup
    -- 後端能收人了才把位址交出去。
    local log,announced=path.join(output,'match','server.stdout.log'),false
    local clock=setmetatable({sleep_ms=function(ms)
      -- 結果一出來就回報；之後只等後端自己關，不再理會取消。
      if not closed and path.is_file(result) then say(M.outcome(json.read(result),people)) end
      if not closed then check() end
      if not announced and path.is_file(log) and path.read(log):find(launch.SERVER_READY_LINE,1,true) then
        announced=true;stop_host()
        say({event='match',endpoint=plan.server_address,players=entries})
        step('後端')
      end
      return time.sleep_ms(ms)
    end},{__index=time})
    local launched,failure=pcall(deps.launch or launch.launch,plan,nil,process,clock,slot)
    -- 結果寫好之後後端才出錯，結果照樣算數。
    if not closed and path.is_file(result) then say(M.outcome(json.read(result),people)) end
    if closed then return end
    assert(launched,failure)
    error('後端結束了，但沒有結果，見 match/server.stdout.log',0)
  end,function(message) return type(message)=='string' and message:find(M.CANCELLED,1,true) and M.CANCELLED or debug.traceback(message) end)
  -- 到這裡後端已經結束，沒有人在用了。
  if not require('server_logs').keep() then M.drop_modules(path.join(output,'match')) end
  if not ok then
    path.append(path.join(output,'errors.md'),'\n# 這一場沒有打完\n\n'..tostring(why)..'\n')
    if not closed then
      local reason=tostring(why):match('^[^\n]*')
      say(opened and {event='finished',outcome='no_contest',leavers={},reason=reason} or {event='rejected',reason=reason})
    end
  end
  return ok,why
end

if arg and arg[0] and arg[0]:match('matched_match%.lua$') then
  local options=M.options(arg)
  -- 整串程序放進同一個工作群組：這支腳本被結束時，選角主機與後端一起結束。
  b.lib('process').supervise_workflow(source,arg)
  local ok,why=M.run(options)
  if not ok then io.stderr:write(tostring(why)..'\n');os.exit(1,true) end
end
return M
