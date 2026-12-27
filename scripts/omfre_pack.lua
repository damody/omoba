-- omfre 資產打包入口：只負責定位並呼叫 omoba-pack，打包邏輯都在 omfre/crates/om-assets。
--
--   tools\lua\lua.exe scripts\omfre_pack.lua [windows|android|all] [--build] [--check] [--no-pack] [--out DIR] [omoba-pack build 的其他參數]
--
-- 例：scripts\omfre_pack.lua android --max all=512 --check
-- 有 omfre/target/export/manifest.json 就依它打包（--manifest FILE 換一份，--no-manifest 不用）。
-- 不經 Unreal 做出來的英雄動作（omfre/docs/status/W15.md）：使用者採用的複製到 omfre/target/own-animations/<名稱>/（manifest.json 加動作檔），
-- 一定會收；--no-manifest 時不收。還沒採用的加 --own-animations 才收。
-- 沒給 --out 時，打好並檢查通過才設成現用版（omfre_packages.lua），有局在跑也可以換。--build 先編譯 omoba-pack 與 om-content-refs；--check 打包後驗證雜湊、全部載入一次，
-- 並核對內容目錄（om-content）與資料檔引用的資產都在套件裡，缺的逐一列出、exit 1。--no-pack 不打包，只做 --build／--check。
-- --at-client 提交：遊戲端材質從 client 的那個提交取（取到 --out 旁的 at-client），不讀工作目錄，別人改到一半的不會進套件。
-- --commit 名稱=提交：只寫進報告（例如 --content-root 那份 omfue 的提交）；可重複，名稱 client 由 --at-client 自動寫。整合包兩個都要給。
-- 打包前核對家紋檔 client/look/crests/crests.bin 的雜湊，不在或不同就停。
-- 兩支都取自 CARGO_TARGET_DIR（預設 omfre/target）的 release。字型的取得方式見 om-assets/README.md。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local lfs=require('lfs')
local p,process,platform=b.lib('path'),b.lib('process'),b.lib('platform')
local USAGE='Usage: tools/lua/lua.exe scripts/omfre_pack.lua [windows|android|all] [--build] [--check] [--no-pack] [--out DIR] [--manifest FILE|--no-manifest] [--own-animations] [--at-client COMMIT] [--commit NAME=COMMIT] [omoba-pack build options]'

