local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local b=require('_bootstrap')
local path,json,process=b.lib('path'),b.lib('json'),b.lib('process')
local practice=require('omfre_practice')
local config=require('moba_config_command')
local role=require('moba_role_launch')
local root=path.join(b.root,'target','practice-tests',os.time()..'-'..math.random(100000))
assert(not path.exists(root))
local function prepared(mode)
  local options=role.options({})
  practice.prepare(mode,options,path.join(root,mode))
  local input=json.read(options.recipe)
  local show=input.showcase
  assert(show.start_level==18 and not show.minion_waves and #show.hold_players==9)
  assert(show.hold_players[5]==6 and #show.start_items['1']==11)
  assert((show.patrols~=nil)==(mode=='moving') and (show.strike_players~=nil)==(mode=='counter'))
  local count=0
  for _,p in ipairs(input.players) do
    if not p.bot then count=count+1;assert(p.player_id==1 and p.hero=='asai_nagamasa') end
  end
  assert(count==1)
  if arg[1]=='--lock' then
    local locked=json.decode(config.run(options,{'--lock-plan',options.recipe},process).stdout)
    assert(locked.selection.finalized and locked.selection.ready)
    assert(locked.plan.showcase.start_level==18 and locked.plan.players[1].hero=='asai_nagamasa')
  end
end
for _,mode in ipairs{'fixed','counter','moving'} do prepared(mode) end
assert(not pcall(practice.recipe,'invalid'))
for k,v in pairs{server_bind='0.0.0.0',connect='127.0.0.1',server_only=true,selection_bind='127.0.0.1',
    recipe='xx',config='xx',managed_rounds=2,managed_session_bootstrap='x',story='other'} do
  local options=role.options({})
  options[k]=v
  assert(not pcall(practice.prepare,'fixed',options,path.join(root,'bad-'..k)),k)
end
local spec={env={},args={'-om-loading-shown=old','-om-log=old','-om-other'}}
local plan={mode='host',output=root,server={env={}},server_address='127.0.0.1:42000',
  clients={{player_id=1,unreal=spec}},human_count=2}
assert(not pcall(practice.enable,plan,{}))
plan.human_count=1
plan.server_address='127.0.0.10:42000'
assert(not pcall(practice.enable,plan,{}))
assert(not plan.server.env.OMOBA_BATTLE_LOG)
plan.server_address='127.0.0.1:42000'
local extra={}
practice.enable(plan,extra)
assert(extra[1]=='-om-battle-log' and plan.server.env.OMOBA_BATTLE_LOG=='1')
assert(not practice.restart(plan,root,2))
path.write(path.join(root,'practice.restart'),'')
assert(practice.restart(plan,root,2))
assert(spec.env.OMOBA_PRACTICE_ROUND==plan.output and plan.output~=root and #spec.args==2 and spec.args[2]=='-om-other')
assert(not practice.restart(plan,root,3))
print('練習場配方、隔離條件與重開通過：'..root)
