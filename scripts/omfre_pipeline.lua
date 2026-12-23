-- omfre 資產流程：匯出 → 打包 → 檢查 → 執行。只決定哪一段要跑，工作都由各段自己的入口做。
--
--   tools\lua\lua.exe scripts\omfre_pipeline.lua [export|pack|check|run|all]… [windows|android] [選項] [-- 執行檔參數…]
--
--   export  scripts/omfre_export.lua 的 facts、assets、manifest、check（要開 UE 編輯器，會排 live_match 鎖）
--   pack    scripts/omfre_pack.lua，每個平台一個套件
--   check   套件雜湊、全部載入一次、內容目錄引用的資產都在套件裡
--   run     用套件啟動執行檔（Windows）
--   all     依序全部（預設）；兩平台都做（預設），執行只做 Windows
--
-- 選項：
--   --build           先編譯 om-pack
--   --force           輸入沒變也重跑
--   --dry-run         只印出要跑什麼與原因
--   --adopt           把現有的匯出結果當成最新，不重跑匯出（手動跑過 omfre_export.lua 之後用）
--   --out DIR         套件資料夾（預設 omfre/target/packages）
--   --exe FILE        run 要啟動的程式（預設 <CARGO_TARGET_DIR 或 omfre/target>/release/om-client）
--   --max、--threads  轉給 omfre_pack.lua
-- `--` 之後的參數原樣交給執行檔，`{package}` 換成套件路徑；沒給就是 `--package <套件>`。
--
-- 增量：每段記下輸入檔的大小與修改時間（omfre/target/pipeline/），全部相同就跳過。成功才記。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local c=require('omfre_export_common')
local lfs=require('lfs')
local p,platform=c.bootstrap.lib('path'),c.bootstrap.lib('platform')
local ROOT=c.root
local EXPORT=ROOT..'/omfre/target/export'

