local repo = require('tools.lua.lib.platform').repo_root:gsub(string.char(92), '/')
local d='target/codex-night-1226/'
local w=d..'W5/'
local j=dofile(d..'W11/evidence_json.lua')
local sha=dofile('scripts/site/sha256.lua').hex
local settlement=dofile(d..'W11/settlement.lua')
local function eq(x,y)assert(x==y and math.type(x)==math.type(y))end
local function array(t,n)
 assert(type(t)=='table'and not getmetatable(t))
 for i=1,n do assert(rawget(t,i)~=nil)end
 for i in pairs(t)do assert(math.type(i)=='integer'and i>=1 and i<=n)end
end
local function hash(s)assert(type(s)=='string'and #s==64 and s:match('^[0-9a-f]+$'))end
local function same(a,b)
 if type(a)~='table'then return eq(a,b)end
 assert(type(b)=='table'and not getmetatable(b))
 for k,v in pairs(a)do same(v,b[k])end
 for k in pairs(b)do assert(a[k]~=nil)end
end
-- journal is the original immutable owner return, already verified against trial.jsonl.
return function(journal,pin,ref)
 assert(type(journal)=='string'and #journal<=9441280 and sha(journal)==pin)
 local frames=j.decode(journal).frames
 local n=#frames;assert(n>=3 and n<=114);array(frames,n)
 local match=ref.run..'/'..ref.session..'/'..ref.pid..'/'..ref.creation_token
 local prefix=repo..'/'..w..'offscreen-'..ref.run..'/frames/'
 local first=frames[1].captured_ms
 local ids,projected={},{}
 for i,f in ipairs(frames)do
  eq(f.seq,i);eq(f.kind,'frame');eq(f.layout,f.advance);eq(f.layout,f.saved_layout)
  for _,k in ipairs{'run','session','pid','creation_token'}do eq(f[k],ref[k]);eq(f.geometry[k],ref[k])end
  for _,k in ipairs{'seq','layout','advance','page'}do eq(f.geometry[k],f[k])end
  for _,k in ipairs{'captured_ms','layout','tick','authority'}do assert(math.type(f[k])=='integer'and f[k]>=0)end
  assert(f.page=='score'or f.page=='damage')
  eq(f.winner,ref.review.winner)
  if i>1 then
   local prev=frames[i-1]
   assert(f.captured_ms>prev.captured_ms and f.layout>prev.layout and f.tick>=prev.tick and f.authority>=prev.authority)
  end
  array(f.ids,10);same(frames[1].ids,f.ids)
  local png=f.png
  eq(f.file,prefix..i..'.png');eq(png.path,f.file);eq(png.seq,i)
  hash(png.sha256);hash(png.rgba)
  assert(png.pixel_equal==true and math.type(png.size)=='integer'and png.size>0 and png.size<=4194304)
  assert(type(png.id)=='string'and #png.id==25 and png.id:match('^%x%x%x%x%x%x%x%x%-%x+$')and not ids[png.id:lower()])
  ids[png.id:lower()]=true
  projected[i]={seq=i,match9=match,run=f.run,session=f.session,pid=f.pid,creation_token=f.creation_token,captured_ms=f.captured_ms,file=f.file,page=f.page,png={id=png.id}}
 end
 local function check(rows)
  array(rows,n)
  for i=1,n do
   local v,f=rows[i],frames[i]
   eq(v.file,f.file);eq(v.original9,f.file);eq(v.page,f.page);eq(v.ms,f.captured_ms-first)
   eq(v.manual_required,true);eq(v.can_launch,false)
   assert(not v.live_accepted)
  end
  local r=settlement.direct(rows)
  r.manual_required=true;r.can_launch=false;r.samples=n
  return r
 end
 local function item(i,frame,meta)
  local f=assert(frames[i])
  local png=f.png
  eq(frame.seq,i);eq(frame.ms,f.captured_ms-first);eq(frame.file,f.file);eq(frame.match9,match)
  eq(frame.png_id,png.id);same(f.ids,frame.ids9)
  for k,v in pairs(f.geometry)do same(v,frame[k])end
  for _,k in ipairs{'id','sha256','rgba','size'}do eq(meta[k],png[k])end
  for _,k in ipairs{'run','session','pid','creation_token'}do
   if meta[k]~=nil then eq(meta[k],f[k])end
  end
  eq(meta.path,'frames/'..i..'.png');eq(meta.after,png.id);eq(meta.links,1)
  assert(meta.held==true and meta.ordinary==true)
  return {seq=i,ms=f.captured_ms-first,file=f.file,match9=match,page=f.page,enabled=true}
 end
 return projected,item,check
end
