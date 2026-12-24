-- hero_scenario.lua：招式挑選、舞台方案、摘要與比較（不建置、不跑模擬）。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local scenario,reload=require('hero_scenario'),require('hero_hot_reload')

assert(not pcall(scenario.options,{}) and not pcall(scenario.options,{'--hero','x','--gap','0'}) and not pcall(scenario.options,{'--hero','x','--rank','a'}))
local options=scenario.options({'--hero','murakami_yoshikiyo'})
local document=scenario.document('murakami_yoshikiyo')
local casts,skipped=scenario.casts(document,options)
assert(#casts==3 and casts[1].ability=='b29_ground_slam' and casts[1].target.kind=='none' and casts[1].rank==4)
assert(casts[3].target.kind=='player_point' and casts[3].target.player==scenario.ENEMY)
assert(#skipped==1 and skipped[1].reason=='被動')
assert(#scenario.casts(document,scenario.options({'--hero','murakami_yoshikiyo','--ability','b29_quake_axe','--rank','2'}))==1)
assert(not pcall(scenario.casts,document,scenario.options({'--hero','murakami_yoshikiyo','--ability','b29_morale_boost'})))
local plan,seconds=scenario.plan('honda_tadakatsu',casts,8)
assert(seconds==27 and plan.showcase.casts[2].first_seconds==11 and plan.players[3].hero~='honda_tadakatsu')

-- 每一招一列；傷害歸給標籤的技能，被拒的原因留著，狀態歸給最近放的那一招。
local me,enemy={player=1,unit='h'},{player=6,unit='e'}
local events={
  {tick=1,kind='cast',by=me,ability='b29_ground_slam',result='windup'},
  {tick=2,kind='cast',by=me,ability='b29_ground_slam',result='accepted',cooldown=14,mana=160},
  {tick=2,kind='damage',by=me,to=enemy,ability='b29_ground_slam',before=450,after=315,result='applied'},
  {tick=2,kind='damage',by=enemy,to=me,ability='b29_ground_slam',before=1,after=1,result='applied'},
  {tick=2,kind='status',to=enemy,status='stun',result='gained',seconds=2},
  {tick=9,kind='cast',by=me,ability='b29_quake_axe',result='rejected',reason='INVALID_TARGET'}}
local rows=scenario.summarize({events=events},casts)
assert(rows[1].result=='成功' and rows[1].hits==1 and rows[1].damage_after==315 and rows[1].cooldown==14 and #rows[1].statuses==1)
assert(rows[2].result=='失敗' and rows[2].problems[1]:find('INVALID_TARGET',1,true) and rows[3].result=='沒有放出')
events[3].before=1450
local changed=scenario.differences(rows,scenario.summarize({events=events},casts))
assert(#changed==1 and changed[1].ability=='b29_ground_slam' and changed[1].after:find('1450',1,true))

-- 整個流程：編一次，換版與沒換版各跑一次。
local root=path.join(b.root,'target','hero-scenario-test-'..os.time()..'-'..math.random(0,999999))
local target=path.join(root,'cargo')
path.write(path.join(target,reload.PROFILE,'hero_b29.dll'),'fake',true,true)
local built,swapped,plain=0,0,0
local real=require('run_artifacts').rust_target
require('run_artifacts').rust_target=function() return path.join(root,'bin') end
path.write(path.join(root,'bin','release','moba-headless.exe'),'fake',true,true)
local result=scenario.run(scenario.options({'--hero','murakami_yoshikiyo','--compare','--target-dir',target,'--out',path.join(root,'out')}),{
  log=function() end,
  run=function(exe,args)
    if exe=='cargo' then built=built+1;return {exit_code=0} end
    local at={};for i=1,#args,2 do at[args[i]]=args[i+1] end
    assert(at['--scenario-seconds']=='27' and path.is_file(at['--role-plan']))
    if at['--hot-swap'] then swapped=swapped+1;assert(at['--hot-swap']:match('^0=hero_b29=.+hero_b29%.dll$')) else plain=plain+1 end
    events[3].before=at['--hot-swap'] and 1450 or 450
    path.write(at['--scenario'],json.encode({events=events}))
    return {exit_code=0}
  end})
require('run_artifacts').rust_target=real
assert(built==1 and swapped==1 and plain==1 and #result.differences==1 and result.timings_ms.total>=0)
assert(json.decode(path.read(path.join(root,'out','summary.json'))).hero=='murakami_yoshikiyo')

-- 失敗帶固定代號；模擬程式過期要提醒。
local function code(args,deps)
  local ok,problem=pcall(scenario.run,scenario.options(args),deps or {log=function() end})
  assert(not ok);return scenario.problem(problem).code
end
assert(code({'--hero','nobody'})=='not_found')
assert(code({'--hero','murakami_yoshikiyo','--ability','b29_morale_boost'})=='not_castable')
assert(code({'--hero','murakami_yoshikiyo','--target-dir',path.join(root,'empty')},{log=function() end,run=function() return {exit_code=1} end})=='build_failed')
assert(code({'--hero','murakami_yoshikiyo','--no-build','--target-dir',path.join(root,'empty')})=='not_built')
assert(#scenario.warnings({'a','b'},{stale=function(file) return file=='a' and {{file='x.rs'}} or {} end})==1)
print('hero_scenario: 5 groups passed (fake build and simulation)')
