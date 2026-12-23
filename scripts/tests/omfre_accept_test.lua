local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local accept=require('omfre_accept')
local function status(rows) local out={} for _,r in ipairs(rows) do out[r.name]=r.status end return out end
local function yes(n) return {attempts=n,ack_accepted=n,ack_rejected=0,local_dispatched=n} end

local intents={}
for _,name in ipairs({'move_route','attack_unit','cast_q_instant','upgrade_q','shop_buy','shop_sell','shop_undo','shop_quick_buy','minimap_move','scoreboard','chat_send'}) do intents[name]=yes(1) end
local trace='{"event":"match_finished","tick":9,"winner_team":2,"local_team":1}\n'
local log='OM_LOADING_SCREEN dismissed player=1'
local got=status(accept.player({intents=intents},trace,log,true))
for name,value in pairs(got) do assert(value==(name=='回城' and 'NOT_TRIED' or 'PASS'),name..value) end

-- 有嘗試但後端沒接受、必要操作沒做、沒打完，都是失敗。
intents.recall={attempts=2,ack_accepted=0,ack_rejected=2}
intents.shop_undo=nil
got=status(accept.player({intents=intents},'','',false))
for _,name in ipairs({'回城','商店復原','打到結束','結算畫面','載入完成'}) do assert(got[name]=='FAIL',name) end
assert(got['移動']=='PASS')
assert(status(accept.player(nil,'','',false))['移動']=='FAIL')
assert(accept.audit('不存在.exe','x')=='FAIL')
print('omfre_accept_test ok')
