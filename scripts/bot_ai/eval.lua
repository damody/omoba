-- 機器人評估：同一批種子各跑舊行為與新行為，列成對照表（計畫 docs/plans/2026-12-24-bot-ai）。
--
--   tools\lua\lua.exe scripts\bot_ai\eval.lua --bin DIR --out NEW_DIR [--variants v1,v2] [--seeds 1-20]
--     [--seconds 900] [--map nobu] [--hz 120] [--jobs 12] [--roster mixed|shipped] [--ai key=value,...]
--     [--reuse v1=OLD_DIR] [--root TREE] [--official MAIN] [--changed-list FILE] [--plans OLD_DIR] [--trace yes]
--
-- DIR 放 bot_ai_eval.exe 和全部 script DLL，以及 cargo 在它們旁邊寫的 .d 建置紀錄；複製時要保留修改時間。
-- 開跑前先核對（identity.lua）：TREE 編進去的來源要和 MAIN（預設本倉庫）相同，不同的檔要逐行列在
-- --changed-list，否則不開跑；身分寫進每份報告的 identity 與 identity.json。--plans 沿用另一批的對局計畫，
-- --trace yes 每局多留逐半秒紀錄（.tsv）。每個種子換一組英雄（mixed：107 位新版裡依種子抽十位，
-- 依資料分配定位），新舊用同一組。--reuse 沿用以前跑過的某一種的報告，不重跑。
-- 只有統計，不是驗收；沒有重播比對（那是 moba-headless 的工作）。
local source=debug.getinfo(1,'S').source:sub(2)
local here=assert(source:match('^(.*)[/\\]'))
package.path=here..'/?.lua;'..here..'/../?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,time=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('time')
local identity=require('identity')
local M={}

-- 決定性抽樣：不用 math.random，換機器結果一樣。
local function shuffled(list,seed)
  local out,state={},seed*2654435761%4294967296
  for i,v in ipairs(list) do out[i]=v end
  for i=#out,2,-1 do
    state=(state*1664525+1013904223)%4294967296
    local j=(state>>8)%i+1
    out[i],out[j]=out[j],out[i]
  end
  return out
end

