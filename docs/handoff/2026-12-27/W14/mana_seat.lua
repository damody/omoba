-- Call inside the host only, after mode/seat selection, before locking the plan.
-- nil policy is the default until gameplay and synchronization are approved.
local json=require('tools.lua.lib.json')
local function copy(v)return json.decode(json.encode(v))end
local function integer(n)return math.type(n)=='integer' end
return function(plan,mode,policy)
  if policy==nil then return plan end
  assert(mode=='normal' and not plan.demo and not plan.showcase,'normal mode required')
  assert(plan.mana_enabled==true and plan.map_id=='nobu','mana mode required')
  assert(type(policy)=='table','host policy')
  for key in pairs(policy)do
    assert(key=='recall_below_per_mille' or key=='leave_base_at_per_mille','unknown host policy')
  end
  local lo,hi=policy.recall_below_per_mille,policy.leave_base_at_per_mille
  assert(integer(lo) and integer(hi) and lo>0 and lo<hi and hi<=1000,'mana thresholds')
  assert(plan.sustain and plan.sustain.mana==nil,'dirty sustain')
  local bots,count={},0
  for _,p in ipairs(plan.players) do
    assert(integer(p.player_id) and p.player_id>0 and type(p.bot)=='boolean' and bots[p.player_id]==nil,'invalid seat')
    bots[p.player_id]=p.bot
    if p.bot then count=count+1 end
  end
  assert(#plan.players==10,'nobu seats')
  if count==0 then assert(plan.bot_ai==nil,'unexpected bot');return plan end
  local ai=plan.bot_ai
  assert(ai and ai.version=='v3' and #ai.profiles==count,'host profiles required')
  for _,v in ipairs(ai.profiles)do
    assert(bots[v.player_id]==true,'not an unassigned bot')
    bots[v.player_id]=nil
  end
  local result=copy(plan)
  result.sustain.mana=copy(policy)
  return result
end
