-- 技能傷害表：從每位英雄的技能文件（docs/character_pipeline/packages/*/v3.lua）靜態估算
-- 「這一招對一位敵方英雄，四秒內打多少、控多久」，給行為樹算換血與斬殺線用。
--
--   tools\lua\lua.exe scripts\bot_ai\skill_table.lua [--out 檔案] [--report 檔案] [--check]
--
--   --check   只比對現有的檔是不是最新，不寫入；不同就 exit 1
--
-- 每一級一列 {固定值, 力量, 敏捷, 智力, 攻擊力, 目標最大血量}，後五個是千分比係數；已扣掉一般英雄的
-- 減傷（魔法 30%、物理 20%）。站位、多段全中這類條件一律當成打中；看不懂的算式不猜，列進報告。
-- skill_overrides.lua 可以整列覆寫。
local script=debug.getinfo(1,'S').source:sub(2)
local dir=assert(script:match('^(.*)[/\\]'))
local root=dir..'/../..'
local M={}
M.WINDOW=4                                  -- 秒：一套連招打得完的時間
M.MOST_HITS=6                               -- 多段、亂射、範圍內多點：同一個人最多算中這麼多下
M.TAKEN={magical=0.7,physical=0.8,pure=1}
M.PROBES={'base','str','agi','int','atk','max_hp'}

local function rank_value(v,rank)
  if type(v)~='table' then return v end
  local value=v[math.min(rank,math.max(#v,1))]
  -- 文件的規則：pct 在算式裡是比例（25 是 0.25）
  return v.unit=='pct' and type(value)=='number' and value/100 or value
end

-- 文件的算式轉成 Lua 後在沙箱裡算。查不到的名字是 nil，運算出錯就當作算不出來。
local compiled={}
local function evaluate(expr,env)
  if type(expr)=='number' then return expr end
  if type(expr)=='boolean' then return expr end
  if type(expr)~='string' then return nil end
  local chunk=compiled[expr]
  if chunk==nil then
    local source=expr:gsub('%$([%a_][%w_]*)','V.%1'):gsub('!=','~=')
    chunk=load('local _ENV=... return '..source,'expr','t') or false
    compiled[expr]=chunk
  end
  if not chunk then return nil end
  local ok,value=pcall(chunk,env)
  if ok then return value end
end
M.evaluate=evaluate

-- 探針：第 probe 項設成 1000，其他是 0，兩次結果相減就是那一項的係數。
local function environment(doc,ability,rank,probe)
  -- `$別招.數值`：同一份文件裡另一招的同一級
  local V=setmetatable({},{__index=function(_,id)
    for _,other in ipairs(doc.abilities or {}) do
      if other.id==id then local t={} for name,value in pairs(other.values or {}) do t[name]=rank_value(value,rank) end return t end
    end
  end})
  for name,value in pairs(doc.values or {}) do V[name]=rank_value(value,rank) end
  for name,value in pairs(ability.values or {}) do V[name]=rank_value(value,rank) end
  local on=function(name) return probe==name and 1000 or 0 end
  local caster={str=on'str',agi=on'agi',int=on'int',attack_damage=on'atk',level=6,hp=0,max_hp=0,mana=1000,max_mana=0,
    alive=true,is_hero=true,is_illusion=false,armor=0,move_speed=300}
  caster.strength,caster.agility,caster.intelligence=caster.str,caster.agi,caster.int
  local target={is_hero=true,is_building=false,is_creep=false,is_illusion=false,is_summon=false,is_magic_immune=false,is_neutral=false,
    alive=true,hp=on'max_hp',max_hp=on'max_hp',mana=300,max_mana=300,str=0,agi=0,int=0,armor=0,magic_resist=0.3,base_magic_resist=0.3,level=6,
    move_speed=300}
  local env={V=V,caster=caster,owner=caster,ability={level=rank,rank=rank,owner=caster},target=target,it=target,victim=target,
    point={},game={is_night=false},state={},vars={},math=nil}
  env.self=caster
  env.event={target=target,attack={damage=on'atk',damage_final=on'atk'},source=caster,attacker=caster,damage={final=0}}
  env.select=function(c,a,b) if c then return a end return b end
  env.min=function(a,...) for _,v in ipairs({...}) do a=math.min(a,v) end return a end
  env.max=function(a,...) for _,v in ipairs({...}) do a=math.max(a,v) end return a end
  env.floor,env.ceil,env.abs,env.sqrt=math.floor,math.ceil,math.abs,math.sqrt
  env.clamp=function(v,a,b) return math.max(a,math.min(b,v)) end
  env.distance=function() return 200 end
  env.edge_distance=env.distance
  env.alive=function(u) return u~=nil end
  env.exists=env.alive
  env.is_enemy=function() return true end
  env.is_ally=function() return false end
  env.has_state=function() return false end
  env.has_status=function() return false end
  env.has_tag=function() return false end
  env.stacks=function() return 0 end
  env.is_visible_to=function() return true end
  env.avg_attack_against=function() return on'atk' end
  env.ability_level=function() return rank end
  env.owner_of=function() return caster end
  env.position=function() return {} end
  env.direction=function() return {} end
  env['true'],env['false']=true,false
  return env
end

local STUN={stun=true,hex=true,taunt=true,mind_control=true}
local NESTED={'on_hit','on_end','on_expire','on_tick','on_arrive','on_finish','on_land'}

local function estimate(doc,ability,rank,probe,problems)
  local env=environment(doc,ability,rank,probe)
  local out={damage=0,stun=0,root=0,ad=0}
  local statuses,ticking={}, {}
  for _,list in ipairs({doc.statuses or {},ability.statuses or {}}) do for _,s in ipairs(list) do statuses[s.id]=s end end
  local routines={}
  for _,list in ipairs({doc.routines or {},ability.routines or {}}) do
    for id,r in pairs(list) do routines[type(r)=='table' and r.id or id]=r end
  end
  local run
  local function number(expr,what)
    local value=evaluate(expr,env)
    if type(value)=='number' and value==value then return value end
    problems[#problems+1]=what..'：'..tostring(expr)
  end
  local depth=0
  -- at：這段動作從出手起過了幾秒；times：會發生幾次；who：status 套在誰身上（nil 是施法者的動作）
  local function status(id,duration,at,times,on_enemy)
    local s=statuses[id]
    if not s then return end
    duration=evaluate(duration or s.duration,env)
    if duration=='infinite' or type(duration)~='number' then duration=M.WINDOW end
    if on_enemy then
      for _,state in ipairs(s.states or {}) do
        if STUN[state] then out.stun=math.max(out.stun,duration) elseif state=='root' then out.root=math.max(out.root,duration) end
      end
    elseif s.stats then
      for _,key in ipairs({'attack_damage','base_attack_damage'}) do
        local bonus=s.stats[key] and evaluate(s.stats[key],env)
        if type(bonus)=='number' and bonus>0 then out.ad=math.max(out.ad,bonus) end
      end
    end
    local before=env.self
    env.self=on_enemy and env.target or env.caster
    if s.aura and s.aura.team=='enemy' and not on_enemy then status(s.aura.status,s.duration,at,times,true) end
    if s.triggers and (s.triggers.on_created) then run(s.triggers.on_created.actions or s.triggers.on_created,at,times,on_enemy) end
    for _,p in ipairs(s.periodic and (s.periodic[1] and s.periodic or {s.periodic}) or {}) do
      local interval=evaluate(p.interval,env)
      if type(interval)=='number' and interval>0 then
        local ticks=math.floor(math.min(duration,M.WINDOW-at)/interval+1e-6)
        -- 同一個狀態重複套上只是刷新，持續傷害只算一份
        if ticks>0 and not ticking[p] then ticking[p]=true;run(p.actions or {},at,ticks,on_enemy) end
      end
    end
    env.self=before
  end
  function run(actions,at,times,on_enemy)
    if type(actions)~='table' or at>M.WINDOW or depth>12 then return end
    if actions.op then actions={actions} end
    depth=depth+1
    for _,a in ipairs(actions) do
      local op=a.op
      if op=='let' then env[a.name]=evaluate(a.value,env)
      elseif op=='damage' then
        local to=tostring(a.to)
        local mine=to=='caster' or (to=='self' and not on_enemy)
        if not mine then
          local amount=number(a.amount,'傷害')
          if amount then out.damage=out.damage+math.max(0,amount)*math.min(times,M.MOST_HITS)*(M.TAKEN[a.type] or 1) end
        end
      elseif op=='apply_status' then
        local to=tostring(a.to or 'target')
        local mine=to=='caster' or (to=='self' and not on_enemy)
        status(a.status,a.duration,at,times,not mine)
      elseif op=='if' then
        local hit=evaluate(a.cond,env)
        -- 判斷不了的條件（對局中才知道的狀態）當成成立
        if hit==nil and evaluate('not ('..tostring(a.cond)..')',env)==true then hit=false elseif hit==nil then hit=true end
        run(hit and a.actions or a.otherwise,at,times,on_enemy)
      elseif op=='chance' then
        local p=evaluate(a.p,env)
        run(a.actions,at,times*(type(p)=='number' and math.max(0,math.min(1,p)) or 0),on_enemy)
      elseif op=='delay' then
        local wait=evaluate(a.time,env)
        run(a.actions,at+(type(wait)=='number' and wait or 0),times,on_enemy)
      elseif op=='repeat' or op=='zone' then
        local interval=evaluate(a.interval,env)
        interval=type(interval)=='number' and interval or 0
        local count=a.count and evaluate(a.count,env)
        if op=='zone' then local d=evaluate(a.duration,env);count=type(d)=='number' and interval>0 and d/interval or 1 end
        if type(count)~='number' then count=interval>0 and M.WINDOW/interval or 1 end
        if interval>0 then count=math.min(count,math.floor((M.WINDOW-at)/interval+1e-6)+1) end
        run(op=='zone' and a.on_tick or a.actions,at,times*math.max(0,math.floor(count+1e-6)),on_enemy)
      elseif op=='for_each' then
        local s=a.select or {}
        if s.team~='ally' and s.team~='own' then
          if a.as then env[a.as]=env.target end
          run(a.actions,at,times,on_enemy)
        end
      elseif op=='call' then
        local r=routines[a.routine]
        if r then for k,v in pairs(a.args or {}) do local value=evaluate(v,env);env[k]=value~=nil and value or env.target end
          run(r.actions or r,at,times,on_enemy) end
      elseif op=='chain' then run(a.actions,at,times,on_enemy)
      else for _,key in ipairs(NESTED) do if a[key] then run(a[key],at,times,on_enemy) end end end
    end
    depth=depth-1
  end
  local events=ability.events or {}
  run(events.on_cast,0,1,false)
  for _,key in ipairs({'on_channel_tick','on_channel_end','on_channel_finish'}) do if events[key] then run(events[key].actions or events[key],1,1,false) end end
  if ability.channel then
    local c=ability.channel
    local interval=evaluate(c.interval,env)
    local time=evaluate(c.duration or c.time,env)
    if type(interval)=='number' and interval>0 and type(time)=='number' then
      run(c.on_tick or c.actions,0,math.floor(math.min(time,M.WINDOW)/interval+1e-6),false)
    end
  end
  return out
end

local function round(v) return math.floor(v+0.5) end

function M.ability(doc,ability)
  if ability.kind=='passive' then return nil end
  local problems,rows,stun,root,ad={}, {}, {}, {}, {}
  local any=false
  for rank=1,ability.max_level or 4 do
    local base=estimate(doc,ability,rank,'base',rank==1 and problems or {})
    local row={round(base.damage)}
    for i=2,#M.PROBES do row[i]=round(math.max(0,estimate(doc,ability,rank,M.PROBES[i],{}).damage-base.damage)) end
    rows[rank],stun[rank],root[rank],ad[rank]=row,round(base.stun*1000),round(base.root*1000),round(base.ad)
    for _,v in ipairs(row) do any=any or v>0 end
    any=any or stun[rank]>0 or root[rank]>0 or ad[rank]>0
  end
  if not any then return nil,problems end
  return {damage=rows,stun_ms=stun,root_ms=root,attack=ad,ultimate=ability.slot=='R'},problems
end

function M.build(packages)
  local lfs=require('lfs')
  local ctx=setmetatable({},{__index=function() return function(...) return ... end end})
  local names,table_,report={}, {}, {heroes=0,abilities=0,rows=0,damage=0,control=0,unclear={},silent={}}
  for name in lfs.dir(packages) do if lfs.attributes(packages..'/'..name..'/v3.lua') then names[#names+1]=name end end
  table.sort(names)
  for _,name in ipairs(names) do
    local doc=dofile(packages..'/'..name..'/v3.lua')(ctx)
    report.heroes=report.heroes+1
    for _,ability in ipairs(doc.abilities or {}) do
      if ability.kind~='passive' then
        report.abilities=report.abilities+1
        local row,problems=M.ability(doc,ability)
        if problems and #problems>0 then report.unclear[#report.unclear+1]=ability.id..'　'..table.concat(problems,'；') end
        if row then
          table_[ability.id]=row
          report.rows=report.rows+1
          local last=row.damage[#row.damage]
          local hurts=false for _,v in ipairs(last) do hurts=hurts or v>0 end
          if hurts then report.damage=report.damage+1 end
          if math.max(row.stun_ms[#row.stun_ms],row.root_ms[#row.root_ms])>0 then report.control=report.control+1 end
        else report.silent[#report.silent+1]=ability.id end
      end
    end
  end
  local overrides=dofile(dir..'/skill_overrides.lua')
  for id,row in pairs(overrides) do table_[id]=row or nil end
  return table_,report
end

local OUT=root..'/omoba-core/src/runtime/native/moba_match/bots/ai/skills.tsv'
function M.render(rows)
  local ids={} for id in pairs(rows) do ids[#ids+1]=id end
  table.sort(ids)
  local lines={'# 由 scripts/bot_ai/skill_table.lua 產生，不要手改；要調整請寫 skill_overrides.lua。',
    '# 技能\t大招\t暈眩毫秒\t定身毫秒\t增加攻擊力\t每級的 固定值,力量,敏捷,智力,攻擊力,目標最大血量（後五個千分比，已扣一般減傷）'}
  for _,id in ipairs(ids) do
    local r,damage=rows[id],{}
    for i,row in ipairs(r.damage) do damage[i]=table.concat(row,',') end
    lines[#lines+1]=table.concat({id,r.ultimate and '1' or '0',table.concat(r.stun_ms,','),table.concat(r.root_ms,','),
      table.concat(r.attack,','),table.concat(damage,';')},'\t')
  end
  return table.concat(lines,'\n')..'\n'
end

local function read(file) local f=io.open(file,'rb') if not f then return nil end local s=f:read('a') f:close() return (s:gsub('\r\n','\n')) end
local function write(file,text) local f=assert(io.open(file,'wb')) f:write(text) f:close() end

function M.main(args)
  local o={out=OUT}
  local i=1
  while i<=#args do
    if args[i]=='--check' then o.check=true;i=i+1
    else o[assert(args[i]:match('^%-%-(%a+)$'),'不認得的參數：'..args[i])]=assert(args[i+1],'缺少參數值');i=i+2 end
  end
  local rows,report=M.build(o.packages or root..'/docs/character_pipeline/packages')
  local text=M.render(rows)
  if o.check then
    if read(o.out)==text then print('技能傷害表是最新的') return 0 end
    print('技能傷害表和技能文件不一致，請重新產生') return 1
  end
  write(o.out,text)
  local lines={('英雄 %d 位、主動技能 %d 招：有資料 %d 招（有傷害 %d、有控制 %d），沒有傷害也沒有控制 %d 招，有算式看不懂 %d 招'):format(
    report.heroes,report.abilities,report.rows,report.damage,report.control,#report.silent,#report.unclear)}
  print(lines[1])
  if o.report then
    lines[#lines+1]='\n看不懂的算式（該段傷害當成 0）：'
    for _,v in ipairs(report.unclear) do lines[#lines+1]='- '..v end
    lines[#lines+1]='\n沒有傷害也沒有控制（增益、位移、召喚、開關）：'
    lines[#lines+1]=table.concat(report.silent,'、')
    write(o.report,table.concat(lines,'\n')..'\n')
  end
  return 0
end

if arg and arg[0] and arg[0]:match('skill_table%.lua$') then
  package.path=root..'/scripts/?.lua;'..package.path
  os.exit(M.main(arg))
end
return M
