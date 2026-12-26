local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local M=require('omfre_reconnect')

-- 預設的配方是信長圖，不是快速圖。
local defaults={}
for _,pair in ipairs(M.DEFAULTS) do defaults[pair[1]]=pair[2] end
local plan=assert(loadfile(dir..'/../../'..defaults['--recipe']))()
local humans=0
for _,player in ipairs(plan.players) do if player.bot==false then humans=humans+1 end end
assert(plan.map_id=='nobu' and humans==1 and defaults['--autopilot']=='lane_v0')

local out=table.concat(M.arguments({'-om-player=1','-om-log=D:/a/ue-p1.log','-om-autopilot=lane_v0',
  '-om-autopilot-trace=D:/a/autopilot-p1.jsonl','-om-loading-screenshot=D:/a/l.png','-om-loading-map-screenshot=D:/a/m.png'},'F',1),'\n'):gsub('\\','/')
assert(out=='-om-player=1\n-om-log=F/client.log\n-om-autopilot=lane_v0\n-om-autopilot-trace=F/autopilot-p1.jsonl\n-om-loading-screenshot=F/loading.png\n-om-loading-map-screenshot=F/loading-map.png',out)

local log='x OM_MATCH_STATE player=1 phase=0 alive=1 tick=5\nx OM_MATCH_STATE player=1 phase=1 alive=1 winner=0 tick=900\n'
  ..'OM_OWNER_ECONOMY player=1 gold=5\nOM_LOADING_SCREEN dismissed\n'
local function ack(intent,result,tick) return ('{"event":"authority","tick":%d,"autopilot_intent":"%s","ack_result":"%s"}\n'):format(tick,intent,result) end
local seen=M.observe(log,ack('move_lane','accepted',950)..ack('attack_unit','accepted',960)..ack('cast_q','rejected',970)..'{"event":"auth',1)
assert(seen.playing and seen.first_tick==900 and seen.last_tick==970 and seen.moves==1 and seen.others==1 and seen.rejected==1)
assert(not M.observe(log,ack('move_lane','accepted',950),1).playing,'只有移動不算可以操作')
assert(not M.observe(log,ack('move_lane','rejected',950)..ack('shop_buy','accepted',951),1).playing)
assert(not M.observe('',ack('move_lane','accepted',950)..ack('shop_buy','accepted',951),1).playing)

local function open(first,last) return {closed=true,how='x',seen={playing=true,dismissed=true,moves=1,others=1,rejected=0,first_tick=first,last_tick=last}} end
assert(select(2,M.verdict({open(1,10),open(11,20),open(25,30)},3)))
assert(not select(2,M.verdict({open(1,10),open(11,20)},3)),'少開一次不算通過')
assert(not select(2,M.verdict({open(1,10),open(5,20),open(25,30)},3)),'時間倒退代表不是同一局')
local stuck=open(11,20);stuck.closed=false
assert(not select(2,M.verdict({open(1,10),stuck,open(25,30)},3)))
local ended=open(11,20);ended.seen.terminated='finished'
assert(not select(2,M.verdict({open(1,10),ended,open(25,30)},3)))

-- 結束代碼：直接中止的不看，其他要是 0；沒記到代碼不影響舊紀錄。
local crashed=open(11,20);crashed.exit_code,crashed.exit_text=0xC0000005,'0xC0000005'
assert(not select(2,M.verdict({open(1,10),crashed,open(25,30)},3)))
crashed.how='直接中止'
assert(select(2,M.verdict({open(1,10),crashed,open(25,30)},3)))
local unread=open(11,20);unread.exit_error='等候程序不見了'
local unread_rows,unread_ok=M.verdict({open(1,10),unread,open(25,30)},3)
assert(not unread_ok,'讀不到代碼不能悄悄通過')
local shown;for _,row in ipairs(unread_rows) do if not row.ok then shown=row.detail end end
assert(shown:find('等候程序不見了',1,true),'要印出原因')
unread.how='直接中止';assert(select(2,M.verdict({open(1,10),unread,open(25,30)},3)))
local clean=open(11,20);clean.exit_code,clean.exit_text=0,'0'
assert(select(2,M.verdict({open(1,10),clean,open(25,30)},3)))

-- 連續多局的參數檢查。
local series=require('omfre_run_series')
local run=series.options({'--client-exe','D:/x/om.exe','--managed-rounds','2','--managed-final-round-seconds','60','--autopilot','lane_v0','--round-time-box-seconds','600'})
assert(run.options.managed_rounds==2 and not run.default_exe and table.concat(run.args,' '):find('--managed-rounds 2',1,true))
assert(not pcall(series.options,{'--autopilot','lane_v0'}),'自動操作要有時間上限')
assert(series.options({'--interactive-selection'}).options.interactive_selection,'連續局可以每局先選角')
assert(run.options.frame_cap=='120','沒指定時補 120')
assert(series.options({'--client-exe','D:/x/om.exe','--frame-cap','60'}).options.frame_cap=='60')
print('omfre_reconnect_test ok')
