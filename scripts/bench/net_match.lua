-- 量每位玩家每秒幾個 UDP 封包：真的後端，加上沒有畫面的真用戶端，信長圖，設定和正式開局相同。
--   tools\lua\lua.exe scripts\bench\net_match.lua --out 目錄 [--humans 10] [--seconds 60] [--warm 30] [--fps 30]
--       [--scene normal 正常場] [--units N 補到幾隻小兵] [--orders 秒，每位玩家幾秒下一次移動] [--server 檔] [--client 檔] [--scripts 目錄] [--combo 1 連招測試，2 一秒一招並取消一次前搖，3 接技後一直普攻到倒下] [--screens 1 兩隊各接一個真前端] [--record 1 錄下畫面資料，net_match_video.lua 出影片] [--playout 幀數，用戶端固定只留幾格緩衝] [--bundle 毫秒，下行多久合包一次] [--port N]
--   tools\lua\lua.exe scripts\bench\net_match.lua --report 目錄      只重算報告
-- 封包由收發兩端自己記（OM_W7_UDP30），不經轉送器。報告寫到 目錄/report.txt。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,toml=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('toml')
local o={humans=10,seconds=60,warm=30,fps=30,units=0,port=43900}
for i=1,#arg,2 do
  local key=assert(arg[i]:match('^%-%-(%w+)$'),'看不懂的參數：'..arg[i])
  o[key]=tonumber(arg[i+1]) or assert(arg[i+1],arg[i]..' 後面要給值')
end
local HZ=10000000
-- 正常場（使用者 2026-12-30）：三路各 3 近戰、3 遠攻、2 鐵砲、2 騎兵，每路 3 隊、兩軍共 180 隻；
-- 家裡每軍 20 隻防守；英雄叫出來的單位共 100 個，十位英雄各 10 個。
local NORMAL={units=180,mix={3,3,2,2},guards=20,summons=10}

