-- One hero's or item's effects end to end (vfx inventory batches 13-25): generate the text, build the assets,
-- record the live demonstration and write an acceptance report that says, cue by cue, what is confirmed and what
-- still needs work. docs/character_pipeline/vfx-generator-pipeline.md "新內容一條龍" explains each step and verdict.
--
--   tools\lua\lua.exe scripts\fx_pipeline.lua --hero HERO [--stage NAME] [--wait-record-lock SECONDS] [--out DIR] [--steps gen,build,record,report] [--drop-frames yes]
--   tools\lua\lua.exe scripts\fx_pipeline.lua --item ITEM[,ITEM...] [--attack SECONDS] [--out DIR] [--steps ...]
--   tools\lua\lua.exe scripts\fx_pipeline.lua --hero HERO --steps report      (re-read an earlier recording)
--
-- Steps (default all, in this order):
--   gen     fx_gen.lua --write, fx_gen_test, fx_family.lua --ini       (text of every registered system, cue rows)
--   build   dream_assets.lua ensure                                    (Niagara and material assets from the text)
--   record  hero: record_hero_spotlight.lua (its CONDITIONS apply); items: item_spotlight.lua + run_moba_split_local
--   report  DIR/fx-report.md and fx-report.json from the content, the cue rows and every ue-p*.log under DIR
-- After record (also when it fails) every run under DIR loses its private copies of the script DLLs
-- (run-*/p*/artifacts/scripts/*.dll and *.pdb, ~350 MB a run; E124 copies them per launch): the run has ended and
-- nothing reads them again. --drop-frames yes also deletes the raw frames (spotlight-frames-p*/*.jpg, ~800 MB a run)
-- of each run whose mp4 was written: for warm-up recordings nobody looks at.
-- The preview (VFXLite, omoba_preview.py in the ALICE_Old skill) is outside this repo's tools: the report lists the
-- systems to shoot. Exit code: 0 when no cue lacks an effect; 1 otherwise; errors abort.
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')
local json=b.lib('json')
local M={}

M.INI='omfue/Config/DefaultGame.ini'
M.PACKAGES='docs/character_pipeline/packages'
M.ITEMS='docs/character_pipeline/items'
M.STEPS={'gen','build','record','report'}

