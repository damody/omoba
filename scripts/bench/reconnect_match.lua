-- 斷線重連與電腦代打的實測：真的後端與真的連線程式，信長圖，入場憑證和配對局相同。
--   tools\lua\lua.exe scripts\bench\reconnect_match.lua --out 新目錄 [--case kill|cut|quick] [--away 秒，斷線多久 30] [--port N] [--brain v2，改用行為樹機器人]
--       [--server 檔] [--client 檔] [--sink 檔] [--scripts base_content.dll]
-- kill：強制結束 1 號的連線程式，等電腦接手，過 AWAY 秒用同一張憑證重開，等於遊戲當掉後再打開。
-- quick：強制結束後 3 秒就重開，看多久回到場上；這段時間電腦不該接手。
-- cut：1 號的網路整段不通 AWAY 秒，兩個方向的封包都丟掉，再恢復；程式都沒關，等於拔網路線。
-- 2 號隊友的畫面資料錄在 目錄/screen-2.omenv，前端用 -om-replay= 可以重看或截圖。
-- 結果印在畫面並寫到 目錄/report.txt；不合格時離開碼 1。憑證只在這個目錄，測完就刪。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,toml,time=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('toml'),b.lib('time')
local o={case='kill',away=30,port=44300,fps=30}
for i=1,#arg,2 do
  local key=assert(arg[i]:match('^%-%-(%w+)$'),'看不懂的參數：'..arg[i])
  o[key]=tonumber(arg[i+1]) or assert(arg[i+1],arg[i]..' 後面要給值')
end
assert(o.case=='kill' or o.case=='cut' or o.case=='quick','--case 只有 kill、cut 與 quick')
local dir=path.absolute(assert(o.out,'要給 --out'),b.root)
assert(not path.exists(dir),'輸出目錄已經存在：'..dir)
path.mkdir_p(dir)
local function exe(given,usual,name)
  local to=path.join(dir,name)
  path.write(to,path.read(path.absolute(given or usual,b.root),true),false,true)
  return to
end
local server=exe(o.server,'omb/target/release/omobab.exe','omobab.exe')
local client=exe(o.client,'omoba-client-runtime/target/release/omoba-client-runtime.exe','client.exe')
local proxy=o.case=='cut' and exe(o.proxy,'omoba-netem-proxy/target/release/omoba-netem-proxy.exe','netem.exe')
local sink=exe(o.sink,'omoba-client-runtime/target/release/omoba-renderer-sink.exe','sink.exe')

