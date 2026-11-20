package.path='scripts/?.lua;'..package.path
FX_PIPELINE_AS_MODULE=true
local M=require('fx_pipeline')
local checks=0
local function ok(cond,name) assert(cond,name);checks=checks+1 end

-- Cue rows: an NS_gen system, an old ground decal, another system.
local rows=M.rows([[CueOverrides=(("a01q_hit",(Effect="/Game/Omoba/VFX/Gen/NS_gen_nova.NS_gen_nova",Tint=(R=1))),("spell_hint",(Ground="/Game/x.x")),("old_fx",(Effect="/Game/Old/NS_old.NS_old")))]])
ok(rows.a01q_hit=='NS_gen_nova' and rows.spell_hint=='ground' and rows.old_fx=='NS_old','cue rows by system')

-- Cues of a content text: ops, status looks, hidden statuses, cues on a unit dying the same tick.
local text=table.concat({
  '{ id = "a01q_buff", duration = 5, visibility = "buff", cue = "a01q_glow",',
  '  triggers = { on_attack_hit = { { op = "cue", id = "a01q_hit", at = "target" } } } },',
  '{ id = "a01q_link", duration = 5, visibility = "hidden", cue = "a01q_ambient" },',
  '{ id = "a01q_ghost", duration = 5, visibility = "hidden",',
  '  triggers = {',
  '    on_death = {',
  '      { op = "cue", id = "a01q_ghost_death", at = "self" },',
  '    },',
  '  } },',
  'on_cast = {',
  '  { op = "cue", id = "a01q_boom", at = "mine", radius = 300 },',
  '  { op = "kill", to = "mine", silent = true },',
  '  { op = "cue", id = "a01q_fine", at = "mine.position" },',
  '  { op = "kill", to = "mine" },',
  '  { op = "cue", id = "a01q_vo1", at = "caster" },',
  '  { op = "cue", id = "a01q_fall", at = "self" },',
  '  { op = "delay", time = 1, actions = { { op = "kill", to = "self", silent = true } } },',
  '}',
},'\n')
local cues=M.cues(text)
local by={}
for _,cue in ipairs(cues) do by[cue.id]=cue end
ok(by.a01q_glow and by.a01q_glow.status and not by.a01q_glow.hidden,'a buff status look')
ok(by.a01q_ambient and by.a01q_ambient.hidden,'a hidden status look is marked hidden')
ok(by.a01q_hit and not by.a01q_hit.death,'an on-hit cue on the target is fine')
ok(by.a01q_ghost_death and by.a01q_ghost_death.death and not by.a01q_ghost_death.hidden,'on_death at self must be bound to the position (a trigger cue of a hidden status still plays)')
ok(by.a01q_boom and by.a01q_boom.death,'a cue on a unit killed right after it')
ok(by.a01q_fine and not by.a01q_fine.death,'bound to the position: fine')
ok(by.a01q_fall and not by.a01q_fall.death,'a kill inside a delay is a later tick: fine')
ok(cues[1].id=='a01q_glow','first use order')

-- Plays from logs; an old ground decal logs art=placeholder.
local seen=M.plays({table.concat({
  '[t][ 1]LogTemp: Display: OM_CUE ability=None cue=a01q_hit unit=1 art=effect',
  '[t][ 2]LogTemp: Display: OM_STATUS_CUE buff=a01q_buff cue=a01q_glow unit=1 art=1',
  '[t][ 3]LogTemp: Display: OM_CUE ability=None cue=spell_hint unit=1 art=placeholder',
  '[t][ 4]LogTemp: Display: OM_CUE_LOOP cue=a01q_loop unit=1',
},'\n')})
ok(seen.a01q_hit==1 and seen.a01q_glow==1 and seen.a01q_loop==1 and seen['@spell_hint']==1,'plays by kind')

-- Verdicts.
ok(M.verdict({id='a01q_hit'},rows,seen)=='confirmed','played: confirmed')
ok(M.verdict({id='spell_hint'},rows,seen)=='confirmed','an old ground decal that drew: confirmed')
ok(M.verdict({id='a01q_x'},{a01q_x='NS_gen_nova'},{})=='preview','an effect that did not play: preview only')
ok(M.verdict({id='a01q_x',hidden=true},{a01q_x='NS_gen_nova'},{})=='hidden','hidden status look')
ok(M.verdict({id='a01q_x',death='x'},{a01q_x='NS_gen_nova'},{})=='death_bind','death binding comes first')
ok(M.verdict({id='a01q_vo1'},{},{})=='silent' and M.verdict({id='a01q_pick_sound'},{},{})=='silent','voice and sound cues')
ok(M.verdict({id='c24e_voice'},{},{})=='silent' and M.verdict({id='b13t_title'},{},{})=='silent','a voice line and a title banner')
ok(M.verdict({id='a01q_burst'},{},{})=='missing','no row and not silent: missing')

