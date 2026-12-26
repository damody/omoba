-- Generate an isolated follow-on to W10/mana9.patch. Default host settings remain V2.
local here='target/codex-night-1226/W14/'
local function read(file)
  local f <close> =assert(io.open(here..file,'rb'))
  return (f:read('a'):gsub('\r\n','\n'))
end
local function write(file,s)
  local f <close> =assert(io.open(here..file,'wb')); assert(f:write(s))
end
local function wrap(name,file)
  local body,n=read(file):gsub("local json=require%('tools%.lua%.lib%.json'%)\n","")
  assert(n==1,'reuse matched_match local json')
  return "local "..name.."=(function()\n"..body:gsub("\n*$","\n").."end)()\n"
end
return function(files)
  local parts={}
  local function edit(name,changes)
    local path="scripts/"..name..".lua"
    local base=assert(files[path])
    local text=base
    for _,pair in ipairs(changes)do
      local i,j=text:find(pair[1],1,true)
      assert(i and not text:find(pair[1],j+1,true),pair[1])
      text=text:sub(1,i-1)..pair[2]..text:sub(j+1)
    end
    assert(load(text,'@'..path))
    files[path]=text
    local a,b='host-before-'..name..'.lua','host-after-'..name..'.lua'
    write(a,base);write(b,text)
    local p=assert(io.popen('git diff --no-index --no-ext-diff --ignore-cr-at-eol -- '..here..a..' '..here..b,'r'))
    local diff=assert(p:read('a'):match('\n(@@ .*)'));p:close()
    parts[#parts+1]='--- a/'..path..'\n+++ b/'..path..'\n'..diff
  end
  local prefix=wrap('profiles_for','../W23/persona-seat.lua')..wrap('mana_for','mana_seat.lua')
  edit('matched_match',{
    {'function M.lobby_seat(',prefix..[[-- Host-owned only. Set after V3 integration, balance and synchronization pass.
M.REGULAR_AI=nil
function M.lobby_seat(]]},
    {"  if not show and require('moba_role_launch').REGULAR_MANA then plan.mana_enabled=true end",
     [[  if not show and require('moba_role_launch').REGULAR_MANA then
    plan.mana_enabled=true
    if M.REGULAR_AI then
      plan=profiles_for(plan,mode,assert(M.REGULAR_AI.ai))
      plan=mana_for(plan,mode,M.REGULAR_AI.sustain)
    end
  end]]},
    {"    assert((locked.plan.mana_enabled==true)==(seated.mana_enabled==true),'selection changed mana rule')",
     [[    assert((locked.plan.mana_enabled==true)==(seated.mana_enabled==true),'selection changed mana rule')
    if seated.bot_ai and seated.bot_ai.version=='v3' then
      assert(json.encode(locked.plan.bot_ai)==json.encode(seated.bot_ai),'selection changed bot AI')
      assert(json.encode(locked.plan.sustain and locked.plan.sustain.mana)==json.encode(seated.sustain and seated.sustain.mana),'selection changed bot sustain')
    end]]}
  })
  edit('match_launch_files',{
    {"    assert(json.encode(plan.bot_ai)==json.encode(seated.bot_ai),'lobby AI changed')",
     [[    if not show and seated.mana_enabled and mm.REGULAR_AI then
      local ai=assert(seated.bot_ai)
      assert(ai.version=='v3' and ai.apm==plan.bot_ai.apm and ai.reaction_ms==plan.bot_ai.reaction_ms,'V3 settings')
      local by_id={}
      for _,p in ipairs(mm.REGULAR_AI.ai.profiles) do by_id[p.player_id]=p end
      local n=0
      for _,p in ipairs(seated.players) do
        if p.bot then
          n=n+1
          local got,want=assert(ai.profiles[n]),assert(by_id[p.player_id])
          assert(got.player_id==p.player_id and got.style==want.style and got.tier==want.tier,'V3 seat')
        end
      end
      assert(n==#ai.profiles and json.encode(seated.sustain.mana)==json.encode(mm.REGULAR_AI.sustain),'V3 policy')
    else
      assert(json.encode(plan.bot_ai)==json.encode(seated.bot_ai),'lobby AI changed')
      assert(json.encode(plan.sustain)==json.encode(seated.sustain),'unexpected sustain')
    end]]}
  })
  write('mana-after-w10.patch',table.concat(parts))
end
