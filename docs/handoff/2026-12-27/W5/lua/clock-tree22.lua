-- Checks the independent owner clock against the same sealed observation used by the tree review.
local d='target/codex-night-1226/'
local j=dofile(d..'W11/evidence_json.lua')
local sha=dofile('scripts/site/sha256.lua').hex
local owner=dofile(d..'W4/direct-candidate/owner_time_v2.lua')
local tree=dofile(d..'W5/tree-review22.lua')
local function clock(pin,observation_digest,raw,digest)
 assert(type(raw)=='string' and #raw<=1048576 and sha(raw)==digest)
 local x=j.decode(raw)
 assert(x.observation_sha256==observation_digest)
 local pre=j.decode(x.before).native
 local front=pre.children[3]
 assert(pre.run==pin.run and pre.session==pin.session)
 assert(front.pid==pin.pid and front.creation_token==pin.creation_token)
 local observed=j.decode(x.after).post
 assert(observed.cleanup.waiter_retired==true)
 local finish=owner(x.before,x.exits,x.job,x.codes,x.ends)
 finish(x.after,x.cleanup_at)
 return true
end
local function attach(index,index_digest,pin,observation_digest,clock_raw,clock_digest)
 assert(clock(pin,observation_digest,clock_raw,clock_digest))
 return tree.attach(index,index_digest,pin,observation_digest)
end
return {clock=clock,attach=attach}
