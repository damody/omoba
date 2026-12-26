-- 在這台電腦試玩：開好配對、帳號、對局服務，再打開正式發佈包的遊戲；關掉遊戲就全部收掉。
--
--   tools\lua\lua.exe scripts\omfre_play.lua [--version 0.1.8] [--old-hud] [--now] [--check] [--package 發佈包資料夾]
--   tools\lua\lua.exe scripts\omfre_play.lua --demo [--package 發佈包資料夾]
--   tools\lua\lua.exe scripts\omfre_play.lua --keep --package 發佈包資料夾 [--build 建置目錄]
--
-- 不必註冊，測試帳號會自動登入。進去後按配對；沒有別的真人時等 60 秒，會用機器人補滿。
-- 預設開最新一個已通過驗收的版本；--version 退回指定的版本，名稱有中文的改打資料夾名稱，例如 0.1.9-i1。版本名單在 omfre/target/release-pkg/passed.json，
-- 驗收通過才加進去，所以不會挑到候選包。--package 直接指定資料夾，不看名單（驗收候選包用）。
-- --old-hud 用舊介面。--now 不管同時的對局滿了沒，照樣開。--check 把服務開起來、確認能登入就收掉，不開遊戲。
--
-- --demo 是現場展示用：按配對約 3 秒就用機器人補滿，不等場次；機器人只用預設配方裡的十位英雄，兩隊都不會和真人選到同一位；
-- 選角畫面先列這十位，其他英雄照樣能選。要有這個功能的發佈包才能用，舊的包會說太舊。
--
-- 每個包自己帶一份同版本的對局服務（包裡的 host 資料夾），別人改程式、重編、換行為版本都不影響，刪掉包就一起刪掉。
-- 開局用的腳本、英雄名單、後端設定也在裡面（host/launch，見 match_launch_files.lua）：開啟時先比對雜湊，再整個換成跑包裡那一份，
-- 缺檔或不符就列出來並停下。2026-12-26 以前的包沒有這一份，照舊用工作目錄現在的檔，會印一行提醒。
-- 工作目錄連這支腳本都壞掉時，可以直接跑包裡的：<發佈包>\host\launch\tools\lua\lua.exe <發佈包>\host\launch\scripts\omfre_play.lua
-- --keep 就是做這一份：打好包後執行一次。--build 是編這個包時用的 cargo 建置目錄，不給就用共用建置；版本不同會拒絕。
-- 沒有這一份、而共用建置剛好同版本時，第一次開會自動做。
--
-- 試玩不扣信用分；打到一半關掉，那一場就算結束，沒有勝負，可以馬上再開。
-- 全部只綁 127.0.0.1，別台電腦連不到，防火牆不會跳視窗。資料在 .run-local/omfre-play（不進版控）：評分與帳號會留到下次。
-- 只停自己開的程序。這個視窗被直接關掉時，Windows 會把這裡開的程序一起結束。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json,platform=b.lib('path'),b.lib('json'),b.lib('platform')
local launch_files=require('match_launch_files')
local lfs=require('lfs')
local M={DEMO_WAIT=3,FIRST_PORT=50061,PORTS=9,FULL='場次滿了',FREE='有空位',READY='已連上',NEEDED={'om-client.exe','omoba-client-runtime.exe','omfre-windows.omp','scripts/scripts-manifest.json'}}

local function say(text) print(text);io.stdout:flush() end
-- 給玩家看的錯誤：發生什麼事、怎麼辦。
local function fail(what,how) error(what..(how and '\n怎麼辦：'..how or ''),0) end

function M.options(args)
  local options={}
  local flags={['--old-hud']='old_hud',['--now']='now',['--check']='check',['--keep']='keep',['--demo']='demo'}
  local values={['--package']='package',['--version']='version',['--build']='build'}
  local i=1
  while i<=#args do
    if flags[args[i]] then options[flags[args[i]]]=true
    elseif values[args[i]] and args[i+1] then options[values[args[i]]]=args[i+1];i=i+1
    else fail('看不懂的參數：'..args[i],'用法寫在 scripts/omfre_play.lua 開頭。') end
    i=i+1
  end
  if options.keep and not options.package then fail('--keep 要說是哪個發佈包。','加 --package 資料夾。') end
  if options.keep and options.demo then fail('--keep 和 --demo 要分開執行。') end
  if options.package and options.version then fail('--package 和 --version 只能用一個。') end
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

