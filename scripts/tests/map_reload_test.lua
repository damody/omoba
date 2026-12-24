-- map_reload.lua：參數、匯出工具何時重建、環境變數只給啟動的命令；run_artifacts 的地圖來源例外。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')
local reload,artifacts=require('map_reload'),require('run_artifacts')

local options=reload.options({'--out','x.json','--','scripts/omfre_run.lua','--no-build'})
assert(options.out=='x.json' and options.build and #options.command==2 and options.command[2]=='--no-build')
assert(not pcall(reload.options,{'--'}) and not pcall(reload.options,{'--map','x'}))

local root=path.join(b.root,'target',('map-reload-test-%d-%d'):format(os.time(),math.random(0,999999)))
local real=os.getenv
os.getenv=function(name) if name=='CARGO_TARGET_DIR' then return root end;return real(name) end
local exe=path.join(root,'release','examples','export_moba_maps.exe')
local built,launched=0,nil
local deps={log=function() end,stale=function() return {} end,
  run=function(program,args)
    if program=='cargo' then built=built+1;path.write(exe,'fake',true);return {exit_code=0} end
    assert(program==exe and args[1]:find('lua_data',1,true));path.write(args[2],'{}');return {exit_code=0,stdout='abc123\n'}
  end,
  launch=function(_,args,opts) launched={args=args,opts=opts};return {exit_code=3} end}
local function run(args) return reload.run(reload.options(args),deps) end
assert(not pcall(run,{'--no-build','--out',path.join(root,'a.json')}),'沒建過又不准建')
assert(run({'--out',path.join(root,'b.json')})==0 and built==1 and not launched)
local code,out=run({'--out',path.join(root,'c.json'),'--','scripts/omfre_run.lua'})
assert(code==3 and built==1 and launched.args[1]=='scripts/omfre_run.lua' and launched.opts.env.OMB_DEV_MAP==out)
-- 改 Lua 內容不必重建匯出工具，改它的程式才要。
deps.stale=function() return {{file='D:\\omoba\\scripts\\lua_data\\templates\\moba_maps.lua'}} end
run({'--out',path.join(root,'d.json')});assert(built==1)
deps.stale=function() return {{file='D:/omoba/omoba-template-ids/src/lua_content.rs'}} end
run({'--out',path.join(root,'e.json')});assert(built==2)
deps.stale=function() return {} end
deps.run=function() return {exit_code=1,stderr='lane crosses terrain'} end
local ok,problem=pcall(run,{'--out',path.join(root,'f.json')})
assert(not ok and problem:find('lane crosses terrain',1,true))
os.getenv=real

-- 真的從命令列啟動一個子程序，環境變數與結束碼要傳得到。匯出工具用改名的 lua.exe 代替：
-- 它的第一個參數是 --lua-root，正好拿來指定要執行的腳本。
local real_target=path.join(root,'real')
local examples=path.join(real_target,'release','examples')
local lua=b.lib('platform').lua_executable
path.write(path.join(examples,'export_moba_maps.exe'),path.read(lua,true),false,true)
path.write(path.join(examples,'lua54.dll'),path.read(path.join(b.root,'tools','lua','lua54.dll'),true),false,true)
local exporter,child,real_out=path.join(root,'exporter.lua'),path.join(root,'child.lua'),path.join(root,'real.json')
path.write(exporter,'io.open(arg[1],"wb"):close() print("abc123")\n',true)
path.write(child,'io.write(os.getenv("OMB_DEV_MAP") or "")\nos.exit(7)\n',true)
local shown=b.lib('process').run(lua,{'scripts/map_reload.lua','--no-build','--lua-root',exporter,'--out',real_out,'--',child},
  {cwd=b.root,check=false,env={CARGO_TARGET_DIR=real_target}})
assert(shown.exit_code==7,shown.stderr)
assert(path.read(real_out..'.log',true)==path.absolute(real_out,b.root))

-- 開發地圖只放過地圖來源；沒設環境變數時一樣會擋。
local binary=path.join(root,'game.exe')
path.write(binary,'x',true)
local function source(name) local file=path.join(root,'scripts','lua_data','templates',name);path.write(file,'x',true);return file end
local map,hero=source('moba_maps.lua'),source('heroes.lua')
path.write(path.join(root,'game.d'),binary..': '..map..' '..hero..'\n',true)
local lfs=require('lfs')
lfs.touch(binary,1000,1000)
local function stale(value) return #artifacts.stale_sources(binary,{getenv=function(name) return name=='OMB_DEV_MAP' and value or nil end}) end
assert(stale(nil)==2 and stale('')==2 and stale('x.json')==1)
assert(artifacts.is_map_source('D:\\omoba\\scripts\\lua_data\\templates\\nobu_map.lua') and not artifacts.is_map_source('x/nobu_neutrals.lua'))
print('map_reload: 4 groups passed')
