-- 「開啟 → 選角 → 打完 → 結算」固定驗收的 omfre 版：檢查與報告都是 verify_ue_demo_finish.lua 的，只把前端換成 om-client（離屏）。
-- 參數相同；執行檔用環境變數 OMFRE_CLIENT_EXE、OMFRE_TARGET_DIR 指定。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')
local M={}

-- run_ue.lua 沒帶陣容參數時會自己補互動選角；omfre_run.lua 要明講。
function M.redirect(args)
  local out=table.move(args,1,#args,1,{})
  if (out[1] or ''):match('run_ue%.lua$') then
    out[1]=path.join(b.root,'scripts','omfre_run.lua')
    table.insert(out,2,'--interactive-selection')
    table.insert(out,3,'--offscreen')
  end
  return out
end

if arg and arg[0] and arg[0]:match('omfre_accept_demo%.lua$') then
  local run=process.run
  function process.run(exe,args,...) return run(exe,M.redirect(args or {}),...) end
  -- omfre 的局登記在場次清單，不拿 live_match 鎖；開局與結束時間要從場次的紀錄讀。
  local join=path.join
  function path.join(...)
    local parts=table.pack(...)
    if parts[parts.n]=='live_match.history.jsonl' then parts[parts.n]='matches.history.jsonl' end
    return join(table.unpack(parts,1,parts.n))
  end
  local original=path.join(b.root,'scripts','verify_ue_demo_finish.lua')
  arg[0]=original
  assert(load(path.read(original),'@'..original))()
end
return M