-- Report and options.
local report,counts=M.report('test',M.cues(text),rows,seen,{})
ok(report:find('# 特效驗收：test',1,true) and counts.death_bind==2 and counts.confirmed==2,'report counts')
local item=M.item_text('{ id = "item_a", x = 1 },\n      { id = "item_b", y = 2 },','item_b')
ok(item and item:find('y = 2',1,true) and not item:find('x = 1',1,true),'an item block')
local o=M.options({'--item','claw,item_bow','--attack','12'})
ok(o.items[1]=='item_claw' and o.items[2]=='item_bow' and o.attack==12 and o.steps.record and o.steps.report,'item options, all steps')
ok(M.options({'--hero','oichi','--steps','report'}).steps.gen==nil,'only the named steps')
ok(not pcall(M.options,{'--hero','oichi','--attack','5'}),'--attack is for items')
ok(not pcall(M.options,{'--hero','oichi','--steps','cook'}),'unknown step')
-- prune: the run's DLL copies always go; frames only with drop_frames and only when the mp4 is there; nothing else.
do
  local lfs=require('lfs')
  local root=(os.getenv('TEMP') or '.')..'/fx_pipeline_prune_test_'..os.time()
  local function mk(d) local acc='' for part in d:gmatch('[^/]+') do acc=acc=='' and part or acc..'/'..part;lfs.mkdir(acc) end end
  local function put(f) local h=assert(io.open(f,'wb'));h:write('xxxx');h:close() end
  local function has(f) return lfs.attributes(f)~=nil end
  root=root:gsub('\\','/')
  mk(root..'/hero/run-1/p1/artifacts/scripts');mk(root..'/hero/run-1/p1/spotlight-frames-p1');mk(root..'/other/run-2/p1/spotlight-frames-p1')
  put(root..'/hero/run-1/p1/artifacts/scripts/base_content.dll');put(root..'/hero/run-1/p1/artifacts/scripts/hero_a01.pdb')
  put(root..'/hero/run-1/p1/artifacts/base_content.json');put(root..'/hero/run-1/p1/artifacts/scripts/keep.txt')
  put(root..'/hero/run-1/p1/spotlight-frames-p1/frame_000001.jpg');put(root..'/hero/run-1/p1/spotlight-frames-p1/frames.jsonl')
  put(root..'/other/run-2/p1/spotlight-frames-p1/frame_000001.jpg')
  put(root..'/hero/hero_spotlight.mp4')
  local files=M.prune(root,false)
  ok(files==2 and not has(root..'/hero/run-1/p1/artifacts/scripts/base_content.dll') and not has(root..'/hero/run-1/p1/artifacts/scripts/hero_a01.pdb'),'prune drops the DLL and PDB copies')
  ok(has(root..'/hero/run-1/p1/artifacts/base_content.json') and has(root..'/hero/run-1/p1/artifacts/scripts/keep.txt') and has(root..'/hero/run-1/p1/spotlight-frames-p1/frame_000001.jpg'),'prune keeps everything else without drop_frames')
  files=M.prune(root,true)
  ok(files==1 and not has(root..'/hero/run-1/p1/spotlight-frames-p1/frame_000001.jpg') and has(root..'/hero/run-1/p1/spotlight-frames-p1/frames.jsonl'),'drop_frames deletes the jpgs of a run with its mp4')
  ok(has(root..'/other/run-2/p1/spotlight-frames-p1/frame_000001.jpg') and has(root..'/hero/hero_spotlight.mp4'),'no mp4, no frame deletion; the mp4 stays')
  ok(M.options({'--hero','oichi','--drop-frames','yes'}).drop_frames==true and not pcall(M.options,{'--hero','oichi','--drop-frames','maybe'}),'--drop-frames yes|no')
end
-- One effect recording at a time (batch117): --wait-record-lock is whole seconds, and while one recording holds the
-- fx_record machine lock a second is refused at once and names the holder.
do
  ok(M.options({'--hero','oichi','--wait-record-lock','60'}).wait_record_lock==60,'--wait-record-lock SECONDS')
  ok(not pcall(M.options,{'--hero','oichi','--wait-record-lock','soon'}),'--wait-record-lock must be whole seconds')
  local b=require('_bootstrap')
  local machine_lock=require('machine_lock')
  local root=b.root..'/target/fx_pipeline_test_lock'
  local path=b.lib('path')
  path.mkdir_p(root)
  local first=machine_lock.acquire(root,'fx_record',{run=root..'/first',label='fx_pipeline record first'})
  local refused,err=pcall(machine_lock.acquire,root,'fx_record',{run=root..'/second',label='fx_pipeline record second',wait_flag='--wait-record-lock'})
  ok(not refused and tostring(err):find('fx_record',1,true) and tostring(err):find('--wait-record-lock',1,true),'a second recording is refused and told how to wait')
  first:release()
  local again=machine_lock.acquire(root,'fx_record',{run=root..'/second',label='fx_pipeline record second'})
  again:release()
  ok(true,'the lock is free again after the first recording ends')
end
print('fx_pipeline_test: '..checks..' checks passed')
