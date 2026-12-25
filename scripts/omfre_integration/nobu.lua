-- 驗收用：信長地圖單人局。
local plan=dofile('scripts/lua_data/moba_single_player.lua')
plan.map_id='nobu'
for _,seat in ipairs(plan.players) do if seat.player_id==1 then seat.hero='inaba_ittetsu' end end
return plan
