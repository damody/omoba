-- Compare immutable raw trial rows with the owner journal, including JSON number types.
local d='target/codex-night-1226/'
local j=dofile(d..'W11/evidence_json.lua')
local parse=dofile(d..'W5/trial-receipt.lua')
local sha=dofile('scripts/site/sha256.lua').hex
-- Rust emits these counters as integers. Lua numeric equality alone accepts 1.0.
local function origin(r,profile)
 if r.trial_source~=nil then
  assert(type(profile)=='string' and r.trial_source==profile,'wrong row source')
 end
end
local function counters(r,profile,geometry)
 origin(r,profile)
 -- Geometry.source is a descriptive label, unlike action.source (serial).
 local keys=geometry and {'session','pid','layout','advance','seq','width','height'} or
  {'serial','session','pid','observed_ms','source','layout','advance','action_count','seq','saved_layout','captured_ms','tick','authority','winner','players'}
 for _,k in ipairs(keys)do
  if r[k]~=nil then assert(math.type(r[k])=='integer','integer required: '..k)end
 end
end
local function same(x,y)
 if type(x)~='table'then assert(x==y and math.type(x)==math.type(y));return end
 assert(type(y)=='table')
 for k,v in pairs(x)do same(v,y[k])end
 for k in pairs(y)do assert(x[k]~=nil)end
end
return function(trial,raw,pins)
 assert(#trial<=8388608 and #raw<=9441280 and sha(trial)==pins.trial and sha(raw)==pins.journal)
 local journal=j.decode(raw)
 origin(journal,pins.trial_source)
 local f=journal.frames[1]
 local offset,count,maxline=1,0,0
 local result=parse({run=f.run,session=f.session,['unreal-p1']=f},function()
  if offset>#trial then return nil end
  local stop=assert(trial:find('\n',offset,true))
  assert(stop-offset<=65536)
  local s=trial:sub(offset,stop-1);offset=stop+1
  local row=j.decode(s)
  counters(row,pins.trial_source)
  if row.kind=='begin'then
   for _,v in ipairs(row.size)do assert(math.type(v)=='integer','integer viewport')end
  end
  if row.kind=='action'then for _,e in ipairs(row.events)do counters(e,pins.trial_source)end end
  maxline=math.max(maxline,#s)
  if row.kind=='frame'then
   counters(row.geometry,pins.trial_source,true)
   count=count+1
   assert(type(row.png)=='table' and row.png.pixel_equal==true)
   origin(row.png,pins.trial_source)
   local orig=journal.frames[count]
   assert(orig.sha256==row.png.sha256 and row.sha256==nil)
   row.sha256=orig.sha256
   same(row,orig)
  end
  return s
 end,function(path)
  local v=journal.frames[count]
  assert(path==v.file)
  return v.png.sha256
 end)
 assert(offset==#trial+1 and count==#journal.frames and #result.actions==3)
 same(result.frames,journal.frames);same(result.close,journal.close)
 return {count=count,maxline=maxline,actions=result.actions,can_launch=false}
end
