-- 把程式複製到執行用的資料夾。剛關掉的程式，檔案可能還被系統占住一下：
-- 內容相同就不重寫，不同就等它放開再寫。
local b=require('_bootstrap')
local path,time=b.lib('path'),b.lib('time')
local M={WAIT_MS=10000,POLL_MS=200}

function M.refresh(from,to,wait_ms)
  local want=path.read(from,true)
  local limit=time.monotonic_ms()+(wait_ms or M.WAIT_MS)
  while true do
    local same,have=pcall(path.read,to,true)
    if same and have==want then return to end
    local ok,why=pcall(path.write,to,want,true,true)
    if ok then return to end
    if time.monotonic_ms()>=limit then
      error(('換不掉 %s，它可能還在執行：%s'):format(to,tostring(why)),0)
    end
    time.sleep_ms(M.POLL_MS)
  end
end

return M
