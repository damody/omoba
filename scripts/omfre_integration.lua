-- 每 4 小時的整合包（omfre/docs/handoff/2026-12-25/INTEGRATION.md）：打電腦版與手機版到候選資料夾、自動驗收，通過後才換給使用者。
--
--   tools\lua\lua.exe scripts\omfre_integration.lua build --version 0.1.9 --integration 1 --version-code 10 --behavior 14 [選項]
--   tools\lua\lua.exe scripts\omfre_integration.lua relocate --version 0.1.9 --integration 1 --apply  僅重定位已有收據，保留原檔
--   tools\lua\lua.exe scripts\omfre_integration.lua status --version 0.1.9 --integration 1
--   tools\lua\lua.exe scripts\omfre_integration.lua promote --version 0.1.9 --integration 1 --accepted
--   tools\lua\lua.exe scripts\omfre_integration.lua rollback --version 0.1.9 --integration 1
--   tools\lua\lua.exe scripts\omfre_integration.lua clean [--apply]
--
-- build 把沒有先後關係的工作同時跑：編電腦版時一起查手機版編不編得過；電腦版一好，手機版和三場驗收同時開始。
--   --packages DIR     資產套件的資料夾（omfre-windows.omp、omfre-android.omp 與報告）；預設用現用版
--   --at-omfre H、--at-omoba H、--at-omb H、--at-erps H、--at-omfue H   凍結的提交。編完逐檔比對來源副本，有一個檔不同就停；
--                      沒給的用開始那一刻的 HEAD。別條線改到一半的東西就不會混進來
--   --need-omfre H、--need-client H、--need-omoba H、--need-omb H   一定要含的提交，可重複；少了就停
--   --emulator         另外出一個帶本機配對伺服器的模擬器版（要 omfre/target/w5/match-launch.txt）
--   --no-matches       只打包，不跑驗收
--   --redo 名稱        重跑某一項（和靠它的項目）；沒給時接著上次沒做完的繼續
-- 結果寫在候選資料夾 omfre/target/candidates/<版本>/state.json，每一項的輸出在 logs/；
-- 編進去的來源（各倉庫的提交、沒提交的檔案雜湊、外觀設定檔）留在 sources.json 與 DefaultGame.ini。
--
-- 建置用自己的目錄（target/w5/rel），不動共用建置。候選包不在 release-pkg，試玩入口不會挑到。
-- promote 要全部項目通過，而且人看過畫面（--accepted）才做：整包移進 release-pkg、登記進 passed.json、換上 APK；
-- 原本的 APK 改名留著，不刪任何檔。rollback 退回上一版：APK 換回去、從名單拿掉，整包移回候選資料夾。只能退最新的一版。
--
-- clean 列出可以清掉的舊整合包：換上過的整合包只留最近三包（正式版一包都不刪），連同那一包的 APK 和候選資料夾。
-- 加 --apply 才真的刪；有局正在用就停。
--
-- 開視窗的那一場要在看不見的桌面上跑，才不會占用使用者的螢幕：環境變數 OMFRE_HIDDEN_DESKTOP 給一個「程式 紀錄檔 指令...」形式的執行器。
-- 沒給時改成不開視窗，並在結果註明；那樣量不到等視窗與顯示的停格。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local lfs=require('lfs')
local path,process,json,time,platform,hash=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('time'),b.lib('platform'),b.lib('hash')
local version=require('omfre_version')
local M={LONGEST_STALL_MS=500,NOBU_SECONDS=690,KEEP=3}

-- 來源副本裡，這些要和凍結的提交完全相同。主 repo 只列會編進遊戲的；specs、log4rs 是子模組，提交記在主 repo。
-- omfue 只列用戶端編譯會讀的設定；特效與模型在素材套件裡，打包時另外從提交取。
M.FROZEN={omfre={'.'},['client']={'.'},omb={'.'},erps={'.'},omfue={'Config/DefaultGame.ini',':(glob)Content/Omoba/UI/*.json'},omoba={'omoba-core','omoba-content-model','omoba-template-ids','omoba-sim','omoba-client-runtime','om-trace','proto',
  'rust-toolchain.toml','scripts/base_content','scripts/heroes','scripts/items','scripts/ability_kit','scripts/script-abi','scripts/lua_data'}}

local ROOT=(b.root:gsub('\\','/'))
local BUILD=ROOT..'/target/w5/rel'
local SNAPSHOT=BUILD..'/split-src'
local W5=ROOT..'/omfre/target/w5'

function M.options(args)
  local options={need={omfre={},client={},omoba={},omb={}},at={},redo={}}
  options.command=args[1]
  local values={['--version']='version',['--integration']='integration',['--version-code']='code',['--behavior']='behavior',['--packages']='packages'}
  local flags={['--emulator']='emulator',['--no-matches']='no_matches',['--accepted']='accepted',['--apply']='apply'}
  local i=2
  while i<=#args do
    local name=args[i]
    if flags[name] then options[flags[name]]=true
    else
      local value=assert(args[i+1],name..' 缺少值');i=i+1
      if values[name] then options[values[name]]=value
      elseif name:match('^%-%-need%-') and options.need[name:sub(8)] then table.insert(options.need[name:sub(8)],value)
      elseif name:match('^%-%-at%-') and M.FROZEN[name:sub(6)] then options.at[name:sub(6)]=value
      elseif name=='--redo' then options.redo[value]=true
      else error('不認得的參數：'..name,0) end
    end
    i=i+1
  end
  if options.command=='clean' then return options end
  options.name=version.name(options.version,options.integration)
  options.slug=version.slug(options.version,options.integration)
  return options
end

