local w='target/codex-night-1226/W14/'
local other=w..'../W23/'
local json=require('tools.lua.lib.json')
local function copy(t)return json.decode(json.encode(t)) end
local function read(name)
  local f <close> =assert(io.open(other..name,'rb'))
  return (f:read('a'):gsub('\r\n','\n'))
end
-- Remove the staging function and both calls. No W23 file is written.
local src,n=read('lobby-isolation.lua'):gsub("local function stage%(folder%).-stage%('lobby%-after'%)","apply('lobby-isolation')")
assert(n==1 and not src:find('stage%(') and not src:find('io.open',src:find('local sequence')))
local x=assert(load(src,'@memory-lobby'))()
for _,name in ipairs{'finished-order','../W17/show-context','package-mode','mana-base'}do x.apply(name) end
package.loaded.moba_demo_rules=assert(load(x.files['scripts/moba_demo_rules.lua'],'@scripts/moba_demo_rules.lua'))()
local probe=arg[1]=='probe'
local host=arg[1]=='host' or probe
local integrated=arg[1]=='w10' or host
if integrated then x.apply('../W10/mana9') end
if host then
  local generated={}
  for k,v in pairs(x.files) do generated[k]=v end
  dofile(w..'mana_host.lua')(generated)
  x.apply('../W14/mana-after-w10')
  for k,v in pairs(generated) do assert(v==x.files[k],k) end
  assert(not x.files['scripts/matched_match.lua']:find('tools.lua.lib.json',1,true))
  if probe then
    for _,name in ipairs{'lobby-lock-after-w14','lobby-required','show-after-mana.optional'} do x.apply(name) end
  end
end
local function module(name)
  return assert(load(x.files['scripts/'..name..'.lua'],'@scripts/'..name..'.lua','t',setmetatable({arg={}},{__index=_G})))()
end
if integrated then
  x.launch=module('moba_role_launch')
  package.loaded.moba_role_launch=x.launch
end
local mm=module('matched_match')
package.loaded.matched_match=mm
local play=module('omfre_play')
package.loaded.omfre_play=play
local mode=dofile(other..'mode-policy.lua')
local adapt=dofile(other..'persona-seat.lua')
local apply=dofile(w..'mana_seat.lua')
local baseline=json.encode(x.recipe)
local function package_check()
  local body=x.files['scripts/match_launch_files.lua']
  local script=assert(body:match("(  local match={schema_version=1,match_id='test'.-)  b.lib%('host'%)"))
  assert(load(script,'@scripts/match_launch_files.lua','t',setmetatable({recipe=x.recipe,json=json},{__index=_G})))()
end
local positive,rejected,unchanged=0,0,0
local function reject(fn,...)
  assert(not pcall(fn,...),'unexpected acceptance')
  rejected=rejected+1
end
local function lock(plan)
  local out=require('export_moba_role_plan').server_fields(plan)
  local round=json.decode(json.decode(assert(out:match('MATCH_ROLE_PLAN_JSON=([^\n]+)'))))
  assert(json.encode(round)==json.encode(plan))