-- 包裡的對局服務：整份完成才寫 host.json。排法和 cargo 的輸出一樣，對局腳本用 OM_RUST_RUN_BINARIES 指過來；
-- scripts/hero_dlls.lua 是這個包的模組清單（OM_SCRIPT_SET_ROOT），之後加了新英雄也不影響舊的包。
M.HOST_FILES={'omobab.exe','moba-config.exe','omoba-match-agent.exe','erps-server.exe','local_login.exe'}
M.HOST_SCHEMA=2
function M.host(package)
  local folder=path.join(package.folder,'host')
  local ok,record=pcall(json.read,path.join(folder,'host.json'))
  if not ok or record.schema_version~=M.HOST_SCHEMA or record.content~=package.content then return nil,folder end
  for _,name in ipairs(M.HOST_FILES) do if not path.is_file(path.join(folder,'release',name)) then return nil,folder end end
  return {folder=folder,version=record.version},folder
end
-- files 是 {檔名=來源}；sources 是開局用的檔要從哪個提交取（{omoba=…, omb=…}），不給就用現在的 HEAD。
-- 腳本模組用發佈包自己的那一套，兩邊才一模一樣。同一顆磁碟上用連結，不多占空間。
function M.keep_host(package,version,files,sources)
  local folder=path.join(package.folder,'host')
  local release=path.mkdir_p(path.join(folder,'release'))
  os.remove(path.join(folder,'host.json'))
  local function copy(from,name) path.write(path.join(release,name),path.read(from,true),true,true) end
  for _,name in ipairs(M.HOST_FILES) do copy(files[name],name) end
  local scripts=path.join(package.game,'scripts')
  local heroes={}
  for _,module in ipairs(json.read(path.join(scripts,'scripts-manifest.json')).modules) do
    local to=path.join(release,module.file)
    os.remove(to)
    if not lfs.link(path.absolute(path.join(scripts,module.file)),path.absolute(to)) then copy(path.join(scripts,module.file),module.file) end
    if type(module.hero)=='string' then heroes[#heroes+1]=('  {package=%q,hero=%q},\n'):format(module.module,module.hero) end
  end
  path.mkdir_p(path.join(folder,'scripts'))
  path.write(path.join(folder,'scripts','hero_dlls.lua'),'return {\n'..table.concat(heroes)..'}\n',true)
  launch_files.make(folder,sources)
  path.write(path.join(folder,'host.json'),json.encode({schema_version=M.HOST_SCHEMA,version=version,content=package.content}),true)
end

-- 通過驗收的版本，舊的在前：{{name='0.1.8',package='資料夾名稱'}, ...}。name 不給就是最新的；也可以給資料夾名稱，
-- 因為中文參數從命令列傳進來會變成亂碼，「0.1.9-整合1」要打 0.1.9-i1。
function M.choose(root,name)
  local ok,list=pcall(json.read,path.join(root,'passed.json'))
  local rows=ok and type(list.versions)=='table' and list.versions or {}
  if #rows==0 then
    -- 不自己猜要開哪一版，但給一行照抄就能玩的指令。
    local found
    if path.is_directory(root) then
      local newest
      for folder in lfs.dir(root) do
        local package=folder:match('^%d') and M.package(path.join(root,folder))
        local at=package and M.host(package) and lfs.attributes(path.join(package.folder,'package-report.json'),'modification')
        if at and (not newest or at>newest) then found,newest=folder,at end
      end
    end
    local list_file=path.join(root,'passed.json')
    fail('讀不到通過驗收的版本名單：'..list_file,(found and '先直接指定發佈包就能玩：\n  tools\\lua\\lua.exe scripts\\omfre_play.lua --package omfre\\target\\release-pkg\\'..found..'\n' or '')
      ..'請負責打包的人把名單補回來；補好後可以用 --version 0.1.8 這種寫法選版本。')
  end
  local names={}
  for i=#rows,1,-1 do
    local row=rows[i]
    if not name or row.name==name or row.package==name then
      local package,why=M.package(path.join(root,row.package))
      if not package then fail(('%s 的發佈包不能用：%s。'):format(row.name,why),'用 --version 換一個版本。') end
      package.name=row.name
      return package
    end
    names[#names+1]=row.name:find('[\128-\255]') and ('%s（打 %s）'):format(row.name,row.package) or row.name
  end
  fail('沒有'..(name:find('[\128-\255]') and '這個版本，名稱有中文時請改打括號裡的。' or ' '..name..' 這個版本。'),'有的是：'..table.concat(names,'、')..'。')
end

-- 照參數挑發佈包。直接跑包裡那一份、又沒指定時，就是它自己。
function M.pick(options)
  local releases=path.join(platform.shared_root(b.root),'omfre','target','release-pkg')
  local given=options.package and path.absolute(options.package,b.root) or platform.packaged and not options.version and path.parent(path.parent(b.root))
  if not given then return M.choose(releases,options.version) end
  local package,why=M.package(given)
  if not package then fail('這個資料夾不是完整的發佈包：'..given..'（'..why..'）','確認 --package 指到裡面有 Windows 資料夾的那一層。') end
  local ok,list=pcall(json.read,path.join(releases,'passed.json'))
  for _,row in ipairs(ok and type(list.versions)=='table' and list.versions or {}) do
    if path.absolute(path.join(releases,row.package)):lower()==path.absolute(package.folder):lower() then package.name=row.name end
  end
  return package
end

-- 開局用的檔有沒有完好；沒有就說清楚並停下，不會改用工作目錄的。
function M.intact(package,under)
  local bad=launch_files.problems(path.join(package.folder,'host'),under)
  if #bad==0 then return end
  local shown=table.concat(bad,'\n  ',1,math.min(#bad,8))..(#bad>8 and ('\n  ……共 %d 個'):format(#bad) or '')
  fail('這個發佈包裡開局用的檔不完整或被改過，沒有開始：\n  '..shown,'加 --version 換一個版本，或請負責打包的人重新放一份。')
end

-- 換成跑包裡那一份，回傳它的結束碼；畫面直接接過來。
function M.from_package(package,options)
  local root=launch_files.folder(path.join(package.folder,'host'))
  local line={path.join(root,'tools','lua','lua.exe'),path.join(root,'scripts','omfre_play.lua'),'--package',package.folder}
  for _,name in ipairs{'old_hud','now','check','demo'} do if options[name] then line[#line+1]='--'..name:gsub('_','-') end end
  for i,value in ipairs(line) do line[i]=path.quote(value) end
  -- cmd 會剝掉最外層的引號，所以整行再包一層。
  local _,_,code=os.execute('"'..table.concat(line,' ')..'"')
  return code
end

function M.free_port(used,first,count)
  for port=first,first+count-1 do if not used.tcp[port] then return port end end
  fail(('連接埠 %d 到 %d 都被別的程式占用。'):format(first,first+count-1),'關掉不用的程式，或重開電腦再試。')
end

function M.server_address(printed)
  return printed:match('https://[%d.]+:%d+') or fail('看不懂配對伺服器開在哪裡。','把上面的畫面交給負責配對的人。')
end

function M.game_args(play)
  local args={'-om-lobby','-om-match-server='..play.server,'-om-match-root='..play.root,'-om-log='..play.log}
  if not play.old_hud then args[#args+1]='-om-hud-new' end
  return args
end

-- 展示用的英雄：預設配方每個座位一位，照座位順序。
function M.demo_heroes(recipe)
  local heroes,seen={},{}
  for _,seat in ipairs(recipe.players) do
    if not seen[seat.hero] then seen[seat.hero]=true;heroes[#heroes+1]=seat.hero end
  end
  return heroes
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

-- 替發佈包做對局服務。build 是編它的 cargo 建置目錄；不給就用共用建置，那時要確認沒有比原始碼舊。
function M.make_host(package,build,logs)
  local process,artifacts=b.lib('process'),require('run_artifacts')
  build=build and path.absolute(build,b.root)
  local function game_exe(name) return build and path.join(build,'release',name) or artifacts.rust_binary(b.root,'omb','release',name) end
  local files={['omobab.exe']=game_exe('omobab.exe'),['moba-config.exe']=game_exe('moba-config.exe')}
  for name,file in pairs(files) do
    if not path.is_file(file) then fail('這個發佈包沒有帶對局服務，也找不到 '..name..'。','負責打包的人用 --keep 補一份；想先玩就加 --version 換一個版本。') end
  end
  local ran=process.run(files['moba-config.exe'],{'--game-version'},{cwd=b.root,env={OMB_LUA_CONTENT='0',OMB_LUA_HOT_RELOAD='0'},check=false})
  local version=(ran.stdout or ''):match('^%s*(%d+:%x+)%s*$')
  if not version then fail('對局伺服器沒有說明自己的版本。','請負責建置的人重新編 omb 的 release 版。') end
  if not M.fits(package,version) then
    fail(('這個發佈包沒有帶對局服務，現有的建置又是別的版本（包是 %s，建置是 %s）。'):format(package.version or package.content,version),
      '負責打包的人用 --keep --build 補一份；想先玩就加 --version 換一個版本。')
  end
  if not build then
    local current,why=pcall(artifacts.verify_current_build,'server',files['omobab.exe'])
    if not current then
      path.write(path.join(logs,'build.log'),tostring(why),true)
      fail('這個發佈包沒有帶對局服務，現有的建置又比原始碼舊。','等重新編好再開，或加 --version 換一個版本。細節在 '..path.join(logs,'build.log'))
    end
  end
  say('替這個發佈包做一份對局服務，只要做一次，可能要幾分鐘……')
  local function cargo(folder,target,output,args)
    local all={'build','--release','--locked','--target-dir',target}
    for _,arg in ipairs(args) do all[#all+1]=arg end
    local built=process.run('cargo',all,{cwd=path.join(b.root,folder),check=false})
    if built.exit_code~=0 then
      path.write(path.join(logs,'build.log'),built.stderr or '',true)
      fail(folder..' 編不過，可能有人正在改程式。','過幾分鐘再試。細節在 '..path.join(logs,'build.log'))
    end
    return path.join(target,'release',output)
  end
  files['erps-server.exe']=cargo('erps',path.join(b.root,'omfre','target','erps'),'erps-server.exe',{'-p','erps','--bin','erps-server','--features','accounts'})
  files['omoba-match-agent.exe']=cargo('omoba-match-agent',path.join(b.root,'omoba-match-agent','target'),'omoba-match-agent.exe',{})
  files['local_login.exe']=cargo('client',path.join(b.root,'omfre','target','play'),'examples/local_login.exe',{'-p','om-queue','--example','local_login'})
  M.keep_host(package,version,files)
end

local function release_folder(kept) return path.join(kept.folder,'release') end
function M.run(options)
  local process,time=b.lib('process'),b.lib('time')
  local host=require('tools.lua.lib.host')
  local slots=require('match_slots')
  local shared=platform.shared_root(b.root) -- 包裡的腳本也用同一份帳號、評分與場次登記
  local home=path.mkdir_p(path.join(shared,'.run-local','omfre-play'))
  local bin,logs=path.mkdir_p(path.join(home,'bin')),path.mkdir_p(path.join(home,'logs'))
  local lan,service=path.join(home,'server'),path.join(home,'service.json')
  local lua=path.join(b.root,'tools','lua','lua.exe')

  local package=M.pick(options)
  if options.keep then
    M.make_host(package,options.build,logs)
    say('對局服務留好了：'..assert(M.host(package),'對局服務沒有留好').folder)
    return 'kept'
  end

  local function saved(record)
    local ok,value=pcall(function() return process.validate_owned(record) end)
    return ok and process.owned_alive(value) and value or nil
  end
  local lan_target -- 包裡的對局服務在哪裡；停掉伺服器時不需要
  local function lan_server(...)
    return process.run(lua,{path.join(b.root,'scripts','erps_lan.lua'),'--folder',lan,...},
      {cwd=b.root,env={CARGO_TARGET_DIR=lan_target},check=false})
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

  local kept=M.host(package)
  if not kept then
    if platform.packaged then fail('這個發佈包的對局服務不完整。','加 --version 換一個版本。') end
    M.make_host(package,nil,logs)
    kept=assert(M.host(package),'對局服務沒有留好')
  end
  lan_target=kept.folder
  if not platform.packaged and launch_files.has(kept.folder) then return M.from_package(package,options) end -- 剛剛才做好的
  if platform.packaged then
    -- 複製出去跑的程式也找得到包裡那份微軟執行元件。
    process.inherited.PATH=release_folder(kept)..';'..platform.path_with_cargo()
  end
  -- 舊的選角主機不認得英雄名單，會到選完角才失敗；先擋下來。
  if options.demo and not path.read(path.join(kept.folder,'release','moba-config.exe'),true):find('OMB_SELECTION_HEROES',1,true) then
    fail('這個發佈包太舊，沒有展示功能。','用 2026-12-26 晚上以後的包，或拿掉 --demo。')
  end
  local version,release=kept.version,path.join(kept.folder,'release')
  say('遊戲版本：'..(package.name or '未驗收的包')..'（'..package.folder:match('[^/\\]+$')..'）')
  say('對局版本：'..version)
  local building,waiting=require('build_slot').list(b.root)
  say(M.busy(building,waiting,slots.list(b.root)))
  if not path.is_file(path.join(shared,'.run-local','erps-config','blocked-names.txt')) then say('這台電腦沒有不雅字清單，玩家取名不會過濾；不影響遊玩。') end

  local agent_copy=path.join(bin,'omoba-match-agent.exe')
  require('program_copy').refresh(path.join(release,'omoba-match-agent.exe'),agent_copy)

  local state={launcher=process.validate_owned(host.call('caller_owned',{}))}
  local function note() path.write(service,json.encode(state),true) end
  note()
  local _forget <close> = setmetatable({},{__close=function() os.remove(service) end})

  -- 配對與帳號。
  local used=slots.parse_ports(process.run('netstat',{'-ano'},{check=false}).stdout or '')
  -- 埠盡量每次一樣；真的換了，登入小程式會用這個資料夾自己記的登入。
  local remembered=path.join(home,'address.json')
  local known,last=pcall(json.read,remembered)
  last=known and last or {}
  local port=last.port and not used.tcp[last.port] and last.port or M.free_port(used,M.FIRST_PORT,M.PORTS)
  local _server <close> = setmetatable({},{__close=function() lan_server('--stop') end})
  local wait=options.demo and M.DEMO_WAIT or 60
  local opened=lan_server('--address','127.0.0.1:'..port,'--ports',tostring(M.PORTS),'--no-build','--practice',table.unpack(options.demo and {'--bots-after',tostring(wait)} or {}))
  if opened.exit_code~=0 then
    if options.demo and (opened.stderr or ''):find('expected: --lan-test',1,true) then
      fail('這個發佈包太舊，沒有展示功能。','用 2026-12-26 晚上以後的包，或拿掉 --demo。')
    end
    path.write(path.join(logs,'server.log'),(opened.stdout or '')..(opened.stderr or ''),true)
    fail('配對伺服器開不起來。','細節在 '..path.join(logs,'server.log')..'，把這個檔交給負責配對的人。')
  end
  -- 兩份同時開會看上同一個埠，晚到的那份換了下一個；以它印的為準。
  local server,root=M.server_address(opened.stdout),path.join(lan,'root.pem')
  port=tonumber(server:match('%d+$'))
  local entered=process.run(path.join(release,'local_login.exe'),{server,root,path.join(lan,'private','mail.txt'),path.mkdir_p(path.join(home,'setup')),home},{check=false})
  if entered.exit_code~=0 then
    fail('測試帳號登入不了：'..(entered.stderr or ''):gsub('%s+$',''),'再試一次；還是不行就刪掉 '..lan..' 重來，試玩的評分會歸零。')
  end
  say((entered.stdout or ''):gsub('%s+$',''))
  path.write(remembered,json.encode({port=last.port or port}),true)

  local recipe=launch_files.RECIPE..(platform.packaged and '.json' or '.lua')
  -- 對局代理。金鑰只經環境變數交給它。
  local agent_log=path.join(logs,'agent.log')
  -- 場次由代理每場自己登記。先替它占一段的話，上一場的後端還沒關完，下一場就會搶同一段埠。
  local env={OMOBA_HOST_SECRET=path.read(path.join(lan,'private','host.secret')):match('^%s*(.-)%s*$'),OMOBA_CPU_CAP='0',
    OM_RUST_RUN_BINARIES=kept.folder,OM_SCRIPT_SET_ROOT=kept.folder,OMOBA_MATCH_LIMIT=(options.now or options.demo) and '0' or nil,
    OMB_SELECTION_HEROES=options.demo and table.concat(M.demo_heroes(require('moba_role_launch').load_recipe({recipe=recipe,hero_selections={}})),',') or nil}
  local runs=path.mkdir_p(path.join(home,'runs'))
  local _,agent=process.spawn_owned(agent_copy,{'--erps',server,'--erps-ca',root,'--class','match_agent','--root',b.root,
    '--runs',runs,'--bind','127.0.0.1','--matches','1','--recipe',recipe},{cwd=b.root,env=env,stdout=agent_log,stderr=path.join(logs,'agent.err.log')})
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
  say('遊戲開起來了。按「配對」，沒有別的真人時等 '..wait..' 秒會補機器人。\n關掉遊戲視窗就會收掉所有服務；這個視窗請留著。')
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
  local parsed,options=pcall(function()
    local options=M.options(arg)
    for _,value in ipairs(arg) do
      if not utf8.len(value) then -- 命令列把中文變成亂碼了，後面開程序時會當掉
        if options.version==value then M.choose(path.join(platform.shared_root(b.root),'omfre','target','release-pkg'),value) end
        fail('參數裡的中文傳不進來。','改用沒有中文的名稱或路徑。')
      end
    end
    return options
  end)
  if not parsed then io.stderr:write(tostring(options)..'\n');os.exit(2) end
  -- 整串程序放進同一個工作群組：這支腳本不管怎麼結束，它開的都一起結束。
  b.lib('process').supervise_workflow(source,arg)
  -- 包裡有開局用的檔就換過去跑；換過去的那一份自己會比對雜湊。
  local ok,why=xpcall(function()
    if options.keep then return M.run(options) end
    local package=M.pick(options)
    local own=platform.packaged and path.absolute(b.root):lower()==path.absolute(launch_files.folder(path.join(package.folder,'host'))):lower()
    if own then M.intact(package)
    elseif launch_files.has(path.join(package.folder,'host')) then
      M.intact(package,'launch/') -- 大的檔換過去之後由它自己比對
      return M.from_package(package,options)
    elseif platform.packaged then fail('要開的是舊的發佈包，不能從別的包裡開。','從 repo 根目錄執行 scripts/omfre_play.lua。')
    elseif M.host(package) then say('提醒：這個發佈包比較舊，沒有自帶開局用的檔，會用工作目錄現在的腳本與名單。') end
    return M.run(options)
  end,function(e) return type(e)=='string' and not e:match('^[^\n]-%.lua:%d+:') and e or debug.traceback(tostring(e)) end)
  if not ok then io.stderr:write('\n'..tostring(why)..'\n');os.exit(1,true) end
  if math.type(why)=='integer' then os.exit(why,true) end
  if why~='kept' then say('都收乾淨了。') end
end
return M