local plan=dofile(path.join(b.root,'scripts/lua_data/moba_role_match.lua'))
if o.brain then plan.bot_ai={version=o.brain} end
local humans={}
for _,player in ipairs(plan.players) do
  if player.player_id==1 or player.player_id==2 or player.player_id==6 then player.bot=false;humans[#humans+1]=player end
end
assert(#humans==3,'配方裡要有 1、2、6 號')
local staged=require('run_artifacts').stage_base_content(b.root,dir,nil,'release',o.scripts and path.absolute(o.scripts,b.root) or nil)
local text=toml.update_sections(path.read(path.join(b.root,'omb/game.toml')),{
  {path={'server'},fields=require('export_moba_role_plan').server_fields(plan)..table.concat({'STEP_FPS='..o.fps,'SPEED_MULT=1',
    'STORY="FOG_2TEAM_DEMO"','SELECTIVE_LOCKSTEP_SHADOW=false','SELECTIVE_LOCKSTEP_DOGFOOD=false','MATCH_SEED=1230',
    'SERVER_IP="127.0.0.1"','SERVER_PORT="'..o.port..'"'},'\n')..'\n'},
  {path={'content'},fields='SCRIPTS_DIR='..json.encode(staged.scripts_dir)..'\nDLL_PATH='..json.encode(staged.dll)..'\nLUA_CONTENT=false\nLUA_HOT_RELOAD=false\n'}})
path.write(path.join(dir,'game.toml'),text)

math.randomseed(os.time())
local tickets={}
for _,player in ipairs(humans) do
  local digits={}
  for i=1,64 do digits[i]=('%x'):format(math.random(0,15)) end
  tickets[tostring(player.player_id)]=table.concat(digits)
end
local host_file=path.join(dir,'match-host.json')
path.write(host_file,json.encode({schema_version=1,tickets=tickets,result=path.join(dir,'result.json'),wait_seconds=60}))
local env={OMB_GAME_TOML=path.join(dir,'game.toml'),OMB_STORY='FOG_2TEAM_DEMO',OMB_SCRIPTS_DIR=staged.scripts_dir,OMB_DLL_PATH=staged.dll,
  OMB_LUA_CONTENT='0',OMB_LUA_HOT_RELOAD='0',OMB_SCENE_PATH='',OMB_LUA_CONTENT_ROOT='',OMB_STORY_DATA_DIR='',OMB_REQUESTS_LOG=path.join(dir,'requests.log')}

local running={}
local function start(name,file,args,extra)
  local e={} for k,v in pairs(env) do e[k]=v end for k,v in pairs(extra or {}) do e[k]=v end
  local pid=process.spawn(file,args,{cwd=path.join(b.root,'omb'),env=e,stdout=path.join(dir,name..'.out'),stderr=path.join(dir,name..'.log')})
  running[name]={pid,file}
  return pid
end
local function stop(name)
  local one=running[name]
  running[name]=nil
  if one then pcall(process.stop,one[1],one[2]) end
end
local function text_of(name)
  local out=''
  for _,s in ipairs{'.out','.log'} do local f=path.join(dir,name..s);if path.is_file(f) then out=out..path.read(f) end end
  return out
end
-- 等到 NAME 的輸出裡第 COUNT 次出現 WHAT；回傳等了幾秒。
local function heard(name,what,seconds,count)
  local from=time.monotonic_ms()
  while time.monotonic_ms()-from<seconds*1000 do
    local _,found=text_of(name):gsub(what:gsub('%p','%%%0'),'')
    if found>=(count or 1) then return (time.monotonic_ms()-from)/1000 end
    time.sleep_ms(50)
  end
end

local BACK='client-runtime ready player_id=1'
local CUT_MS=35000 -- 進場約十幾秒，再打一下才斷
local rows,good={},true
-- 第 AFTER 格之後 1 號收到的指令，各幾次；以及最後看到第幾格。
local KINDS={[2]='MoveTo',[3]='AttackTarget',[4]='CastAbility',[8]='ItemUse',[10]='UpgradeAbility',[11]='AttackMove',[17]='ItemBuy',[19]='Recall',[20]='HoldPosition',[21]='Stop',[22]='SummonerCast'}
local function orders(after)
  local count,most={},after
  local file=path.join(dir,'inputs.jsonl')
  for line in (path.is_file(file) and path.read(file) or ''):gmatch('([^\n]+)\n') do
    local tick=tonumber(line:match('"local_tick":(%d+)') or 0)
    if tick>most then most=tick end
    if tick>after then for hex in line:gmatch('%[1,"(%x%x%x?%x?)') do
      local first=tonumber(hex:sub(1,2),16)
      local tag=first<128 and first or first-128+128*tonumber(hex:sub(3,4),16)
      local kind=KINDS[tag>>3] or tostring(tag>>3)
      count[kind]=(count[kind] or 0)+1
    end end
  end
  return count,most
end
local function told(count)
  local names={} for name,n in pairs(count) do names[#names+1]=name..'×'..n end
  table.sort(names)
  return #names>0 and table.concat(names,'、') or '沒有'
end
local function row(ok,name,detail) good=good and ok;rows[#rows+1]=('%s  %s  %s'):format(ok and '通過' or '不過',name,detail or '');print(rows[#rows]) end
local function join(player,name)
  local args={'--player-id',tostring(player.player_id),'--team',tostring(player.team_id),'--player-name','player'..player.player_id,
    '--server','127.0.0.1:'..(proxy and player.player_id==1 and o.port+21 or o.port),'--presentation-bind','127.0.0.1:'..(o.port+player.player_id),'--presentation-hz','120'}
  start(name,client,args,{OMOBA_RECORD_ENVELOPES=player.player_id==2 and path.join(dir,'screen-{player}.omenv') or nil,OMB_JOIN_TICKET=tickets[tostring(player.player_id)],OM_ECS_WORKER_THREADS='2',RUST_LOG='info'})
end
local function watch(player,name) start(name,sink,{('127.0.0.1:%d:%d:%d'):format(o.port+player.player_id,player.player_id,player.team_id)}) end

local ok,why=pcall(function()
  local pid=start('server',server,{},{RUST_LOG='info',OMB_MATCH_HOST=host_file,OMOBA_ACCEPTED_INPUTS=path.join(dir,'inputs.jsonl'),OM_ECS_WORKER_THREADS='8'})
  process.poll_ready(pid,60000,function() return text_of('server'):find('registry ready',1,true)~=nil end,'server')
  local one=humans[1]
  local cut_at
  if proxy then
    -- 1 號隊伍的那條路只給 1 號走；另一條用不到，但工具要有。
    local proxied=start('proxy',proxy,{'--server','127.0.0.1:'..o.port,'--control-bind','127.0.0.1:'..(o.port+20),
      '--team1-client-bind','127.0.0.1:'..(o.port+21),'--team1-upstream-bind','127.0.0.1:'..(o.port+22),
      '--team2-client-bind','127.0.0.1:'..(o.port+23),'--team2-upstream-bind','127.0.0.1:'..(o.port+24),
      '--team1-profile','fixed-20','--team2-profile','fixed-20','--evidence-dir',path.join(dir,'netem'),'--seed','1',
      '--outage',('team=1,at_ms=%d,duration_ms=%d'):format(CUT_MS,math.floor(o.away*1000))})
    process.poll_ready(proxied,10000,function() return text_of('proxy'):find('starting',1,true)~=nil end,'proxy')
    cut_at=time.monotonic_ms()+CUT_MS
  end
  for _,player in ipairs(humans) do
    join(player,'client-'..player.player_id)
    watch(player,'sink-'..player.player_id)
  end
  row(heard('server','都到了，開打',60)~=nil,'三位真人都進場')
  if not proxy then
    time.sleep_ms(12000)
    stop('client-1');stop('sink-1')
  else
    assert(time.monotonic_ms()<cut_at,'還沒開打網路就先斷了，機器太忙')
    time.sleep_ms(math.max(0,math.floor(cut_at-time.monotonic_ms())))
  end
  local cut=time.monotonic_ms()
  local ordered
  local again=proxy and 'client-1' or 'client-1b'
  if o.case=='quick' then
    time.sleep_ms(3000)
    join(one,again);watch(one,'sink-1b')
    local back=heard(again,BACK,60)
    row(back~=nil and back<12,'重開後回到場上',back and ('%.1f 秒'):format(back) or '沒有回來')
    row(not text_of('server'):find('由電腦代打',1,true),'短暫離開時電腦沒有接手')
  else
    local taken=heard('server','由電腦代打',25)
    row(taken~=nil and taken<13,'電腦接手',taken and ('斷線後 %.1f 秒'):format(taken) or '沒有接手')
    time.sleep_ms(math.max(0,math.floor(o.away*1000-(time.monotonic_ms()-cut))))
    local did=orders(0)
    row((did.MoveTo or did.AttackMove or did.AttackTarget)~=nil,'電腦代打期間下的指令',told(did))
    if o.case=='kill' then join(one,again);watch(one,'sink-1b') end
    local back=heard('server','電腦交還英雄',60)
    row(back~=nil and back<(o.case=='kill' and 12 or 20),'回來並交還',back and ('%s後 %.1f 秒'):format(o.case=='kill' and '重開程式' or '網路恢復',back) or '沒有交還')
    ordered=select(2,orders(0))
  end
  time.sleep_ms(10000)
  row(process.inspect(pid)~=nil,'後端還在跑')
  if ordered then
    -- 1 號本人在這個測試裡從不下令，所以交還後只該有交還時的那一次停下。
    local left=orders(ordered+o.fps)
    left.UpgradeAbility=nil
    row(not next(left),'交還後電腦不再動這位英雄',told(left))
  end
  for _,name in ipairs{'client-2','client-6',again} do
    local text=text_of(name)
    local bad=text:match('[^\n]*panicked[^\n]*') or text:match('[^\n]*[Mm]ismatch[^\n]*') or text:match('[^\n]*DESYNC[^\n]*')
    row(process.inspect(running[name][1])~=nil and not bad,name..' 沒有不同步，也沒有斷',bad)
  end
end)
for name in pairs(running) do if name~='server' then stop(name) end end
stop('server')
pcall(os.remove,host_file)
if not ok then row(false,'測試沒有跑完',tostring(why)) end
path.write(path.join(dir,'report.txt'),table.concat(rows,'\n')..'\n')
print(dir)
if not good then os.exit(1) end
