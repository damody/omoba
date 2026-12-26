-- Independent transcription consistency only. This does not read pixels or authorize a match.
local names={'damage_to_heroes','damage_taken','healed'}
local function array(t,n)
 assert(type(t)=='table'and not getmetatable(t)and #t==n)
 for i=1,n do assert(rawget(t,i)~=nil)end
 for k in pairs(t)do assert(math.type(k)=='integer'and k>=1 and k<=n)end
end
local function uint(n)assert(math.type(n)=='integer'and n>=0 and n<=4294967295);return n end
local function words(n)
 return (tostring(n):reverse():gsub('(%d%d%d)','%1,'):reverse():gsub('^,',''))
end
return function(source,read,...)
 assert(select('#',...)==0)
 array(source,10);array(read,10)
 local high={1,1,1}
 local byid,used={},{}
 for _,row in ipairs(source)do
  local id=uint(row.player_id)
  assert(id>0 and not byid[id] and uint(row.hero_id)>0)
  assert(uint(row.team_id)==1 or row.team_id==2)
  byid[id]=row
  for i,k in ipairs(names)do high[i]=math.max(high[i],uint(row[k]))end
 end
 for _,row in ipairs(read)do
  local id=uint(row.player_id)
  local original=assert(byid[id])
  assert(uint(row.hero_id)==original.hero_id and uint(row.team_id)==original.team_id)
  local index=uint(row.row)
  assert(index>=1 and index<=5)
  if original.row~=nil then assert(uint(original.row)==index)end
  local key=(row.team_id-1)*5+index
  assert(not used[key]);used[key]=true
  array(row.cells,3)
  for i,cell in ipairs(row.cells)do
   local value=original[names[i]]
   assert(cell.text==words(value))
   local width,fill=uint(cell.width),uint(cell.filled)
   assert(width>=68 and width<=70 and fill<=width)
   if value==0 then assert(fill==0)end
   -- One device pixel at either end is ambiguous; keep manual confirmation mandatory.
   assert(math.abs(fill-width*(value/high[i]))<=1)
  end
  byid[id]=nil
 end
 assert(next(byid)==nil)
 return {cells=30,manual_required=true,live_accepted=false,can_launch=false}
end
