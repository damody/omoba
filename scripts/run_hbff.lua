-- HBFF：Om.Runtime.HeroBodyFacesFront（加上指定的其他測試）從 omfue 的 run snapshot 執行，接著用 hbff_idle_facing.lua
-- 比對 idle、idle_2、idle_3 的身體朝向（巡檢 2026-11-24：本多、真田的變體互切時原地轉 70～80°）。
-- 測試有一項不過、或朝向比對不過，就 exit 1。各組以前各自寫的 run_hbff.lua 都改用這支。
--
--   tools\lua\lua.exe scripts\run_hbff.lua --out DIR [--tests Om.Runtime.X+Om.Runtime.Y] [--label TEXT]
--                                          [--wait-live-lock SECONDS] [--ue-root DIR] [--facing-limit 10]
--
-- --out：報告（report/index.json）、engine.log、rows.csv（OM_BODY_FACING_OUT）、facing.txt 都放這裡。
-- --tests：額外的測試，用 + 連接；HeroBodyFacesFront 一定會跑。
-- --label：寫進鎖和 BUILD_PAUSE 的說明，請寫自己的 session 名和要做什麼。
--
-- 鎖（這支自己拿，ue_run_snapshot、ue_binary_preflight 都不拿鎖；照玉子、katana2h 私人 run_hbff 的做法）：
--   1. 拿 target/locks/live_match（machine_lock，別人持有時排隊，最多 --wait-live-lock 秒，預設 7200）。
--   2. 建 target/flowhmr/BUILD_PAUSE（已有就不動、也不刪）。
--   3. 跑完先刪自己建的 BUILD_PAUSE；live_match 由 <close> 放掉。持鎖期間不呼叫 os.exit，exit code 在鎖放掉之後才設。
local script=debug.getinfo(1,'S').source:sub(2);local dir=assert(script:match('^(.*)[/\\]'));package.path=dir..'/?.lua;'..package.path
local b=require('_bootstrap');local p,r,j=b.lib('path'),b.lib('process'),b.lib('json')

local usage='usage: run_hbff.lua --out DIR [--tests A+B] [--label TEXT] [--wait-live-lock SECONDS] [--ue-root DIR] [--facing-limit DEG]'
local out,extra,ue_root,limit,label,wait=nil,nil,nil,'10',nil,7200
local i=1
while arg[i] do
  local v=arg[i]
  if v=='--out' then out=assert(arg[i+1],'--out DIR');i=i+2
  elseif v=='--tests' then extra=assert(arg[i+1],'--tests A+B');i=i+2
  elseif v=='--ue-root' then ue_root=assert(arg[i+1],'--ue-root DIR');i=i+2
  elseif v=='--facing-limit' then limit=assert(arg[i+1],'--facing-limit DEG');i=i+2
  elseif v=='--label' then label=assert(arg[i+1],'--label TEXT');i=i+2
  elseif v=='--wait-live-lock' then wait=assert(math.tointeger(tonumber(arg[i+1])),'--wait-live-lock whole SECONDS');i=i+2
  else error('unknown option '..v..' ('..usage..')')end
end
assert(out,usage)
out=p.absolute(out,b.root);p.mkdir_p(out)
label=label or('run_hbff '..out)

local tests='Om.Runtime.HeroBodyFacesFront'
if extra then
  for t in extra:gmatch('[^+]+')do if t~='Om.Runtime.HeroBodyFacesFront'then tests=tests..'+'..t end end
end

