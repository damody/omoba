-- 特效一條龍的 omfre 版：文字 → 檢視器出圖 → 套件 → 展示錄影 → 比對圖與報告，全程不開 UE。
-- 對應 fx_pipeline.lua（UE 版，繼續保留給還在用 UE 編輯器的流程）；cue 的判定、報告、錄影編碼都沿用它與 record_hero_spotlight.lua。
--
--   tools\lua\lua.exe scripts\omfre_fx.lua --hero 英雄 [選項]          正式特效，一位英雄
--   tools\lua\lua.exe scripts\omfre_fx.lua --item 道具[,道具…] [--attack 秒] [選項]
--   tools\lua\lua.exe scripts\omfre_fx.lua --draft 試做檔.lua [選項]   試做特效，不碰正式內容
--   tools\lua\lua.exe scripts\omfre_fx.lua … --view [系統]             開檢視器循環播放；存檔就重新載入
--
-- 選項：
--   --steps text,shots,pack,record,sheet,report   只跑其中幾步，預設全部（sheet 只有試做有）
--   --out 資料夾          預設 omfre/target/fx/<名稱>/
--   --before 資料夾       試做比對用的舊版錄影，預設 omfre/target/spotlight/<英雄>/
--   --no-build            不重建 omoba-fx、fx-overlay、後端與 om-client，用現有的（過期時啟動會拒絕）
--   --max-seconds N       錄影上限，預設 300（含啟動，不含排隊等鎖）
--   --run 資料夾          record 步驟不錄，改把已經錄完的這一局重新編碼
--
-- 各步：
--   text    正式：fx_gen --write、fx_gen_test、fx_family --apply --text-only（不匯入 UE）、fx_family --ini
--           試做：只寫到輸出資料夾的 corpus/
--   shots   omoba-fx batch：每個系統灰底、黑底各六個時刻；有光源的多一張受光地板。圖在 shots/
--   pack    正式：omfre_pipeline.lua pack check windows
--           試做：把試做的文字、材質、貼圖疊進套件的副本 game/，指定的正式系統在那份副本裡改播試做的
--   record  英雄：omfre_run_spotlight.lua；道具：item_spotlight.lua＋omfre_run_split.lua。排 live_match 鎖
--   sheet   試做：舊版、新版、參考三方並排，1:1 裁切，左舊右新的示範影片。圖在 sheet/
--   report  fx-report.md
--
-- 試做檔的寫法見 client/crates/om-cue/examples/drafts/tsubame.lua。系統名用 NS_draft_ 開頭；自己的材質實例寫在
-- instances，引用時叫 gen_draft_<名稱>；自己的貼圖寫在 textures（<名稱>=PNG 路徑），引用時叫 T_fx_draft_<名稱>。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json=b.lib('path'),b.lib('process'),b.lib('json')
local lfs=require('lfs')
FX_PIPELINE_AS_MODULE=true
local pipeline=require('fx_pipeline')
local client=require('omfre_run_client')
local M={}

M.STEPS={'text','shots','pack','record','sheet','report'}
M.DRAFT='Omoba/VFX/Draft'
M.LOCK_WAIT=7200 -- 等 live_match 鎖的秒數
local OMFRE=path.join(b.root,'omfre')
local LUA=b.lib('platform').lua_executable
local FONT='omfre/target/tools/noto-cjk/regular.otf'

