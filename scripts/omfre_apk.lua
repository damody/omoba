-- 建出 omfre 的 Android APK（arm64-v8a）：編 cdylib、連同 Android 資產套件放進單一 APK、對齊、簽章，再檢查內容。
--
--   tools\lua\lua.exe scripts\omfre_apk.lua [game|demo] [選項]
--
--   game  正式用戶端：client/android/app（om-game、client runtime、全部 script 模組；預設）
--   demo  om-vk 的最小 Vulkan 程式，只用來驗證打包流程
--
--   --package FILE    資產套件（預設 omfre/target/packages/omfre-android.omp）
--   --replays DIR     收進離線重播的錄檔（list.json 與它列的檔案）；沒有 launch.txt 時會播放
--   game 會收進第三方授權 assets/licenses.json（omfre_licenses.lua 產生），App 內的授權頁用；檢查時少了就不通過
--   --launch FILE     打進 APK 的預設啟動參數（一行一個，例如 -om-lobby、-om-match-server=）；外部資料夾有 launch.txt 時改用那份
--   --match-root FILE 打進 APK 的配對伺服器根憑證（PEM）；只收憑證，含私鑰會拒絕
--   --no-assets       不放資產套件；除錯版改從 App 的外部資料夾讀（omfre/docs/spec/package-format.md 第 7.4 節）
--   --out FILE        預設 omfre/target/packages/omfre-<game|demo>.apk
--   --source DIR      從這份原始碼快照編（例如發佈包用的 split-src），預設是工作目錄
--   --version-code N  預設 1
--   --version NAME    預設 0.1.0
--   --integration N   每 4 小時整合包的次數；版本顯示成「0.1.9-整合N」
--   --check FILE      只檢查既有的 APK
--   --check-code      只檢查手機版編不編得過、android/app/Cargo.lock 有沒有過期；不連結也不產生 APK。
--                     桌機的 cargo check 看不到只在 Android 出現的錯，改 om-game、om-ui、om-platform 的平台限定後跑這個
--
-- 需要 Android SDK（build-tools 36 以上、platforms;android-36）、NDK r27c、JDK 17 以上：
--   ANDROID_HOME、ANDROID_NDK_HOME、JAVA_HOME，或 omoba.local.toml 的 android_sdk、android_ndk、android_jdk。
--   沒指定 NDK 時用 omfre/target/tools/android-ndk-r27c。
-- 簽章用自動產生的除錯金鑰（omfre/target/android/debug.keystore），只能安裝測試，不能上架。
-- 不用 Gradle：沒有 Java 程式碼與資源，aapt2、zipalign、apksigner 就夠，也不必下載相依。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local lfs=require('lfs')
local licenses=require('omfre_licenses')
local p,process,platform=b.lib('path'),b.lib('process'),b.lib('platform')
local ROOT=(b.root:gsub('\\','/'))
local OMFRE=ROOT..'/omfre'
package.path=OMFRE..'/tools/?.lua;'..package.path
local apk=require('android_apk')
-- 手機程式在主 repo 的 client/；套件、工具與產物仍在 omfre/target。
local WORK=OMFRE..'/target/android'
local TRIPLE=apk.triple
local ASSET='assets/omfre-android.omp'
local LICENSES='assets/licenses.json'
local MARKER='OM_CONTENT_CATALOG_DATA_HASH='
local TARGETS={
  game={name='omfre-android',cargo={'--manifest-path','android/app/Cargo.toml','--lib'},file='libomfre.so'},
  demo={name='om-vk',cargo={'-p','om-vk','--example','om_vk_android'},file='examples/libom_vk_android.so'},
}

local options={target='game',code='1',version='0.1.0',assets=true}
do
  local i=1
  local function value(name) i=i+1;return (assert(arg[i],name..' 缺少值')) end
  while i<=#arg do
    local v=arg[i]
    if TARGETS[v] then options.target=v
    elseif v=='--package' then options.package=p.absolute(value(v))
    elseif v=='--replays' then options.replays=p.absolute(value(v)):gsub('\\','/')
    elseif v=='--launch' then options.launch=p.absolute(value(v)):gsub('\\','/')
    elseif v=='--match-root' then options.match_root=p.absolute(value(v)):gsub('\\','/')
    elseif v=='--no-assets' then options.assets=false
    elseif v=='--out' then options.out=p.absolute(value(v))
    elseif v=='--source' then options.source=p.absolute(value(v)):gsub('\\','/')
    elseif v=='--version-code' then options.code=value(v)
    elseif v=='--version' then options.version=value(v)
    elseif v=='--integration' then options.integration=value(v)
    elseif v=='--check-code' then options.check_code=true
    elseif v=='--check' then options.check=p.absolute(value(v))
    else error('不認得的參數：'..v,0) end
    i=i+1
  end
