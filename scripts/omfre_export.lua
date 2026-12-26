-- omfre 匯出入口：把 omfue 的內容寫成不綁 Unreal 的檔案，並產生匯出清單。格式見 omfre/docs/spec/export-manifest.md。
--
--   tools\lua\lua.exe scripts\omfre_export.lua facts [refs|registry|units|scene-main]…  引用、資產登錄、單位定義、設定表、場景（要開編輯器）；沒寫名稱就全部
--   tools\lua\lua.exe scripts\omfre_export.lua assets [--only 字串] [--batch N] [--again]
--                                                         只有 UE 才有的動畫、模型、貼圖；已有的跳過，--again 全部重做
--   tools\lua\lua.exe scripts\omfre_export.lua manifest   產生 omfre/target/export/manifest.json
--   tools\lua\lua.exe scripts\omfre_export.lua check      引用完整性、雜湊、格式中立性；有問題 exit 1
--   tools\lua\lua.exe scripts\omfre_export.lua compare A B  兩個匯出目錄逐位元組比對
--   tools\lua\lua.exe scripts\omfre_export.lua stamp DIR 說明 on|off|none [用途]（中文用 @UTF-8檔）  UE 基準批次的 manifest.json（版本、commit、貼圖串流、雜湊）
--
-- 共用選項：--out DIR（預設 omfre/target/export）、--binaries DIR（用既有影子專案的 DLL）。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local c=require('omfre_export_common')
local lfs=require('lfs')
local json,p,hash=c.bootstrap.lib('json'),c.bootstrap.lib('path'),c.bootstrap.lib('hash')

