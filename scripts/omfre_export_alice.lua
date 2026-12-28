-- ALICE 特效的 UE 匯出：Niagara 模組與動態輸入的介面、圖與 HLSL。格式見 omfre/docs/spec/export-niagara-graph.md。
--
--   tools\lua\lua.exe scripts\omfre_export_alice.lua build            編匯出外掛、搭空殼專案（只有外掛改過才要）
--   tools\lua\lua.exe scripts\omfre_export_alice.lua graphs           兩份清單 → 原始圖（開兩個無畫面的編輯器，約半分鐘）
--   tools\lua\lua.exe scripts\omfre_export_alice.lua modules          原始圖 → 介面表與 HLSL（不用編輯器）
--
--   tools\lua\lua.exe scripts\omfre_export_alice.lua blueprints       Component 渲染器生成的專案藍圖做什麼
--   tools\lua\lua.exe scripts\omfre_export_alice.lua assets [--again]   W5 線要的貼圖、網格、曲線
--   tools\lua\lua.exe scripts\omfre_export_alice.lua effects [--retry（失敗的重跑）] [--list 檔（只重做列出的，每行「名稱<TAB>取景寬度」，寬度可省）] [--width 公分（指定取景寬度）] [--sound] [--only 字串] [--limit N]   1,512 個特效的統計、軌跡、照片
--   tools\lua\lua.exe scripts\omfre_export_alice.lua defaults             材質函式輸入的運算式預設值
--   tools\lua\lua.exe scripts\omfre_export_alice.lua sockets              靜態網格的插槽
--   tools\lua\lua.exe scripts\omfre_export_alice.lua translations 特效…     引擎翻出來的 HLSL，對照用
--   tools\lua\lua.exe scripts\omfre_export_alice.lua switches [特效…]          每個呼叫的靜態開關值，含編輯器隱藏的；switches --fill 模組 開關 把漏寫的補進語料
--
-- ALICE 專案只讀：Content 用目錄連結掛進 omfre/target/alice-export/shell，外掛不存檔。不開對局，所以不拿 live_match。
-- 輸出在 omfre/target/baseline/alice/modules/（ALICE 與 Epic 的內容，不進版控）。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local c=require('omfre_export_common')
local b,lfs=c.bootstrap,require('lfs')
local json,p,process,platform=b.lib('json'),b.lib('path'),b.lib('process'),b.lib('platform')
local graph=require('omfre_niagara_graph')

local wanted
local LITE=os.getenv('OMFRE_ALICE_PROJECT') or p.join(p.parent(c.root),'ALICE_VFXLite')
local WORK=os.getenv('OMFRE_ALICE_WORK') or c.path('omfre/target/alice-export')
local OUT=os.getenv('OMFRE_ALICE_MODULES') or c.path('omfre/target/baseline/alice/modules')
-- 語料旁邊的材質文字。
local SHADERS
local PLUGIN=c.path('omfre/tools/ue-fx-graph/OmFreGraph')
local CORPUS=os.getenv('OMFRE_ALICE_CORPUS') or c.path('omoba_art/frozen/alice-12a5f648/DFX')
SHADERS=CORPUS:gsub('DFX$','DShader')
local UE=(platform.ue_root():gsub('\\','/'))

