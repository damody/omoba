-- 官網生成器入口：建置並執行 om-site，參數原樣轉送，回傳它的 exit code。邏輯都在 omfre/crates/om-site。
--
--   tools\lua\lua.exe scripts\omfre_site.lua [--no-build] [--out DIR] [--config FILE] [--check]
--
-- 預設輸出 omfre/target/site，報告在旁邊的 site.report.json；打開 index.html 就能看。
-- --check 只檢查，不寫檔；exit 1 代表檢查不過，2 代表執行失敗。--no-build 用現成的執行檔。
-- 執行檔取自 CARGO_TARGET_DIR（預設 omfre/target）的 release。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,process,platform=b.lib('path'),b.lib('process'),b.lib('platform')

local function main(argv)
  local omfre=p.join(b.root,'omfre')
  local build,extra=true,{'--repo',b.root}
  for _,v in ipairs(argv) do
    if v=='--no-build' then build=false else extra[#extra+1]=v end
  end
  local target=os.getenv('CARGO_TARGET_DIR') or p.join(omfre,'target')
  -- cwd 省略時沿用目前目錄，--out／--config 的相對路徑才會照使用者所在的位置算。
  local function run(program,args,cwd)
    local r=process.run(program,args,{cwd=cwd,check=false})
    io.stdout:write(r.stdout or '');io.stderr:write(r.stderr or '')
    return r.exit_code
  end
  if build then
    local code=run('cargo',{'build','--release','-p','om-site','--target-dir',target},omfre)
    if code~=0 then return code end
  end
  local exe=p.join(target,'release',platform.is_windows and 'om-site.exe' or 'om-site')
  assert(p.is_file(exe),'找不到 om-site：'..exe..'（拿掉 --no-build 重跑）')
  return run(exe,extra)
end

local ok,code=xpcall(function() return main(arg) end,debug.traceback)
if not ok then io.stderr:write(tostring(code)..'\n');code=2 end
os.exit(code)
