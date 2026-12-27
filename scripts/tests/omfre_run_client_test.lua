local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local client=require('omfre_run_client')

local rest,exe,default=client.take_client_exe({'--port','1','--client-exe','D:/x/om.exe','--no-build'},function() end)
assert(table.concat(rest,' ')=='--port 1 --no-build' and exe:gsub('\\','/')=='D:/x/om.exe' and not default)
rest,exe,default=client.take_client_exe({},function() end)
assert(default and exe:gsub('\\','/'):match('omfre/target/release/om%-client%.exe$'))

local extra=select(5,client.take_client_exe({'--offscreen','--client-arg','-om-x=1'},function() end))
assert(table.concat(extra,' ')=='-om-offscreen -om-x=1')
assert(not pcall(client.take_client_exe,{'--client-arg','x'},function() end))
assert(not pcall(client.take_client_exe,{'--client-arg','-om-fps-cap=120'},function() end),'這樣給不會生效，要擋下')
assert(table.concat(client.default_frame_cap({'--port','1'}),' ')=='--port 1 --frame-cap 120')
assert(table.concat(client.default_frame_cap({'--frame-cap','60'}),' ')=='--frame-cap 60')
-- 分離啟動要把上限傳給玩家那邊。
do
  local split=require('run_moba_split_local')
  local options=split.options(client.default_frame_cap({}))
  assert(tostring(options.frame_cap)=='120')
end

local out=table.concat(client.arguments({'D:/omoba/omfue/om.uproject','/Game/Map/Main','-game','-om-player=1','-d3d11',
  '-ResX=1280','-ResY=720','-abslog=D:/a b/ue-p1.log','-UserDir=D:/u','-ExecCmds=t.MaxFPS 60, r.SetRes 1280x720w',
  '-corelimit=8','-RenderOffScreen','-om-autopilot=lane'}),'\n')
assert(out=='-om-window=1280x720\n-om-player=1\n-om-log=D:/a b/ue-p1.log\n-om-user-dir=D:/u\n-om-fps-cap=60\n-om-worker-hint=8\n-om-offscreen\n-om-autopilot=lane',out)
assert(not pcall(client.arguments,{'-SomethingNew'}))

-- 內容不同的執行檔不能啟動，連計畫檔都不能改。
local checked
local ok=pcall(client.apply,{content_hash='aa',clients={},output='不存在'},'D:/x/om.exe',{},{artifacts={
  stage_binaries=function(_,files) return {files={[files[1].name]='copy'}} end,
  content_hash=function() return 'bb' end,
  verify_content=function(roles,expected) checked=roles[1].file..expected;error('content') end}})
assert(not ok and checked=='copyaa')
-- 發佈包：在原地執行，不複製、不傳開發目錄。
do
  local path=require('_bootstrap').lib('path')
  local folder=path.join(require('_bootstrap').root,'target','tests','omfre-packaged-'..os.time()..'-'..math.random(0,99999))
  path.mkdir_p(path.join(folder,'Windows'))
  assert(not pcall(client.take_client_exe,{'--packaged-game',folder},function() end))
  path.write(path.join(folder,'Windows','om-client.exe'),'x');path.write(path.join(folder,'Windows',client.PACKAGE),'x')
  local _,packaged,default=client.take_client_exe({'--packaged-game',folder},function() end)
  assert(client.is_packaged(packaged) and not default)
  local plan={content_hash='aa',output=folder,clients={{unreal={args={'-om-player=1'},env={}}}}}
  client.apply(plan,packaged,{},{artifacts={stage_binaries=function() error('不該複製') end,content_hash=function() return 'aa' end,verify_content=function() end}})
  local spec=plan.clients[1].unreal
  assert(spec.exe==packaged and table.concat(spec.args,' ')=='-om-player=1')
