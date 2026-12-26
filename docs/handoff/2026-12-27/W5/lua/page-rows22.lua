-- Supplement W9 review9 with independent row identities. Never bypass review9.
local d='target/codex-night-1226/'
local layout=dofile(d..'W9/result_layout.lua')
local roster=dofile(d..'W5/roster-cross22.lua')
local function inside(edges,box)
 local x,y,w,h=table.unpack(box)
 assert(w>0 and h>0 and x>=edges[1]-.01 and y>=edges[2]-.01 and x+w<=edges[3]+.01 and y+h<=edges[4]+.01)
end
return function(plan,cat,content,rows,cfg,ids,f)
 assert(f.width==1280 and f.height==720 and f.mode=='direct'and not f.touch and f.scale==1)
 assert(f.page=='damage'or f.page=='score')
 assert(roster(plan,cat,content,rows,cfg,ids).checked==10)
 local truth={}
 for _,r in ipairs(rows)do truth[r.id]=r end
 local get=layout.frame(f,{w=1280,h=720})
 for k,tag in pairs{score_tab='result.tab.score',damage_tab='result.tab.totals',leave='result.leave'}do
  inside(get(tag,true).raw,cfg.controls[k])
 end
 local damage=f.page=='damage'
 local container=get(damage and 'result.totals'or 'result.table').raw
 local allowed={}
 for _,p in ipairs(cfg.roster)do
  local t=truth[p.id]
  assert(math.type(p.slot9)=='integer'and p.slot9==(p.team-1)*5+t.damage)
  local row=(damage and 'totals.'or 'score.')..p.id
  local edge=get(row).raw
  local x,y=p.team==1 and 112 or 646.56,252.716+(t[f.page]-1)*45.1
  for i,n in ipairs{x,y,x+521.44,y+41}do assert(math.abs(edge[i]-n)<.51,row)end
  inside(container,f.nodes[row].rect)
  local region=p[f.page]or p
  inside(edge,region.face);inside(edge,region.name_box)
  allowed[row]=true
  local name='name.'..p.id
  if f.nodes[name]and f.nodes[name].visible then get(name);inside(edge,f.nodes[name].rect);allowed[name]=true end
  if damage then
   for i=0,2 do
    local k=row..'.'..i
    for _,key in ipairs{k,k..'.bar'}do
     get(key)
     inside(edge,f.nodes[key].rect);allowed[key]=true
    end
   end
  else
   for _,suffix in ipairs{'.level','.respawn','.seen','.last_hits','.items','.item.0','.item.1','.item.2','.item.3','.item.4','.item.5'}do
    local k=row..suffix
    if f.nodes[k]and f.nodes[k].visible then get(k);inside(edge,f.nodes[k].rect);allowed[k]=true end
   end
  end
 end
 for tag,node in pairs(f.nodes)do
  if tag:match('^name%.')or tag:match('^score%.')or tag:match('^totals%.')then assert(node.visible==false or allowed[tag],tag)end
 end
 assert(not (f.nodes[damage and 'result.table'or 'result.totals']or{}).visible)
 return {manual_required=true,can_launch=false}
end
