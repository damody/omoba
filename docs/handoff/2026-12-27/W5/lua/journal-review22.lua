-- Pure offline reader. Owner supplies the immutable journal and a private single-decode source.
local d='target/codex-night-1226/'
local w=d..'W5/'
local j=dofile(d..'W11/evidence_json.lua')
local bind=dofile(w..'journal-source22.lua')
local paired=dofile(w..'paired-source22.lua')
local visual=dofile(d..'W9/strict-result9.lua')
return function(plan,cat,content,reference,manifest,notes,raw,digest,source,...)
 assert(select('#',...)==0)
 local ref=j.decode(reference)
 local pins,item,finish=bind(raw,digest,ref)
 local frames=j.decode(raw).frames
 local cfg,authority,pair=paired(plan,cat,content,reference,manifest,notes,frames)
 local function read(i)
  local f=frames[i]
  local t=table.pack(source(tostring(i)))
  assert(t.n==2 and type(t[1])=='string'and #t[1]<=8192 and type(t[2])=='string'and #t[2]==1280*720*3)
  local g=j.decode(j.encode(f.geometry))
  g.file=f.file;g.ms=f.captured_ms-frames[1].captured_ms
  g.match9=pins[i].match9;g.ids9=f.ids;g.png_id=f.png.id
  local row=item(i,g,j.decode(t[1]))
  if i==1 or i==cfg.damage_seq then pair(i,g)end
  return {rgb=t[2],w=1280,h=720},row,g
 end
 local cache={}
 for _,i in ipairs{1,cfg.damage_seq}do cache[frames[i].file]=read(i)end
 assert(cache[cfg.score].rgb~=cache[cfg.damage].rgb)
 local current,active
 local compare,close=visual.review9(cfg,function(file)
  if current then assert(file==active);return current end
  return assert(cache[file])
 end,authority)
 local out={}
 for i,f in ipairs(frames)do
  local img,row,g=read(i)
  if cache[f.file]then assert(img.rgb==cache[f.file].rgb)end
  current,active=img,f.file
  out[i]=compare(row,g)
  current,active=nil,nil
 end
 local receipt=close(out)
 assert(receipt.count==#frames and receipt.manual_required and receipt.can_launch==false)
 return finish(out)
end
