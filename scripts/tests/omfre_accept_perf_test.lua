-- omfre_accept_perf 與 omfre_accept_m6 的測試；不啟動任何前端。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/../?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')
local perf,m6=require('omfre_accept_perf'),require('omfre_accept_m6')

local tick='x OM_PERF {"component":"server","metric":"tick_compute"}\n'
assert(perf.server_log('a\n'..tick..'x OM_PERF {"component":"server","metric":"tick_phase"}\nb')=='a\n'..tick..'b')

local run=path.join(b.root,'target',('omfre-perf-test-%d-%d'):format(os.time(),math.random(1000,99999)))
path.write(path.join(run,'server','server.stdout.log'),tick,true)
local function hist(samples,max,counts,metric)
  return ('[2026.12.24-05.26.15:770][1]x OM_PERF_HIST {"metric":"%s","bucket_ns":250000,"samples":%d,"max":%d,"counts":"%s"}\n'):format(metric or 'game_frame_interval',samples,max,counts)
end
local function window(time,max) return ('[2026.12.24-%s:770][1]x OM_PERF {"metric":"game_frame_interval","max":%d}\n'):format(time,max) end
local function log(interval,work) return hist(200,13000000,interval or '33:200')..hist(200,10500000,work or '3:200','presentation_work') end
local function result(frame_ok,ipc_ok,errors)
  return function(args)
    assert(args[1]=='--server' and path.read(args[2])==tick)
    local list={{component='presentation_ipc',metric='wire_bytes',pass=ipc_ok}}
    local old
    for i=1,#args do old=old or args[i]==perf.BASELINES['60'] end
    for _=1,(old and 4 or 2) do list[#list+1]={component='unreal',metric='presentation_work',pass=frame_ok} end
    return 1,{thresholds=list,errors=errors or {},missing={}}
  end
end
assert(not perf.check(run,result(true,true)),'沒有玩家 log 不能算通過')
for player=1,2 do path.write(path.join(run,'p'..player,'ue-p'..player..'.log'),log(),true) end
local passed,rows,errors=perf.check(run,result(true,false,{'baseline comparison failed for presentation_ipc wire_bytes'}))
assert(passed and #rows==12 and #errors==0,'別種負載的封包大小只供參考')
assert(not perf.check(run,result(false,true)),'前端超過上限要判不通過')
assert(not perf.check(run,result(true,true,{'server: 讀不出來'})),'資料壞掉要判不通過')
assert(not perf.check(run,function() return 1 end),'沒有報告要判不通過')

-- 使用者 2026-12-24 定案：99% 的間隔 12.5、前端工作 7.5 毫秒，超過兩格時間一格都不行；只要一位玩家不過就不過。
local second=path.join(run,'p2','ue-p2.log')
local function with(text,fps) path.write(second,text,true);return (perf.check(run,result(true,true),fps)) end
assert(with(log('33:197,49:3')),'99% 剛好 12.5 可以')
assert(not with(log('33:197,50:3')),'99% 超過 12.5')
assert(with(log(nil,'3:198,40:2')) and not with(log(nil,'3:197,40:3')),'前端工作只看 99%，不看最長')
assert(not with(log()..window('05.26.17',16666668)),'超過兩格時間，一格都不行')
assert(with(log()..window('05.26.17',16666667)))
assert(not with(hist(200,8300000,'33:200')),'缺一項分布不能算通過')
assert(with('x','60'),'舊基準不看分布')
path.write(second,log(),true)

-- 預設用 120 fps 的門檻，--fps 60 用凍結的舊基準。平均是舊的一半；前端的最長改由 frame_rules 判定；其餘相同。
local used
local function spy(args) for i=1,#args do if args[i]=='--baseline' then used=args[i+1] end end;return result(true,true)(args) end
perf.check(run,spy);assert(used==perf.BASELINES['120'] and used:find('omfre%-120fps'))
perf.check(run,spy,'60');assert(used==perf.BASELINES['60'] and used:find('moba%-60hz'))
assert(not pcall(perf.check,run,spy,'90'))
local json=b.lib('json')
local new,old=json.decode(path.read(perf.BASELINES['120'])).comparisons,json.decode(path.read(perf.BASELINES['60'])).comparisons
local kept={}
for _,item in ipairs(old) do if item.component~='unreal' or item.statistic=='mean' then kept[#kept+1]=item end end
assert(#new==#kept and #old==#kept+2)
for i,item in ipairs(new) do
  assert(item.component==kept[i].component and item.metric==kept[i].metric and item.statistic==kept[i].statistic and item.direction==kept[i].direction)
  assert(item.limit*(item.component=='unreal' and 2 or 1)==kept[i].limit,item.metric)
end

-- 整局的 99% 與超標格數：同一局取最後一行累計，歸零後另算一段再相加。
local text=hist(50,8300000,'33:50')..hist(197,17100000,'33:195,66:1,68:1')..window('05.26.17',17100000)..window('05.26.18',9000000)
  ..'x OM_PERF_HIST {"metric":"presentation_work","samples":1}\n'..hist(3,30000000,'33:2,120:1')
local stats=perf.frame_stats(text,'game_frame_interval',16666667)
assert(stats.samples==200 and stats.max==30000000 and stats.p99==16750000)
assert(stats.over==2 and stats.over_at_most==3,'16.5 到 16.75 毫秒那一桶分不出來')
assert(#stats.windows==1 and stats.windows[1].time=='05.26.17')
assert(#perf.frame_rules('120')==3 and #perf.frame_rules('60')==0)
assert(perf.frame_stats('x','game_frame_interval',1)==nil)

local ue={'D:/x/scripts/run_moba_role_ue.lua','--recipe','r'}
local out=m6.redirect(ue)
assert(out[1]:match('omfre_run%.lua$') and out[2]=='--recipe' and out[4]=='--offscreen' and #ue==3)
assert(#m6.redirect({'build','-p'})==2)
print('omfre_accept_perf_test ok')
local demo=require('omfre_accept_demo').redirect({'D:/x/scripts/run_ue.lua','--recipe','r'})
assert(demo[1]:match('omfre_run%.lua$') and table.concat(demo,' ',2)=='--interactive-selection --offscreen --recipe r')
