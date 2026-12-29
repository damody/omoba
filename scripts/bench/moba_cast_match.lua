-- 逐招量測的一場：中路擠滿小兵，十位英雄站在正中間，照 moba_cast_plan 排的秒數放招。
-- extra：'scene=battle（改成三路交戰，英雄在中路交戰點放招）;match=第幾場;gap=相鄰兩招差幾秒（0 是十招一起放）;only=招式,招式'
local options=... or {}
local extra={}
for key,value in (options.extra or ''):gmatch('([%w_]+)=([^;]*)') do extra[key]=value end
local casts=dofile('scripts/bench/moba_cast_plan.lua')
local only
if extra.only then only={} for id in extra.only:gmatch('[^,]+') do only[id]=true end end
local match=assert(casts.matches(casts.catalog('.'),only)[tonumber(extra.match or 1)],'沒有這一場')
options.scene=extra.scene or 'cast'
options.stage=function(plan)
  plan.ability_policies,plan.ability_learning=nil,nil
  casts.stage(plan,match,{gap=tonumber(extra.gap or 1)})
end
return assert(loadfile('scripts/bench/moba_crowd_match.lua'))(options)