-- cue id -> what its CueOverrides row draws: an NS_gen_* system, 'ground' (old ground decal), 'other' (an older
-- system) or nil (no row: the cue type's placeholder).
function M.rows(ini_text)
  local rows={}
  for cue,body in ini_text:gmatch('%("([%w_]+)",%((.-)%)%)[,)]') do
    local system=body:match('Effect="[^"]*/([%w_]+)%.')
    rows[cue]=system or (body:find('Ground=',1,true) and 'ground') or 'other'
  end
  return rows
end

-- The cues a content text names, in order of first use: {id=, status=bool, hidden=bool, death=reason|nil}.
-- hidden: the status-level look of a visibility="hidden" status (never sent to the renderer, batch 13b).
-- death: a cue bound to a unit that dies in the same tick (on_death at self, or a kill of that unit right after
-- it): the client drops it with the unit; bind it to "<unit>.position" (batch 23).
function M.cues(text)
  local order,by={},{}
  local function add(id,fields)
    local cue=by[id]
    if not cue then cue={id=id};by[id]=cue;order[#order+1]=cue end
    for key,value in pairs(fields) do if value then cue[key]=value end end
  end
  local lines={}
  for line in (text..'\n'):gmatch('([^\n]*)\n') do lines[#lines+1]=line end
  local hidden_status=false
  local trigger=nil
  for index,line in ipairs(lines) do
    if line:find('{ id = "',1,true) and line:find('visibility = "',1,true) then
      hidden_status=line:find('visibility = "hidden"',1,true)~=nil
    elseif line:find('^%s*{ id = "') then
      hidden_status=false
    end
    local name=line:match('^%s*(on_[%w_]+)%s*=')
    if name then trigger=name end
    -- a status's own look: cue = "x" outside an op
    for id in line:gmatch('[^"]cue = "([%w_]+)"') do
      if not line:find('op = "cue"',1,true) then add(id,{status=true,hidden=hidden_status}) end
    end
    local id,at=line:match('op = "cue", id = "([%w_]+)", at = "([%w_.()]+)"')
    if not id then id=line:match('op = "cue", id = "([%w_]+)"') end
    if id then
      local death=nil
      if at and not at:find('%.position$') then
        if trigger=='on_death' and at=='self' then death='on_death 綁在 self' end
        for ahead=index+1,math.min(index+3,#lines) do
          local victim=lines[ahead]:match('op = "kill", to = "([%w_.]+)"')
          -- a kill inside a delay comes later (最上 R's spider falls, then is removed): not the same tick
          if victim==at and not lines[ahead]:find('op = "delay"',1,true) then death='同一串動作 kill '..at end
        end
      end
      add(id,{death=death})
    end
  end
  return order
end

-- An item's block in an items file: from its `id = "ITEM"` line to the next item's.
function M.item_text(text,item)
  local start=text:find('id = "'..item..'"',1,true)
  if not start then return nil end
  local finish=text:find('\n%s*{ id = "item_',start+1)
  return text:sub(start,finish and finish-1 or #text)
end

-- cue id -> plays seen in the logs (OM_CUE art=effect, OM_STATUS_CUE art=1, OM_CUE_LOOP).
function M.plays(log_texts)
  local seen={}
  for _,text in ipairs(log_texts) do
    for line in text:gmatch('[^\r\n]+') do
      local cue=line:match('OM_CUE ability=%S+ cue=([%w_]+) unit=%S+ art=effect')
        or line:match('OM_STATUS_CUE buff=%S+ cue=([%w_]+) unit=%S+ art=1')
        or line:match('OM_CUE_LOOP cue=([%w_]+)')
      if cue then seen[cue]=(seen[cue] or 0)+1 end
      -- an old ground decal row draws its decal and logs art=placeholder
      local ground=line:match('OM_CUE ability=%S+ cue=([%w_]+) unit=%S+ art=placeholder')
      if ground then seen['@'..ground]=(seen['@'..ground] or 0)+1 end
    end
  end
  return seen
end

-- no picture by name: a sound, a voice line, a gesture, or an ultimate's title banner (text on the HUD)
local function looks_silent(id)
  return id:find('_sound$') or id:find('_vo%d*$') or id:find('_voice%d*$') or id:find('_gesture$') or id:find('_title$')
end

-- One verdict per cue (the inventory's buckets):
--   confirmed   drawn in the recording
--   hidden      the look of a hidden status that did not play: only the team of the unit carrying it receives it
--               (batch 26 cue-only buffs), so a debuff on an enemy never plays in the caster's recording
--   silent      a sound, voice or gesture cue with no effect row: nothing to draw
--   death_bind  bound to a unit dying the same tick: fix the content (at = "<unit>.position"), then record again
--   preview     has an effect but did not play: a recording condition (record_hero_spotlight CONDITIONS) or preview only
--   missing     no effect row and not silent: generate one (registry.lua + effects_roster.lua)
function M.verdict(cue,rows,seen)
  local system=rows[cue.id]
  if (seen[cue.id] or 0)>0 or (system=='ground' and (seen['@'..cue.id] or 0)>0) then return 'confirmed' end
  if cue.death then return 'death_bind' end
  if cue.hidden then return 'hidden' end
  if not system and looks_silent(cue.id) then return 'silent' end
  if system then return 'preview' end
  return 'missing'
end

M.LABEL={confirmed='實機確認',hidden='刻意不顯示（hidden 狀態：只送給帶著它的單位的隊伍）',silent='刻意不顯示（音效、語音、手勢、標題）',
  death_bind='要改綁位置',preview='只有預覽確認（要錄影條件）',missing='缺特效'}
M.ORDER={'missing','death_bind','preview','confirmed','hidden','silent'}

local function list_logs(dir,out)
  out=out or {}
  local lfs=require('lfs')
  if not path.is_directory(dir) then return out end
  for name in lfs.dir(dir) do
    if name~='.' and name~='..' then
      local full=path.join(dir,name)
      if path.is_directory(full) then list_logs(full,out)
      elseif name:match('^ue%-p%d+%.log$') then out[#out+1]=full end
    end
  end
  return out
end
M.list_logs=list_logs

function M.report(subject,cues,rows,seen,overlaps)
  local counts,lines={}, {}
  for _,cue in ipairs(cues) do
    cue.verdict=M.verdict(cue,rows,seen)
    cue.system=rows[cue.id]
    cue.plays=(seen[cue.id] or 0)+(cue.system=='ground' and (seen['@'..cue.id] or 0) or 0)
    counts[cue.verdict]=(counts[cue.verdict] or 0)+1
  end
  lines[#lines+1]='# 特效驗收：'..subject
  lines[#lines+1]=''
  local summary={}
  for _,key in ipairs(M.ORDER) do if counts[key] then summary[#summary+1]=M.LABEL[key]..' '..counts[key] end end
  lines[#lines+1]='共 '..#cues..' 個 cue：'..table.concat(summary,'、')..'。'
  lines[#lines+1]=''
  lines[#lines+1]='| cue | 判定 | 系統 | 播放次數 | 備註 |'
  lines[#lines+1]='|---|---|---|---|---|'
  for _,key in ipairs(M.ORDER) do
    for _,cue in ipairs(cues) do
      if cue.verdict==key then
        local note=cue.death and ('綁在同一 tick 死亡的單位（'..cue.death..'）') or (cue.status and '狀態外觀' or '')
        lines[#lines+1]=('| `%s` | %s | %s | %d | %s |'):format(cue.id,M.LABEL[key],cue.system or '—',cue.plays,note)
      end
    end
  end
  lines[#lines+1]=''
  lines[#lines+1]='撞色與重疊（fx_overlap_check）：'..(#overlaps==0 and '沒有。' or '')
  for _,flag in ipairs(overlaps) do lines[#lines+1]='- '..flag end
  local preview={}
  for _,cue in ipairs(cues) do if cue.system and cue.system:find('^NS_gen_') then preview[cue.system]=true end end
  local systems={}
  for system in pairs(preview) do systems[#systems+1]=system end
  table.sort(systems)
  lines[#lines+1]=''
  lines[#lines+1]='預覽（VFXLite，ALICE_Old 的 omoba_preview.py）：'..(#systems==0 and '沒有生成的系統。' or table.concat(systems,'、'))
  return table.concat(lines,'\n')..'\n',counts
end

local function run(label,exe,args)
  print('[fx_pipeline] '..label)
  local result=b.lib('process').run(exe,args,{cwd=b.root,check=false})
  if result.exit_code~=0 then
    io.stderr:write(result.stdout or '',result.stderr or '')
    error(label..' failed ('..result.exit_code..')')
  end
  return result
end

-- Delete what a finished recording under dir no longer needs; returns files, bytes.
function M.prune(dir,drop_frames)
  local lfs=require('lfs')
  local files,bytes=0,0
  local function drop(file)
    local size=lfs.attributes(file,'size') or 0
    local done,err=os.remove(file)
    if done then files=files+1;bytes=bytes+size else io.stderr:write('[fx_pipeline] could not delete '..file..': '..tostring(err)..'\n') end
  end
  local function walk(at,parent_name,name)
    local copies=name=='scripts' and parent_name=='artifacts'
    local frames=drop_frames and name:match('^spotlight%-frames%-p%d+$')
    local has_mp4=false
    if frames then
      -- the run's mp4 sits next to its run-* folder (record_hero_spotlight) or anywhere above the frames
      local up=path.parent(path.parent(path.parent(at)))
      for entry in lfs.dir(up) do if entry:match('%.mp4$') then has_mp4=true end end
    end
    for entry in lfs.dir(at) do
      if entry~='.' and entry~='..' then
        local full=path.join(at,entry)
        local mode=lfs.attributes(full,'mode')
        if mode=='directory' then walk(full,name,entry)
        elseif mode=='file' then
          if copies and (entry:match('%.dll$') or entry:match('%.pdb$')) then drop(full)
          elseif frames and has_mp4 and entry:match('%.jpg$') then drop(full) end
        end
      end
    end
  end
  if path.is_directory(dir) then walk(dir,'',dir:match('([^/\\]+)[/\\]*$') or dir) end
  return files,bytes
end

function M.options(args)
  local options={steps={}}
  local i=1
  while i<=#args do
    local key,value=args[i],args[i+1]
    assert(value,'usage: fx_pipeline.lua (--hero HERO | --item ITEM[,ITEM...]) [--attack SECONDS] [--out DIR] [--steps gen,build,record,report] [--drop-frames yes|no]')
    if key=='--hero' then assert(value:match('^[%w_]+$'),'--hero requires a hero id');options.hero=value
    elseif key=='--item' then options.items={};for id in value:gmatch('[^,]+') do options.items[#options.items+1]=id:find('^item_') and id or 'item_'..id end
    elseif key=='--stage' then options.stage=value
    elseif key=='--wait-record-lock' then options.wait_record_lock=require('machine_lock').wait_seconds(value)
    elseif key=='--attack' then options.attack=assert(math.tointeger(tonumber(value)),'--attack requires whole seconds')
    elseif key=='--out' then options.out=value
    elseif key=='--drop-frames' then assert(value=='yes' or value=='no','--drop-frames yes|no');options.drop_frames=value=='yes'
    elseif key=='--steps' then for step in value:gmatch('[^,]+') do options.steps[step]=true end
    else error('unknown argument '..key) end
    i=i+2
  end
  assert((options.hero==nil)~=(options.items==nil),'choose --hero HERO or --item ITEM[,ITEM...]')
  assert(not options.attack or options.items,'--attack is for items (a hero has its own attack segment)')
  if next(options.steps)==nil then for _,step in ipairs(M.STEPS) do options.steps[step]=true end end
  for step in pairs(options.steps) do
    local known=false
    for _,name in ipairs(M.STEPS) do known=known or name==step end
    assert(known,'unknown step '..step)
  end
  options.subject=options.hero or table.concat(options.items,',')
  options.out=options.out or path.join('target','fx-pipeline',(options.hero or table.concat(options.items,'+')))
  return options
end

-- The content text the cues come from: the hero package, or each item's block.
function M.content(options)
  if options.hero then
    local file=path.join(b.root,M.PACKAGES,options.hero,'v3.lua')
    assert(path.is_file(file),'no package '..file)
    return path.read(file)
  end
  local lfs=require('lfs')
  local parts={}
  for _,item in ipairs(options.items) do
    local found=nil
    for name in lfs.dir(path.join(b.root,M.ITEMS)) do
      if name:match('%.lua$') and not found then found=M.item_text(path.read(path.join(b.root,M.ITEMS,name)),item) end
    end
    parts[#parts+1]=assert(found,'no item '..item..' under '..M.ITEMS)
  end
  return table.concat(parts,'\n')
end

function M.main(args)
  local options=M.options(args)
  local lua=path.join(b.root,'tools','lua','lua.exe')
  path.mkdir_p(path.join(b.root,options.out))
  if options.steps.gen then
    run('fx_gen --write',lua,{'scripts/fx_gen.lua','--write'})
    run('fx_gen_test',lua,{'scripts/tests/fx_gen_test.lua'})
    run('fx_family --ini',lua,{'scripts/fx_family.lua','--ini',M.INI})
  end
  if options.steps.build then run('dream_assets ensure',lua,{'scripts/dream_assets.lua','ensure'}) end
  if options.steps.record then
    -- One effect recording at a time on the machine (machine_lock fx_record), held through the clean-up below: the
    -- clean-up drops the script DLLs of every run under the output folder, so a second recording there lost the DLLs
    -- of its running match (batch117, 2026-11-20). A second one is refused at once unless --wait-record-lock SECONDS.
    local record_lock <close> = require('machine_lock').acquire(b.root,'fx_record',{run=path.join(b.root,options.out),
      label='fx_pipeline record '..options.subject,wait_seconds=options.wait_record_lock or 0,wait_flag='--wait-record-lock'})
    local recorded,err=pcall(function()
    if options.hero then
      local args={'scripts/record_hero_spotlight.lua','--hero',options.hero,'--output',options.out}
      if options.stage then args[#args+1]='--stage';args[#args+1]=options.stage end
      run('record_hero_spotlight '..options.hero,lua,args)
    else
      local args={'scripts/item_spotlight.lua','--items',table.concat(options.items,','),'--out',options.out}
      if options.attack then args[#args+1]='--attack';args[#args+1]=tostring(options.attack) end
      run('item_spotlight',lua,args)
      run('run_moba_split_local (item spotlight)',lua,{'scripts/run_moba_split_local.lua','--recipe',path.join(options.out,'item-spotlight-recipe.lua'),
        '--autopilot','spotlight','--spotlight-script',path.join(options.out,'item-spotlight-script.json'),
        '--output',path.join(options.out,'run'),'--wait-live-lock','1800','--max-seconds','420'})
    end
    end)
    local files,bytes=M.prune(path.join(b.root,options.out),options.drop_frames)
    print(('[fx_pipeline] pruned %d run copies (%.1f MB)'):format(files,bytes/1048576))
    if not recorded then error(err,0) end
  end
  if not options.steps.report then return 0 end
  local ini_text=path.read(path.join(b.root,M.INI))
  local rows=M.rows(ini_text)
  local cues=M.cues(M.content(options))
  local logs,texts=list_logs(path.join(b.root,options.out)),{}
  for _,file in ipairs(logs) do texts[#texts+1]=path.read(file) end
  local overlaps={}
  FX_OVERLAP_AS_MODULE=true
  local overlap=require('fx_overlap_check')
  local overlap_rows=overlap.rows(ini_text)
  for _,text in ipairs(texts) do
    local lines={}
    for line in text:gmatch('[^\r\n]+') do lines[#lines+1]=line end
    local seen={}
    for _,group in ipairs(overlap.groups(lines)) do
      for _,flag in ipairs(overlap.flags(group,overlap_rows)) do
        local key=group.unit..' '..flag
        if not seen[key] then seen[key]=true;overlaps[#overlaps+1]=('frame %d unit %s：%s'):format(group.frame,group.unit,flag) end
      end
    end
  end
  local text,counts=M.report(options.subject,cues,rows,M.plays(texts),overlaps)
  if #logs==0 then text=text..'\n注意：'..options.out..' 下沒有錄影 log，所有 cue 都只能算未播放。\n' end
  path.write(path.join(b.root,options.out,'fx-report.md'),text,true)
  path.write(path.join(b.root,options.out,'fx-report.json'),json.encode({subject=options.subject,logs=logs,cues=cues,counts=counts,overlaps=overlaps}),true)
  io.write(text)
  print('[fx_pipeline] report: '..path.join(options.out,'fx-report.md'))
  return (counts.missing or 0)>0 and 1 or 0
end

if not FX_PIPELINE_AS_MODULE then os.exit(M.main(arg)) end
return M