local command=table.remove(arg,1)
local options,rest={},{}
do
  local i=1
  while i<=#arg do
    local name=arg[i]:match('^%-%-(.+)$')
    if name=='again' then options.again=true
    elseif name then i=i+1;options[name]=assert(arg[i],'--'..name..' 缺少值')
    else rest[#rest+1]=arg[i] end
    i=i+1
  end
end
local OUT=options.out and (p.absolute(options.out):gsub('\\','/')) or c.path(c.OUT)
local SCENES={{'main','/Game/Map/Main'}}

local function walk(dir,visit,prefix)
  prefix=prefix or ''
  local names={}
  for name in lfs.dir(dir) do if name~='.' and name~='..' then names[#names+1]=name end end
  table.sort(names)
  for _,name in ipairs(names) do
    local full=dir..'/'..name
    if lfs.attributes(full,'mode')=='directory' then walk(full,visit,prefix..name..'/') else visit(prefix..name,full) end
  end
end
local function lines(file) return c.read(file):gmatch('[^\r\n]+') end
local function split(line) local out={};for v in (line..'\t'):gmatch('([^\t]*)\t') do out[#out+1]=v end;return out end
local function package_of(object) return (object:gsub('%.[^/]*$','')) end
local function sorted(map) local out={};for k in pairs(map) do out[#out+1]=k end;table.sort(out);return out end

-- 一批檔案的 SHA-256（路徑相對主 repo）；任何一個檔讀不到就整批失敗。
local function hashes(files)
  local full,out={},{}
  for i,file in ipairs(files) do full[i]=c.root..'/'..file end
  for i,digest in ipairs(hash.sha256_many(full)) do out[files[i]]=digest end
  return out
end

local function run(label,mode,out,extra)
  local args={'-run=OmFreExport','-Mode='..mode,'-Out='..out}
  for _,v in ipairs(extra or {}) do args[#args+1]=v end
  local log=c.path('omfre/target/export-log/'..label..'.log')
  local code=c.commandlet{label=label,args=args,log=log,timeout=1500,binaries=options.binaries}
  if code~=0 then
    for line in lines(log) do if line:find('OM_FRE_EXPORT',1,true) and line:find('Error',1,true) then io.stderr:write(line,'\n') end end
  end
  return code
end

-- ---- 事實檔 ------------------------------------------------------------------------------------------------------

local function facts()
  local bad,only=0,{}
  for _,name in ipairs(rest) do only[name]=true end
  local function want(name) return next(only)==nil or only[name] end
  for _,row in ipairs{{'refs','refs',OUT..'/facts/refs.tsv'},{'registry','registry',OUT..'/facts/registry.tsv'},{'units','units',OUT..'/data/units'}} do
    if want(row[1]) and run(row[1],row[2],row[3])~=0 then bad=bad+1 end
  end
  for _,scene in ipairs(SCENES) do
    if want('scene-'..scene[1]) and run('scene-'..scene[1],'scene',OUT..'/data/scenes/'..scene[1]..'.json',{'-Map='..scene[2]})~=0 then bad=bad+1 end
  end
  return bad
end

-- 套件路徑 → 登錄列。
local function read_registry()
  local rows={}
  for line in lines(OUT..'/facts/registry.tsv') do
    local v=split(line)
    local depends={};for d in v[4]:gmatch('[^|]+') do depends[#depends+1]=d end
    local from=v[3]:match('^([^|*]+)') or ''
    -- 由程式複製的貼圖沿用原資產的相對路徑，但資料夾深度變了，前面會多出 ../；檔案仍在 SourceArt。
    local real=from:match('^%.%./.-(SourceArt/.+)$')
    if real and p.is_file(c.root..'/omfue/'..real) then from=real end
    rows[package_of(v[1])]={object=v[1],class=v[2],source=from,depends=depends}
  end
  return rows
end

-- 套件路徑 → 文字來源（.dfs、.dss、.dsi）。
local function text_sources()
  local out={}
  for _,root in ipairs{'DFX','DShader'} do
    walk(c.root..'/omfue/'..root,function(relative)
      local stem,extension=relative:match('^(.*)%.(%w+)$')
      if extension=='dfs' or extension=='dss' or extension=='dsi' then out['/Game/'..stem]='omfue/'..root..'/'..relative end
    end)
  end
  return out
end

-- omfre 自己換上的變身與召喚物模型（om-world 的 stand_in.rs），動作沿用赤鬼那一組、換成自己骨架的版本。
-- Unreal 的內容沒有引用它們，所以要另外列；還沒匯入 Unreal 的先略過。
local FORM_BASE='jungle_oni'
-- 已匯入、om-world 還沒寫進去的新人形，先匯出才能接；值是動作名稱的一段，只收那幾支（商人站在店裡，只要待機）。
local NEW_FORMS={jungle_strategist='',jungle_kabukimono='',jungle_pirate_captain='',minion_samurai='',summon_water_spirit='',npc_merchant='_Armature_Idle_Loop'}
local function forms(registry)
  local out={}
  for name in c.read(c.root..'/client/crates/om-world/src/stand_in.rs'):gmatch('"([%l%d_]+)",%s*%d+%.%d+%)') do
    if registry[('/Game/Omoba/Characters/TripoV1/%s/%s'):format(name,name)] then out[name]=true end
  end
  for name in pairs(NEW_FORMS) do if registry[('/Game/Omoba/Characters/TripoV1/%s/%s'):format(name,name)] then out[name]=true end end
  return sorted(out)
end

-- 從內容目錄（單位、cue 等類別預設值）與特效文字出發，沿相依找到執行期會用到的每個資產。
local function closure(registry)
  local from,queue={},{}
  local function add(object,by)
    local key=package_of(object)
    if from[key]==nil then from[key]=by;queue[#queue+1]=key end
  end
  for line in lines(OUT..'/facts/refs.tsv') do local v=split(line);add(v[3],v[1]..'.'..v[2]) end
  -- 程式裡寫死的路徑：字串是某個資產，或寫成「套件.物件」的完整形式。資料夾與組字串用的片段不算。
  for _,root in ipairs{'Source','Plugins/OmRuntime/Source/OmRuntime'} do
    walk(c.root..'/omfue/'..root,function(relative)
      if not relative:find('%.cpp$') and not relative:find('%.h$') then return end
      local text=c.read(c.root..'/omfue/'..root..'/'..relative)
      for object in text:gmatch('"(/Game/[%w_/%.]+)"') do
        if registry[package_of(object)] or object:find('%.[%w_]+$') then add(object,root..'/'..relative) end
      end
    end)
  end
  for _,name in ipairs(forms(registry)) do add(('/Game/Omoba/Characters/TripoV1/%s/%s'):format(name,name),'omfre stand_in.rs') end
  -- 依名稱走，每次記下的引用者才相同。
  for _,key in ipairs(sorted(registry)) do if registry[key].class=='NiagaraSystem' then add(key,'DFX') end end
  -- 地圖景物的路徑是程式用代號組出來的，上面掃不到：小物的模型（OmMapScenery.cpp 的 PropModels），
  -- 以及每個景物模型的共用材質 MI_、MI_map_（擺設）、MI_canopy_（樹）（AOmWorldBridgeActor::ResolveSceneArt）。
  -- 同資料夾的 SM_ 是 UE 由來源模型加細節層級產生的副本，不匯出。
  local scenery='omfue/Plugins/OmRuntime/Source/OmRuntime/Private/OmMapScenery.cpp'
  local models=assert(c.read(c.root..'/'..scenery):match('PropModels%[%]%s*=%s*(%b{})'),'找不到 PropModels：'..scenery)
  local props=0
  for id in models:gmatch('TEXT%("([%w_]+)"%)') do props=props+1;add(('/Game/Omoba/Structures/TripoStaticV1/%s/%s'):format(id,id),scenery) end
  assert(props>0,'PropModels 是空的：'..scenery)
  -- 戰國風的建築、泉水與商店：模型代號寫在 AOmWorldBridgeActor 裡（TEXT("<名稱>_sengoku")），材質是 MI_team_<代號>_<隊伍>。
  local bridge='omfue/Plugins/OmRuntime/Source/OmGenerated/Private/OmWorldBridgeActor.cpp'
  local dressed,ids=0,{}
  for id in c.read(c.root..'/'..bridge):gmatch('TEXT%("([%l%d_]+_sengoku)"%)') do
    if not ids[id] then
      ids[id]=true;dressed=dressed+1;add(('/Game/Omoba/Structures/TripoStaticV1/%s/%s'):format(id,id),bridge)
      for _,team in ipairs{'ally','enemy','plain'} do add('/Game/Omoba/Structures/TripoStaticShared/MI_team_'..id..'_'..team,bridge) end
    end
  end
  assert(dressed>0,'找不到戰國風建築的模型代號：'..bridge)
  for _,key in ipairs(sorted(from)) do
    local id=key:match('^/Game/Omoba/Structures/TripoStaticV1/([^/]+)/[^/]+$')
    for _,prefix in ipairs(id and {'MI_','MI_map_','MI_canopy_'} or {}) do
      local shared='/Game/Omoba/Structures/TripoStaticShared/'..prefix..id
      if registry[shared] then add(shared,key) end
    end
  end
  local at=1
  while queue[at] do
    local key=queue[at];at=at+1
    local row=registry[key]
    -- 動畫的相依是壓縮設定與預覽網格，介面藍圖由 om-ui 重寫，執行期都用不到。
    if row and row.class~='AnimSequence' and row.class~='WidgetBlueprint' then for _,d in ipairs(row.depends) do add(d,key) end end
  end
  return from
end

-- 這些類別只在編輯器或邏輯裡有意義，不是素材。
local LOGIC={Blueprint=true,WidgetBlueprint=true,AnimBlueprint=true,IKRigDefinition=true,IKRetargeter=true,PhysicsAsset=true,World=true}

local function clip_id(object)
  local folder,name=object:match('/([^/]+)/([^/%.]+)%.[^/]*$')
  if name:sub(1,#folder+1)==folder..'_' then name=name:sub(#folder+2) end
  return 'anim/'..folder..'/'..name
end

-- 只有 UE 有的資產。回傳 { {kind, object, mesh, id, file}, … }，依 id 排序。
local function engine_only(registry,from,texts,textures)
  local mesh_of={}
  for line in lines(OUT..'/facts/refs.tsv') do
    local v=split(line)
    if v[2]=='NativeMeshAsset' then mesh_of[v[1]]=v[3] elseif v[2]=='NativeMountAsset' then mesh_of[v[1]..'#mount']=v[3] end
  end
  local clips,out={},{}
  for line in lines(OUT..'/facts/refs.tsv') do
    local v=split(line)
    local mount=v[2]:find('^NativeMountAnimations')
    if mount or v[2]:find('^NativeAnimations') then
      local mesh=mesh_of[v[1]..(mount and '#mount' or '')] or ''
      -- 多個單位共用同一片時，用與動畫同資料夾名的模型，否則用排序第一個。
      local old=clips[v[3]]
      local folder=v[3]:match('/([^/]+)/[^/]+$')
      local function better(a,b) local x,y=a:find('/'..folder..'/',1,true)~=nil,b:find('/'..folder..'/',1,true)~=nil;if x~=y then return x end;return a<b end
      if mesh~='' and (not old or better(mesh,old)) then clips[v[3]]=mesh elseif not old then clips[v[3]]='' end
    end
  end
  local copies={}
  for _,name in ipairs(forms(registry)) do
    for object,mesh in pairs(clips) do
      if object:find('/TripoRetargetV1/'..FORM_BASE..'/',1,true) and object:find(NEW_FORMS[name] or '',1,true) then
        local copy=object:gsub(FORM_BASE,name)
        assert(registry[package_of(copy)],'重定向的動作不在登錄表裡：'..copy)
        copies[copy]=mesh:gsub(FORM_BASE,name)
      end
    end
  end
  for object,mesh in pairs(copies) do clips[object]=mesh end
  for object,mesh in pairs(clips) do out[#out+1]={'animation',object,mesh,clip_id(object),clip_id(object)..'.fbx'} end
  for key in pairs(from) do
    local row=registry[key]
    if row and row.source=='' and not texts[key] and not textures[key] then
      local name=key:match('[^/]+$')
      if row.class=='StaticMesh' or row.class=='SkeletalMesh' then out[#out+1]={'model',row.object,'','model/ue_export/'..name,'model/'..name..'.fbx'}
      elseif row.class=='Texture2D' then out[#out+1]={'texture',row.object,'','tex/ue_export/'..name,'tex/'..name..'.png'} end
    end
  end
  table.sort(out,function(a,b) return a[4]<b[4] end)
  local seen={}
  for _,row in ipairs(out) do assert(not seen[row[4]],'兩個資產得到相同的名稱：'..row[4]);seen[row[4]]=true end
  return out
end

local function effect_textures()
  local out={}
  for _,row in ipairs(require('fx_family').image_assets(c.root)) do
    local source_file=row.source:gsub('\\','/'):gsub('^'..c.root:gsub('%p','%%%0')..'/','')
    if not p.is_file(c.root..'/'..source_file) and p.is_file(c.root..'/omfue/'..source_file) then source_file='omfue/'..source_file end
    out['/Game/'..row.asset:match('^Content/(.*)%.uasset$')]=source_file
  end
  return out
end

local function gather()
  local g={registry=read_registry(),texts=text_sources(),textures=effect_textures()}
  g.from=closure(g.registry)
  g.engine_only=engine_only(g.registry,g.from,g.texts,g.textures)
  return g
end

-- ---- 匯出 --------------------------------------------------------------------------------------------------------

local function assets()
  local g=gather()
  local wanted={}
  for _,row in ipairs(g.engine_only) do
    local done=p.is_file(OUT..'/'..row[5]) and (row[1]~='animation' or p.is_file(OUT..'/'..row[5]:gsub('%.fbx$','.json')))
    if (not options.only or row[4]:find(options.only,1,true)) and (options.again or not done) then wanted[#wanted+1]=row end
  end
  local size=tonumber(options.batch or 200)
  local bad,batches=0,math.ceil(#wanted/size)
  print(('[omfre-export] 要匯出 %d 個，分 %d 批'):format(#wanted,batches))
  for n=1,batches do
    local rows={}
    for i=(n-1)*size+1,math.min(n*size,#wanted) do rows[#rows+1]=table.concat({wanted[i][1],wanted[i][2],wanted[i][3],wanted[i][5]},'\t') end
    local list=c.path(('omfre/target/export-log/assets-%d.list'):format(n))
    c.write(list,table.concat(rows,'\n')..'\n')
    if run('assets-'..n,'assets',OUT,{'-List='..list})~=0 then bad=bad+1 end
  end
  return bad
end

-- ---- 清單 --------------------------------------------------------------------------------------------------------

local function manifest()
  local g=gather()
  local entries,missing,absent,builtin,by_file={},{},{},{},{}
  local function entry(kind,file)
    local e=by_file[file]
    if not e then
      e={kind=kind,file=file,aliases={},bytes=lfs.attributes(c.root..'/'..file,'size')}
      by_file[file]=e;entries[#entries+1]=e
    end
    return e
  end
  local function alias(e,object) e.aliases[#e.aliases+1]=object end
  local base=OUT:sub(#c.root+2)
  local exported={}
  for _,row in ipairs(g.engine_only) do
    exported[package_of(row[2])]=true
    local file=base..'/'..row[5]
    if p.is_file(c.root..'/'..file) then
      local e=entry(row[1],file)
      e.id=row[4];alias(e,row[2])
      if row[1]=='animation' then
        local side=file:gsub('%.fbx$','.json')
        e.sidecar={file=side}
        local mesh=g.registry[package_of(row[3])]
        if mesh and mesh.source~='' then e.model='omfue/'..mesh.source end
      elseif row[1]=='model' then
        e.slots=json.decode(c.read(c.root..'/'..file:gsub('%.fbx$','.json'))).slots
      end
    else missing[#missing+1]={asset=row[2],reason='還沒匯出',referencedBy=g.from[package_of(row[2])]} end
  end
  local KINDS={StaticMesh='model',SkeletalMesh='model',Texture2D='texture',SoundWave='audio',AnimSequence='animation'}
  for _,key in ipairs(sorted(g.from)) do
    local row=g.registry[key]
    if exported[key] then
    elseif not row then
      if key:find('^/Game/') then absent[#absent+1]={asset=key,referencedBy=g.from[key]}
      elseif not key:find('^/Niagara/Enums/') and not key:find('^/Niagara/Modules/') and not key:find('^/Niagara/DynamicInputs/') and not key:find('^/Niagara/Functions/') then
        builtin[#builtin+1]={asset=key,referencedBy=g.from[key]}
      end
    elseif LOGIC[row.class] then
    elseif g.texts[key] then alias(entry(g.texts[key]:find('%.dfs$') and 'effect' or 'material',g.texts[key]),row.object)
    elseif g.textures[key] then alias(entry('texture',g.textures[key]),row.object)
    elseif row.class=='Skeleton' then
      -- 骨架就在模型檔裡。
      local by=g.registry[g.from[key]]
      if by and by.source~='' then alias(entry('model','omfue/'..by.source),row.object)
      else missing[#missing+1]={asset=row.object,reason='找不到帶這副骨架的模型',referencedBy=g.from[key]} end
    elseif row.class=='Material' or row.class=='MaterialInstanceConstant' then
      -- FBX 匯入時順帶建立的材質：內容就是模型檔裡同名的材質槽。
      local by=g.registry[g.from[key]]
      if by and KINDS[by.class]=='model' and by.source~='' then
        local e=entry('model','omfue/'..by.source)
        e.materials=e.materials or {};e.materials[row.object]=key:match('[^/]+$')
      else missing[#missing+1]={asset=row.object,reason='材質沒有文字來源',referencedBy=g.from[key]} end
    elseif KINDS[row.class] then
      local file='omfue/'..row.source
      local id,variant=file:match('/character%-recolor/([^/]+)/[^/]+_basecolor_([^/_]+)%.png$')
      local base_model
      for _,set in ipairs{'Characters/TripoV1','Structures/TripoStaticV1'} do
        local f=id and ('omfue/SourceArt/%s/%s/%s.fbx'):format(set,id,id)
        if f and p.is_file(c.root..'/'..f) then base_model=f end
      end
      local outer=file:match('^(.*)/[^/]+%.fbm/[^/]+$')
      if p.is_file(c.root..'/'..file) then alias(entry(KINDS[row.class],file),row.object)
      elseif base_model then
        -- 隊伍換色：由模型資料夾 manifest.json 的規則算出來，沒有自己的來源檔。
        local e=entry('model',base_model)
        e.recolors=e.recolors or {};e.recolors[row.object]=variant
      elseif outer and p.is_file(file:match('^(.*)%.fbm/')and c.root..'/'..file:match('^(.*)%.fbm/')..'.fbx' or '') then
        -- 貼圖內嵌在 FBX 裡。
        local e=entry('model',file:match('^(.*)%.fbm/')..'.fbx')
        e.embedded=e.embedded or {};e.embedded[row.object]=file:match('[^/]+$')
      else missing[#missing+1]={asset=row.object,reason='匯入來源不存在：'..file,referencedBy=g.from[key]} end
    else missing[#missing+1]={asset=row.object,reason='沒有處理的類別 '..row.class,referencedBy=g.from[key]} end
  end
  -- 有來源檔、沒有匯入 Unreal 的靜態模型（只有 omfre 用）：補上同樣寫法的資產路徑，內容與覆寫檔才指得到。
  local statics='omfue/SourceArt/Structures/TripoStaticV1'
  local ids={}
  for id in lfs.dir(c.root..'/'..statics) do if p.is_file(('%s/%s/%s/%s.fbx'):format(c.root,statics,id,id)) then ids[#ids+1]=id end end
  table.sort(ids)
  for _,id in ipairs(ids) do
    local key=('/Game/Omoba/Structures/TripoStaticV1/%s/%s'):format(id,id)
    if not g.registry[key] then alias(entry('model',('%s/%s/%s.fbx'):format(statics,id,id)),key..'.'..id) end
  end
  for _,folder in ipairs{'data'} do
    if p.is_directory(OUT..'/'..folder) then
      walk(OUT..'/'..folder,function(relative) entry('data',base..'/'..folder..'/'..relative).id=folder..'/'..relative end)
    end
  end
  local files={}
  for _,e in ipairs(entries) do files[#files+1]=e.file;if e.sidecar then files[#files+1]=e.sidecar.file end end
  local digest=hashes(files)
  for _,e in ipairs(entries) do table.sort(e.aliases);e.sha256=digest[e.file];if e.sidecar then e.sidecar.sha256=digest[e.sidecar.file] end end
  table.sort(entries,function(a,b) return a.file<b.file end)
  local text={}
  local function rows(list) local out={};for i,v in ipairs(list) do out[i]='    '..json.encode(v) end;return table.concat(out,',\n') end
  text[#text+1]='{\n  "schema": "omfre.export-manifest.v1",\n  "root": "主 repo 根目錄",\n  "entries": [\n'..rows(entries)..'\n  ],\n'
  text[#text+1]='  "builtin": [\n'..rows(builtin)..'\n  ],\n  "absent": [\n'..rows(absent)..'\n  ],\n  "missing": [\n'..rows(missing)..'\n  ]\n}\n'
  c.write(OUT..'/manifest.json',table.concat(text))
  local count={}
  for _,e in ipairs(entries) do count[e.kind]=(count[e.kind] or 0)+1 end
  for _,k in ipairs(sorted(count)) do print(k,count[k]) end
  print('builtin',#builtin);print('absent',#absent);print('missing',#missing)
  return 0
end

-- ---- 檢查 --------------------------------------------------------------------------------------------------------

local function check()
  local m=json.decode(c.read(OUT..'/manifest.json'))
  local bad=0
  local function fail(...) bad=bad+1;io.stderr:write('[omfre-export] 不合格：',table.concat({...},' '),'\n') end
  local known,ids={},{}
  local files={}
  for _,e in ipairs(m.entries) do
    for _,part in ipairs{e,e.sidecar or nil} do if p.is_file(c.root..'/'..part.file) then files[#files+1]=part.file else fail('檔案不見了',part.file) end end
  end
  local digest=hashes(files)
  for _,e in ipairs(m.entries) do
    if e.id then if ids[e.id] then fail('名稱重複',e.id) end;ids[e.id]=true end
    for _,a in ipairs(e.aliases) do local k=package_of(a):lower();if known[k] then fail('別名重複',a) end;known[k]=true end
    for a in pairs(e.materials or {}) do known[package_of(a):lower()]=true end
    for a in pairs(e.embedded or {}) do known[package_of(a):lower()]=true end
    for a in pairs(e.recolors or {}) do known[package_of(a):lower()]=true end
    if digest[e.file]~=e.sha256 or e.sidecar and digest[e.sidecar.file]~=e.sidecar.sha256 then fail('內容和清單不同',e.file) end
  end
  for _,list in ipairs{m.builtin,m.absent} do for _,e in ipairs(list) do known[e.asset:lower()]=true end end
  -- 引用完整性：每個從內容目錄直接引用的資產。
  local missed=0
  for line in lines(OUT..'/facts/refs.tsv') do
    local v=split(line)
    if not known[package_of(v[3]):lower()] then missed=missed+1;fail('清單裡沒有',v[3],'←',v[1]..'.'..v[2]) end
  end
  for _,e in ipairs(m.missing) do fail(e.reason,e.asset,'←',e.referencedBy) end
  -- 格式中立：我們寫的資料檔不能有 UE 的序列化文字。
  for _,e in ipairs(m.entries) do
    if e.kind=='data' or e.sidecar then
      local file=e.sidecar and e.sidecar.file or e.file
      local text=c.read(c.root..'/'..file)
      for _,mark in ipairs{'NSLOCTEXT','INVTEXT','/Script/','Class\'','"("'} do if text:find(mark,1,true) then fail('含 UE 專用文字 '..mark,file) end end
    end
  end
  -- 清單裡還沒提交到 omfue 的檔：可能是別的 session 改到一半（泉水曾因此混進新模型配舊貼圖）。只提醒，不算不合格。
  local listed,effects,pending={},0,{}
  for _,e in ipairs(m.entries) do listed[e.file]=true end
  local handle=assert(io.popen('git -C "'..c.root..'/omfue" -c core.quotepath=off status --porcelain -uall'))
  for line in handle:lines() do
    local file='omfue/'..line:sub(4):gsub('\r$','')
    if listed[file] then if file:find('^omfue/DFX/') or file:find('^omfue/DShader/Omoba/VFX/') or file:find('^omfue/SourceArt/CueReferences/') then effects=effects+1 else pending[#pending+1]=file end end
  end
  assert(handle:close(),'讀不到 omfue 的 git 狀態')
  table.sort(pending)
  if effects+#pending>0 then print(('[omfre-export] 提醒：還沒提交到 omfue 的有 特效 %d 項、其他 %d 項'):format(effects,#pending)) end
  for _,file in ipairs(pending) do print('[omfre-export] 還沒提交：'..file) end
  print(('[omfre-export] 檢查 %d 項，引用遺漏 %d，不合格 %d'):format(#m.entries,missed,bad))
  return bad
end

local function compare(a,b)
  local left,right,bad,count={},{},0,0
  walk(a,function(name) left[name]=true end);walk(b,function(name) right[name]=true end)
  for _,name in ipairs(sorted(left)) do
    count=count+1
    if not right[name] then bad=bad+1;print('只在 A',name)
    elseif c.read(a..'/'..name)~=c.read(b..'/'..name) then bad=bad+1;print('不同',name) end
  end
  for _,name in ipairs(sorted(right)) do if not left[name] then bad=bad+1;print('只在 B',name) end end
  print(('[omfre-export] 比對 %d 個檔案，%d 個不同'):format(count,bad))
  return bad
end

-- UE 基準的批次紀錄：引擎版本、omfue 狀態、指令、時間、每個檔的雜湊。寫成 <dir>/manifest.json。
-- Windows 把命令列參數轉成系統編碼，中文說明請寫在 UTF-8 檔裡，用 @檔案 傳入。
local function note(text)
  if text and text:sub(1,1)=='@' then text=(c.read(text:sub(2)):gsub('%s+$','')) end
  assert(not text or utf8.len(text),'說明不是 UTF-8：中文請寫進檔案，用 @檔案 傳入')
  return text
end
local function stamp(dir,command,streaming,use)
  command,use=note(command),note(use)
  assert(streaming=='on' or streaming=='off' or streaming=='none','貼圖串流要填 on、off 或 none（沒有畫面）')
  local files={}
  local from=assert(dir:match('^'..c.root:gsub('%p','%%%0')..'/(.+)$') or (not dir:find(':') and dir),'要在主 repo 裡面')
  walk(c.root..'/'..from,function(name) if name~='manifest.json' then files[#files+1]=from..'/'..name end end)
  table.sort(files)
  local digest=hashes(files)
  local function git(...) local handle=assert(io.popen('git -C "'..c.root..'/omfue" '..table.concat({...},' ')));local text=handle:read('a');handle:close();return text end
  local version=json.decode(c.read(c.bootstrap.lib('platform').ue_root()..'/Engine/Build/Build.version'))
  local dirty=0;for _ in git('status --porcelain --untracked-files=no'):gmatch('[^\n]+') do dirty=dirty+1 end
  local rows={}
  for i,file in ipairs(files) do rows[i]='    '..json.encode{file=file:sub(#from+2),bytes=lfs.attributes(c.root..'/'..file,'size'),sha256=digest[file]} end
  c.write(c.root..'/'..from..'/manifest.json',('{\n  "schema": "omfre.ue-dump.v1",\n  "engine": "%d.%d.%d-%d",\n  "omfueCommit": "%s",\n  "omfueModifiedFiles": %d,\n  "command": %s,\n  "textureStreaming": "%s",\n  "use": %s,\n  "time": "%s",\n  "files": [\n%s\n  ]\n}\n'):format(
    version.MajorVersion,version.MinorVersion,version.PatchVersion,version.Changelist,git('rev-parse HEAD'):match('%x+'),dirty,json.encode(command),streaming,json.encode(use or '基準'),os.date('!%Y-%m-%dT%H:%M:%SZ'),table.concat(rows,',\n')))
  print(('[omfre-export] %s/manifest.json：%d 個檔'):format(from,#files))
  return 0
end

local COMMANDS={stamp=function() return stamp(assert(rest[1],'缺少目錄'),assert(rest[2],'缺少指令說明'),rest[3],rest[4]) end,facts=facts,assets=assets,manifest=manifest,check=check,compare=function() return compare(assert(rest[1]),assert(rest[2])) end}
local bad=assert(COMMANDS[command],'用法：omfre_export.lua facts|assets|manifest|check|compare|stamp')()
if bad>0 then error(('omfre_export %s：%d 項失敗'):format(command,bad),0) end
