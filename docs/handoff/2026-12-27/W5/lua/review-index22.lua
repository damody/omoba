-- Typed transport for a separately pinned, ordered review index. No file access or launch.
local d='target/codex-night-1226/'
local j=dofile(d..'W11/evidence_json.lua')
local sha=dofile('scripts/site/sha256.lua').hex
local specific=dofile(d..'W4/direct-candidate/trial0522.lua')
local function exact(t,list)
 local valid={}
 for k in list:gmatch('%S+')do assert(t[k]~=nil);valid[k]=true end
 for k in pairs(t)do assert(valid[k])end
end
local function slots(n)
 assert(math.type(n)=='integer'and n>=3 and n<=114)
end
local function hash(v)
 assert(type(v)=='string'and #v==64 and v:match('^[0-9a-f]+$'))
end
local function key(i,k)return i==1 and 'score'or i==k and 'damage'or i end
local function read(raw,pin)
 hash(pin)
 assert(type(raw)=='string'and #raw<=32768 and sha(raw)==pin)
 local t=j.decode(raw)
 exact(t,'schema count damage_seq trial_source trial journal manifest reference notes')
 assert(t.schema=='omfre.review-index/1')
 slots(t.count)
 assert(math.type(t.damage_seq)=='integer'and t.damage_seq>1 and t.damage_seq<t.count)
 for _,k in ipairs{'trial_source','trial','journal','reference','manifest'}do hash(t[k])end
 local notes={}
 for i in pairs(t.notes)do assert(math.type(i)=='integer'and i>=1 and i<=t.count)end
 for i=1,t.count do
  local row=assert(t.notes[i])
  exact(row,'seq sha256')
  assert(math.type(row.seq)=='integer'and row.seq==i)
  hash(row.sha256)
  notes[key(i,t.damage_seq)]=row.sha256
 end
 t.notes=notes
 return t
end
local function encode(pins,k)
 slots(pins.count)
 local wire={schema='omfre.review-index/1',count=pins.count,damage_seq=k,notes={}}
 local n=0
 for _ in pairs(pins.notes)do n=n+1 end
 assert(n==pins.count)
 for i=1,n do wire.notes[i]={seq=i,sha256=assert(pins.notes[key(i,k)])}end
 for _,v in ipairs{'trial_source','trial','journal','reference','manifest'}do hash(pins[v]);wire[v]=pins[v]end
 local raw=j.encode(wire)
 read(raw,sha(raw))
 return raw
end
local function attach(raw,pin)
 local t=read(raw,pin)
 local review=specific.freeze(t)
 local used=false
 return function(p,c,content,r,...)
  assert(not used);used=true
  assert(sha(r)==t.reference and j.decode(r).review.damage_seq==t.damage_seq)
  return review(p,c,content,r,...)
 end
end
return {encode=encode,read=read,attach=attach}