end
for i=1,4 do
  local fixture=json.read(w..'mana-example-'..i..'.json')
  local policy=fixture.sustain.mana
  for _,pair in ipairs{{1,0},{0,2},{3,1},{5,4},{5,5}}do
    for _,tag in ipairs{'normal','show'} do
      local args=tag=='normal' and {} or {'--demo'}
      local e=x.env(x.files['scripts/omfre_play.lua'],play.options(args),x.recipe)
      for _,enabled in ipairs{false,true}do
        local r,people,flags
        if integrated then
          assert(e.OMB_LOBBY_MODE==tag and e.OMB_GENERAL_MANA==nil)
          x.launch.REGULAR_MANA=enabled
          local function seated()return mm.lobby_seat(x.recipe,x.match(pair[1],pair[2]),e.OMB_LOBBY_MODE,e.OMB_BOT_AI,e.OMB_DEMO_RULES,e.OMB_SELECTION_HEROES) end
          mm.REGULAR_AI=nil
          r,people=seated()
          if host then
            if pair[1]==1 and tag=='normal' then package_check() end
            mm.REGULAR_AI={ai=fixture.bot_ai,sustain=policy}
            local actual=seated()
            local expected=r
            if tag=='normal' and enabled then expected=apply(adapt(r,tag,fixture.bot_ai),tag,policy) end
            assert(json.encode(actual)==json.encode(expected),'host integration mismatch')
            if pair[1]==1 and tag=='normal' then package_check() end
          end
          flags={mode=e.OMB_LOBBY_MODE}
          assert((r.mana_enabled==true)==(enabled and tag=='normal'))
          assert(not r.bot_ai or r.bot_ai.version=='v2')
        else
          r,people,flags=mode.seat(play,mm,x.recipe,x.match(pair[1],pair[2]),tag,{mana=enabled,vote=false},e)
        end
        assert(flags.mode==tag and not r.sustain.mana)
        if tag=='normal' then r=adapt(r,flags.mode,fixture.bot_ai) end
        local original=json.encode(r)
        assert(apply(r,flags.mode,nil)==r)
        if tag~='normal' or not enabled then
          reject(apply,r,tag,policy)
          assert(not r.mana_enabled)
          unchanged=unchanged+1
        else
          local a=apply(r,flags.mode,policy)
          lock(a)
          if pair[1]+pair[2]==10 then
            assert(not a.bot_ai and not a.sustain.mana)
            unchanged=unchanged+1
          else
            assert(a.sustain.mana and a.sustain.mana~=policy)
            local changed=copy(a)
            changed.sustain.mana.leave_base_at_per_mille=849
            reject(x.launch.assert_final_roster,a,changed)
            reject(apply,a,flags.mode,policy)
            for _,v in ipairs{{0,1},{1,1},{2,1},{1,1001},{0.5,5}}do
              reject(apply,r,flags.mode,{recall_below_per_mille=v[1],leave_base_at_per_mille=v[2]})
            end
            local bad=copy(r);bad.bot_ai.profiles[1].player_id=100
            reject(apply,bad,flags.mode,policy)
            local dirty=copy(policy);dirty.mana_enabled=true
            reject(apply,r,flags.mode,dirty)
            local clean=copy(a);clean.sustain.mana=nil
            assert(json.encode(clean)==original)
            positive=positive+1
          end
        end
        assert(json.encode(r)==original and json.encode(x.recipe)==baseline)
      end
    end
  end
end
assert(positive==16 and unchanged==64 and rejected==204)
print('post-seat only',positive,'unchanged',unchanged,'rejections',rejected)
if host then
  local samples={}
  x.launch.REGULAR_MANA=true
  for i=1,4 do
    local fixture=json.read(w..'mana-example-'..i..'.json')
    for tier=1,10 do
      for _,p in ipairs(fixture.bot_ai.profiles)do p.tier=tier end
      mm.REGULAR_AI={ai=fixture.bot_ai,sustain=fixture.sustain.mana}
      for _,match in ipairs{x.match(1,0),x.match(0,1)}do
        local plan=mm.lobby_seat(x.recipe,match,'normal','new','','')
        assert(plan.bot_ai.version=='v3' and #plan.bot_ai.profiles==9)
        if probe and #samples==0 then
          json.write(w..'probe-v3.json',plan,true)
          local v2=copy(plan);v2.bot_ai.version='v2';v2.bot_ai.profiles=nil
          json.write(w..'probe-v2.json',v2,true)
        end
        samples[#samples+1]={map_id=plan.map_id,bot_ai=plan.bot_ai,players=plan.players,sustain=plan.sustain,mana_enabled=plan.mana_enabled}
      end
    end
  end
  assert(#samples==80)
  json.write(w..'mana-wire-seats.json',samples,true)
  json.write(w..'mana-wire-sample.json',samples[1],true)
  json.write(w..'mana-wire-report.json',{scope='host-prepared-selection',plan=samples[1]},true)
end
if probe then
  local function run(name)
    local file=w..'probe-'..name
    local ok=os.execute('omb\\target\\release\\moba-config.exe --lock-plan '..file..'.json > '..file..'.report.json 2> '..file..'.err')
    if not ok then return nil,read('../W14/probe-'..name..'.err') end
    local answer=json.read(file..'.report.json')
    local src=json.read(file..'.json')
    assert(answer.scope=='host-prepared-selection' and answer.plan.mana_enabled)
    assert(json.encode(answer.plan.sustain.mana)==json.encode(src.sustain.mana))
    assert(json.encode(answer.plan.bot_ai)==json.encode(src.bot_ai))
    return answer
  end
  local control=assert(run('v2'))
  local result,err=run('v3')
  if not result then
    assert(err:find('v3',1,true) or err:find('profiles',1,true),err)
    print('V2 accepted, V3 rejected by installed decoder',err:sub(1,190))
  else print('existing V3 decoder accepted') end
end