end
-- 開局時記下當時的套件版本；舊執行檔不認得參數、或還沒有版本時照舊。
do
  local packages={current=function() return {name='1-aa',file='D:/v/1-aa/omfre-windows.omp'} end}
  local function args(knows,current,extra) return client.asset_args('x.exe',extra,{knows=function() return knows end,packages=current or packages}) end
  assert(args(true)[2]=='-om-assets-file=D:/v/1-aa/omfre-windows.omp')
  assert(#args(true,nil,{'-om-assets-file=D:/mine.omp'})==1)
  assert(#args(false)==1 and #args(true,{current=function() end})==1)
end
-- 選角：只換掉前端那個程序，做完或失敗都要還原。
do
  local spawned
  local process={spawn_owned=function(program,args,opts) spawned={program,table.concat(args,' '),opts.cwd} end}
  local spawn=process.spawn_owned
  local options={selection_smoke_hero='x'}
  local artifacts={stage_binaries=function(_,files) return {files={[files[1].name]='copy.exe'}} end}
  local function select(body,extra) return pcall(client.interactive_select,{interactive_select=body},options,'D:/x/om.exe',extra,process,nil,{artifacts=artifacts,knows=function() return false end}) end
  assert(select(function(_,editor,p)
    local snapshot=require('ue_run_snapshot').prepare()
    p.spawn_owned('server.exe',{'-game'},{cwd='keep'})
    assert(spawned[2]=='-game' and spawned[3]=='keep','選角服務要原樣啟動')
    p.spawn_owned(editor,{snapshot.uproject,'-game','-om-hero-selection','-ResX=1280','-ResY=720'},{cwd='ue'})
  end,{'-om-offscreen'}))
  assert(spawned[1]=='copy.exe' and spawned[2]:match('^%-om%-window=1280x720 %-om%-hero%-selection %-om%-root=.* %-om%-offscreen$'),spawned[2])
  assert(process.spawn_owned==spawn and package.loaded['ue_run_snapshot']==nil)
  assert(not select(function() error('取消') end) and process.spawn_owned==spawn)
  options.selection_smoke_hero=nil
  assert(not select(function() end,{'-om-offscreen'}),'離屏沒有人能點')
end
-- 選角視窗留到對局的載入畫面出現：結果檔寫完整才算選完，不管怎麼結束都收得掉。
do
  local b=require('_bootstrap')
  local path=b.lib('path')
  local output=path.join(b.root,'target','omfre-hold-test-'..os.time()..'-'..math.random(0,99999))
  local dir=path.mkdir_p(output..'-selection')
  local result=path.join(dir,'finalized-reply.json')
  local alive,stops,spawned
  local exit_file=path.join(dir,'exit.json')
  local session={spawn=function(label,spec,directory)
    assert(label=='selection' and directory==path.join(dir,'process-selection'));alive,spawned=true,spec.args;os.remove(exit_file)
    return {child={pid=7,creation_token='9'},exit_file=exit_file} end}
  local process={spawn_owned=function(_,args) alive,spawned=true,args;return 7,{pid=7,creation_token='9'} end,
    owned_alive=function() return alive end,stop_owned=function() stops=stops+1;alive=false end,wait_owned=function() return not alive end}
  local artifacts={stage_binaries=function(_,files) return {files={[files[1].name]='copy.exe'}} end,content_hash=function() return 'h' end,verify_content=function() end}
  local function select(body,knows,file)
    stops=0
    return pcall(client.interactive_select,{interactive_select=function(_,exe,p)
      local _,record=p.spawn_owned(exe,{'-om-hero-selection','-om-selection-result='..(file or result)},{})
      body(p,record)
    end},{output=output},'D:/x/om.exe',{},process,nil,{artifacts=artifacts,session=session,knows=function() return knows~=false end})
  end
  local function has(args,text) for _,value in ipairs(args) do if value:find(text,1,true)==1 then return value:sub(#text+1) end end end
  local ok,hold=select(function(p,record)
    assert(p.owned_alive(record),'還沒定案')
    path.write(result,'{"selection":{"final',true);assert(p.owned_alive(record),'寫到一半不算')
    path.write(result,'{"selection":{"finalized":false}}',true);assert(p.owned_alive(record),'沒定案不算')
    path.write(result,'{"selection":{"finalized":true}}',true)
    assert(not p.owned_alive(record) and p.wait_owned(record,1),'定案就往下走')
  end)
  assert(ok and alive and stops==0 and hold.file==has(spawned,'-om-selection-hold='),tostring(hold))
  local plan=client.apply({output=dir,content_hash='h',clients={{unreal={args={},env={}}}}},'D:/x/om.exe',{},{artifacts=artifacts},hold)
  assert(has(plan.clients[1].unreal.args,'-om-loading-shown=')==hold.file)
  hold.finish();assert(stops==1 and not alive);hold.finish();assert(stops==1,'只收一次')
  -- 定案後檢查沒過：那個還開著的視窗也要收掉。
  ok=select(function() error('內容不符') end);assert(not ok and stops==1 and not alive)
  -- 等待中關掉視窗：非 0 離開而且對局的載入畫面還沒出現，就取消開局；只丟一次，之後的收尾不受影響。
  ok,hold=select(function() end);assert(ok)
  local slept=0
  local p,t=hold.guard(process,{sleep_ms=function() slept=slept+1 end,monotonic_ms=function() return 5 end})
  t.sleep_ms(1);assert(slept==1 and t.monotonic_ms()==5 and p.owned_alive({pid=1}))
  path.write(exit_file,'{"exit_code":0}',true);t.sleep_ms(1);assert(slept==2 and not hold.cancelled,'正常結束照常開局')
  path.write(exit_file,'{"exit_co',true);t.sleep_ms(1) -- 寫到一半
  path.write(hold.file,'',true);path.write(exit_file,'{"exit_code":1}',true);t.sleep_ms(1);assert(not hold.cancelled,'已經換手')
  os.remove(hold.file);alive=false
  local fine,why=pcall(p.spawn_owned,'server',{},{});assert(not fine and why==client.CANCELLED and hold.cancelled)
  assert(p.owned_alive({pid=1})==false and p.wait_owned({pid=1}));t.sleep_ms(1)
  hold.finish();assert(stops==0)
  -- 玩家先關掉視窗，或執行檔不認得、或多人選角：照舊。
  ok,hold=select(function() alive=false end);assert(ok);hold.finish();assert(stops==0)
  ok,hold=select(function() end,false);assert(ok and hold==nil and not has(spawned,'-om-selection-hold='))
  ok,hold=select(function() end,true,path.join(dir,'player-1','finalized-reply.json'));assert(ok and hold==nil and not has(spawned,'-om-selection-hold='))
  for name in require('lfs').dir(dir) do if name~='.' and name~='..' then os.remove(path.join(dir,name)) end end
  require('lfs').rmdir(dir)
end
do -- 共用建置的用戶端落後哪些提交
  local b=require('_bootstrap');local path=b.lib('path')
  local shared=path.join(b.root,'omfre','target','release','om-client.exe')
  -- game：遊戲程式（client）的新提交；engine：引擎（omfre）的。
  local function note(exe,game,engine,root)
    root=root or path.join(b.root,'target','split-src')
    local function read()
      return path.join(root,'client','crates','om-game','src','main.rs')..' '..path.join(root,'omfre','crates','om-render','src','lib.rs')
    end
    return client.build_note(exe,{read=read,commit=function(_,name) return name=='client' and '1234567890ab' or 'fedcba098765' end,run=function(_,args)
      local is_game=args[2]==path.join(b.root,'client');assert(is_game or args[2]==path.join(b.root,'omfre'))
      assert(args[5]==(is_game and '1234567890ab' or 'fedcba098765')..'..HEAD');if not game then error('沒有 git') end return {stdout=is_game and game or engine or ''} end})
  end
  assert(#note('D:/x/om-client.exe','a 甲\n')==0,'別的執行檔不說')
  assert(#note(shared,'a 甲\n','',b.root)==0,'直接在工作樹建置時不能誤報舊快照的提交')
  local lines=note(shared:gsub('\\','/'),'');assert(#lines==1 and lines[1]:find('client 12345678、omfre fedcba09',1,true) and not lines[1]:find('不在裡面',1,true))
  lines=note(shared,'a 甲\r\nb 乙\n');assert(#lines==3 and lines[1]:find('2 個',1,true) and lines[3]:find('b 乙',1,true))
  lines=note(shared,('a 甲\n'):rep(8));assert(#lines==7 and lines[7]:find('3 個',1,true))
  lines=note(shared,'a 甲\n','b 乙\n');assert(#lines==3 and lines[2]:find('client a 甲',1,true) and lines[3]:find('omfre b 乙',1,true))
  lines=note(shared,'','b 乙\n');assert(#lines==2 and lines[1]:find('1 個',1,true))
  assert(#note(shared)==0,'查不到不影響開局')
end
-- 快照裡的 omfue 設定來自已提交的版本，不是工作目錄；內容相同（只差換行）就不改寫。
do
  local path=require('_bootstrap').lib('path')
  local root=path.join(require('_bootstrap').root,'target','omfre-mirror-test-'..os.time()..'-'..math.random(0,99999))
  local committed={['Config/DefaultGame.ini']='[a]\nb=1\n',['Content/Omoba/UI/t.json']='{"committed":true}'}
  local game_dir,seen=path.join(require('_bootstrap').root,'client'),nil
  local fake={run=function(_,args)
    local line=table.concat(args,' ')
    if args[2]==game_dir and line:find('read%-tree') then seen=args[#args] end
    if args[2]==game_dir and line:find('rev%-parse') then return {stdout=('cd'):rep(20)..'\n'} end
    if line:find('rev%-parse') then return {stdout=(line:find('omfue',1,true) and 'fe' or 'ab'):rep(20)..'\n'} end
    if line:find('ls%-tree') then return {stdout='Content/Omoba/UI/t.json\nContent/Omoba/UI/t.png\n'} end
    local file=line:match(' show %x+:(.+)$')
    return {stdout=file and assert(committed[file],file) or ''}
  end}
  local function mirror() return require('omfre_run_client').mirror_source(path.join(root,'snap'),fake) end
  assert(mirror()==('ab'):rep(20))
  assert(seen==('cd'):rep(20),'遊戲程式要取 client 倉庫已提交的版本')
  assert(path.read(path.join(root,'snap')..'.client-commit'):match('%x+')==('cd'):rep(20))
  local ini=path.join(root,'snap','omfue','Config','DefaultGame.ini')
  assert(path.read(ini,true)==committed['Config/DefaultGame.ini'],'設定要來自提交')
  assert(path.read(path.join(root,'snap','omfue','Content','Omoba','UI','t.json'),true)=='{"committed":true}')
  assert(not path.is_file(path.join(root,'snap','omfue','Content','Omoba','UI','t.png')))
  assert(path.read(path.join(root,'snap')..'.omfue-commit'):match('%x+')==('fe'):rep(20))
  path.write(ini,'[a]\r\nb=1\r\n',true,true);mirror()
  assert(path.read(ini,true)=='[a]\r\nb=1\r\n','只差換行不改寫')
  path.write(ini,'[a]\nb=2\n',true,true);mirror()
  assert(path.read(ini,true)==committed['Config/DefaultGame.ini'],'內容不同要換回提交的')
  -- 副本的資料夾是連結時不寫，連到的檔案原封不動。
  local real,linked=path.join(root,'real'),path.join(root,'linked')
  path.write(path.join(real,'Config','DefaultGame.ini'),'別人沒提交的',true);path.mkdir_p(linked)
  local link=path.join(linked,'omfue')
  if require('_bootstrap').lib('platform').is_windows then
    os.execute(('mklink /J "%s" "%s" >nul'):format((link:gsub('/','\\')),(real:gsub('/','\\'))))
  else os.execute(('ln -s "%s" "%s"'):format(real,link)) end
  assert(require('lfs').symlinkattributes(link,'mode')=='link','連結沒建成')
  local ok,why=pcall(require('omfre_run_client').mirror_source,linked,fake)
  assert(not ok and tostring(why):find('是連結',1,true),why)
  assert(path.read(path.join(real,'Config','DefaultGame.ini'),true)=='別人沒提交的')
  require('lfs').rmdir(link);assert(path.is_file(path.join(real,'Config','DefaultGame.ini')))
  os.remove(path.join(real,'Config','DefaultGame.ini'))
  for _,f in ipairs{ini,path.join(root,'snap','omfue','Content','Omoba','UI','t.json'),path.join(root,'snap')..'.omfue-commit',path.join(root,'snap')..'.omfre-commit',path.join(root,'snap')..'.client-commit'} do os.remove(f) end
end
print('omfre_run_client_test ok')