local function run_tests()
  local engine=p.absolute(b.lib('platform').ue_root(ue_root),b.root)
  local project=p.join(b.root,'omfue/om.uproject');require('ue_binary_preflight').require_ready(engine,project)
  local snapshot=require('ue_run_snapshot').prepare(b.root,nil,{})
  local rows=p.join(out,'rows.csv')
  local args={snapshot.uproject,'-unattended','-nop4','-nosplash','-NullRHI','-NoSound','-NoLiveCoding',
    '-ExecCmds=Automation RunTests '..tests,'-TestExit=Automation Test Queue Empty',
    '-ReportExportPath='..p.join(out,'report'),'-abslog='..p.join(out,'engine.log')}
  local result=r.run(p.join(engine,'Engine/Binaries/Win64/UnrealEditor-Cmd.exe'),args,
    {cwd=snapshot.project_dir,check=false,env={OM_BODY_FACING_OUT=rows}})
  print('HBFF snapshot '..tostring(snapshot.project_dir))
  print('HBFF editor exit '..tostring(result.exit_code))

  local ok=true
  local index=p.join(out,'report','index.json')
  if p.is_file(index)then
    -- The automation report starts with a UTF-8 BOM, which json.read does not take.
    local fh=assert(io.open(index,'rb'));local text=fh:read('a');fh:close()
    local rep=j.decode((text:gsub('^\239\187\191','')))
    for _,t in ipairs(rep.tests or{})do
      print(('HBFF test %s %s'):format(tostring(t.fullTestPath),tostring(t.state)))
      if t.state~='Success'then ok=false end
    end
    if(rep.failed or 0)>0 or(rep.notRun or 0)>0 then ok=false end
  else
    print('HBFF: no report at '..index);ok=false
  end

  if p.is_file(rows)then
    local facing=r.run(p.join(b.root,'tools/lua/lua.exe'),{p.join(b.root,'scripts/hbff_idle_facing.lua'),rows,'--limit',limit},
      {cwd=b.root,check=false})
    local text=(facing.stdout or'')..(facing.stderr or'')
    local f=io.open(p.join(out,'facing.txt'),'w');f:write(text);f:close()
    io.write(text)
    if facing.exit_code~=0 then ok=false end
    -- The playback windows (scripts/hbff_slot_windows.py, B 2026-11-24): past the clip's end, or the wrists nearly still.
    -- Listed in slot_windows.txt for a look; it never fails the run.
    local win=r.run(p.join(b.root,'target/flowhmr/venv/Scripts/python.exe'),{'-I',p.join(b.root,'scripts/hbff_slot_windows.py'),rows},
      {cwd=b.root,check=false})
    local wtext=(win.stdout or'')..(win.stderr or'')
    local wf=io.open(p.join(out,'slot_windows.txt'),'w');wf:write(wtext);wf:close()
    io.write(wtext)
    -- A two-handed weapon's jump into each slot's start, from the idle and from the previous attack
    -- (scripts/flowhmr_weapon_start_scan.py, 巡檢 2026-11-24): the hips above do not see it. Listed only, never fails the run.
    local jump=r.run(p.join(b.root,'target/flowhmr/venv/Scripts/python.exe'),
      {'-I',p.join(b.root,'scripts/flowhmr_weapon_start_scan.py'),'--out',p.join(out,'weapon_start.txt')},{cwd=b.root,check=false})
    io.write((jump.stdout or'')..(jump.stderr or''))
  else
    print('HBFF: no rows.csv (OM_BODY_FACING_OUT) at '..rows);ok=false
  end
  return ok
end

local function main()
  local live <close> = require('machine_lock').acquire(b.root,'live_match',{run=out,label=label,wait_seconds=wait,grace_seconds=1800})
  local pause=p.join(b.root,'target/flowhmr/BUILD_PAUSE')
  local made=false
  if not p.is_file(pause)then
    local f=assert(io.open(pause,'w'));f:write(label..'，開始 '..os.date('%Y-%m-%d %H:%M:%S')..'\n');f:close();made=true
  end
  local done,result=pcall(run_tests)
  if made then os.remove(pause)end
  if not done then print('HBFF FAILED '..tostring(result));return false end
  return result
end

local ok=main()
print(ok and'HBFF PASS'or'HBFF NOT PASS')
io.stdout:flush()
if not ok then os.exit(1)end
