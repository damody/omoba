-- 用 omfre 前端跑一局：單人、同機雙人（同一個後端、每位玩家一個視窗），或加入別台主機。
-- 對應 omfue 的 run_moba_role_ue.lua；參數相同，差別只有沒有 UE 的部分與多了 --client-exe、--players。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,time=b.lib('path'),b.lib('process'),b.lib('time')
local launch=require('moba_role_launch')
local client=require('omfre_run_client')

if arg[1]=='--help' then
  print('  --practice fixed|moving|counter 放在第一項：本機練習固定、移動或還手目標。預設淺井長政，可加 --interactive-selection 選角。')
  print('用法：tools/lua/lua.exe scripts/omfre_run.lua [--players 1|2] [--client-exe 檔案] [--offscreen] [run_moba_role_ue.lua 的參數]')
  print('  --players 選預設陣容：1 為 moba_single_player.lua，2 為 moba_two_player.lua；和 --recipe 只能給一個。')
  print('  --client-exe 預設 omfre/target/release/om-client.exe；也可用環境變數 OMFRE_CLIENT_EXE、OMFRE_TARGET_DIR。')
  print('  --packaged-game 資料夾：用 omfre_release.lua 打出的發佈包當前端。')
  print('  --frame-cap N 幀率上限，預設 120；開視窗時還要加 --client-arg -om-present=immediate 才會超過螢幕更新率。')
  print('  --offscreen 不開視窗；--client-arg -om-… 原樣傳給 om-client，可重複。')
  print('  --interactive-selection 先在 om-client 裡選英雄再開打；加 --selection-smoke-hero 英雄 會自動點選。')
  print('  --seed 數字 指定這一局的亂數種子，也可以寫在配方的 match_seed；沒給時是固定的預設種子。')
  print('  --keep-logs 除錯時保留後端的 requests.log：不設大小上限，也不會被定期清掉（預設 3 天後刪，見 scripts/server_logs.lua）。')
  print('  --trace perfetto|insights 錄下這一場每個執行緒的執行狀態：另外編一份開了追蹤的執行檔，追蹤檔放在輸出資料夾旁邊的 session-trace。')
  print('  --prepare-only 只產生設定與 launch-plan.json；--no-build 不建置，直接用現有的執行檔。')
  print('  可以同時開多場；最多同時 4 場，滿了會排隊；沒給 --port 時每場自動選埠，埠寫在 launch-plan.json。現在有哪幾場：scripts/match_slots.lua。')
  print('  專用後端請用 run_moba_role_ue.lua --server-only；後端與每位玩家分開啟動請用 omfre_run_split.lua。')
  return
end

for _,value in ipairs(arg) do if value=='--trace' then local trace=require('omfre_trace');return trace.run(trace.take(arg)) end end

local args,exe,default_exe,target,extra=client.take_client_exe(arg)
local practice
if args[1]=='--practice' then
  table.remove(args,1)
  practice=assert(table.remove(args,1),'--practice 要給 fixed、moving 或 counter')
end
client.default_frame_cap(args)
local recipes={['1']='scripts/lua_data/moba_single_player.lua',['2']='scripts/lua_data/moba_two_player.lua'}
for i=1,#args do
  if args[i]=='--players' then
    local recipe=assert(recipes[args[i+1] or ''],'--players 只能是 1 或 2')
    for _,value in ipairs(args) do assert(value~='--recipe','--players 和 --recipe 只能給一個') end
    args[i],args[i+1]='--recipe',recipe
    break
  end
end
local options=launch.options(args)
assert(not options.server_only,'專用後端沒有畫面，請用 run_moba_role_ue.lua --server-only')
assert(not options.managed_rounds and not options.managed_session_bootstrap,'連續多局還沒有 omfre 版')
if not options.prepare_only then process.supervise_workflow(source,arg) end

