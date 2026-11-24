-- HBFF：Om.Runtime.HeroBodyFacesFront（加上指定的其他測試）從 omfue 的 run snapshot 執行，接著用 hbff_idle_facing.lua
-- 比對 idle、idle_2、idle_3 的身體朝向（巡檢 2026-11-24：本多、真田的變體互切時原地轉 70～80°）。
-- 測試有一項不過、或朝向比對不過，就 exit 1。各組以前各自寫的 run_hbff.lua 都改用這支。
--
--   tools\lua\lua.exe scripts\run_hbff.lua --out DIR [--tests Om.Runtime.X+Om.Runtime.Y] [--ue-root DIR] [--facing-limit 10]
--
-- --out：報告（report/index.json）、engine.log、rows.csv（OM_BODY_FACING_OUT）、facing.txt 都放這裡。
-- --tests：額外的測試，用 + 連接；HeroBodyFacesFront 一定會跑。
local script=debug.getinfo(1,'S').source:sub(2);local dir=assert(script:match('^(.*)[/\\]'));package.path=dir..'/?.lua;'..package.path
local b=require('_bootstrap');local p,r,j=b.lib('path'),b.lib('process'),b.lib('json')

local out,extra,ue_root,limit=nil,nil,nil,'10'
local i=1
while arg[i] do
  local v=arg[i]
  if v=='--out' then out=assert(arg[i+1],'--out DIR');i=i+2
  elseif v=='--tests' then extra=assert(arg[i+1],'--tests A+B');i=i+2
  elseif v=='--ue-root' then ue_root=assert(arg[i+1],'--ue-root DIR');i=i+2
  elseif v=='--facing-limit' then limit=assert(arg[i+1],'--facing-limit DEG');i=i+2
  else error('unknown option '..v..' (usage: run_hbff.lua --out DIR [--tests A+B] [--ue-root DIR] [--facing-limit DEG])')end
end
assert(out,'usage: run_hbff.lua --out DIR [--tests A+B] [--ue-root DIR] [--facing-limit DEG]')
out=p.absolute(out,b.root);p.mkdir_p(out)

local tests='Om.Runtime.HeroBodyFacesFront'
if extra then
  for t in extra:gmatch('[^+]+')do if t~='Om.Runtime.HeroBodyFacesFront'then tests=tests..'+'..t end end
end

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
else
  print('HBFF: no rows.csv (OM_BODY_FACING_OUT) at '..rows);ok=false
end

print(ok and'HBFF PASS'or'HBFF NOT PASS')
io.stdout:flush()
if not ok then os.exit(1)end
