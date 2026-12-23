-- 同機分離啟動的 omfre 版：一個專用後端，加上每位玩家各一個獨立啟動的 om-client。
-- 流程、鎖、時間上限、斷線模擬都是 run_moba_split_local.lua 的；這裡只換掉前端的建置與玩家的啟動腳本。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')
local split=require('run_moba_split_local')
local client=require('omfre_run_client')

if arg[1]=='--help' then
  print('用法：tools/lua/lua.exe scripts/omfre_run_split.lua [--client-exe 檔案] [--offscreen] [run_moba_split_local.lua 的參數]')
  print('  --client-exe 預設 omfre/target/release/om-client.exe；也可用環境變數 OMFRE_CLIENT_EXE、OMFRE_TARGET_DIR。沒指定時從 omfre 已提交的版本建置。')
  print('  --packaged-game 資料夾：用 omfre_package.lua 打出的發佈包當前端。')
  print('  --offscreen 不開視窗；--client-arg -om-… 原樣傳給 om-client，可重複。')
  return
end

local args,exe,default_exe,target,extra=client.take_client_exe(arg)
local options=split.options(args)
options.packaged_game=exe -- 讓 split 不去建置 UE 前端

client.use_in_split(split,exe,default_exe,target,extra)

process.supervise_workflow(source,arg)
if options.build_only then
  local record=split.build_once(options)
  print(('已建置 commit %s，紀錄在 %s'):format(tostring(record.commit),split.build_record_path(record.snapshot)))
  return
end
if (options.no_build or options.prebuilt) and not client.is_packaged(exe) then
  -- 排隊拿實機鎖之前先查，過期的執行檔不要等到輪到自己才失敗。
  assert(path.is_file(exe),'找不到 om-client 執行檔：'..exe)
  require('run_artifacts').verify_current_build('om-client',exe)
end
print('執行結果在 '..split.run(options))
