-- 登入器入口：建置後在這台電腦上試，參數原樣轉送，回傳它的 exit code。邏輯都在 client/crates/om-launcher。
--
--   tools\lua\lua.exe scripts\omfre_launcher.lua [--no-build] [--game 遊戲資料夾] [--maintenance] [--demo [--uncheck]]
--
-- 會開本機的公告伺服器與帳號伺服器（測試帳號寫在工作資料夾），再開登入器；關掉登入器就全部收掉。
-- 遊戲預設用 omfre/target/release-pkg 裡最新的發佈包（先跑過 omfre_release.lua）。各選項見 crates/om-launcher/src/bin/om-launcher-dev.rs。
-- 執行檔取自 CARGO_TARGET_DIR（預設 omfre/target）的 release。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,process,platform=b.lib('path'),b.lib('process'),b.lib('platform')

local function main(argv)
  -- 兩次 cargo 與啟動程式的 cwd 不同，相對設定統一從專案根目錄算。
  local target=os.getenv('CARGO_TARGET_DIR')
  if not target or target=='' then target=p.join('omfre','target') end
  -- path.join 會合併開頭的雙分隔符，網路共享路徑需保留。
  local function join(base,...)
    local result=p.join(base,...)
    if platform.is_windows and base:match('^[/\\][/\\]') then return '\\'..result end
    return result
  end
  if not p.is_absolute(target) then target=join(b.root,target) end
  local erps=join(target,'erps')
  local function binary(folder,name) return join(folder,'release',platform.is_windows and name..'.exe' or name) end
  local function run(program,args,cwd)
    local r=process.run(program,args,{cwd=cwd,check=false})
    io.stdout:write(r.stdout or '');io.stderr:write(r.stderr or '')
    return r.exit_code
  end
  local build,extra=true,{'--repo',b.root,'--erps',binary(erps,'erps-server')}
  for _,v in ipairs(argv) do if v=='--no-build' then build=false else extra[#extra+1]=v end end
  if build then
    local code=run('cargo',{'build','--release','-p','om-launcher','--target-dir',target},join(b.root,'client'))
    if code==0 then code=run('cargo',{'build','--release','-p','erps','--bin','erps-server','--features','accounts','--target-dir',erps},join(b.root,'erps')) end
    if code~=0 then return code end
  end
  return run(binary(target,'om-launcher-dev'),extra)
end

local ok,code=xpcall(function() return main(arg) end,debug.traceback)
if not ok then io.stderr:write(tostring(code)..'\n');code=2 end
os.exit(code)
