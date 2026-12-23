-- M6 批次驗收的 omfre 版：無頭對局、統計與報告都是 verify_m6_batch.lua 的，只把 `--ue` 那一場實機局的前端換成 om-client（離屏）。
-- 參數相同；執行檔用環境變數 OMFRE_CLIENT_EXE、OMFRE_TARGET_DIR 指定。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')
local M={}

-- 換掉啟動 UE 的那一個子程序，其他子程序原樣執行。
function M.redirect(args)
  local out=table.move(args,1,#args,1,{})
  if (out[1] or ''):match('run_moba_role_ue%.lua$') then
    out[1]=path.join(b.root,'scripts','omfre_run.lua')
    out[#out+1]='--offscreen'
  end
  return out
end

if arg and arg[0] and arg[0]:match('omfre_accept_m6%.lua$') then
  local run=process.run
  function process.run(exe,args,...) return run(exe,M.redirect(args or {}),...) end
  local original=path.join(b.root,'scripts','verify_m6_batch.lua')
  arg[0]=original
  assert(load(path.read(original),'@'..original))()
end
return M
