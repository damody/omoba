-- Local Dice replay, starting at a chosen counter. This is not a match seed proof.
local stride=0x9e3779b97f4a7c15
local function mix(v)
  v=(v~(v>>30))*0xbf58476d1ce4e5b9
  v=(v~(v>>27))*0x94d049bb133111eb
  return v~(v>>31)
end
local key=mix(1~mix(9*stride))
local function draw(i,n)
  local z=mix(key+i*stride)
  return (((z>>32)*n+(((z&0xffffffff)*n)>>32))>>32)
end
return function(choose,speed,expected)
  local audit=dofile("target/codex-night-1226/W14/idle_draw_audit.lua")
  local entity="Entity(44, Generation(1))"
  local function trial(replace)
    local i=2157
    local rows={}
    local function row(tick,phase,before,after)
      rows[#rows+1]=("draw18 pid=9 entity=%s decision=%d phase=%s before=%d after=%d"):format(entity,tick,phase,before,after)
    end
    local function take(n)i=i+1;return draw(i,n) end
    local pause=700+take(1900)
    local dx,dy=take(301)-150,take(301)-150
    assert(dx==-96 and dy==12)
    row(264,"idle",2157,i)
    local one,two=take(1024),take(1024)
    local ms=(240*(660+math.min(one,two)*1160//1000)+999)//1000
    local due=math.min(270,264+(ms*60+999)//1000)
    assert(due==270)
    row(264,"propose",2160,i)
    local credit=24+due-234
    assert(credit>=40)
    local sent=replace and choose(true,true,false,false,true,speed) or "Move"
    assert(sent==(replace and expected or "Move"))
    local free=due+((90+take(131))*60+999)//1000
    assert(i==2163)
    row(270,"release",2162,i)
    assert(audit(rows,9,entity,264,{},270)==i)
    rows[3]=rows[3]:gsub("2163$","2162")
    assert(not pcall(audit,rows,9,entity,264,{},270))
    row(271,"release",2162,2163)
    assert(audit(rows,9,entity,264,{270},271)==i)
    assert(not pcall(audit,rows,9,"Entity(44, Generation(2))",264,{270},271))
    return table.concat({pause,one,two,free,credit-40,i,draw(i+1,1024)},",")
  end
  local original=trial(false)
  assert(trial(true)==original)
  if speed==175 then print("case stream",original) end
end
