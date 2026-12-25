-- 啟動測試每輪會把整套腳本 DLL 複製到自己的資料夾（三支測試曾累積近 40 GB）。
-- 測試結束時（通過或失敗都算）刪掉這些副本；紀錄、計畫與結果檔留著。
-- 用法：local _cleanup <close> = require('test_run_cleanup').guard(這一輪的資料夾)
local lfs=require('lfs')
local M={}

-- 只刪 root 底下 artifacts/scripts 裡的 .dll，不跟著捷徑走到別處。回傳刪掉幾個。
function M.remove(root)
  local count=0
  local function walk(folder)
    local names={}
    for name in lfs.dir(folder) do if name~='.' and name~='..' then names[#names+1]=name end end
    local copies=folder:gsub('\\','/'):match('/artifacts/scripts$')
    for _,name in ipairs(names) do
      local file=folder..'/'..name
      local mode=lfs.symlinkattributes(file,'mode')
      if mode=='directory' then walk(file)
      elseif copies and mode=='file' and name:lower():match('%.dll$') and os.remove(file) then count=count+1 end
    end
  end
  walk(root)
  return count
end

function M.guard(root)
  return setmetatable({},{__close=function()
    local ok,count=pcall(M.remove,root)
    print(ok and ('清掉這一輪的腳本 DLL 副本 %d 個'):format(count) or '腳本 DLL 副本沒有清完：'..tostring(count))
  end})
end

return M
