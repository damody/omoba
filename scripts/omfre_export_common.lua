-- omfre 匯出工具的共用層：在 run snapshot 裡跑 UE commandlet（不鎖住 live 的 DLL），並遵守機器鎖。
-- 由 scripts/omfre_export.lua 與 scripts/omfre_export_*.lua 使用，不直接執行。
--
-- 鎖：每次啟動編輯器前取得 target/locks/live_match（排隊，先到先得），結束就放掉。長批次要切成小批，
-- 每批各拿一次鎖，讓實機局與錄影能插進來。target/flowhmr/BUILD_PAUSE 存在時先等它消失。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,r,time=b.lib('path'),b.lib('process'),b.lib('time')
local M={root=(b.root:gsub('\\','/')),bootstrap=b}

M.OUT='omfre/target/export'
-- 引擎在 commandlet 裡預設用「邏輯核心數減 3」個著色器編譯程序（這台 128 核會開到 125 個）。保留的個數照核心數算，只留 count 個。
function M.shader_workers(count)
  local cores=assert(tonumber(os.getenv('NUMBER_OF_PROCESSORS')),'沒有 NUMBER_OF_PROCESSORS')
  return '-ini:Engine:[DevOptions.Shaders]:NumUnusedShaderCompilingThreads='..math.max(cores-count,0)
end

M.FLAGS={M.shader_workers(16),'-unattended','-nop4','-nosplash','-nopause','-NoSound','-NoLiveCoding','-stdout'}

local function wait_for_pause(limit)
  local file=p.join(b.root,'target/flowhmr/BUILD_PAUSE')
  local waited=0
  while p.is_file(file) do
    assert(waited<limit,'BUILD_PAUSE 仍存在，超過等待上限')
    if waited==0 then print('[omfre-export] 等待 BUILD_PAUSE 解除') end
    time.sleep_ms(5000);waited=waited+5
  end
end

-- 跑一次 commandlet。options: project（{uproject,project_dir}，不用 omfue 執行副本時）、label、args、log、wait（等鎖秒數）、timeout（執行上限秒數，預設 600）、rhi（true 才開 GPU）、env、binaries（影子專案目錄）。
-- 回傳 exit code；呼叫端自行檢查輸出檔。
function M.commandlet(options)
  local wait=options.wait or 7200
  wait_for_pause(wait)
  local lock <close> = require('machine_lock').acquire(b.root,'live_match',
    {run=p.join(b.root,M.OUT),label='omfre W1 '..options.label,wait_seconds=wait,grace_seconds=options.grace or 1800})
  local snapshot=options.project or require('ue_run_snapshot').prepare(b.root,nil,{binaries=options.binaries})
  local args={snapshot.uproject}
  for _,v in ipairs(options.args) do args[#args+1]=v end
  for _,v in ipairs(M.FLAGS) do args[#args+1]=v end
  -- 離屏擷取不會通知貼圖串流，貼圖會停在低解析度；照片一律用完整貼圖。
  if options.rhi then args[#args+1]='-AllowCommandletRendering';args[#args+1]='-d3d12';args[#args+1]='-NoTextureStreaming'
  else args[#args+1]='-nullrhi' end
  args[#args+1]='-abslog='..options.log
  p.mkdir_p(p.parent(options.log))
  local started=time.monotonic_ms()
  for _,suffix in ipairs{'.stdout','.stderr'} do os.remove(options.log..suffix) end
  local _,editor=r.spawn_owned(p.join(b.lib('platform').ue_root(),'Engine/Binaries/Win64/UnrealEditor-Cmd.exe'),args,
    {cwd=snapshot.project_dir,env=options.env,stdout=options.log..'.stdout',stderr=options.log..'.stderr'})
  -- 掛進鎖：這支 Lua 被中斷時，鎖的存活判定跟著編輯器走。超過 timeout 就停掉編輯器，不讓卡住的批次佔著機器。
  lock:attach(editor,'unreal-export')
  local limit=(options.timeout or 600)*1000
  local exited=r.wait_owned(editor,limit)
  if not exited then r.stop_owned(editor);r.wait_owned(editor,30000) end
  local code=exited and M.exit_code(options.log) or -1
  print(('[omfre-export] %s %s，%.0f 秒，log %s'):format(options.label,exited and 'exit '..code or '逾時已停止',
    (time.monotonic_ms()-started)/1000,options.log))
  return code
end

-- commandlet 的結果由引擎寫在 log 結尾；沒有這一行（崩潰）回傳 3。
function M.exit_code(log)
  local f=io.open(log,'rb');if not f then return 3 end
  local text=f:read('a');f:close()
  local code=text:match('Commandlet[^\n]-finished execution %(result (%-?%d+)%)')
  return code and tonumber(code) or 3
end
function M.path(relative) return (p.absolute(p.join(M.root,relative)):gsub('\\','/')) end

function M.read(file) local f=assert(io.open(file,'rb'));local text=f:read('a');f:close();return text end

-- 內容相同就不重寫，保留時間戳。
function M.write(file,text)
  local f=io.open(file,'rb')
  if f then local old=f:read('a');f:close();if old==text then return false end end
  p.mkdir_p(p.parent(file))
  f=assert(io.open(file,'wb'));f:write(text);f:close()
  return true
end

return M
