local repo = require('tools.lua.lib.platform').repo_root:gsub(string.char(92), '/')
-- Inputs from independent original records. Scope already attested by reviewed_bundle.
local d='target/codex-night-1226/'
local w=d..'W5/'
local j=dofile(d..'W11/evidence_json.lua')
local cross=dofile(w..'manual-cross22.lua')
local layout=dofile(w..'page-rows22.lua')
local function copy(v)return j.decode(j.encode(v))end
local function eq(a,b)assert(a==b and math.type(a)==math.type(b))end
return function(p,c,content,r,m,a,frames)
 assert(cross(p,c,content,r,m,a,frames).manual_required)
 local ref=j.decode(r)
 local cfg=ref.review
 eq(cfg.run,ref.run)
 local match=ref.run..'/'..ref.session..'/'..ref.pid..'/'..ref.creation_token
 if cfg.match9 then eq(cfg.match9,match)end
 cfg.match9=match
 local source={match9=match,expected=copy(a.expected),plan=j.decode(p),catalog=j.decode(c),content=content,ids=copy(frames[1].ids),rows=copy(a.rows)}
 local expected={}
 for _,v in ipairs(a.expected)do expected[v.player_id]={v.damage_to_heroes,v.damage_taken,v.healed}end
 for _,v in ipairs(source.rows)do
  if v.match9 then eq(v.match9,match)end
  v.match9=match
  local values=assert(expected[v.id])
  if v.totals9 then for k=1,3 do eq(v.totals9[k],values[k])end end
  v.totals9=values
 end
 local first=frames[1].captured_ms
 local prefix=repo..'/'..w..'offscreen-'..ref.run..'/frames/'
 local prepared={}
 for _,seq in ipairs{1,cfg.damage_seq}do
  local f=copy(frames[seq])
  local filename=prefix..seq..'.png'
  eq(f.file,filename);eq(cfg[f.page],filename)
  eq(f.png.path,filename)
  eq(ref[f.page].path,'frames/'..seq..'.png')
  prepared[seq]=f
 end
 local count=0
 for i in pairs(frames)do assert(math.type(i)=='integer'and i>0 and i<=114);count=count+1 end
 if count>2 then
  source.frames9={}
  for i=1,count do
   local f=assert(rawget(frames,i))
   eq(f.seq,i)
   for _,k in ipairs{'run','session','pid','creation_token'}do eq(f[k],ref[k])end
   eq(f.file,prefix..i..'.png');eq(f.png.path,f.file);eq(f.png.seq,i)
   source.frames9[i]=copy(f)
  end
 end
 local function pair(seq,frame)
  local f=assert(prepared[seq])
  eq(frame.seq,seq);eq(frame.layout,f.layout);eq(frame.advance,f.layout)
  eq(frame.page,f.page);eq(frame.file,f.file);eq(frame.ms,f.captured_ms-first)
  eq(frame.match9,match)
  for _,k in ipairs{'run','session','pid','creation_token'}do eq(frame[k],ref[k])end
  layout(source.plan,source.catalog,content,source.rows,cfg,frame.ids9,frame)
  return {file=f.file,page=f.page,ms=f.captured_ms-first,match9=match,enabled=true}
 end
 return copy(cfg),copy(source),pair
end
