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
local function result(frame_ok,ipc_ok,errors)
  return function(args)
    assert(args[1]=='--server' and path.read(args[2])==tick)
    local list={{component='presentation_ipc',metric='wire_bytes',pass=ipc_ok}}
    for _=1,4 do list[#list+1]={component='unreal',metric='presentation_work',pass=frame_ok} end
    return 1,{thresholds=list,errors=errors or {},missing={}}
  end
end
assert(not perf.check(run,result(true,true)),'沒有玩家 log 不能算通過')
for player=1,2 do path.write(path.join(run,'p'..player,'ue-p'..player..'.log'),'x',true) end
local passed,rows,errors=perf.check(run,result(true,false,{'baseline comparison failed for presentation_ipc wire_bytes'}))
assert(passed and #rows==10 and #errors==0,'別種負載的封包大小只供參考')
assert(not perf.check(run,result(false,true)),'前端超過上限要判不通過')
assert(not perf.check(run,result(true,true,{'server: 讀不出來'})),'資料壞掉要判不通過')
assert(not perf.check(run,function() return 1 end),'沒有報告要判不通過')

-- 預設用 120 fps 的門檻，--fps 60 用凍結的舊基準；四項前端門檻是舊的一半，其餘相同。
local used
local function spy(args) for i=1,#args do if args[i]=='--baseline' then used=args[i+1] end end;return result(true,true)(args) end
perf.check(run,spy);assert(used==perf.BASELINES['120'] and used:find('omfre%-120fps'))
perf.check(run,spy,'60');assert(used==perf.BASELINES['60'] and used:find('moba%-60hz'))
assert(not pcall(perf.check,run,spy,'90'))
local json=b.lib('json')
local new,old=json.decode(path.read(perf.BASELINES['120'])).comparisons,json.decode(path.read(perf.BASELINES['60'])).comparisons
assert(#new==#old)
for i,item in ipairs(new) do
  assert(item.component==old[i].component and item.metric==old[i].metric and item.statistic==old[i].statistic and item.direction==old[i].direction)
  assert(item.limit*(item.component=='unreal' and 2 or 1)==old[i].limit,item.metric)
end

-- 整局的 99% 與超標格數：同一局取最後一行累計，歸零後另算一段再相加。
local function hist(samples,max,counts)
  return ('[2026.12.24-05.26.15:770][1]x OM_PERF_HIST {"metric":"game_frame_interval","bucket_ns":250000,"samples":%d,"max":%d,"counts":"%s"}\n'):format(samples,max,counts)
end
local function window(time,max) return ('[2026.12.24-%s:770][1]x OM_PERF {"metric":"game_frame_interval","max":%d}\n'):format(time,max) end
local text=hist(50,8300000,'33:50')..hist(197,17100000,'33:195,66:1,68:1')..window('05.26.17',17100000)..window('05.26.18',9000000)
  ..'x OM_PERF_HIST {"metric":"presentation_work","samples":1}\n'..hist(3,30000000,'33:2,120:1')
local stats=perf.frame_stats(text,'game_frame_interval',16666667)
assert(stats.samples==200 and stats.max==30000000 and stats.p99==16750000)
assert(stats.over==2 and stats.over_at_most==3,'16.5 到 16.75 毫秒那一桶分不出來')
assert(#stats.windows==1 and stats.windows[1].time=='05.26.17')
assert(#perf.reported('120')==2 and #perf.reported('60')==0)
assert(perf.frame_stats('x','game_frame_interval',1)==nil)

local ue={'D:/x/scripts/run_moba_role_ue.lua','--recipe','r'}
local out=m6.redirect(ue)
assert(out[1]:match('omfre_run%.lua$') and out[2]=='--recipe' and out[4]=='--offscreen' and #ue==3)
assert(#m6.redirect({'build','-p'})==2)
print('omfre_accept_perf_test ok')
local demo=require('omfre_accept_demo').redirect({'D:/x/scripts/run_ue.lua','--recipe','r'})
assert(demo[1]:match('omfre_run%.lua$') and table.concat(demo,' ',2)=='--interactive-selection --offscreen --recipe r')