end
if options.integration then options.version=require('omfre_version').name(options.version,options.integration) end
-- 寫錯時 App 裝好才會開不起來，而且要重打，所以先檢查。
if options.launch then
  for line in (p.read(options.launch):gsub('^\239\187\191','')..'\n'):gmatch('([^\n]*)\n') do
    line=line:match('^%s*(.-)%s*$')
    if line~='' and line:sub(1,1)~='#' then
      if line:sub(1,4)~='-om-' then error('--launch 看不懂這一行：'..line,0) end
      local server=line:match('^%-om%-match%-server=(.*)$')
      if server and not server:match('^https://[^/:%s]+:%d+/?$') and not server:match('^http://127%.0%.0%.1:%d+/?$') then
        error('-om-match-server= 要是 https://主機:埠（埠不能省）：'..server,0)
      end
    end
  end
end
if options.match_root then
  local pem=p.read(options.match_root)
  if pem:find('PRIVATE KEY',1,true) then error('--match-root 含有私鑰，不能打包：'..options.match_root,0) end
  if not pem:find('-----BEGIN CERTIFICATE-----',1,true) then error('--match-root 不是 PEM 憑證：'..options.match_root,0) end
end
local OUT=(options.out or OMFRE..'/target/packages/omfre-'..options.target..'.apk'):gsub('\\','/')
local PACKAGE=(options.package or OMFRE..'/target/packages/omfre-android.omp'):gsub('\\','/')

local function say(text) print('[omfre-apk] '..text);io.stdout:flush() end
local function run(label,program,args,opts)
  opts=opts or {};opts.check=false
  say(label)
  local r=process.run(program,args,opts)
  if r.exit_code~=0 then error(('%s 失敗（exit %d）\n%s%s'):format(label,r.exit_code,r.stdout or '',r.stderr or ''),0) end
  return (r.stdout or ''):gsub('\r',''),(r.stderr or ''):gsub('\r','')
end

-- ---- 工具位置 --------------------------------------------------------------------------------------------------------

local EXE=platform.is_windows and '.exe' or ''
local function tools()
  local sdk=platform.require_local_path('android_sdk','ANDROID_HOME','Android SDK')
  local jdk=platform.require_local_path('android_jdk','JAVA_HOME','JDK')
  local ndk=platform.local_path('android_ndk','ANDROID_NDK_HOME') or OMFRE..'/target/tools/android-ndk-r27c/android-ndk-r27c'
  return apk.tools(sdk,ndk,jdk)
end

-- ---- 建置 ------------------------------------------------------------------------------------------------------------

