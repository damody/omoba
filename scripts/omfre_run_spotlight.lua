-- 英雄展示影片的 omfre 版：流程、舞台、編碼與報告都是 record_hero_spotlight.lua 的，只把前端換成 om-client（離屏，不開視窗）。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')
local split=require('run_moba_split_local')
local client=require('omfre_run_client')

if arg[1]=='--help' then
  print('用法：tools/lua/lua.exe scripts/omfre_run_spotlight.lua --hero 英雄 [record_hero_spotlight.lua 的參數]')
  print('  輸出預設 omfre/target/spotlight/<英雄>/，不會蓋到 omfue 的影片。')
  print('  執行檔用 --client-exe（一次一位英雄）或環境變數 OMFRE_CLIENT_EXE、OMFRE_TARGET_DIR；沒指定時從 omfre 已提交的版本建置。')
  return
end

local args,exe,default_exe,target,extra=client.take_client_exe(arg)
local heroes,output,given=0,false,false
for _,value in ipairs(args) do
  heroes=heroes+((value=='--all' and 2) or (value=='--hero' and 1) or 0)
  output=output or value=='--output'
end
for _,value in ipairs(arg) do given=given or value=='--client-exe' end
assert(heroes<2 or not given,'多位英雄時每位各跑一個子程序，執行檔請改用環境變數 OMFRE_CLIENT_EXE')
if not output then table.insert(args,'--output');table.insert(args,path.join(b.root,'omfre','target','spotlight')) end

client.use_in_split(split,exe,default_exe,target,extra)
local options=split.options
function split.options(...)
  local result=options(...)
  result.packaged_game=exe -- 讓 split 不去建置 UE 前端
  return result
end

-- 以這支腳本的名字載入，多位英雄時它啟動的子程序才會回到這裡，而不是 omfue 版。
local recorder=path.join(b.root,'scripts','record_hero_spotlight.lua')
args[0]=recorder
arg=args
assert(load(path.read(recorder),'@'..source))()
