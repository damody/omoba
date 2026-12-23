-- ALICE 特效的 UE 匯出：Niagara 模組與動態輸入的介面、圖與 HLSL。格式見 omfre/docs/spec/export-niagara-graph.md。
--
--   tools\lua\lua.exe scripts\omfre_export_alice.lua build            編匯出外掛、搭空殼專案（只有外掛改過才要）
--   tools\lua\lua.exe scripts\omfre_export_alice.lua graphs           兩份清單 → 原始圖（開兩個無畫面的編輯器，約半分鐘）
--   tools\lua\lua.exe scripts\omfre_export_alice.lua modules          原始圖 → 介面表與 HLSL（不用編輯器）
--
--   tools\lua\lua.exe scripts\omfre_export_alice.lua blueprints       Component 渲染器生成的專案藍圖做什麼
--   tools\lua\lua.exe scripts\omfre_export_alice.lua assets [--again]   W5 線要的貼圖、網格、曲線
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
local LITE=os.getenv('OMFRE_ALICE_PROJECT') or 'D:/ALICE_VFXLite'
local WORK=c.path('omfre/target/alice-export')
local OUT=c.path('omfre/target/baseline/alice/modules')
local PLUGIN=c.path('omfre/tools/ue-fx-graph/OmFreGraph')
local CORPUS=c.path('omoba_art/frozen/alice-12a5f648/DFX')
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
  "Plugins": [ { "Name": "Niagara", "Enabled": true }, { "Name": "ChaosNiagara", "Enabled": true }, { "Name": "GameplayCameras", "Enabled": true }, { "Name": "EngineCameras", "Enabled": true }, { "Name": "OmFreGraph", "Enabled": true } ] }
]]

local function build()
  local host,shell=WORK..'/build',WORK..'/shell'
  c.write(host..'/GraphHost.uproject',PROJECT);c.write(shell..'/GraphHost.uproject',PROJECT)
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
  walk(LITE..'/Config',function(file) c.write(shell..'/Config/'..file,c.read(LITE..'/Config/'..file)) end)
  if not lfs.attributes(shell..'/Content') then b.lib('host').call('junction_create',{link=p.join(shell,'Content'),target=p.join(LITE,'Content')}) end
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
    local _,editor=process.spawn_owned(UE..'/Engine/Binaries/Win64/UnrealEditor-Cmd.exe',{WORK..'/shell/GraphHost.uproject','-run=OmFreGraph',
      '-List='..WORK..'/list-'..name..'.txt','-Out='..(job[3] or WORK..'/graph-'..name),job[2] or '-Graphs','-unattended','-nop4','-nosplash','-nopause','-NoSound',job.gpu and '-AllowCommandletRendering' or '-nullrhi','-abslog='..log},
      {cwd=WORK..'/shell',stdout=log..'.stdout',stderr=log..'.stderr'})
    if lock then lock:attach(editor,'unreal-export') end
    running[#running+1]={name,editor,log}
  end
  local bad=0
  for _,row in ipairs(running) do
    if not process.wait_owned(row[2],600000) then process.stop_owned(row[2]) end
    local line=(c.read(row[3]):match('OM_FRE_GRAPH done[^\r\n]*')) or '沒有跑完，見 '..row[3]
    print(row[1]..'：'..line)
    if not line:find('failed 0',1,true) then bad=1 end
  end
  return bad
end
local function graphs() lists();return editors{{'custom'},{'engine'}} end

-- W5 線要的資產：omoba_art/baseline/alice/assets/export-request.tsv 裡的貼圖、網格、曲線、材質參數集、向量場。
-- 格式見 omfre/docs/spec/corpus-package.md 第 2 節。已在 manifest.json 裡、檔案也在的跳過；加 --again 全部重做。
local EXPORT=c.path('omoba_art/alice/export')
local KINDS={Texture2D='texture',StaticMesh='model',SkeletalMesh='model',CurveLinearColor='data',CurveFloat='data',CurveVector='data',CurveLinearColorAtlas='data',
  MaterialParameterCollection='data',VectorFieldStatic='data',['?']='data'}
local FOLDER={texture={'tex','.png'},model={'model','.fbx'},data={'data','.json'}}
-- 編輯器 1：靜態網格與資料；2、3：貼圖；4：骨架網格（引擎的匯出程式一定要有顯示卡）。
local SKELETAL=4

local function hashes(files)
  local running={}
  for n=1,8 do
    local mine={};for i=n,#files,8 do mine[#mine+1]=files[i] end
    if #mine>0 then
      local list=WORK..'/hash-'..n
      c.write(list,table.concat(mine,'\n')..'\n')
      local _,handle=process.spawn_owned(platform.lua_executable,{c.root..'/scripts/omfre_export.lua','hash',list,list..'.out'},{cwd=c.root,stdout=list..'.log',stderr=list..'.err'})
      running[#running+1]={handle,list}
    end
  end
  local out={}
  for _,row in ipairs(running) do
    assert(process.wait_owned(row[1],600000),'雜湊逾時')
    for line in c.read(row[2]..'.out'):gmatch('[^\n]+') do local file,sum=line:match('^(.*)\t(%x+)$');out[file]=sum end
  end
  return out
end

local function assets()
  local again=arg[2]=='--again'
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
  for line in c.read(c.path('omoba_art/baseline/alice/assets/export-request.tsv')):gmatch('[^\r\n]+') do
    local class,asset=line:match('^[^\t]*\t([^\t]*)\t%d+\t([^\t]+)')
    if class then
      local object=asset:find('%.[^/]*$') and asset or asset..'.'..asset:match('[^/]+$')
      local kind=KINDS[class]
      if not kind then missing[object]=missing[object] or {asset=object,reason='沒有匯出：類別 '..class}
      elseif again or not entries[object] or not lfs.attributes(EXPORT..'/'..entries[object].file) then
        local folder=FOLDER[kind]
        local path=object:match('^[^%.]+'):gsub('^/Game/',''):gsub('^/','')
        -- 網格不分給多個編輯器：匯出器先寫進同一個暫存檔。
        local slot=class=='SkeletalMesh' and SKELETAL or kind=='texture' and n%2+2 or 1
        n=n+1
        table.insert(jobs[slot],table.concat({kind,object,folder[1]..'/'..path..folder[2]},'\t'))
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
        local asked=e.asked;e.asked=nil
        if e.file then
          -- 轉址的資產照清單問的名字登記，讀取端才找得到。
          if e.asset~=asked then e.redirects_to=e.asset end
          e.asset=asked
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
  for _,k in ipairs(keys(missing)) do out.missing[#out.missing+1]=missing[k] end
  c.write(manifest,encode(out,'',2)..'\n')
  local reasons={}
  for _,e in ipairs(out.missing) do reasons[e.reason]=(reasons[e.reason] or 0)+1 end
  print(('manifest：%d 個檔、沒有匯出 %d 個'):format(#out.entries,#out.missing))
  for _,k in ipairs(keys(reasons)) do print(('  %d  %s'):format(reasons[k],k)) end
  return bad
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

local commands={build=build,graphs=graphs,modules=modules,blueprints=blueprints,assets=assets}
os.exit((assert(commands[arg[1]],'用法見檔頭：build、graphs、modules、blueprints、assets')() or 0)==0 and 0 or 1)
