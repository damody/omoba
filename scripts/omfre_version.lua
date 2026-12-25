-- 給玩家看的版本號：正式版「0.1.9」，每 4 小時的整合包「0.1.9-整合1」。
-- lua.exe 的命令列參數不是 UTF-8，中文傳進來會壞，所以命令列只給 --version 0.1.9 --integration 1，在這裡組起來。
local M={}
function M.name(version,integration)
  assert(type(version)=='string' and version:match('^%d+%.%d+%.%d+$'),'--version 要是 0.1.9 這種格式')
  if not integration then return version end
  assert(tostring(integration):match('^[1-9]%d*$'),'--integration 要是 1、2、3……')
  return version..'-整合'..integration
end
-- 資料夾與檔名用的英數寫法。
function M.slug(version,integration)
  M.name(version,integration)
  return integration and version..'-i'..integration or version
end
return M
