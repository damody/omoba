-- Isolated 0522 capture schedule. Count is supplied by the owner after close, before review.
local d='target/codex-night-1226/'
local j=dofile(d..'W11/evidence_json.lua')
local scope=dofile(d..'W4/direct-candidate/journal_scope.lua')
local timing=dofile(d..'W5/timing22.lua')
local sequence=timing.sequence
local function freeze(external)
 local n=external.count
 assert(external.trial_source==timing.full,'full-node candidate required')
 assert(math.type(n)=='integer'and n>=3 and n<=114)
 local pins={count=n,notes={},trial_source=timing.full}
 local count=0
 for k,h in pairs(external.notes)do
  assert(k=='score'or k=='damage'or(math.type(k)=='integer'and k>=2 and k<=n))
  assert(type(h)=='string'and #h==64 and h:match('^[0-9a-f]+$'))
  pins.notes[k]=h;count=count+1
 end
 assert(count==n and pins.notes.score and pins.notes.damage)
 for _,key in ipairs{'trial','journal','reference','manifest'}do
  local h=external[key]
  assert(type(h)=='string'and #h==64 and h:match('^[0-9a-f]+$'))
  pins[key]=h
 end
 local spent=false
 return function(p,c,content,r,m,a,trial,raw,source,notes,layouts,...)
  assert(not spent);spent=true
  assert(select('#',...)==0 and #raw<=9441280)
  sequence(j.decode(raw).frames,n,timing.full)
  local out=scope.annotated(p,c,content,r,m,a,trial,raw,pins,source,notes,layouts)
  assert(out.samples==n and out.manual_required and out.can_launch==false and out.live_accepted==false)
  return out
 end
end
return {freeze=freeze,sequence=sequence}
