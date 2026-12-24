-- 改完地圖不必重建就重開一場（只供開發）。
--
--   tools\lua\lua.exe scripts\map_reload.lua [--out 檔案] [--lua-root 目錄] [--no-build]
--       [-- <啟動腳本與參數>]
--
--   1. 匯出工具讀 scripts/lua_data 的地圖，做和建置相同的檢查，寫成一個 JSON 檔
--   2. 有給 -- 之後的命令就用這份地圖執行它；沒有就只印出檔案位置
--
-- 例：tools\lua\lua.exe scripts\map_reload.lua -- scripts\omfre_run.lua --no-build --recipe scripts\lua_data\moba_two_player_quick.lua
--
-- 靠環境變數 OMB_DEV_MAP：後端、用戶端執行期與前端啟動時讀同一個檔，取代編進去的地圖
-- （omoba-core/src/runtime/dev_map.rs）。沒設就完全照舊。地圖不同的兩邊會拒絕連線。
--
-- 能改：scripts/lua_data/templates/moba_maps.lua 與 nobu_map.lua 的內容，也就是路線、塔、兵營、野怪營、
-- 地形、樹、高地、商店、出生點、兵線與建築數值。其他資料（英雄、道具、野怪單位）改了照舊要重建，啟動檢查會擋。
-- 畫面上的地形模型與貼圖在資產套件裡，不會跟著變。交付前照舊用重建過的正式版本驗收。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,time=b.lib('path'),b.lib('process'),b.lib('time')
local M={ENV='OMB_DEV_MAP'}

function M.options(args)
  local options={build=true}
  local i=1
  while i<=#args do
    local key=args[i]
    if key=='--' then
      options.command=table.move(args,i+1,#args,1,{})
      assert(#options.command>0,'-- 之後要有命令')
      break
    elseif key=='--no-build' then options.build=false
    elseif key=='--help' or key=='-h' then options.help=true
    elseif key=='--out' or key=='--lua-root' then i=i+1;options[key:sub(3):gsub('%-','_')]=assert(args[i],key..' 要給值')
    else error('不認得的參數：'..key,0) end
    i=i+1
  end
  return options
end

local MANIFEST=path.join(b.root,'omoba-template-ids','Cargo.toml')

-- 匯出工具；只在它自己的程式碼變了才重建。改 Lua 內容不必重建：它執行時才讀。
function M.exporter(options,deps)
  local target=os.getenv('CARGO_TARGET_DIR') or path.join(b.root,'target','map-reload')
  local exe=path.join(target,'release','examples','export_moba_maps.exe')
  local fresh=path.is_file(exe)
  for _,row in ipairs(fresh and (deps.stale or require('run_artifacts').stale_sources)(exe) or {}) do
    fresh=fresh and row.file:gsub('\\','/'):find('/scripts/lua_data/',1,true)~=nil
  end
  if fresh then return exe end
  assert(options.build,'匯出工具沒建或過期，請拿掉 --no-build')
  local result=deps.run('cargo',{'build','--release','--manifest-path',MANIFEST,'--features','runtime-lua-content','--example','export_moba_maps'},
    {cwd=b.root,check=false,env={CARGO_TARGET_DIR=target}})
  assert(result.exit_code==0,'匯出工具編不過：\n'..(result.stderr or ''))
  return exe
end

function M.run(options,deps)
  deps=deps or {}
  deps.run=deps.run or function(exe,args,opts) return process.run(exe,args,opts) end
  deps.launch=deps.launch or process.run_owned_to_files
  local log=deps.log or print
  local out=path.absolute(options.out or path.join('target','map-reload',('map-%d-%04d.json'):format(os.time(),math.random(0,9999))),b.root)
  path.mkdir_p(assert(out:match('^(.*)[/\\]')))
  local exe=M.exporter(options,deps)
  local began=time.monotonic_ms()
  local result=deps.run(exe,{path.absolute(options.lua_root or path.join('scripts','lua_data'),b.root),out},{cwd=b.root,check=false})
  assert(result.exit_code==0,'地圖不能用：'..(result.stderr or ''))
  local hash=(result.stdout or ''):match('%x+')
  log(('[map-reload] 地圖已匯出（%.1f 秒，雜湊 %s）：%s'):format((time.monotonic_ms()-began)/1000,hash or '?',out))
  if not options.command then return 0,out end
  -- 一局可能很久：輸出直接寫檔，隨時看得到。
  log(('[map-reload] 啟動 %s；輸出在 %s.log 與 %s.err.log'):format(options.command[1],out,out))
  local ran=deps.launch(b.lib('platform').lua_executable,options.command,{cwd=b.root,env={[M.ENV]=out},
    stdout=out..'.log',stderr=out..'.err.log',ready_file=out..'.ready.json'})
  log(('[map-reload] 結束碼 %d'):format(ran.exit_code))
  return ran.exit_code,out
end

if not pcall(debug.getlocal,4,1) then
  local ok,code=pcall(function()
    local options=M.options(arg)
    if options.help then
      print('用法：tools\\lua\\lua.exe scripts\\map_reload.lua [--out 檔案] [--lua-root 目錄] [--no-build] [-- <啟動腳本與參數>]')
      return 0
    end
    -- 啟動的程序跟著這支腳本一起收尾；這也是 run_owned_to_files 的前提。
    if options.command then process.supervise_workflow(source,arg) end
    return (M.run(options))
  end)
  if not ok then io.stderr:write(tostring(code)..'\n');code=1 end
  os.exit(code)
end
return M
