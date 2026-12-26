-- Optional W4 dual_review notes. Never derive trusted pins from unreviewed notes.
local d='target/codex-night-1226/'
local j=dofile(d..'W11/evidence_json.lua')
local sha=dofile('scripts/site/sha256.lua').hex
local bind=dofile(d..'W5/journal-source22.lua')
local function eq(a,b)assert(a==b and math.type(a)==math.type(b))end
local function same(a,b)
 if type(a)~='table'then return eq(a,b)end
 assert(type(b)=='table'and not getmetatable(b))
 for k,v in pairs(a)do same(v,b[k])end
 for k in pairs(b)do assert(a[k]~=nil)end
end
return function(raw,digest,ref,external)
 local pins,item=bind(raw,digest,ref)
 local rows=j.decode(raw).frames
 local keys,hashes={},{}
 local damage=ref.review.damage_seq
 assert(rows[damage].page=='damage'and rows[1].page=='score')
 for i in ipairs(rows)do
  local key=i==1 and 'score'or i==damage and 'damage'or i
  keys[key]=i
  local h=external[key]
  assert(type(h)=='string'and #h==64 and h:match('^[0-9a-f]+$'))
  hashes[key]=h
 end
 local used=false
 return function(notes,layouts,...)
  assert(not used);used=true
  assert(select('#',...)==0)
  for _,group in ipairs{notes,layouts}do
   assert(type(group)=='table'and not getmetatable(group))
   for k in pairs(group)do assert(keys[k])end
  end
  for k,i in pairs(keys)do
   local f,g,s=rows[i],layouts[k],notes[k]
   assert(type(s)=='string'and #s>0 and #s<=16384 and sha(s)==hashes[k])
   local note=j.decode(s)
   local expected={seq=i,match9=pins[i].match9,file=f.file,page=f.page,ms=f.captured_ms-rows[1].captured_ms,
    png_id=f.png.id,png=f.png,layout=f.layout,tick=f.tick,enabled=true}
   same(expected,note)
   for key,v in pairs(expected)do same(v,g[key])end
   for key,v in pairs(f.geometry)do same(v,g[key])end
   same(f.ids,g.ids9)
   for _,key in ipairs{'authority','winner','captured_ms'}do if g[key]~=nil then eq(g[key],f[key])end end
  end
  return {count=#rows,manual_required=true,can_launch=false}
 end
end