local function build_library(t,target)
  local dir=(os.getenv('CARGO_TARGET_DIR') or OMFRE..'/target'):gsub('\\','/')
  local env=apk.cargo_environment(t,dir)
  -- 除錯版才會先找外部資料夾的套件；和 manifest 的 --debug-mode 一起決定。
  env.OMFRE_ANDROID_DEBUGGABLE='1'
  -- 診斷資訊裡的版本；從快照建置時才確定是哪個提交。
  local commit=options.source and options.source..'.omfre-commit'
  env.OMFRE_VERSION=options.version
  if commit and p.is_file(commit) then env.OMFRE_COMMIT=p.read(commit):match('%x+'):sub(1,7) end
  local args=options.check_code and {'check','--locked','-j','8','--target',TRIPLE} or {'build','--release','-j',os.getenv('CARGO_BUILD_JOBS') or '12','--target',TRIPLE}
  for _,v in ipairs(target.cargo) do args[#args+1]=v end
  if options.check_code then
    run('檢查手機版能不能編譯：'..target.name,'cargo',args,{cwd=(options.source or ROOT)..(options.target=='game' and '/client' or '/omfre'),env=env})
    return
  end
  run('編譯 '..target.name,'cargo',args,{cwd=(options.source or ROOT)..(options.target=='game' and '/client' or '/omfre'),env=env})
  local file=dir..'/'..TRIPLE..'/release/'..target.file
  assert(p.is_file(file),'沒有產生 '..file)
  return file
end

local function job(file)
  return {manifest=(options.source or ROOT)..'/client/android/AndroidManifest.xml',library_name='omfre',application_id='com.omoba.omfre',
    work=WORK..'/'..options.target,debug_key=WORK..'/debug.keystore',out=file,package_name=ASSET,
    code=options.code,version=options.version,debuggable=true}
end

local function build(t,j)
  if options.assets then
    assert(p.is_file(PACKAGE),'沒有資產套件：'..PACKAGE..'（先跑 scripts/omfre_pipeline.lua pack android，或加 --no-assets）')
    j.package=PACKAGE
    apk.check_package(PACKAGE)
  end
  j.library=build_library(t,TARGETS[options.target])
  j.assets={['assets/launch.txt']=options.launch,['assets/match-root.pem']=options.match_root}
  if options.replays then
    local list=options.replays..'/list.json'
    j.assets['assets/offline/list.json']=list
    for _,row in ipairs(b.lib('json').read(list)) do
      assert(type(row.file)=='string' and row.file:match('^[%w_.%-]+$') and row.file~='.' and row.file~='..',
        '離線重播清單的檔名無效')
      local name='assets/offline/'..row.file
      assert(not j.assets[name],'離線重播清單有重複檔名：'..row.file)
      j.assets[name]=options.replays..'/'..row.file
    end
  end
  if options.target=='game' then
    local folder=WORK..'/licenses'
    licenses.write('android',folder,options.source)
    j.assets[LICENSES]=folder..'/'..licenses.DATA
  end
  apk.pack(t,run,j)
end

local function check(t,j)
  local file=j.out
  if apk.entries(file)[ASSET] then j.package=PACKAGE end
  j.inspect_library=function(head,so)
    local system={['libc.so']=true,['libm.so']=true,['libdl.so']=true,['liblog.so']=true,['libandroid.so']=true,
      ['libvulkan.so']=true,['libaaudio.so']=true,['libOpenSLES.so']=true,['libnativewindow.so']=true}
    for name in head:gmatch('Shared library: %[([^%]]+)%]') do assert(system[name],'APK 的函式庫相依 '..name) end
    if options.target=='game' and not options.check then
      assert(p.read(so,true):find(MARKER,1,true),'函式庫沒有內容雜湊標記')
    end
  end
  local files=apk.verify(t,run,j)
  if options.target=='game' then
    local entry=assert(files[LICENSES],'缺少第三方授權全文：'..LICENSES)
    assert(entry.method==0,'授權資料被壓縮了')
    local f <close> = assert(io.open(file,'rb'))
    assert(f:seek('set',entry.start))
    local problem=licenses.problem(f:read(entry.size))
    assert(not problem,problem)
    say('通過  第三方授權全文')
  end
  local asset=files[ASSET]
  if asset then
    -- 用執行期的讀法核對：整個 APK 加位移與長度。
    local pack=(os.getenv('CARGO_TARGET_DIR') or OMFRE..'/target')..'/release/omoba-pack'..EXE
    if p.is_file(pack) then
      run('直接從 APK 內讀出並載入每個資產',pack,{'check',file,'--offset',tostring(asset.start),'--length',tostring(asset.size)})
    else
      say('略過    從 APK 內載入資產：沒有 '..pack..'（先跑 omfre_pack.lua --no-pack --build）')
    end
  else
    say('沒有資產套件（--no-assets）')
  end
  say(('%s：%.1f MB，0 項不通過'):format(file,lfs.attributes(file,'size')/1e6))
  return 0
end

local ok,result=pcall(function()
  local t=tools()
  if options.check then
    options.assets=false
    return check(t,job(options.check))
  end
  if options.check_code then
    build_library(t,TARGETS[options.target])
    say('手機版編得過，鎖檔沒有過期')
    return 0
  end
  local slot <close> = require('build_slot').acquire(b.root,'omfre_apk '..TARGETS[options.target].name)
  local final=job(OUT)
  build(t,final)
  return check(t,final)
end)
if not ok then io.stderr:write('[omfre-apk] '..tostring(result)..'\n') end
os.exit(ok and result==0 and 0 or 1)
