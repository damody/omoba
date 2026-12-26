package.path='scripts/?.lua;'..package.path
local check=require('check_netem_outage')
local b=require('_bootstrap');local path,json=b.lib('path'),b.lib('json')

local function fixture(name,runtime1,runtime6,server,outages)
  local root=path.join(b.root,'target','tests','netem-outage',name)
  for _,dir in ipairs({'netem','server','p1','p6'}) do path.mkdir_p(path.join(root,dir)) end
  path.write(path.join(root,'netem','proxy-evidence.json'),json.encode({schema_version=2,status='PASS',outages=outages}),true)
  path.write(path.join(root,'server','match-plan.json'),json.encode({players={{player_id=1,team_id=1,bot=false},{player_id=2,team_id=1,bot=true},{player_id=6,team_id=2,bot=false}}}),true)
  path.write(path.join(root,'server','server.stdout.log'),server,true)
  path.write(path.join(root,'p1','runtime-p1.stderr.log'),runtime1,true)
  path.write(path.join(root,'p6','runtime-p6.stderr.log'),runtime6,true)
  return root
end
local windows={
  {team_id=1,scheduled_at_ms=90000,scheduled_duration_ms=10000,actual_start_ms=1,actual_end_ms=2,dropped_client_to_server=9,dropped_server_to_client=600},
  {team_id=2,scheduled_at_ms=420000,scheduled_duration_ms=40000,actual_start_ms=3,dropped_client_to_server=30,dropped_server_to_client=1800},
}
-- Lost for longer than the link lives: the hero walks home, and is handed back after the rejoin.
local LOST='authority link stalled\nauthority link lost: no replica progress\n'
local BACK=LOST..'client-runtime rejoined\n'
local HOME='KCP link lost session=x\n[unattended] 玩家 6 已 10 秒沒有訊息，英雄走回基地\n'
local REJOINED='KCP player rejoined player=6 \n'
local HANDED='[unattended] 玩家 6 回來了，交還英雄\n'
local FINE='authority link stalled\nauthority link recovered\n'
local good=fixture('good',FINE,BACK,HOME..REJOINED..HANDED,windows)
local ok,gates=check.check(good)
assert(ok,json.encode(gates))
-- Each of these fails the run.
for name,case in pairs{
  desync={FINE,BACK,HOME..REJOINED..HANDED..'observer mismatch team=1\n'},
  stuck={'authority link stalled\n',BACK,HOME..REJOINED..HANDED},
  ['silent-server']={FINE,BACK,(HOME:gsub('KCP link lost',''))..REJOINED..HANDED},
  ['not-back']={FINE,LOST,HOME..REJOINED..HANDED},
  ['left-standing']={FINE,BACK,'KCP link lost\n'..REJOINED..HANDED},
  ['kept-the-hero']={FINE,BACK,HOME..REJOINED},
  ['somebody-else']={FINE,BACK,HOME..REJOINED..HANDED:gsub('6','1')},
} do assert(not check.check(fixture(name,case[1],case[2],case[3],windows)),name) end
print('netem outage verdict: gates passed')