function M.options(args)
  local options={steps={},max_seconds=300}
  local i=1
  local function value() i=i+1;return (assert(args[i],args[i-1]..' 缺少值')) end
  while i<=#args do
    local name=args[i]
    if name=='--hero' then options.hero=value()
    elseif name=='--item' then options.items={};for id in value():gmatch('[^,]+') do options.items[#options.items+1]=id end
    elseif name=='--draft' then options.draft=value()
    elseif name=='--attack' then options.attack=value()
    elseif name=='--out' then options.out=value()
    elseif name=='--before' then options.before=value()
    elseif name=='--run' then options.run=value()
    elseif name=='--max-seconds' then options.max_seconds=assert(math.tointeger(tonumber(value())),'--max-seconds 要是整數')
    elseif name=='--no-build' then options.no_build=true
    elseif name=='--view' then
      options.view=true
      if args[i+1] and args[i+1]:sub(1,2)~='--' then options.system=value() end
    elseif name=='--steps' then
      for step in value():gmatch('[^,]+') do
        local known=false
        for _,each in ipairs(M.STEPS) do known=known or each==step end
        assert(known,'沒有這一步：'..step)
        options.steps[step]=true
      end
    else error('不認得的參數：'..name,0) end
    i=i+1
  end
  local subjects=(options.hero and 1 or 0)+(options.items and 1 or 0)+(options.draft and 1 or 0)
  assert(subjects==1,'--hero、--item、--draft 要給一個，也只能給一個')
  if not next(options.steps) then for _,step in ipairs(M.STEPS) do options.steps[step]=true end end
  return options
end

-- 讀試做檔並檢查名稱，不讓它蓋到正式內容。
function M.load_draft(file)
  local draft=assert(loadfile(path.absolute(file,b.root)))()
  assert(type(draft.id)=='string' and draft.id:match('^[%w_]+$'),'試做檔要有英數字的 id')
  for _,name in ipairs{'title','hero','ability','cue'} do assert(type(draft[name])=='string','試做檔缺 '..name) end
  for official,trial in pairs(draft.replaces or {}) do
    assert(official:match('^NS_') and trial:match('^NS_draft_'),'replaces 要寫成 正式系統=NS_draft_…：'..official)
  end
  return draft
end

-- 試做檔 → {相對路徑=內容}。和 fx_gen 用同一套積木與同一個亮度上限，只是改放到試做資料夾。
function M.draft_files(draft)
  local gen,L,hdr=require('fx_gen'),require('fx_gen.lib'),require('fx_gen.hdr_check')
  local function moved(text)
    text=text:gsub('Omoba/VFX/Gen/MI_gen_draft_([%w_]+)%.MI_gen_draft_',function(name) return M.DRAFT..'/MI_draft_'..name..'.MI_draft_' end)
    return (text:gsub('Omoba/VFX/Gen/MI_gen_draft_',M.DRAFT..'/MI_draft_'))
  end
  local files,systems={},{}
  for name,row in pairs(draft.instances or {}) do
    assert(not path.is_file(path.join(b.root,gen.DSHADER,'MI_gen_draft_'..name..'.dsi')),'正式內容已經有 gen_draft_'..name)
    files['DShader/'..M.DRAFT..'/MI_draft_'..name..'.dsi']=moved(gen.instance_text('draft_'..name,row))
  end
  for _,effect in ipairs(draft.effects) do
    local text=hdr.cap(effect(L))
    local name=assert(text:match('System%(Name="[^"]-/([^/"]+)"'),'特效沒有名稱')
    assert(name:match('^NS_draft_[%w_]+$'),'試做系統要叫 NS_draft_…：'..name)
    text=moved(text):gsub('System%(Name="[^"]+"','System(Name="'..M.DRAFT..'/'..name..'"',1)
    text=text:gsub('^// GENERATED[^\n]*','// 由 scripts/omfre_fx.lua 從試做檔產生；改試做檔，不要改這裡。',1)
    files['DFX/'..M.DRAFT..'/'..name..'.dfs']=text
    systems[#systems+1]=name
  end
  for _,trial in pairs(draft.replaces or {}) do
    assert(files['DFX/'..M.DRAFT..'/'..trial..'.dfs'],'replaces 指到沒有的試做系統 '..trial)
  end
  table.sort(systems)
  return files,systems
end

-- 一個系統的分層：發射器、說明、材質、壽命、數量。從產生出來的文字讀，不會和實際播的不同。
function M.layers(text)
  local rows={}
  local start=text:find('\n    Emitter ',1,true)
  while start do
    local following=text:find('\n    Emitter ',start+1,true)
    local block=text:sub(start,(following or 0)-1)
    rows[#rows+1]={name=block:match('Emitter ([%w_]+)'),comment=block:match('\n%s*// ([^\n]*)') or '',
      material=block:match('LightRenderer') and '光源' or block:match('Material = "[^"]*/([%w_]+)%.') or '—',
      life=(block:match('Lifetime = ([^\n]-),?\n') or '—'):gsub('RandomRangeFloat.-Minimum = ([%d%.]+), Maximum = ([%d%.]+)%)','%1～%2'),
      count=block:match('SpawnCount = (%d+)') or (block:match('SpawnRate%(SpawnRate = ([%d%.]+)') or '—')..'／秒'}
    start=following
  end
  return rows
end

local function run(label,exe,args,options)
  options=options or {}
  print('[omfre-fx] '..label);io.stdout:flush()
  local result=process.run(exe,args,{cwd=options.cwd or b.root,env=options.env,check=false})
  if options.show then io.write(result.stdout or '') end
  if result.exit_code~=0 then
    error(('%s 失敗，exit %d\n%s%s'):format(label,result.exit_code,options.show and '' or (result.stdout or ''):sub(-4000),(result.stderr or ''):sub(-4000)),0)
  end
  return result
end
local function lua(name,...) return run(name:match('([^/]+)%.lua$')..' '..table.concat({...},' '),LUA,{'scripts/'..name,...}) end

local function target() return (select(4,client.take_client_exe({}))) end

-- 建置並回傳 omoba-fx 或 fx-overlay；同一次執行只建一次。
local built={}
local function tool(options,name)
  local overlay=name=='fx-overlay'
  local folder=path.join(target(),'release')
  local exe=path.join(folder,name..'.exe')
  if not options.no_build and not built[name] then
    built[name]=true
    local args={'build','--release','--manifest-path',path.join(b.root,'client','Cargo.toml'),'--target-dir',target(),'-p',
      'nobu-assets','--features',overlay and 'materials' or 'fx','--bin',name}
    run('建置 '..name,'cargo',args)
  end
  assert(path.is_file(exe),'找不到 '..exe..'，請拿掉 --no-build')
  return exe
end

local function mirror(from,to)
  path.mkdir_p(to)
  for name in lfs.dir(from) do
    if name~='.' and name~='..' then
      local source_file,copy=path.join(from,name),path.join(to,name)
      if path.is_directory(source_file) then mirror(source_file,copy)
      elseif name:match('%.ds[si]$') then
        local text=path.read(source_file,true)
        if not path.is_file(copy) or path.read(copy,true)~=text then path.write(copy,text,true,true) end
      end
    end
  end
end

-- 只寫有變的檔，並刪掉上次產生、這次沒有的試做檔（只在輸出資料夾裡）。
local function write_draft(work,draft)
  local corpus=path.join(work.out,'corpus')
  local files,systems=M.draft_files(draft)
  local parts={'DFX/'..M.DRAFT,'DShader/'..M.DRAFT,'Textures'}
  for _,part in ipairs(parts) do
    local folder=path.mkdir_p(path.join(corpus,part))
    for name in lfs.dir(folder) do
      if path.is_file(path.join(folder,name)) and not files[part..'/'..name] and part~='Textures' then assert(os.remove(path.join(folder,name))) end
    end
  end
  -- 材質實例要找得到母材質。
  mirror(path.join(b.root,'omfue','DShader','Omoba','VFX'),path.join(corpus,'DShader','Omoba','VFX'))
  for name,text in pairs(files) do
    local file=path.join(corpus,name)
    if not path.is_file(file) or path.read(file,true)~=text then path.write(file,text,true,true);print('[omfre-fx] 寫入 '..file) end
  end
  for name,file in pairs(draft.textures or {}) do
    path.write(path.join(corpus,'Textures','T_fx_draft_'..name..'.png'),path.read(path.absolute(file,b.root),true),true,true)
  end
  return systems
end

local function reach_arguments(work,args)
  if work.draft and work.draft.reach then args[#args+1]='--reach';args[#args+1]=tostring(work.draft.reach) end
  return args
end

local function shots(work,systems,corpus,folder)
  assert(#systems>0,'這個對象沒有生成的系統可以出圖')
  local out=path.mkdir_p(path.join(work.out,folder))
  local args={'batch'}
  for _,name in ipairs(systems) do args[#args+1]=name end
  for _,value in ipairs{'--repo',b.root,'--engine',OMFRE,'--corpus',corpus,'--body-model','model/tripo_v1/date_masamune','--out',out} do args[#args+1]=value end
  run('omoba-fx batch '..#systems..' 個系統',tool(work.options,'omoba-fx'),reach_arguments(work,args),{show=true})
end

-- cue 用到的生成系統。
local function systems_of(content)
  local rows,found,list=pipeline.rows(path.read(path.join(b.root,pipeline.INI))),{},{}
  for _,cue in ipairs(pipeline.cues(content)) do
    local system=rows[cue.id]
    if system and system:match('^NS_gen_') and not found[system] then found[system]=true;list[#list+1]=system end
  end
  table.sort(list)
  return list
end

local function copy(from,to)
  local input,output=assert(io.open(from,'rb')),assert(io.open(to,'wb'))
  while true do local chunk=input:read(8*1024*1024);if not chunk then break end;assert(output:write(chunk)) end
  input:close();assert(output:close())
end

-- game/ 是試做專用的發佈包形狀：執行檔旁邊有套件，啟動腳本就在原地執行它。om-client 從 -om-root 底下的
-- target/packages 找套件，所以同一份檔案用硬連結放在兩個位置。
local function pack_draft(work,draft)
  local game=path.join(work.out,'game')
  local packages=path.mkdir_p(path.join(game,'target','packages'))
  local file,beside=path.join(packages,client.PACKAGE),path.join(game,client.PACKAGE)
  local args={path.join(OMFRE,'target','packages',client.PACKAGE),path.join(work.out,'corpus'),file}
  for official,trial in pairs(draft.replaces or {}) do args[#args+1]=official..'='..trial end
  if path.exists(beside) then assert(os.remove(beside)) end
  run('疊進套件副本',tool(work.options,'fx-overlay'),args,{show=true})
  assert(lfs.link(file,beside))
  if not work.options.no_build then lua('omfre_run_split.lua','--build-only') end
  copy(select(2,client.take_client_exe({})),path.join(game,'om-client.exe'))
end

local function record_items(work)
  local spotlight=require('record_hero_spotlight')
  local run_root=work.options.run and path.absolute(work.options.run,b.root)
  if not run_root then
    run_root=path.join(work.out,'run-'..os.date('%Y%m%d-%H%M%S'))
    local args={'--items',table.concat(work.options.items,','),'--out',work.out}
    if work.options.attack then args[#args+1]='--attack';args[#args+1]=work.options.attack end
    lua('item_spotlight.lua',table.unpack(args))
    local launch={'--recipe',path.join(work.out,'item-spotlight-recipe.lua'),'--autopilot','spotlight',
      '--spotlight-script',path.join(work.out,'item-spotlight-script.json'),'--resolution','1920x1080','--output',run_root,
      '--wait-live-lock',tostring(M.LOCK_WAIT),'--max-seconds',tostring(work.options.max_seconds)}
    if work.options.no_build then launch[#launch+1]='--no-build' end
    lua('omfre_run_split.lua',table.unpack(launch))
  end
  local name=work.out:match('([^/\\]+)$')
  local report=spotlight.encode({output=path.parent(work.out),fps=30,ffmpeg=spotlight.default_ffmpeg(),max_seconds=work.options.max_seconds},name,run_root)
  print('[omfre-fx] 影片 '..report.video)
end

local function record_hero(work,hero)
  local args={'--hero',hero,'--output',work.out,'--max-seconds',tostring(work.options.max_seconds)}
  if work.options.run then args[#args+1]='--encode-only';args[#args+1]='--run';args[#args+1]=work.options.run
  elseif work.draft then
    local game=path.join(work.out,'game')
    for _,value in ipairs{'--client-exe',path.join(game,'om-client.exe'),'--client-arg','-om-root='..game} do args[#args+1]=value end
  end
  if work.options.no_build and not work.options.run then args[#args+1]='--no-build' end
  lua('omfre_fx.lua','--spotlight-child',table.unpack(args))
end

-- 一次錄影：逐格時刻、事件、cue 第一次播放在錄影裡的秒數。
function M.session(folder,ability,cue)
  local spotlight=require('record_hero_spotlight')
  local report=json.read(path.join(folder,'spotlight.json'))
  local seat=path.join(report.run,'p1')
  local slot
  for _,row in ipairs(json.read(path.join(folder,'spotlight-script.json')).slots) do if row.id==ability then slot=row.slot end end
  assert(slot,'錄影裡沒有技能 '..ability)
  local cast,reset
  for _,event in ipairs(spotlight.read_trace(path.join(seat,'autopilot-p1.jsonl'))) do
    if event.event=='spotlight_cast' and event.slot==slot and not cast then cast=event.t end
    if cast and not reset and event.t and event.t>cast and (event.event=='spotlight_reset' or event.event=='spotlight_slot') then reset=event.t end
  end
  local played=M.cue_seconds(path.read(path.join(seat,'ue-p1.log')),cue)
  assert(cast and played,'錄影裡沒有放出 '..ability..' 或沒有播 '..cue..'：'..folder)
  return {report=report,frames=spotlight.read_frames(path.join(seat,'spotlight-frames-p1','frames.jsonl')),
    images=path.join(seat,'spotlight-frames-p1'),cast=cast,finish=reset or cast+4,played=played}
end

-- log 的時間戳換成錄影秒數：錄影從 `OM_SPOTLIGHT recording` 那一行開始。
function M.cue_seconds(log,cue)
  local function clock(line)
    local hour,minute,second,milli=line:match('^%[%d+%.%d+%.%d+%-(%d+)%.(%d+)%.(%d+):(%d+)%]')
    return hour and hour*3600+minute*60+second+milli/1000
  end
  local start
  for line in log:gmatch('[^\r\n]+') do
    if line:find('OM_SPOTLIGHT recording',1,true) then start=clock(line)
    elseif start and line:find(' cue='..cue..' ',1,true) and line:find('OM_CUE ',1,true) then
      local at=clock(line)
      return at and (at-start)%86400
    end
  end
end

local function frame_at(session,seconds)
  local best
  for _,row in ipairs(session.frames) do if not best or math.abs(row.t-seconds)<math.abs(best.t-seconds) then best=row end end
  return path.join(session.images,('frame_%06d.jpg'):format(best.frame)),best
end

-- 相對於 cue 開始的秒數。
M.MOMENTS={0.03,0.07,0.13,0.23,0.4}

local function sheet(work)
  local draft=work.draft
  local ffmpeg=require('record_hero_spotlight').default_ffmpeg()
  local folder=path.mkdir_p(path.join(work.out,'sheet'))
  local before=path.absolute(work.options.before or path.join(OMFRE,'target','spotlight',draft.hero),b.root)
  assert(path.is_file(path.join(before,'spotlight.json')),'沒有舊版錄影可比：'..before..'；先跑 omfre_run_spotlight.lua --hero '..draft.hero..'，或用 --before 指定')
  local sessions={M.session(before,draft.ability,draft.cue),M.session(path.join(work.out,draft.hero),draft.ability,draft.cue)}
  local crop=draft.crop or {640,200,720,540} -- 1920x1080 畫面上的左、上、寬、高
  local function ff(label,args,out)
    local all={'-hide_banner','-loglevel','error','-y'}
    for _,value in ipairs(args) do all[#all+1]=value end
    all[#all+1]=path.join(folder,out)
    run(label,ffmpeg,all)
  end
  local cut=('crop=%d:%d:%d:%d'):format(crop[3],crop[4],crop[1],crop[2])
  local function label(name,text)
    path.write(path.join(folder,name..'.txt'),text,true)
    local file=path.join(folder,name..'.txt'):gsub('\\','/')
    file=file:sub(#b.root+2)
    return ("drawtext=fontfile=%s:textfile=%s:x=8:y=8:fontsize=22:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=6"):format(FONT,file)
  end

  -- 並排：每列一個版本，每欄一個時刻。
  local inputs,filter,rows={},{},{}
  local titles={'舊版','新版'}
  for index,session in ipairs(sessions) do
    local cells={}
    for column,moment in ipairs(M.MOMENTS) do
      local image,row=frame_at(session,session.played+moment)
      inputs[#inputs+1]='-i';inputs[#inputs+1]=image
      local name=('c%d_%d'):format(index,column)
      filter[#filter+1]=('[%d:v]%s,scale=480:-2,%s[%s]'):format(#inputs//2-1,cut,label(name,('%s　命中後 %.2f 秒'):format(titles[index],row.t-session.played)),name)
      cells[#cells+1]='['..name..']'
    end
    filter[#filter+1]=table.concat(cells)..('hstack=%d[r%d]'):format(#cells,index)
    rows[#rows+1]=('[r%d]'):format(index)
  end
  local reference=draft.reference and path.is_file(draft.reference)
  if reference then
    inputs[#inputs+1]='-i';inputs[#inputs+1]=draft.reference
    filter[#filter+1]=('[%d:v]scale=-2:360,pad=%d:360:(ow-iw)/2:0,%s[ref]'):format(#inputs//2-1,480*#M.MOMENTS,label('ref','參考（ALICE）'))
    rows[#rows+1]='[ref]'
  end
  filter[#filter+1]=table.concat(rows)..('vstack=%d[out]'):format(#rows)
  inputs[#inputs+1]='-filter_complex';inputs[#inputs+1]=table.concat(filter,';')
  for _,value in ipairs{'-map','[out]','-frames:v','1'} do inputs[#inputs+1]=value end
  ff('三方並排',inputs,'compare.png')

  -- 命中瞬間的原尺寸裁切。
  for index,name in ipairs{'zoom_before.png','zoom_after.png'} do
    ff('1:1 裁切',{'-i',(frame_at(sessions[index],sessions[index].played+M.MOMENTS[2])),'-vf',cut,'-frames:v','1'},name)
  end

  -- 示範影片：左舊右新，以施放對齊。
  local length=math.max(sessions[1].finish-sessions[1].cast,sessions[2].finish-sessions[2].cast)+0.5
  local args={}
  for _,session in ipairs(sessions) do
    for _,value in ipairs{'-ss',('%.3f'):format(math.max(session.cast-0.5-session.report.video_start,0)),'-t',('%.3f'):format(length),'-i',session.report.video} do args[#args+1]=value end
  end
  for _,value in ipairs{'-filter_complex',('[0:v]scale=640:-2,%s[a];[1:v]scale=640:-2,%s[b];[a][b]hstack=2[out]'):format(label('old','舊版'),label('new','新版')),
    '-map','[out]','-c:v','libx264','-crf','18','-pix_fmt','yuv420p','-movflags','+faststart'} do args[#args+1]=value end
  ff('示範影片',args,draft.ability..'.mp4')
  json.write(path.join(folder,'sheet.json'),{before=before,after=path.join(work.out,draft.hero),crop=crop,moments=M.MOMENTS,
    reference=reference and draft.reference or nil,played={sessions[1].played,sessions[2].played}},true)
end

-- 展示錄影把等鎖上限寫死 30 分鐘，多條線同時排隊時不夠；在同一個行程裡先把它改長再交給原本的入口。
local function spotlight_child(args)
  -- 原本的入口會用監管行程重跑自己，改過的設定會不見；先由這裡進監管，它就不再重跑。
  process.supervise_workflow(source,{'--spotlight-child',table.unpack(args)})
  local split=require('run_moba_split_local')
  local options=split.options
  function split.options(...)
    local result=options(...)
    result.wait_live_lock=math.max(result.wait_live_lock or 0,M.LOCK_WAIT)
    return result
  end
  local file=path.join(b.root,'scripts','omfre_run_spotlight.lua')
  args[0]=file
  arg=args
  assert(load(path.read(file),'@'..file))()
end

local function report(work)
  local logs,texts={},{}
  local recorded=work.draft and path.join(work.out,work.draft.hero) or work.hero and path.join(work.out,work.hero) or work.out
  -- 只看最後一次錄影，舊的重錄不混進來。
  local last=path.join(recorded,'spotlight.json')
  if path.is_file(last) then logs=pipeline.list_logs(json.read(last).run) end
  for _,file in ipairs(logs) do texts[#texts+1]=path.read(file) end
  local rows,cues=pipeline.rows(path.read(path.join(b.root,pipeline.INI))),pipeline.cues(work.content)
  if work.draft then
    for id,system in pairs(rows) do rows[id]=(work.draft.replaces or {})[system] or system end
    local only={}
    for _,cue in ipairs(cues) do if cue.id==work.draft.cue then only[#only+1]=cue end end
    cues=only
  end
  local text,counts=pipeline.report(work.title,cues,rows,pipeline.plays(texts),{})
  -- 撞色檢查與 VFXLite 預覽是 UE 版流程的段落。
  text=text:gsub('\n撞色與重疊.-\n','\n'):gsub('\n預覽（VFXLite.*$','')
  local lines={text}
  local function add(value) lines[#lines+1]=value end
  if #logs==0 then add('沒有錄影 log，所有 cue 都只能算未播放。\n') end
  add('## 產物\n')
  for _,item in ipairs{{'檢視器出圖','shots'},{'現行版出圖','shots-before'},{'並排、裁切、示範影片','sheet'}} do
    local folder=path.join(work.out,item[2])
    if path.is_directory(folder) then
      local names={}
      for name in lfs.dir(folder) do if name:match('%.png$') or name:match('%.mp4$') then names[#names+1]=name end end
      table.sort(names)
      add(('- %s（`%s/`）：%s'):format(item[1],item[2],table.concat(names,'、')))
    end
  end
  if path.is_file(last) then
    local recording=json.read(last)
    add(('- 展示錄影：`%s`（%.0f 秒，掉格 %s，跳過 %s，問題 %d 項）'):format(tostring(recording.video),recording.duration_seconds or 0,
      tostring(recording.dropped),tostring(recording.skipped),#(recording.issues or {})))
  end
  if work.draft then
    local files=M.draft_files(work.draft)
    for name,content in pairs(files) do
      if name:match('%.dfs$') then
        local kinds,known={},0
        add(('\n## 分層：%s\n\n| 層 | 類別 | 說明 | 材質 | 壽命（秒） | 數量 |\n|---|---|---|---|---|---|'):format(name:match('([^/]+)%.dfs$')))
        for _,row in ipairs(M.layers(content)) do
          local kind=(work.draft.layers or {})[row.name] or '未分類'
          if kind~='未分類' and kind~='光源' and not kinds[kind] then kinds[kind]=true;known=known+1 end
          add(('| %s | %s | %s | %s | %s | %s |'):format(row.name,kind,row.comment,row.material,row.life,row.count))
        end
        add(('\n五類中有 %d 類；光源以外的顏色最高 %.2f（上限 1.8）。'):format(known,require('fx_gen.hdr_check').scan(content)))
      end
    end
    if work.draft.goals then
      add('\n## 自評\n\n| 感覺 | 目標 | 實得 |\n|---|---|---|')
      for _,goal in ipairs(work.draft.goals) do add(('| %s | %d | %s |'):format(goal[1],goal[2],goal[3] or '未評')) end
      if work.draft.review then add('\n'..work.draft.review) end
    end
  end
  text=table.concat(lines,'\n')..'\n'
  path.write(path.join(work.out,'fx-report.md'),text,true)
  io.write(text)
  print('[omfre-fx] 報告 '..path.join(work.out,'fx-report.md'))
  return (counts.missing or 0)==0
end

function M.main(args)
  local options=M.options(args)
  local draft=options.draft and M.load_draft(options.draft)
  local name=draft and 'draft-'..draft.id or options.hero or table.concat(options.items,'+')
  local work={options=options,draft=draft,hero=options.hero,title=draft and draft.title or name,
    out=path.absolute(options.out or path.join('omfre','target','fx',name),b.root),
    content=pipeline.content({hero=draft and draft.hero or options.hero,items=options.items})}
  path.mkdir_p(work.out)
  local steps=options.steps
  local corpus=draft and path.join(work.out,'corpus') or path.join(b.root,'omfue')
  local systems=draft and select(2,M.draft_files(draft)) or systems_of(work.content)

  if options.view then
    if draft then write_draft(work,draft) end
    local system=options.system or systems[1]
    print('[omfre-fx] 檢視 '..system..'；'..(draft and '改試做檔後另開一個視窗跑 --steps text，' or '改 scripts/fx_gen 後跑 fx_gen.lua --write，')..'畫面會自己更新')
    local view=reach_arguments(work,{'view',system,'--repo',b.root,'--engine',OMFRE,'--corpus',corpus,'--body-model','model/tripo_v1/date_masamune'})
    -- 試做的新貼圖只在疊好的套件裡；用套件時材質不會熱重載，所以有新貼圖才用。
    if draft and next(draft.textures or {}) then
      local package=path.join(work.out,'game','target','packages',client.PACKAGE)
      assert(path.is_file(package),'試做檔有新貼圖，先跑 --steps text,pack 再開檢視器')
      view[#view+1]='--package';view[#view+1]=package
    end
    run('omoba-fx view',tool(options,'omoba-fx'),view)
    return 0
  end
  if steps.text then
    if draft then write_draft(work,draft)
    else
      lua('fx_gen.lua','--write');lua('tests/fx_gen_test.lua')
      lua('fx_family.lua','--apply','--text-only');lua('fx_family.lua','--ini',pipeline.INI)
    end
  end
  if steps.shots then
    shots(work,systems,corpus,'shots')
    if draft and next(draft.replaces or {}) then
      local current={}
      for official in pairs(draft.replaces) do current[#current+1]=official end
      shots(work,current,path.join(b.root,'omfue'),'shots-before')
    end
  end
  if steps.pack then
    if draft then pack_draft(work,draft) else lua('omfre_pipeline.lua','pack','check','windows','--build') end
  end
  if steps.record then
    if options.items then record_items(work) else record_hero(work,draft and draft.hero or options.hero) end
  end
  if steps.sheet and draft then sheet(work) end
  if steps.report then return report(work) and 0 or 1 end
  return 0
end

if arg and arg[0] and arg[0]:match('omfre_fx%.lua$') then
  if not arg[1] or arg[1]=='--help' then
    for line in path.read(source):gmatch('([^\n]*)\n') do
      if not line:match('^%-%-') then break end
      print((line:gsub('^%-%- ?','')))
    end
    return
  end
  if arg[1]=='--spotlight-child' then return spotlight_child(table.move(arg,2,#arg,1,{})) end
  local ok,result=xpcall(M.main,function(error_text) return type(error_text)=='string' and error_text:match('失敗，exit') and error_text or debug.traceback(error_text) end,arg)
  if not ok then io.stderr:write(tostring(result),'\n');os.exit(1) end
  os.exit(result)
end
return M
