-- 驗收用：信長圖單人局，16 級開始，打到主堡倒下、跳出結算。
local plan=dofile('scripts/omfre_integration/nobu.lua')
plan.showcase={start_level=16,minion_waves=true}
return plan
