-- 用 omfre 前端連續打多局：每局結束後按「再玩一局」，舊的程序全部收掉，再開新的後端、client runtime 與前端。
-- 對應 omfue 的 run_moba_session_ue.lua；局與局之間的協調、紀錄格式與驗收腳本都是同一套。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,time,json=b.lib('path'),b.lib('process'),b.lib('time'),b.lib('json')
local launch=require('moba_role_launch')
local client=require('omfre_run_client')
local M={}

function M.options(args)
  local rest,exe,default_exe,_,extra=client.take_client_exe(args)
  client.default_frame_cap(rest)
  local options=launch.options(rest)
  assert(not options.managed_session_bootstrap,'--managed-session-bootstrap 由這支腳本自己產生')
  assert(options.profile=='release','只支援 release 建置')
  -- 自動操作的局沒有人會去關，每局都要有時間上限。
  assert(not options.autopilot or options.round_time_box_seconds,'--autopilot 要搭配 --round-time-box-seconds')
  return {args=rest,options=options,exe=exe,default_exe=default_exe,extra=extra}
end

-- 後端、client runtime 與前端從同一份已提交的版本建一次，之後每一局都用它。
function M.build(run)
  local artifacts=require('run_artifacts')
  if not run.options.no_build then
    local result=process.run(b.lib('platform').lua_executable,{path.join(b.root,'scripts','omfre_run_split.lua'),'--build-only',
      table.unpack(run.default_exe and {} or {'--client-exe',run.exe})},{cwd=b.root,check=false})
    assert(result.exit_code==0,'建置失敗：\n'..(result.stdout or ''):sub(-3000)..(result.stderr or ''):sub(-3000))
    local split=require('run_moba_split_local')
    artifacts.sources_as_of=json.read(split.build_record_path(split.snapshot_root(b.root))).as_of
  else
    -- 開始時是最新的就好；打到一半別人改了程式，不影響後面幾局。
    artifacts.sources_as_of=os.time()
  end
  assert(path.is_file(run.exe),'找不到 om-client 執行檔：'..run.exe)
  if run.options.no_build and not client.is_packaged(run.exe) then artifacts.verify_current_build('om-client',run.exe) end
end

-- 打一局並回傳計畫。wrap（可省略）可以在啟動前改計畫，參數是計畫與已取得的鎖。
function M.round(run,args,label,wrap)
  local options=launch.options(args)
  if options.managed_session_bootstrap then
    options.managed_catalog_scope=require('moba_managed_session').catalog_scope(
      json.decode(require('moba_config_command').run(options,{'--catalog-scope'},process).stdout))
  end
  local lock <close> = client.enter_match(options,path.absolute(options.output,b.root),label,run.exe)
  -- 選角定案後視窗留著當載入畫面，等對局的視窗畫好才收掉；這一局不管怎麼結束都要收。
  local hold=options.interactive_selection and client.interactive_select(launch,options,run.exe,run.extra,process,time) or nil
  local closing <close> = setmetatable({},{__close=function() if hold then pcall(hold.finish) end end})
  options.packaged_game=run.exe
  launch.packaged_game=function(value) return value end -- 原本只認 UE 打包出來的 OmGame.exe
  local plan=client.apply(launch.prepare(options,process),run.exe,run.extra,nil,hold)
  if hold then hold.check() end
  print(('已準備：%d 位玩家、機器人 %d 個，後端 %s：%s'):format(plan.human_count,plan.bot_count,plan.server_address,plan.output))
  lock.acquired=os.time() -- 時間上限從準備好開始算
  if wrap then wrap(plan,lock) end
  -- 用戶端怎麼結束的寫進這一局的 client-exits.json；自己結束而且代碼不是 0 就算失敗。
  local watched,finish=require('omfre_exit_codes').watch(process,time,plan.output)
  local clock=time
  if hold then watched,clock=hold.guard(watched,time) end
  local launched,launch_error=xpcall(launch.launch,debug.traceback,plan,nil,watched,clock,lock)
  local problem=finish()
  if hold and hold.cancelled then error('玩家在載入畫面關掉視窗，取消開局',0) end
  if problem then error(problem..(launched and '' or '\n'..tostring(launch_error)),0) end
  assert(launched,launch_error)
  return plan
end

function M.reserve(parent)
  path.mkdir_p(parent)
  for suffix=1,1000 do
    local folder=path.join(parent,os.time()..'-'..suffix)
    if require('lfs').mkdir(folder) then return path.join(folder,'session') end
  end
  error('無法建立執行目錄',0)
end

if arg and arg[0] and arg[0]:match('omfre_run_series%.lua$') then
  if arg[1]=='--help' then
    print('用法：tools/lua/lua.exe scripts/omfre_run_series.lua [--managed-rounds N --managed-final-round-seconds S] [omfre_run.lua 的參數]')
    print('  沒給 --managed-rounds 時一直打下去，直到有人不按「再玩一局」。')
    print('  --managed-rounds 2..20：打 N 局；最後一局只打 S 秒，不再提供下一局。')
    print('  自動驗收：加 --autopilot lane_v0 --round-time-box-seconds 秒數（每局上限）；剛好 2 局時會跑 check_managed_rematch。')
    print('  --interactive-selection：每一局都先選英雄再開打；在選角畫面關掉視窗就整個結束。')
    print('  每局各自登記並自動選埠，可以和別的 omfre 局同時跑。')
    return
  end
  local coordinator=require('moba_session_coordinator')
  local run=M.options(arg)
  local options=run.options
  assert(coordinator.supported(options),'連續多局只支援所有玩家都在這台電腦')
  process.supervise_workflow(source,arg)
  M.build(run)
  local root=options.output and path.absolute(options.output,b.root) or M.reserve(path.join(b.root,'target','omfre-series'))
  local round=0
  local plan=coordinator.run(run.args,options,root,function(args)
    round=round+1
    print('第 '..round..' 局')
    return M.round(run,args,'omfre_run_series 第 '..round..' 局')
  end)
  print('共 '..round..' 局，紀錄在 '..root)
  if options.autopilot and options.managed_rounds==2 then
    local check=require('check_managed_rematch')
    local rows=check.check(root)
    for _,row in ipairs(rows) do print(('%-5s %-4s %-32s %s'):format(row.ok and 'PASS' or 'FAIL',row.player,row.name,row.detail)) end
    print('連續兩局驗收：'..(rows.inconclusive and '無法判定（第一局沒打完）' or check.verdict(rows) and '通過' or '失敗'))
    os.exit(rows.inconclusive and 2 or check.verdict(rows) and 0 or 1,true)
  end
  local done=json.read(path.join(root,'completed.json'))
  if done.verdict~='completed' then print('有一局超過時間上限，沒有打完');os.exit(2,true) end
end
return M
