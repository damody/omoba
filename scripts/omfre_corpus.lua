-- 外部特效語料（例如 ALICE）的獨立套件：追引用、列出缺的資產、打包有的。邏輯都在 omfre/crates/om-assets/src/corpus.rs。
--
--   tools\lua\lua.exe scripts\omfre_corpus.lua [windows|android|all] [--build] [--settings FILE.json] [--out DIR]
--
-- 設定檔預設 omoba_art/alice/corpus.json（只放本機，不推上遠端），路徑相對 omoba_art：
--   { "set": 來源集, "corpus": 語料資料夾, "export": 匯出資料夾, "lists": 清單輸出資料夾, "modules": 自訂特效模組資料夾（可省略）, "effects": 取代語料同名特效的修訂版資料夾（可省略）, "prefer_corpus": 改用語料那份的材質清單（可省略）, "content": [["/Game/", UE Content 資料夾], …] }
-- content 只讀，用來查缺的資產在哪個 .uasset、是什麼類別；開頭 "@engine" 換成 UE 的 Engine 資料夾。
-- 輸出（--out 換資料夾，連清單一起放那裡）omfre/target/packages/<來源集>-<平台>.omp 與 .report.json；清單有 needs.tsv（全部引用）、
-- export-request.tsv（要從 UE 匯出的）、materials.tsv（每支材質轉不出來的原因與節點）。格式見 omfre/docs/spec/corpus-package.md。
-- 缺資產與轉不出的材質是待辦，exit 0；匯出檔與清單不符、貼圖或網格轉不出來才 exit 1。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,process,platform,json=b.lib('path'),b.lib('process'),b.lib('platform'),b.lib('json')
local USAGE='用法：tools/lua/lua.exe scripts/omfre_corpus.lua [windows|android|all] [--build] [--settings FILE.json] [--out DIR]'

local function main(argv)
  local platforms,build,out={'windows','android'},false,nil
  local settings=p.join(b.root,'omoba_art','alice','corpus.json')
  local i=1
  while i<=#argv do
    local v=argv[i]
    if v=='windows' or v=='android' then platforms={v}
    elseif v=='all' then platforms={'windows','android'}
    elseif v=='--build' then build=true
    elseif v=='--settings' then i=i+1;settings=p.absolute((assert(argv[i],'--settings 要給檔案')))
    elseif v=='--out' then i=i+1;out=p.absolute((assert(argv[i],'--out 要給資料夾')))
    elseif v=='--help' then print(USAGE);return 0
    else error('不認得的參數：'..v..'\n'..USAGE,0) end
    i=i+1
  end
  local omfre,art=p.join(b.root,'omfre'),p.join(b.root,'omoba_art')
  assert(p.is_file(settings),'找不到設定檔：'..settings)
  local s=json.read(settings)
  local function at(value) return p.absolute(value,art) end
  local target=os.getenv('CARGO_TARGET_DIR') or p.join(omfre,'target')
  local exe=p.join(target,'release',platform.is_windows and 'om-pack.exe' or 'om-pack')
  local function run(label,program,args)
    print('[omfre-corpus] '..label);io.stdout:flush()
    local r=process.run(program,args,{cwd=omfre,check=false})
    io.stdout:write(r.stdout or '');io.stderr:write(r.stderr or '')
    -- 舊的或沒開 feature 的 om-pack 不認得 corpus，只會印用法。
    if args[1]=='corpus' and r.exit_code~=0 and (r.stdout or ''):find('^om%-pack build') then io.stderr:write('[omfre-corpus] '..program..' 太舊，沒有 corpus 功能；加 --build 重新編譯，或把 CARGO_TARGET_DIR 指到有新版的目錄'..'\n') end
    return r.exit_code
  end
  if build then
    local code=run('build om-pack','cargo',{'build','--release','-j','12','-p','om-assets','--features','materials','--bin','om-pack','--target-dir',target})
    if code~=0 then return code end
  end
  assert(p.is_file(exe),'找不到 om-pack：'..exe..'（加 --build）')
  -- 指定 --out 是試打：清單也不蓋掉正式的。
  local lists=out and p.join(out,'lists') or at(s.lists)
  out=p.mkdir_p(out or p.join(omfre,'target','packages'))
  local failed=0
  for n,name in ipairs(platforms) do
    local file=p.join(out,s.set..'-'..name..'.omp')
    local args={'corpus','--platform',name,'--engine',omfre,'--out',file,'--corpus',at(s.corpus),'--set',s.set,'--cache',p.join(omfre,'target','pack-cache')}
    -- 還沒有匯出時照樣打包，缺的都列在清單。
    if s.export and p.is_file(p.join(at(s.export),'manifest.json')) then args[#args+1]='--export';args[#args+1]=at(s.export) end
    if s.prefer_corpus then args[#args+1]='--prefer-corpus';args[#args+1]=at(s.prefer_corpus) end
    if s.effects then args[#args+1]='--effects';args[#args+1]=at(s.effects) end
    if s.modules then args[#args+1]='--modules';args[#args+1]=at(s.modules) end
    for _,row in ipairs(s.content or {}) do
      local folder=row[2]:gsub('^@engine',function() return (platform.ue_root():gsub('\\','/'))..'/Engine' end)
      args[#args+1]='--content';args[#args+1]=row[1]..'='..at(folder)
    end
    -- 兩個平台的清單相同，寫一次就好。
    if n==1 then args[#args+1]='--lists';args[#args+1]=lists end
    local code=run('pack '..name,exe,args)
    if code==0 then code=run('check '..name,exe,{'check',file}) end
    if code~=0 then failed=code end
  end
  return failed
end

os.exit(main(arg))
