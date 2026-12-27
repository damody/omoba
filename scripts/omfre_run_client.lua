-- omfre 版啟動的共用部分：把 moba_role_launch 準備好的 UE 啟動參數換成 om-client 的。
-- 後端、client runtime、base_content 副本、內容雜湊檢查、機器鎖都沿用 moba_role_launch，兩個前端走同一套。
--
-- 傳給 om-client 的參數：`-om-*` 與 omfue 同名同義（隊伍、位址、autopilot、spotlight、截圖…），另外有
--   -om-window=寬x高  -om-fps-cap=N（0 為不限）  -om-log=檔案  -om-user-dir=目錄  -om-offscreen  -om-worker-hint=N
-- log 一律同時寫到標準輸出；檔名沿用 unreal-p<編號>.stdout.log，現有驗收腳本不用改就讀得到。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local M={}

-- 套件是 om-game，產出的執行檔叫 om-client。
-- 發佈包（omfre_release.lua）裡資產套件的檔名；om-client 旁邊有它就用它。
M.PACKAGE='omfre-windows.omp'
function M.is_packaged(exe) return path.is_file(path.join(path.parent(exe),M.PACKAGE)) end

M.CARGO={'build','--release','--manifest-path',path.join(b.root,'client','Cargo.toml'),'-p','om-game',
  '--target-dir',os.getenv('CARGO_TARGET_DIR') or path.join(b.root,'omfre','target')}

