-- 「只啟動選角畫面、不開對局」檢查的 omfre 版：檢查與報告都是 ue_selection_startup_validation.lua 的，只把前端換成 om-client（離屏）。
-- 參數相同；執行檔用環境變數 OMFRE_CLIENT_EXE、OMFRE_TARGET_DIR 指定。不需要實機鎖。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')
local launch,client=require('moba_role_launch'),require('omfre_run_client')
local exe=select(2,client.take_client_exe({}))
assert(path.is_file(exe),'找不到 om-client 執行檔：'..exe)

-- 監管程序會重新執行腳本，要指回這一支，不然會跑成 UE 版。
local supervise=process.supervise_workflow
function process.supervise_workflow(_,args) return supervise(source,args) end
function launch.editor() return exe,'' end
package.loaded['moba_frontend_preflight']={verify=function() end} -- 只檢查 UE 的外掛
local select_hero=launch.interactive_select
function launch.interactive_select(options,editor,proc,time)
  client.interactive_select({interactive_select=select_hero},options,editor,{'-om-offscreen'},proc,time)
end

local original=path.join(b.root,'scripts','ue_selection_startup_validation.lua')
arg[0]=original
assert(load(path.read(original),'@'..original))(table.unpack(arg))