local STAGES={export=true,pack=true,check=true,run=true}
local stages,platforms,options,passed,limits,run_args={},{},{},{},'',nil
do
  local i=1
  local function value(name) i=i+1;return (assert(arg[i],name..' 缺少值')) end
  while i<=#arg do
    local v=arg[i]
    if STAGES[v] then stages[v]=true
    elseif v=='all' then for name in pairs(STAGES) do stages[name]=true end;options.all=true
    elseif v=='windows' or v=='android' then platforms[#platforms+1]=v
    elseif v=='--build' or v=='--force' or v=='--dry-run' or v=='--adopt' then options[v:sub(3)]=true
    elseif v=='--out' or v=='--exe' then options[v:sub(3)]=p.absolute(value(v)):gsub('\\','/')
    elseif v=='--max' or v=='--threads' then
      local n=value(v);passed[#passed+1]=v;passed[#passed+1]=n
      if v=='--max' then limits=limits..' '..n end -- 執行緒數不影響輸出
    elseif v=='--' then run_args=table.move(arg,i+1,#arg,1,{});break
    else error('不認得的參數：'..v,0) end
    i=i+1
  end
end
if not next(stages) then for name in pairs(STAGES) do stages[name]=true end;options.all=true end
if #platforms==0 then platforms={'windows','android'} end
local OUT=options.out or ROOT..'/omfre/target/packages'
local RELEASE=(os.getenv('CARGO_TARGET_DIR') or ROOT..'/omfre/target'):gsub('\\','/')..'/release/'
local EXE=platform.is_windows and '.exe' or ''
local function package_file(name) return OUT..'/omfre-'..name..'.omp' end

-- ---- 輸入紀錄 ------------------------------------------------------------------------------------------------------

local function add(state,file)
  local a=lfs.attributes(file)
  state[file]=a and a.size..':'..a.modification or '沒有'
end
local function tree(state,dir,keep)
  if lfs.attributes(dir,'mode')~='directory' then state[dir]='沒有';return end
  for name in lfs.dir(dir) do
    if name~='.' and name~='..' then
      local full=dir..'/'..name
      if lfs.attributes(full,'mode')=='directory' then tree(state,full,keep) elseif not keep or keep(name) then add(state,full) end
    end
  end
end
local function record(name) return ROOT..'/omfre/target/pipeline/'..name..'.tsv' end
local function load_record(name)
  if not p.is_file(record(name)) then return nil end
  local out={}
  for file,mark in c.read(record(name)):gmatch('([^\t\n]*)\t([^\n]*)\n') do out[file]=mark end
  return out
end
local function save_record(name,state)
  local rows={}
  for file,mark in pairs(state) do rows[#rows+1]=file..'\t'..mark..'\n' end
  table.sort(rows)
  c.write(record(name),table.concat(rows))
end
-- 回傳有變的檔案（排序），沒有紀錄時回傳 nil。
local function changed(name,state)
  local old=load_record(name)
  if not old then return nil end
  local out={}
  for file,mark in pairs(state) do if old[file]~=mark then out[#out+1]=file end end
  for file in pairs(old) do if state[file]==nil then out[#out+1]=file end end
  table.sort(out)
  return out
end

-- ---- 執行 ----------------------------------------------------------------------------------------------------------

local function say(text) print('[omfre-pipeline] '..text);io.stdout:flush() end
-- 輸出直接接到畫面：匯出可能排鎖很久，不能等結束才印。
local function call(program,args)
  local line={p.quote(program)}
  for _,v in ipairs(args) do line[#line+1]=p.quote(v) end
  local text=table.concat(line,' ')
  say(text)
  if options['dry-run'] then return true end
  local ok,_,code=os.execute(platform.is_windows and '"'..text..'"' or text)
  if not ok then say('失敗，exit '..tostring(code)) end
  return ok==true
end
local function lua(script,args) return call(platform.lua_executable,table.move(args,1,#args,2,{ROOT..'/scripts/'..script})) end

-- 輸入沒變就跳過；`work` 成功才記下這次的輸入。
local function stage(name,label,state,output,work)
  local diff=changed(name,state)
  if not options.force and diff and #diff==0 and p.is_file(output) then say(label..'：輸入沒變，跳過');return true end
  local why='強制重跑'
  if not options.force then
    if not diff then why='沒有上次的紀錄' elseif #diff==0 then why='缺輸出檔 '..output
    else
      local head=table.move(diff,1,math.min(#diff,5),1,{})
      why=#diff..' 個輸入有變：'..table.concat(head,'、')..(#diff>5 and '…' or '')
    end
  end
  say(label..'：'..why)
  if not work(diff) then return false end
  if not options['dry-run'] then save_record(name,state) end
  return true
end

-- omfre_export.lua 的 assets 會跳過已有的檔，所以由這裡指出哪些要重做。回傳（是否全部重做, 要重做的 id）。
local MAX_SINGLE=4 -- 每個 id 要開一次編輯器；超過就全部重做比較快。
local function stale_exports(diff)
  local exported,ids={},{}
  if not p.is_file(EXPORT..'/manifest.json') then return true,ids end
  for _,e in ipairs(c.bootstrap.lib('json').decode(c.read(EXPORT..'/manifest.json')).entries) do
    if e.id and e.kind~='data' then for _,alias in ipairs(e.aliases) do exported[alias:gsub('%.[^/]*$',''):lower()]=e.id end end
  end
  for _,file in ipairs(diff) do
    if file:find('/OmFreExport',1,true) or file:find('/scripts/omfre_export',1,true) then return true,{} end
    local asset=file:match('/omfue/Content/(.*)%.uasset$')
    if asset then
      local id=exported[('/game/'..asset):lower()]
      if id then ids[#ids+1]=id
      -- 骨架或模型換了，掛在上面的動畫也會變。
      elseif asset:find('Omoba/Characters/',1,true) or asset:find('Mount',1,true) then return true,{} end
    end
  end
  return #ids>MAX_SINGLE,ids
end

local function export()
  local state={}
  for _,dir in ipairs{'omfue/Content','omfue/DFX','omfue/DShader','omfue/SourceArt','omfue/Config','omfue/Plugins/OmRuntime/Source','scripts/lua_data'} do tree(state,ROOT..'/'..dir) end
  tree(state,ROOT..'/scripts',function(name) return name:find('^omfre_export')~=nil or name=='fx_family.lua' end)
  if options.adopt then
    assert(p.is_file(EXPORT..'/manifest.json'),'沒有匯出結果可以採用：'..EXPORT)
    if not options['dry-run'] then save_record('export',state) end
    say('匯出：採用現有的結果，不重跑');return true
  end
  return stage('export','匯出',state,EXPORT..'/manifest.json',function(diff)
    local all,ids=options.force or not diff,{}
    if not all then all,ids=stale_exports(diff) end
    if not lua('omfre_export.lua',{'facts'}) then return false end
    if all then
      if not lua('omfre_export.lua',{'assets','--again'}) then return false end
    else
      for _,id in ipairs(ids) do if not lua('omfre_export.lua',{'assets','--again','--only',id}) then return false end end
      -- 新出現、還沒匯過的。
      if not lua('omfre_export.lua',{'assets'}) then return false end
    end
    return lua('omfre_export.lua',{'manifest'}) and lua('omfre_export.lua',{'check'})
  end)
end

local function pack(name)
  local state={['貼圖上限']=limits}
  -- om-pack 直接讀的來源；.uasset 只經由匯出結果進來。
  local function plain(file) return not file:find('%.uasset$') and not file:find('%.umap$') end
  for _,dir in ipairs{'omfue/Content/Omoba','omfue/DFX','omfue/DShader','omfue/SourceArt','omfre/target/export','omfre/crates/om-assets/profiles','omfre/target/tools/noto-cjk'} do tree(state,ROOT..'/'..dir,plain) end
  add(state,RELEASE..'om-pack'..EXE)
  add(state,ROOT..'/scripts/omfre_pack.lua')
  return stage('pack-'..name..'-'..(OUT:gsub('[^%w]+','_')),'打包 '..name,state,package_file(name),function()
    return lua('omfre_pack.lua',table.move(passed,1,#passed,4,{name,'--out',OUT}))
  end)
end

local function check(name)
  local state={}
  add(state,package_file(name))
  add(state,RELEASE..'om-pack'..EXE)
  return stage('check-'..name..'-'..(OUT:gsub('[^%w]+','_')),'檢查 '..name,state,package_file(name),function()
    return lua('omfre_pack.lua',{name,'--no-pack','--check','--out',OUT})
  end)
end

local function run(name)
  if name=='android' then
    -- 沒有手機可執行：做到建出 APK 並檢查內容。
    if not p.read(ROOT..'/omfre/crates/om-game/Cargo.toml',true):find('"cdylib"',1,true) then
      say('執行 android：om-game 還沒有 Android 入口，不建 APK；要驗證打包流程用 scripts/omfre_apk.lua demo')
      return options.all or #platforms>1
    end
    return lua('omfre_apk.lua',{'game','--package',package_file(name)})
  end
  local exe=options.exe or RELEASE..'om-client'..EXE
  if not p.is_file(exe) then
    say('執行：找不到 '..exe..(options.exe and '' or '，用戶端執行檔還沒做好；可以用 --exe 指定別的程式'))
    -- 全流程時只是還沒有這一段；明確要求執行就算失敗。
    return options.all and not options.exe
  end
  assert(p.is_file(package_file(name)) or options['dry-run'],'沒有套件：'..package_file(name))
  local args={}
  for i,v in ipairs(run_args or {'--package','{package}'}) do args[i]=v:gsub('{package}',function() return package_file(name) end) end
  return call(exe,args)
end

local function main()
  if options.build and not lua('omfre_pack.lua',{'--no-pack','--build'}) then return 1 end
  if (stages.export or options.adopt) and not export() then return 1 end
  local failed=0
  for _,name in ipairs(platforms) do
    -- 一個平台失敗不擋另一個平台；同平台後面的段不再跑。
    local ok=(not stages.pack or pack(name)) and (not stages.check or check(name)) and (not stages.run or run(name))
    if not ok then failed=1 end
  end
  say(failed==0 and '完成' or '有失敗的段落')
  return failed
end

os.exit(main())