-- 把 omfre 已提交的版本放進原始碼快照的 omfre/，回傳 commit。別條線正在改的檔案不會混進來，建好的執行檔也不會馬上過期。
-- 用快照旁邊自己的 git index，不碰 omfre 共用的那份；只改寫有變的檔案，cargo 才能增量建置。
-- 快照裡的資料夾若是連到正式目錄的連結，寫進去會蓋掉別人沒提交的檔（2026-12-26 12:01 發生過），所以先擋下。
function M.mirror_source(snapshot,process)
  local lfs=require('lfs')
  for _,part in ipairs{'','/omfre','/client','/omfue','/omfue/Config','/omfue/Content','/omfue/Content/Omoba','/omfue/Content/Omoba/UI'} do
    if lfs.symlinkattributes(snapshot..part,'mode')=='link' then
      error(('原始碼副本的 %s 是連結，寫入會改到它指的正式檔案；請先拆掉連結，換成一般資料夾'):format(snapshot..part),0) end
  end
  local repo,tree=path.join(b.root,'omfre'),path.mkdir_p(path.join(snapshot,'omfre'))
  local env={GIT_INDEX_FILE=snapshot..'.omfre-index'}
  local function git(...) return process.run('git',{'-C',repo,'--work-tree='..tree,...},{cwd=b.root,env=env}).stdout end
  -- 整合打包要用凍結的那個提交，不是開編當下的最新版：OMFRE_COMMIT 指定；沒設就用 HEAD。
  local wanted=os.getenv('OMFRE_COMMIT')
  local commit=git('rev-parse','--verify',(wanted and wanted~='' and wanted or 'HEAD')..'^{commit}'):match('%x+')
  git('read-tree','--reset','-u',commit)
  -- 遊戲程式在自己的倉庫（client/），一樣只取已提交的版本：OMOBA_CLIENT_COMMIT 指定，沒設就用 HEAD。
  local game,asked=path.mkdir_p(path.join(snapshot,'client')),os.getenv('OMOBA_CLIENT_COMMIT')
  local game_env={GIT_INDEX_FILE=snapshot..'.client-index'}
  local function main_git(...) return process.run('git',{'-C',path.join(b.root,'client'),'--work-tree='..game,...},{cwd=b.root,env=game_env}).stdout end
  local game_commit=main_git('rev-parse','--verify',(asked and asked~='' and asked or 'HEAD')..'^{commit}'):match('%x+')
  main_git('read-tree','--reset','-u',game_commit)
  -- 前端建置要讀的 omfue 設定不在 split 的快照範圍內。從 omfue 已提交的版本取（協調者 2026-12-26，第四輪起），
  -- 工作目錄裡沒提交的不會進包；OMFUE_COMMIT 指定凍結的那個，沒設就用 HEAD。內容沒變就不改寫，免得每次重編。
  local fue=path.join(b.root,'omfue')
  local function ue(...) return process.run('git',{'-C',fue,...},{cwd=b.root}).stdout end
  local asked=os.getenv('OMFUE_COMMIT')
  local fue_commit=ue('rev-parse','--verify',(asked and asked~='' and asked or 'HEAD')..'^{commit}'):match('%x+')
  local files={'Config/DefaultGame.ini'}
  for name in ue('ls-tree','--name-only',fue_commit,'Content/Omoba/UI/'):gmatch('[^\r\n]+') do
    if name:match('%.json$') then files[#files+1]=name end
  end
  for _,file in ipairs(files) do
    local text,to=ue('show',fue_commit..':'..file),path.join(snapshot,'omfue',file)
    if not path.is_file(to) or path.read(to,true):gsub('\r\n','\n')~=text:gsub('\r\n','\n') then path.write(to,text,true,true) end
  end
  path.write(snapshot..'.omfue-commit',fue_commit..'\n',true)
  path.write(snapshot..'.omfre-commit',commit..'\n',true)
  path.write(snapshot..'.client-commit',game_commit..'\n',true)
  return commit
end

-- 快照裡的 omfre（或 client）是哪個提交。
function M.mirrored_commit(snapshot,name) return path.read(snapshot..'.'..(name or 'omfre')..'-commit'):match('%x+') end

-- 用共用正式建置的 om-client 開局時，說清楚它是哪個提交編的、之後主線又多了哪些會影響用戶端的提交。
-- 只提醒、不擋：主線幾乎隨時有新提交，擋下來大家都開不了局。查不到就不說。
function M.build_note(exe,deps)
  local slash=function(value) return (value:gsub('\\','/'):lower()) end
  local repo=path.join(b.root,'omfre')
  if slash(exe)~=slash(path.join(repo,'target','release','om-client.exe')) then return {} end
  local ok,lines=pcall(function()
    -- 本機建置與快照建置共用輸出位置。先核對 Cargo 列出的兩個來源，再讀快照版本。
    local snapshot=path.join(b.root,'target','split-src')
    local info=(deps and deps.read or path.read)(path.join(repo,'target','release','om-client.d'))
    local inputs=slash(info:gsub('\\ ',' '))
    if not inputs:find(slash(path.join(snapshot,'client','crates','om-game','src','main.rs')),1,true)
      or not inputs:find(slash(path.join(snapshot,'omfre','crates','om-render','src','lib.rs')),1,true) then
      return {}
    end
    local run=deps and deps.run or b.lib('process').run
    local out,newer,built={},{},{}
    for _,name in ipairs{'client','omfre'} do -- 遊戲程式與引擎是兩個倉庫
      local commit=(deps and deps.commit or M.mirrored_commit)(snapshot,name)
      local log=run('git',{'-C',path.join(b.root,name),'log','--format=%h %s',commit..'..HEAD','--','crates','Cargo.toml','Cargo.lock'},{cwd=b.root}).stdout
      for line in log:gmatch('[^\r\n]+') do newer[#newer+1]=name..' '..line end
      built[#built+1]=name..' '..commit:sub(1,8)
    end
    out[1]=('[match] 用戶端是 %s 編的'):format(table.concat(built,'、'))
    if #newer>0 then out[1]=out[1]..('；之後主線有 %d 個改到程式的提交不在裡面：'):format(#newer) end
    for i=1,math.min(#newer,5) do out[#out+1]='[match]   '..newer[i] end
    if #newer>5 then out[#out+1]=('[match]   …另外 %d 個'):format(#newer-5) end
    return out
  end)
  return ok and lines or {}
end

-- 從參數表取走 omfre 自己的參數，回傳其餘參數、執行檔的絕對路徑、是不是預設執行檔、建置目錄、多傳給 om-client 的參數。
-- `--client-exe 檔案`；`--packaged-game 資料夾` 用發佈包裡的執行檔與資產；`--offscreen` 不開視窗；`--client-arg -om-…` 原樣傳給 om-client，可重複。
-- 沒給時用 OMFRE_CLIENT_EXE，再來是 omfre 的 release 建置（OMFRE_TARGET_DIR 可換建置目錄）。
function M.take_client_exe(args,getenv)
  getenv=getenv or os.getenv
  local rest,extra,exe={},{},nil
  local i=1
  while i<=#args do
    if args[i]=='--client-exe' then i=i+1;exe=assert(args[i],'--client-exe 要給檔案路徑')
    elseif args[i]=='--packaged-game' then
      i=i+1
      local folder=path.absolute(assert(args[i],'--packaged-game 要給發佈包的資料夾'),b.root)
      if not path.is_file(path.join(folder,'om-client.exe')) then folder=path.join(folder,'Windows') end
      exe=path.join(folder,'om-client.exe')
      assert(path.is_file(exe) and M.is_packaged(exe),'--packaged-game 要給 omfre_release.lua 打出的資料夾：'..args[i])
    elseif args[i]=='--offscreen' then extra[#extra+1]='-om-offscreen'
    elseif args[i]=='--client-arg' then
      i=i+1
      extra[#extra+1]=assert((args[i] or ''):match('^%-om%-.+'),'--client-arg 要給 -om- 開頭的參數')
      -- om-client 重複的參數以先出現的為準，啟動腳本自己會先傳上限，這樣給不會生效。
      assert(not extra[#extra]:match('^%-om%-fps%-cap='),'幀率上限請用 --frame-cap N')
    else rest[#rest+1]=args[i] end
    i=i+1
  end
  local given=exe or getenv('OMFRE_CLIENT_EXE')
  if given=='' then given=nil end
  local target=getenv('OMFRE_TARGET_DIR')
  target=target and target~='' and path.absolute(target,b.root) or path.join(b.root,'omfre','target')
  return rest,given and path.absolute(given,b.root) or path.join(target,'release','om-client.exe'),given==nil,target,extra
end

-- 原始參數裡屬於前端的那幾個（take_client_exe 會拿走的），照原樣回傳。
function M.frontend_args(args)
  local out,i={},1
  while i<=#args do
    if args[i]=='--offscreen' then out[#out+1]=args[i]
    elseif args[i]=='--client-exe' or args[i]=='--packaged-game' or args[i]=='--client-arg' then
      out[#out+1]=args[i];i=i+1;out[#out+1]=args[i]
    end
    i=i+1
  end
  return out
end

-- 腳本拿走前端參數後會再啟動自己：受監督的那一次、以及每位英雄各一次。那幾次要拿回原來的前端參數。
function M.keep_frontend_args(process,script,original)
  original={table.unpack(original)}
  local supervise,run,frontend=process.supervise_workflow,process.run,M.frontend_args(original)
  function process.supervise_workflow(file) return supervise(file,original) end
  function process.run(exe,args,options)
    if args and args[1]==script then args={table.unpack(args)};table.move(frontend,1,#frontend,#args+1,args) end
    return run(exe,args,options)
  end
end

-- 沒指定 --frame-cap 時補上 120（驗收標準，使用者 2026-12-24 決定）；moba_role_launch 的預設 60 omfue 也在用，不改它。
function M.default_frame_cap(args)
  for _,value in ipairs(args) do if value=='--frame-cap' then return args end end
  args[#args+1]='--frame-cap';args[#args+1]='120'
  return args
end

-- 把 run_moba_split_local 的前端換成 om-client：玩家改由 omfre_run.lua 啟動；沒指定執行檔時，建置時一併從快照建 om-client。
function M.use_in_split(split,exe,default_exe,target,extra)
  split.enter_match=function(options,run)
    return M.enter_match(options,run,'omfre_run_split',exe)
  end
  local role_args=split.role_args
  function split.role_args(opts,role,...)
    local list=role_args(opts,role,...)
    if role~='server' then
      list[1]=path.join(b.root,'scripts','omfre_run.lua')
      for i,value in ipairs(list) do if value=='--packaged-game' then list[i]='--client-exe' end end
      for _,value in ipairs(extra) do table.insert(list,'--client-arg');table.insert(list,value) end
    end
    return list
  end
  if not default_exe then return end
  local mirror=split.mirror_sources
  function split.mirror_sources(root,snapshot)
    local copied=mirror(root,snapshot)
    print('[split-build] omfre '..M.mirror_source(snapshot,b.lib('process')):sub(1,7))
    return copied
  end
  local build_commands=split.build_commands
  function split.build_commands(opts,shadow,snapshot)
    local list=build_commands(opts,shadow,snapshot)
    if snapshot then
      list[#list+1]={exe='cargo',args={'build','--release','--manifest-path',path.join(snapshot,'client','Cargo.toml'),'-p','om-game','--target-dir',target}}
    end
    return list
  end
end

-- 登記這一局並定好連接埠（match_slots.lua）：可以同時開多場，不拿 live_match。要在 launch.prepare 之前呼叫。
-- 沒給 --port 時用自動配到的埠。對外開放給別台電腦連的主機仍用預設埠，別人才知道要連哪裡；被占就報錯。
-- exe 是前端執行檔；發佈包在原地執行，所以登記起來讓重打包的人查得到。
function M.enter_match(options,run,label,exe)
  local slots=require('match_slots')
  local joined=slots.join(b.root)
  if joined then options.cpu_share=joined.share return joined end
  local open=options.server_bind and options.server_bind~='127.0.0.1'
  local fixed=(options.port_given or open) and not options.connect
  local players={}
  if fixed then
    for _,player in ipairs(require('moba_role_launch').load_recipe({recipe=options.recipe,hero_selections={}}).players) do
      if player.bot==false then players[#players+1]=player.player_id end
    end
  end
  local slot=slots.acquire(b.root,{run=run,label=label,wait_seconds=options.wait_live_lock,
    uses=exe and M.is_packaged(exe) and {path.parent(exe)} or nil,
    port=fixed and math.tointeger(tonumber(options.port)) or nil,players=players})
  print(('[match] 這一場用 %d 起的連接埠，後端 %s'):format(slot.block,options.connect or slot.port))
  if exe then for _,line in ipairs(M.build_note(exe)) do print(line) end end
  options.cpu_share=slot.share
  if options.connect then options.presentation_port=slot.block -- 埠是遠端主機的；本機的畫面通道用自己的區段
  else options.port=slot.port end
  return slot
end

-- UE 專用、om-client 用不到的參數。
local DROP={'^/Game/','%.uproject$','^%-game$','^%-om%-networked$','^%-om%-presentation%-only$','^%-om%-native%-content$','^%-om%-own%-desktop$',
  '^%-d3d1[12]$','^%-noraytracing$','^%-windowed$','^%-nosplash$','^%-nop4$','^%-NoLiveCoding$','^%-AllowMultipleInstances$',
  '^%-sessionname=','^%-stdout$','^%-FullStdOutLogOutput$','^%-unattended$','^%-ForceRes$'}

function M.arguments(ue)
  local out,size={},{}
  for _,value in ipairs(ue) do
    local dropped=false
    for _,pattern in ipairs(DROP) do dropped=dropped or value:match(pattern)~=nil end
    local axis,pixels=value:match('^%-Res([XY])=(%d+)$')
    local log,user,cap,cores=value:match('^%-abslog=(.+)$'),value:match('^%-UserDir=(.+)$'),
      value:match('^%-ExecCmds=t%.MaxFPS (%d+)'),value:match('^%-corelimit=(%d+)$')
    if dropped then -- 不傳
    elseif value:match('^%-om%-') then out[#out+1]=value
    elseif axis then size[axis]=pixels
    elseif log then out[#out+1]='-om-log='..log
    elseif user then out[#out+1]='-om-user-dir='..user
    elseif cap then out[#out+1]='-om-fps-cap='..cap
    elseif cores then out[#out+1]='-om-worker-hint='..cores
    elseif value=='-RenderOffScreen' then out[#out+1]='-om-offscreen'
    else error('omfre_run_client 不認得 moba_role_launch 新加的 UE 參數，請決定要不要傳給 om-client：'..value,0) end
  end
  if size.X and size.Y then table.insert(out,1,('-om-window=%sx%s'):format(size.X,size.Y)) end
  return out
end

-- 執行檔認不認得某個參數：參數名會以字串留在執行檔裡。舊的發佈包沒有，就不要傳給它。
function M.knows(exe,name)
  local input=io.open(exe,'rb')
  if not input then return false end
  local text=input:read('a');input:close()
  return text:find(name,1,true)~=nil
end

-- 開發目錄的 om-client 要讀哪裡：omfre 目錄，加上現在這一版資產套件的固定路徑（omfre_packages.lua），
-- 開局後別人換新版也不影響這一局。舊的執行檔不認得這個參數，就照舊讀 omfre/target/packages。
-- 使用者自己用 --client-arg 指定了 -om-assets-file 時就不加（om-client 以先出現的為準）。
function M.asset_args(exe,extra,deps)
  local out={'-om-root='..path.join(b.root,'omfre')}
  for _,value in ipairs(extra or {}) do if value:match('^%-om%-assets%-file=') then return out end end
  local current=(deps and deps.packages or require('omfre_packages')).current(b.root,'windows')
  if current and (deps and deps.knows or M.knows)(exe,'assets-file') then out[2]='-om-assets-file='..current.file end
  return out,current
end

-- 選角定案後視窗先留著顯示載入畫面，等對局的視窗畫出載入畫面才關，中間不會沒有視窗（使用者試玩回饋，W7）。
-- 選角程序用 `-om-selection-hold=<檔案>`，對局的 om-client 用 `-om-loading-shown=<同一個檔案>`。
-- 回傳包好的 process 與 hold：結果檔寫完整時，對 moba_role_launch 來說選角程序就算結束了。
-- hold.finish() 收掉還留著的選角程序；對局不管怎麼結束都要呼叫。
-- 玩家在等待中關掉視窗：選角程式以非 0 結束，而且對局的載入畫面還沒出現。hold.guard 包過的 process 與 time 會在那之後
-- 第一次使用時丟出錯誤，讓啟動流程照平常的失敗收掉已經開的程序；hold.cancelled 是真的。
M.CANCELLED='玩家取消'
local function hold_window(process,time,session)
  local hold,proxy={},setmetatable({},{__index=process})
  local function is_held(record) return hold.record and record.pid==hold.record.pid and record.creation_token==hold.record.creation_token end
  local function decided()
    if hold.decided then return true end
    if not path.is_file(hold.result) then return false end
    -- 可能正在寫：讀得懂而且已定案才算。
    local ok,reply=pcall(json.read,hold.result)
    hold.decided=ok and type(reply)=='table' and type(reply.selection)=='table' and reply.selection.finalized==true
    return hold.decided
  end
  function proxy.owned_alive(record) return process.owned_alive(record) and not (is_held(record) and decided()) end
  function proxy.wait_owned(record,...) return is_held(record) and decided() or process.wait_owned(record,...) end
  function hold.spawn(program,args,opts)
    hold.entry=session.spawn('selection',{exe=program,args=args,cwd=opts.cwd,env=opts.env,stdout=opts.stdout,stderr=opts.stderr},
      path.join(path.parent(hold.result),'process-selection'),process,time,function() end)
    hold.record=hold.entry.child
    return hold.record.pid,hold.record
  end
  function hold.check()
    if hold.cancelled or not hold.entry or not path.is_file(hold.entry.exit_file) or path.exists(hold.file) then return end
    local ok,result=pcall(json.read,hold.entry.exit_file)
    if ok and result.exit_code~=0 then hold.cancelled=true;error(M.CANCELLED,0) end
  end
  function hold.guard(inner,clock)
    local p,t=setmetatable({},{__index=inner}),setmetatable({},{__index=clock})
    function p.owned_alive(record) hold.check();return inner.owned_alive(record) end
    function p.spawn_owned(...) hold.check();return inner.spawn_owned(...) end
    function t.sleep_ms(ms) hold.check();return clock.sleep_ms(ms) end
    return p,t
  end
  function hold.finish()
    local record=hold.record
    hold.record=nil
    if not record or not process.owned_alive(record) then return end
    process.stop_owned(record)
    assert(process.wait_owned(record,5000),'選角程序收不掉：'..record.pid)
  end
  return proxy,hold
end

-- 選角：流程與回覆檢查都是 moba_role_launch 的，只把它啟動的 UE 換成 om-client。執行檔同樣先複製再跑。
-- 沒有視窗時沒有人能點，一定要指定自動點選的英雄。
function M.interactive_select(launch,options,exe,extra,process,time,deps)
  extra=extra or {}
  for _,value in ipairs(extra) do
    assert(value~='-om-offscreen' or options.selection_smoke_hero,'離屏選角要用 --selection-smoke-hero 指定英雄')
  end
  local artifacts=deps and deps.artifacts or require('run_artifacts')
  local name,packaged=assert(exe:match('([^/\\]+)$')),M.is_packaged(exe)
  local staged=packaged and exe or artifacts.stage_binaries(b.root,{{name=name,source=exe}}).files[name]
  local snapshot=package.loaded['ue_run_snapshot']
  local proxy,hold=hold_window(process,time,deps and deps.session or require('moba_session_process'))
  local can_hold=(deps and deps.knows or M.knows)(staged,'selection-hold') and (deps and deps.knows or M.knows)(staged,'loading-shown')
  -- 不準備 UE 的執行副本；這兩個值只用來組出會被 M.arguments 丟掉的參數與工作目錄。
  package.loaded['ue_run_snapshot']={prepare=function() return {uproject='om.uproject',project_dir=b.root} end}
  proxy.spawn_owned=function(program,args,opts)
    if program==staged then
      local result
      for _,value in ipairs(args) do result=result or value:match('^%-om%-selection%-result=(.+)$') end
      args=M.arguments(args)
      if not packaged then local assets=M.asset_args(staged,extra,deps);table.move(assets,1,#assets,#args+1,args) end
      table.move(extra,1,#extra,#args+1,args)
      opts.cwd=b.root
      -- 多人共用的選角維持原樣：那裡每個座位的結果檔在自己的子資料夾。
      if can_hold and result and path.parent(result)==path.absolute(options.output,b.root)..'-selection' then
        hold.result,hold.file=result,path.join(path.parent(result),'loading-shown')
        assert(not path.exists(hold.file),'選角資料夾不是新的：'..hold.file)
        args[#args+1]='-om-selection-hold='..hold.file
        return hold.spawn(program,args,opts)
      end
    end
    return process.spawn_owned(program,args,opts)
  end
  local ok,err=pcall(launch.interactive_select,options,staged,proxy,time)
  package.loaded['ue_run_snapshot']=snapshot
  if not ok then
    local stopped,why=pcall(hold.finish)
    error(tostring(err)..(stopped and '' or '\n'..tostring(why)),0)
  end
  return hold.record and hold or nil
end

-- 把準備好的計畫改成啟動 om-client，並重寫 launch-plan.json。
-- 執行檔先複製再跑（E125），原始碼比它新或內容雜湊與後端不同就拒絕（E190、E125）。
function M.apply(plan,exe,extra,deps,hold)
  local artifacts=deps and deps.artifacts or require('run_artifacts')
  local name=assert(exe:match('([^/\\]+)$'))
  -- 發佈包是固定的一份，直接在原地執行，也不和現在的原始碼比新舊；內容雜湊還是要相同。
  local packaged=M.is_packaged(exe)
  local staged=packaged and exe or artifacts.stage_binaries(b.root,{{name=name,source=exe}}).files[name]
  assert(artifacts.content_hash(staged),'om-client 沒有內容雜湊標記，無法確認和後端是同一份內容：'..exe)
  artifacts.verify_content({{role='om-client',file=staged}},plan.content_hash)
  plan.packaged_game=staged
  plan.renderer='omfre'
  local assets,version={},nil
  if not packaged then assets,version=M.asset_args(staged,extra,deps) end
  plan.assets_version=version and version.name or nil
  for _,client in ipairs(plan.clients) do
    local spec=client.unreal
    spec.args=M.arguments(spec.args)
    -- 執行檔可能是從原始碼快照建的；資產套件與工具都在真正的 omfre 目錄。
    table.move(assets,1,#assets,#spec.args+1,spec.args)
    table.move(extra or {},1,#(extra or {}),#spec.args+1,spec.args)
    if hold then spec.args[#spec.args+1]='-om-loading-shown='..hold.file end
    spec.exe,spec.cwd=staged,b.root
    spec.env.UE_SKIP_UBT_SDK_SETUP=nil
  end
  path.write(path.join(plan.output,'launch-plan.json'),json.encode(plan),true)
  return plan
end

return M