function M.plan(root,options,variant,seed)
  local data=root..'/scripts/lua_data/'
  local plan=assert(loadfile(data..'moba_role_match.lua'))()
  plan.map_id=options.map
  if options.roster=='mixed' then
    local names={}
    for _,row in ipairs(dofile(root..'/scripts/hero_dlls.lua')) do
      if not row.hero:find('_old',1,true) then names[#names+1]=row.hero end
    end
    local drawn,lanes=shuffled(names,seed),require('hero_lane_roles')
    local roles={'top','mid','carry','support','jungle'}
    for team=1,2 do
      local share={}
      for i=1,5 do share[i]=drawn[(team-1)*5+i] end
      local seating=lanes.assign(share,roles)
      for _,player in ipairs(plan.players) do if player.team_id==team then player.hero=seating[player.role] end end
    end
    plan.ability_policies=assert(loadfile(data..'bot_auto_policies.lua'))()(plan.ability_policies,plan.players)
    -- 執行端上限 64 條；抽到技能特別多的陣容時捨去最後面的。
    while #plan.ability_policies>64 do table.remove(plan.ability_policies) end
  end
  if variant~='v1' then
    plan.bot_ai={}
    for key,value in pairs(dofile(here..'/recipe.lua').DEFAULTS) do plan.bot_ai[key]=value end
    plan.bot_ai.version=variant
    for key,value in (options.ai or ''):gmatch('([%w_]+)=([^,]+)') do plan.bot_ai[key]=tonumber(value) or value end
  end
  return plan
end

-- 一局的報告加總成一種行為的指標。
function M.summary(reports)
  local s={n=#reports,inputs=0,minutes=0,input_ticks=0,shared=0,deaths=0,kills=0,tower=0,outnumbered=0,exposed=0,stories={},calls=0,answered=0,net={},taken={},chances=0,line_kills=0,left=0,stayed=0,blows=0,bare=0,blows_unchanneled=0,bare_unchanneled=0,foe_dead=0,tries=0,had=0,used=0,killed=0,creeps=0,creeps_in=0,summons=0,summons_in=0,line_seconds=0,idle=0,last_hits={},
    neutrals=0,apm={},retarget={},react={},vanish={},recalls=0,threatened=0,tower_hits=0,finished=0,game=0,fight=0,attackers=0,
    focused=0,bots_mean=0,bots_p99=0,bots_max=0,step=0,max_shared=0,hero_damage=0,role_minutes={}}
  for _,r in ipairs(reports) do
    s.input_ticks=s.input_ticks+r.input_ticks; s.shared=s.shared+r.shared_ticks; s.max_shared=math.max(s.max_shared,r.shared_max)
    s.minutes=s.minutes+r.game_seconds/60; s.finished=s.finished+(r.finished and 1 or 0)
    s.fight=s.fight+r.fight.samples; s.attackers=s.attackers+r.fight.attackers; s.focused=s.focused+r.fight.focused
    s.bots_mean=s.bots_mean+r.bots_us.mean_per_tick/#reports; s.bots_p99=s.bots_p99+r.bots_us.p99/#reports
    s.bots_max=math.max(s.bots_max,r.bots_us.max); s.step=s.step+r.step_ms_mean/#reports
    if r.exchanges then
      for _,v in ipairs(r.exchanges.net) do s.net[#s.net+1]=v/10 end
      for _,v in ipairs(r.exchanges.taken) do s.taken[#s.taken+1]=v/10 end
      s.chances=s.chances+r.kill_lines.chances; s.line_kills=s.line_kills+r.kill_lines.kills
      s.line_seconds=s.line_seconds+r.kill_lines.exposed_seconds
    end
    for key,v in pairs(r.manners or {}) do if s[key] then s[key]=s[key]+v end end
    for key,v in pairs(r.manners and r.manners.unused or {}) do if key:find('foe_dead',1,true) then s.foe_dead=s.foe_dead+v end end
    for _,v in ipairs(r.vanish_steps) do s.vanish[#s.vanish+1]=v end
    for _,h in ipairs(r.heroes) do
      s.deaths=s.deaths+h.deaths; s.kills=s.kills+h.kills; s.tower=s.tower+h.tower_deaths
      s.outnumbered=s.outnumbered+h.outnumbered_deaths; s.idle=s.idle+h.idle_deaths
      s.exposed=s.exposed+(h.outnumbered_seconds or 0)
      s.calls=s.calls+(h.calls or 0); s.answered=s.answered+(h.answered or 0)
      for story,n in pairs(h.outnumbered_stories or {}) do s.stories[story]=(s.stories[story] or 0)+n end
      s.last_hits[h.role]=(s.last_hits[h.role] or 0)+h.last_hits
      s.role_minutes[h.role]=(s.role_minutes[h.role] or 0)+r.game_seconds/60
      s.neutrals=s.neutrals+h.neutrals; s.apm[#s.apm+1]=h.apm; s.recalls=s.recalls+h.recalls
      s.threatened=s.threatened+h.recalls_threatened; s.tower_hits=s.tower_hits+h.tower_hits; s.hero_damage=s.hero_damage+h.hero_damage
      for _,v in ipairs(h.retarget_ticks) do s.retarget[#s.retarget+1]=v*1000/r.hz end
      for _,v in ipairs(h.react_ticks) do s.react[#s.react+1]=v*1000/r.hz end
    end
  end
  for _,list in ipairs({s.apm,s.retarget,s.react,s.vanish}) do table.sort(list) end
  return s
end

local function at(list,q) return #list==0 and 0 or list[math.floor((#list-1)*q+0.5)+1] end
local function mean(list) local t=0 for _,v in ipairs(list) do t=t+v end return #list==0 and 0 or t/#list end

function M.rows(s)
  local per10=function(v) return v/s.minutes*10 end
  local spread=function(list) return ('%.0f／%.0f／%.0f'):format(at(list,0.1),at(list,0.5),at(list,0.9)) end
  local under=0 for _,v in ipairs(s.retarget) do if v<100 then under=under+1 end end
  local rows={
    {'局數／打完的局數',('%d／%d'):format(s.n,s.finished)},
    {'有指令的 tick 中，兩台以上同時下的比例',('%.1f%%'):format(100*s.shared/math.max(1,s.input_ticks))},
    {'同一 tick 最多幾台',('%d'):format(s.max_shared)},
    {'每台每分鐘操作數 10／50／90 百分位',spread(s.apm)},
    {'目標消失到下一個指令（毫秒）10／50／90',spread(s.retarget)},
    {'其中不到 100 毫秒的比例',('%.1f%%'):format(100*under/math.max(1,#s.retarget))},
    {'敵方英雄現身到下一個指令（毫秒）10／50／90',spread(s.react)},
    {'每 10 分鐘死亡（全場）',('%.1f'):format(per10(s.deaths))},
    {'每 10 分鐘塔下死亡',('%.2f'):format(per10(s.tower))},
    {'每 10 分鐘以少打多死亡',('%.2f'):format(per10(s.outnumbered))},
    {'　其中：隊友先倒／沒看到人數／看到還留著／退了仍被追上',('%.2f／%.2f／%.2f／%.2f'):format(per10(s.stories.ally_fell or 0),
      per10(s.stories.unseen or 0),per10(s.stories.stayed or 0),per10(s.stories.caught or 0))},
    {'每 10 分鐘身邊人數劣勢的秒數（全場）',('%.0f'):format(per10(s.exposed))},
    {'每 10 分鐘站著不動被打死',('%.2f'):format(per10(s.idle))},
    {'每 10 分鐘被塔打中次數',('%.1f'):format(per10(s.tower_hits))},
    {'被打著回城的比例',('%.1f%%'):format(100*s.threatened/math.max(1,s.recalls))},
  }
  for _,role in ipairs({'top','mid','carry','support','jungle'}) do
    rows[#rows+1]={'每 10 分鐘補刀：'..role,('%.1f'):format((s.last_hits[role] or 0)/math.max(0.01,s.role_minutes[role] or 0)*10)}
  end
  for _,row in ipairs({
    {'每 10 分鐘野怪（全場）',('%.1f'):format(per10(s.neutrals))},
    {'每 10 分鐘對英雄傷害（全場）',('%.0f'):format(per10(s.hero_damage))},
    {'敵人消失後 5 秒內後退距離（平均，樣本數）',('%.0f（%d）'):format(mean(s.vanish),#s.vanish)},
    {'團戰中打同一目標的比例（取樣數）',('%.1f%%（%d）'):format(100*s.focused/math.max(1,s.attackers),s.fight)},
    {'隊友開戰後 8 秒內到場的比例（在 1300 到 3800 距離內的人次）',('%.1f%%（%d）'):format(100*s.answered/math.max(1,s.calls),s.calls)},
    {'每 10 分鐘換血次數（全場）',('%.1f'):format(per10(#s.net))},
    {'每次換血：先出手的人打掉對方／淨賺（占血量上限）',('%.1f%%／%+.1f%%'):format(mean(s.taken),mean(s.net))},
    {'敵人進入斬殺線後 6 秒內死亡的比例（次數）',('%.1f%%（%d）'):format(100*s.line_kills/math.max(1,s.chances),s.chances)},
    {'每 10 分鐘待在敵人斬殺線內的秒數（全場）',('%.0f'):format(per10(s.line_seconds))},
    {'換血後 5 秒內離開敵方射程的比例（次數）',('%.1f%%（%d）'):format(100*s.left/math.max(1,s.left+s.stayed),s.left+s.stayed)},
    {'在敵方射程內換血時，技能全在冷卻的時間比例',('%.1f%%'):format(100*s.bare/math.max(1,s.blows))},
    {'　扣掉正在持續施放的時間（取樣數）',s.blows_unchanneled==0 and '沒有量到' or ('%.1f%%（%d）'):format(100*s.bare_unchanneled/s.blows_unchanneled,s.blows_unchanneled)},
    {'斬殺嘗試：手上好的傷害技能用掉幾招（次數）',('%.0f%%（%d）'):format(100*s.used/math.max(1,s.had),s.tries)},
    {'　扣掉敵人先死、來不及用的招（好的招數）',s.had==0 and '沒有量到' or ('%.1f%%（%d）'):format(100*s.used/math.max(1,s.had-s.foe_dead),s.had-s.foe_dead)},
    {'斬殺嘗試 6 秒內成功的比例',('%.1f%%'):format(100*s.killed/math.max(1,s.tries))},
    {'疊在同伴身上的比例：小兵／召喚物',('%.1f%%／%.1f%%'):format(100*s.creeps_in/math.max(1,s.creeps),100*s.summons_in/math.max(1,s.summons))},
    {'機器人階段每 tick 平均／99%／最大（微秒）',('%.0f／%.0f／%.0f'):format(s.bots_mean,s.bots_p99,s.bots_max)},
    {'整個 tick 平均（毫秒，含視野，並行跑時偏高）',('%.2f'):format(s.step)},
  }) do rows[#rows+1]=row end
  return rows
end

function M.table(names,summaries)
  local lines={'| 指標 | '..table.concat(names,' | ')..' |','|---|'..('---|'):rep(#names)}
  local columns={}
  for i,s in ipairs(summaries) do columns[i]=M.rows(s) end
  for row=1,#columns[1] do
    local cells={columns[1][row][1]}
    for i=1,#columns do cells[#cells+1]=columns[i][row][2] end
    lines[#lines+1]='| '..table.concat(cells,' | ')..' |'
  end
  return table.concat(lines,'\n')
end

-- 身分放在報告最前面，其餘位元組不動。
function M.stamp(file,text)
  path.write(file,(path.read(file,true):gsub('^%s*{',function() return '{"identity":'..text..',' end,1)),true,true)
end

function M.main(args)
  local o={variants='v1,v2',seeds='1-20',seconds='900',map='nobu',hz='120',jobs='12',roster='mixed',root=b.root}
  local i=1
  while i<=#args do o[assert(args[i]:match('^%-%-([%w_-]+)$'),'unknown option '..args[i])]=assert(args[i+1],'missing value');i=i+2 end
  assert(o.bin and o.out,'--bin and --out are required')
  local root=(o.root:gsub('\\','/'))
  local bin,out=path.absolute(o.bin,b.root),path.absolute(o.out,b.root)
  assert(not path.exists(out),'output must be a new directory: '..out)
  local changed={}
  if o['changed-list'] then
    for line in path.read(path.absolute(o['changed-list'],b.root)):gmatch('[^\r\n]+') do
      line=line:match('^%s*(.-)%s*$')
      if line~='' and line:sub(1,1)~='#' then changed[#changed+1]=line end
    end
  end
  local official=path.absolute(o.official or b.root,b.root)
  local head=process.run('git',{'-C',official,'rev-parse','HEAD'})
  local who=identity.check({root=path.absolute(root,b.root),official=official,bin=bin,changed=changed,commit=(head.stdout or ''):match('%x+')})
  local stamp=json.encode(who)
  path.mkdir_p(out)
  path.write(path.join(out,'identity.json'),stamp,true)
  local reuse={}
  for name,dir in (o.reuse or ''):gmatch('([%w_]+)=([^,]+)') do reuse[name]=path.absolute(dir,b.root) end
  local first,last=o.seeds:match('^(%d+)%-(%d+)$')
  if not first then first=assert(o.seeds:match('^%d+$'),'--seeds takes N or A-B');last=first end
  local names,queue={},{}
  for name in o.variants:gmatch('[^,]+') do
    names[#names+1]=name
    if not reuse[name] then for seed=tonumber(first),tonumber(last) do queue[#queue+1]={name=name,seed=seed} end end
  end
  local env=require('moba_compiled_content').environment({RAYON_NUM_THREADS='2'})
  local running,failed={},{}
  local function finish(job)
    if path.is_file(job.report) then M.stamp(job.report,stamp)
    else failed[#failed+1]=job.name..' 種子 '..job.seed..'：'..(path.read(job.log..'.err'):sub(-400)) end
  end
  while #queue>0 or #running>0 do
    while #queue>0 and #running<tonumber(o.jobs) do
      local job=table.remove(queue,1)
      local stem=path.join(out,('%s-%04d'):format(job.name,job.seed))
      job.report,job.log=stem..'.json',stem..'.log'
      local kept=o.plans and path.join(path.absolute(o.plans,b.root),('%s-%04d.plan.json'):format(job.name,job.seed))
      path.write(stem..'.plan.json',kept and path.read(kept) or json.encode(M.plan(root,o,job.name,job.seed)),true)
      local more=o.trace=='yes' and {'--trace',stem..'.tsv'} or {}
      job.pid=process.spawn(path.join(bin,'bot_ai_eval.exe'),{'--role-plan',stem..'.plan.json','--scripts-dir',bin,'--report',job.report,
        '--seed',tostring(job.seed),'--seconds',o.seconds,'--hz',o.hz,table.unpack(more)},{cwd=out,env=env,stdout=job.log,stderr=job.log..'.err'})
      running[#running+1]=job
    end
    for index=#running,1,-1 do
      if not process.inspect(running[index].pid) then finish(table.remove(running,index)) end
    end
    time.sleep_ms(300)
  end
  local summaries={}
  for index,name in ipairs(names) do
    local reports={}
    for seed=tonumber(first),tonumber(last) do
      local file=path.join(reuse[name] or out,('%s-%04d.json'):format(name,seed))
      if path.is_file(file) then reports[#reports+1]=json.read(file) end
    end
    assert(#reports>0,name..' 沒有任何報告；'..table.concat(failed,'\n'))
    summaries[index]=M.summary(reports)
  end
  local text=('內容身分 %s，行為版本 %s，正式版提交 %s，與正式版不同的檔 %d 個\n\n'):format(who.content,who.behavior,who.official or '未知',#who.changed)..M.table(names,summaries)
  for _,line in ipairs(failed) do text=text..'\n\n失敗：'..line end
  path.write(path.join(out,'table.md'),text..'\n',true)
  print(text)
  return #failed==0 and 0 or 1
end

if arg and arg[0] and arg[0]:find('eval%.lua$') then os.exit(M.main(arg)) end
return M
