-- 不開畫面看一位英雄的技能做了什麼：改完程式或數值，幾秒內拿到每次施放的傷害、命中數、冷卻、耗魔與狀態。
--
--   tools\lua\lua.exe scripts\hero_scenario.lua --hero <英雄> [--ability <技能 id>] [--rank N] [--compare]
--       [--no-build] [--gap 秒] [--seed N] [--out 目錄] [--target-dir 目錄] [--json]
--
--   1. 只編這位英雄的 DLL（dev-hot，和 hero_hot_reload.lua 相同）
--   2. 擺一個小舞台：25 級的英雄、旁邊一位敵人和一位友軍都站著不動，每隔 --gap 秒放一招
--   3. moba-headless 開局就換上新 DLL，跑完寫出事件（--scenario），不重播、不佔實機局的鎖
--   4. 印出每一招的摘要；完整事件在 <out>/events.json，摘要在 <out>/summary.json
--
-- --compare 另外用沒換 DLL 的版本跑一次，列出兩邊不同的地方。
-- moba-headless 與整組 script DLL 用現成的 release 建置（OM_RUST_RUN_BINARIES 可指定），本工具不建置它們。
-- 只看主動技能：被動要靠普攻或受傷觸發，選樹木的技能沒有目標可選，都會列在「沒有放」。道具還不支援。
-- --json 給程式呼叫：標準輸出只有一份 JSON，是 summary.json 的內容加上 out；失敗時是
-- {"error":{"code","message","hint"}}，結束碼 1。code 是 invalid_argument、not_found、not_castable、
-- build_failed、not_built、run_failed 其中之一。
-- 這是試調用的結果，不是驗收；交付前照舊跑正式建置與對局。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,time=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('time')
local reload=require('hero_hot_reload')
local M={}

M.LEVEL=25
-- 這麼久的狀態就是永久（秒）。
M.FOREVER=100000
M.FIRST_SECONDS=3
M.HERO,M.ALLY,M.ENEMY=1,2,6
-- 三個位子相距一百多單位：近身技能也打得到。
M.PLACES={['1']={2300,2000},['2']={2300,1880},['6']={2420,2000}}

function M.options(args)
  local options={build=true,gap=8,seed=7}
  local i=1
  while i<=#args do
    local key=args[i]
    if key=='--no-build' then options.build=false
    elseif key=='--compare' then options.compare=true
    elseif key=='--json' then options.json=true
    elseif key=='--help' or key=='-h' then options.help=true
    elseif ({['--hero']=1,['--ability']=1,['--rank']=1,['--gap']=1,['--seed']=1,['--out']=1,['--target-dir']=1})[key] then
      i=i+1;options[key:sub(3):gsub('%-','_')]=assert(args[i],key..' 要給值')
    else error('不認得的參數：'..key,0) end
    i=i+1
  end
  if options.help then return options end
  assert(options.hero,'要給 --hero')
  for _,name in ipairs{'rank','gap','seed'} do
    if options[name] then options[name]=assert(math.tointeger(tonumber(options[name])),'--'..name..' 要是整數') end
  end
  assert(options.gap>=1 and options.gap<=60,'--gap 要在 1 到 60 秒')
  return options
end

-- 這位英雄的 v3 文件。
function M.document(hero)
  local tools=path.join(b.root,'docs','character_pipeline','tools')
  PACKAGE_V3_AS_MODULE=true
  local v3=dofile(path.join(tools,'package_v3.lua'))
  PACKAGE_V3_AS_MODULE=nil
  local file=dofile(path.join(tools,'v3_sources.lua')).hero_path(b.root,hero)
  return assert(v3.load_file(assert(file,'找不到 '..hero..' 的 v3.lua')))
end

