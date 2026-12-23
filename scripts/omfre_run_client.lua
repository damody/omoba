-- omfre 版啟動的共用部分：把 moba_role_launch 準備好的 UE 啟動參數換成 om-client 的。
-- 後端、client runtime、base_content 副本、內容雜湊檢查、機器鎖都沿用 moba_role_launch，兩個前端走同一套。
--
-- 傳給 om-client 的參數：`-om-*` 與 omfue 同名同義（隊伍、位址、autopilot、spotlight、截圖…），另外有
--   -om-window=寬x高  -om-fps-cap=N（0 為不限）  -om-log=檔案  -om-user-dir=目錄  -om-offscreen  -om-worker-hint=N
-- log 一律同時寫到標準輸出；檔名沿用 unreal-p<編號>.stdout.log，現有驗收腳本不用改就讀得到。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local M={}

-- 套件是 om-game，產出的執行檔叫 om-client。
M.CARGO={'build','--release','--manifest-path',path.join(b.root,'omfre','Cargo.toml'),'-p','om-game'}

-- 從參數表取走 `--client-exe 檔案`，回傳其餘參數與絕對路徑。
-- 沒給時用 OMFRE_CLIENT_EXE，再來是 omfre 的 release 建置（OMFRE_TARGET_DIR 可換建置目錄）。
function M.take_client_exe(args,getenv)
  getenv=getenv or os.getenv
  local rest,exe={},nil
  local i=1
  while i<=#args do
    if args[i]=='--client-exe' then i=i+1;exe=assert(args[i],'--client-exe 要給檔案路徑')
    else rest[#rest+1]=args[i] end
    i=i+1
  end
  local given=exe or getenv('OMFRE_CLIENT_EXE')
  if given=='' then given=nil end
  local target=getenv('OMFRE_TARGET_DIR')
  target=target and target~='' and path.absolute(target,b.root) or path.join(b.root,'omfre','target')
  return rest,given and path.absolute(given,b.root) or path.join(target,'release','om-client.exe'),given==nil,target
end

-- UE 專用、om-client 用不到的參數。
local DROP={'^/Game/','%.uproject$','^%-game$','^%-om%-networked$','^%-om%-presentation%-only$','^%-om%-native%-content$','^%-om%-own%-desktop$',
  '^%-d3d1[12]$','^%-noraytracing$','^%-windowed$','^%-nosplash$','^%-nop4$','^%-NoLiveCoding$','^%-AllowMultipleInstances$',
  '^%-sessionname=','^%-stdout$','^%-FullStdOutLogOutput$','^%-unattended$','^%-ForceRes$'}

function M.arguments(ue)
  local out,size={},{}
  for _,value in ipairs(ue) do
    local dropped=false
    for _,pattern in ipairs(DROP) do dropped=dropped or value:match(pattern)~=nil end
    local axis,pixels=value:match('^%-Res([XY])=(%d+)$')
    local log,user,cap,cores=value:match('^%-abslog=(.+)$'),value:match('^%-UserDir=(.+)$'),
      value:match('^%-ExecCmds=t%.MaxFPS (%d+)'),value:match('^%-corelimit=(%d+)$')
    if dropped then -- 不傳
    elseif value:match('^%-om%-') then out[#out+1]=value
    elseif axis then size[axis]=pixels
    elseif log then out[#out+1]='-om-log='..log
    elseif user then out[#out+1]='-om-user-dir='..user
    elseif cap then out[#out+1]='-om-fps-cap='..cap
    elseif cores then out[#out+1]='-om-worker-hint='..cores
    elseif value=='-RenderOffScreen' then out[#out+1]='-om-offscreen'
    else error('omfre_run_client 不認得 moba_role_launch 新加的 UE 參數，請決定要不要傳給 om-client：'..value,0) end
  end
  if size.X and size.Y then table.insert(out,1,('-om-window=%sx%s'):format(size.X,size.Y)) end
  return out
end

-- 把準備好的計畫改成啟動 om-client，並重寫 launch-plan.json。
-- 執行檔先複製再跑（E125），原始碼比它新或內容雜湊與後端不同就拒絕（E190、E125）。
function M.apply(plan,exe,deps)
  local artifacts=deps and deps.artifacts or require('run_artifacts')
  local name=assert(exe:match('([^/\\]+)$'))
  local staged=artifacts.stage_binaries(b.root,{{name=name,source=exe}}).files[name]
  assert(artifacts.content_hash(staged),'om-client 沒有內容雜湊標記，無法確認和後端是同一份內容：'..exe)
  artifacts.verify_content({{role='om-client',file=staged}},plan.content_hash)
  plan.packaged_game=staged
  plan.renderer='omfre'
  for _,client in ipairs(plan.clients) do
    local spec=client.unreal
    spec.args=M.arguments(spec.args)
    spec.exe,spec.cwd=staged,b.root
    spec.env.UE_SKIP_UBT_SDK_SETUP=nil
  end
  path.write(path.join(plan.output,'launch-plan.json'),json.encode(plan),true)
  return plan
end

return M
