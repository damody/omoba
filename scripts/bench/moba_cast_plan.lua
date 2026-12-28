-- 逐招量測的分場：從英雄目錄列出每一個能主動施放的招式，十位英雄一場，排好誰在第幾秒放哪一招。
-- 沒有手寫的英雄或招式名單；目錄多了英雄就會多出場次。
local M={SEATS=10,CASTS=60,LEVEL=25,FIRST=14}

local function aims()
  ITEM_SPOTLIGHT_AS_MODULE=true
  return require('item_spotlight').AIM
end

-- 每一招要對誰放：enemy 對面那位英雄（或他站的點）、ally 隔壁的隊友、none 不用目標。
function M.catalog(root)
  local content=require('content_builder').new((root or '.')..'/scripts/lua_data')
  local rows,aim={},aims()
  for _,row in ipairs(content.include('templates/abilities.lua')) do rows[row.id]=row end
  local list={}
  for _,hero in ipairs(content.include('templates/heroes.lua')) do
    if not hero.test_only then
      local casts={}
      for _,id in ipairs(hero.abilities) do
        local row=rows[id]
        if row and row.ability_type~='passive' then
          local rank=0
          for i,level in ipairs(row.levels or {}) do if (level.required_hero_level or 1)<=M.LEVEL then rank=i end end
          local bot=row.v3 and row.v3.bot
          local how=bot and aim[bot.kind]
          local team=type(how)=='table' and how.team or nil
          local target=row.target_type or 'none'
          local kind=target=='none' and 'none' or (target=='unit' and 'player' or 'player_point')
          if rank>0 then casts[#casts+1]={ability=id,rank=rank,kind=kind,ally=team=='ally' or team=='ally_anchor' or team=='self'} end
        end
      end
      if #casts>0 then list[#list+1]={hero=hero.id,casts=casts} end
    end
  end
  table.sort(list,function(a,b) return a.hero<b.hero end)
  return list
end

-- 第 index 場的十位英雄；最後一場不滿十位時從頭補。only 給招式名單時，只留有那些招式的英雄與招式。
function M.matches(list,only)
  if only then
    local kept={}
    for _,row in ipairs(list) do
      local casts={}
      for _,cast in ipairs(row.casts) do if only[cast.ability] then casts[#casts+1]=cast end end
      if #casts>0 then kept[#kept+1]={hero=row.hero,casts=casts} end
    end
    list=kept
  end
  local out={}
  for at=1,#list,M.SEATS do
    local match={}
    for i=at,math.min(#list,at+M.SEATS-1) do match[#match+1]=list[i] end
    out[#out+1]=match
  end
  return out
end

-- 把一場寫進配方。gap：相鄰兩招差幾秒；gap=0 是十位英雄同一秒一起放（每輪之間隔 round 秒）。
-- 站位：信長圖中路的交戰線上，兩隊面對面，左右隔 110。
function M.stage(plan,match,options)
  local gap,round=options.gap or 1,options.round or 6
  local center,along,across={-90,200},{0.68,-0.73},{0.73,0.68}
  local places,players,held,casts={},{},{},{}
  for seat=1,M.SEATS do
    local team=seat<=5 and 1 or 2
    local side,row=team==1 and -60 or 60,((seat-1)%5-2)*110
    places[tostring(seat)]={math.floor(center[1]+along[1]*side+across[1]*row+.5),math.floor(center[2]+along[2]*side+across[2]*row+.5)}
    held[seat]=seat
    players[seat]={player_id=seat,team_id=team,hero=(match[seat] or {}).hero,role=plan.players[seat].role,lane=plan.players[seat].lane,bot=true}
  end
  for seat=1,M.SEATS do if not players[seat].hero then players[seat].hero=options.filler and options.filler(seat) or match[1].hero end end
  local longest=0
  for _,row in ipairs(match) do longest=math.max(longest,#row.casts) end
  local n=0
  for turn=1,longest do
    for seat,row in ipairs(match) do
      local cast=row.casts[turn]
      if cast then
        local target={kind=cast.kind}
        if cast.kind~='none' then target.player=cast.ally and (seat%5==0 and seat-1 or seat+1) or (seat<=5 and seat+5 or seat-5) end
        casts[#casts+1]={player=seat,ability=cast.ability,rank=cast.rank,target=target,
          first_seconds=M.FIRST+(gap>0 and n*gap or (turn-1)*round)}
        n=n+1
      end
    end
  end
  assert(#casts<=M.CASTS,'一場排不下這麼多招：'..#casts)
  plan.players=players
  plan.mana_enabled=false
  local stage=plan.showcase
  stage.start_level=M.LEVEL
  stage.placements,stage.hold_players,stage.refill_players=places,held,held
  stage.hold_hp_permille,stage.casts=100000,casts
  plan.item_builds=nil
  return M.FIRST+(gap>0 and n*gap or longest*round)
end
return M
