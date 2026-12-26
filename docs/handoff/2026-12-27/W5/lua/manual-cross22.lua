-- Independent annotations are inputs. No UI, input generation, or permission to launch.
local d='target/codex-night-1226/'
local w=d..'W5/'
local roster=dofile(w..'roster-cross22.lua')
local cells=dofile(w..'cells22.lua')
local sha=dofile('scripts/site/sha256.lua').hex
local j=dofile(d..'W11/evidence_json.lua')
return function(plan_raw,catalog_raw,content,ref_raw,manifest_raw,annotation,frames)
 local plan,cat,ref,m=j.decode(plan_raw),j.decode(catalog_raw),j.decode(ref_raw),j.decode(manifest_raw)
 assert(sha(plan_raw)==m.plan_sha256 and sha(ref_raw)==m.reference_sha256 and m.kind=='normal')
 assert(sha(catalog_raw)==annotation.catalog_sha256 and sha(manifest_raw)==annotation.manifest_sha256)
 assert(m.run==ref.run and m.session==ref.session and m.winner==ref.review.winner)
 local function key(v)assert(math.type(v)=='integer'and v>0);return v end
 assert(type(ref.run)=='string'and #ref.run>0 and key(ref.session))
 assert(key(ref.pid)==m.pid and ref.creation_token==m.creation_token and ref.creation_token:match('^[1-9]%d*$'))
 assert(ref.score.id~=ref.damage.id and ref.score.sha256~=ref.damage.sha256 and ref.score.rgba~=ref.damage.rgba)
 assert(m.score.captured_ms<m.damage.captured_ms and m.score.layout<m.damage.layout)
 assert(m.score.tick<=m.damage.tick and m.score.authority<=m.damage.authority)
 local function bind(id,field)
  local row=assert(frames[key(id)])
  local pin=m[field]
  assert(key(row.seq)==id and pin.seq==id and row.page==field)
  assert(row.captured_ms==pin.captured_ms and row.tick==pin.tick and row.layout==pin.layout and row.authority==pin.authority)
  for _,k in ipairs{'run','session','pid','creation_token'}do assert(row[k]==ref[k]and math.type(row[k])==math.type(ref[k]))end
  for _,k in ipairs{'layout','tick','authority','seq','captured_ms'}do
   assert(math.type(row[k])=='integer'and math.type(pin[k])=='integer'and row[k]>=0)
  end
  assert(key(row.tick)and key(row.authority)and key(row.layout))
  assert(key(row.png.size)<=4194304 and type(row.png.id)=='string'and #row.png.id>0)
  for _,k in ipairs{'sha256','rgba'}do assert(#row.png[k]==64 and row.png[k]:match('^[a-f0-9]+$'))end
  assert(row.winner==m.winner)
  for _,k in ipairs{'sha256','id','size','rgba'}do assert(row.png[k]==ref[field][k])end
  assert(roster(plan,cat,content,annotation.rows,ref.review,row.ids).checked==10)
 end
 bind(1,'score');bind(ref.review.damage_seq,'damage')
 local result=cells(annotation.expected,annotation.read)
 local by,teams,players={},{},{}
 for _,p in ipairs(ref.review.roster)do players[p.id]=p end
 for _,v in ipairs(annotation.rows)do by[v.id]=v end
 for _,p in ipairs(plan.players)do teams[p.player_id]=p.team_id end
 for _,v in ipairs(annotation.expected)do
  local truth=assert(by[v.player_id])
  assert(v.team_id==teams[v.player_id]and v.hero_id==truth.hero_id and key(v.row)==truth.damage)
  local p=assert(players[v.player_id])
  assert(key(p.slot9)==(v.team_id-1)*5+truth.damage)
  assert(type(p.totals9)=='table'and not getmetatable(p.totals9))
  for i in pairs(p.totals9)do assert(key(i)<=3)end
  for i,k in ipairs{'damage_to_heroes','damage_taken','healed'}do
   assert(math.type(p.totals9[i])=='integer'and p.totals9[i]==v[k])
  end
  by[v.player_id]=nil
 end
 assert(not next(by))
 return result
end
