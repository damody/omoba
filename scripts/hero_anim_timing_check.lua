-- Does each hero's animation fit the game's own timings? (2026-11-12 巡檢: 動畫執行速度修正)
--
--   tools\lua\lua.exe scripts\hero_anim_timing_check.lua FACING.csv [OUT.md]
--
-- FACING.csv is the per-frame table Om.Runtime.HeroBodyFacesFront writes (OM_BODY_FACING_OUT): it carries every hero
-- slot's binding (clip, start, end, impact, contact). The game's timings come from scripts/lua_data (never changed here):
--   basic attack   interval = base_attack_time / (1 + agility * agility_attack_speed / 100); windup 35 %, backswing 65 %
--                  (omoba-core attack_phase.rs). The client maps clip start..impact onto the windup, impact..contact onto
--                  the first 0.2 s of the backswing (MeleeHitAfterWindupSeconds) and contact..end onto the rest
--                  (OmAnimatedUnitActor::CalculateNativeAttackPhaseCursor), so the rate is what can go wrong.
--   cast           the generic cast slot is stretched over the ability's cast_time (ApplyNativePreparation); a cast_time
--                  under 0.15 s shows no wind-up (MinPreparationSeconds) and is not checked.
--   ability_<id>   plays at its own speed from the cast, cut after 3 s (CastClipSeconds) or sooner by an attack or a walk.
--   recovery       never slower than 1x: a short follow-through ends early and the stance shows (not an issue).
-- Levels 1 and max_level, no items.
--   move           the run's stride (the `stride` rows: the planted foot's slide, cm/s at 1x). The client plays the run at
--                  the actor's ground speed over it, 0.7-1.5x (UpdateNativeMoveRate); a stride far under the others' means
--                  the feet barely slide back, and the run skates at any rate.
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p=b.lib('path')
local M={}

M.SLOW,M.FAST,M.FAST_MAX=0.5,2.0,2.5 -- rate bounds: level 1 within SLOW..FAST, max level at most FAST_MAX
-- A cast slower than 0.6x plays at 0.6x and holds before its release (ApplyNativePreparation): not an issue.
M.CAST_SLOW,M.CAST_FAST=0,2.5
M.MIN_STRIDE=80 -- cm/s: the library and Mixamo runs slide 120-155
M.ABILITY_CUT=3.3 -- an ability clip longer than this loses its follow-through to the 3 s cut
M.MIN_PREPARATION=0.15
local WINDUP,LAG,CAST_CLIP=0.35,0.2,3.0

local function read_csv(file)
  local slots={}
  local h=assert(io.open(file,'rb'))
  local header=h:read('l')
  assert(header and header:match('^hero,slot,clip,start,end,impact,contact'),file..' is not an OM_BODY_FACING_OUT table')
  for line in h:lines()do
    local hero,slot,clip,s,e,i,c=line:match('^([^,]+),([^,]+),([^,]+),([^,]+),([^,]+),([^,]+),([^,]+),')
    if hero and slot=='stride'then
      local speed=tonumber(line:match('^[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,([^,]+)'))
      slots[hero]=slots[hero]or{};slots[hero].stride={clip=clip,speed=speed}
    elseif hero and slot~='refpose'then
      slots[hero]=slots[hero]or{}
      slots[hero][slot]=slots[hero][slot]or{clip=clip,start=tonumber(s),finish=tonumber(e),impact=tonumber(i),contact=tonumber(c)}
    end
  end
  h:close()
  return slots
end

local function content()
  local cb=require('content_builder').new(p.join(b.root,'scripts','lua_data'))
  local heroes=cb.include('templates/hero_source_stats.lua').apply(cb.include('templates/heroes.lua'),cb.include('templates/hero_sources.lua'))
  local abilities={}
  for _,list in ipairs({cb.include('templates/authored_heroes.lua').abilities or{},cb.include('templates/abilities.lua')})do
    for k,a in pairs(list)do if type(a)=='table'then abilities[a.id or k]=a end end
  end
  local rules=cb.include('templates/attribute_rules.lua')
  local game=cb.include('templates/game_rules.lua')
  return heroes,abilities,rules,game
end

local function find(t,key)
  if type(t)~='table'then return nil end
  if t[key]~=nil then return t[key]end
  for _,v in pairs(t)do local r=find(v,key);if r~=nil then return r end end
end

local function attack_rates(bind,interval)
  local windup,back=interval*WINDUP,interval*(1-WINDUP)
  local r={windup=(bind.impact-bind.start)/windup}
  if bind.contact and bind.contact>bind.impact and bind.contact<bind.finish then
    local lag=math.min(LAG,back*0.5)
    r.contact=(bind.contact-bind.impact)/lag
    r.tail=(bind.finish-bind.contact)/(back-lag)
  else
    r.tail=(bind.finish-bind.impact)/back
  end
  return r
end

