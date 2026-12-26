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
-- 手機程式在主 repo 的 client/；套件、工具與產物仍在 omfre/target。
local CLIENT=ROOT..'/client'
local WORK=OMFRE..'/target/android'
local API,ABI,TRIPLE,PAGE=28,'arm64-v8a','aarch64-linux-android',16384
local ASSET='assets/omfre-android.omp'
local LICENSES='assets/licenses.json'
local MARKER='OM_CONTENT_CATALOG_DATA_HASH='
local LIB='lib/'..ABI..'/libomfre.so'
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
local function newest(dir)
  local best,score
  for name in lfs.dir(dir) do
    local a,c,d=name:match('^(%d+)%.(%d+)%.(%d+)$')
    if a then local n=a*1000000+c*1000+d;if not score or n>score then best,score=name,n end end
  end
  return best and dir..'/'..best
end
local function tools()
  local sdk=platform.require_local_path('android_sdk','ANDROID_HOME','Android SDK'):gsub('\\','/')
  local jdk=platform.require_local_path('android_jdk','JAVA_HOME','JDK'):gsub('\\','/')
  local ndk=platform.local_path('android_ndk','ANDROID_NDK_HOME') or OMFRE..'/target/tools/android-ndk-r27c/android-ndk-r27c'
  local build=assert(newest(sdk..'/build-tools'),'找不到 build-tools：'..sdk)
  local bin=ndk:gsub('\\','/')..'/toolchains/llvm/prebuilt/'..(platform.is_windows and 'windows' or 'linux')..'-x86_64/bin/'
  local t={aapt2=build..'/aapt2'..EXE,zipalign=build..'/zipalign'..EXE,apksigner=build..'/lib/apksigner.jar',android=sdk..'/platforms/android-36/android.jar',
    java=jdk..'/bin/java'..EXE,jar=jdk..'/bin/jar'..EXE,keytool=jdk..'/bin/keytool'..EXE,
    clang=bin..'clang'..EXE,clangxx=bin..'clang++'..EXE,ar=bin..'llvm-ar'..EXE,strip=bin..'llvm-strip'..EXE,readelf=bin..'llvm-readelf'..EXE}
  for name,file in pairs(t) do assert(p.is_file(file),'找不到 '..name..'：'..file) end
  return t
end

-- ---- 建置 ------------------------------------------------------------------------------------------------------------

local function build_library(t,target)
  local dir=(os.getenv('CARGO_TARGET_DIR') or OMFRE..'/target'):gsub('\\','/')
  local flag='--target='..TRIPLE..API
  local env={CARGO_TARGET_DIR=dir,
    CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=t.clang,
    -- 16 KB 分頁的裝置要求區段以 16 KB 對齊。
    CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS=('-Clink-arg=%s -Clink-arg=-Wl,-z,max-page-size=%d'):format(flag,PAGE),
    CC_aarch64_linux_android=t.clang,CXX_aarch64_linux_android=t.clangxx,AR_aarch64_linux_android=t.ar,
    CFLAGS_aarch64_linux_android=flag,CXXFLAGS_aarch64_linux_android=flag,
    -- 除錯版才會先找外部資料夾的套件；和 manifest 的 --debug-mode 一起決定。
    OMFRE_ANDROID_DEBUGGABLE='1'}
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
  local slot <close> = require('build_slot').acquire(b.root,'omfre_apk '..target.name)
  run('編譯 '..target.name,'cargo',args,{cwd=(options.source or ROOT)..(options.target=='game' and '/client' or '/omfre'),env=env})
  local file=dir..'/'..TRIPLE..'/release/'..target.file
  assert(p.is_file(file),'沒有產生 '..file)
  return file
end

local function copy(from,to)
  local i,o=assert(io.open(from,'rb')),assert(io.open(to,'wb'))
  while true do local part=i:read(1<<22);if not part then break end;assert(o:write(part)) end
  i:close();assert(o:close())
end

