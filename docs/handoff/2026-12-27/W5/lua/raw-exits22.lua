-- Private immutable copy of four host observations. No execution or file lookup.
local j=dofile('target/codex-night-1226/W11/evidence_json.lua')
local function valid(x)
 assert(type(x)=='table'and not getmetatable(x)and (x.unknown==nil or x.unknown==false))
end
local function exact(x,keys)
 valid(x)
 local s={}
 for k in keys:gmatch('%S+')do s[k]=true;assert(x[k]~=nil)end
 for k in pairs(x)do assert(s[k])end
end
local function integer(v)assert(math.type(v)=='integer' and v>=0)end
local function match(a,b)
 assert(a==b and math.type(a)==math.type(b))
end
local function same(id,ref,label)
 valid(id)
 for k in pairs(id)do assert(k=='pid'or k=='creation_token'or k=='executable'or(k=='label'and label and id.label==label))end
 for _,k in ipairs{'pid','creation_token','executable'}do match(id[k],ref[k])end
end
local function decode(s)
 assert(type(s)=='string'and #s>0 and #s<=9441280)
 return j.decode(s)
end
return function(before,raw,job)
 local n=decode(before).native
 local e=decode(raw)
 assert(#e==4)
 for k in pairs(e)do integer(k);assert(k>=1 and k<=4)end
 local waiter=e[1]
 exact(waiter,'kind run session job server waiter at exit_code')
 assert(waiter.kind=='waiter_retired'and waiter.job==job and waiter.run==n.run)
 match(waiter.session,n.session);integer(waiter.session);integer(waiter.at);assert(waiter.at>0)
 match(waiter.exit_code,0)
 same(waiter.waiter,n.children[1]);same(waiter.server,n.children[2])
 for i=2,4 do
  exact(e[i],'schema identity retired exit_code')
  assert(e[i].schema=='omoba-owned-run-exit/1'and e[i].retired==true)
  local code=e[i].exit_code
  integer(code);assert(code==0 or (i~=3 and code==1))
  same(e[i].identity,n.children[i])
 end
 local spent=false
 return function(after,...)
  assert(not spent);spent=true
  assert(select('#',...)==0)
  local post=decode(after).post
  assert(post.cleanup.waiter_retired==true)
  exact(post.processes,'server unreal-p1 runtime-p1')
  for i,name in ipairs{'server','unreal-p1','runtime-p1'}do
   local item,prior=post.processes[name],e[i+1]
   same(item.exit.identity,prior.identity,name)
   same(item.ready.identity,prior.identity,name)
   same(item.owned,prior.identity,name)
   match(item.row.pid,prior.identity.pid);match(item.row.executable,prior.identity.executable)
   match(item.exit.exit_code,prior.exit_code);match(item.row.exit_code,prior.exit_code)
   match(item.exit.schema,prior.schema);match(item.exit.retired,prior.retired)
   if prior.exit_code~=0 then assert(item.row.stopped_by_launcher==true)end
  end
  return true
 end
end
