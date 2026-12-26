-- 官網生成器入口：建置並執行 om-site，參數原樣轉送，回傳它的 exit code。邏輯都在 crates/om-site（client 或 omfre 底下）。
--
--   tools\lua\lua.exe scripts\omfre_site.lua [--no-build] [--out DIR] [--config FILE] [--check] [--refresh-effects]
--
-- 預設輸出 omfre/target/site，報告在旁邊的 site.report.json；打開 index.html 就能看。
-- --check 只檢查，不寫檔；exit 1 代表檢查不過，2 代表執行失敗。--no-build 用現成的執行檔。
-- --refresh-effects 先用遊戲本體重量一次道具的常駐效果（第一次要建置約五分鐘），再照常生成；
-- 道具文件或腳本行為改過、檢查說「常駐效果的資料過期」時用。
-- 執行檔取自 CARGO_TARGET_DIR（預設 omfre/target）的 release。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,process,platform=b.lib('path'),b.lib('process'),b.lib('platform')

local function main(argv)
  local omfre=p.join(b.root,'omfre')
  -- 12-26 起 om-site 搬到子模組 client/；還沒搬的副本仍在 omfre/。
  local home=p.is_file(p.join(b.root,'client','crates','om-site','Cargo.toml')) and p.join(b.root,'client') or omfre
  local build,refresh,extra=true,false,{'--repo',b.root}
  for _,v in ipairs(argv) do
    if v=='--no-build' then build=false elseif v=='--refresh-effects' then refresh=true else extra[#extra+1]=v end
  end
  local target=os.getenv('CARGO_TARGET_DIR') or p.join(omfre,'target')
  -- cwd 省略時沿用目前目錄，--out／--config 的相對路徑才會照使用者所在的位置算。
  local function run(program,args,cwd)
    local r=process.run(program,args,{cwd=cwd,check=false})
    io.stdout:write(r.stdout or '');io.stderr:write(r.stderr or '')
    return r.exit_code
  end
  local function binary(folder,name) return p.join(folder,'release',platform.is_windows and name..'.exe' or name) end
  local function compile() return run('cargo',{'build','--release','-p','om-site','--target-dir',target},home) end
  if refresh and not build then io.stderr:write('--refresh-effects 不能和 --no-build 一起用\n');return 2 end
  if build then
    local code=compile()
    if code~=0 then return code end
  end
  local exe=binary(target,'om-site')
  if refresh then
    local oracle=p.join(target,'site-oracle')
    local code=run('cargo',{'build','--release','--target-dir',oracle},p.join(home,'crates','om-site','oracle'))
    if code~=0 then return code end
    local r=process.run(binary(oracle,'om-site-oracle'),{'dump'},{check=false})
    if r.exit_code~=0 then io.stderr:write(r.stderr or '');return r.exit_code end
    local measured=p.join(oracle,'effects.json')
    local f=assert(io.open(measured,'wb'));f:write(r.stdout);assert(f:close())
    code=run(exe,{'--repo',b.root,'--import-effects',measured})
    if code~=0 then return code end
    code=compile()
    if code~=0 then return code end
  end
  assert(p.is_file(exe),'找不到 om-site：'..exe..'（拿掉 --no-build 重跑）')
  return run(exe,extra)
end

local ok,code=xpcall(function() return main(arg) end,debug.traceback)
if not ok then io.stderr:write(tostring(code)..'\n');code=2 end
os.exit(code)
