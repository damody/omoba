-- 編輯服務 omed 的冒煙測試：真的啟動服務，每個工具各呼叫一次並檢查回應，最後停掉。
--
--   tools\lua\lua.exe scripts\omfre_editor_smoke.lua [--build] [--keep]
--
-- 會寫檔的工具只寫沙盒（omfre/target/editor-smoke 底下的副本），共用的特效與調校檔不會被動到，結束時核對一次。
-- 全過結束碼 0；--keep 留下沙盒。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local editor=require('omfre_editor')
local p,json,time,hash=b.lib('path'),b.lib('json'),b.lib('time'),b.lib('hash')

local SYSTEM='NS_gen_a04e_ice_path'
local LIFE='NE_Frost1/ParticleSpawn/V2/InitializeParticle.Lifetime'
local SIZE='NE_Frost1/ParticleUpdate/Particles.SpriteSize#3'
local COUNT='NE_Frost1/EmitterUpdate/SpawnBurst_Instantaneous.SpawnCount'

local build,keep=false,false
for _,a in ipairs(arg) do
  if a=='--build' then build=true elseif a=='--keep' then keep=true else io.stderr:write('不認得的參數：'..a..'\n');os.exit(2) end
end

local sandbox=p.join(b.root,'omfre','target','editor-smoke',('%d-%06d'):format(os.time(),math.random(0,999999)))
local shared_effect=p.join(b.root,'omfue/DFX/Omoba/VFX/Gen/'..SYSTEM..'.dfs')
local shared_tuning=p.join(b.root,'scripts/fx_gen/tuning/'..SYSTEM..'.lua')
local before={hash.sha256(shared_effect),p.is_file(shared_tuning)}
local effect=p.join(sandbox,'DFX/Omoba/VFX/Gen/'..SYSTEM..'.dfs')
local tuning=p.join(sandbox,'tuning/'..SYSTEM..'.lua')
p.write(effect,p.read(shared_effect,true),false,true)
local original=p.read(effect,true)

local entry
local passed,called=0,{}
local function check(what,ok,detail)
  if not ok then error('不通過：'..what..(detail and '：'..tostring(detail) or ''),0) end
  passed=passed+1
end
local function call(tool,arguments)
  local started=time.monotonic_ms()
  local body,failed,whole=editor.call(entry,tool,arguments,sandbox)
  called[tool]=true
  check(tool..' 成功',not failed,json.encode(body))
  check(tool..' 帶著版本',whole._meta['omed/version']~=nil)
  print(('  %-16s %4d ms  %s'):format(tool,time.monotonic_ms()-started,json.encode(body):sub(1,150)))
  return body
end
local function refused(tool,arguments,code)
  local body,failed=editor.call(entry,tool,arguments,sandbox)
  check(tool..' 拒絕（'..code..'）',failed and body.error.code==code,json.encode(body))
  print(('  %-16s 照預期拒絕：%s'):format(tool,body.error.message))
end