-- 要放的招式 {ability,rank,target} 與沒有放的 {ability,reason}。
function M.casts(document,options)
  local casts,skipped={},{}
  for _,ability in ipairs(document.abilities) do
    if not options.ability or ability.id==options.ability then
      -- 沒有寫的欄位也算：目標可以放在 behavior 或技能本身。
      local target=ability.target or ability.behavior and ability.behavior.target or {type='none'}
      local place
      if target.type=='none' then place={kind='none'}
      elseif target.type=='unit' then place={kind='player',player=target.team=='ally' and M.ALLY or M.ENEMY}
      elseif target.type~='tree' then place={kind='player_point',player=M.ENEMY} end
      if ability.kind=='passive' then skipped[#skipped+1]={ability=ability.id,reason='被動'}
      elseif not place then skipped[#skipped+1]={ability=ability.id,reason='要選樹木'}
      elseif ability.slot=='sub' then skipped[#skipped+1]={ability=ability.id,reason='替換用的技能，不在技能列'}
      else casts[#casts+1]={ability=ability.id,rank=math.min(options.rank or ability.max_level,ability.max_level),target=place,ultimate=ability.slot=='R'} end
    end
  end
  -- 大絕最後放：有些大絕會換掉或改變其他技能，先放就看不到平常的樣子。
  local order={}
  for _,ultimate in ipairs{false,true} do
    for _,cast in ipairs(casts) do if cast.ultimate==ultimate then order[#order+1]=cast end end
  end
  casts=order
  assert(#casts>0 or not options.ability,'放不了 '..tostring(options.ability)..'：'..(skipped[1] and skipped[1].reason or '沒有這個技能'))
  assert(#casts>0,'沒有可以放的主動技能')
  return casts,skipped
end

-- moba-headless 的對局方案，與要跑的秒數。
function M.plan(hero,casts,gap)
  local schedule={}
  for i,cast in ipairs(casts) do
    schedule[i]={player=M.HERO,ability=cast.ability,rank=cast.rank,target=cast.target,first_seconds=M.FIRST_SECONDS+(i-1)*gap,every_seconds=0}
  end
  local other=hero=='honda_tadakatsu' and 'murakami_yoshikiyo' or 'honda_tadakatsu'
  local ally=hero=='tamako' and 'murakami_yoshikiyo' or 'tamako'
  local seats={M.HERO,M.ALLY,M.ENEMY}
  return {schema_version=1,map_id='nobu',think_hz=5,mana_enabled=true,ability_learning={{ability='*',rank=0}},
    ability_policies=json.array and json.array({}) or {},item_builds=json.array and json.array({}) or {},
    players={
      {player_id=M.HERO,team_id=1,hero=hero,role='top',lane='top',bot=true},
      {player_id=M.ALLY,team_id=1,hero=ally,role='mid',lane='mid',bot=true},
      {player_id=M.ENEMY,team_id=2,hero=other,role='top',lane='top',bot=true}},
    showcase={start_level=M.LEVEL,minion_waves=false,hold_players=seats,hold_hp_permille=1000,refill_players=seats,
      placements=M.PLACES,casts=schedule}},M.FIRST_SECONDS+#casts*gap
end

-- 失敗都帶固定的代號；已經有代號的照原樣往外傳。
local function step(code,hint,fn,...)
  local result=table.pack(pcall(fn,...))
  if result[1] then return table.unpack(result,2,result.n) end
  local problem=result[2]
  if type(problem)=='table' and problem.code then error(problem,0) end
  error({code=code,message=(tostring(problem):gsub('^%a?:?[^:\n]*%.lua:%d+: ','')),hint=hint},0)
end
function M.problem(value)
  if type(value)=='table' and value.code then return value end
  return {code='run_failed',message=tostring(value)}
end

-- 模擬程式比它的原始碼舊：結果可能不是現在的規則算的。
function M.warnings(files,deps)
  local list={}
  for _,file in ipairs(files) do
    local stale=(deps and deps.stale or require('run_artifacts').stale_sources)(file)
    if stale and #stale>0 then list[#list+1]=('%s 比 %d 個原始碼檔舊，結果可能過時，請重新建置；例如 %s'):format(file,#stale,stale[1].file) end
  end
  return list
end

local function add(list,value,limit) if #list<(limit or 50) then list[#list+1]=value end end

-- 事件整理成每一招一列。傷害靠產生碼附的技能標籤歸戶；狀態算到下一招為止。
function M.summarize(report,casts)
  local rows,by={},{}
  for i,cast in ipairs(casts) do
    rows[i]={ability=cast.ability,rank=cast.rank,result='沒有放出',hits=0,damage_before=0,damage_after=0,statuses={},problems={}}
    by[cast.ability]=rows[i]
  end
  local current
  local status_seen={}
  for _,event in ipairs(report.events) do
    local ours=event.by and event.by.player==M.HERO
    local row=ours and by[event.ability]
    if event.kind=='cast' and row then
      if event.result=='windup' then current=row;row.windup_tick=event.tick;row.result='前搖後沒有放出'
      elseif event.result=='accepted' then
        current=row;row.result='成功';row.tick,row.cooldown,row.mana=event.tick,event.cooldown,event.mana
      else
        if row.result~='成功' then row.result='失敗' end
        add(row.problems,event.result..(event.reason and '：'..event.reason or ''))
      end
    elseif event.kind=='damage' and row then
      if event.result=='applied' then
        row.hits=row.hits+1
        row.damage_before,row.damage_after=row.damage_before+event.before,row.damage_after+(event.after or 0)
      else add(row.problems,'傷害沒有生效：'..event.result) end
    elseif event.kind=='status' and event.result=='gained' and current then
      local who=event.to.player==M.HERO and '自己' or event.to.player==M.ALLY and '友軍' or event.to.player==M.ENEMY and '敵人' or event.to.unit
      local key=current.ability..'|'..who..'|'..event.status
      if not status_seen[key] then
        status_seen[key]=true
        add(current.statuses,{to=who,status=event.status,seconds=event.seconds})
      end
    end
  end
  return rows
end

local function number(value) return value and (('%.1f'):format(value):gsub('%.0$','')) or '—' end

function M.text(row)
  local statuses={}
  for _,item in ipairs(row.statuses) do statuses[#statuses+1]=('%s %s %s'):format(item.to,item.status,(item.seconds or 0)>=M.FOREVER and '永久' or number(item.seconds)..' 秒') end
  return ('%s（%d 階）%s：命中 %d 次，傷害 %s → 實際 %s，冷卻 %s 秒，耗魔 %s%s%s'):format(row.ability,row.rank,row.result,row.hits,
    number(row.damage_before),number(row.damage_after),number(row.cooldown),number(row.mana),
    #statuses>0 and '；狀態：'..table.concat(statuses,'、') or '',
    #row.problems>0 and '；問題：'..table.concat(row.problems,'、') or '')
end

-- 兩次摘要不同的招式：{ability,before,after}。
function M.differences(before,after)
  local list={}
  for i,row in ipairs(after) do
    -- 換版可能差一個 tick，施放時間不比。
    if M.text(before[i])~=M.text(row) then list[#list+1]={ability=row.ability,before=M.text(before[i]),after=M.text(row)} end
  end
  return list
end

function M.run(options,deps)
  deps=deps or {}
  local log=deps.log or print
  local run_process=deps.run or function(exe,args,opts) return process.run(exe,args,opts) end
  local began=time.monotonic_ms()
  local names='英雄用內容 id，例如 murakami_yoshikiyo'
  local module=step('not_found',names,reload.row,options.hero)
  local document=step('not_found',names,M.document,options.hero)
  local casts,skipped=step('not_castable','只能放主動技能；不給 --ability 就全部放一輪',M.casts,document,options)
  local target=reload.target_dir(options)
  local timings={}
  if options.build then timings.build=step('build_failed','先修好編譯錯誤再試',reload.build,module,target,run_process,log) end
  local dll=path.join(target,reload.PROFILE,module.file)
  if not path.is_file(dll) then error({code='not_built',message='找不到建置結果：'..dll,hint='拿掉 --no-build'},0) end
  local out=path.absolute(options.out or path.join('target','hero-scenario',('%s-%d-%04d'):format(options.hero,os.time(),math.random(0,9999))),b.root)
  assert(not path.exists(out),'輸出目錄已存在：'..out)
  path.mkdir_p(out)
  local plan,seconds=M.plan(options.hero,casts,options.gap)
  path.write(path.join(out,'plan.json'),json.encode(plan))
  local artifacts=require('run_artifacts')
  local exe=path.join(artifacts.rust_target(b.root,'omb'),'release','moba-headless.exe')
  local scripts=path.join(artifacts.rust_target(b.root,'scripts'),'release')
  if not path.is_file(exe) then
    error({code='not_built',message='找不到 '..exe,hint='先建置：cargo build --release --manifest-path omb/Cargo.toml -p omobab --features compiled-content-only --bin moba-headless'},0)
  end
  local warnings=M.warnings({exe},deps)
  for _,text in ipairs(warnings) do log('注意：'..text) end
  local function simulate(name,swap)
    local events=path.join(out,name)
    local args={'--scripts-dir',scripts,'--role-plan',path.join(out,'plan.json'),'--seed',tostring(options.seed),'--profile','60',
      '--observer','off','--report',path.join(out,name..'.failure.json'),'--scenario',events,'--scenario-seconds',tostring(seconds)}
    if swap then args[#args+1]='--hot-swap';args[#args+1]=('0=%s=%s'):format(module.module,dll) end
    local result=run_process(exe,args,{cwd=b.root,check=false,env={OMB_LUA_CONTENT='0',OMB_LUA_HOT_RELOAD='0'}})
    if result.exit_code~=0 then
      -- 真正的原因在最後幾行，前面是載入紀錄。
      local text=(result.stderr or '')..(result.stdout or '')
      error({code='run_failed',message='情境跑不起來：\n'..text:sub(-3000),hint='內容改過但模擬程式沒重建時也會這樣：先重建 moba-headless 與 script DLL'},0)
    end
    return M.summarize(json.decode(path.read(events)),casts)
  end
  local started=time.monotonic_ms()
  local rows=simulate('events.json',true)
  timings.run=time.monotonic_ms()-started
  for _,row in ipairs(rows) do log(M.text(row)) end
  for _,item in ipairs(skipped) do log(('沒有放 %s：%s'):format(item.ability,item.reason)) end
  local summary={schema_version=1,hero=options.hero,module=module.module,seconds=seconds,casts=rows,skipped=skipped,warnings=warnings,out=out}
  if options.compare then
    summary.before=simulate('events-before.json',false)
    summary.differences=M.differences(summary.before,rows)
    log(#summary.differences==0 and '和換版前相同' or ('和換版前不同的有 %d 招'):format(#summary.differences))
    for _,item in ipairs(summary.differences) do log('  前：'..item.before);log('  後：'..item.after) end
  end
  timings.total=time.monotonic_ms()-began
  summary.timings_ms=timings
  path.write(path.join(out,'summary.json'),json.encode(summary))
  log(('用時 %.1f 秒（建置 %.1f、情境 %.1f）；%s'):format(timings.total/1000,(timings.build or 0)/1000,timings.run/1000,out))
  return summary
end

if not pcall(debug.getlocal,4,1) then
  local as_json=false
  for _,value in ipairs(arg) do as_json=as_json or value=='--json' end
  local ok,problem=pcall(function()
    local options=step('invalid_argument','用法見 --help',M.options,arg)
    if options.help then
      print('用法：tools\\lua\\lua.exe scripts\\hero_scenario.lua --hero <英雄> [--ability <技能 id>] [--rank N] [--compare] [--no-build] [--gap 秒] [--seed N] [--out 目錄] [--target-dir 目錄] [--json]')
      return
    end
    -- 進度走標準錯誤，標準輸出只留 JSON。
    local summary=M.run(options,as_json and {log=function(text) io.stderr:write(text..'\n') end} or nil)
    if as_json then print(json.encode(summary)) end
  end)
  if not ok then
    problem=M.problem(problem)
    if as_json then print(json.encode({error=problem}))
    else io.stderr:write(problem.message..(problem.hint and '\n'..problem.hint or '')..'\n') end
    os.exit(1)
  end
end
return M
