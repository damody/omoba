-- 量正式後端每個 tick 的時間（不開網路、不開畫面），或比對兩個版本每個 tick 的結果。
--   tools\lua\lua.exe scripts\moba_tick_bench.lua --out 目錄 [--scene march|battle|crush|cast] [--units N]
--       [--ticks N] [--seed N] [--hash] [--no-pace] [--no-observer] [--bots v2] [--workers N] [--recipe 檔] [--bin 目錄] [--scripts 目錄]
--   tools\lua\lua.exe scripts\moba_tick_bench.lua --compare 目錄A 目錄B [--world]   比對兩次 --hash 的結果（--world 不比封包）
--   tools\lua\lua.exe scripts\moba_tick_bench.lua --report 目錄             重印摘要
-- 先建置：cargo build --release --manifest-path omb/Cargo.toml --bin moba-tick-bench --features compiled-content-only,tick-bench
-- 計時會拿 performance 鎖，照 60 Hz 的節奏跑（--no-pace 連續跑，診斷用）；--hash 不計時、全速跑。
-- 沒有網路與玩家端，是開發用的量測，不是驗收。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,toml=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('toml')
local M={LIMIT_MS=4}

local function rows(file)
  local names,list
  for line in io.lines(file) do
    local cells={}
    for cell in (line:gsub('\r','')..','):gmatch('([^,]*),') do cells[#cells+1]=cell end
    if not names then names,list=cells,{} else
      local row={}
      for i,name in ipairs(names) do row[name]=tonumber(cells[i]) end
      list[#list+1]=row
    end
  end
  return names,list
end
M.rows=rows

local function spread(list,name)
  local v,sum={},0
  for i,row in ipairs(list) do v[i]=row[name]/1e6;sum=sum+v[i] end
  table.sort(v)
  local function at(q) return v[math.max(1,math.min(#v,math.floor((#v-1)*q+1.5)))] or 0 end
  return {mean=#v>0 and sum/#v or 0,p50=at(.5),p99=at(.99),max=v[#v] or 0}
end

function M.report(dir,units)
  local names,all=rows(path.join(dir,'ticks.csv'))
  local summary=json.decode(path.read(path.join(dir,'summary.json')))
  local asked=units or json.decode(path.read(path.join(dir,'run.json'))).units
  -- 人數補滿之後才算；剛開局的 60 個 tick 是載入與第一次揭露。
  local list,full={},asked==0
  for _,row in ipairs(all) do
    if row.alive1+row.alive2>=asked then full=true end
    if row.playing==1 and row.tick>60 and full then list[#list+1]=row end
  end
  local lines={}
  local function out(...) lines[#lines+1]=string.format(...) end
  out('%s  tick %d/%d，計入 %d（人數補滿後）%s',dir,#all,summary.asked_ticks,#list,type(summary.failed)=='string' and '  中止：'..tostring(summary.failed):sub(1,200) or '')
  if #list==0 then print(table.concat(lines,'\n'));return end
  local least,sums,over=math.huge,{},0
  for _,row in ipairs(list) do
    least=math.min(least,row.alive1+row.alive2)
    if row.elapsed_ns>M.LIMIT_MS*1e6 then over=over+1 end
    for _,name in ipairs{'moved','hurt','attacks','died'} do for side=1,2 do local k=name..side;sums[k]=(sums[k] or 0)+row[k] end end
  end
  out('活兵最低 %d；每 tick 平均 移動 %.0f/%.0f 受傷 %.1f/%.1f 出手 %.1f/%.1f 死亡 %.2f/%.2f',least,sums.moved1/#list,sums.moved2/#list,
    sums.hurt1/#list,sums.hurt2/#list,sums.attacks1/#list,sums.attacks2/#list,sums.died1/#list,sums.died2/#list)
  local bytes={0,0};for _,row in ipairs(list) do for t=1,2 do bytes[t]=math.max(bytes[t],row['content'..t]) end end
  out('最大封包內容 %d / %d 位元組；修補 %s 重建 %s；工作執行緒 %s',bytes[1],bytes[2],summary.repairs,summary.rebases,summary.workers)
  local cores=type(summary.cores)=='table' and summary.cores or {}
  if type(cores.die)=='number' then
    out('晶粒 %d：計算執行緒在 %s，其餘在 %s；同一顆晶粒上別的程式用掉 %s',cores.die,cores.ticking,cores.others,
      type(cores.others_on_die)=='number' and ('%.2f%%'):format(100*cores.others_on_die) or '（量不到）')
  elseif summary.cores then out('沒有綁晶粒') end
  out('%-32s %8s %8s %8s %8s','ms','平均','p50','p99','最大')
  local function row(name) local s=spread(list,name);return s,('%-32s %8.3f %8.3f %8.3f %8.3f'):format(name=='elapsed_ns' and '整個 tick' or name,s.mean,s.p50,s.p99,s.max) end
  out('%s   超過 %d ms：%d/%d',select(2,row('elapsed_ns')),M.LIMIT_MS,over,#list)
  local phases,systems,at={},{},false
  for _,name in ipairs(names) do
    if at then local s,text=row(name);local group=name:sub(1,4)=='sys:' and systems or phases;group[#group+1]={s.mean,text} end
    if name=='main_cycles' then at=true end
  end
  for _,group in ipairs{phases,systems} do
    table.sort(group,function(x,y) return x[1]>y[1] end)
    for i,item in ipairs(group) do if i<=(tonumber(os.getenv("TOP")) or 14) and item[1]>=0.005 then out('%s',item[2]) end end
  end
  table.sort(list,function(x,y) return x.elapsed_ns>y.elapsed_ns end)
  for i=1,math.min(5,#list) do
    local parts={}
    for _,name in ipairs(names) do if name:sub(1,4)~='sys:' and name~='elapsed_ns' and name~='main_cycles' and list[i][name]>2e5 and not name:find('^content') and not name:find('^wire') then parts[#parts+1]={list[i][name],name} end end
    table.sort(parts,function(x,y) return x[1]>y[1] end)
    local text={};for j=1,math.min(6,#parts) do text[j]=('%s %.2f'):format(parts[j][2],parts[j][1]/1e6) end
    out('慢 #%d tick %d %.2f ms（主執行緒 %.1f M 週期）：%s',i,list[i].tick,list[i].elapsed_ns/1e6,list[i].main_cycles/1e6,table.concat(text,'，'))
  end
  print(table.concat(lines,'\n'))
  path.write(path.join(dir,'report.txt'),table.concat(lines,'\n')..'\n',true)
end

-- world：只比世界狀態（封包格式刻意改變時）。
function M.compare(a,c,world)
  local function load(dir,world) local list={};for line in io.lines(path.join(dir,'hashes.csv')) do line=line:gsub('\r','');list[#list+1]=world and line:match('^[^,]*,[^,]*') or line end return list end
  local x,y=load(a,world),load(c,world)
  assert(#x>0,'沒有可以比的 tick')
  for i=1,math.max(#x,#y) do
    if x[i]~=y[i] then print(('不同：第 %d 個 tick\n  %s\n  %s'):format(i,tostring(x[i]),tostring(y[i])));return false end
  end
    local other,first=0,nil
  if world then
    x,y=load(a),load(c)
    for i=1,#x do if x[i]~=y[i] then other=other+1;first=first or i end end
  end
  print(('相同：%d 個 tick 的世界狀態%s'):format(#x,world and ('；封包有 %d 個 tick 不同%s'):format(other,first and ('，第一個是 '..first) or '') or '與兩隊封包'));return true
end

function M.run(o)
  local dir=path.absolute(assert(o.out,'要給 --out'),b.root)
  assert(not path.exists(dir),'輸出目錄已經存在：'..dir)
  local bin=path.absolute(o.bin or 'omb/target/release',b.root)
  local scripts=path.absolute(o.scripts or 'scripts/target/release',b.root)
  local units=o.units or 2000
  local value=assert(loadfile(path.absolute(o.recipe or 'scripts/bench/moba_crowd_match.lua',b.root)))({units=units,scene=o.scene,bots=o.bots,extra=o.extra})
  local text=toml.update_sections(path.read(path.join(b.root,'omb/game.toml')),{
    {path={'server'},fields=require('export_moba_role_plan').server_fields(value)..table.concat({'STEP_FPS=60','SPEED_MULT=1',
      'STORY="FOG_2TEAM_DEMO"','SELECTIVE_LOCKSTEP_SHADOW=false','SELECTIVE_LOCKSTEP_DOGFOOD=false','MATCH_SEED='..(o.seed or 1228)},'\n')..'\n'},
    {path={'content'},fields='SCRIPTS_DIR='..json.encode(scripts)..'\nLUA_CONTENT=false\nLUA_HOT_RELOAD=false\n'}})
  path.mkdir_p(dir)
  path.write(path.join(dir,'game.toml'),text)
  path.write(path.join(dir,'run.json'),json.encode({units=units,scene=o.scene or 'battle',seed=o.seed or 1228,hash=o.hash==true,bots=o.bots,bin=bin}))
  -- 正式後端一場給 8 條工作執行緒（moba_host_budget）。
  local env={OMB_GAME_TOML=path.join(dir,'game.toml'),OMB_STORY='FOG_2TEAM_DEMO',OMB_SCRIPTS_DIR=scripts,OMB_LUA_CONTENT='0',OMB_LUA_HOT_RELOAD='0',
    OM_ECS_WORKER_THREADS=tostring(o.workers or 8),RUST_LOG=os.getenv('BENCH_LOG') or 'off'}
  for k,v in pairs(o.env or {}) do env[k]=v end
  local lock <close> = not o.hash and not o.no_lock and require('machine_lock').acquire(b.root,'performance',{label='moba tick bench',run=dir,wait_seconds=1200}) or nil
  local result=process.run(path.join(bin,'moba-tick-bench.exe'),{'--out',path.join(dir,'data'),'--ticks',tostring(o.ticks or 1500),
    '--hash',o.hash and 'on' or 'off','--pace',(o.hash or o.no_pace) and 'off' or 'on','--observer',o.no_observer and 'off' or 'on',o.frames and '--frames' or nil,o.frames and 'on' or nil},{cwd=path.join(b.root,'omb'),env=env,check=false})
  path.write(path.join(dir,'stderr.txt'),result.stderr or '')
  local data=path.join(dir,'data')
  for _,name in ipairs{'ticks.csv','summary.json','hashes.csv','casts.csv','slow.json','frames1.bin','frames2.bin','start1.bin','start2.bin'} do
    if path.is_file(path.join(data,name)) then assert(os.rename(path.join(data,name),path.join(dir,name))) end
  end
  if path.is_directory(data) then require('lfs').rmdir(data) end
  if not path.is_file(path.join(dir,'summary.json')) then error('量測程式沒有跑完：\n'..(result.stderr or ''):sub(-1500),0) end
  if o.hash then print(dir..(result.exit_code~=0 and '  中止：'..(result.stderr or ''):sub(1,300) or '')) else M.report(dir,units) end
  return result.exit_code
end

if ...=='moba_tick_bench' then return M end
local o,i={},1
local flags={['--hash']='hash',['--no-observer']='no_observer',['--no-lock']='no_lock',['--no-pace']='no_pace',['--frames']='frames'}
local numbers={['--units']='units',['--ticks']='ticks',['--seed']='seed',['--workers']='workers'}
local texts={['--out']='out',['--scene']='scene',['--recipe']='recipe',['--bin']='bin',['--scripts']='scripts',['--extra']='extra',['--bots']='bots'}
while i<=#arg do
  local key=arg[i]
  if key=='--compare' then os.exit(M.compare(assert(arg[i+1]),assert(arg[i+2]),arg[i+3]=='--world') and 0 or 1)
  elseif key=='--report' then M.report(assert(arg[i+1]));os.exit(0)
  elseif flags[key] then o[flags[key]]=true
  elseif numbers[key] then i=i+1;o[numbers[key]]=assert(math.tointeger(tonumber(arg[i])),key..' 要是整數')
  elseif texts[key] then i=i+1;o[texts[key]]=assert(arg[i],key..' 要給值')
  else error('不認得的參數：'..key,0) end
  i=i+1
end
os.exit(M.run(o))
