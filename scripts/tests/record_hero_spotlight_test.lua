package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local json=b.lib('json')
local spotlight=require('record_hero_spotlight')

-- Options: one or more heroes, or the whole roster (M.HEROES); live runs stay under ten minutes.
local options=spotlight.options({'--hero','saika_magoichi'})
assert(options.heroes[1]=='saika_magoichi' and #options.heroes==1)
assert(options.output=='target/spotlight' and options.ffmpeg==spotlight.default_ffmpeg() and options.fps==30)
-- Its own authority port, never the shared split default, so it cannot join another live match.
assert(options.port==spotlight.DEFAULT_PORT and options.port~=57061)
assert(spotlight.options({'--hero','oichi','--port','58000'}).port==58000)
assert(not pcall(spotlight.options,{'--hero','oichi','--port','57061'}))
-- Each hero of one invocation gets its own port block (no reuse while a socket is released).
local seen={}
local every=spotlight.options({"--all"})
for index=1,#every.heroes do
  local port=spotlight.run_port(every,index)
  assert(not seen[port] and (port<57061 or port>57070),port) seen[port]=true
end
assert(spotlight.run_port(every,1)==spotlight.DEFAULT_PORT and spotlight.run_port(every,2)==spotlight.DEFAULT_PORT+10)
local all=spotlight.options({'--all'})
assert(#all.heroes==#spotlight.HEROES and all.heroes[1]==spotlight.HEROES[1] and all.heroes[#all.heroes]==spotlight.HEROES[#spotlight.HEROES])
-- ffmpeg: the first PATH directory holding ffmpeg.exe, else nothing (the default falls back to target/tools).
local files={['D:/b/ffmpeg.exe']=true,['D:/c/ffmpeg.exe']=true}
local function fake_is_file(p) return files[p]==true end
-- Windows separators and a trailing slash: D:\b\ yields D:\b/ffmpeg.exe, which is_file accepts.
local function slashes(p) return (p:gsub('\\','/')) end
assert(slashes(spotlight.find_on_path('ffmpeg.exe',[[D:\a;D:\b\;D:/c]],function(p) return fake_is_file(slashes(p)) end))=='D:/b/ffmpeg.exe')
assert(spotlight.find_on_path('ffmpeg.exe','D:/a;;D:/x',fake_is_file)==nil)
assert(spotlight.find_on_path('ffmpeg.exe',nil,fake_is_file)==nil)
for _,bad in ipairs({{},{'--all','--hero','oichi'},{'--hero','bad name'},{'--max-seconds','900','--hero','oichi'},
  {'--encode-only','--hero','oichi'},{'--unknown'}}) do
  assert(not pcall(spotlight.options,bad),'rejected: '..table.concat(bad,' '))
end

-- One caption line: whole clauses of the first sentence until it says enough, rank lists as
-- ranges, type prefixes and parentheticals dropped, capped by characters (not bytes).
assert(spotlight.first_line('轉換為狙擊狀態 12 秒：攻擊力 +0/10/20/30，攻擊距離 +200/350/500/700。第二句。')
  =='轉換為狙擊狀態 12 秒，攻擊力 +0～30',spotlight.first_line('轉換為狙擊狀態 12 秒：攻擊力 +0/10/20/30，攻擊距離 +200/350/500/700。'))
assert(spotlight.first_line('被動：魔法抗性 +9/18/27/36%，總攻擊傷害 +6/9/12/15%。')=='魔法抗性 +9～36%，總攻擊傷害 +6～15%')
assert(spotlight.first_line('朝前方灑出冰霜（直線投射物，速度 1250），命中的每個敵人受 100/325 魔法傷害。')
  =='朝前方灑出冰霜，命中的每個敵人受 100～325 魔法傷害')
assert(spotlight.first_line('受到的物理傷害 −20（固定格擋）。')=='受到的物理傷害 −20')
local long=spotlight.first_line(string.rep('長',80),10)
assert(utf8.len(long)==10 and long:sub(-#'…')=='…')
assert(spotlight.first_line(nil)=='')
for _,hero in ipairs(spotlight.HEROES) do
  for _,slot in ipairs(spotlight.load_package(b.root,hero).slots) do
    assert(utf8.len(slot.line) and utf8.len(slot.line)>=4 and utf8.len(slot.line)<=44,hero..' '..slot.name..': '..slot.line)
  end
end

-- Every shipped hero package yields a script the renderer accepts (unique slots 0..4,
-- names, known kinds and teams), in slot order.
for _,hero in ipairs(spotlight.HEROES) do
  local package=spotlight.load_package(b.root,hero)
  assert(package.hero==hero and package.hero_name~='' and #package.slots>=4,hero)
  local seen={}
  for index,slot in ipairs(package.slots) do
    -- Unique slots 0..5 (5: an extra ability slot). Demonstration order, not slot order: an ability that
    -- needs another's status comes after it (v3_dependents), and FIRST moves one to the front.
    assert(slot.slot>=0 and slot.slot<=5 and not seen[slot.slot],hero..' slot '..slot.slot)
    seen[slot.slot]=true
    assert(slot.name~='' and ({active=1,passive=1,toggle=1,ultimate=1})[slot.kind] and ({self=1,ally=1,enemy=1,both=1})[slot.team],hero)
  end
  local script=json.decode(json.encode(spotlight.script(package)))
  -- Plus one basic attack segment and the death segment (each once, the death last).
  local kinds={}
  for _,slot in ipairs(script.slots) do kinds[slot.kind]=(kinds[slot.kind] or 0)+1 end
  assert(script.schema==1 and script.hero==hero and #script.slots==#package.slots+2,hero)
  assert(kinds.attack==1 and kinds.death==1 and script.slots[#script.slots].kind=='death',hero)
end
-- A v3-only package (no abilities.lua) takes its slots from the content catalog, in slot order.
local keiji=spotlight.load_package(b.root,'maeda_keiji')
assert(keiji.hero_name=='前田慶次' and #keiji.slots==4,'v3 package slots')
for index,slot in ipairs(keiji.slots) do assert(slot.slot==index-1 and slot.name~='' and slot.line~='') end
assert(keiji.slots[1].id=='c05_matsukaze' and keiji.slots[1].team=='self' and keiji.slots[1].kind=='active')
assert(keiji.slots[3].kind=='passive' and keiji.slots[3].team=='self')
assert(keiji.slots[4].kind=='ultimate' and keiji.slots[4].team=='enemy')

-- An empty slot (an F without a D, E379) is skipped and the F keeps slot 5.
local kazumasu=spotlight.load_package(b.root,'takigawa_kazumasu')
assert(kazumasu.slots[#kazumasu.slots].slot==5 and kazumasu.slots[#kazumasu.slots].id=='a32_soul_blade','F keeps the sixth slot')
for _,slot in ipairs(kazumasu.slots) do assert(slot.slot~=4,'the empty D slot shows nothing') end

-- Tree-target abilities (bot kind nearest_tree: B22 W and D) aim at a tree and are shown on the
-- tree stage, the nobu map (D21: every ability is demonstrated); a hero without one keeps the
-- live-check stage.
local sessai=spotlight.load_package(b.root,'taigen_sessai')
assert(#sessai.unshown==0 and #sessai.slots==5,'every B22 slot is shown')
assert(sessai.slots[2].id=='b22_force_of_nature' and sessai.slots[2].team=='tree' and sessai.slots[5].team=='tree','W and D aim at a tree')
assert(spotlight.recipe_for(sessai)==spotlight.TREE_RECIPE,'B22 is shown on the tree stage')
assert(spotlight.recipe_for(spotlight.load_package(b.root,'saika_magoichi'))==spotlight.RECIPE,'other heroes keep the base stage')

-- E630: a cast whose own condition needs a stage prop is shown on the prop stage: C19 奇襲 aims at
-- an allied non-hero unit (ally_anchor, the allied creep prop), B23 亡靈之契 is a self cast near
-- the body prop.
local function slot_of(package,id)
  for _,slot in ipairs(package.slots) do if slot.id==id then return slot end end
end
local matsuhime=spotlight.load_package(b.root,'matsuhime')
assert(slot_of(matsuhime,'c19_surprise_raid') and slot_of(matsuhime,'c19_surprise_raid').team=='ally_anchor','奇襲 aims at an allied unit')
assert(spotlight.recipe_for(matsuhime)==spotlight.PROPS_RECIPE,'C19 is shown on the prop stage')
local ise=spotlight.load_package(b.root,'ise_hime')
assert(slot_of(ise,'b23_undead_pact') and slot_of(ise,'b23_undead_pact').team=='self','亡靈之契 is a self cast')
assert(ise.props==true and spotlight.recipe_for(ise)==spotlight.PROPS_RECIPE,'B23 is shown on the prop stage')
for _,package in ipairs({matsuhime,ise}) do
  for _,row in ipairs(package.unshown) do assert(not row.reason:find('no spotlight aim',1,true),row.id..' '..row.reason) end
end
assert(json.encode(spotlight.script(ise)):find('"props"',1,true)==nil,'the prop flag is not part of the renderer script')
assert(not pcall(spotlight.recipe_for,{hero='x',slots={{team='tree'},{team='ally_anchor'}}}),'no stage has both trees and props')
-- The prop stage: the base stage plus an allied creep of the demonstrator's team, far outside the
-- enemy stand-in's 128 attack range, and a body near the demonstrator (a body is never attacked).
local base_stage=assert(loadfile(spotlight.RECIPE))()
local prop_stage=assert(loadfile(spotlight.PROPS_RECIPE))()
assert(prop_stage.map_id==base_stage.map_id and #prop_stage.players==#base_stage.players)
local at=prop_stage.showcase.placements
local function distance(p,q) return math.sqrt((p[1]-q[1])^2+(p[2]-q[2])^2) end
local kinds,unit_teams={},{}
for _,prop in ipairs(prop_stage.showcase.props) do
  kinds[prop.kind]=prop
  if prop.kind=='unit' then
    unit_teams[prop.team_of]=true
    assert(distance(prop.at,at['6'])>400 and distance(prop.at,at['2'])>200,'clear of the stand-ins')
  end
end
assert(unit_teams[1],'an allied creep of the demonstrator')
assert(unit_teams[6],'an enemy creep (enemy_anchor, 殺人越貨)')
assert(kinds.corpse and distance(kinds.corpse.at,at['1'])<=200,'a body within 200 of the demonstrator (亡靈之契 600)')

-- E595: summon abilities and sub-abilities follow the slot that makes them castable.
local function index_of(package,id,summon)
  for index,slot in ipairs(package.slots) do if slot.id==id and slot.summon==summon then return index,slot end end
end
-- A36 地刺陷阱 creates the mine (unit template ability 引爆): shown right after it, by summon slot 0.
local nagayasu=spotlight.load_package(b.root,'maeno_nagayasu')
local trap=index_of(nagayasu,'a36_spike_trap')
local det_index,detonate=index_of(nagayasu,'a36_detonate','a36e_mine')
assert(detonate and det_index==trap+1,'引爆 follows 地刺陷阱')
assert(detonate.slot==0 and detonate.after=='a36_spike_trap' and detonate.team=='self' and detonate.kind=='active')
-- B16 月月: abilities granted by add_ability in 忍犬召喚 (template has none); its passives are not slots.
local chiyome=spotlight.load_package(b.root,'mochizuki_chiyome')
local hound=index_of(chiyome,'b16_summon_hound')
local mm_index,mm=index_of(chiyome,'b16_mm_phase_shift','b16d_moon')
assert(mm and mm_index==hound+1 and mm.slot==0 and mm.after=='b16_summon_hound','月月的相移 follows 忍犬召喚')
assert(not index_of(chiyome,'b16_mm_sweep','b16d_moon') and not index_of(chiyome,'b16_mm_stealth','b16d_moon'))
local passives=0
for _,row in ipairs(chiyome.unshown) do if row.summon=='b16d_moon' and row.reason=='summon passive' then passives=passives+1 end end
assert(passives==3,'the hound passives are listed as unshown: '..passives)
-- A28 鳳凰's 天火 is a point cast: aimed at the enemy, confirmed by the summon point click.
local _,fire=index_of(spotlight.load_package(b.root,'hashiba_hideyoshi'),'a28_heaven_fire','a28_phoenix')
assert(fire and fire.team=='enemy' and fire.after=='a28_phoenix_summon')
-- B26 釋放蓄力波: castable only while 蓄力波 charges (set_ability_level 1 on cast, 0 after): moved
-- right after it; its own slot (D) is kept.
local okuma=spotlight.load_package(b.root,'okuma_tomohide')
assert(okuma.slots[1].id=='b26_charging_wave' and okuma.slots[2].id=='b26_release_wave','釋放 follows 蓄力波')
assert(okuma.slots[2].slot==4 and okuma.slots[2].after=='b26_charging_wave' and okuma.slots[2].summon==nil)
-- A13 換位之術 is swapped into Q by 影惑之術: a second demonstration of slot 0 right after it.
local hanzo=spotlight.load_package(b.root,'hattori_hanzo')
assert(hanzo.slots[2].id=='a13_substitution' and hanzo.slots[2].slot==0 and hanzo.slots[2].after=='a13_shadow_illusion' and hanzo.slots[2].team=='ally')
-- 迷蹤步 only rises with 影殺 (never back to 0): an ordinary slot without `after`.
local _,step=index_of(hanzo,'a13_vanishing_step')
assert(step and step.after==nil)
-- Sub-ability rules on document fragments: one enabler and a reset to 0 make a sub-ability; a level
-- a routine raises does not; a swap names the swapped row slot.
do
  local deps=spotlight.v3_dependents({abilities={
    {id='q',events={on_cast={{op='set_ability_level',of='caster',ability='d',level='1'},
      {op='swap_abilities',on='caster',from='q',to='q2'}}}},
    {id='d',learnable=false,events={on_cast={{op='set_ability_level',of='caster',ability='d',level='0'}}}},
    {id='f',learnable=false},
    {id='r',events={on_cast={{op='create_unit',template='pet',as='u'},{op='add_ability',ability='bite',to='u'},{op='add_ability',ability='other',to='x'}}}},
  },routines={adjust={actions={{op='set_ability_level',ability='f',level=1}}}},
  unit_templates={{id='pet',abilities={'howl'}},{id='rock'}}},{'q','','r','d','f'})
  assert(deps.subs.d=='q' and deps.subs.f==nil)
  assert(#deps.swaps==1 and deps.swaps[1].id=='q2' and deps.swaps[1].slot==0 and deps.swaps[1].after=='q')
  assert(#deps.summons==1 and deps.summons[1].template=='pet' and deps.summons[1].after=='r'
    and table.concat(deps.summons[1].abilities,',')=='howl,bite','template abilities, then the creator add_ability ops')
end
-- The script carries summon/after only where they apply (old scripts parse as before).
local nscript=json.decode(json.encode(spotlight.script(nagayasu)))
assert(nscript.slots[1].summon==nil and nscript.slots[1].after==nil and nscript.slots[det_index].summon=='a36e_mine')
-- Keyframes of a summon demonstration are named by the summon.
assert(spotlight.keyframes({{event='spotlight_slot',slot=0,summon='a36e_mine',aim='self',t=0}},{{frame=0,t=0}})[1].name=='01_a36e_mine_slot0_self_caption')

local saika=spotlight.load_package(b.root,'saika_magoichi')
assert(saika.hero_name=='雜賀孫市' and saika.slots[1].name=='狙擊模式' and saika.slots[2].team=='ally' and saika.slots[3].kind=='passive')
assert(not pcall(spotlight.load_package,b.root,'missing_hero'))

-- The stage recipe: one human, two held bot stand-ins (enemy and ally) placed in the open centre.
local recipe=assert(loadfile(spotlight.RECIPE))()
local humans,held=0,{}
for _,player in ipairs(recipe.players) do
  if player.bot==false then humans=humans+1 assert(player.player_id==1) end
end
for _,id in ipairs(recipe.showcase.hold_players) do held[id]=true end
assert(humans==1 and held[2] and held[6] and not held[1])
assert(recipe.showcase.minion_waves==false and recipe.showcase.start_level>=6)
for _,id in ipairs({'1','2','6'}) do assert(recipe.showcase.placements[id],'placement '..id) end

-- Encoder input: real-time durations from the recorded timestamps; the last frame repeated.
local frames={{frame=0,t=0.0},{frame=1,t=0.0333},{frame=3,t=0.1}}
local list=spotlight.concat_list(frames,'D:\\frames',30)
assert(list:find('ffconcat version 1.0',1,true)==1)
assert(list:find("file 'D:/frames/frame_000001.jpg'\nduration 0.0667",1,true),list)
local _,files=list:gsub('\nfile ','')
assert(files==4,'last frame listed twice: '..files)
assert(not pcall(spotlight.concat_list,{},'x',30))

-- Keyframes: caption, burst (0.45 s after the cast) and effect (1.2 s after it) of every demonstration, nearest frames.
local many={}
for index=0,300 do many[#many+1]={frame=index,t=index/30} end
local shots=spotlight.keyframes({{event='spotlight_slot',slot=0,aim='self',t=2.0},{event='spotlight_cast',slot=0,aim='self',t=3.5},
  {event='spotlight_skipped',slot=1},{event='spotlight_slot',slot=3,aim='enemy',t=8.0}},many)
assert(#shots==4)
assert(shots[1].frame==60 and shots[1].name=='01_slot0_self_caption')
assert(shots[2].frame==119 and shots[2].name=='02_slot0_self_burst')
assert(shots[3].frame==141 and shots[3].name=='03_slot0_self_effect')
assert(shots[4].frame==240)

-- A missing encoder fails early and says where to get one; it is never downloaded.
local ok,err=pcall(spotlight.ffmpeg,{ffmpeg='target/no-such-dir/ffmpeg.exe'})
assert(not ok and tostring(err):find('BtbN',1,true) and tostring(err):find('never downloads',1,true))
-- --all runs each hero in its own invocation (own workflow, own port, builds only first).
local every2=spotlight.options({'--all','--max-seconds','240'})
local first=table.concat(spotlight.child_args(every2,'saika_magoichi',1),' ')
local second=table.concat(spotlight.child_args(every2,'date_masamune',2),' ')
assert(first:find('--hero saika_magoichi',1,true) and first:find('--port '..spotlight.DEFAULT_PORT,1,true) and not first:find('--no-build',1,true))
assert(second:find('--port '..(spotlight.DEFAULT_PORT+10),1,true) and second:find('--no-build',1,true) and second:find('--max-seconds 240',1,true))
-- A finished run with no owned process left passes; a live one is reported.
do
  local path=b.lib('path')
  local root=path.mkdir_p(path.join(b.root,'target','tests','spotlight-retired'))
  path.mkdir_p(path.join(root,'p1'))
  path.write(path.join(root,'p1','owned-processes.json'),'[{"label":"unreal-p1","pid":4294967,"creation_token":"1","executable":"D:/x.exe"}]',true)
  spotlight.assert_retired(root)
end
-- A run whose renderer never reached the demonstration is recorded again; a finished one is not.
do
  local path=b.lib('path')
  local root=path.mkdir_p(path.join(b.root,'target','tests','spotlight-never-recorded'))
  path.mkdir_p(path.join(root,'p1'))
  os.remove(path.join(root,'p1','spotlight-frames-p1','frames.jsonl'))
  assert(spotlight.renderer_never_recorded(root),'no frames')
  path.mkdir_p(path.join(root,'p1','spotlight-frames-p1'))
  path.write(path.join(root,'p1','spotlight-frames-p1','frames.jsonl'),'{"frame":0,"t":0}\n',true)
  path.write(path.join(root,'p1','autopilot-p1.jsonl'),'{"event":"start"}\n',true)
  assert(spotlight.renderer_never_recorded(root),'frames but never finished')
  path.write(path.join(root,'p1','autopilot-p1.jsonl'),'{"event":"spotlight_finished","reason":"complete"}\n',true)
  assert(not spotlight.renderer_never_recorded(root))
end
-- E544: the observer field records what the authority's observer validation saw in the run.
do
  local lfs,path=require('lfs'),b.lib('path')
  local run=path.join(b.root,'target','spotlight-observer-test-'..os.time())
  path.mkdir_p(path.join(run,'server'));path.mkdir_p(path.join(run,'p1'))
  local function write(file,text) path.write(path.join(run,file),text,true) end
  write('server/server.stdout.log','x OM_PERF {"v":1,"component":"server","metric":"observer_step"}\n')
  local clean=spotlight.observer(run)
  assert(clean.checked and clean.mismatch==0 and clean.first==nil,'a validated run without a mismatch')
  write('server/server.stdout.log','x OM_PERF {"metric":"observer_step"}\n[ERROR] - observer mismatch team=2 replica_tick=2640: [entity=1 schema=0x464f471b expected=a observed=absent]\n'..
    '[ERROR] - observer mismatch team=1 replica_tick=2880: [entity=171 schema=0x464f471b expected=absent observed=a]\n')
  local bad=spotlight.observer(run)
  assert(bad.checked and bad.mismatch==2 and bad.first=='0x464f471b','mismatches are counted, the first schema named')
  write('server/server.stdout.log','')
  write('p1/errors.md','# Role launch error\n\nruntime-p1 exited during match\n')
  local failed=spotlight.observer(run)
  assert(not failed.checked and failed.mismatch==0 and failed.first=='runtime-p1 exited during match','a failed run names its reason')
  local out=path.join(b.root,'target','spotlight-observer-test-out-'..os.time())
  write('build.json','{"schema_version":1,"as_of":1700000000,"commit":"abc123","heroes":[]}')
  local report=spotlight.write_observer(out,'saika_magoichi',run)
  assert(report.observer.first=='runtime-p1 exited during match' and path.is_file(path.join(out,'saika_magoichi','spotlight.json')))
  assert(report.build.commit=='abc123' and report.build.as_of==1700000000,'the report names the build it launched (E583)')
  for _,p in ipairs({'server/server.stdout.log','p1/errors.md','build.json'}) do os.remove(path.join(run,p)) end
  lfs.rmdir(path.join(run,'server'));lfs.rmdir(path.join(run,'p1'));lfs.rmdir(run)
  os.remove(path.join(out,'saika_magoichi','spotlight.json'));lfs.rmdir(path.join(out,'saika_magoichi'));lfs.rmdir(out)
end
-- --stage NAME (batch116): a named stage's conditions replace the hero's CONDITIONS for that recording only, and the
-- children of a batch get it too; an unknown stage, or a stage without that hero, is refused.
do
  assert(not pcall(spotlight.options,{'--hero','akechi_hidemitsu','--stage','no_such_stage'}))
  local staged=spotlight.options({'--hero','akechi_hidemitsu','--stage','execute_fail'})
  assert(staged.stage=='execute_fail' and spotlight.active_stage=='execute_fail')
  local c=spotlight.conditions('akechi_hidemitsu')
  assert(c.low_hp==nil and c.attack==20,'execute_fail: no low-life stand-in, a longer attack segment')
  assert(not pcall(spotlight.conditions,'saika_magoichi'),'a stage without the hero is refused')
  local child=spotlight.child_args(staged,'akechi_hidemitsu',1)
  assert(table.concat(child,' '):find('--stage execute_fail',1,true),'a child recording keeps the stage')
  spotlight.active_stage=nil
  assert(spotlight.conditions('akechi_hidemitsu').low_hp[6]==25,'the default stage keeps CONDITIONS')
end
-- 招式沒學會（0.1.9-i4 今川：機器忙時升級沒按成，多重箭 0 級）：判失敗，不出影片。
do
  local slots={{slot=3,id='b15_bluff'},{slot=4,id='b15_multishot'},{kind='attack'}}
  local function learned(levels,tick) return {event='spotlight_learned',tick=tick or 1202,levels=levels,skill_points=3} end
  assert(#spotlight.learn_issues({learned({4,4,4,2,1,0})},slots)==0,'every ability learned')
  local busy=spotlight.learn_issues({{event='no_effect',tick=993,slot=3,kind='upgrade',level=0},{event='no_effect',tick=1064,slot=4,kind='upgrade',level=0},learned({4,4,4,1,0,0})},slots)
  assert(#busy==2 and busy[1].ability=='b15_bluff' and busy[1].level==1 and busy[2].ability=='b15_multishot' and busy[2].level==0,'both presses that had no effect')
  assert(#spotlight.learn_issues({learned({4,4,4,2,0,0})},slots)==1,'a demonstrated ability at level 0')
  assert(#spotlight.learn_issues({learned({4,4,4,2,0,0})},{{slot=4,id='x',learn_midway=true},{slot=4,id='y',withheld=true},{slot=4,id='z',summon='wolf'}})==0,
    'learned in its own segment, or a summon\'s ability')
  assert(#spotlight.learn_issues({learned({4,4,4,2,1,0}),{event='no_effect',tick=2000,slot=1,kind='upgrade'}},slots)==0,'presses after the recording started do not count')
  assert(#spotlight.learn_issues({},slots)==0,'a trace without the learning stage is judged elsewhere')
end
do -- --start-item and --mana: only what is asked for changes, and a batch hands both on to each hero's own run
  local plain={hero='murakami_yoshikiyo',slots={}}
  assert(#spotlight.start_items==0 and not spotlight.mana and spotlight.stage_for(plain)==spotlight.RECIPE,'without the options the stage is the plain recipe')
  local options=spotlight.options({'--hero','murakami_yoshikiyo','--start-item','the_great_sword_of_precision','--mana'})
  local stage,base=dofile(spotlight.stage_for(plain)),dofile(spotlight.RECIPE)
  assert(stage.mana_enabled==true and stage.showcase.start_items['1'][1]=='the_great_sword_of_precision')
  assert(stage.map_id==base.map_id and stage.showcase.placements['1'][1]==base.showcase.placements['1'][1],'the rest of the stage stays')
  local child=table.concat(spotlight.child_args(options,'murakami_yoshikiyo',1),' ')
  assert(child:find('--start-item the_great_sword_of_precision',1,true) and child:find('--mana',1,true))
  assert(not pcall(spotlight.options,{'--hero','murakami_yoshikiyo','--start-item'}))
  spotlight.start_items,spotlight.mana={},false
end
print('record_hero_spotlight_test ok')