-- 依先後關係排：needs 等別項通過，它失敗就不跑；after 只等別項跑完，不管過不過。start(job) 回傳查詢函式，做完回傳 true／false 與說明。
function M.schedule(jobs,done,start,wait,say)
  local running,blocked={},{}
  while true do
    local waiting,active=0,0
    for _,job in ipairs(jobs) do
      if done[job.name]==nil and not running[job.name] and not blocked[job.name] then
        local ready=true
        for _,need in ipairs(job.needs or {}) do
          if done[need]==false or blocked[need] then blocked[job.name]=true;say(job.name..'：不跑，因為 '..need..' 沒過');ready=false;break end
          if done[need]==nil then ready=false end
        end
        for _,other in ipairs(job.after or {}) do if done[other]==nil and not blocked[other] then ready=false end end
        if ready then say(job.name..'：開始');running[job.name]=start(job) elseif not blocked[job.name] then waiting=waiting+1 end
      end
      if running[job.name] then
        local finished,ok,why=running[job.name]()
        if finished then
          running[job.name]=nil;done[job.name]=ok
          say(job.name..(ok and '：通過' or '：沒過')..(why and '（'..why..'）' or ''))
        else active=active+1 end
      end
    end
    if active==0 and waiting==0 then break end
    if active>0 then wait() end
  end
  for _,job in ipairs(jobs) do if not done[job.name] then return false end end
  return true
end

-- 紀錄行開頭的時刻，換成秒。
local function moment(line)
  local year,month,day,hour,minute,second=line:match('^%[(%d+)%.(%d+)%.(%d+)%-(%d+)%.(%d+)%.(%d+)')
  return year and os.time{year=year,month=month,day=day,hour=hour,min=minute,sec=second}
end
-- 當掉、顯示卡中斷，或兩端的腳本模組不是同一套。
function M.fault(line)
  local lower=line:lower()
  if lower:find('panicked at',1,true) or lower:find('panick',1,true) then return '當掉' end
  if lower:find('device lost',1,true) or lower:find('device_lost',1,true) then return '顯示卡中斷' end
  if line:find('模組名單不符',1,true) then return '模組名單不符' end
end
-- 一場驗收的紀錄夠不夠好。lines 是用戶端紀錄的逐行讀取函式；least 是進場之後至少要玩幾秒。
function M.judge(lines,least)
  local longest,samples,spikes,entered,last,fault=0,0,0,nil,nil,nil
  for line in lines do
    local at=moment(line)
    last=at or last
    if line:find('OM_LOADING_SCREEN dismissed',1,true) then entered=entered or at end
    fault=fault or M.fault(line)
    if line:find('OM_PERF_HIST',1,true) and line:find('game_frame_interval',1,true) then
      longest=math.max(longest,(tonumber(line:match('"max":(%d+)')) or 0)/1e6)
      samples=math.max(samples,tonumber(line:match('"samples":(%d+)')) or 0)
    elseif line:find('OM_PERF_SPIKE',1,true) then
      if (tonumber(line:match('"frame_ms":([%d.]+)')) or 0)>50 then spikes=spikes+1 end
    end
  end
  local played=entered and last-entered or 0
  local why
  if fault then why=fault elseif not entered then why='沒有進場（載入畫面沒關）' elseif samples==0 then why='沒有畫面紀錄'
  elseif played<(least or 0) then why=('只玩了 %d 秒，要 %d 秒'):format(played,least)
  elseif longest>M.LONGEST_STALL_MS then why=('停住 %.0f 毫秒'):format(longest) end
  return why==nil,{longest_ms=longest,frames=samples,over_50ms=spikes,played_s=played,why=why}
end
-- 程序不是啟動腳本收掉、而是自己用錯誤碼結束的，就是當掉。
function M.exits(record)
  for _,row in ipairs(record.processes) do
    if not row.stopped_by_launcher and row.exit_code~=0 then return row.label..' 自己結束了，結束碼 '..tostring(row.exit_text or row.exit_code) end
  end
end
-- 後端與連線程式的紀錄裡，兩邊不同步與血量修正的次數。
function M.sync(lines)
  local desync,vitals=0,0
  for line in lines do
    local lower=line:lower()
    if lower:find('mismatch',1,true) or lower:find('resync',1,true) or lower:find('diverg',1,true) or lower:find('desync',1,true) then desync=desync+1 end
    if line:find('vitals corrected',1,true) then vitals=vitals+1 end
  end
  return desync,vitals
end

local function step(state,name,program,args,env)
  local request=state.folder..'/logs/'..name..'.request.json'
  local result=state.folder..'/logs/'..name..'.result.json'
  os.remove(result)
  json.write(request,{program=program,args=args,env=env or {},log=state.folder..'/logs/'..name..'.log',result=result},true)
  -- 另一個 Lua 執行並記下結束碼；這裡只看結果檔，才能同時等好幾項。
  local pid=process.spawn(platform.lua_executable,{ROOT..'/scripts/omfre_integration.lua','--step',request},
    {cwd=b.root,stdout=state.folder..'/logs/'..name..'.out',stderr=state.folder..'/logs/'..name..'.err'})
  return function()
    if not path.is_file(result) then
      if not process.inspect(pid) and not path.is_file(result) then return true,-1 end
      return false
    end
    local ok,value=pcall(json.read,result)
    if not ok then return false end
    return true,value.exit_code
  end
end
local function run_step(request)
  local value=json.read(request)
  local out=process.run(value.program,value.args,{cwd=b.root,env=value.env,check=false})
  path.write(value.log,(out.stdout or '')..(out.stderr or ''),true,true)
  json.write(value.result..'.new',{exit_code=out.exit_code},true)
  os.remove(value.result);assert(os.rename(value.result..'.new',value.result))
end

