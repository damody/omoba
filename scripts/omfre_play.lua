-- 在這台電腦試玩：開好配對、帳號、對局服務，再打開正式發佈包的遊戲；關掉遊戲就全部收掉。
--
--   tools\lua\lua.exe scripts\omfre_play.lua [--package 發佈包資料夾] [--old-hud] [--now] [--check] [--rebuild]
--
-- 不必註冊，測試帳號會自動登入。進去後按配對；沒有別的真人時等 60 秒，會用機器人補滿。
-- --package 指定發佈包；預設用 omfre/target/release-pkg 裡最新、而且和對局服務同版本的。
-- --old-hud 用舊介面。--now 不管同時的對局滿了沒，照樣開。
-- --check 把服務開起來、確認能登入就收掉，不開遊戲。--rebuild 重編配對伺服器與登入小程式。
--
-- 第一次用某個發佈包時，會替它留一份同版本的對局服務（.run-local/omfre-play/host，約 400 MB）。
-- 之後都用那一份，別人改程式、重編都不影響試玩。
--
-- 全部只綁 127.0.0.1，別台電腦連不到，防火牆不會跳視窗。資料在 .run-local/omfre-play（不進版控）：評分與帳號會留到下次。
-- 只停自己開的程序。這個視窗被直接關掉時，Windows 會把這裡開的程序一起結束。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local lfs=require('lfs')
local M={FIRST_PORT=50061,PORTS=9,FULL='場次滿了',FREE='有空位',READY='已連上',NEEDED={'om-client.exe','omoba-client-runtime.exe','omfre-windows.omp','scripts/scripts-manifest.json'}}

local function say(text) print(text);io.stdout:flush() end
-- 給玩家看的錯誤：發生什麼事、怎麼辦。
local function fail(what,how) error(what..(how and '\n怎麼辦：'..how or ''),0) end

function M.options(args)
  local options={}
  local flags={['--old-hud']='old_hud',['--now']='now',['--check']='check',['--rebuild']='rebuild'}
  local i=1
  while i<=#args do
    if flags[args[i]] then options[flags[args[i]]]=true
    elseif args[i]=='--package' and args[i+1] then i=i+1;options.package=args[i]
    else fail('看不懂的參數：'..args[i],'用法寫在 scripts/omfre_play.lua 開頭。') end
    i=i+1
  end
  return options
end

-- 讀一個發佈包；不能用就回傳 nil 和原因。folder 可以是整包，也可以直接是裡面的 Windows 資料夾。
function M.package(folder)
  local game=path.is_directory(path.join(folder,'Windows')) and path.join(folder,'Windows') or folder
  for _,name in ipairs(M.NEEDED) do
    if not path.is_file(path.join(game,name)) then return nil,'缺少 '..name end
  end
  local ok,manifest=pcall(json.read,path.join(game,'scripts','scripts-manifest.json'))
  local content=ok and type(manifest.modules)=='table' and manifest.modules[1] and manifest.modules[1].content_hash
  if not content then return nil,'scripts-manifest.json 讀不出內容身分' end
  local report=path.join(path.parent(game),'package-report.json')
  local read,value=pcall(json.read,report)
  return {folder=folder,game=game,content=content,version=read and value.game_version or nil}
end

-- version 是「行為版本:內容身分」。包裡沒寫行為版本時只能比內容身分。
function M.fits(package,version)
  if package.version then return package.version==version end
  return package.content==version:match(':(%x+)$')
end

-- 替發佈包留的對局服務：整份完成才寫 host.json。排法和 cargo 的輸出一樣，對局腳本用 OM_RUST_RUN_BINARIES 指過來。
M.HOST_FILES={'omobab.exe','moba-config.exe','omoba-match-agent.exe','erps-server.exe'}
function M.host(hosts,package)
  local folder=path.join(hosts,(package.folder:gsub('[/\\]+$',''):match('[^/\\]+$')))
  local ok,record=pcall(json.read,path.join(folder,'host.json'))
  if not ok or record.content~=package.content then return nil,folder end
  for _,name in ipairs(M.HOST_FILES) do if not path.is_file(path.join(folder,'release',name)) then return nil,folder end end
  return {folder=folder,version=record.version,content=record.content},folder
