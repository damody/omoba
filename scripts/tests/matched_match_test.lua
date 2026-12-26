-- 配對的一場（matched_match.lua）：座位、憑證、結果轉換，以及用假程序走完整個流程的各種結局。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local mm=require('matched_match')
local launch=require('moba_role_launch')
local function fails(why,f,...) local ok,err=pcall(f,...);assert(not ok and tostring(err):find(why,1,true),tostring(err)) end

local recipe={schema_version=1,map_id='m',showcase={},players={}}
for id=10,1,-1 do recipe.players[#recipe.players+1]={player_id=id,team_id=id<=5 and 1 or 2,hero='h'..id,role='top',lane='top',bot=true} end
local T=('ab'):rep(32)
local function match(first,second,tickets)
  local function team(n,prefix) local t={players={},bots={}};for i=1,5 do if i<=n then t.players[i]=prefix..i else t.bots[#t.bots+1]=1 end end return t end
  local m={schema_version=1,match_id='m-1',teams={team(first,'a'),team(second,'b')},tickets={}}
  for _,t in ipairs(m.teams) do for _,id in ipairs(t.players) do m.tickets[id]=T end end
  for id,value in pairs(tickets or {}) do m.tickets[id]=value end
  return m
end

local plan,people=mm.seat(recipe,match(2,1))
local humans={}
for _,p in ipairs(plan.players) do if not p.bot then humans[p.player_id]=true end end
assert(humans[1] and humans[2] and humans[6] and not humans[3] and not humans[7])
assert(people[1].id=='a1' and people[2].id=='a2' and people[6].id=='b1' and people[6].team==2 and people[3]==nil)
assert(plan.showcase==nil and recipe.players[10].bot==true,'配方本身不動')
fails('至少要有一位真人',mm.seat,recipe,match(0,0))
fails('入場憑證',mm.seat,recipe,match(1,0,{a1='短'}))
local short=match(1,0);table.remove(short.teams[2].bots);fails('個座位',mm.seat,recipe,short)

local function result(extra) local r={schema_version=1,scope='match-result',leavers={}};for k,v in pairs(extra) do r[k]=v end return r end
local won=mm.outcome(result{outcome='won',winner_team=2,leavers={6}},people)
assert(won.outcome=='won' and won.team==1 and won.leavers[1]=='b1')
assert(mm.outcome(result{outcome='draw'},people).outcome=='draw')
assert(mm.outcome(result{outcome='abandoned',leavers={1}},people).outcome=='no_contest')
fails('勝隊',mm.outcome,result{outcome='won'},people)
fails('不認得的玩家',mm.outcome,result{outcome='draw',leavers={9}},people)
fails('不認得的參數',mm.options,{'--what','1'})
-- 沒給就只有本機連得到；可以對區網開放，不能對外網開放。
local function bind(ip) return mm.options({'--match','m','--output','o','--bind',ip}).bind end
assert(mm.options({'--match','m','--output','o'}).bind=='127.0.0.1')
for _,ip in ipairs{'127.0.0.1','10.0.0.5','172.16.0.1','172.31.9.9','192.168.50.115'} do assert(bind(ip)==ip) end
for _,ip in ipairs{'8.8.8.8','172.32.0.1','192.169.0.1','100.64.1.2'} do fails('只能用本機或區網位址',bind,ip) end

-- 用假程序走流程。plan 用真的配方與真的 moba-config 才檢查得了，所以這裡換掉它們。
local root=path.mkdir_p(path.join(b.root,'target','matched-test-'..os.time()..'-'..math.random(0,99999)))
local serial=0
local function play(behave,setup)
  serial=serial+1
  local dir=path.join(root,'run'..serial)
  local request=path.join(root,'request'..serial..'.json')
  if not behave.standby then path.write(request,json.encode(match(1,1))) end
  local now,alive,stopped=0,{},{}
  local time={monotonic_ms=function() return now end,wait_file=function(file) return behave.standby(file) end}
  local context={dir=dir,room=path.join(dir,'selection'),match=path.join(dir,'match'),alive=alive,stopped=stopped}
  time.sleep_ms=function(ms) now=now+ms;if behave.tick then behave.tick(context,now) end end
  local process={inspect=function() return {path='agent'} end,owned_alive=function(r) return alive[r.pid]==true end,
    stop_owned=function(r) alive[r.pid]=false;stopped[r.pid]=true end,
    spawn_owned=function(_,args,options)
      assert(args[1]=='--selection-host' and args[3]=='127.0.0.1:42080' and options.env.OMB_SELECTION_SECONDS=='90')
      alive[1]=true;path.mkdir_p(context.room)
      if behave.host then behave.host(context) end
      return 1,{pid=1}
    end}
  local slot=setmetatable({port=42000,block=42000,share=1,attach=function() end},{__close=function() context.released=true end})
  local saved={}
  local function swap(module,name,value) saved[#saved+1]={module,name,module[name]};module[name]=value end
  local config=require('moba_config_command')
  swap(config,'resolve',function() return 'moba-config.exe' end)
  swap(config,'run',function(_,args)
    if args[1]=='--game-version' then return {stdout='9:0123456789abcdef\n'} end
    return {stdout=json.encode{scope='host-prepared-selection',plan=mm.seat(recipe,match(1,1))}} end)
  swap(launch,'load_recipe',function() return recipe end)
  swap(launch,'prepare',function(options)
    assert(options.server_only and options.port==42000)
    local modules=path.mkdir_p(path.join(context.match,'artifacts','scripts'))
    path.write(path.join(modules,'hero_a01.dll'),'x');path.write(path.join(modules,'scripts-manifest.json'),'{}')
    return {server_address='127.0.0.1:42000',content_hash='c',server={env={}}} end)
  local ok,why=pcall(mm.run,mm.options{'--match',request,'--output',dir,'--parent','5',table.unpack(behave.standby and {'--standby',dir..'.free'} or {})},{process=process,time=time,
    slots={free=function() return 3 end,enter=function() if behave.full then error('同時場數已達上限',0) end return slot end},
    artifacts={stage_binaries=function() return {files={['moba-config.exe']='x'}} end},
    launch=function(plan,_,_,clock) context.setup=json.read(plan.server.env.OMB_MATCH_HOST);return behave.server(context,clock) end})
  for _,s in ipairs(saved) do s[1][s[2]]=s[3] end
  assert(ok,why)
  local events={}
  for line in path.read(path.join(dir,'events.jsonl')):gmatch('[^\n]+') do events[#events+1]=json.decode(line) end
  assert(behave.full or context.released,'場次沒有放掉')
  assert(not alive[1],'選角主機沒有收掉')
  -- 不管怎麼結束，模組副本都刪掉，其他檔案都在。
  local modules=path.join(context.match,'artifacts','scripts')
  assert(not path.exists(path.join(modules,'hero_a01.dll')),'模組副本還在')
  assert(not path.is_directory(modules) or path.is_file(path.join(modules,'scripts-manifest.json')),'不該刪別的檔')
  return events,context
end
local function open(c)
  path.write(path.join(c.room,'player-1.json'),'{"token":"1"}');path.write(path.join(c.room,'player-6.json'),'{"token":"6"}')
  path.write(path.join(c.room,'ready.json'),'{"address":"127.0.0.1:42080"}')
end
local function finalize(c)
  if not path.exists(path.join(c.room,'finalized-plan.json')) then
    path.write(path.join(c.room,'finalized-plan.json'),json.encode{plan=mm.seat(recipe,match(1,1))})
  end
end
local function serve(c,clock)
  path.write(path.join(c.match,'server.stdout.log'),launch.SERVER_READY_LINE);clock.sleep_ms(500);clock.sleep_ms(500)
end
-- 打完。
local events,c=play{host=open,tick=finalize,server=function(c,clock)
  serve(c,clock);path.write(path.join(c.match,'result.json'),json.encode(result{outcome='won',winner_team=1,leavers={6}})) end}
assert(#events==3 and events[1].event=='selection' and events[1].endpoint=='127.0.0.1:42080' and events[1].players.a1=='{"token":"1"}' and events[1].players.b1=='{"token":"6"}')
local entry=json.decode(events[2].players.b1)
assert(events[2].event=='match' and entry.scope=='match-entry' and entry.player_id==6 and entry.team_id==2 and entry.ticket==T and entry.server=='127.0.0.1:42000')
assert(c.setup.linger_seconds==30 and c.setup.tickets['1']==T and c.setup.tickets['6']==T and c.stopped[1])
assert(events[3].outcome=='won' and events[3].team==0 and events[3].leavers[1]=='b1')
-- 結果寫好後後端才壞掉，結果照樣算。
events=play{host=open,tick=finalize,server=function(c,clock) serve(c,clock);path.write(path.join(c.match,'result.json'),json.encode(result{outcome='draw'}));error('當掉') end}
assert(events[3].outcome=='draw')
-- 先待命，內容出現才開始；待命時寫出空位數。
local waited=0
events=play{host=open,tick=finalize,standby=function(request)
  waited=waited+1
  if waited==3 then path.write(request,json.encode(match(1,1))) end
  return waited==3 end,
  server=function(c,clock) assert(path.read(c.dir..'.free')=='3 9:0123456789abcdef\n');serve(c,clock);path.write(path.join(c.match,'result.json'),json.encode(result{outcome='draw'})) end}
assert(waited==3 and #events==3 and events[3].outcome=='draw')
-- 沒有結果：作廢，不怪任何人。
events=play{host=open,tick=finalize,server=function(c,clock) serve(c,clock) end}
assert(#events==3 and events[3].outcome=='no_contest' and #events[3].leavers==0)
-- 開局缺人：作廢，名單是沒到的人。
events=play{host=open,tick=finalize,server=function(c,clock) serve(c,clock);path.write(path.join(c.match,'result.json'),json.encode(result{outcome='no_show',leavers={6}})) end}
assert(#events==3 and events[3].outcome=='no_contest' and events[3].leavers[1]=='b1' and not events[3].leavers[2])
-- 結果一出來就回報，後端還開著；這時的取消不影響結果。
events=play{host=open,tick=finalize,server=function(c,clock)
  serve(c,clock);path.write(path.join(c.match,'result.json'),json.encode(result{outcome='won',winner_team=2}));clock.sleep_ms(500)
  local text=path.read(path.join(c.dir,'events.jsonl'));assert(text:find('"finished"',1,true))
  path.write(path.join(c.dir,'cancel'),'',true);clock.sleep_ms(500) end}
assert(#events==3 and events[3].team==1)
-- 有人沒鎖定。
events=play{host=open,tick=function(c) if not path.exists(path.join(c.room,'expired.json')) then path.write(path.join(c.room,'expired.json'),'{"unlocked_player_ids":[6]}');c.alive[1]=false end end}
assert(#events==2 and events[2].outcome=='no_contest' and events[2].leavers[1]=='b1')
-- 中途取消。
events=play{host=open,tick=function(c) path.write(path.join(c.dir,'cancel'),'',true) end}
assert(#events==2 and events[2].outcome=='no_contest' and events[2].reason==mm.CANCELLED)
-- 房間沒開成：可以換一台主機。
events=play{host=function(c) c.alive[1]=false end};assert(#events==1 and events[1].event=='rejected')
events=play{full=true};assert(#events==1 and events[1].event=='rejected' and events[1].reason:find('上限',1,true))
-- 展示用：機器人讓出真人選的英雄（另一隊也算），而且只用給定的那幾位。
do
  local launch=require('moba_role_launch')
  local function plan(...)
    local out={players={}}
    for id,hero in ipairs{...} do out.players[id]={player_id=id,team_id=id<=2 and 1 or 2,hero=hero,bot=id>1} end
    return out
  end
  local base,only=plan('a','b','c','d'),{bot_heroes=mm.bot_heroes('a,b,c,d')}
  launch.assert_final_roster(base,plan('c','b','a','d'),only)
  launch.assert_final_roster(base,plan('z','b','c','d'),only)
  assert(not pcall(launch.assert_final_roster,base,plan('c','b','a','d')),'一般配對照舊，另一隊的機器人不能換')
  assert(not pcall(launch.assert_final_roster,base,plan('c','b','c','d'),only),'和真人同一位')
  assert(not pcall(launch.assert_final_roster,base,plan('c','b','z','d'),only),'名單以外')
  assert(mm.bot_heroes(nil)==nil and mm.bot_heroes('')==nil)
end
local lfs=require('lfs')
local function rm(dir) for name in lfs.dir(dir) do if name~='.' and name~='..' then local e=path.join(dir,name);if lfs.attributes(e,'mode')=='directory' then rm(e) else os.remove(e) end end end;lfs.rmdir(dir) end
rm(root)
print('matched match: passed')