local function main(argv)
  local omfre=p.join(b.root,'omfre')
  local out=p.join(omfre,'target','packages')
  local platforms,build,check,pack,extra,threads,manifest,own={'windows','android'},false,false,true,{},false,nil,false
  local at_client,content,commits=nil,nil,{}
  local i=1
  while i<=#argv do
    local v=argv[i]
    if v=='windows' or v=='android' then platforms={v}
    elseif v=='all' then platforms={'windows','android'}
    elseif v=='--build' then build=true
    elseif v=='--check' then check=true
    elseif v=='--no-pack' then pack=false
    elseif v=='--help' or v=='-h' then print(USAGE);return 0
    elseif v=='--no-manifest' then manifest=false
    elseif v=='--own-animations' then own=true
    elseif v=='--at-client' then i=i+1;at_client=assert(argv[i],'--at-client needs a commit')
    elseif v=='--commit' then
      i=i+1;local name,commit=(argv[i] or ''):match('^([%w_%-]+)=(%x+)$')
      commits[assert(name,'--commit needs name=commit')]=commit
    elseif v=='--out' then i=i+1;out=p.absolute((assert(argv[i],'--out needs a directory')))
    elseif v:sub(1,2)=='--' then
      extra[#extra+1]=v;i=i+1;extra[#extra+1]=assert(argv[i],v..' needs a value')
      if v=='--threads' then threads=true elseif v=='--manifest' then manifest=true elseif v=='--content-root' then content=argv[i] end
    else error('unknown argument: '..v..'\n'..USAGE) end
    i=i+1
  end
  local target=os.getenv('CARGO_TARGET_DIR') or p.join(omfre,'target')
  local exe=p.join(target,'release',platform.is_windows and 'omoba-pack.exe' or 'omoba-pack')
  -- 內容目錄用到哪些資產由遊戲那邊列出，omoba-pack 不認識內容目錄。
  local lister=p.join(target,'release',platform.is_windows and 'om-content-refs.exe' or 'om-content-refs')
  local function run(label,program,args)
    print('[omfre-pack] '..label);io.stdout:flush()
    local r=process.run(program,args,{cwd=omfre,check=false})
    if r.stdout and r.stdout~='' then io.stdout:write(r.stdout);io.stdout:flush() end
    if r.stderr and r.stderr~='' then io.stderr:write(r.stderr);io.stderr:flush() end
    return r.exit_code
  end
  if build then
    local code=run('build omoba-pack','cargo',{'build','--release','-j','12','--manifest-path',p.join(b.root,'client','Cargo.toml'),'-p','nobu-assets','--features','materials','--bin','omoba-pack','--target-dir',target})
    if code==0 then code=run('build om-content-refs','cargo',{'build','--release','-j','12','--manifest-path',p.join(b.root,'client','Cargo.toml'),'-p','om-content','--bin','om-content-refs','--target-dir',target}) end
    if code~=0 then return code end
  end
  assert(p.is_file(exe),'omoba-pack not found: '..exe..' (add --build)')
  if not pack and not check then return 0 end
  -- 打包程式比它的原始碼舊，會默默少收東西（2026-12-26：12-24 編的那支少了 6,900 個別名，多半是英雄動作）。
  require('run_artifacts').verify_current_build('omoba-pack',exe)
  local fonts=p.join(omfre,'target','tools','noto-cjk')
  assert(not pack or p.is_file(p.join(fonts,'regular.otf')),'fonts not found: '..fonts..' (see omfre/crates/om-assets/README.md)')
  -- 要換的是現用版：先打到旁邊，全部檢查過才換。
  local current=p.join(omfre,'target','packages')
  local publish=pack and p.absolute(out)==p.absolute(current)
  if publish then out,check=p.join(current,'building'),true end
  p.mkdir_p(out)
  local list=p.join(out,('content-refs-%d-%d.json'):format(os.time(),math.random(100000,999999)))
  if check then
    assert(p.is_file(lister),'om-content-refs not found: '..lister..' (add --build)')
    -- 內容編在執行檔裡：內容目錄改過而它沒重編，清單就是舊的。
    require('run_artifacts').verify_current_build('om-content-refs',lister)
    local code=run('list references',lister,{'--out',list})
    if code~=0 then return code end
  end
  -- 有匯出清單就用它；每英雄動畫、單位與場景資料、材質都由清單帶入。
  if pack and manifest==nil then
    local file=p.join(omfre,'target','export','manifest.json')
    if p.is_file(file) then
      extra[#extra+1]='--manifest';extra[#extra+1]=file
      local more=p.join(out,'new-effects.json')
      local added=require('omfre_pack_sources').new_effects(file,content or p.join(b.root,'omfue'),more)
      if #added>0 then
        extra[#extra+1]='--manifest';extra[#extra+1]=more
        print(('[omfre-pack] 匯出清單沒有的新特效 %d 個，一併收進：%s'):format(#added,table.concat(added,'、')))
      end
    else print('[omfre-pack] 沒有匯出清單，只打包 omfue 的來源資料夾（清單由 scripts/omfre_export.lua 產生）') end
  end
  local accepted=p.join(omfre,'target','own-animations')
  if pack and manifest~=false and lfs.attributes(accepted,'mode')=='directory' then
    local names={}
    for name in lfs.dir(accepted) do if p.is_file(p.join(accepted,name,'manifest.json')) then names[#names+1]=name end end
    table.sort(names)
    for _,name in ipairs(names) do extra[#extra+1]='--manifest';extra[#extra+1]=p.join(accepted,name,'manifest.json') end
  end
  if pack and own then
    local file=p.join(omfre,'target','w15','export','manifest.json')
    assert(p.is_file(file),'--own-animations: not found: '..file)
    extra[#extra+1]='--manifest';extra[#extra+1]=file
  end
  if pack then print('[omfre-pack] 家紋 '..require('omfre_packages').verify_crests(p.join(b.root,'client','look','crests')):sub(1,12)) end
  local materials=p.join(b.root,'client','crates','om-world','materials')
  local sources=require('omfre_pack_sources')
  if pack and at_client then
    materials,commits.client=sources.take(p.join(b.root,'client'),at_client,'crates/om-world/materials',p.join(out,'at-client'))
    print('[omfre-pack] 遊戲端材質取自 client '..commits.client:sub(1,8))
  end
  local failed=0
  for _,name in ipairs(platforms) do
    local file=p.join(out,'omfre-'..name..'.omp')
    local args={'build','--platform',name,'--root',b.root,'--world-materials',materials,'--out',file,'--fonts',fonts,'--cache',p.join(omfre,'target','pack-cache')}
    -- 貼圖壓縮很吃 CPU，預設留一半以上給其他工作。
    if not threads then args[#args+1]='--threads';args[#args+1]='8' end
    for _,v in ipairs(extra) do args[#args+1]=v end
    local code=pack and run('build '..name,exe,args) or 0
    if code==0 and pack and next(commits) then sources.note((file:gsub('%.omp$','.report.json')),commits) end
    if code==0 and check then code=run('check '..name,exe,{'check',file}) end
    if code==0 and check then code=run('references '..name,exe,{'refs',file,'--list',list,'--content-root',content or p.join(b.root,'omfue')}) end
    if code==0 and publish then
      local version,why=require('omfre_packages').publish(b.root,out,name)
      print(('[omfre-pack] %s 現用：%s%s'):format(name,version.id,why and '；固定檔名沒換成：'..why or ''))
      os.remove(file);os.remove((file:gsub('%.omp$','.report.json'))) -- 已經另存成固定版本
    end
    if code~=0 then failed=code end
  end
  if check then os.remove(list) end
  return failed
end

os.exit(main(arg))
