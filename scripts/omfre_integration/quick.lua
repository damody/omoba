-- 驗收用：快速圖單人局，十分鐘內會分出勝負。
local plan=dofile('scripts/lua_data/moba_single_player_quick.lua')
for _,seat in ipairs(plan.players) do if seat.player_id==1 then seat.hero='hattori_hanzo' end end
return plan
