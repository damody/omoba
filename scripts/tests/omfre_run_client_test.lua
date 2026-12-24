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
  local folder=path.join(require('_bootstrap').root,'target','tests','omfre-packaged-'..os.time())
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
-- 選角：只換掉前端那個程序，做完或失敗都要還原。
do
  local spawned
  local process={spawn_owned=function(program,args,opts) spawned={program,table.concat(args,' '),opts.cwd} end}
  local spawn=process.spawn_owned
  local options={selection_smoke_hero='x'}
  local artifacts={stage_binaries=function(_,files) return {files={[files[1].name]='copy.exe'}} end}
  local function select(body,extra) return pcall(client.interactive_select,{interactive_select=body},options,'D:/x/om.exe',extra,process,nil,{artifacts=artifacts}) end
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
print('omfre_run_client_test ok')
