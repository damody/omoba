-- Frozen 0522 scheduler and probe share the first capture as their origin.
local d='target/codex-night-1226/W5/'
local sha=dofile('scripts/site/sha256.lua').hex
local read=require('tools.lua.lib.path').read
local probe=d..'input-0458/client/crates/om-game/src/session/trial/result_probe.rs'
assert(sha(read(probe,true))=='672003dc96e5c6221b0810b349fc8160bbcd853955195fb4a53323f1e0304b3e')
local old='38eb3189259fea258b5a456de0d23cff819feedae90ad0c034f86fd73eab0229'
local full='80a9dc45eddb662569c1bb91949ee72fc6ee80b4613955664bb5b45664a8aadd'
local function nat(v)assert(math.type(v)=='integer'and v>=0);return v end
local function bounds(first,prev,page)
 local elapsed=nat(prev.captured_ms)-nat(first)
 assert(elapsed>=0 and (prev.page=='score'or prev.page=='damage')and(page=='score'or page=='damage'))
 local low=(elapsed>=10000 and prev.page=='score')and 800 or 200
 local high=(elapsed<10000 or prev.page=='damage'or page=='damage')and 250 or 1000
 return low,high
end
local function sequence(frames,n,profile)
 assert(nat(n)>=3 and n<=114 and #frames==n)
 if profile~=nil then assert(profile==old or profile==full)end
 local first=nat(frames[1].captured_ms)
 local phase,entered=1
 for k in pairs(frames)do assert(nat(k)>0 and k<=n)end
 for i=1,n do
  local f=assert(rawget(frames,i))
  assert(nat(f.seq)==i and phase<=3 and f.page==(phase==2 and 'damage'or'score'))
  if profile then
   local g=f.geometry
   local nodes=g.nodes
   for _,row in ipairs{f,g}do if row.trial_source~=nil then assert(row.trial_source==profile)end end
   assert(nodes['result.tab.score']and nodes['result.tab.totals']and nodes['result.leave'])
   if profile==full then
    assert(nodes['result.scroll'] and nodes[phase==2 and 'result.totals'or'result.table'])
   else
    for k in pairs(nodes)do assert(k=='result.tab.score'or k=='result.tab.totals'or k=='result.leave')end
   end
  end
  local elapsed=nat(f.captured_ms)-first
  if i>1 then
   local p=frames[i-1]
   local low,high=bounds(first,p,f.page)
   local delta=f.captured_ms-p.captured_ms
   assert(delta>=low and delta<=high,'capture interval '..i)
  end
  if phase==2 then entered=entered or elapsed end
  if phase==1 and elapsed>=3000 or phase==2 and elapsed-entered>=3000 or phase==3 and elapsed>=60000 then phase=phase+1 end
 end
 assert(phase==4)
 return n,frames[n].captured_ms-first
end
return {bounds=bounds,sequence=sequence,old=old,full=full}