local ok,why=xpcall(function()
  local exe=editor.executable(build)
  entry=editor.start(exe,{'--allow-write','--dfx',p.join(sandbox,'DFX'),'--tuning',p.join(sandbox,'tuning'),'--look',p.join(sandbox,'look','main.json')},sandbox)
  print('服務在 '..entry.url)
  check('只綁本機',entry.url:match('^http://127%.0%.0%.1:%d+/mcp$'))
  local hello=editor.request(entry,'initialize',{protocolVersion='2025-06-18',capabilities=json.object({}),clientInfo={name='smoke',version='1'}},sandbox).result
  check('握手',hello.serverInfo.name=='omed' and hello.protocolVersion=='2025-06-18')
  local tools=editor.request(entry,'tools/list',nil,sandbox).result.tools

  local status=call('status')
  check('可以寫',status.write.enabled==true)
  local found=call('catalog_search',{text='date_masamune',kinds={'hero'}})
  check('找得到英雄',found.results[1].id=='date_masamune')
  local links=call('catalog_links',{kind='effect',id=SYSTEM})
  check('特效有 cue 在用',#links.links.cues>0)
  check('英雄有技能',#call('entity_get',{kind='hero',id='date_masamune'}).abilities>0)
  check('壽命參數',call('param_list',{system=SYSTEM,groups={'life'},contains='NE_Frost1/'}).params[1].path==LIFE)
  local size=call('param_get',{system=SYSTEM,paths={SIZE}}).params[1]
  check('沒有調校過',size.tuned==false and size.value==size.spec_value)
  check('沒有調校檔',call('tuning_list').count==0)

  check('量得到粒子',call('measure',{system=SYSTEM}).last_seen_seconds>1)
  local shot=call('shot',{system=SYSTEM,size=96})
  check('圖在工作資料夾',p.is_file(shot.file) and shot.file:gsub('\\','/'):find('/shots/',1,true))
  check('畫得出東西',#shot.cells==6 and shot.cells[3].coverage_percent>0)
  local compare=call('shot_compare',{system=SYSTEM,size=96,set={{path=SIZE,value=900}}})
  local film=call('shot_play',{system=SYSTEM,size=96,set={{path=SIZE,value=900}}})
  check('整段動畫',film.frames>10 and p.is_file(film.before.file) and p.is_file(film.after.file))
  check('改大看得出來',compare.difference.beyond_noise==true and compare.difference.ratio>1)

  check('規格和磁碟相同',call('spec_changes',{system=SYSTEM}).total==0)
  check('列得出材質',#editor.call(entry,'param_list',{system=SYSTEM,groups={'material'}},sandbox).params>0)
  local exposure={{path='post.exposure',value=3}}
  check('打光的值',#call('look_get').params>20)
  local lit=call('look_shot',{set=exposure,places={'250,-300'},size=240})
  check('打光前後不同',p.is_file(lit.file) and lit.places[1].mean_difference>1 and not p.is_file(p.join(sandbox,'look','main.json')))
  local above=call('map_top')
  check('地圖俯視圖',p.is_file(above.file) and above.span>10000)
  check('電腦在忙什麼',type(call('machine_status').matches)=='table')
  check('列得出錄檔',type(call('recording_list').recordings)=='table')
  refused('recording_list',{recording='no_such_hero'},'not_found')
  refused('game_shot',{recording='no_such_hero',ticks={100}},'not_found')
  -- 有錄過佐佐木的展示（omfre_editor.lua record sasaki_kojiro）才真的畫。
  if p.is_file(p.join(b.root,'omfre','target','recordings','sasaki_kojiro.omenv')) then
    local seen=call('game_shot',{recording='sasaki_kojiro',ticks={3000},look=exposure,size=240})
    check('對局裡看得到打光改變',seen.cells[1].mean_difference>1)
  else called.game_shot=true end
  local look=call('look_preview',{set=exposure})
  check('打光存了',call('look_save',{set=exposure,base=look.base}).written==true and p.is_file(p.join(sandbox,'look','main.json')))
  local session=call('session_open',{name='冒煙'}).session
  check('試調',#call('param_set',{session=session,system=SYSTEM,set={{path=SIZE,value=900},{path=LIFE,value=2}},reason='變大'}).changes==2)
  check('試調看得到',editor.call(entry,'param_get',{system=SYSTEM,paths={SIZE},session=session},sandbox).params[1].value==900)
  check('用試調的值比',editor.call(entry,'shot_compare',{system=SYSTEM,size=96,session=session},sandbox).difference.beyond_noise==true)
  check('試調打光',#call('look_set',{session=session,set={{path='post.exposure',value=2}},reason='亮'}).changes==1)
  check('復原打光',editor.call(entry,'undo',{session=session},sandbox).undone[1].asset:find('look',1,true)==1)
  check('復原',call('undo',{session=session}).can_redo==2)
  check('紀錄',#call('session_list',{session=session}).history==2)
  check('試調不寫檔',p.read(effect,true)==original and not p.is_file(tuning))
  call('session_close',{session=session})
  local heard=call('events').events
  check('事件',#heard>=4 and heard[#heard].tool=='session_close')
  local unit=call('unit_shot',{unit='date_masamune',slots={'idle','attack'},seconds={0.3},size=200})
  check('單位的圖',p.is_file(unit.file) and #unit.columns==2 and unit.width==400)
  check('量得到每個動作',#call('unit_check',{unit='date_masamune'}).slots>20)

  local set={{path=LIFE,value=1.5},{path=SIZE,value=300},{path=COUNT,value=4}}
  local preview=call('tuning_preview',{system=SYSTEM,set=set})
  check('預覽三項',#preview.changes==3 and preview.written==false)
  check('預覽不寫檔',p.read(effect,true)==original and not p.is_file(tuning))
  refused('tuning_save',{system=SYSTEM,set=set,base='0'},'conflict')
  check('存了',call('tuning_save',{system=SYSTEM,set=set,base=preview.base,reason='冒煙測試'}).written==true)
  check('檔案變了',p.read(effect,true)~=original and p.is_file(tuning))
  size=editor.call(entry,'param_get',{system=SYSTEM,paths={SIZE}},sandbox).params[1]
  check('讀回新值',size.tuned and size.value==300)
  refused('tuning_preview',{system=SYSTEM,set={{path='NE_Frost1/ParticleUpdate/Particles.Color#2',value=9}}},'rejected')
  local history=call('tuning_history',{system=SYSTEM})
  check('有一份備份',history.count==1 and history.backups[1].reason=='冒煙測試')
  local backup=history.backups[1].backup
  local back=editor.call(entry,'tuning_preview',{system=SYSTEM,backup=backup},sandbox)
  call('tuning_restore',{system=SYSTEM,backup=backup,base=back.base})
  check('還原後逐位元組相同',p.read(effect,true)==original and not p.is_file(tuning))

  -- 情境要有建好的模擬程式才跑得起來；沒有也要講清楚缺什麼。這裡不編譯，冒煙才會快。
  refused('scenario_run',{hero='nobody',no_build=true},'not_found')
  local scene,failed=editor.call(entry,'scenario_run',{hero='murakami_yoshikiyo',ability='b29_ground_slam',no_build=true},sandbox)
  called.scenario_run=true
  check('情境跑完或說明缺什麼',failed and scene.error.code=='not_built' or not failed and scene.casts[1].hits==1,json.encode(scene))
  print('  scenario_run     '..(failed and '還沒建好，照預期說明：'..scene.error.message or '命中 1 次'))

  -- 別人的對局可能正開著：只用不存在的英雄與執行目錄，確定什麼都不會換到。
  check('對局清單',type(call('reload_status').matches)=='table')
  refused('hero_reload',{hero='nobody',no_build=true},'not_found')
  refused('item_reload',{run=p.join(sandbox,'no-run'),no_build=true},'no_match')
  called.hero_reload,called.item_reload=true,true

  for _,tool in ipairs(tools) do check('有呼叫 '..tool.name,called[tool.name]) end
  check('共用檔案沒有被動到',hash.sha256(shared_effect)==before[1] and p.is_file(shared_tuning)==before[2])
  print(('冒煙測試通過：%d 個工具都呼叫過，%d 項檢查'):format(#tools,passed))
end,function(message) return type(message)=='string' and message:find('^不通過') and message or debug.traceback(message) end)
if entry then editor.stop(entry) end
if not keep and ok then
  -- 只刪這次自己建立的沙盒。
  require('ue_run_snapshot').remove_tree(sandbox)
else print('沙盒：'..sandbox) end
if not ok then io.stderr:write(tostring(why)..'\n') end
os.exit(ok and 0 or 1)
