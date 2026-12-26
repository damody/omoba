-- Independent transcription for 1280x720 default scale, local team 1.
local function uint(v)assert(math.type(v)=='integer' and v>0);return v end
local function ten(t)
 assert(type(t)=='table'and not getmetatable(t))
 for i=1,10 do assert(rawget(t,i)~=nil)end
 for i in pairs(t)do assert(uint(i)<=10)end
end
local function within(box,left,top,right,bottom)
 local x,y,w,h=table.unpack(box,1,4)
 assert(x>=left and y>=top and x+uint(w)<=right and y+uint(h)<=bottom)
end
return function(plan,catalog,content,rows,review,ids)
 assert(plan.map_id=='nobu'and review.map_id=='nobu'and catalog.catalog_data_hash==content)
 local heroes,players,seen,occupied={},{},{},{score={},damage={}}
 for _,r in ipairs(catalog.heroes)do assert(not heroes[r.hero]);heroes[r.hero]=r end
 ten(plan.players);ten(rows);ten(review.roster);ten(ids)
 for _,r in ipairs(plan.players)do
  local id=uint(r.player_id);assert(not players[id])
  assert(uint(r.team_id)==1 or r.team_id==2)
  players[id]=r
 end
 for _,id in ipairs(ids)do assert(players[uint(id)]and not seen[id]);seen[id]=true end
 local truth={}
 for _,r in ipairs(rows)do
  local id=uint(r.id)
  local player=assert(players[id])
  local hero=assert(heroes[player.hero])
  assert(not truth[id]and r.hero==player.hero and uint(r.hero_id)==hero.catalog_id and r.name==hero.display_name)
  truth[id]=r
 end
 for _,r in ipairs(review.roster)do
  local id=uint(r.id)
  local e=assert(truth[id])
  assert(uint(r.team)==players[id].team_id and r.name==e.name)
  for _,page in ipairs{'score','damage'}do
   local index=uint(e[page]);assert(index<=5)
   local k=(r.team-1)*5+index
   assert(not occupied[page][k]);occupied[page][k]=true
   local x=r.team==1 and 117 or 652
   local y=253+45*(index-1)
   local region=r[page] or r
   within(region.face,x-2,y,x+37,y+41)
   within(region.name_box,x+39,y,x+(page=='damage'and 287 or 265),y+41)
  end
  truth[id]=nil
 end
 assert(not next(truth))
 return {checked=10,manual_required=true,can_launch=false}
end
