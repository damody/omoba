-- 大量單位的壓力場面：信長圖、十位英雄，兩隊小兵一直補到指定總數。
-- 小兵走路、找目標、攻擊、受傷、死亡全照一般規則；這裡只決定幾隻、從兵線哪裡進場。
-- 參數 {units=2000,scene='battle',mix=各兵種幾隻,guards=每軍家裡幾隻,summons=每位英雄身邊幾隻}；scene：march 行軍、battle 三路交戰、crush 全擠中路、cast 擠在一起再加十位英雄放招。
local options=... or {}
local units=options.units or 2000
local plan=dofile('scripts/lua_data/moba_role_match.lua')
local scenes={
  march={opening={10,440}},
  battle={opening={250,497},refill={380,485}},
  -- 信長圖中路兩隊的路線在四成的地方交會：出生點要在那之前，過了就是錯身而過。
  crush={lanes={1},opening={290,384},refill={290,375}},
  cast={lanes={1},opening={290,384},refill={290,375}},
}
local crowd=assert(scenes[options.scene or 'battle'],'scene 要是 march、battle、crush 或 cast')
crowd.units=units
crowd.mix,crowd.guards,crowd.summons=options.mix,options.guards,options.summons
plan.showcase={start_level=16,minion_waves=true,crowd=units>0 and crowd or nil}
-- 新機器人（行為樹）用現成的預設值；不寫就是原本的機器人。
if options.bots=='v2' then
  plan.bot_ai={}
  for key,value in pairs(dofile('scripts/bot_ai/recipe.lua').DEFAULTS) do plan.bot_ai[key]=value end
end
if options.stage then options.stage(plan,options) end
return plan