local function report(dir)
  local meta=json.decode(path.read(path.join(dir,'match.json')))
  local out={}
  local function say(...) out[#out+1]=string.format(...) print(out[#out]) end
  -- rows[player][way] = {{qpc,bytes},...}；way 0 下行、1 上行。
  local rows,first={},0
  local function take(file)
    for line in io.lines(file) do
      local p,phase,way,bytes,qpc=line:match('^W7UDP p=(%d+) g=%d+ phase=(%d) dir=(%d) n=%d+ tick=%d+ bytes=(%d+) qpc=(%d+)')
      if p and phase=='2' then
        p,way=tonumber(p),tonumber(way)
        rows[p]=rows[p] or {[0]={},[1]={}}
        rows[p][way][#rows[p][way]+1]={tonumber(qpc),tonumber(bytes)}
      end
    end
  end
  take(path.join(dir,'server.log'))
  local players={}
  for _,id in ipairs(meta.players) do
    take(path.join(dir,'client-'..id..'.log'))
    if rows[id] and rows[id][0][1] then players[#players+1]=id;first=math.max(first,rows[id][0][1][1]) end
  end
  if #players~=#meta.players then say('只有 %d／%d 位玩家進到對局',#players,#meta.players) end
  if #players==0 then return end
  local from=first+meta.warm*HZ
  local to=from+meta.seconds*HZ
  local all={up=0,down=0,ub=0,db=0,small=0,over=0,worst=0}
  say('%d 位玩家、每秒 %d 格、補兵 %d；最後一位進場後 %d 秒起算 %d 秒',#players,meta.fps,meta.units,meta.warm,meta.seconds)
  say('玩家  上行/秒  下行/秒  合計/秒  最忙一秒  超過20的秒數  下行KB/秒  上行KB/秒  下行小於512B/秒')
  local sizes={}
  for _,id in ipairs(players) do
    local n,bytes,small,per={[0]=0,0},{[0]=0,0},0,{}
    for way=0,1 do for _,row in ipairs(rows[id][way]) do
      if row[1]>=from and row[1]<to then
        n[way]=n[way]+1;bytes[way]=bytes[way]+row[2]
        local s=(row[1]-from)//HZ;per[s]=(per[s] or 0)+1
        if way==0 then
          if row[2]<512 then small=small+1 end
          local k=row[2]<=64 and 1 or row[2]<512 and 2 or row[2]<1024 and 3 or row[2]<1400 and 4 or 5
          sizes[k]=(sizes[k] or 0)+1
        end
      end
    end end
    local worst,over=0,0
    for _,c in pairs(per) do worst=math.max(worst,c);if c>20 then over=over+1 end end
    local t=meta.seconds
    say('%4d  %7.2f  %7.2f  %7.2f  %8d  %12d  %9.2f  %9.2f  %15.2f',id,n[1]/t,n[0]/t,(n[0]+n[1])/t,worst,over,bytes[0]/t/1000,bytes[1]/t/1000,small/t)
    all.up,all.down,all.ub,all.db,all.small=all.up+n[1],all.down+n[0],all.ub+bytes[1],all.db+bytes[0],all.small+small
    all.over,all.worst=all.over+over,math.max(all.worst,worst)
  end
  local t=meta.seconds*#players
  say('平均  %7.2f  %7.2f  %7.2f  %8d  %12d  %9.2f  %9.2f  %15.2f',all.up/t,all.down/t,(all.up+all.down)/t,all.worst,all.over,all.db/t/1000,all.ub/t/1000,all.small/t)
  local k={}
  for i,name in ipairs{'1–64','65–511','512–1023','1024–1399','1400'} do k[i]=name..' B '..string.format('%.2f',(sizes[i] or 0)/t) end
  say('下行大小（每人每秒）：%s',table.concat(k,'、'))
  for _,id in ipairs(meta.players) do
    local kinds={}
    for line in io.lines(path.join(dir,'client-'..id..'.log')) do
      if line:find('WARN',1,true) or line:find('ERROR',1,true) or line:find('panicked',1,true) then
        local text=line:gsub('^%[.-%] ?',''):gsub('%d+','#'):sub(1,140);kinds[text]=(kinds[text] or 0)+1
      end
    end
    for text,c in pairs(kinds) do say('  玩家 %d 警告 %d 次：%s',id,c,text) end
  end
  if path.is_file(path.join(dir,'combo.txt')) then
    for line in io.lines(path.join(dir,'sink.out')) do if line:match('^COMBO') then say('%s',line) end end
  end
  path.write(path.join(dir,'report.txt'),table.concat(out,'\n')..'\n')
end

if o.report then report(path.absolute(o.report,b.root)) return end

local dir=path.absolute(assert(o.out,'要給 --out'),b.root)
assert(not path.exists(dir),'輸出目錄已經存在：'..dir)
local sink=path.absolute(o.sink or 'omoba-client-runtime/target/release/omoba-renderer-sink.exe',b.root)
local server=path.absolute(o.server or 'omb/target/release/omobab.exe',b.root)
local client=path.absolute(o.client or 'omoba-client-runtime/target/release/omoba-client-runtime.exe',b.root)
if o.scene=='normal' then o.units=NORMAL.units end
local value=o.units>0 and assert(loadfile(path.join(b.root,'scripts/bench/moba_crowd_match.lua')))(o.scene=='normal' and NORMAL or {units=o.units,scene=o.scene or 'battle'})
  or dofile(path.join(b.root,'scripts/lua_data/moba_role_match.lua'))
-- 連招（使用者 2026-12-30）：道具沒有前搖，每 0.1 秒一個；前搖照遊戲現值，一刀瞬、一刀牙 0.1 秒，一刀空牙 0.2 秒。淺井長政對一個站著不動的敵人。
local COMBO={
  {0,'ability',1,'unit','一刀瞬'},{100,'item','blowgun','unit','吹箭'},{200,'item','rockfall_book','point','落石'},
  {300,'item','the_red_lightning_chapter','unit','赤雷'},{400,'item','lightning_scroll','unit','電卷'},
  {500,'item','the_great_sword_of_anger','point','鬼撤'},{600,'ability',3,'point','一刀空牙'},{800,'ability',0,'point','一刀牙'},
}
-- 一秒一招，第二招的前搖用走開取消：看每位玩家多久看到（sink.out 的 PRESS／SIGN）。
if tonumber(o.combo)==2 then
  COMBO={{0,'ability',1,'unit','一刀瞬'},{1000,'ability',3,'point','一刀空牙'},{1080,'move','-','point','走開取消'},{2000,'item','blowgun','unit','吹箭'},{3000,'ability',0,'point','一刀牙'}}
end
if tonumber(o.combo)==3 then
  -- 完整連招，之後走開再普攻到倒下。
  COMBO[#COMBO+1]={1150,'move','walk','past','走開'};COMBO[#COMBO+1]={1900,'move','attack','unit','普攻'}
end
if o.combo then
  value.showcase=value.showcase or {start_level=18}
  local show=value.showcase
  show.start_level=18;show.minion_waves=show.minion_waves or false
  show.placements={['1']={-200,-150},['6']={-80,-60}}
  -- 7 號站在旁邊看，錄影時就是敵隊的畫面。
  show.placements['7']={-397,-152}
  show.hold_players={6};show.hold_hp_permille=50000
  -- 合成道具要先給材料；赤雷卷的材料含雷之卷，所以先組它。
  show.start_items={['1']={'lightning_scroll','intelligence_ingot','intelligence_ingot','the_red_lightning_chapter','staff','staff','spell_book','rockfall_book','lightning_scroll','blowgun','the_great_sword_of_anger'}}
  -- 看血條怎麼掉，血量照正常。
  -- 三人先站開，等開始前才不會自己打起來；7 號在旁邊看得到。
  if tonumber(o.combo)==3 then show.hold_hp_permille=1000;show.placements={['1']={-300,240},['6']={-80,-60},['7']={-80,-560}} end
  for _,player in ipairs(value.players) do
    if player.player_id==1 then player.hero='asai_nagamasa' elseif player.hero=='asai_nagamasa' then player.hero='murakami_yoshikiyo' end
  end
end
local humans,seen={},{0,0}
for _,player in ipairs(value.players) do
  if not (o.combo and player.player_id==6) and seen[player.team_id]<math.ceil(o.humans/2) and #humans<o.humans then
    seen[player.team_id]=seen[player.team_id]+1
    player.bot=false;humans[#humans+1]=player
  end
end
assert(#humans==o.humans,'--humans 要是 2 到 10 的偶數；連招場 2 到 8')
path.mkdir_p(dir)
local staged=require('run_artifacts').stage_base_content(b.root,dir,nil,'release',o.scripts and path.absolute(o.scripts,b.root) or nil)
local scripts=staged.scripts_dir
-- 從副本跑，別人才能照常重建。
local function copy(from,name) local to=path.join(dir,name);path.write(to,path.read(from,true),false,true);return to end
server,client,sink=copy(server,'omobab.exe'),copy(client,'client.exe'),copy(sink,'sink.exe')
local text=toml.update_sections(path.read(path.join(b.root,'omb/game.toml')),{
  {path={'server'},fields=require('export_moba_role_plan').server_fields(value)..table.concat({'STEP_FPS='..o.fps,'SPEED_MULT=1',
    'STORY="FOG_2TEAM_DEMO"','SELECTIVE_LOCKSTEP_SHADOW=false','SELECTIVE_LOCKSTEP_DOGFOOD=false','MATCH_SEED=1228',
    'SERVER_IP="127.0.0.1"','SERVER_PORT="'..o.port..'"'},'\n')..'\n'},
  {path={'content'},fields='SCRIPTS_DIR='..json.encode(scripts)..'\nDLL_PATH='..json.encode(staged.dll)..'\nLUA_CONTENT=false\nLUA_HOT_RELOAD=false\n'}})
local toml_file=path.join(dir,'game.toml')
path.write(toml_file,text)
local ids={} for _,p in ipairs(humans) do ids[#ids+1]=p.player_id end
path.write(path.join(dir,'match.json'),json.encode({players=ids,seconds=o.seconds,warm=o.warm,fps=o.fps,units=o.units}))
local env={OMB_GAME_TOML=toml_file,OMB_STORY='FOG_2TEAM_DEMO',OMB_SCRIPTS_DIR=scripts,OMB_DLL_PATH=staged.dll,OMB_LUA_CONTENT='0',OMB_LUA_HOT_RELOAD='0',
  OMB_SCENE_PATH='',OMB_LUA_CONTENT_ROOT='',OMB_STORY_DATA_DIR='',OMB_REQUESTS_LOG=path.join(dir,'requests.log'),RUST_LOG='warn',OM_W7_UDP30='1',
  OM_NET_BUNDLE_MS=o.bundle and tostring(o.bundle) or nil}
local pids={}
local function start(name,exe,args,extra)
  local e={} for k,v in pairs(env) do e[k]=v end for k,v in pairs(extra) do e[k]=v end
  local pid=process.spawn(exe,args,{cwd=path.join(b.root,'omb'),env=e,stdout=path.join(dir,name..'.out'),stderr=path.join(dir,name..'.log')})
  pids[#pids+1]={pid,exe}
  return pid
end
local ok,why=pcall(function()
  local host=start('server',server,{},{RUST_LOG='info',OM_ECS_WORKER_THREADS=tostring(o.workers or 8)})
  local function said(text) for _,s in ipairs{'.out','.log'} do local f=path.join(dir,'server'..s) if path.is_file(f) and path.read(f):find(text,1,true) then return true end end end
  process.poll_ready(host,60000,function() return said('registry ready') end,'server')
  local last
  for _,player in ipairs(humans) do
    local args={'--player-id',tostring(player.player_id),'--team',tostring(player.team_id),'--player-name','player'..player.player_id,
      '--server','127.0.0.1:'..o.port,'--presentation-bind','127.0.0.1:'..(o.port+player.player_id),'--presentation-hz','120'}
    -- 測試模式會自己走到固定地點；按連招的那位不要。
    local pressed=o.combo and (player.player_id==1 or player.player_id==7)
    if o.orders and not pressed then for _,v in ipairs{'--scripted-move-tick',tostring(o.fps*10+player.player_id*7),'--scripted-move-interval-ticks',tostring(math.floor(o.orders*o.fps))} do args[#args+1]=v end end
    if not pressed then for _,v in ipairs{'--test-mode','--evidence-dir',path.join(dir,'evidence','p'..player.player_id)} do args[#args+1]=v end end
    last=start('client-'..player.player_id,client,args,{OM_ECS_WORKER_THREADS='2',OM_EARLY_LOG='1',OM_PLAYOUT_FRAMES=o.playout and tostring(o.playout) or nil,
      OMOBA_RECORD_ENVELOPES=o.record and path.join(dir,'screen-{player}.omenv') or nil})
  end
  -- 兩隊各一個真前端（不開視窗、自動對線），其餘由替代的接收端代收；--combo 的那位仍由替代端按鍵。
  local shown={}
  if o.screens then
    local game=path.absolute(o.game or 'client/target/release/om-client.exe',b.root)
    -- 顯示卡驅動認檔名留快取：換個檔名就是第一次玩的樣子。
    game=copy(game,game:match('[^/\\]+$'))
    for _,p in ipairs(humans) do
      if not shown[p.team_id] and not (o.combo and p.player_id==1) then
        shown[p.team_id]=p.player_id
        start('screen-'..p.player_id,game,{'-om-offscreen','-om-window=1280x720','-om-player='..p.player_id,'-om-team='..p.team_id,
          '-om-player-name=player'..p.player_id,'-om-story=FOG_2TEAM_DEMO','-om-presentation=127.0.0.1:'..(o.port+p.player_id),
          '-om-user-dir='..path.join(dir,'user-'..p.player_id),'-om-log='..path.join(dir,'screen-'..p.player_id..'.txt'),
          '-om-autopilot=lane_v0','-om-autopilot-lane='..p.lane,'-om-autopilot-trace='..path.join(dir,'autopilot-'..p.player_id..'.jsonl'),
          '-om-root='..path.join(b.root,'omfre'),'-om-assets-file='..path.absolute(o.assets or 'omfre/target/packages/omfre-windows.omp',b.root)},
          {OM_PLAYER_ID=tostring(p.player_id),OM_PRESENTATION_ADDRESS='127.0.0.1:'..(o.port+p.player_id),OMB_PLAYER_ID=tostring(p.player_id),OMB_TEAM_ID=tostring(p.team_id)})
      end
    end
  end
  local screens={}
  if o.combo then
    local lines={} for _,step in ipairs(COMBO) do lines[#lines+1]=table.concat(step,' ') end
    path.write(path.join(dir,'combo.txt'),table.concat(lines,'\n')..'\n')
    screens={'--combo',path.join(dir,'combo.txt')}
  end
  for _,p in ipairs(humans) do if shown[p.team_id]~=p.player_id then screens[#screens+1]=('127.0.0.1:%d:%d:%d'):format(o.port+p.player_id,p.player_id,p.team_id) end end
  start('sink',sink,screens,{})
  -- 進場大約十秒內；多留一點尾巴。
  pcall(process.wait,last,(o.warm+o.seconds+20)*1000)
end)
for i=#pids,1,-1 do pcall(process.stop,pids[i][1],pids[i][2]) end
assert(ok,why)
report(dir)
print(dir)