if not options.output then
  local parent=path.mkdir_p(path.join(b.root,'target','omfre-runs'))
  for suffix=1,1000 do
    local reserved=path.join(parent,os.time()..'-'..suffix)
    if require('lfs').mkdir(reserved) then options.output=path.join(reserved,'session');break end
  end
  assert(options.output,'無法建立執行目錄')
end
local output=path.absolute(options.output,b.root)
assert(not path.exists(output),'輸出目錄已存在：'..output)
assert(not options.interactive_selection or not path.exists(output..'-selection'),'選角輸出目錄已存在：'..output..'-selection')
if practice then require('omfre_practice').prepare(practice,options,output) end

local function build()
  -- 後端與前端在同一次建置鎖裡編，兩邊的內容才會一致（E301）。
  local held <close> = require('build_lock').acquire(b.root,'omfre_run build phase')
  local slot <close> = require('build_slot').acquire(b.root,'omfre_run 建置')
  require('run_artifacts').sources_as_of=os.time()
  local function cargo(list,env) print(process.run('cargo',list,{cwd=b.root,env=env}).stdout) end
  require('moba_server_build').build(options,process)
  local runtime={'build','--manifest-path',path.join(b.root,'omoba-client-runtime','Cargo.toml'),'--features','compiled-content-only'}
  if options.profile=='release' then runtime[#runtime+1]='--release' end
  cargo(runtime)
  -- 指定了別的執行檔就用它，不替它建置。
  if default_exe then cargo(client.CARGO,{CARGO_TARGET_DIR=target}) end
end

local hold -- 選角定案後還留著的視窗
local ok,err=xpcall(function()
  if not options.no_build and not options.prepare_only then build() end
  assert(path.is_file(exe),'找不到 om-client 執行檔：'..exe..'（用 --client-exe 指定）')
  local slot <close> = not options.prepare_only and client.enter_match(options,output,'omfre_run',exe) or nil
  -- 先有場次才選角：滿了要排隊時，玩家不會選完才對著載入畫面等。
  if options.interactive_selection then hold=client.interactive_select(launch,options,exe,extra,process,time) end
  options.packaged_game=exe
  launch.packaged_game=function(value) return value end -- 原本只認 UE 打包出來的 OmGame.exe
  local prepared=launch.prepare(options,process)
  if practice then require('omfre_practice').enable(prepared,extra) end
  local plan=client.apply(prepared,exe,extra,nil,hold)
  if hold then hold.check() end
  print(('已準備 %s：本機 %d 人／全部 %d 人、機器人 %d 個，後端 %s：%s'):format(plan.mode,plan.local_human_count,
    plan.human_count,plan.bot_count,plan.server_address,plan.config))
  if options.prepare_only then return end
  assert(plan.human_count>0,'至少要有一位玩家')
  if not slot.joined then slot.acquired=os.time() end -- 時間上限從準備好開始算
  -- 用戶端怎麼結束的寫進 client-exits.json；自己結束而且代碼不是 0 就算失敗。
  local round=1
  repeat
    local watched,finish=require('omfre_exit_codes').watch(process,time,plan.output)
    local clock=time
    if hold and round==1 then watched,clock=hold.guard(watched,time) end
    local launched,launch_error=xpcall(launch.launch,debug.traceback,plan,nil,watched,clock,slot)
    local problem=finish()
    if problem then error(problem..(launched and '' or '\n'..tostring(launch_error)),0) end
    assert(launched,launch_error)
    round=round+1
  until not practice or not require('omfre_practice').restart(plan,output,round)
end,debug.traceback)
if hold then
  local stopped,why=pcall(hold.finish)
  if not stopped then ok,err=false,(ok and '' or tostring(err)..'\n')..tostring(why) end
end
if hold and hold.cancelled then
  print('玩家在載入畫面關掉視窗，取消開局；已開的程序都收掉了。')
  os.exit(2,true)
end
if not ok then
  path.append(path.join(output,'errors.md'),'\n# omfre 啟動失敗\n\n'..tostring(err)..'\n')
  error(err,0)
end
