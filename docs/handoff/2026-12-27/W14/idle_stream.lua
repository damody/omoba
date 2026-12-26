-- Conditional C12. Index draws from entry to fidget, never infer a seed.
local root="omoba-core/src/runtime/native/moba_match/bots/ai/"
local function read(name)
  local f <close> =assert(io.open(root..name..".rs"))
  return f:read("a")
end
assert(read("dice"):find("self.below(1024).min(self.below(1024))",1,true))
assert(read("tree"):find("fn fidget.-mind.roll%(1900%).-between%(%-150,150%).-side%(%),side%(%)%.?.-mind.walk%(to,60%)"))
assert(read("outlet"):find("if self.credit<period.-return None;.-self.pending.take.-self.credit%-=period.-dice.between%(90,220%)"))
local function run(mode,draw,dx,credit,covered)
  local index=0
  local function take(value) index=index+1;return value end
  take(0);take(dx);take(12)
  local due=270
  if mode~="early" then
    local unit=math.min(take(draw),take(1023))
    local ms=(240*(660+unit*1160//1000)+999)//1000
    due=math.min(264+(ms*60+999)//1000,math.max(265,due))
  end
  assert(due==270)
  if mode=="early" and covered then return "drop",index end
  local release=due
  if credit<40 then
    release=due+40-credit
    credit=40
    assert(index==(mode=="early" and 3 or 5))
  end
  -- 270/271 only. No new think between these two checks.
  assert(release<=271)
  local back=mode=="early" or mode=="late" and dx==-96 and not covered
  local gap=take(90+(index*17)%131)
  return back and "Back" or "Move",index,release+(gap*60+999)//1000,credit-40
end
for unit=0,1023 do
  for _,credit in ipairs{39,60} do
    for _,dx in ipairs{-95,-96} do
      for _,covered in ipairs{false,true} do
        local _,i,g,c=run("original",unit,dx,credit,covered)
        local key,j,h,d=run("late",unit,dx,credit,covered)
        assert(i==6 and j==i and g==h and c==d)
        assert((key=="Back")== (dx==-96 and not covered))
      end
    end
  end
end
assert(select(2,run("early",0,-96,60,false))==4)
assert(select(2,run("early",0,-96,60,true))==3)
print("8192 indexed release comparisons, 2 early controls. Local draw counts only.")