local function build(t)
  if options.assets then assert(p.is_file(PACKAGE),'沒有資產套件：'..PACKAGE..'（先跑 scripts/omfre_pipeline.lua pack android，或加 --no-assets）') end
  local library=build_library(t,TARGETS[options.target])
  local stage=WORK..'/stage-'..options.target
  p.mkdir_p(stage..'/lib/'..ABI);p.mkdir_p(stage..'/assets');p.mkdir_p(p.parent(OUT))
  run('去除符號',t.strip,{'--strip-unneeded','-o',stage..'/'..LIB,library})
  local base,aligned=WORK..'/'..options.target..'-base.apk',WORK..'/'..options.target..'-aligned.apk'
  os.remove(base);os.remove(aligned)
  run('產生 manifest',t.aapt2,{'link','-o',base,'--manifest',CLIENT..'/android/AndroidManifest.xml','-I',t.android,'--version-code',options.code,'--version-name',options.version,'--debug-mode'})
  -- jar 的 0 是不壓縮：函式庫與資產套件都要能直接從 APK 裡讀。
  local entries={'uf0M',base,'-C',stage,LIB}
  if options.assets then
    copy(PACKAGE,stage..'/'..ASSET)
    for _,v in ipairs{'-C',stage,ASSET} do entries[#entries+1]=v end
  end
  local replays={}
  if options.replays then
    p.mkdir_p(stage..'/assets/offline')
    replays[1]='list.json'
    for _,row in ipairs(b.lib('json').read(options.replays..'/list.json')) do replays[#replays+1]=row.file end
    for i,name in ipairs(replays) do
      copy(options.replays..'/'..name,stage..'/assets/offline/'..name)
      replays[i]='assets/offline/'..name
      for _,v in ipairs{'-C',stage,replays[i]} do entries[#entries+1]=v end
    end
  end
  local extras={['assets/launch.txt']=options.launch,['assets/match-root.pem']=options.match_root}
  if options.target=='game' then
    local folder=WORK..'/licenses'
    licenses.write('android',folder,options.source)
    extras[LICENSES]=folder..'/'..licenses.DATA
  end
  for name,file in pairs(extras) do
    copy(file,stage..'/'..name)
    for _,v in ipairs{'-C',stage,name} do entries[#entries+1]=v end
  end
  run('放入函式庫'..(options.assets and '與資產套件' or ''),t.jar,entries)
  os.remove(stage..'/'..ASSET)
  for name in pairs(extras) do os.remove(stage..'/'..name) end
  for _,name in ipairs(replays) do os.remove(stage..'/'..name) end
  run('對齊',t.zipalign,{'-f','-P',tostring(PAGE//1024),'4',base,aligned})
  os.remove(base)
  local key=WORK..'/debug.keystore'
  if not p.is_file(key) then
    run('產生除錯金鑰',t.keytool,{'-genkeypair','-keystore',key,'-storepass','android','-keypass','android','-alias','androiddebugkey','-keyalg','RSA','-keysize','2048','-validity','10000','-dname','CN=Android Debug,O=Android,C=US'})
  end
  run('簽章',t.java,{'-jar',t.apksigner,'sign','--ks',key,'--ks-pass','pass:android','--ks-key-alias','androiddebugkey','--v4-signing-enabled','false','--out',OUT,aligned})
  os.remove(aligned)
end

-- ---- 檢查 ------------------------------------------------------------------------------------------------------------

-- 讀 ZIP 目錄；回傳 名稱 → { method, size, packed, start }，start 是內容在檔案裡的位移。
local function zip_entries(file)
  local f=assert(io.open(file,'rb'))
  local size=f:seek('end')
  f:seek('set',math.max(0,size-65557))
  local tail=f:read('a')
  local at;for i=#tail-21,1,-1 do if tail:sub(i,i+3)=='PK\5\6' then at=i;break end end
  assert(at,'不是 ZIP：'..file)
  local count,_,offset=string.unpack('<I2I4I4',tail,at+10)
  f:seek('set',offset)
  local out={}
  for _=1,count do
    local h=f:read(46)
    assert(h and h:sub(1,4)=='PK\1\2','ZIP 目錄損壞')
    local method=string.unpack('<I2',h,11)
    local packed,plain,name,extra,comment=string.unpack('<I4I4I2I2I2',h,21)
    local where=string.unpack('<I4',h,43)
    local key=f:read(name);f:seek('cur',extra+comment)
    local back=f:seek()
    f:seek('set',where)
    local l=f:read(30);local n,x=string.unpack('<I2I2',l,27)
    out[key]={method=method,size=plain,packed=packed,start=where+30+n+x}
    f:seek('set',back)
  end
  f:close()
  return out
end
local function same_bytes(apk,entry,file)
  local a,c=assert(io.open(apk,'rb')),assert(io.open(file,'rb'))
  a:seek('set',entry.start)
  local left,same=entry.size,c:seek('end')==entry.size
  c:seek('set',0)
  while same and left>0 do
    local n=math.min(left,1<<22)
    same=a:read(n)==c:read(n);left=left-n
  end
  a:close();c:close()
  return same
end

local function check(t,apk)
  local bad=0
  local function expect(ok,text) say((ok and '通過  ' or '不通過  ')..text);if not ok then bad=bad+1 end end
  local badging=run('讀 manifest',t.aapt2,{'dump','badging',apk})
  expect(badging:find("package: name='com.omoba.omfre'",1,true) and badging:find("launchable-activity: name='android.app.NativeActivity'",1,true),'套件名與啟動 Activity')
  expect(badging:find("native-code: '"..ABI.."'",1,true),'只有 '..ABI)
  local tree=run('讀 manifest 內容',t.aapt2,{'dump','xmltree','--file','AndroidManifest.xml',apk})
  expect(tree:find('android.app.lib_name',1,true) and tree:find('"omfre"',1,true),'函式庫名稱是 omfre')

  local files=zip_entries(apk)
  local lib,asset=files[LIB],files[ASSET]
  if options.target=='game' then
    local problem='沒有 '..LICENSES
    if files[LICENSES] then
      local f=assert(io.open(apk,'rb'));f:seek('set',files[LICENSES].start);local text=f:read(files[LICENSES].size);f:close()
      problem=files[LICENSES].method~=0 and '授權資料被壓縮了' or licenses.problem(text)
    end
    expect(not problem,'第三方授權全文'..(problem and '：'..problem or ''))
  end
  expect(lib and lib.method==0 and lib.start%PAGE==0,('%s 不壓縮、起點以 16 KB 對齊'):format(LIB))
  if lib then
    local so=WORK..'/check.so'
    local i,o=assert(io.open(apk,'rb')),assert(io.open(so,'wb'));i:seek('set',lib.start);o:write(i:read(lib.size));i:close();o:close()
    local head=run('讀函式庫',t.readelf,{'-l','-d','--dyn-syms','-W',so})
    local marked;if options.target=='game' and not options.check then marked=p.read(so,true):find(MARKER,1,true)~=nil end
    os.remove(so)
    expect(head:find('ANativeActivity_onCreate',1,true),'函式庫有 ANativeActivity_onCreate 入口')
    local aligned,segments=true,0
    for line in head:gmatch('[^\n]+') do if line:match('^%s*LOAD%s') then segments=segments+1;aligned=aligned and tonumber(line:match('(0x%x+)%s*$'))>=PAGE end end
    expect(aligned and segments>0,'函式庫區段以 16 KB 對齊')
    local system,other={['libc.so']=1,['libm.so']=1,['libdl.so']=1,['liblog.so']=1,['libandroid.so']=1,['libvulkan.so']=1,['libaaudio.so']=1,['libOpenSLES.so']=1,['libnativewindow.so']=1},{}
    for name in head:gmatch('Shared library: %[([^%]]+)%]') do if not system[name] then other[#other+1]=name end end
    expect(#other==0,'只相依系統函式庫'..(#other>0 and '，多了 '..table.concat(other,'、') or ''))
    if marked~=nil then expect(marked,'函式庫有內容雜湊標記') end
    say(('函式庫 %.1f MB'):format(lib.size/1e6))
  end
  if asset or options.assets then
    expect(asset and asset.method==0 and asset.packed==asset.size,ASSET..' 不壓縮')
    if asset then
      expect(asset.start%4==0,'資產套件起點以 4 位元組對齊')
      expect(same_bytes(apk,asset,PACKAGE),'資產套件與 '..PACKAGE..' 位元相同')
      -- 用執行期的讀法：整個 APK 加位移與長度。
      local pack=(os.getenv('CARGO_TARGET_DIR') or OMFRE..'/target')..'/release/om-pack'..EXE
      if p.is_file(pack) then
        local r=process.run(pack,{'check',apk,'--offset',tostring(asset.start),'--length',tostring(asset.size)},{check=false})
        expect(r.exit_code==0,'直接從 APK 內讀出並載入每個資產'..(r.exit_code~=0 and '\n'..r.stderr or ''))
      else say('略過    從 APK 內載入資產：沒有 '..pack..'（先跑 omfre_pack.lua --no-pack --build）') end
    end
  else say('沒有資產套件（--no-assets）') end
  expect(process.run(t.zipalign,{'-c','-P',tostring(PAGE//1024),'4',apk},{check=false}).exit_code==0,'zipalign 核對')
  expect(process.run(t.java,{'-jar',t.apksigner,'verify',apk},{check=false}).exit_code==0,'簽章核對')
  say(('%s：%.1f MB，%d 項不通過'):format(apk,lfs.attributes(apk,'size')/1e6,bad))
  return bad
end

local ok,result=pcall(function()
  local t=tools()
  if options.check then
    options.assets=false
    return check(t,options.check)
  end
  if options.check_code then
    build_library(t,TARGETS[options.target])
    say('手機版編得過，鎖檔沒有過期')
    return 0
  end
  build(t)
  return check(t,OUT)
end)
if not ok then io.stderr:write('[omfre-apk] '..tostring(result)..'\n') end
os.exit(ok and result==0 and 0 or 1)
