-- 錄一場 omfre 實機局的執行追蹤：後端、client runtime、前端各寫一個追蹤檔，放在這一場的輸出資料夾。
-- 平常從 omfre_run.lua --trace perfetto|insights 進來。說明：omfre/docs/trace.md。
--
-- 開了追蹤的執行檔編在自己的建置目錄 target/trace/，平常的執行檔不受影響，也不用重編。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')
local M={}

-- 後端名稱對應的 cargo 開關與檔案怎麼開。
-- rinsights-sdk 宣告最低 Rust 1.100.1，專案是 1.95：只有它的建置指令帶忽略版本檢查的旗標。
M.BACKENDS={
  perfetto={feature='trace-perfetto',suffix='.pftrace',open='在 https://ui.perfetto.dev 按 Open trace file（檔案只在瀏覽器裡解析，不會上傳）'},
  insights={feature='trace-insights',suffix='.utrace',cargo={'--ignore-rust-version'},open='用 Unreal Insights 5.6 以上開：UE 安裝資料夾的 Engine/Binaries/Win64/UnrealInsights.exe -OpenTraceFile="檔案"'},
}
M.TARGET=path.join(b.root,'target','trace')
-- 兩種後端分開放：共用的話，換一種就要全部重新連結，也會拿到另一種的執行檔。
function M.targets(backend) return path.join(M.TARGET,backend,'rust'),path.join(M.TARGET,backend,'omfre') end

-- 從參數表取走 `--trace 後端`，回傳後端名稱（沒有就是 nil）與其餘參數。
function M.take(args)
  local rest,backend={},nil
  local i=1
  while i<=#args do
    if args[i]=='--trace' then
      i=i+1
      backend=args[i]
      assert(M.BACKENDS[backend or ''],'--trace 只能是 perfetto 或 insights')
    else rest[#rest+1]=args[i] end
    i=i+1
  end
  return backend,rest
end

-- 建置指令：和 omfre_run.lua 相同，三個執行檔多一個追蹤開關。
function M.commands(backend,jobs)
  local feature=M.BACKENDS[backend].feature
  local rust_target,omfre_target=M.targets(backend)
  local rust,omfre={CARGO_TARGET_DIR=rust_target},{CARGO_TARGET_DIR=omfre_target}
  local list={}
  for _,command in ipairs(require('moba_server_build').commands({profile='release'})) do
    -- 最後一步是把 DLL 放到共用位置；每一場自己會複製，不需要。
    if command.exe=='cargo' then
      local args={table.unpack(command.args)}
      if args[#args-1]=='omobab' or args[#args]=='omobab' then args[#args+1]='--features';args[#args+1]=feature end
      list[#list+1]={args=args,env=rust}
    end
  end
  list[#list+1]={args={'build','--release','--manifest-path',path.join(b.root,'omoba-client-runtime','Cargo.toml'),
    '--features','compiled-content-only,'..feature},env=rust}
  list[#list+1]={args={'build','--release','--manifest-path',path.join(b.root,'omfre','Cargo.toml'),'-p','om-game','--features',feature},env=omfre}
  for _,command in ipairs(list) do
    table.insert(command.args,2,'--jobs');table.insert(command.args,3,tostring(jobs or 12))
    if table.concat(command.args,' '):find(feature,1,true) then
      for _,flag in ipairs(M.BACKENDS[backend].cargo or {}) do command.args[#command.args+1]=flag end
    end
  end
  return list
end

-- 給 omfre_run.lua 的環境變數：用哪一份執行檔、追蹤檔放哪裡。
function M.environment(backend,folder,sources_as_of)
  local rust,omfre=M.targets(backend)
  return {OM_RUST_RUN_BINARIES=rust,OMFRE_TARGET_DIR=omfre,OM_TRACE_DIR=folder,OMOBA_SOURCES_AS_OF=sources_as_of and tostring(sources_as_of) or nil}
end

local function has(args,name) for i,value in ipairs(args) do if value==name then return i end end end

function M.run(backend,args)
  for _,name in ipairs({'--client-exe','--packaged-game'}) do
    assert(not has(args,name),name..' 不能和 --trace 一起用：現成的執行檔沒有編進追蹤')
  end
  local at=has(args,'--output')
  local output
  if at then output=path.absolute(assert(args[at+1],'--output 要給資料夾'),b.root)
  else
    local parent=path.mkdir_p(path.join(b.root,'target','omfre-runs'))
    for suffix=1,1000 do
      local reserved=path.join(parent,os.time()..'-trace-'..suffix)
      if require('lfs').mkdir(reserved) then output=path.join(reserved,'session') break end
    end
    args[#args+1]='--output';args[#args+1]=assert(output,'無法建立執行目錄')
  end
  local folder=output..'-trace'
  local as_of
  if not has(args,'--no-build') then
    print('編開了追蹤的執行檔到 '..M.TARGET..'（第一次要幾分鐘，之後只編有改的）')
    local held <close> = require('build_lock').acquire(b.root,'omfre_trace build phase')
    as_of=os.time()
    for _,command in ipairs(M.commands(backend)) do
      local result=process.run('cargo',command.args,{cwd=b.root,env=command.env,check=false})
      assert(result.exit_code==0,'建置失敗：cargo '..table.concat(command.args,' ')..'\n'..(result.stderr or ''):sub(-4000))
    end
    args[#args+1]='--no-build'
  end
  print('開打；追蹤檔寫到 '..folder)
  local list={path.join(b.root,'scripts','omfre_run.lua'),table.unpack(args)}
  local result=process.run(b.lib('platform').lua_executable,list,{cwd=b.root,env=M.environment(backend,folder,as_of),check=false})
  io.write(result.stdout or '');io.stderr:write(result.stderr or '')
  local count=0
  if path.is_directory(folder) then
    for name in require('lfs').dir(folder) do
      local size=require('lfs').attributes(path.join(folder,name),'size')
      if name:sub(-#M.BACKENDS[backend].suffix)==M.BACKENDS[backend].suffix then count=count+1;print(('追蹤檔 %s（%.1f MB）'):format(path.join(folder,name),size/1e6)) end
    end
  end
  if count>0 then print('怎麼看：'..M.BACKENDS[backend].open) end
  assert(result.exit_code==0,'這一場沒有正常結束，結束代碼 '..result.exit_code)
  assert(count>0,'沒有產出追蹤檔：'..folder)
end

if arg and arg[0] and arg[0]:match('omfre_trace%.lua$') then
  local backend,rest=M.take(arg)
  if arg[1]=='--help' or not backend then
    print('用法：tools/lua/lua.exe scripts/omfre_run.lua --trace perfetto|insights [omfre_run.lua 的其他參數]')
    return
  end
  M.run(backend,rest)
end
return M
