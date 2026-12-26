-- 打出 Windows 發佈包：用戶端、client runtime、script DLL、資產套件放進一個新資料夾，附每個檔案的大小與 SHA-256。
-- 對應 omfue 的 package_ue_moba.lua；同樣每次用新資料夾，不刪舊的。
--
--   tools\lua\lua.exe scripts\omfre_release.lua [--version 0.1.9 [--integration 1]] [--no-build|--no-pack] [--package 套件.omp] [--output 新資料夾]
--
-- --version 是給玩家看的版本號：編譯時以環境變數 OMFRE_VERSION 帶進用戶端（和 omfre_apk.lua 相同），也寫進報告。給玩家的包一定要給。
-- --integration N 是每 4 小時整合包的次數，玩家看到「0.1.9-整合N」。
-- 預設先建置：Rust 執行檔走 omfre_run_split.lua --build-only（後端與前端出自同一份快照，omfre 用已提交的版本），
-- 資產套件走 omfre_pipeline.lua pack check。--no-build 直接用現有的產物，原始碼比產物新就拒絕。
-- --no-pack 執行檔照樣重建，資產用現有的套件（著色器或匯出正有人在改、不想打進去時）。
-- --package 用指定的套件（旁邊要有 .report.json），不重打；套件要和用戶端相配。
-- 設 OM_RUST_RUN_BINARIES 與 OMFRE_TARGET_DIR 就用自己的建置目錄，不碰別人正在用的快照與執行檔。
--
-- 執行檔旁的 Licenses/ 是第三方授權（中文字型、Rust 套件等，omfre_licenses.lua 產生），少了就失敗。
-- 用到的微軟 C++ 執行元件從本機 Visual Studio 的 VC\Redist 取，放在執行檔旁；相依的 DLL 不在包裡也不是 Windows 內建就失敗。
--
-- 用打好的包當前端跑一局：scripts\omfre_run.lua --packaged-game <資料夾>
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,hash=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('hash')
local lfs=require('lfs')
local client=require('omfre_run_client')
local licenses=require('omfre_licenses')
local dlls=require('windows_dlls')
local M={}

local CLIENT,RUNTIME,PACKAGE='om-client.exe','omoba-client-runtime.exe',client.PACKAGE

function M.options(args)
  local options={}
  local i=1
  while i<=#args do
    if args[i]=='--no-build' then options.no_build=true
    elseif args[i]=='--no-pack' then options.no_pack=true
    elseif args[i]=='--package' then i=i+1;options.package=assert(args[i],'--package 要給 .omp 檔');options.no_pack=true
    elseif args[i]=='--version' then
      i=i+1;options.version=assert(args[i],'--version 要給版本號')
    elseif args[i]=='--integration' then i=i+1;options.integration=assert(args[i],'--integration 要給第幾次整合')
    elseif args[i]=='--output' then i=i+1;options.output=assert(args[i],'--output 要給資料夾')
    else error('不認得的參數：'..args[i],0) end
    i=i+1
  end
  if options.version or options.integration then options.version=require('omfre_version').name(options.version,options.integration) end
  assert(not (options.version and options.no_build),'--version 要重新編譯才進得了執行檔，不能和 --no-build 一起用')
  return options
end