end
-- files 是 {檔名=來源}；腳本模組用發佈包自己的那一套，兩邊才一模一樣。
function M.keep_host(folder,package,version,files)
  local release=path.mkdir_p(path.join(folder,'release'))
  os.remove(path.join(folder,'host.json'))
  local function copy(from,name) path.write(path.join(release,name),path.read(from,true),true,true) end
  for _,name in ipairs(M.HOST_FILES) do copy(files[name],name) end
  local scripts=path.join(package.game,'scripts')
  for name in lfs.dir(scripts) do if name:match('%.dll$') then copy(path.join(scripts,name),name) end end
  path.write(path.join(folder,'host.json'),json.encode({version=version,content=package.content}),true)
end

-- 最新而且配得到的發佈包：已經留了對局服務的，或和現在的建置（version，可以沒有）同版本的。沒寫完整版本的（0.1.7 以前）只能用 --package 指定，自動挑可能挑到配不到的。
-- 資料夾名稱以打包時間開頭。
function M.newest(root,version,kept)
  local names={}
  if path.is_directory(root) then
    for name in lfs.dir(root) do if name:match('^%d+%-%d+$') then names[#names+1]=name end end
  end
  table.sort(names,function(x,y)
    local a,c=tonumber(x:match('^%d+')),tonumber(y:match('^%d+'))
    if a~=c then return a>c end
    return tonumber(x:match('%d+$'))>tonumber(y:match('%d+$'))
  end)
  local whole=0
  for _,name in ipairs(names) do
    local package=M.package(path.join(root,name))
    if package then
      whole=whole+1
      if kept and kept(package) or version and package.version==version then return package end
    end
  end
  if whole==0 then fail('找不到可以玩的發佈包：'..root,'先打一個：tools\\lua\\lua.exe scripts\\omfre_release.lua；放在別的地方就加 --package 資料夾。') end
  if not version then return nil end
  fail(('有 %d 個發佈包，但沒有一個確定和這台的對局服務（%s）同版本，進去可能配不到。'):format(whole,version),
    '等新的發佈包打好，或重新打包：tools\\lua\\lua.exe scripts\\omfre_release.lua。')
end

function M.free_port(used,first,count)
  for port=first,first+count-1 do if not used.tcp[port] then return port end end
  fail(('連接埠 %d 到 %d 都被別的程式占用。'):format(first,first+count-1),'關掉不用的程式，或重開電腦再試。')
end

function M.game_args(play)
  local args={'-om-lobby','-om-match-server='..play.server,'-om-match-root='..play.root,'-om-log='..play.log}
  if not play.old_hud then args[#args+1]='-om-hud-new' end
  return args
end

-- 機器現在忙不忙，用玩家看得懂的話說。
function M.busy(building,waiting,matches)
  local text=('現在有 %d 個大型建置在跑、%d 個在排，另外有 %d 場對局。'):format(#building,#waiting,#matches)
  if #building>=2 or #matches>=2 then text=text..'\n電腦正忙，載入會比較久，畫面也可能不順；這不代表遊戲本身就這麼慢。' end
  return text
end

-- 還有沒有從這個資料夾開的對局。
function M.playing(rows,runs)
  local function norm(value) return (tostring(value):gsub('\\','/'):lower()) end
  local home=norm(runs)..'/'
  for _,row in ipairs(rows) do if norm(row.owner.run):sub(1,#home)==home then return true end end
  return false
end

function M.run(options)
  local process,time=b.lib('process'),b.lib('time')
  local host=require('tools.lua.lib.host')
  local artifacts,slots,config=require('run_artifacts'),require('match_slots'),require('moba_config_command')
  local home=path.mkdir_p(path.join(b.root,'.run-local','omfre-play'))
  local bin,logs=path.mkdir_p(path.join(home,'bin')),path.mkdir_p(path.join(home,'logs'))
  local lan,service=path.join(home,'server'),path.join(home,'service.json')
  local lua=path.join(b.root,'tools','lua','lua.exe')

  local function saved(record)
    local ok,value=pcall(function() return process.validate_owned(record) end)
    return ok and process.owned_alive(value) and value or nil
  end
  local erps_target -- 用留下的配對伺服器時，它所在的資料夾
  local function lan_server(...)
    return process.run(lua,{path.join(b.root,'scripts','erps_lan.lua'),'--folder',lan,...},
      {cwd=b.root,env={CARGO_TARGET_DIR=erps_target},check=false})
  end

  -- 上次沒關乾淨：這裡記的都是自己開的，連開始時間一起核對，不會認錯別人的程序。
  if path.is_file(service) then
    local ok,last=pcall(json.read,service)
    last=ok and last or {}
    if last.launcher and saved(last.launcher) then
      fail('已經開著一個試玩了。','先關掉那個遊戲視窗；找不到視窗的話，關掉執行它的命令列視窗。')
    end
    local left=0
    for _,name in ipairs{'game','agent'} do
      local record=last[name] and saved(last[name])
      if record then process.stop_owned(record);left=left+1 end
    end
    if left>0 then say('上次沒有關乾淨，已經收掉留下的程序。') end
    os.remove(service)
  end
  lan_server('--stop')

  -- 對局服務：這個包留過就用那一份，不然用這台現有的建置，並替它留一份。
  local server_exe=artifacts.rust_binary(b.root,'omb','release','omobab.exe')
  local config_exe=artifacts.rust_binary(b.root,'omb','release','moba-config.exe')
  local agent_exe=path.join(b.root,'omoba-match-agent','target','release','omoba-match-agent.exe')
  local function current_version()
    if not path.is_file(server_exe) or not path.is_file(config_exe) then
      return nil,'這台還沒有編好對局伺服器。','請負責建置的人先編好（omb 的 release 版），再重開這個指令。'
    end
    if not path.is_file(agent_exe) then
      return nil,'這台還沒有編好對局代理。','cargo build --release --locked --manifest-path omoba-match-agent/Cargo.toml'
    end
    local current,why=pcall(artifacts.verify_current_build,'server',server_exe)
    if not current then
      path.write(path.join(logs,'build.log'),tostring(why),true)
      return nil,'對局伺服器比原始碼舊，開不了局：有人改了程式，還沒重新編好。','等重新編好再開。細節在 '..path.join(logs,'build.log')
    end
    local version=config.run({profile='release'},{'--game-version'},process).stdout:match('^%s*(%d+:%x+)%s*$')
    if not version then return nil,'對局伺服器沒有說明自己的版本。','請負責建置的人重新編 omb 的 release 版。' end
    return version
  end
  local version,what,how=current_version()
  local hosts=path.mkdir_p(path.join(home,'host'))

  local package,why
  if options.package then
    local folder=path.absolute(options.package,b.root)
    package,why=M.package(folder)
    if not package then fail('這個資料夾不是完整的發佈包：'..folder..'（'..why..'）','確認 --package 指到裡面有 Windows 資料夾的那一層。') end
    if not M.host(hosts,package) then
      if not version then fail(what,how) end
      if not M.fits(package,version) then fail('這個發佈包和對局服務不同版本，進去也配不到。對局服務是 '..version..'。','不加 --package，會自動找同版本的。') end
    end
  else
    package=M.newest(path.join(b.root,'omfre','target','release-pkg'),version,function(found) return M.host(hosts,found)~=nil end)
    if not package then fail(what,how) end
  end
  local kept,host_folder=M.host(hosts,package)
  -- 新英雄加進來以後，舊的包就少了對局腳本要的模組，進了選角才會失敗，所以先看。
  if kept then
    version=kept.version
    for _,module in ipairs(require('script_dlls').modules()) do
      if not path.is_file(path.join(host_folder,'release',module.file)) then
        fail('這個發佈包比現在的對局腳本舊，少了 '..module.file..'，開不了局。','等新的發佈包打好。')
      end
    end
  end
  say('遊戲：'..package.game)
  say('版本：'..version)
  local building,waiting=require('build_slot').list(b.root)
  say(M.busy(building,waiting,slots.list(b.root)))

  -- 登入小程式留一份在這裡，不受別人改程式影響。
  local login=path.join(bin,'local_login.exe')
  if options.rebuild or not path.is_file(login) then
    say('第一次使用，正在編登入小程式，要幾分鐘……')
    local target=path.join(b.root,'omfre','target','play')
    local built=process.run('cargo',{'build','--release','--locked','-p','om-queue','--example','local_login','--target-dir',target},{cwd=path.join(b.root,'omfre'),check=false})
    if built.exit_code~=0 then
      path.write(path.join(logs,'build.log'),built.stderr or '',true)
      fail('登入小程式編不過，可能有人正在改程式。','過幾分鐘再試。細節在 '..path.join(logs,'build.log'))
    end
    path.write(login,path.read(path.join(target,'release','examples','local_login.exe'),true),true,true)
  end
  local agent_copy=path.join(bin,'omoba-match-agent.exe')
  path.write(agent_copy,path.read(kept and path.join(host_folder,'release','omoba-match-agent.exe') or agent_exe,true),true,true)

  local state={launcher=process.validate_owned(host.call('caller_owned',{}))}
  local function note() path.write(service,json.encode(state),true) end
  note()
  local _forget <close> = setmetatable({},{__close=function() os.remove(service) end})

  -- 配對與帳號。
  local target=os.getenv('CARGO_TARGET_DIR') or path.join(b.root,'omfre','target','erps')
  if kept and not options.rebuild then target=host_folder;erps_target=host_folder end
  local built=path.join(target,'release','erps-server.exe')
  local stale=path.is_file(built) and artifacts.stale_sources(built) or nil
  local fresh=not options.rebuild and path.is_file(built) and (not stale or #stale==0)
  if not fresh then say('正在編配對伺服器，要幾分鐘……') end
  local used=slots.parse_ports(process.run('netstat',{'-ano'},{check=false}).stdout or '')
  local address='127.0.0.1:'..M.free_port(used,M.FIRST_PORT,M.PORTS)
  local _server <close> = setmetatable({},{__close=function() lan_server('--stop') end})
  local opened=fresh and lan_server('--address',address,'--no-build') or lan_server('--address',address)
  if opened.exit_code~=0 then
    path.write(path.join(logs,'server.log'),(opened.stdout or '')..(opened.stderr or ''),true)
    fail('配對伺服器開不起來。','細節在 '..path.join(logs,'server.log')..'，把這個檔交給負責配對的人。')
  end
  if not kept or options.rebuild then
    say('替這個發佈包留一份對局服務，之後重編程式也能玩……')
    local release=kept and path.join(host_folder,'release')
    M.keep_host(host_folder,package,version,{
      ['omobab.exe']=release and path.join(release,'omobab.exe') or server_exe,
      ['moba-config.exe']=release and path.join(release,'moba-config.exe') or config_exe,
      ['omoba-match-agent.exe']=release and path.join(release,'omoba-match-agent.exe') or agent_exe,
      ['erps-server.exe']=built})
  end
  local server,root='https://'..address,path.join(lan,'root.pem')
  local entered=process.run(login,{server,root,path.join(lan,'private','mail.txt'),path.mkdir_p(path.join(home,'setup'))},{check=false})
  if entered.exit_code~=0 then
    fail('測試帳號登入不了：'..(entered.stderr or ''):gsub('%s+$',''),'再試一次；還是不行就刪掉 '..lan..' 重來，試玩的評分會歸零。')
  end
  say((entered.stdout or ''):gsub('%s+$',''))

  -- 對局代理。金鑰只經環境變數交給它。
  local agent_log=path.join(logs,'agent.log')
  -- 場次由代理每場自己登記。先替它占一段的話，上一場的後端還沒關完，下一場就會搶同一段埠。
  local env={OMOBA_HOST_SECRET=path.read(path.join(lan,'private','host.secret')):match('^%s*(.-)%s*$'),OMOBA_CPU_CAP='0',
    OM_RUST_RUN_BINARIES=host_folder,OMOBA_MATCH_LIMIT=options.now and '0' or nil}
  local runs=path.mkdir_p(path.join(home,'runs'))
  local _,agent=process.spawn_owned(agent_copy,{'--erps',server,'--erps-ca',root,'--class','match_agent','--root',b.root,
    '--runs',runs,'--bind','127.0.0.1','--matches','1'},{cwd=b.root,env=env,stdout=agent_log,stderr=path.join(logs,'agent.err.log')})
  state.agent=agent;note()
  local _agent <close> = setmetatable({},{__close=function()
    if process.owned_alive(agent) then process.stop_owned(agent) end
    -- 代理不在了，它開的對局腳本三秒內會自己收尾。
    local deadline=time.monotonic_ms()+20000
    while time.monotonic_ms()<deadline do
      if not M.playing(slots.list(b.root),runs) then return end
      time.sleep_ms(200)
    end
  end})
  local function agent_text() return path.is_file(agent_log) and path.read(agent_log) or '' end
  local ready=time.poll(60000,200,function()
    if not process.owned_alive(agent) then return 'gone' end
    return agent_text():find(M.READY,1,true) and 'ready'
  end)
  if ready~='ready' then fail('對局服務沒有開起來。','細節在 '..agent_log..' 與旁邊的 agent.err.log。') end
  say('配對、帳號、對局服務都開好了。')
  if options.check then say('檢查完成，正在收掉。');return end

  local _,game=process.spawn_owned(path.join(package.game,'om-client.exe'),
    M.game_args{server=server,root=root,log=path.join(logs,'game.log'),old_hud=options.old_hud},
    {cwd=package.game,env={OMOBA_CPU_CAP='0'},stdout=path.join(logs,'game.out.log'),stderr=path.join(logs,'game.err.log')})
  state.game=game;note()
  local _game <close> = setmetatable({},{__close=function() if process.owned_alive(game) then process.stop_owned(game) end end})
  say('遊戲開起來了。按「配對」，沒有別的真人時等 60 秒會補機器人。\n關掉遊戲視窗就會收掉所有服務；這個視窗請留著。')
  local seen,warned,full=0,false,false
  while process.owned_alive(game) do
    local text=agent_text()
    for line in text:sub(seen+1):gmatch('([^\r\n]*)\r?\n') do
      if line:find('開不起來',1,true) or line:find('警告',1,true) then say(line)
      elseif line:find(M.FULL,1,true) then
        full=true;say('電腦上同時的對局已經滿了，要等別的對局結束才配得到。不想等就關掉遊戲，指令加 --now 重開。')
      elseif full and line:find(M.FREE,1,true) then full=false;say('有空位了，可以配到對局。') end
    end
    seen=#text-#(text:match('[^\n]*$'))
    if not warned and not process.owned_alive(agent) then
      warned=true;say('對局服務意外停了，配不到新的對局。\n怎麼辦：關掉遊戲，再執行一次這個指令。細節在 '..agent_log)
    end
    time.sleep_ms(500)
  end
  say('遊戲關了，正在收掉服務。')
end

if arg and arg[0] and arg[0]:match('omfre_play%.lua$') then
  local parsed,options=pcall(M.options,arg)
  if not parsed then io.stderr:write(tostring(options)..'\n');os.exit(2) end
  -- 整串程序放進同一個工作群組：這支腳本不管怎麼結束，它開的都一起結束。
  b.lib('process').supervise_workflow(source,arg)
  local ok,why=xpcall(M.run,function(e) return type(e)=='string' and not e:match('^[^\n]-%.lua:%d+:') and e or debug.traceback(tostring(e)) end,options)
  if not ok then io.stderr:write('\n'..tostring(why)..'\n');os.exit(1,true) end
  say('都收乾淨了。')
end
return M