local function walk(dir,visit,relative)
  relative=relative or ''
  local names={}
  for name in lfs.dir(dir) do if name~='.' and name~='..' then names[#names+1]=name end end
  table.sort(names)
  for _,name in ipairs(names) do
    if lfs.attributes(dir..'/'..name,'mode')=='directory' then walk(dir..'/'..name,visit,relative..name..'/') else visit(relative..name) end
  end
end
local function copy(from,to) p.mkdir_p(p.parent(to));local f=assert(io.open(to,'wb'));f:write(c.read(from));f:close() end
local function keys(t) local out={};for k in pairs(t) do out[#out+1]=k end;table.sort(out);return out end

local PROJECT=[[{ "FileVersion": 3, "EngineAssociation": "", "Category": "", "Description": "", "DisableEnginePluginsByDefault": true,
  "Plugins": [ { "Name": "Niagara", "Enabled": true }, { "Name": "ChaosNiagara", "Enabled": true }, { "Name": "GameplayCameras", "Enabled": true }, { "Name": "EngineCameras", "Enabled": true }, { "Name": "OmFreGraph", "Enabled": true }%s ] }
]]

local function build()
  local host,shell=WORK..'/build',WORK..'/shell'
  c.write(host..'/GraphHost.uproject',PROJECT:format(''))
  -- 最後三個：M_DigitalTex、M_ChanceAltar 的預設貼圖，和 MaterialX 系列的材質節點類別（M_Mesh_Lightning 等 6 支）
  -- 都在引擎外掛裡；沒開的話節點會無聲變成空的，材質編不過、退成預設材質。
  c.write(shell..'/GraphHost.uproject',PROJECT:format(', { "Name": "AnimationData", "Enabled": true }, { "Name": "ControlRig", "Enabled": true }, { "Name": "DreamShader", "Enabled": true }, { "Name": "SideFX_Labs", "Enabled": true }, { "Name": "MeshModelingToolsetExp", "Enabled": true }, { "Name": "Landmass", "Enabled": true }, { "Name": "Interchange", "Enabled": true }'))
  -- 外掛裡刪掉的檔不留在建置複本。
  local source=host..'/Plugins/OmFreGraph/Source/OmFreGraph'
  if lfs.attributes(source) then for name in lfs.dir(source) do if name:find('%.') and #name>2 and not lfs.attributes(PLUGIN..'/Source/OmFreGraph/'..name) then os.remove(source..'/'..name) end end end
  walk(PLUGIN,function(file) c.write(host..'/Plugins/OmFreGraph/'..file,c.read(PLUGIN..'/'..file)) end)
  local done=process.run(p.join(UE,'Engine/Build/BatchFiles/Build.bat'),{'UnrealEditor','Win64','Development','-Project='..host..'/GraphHost.uproject',
    '-Module=OmFreGraph','-NoEngineChanges','-WaitMutex','-NoHotReload','-MaxParallelActions=4'},{cwd=host,check=false})
  local log=done.stdout..(done.stderr or '')
  c.write(WORK..'/build.log',log)
  assert(log:find('Result: Succeeded',1,true),'外掛編譯失敗，見 '..WORK..'/build.log')
  local binaries='/Plugins/OmFreGraph/Binaries/Win64/'
  copy(host..binaries..'UnrealEditor-OmFreGraph.dll',shell..binaries..'UnrealEditor-OmFreGraph.dll')
  copy(PLUGIN..'/OmFreGraph.uplugin',shell..'/Plugins/OmFreGraph/OmFreGraph.uplugin')
  -- 只編一個模組時 UBT 不寫這份清單；編輯器要靠它確認 DLL 和引擎是同一次建置。
  local id=assert(c.read(UE..'/Engine/Binaries/Win64/UnrealEditor.modules'):match('"BuildId": "([^"]+)"'))
  c.write(shell..binaries..'UnrealEditor.modules',('{"BuildId": "%s", "Modules": {"OmFreGraph": "UnrealEditor-OmFreGraph.dll"}}\n'):format(id))
  -- 材質文字用 omfue 現行版的 DreamShader（和引擎同一次建置）。空殼裡沒有 DShader 資料夾，它不會產生任何資產。
  for _,part in ipairs{'Binaries/Win64','Config','Content','Resources','Shaders'} do
    local from,to=c.path('omfue/Plugins/DreamShader/'..part),shell..'/Plugins/DreamShader/'..part..'/'
    walk(from,function(file) if not file:find('%.pdb$') then copy(from..'/'..file,to..file) end end)
  end
  copy(c.path('omfue/Plugins/DreamShader/DreamShader.uplugin'),shell..'/Plugins/DreamShader/DreamShader.uplugin')
  copy(LITE..'/Plugins/SideFX_Labs/SideFX_Labs.uplugin',shell..'/Plugins/SideFX_Labs/SideFX_Labs.uplugin')
  local labs=p.join(shell,'Plugins/SideFX_Labs/Content')
  if not lfs.attributes(labs) then b.lib('host').call('junction_create',{link=labs,target=p.join(LITE,'Plugins/SideFX_Labs/Content')}) end
  -- 曝光照 omfue：固定，不隨畫面自動調整，照片才能和 omoba 的基準、omfre 的畫面比。
  walk(LITE..'/Config',function(file)
    local text=c.read(LITE..'/Config/'..file)
    if file=='DefaultEngine.ini' then
      local count
      text,count=text:gsub('%[/Script/Engine%.RendererSettings%]\r?\n','%0r.DefaultFeature.AutoExposure=False\nr.DefaultFeature.AutoExposure.Method=0\nr.DefaultFeature.AutoExposure.Bias=1.0\n'
        ..'r.DefaultFeature.AutoExposure.ExtendDefaultLuminanceRange=True\nr.DefaultFeature.LocalExposure.HighlightContrastScale=0.8\nr.DefaultFeature.LocalExposure.ShadowContrastScale=0.8\n'
        ..'r.DefaultFeature.MotionBlur=False\nr.DefaultFeature.LensFlare=False\nr.DefaultFeature.LightUnits=1\n',1)
      assert(count==1,'找不到渲染設定')
    end
    c.write(shell..'/Config/'..file,text)
  end)
  if not lfs.attributes(shell..'/Content') then b.lib('host').call('junction_create',{link=p.join(shell,'Content'),target=p.join(LITE,'Content')}) end
  -- 有些材質函式只在 ALICE 舊專案裡：另一個空殼，內容連到那邊，其餘相同。
  local other=WORK..'/shell-old'
  c.write(other..'/GraphHost.uproject',c.read(shell..'/GraphHost.uproject'))
  walk(shell..'/Config',function(file) c.write(other..'/Config/'..file,c.read(shell..'/Config/'..file)) end)
  for name,target in pairs{Content=c.path('../ALICE_Old/Content'),Plugins=p.join(shell,'Plugins')} do
    if not lfs.attributes(other..'/'..name) then b.lib('host').call('junction_create',{link=p.join(other,name),target=p.absolute(target)}) end
  end
  print('外掛與空殼專案：'..shell)
end

-- W3 線列的「語料用到的引擎模組與版本」。
local WANTED=c.path('omoba_art/baseline/alice/wanted-engine.tsv')
function wanted()
  local out={}
  for line in c.read(WANTED):gmatch('[^\r\n]+') do
    local path,version,systems=line:match('\t(/[^@\t]+)@?([%d%.]*)\t(%d+)$')
    if path then out[#out+1]={path=path,version=version~='' and version or nil,systems=tonumber(systems)} end
  end
  return out
end

-- 自訂的：反編譯時抽出來的每一支，加上語料直接引用的共用模組。引擎的：/Niagara 的模組與動態輸入全部。
local function lists()
  local custom,engine={},{}
  walk(LITE..'/Content/Decompiled',function(file) local name=file:match('^(.*/Scripts/[^/]+)%.uasset$');if name then custom['/Game/Decompiled/'..name]=true end end)
  walk(CORPUS,function(file)
    if file:match('%.dfs$') then
      for path in c.read(CORPUS..'/'..file):gmatch('(/Game/[%w_/%.%-]+)%s*[@%d%.]*%s*%(') do if not custom[path] then custom[path]=true end end
    end
  end)
  for _,dir in ipairs{'Modules','DynamicInputs'} do
    walk(UE..'/Engine/Plugins/FX/Niagara/Content/'..dir,function(file)
      local name=file:match('^(.*)%.uasset$')
      if name and not name:match('/ENiagara[^/]*$') and not name:match('/EInitial[^/]*$') then engine['/Niagara/'..dir..'/'..name]=true end
    end)
  end
  -- 語料用到、但不在那兩個資料夾的引擎模組（向量場）。別的外掛（FMOD）不在引擎裡，載不進來。
  for _,row in ipairs(wanted()) do if row.path:match('^/Niagara/') then engine[row.path]=true end end
  for name,set in pairs{custom=custom,engine=engine} do
    local rows={}
    for _,path in ipairs(keys(set)) do rows[#rows+1]=path..'.'..path:match('[^/]+$') end
    c.write(WORK..'/list-'..name..'.txt',table.concat(rows,'\n')..'\n')
    print(('%s：%d 支'):format(name,#rows))
  end
end

-- jobs：{名稱, 額外參數…}，同時跑。
local encode
local function editors(jobs)
  local running={}
  local gpu=false
  for _,job in ipairs(jobs) do gpu=gpu or job.gpu end
  -- 要用顯示卡的排在別人的實機局與錄影後面。
  local lock <close> = gpu and require('machine_lock').acquire(c.root,'live_match',{run=WORK,label='omfre W10 '..jobs[1][1],wait_seconds=14400}) or nil
  for _,job in ipairs(jobs) do
    local name=job[1]
    local log=WORK..'/graph-'..name..'.log'
    local shell=WORK..'/'..(job.shell or 'shell')
    local arguments={shell..'/GraphHost.uproject','-run=OmFreGraph',
      '-List='..WORK..'/list-'..name..'.txt','-Out='..(job[3] or WORK..'/graph-'..name),'-unattended','-nop4','-nosplash','-nopause','-abslog='..log,
      c.shader_workers(8)} -- 同時兩個編輯器，合計 16 個
    -- 要音效裝置的特效用引擎的離線音效，不碰喇叭。
    for _,v in ipairs(job.sound and {'-AllowCommandletAudio','-DeterministicAudio'} or {'-NoSound'}) do arguments[#arguments+1]=v end
    -- 離屏擷取不會通知貼圖串流，貼圖會停在低解析度。
    for _,v in ipairs(job.gpu and {'-AllowCommandletRendering','-d3d12','-NoTextureStreaming'} or {'-nullrhi'}) do arguments[#arguments+1]=v end
    for _,v in ipairs(type(job[2])=='table' and job[2] or {job[2] or '-Graphs'}) do arguments[#arguments+1]=v end
    local _,editor=process.spawn_owned(UE..'/Engine/Binaries/Win64/UnrealEditor-Cmd.exe',arguments,
      {cwd=shell,stdout=log..'.stdout',stderr=log..'.stderr'})
    if lock then lock:attach(editor,'unreal-export') end
    running[#running+1]={name,editor,log,job.timeout}
  end
  local bad=0
  for _,row in ipairs(running) do
    if not process.wait_owned(row[2],(row[4] or 600)*1000) then process.stop_owned(row[2]) end
    local line=(c.read(row[3]):match('OM_FRE_GRAPH done[^\r\n]*')) or '沒有跑完，見 '..row[3]
    print(row[1]..'：'..line)
    if not line:find('failed 0',1,true) then bad=1 end
  end
  return bad
end
-- 引擎自己把特效的腳本翻成的 HLSL：匯出的算式有疑問時拿來對。參數是語料裡的特效名稱（System 的 Name）。
local function translations()
  local rows={}
  for i=2,#arg do rows[#rows+1]='/Game/'..arg[i]..'.'..arg[i]:match('[^/]+$') end
  c.write(WORK..'/list-translations.txt',table.concat(rows,'\n')..'\n')
  return editors{{'translations','-Translations'}}
end
-- 基準拍的是反編譯後重建的複本，複本會掉設定：兩邊都給引擎翻成 HLSL，列出腳本不同的特效。
-- 不用顯示卡。結果在 target/alice-export/mirrors.tsv：語料裡的名稱、不同的腳本。已翻過的跳過。
-- 資料介面（曲線、讀別的發射器）不在 HLSL 裡，這裡看不出來。
local function mirrors()
  local out=WORK..'/graph-translations'
  local names={}
  walk(CORPUS,function(file)
    if not file:find('%.dfs$') then return end
    local text=c.read(CORPUS..'/'..file)
    local name=text:match('\nSystem%(Name%s*=%s*"Decompiled/([^"]+)"') or text:match('^System%(Name%s*=%s*"Decompiled/([^"]+)"')
    if name then names[#names+1]=name end
  end)
  table.sort(names)
  local function done(name) return lfs.attributes(out..'/'..name..'/System_Spawn.hlsl') end
  local todo={}
  for _,name in ipairs(names) do for _,full in ipairs{'Decompiled/'..name,name} do if not done(full) then todo[#todo+1]=full end end end
  print(('%d 個特效，要翻 %d 份'):format(#names,#todo))
  for from=1,#todo,80 do
    local jobs={}
    for n=1,2 do
      local rows={}
      for i=from+n-1,math.min(from+79,#todo),2 do rows[#rows+1]='/Game/'..todo[i]..'.'..todo[i]:match('[^/]+$') end
      if #rows>0 then
        c.write(WORK..'/list-mirrors'..n..'.txt',table.concat(rows,'\n')..'\n')
        jobs[#jobs+1]={'mirrors'..n,{'-Translations','-MemoryGB=24'},out,timeout=1700}
      end
    end
    editors(jobs)
    print(('  %d / %d'):format(math.min(from+79,#todo),#todo))
  end
  local lines,failed={},{}
  for _,name in ipairs(names) do
    if not (done(name) and done('Decompiled/'..name)) then failed[#failed+1]=name else
      local seen,different={},{}
      for _,base in ipairs{name,'Decompiled/'..name} do for file in lfs.dir(out..'/'..base) do if file:find('%.hlsl$') then seen[file]=true end end end
      for _,file in ipairs(keys(seen)) do
        local function text(base) local at=out..'/'..base..'/'..file;return lfs.attributes(at) and c.read(at):gsub('/%*%*.-%*/',''):gsub('Decompiled/',''):gsub('Decompiled_','') or '沒有' end
        if text(name)~=text('Decompiled/'..name) then different[#different+1]=(file:gsub('%.hlsl$','')) end
      end
      if #different>0 then lines[#lines+1]='Decompiled/'..name..'\t'..table.concat(different,',') end
    end
  end
  c.write(WORK..'/mirrors.tsv',table.concat(lines,'\n')..'\n')
  c.write(WORK..'/mirrors-failed.txt',table.concat(failed,'\n')..'\n')
  print(('腳本不同 %d、翻不出來 %d'):format(#lines,#failed))
  return #failed>0 and 1 or 0
end
-- switches --fill 模組 開關：上次普查的結果裡，這個模組漏寫這個布林開關的呼叫補進語料。
-- 只給「CPU 那一半才讀」的開關用（GPU 發射器在編輯器裡會隱藏它）；被別的開關關掉的分支不要補，消費端會當成錯誤。
local function fill_switch(module,switch)
  local files,out={},{}
  walk(CORPUS,function(file) if file:find('%.dfs$') then files[c.read(CORPUS..'/'..file):match('Decompiled from (/Game/[^%.%s]+)')]=file end end)
  for _,from in ipairs{'switches','switches-old'} do
    for line in c.read(WORK..'/graph-'..from..'/switches.tsv'):gmatch('[^\n]+') do
      local system,emitter,target,path,name,value=line:match('^(%S+)\t([^\t]+)\t(%u+)\t[^\t]+\t%d+\t([^%.\t]+)[^\t]*\t[^\t]*\t([^\t]+)\tNiagaraBool\t(%a+)$')
      if target=='GPU' and path:match('[^/]+$')==module and name==switch then
        local file=assert(files[system],system..' 不在語料裡')
        local text=c.read(CORPUS..'/'..file)
        local eol=text:find('\r\n',1,true) and '\r\n' or '\n'
        local head='\n    Emitter '..emitter
        local at=assert(text:find(head..'%f[%s]') or text:find('\n    Emitter `'..emitter..'`',1,true),system..' 找不到 '..emitter)
        local stop=text:find('\n    Emitter ',at+5,true) or #text -- 曲線的結尾也是四格縮排的括號，不能拿來當區塊結尾
        local open=select(2,text:find(module..'('..eol,at,true))
        assert(open and open<stop,system..' 的 '..emitter..' 找不到 '..module)
        assert(not text:sub(open,stop):find(module..'(',1,true),system..' 的 '..emitter..' 不只一個 '..module)
        local call=text:sub(open+1,assert(text:find(eol..'            );',open-#eol+1,true)))
        local argument=switch:gsub('%s','')
        if not call:find(argument..' = ',1,true) then
          c.write(CORPUS..'/'..file,text:sub(1,open)..'                '..argument..' = '..value..','..eol..text:sub(open+1))
          out[#out+1]=file..'\t'..emitter..'\t'..module..'\t'..switch..'\t'..value
        end
      end
    end
  end
  table.sort(out)
  for _,line in ipairs(out) do print(line) end
  print(('補了 %d 個呼叫'):format(#out))
  return 0
end
-- 每個模組呼叫的靜態開關在原始資產裡的值，含編輯器隱藏的；反編譯會跳過隱藏的，消費端就拿到模組預設。
-- 不帶參數做整份語料。結果在 target/alice-export/graph-switches/switches.tsv。
local function switches()
  if arg[2]=='--fill' then return fill_switch(assert(arg[3],'要模組名稱'),assert(arg[4],'要開關名稱')) end
  local rows,here,there={},{},{}
  if arg[2] then for i=2,#arg do rows[#rows+1]='/Game/'..arg[i] end
  else walk(CORPUS,function(file) if file:find('%.dfs$') then rows[#rows+1]=c.read(CORPUS..'/'..file):match('Decompiled from (/Game/[^%.%s]+)') end end) end
  for _,path in ipairs(rows) do table.insert(lfs.attributes(LITE..'/Content/'..path:sub(7)..'.uasset') and here or there,path..'.'..path:match('[^/]+$')) end
  local jobs={}
  for name,list in pairs{switches=here,['switches-old']=there} do
    c.write(WORK..'/list-'..name..'.txt',table.concat(list,'\n')..'\n')
    if #list>0 then jobs[#jobs+1]={name,{'-Switches','-MemoryGB=24'},shell=name=='switches-old' and 'shell-old' or nil,timeout=1700} end
  end
  print(('%d 個特效，%d 個只在原始專案'):format(#here+#there,#there))
  return editors(jobs)
end
local function graphs() lists();return editors{{'custom'},{'engine'}} end

-- W5 線要的資產：omoba_art/baseline/alice/assets/export-request.tsv 裡的貼圖、網格、曲線、材質參數集、向量場。
-- 格式見 omfre/docs/spec/corpus-package.md 第 2 節。已在 manifest.json 裡、檔案也在的跳過；加 --again 全部重做。
-- --request 檔：換一份清單。--also 類別 資產：清單以外的一個。
-- --materials：清單檔以外，把已有的材質全部重出（換了匯出器時用）；這個專案（OMFRE_ALICE_PROJECT）沒有的不動。
-- --except 專案：配合 --materials，那個專案裡有的也不動。
local EXPORT=c.path('omoba_art/alice/export')
local KINDS={Texture2D='texture',VolumeTexture='texture',TextureCube='texture',StaticMesh='model',SkeletalMesh='model',CurveLinearColor='data',CurveFloat='data',CurveVector='data',CurveLinearColorAtlas='data',
  MaterialParameterCollection='data',VectorFieldStatic='data',['?']='data',
  Material='material',MaterialFunction='material',MaterialInstanceConstant='material',MaterialInterface='material'}
local FOLDER={texture={'tex','.png'},model={'model','.fbx'},data={'data','.json'},material={'shader','.dss'}}
-- 編輯器 1：靜態網格與資料；2、3：貼圖與材質；4：骨架網格（引擎的匯出程式一定要有顯示卡）。
local SKELETAL=4

-- 一批檔案的 SHA-256（路徑相對主 repo）；任何一個檔讀不到就整批失敗。
local function hashes(files)
  local full,sums={},{}
  for i,file in ipairs(files) do full[i]=c.root..'/'..file end
  for i,sum in ipairs(b.lib('hash').sha256_many(full)) do sums[files[i]]=sum end
  return sums
end

-- 材質裡 ColorRamp 節點自己的曲線：清單上的名字是「材質路徑:節點名」，其他資產就是原本的路徑。
local function title(object) return (object:gsub('%.[^%.:/]+:',':'):gsub('%.ColorCurve$','')) end
local function assets()
  local again,request,also,materials,except,one=false,c.path('omoba_art/baseline/alice/assets/export-request.tsv'),{},false,nil,false
  for i=2,#arg do
    if arg[i]=='--again' then again=true elseif arg[i]=='--request' then request=arg[i+1] elseif arg[i]=='--materials' then materials=true
    elseif arg[i]=='--one' then one=true -- 同機還有別的編輯器：只開一個
    elseif arg[i]=='--except' then except=arg[i+1] elseif arg[i]=='--also' then also[#also+1]={arg[i+1],arg[i+2]..'.'..arg[i+2]:match('[^/]+$')} end
  end
  local manifest=EXPORT..'/manifest.json'
  local entries,missing={},{}
  if lfs.attributes(manifest) then
    local old=json.decode(c.read(manifest))
    for _,e in ipairs(old.entries) do entries[e.asset]=e end
    for _,e in ipairs(old.missing) do missing[e.asset]=e end
  end
  local jobs={}
  for n=1,SKELETAL do jobs[n]={} end
  local n,skipped=0,0
  local wanted={}
  for _,row in ipairs(also) do wanted[#wanted+1]=row end
  for line in c.read(request):gmatch('[^\r\n]+') do
    local class,asset=line:match('^[^\t]*\t([^\t]*)\t%d+\t([^\t]+)')
    if class then wanted[#wanted+1]={class,asset:find('%.[^/]*$') and asset or asset..'.'..asset:match('[^/]+$')} end
  end
  -- 材質實例用「圖集的第幾條」選曲線，文字裡沒有曲線的名字：圖集裡的全部匯出。
  for _,k in ipairs(keys(entries)) do
    local e=entries[k]
    if e.kind=='data' and lfs.attributes(EXPORT..'/'..e.file) then
      local data=json.decode(c.read(EXPORT..'/'..e.file))
      if data.type=='CurveLinearColorAtlas' then for _,curve in ipairs(data.curves) do if curve~='' then wanted[#wanted+1]={'CurveLinearColor',curve} end end end
    end
  end
  -- 舊的貼圖項目沒有縮圖與取樣設定：重出一次。
  for _,k in ipairs(keys(entries)) do if entries[k].kind=='texture' and not entries[k].mip_gen then wanted[#wanted+1]={'Texture2D',k};entries[k].file='' end end
  local function has(project,asset)
    local inside=asset:match('^/Game/([^%.]+)')
    return not inside or lfs.attributes(project..'/Content/'..inside..'.uasset')~=nil
  end
  for _,k in ipairs(materials and keys(entries) or {}) do
    local e=entries[k]
    if e.kind=='material' and has(LITE,e.redirects_to or k) and not (except and has(except,e.redirects_to or k)) then
      wanted[#wanted+1]={e.file:find('%.dsi$') and 'MaterialInstanceConstant' or 'Material',k};e.file=''
    end
  end
  local listed={}
  -- 同名不同型別的參數（DSH9080）要改名才寫得出來；格圖節點接了別的座標會被反編譯當真：凍結語料裡的也重出一份。
  local extra={}
  local function twice(base)
    walk(base,function(file)
      if not file:find('%.dss$') then return end
      local text=c.read(base..'/'..file)
      local asset=text:match('Decompiled by DreamShader from (%S+)')
      if asset and not text:find('DSH9080',1,true) then
        -- 格圖參數節點被寫成一般取樣：文字裡看不出來，要看資產有沒有這種節點。
        local cells=asset:find('^/Game/') and text:find('.Sample(',1,true) and not text:find('TextureSampleParameterSubUV',1,true)
        local file=cells and LITE..'/Content/'..asset:match('^/Game/([^%.]+)')..'.uasset'
        if not (file and lfs.attributes(file) and c.read(file):find('MaterialExpressionTextureSampleParameterSubUV',1,true)) then asset=nil end
      end
      if asset and not (entries[asset] and entries[asset].straight) then
        wanted[#wanted+1]={'Material',asset,extra=true}
        if not entries[asset] then extra[asset]=true end
        if entries[asset] then entries[asset].file='' end
      end
    end)
  end
  twice(SHADERS);twice(EXPORT..'/shader')
  -- 後來才反編譯成功的材質，用到的貼圖不在 W5 線的清單裡。
  for _,k in ipairs(keys(entries)) do
    local e=entries[k]
    if e.straight and e.file~='' and lfs.attributes(EXPORT..'/'..e.file) then
      local text=c.read(EXPORT..'/'..e.file)
      for _,pattern in ipairs{'@default (/Game/[%w_/%-]+)','Texture = "(/Game/[^"]+)"'} do
        for path in text:gmatch(pattern) do wanted[#wanted+1]={'Texture2D',path:find('%.[^/]*$') and path or path..'.'..path:match('[^/]+$')} end
      end
    end
  end
  for _,base in ipairs{SHADERS,EXPORT..'/shader'} do
    walk(base,function(file)
      if not file:find('%.dss$') then return end
      for curve in c.read(base..'/'..file):gmatch('UE%.ColorRamp%(.-ColorCurve = "([^"]+:[^"]+)"') do wanted[#wanted+1]={'CurveLinearColor',curve} end
    end)
  end
  for _,row in ipairs(wanted) do
    local class,object=row[1],row[2]
    if listed[object]==nil then
      listed[object]=not row.extra or entries[object]~=nil -- 額外重出的失敗了，還有凍結語料那份
      local kind=KINDS[class]
      if not kind then missing[object]=missing[object] or {asset=object,reason='沒有匯出：類別 '..class}
      elseif class=='SkeletalMesh' and missing[object] and not again then skipped=skipped+1 -- 要顯示卡、得排機器鎖：知道匯不出的不重試
      elseif again or not entries[title(object)] or entries[title(object)].file=='' or not lfs.attributes(EXPORT..'/'..entries[title(object)].file) then
        local folder=FOLDER[kind]
        -- 檔名不能有冒號。
        local path=title(object):gsub(':','__'):match('^[^%.]+'):gsub('^/Game/',''):gsub('^/','')
        -- 網格不分給多個編輯器：匯出器先寫進同一個暫存檔。
        local slot=class=='SkeletalMesh' and SKELETAL or not one and (kind=='texture' or kind=='material') and n%2+2 or 1
        n=n+1
        table.insert(jobs[slot],table.concat({kind,object,folder[1]..'/'..path..(class=='MaterialInstanceConstant' and '.dsi' or folder[2])},'\t'))
      else skipped=skipped+1 end
    end
  end
  local run={}
  for slot,rows in ipairs(jobs) do
    if #rows>0 then
      c.write(WORK..'/list-assets'..slot..'.txt',table.concat(rows,'\n')..'\n')
      os.remove(WORK..'/list-assets'..slot..'.txt.jsonl')
      run[#run+1]={'assets'..slot,'-Assets',EXPORT}
    end
  end
  print(('要匯出 %d 個，已有 %d 個'):format(n,skipped))
  local last=run[#run]
  local skeletal=last and last[1]=='assets'..SKELETAL and table.remove(run) or nil
  local bad=#run>0 and editors(run) or 0
  if skeletal then
    skeletal.gpu=true;run[#run+1]=skeletal
    bad=math.max(bad,editors{skeletal})
  end
  local fresh={}
  for _,job in ipairs(run) do
    local file=WORK..'/list-'..job[1]..'.txt.jsonl'
    if lfs.attributes(file) then
      for line in c.read(file):gmatch('[^\n]+') do
        local e=json.decode(line)
        local asked=title(e.asked);e.asked=nil
        if asked:find(':',1,true) then e.asset=asked end
        if e.file and extra[asked] and not e.renamed and not e.sub_images then
          os.remove(EXPORT..'/'..e.file) -- 和凍結語料那份相同
        elseif e.file then
          -- 轉址的資產照清單問的名字登記，讀取端才找得到。
          if e.asset~=asked then e.redirects_to=e.asset end
          e.asset=asked
          if e.kind=='material' then e.straight=true end
          entries[asked]=e;missing[asked]=nil;fresh[#fresh+1]=e
        else missing[asked]={asset=asked,reason=e.reason};entries[asked]=nil end
      end
    else bad=1 end
  end
  local files={};for i,e in ipairs(fresh) do files[i]='omoba_art/alice/export/'..e.file end
  local sums=hashes(files)
  for i,e in ipairs(fresh) do e.sha256=assert(sums[files[i]],'沒有雜湊：'..files[i]) end
  local out={schema='omfre.corpus-export.v1',entries={},missing={}}
  for _,k in ipairs(keys(entries)) do out.entries[#out.entries+1]=entries[k] end
  -- 清單不再要的（別條線自己做掉了）就不必再列原因。
  for _,k in ipairs(keys(missing)) do if listed[k] then out.missing[#out.missing+1]=missing[k] end end
  c.write(manifest,encode(out,'',2)..'\n')
  local reasons={}
  for _,e in ipairs(out.missing) do reasons[e.reason]=(reasons[e.reason] or 0)+1 end
  print(('manifest：%d 個檔、沒有匯出 %d 個'):format(#out.entries,#out.missing))
  for _,k in ipairs(keys(reasons)) do print(('  %d  %s'):format(reasons[k],k)) end
  return bad
end

-- 材質函式的輸入沒接時用什麼：圖裡的預覽接腳可以接節點（例如時間），反編譯只寫成數字並警告 DSH9071。
-- 這裡把那些節點單獨反編譯成運算式，寫回函式本體的宣告；其餘文字不動。做不到的列在 defaults-left.tsv。
local function escape(text) return (text:gsub('%%','%%%%')) end
-- --in-place：直接改語料的材質文字（每一支都在原位），不寫 alice/export。
local function defaults()
  local in_place=arg[2]=='--in-place'
  local EXPORT=in_place and SHADERS:gsub('/DShader$','') or EXPORT
  local place={}
  local source,order,seen={},{},{}
  for _,base in ipairs(in_place and {SHADERS} or {SHADERS,EXPORT..'/shader'}) do
    walk(base,function(file)
      if not file:find('%.dss$') then return end
      local text=c.read(base..'/'..file)
      local asset=text:match('Decompiled by DreamShader from (%S+)')
      -- 材質也有 export，唯一的參數是 inout material m。
      if asset and text:find('\nexport [%w_]+ '..asset:match('([^%.]+)$'):gsub('%p','%%%0')..'%(') and not text:find('\nexport void [%w_]+%(inout material m%)') then
        if not seen[asset] then seen[asset]=true;order[#order+1]=asset end
        source[asset]=text;place[asset]=file
      end
      -- 只有宣告、沒有本體的函式（多半是引擎的）也要查。
      local path
      for line in text:gmatch('[^\r\n]+') do
        path=line:match('^/// @asset (/%S+)') or path
        if line:find('^extern ') and path then
          local full=path:find('%.[^/]*$') and path or path..'.'..path:match('[^/]+$')
          if not seen[full] then seen[full]=true;order[#order+1]=full end
        end
        if not line:find('^///') then path=nil end
      end
    end)
  end
  table.sort(order)
  local here,there={},{}
  for _,asset in ipairs(order) do
    local path=asset:match('^/Game/([^%.]+)')
    table.insert((not path or lfs.attributes(LITE..'/Content/'..path..'.uasset')) and here or there,asset)
  end
  local jobs={}
  for name,list in pairs{previews=here,['previews-old']=there} do
    c.write(WORK..'/list-'..name..'.txt',table.concat(list,'\n')..'\n')
    c.write(WORK..'/list-'..name..'.txt.jsonl','')
    if #list>0 then jobs[#jobs+1]={name,'-Previews',shell=name=='previews-old' and 'shell-old' or nil} end
  end
  local bad=editors(jobs)
  local left,asked,changed,table_of={},{},{},{}
  local results={}
  for _,name in ipairs{'previews','previews-old'} do
    for line in c.read(WORK..'/list-'..name..'.txt.jsonl'):gmatch('[^\n]+') do local row=json.decode(line);row.from=name;results[#results+1]=row end
  end
  for _,row in ipairs(results) do
    asked[row.asset]=true
    local why=row.reason
    local value
    local width=({FunctionInput_Scalar=1,FunctionInput_Vector2=2,FunctionInput_Vector3=3,FunctionInput_Vector4=4,FunctionInput_StaticBool=1,FunctionInput_Bool=1})[row.type]
    if not row.used then why='這個輸入必須接，預覽值不當預設'
    elseif row.value then
      if width then
        local parts={}
        for i=1,width do local text=('%.7g'):format(row.value[i]);parts[i]=text:find('[%.en]') and text or text..'.0' end
        value=width==1 and parts[1] or 'float'..width..'('..table.concat(parts,', ')..')'
      else why='沒有數字預設：'..row.type end
    elseif not why then
      local text=c.read(WORK..'/graph-'..row.from..'/'..row.file):gsub('\r','')
      local head,body=text:match('^(.-)\nexport [^\n]*%(([^\n]*)%)\n{\n')
      local statements=text:match('\nexport [^\n]*\n{\n(.-)\n}')
      value=statements and statements:match('^%s*return ([^;]*);%s*$')
      if head:find('\nextern ',1,true) then why='用到別的材質函式'
      elseif body~='' then why='用到別的輸入'
      elseif not value then why='不只一條運算式'
      else
        value=value:gsub('^UE%.StaticBool%(Value = (%a+)%)$','%1'):gsub('^UE%.StaticBool%(%)$','false')
        -- 預設值會搬到呼叫端解讀，那裡沒有這個參數：先寫它的值。實例改了這個參數時會不同，所以另外列出來。
        for name,number in head:gmatch('\nuniform [%w_]+ ([%w_]+) = ([^;]+);') do
          local count
          value,count=value:gsub('%f[%w_]'..name..'%f[^%w_]',escape(number))
          if count>0 then left[#left+1]={row.asset,row.input,'預設是材質參數 '..name..'，已寫成 '..number} end
        end
        if head:find('\nuniform ',1,true) and value:find('uniform',1,true) then why='參數寫不成值' end
      end
    end
    table_of[row.asset]=table_of[row.asset] or {}
    table_of[row.asset][row.input]={used=row.used,value=value,reason=why}
    local text=source[row.asset]
    if row.value and why or not text then
      -- 必須接的輸入沒接在 UE 裡就是錯誤，太多了，只寫進 input-defaults.json。
    elseif why then left[#left+1]={row.asset,row.input,why}
    else
      local name=row.input:gsub('[^%w_]','_')
      local short=row.asset:match('([^%.]+)$')
      -- 宣告那一行：export 型別 名稱(參數…)
      local from,to=text:find('\nexport [%w_]+ '..short..'%b()')
      local head=from and text:sub(from,to)
      local at,stop=nil,nil
      if head then at,stop=head:find('[%(, ][%w_]+ '..name..' = ') end
      -- 原本沒寫預設的：補一個。
      if row.value and at then goto done end -- 反編譯寫過的數字已經是對的
      if head and not at then
        local e=select(2,head:find('[%(, ][%w_]+ '..name..'%f[,%)]'))
        if e and head:sub(1,e):match('(%w+) [%w_]+ [%w_]+$')~='out' then head=head:sub(1,e)..' = '..head:sub(e+1);at,stop=e,e+3 end
      end
      if not at then left[#left+1]={row.asset,row.input,head and '宣告裡沒有這個輸入的預設' or '找不到宣告'}
      else
        -- 舊的預設值到同一層的逗號或結尾為止。
        local depth,i=0,stop+1
        while true do
          local ch=head:sub(i,i)
          if ch=='(' then depth=depth+1 elseif ch==')' then if depth==0 then break end;depth=depth-1 elseif ch==',' and depth==0 then break end
          i=i+1
        end
        head=head:sub(1,stop)..value..head:sub(i)
        source[row.asset]=text:sub(1,from-1)..head..text:sub(to+1)
        if source[row.asset]~=text then changed[row.asset]=(changed[row.asset] or 0)+1 end
      end
    end
    ::done::
  end
  c.write(EXPORT..'/input-defaults.json',encode({schema='omfre.input-defaults.v1',functions=table_of},'',3)..'\n')
  local files,rows,n={},{},0
  if in_place then for _,asset in ipairs(keys(changed)) do c.write(SHADERS..'/'..place[asset],source[asset]);rows[#rows+1]=asset;n=n+changed[asset] end;goto report end
  do
  local manifest=json.decode(c.read(EXPORT..'/manifest.json'))
  local entries={}
  for _,e in ipairs(manifest.entries) do entries[e.asset]=e end
  for _,asset in ipairs(keys(changed)) do
    local file='shader/'..asset:match('^[^%.]+'):gsub('^/Game/',''):gsub('^/','')..'.dss'
    c.write(EXPORT..'/'..file,source[asset])
    entries[asset]=entries[asset] or {kind='material',asset=asset}
    entries[asset].file=file
    files[#files+1]='omoba_art/alice/export/'..file;rows[#rows+1]=asset;n=n+changed[asset]
  end
  local sums=hashes(files)
  for i,asset in ipairs(rows) do entries[asset].sha256=assert(sums[files[i]]) end
  manifest.entries={}
  for _,k in ipairs(keys(entries)) do manifest.entries[#manifest.entries+1]=entries[k] end
  c.write(EXPORT..'/manifest.json',encode(manifest,'',2)..'\n')
  end
  ::report::
  local lines={}
  for _,row in ipairs(left) do lines[#lines+1]=table.concat(row,'\t') end
  table.sort(lines)
  c.write(EXPORT..'/defaults-left.tsv',table.concat(lines,'\n')..'\n')
  print(('函式 %d 支，改好 %d 支、%d 個輸入；defaults-left.tsv %d 列'):format(#order,#rows,n,#lines))
  return bad
end

-- 靜態網格的插槽（掛點），寫進 manifest 既有的網格項目；FBX 不重匯。
local function sockets()
  local manifest=json.decode(c.read(EXPORT..'/manifest.json'))
  local entries,rows={},{}
  for _,e in ipairs(manifest.entries) do
    if e.kind=='model' then entries[e.asset]=e;rows[#rows+1]='sockets\t'..e.asset..'\t-' end
  end
  c.write(WORK..'/list-sockets.txt',table.concat(rows,'\n')..'\n')
  os.remove(WORK..'/list-sockets.txt.jsonl')
  local bad=editors{{'sockets','-Assets',WORK..'/sockets'}}
  local seen,with,total=0,0,0
  for line in c.read(WORK..'/list-sockets.txt.jsonl'):gmatch('[^\n]+') do
    local row=json.decode(line)
    assert(not row.reason,row.asked..'：'..tostring(row.reason))
    entries[row.asked].sockets=row.sockets
    seen=seen+1
    if row.sockets then with=with+1;total=total+#row.sockets end
  end
  assert(seen==#rows,'沒有跑完，manifest 不動')
  c.write(EXPORT..'/manifest.json',encode(manifest,'',2)..'\n')
  print(('網格 %d 個，有插槽的 %d 個、共 %d 個插槽'):format(seen,with,total))
  return bad
end

-- 每個特效在 UE 裡實際的樣子：統計、軌跡、照片。引擎要有顯示卡才肯啟動特效，所以每批拿一次機器鎖。
-- 做法與 omoba 919 個的基準相同（omfre/docs/spec/ue-dump-requirements.md 第 3、4 節），差別見 ALICE-export.md。
-- 可以隨時中斷再接著跑：有輸出的跳過，跑到一半崩潰的那個記在 failed.tsv。
local BASELINE=c.path('omfre/target/baseline/alice/effects')
-- 同機還有別人在跑：最多兩個編輯器，一次 10 個特效就重開，每個最多 32 GB。
local PARALLEL,EACH,MEMORY=2,10,32
local function effects()
  local BASELINE,flags,original,PARALLEL=BASELINE,{'-Stats','-Pictures'},false,PARALLEL
  local only,limit,sound,retry,again_list,width=nil,math.huge,false,false,nil,nil
  for i=2,#arg do
    if arg[i]=='--only' then only=arg[i+1] elseif arg[i]=='--limit' then limit=assert(tonumber(arg[i+1])) elseif arg[i]=='--sound' then sound=true elseif arg[i]=='--retry' then retry=true
    elseif arg[i]=='--list' then again_list={};for line in c.read(arg[i+1]):gmatch('[^\r\n]+') do local name,wide=line:match('^([^\t]+)\t?(.*)$');again_list[name]=wide~='' and tonumber(wide) or true end
    -- 對照用，寫到旁邊的資料夾，不動基準：GPU 發射器照原樣跑；或讓 CPU 讀得到向量場。
    elseif arg[i]=='--gpu' then BASELINE=BASELINE..'-gpu';flags={'-Pictures','-KeepGpu'}
    elseif arg[i]=='--fields' then BASELINE=BASELINE..'-fields';flags[#flags+1]='-Fields'
    -- 基準的兩個錯都修掉（向量場讀到 0、屬性被引擎裁掉）；只需要跑改成 CPU 的特效。
    elseif arg[i]=='--fixed' then BASELINE=BASELINE..'-fixed';flags={'-Stats','-Pictures','-Fields','-Untrimmed'}
    -- 正式基準：拍反編譯前的原始資產。重建的複本有些掉了設定，不能當基準。
    -- 名單照舊寫語料裡的名稱。
    elseif arg[i]=='--original' then original=true;BASELINE=BASELINE..'-source';flags[#flags+1]='-Original';flags[#flags+1]='-Fields' -- 發射器改在 CPU 跑，向量場不開 CPU 讀取就讀到 0
    elseif arg[i]=='--probe' then BASELINE=BASELINE..'-probe';flags={'-Stats','-Pictures','-Probe','-Untrimmed'} -- 統計裡放進粒子的全部屬性
    -- 預設值不生粒子的特效：指定 User 參數，例如 cpuspawn:100,gpuspawn:100。用的值寫在統計檔的 user。
    elseif arg[i]=='--floats' then flags[#flags+1]='-UserFloats='..arg[i+1]
    -- 發射器改到 CPU 後，引擎把有用的屬性當成沒人用裁掉的特效：不裁切。名單在 effects-fixed/affected.tsv。
    elseif arg[i]=='--untrimmed' then flags[#flags+1]='-Untrimmed'
    elseif arg[i]=='--one' then PARALLEL=1 -- 同機還有別的編輯器：只開一個
    elseif arg[i]=='--width' then width=assert(tonumber(arg[i+1])) end
  end
  flags[#flags+1]='-MemoryGB='..MEMORY
  local started=os.time()
  -- 指定名單時只有這次跑出來的才算：崩潰後沒輪到的才會接著跑。
  local function exists(name) local at=lfs.attributes(BASELINE..'/images/'..name..'.json','modification');return at and (not again_list or at>=started) end
  local ledger=BASELINE..'/failed.tsv'
  local again={} -- 偶爾第一次啟動不了：再試一次才算失敗
  local failed={}
  if lfs.attributes(ledger) then for line in c.read(ledger):gmatch('[^\n]+') do local name,why=line:match('^(.-)\t(.*)$');failed[name]=why end end
  if retry then for name,why in pairs(failed) do if why~='needs sound' then failed[name]=nil end end end
  if sound then for name,why in pairs(failed) do if why=='needs sound' or why:find('ACCESS_VIOLATION',1,true) then failed[name]=nil end end end
  local all={}
  walk(CORPUS,function(file)
    if not file:find('%.dfs$') then return end
    local text=c.read(CORPUS..'/'..file)
    local name=assert(text:match('\nSystem%(Name%s*=%s*"([^"]+)"') or text:match('^System%(Name%s*=%s*"([^"]+)"'),'沒有 System：'..file)
    all[#all+1]={name,(text:find('Engine%.Owner%.Velocity') or text:find('Engine%.Owner%.Position') or text:find('SpawnPerUnit@',1,true)) and 'AC' or 'A'}
  end)
  if original then
    -- 只有文字、沒有原始資產的示範不拍（使用者 2026-12-24 決定移出語料）。
    local real={}
    for _,row in ipairs(all) do local name,n=row[1]:gsub('^Decompiled/','');if n==1 then real[#real+1]={name,row[2]} end end
    all=real
    local names={};for name,wide in pairs(again_list or {}) do names[name:gsub('^Decompiled/','')]=wide end
    again_list=again_list and names
  end
  table.sort(all,function(a,b) return a[1]<b[1] end)
  ::round::
  local todo={}
  for _,row in ipairs(all) do
    if #todo<limit and (not again_list or again_list[row[1]]) and not exists(row[1]) and not failed[row[1]] and (not only or row[1]:find(only,1,true)) then todo[#todo+1]=row end
  end
  print(('語料 %d 個，要跑 %d 個'):format(#all,#todo))
  local size=PARALLEL*EACH
  for from=1,#todo,size do
    local jobs={}
    for n=1,PARALLEL do
      local rows={}
      for i=from+n-1,math.min(from+size-1,#todo),PARALLEL do
        rows[#rows+1]='/Game/'..todo[i][1]..'.'..todo[i][1]:match('[^/]+$')..'\t'..todo[i][2]..(type((again_list or {})[todo[i][1]])=='number' and '\t\t'..again_list[todo[i][1]] or width and '\t\t'..width or '')
      end
      if #rows>0 then
        local name='effects'..n
        c.write(WORK..'/list-'..name..'.txt',table.concat(rows,'\n')..'\n')
        jobs[#jobs+1]={name,flags,BASELINE,gpu=true,sound=sound,timeout=1700}
      end
    end
    editors(jobs)
    for _,job in ipairs(jobs) do
      local log=c.read(WORK..'/graph-'..job[1]..'.log')
      local ended=log:find('OM_FRE_GRAPH done',1,true)
      local last
      for path in log:gmatch('OM_FRE_EXPORT begin (%S+)') do last=path:match('^/Game/(.-)%.') end
      for why,row in log:gmatch('Error: OM_FRE_EXPORT ([%a ]-) (/Game/[^%s]+)') do
        local name=row:match('^/Game/(.-)%.')
        if (why=='no instance' or why=='not ready') and not again[name] then again[name]=1 else failed[name]=why end
      end
      if not ended and last and not exists(last) then
        if not again[last] then again[last]=1 else failed[last]='編輯器中斷：'..(log:match('Assertion failed: ([^\r\n]*)') or log:match('Fatal error: ([^\r\n]*)') or log:match('Unhandled Exception: ([^\r\n]*)') or '沒有錯誤訊息'):sub(1,160) end
      end
    end
    local lines={};for _,k in ipairs(keys(failed)) do lines[#lines+1]=k..'\t'..failed[k] end
    c.write(ledger,table.concat(lines,'\n')..(#lines>0 and '\n' or ''))
    print(('  %d / %d'):format(math.min(from+size-1,#todo),#todo))
  end
  -- 崩潰的編輯器後面沒輪到的，和要再試的，接著跑。
  if limit==math.huge and #todo>0 then goto round end
  local have,bad=0,0
  for _,row in ipairs(all) do if exists(row[1]) then have=have+1 elseif failed[row[1]] then bad=bad+1 end end
  print(('有輸出 %d、失敗 %d、還沒跑 %d'):format(have,bad,#all-have-bad))
  return have==#all and 0 or 1
end

-- 語料裡 Component 渲染器生成的專案藍圖：元件、和預設不同的屬性、時間軸曲線、事件圖。
local function blueprints()
  local set={}
  walk(CORPUS,function(file)
    if file:match('%.dfs$') then
      for line in c.read(CORPUS..'/'..file):gmatch('[^\r\n]+') do
        if line:find('ComponentType',1,true) or line:find('TemplateComponent',1,true) then for path in line:gmatch('(/Game/[%w_/]+%.[%w_]+)_C%f[^%w_]') do set[path]=true end end
      end
    end
  end)
  c.write(WORK..'/list-blueprints.txt',table.concat(keys(set),'\n')..'\n')
  local bad=editors{{'blueprints','-Blueprints'}}
  walk(WORK..'/graph-blueprints',function(file) c.write(OUT..'/../blueprints/'..file,c.read(WORK..'/graph-blueprints/'..file)) end)
  return bad
end

local cache={}
local function load(path)
  if not cache[path] then
    local file
    for _,name in ipairs{'custom','engine'} do local f=WORK..'/graph-'..name..path..'.json';if lfs.attributes(f) then file=f break end end
    cache[path]=json.decode(c.read(assert(file,'沒有匯出這支腳本：'..path)))
  end
  return cache[path]
end

local function type_name(ue,enums)
  if ue:match('^NiagaraDataInterface') then return 'DI<'..ue:sub(21)..'>' end
  return graph.dfx_types[ue] or (enums[ue] and 'enum') or ({NiagaraSpawnInfo=1,NiagaraRandInfo=1,MeshTriCoordinate=1})[ue] and ue or 'UE<'..ue..'>'
end

-- 矩陣與結構的數字攤平成一列，和 modules-all.json 相同。
local function flat(value)
  if type(value)~='table' or value==json.null then return value end
  local out={}
  local function add(v) if type(v)=='table' then for _,x in ipairs(v) do add(x) end else out[#out+1]=v end end
  add(value);return out
end

local function interface(path,aliases,counts)
  local file=load(path)
  local enums,values={},{}
  for _,e in ipairs(file.enums) do
    enums[e.name]=e
    values[e.name]={};for _,row in ipairs(e.entries) do values[e.name][row[1]]=row[2] end
  end
  local out={name=path:match('[^/]+$'),path=path,kind=file.usage=='DynamicInput' and 'dynamicInput' or file.usage=='Function' and 'function' or 'module',exposedVersion=file.exposed,aliases=aliases or {},versions={}}
  for _,v in ipairs(file.versions) do
    local row={version=v.version,output=json.null,stacks=v.stacks,inputs={},variables={}}
    if file.usage=='DynamicInput' then
      for _,n in ipairs(v.nodes) do if n.class=='NiagaraNodeOutput' then for _,pin in ipairs(n.pins) do if pin.category~='Misc' and pin.type~='NiagaraParameterMap' then row.output=enums[pin.type] and 'enum:'..pin.type or type_name(pin.type,enums) end end end end
      assert(row.output~=json.null,path..' 沒有輸出型別')
      counts.outputs=counts.outputs+1
    end
    local defaults=graph.defaults(load,path,v.version,json)
    local function default_of(x)
      if x.switch_default then
        if values[x.type] then return {kind='enum',value=assert(values[x.type][x.switch_default] or tostring(x.switch_default))} end
        return {kind='literal',value=x.type=='NiagaraBool' and x.switch_default~=0 or x.type~='NiagaraBool' and x.switch_default}
      end
      if x.default_binding then return {kind='link',value=x.default_binding} end
      if x.type:match('^NiagaraDataInterface') then
        for _,d in ipairs(defaults[x.name..'|'..x.type] or {}) do if d.interface then return {kind='dataInterface',value=d.interface.properties} end end
        return {kind='none'}
      end
      local seen,found={},{}
      for _,d in ipairs(defaults[x.name..'|'..x.type] or {}) do
        local one
        if d.hlsl~=nil then
          if d.statements then one={kind='statements',value=d.statements} elseif not d.hlsl then print('  算不出預設值：'..path..'.'..x.name..'：'..tostring(d.why));one={kind='none'} elseif d.link then one={kind='link',value=d.link} else one={kind='expression',value=d.hlsl} end
        elseif d.pin.value==nil or d.pin.value==json.null then one={kind='none'}
        else one={kind=values[x.type] and 'enum' or 'literal',value=flat(d.pin.value)} end
        local key=json.encode(one)
        if not seen[key] then seen[key]=true;found[#found+1]=one end
      end
      if #found==0 then return {kind='none'} end
      if #found==1 then return found[1] end
      return {kind='differsByUse',value=found}
    end
    local function condition(w) return w and {{input=(w.input:gsub('^Module%.','')),equals=w.values}} or json.null end
    for _,x in ipairs(v.variables) do
      if x.switch_default or x.name:match('^Module%.') then
        local d=default_of(x)
        counts[d.kind]=(counts[d.kind] or 0)+1
        row.inputs[#row.inputs+1]={name=(x.name:gsub('^Module%.','')),type=type_name(x.type,enums),enum=enums[x.type] and x.type or json.null,staticSwitch=x.switch_default~=nil,
          default=d,visibleWhen=condition(x.visible_condition),editWhen=condition(x.edit_condition),description=x.description or json.null}
      else
        row.variables[#row.variables+1]={name=x.name,type=type_name(x.type,enums),default=default_of(x),required=x.default_mode=='FailIfPreviouslyNotSet' or nil}
      end
    end
    out.versions[#out.versions+1]=row
  end
  return out,enums
end

-- 一層一層縮排、鍵依字母排序；模組輸入每筆一行。
function encode(value,indent,depth)
  if type(value)~='table' or value==json.null or depth==0 then return json.encode(value) end
  local inner=indent..'  '
  if #value>0 or next(value)==nil then
    if #value==0 then return '[]' end
    local rows={};for i,v in ipairs(value) do rows[i]=inner..encode(v,inner,depth-1) end
    return '[\n'..table.concat(rows,',\n')..'\n'..indent..']'
  end
  local rows={}
  for i,k in ipairs(keys(value)) do rows[i]=inner..json.encode(k)..': '..encode(value[k],inner,depth-1) end
  return '{\n'..table.concat(rows,',\n')..'\n'..indent..'}'
end

local function modules()
  for _,name in ipairs{'custom','engine'} do
    local real,aliases={},{}
    for line in c.read(WORK..'/graph-'..name..'/index.tsv'):gmatch('[^\n]+') do
      local asked,is=line:match('^([^%.]+)%.[^\t]*\t([^%.]+)%.')
      real[is]=true
      if asked~=is then aliases[is]=aliases[is] or {};table.insert(aliases[is],asked) end
    end
    local list,enums,counts={},{},{outputs=0}
    local text,index,failed,alias_count={},{},{},0
    for _,path in ipairs(keys(real)) do
      local row,used=interface(path,aliases[path],counts)
      alias_count=alias_count+#row.aliases
      for _,e in pairs(used) do enums[e.name]=e end
      list[#list+1]=row
      -- 自訂模組只有一個版本；引擎模組每個版本各一檔，檔名帶版本。
      for _,v in ipairs(row.versions) do
        local ok,out=pcall(graph.convert,load,path,v.version,json)
        if ok then
          local needs=keys(out.needs)
          local file='hlsl'..path..(name=='engine' and '@'..v.version or '')..'.hlsl'
          c.write(OUT..'/'..file,out.text..'\n')
          v.hlsl={file=file,singleExpression=row.kind=='dynamicInput' and out.single or nil,needs=needs,names=next(out.names) and out.names or nil,attributes={}}
          for attribute,ty in pairs(out.attributes) do v.hlsl.attributes[attribute]=type_name(ty,used) end
          if not next(v.hlsl.attributes) then v.hlsl.attributes=nil end
          counts.hlsl=(counts.hlsl or 0)+1
        else failed[#failed+1]=path..'@'..v.version..'：'..tostring(out) end
      end
    end
    local enum_rows={}
    for _,key in ipairs(keys(enums)) do
      local entries={};for i,e in ipairs(enums[key].entries) do entries[i]={value=e[1],internal=e[2],display=e[3]} end
      enum_rows[#enum_rows+1]={name=key,path=enums[key].path:match('^[^%.]+'),entries=entries}
    end
    c.write(OUT..'/modules-'..name..'.json',encode({schema=1,modules=list,enums=enum_rows},'',6)..'\n')
    print(('%s：%d 支、別名 %d、動態輸入版本 %d（都有輸出型別）；預設值 literal %d、enum %d、link %d、expression %d、differsByUse %d、dataInterface %d、statements %d、none %d；HLSL %d、失敗 %d'):format(
      name,#list,alias_count,counts.outputs,counts.literal or 0,counts.enum or 0,counts.link or 0,counts.expression or 0,counts.differsByUse or 0,counts.dataInterface or 0,counts.statements or 0,counts.none or 0,counts.hlsl or 0,#failed))
    for _,line in ipairs(failed) do print('  '..line) end
  end
  return 0
end

local commands={build=build,graphs=graphs,modules=modules,blueprints=blueprints,assets=assets,
  effects=effects,defaults=defaults,sockets=sockets,translations=translations,mirrors=mirrors,switches=switches}
os.exit((assert(commands[arg[1]],'用法見檔頭：build、graphs、modules、blueprints、assets、effects、defaults、sockets、translations、mirrors、switches')() or 0)==0 and 0 or 1)