local function lua(state,name,script,args,env,check,runner)
  local program,all=platform.lua_executable,{ROOT..'/scripts/'..script,table.unpack(args)}
  if runner then
    local words={};for word in runner:gmatch('%S+') do words[#words+1]=word end
    for _,value in ipairs{state.folder..'/logs/'..name..'.play.log',program,table.unpack(all)} do words[#words+1]=value end
    program,all=table.remove(words,1),words
  end
  local poll=step(state,name,program,all,env)
  return function()
    local finished,code=poll()
    if not finished then return false end
    if check then return true,check(code) end
    return true,code==0,code~=0 and 'exit '..code or nil
  end
end

local function contains(repository,commit,head)
  return process.run('git',{'-C',repository,'merge-base','--is-ancestor',commit,head},{check=false}).exit_code==0
end
-- 這一場資料夾裡每一份紀錄（用戶端、連線程式、後端，含錯誤輸出）有沒有當掉。
local function faults(folder)
  for name in lfs.dir(folder) do
    if name~='.' and name~='..' then
      local full=folder..'/'..name
      if lfs.attributes(full,'mode')=='directory' then
        if name~='artifacts' then local why=faults(full);if why then return why end end
      elseif name:match('%.log$') then
        for line in io.lines(full) do local why=M.fault(line);if why then return name..'：'..why end end
      end
    end
  end
end
M.faults=faults
local function each_line(file) return path.is_file(file) and io.lines(file) or function() end end

-- 模擬器跑的是轉譯過的 arm64，jni 要用改過的版本；只改快照，做完還原。
local function patched_snapshot(work)
  local app=SNAPSHOT..'/client/android/app'
  local saved={}
  for _,name in ipairs{'Cargo.toml','Cargo.lock'} do saved[name]=path.read(app..'/'..name,true) end
  local ok,why=pcall(function()
    path.write(app..'/Cargo.toml',saved['Cargo.toml']..('\n[patch.crates-io]\njni = { path = "%s/pj/jni" }\njni-sys = { path = "%s/pj/sys" }\n'):format(W5,W5),true,true)
    process.run('cargo',{'metadata','--offline','--format-version','1','--manifest-path',app..'/Cargo.toml'},{check=false})
    work()
  end)
  for name,text in pairs(saved) do path.write(app..'/'..name,text,true,true) end
  if not ok then error(why,0) end
end

function M.jobs(options,state)
  local folder,packages=state.folder,options.packages
  local env={CARGO_INCREMENTAL='0',OM_RUST_RUN_BINARIES=BUILD,OMFRE_TARGET_DIR=BUILD..'/omfre',CARGO_PROFILE_RELEASE_DEBUG='line-tables-only'}
  local play={OM_RUST_RUN_BINARIES=BUILD,OMFRE_TARGET_DIR=BUILD..'/omfre',OM_HUD_NEW='1',RUST_LOG='warn'}
  local label={'--version',options.version}
  if options.integration then label[3],label[4]='--integration',options.integration end
  local function with(...) local out={...};for _,value in ipairs(label) do out[#out+1]=value end return out end
  local apk={'--source',SNAPSHOT,'--version-code',tostring(options.code),'--package',packages..'/omfre-android.omp','--replays',W5..'/offline-src'}
  local function apk_args(...) local out=with('game',table.unpack(apk));for _,value in ipairs{...} do out[#out+1]=value end return out end

  local function match(name,script,args,extra,done)
    return function()
      local where=folder..'/matches/'..name
      if path.exists(where) then local n=1;while path.exists(where..'.'..n) do n=n+1 end;assert(os.rename(where,where..'.'..n)) end -- 重跑時上一次的留著
      path.mkdir_p(folder..'/matches')
      local merged={};for key,value in pairs(play) do merged[key]=value end;for key,value in pairs(extra or {}) do merged[key]=value end
      local all={'--packaged-game',state.package,'--autopilot','lane_v0','--output',where}
      for _,value in ipairs(args) do all[#all+1]=value end
      return lua(state,name,script,all,merged,function(code)
        local notes,ok={},true
        for _,row in ipairs(done.clients) do
          local good,facts=M.judge(each_line(where..'/'..row),done.least)
          notes[row]=facts;ok=ok and good
        end
        local desync,vitals=0,0
        for _,row in ipairs(done.sync) do local d,v=M.sync(each_line(where..'/'..row));desync=desync+d;vitals=vitals+v end
        notes.desync,notes.vitals,notes.exit_code=desync,vitals,code
        local why
        for _,row in ipairs(done.clients) do why=why or notes[row].why end
        if desync>0 then ok=false;why='不同步 '..desync..' 次' end
        local broken=faults(where)
        if broken then ok=false;why=broken end
        local exits=where..'/client-exits.json'
        local alone
        if path.is_file(exits) then alone=M.exits(json.read(exits)) elseif not done.no_exits then alone='沒有留下程序怎麼結束的紀錄'
        elseif not path.read(state.folder..'/logs/'..name..'.log'):find('用戶端結束：兩邊都還在跑時由腳本一起收掉',1,true) then alone='有用戶端中途自己結束，看 logs/'..name..'.log' end
        if alone then ok=false;why=why or alone end
        if done.result and not path.is_file(where..'/native-result-observation.json') then ok=false;why=why or '沒有打到結算' end
        -- 正常只有兩種結束：腳本回 0，或信長圖打滿時間還沒分出勝負（啟動腳本會當成逾時回 1，並寫明原因）。
        local timed=done.timed and code==1 and path.is_file(where..'/errors.md') and path.read(where..'/errors.md'):find('bounded match result observation timed out',1,true)
        if code~=0 and not timed then ok=false;why=why or '結束碼 '..code end
        notes.windowed=done.windowed
        state.results[name]=notes
        local longest=0;for _,row in ipairs(done.clients) do longest=math.max(longest,notes[row].longest_ms) end
        return ok,why or ('最長一格 %.0f 毫秒，血量修正 %d 次%s'):format(longest,vitals,done.windowed==false and '，沒開視窗' or '')
      end,done.windowed and os.getenv('OMFRE_HIDDEN_DESKTOP') or nil)
    end
  end

  local jobs={
    -- omfre 是通用引擎，不能相依某一款遊戲（omfre/docs/engine-layers.md）。
    {name='independence',start=function()
      local poll=step(state,'independence',platform.lua_executable,{ROOT..'/omfre/tools/check_independence.lua'})
      return function() local finished,code=poll();if not finished then return false end return true,code==0,code~=0 and '看 logs/independence.log' or nil end
    end},
    {name='mobile-check',start=function()
      -- 也用凍結的那個提交，不用當下的 HEAD。
      -- 鏡像會寫入副本的 omfue；那裡是連結的話會蓋掉正式目錄沒提交的檔（2026-12-26 發生過）。
      assert(lfs.symlinkattributes(ROOT..'/target/w5/tree/omfue','mode')~='link','target/w5/tree/omfue 是連結，先拆掉')
      local getenv=os.getenv
      os.getenv=function(name) return name=='OMFRE_COMMIT' and state.frozen.omfre or name=='OMOBA_CLIENT_COMMIT' and state.frozen['client'] or name=='OMFUE_COMMIT' and state.frozen.omfue or getenv(name) end
      local ok,why=pcall(require('omfre_run_client').mirror_source,ROOT..'/target/w5/tree',process)
      os.getenv=getenv;assert(ok,why)
      return lua(state,'mobile-check','omfre_apk.lua',{'game','--check-code','--source',ROOT..'/target/w5/tree'},{CARGO_TARGET_DIR=W5,CARGO_INCREMENTAL='0',CARGO_PROFILE_DEV_DEBUG='0'})
    end},
    {name='desktop',start=function()
      local with_commit={OMFRE_COMMIT=state.frozen.omfre,OMOBA_CLIENT_COMMIT=state.frozen['client'],OMFUE_COMMIT=state.frozen.omfue}
      for key,value in pairs(env) do with_commit[key]=value end
      assert(not path.exists(folder..'/package'),'候選包已經存在，先改名：'..folder..'/package')
      return lua(state,'desktop','omfre_release.lua',with('--package',packages..'/omfre-windows.omp','--output',folder..'/package'),with_commit,function(code)
        if code~=0 then return false,'exit '..code..'，看 logs/desktop.log' end
        local report=json.read(folder..'/package/package-report.json')
        state.package,state.game_version,state.omfre=folder..'/package',report.game_version,report.omfre_head
        if report.game_version:match('^%d+')~=tostring(options.behavior) then return false,'行為版本是 '..report.game_version end
        for _,row in ipairs{{'omfre',ROOT..'/omfre',report.omfre_head},{'client',ROOT..'/client',report.client_head},{'omoba',ROOT,'HEAD'},{'omb',ROOT..'/omb','HEAD'}} do
          for _,commit in ipairs(options.need[row[1]]) do if not contains(row[2],commit,row[3]) then return false,row[1]..' 缺 '..commit end end
        end
        for name,commit in pairs(state.frozen) do
          local main=name=='omoba'
          local different=M.differences(main and ROOT or ROOT..'/'..name,commit,main and SNAPSHOT or SNAPSHOT..'/'..name,M.FROZEN[name],folder..'/logs/check.index')
          state.source_check=state.source_check or {};state.source_check[name]={commit=commit,different=different}
          if #different>0 then return false,('%s 有 %d 個檔和凍結的 %s 不同：%s'):format(name,#different,commit:sub(1,8),table.concat(different,'、',1,math.min(5,#different))) end
        end
        return true,report.game_version..'，omfre '..tostring(report.omfre_head):sub(1,8)
      end)
    end},
    {name='host',needs={'desktop'},start=function()
      local file=folder..'/logs/host-build.json'
      json.write(file,{package=state.package,version=state.game_version,omoba=state.frozen.omoba,omb=state.frozen.omb},true)
      local poll=step(state,'host',platform.lua_executable,{ROOT..'/scripts/omfre_integration.lua','--host-build',file},env)
      return function() local finished,code=poll();if not finished then return false end return true,code==0,code~=0 and 'exit '..code or nil end
    end},
    {name='apk',needs={'mobile-check','desktop'},start=function()
      return lua(state,'apk','omfre_apk.lua',apk_args('--launch',W5..'/play-launch.txt','--out',folder..'/omfre.apk'),{CARGO_TARGET_DIR=BUILD..'/omfre',CARGO_INCREMENTAL='0'})
    end},
    {name='apk-check',needs={'apk'},start=function()
      return lua(state,'apk-check','omfre_apk.lua',{'game','--package',packages..'/omfre-android.omp','--check',folder..'/omfre.apk'},nil,function(code)
        if code~=0 then return false,'exit '..code end
        state.apk_sha256=hash.sha256(folder..'/omfre.apk'):lower()
        return true,state.apk_sha256:sub(1,12)
      end)
    end},
  }
  if options.emulator then
    jobs[#jobs+1]={name='emulator',needs={'apk'},start=function()
      return lua(state,'emulator','omfre_integration.lua',{'--emulator-build',folder..'/logs/emulator.args.json'},{CARGO_TARGET_DIR=BUILD..'/emu',CARGO_INCREMENTAL='0'})
    end,before=function()
      json.write(folder..'/logs/emulator.args.json',apk_args('--launch',W5..'/match-launch.txt','--match-root',ROOT..'/.run-local/erps-lan/root.pem','--out',folder..'/emulator.apk'),true)
    end}
  end
  if not options.no_matches then
    local runner=os.getenv('OMFRE_HIDDEN_DESKTOP')
    local recipes=ROOT..'/scripts/omfre_integration/'
    local single={clients={'ue-p1.log'},sync={'server.stdout.log','runtime-p1.stderr.log'},windowed=runner~=nil,least=600,timed=true}
    jobs[#jobs+1]={name='nobu',needs={'desktop'},start=match('nobu','omfre_run.lua',{'--recipe',recipes..'nobu.lua','--no-build','--finish-timeout-seconds',tostring(M.NOBU_SECONDS)},runner and {OM_OWN_DESKTOP='1'},single)}
    -- 離屏的兩場也會用顯示卡，等視窗局量完順暢度再開。
    -- 打到結算的一場。信長圖全程約 40 分鐘；縮短用的配方做好後改 nobu_finish.lua 就好。
    jobs[#jobs+1]={name='nobu-finish',needs={'desktop'},after={'nobu'},start=match('nobu-finish','omfre_run.lua',{'--recipe',recipes..'nobu_finish.lua','--no-build','--offscreen','--autopilot-shot-interval','60','--finish-timeout-seconds','3600'},nil,
      {clients={'ue-p1.log'},sync=single.sync,result=true,windowed=false})}
    -- omfre_run_split 不寫 client-exits.json，但會印出用戶端是怎麼結束的。
    jobs[#jobs+1]={name='two-players',needs={'desktop'},after={'nobu'},start=match('two-players','omfre_run_split.lua',{'--prebuilt','--offscreen','--autopilot-shot-interval','60','--max-seconds','780'},nil,
      {clients={'p1/ue-p1.log','p6/ue-p6.log'},sync={'server/server.stdout.log','p1/runtime-p1.stderr.log','p6/runtime-p6.stderr.log'},windowed=false,least=540,no_exits=true})}
  end
  return jobs
end

local function folder_of(options) return ROOT..'/omfre/target/candidates/'..options.slug end
local function load_state(options)
  local file=folder_of(options)..'/state.json'
  local folder=folder_of(options)
  local state,original
  if platform.is_windows and folder:find('[\128-\255]') then
    assert(utf8.len(folder),'候選目錄不是 UTF-8')
    assert(options.command=='status' or options.command=='relocate','中文路徑只支援查詢與重定位收據')
    local host=b.lib('host')
    assert(host.call('wait_file',{path=file,timeout_ms=0}).found,'找不到搬移後的 state.json')
    -- 由 lua-host 設定 Unicode 工作目錄，固定 Lua 只開啟 ASCII 檔名。
    local read="local f=assert(io.open('state.json','rb'));io.write((assert(f:read('a')):gsub('.',function(c)return ('%02x'):format(c:byte())end)));f:close()"
    local result=process.run(platform.lua_executable,{'-E','-e',read},{cwd=folder})
    assert(utf8.len(result.stdout),'收據不是 UTF-8')
    original=result.stdout:gsub('..',function(h)return string.char(tonumber(h,16))end)
    assert(utf8.len(original),'收據不是 UTF-8')
    state=json.decode(original)
  elseif not path.is_file(file) then
    return {folder=folder,name=options.name,done={},results={},times={}}
  else original=path.read(file,true);state=json.decode(original) end
  assert(state.name==options.name,'候選版本不符')
  local suffix='/candidates/'..options.slug
  local old=state.folder:gsub('\\','/')
  assert(old:sub(-#suffix)==suffix,'候選目錄版本不符')
  local base=old:sub(1,-#suffix-1)
  assert(base:sub(-13)=='/omfre/target' and path.is_absolute(base),'原始根目錄非完整專案路徑')
  local root=ROOT..'/omfre/target'
  if state.package then
    local tail=state.promoted and '/release-pkg/'..options.slug or suffix..'/package'
    assert(state.package:gsub('\\','/')==base..tail,'套件和候選目錄來源不同')
    state.package=root..tail
  end
  if state.previous_apk then
    local prev=state.previous_apk:gsub('\\','/')
    local prefix=base..'/packages/'
    assert(prev:sub(1,#prefix)==prefix and prev:sub(#prefix+1):match('^omfre%-%d+%.%d+%.%d+%-?i?%d*%.apk$'),'回退 APK 來源不同')
    state.previous_apk=root..prev:sub(#base+1)
  end
  state.folder=folder
  return state,original
end

-- 只重定位收據。由固定 Lua 在候選目錄操作 ASCII 檔名，不搬動套件。
local function relocate(options)
  local state,original=load_state(options)
  assert(original and utf8.len(original),'找不到有效收據')
  local next_bytes=json.encode(state)..'\n'
  if not options.apply or json.encode(json.decode(original))==json.encode(state) then return state,false end
  local env={}
  local function encode(key,data)
    env[key]=(data:gsub('.',function(c)return ('%02x'):format(c:byte())end))
    assert(#env[key]<32000,'收據太大，保留原檔')
  end
  encode('OM_PRIOR',original);encode('OM_NEXT',next_bytes)
  local worker=[=[
    local function bytes(key)
      return (assert(os.getenv(key)):gsub('..',function(h)return string.char(tonumber(h,16))end))
    end
    local file,tmp,backup='state.json','state.relocating','state.before-relocate.json'
    local function read(f)
      local h,err,code=io.open(f,'rb')
      if not h then assert(code==2,err);return end
      local raw=assert(h:read('a'));assert(h:close());return raw
    end
    local before,after=bytes('OM_PRIOR'),bytes('OM_NEXT')
    assert(read(file)==before and not read(tmp),'state changed or staging in progress')
    local i=0
    while read(backup) do i=i+1;backup='state.before-relocate.'..i..'.json' end
    local out=assert(io.open(tmp,'wb'));assert(out:write(after));assert(out:close())
    assert(read(tmp)==after and read(file)==before,'receipt changed')
    assert(os.rename(file,backup))
    local ok,err=os.rename(tmp,file)
    if not ok then assert(os.rename(backup,file));error(err) end
    assert(read(file)==after and read(backup)==before,'write verification failed')
  ]=]
  process.run(platform.lua_executable,{'-E','-e',worker},{cwd=state.folder,env=env})
  return state,true
end
local function save_state(state) json.write(state.folder..'/state.json',state,true) end

-- 顯示卡驅動錯誤（nvlddmkm）在這段時間內的次數。
local function driver_errors(milliseconds)
  local query=("*[System[Provider[@Name='nvlddmkm'] and TimeCreated[timediff(@SystemTime) <= %d]]]"):format(milliseconds)
  local out=process.run('wevtutil',{'qe','System','/q:'..query,'/f:xml','/c:200'},{check=false})
  assert(out.exit_code==0,'查不到系統事件：'..(out.stderr or ''))
  return select(2,out.stdout:gsub('<Event ',''))
end
M.driver_errors=driver_errors

function M.build(options)
  assert(options.code and options.behavior,'build 要給 --version-code 與 --behavior')
  local state=load_state(options)
  path.mkdir_p(state.folder..'/logs')
  if not options.packages then
    local current=require('omfre_packages')
    options.packages=state.folder..'/assets';path.mkdir_p(options.packages)
    for _,name in ipairs{'windows','android'} do
      local version_=assert(current.current(b.root,name),'沒有現用的 '..name..' 套件')
      for _,extension in ipairs{'.omp','.report.json'} do
        local to=options.packages..'/omfre-'..name..extension
        if not path.exists(to) then assert(lfs.link(path.absolute(version_.file:gsub('%.omp$',extension)),path.absolute(to))) end
      end
    end
  end
  options.packages=path.absolute(options.packages):gsub('\\','/')
  if not state.done.desktop then
    state.frozen,state.source_check=M.frozen_commits(ROOT,options.at),nil
    json.write(state.folder..'/sources.json',M.sources(ROOT,{'omoba','omb','omfre','client','omfue','erps'}),true)
    path.write(state.folder..'/DefaultGame.ini',process.run('git',{'-C',ROOT..'/omfue','show',state.frozen.omfue..':Config/DefaultGame.ini'}).stdout,true,true)
  end
  local jobs=M.jobs(options,state)
  -- 重跑某項時，靠它的也要重跑。
  local again=options.redo
  for _,job in ipairs(jobs) do for _,need in ipairs(job.needs or {}) do if again[need] then again[job.name]=true end end end
  for _,job in ipairs(jobs) do if again[job.name] or state.done[job.name]==false then state.done[job.name]=nil end end
  local began=time.monotonic_ms()
  local function say(text)
    print(('[整合 %s] %s %s'):format(options.name,os.date('%H:%M:%S'),text));io.stdout:flush()
    path.append(state.folder..'/logs/timeline.txt',os.date('%H:%M:%S')..' '..text..'\n')
  end
  local ok=M.schedule(jobs,state.done,function(job)
    if job.before then job.before() end
    local at=time.monotonic_ms()
    local good,poll=pcall(job.start)
    if not good then local why=tostring(poll);return function() return true,false,why end end
    return function()
      local finished,passed,why=poll()
      if finished then state.times[job.name]=(time.monotonic_ms()-at)//1000;state.done[job.name]=passed;save_state(state) end
      return finished,passed,why
    end
  end,function() time.sleep_ms(1000) end,say)
  state.driver_errors=(state.driver_errors or 0)+driver_errors(time.monotonic_ms()-began)
  if state.driver_errors>0 then ok=false end
  if ok then state.fingerprint=M.fingerprint(state.package) end
  state.passed=ok;save_state(state)
  say(('%s，花了 %d 分鐘，顯示卡驅動錯誤 %d'):format(ok and '全部通過' or '有項目沒過',(time.monotonic_ms()-began)//60000,state.driver_errors))
  return ok
end

-- 工作目錄裡沒提交的改動也會編進去（omfue 的外觀設定與特效、主 repo 的腳本），所以留底：各倉庫的提交、沒提交的檔案與雜湊。
function M.sources(root,repositories,sha256)
  local out={}
  for _,name in ipairs(repositories) do
    local folder=name=='omoba' and root or root..'/'..name
    local function git(...) return process.run('git',{'-C',folder,...}).stdout end
    local row={head=git('rev-parse','HEAD'):match('%x+'),uncommitted={}}
    for file in git('-c','core.quotepath=off','diff','--name-only','--ignore-submodules=all','HEAD'):gmatch('[^\r\n]+') do
      row.uncommitted[#row.uncommitted+1]={file=file,sha256=path.is_file(folder..'/'..file) and (sha256 or hash.sha256)(folder..'/'..file):lower() or 'deleted'}
    end
    out[name]=row
  end
  return out
end

-- 用另一份 git index 讀出那個提交，再和來源副本逐檔比內容；傳回不同、缺少或提交裡沒有的檔。
function M.differences(repository,commit,tree,paths,index)
  local env={GIT_INDEX_FILE=index}
  local function git(...) return process.run('git',{'-c','core.quotepath=off','-C',repository,'--work-tree='..tree,...},{env=env}).stdout end
  os.remove(index)
  git('read-tree',commit)
  -- 那個提交已經沒有的資料夾（例如搬進 omfre 的 om-trace）不比：副本裡會留著上一輪的舊檔，但沒有人編它。
  local there={}
  for _,name in ipairs(paths) do if git('ls-files','--',name)~='' then there[#there+1]=name end end
  if #there==0 then return {'提交裡找不到要比的檔'} end
  paths=there
  local out={}
  local function add(text) for file in text:gmatch('[^\r\n]+') do out[#out+1]=file end end
  add(git('diff','--name-only','--ignore-submodules=all',commit,'--',table.unpack(paths)))
  for file in git('ls-files','--others','--exclude-standard','--',table.unpack(paths)):gmatch('[^\r\n]+') do
    if file:match('%.rs$') or file:match('%.toml$') or file:match('%.proto$') or file:match('%.lua$') or file:match('%.hlsl$') or file:match('%.wgsl$') then out[#out+1]=file end
  end
  os.remove(index)
  return out
end
function M.frozen_commits(root,at)
  local out={}
  for name in pairs(M.FROZEN) do
    local folder=name=='omoba' and root or root..'/'..name
    out[name]=process.run('git',{'-C',folder,'rev-parse','--verify',(at[name] or 'HEAD')..'^{commit}'}).stdout:match('%x+')
  end
  return out
end

local function copy(from,to)
  assert(not path.exists(to),'檔案已經存在：'..to)
  local input,output=assert(io.open(from,'rb')),assert(io.open(to,'wb'))
  while true do local chunk=input:read(8*1024*1024);if not chunk then break end;assert(output:write(chunk)) end
  input:close();assert(output:close())
end

local function passed(root)
  local file=root..'/release-pkg/passed.json'
  return file,json.read(file)
end
local function write_passed(file,list) json.write(file..'.new',list,true);os.remove(file);assert(os.rename(file..'.new',file)) end

-- 換給使用者。root 只有測試會換。
-- 整包每個檔的雜湊。驗收通過時記下，換上前再比一次：中間有人動過就不是驗過的那一份。
function M.fingerprint(folder)
  local out={}
  local function walk(under)
    for name in lfs.dir(folder..'/'..under) do
      if name~='.' and name~='..' then
        local file=under..name
        if lfs.attributes(folder..'/'..file,'mode')=='directory' then walk(file..'/') else out[file]=hash.sha256(folder..'/'..file):lower() end
      end
    end
  end
  walk('')
  return out
end
function M.changed(before,after)
  local out={}
  for file,sum in pairs(before) do if after[file]~=sum then out[#out+1]=file end end
  for file in pairs(after) do if not before[file] then out[#out+1]=file end end
  table.sort(out)
  return out
end

function M.promote(options,state,root)
  root=root or ROOT..'/omfre/target'
  assert(options.accepted,'要有人看過畫面、確定可以給使用者，才加 --accepted')
  assert(state.passed,'自動驗收還沒全部通過')
  local changed=M.changed(assert(state.fingerprint,'沒有驗收時的雜湊'),M.fingerprint(state.package))
  assert(#changed==0,('驗收之後有 %d 個檔被動過，不是驗過的那一份：%s'):format(#changed,table.concat(changed,'、',1,math.min(5,#changed))))
  local list_file,list=passed(root) -- 名單由試玩入口維護；沒有就先停，不能只剩這一包、沒得退回
  for _,row in ipairs(list.versions) do assert(row.name~=options.name,options.name..' 已經在名單裡') end
  local target=root..'/release-pkg/'..options.slug
  assert(not path.exists(target),'release-pkg 已經有 '..options.slug)
  local previous=assert(list.versions[#list.versions],'名單是空的').name
  local apk=root..'/packages/omfre.apk'
  local kept=root..'/packages/omfre-'..previous:gsub('整合','i')..'.apk'
  local fresh=root..'/packages/omfre.apk.new'
  os.remove(fresh);copy(state.folder..'/omfre.apk',fresh)
  assert(hash.sha256(fresh):lower()==state.apk_sha256,'複製後的 APK 雜湊不同')
  assert(os.rename(state.package,target))
  if path.is_file(apk) then
    if path.exists(kept) then assert(hash.sha256(kept)==hash.sha256(apk),'上一版的檔名已經有別的內容：'..kept);os.remove(apk) else assert(os.rename(apk,kept)) end
  end
  assert(os.rename(fresh,apk))
  list.versions[#list.versions+1]={name=options.name,package=options.slug}
  write_passed(list_file,list)
  state.package,state.promoted,state.previous_apk=target,os.date('%Y-%m-%d %H:%M:%S'),kept
  return {package=target,apk=apk,previous_apk=kept,sha256=state.apk_sha256,game_version=state.game_version}
end

function M.rollback(options,state,root)
  root=root or ROOT..'/omfre/target'
  assert(state.promoted,options.name..' 沒有換上過')
  local list_file,list=passed(root)
  assert(#list.versions>=2 and list.versions[#list.versions].name==options.name,'只能退最新的一版，而且要有上一版')
  local apk,back=root..'/packages/omfre.apk',state.folder..'/package'
  local prior=list.versions[#list.versions-1].name:gsub('整合','i')
  assert(state.previous_apk==root..'/packages/omfre-'..prior..'.apk','回退 APK 與上一版不符')
  assert(path.is_file(state.previous_apk),'上一版的 APK 不見了：'..state.previous_apk)
  assert(hash.sha256(apk):lower()==state.apk_sha256,'現在的 APK 不是這一版，先查清楚再退')
  assert(path.is_file(state.folder..'/omfre.apk') and not path.exists(back),'候選資料夾和換上時不同：'..state.folder)
  local fresh=apk..'.new'
  os.remove(fresh);copy(state.previous_apk,fresh)
  list.versions[#list.versions]=nil;write_passed(list_file,list) -- 先改名單，試玩入口就不會再挑到
  assert(os.rename(state.package,back))
  os.remove(apk);assert(os.rename(fresh,apk))
  state.package,state.promoted,state.rolled_back=back,nil,os.date('%Y-%m-%d %H:%M:%S')
  return {now=list.versions[#list.versions].name,apk=apk,sha256=hash.sha256(apk):lower()}
end

-- 刪掉一個資料夾；裡面有連到別處的連結就停，不會刪到別人的東西。
-- Lua 內建的刪檔不認中文檔名，也先停；act 是 false 時只檢查。
local function remove_tree(folder,act)
  local function walk(at,act)
    for name in lfs.dir(at) do
      if name~='.' and name~='..' then
        local full=at..'/'..name
        local mode=lfs.symlinkattributes(full,'mode')
        assert(mode=='directory' or mode=='file','裡面有連結，先查清楚：'..full)
        assert(not name:find('[\128-\255]'),'檔名有中文，這個工具刪不掉，先搬走或自己刪：'..full)
        if mode=='directory' then walk(full,act) elseif act then assert(os.remove(full)) end
      end
    end
    if act then assert(lfs.rmdir(at)) end
  end
  walk(folder,false);if act then walk(folder,true) end
end

-- 名單裡舊的整合包（最近 KEEP 包以外）。先改名單再刪，中斷也不會留下指到半包的名單。in_use(資料夾) 說現在有沒有局在用。
function M.clean(apply,root,in_use)
  root=root or ROOT..'/omfre/target'
  local list_file,list=passed(root)
  local rounds,out,keep={},{},{versions={}}
  for _,row in ipairs(list.versions) do
    local base,round=row.name:match('^(%d+%.%d+%.%d+)%-整合(%d+)$')
    if base and row.package==version.slug(base,round) then rounds[#rounds+1]=row end
  end
  for i=1,#rounds-M.KEEP do out[rounds[i].package]=true end
  local files={}
  for _,row in ipairs(list.versions) do
    if out[row.package] then
      for _,file in ipairs{root..'/release-pkg/'..row.package,root..'/candidates/'..row.package,root..'/packages/omfre-'..row.package..'.apk'} do
        if path.exists(file) then files[#files+1]=file end
      end
    else keep.versions[#keep.versions+1]=row end
  end
  if apply and #files>0 then
    for _,file in ipairs(files) do
      assert(not in_use(file),'有局正在用：'..file)
      if not path.is_file(file) then remove_tree(file,false) end -- 全部檢查過才改名單，不會刪到一半
    end
    write_passed(list_file,keep)
    for _,file in ipairs(files) do if path.is_file(file) then assert(os.remove(file)) else remove_tree(file,true) end end
  end
  return files
end

-- 包裡的對局服務。全部從來源副本編，不讀工作目錄：omfre_play.lua --keep 會讀到別人改到一半的。
local function build_host(args)
  assert(args.omoba and args.omb,'沒有給凍結的提交（omoba、omb），不能改用現在的 HEAD')
  local play=require('omfre_play')
  -- 來源副本沒有對局代理，直接從凍結的提交放進去。用另一份 index，不動主 repo 的。
  local index=args.package..'/../logs/host.index'
  process.run('git',{'-C',ROOT,'--work-tree='..SNAPSHOT,'checkout',args.omoba,'--','omoba-match-agent'},{env={GIT_INDEX_FILE=index}})
  os.remove(index)
  local function cargo(folder,output,more)
    local target=BUILD..'/host-'..folder
    local list={'build','--release','--locked','--manifest-path',SNAPSHOT..'/'..folder..'/Cargo.toml','--target-dir',target,table.unpack(more)}
    local out=process.run('cargo',list,{cwd=SNAPSHOT..'/'..folder,check=false})
    print(out.stderr);assert(out.exit_code==0,folder..' 編不過')
    return target..'/release/'..output
  end
  local files={['omobab.exe']=BUILD..'/release/omobab.exe',['moba-config.exe']=BUILD..'/release/moba-config.exe',
    ['erps-server.exe']=cargo('erps','erps-server.exe',{'-p','erps','--bin','erps-server','--features','accounts'}),
    ['omoba-match-agent.exe']=cargo('omoba-match-agent','omoba-match-agent.exe',{}),
    ['local_login.exe']=cargo('client','examples/local_login.exe',{'-p','om-queue','--example','local_login'})}
  local package=assert(play.package(args.package))
  assert(play.fits(package,args.version),'對局伺服器和遊戲的版本不同')
  play.keep_host(package,args.version,files,{omoba=args.omoba,omb=args.omb}) -- 開局用的腳本與名單也從凍結的提交取
  assert(play.host(package),'對局服務沒有留好')
end

if arg and arg[0] and arg[0]:match('omfre_integration%.lua$') then
  if arg[1]=='--step' then run_step(arg[2]) return end
  if arg[1]=='--emulator-build' then
    local args=json.read(arg[2])
    patched_snapshot(function()
      local out=process.run(platform.lua_executable,{ROOT..'/scripts/omfre_apk.lua',table.unpack(args)},{cwd=b.root,check=false})
      print(out.stdout..out.stderr);assert(out.exit_code==0,'模擬器版沒打成')
    end)
    return
  end
  if arg[1]=='--host-build' then build_host(json.read(arg[2])) return end
  local options=M.options(arg)
  if options.command=='build' then os.exit(M.build(options) and 0 or 1,true)
  elseif options.command=='relocate' then
    local state,changed=relocate(options)
    print(json.encode({changed=changed,folder=state.folder}))
  elseif options.command=='status' then
    local state=load_state(options);print(json.encode(state))
  elseif options.command=='promote' then
    local state=load_state(options);local result=M.promote(options,state);save_state(state)
    for key,value in pairs(result) do print(key..'：'..tostring(value)) end
  elseif options.command=='clean' then
    local files=M.clean(options.apply,nil,function(file) return #require('match_slots').using(b.root,file)>0 end)
    for _,file in ipairs(files) do print((options.apply and '已刪 ' or '可以刪 ')..file) end
    if #files==0 then print('沒有要清的：整合包不到 '..(M.KEEP+1)..' 包') end
  elseif options.command=='rollback' then
    local state=load_state(options);local result=M.rollback(options,state);save_state(state)
    for key,value in pairs(result) do print(key..'：'..tostring(value)) end
  else error('用法寫在 scripts/omfre_integration.lua 開頭',0) end
end
return M