-- 列出資料夾裡每個檔案的大小與雜湊，並回傳缺了哪些必要檔案。
function M.inspect(folder,modules,sha256)
  local files,seen={},{}
  local function walk(dir,rel)
    for name in lfs.dir(dir) do
      if name~='.' and name~='..' then
        local full,relative=dir..'/'..name,rel..name
        if lfs.attributes(full,'mode')=='directory' then walk(full,relative..'/')
        else
          files[#files+1]={path=relative,size=lfs.attributes(full,'size'),sha256=(sha256 or hash.sha256)(full):lower()}
          seen[relative:lower()]=true
        end
      end
    end
  end
  walk(folder,'')
  table.sort(files,function(x,y) return x.path<y.path end)
  local missing={}
  local function need(name) if not seen[name:lower()] then missing[#missing+1]=name end end
  need(CLIENT);need(RUNTIME);need(PACKAGE);need('scripts/scripts-manifest.json')
  for _,name in ipairs{licenses.FONT,licenses.TEXT,licenses.DATA} do need('Licenses/'..name) end
  for _,module in ipairs(modules) do need('scripts/'..module.file) end
  return files,missing
end

local function copy(from,to)
  local input,output=assert(io.open(from,'rb')),assert(io.open(to,'wb'))
  while true do
    local chunk=input:read(8*1024*1024)
    if not chunk then break end
    assert(output:write(chunk))
  end
  input:close();assert(output:close())
end

-- 給玩家的模組清單不寫打包機器上的路徑；載入時只讀 module、file、sha256，登入器只讀 content_hash。
function M.strip_sources(file)
  local manifest=json.read(file)
  for _,row in ipairs(manifest.modules) do row.source=nil end
  path.write(file,json.encode(manifest),true)
end

-- 遊戲報給配對伺服器的版本，「行為版本:內容身分」。內容身分要和用戶端裡的一樣，不同就是工具沒跟著重建。
function M.game_version(text,content)
  local version,identity=text:match('^%s*(%d+:(%x+))%s*$')
  assert(version,'moba-config --game-version 印出來的看不懂：'..text)
  assert(content:sub(1,#identity):lower()==identity:lower(),('遊戲版本 %s 和用戶端的內容 %s 不同，請重建 moba-config'):format(version,content))
  return version
end

local function lua(env,name,...)
  local result=process.run(b.lib('platform').lua_executable,{path.join(b.root,'scripts',name),...},{cwd=b.root,check=false,env=env})
  if result.exit_code~=0 then error(('%s 失敗，exit %d\n%s%s'):format(name,result.exit_code,(result.stdout or ''):sub(-3000),(result.stderr or ''):sub(-3000)),0) end
end

function M.run(options)
  local artifacts=require('run_artifacts')
  local _,exe=client.take_client_exe({})
  local runtime=artifacts.rust_binary(b.root,'omoba-client-runtime','release',RUNTIME)
  local assets=options.package and path.absolute(options.package,b.root)
  if not options.no_build then
    print('[omfre-release] 建置執行檔（後端與前端同一份快照）')
    lua({OMFRE_VERSION=options.version},'omfre_run_split.lua','--build-only')
    if options.no_pack then print('[omfre-release] 用現有的資產套件'..(assets and '：'..assets or ''))
    else
      print('[omfre-release] 打包並檢查資產')
      lua(nil,'omfre_pipeline.lua','pack','check','windows','--build')
    end
  end
  if not assets then
    local current=require('omfre_packages').current(b.root,'windows')
    assets=current and current.file or path.join(b.root,'omfre','target','packages',PACKAGE)
  end
  for _,item in ipairs{{'om-client',exe},{'client runtime',runtime}} do
    assert(path.is_file(item[2]),'找不到 '..item[1]..'：'..item[2])
    if options.no_build then artifacts.verify_current_build(item[1],item[2]) end
  end
  assert(path.is_file(assets),'找不到資產套件：'..assets)

  local root
  if options.output then
    root=path.absolute(options.output,b.root)
    assert(not path.exists(root),'輸出資料夾已存在：'..root)
    path.mkdir_p(root)
  else
    local parent=path.mkdir_p(path.join(b.root,'omfre','target','release-pkg'))
    for suffix=1,1000 do
      local candidate=path.join(parent,os.time()..'-'..suffix)
      if lfs.mkdir(candidate) then root=candidate;break end
    end
    assert(root,'無法建立輸出資料夾')
  end
  local folder=path.mkdir_p(path.join(root,'Windows'))

  local snapshot
  if not options.no_build then
    -- 剛從快照建好的；之後 live 又有人改，不算過期。
    local split=require('run_moba_split_local')
    snapshot=split.snapshot_root(b.root)
    artifacts.sources_as_of=json.read(split.build_record_path(snapshot)).as_of
  end
  local modules=require('script_dlls').modules()
  local built=artifacts.stage_base_content(b.root,root,nil,'release')
  assert(built.profile=='release','script DLL 不是 release 建置：'..built.source)
  assert(os.rename(built.scripts_dir,path.join(folder,'scripts')))
  M.strip_sources(path.join(folder,'scripts','scripts-manifest.json'))
  copy(exe,path.join(folder,CLIENT));copy(runtime,path.join(folder,RUNTIME));copy(assets,path.join(folder,PACKAGE))
  local added,version=dlls.add_runtime(folder,copy)
  if #added>0 then print(('[omfre-release] 附上微軟 C++ 執行元件 %s：%s'):format(version,table.concat(added,'、'))) end
  dlls.verify(folder)
  licenses.write('windows',path.join(folder,'Licenses'),snapshot,{runtime=#added>0 and {files=added,version=version}})

  -- 當機紀錄只有「模組+位移」，要靠同一次建置的符號檔才查得到函式；放在包外面，不給玩家。
  local symbols=path.mkdir_p(path.join(root,'symbols'))
  for _,file in ipairs{exe,runtime} do
    local pdb=path.join(path.parent(file),(file:match('([^/\\]+)%.exe$'):gsub('%-','_'))..'.pdb')
    if path.is_file(pdb) then copy(pdb,path.join(symbols,pdb:match('[^/\\]+$'))) else print('[omfre-release] 沒有符號檔：'..pdb) end
  end

  -- 三邊的內容不同就連不上，寧可現在失敗。
  local content=assert(artifacts.content_hash(path.join(folder,CLIENT)),'om-client 沒有內容雜湊標記')
  local roles={{role='client runtime',file=path.join(folder,RUNTIME)}}
  for _,module in ipairs(modules) do roles[#roles+1]={role=module.module,file=path.join(folder,'scripts',module.file)} end
  artifacts.verify_content(roles,content)

  local config=artifacts.rust_binary(b.root,'omb','release','moba-config.exe')
  assert(path.is_file(config),'找不到 moba-config：'..config)
  local game_version=M.game_version(process.run(config,{'--game-version'},{cwd=b.root}).stdout,content)

  local files,missing=M.inspect(folder,modules)
  local bytes=0
  for _,file in ipairs(files) do bytes=bytes+file.size end
  -- 現有產物不知道是從哪個提交建的，就不寫。
  local head=snapshot and client.mirrored_commit(snapshot) or nil
  path.write(path.join(root,'package-report.json'),json.encode({schema='omfre.release.v1',platform='windows',content_hash=content,game_version=game_version,version=options.version,
    script_modules_hash=built.set_hash,assets_content_id=json.read((assets:gsub('%.omp$','.report.json'))).content_id,
    omfre_head=head,client_head=snapshot and client.mirrored_commit(snapshot,'client') or nil,built=not options.no_build,bytes=bytes,files=files,missing=missing}),true)
  assert(#missing==0,'發佈包缺檔：'..table.concat(missing,'、'))
  print(('[omfre-release] 完成：%s，%d 個檔案，%.0f MB'):format(folder,#files,bytes/1e6))
  print('[omfre-release] 套件含 Mixamo 動畫，散布授權還沒查清楚，不要對外發行')
  return folder
end

if arg and arg[0] and arg[0]:match('omfre_release%.lua$') then
  if arg[1]=='--help' then print('用法：tools/lua/lua.exe scripts/omfre_release.lua [--version 0.1.9 [--integration 1]] [--no-build|--no-pack] [--package 套件.omp] [--output 新資料夾]') return end
  M.run(M.options(arg))
end
return M