function M.check(csv)
  local slots=read_csv(csv)
  local heroes,abilities,rules,game=content()
  local per_agi=find(rules,'agility_attack_speed')or 1.5
  local max_level=find(game,'max_level')or 25
  local rows,issues={},{}
  local function issue(hero,slot,clip,what)issues[#issues+1]={hero=hero,slot=slot,clip=clip,what=what}end
  local ids={}
  for _,h in ipairs(heroes)do if slots[h.id]then ids[#ids+1]=h.id end end
  table.sort(ids)
  local by={};for _,h in ipairs(heroes)do by[h.id]=h end
  for _,id in ipairs(ids)do
    local h,s=by[id],slots[id]
    local gain=type(h.level_growth)=='table'and h.level_growth.agility_per_level or 0
    local function interval(level)
      local agi=h.agility+gain*(level-1)
      return h.base_attack_time/math.max(0.1,1+agi*per_agi/100)
    end
    local i1,im=interval(1),interval(max_level)
    for slot,bind in pairs(s)do
      if slot=='stride'then
      elseif slot=='attack'or slot=='critical'or slot:match('^attack_')or slot:match('^critical_')then
        if not(bind.impact and bind.impact>bind.start and bind.impact<bind.finish)then
          issue(id,slot,bind.clip,('命中點 %.2f s 不在片段 %.2f～%.2f s 內，前端無法對時'):format(bind.impact or -1,bind.start,bind.finish))
        else
          local a,z=attack_rates(bind,i1),attack_rates(bind,im)
          rows[#rows+1]={hero=id,slot=slot,clip=bind.clip,i1=i1,im=im,a=a,z=z}
          for _,part in ipairs({{'windup','前搖'},{'contact','命中段'},{'tail','收招'}})do
            local r1,r2=a[part[1]],z[part[1]]
            if r1 and r1<M.SLOW and part[1]=='windup' then issue(id,slot,bind.clip,('%s 1 級 %.2f 倍，太慢'):format(part[2],r1))end
            if r1 and r1>M.FAST then issue(id,slot,bind.clip,('%s 1 級 %.2f 倍，太快'):format(part[2],r1))end
            if r2 and r2>M.FAST_MAX then issue(id,slot,bind.clip,('%s %d 級 %.2f 倍，太快'):format(part[2],max_level,r2))end
          end
        end
      end
    end
    if s.stride and s.stride.speed and s.stride.speed<M.MIN_STRIDE then
      issue(id,'move',s.stride.clip,('跑步時落地腳每秒只往後滑 %.0f cm（一般跑步 120～155），任何倍率都會滑步'):format(s.stride.speed))
    end
    -- The generic cast over each ability's first-level cast_time; each ability clip against the 1 s cut.
    local cast=s.cast
    for _,ab in ipairs(h.abilities or{})do
      local aid=type(ab)=='table'and(ab.id or ab[1])or ab
      local def=abilities[aid]
      local ct=def and type(def.levels)=='table'and def.levels[1]and def.levels[1].cast_time or 0
      if cast and ct and ct>=M.MIN_PREPARATION then
        local span=cast.finish-cast.start
        local rate=span/ct
        if rate>M.CAST_FAST or rate<M.CAST_SLOW then
          issue(id,'cast',cast.clip,('%s 施法時間 %.2f s，通用施法動作 %.2f s 要用 %.2f 倍播放'):format(aid,ct,span,rate))
        end
      end
      local own=s['ability_'..tostring(aid)]
      if own then
        local len=own.finish-own.start
        if len>M.ABILITY_CUT then issue(id,'ability_'..aid,own.clip,('技能動作 %.2f s，前端只播 %.1f s，後面 %.2f s 被切掉'):format(len,CAST_CLIP,len-CAST_CLIP))end
      end
    end
  end
  return rows,issues
end

local function short(clip,hero)return(clip:gsub('^'..hero..'_',''))end

function M.report(rows,issues)
  local out={'# 英雄動畫時間檢查','','由 scripts/hero_anim_timing_check.lua 產生。倍率 = 片段時間 ÷ 遊戲時間；1 級、滿級，無裝備。','',
    '## 問題清單','','| 英雄 | 槽位 | 片段 | 問題 |','|---|---|---|---|'}
  table.sort(issues,function(x,y)if x.hero~=y.hero then return x.hero<y.hero end return x.slot<y.slot end)
  for _,i in ipairs(issues)do out[#out+1]=('| %s | %s | %s | %s |'):format(i.hero,i.slot,short(i.clip,i.hero),i.what)end
  out[#out+1]='';out[#out+1]='## 普攻倍率'
  out[#out+1]='';out[#out+1]='| 英雄 | 槽位 | 片段 | 攻擊間隔 1 級／滿級 | 前搖 | 命中段 | 收招 |'
  out[#out+1]='|---|---|---|---|---|---|---|'
  table.sort(rows,function(x,y)if x.hero~=y.hero then return x.hero<y.hero end return x.slot<y.slot end)
  local function pair(a,z)if not a then return '-' end return('%.2f／%.2f'):format(a,z)end
  for _,r in ipairs(rows)do
    out[#out+1]=('| %s | %s | %s | %.2f／%.2f s | %s | %s | %s |'):format(r.hero,r.slot,short(r.clip,r.hero),r.i1,r.im,
      pair(r.a.windup,r.z.windup),pair(r.a.contact,r.z.contact),pair(r.a.tail,r.z.tail))
  end
  return table.concat(out,'\n')..'\n'
end

function M.main(argv)
  local csv=assert(argv[1],'usage: hero_anim_timing_check.lua FACING.csv [OUT.md]')
  local rows,issues=M.check(csv)
  local text=M.report(rows,issues)
  if argv[2]then local f=assert(io.open(argv[2],'wb'));f:write(text);f:close()end
  print(('hero anim timing: %d attack slots, %d issue(s)%s'):format(#rows,#issues,argv[2]and(' -> '..argv[2])or''))
  return #issues
end

if not pcall(debug.getlocal,4,1)then M.main(arg)end
return M
