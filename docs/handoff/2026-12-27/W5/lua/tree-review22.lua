-- Optional visual diagnostics use review-index22 directly. This entry also requires
-- separately pinned evidence collected by the native host from the held tree.
local root='target/codex-night-1226/'
local j=dofile(root..'W11/evidence_json.lua')
local sha=dofile('scripts/site/sha256.lua').hex
local join=dofile(root..'W4/direct-candidate/join.lua')
local index=dofile(root..'W5/review-index22.lua')
local function decode(raw,digest,limit)
 assert(type(raw)=='string' and #raw<=limit and sha(raw)==digest)
 return j.decode(raw)
end
local function bind(identity,observation_digest)
 assert(type(observation_digest)=='string' and #observation_digest==64 and observation_digest:match('^[0-9a-f]+$'))
 local check=join(identity)
 local used=false
 return function(raw,digest,scan,observation,life)
  assert(not used);used=true
  local obs=decode(observation,observation_digest,4194304)
  local journal=decode(raw,digest,9441280)
  return check(scan,obs,journal,life)
 end
end
local function attach(raw,pin,identity,observation_digest)
 local gate=bind(identity,observation_digest)
 local review=index.attach(raw,pin)
 local receipt=index.read(raw,pin)
 return function(p,c,content,r,m,a,trial,journal,source,notes,layouts,scan,observation,life)
  local result=gate(journal,receipt.journal,scan,observation,life)
  assert(result.checked==receipt.count)
  return review(p,c,content,r,m,a,trial,journal,source,notes,layouts)
 end
end
return {bind=bind,attach=attach}
