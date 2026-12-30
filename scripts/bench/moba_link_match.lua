-- 真的後端＋真的玩家端執行期（沒有畫面），中間隔著會數封包的轉送器：量封包規則、延遲與副本是否一致。
--   tools\lua\lua.exe scripts/bench/moba_link_match.lua --out 目錄 --bin 後端目錄 --client 玩家端執行檔 --lab 轉送器
--       [--units N] [--seconds N] [--delay ms] [--jitter ms] [--loss %] [--port N] [--scene battle] [--recipe 檔] [--fault tick] [--extra 字串]
-- 結果：relay.csv（毫秒,玩家,方向 0 上 1 下,位元組,是否丟掉）、server.log、client-*.log、evidence/。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,toml=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('toml')
local o={units=500,seconds=50,delay=0,jitter=0,loss=0,port=43900,scene='battle'}
for i=1,#arg,2 do o[arg[i]:sub(3)]=tonumber(arg[i+1]) or arg[i+1] end
local dir=path.absolute(assert(o.out,'要給 --out'),b.root)
assert(not path.exists(dir),'輸出目錄已經存在：'..dir)
local bin=path.absolute(assert(o.bin),b.root)
local scripts=path.absolute(o.scripts or 'scripts/target/release',b.root)
local value=assert(loadfile(path.absolute(o.recipe or 'scripts/bench/moba_crowd_match.lua',b.root)))({units=o.units,scene=o.scene,bots=o.bots,extra=o.extra})
-- 兩位真人：一隊一位，其餘是機器人。
local humans={}
for _,player in ipairs(value.players) do
  if not humans[player.team_id] then humans[player.team_id]=player;player.bot=false end
end
local text=toml.update_sections(path.read(path.join(b.root,'omb/game.toml')),{
  {path={'server'},fields=require('export_moba_role_plan').server_fields(value)..table.concat({'STEP_FPS=60','SPEED_MULT=1',
    'STORY="FOG_2TEAM_DEMO"','SELECTIVE_LOCKSTEP_SHADOW=false','SELECTIVE_LOCKSTEP_DOGFOOD=false','MATCH_SEED=1228',
    'SERVER_IP="127.0.0.1"','SERVER_PORT="'..(o.port+1)..'"'},'\n')..'\n'},
  {path={'content'},fields='SCRIPTS_DIR='..json.encode(scripts)..'\nLUA_CONTENT=false\nLUA_HOT_RELOAD=false\n'}})
path.mkdir_p(dir)
path.write(path.join(dir,'game.toml'),text)
local env={OMB_GAME_TOML=path.join(dir,'game.toml'),OMB_STORY='FOG_2TEAM_DEMO',OMB_SCRIPTS_DIR=scripts,OMB_LUA_CONTENT='0',OMB_LUA_HOT_RELOAD='0',
  OMB_SCENE_PATH='',OMB_LUA_CONTENT_ROOT='',OMB_STORY_DATA_DIR='',OMB_REQUESTS_LOG=path.join(dir,'requests.log'),OM_ECS_WORKER_THREADS='8',RUST_LOG='info'}
local pids,exes={},{}
local function start(name,exe,args,extra)
  local e={} for k,v in pairs(env) do e[k]=v end for k,v in pairs(extra or {}) do e[k]=v end
  local pid=process.spawn(exe,args,{cwd=path.join(b.root,'omb'),env=e,stdout=path.join(dir,name..'.out'),stderr=path.join(dir,name..'.log')})
  pids[#pids+1]=pid;exes[pid]=exe;return pid
end
local server=start('server',path.join(bin,'omobab.exe'),{})
local function log(name) local t='' for _,s in ipairs{'.out','.log'} do local f=path.join(dir,name..s) if path.is_file(f) then t=t..path.read(f) end end return t end
process.poll_ready(server,30000,function() return log('server'):find('registry ready',1,true) end,'server')
start('relay',path.absolute(o.lab,b.root),{'relay','127.0.0.1:'..o.port,'127.0.0.1:'..(o.port+1),tostring(o.seconds),path.join(dir,'relay.csv'),tostring(o.delay),tostring(o.jitter),tostring(o.loss)})
local relay=pids[#pids]
for team,player in pairs(humans) do
  local fault=o.fault and tostring(o.fault) or nil
  start('client-'..team,path.absolute(o.client,b.root),{'--player-id',tostring(player.player_id),'--team',tostring(team),'--player-name','link'..team,
    '--server','127.0.0.1:'..o.port,'--presentation-bind','127.0.0.1:'..(o.port+1+team),'--presentation-hz','60','--test-mode',
    '--evidence-dir',path.join(dir,'evidence'),fault and '--fault-tick' or nil,fault})
  -- 代替畫面：收下每一份畫面資料，不時叫自己的英雄走一步，記下多久開始動。
  start('watch-'..team,path.absolute(o.lab,b.root),{'watch','127.0.0.1:'..(o.port+1+team),tostring(player.player_id),tostring(team),tostring(o.seconds-3),path.join(dir,'watch-'..team..'.csv')})
end
process.wait(relay,(o.seconds+10)*1000)
for i=#pids,1,-1 do pcall(process.stop,pids[i],exes[pids[i]]) end
print(dir)
