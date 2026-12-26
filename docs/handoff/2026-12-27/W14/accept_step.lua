-- Earliest possible driver step, conditional on no replacement or rate/animation block.
local w="target/codex-night-1226/W14/"
local json=require("tools.lua.lib.json")
local function src(p)
  local f <close> =assert(io.open(p))
  return (f:read("a"):gsub("%s+",""))
end
local main=src(w.."v3-cap-main.rs")
assert(main:find("role_bot_inputs%(.-letresult=step_tick%(") and main:find("driver.step(world,inputs)?",1,true))
local root=src(w.."lock-v3-root.rs")
assert(root:find("lettick=world.read_resource::<Tick>().0;",1,true))
assert(root:find("profile.hands(settings.plan.apm,settings.plan.reaction_ms)",1,true))
assert(root:find("letrecheck=seat.is_some()&&state.config.mana_enabled&&brain.outlet.payment_due(tick);",1,true))
local p=src(w.."lock-v3-persona.rs")
local function list(pattern)
  local a={}
  for n in assert(p:match(pattern)):gmatch("%d+") do a[#a+1]=tonumber(n) end
  assert(#a==10)
  return a
end
local cap,floor=list("cap%.min%(%[([%d,]+)%]"),list("floor%.max%(%[([%d,]+)%]")
local function calc(base,tier,weight)
  local reaction=math.max(base.reaction_ms,floor[tier] or 0)
  local apm=math.min(base.apm,cap[tier] or base.apm)
  local function wait(u)
    local ms=((reaction*weight//100)*(660+u*1160//1000)+999)//1000
    return (ms*60+999)//1000
  end
  return reaction,apm,3600//apm,103+wait(0),103+wait(1023)
end
local function report(name)
  local r=json.read(name..".report.json")
  assert(r.tick_rate_hz==60 and r.plan.map_id=="nobu" and r.plan.think_hz==5)
  return r.plan.bot_ai
end
local show="target/codex-night-1226/W23/show-lock/d8c32f2c968059b06efe80fc691ebfdf2c8b67905c06f3a211b59527dffa096f-r2/"
for _,name in ipairs({w.."v3-reports/v2-relock",w.."v3-reports/v3-relock",show.."show1",show.."normal1"})do
  local b=report(name)
  local tiers={}
  if b.version=="v3" then
    assert(#b.profiles==9)
    for _,seat in ipairs(b.profiles) do
      assert(cap[seat.tier])
      tiers[seat.tier]=(tiers[seat.tier] or 0)+1
    end
  else assert(b.version=="v2");tiers[0]=9 end
  for i=0,10 do if tiers[i] then
    local ms,apm,gap,a,z=calc(b,i,110)
    local _,_,_,l,h=calc(b,i,90)
    print(name:match("[^/]+$"),i,tiers[i],ms,apm,gap,a,z,l,h)
  end end
end
local cmd=src("omoba-core/src/runtime/native/tick/hero_command_tick.rs")
local m=assert(cmd:match("HeroCommand::MoveTo{pos:target}=>(.-)HeroCommand::AttackMove{pos:target}=>"))
assert(not m:find("attack_move_should_hold") and cmd:find("ifattack_move_should_hold",1,true))
local r=620*1024
assert((r+1+7520)^2+9216^2-r^2==9691365057)
assert(7390^2+(r+1-9320)^2-r^2==-11691437579)
-- W23 166. No collision or steering, final positive-y waypoint.
local move=src("omoba-core/src/runtime/native/tick/hero_move_tick.rs")
assert(move:find("distance<=snap_threshold",1,true))
for d=5950,5952 do
  local length=math.floor(math.sqrt((d*d//1024)*1024))
  local snap=length<=5950
  local step=snap and d or ((d*1024//length)*5950//1024)
  assert(snap==(d<=5951) and (r+1-step)==(d==5951 and 628930 or 628931))
end
-- This gate checks hands and other plan fields only, not executable provenance.
local function compare(a,b)
  local old,new=a.bot_ai,b.bot_ai
  assert(old.version=="v2" and new.version=="v3" and #new.profiles==9)
  local function normalized(plan)
    local copy={}
    for k,v in pairs(plan) do if k~="bot_ai" then copy[k]=v end end
    return json.encode(copy)
  end
  assert(normalized(a)==normalized(b),"other settings differ")
  local seen,expected={},{}
  for _,player in ipairs(a.players) do
    if player.bot then expected[player.player_id]=true end
  end
  for _,ai in ipairs({old,new})do
    assert(ai.apm>=20 and ai.apm<=600 and ai.reaction_ms>=50 and ai.reaction_ms<=2000)
  end
  local ms,apm=calc(old,0,110)
  for _,s in ipairs(new.profiles)do
    assert(expected[s.player_id] and cap[s.tier] and not seen[s.player_id])
    seen[s.player_id]=true
    local x,y=calc(new,s.tier,110)
    assert(ms==x and apm==y,"effective hands differ")
  end
  for id in pairs(expected) do assert(seen[id]) end
end
local a=json.read(w.."v3-reports/v2-relock.json")
local b=json.read(w.."v3-reports/v3-relock.json")
local ok,err=pcall(compare,a,b)
assert(not ok and err:find("effective hands differ",1,true),err)
for tier=1,10 do
  for _,s in ipairs(b.bot_ai.profiles) do s.tier=tier end
  assert(pcall(compare,a,b)==(tier>=9))
  local ms,apm=calc(b.bot_ai,tier,110)
  local _,_,_,first=calc(b.bot_ai,tier,90)
  local _,_,_,back=calc(b.bot_ai,tier,85)
  print("tier",tier,"earliest 90/85",first,back,"slack for 102 start",122-first,122-back)
  local old=a.bot_ai
  a.bot_ai={version="v2",apm=apm,reaction_ms=ms}
  compare(a,b)
  a.bot_ai=old
end
print("locked pair rejected, 10 same-hand synthetic controls passed")
local first=b.bot_ai.profiles[1]
local id=first.player_id
for _,bad in ipairs({1,999,b.bot_ai.profiles[2].player_id}) do
  first.player_id=bad
  assert(not pcall(compare,a,b))
end
first.player_id=id
first.tier=8
assert(not pcall(compare,a,b))
first.tier=10
b.mana_enabled=false
assert(not pcall(compare,a,b))
print("human, absent, duplicate, one slow seat, mana mismatch rejected")
