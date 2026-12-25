-- Grok video -> FlowHMR motion -> CC0 library skeleton FBX -> a hero's skeleton in Unreal -> stills
-- (docs/character_pipeline/flowhmr-mocap.md).
--
--   tools\lua\lua.exe scripts\flowhmr_clip.lua doctor
--   tools\lua\lua.exe scripts\flowhmr_clip.lua smplx-substitute [--smplx ref\SMPLX_NEUTRAL.npz]   (SMPL-H stand-in from SMPL-X)
--   tools\lua\lua.exe scripts\flowhmr_clip.lua pipeline --name Fh_Slash --prompt "..." [--hero honda_tadakatsu] [--seconds 6|10]
--                                              [--static-camera] [--wait-live-lock S]       (every step below, in order)
--   tools\lua\lua.exe scripts\flowhmr_clip.lua video --name Fh_Slash --prompt "..."         (scripts/grok_video.lua)
--   tools\lua\lua.exe scripts\flowhmr_clip.lua infer --name Fh_Slash [--video clip.mp4] [--static-camera] [--vggt-interval 10]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua bake --name Fh_Slash [--npz motion.npz | --synthetic] [--face first|clip|none]
--                                              [--root-motion keep|inplace] [--first N] [--last N] [--blender exe]
--                                              [--loop [--loop-min N] [--loop-max N] [--blend N]] [--trim [--hold N]] [--hand r|l|both]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua verify-ue --clips Fh_Slash[,Fh_B]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua retarget --name Fh_Slash [--hero honda_tadakatsu] [--frames 0,45,89]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua demo --name Fh_Slash [--hero ...] [--video clip.mp4] [--out demo.mp4]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua render --name Fh_Slash [--hero honda_tadakatsu] [--wait-live-lock S]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua weapon-run --name Fh_DateMasamune_Run --hero date_masamune --from Fh_DateMasamune_Move [--hold-frame N]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua add-to-game --hero honda_tadakatsu --clips Fh_Slash[,Fh_B] [--two-hand] [--deliver Fh_Slash]   (omfue AddedClipsV1)
--   common: [--ue-root DIR] (default: OMOBA_UE_ROOT or ue_root in omoba.local.toml)
--
-- Paths: target/flowhmr/{videos,motions,baked,rigs,retargeted,stills}/; the Unreal steps run UnrealEditor-Cmd in the scratch
-- project target/flowhmr/ue-verify/proj (never omfue; Python scripting is enabled there only). Unreal starts only with at
-- least 50 GB physical memory free. infer and render use the GPU and hold the machine's live_match lock (E197), so they
-- wait for (and hold off) live matches and their recordings.
local script=debug.getinfo(1,'S').source:sub(2);local dir=assert(script:match('^(.*)[/\\]'));package.path=dir..'/?.lua;'..package.path
local b=require('_bootstrap');local p,j,r,t=b.lib('path'),b.lib('json'),b.lib('process'),b.lib('time')
local lock_lib=require('machine_lock')

local FLOWHMR=p.join(b.root,'third_party/flowhmr')
local WORK=p.join(b.root,'target/flowhmr')
local PYTHON=p.join(WORK,'venv/Scripts/python.exe')
local LIBRARY=p.join(b.root,'omfue/SourceArt/Characters/QuaterniusV1/animation_library.fbx')
local HEROES=p.join(b.root,'omfue/SourceArt/Characters/TripoV1')
-- Blender 4.5: OMOBA_BLENDER or blender in omoba.local.toml, else the portable copy under target/tools/blender.
local BLENDERS={};BLENDERS[#BLENDERS+1]=b.lib('platform').local_path('blender','OMOBA_BLENDER')
BLENDERS[#BLENDERS+1]=p.join(b.root,'target/tools/blender/blender-4.5.9-windows-x64/blender.exe')
local UE_PROJECT_DIR=p.join(WORK,'ue-verify')
-- Private trials (B 2026-11-24, 巡檢): with OM_TRIAL_BAKED / OM_TRIAL_PROP (OM_TRIAL_PROP_DIR, OM_PROP_DIR) / OM_TRIAL_DIR set,
-- the bake, the prop track, the retarget's normalized clip, retargeted/ and the renders go to those folders, and the
-- trial scripts OM_TRIAL_TO_LIBRARY / OM_TRIAL_PROP_SCRIPT / OM_TRIAL_RETARGET stand in for the shared ones, so a trial
-- runs on this script with no private copy (each team had one, 17 hand edits in katana2h's alone). Nothing changes with
-- none set. A step that would still write a shared folder under a trial stops (trial_dir), and the steps that write
-- the game or the shared sources (video, infer, add-to-game) refuse to run under any of them (refuse_in_trial).
local TRIAL_VARS={'OM_TRIAL_BAKED','OM_TRIAL_PROP','OM_TRIAL_PROP_DIR','OM_PROP_DIR','OM_TRIAL_DIR','OM_TRIAL_RETARGET',
  'OM_TRIAL_TO_LIBRARY','OM_TRIAL_PROP_SCRIPT','OM_TRIAL_START_AIM','OM_TRIAL_VISUALS','OM_TRIAL_WEAPON6D'}
local function trial_env(v)local x=os.getenv(v);return x~=''and x or nil end
local function trial_vars()local set={};for _,v in ipairs(TRIAL_VARS)do if trial_env(v)then set[#set+1]=v end end;return set end
local function refuse_in_trial(what)
  local set=trial_vars()
  assert(#set==0,what..' writes the game or shared sources: unset the private trial variables first ('..table.concat(set,', ')..')')
end
-- The folder a step writes: the trial's own when it has one, else the shared one, which a trial may not write.
local function trial_dir(private,shared,what)
  if private then return p.absolute(private,b.root)end
  local set=trial_vars()
  assert(#set==0,what..' would write the shared '..shared..' under a private trial ('..table.concat(set,', ')..'): give it a private folder')
  return shared
end
local TRIAL_PROP=trial_env('OM_TRIAL_PROP')or trial_env('OM_TRIAL_PROP_DIR')or trial_env('OM_PROP_DIR')
-- A trial's own hero visuals (OM_TRIAL_VISUALS, a moba_tripo_hero_visuals.lua: its weapon rows and grips) and 6D fitter
-- (OM_TRIAL_WEAPON6D) in place of the shared ones (B 2026-11-30, 2.7 第十二段: a grip change tried before it lands).
local VISUALS_FILE=trial_env('OM_TRIAL_VISUALS')and p.absolute(trial_env('OM_TRIAL_VISUALS'),b.root)or p.join(b.root,'scripts/lua_data/templates/moba_tripo_hero_visuals.lua')
-- Read from: the trial's bake and track when set, else the shared ones.
local BAKED_DIR=trial_env('OM_TRIAL_BAKED')and p.absolute(trial_env('OM_TRIAL_BAKED'),b.root)or p.join(WORK,'baked')
local PROP_DIR=TRIAL_PROP and p.absolute(TRIAL_PROP,b.root)or p.join(WORK,'prop')
local MIN_FREE_GB=50
local SMPLH_MODEL=p.join(FLOWHMR,'assets/body_models/smplh/neutral/model.npz')
local SMPLH_PROVENANCE=p.join(FLOWHMR,'assets/body_models/smplh/neutral/model.provenance.json')
-- Files run_v2m_demo_generation.py requires, and who provides each (MANUAL = license or gated access, see the doc).
local REQUIRED={
  {'checkpoints/flowhmr_latest/flowhmr_latest.ckpt','public: huggingface fafsaf1/flowhmr-0.46B (non-commercial weights license)'},
  {'ckpts/yolox/yolox_l.pth','public: YOLOX release 0.1.1rc0'},
  {'assets/body_models/smpl_neutral_J_regressor.pt','public: GVHMR asset'},
  {'assets/body_models/smplh/neutral/model.npz','MANUAL: register at mano.is.tue.mpg.de, SMPL-H (AMASS smplh_amass_neutral); or run smplx-substitute from ref/SMPLX_NEUTRAL.npz'},
  {'ckpts/sam-3d-body-dinov3/model.ckpt','MANUAL: request access to huggingface facebook/sam-3d-body-dinov3'},
  {'ckpts/sam-3d-body-dinov3/assets/mhr_model.pt','MANUAL: same download as model.ckpt'},
  {'ckpts/vggt-omega/vggt_omega_1b_512.pt','MANUAL: request access to huggingface facebook/VGGT-Omega (not needed with --static-camera)',vggt=true},
}

local command=arg[1];local options={};local i=2
local FLAGS={['--static-camera']=true,['--synthetic']=true,['--loop']=true,['--trim']=true,['--ground']=true,['--face-weapon']=true,['--no-weapon']=true,['--one-hand']=true,['--two-hand']=true,['--game-view']=true,['--no-prop-track']=true,['--no-weapon-aim']=true,['--motion-weapon']=true,['--drawn-weapon']=true,['--reuse-prop-track']=true,['--as-unreal']=true}
while i<=#arg do
  local key=arg[i];assert(key:match('^%-%-'),'unexpected argument '..key)
  if FLAGS[key] then options[key]=true;i=i+1 else options[key]=assert(arg[i+1],key..' needs a value');i=i+2 end
end
local function name_option()
  local name=assert(options['--name'],'--name required (letters, digits, _; e.g. Fh_Sword_Slash)')
  assert(name:match('^[A-Za-z][A-Za-z0-9_]*$'),'invalid --name '..name);return name
end
-- --clips Fh_A[,Fh_B]: a name listed twice is refused (巡檢 2026-11-24). The commandlet copies every added clip by its own
-- name into one /Temp scope, and the second copy replaced the first one still held, a GetRefCount assert (katana2h 伊達
-- Critical3: a script listed Fh_AsaiNagamasa_Critical3 twice).
local function clip_names(required)
  local names,seen,twice={},{},{}
  for clip in assert(options['--clips'],required):gmatch('[^,]+')do
    if seen[clip]then twice[#twice+1]=clip else seen[clip]=true;names[#names+1]=clip end
  end
  if #twice>0 then error('--clips lists '..table.concat(twice,',')..' more than once; list each clip once',0)end
  return names
end
local function hero_option()
  local hero=options['--hero']or'honda_tadakatsu';assert(hero:match('^[a-z][a-z0-9_]*$'),'invalid --hero')
  assert(p.is_file(p.join(HEROES,hero,hero..'.fbx')),'no Tripo rig for hero '..hero..' under '..HEROES);return hero
end
local function blender()
  local chosen=options['--blender'];if chosen then assert(p.is_file(chosen),'missing '..chosen);return chosen end
  for _,candidate in ipairs(BLENDERS)do if p.is_file(candidate)then return candidate end end
  error('Blender 4.5 not found; pass --blender <blender.exe>, set OMOBA_BLENDER or blender in omoba.local.toml')
end
local function run_blender(script_name,args,label)
  local full={'-b','--python-exit-code','1','-P',script_name=='flowhmr_to_library.py'and trial_env('OM_TRIAL_TO_LIBRARY')
    and p.absolute(trial_env('OM_TRIAL_TO_LIBRARY'),b.root)or p.join(b.root,'scripts',script_name),'--'};for _,v in ipairs(args)do full[#full+1]=v end
  local result=r.run(blender(),full,{cwd=b.root,check=false})
  for line in (result.stdout or''):gmatch('[^\n]+')do if line:find('OM_FLOWHMR',1,true)then print(line)end end
  assert(result.exit_code==0,label..' failed\n'..tostring(result.stdout):sub(-1500)..tostring(result.stderr):sub(-800))
end
local function missing_files(static_camera)
  local missing={}
  for _,row in ipairs(REQUIRED)do
    if not(static_camera and row.vggt) and not p.is_file(p.join(FLOWHMR,row[1]))then missing[#missing+1]=row end
  end
  return missing
end
local function free_gb()
  local status=require('tools.lua.lib.host').call('memory_status',{})
  return math.tointeger(status.available_physical_bytes)/(1024^3)
end
-- 巡檢 2026-11-17: the fx session (A) creates target/flowhmr/BUILD_PAUSE while it builds and deletes it when done; no Unreal
-- (render or commandlet) starts while it exists. The file's text says who is building.
local BUILD_PAUSE=p.join(WORK,'BUILD_PAUSE')
local function wait_build_pause()
  local said=false
  while p.is_file(BUILD_PAUSE) do
    if not said then print(('flowhmr: waiting for %s (%s)'):format(BUILD_PAUSE,(p.read(BUILD_PAUSE)or''):gsub('%s+$',''))); said=true end
    t.sleep_ms(30000)
  end
  if said then print('flowhmr: BUILD_PAUSE gone, starting Unreal') end
end
local function editor()
  wait_build_pause()
  local engine=p.absolute(b.lib('platform').ue_root(options['--ue-root']),b.root)
  local exe=p.join(engine,'Engine/Binaries/Win64/UnrealEditor-Cmd.exe');assert(p.is_file(exe),'missing '..exe)
  local gb=free_gb();assert(gb>=MIN_FREE_GB,('only %.1f GB physical memory free; Unreal needs %d GB'):format(gb,MIN_FREE_GB))
  print(('flowhmr: %.0f GB free, Unreal %s'):format(gb,engine))
  return exe
end
local function project()
  local file=p.join(UE_PROJECT_DIR,'proj/FlowhmrVerify.uproject');p.mkdir_p(p.join(UE_PROJECT_DIR,'proj/Content'))
  -- A scratch content-only project: Python scripting is enabled here only, never in omfue.
  p.write(file,j.encode({FileVersion=3,EngineAssociation='',Description='Scratch project for scripts/flowhmr_clip.lua',
    Plugins={{Name='PythonScriptPlugin',Enabled=true},{Name='EditorScriptingUtilities',Enabled=true}}}),true)
  -- The editor runs Content/Python/init_unreal.py at startup and keeps running (-ExecutePythonScript would quit as soon as
  -- the script returns, before any tick). It acts only for a render plan named in the environment.
  local startup=p.join(UE_PROJECT_DIR,'proj/Content/Python/init_unreal.py');p.mkdir_p(p.parent(startup))
  p.write(startup,table.concat({
    '# Written by scripts/flowhmr_clip.lua: run the FlowHMR render step when a render plan is set.',
    'import json, os',
    "plan = os.environ.get('OM_FLOWHMR_RETARGET_PLAN')",
    "if plan and json.load(open(plan, encoding='utf-8')).get('mode') == 'render':",
    -- 巡檢 2026-11-20: a script that fails here (a relative path, FileNotFoundError) left the editor idling 20 minutes under
    -- live_match. Any exception writes the plan's result as failed and ends the editor at once with a non-zero code.
    '    try:',
    "        exec(compile(open(os.environ['OM_FLOWHMR_RETARGET_SCRIPT'], encoding='utf-8').read(), os.environ['OM_FLOWHMR_RETARGET_SCRIPT'], 'exec'), {'__name__': '__main__'})",
    '    except BaseException:',
    '        import traceback',
    '        err = traceback.format_exc()',
    "        print('OM_FLOWHMR_STARTUP_FAILED ' + err)",
    '        try:',
    "            res = json.load(open(plan, encoding='utf-8')).get('result')",
    "            if res:",
    "                json.dump({'success': False, 'error': err}, open(res, 'w', encoding='utf-8'))",
    '        except BaseException:',
    '            pass',
    '        os._exit(3)',
    ''},'\n'),true)
  return file
end
local function wait_lock_seconds(default)
  return lock_lib.wait_seconds(options['--wait-live-lock'])or default
end
-- A GPU workload under the live_match lock; the child is attached to the lock so a crash cannot leave it held.
local function run_locked(exe,args,opts,label,run)
  -- 巡檢 2026-11-18: a render that passed the BUILD_PAUSE check while queueing for the lock got it after the pause file
  -- appeared (佐佐木 Cast 00:22:53, the pause at 00:22:32). Holding the lock, look again: give it back and wait out the
  -- build before trying once more, so nothing starts while the file is there.
  local lock
  while true do
    wait_build_pause()
    lock=lock_lib.acquire(b.root,'live_match',{run=run,label='flowhmr_clip '..label,wait_seconds=opts.wait or 0})
    if not p.is_file(BUILD_PAUSE)then break end
    print('flowhmr: BUILD_PAUSE appeared while waiting for the live_match lock; releasing it')
    lock:release()
  end
  local _ <close> = lock
  local stdout,stderr=p.join(run,label..'.stdout.log'),p.join(run,label..'.stderr.log')
  local _,record=r.spawn_owned(exe,args,{cwd=opts.cwd,stdout=stdout,stderr=stderr,env=opts.env or {}})
  lock:attach(record,label)
  local started=t.monotonic_ms()
  -- 巡檢 2026-11-20: an editor whose script died at startup idled 20 minutes under the lock. opts.stall_log: the log the
  -- child writes; no growth for opts.stall_s seconds stops it. opts.result: a result file written as failed stops it at
  -- once. Either way the lock goes with this function (the child stopped first).
  local poll=(opts.stall_log or opts.result)and 5000 or 30000
  local last_size,last_change,last_print=-1,t.monotonic_ms(),0
  while not r.wait_owned(record,poll)do
    local now=t.monotonic_ms()
    local seconds=(now-started)//1000
    if now-last_print>=30000 then print(('flowhmr %s: %d s'):format(label,seconds));last_print=now end
    local function stop(why)r.stop_owned(record);r.wait_owned(record,30000);error(label..' '..why..'; see '..run..(opts.stall_log and ('\n'..opts.stall_log)or''),0)end
    if opts.timeout_s and seconds>opts.timeout_s then stop('timed out after '..seconds..' s')end
    if opts.result and p.is_file(opts.result)then
      local ok_,value_=pcall(j.read,opts.result)
      if ok_ and type(value_)=='table'and value_.success==false then stop('failed: '..tostring(value_.error):sub(-600))end
    end
    if opts.stall_log then
      local a_=require('lfs').attributes(opts.stall_log)
      local size=a_ and a_.size or -1
      if size~=last_size then last_size,last_change=size,now
      elseif opts.stall_s and (now-last_change)//1000>=opts.stall_s then stop(('wrote nothing to its log for %d s'):format((now-last_change)//1000))end
    end
  end
  return (p.read(stdout)or'')..(p.read(stderr)or''),(t.monotonic_ms()-started)/1000
end
-- Seconds alone collide when sessions start in the same second (B 2026-11-18: 佐佐木 Death's render plan was refused as
-- an existing file): a random tail, Lua 5.4 seeding each process on its own. Names still sort by time.
local function stamp()return os.date('%Y%m%d_%H%M%S')..('_%04x'):format(math.random(0,0xffff))end

local steps={}

function steps.doctor()
  local ok=true
  local function check(label,pass,detail)print(('%s %s%s'):format(pass and '[ok]  ' or '[MISS]',label,detail and (' - '..detail)or''));ok=ok and pass end
  check('third_party/flowhmr submodule',p.is_file(p.join(FLOWHMR,'run_v2m_demo_generation.py')),'git submodule update --init third_party/flowhmr')
  check('venv python',p.is_file(PYTHON),'see docs/character_pipeline/flowhmr-mocap.md section 2')
  if p.is_file(PYTHON)then
    local probe=r.run(PYTHON,{'-c','import torch,yolox;print(torch.__version__,torch.cuda.is_available())'},{check=false})
    check('torch + CUDA',probe.exit_code==0 and probe.stdout:match('True')~=nil,(probe.stdout..probe.stderr):gsub('%s+$',''):sub(-200))
  end
  for _,row in ipairs(REQUIRED)do
    local present=p.is_file(p.join(FLOWHMR,row[1]))
    if row.vggt and not present then print('[opt]  '..row[1]..' - '..row[2])else check(row[1],present,row[2])end
  end
  if p.is_file(SMPLH_PROVENANCE)then print('[note] SMPL-H model.npz is an SMPL-X-derived substitute (smplx-substitute): mean skeleton, betas ignored')end
  check('Blender 4.5',pcall(blender))
  check('CC0 library fbx',p.is_file(LIBRARY),LIBRARY)
  local home=os.getenv('USERPROFILE')or''
  check('Grok Build CLI',p.is_file(p.join(home,'.grok/bin/grok.exe')),'video needs a Grok team without ZDR (see the doc)')
  print(ok and 'flowhmr doctor: ready' or 'flowhmr doctor: not ready (MANUAL rows need the user; see docs/character_pipeline/flowhmr-mocap.md)')
  return ok
end

function steps.video(name)
  refuse_in_trial('video')
  local prompt=assert(options['--prompt'],'--prompt required')
  local out=p.join(WORK,'videos',name..'.mp4')
  local args={p.join(b.root,'scripts/grok_video.lua'),'--prompt',prompt,'--out',out,'--seconds',options['--seconds']or'6'}
  if options['--first-frame']then args[#args+1]='--first-frame';args[#args+1]=options['--first-frame']end
  local result=r.run(p.join(b.root,'tools/lua/lua.exe'),args,{cwd=b.root,check=false})
  io.write(result.stdout or'')
  assert(result.exit_code==0 and p.is_file(out),'grok video failed:\n'..tostring(result.stderr):sub(-1200))
  return out
end

function steps.infer(name)
  refuse_in_trial('infer')
  local video=p.absolute(options['--video']or p.join(WORK,'videos',name..'.mp4'),b.root)
  assert(p.is_file(video),'missing video '..video);assert(p.is_file(PYTHON),'venv missing: run doctor')
  local static=options['--static-camera']==true
  local missing=missing_files(static)
  if #missing>0 then
    local lines={};for _,row in ipairs(missing)do lines[#lines+1]='  '..row[1]..'  <- '..row[2]end
    error('FlowHMR inputs missing (third_party/flowhmr/...):\n'..table.concat(lines,'\n'),0)
  end
  local run=p.join(WORK,'runs',name..'-'..stamp());p.mkdir_p(run)
  -- --overwrite: FlowHMR caches the 30 fps transcode, tracking and SAM features per video name and reuses them; a video
  -- regenerated under the same name would otherwise be captured from the old one's features (round 2 Honda did).
  local args={p.join(FLOWHMR,'run_v2m_demo_generation.py'),video,'--device','cuda:0','--overwrite'}
  if static then args[#args+1]='--static_camera' else args[#args+1]='--vggt_interval';args[#args+1]=options['--vggt-interval']or'10'end
  if options['--steps']then args[#args+1]='--steps';args[#args+1]=options['--steps']end
  -- --also Fh_A,Fh_B: these videos in the same run too (videos/<name>.mp4), the model loaded once under one lock (W15).
  local jobs={{name=name,video=video}}
  for also in(options['--also']or''):gmatch('[^,]+')do
    assert(also:match('^[A-Za-z][A-Za-z0-9_]*$')and not options['--video'],'--also takes clip names, without --video: '..also)
    local file=p.absolute(p.join(WORK,'videos',also..'.mp4'),b.root);assert(p.is_file(file),'missing video '..file)
    jobs[#jobs+1]={name=also,video=file};table.insert(args,#jobs+1,file)
  end
  for _,job in ipairs(jobs)do print('flowhmr infer: '..job.video)end
  local log,seconds=run_locked(PYTHON,args,{cwd=FLOWHMR,env={PYTHONUTF8='1',PYTHONIOENCODING='utf-8'},wait=wait_lock_seconds(0)},'flowhmr_infer',run)
  local results={}
  assert(log:find(('ok=%d failed=0'):format(#jobs),1,true),'FlowHMR failed; see '..run..'\n'..log:sub(-1500))
  for _,job in ipairs(jobs)do
    local stem=assert(job.video:match('([^/\\]+)%.[^.]+$'))
    local npz=p.join(FLOWHMR,'output',stem,'flowhmr_latest.npz')
    assert(p.is_file(npz),'FlowHMR wrote no '..npz..'; see '..run)
    local out=p.join(WORK,'motions',job.name..'.npz');p.mkdir_p(p.parent(out))
    p.write(out,assert(p.read(npz,true)),true,true)
    results[#results+1]={name=job.name,video=job.video,npz=out}
    print('flowhmr infer: wrote '..out)
  end
  local out=results[1].npz
  j.write(p.join(run,'summary.json'),{schema='omoba.flowhmr-infer.v1',name=name,video=video,static_camera=static,npz=out,seconds=seconds,clips=results},false)
  return out
end

-- The second the game starts each slot bound to this clip (StartSeconds in omfue's generated OmContentClasses.cpp, the
-- bindings scripts/lua_data's visuals hold, critical_start / cast_start): one value for all of them, or stop and ask for
-- --face-ramp-from (a clip two slots start at different seconds). A clip the game does not play yet: 0, said so.
local function game_start_seconds(name)
  local file=p.join(b.root,'omfue/Plugins/OmRuntime/Source/OmGenerated/Private/OmContentClasses.cpp')
  if not p.is_file(file)then return 0,'no '..file..': 0'end
  local seen,list={},{}
  for path,start,slot in p.read(file):gmatch('AddedClipsV1/([%w_]+/[%w_]+)%.[%w_]+"%)%)%);%s*Binding%.StartSeconds = ([%d%.%-]+)f;.-NativeAnimations%.Add%(FName%(TEXT%("([^"]+)"')do
    local hero,clip=path:match('^([%w_]+)/(.+)$')
    if clip==hero..'_'..name then
      local v=tonumber(start);seen[v]=true;list[#list+1]=('%s %s %g'):format(hero,slot,v)
    end
  end
  local values={};for v in pairs(seen)do values[#values+1]=v end
  if #values==0 then return 0,'not bound in the game yet (OmContentClasses.cpp): 0, pass --face-ramp-from if it will start later'end
  assert(#values==1,name..': the game starts its slots at different seconds ('..table.concat(list,', ')..'): pass --face-ramp-from')
  return values[1],'OmContentClasses.cpp: '..table.concat(list,', ')
end

function steps.bake(name)
  local motion=options['--synthetic']and'synthetic'or p.absolute(options['--npz']or p.join(WORK,'motions',name..'.npz'),b.root)
  assert(motion=='synthetic'or p.is_file(motion),'missing motion '..tostring(motion)..' (run infer, or pass --npz)')
  -- A gun shot's recoil laid on the capture by clip (styles.RECOIL_CLIP {capture frames..., deg=}; flowhmr_synth_recoil.py,
  -- idempotent, the capture kept as <name>.raw.npz; B 2026-11-29, 巡檢: 伊達 GunDashKW), off for any clip not listed. The
  -- prop track lays the same kick on a gun's heading and marks the frames for the frame check (status recoil). The
  -- hero_set's slot table styles.RECOIL does the same for its own runs.
  local rc_=(require('flowhmr_styles').RECOIL_CLIP or{})[name]
  if rc_ and motion~='synthetic'then
    local cmd_={'-I',p.join(b.root,'scripts/flowhmr_synth_recoil.py'),'--npz',motion,'--deg',tostring(rc_.deg or 12)}
    for _,at in ipairs(rc_)do cmd_[#cmd_+1]='--at';cmd_[#cmd_+1]=tostring(at)end
    local res_=r.run(PYTHON,cmd_,{cwd=b.root,check=false})
    assert(res_.exit_code==0,name..': styles.RECOIL_CLIP: flowhmr_synth_recoil.py failed: '..tostring(res_.stdout)..tostring(res_.stderr))
    print('flowhmr bake: '..(tostring(res_.stdout):match('OM_RECOIL[^\r\n]*')or'recoil laid')..' (styles.RECOIL_CLIP)')
  end
  local bake_dir=trial_dir(trial_env('OM_TRIAL_BAKED'),p.join(WORK,'baked'),'bake')
  local out=p.join(bake_dir,name..'.fbx');p.mkdir_p(p.parent(out))
  local args={'--library',LIBRARY,'--motion',motion,'--out',out,'--report',p.join(bake_dir,name..'.json')}
  -- C's start by clip (styles.FACE_RAMP_START, 巡檢 2026-11-24): the --face-ramp-* a formal bake was run with by hand, so a
  -- hero_set run (which passes none of them) bakes the clip the same way. Each one given on the command line wins over its own.
  local ramp_=(require('flowhmr_styles').FACE_RAMP_START or{})[name]
  if ramp_ then
    for _,pair in ipairs({{'--face-ramp-start','start'},{'--face-ramp-end','end'},{'--face-ramp-share','share'},{'--face-ramp-end-back','end_back'},{'--face-ramp-from','from'},{'--face-turn','turn'}})do
      local key,field=pair[1],pair[2]
      if options[key]==nil and ramp_[field]~=nil then
        options[key]=tostring(ramp_[field]);print(('flowhmr bake: %s %s (styles.FACE_RAMP_START)'):format(key,options[key]))
      end
    end
  end
  -- The loop's length by clip (styles.LOOP_RANGE {min,max}, capture frames; B 2026-11-29, 巡檢: 伊達 RunKW's 120 frames were
  -- 6.8 steps, so the seam jumped a foot, A jb52-54): it replaces --loop-min/--loop-max, given or not (the formal scripts
  -- still pass 120/121); off for any clip not listed.
  -- The chosen loop resampled to a frame count by clip (styles.LOOP_FRAMES; flowhmr_to_library.py --loop-frames, B 2026-11-29,
  -- 巡檢: 伊達 RunKW's 127-frame loop to the 4 s move spec), off for any clip not listed.
  -- The settle step also holds the feet's turn by clip (styles.SETTLE_STEP_TURN; flowhmr_to_library.py --settle-step-turn,
  -- B 2026-11-29, 巡檢: 伊達 GunDashKW's support foot swivelled in place), off for any clip not listed.
  if (require('flowhmr_styles').SETTLE_STEP_TURN or{})[name]and not options['--settle-step-turn']then options['--settle-step-turn']=true;print('flowhmr bake: --settle-step-turn (styles.SETTLE_STEP_TURN)')end
  -- The start blend's frames by clip (styles.START_BLEND_FRAMES; flowhmr_to_library.py --start-blend-frames, B 2026-11-30,
  -- 巡檢, weapon-in-mocap.md 2.7 第八段: 伊達 Critical3A), only with a --start-pose; off for any clip not listed.
  local sbf_=(require('flowhmr_styles').START_BLEND_FRAMES or{})[name]
  if sbf_ and options['--start-pose']and not options['--start-blend-frames']then options['--start-blend-frames']=tostring(sbf_);print('flowhmr bake: --start-blend-frames '..options['--start-blend-frames']..' (styles.START_BLEND_FRAMES)')end
  local lf_=(require('flowhmr_styles').LOOP_FRAMES or{})[name]
  if lf_ and options['--loop'] and not options['--loop-frames']then options['--loop-frames']=tostring(lf_);print('flowhmr bake: --loop-frames '..options['--loop-frames']..' (styles.LOOP_FRAMES)')end
  local lr_=(require('flowhmr_styles').LOOP_RANGE or{})[name]
  if lr_ and options['--loop']then
    options['--loop-min'],options['--loop-max']=tostring(lr_[1]),tostring(lr_[2])
    print(('flowhmr bake: --loop-min %s --loop-max %s (styles.LOOP_RANGE)'):format(options['--loop-min'],options['--loop-max']))
  end
  for _,key in ipairs({'--face','--face-frame','--root-motion','--first','--last','--ratio','--loop-min','--loop-max','--loop-shift','--loop-frames','--blend','--hold','--trim-level','--hand','--speed','--settle','--smooth','--start-pose','--start-blend','--start-blend-frames','--retime','--retime-windup','--retime-key','--cut','--face-turn','--face-strike','--face-ramp','--face-ramp-start','--face-ramp-share','--face-ramp-end','--face-ramp-from','--face-ramp-end-back','--seat-height'})do
    if options[key]then args[#args+1]=key;args[#args+1]=options[key]end
  end
  for _,flag in ipairs({'--loop','--trim','--ground','--face-weapon','--settle-step-turn'})do if options[flag]then args[#args+1]=flag end end
  -- C's turn lines up with the idle where the game starts the slot (OmAnimatedUnitActor SetPosition(StartSeconds)):
  -- with --face-ramp-start and no --face-ramp-from, the second comes from the game's own bindings (B 2026-11-24, 巡檢).
  if options['--face-ramp-start']and not options['--face-ramp-from']then
    local from_,where_=game_start_seconds(name)
    args[#args+1]='--face-ramp-from';args[#args+1]=tostring(from_)
    print(('flowhmr bake: --face-ramp-from %s (%s)'):format(tostring(from_),where_))
  elseif options['--face-ramp-from']then
    print('flowhmr bake: --face-ramp-from '..options['--face-ramp-from']..' (given)')
  end
  -- The spine leaned further back by clip (styles.SPINE_LEAN; flowhmr_to_library.py --spine-lean), off for any clip not listed.
  local lean_=(require('flowhmr_styles').SPINE_LEAN or{})[name]
  if lean_ then args[#args+1]='--spine-lean='..table.concat(lean_,',')end -- '=': a value may start with '-'
  -- A still hold dropped from the middle by clip (styles.CUT 'A:B' capture seconds; flowhmr_to_library.py --cut, B 2026-11-25).
  local cut_=(require('flowhmr_styles').CUT or{})[name]
  if cut_ and not options['--cut']then args[#args+1]='--cut';args[#args+1]=cut_;print('flowhmr bake: --cut '..cut_..' (styles.CUT)')end
  -- The upper body's rest turned back to SMPL's (styles.SPINE_UPRIGHT clip prefixes; flowhmr_to_library.py --spine-upright,
  -- 駝背 B 2026-11-25): only the heroes listed, so a rebake of anyone else's clip stays as delivered.
  for _,pre in ipairs(require('flowhmr_styles').SPINE_UPRIGHT or{})do
    if name:sub(1,#pre)==pre then args[#args+1]='--spine-upright';break end
  end
  -- Each arm turned out at the shoulder by clip (styles.ARM_ABDUCT {left,right}; flowhmr_to_library.py --arm-abduct), off for any clip not listed.
  local abd_=(require('flowhmr_styles').ARM_ABDUCT or{})[name]
  if abd_ then args[#args+1]='--arm-abduct';args[#args+1]=table.concat(abd_,',')end
  -- A treadmill run's planted foot moved back at one speed by clip (styles.TREADMILL_LOCK, true or CM above the lowest foot,
  -- default 4; flowhmr_to_library.py --treadmill-lock, B 2026-11-29, 巡檢), off for any clip not listed.
  -- The loop's seam moved off a foot's touchdown by clip (styles.LOOP_SHIFT, capture frames; flowhmr_to_library.py
  -- --loop-shift, B 2026-11-29, 巡檢: 伊達 RunKW), off for any clip not listed.
  local ls_=(require('flowhmr_styles').LOOP_SHIFT or{})[name]
  if ls_ and not options['--loop-shift']then args[#args+1]='--loop-shift';args[#args+1]=tostring(ls_);print('flowhmr bake: --loop-shift '..args[#args]..' (styles.LOOP_SHIFT)')end
  local tl_=(require('flowhmr_styles').TREADMILL_LOCK or{})[name]
  if tl_ then args[#args+1]='--treadmill-lock';args[#args+1]=tostring(type(tl_)=='number'and tl_ or 4);print('flowhmr bake: --treadmill-lock '..args[#args]..' (styles.TREADMILL_LOCK)')end
  -- The --settle tail as two steps by clip (styles.SETTLE_STEP, true or the lift in library cm, default 12;
  -- flowhmr_to_library.py --settle-step, B 2026-11-29, 巡檢 (b)), off for any clip not listed.
  local ss_=(require('flowhmr_styles').SETTLE_STEP or{})[name]
  if ss_ then args[#args+1]='--settle-step';args[#args+1]=tostring(type(ss_)=='number'and ss_ or 12);print('flowhmr bake: --settle-step '..args[#args]..' (styles.SETTLE_STEP)')end
  -- The weapon hand kept above the floor over a span (styles.WEAPON_FLOOR {from,to,hand,blade[,side]}; flowhmr_to_library.py
  -- --hand-floor, B 2026-11-29, 巡檢), off for any clip not listed: HAND library cm, the arm turned up at the shoulder;
  -- side 'r', 'l' or 'both' (both hands, a second weapon in the other: 伊達 DeathKW's pistol, 巡檢 2026-11-29).
  local floor_=(require('flowhmr_styles').WEAPON_FLOOR or{})[name]
  if floor_ and floor_.hand then
    args[#args+1]='--hand-floor';args[#args+1]=('%s:%s:%s:%s'):format(floor_.side or'r',floor_.from,floor_.to,floor_.hand)
    -- lift='elbow': only the upper arm turns, the forearm carried up keeping its turn (B 2026-11-29, 巡檢: 伊達 DeathKW).
    if floor_.lift=='elbow'then args[#args]=args[#args]..':elbow'end
    print('flowhmr bake: --hand-floor '..args[#args]..' (styles.WEAPON_FLOOR)')
  end
  -- The left arm held at another capture's frame by clip (styles.ARM_POSE_L '<clip>@<frame>'; flowhmr_to_library.py
  -- --arm-pose-l, B 2026-11-28, 巡檢: 伊達 borrows 淺井's two-handed clips one-handed), off for any clip not listed.
  local armpose_=(require('flowhmr_styles').ARM_POSE_L or{})[name]
  if armpose_ then
    -- '<clip>@<frame>[:<follow>]': follow 0..1 keeps that share of the clip's own collar and shoulder swing (巡檢 2026-11-28).
    local from_,at_=tostring(armpose_):match('^([%w_]+)@(%d+[:%d%.]*)$')
    assert(from_,name..': styles.ARM_POSE_L wants <clip>@<frame>[:<follow>], got '..tostring(armpose_))
    local npz_=p.join(FLOWHMR,'output',from_,'flowhmr_latest.npz')
    assert(p.is_file(npz_),name..': styles.ARM_POSE_L: no capture '..npz_)
    args[#args+1]='--arm-pose-l';args[#args+1]=npz_..'@'..at_;print('flowhmr bake: --arm-pose-l '..armpose_..' (styles.ARM_POSE_L)')
  end
  run_blender('flowhmr_to_library.py',args,'bake '..name)
  assert(p.is_file(out),'bake wrote nothing');print('flowhmr bake: wrote '..out)
  return out
end

function steps.verify_ue(names)
  local exe,file=editor(),project()
  local clips,reports={},{}
  for _,clip in ipairs(names)do
    local report=j.read(p.join(BAKED_DIR,clip..'.json'))
    clips[#clips+1]={name=clip,fbx=p.join(BAKED_DIR,clip..'.fbx'),probe_frame=report.probe_frame};reports[clip]=report
  end
  local s=stamp();local plan_file,result_file=p.join(UE_PROJECT_DIR,'plan-'..s..'.json'),p.join(UE_PROJECT_DIR,'result-'..s..'.json')
  j.write(plan_file,{library=LIBRARY,clips=clips,result=result_file},false)
  local result=r.run(exe,{file,'-run=pythonscript','-script='..p.join(b.root,'scripts/flowhmr_ue_verify.py'),'-unattended','-nop4','-nosplash',
    '-nopause','-NullRHI','-NoSound','-NoLiveCoding','-abslog='..p.join(UE_PROJECT_DIR,'engine-'..s..'.log')},{cwd=UE_PROJECT_DIR,check=false,env={OM_FLOWHMR_VERIFY_PLAN=plan_file}})
  assert(p.is_file(result_file),'no verify result; see '..p.join(UE_PROJECT_DIR,'engine-'..s..'.log'))
  local value=j.read(result_file);assert(result.exit_code==0 and value.success,'UE import failed: '..tostring(value.error))
  local failures={}
  for _,row in ipairs(value.clips)do
    local report=reports[row.name]
    -- UE counts frame intervals; Blender writes keys. Unreal's Y axis is Blender's -Y.
    if not row.frames or row.frames~=report.frames-1 then failures[#failures+1]=row.name..': frames '..tostring(row.frames)..' vs '..report.frames..' keys'end
    for bone,blend in pairs(report.probe_world_cm)do
      local ue=row.probe_ue_cm and row.probe_ue_cm[bone]
      local err=ue and math.max(math.abs(ue[1]-blend[1]),math.abs(ue[2]+blend[2]),math.abs(ue[3]-blend[3]))or math.huge
      if err>0.5 then failures[#failures+1]=('%s: %s off by %.2f cm'):format(row.name,bone,err)end
    end
    print(('flowhmr verify-ue: %s %d frame intervals %.2f s, %d bone tracks, probe frame %d matched'):format(row.name,row.frames or -1,row.seconds or -1,row.bones_tracked or -1,report.probe_frame))
  end
  assert(#failures==0,'UE import differs from the bake:\n'..table.concat(failures,'\n'))
  print('flowhmr verify-ue: PASS '..result_file)
end

-- Unit-scale centimeter copies for the scratch project (scripts/flowhmr_normalize_rig.py explains why).
-- A normalized copy is reused only when <out>.src names this very source (its path and time) and the copy's own time
-- (B 2026-11-24, 巡檢): a private trial's retarget (its own clip.lua copy, OM_TRIAL_BAKED) wrote rigs/clips/<name>.fbx from
-- the trial's bake, newer than the shared bake, so a later shared retarget would take it as fresh (本多 Critical3, 真田 Attack2 were overwritten; neither was reused).
-- A copy without the record, or written over since, is normalized again.
local function normalized(source,out,kind)
  local function stamp_of() return table.concat({p.absolute(source,b.root),tostring(p.attributes(source).modification),kind,
    tostring(p.attributes(out).modification)},'|') end
  local rec=out..'.src'
  local fresh=p.is_file(out)and p.is_file(rec)and p.read(rec)==stamp_of()
    and p.attributes(out).modification>=p.attributes(p.join(b.root,'scripts/flowhmr_normalize_rig.py')).modification
  if not fresh then p.mkdir_p(p.parent(out));run_blender('flowhmr_normalize_rig.py',{source,out,kind},'normalize '..out);p.write(rec,stamp_of(),true)end
  return out
end

-- The hero's weapon as the game attaches it (moba_tripo_hero_visuals.lua weapons and grip_transform), for the renders;
-- nil for a hero without one or with --no-weapon.
-- set: a slot set's own weapon (moba_tripo_hero_visuals weapons <hero>.sets, e.g. 伊達 種子島 gun): the clips that set plays
-- are retargeted and gripped with that weapon (--weapon-set; add-to-game --set-clips), 2026-11-16 伊達 R 槍管上翹.
-- grip_transform of moba_tripo_hero_visuals.lua for a weapon row drawn at scale s: the palm at (0,-7,0) of the ideal hand
-- frame, the grip point (grip, 0, center_z) in it; the translation and rotation the attachment takes.
-- sx: the drawn length along the weapon's X (the grip's offset); s: the section's (center_z), the motion's length
-- (使用者 2026-11-23「武器長度夠了，但太粗了」).
local placed0
-- grip_turn (moba_tripo_hero_visuals.lua grip_placed, B 2026-11-30, weapon-in-mocap.md 2.7 第十二段: 伊達's katana): the
-- weapon turned about the palm (0,-7,0), its rotation replaced, the same as the game draws it.
local function placed(w,s,sx)
  local t,rot=placed0(w,s,sx)
  local g=w.grip_turn
  if g then
    local d,m={t[1],t[2]+7,t[3]},g.axes
    t={m[1][1]*d[1]+m[1][2]*d[2]+m[1][3]*d[3],-7+m[2][1]*d[1]+m[2][2]*d[2]+m[2][3]*d[3],m[3][1]*d[1]+m[3][2]*d[2]+m[3][3]*d[3]}
    rot={g.rotation[1],g.rotation[2],g.rotation[3]}
  end
  return t,rot
end
placed0=function(w,s,sx)
  local gx=w.grip*100
  sx=sx or s
  -- hand_l: turned over about its length, as the game's grip_transform (伊達政宗's left-hand gun, 使用者 2026-11-23).
  if w.along=='fingers'and w.hand=='hand_l'then return {0,-7+sx*gx,s*w.center_z},{0,-90,180}
  elseif w.along=='fingers'then return {0,-7+sx*gx,-s*w.center_z},{0,-90,0}
  -- twist: the weapon turned about the fingers through the grip point (moba_tripo_hero_visuals.lua grip_transform).
  elseif w.twist then
    local pitch=(w.hand=='hand_r' and 90 or -90)+w.twist;local c,sn=math.cos(math.rad(pitch)),math.sin(math.rad(pitch))
    local g,cz=sx*gx,(w.roll==180 and -1 or 1)*s*w.center_z
    return {-(g*c-cz*sn),-7,-(g*sn+cz*c)},{pitch,0,w.roll or 0}
  elseif w.hand=='hand_r' then return {(w.roll==180 and -1 or 1)*s*w.center_z,-7,-sx*gx},{90,0,w.roll or 0}end
  return {-(w.roll==180 and -1 or 1)*s*w.center_z,-7,sx*gx},{-90,0,w.roll or 0}
end

-- The weapon as the game draws it (moba_tripo_hero_visuals.lua drawn_length / katana_hilt_kept, 使用者 2026-11-19「3d人物模型
-- 的武器被縮的太短小了 要修正」): only the demo's renders (the acceptance videos) hang it; the retarget, the diag and the
-- weapon check keep weapon_spec's (the motion's) length. nil where the game draws the motion's weapon.
local function drawn_spec(hero,set,clip)
  local text=p.read(VISUALS_FILE)
  local lengths=text:match('local drawn_length=(%b{})');local kept=text:match('local katana_hilt_kept=(%b{})')
  -- axe_head_kept: an axe drawn as its own weapon_axe_<hero> (the haft lengthened, the head kept), as a katana.
  local axes=text:match('local axe_head_kept=(%b{})');axes=axes and assert(load('return '..axes,'axes','t',{}))()or{}
  -- pole_shaft_long: a pole drawn as its own weapon_tonbokiri_<hero> (the shaft lengthened, the head kept; 使用者 2026-12-17).
  local poles=text:match('local pole_shaft_long=(%b{})');poles=poles and assert(load('return '..poles,'poles','t',{}))()or{}
  -- drawn_section: the drawn Y, Z where calibrated against the source (moba_tripo_hero_visuals.lua, 使用者 2026-11-29).
  local sections=text:match('local drawn_section=(%b{})');sections=sections and assert(load('return '..sections,'sections','t',{}))()or{}
  -- drawn_grip_offset: the grip moved in the ideal hand frame where the calibrated section left the fist open (cm, added to
  -- the translation; moba_tripo_hero_visuals.lua grip_placed, weapon-in-mocap.md 2.6).
  local offsets=text:match('local drawn_grip_offset=(%b{})');offsets=offsets and assert(load('return '..offsets,'offsets','t',{}))()or{}
  if not lengths then return nil end
  lengths=assert(load('return '..lengths,'drawn','t',{}))();kept=kept and assert(load('return '..kept,'kept','t',{}))()or{}
  local row
  for body in text:gmatch('\n%s*'..hero..'=(%b{})')do if body:match('^{mesh=')then row=body break end end
  if not row then return nil end
  local w=assert(load('return '..row,'weapon','t',{}))()
  -- grip_clips (B 2026-12-01, 巡檢, weapon-in-mocap.md 第十三段補充): a clip listed holds the weapon with that grip_turn
  -- (伊達's KY clips, the handshake grip), as the game's held weapon does while it plays.
  if clip and not(set or options['--weapon-set'])then
    for _,g in ipairs(w.grip_clips or{})do for _,c in ipairs(g.clips or{})do if c==clip then w.grip_turn=g.grip_turn end end end
  end
  set=set or options['--weapon-set'];local key=hero
  if set then w=assert((w.sets or{})[set],hero..' has no weapon set '..set);key=hero..':'..set end
  -- drawn_as: another hero's drawn mesh, shared as is, as moba_tripo_hero_visuals.lua drawn() (巡檢 2026-11-24: the katana
  -- heroes without a mesh of their own borrow weapon_katana_tokugawa_ieyasu; the acceptance video draws what the game does).
  local sec,off=sections[key],offsets[key]
  if w.drawn_as then key=w.drawn_as end
  local mesh,s=w.mesh,w.length
  if kept[key]and w.mesh=='weapon_katana'then mesh='weapon_katana_'..key
  elseif axes[key]and w.mesh=='weapon_war_axe'then mesh='weapon_axe_'..key
  elseif lengths[key]then s=lengths[key]elseif not sec then return nil end
  if poles[key]and w.mesh=='weapon_tonbokiri'then mesh='weapon_tonbokiri_'..key end
  local fbx=p.join(b.root,'omfue/SourceArt/Structures/TripoStaticV1',mesh,mesh..'.fbx');assert(p.is_file(fbx),'missing drawn weapon '..fbx)
  -- Lengthened along X; the section stays the motion's unless drawn_section calibrates it (moba_tripo_hero_visuals.lua
  -- scale_of, grip_transform: center_z goes with the drawn Z).
  local sy,sz=sec and sec.y or w.length,sec and sec.z or w.length
  local t,rot=placed(w,sz,s)
  if off then t={t[1]+off[1],t[2]+off[2],t[3]+off[3]}end
  local xyz=(s~=w.length or sy~=w.length or sz~=w.length)and {s,sy,sz}or nil
  return {mesh=mesh,fbx=fbx,scale=s,scale_xyz=xyz,translation_cm=t,rotation_deg=rot,grip=w.grip,center_z=w.center_z,
    material_like=mesh~=w.mesh and w.mesh or nil}
end

local function weapon_spec(hero,set,clip)
  if options['--no-weapon']then return nil end
  local text=p.read(VISUALS_FILE)
  local row
  for body in text:gmatch('\n%s*'..hero..'=(%b{})')do if body:match('^{mesh=')then row=body break end end
  if not row then return nil end
  local w=assert(load('return '..row,'weapon','t',{}))()
  -- grip_clips (B 2026-12-01, 巡檢, weapon-in-mocap.md 第十三段補充): a clip listed holds the weapon with that grip_turn
  -- (伊達's KY clips, the handshake grip), as the game's held weapon does while it plays.
  if clip and not(set or options['--weapon-set'])then
    for _,g in ipairs(w.grip_clips or{})do for _,c in ipairs(g.clips or{})do if c==clip then w.grip_turn=g.grip_turn end end end
  end
  set=set or options['--weapon-set']
  if set then w=assert((w.sets or{})[set],hero..' has no weapon set '..set)end
  local fbx=p.join(b.root,'omfue/SourceArt/Structures/TripoStaticV1',w.mesh,w.mesh..'.fbx')
  if not p.is_file(fbx)then return nil end
  -- grip_transform of moba_tripo_hero_visuals.lua: the palm at (0,-7,0) of the ideal hand frame, the tip on the thumb
  -- side; flowhmr_ue_retarget.py fist_spec carries it onto the rig's own fist as the game does (OmFistGrip).
  local s=w.length
  local t,rot=placed(w,s)
  -- Two-handed (the style's weapon class holds with both hands; flowhmr_styles.lua): the clip's left hand goes on the
  -- shaft (flowhmr_ue_retarget.py two_hand_fix). Only for a weapon on hand_r; --one-hand turns it off.
  local styles=require('flowhmr_styles')
  local class=not set and(styles.HEROES[hero]or{}).weapon or styles.MESH_CLASS[w.mesh]
  local kind=class and styles.WEAPONS[class]
  local hands_ok=kind and w.hand=='hand_r' and not w.both_hands and not options['--one-hand']
  local two=hands_ok and kind.hand=='both' and class~='dual_pistol'
  -- A katana: both hands only where the captured hands are together (two_hand_mode 'close', 2026-11-15).
  local close=hands_ok and kind.close_hands and not two
  return {mesh=w.mesh,fbx=fbx,bone=w.hand,scale=s,translation_cm=t,rotation_deg=rot,grip=w.grip,center_z=w.center_z,
    two_hand=(two or close) or nil,two_hand_mode=close and 'close' or nil}
end

-- The second weapon, in the other hand (openspec per-hand-weapon-mocap; 巡檢 2026-11-24 濃姬雙槍、伊達刀槍): for the clips
-- listed in flowhmr_styles.lua OFFHAND only. From the hero's weapon row: both_hands mirrors the main weapon onto the other
-- hand (the game's weapon_l, moba_tripo_hero_visuals.lua), a set with offhand=true is that set's weapon (伊達's gun).
-- Exactly one of the two, or an error. Returns the spec as weapon_spec does, held one-handed, plus set and class.
local function offhand_spec(hero)
  local text=p.read(VISUALS_FILE)
  local row
  for body in text:gmatch('\n%s*'..hero..'=(%b{})')do if body:match('^{mesh=')then row=body break end end
  assert(row,hero..' has no weapon')
  local main=assert(load('return '..row,'weapon','t',{}))()
  local found={}
  if main.both_hands then
    local m={};for k,v in pairs(main)do if k~='sets'and k~='both_hands'then m[k]=v end end
    m.hand=main.hand=='hand_r'and'hand_l'or'hand_r'
    found[#found+1]={w=m}
  end
  local sets={};for set in pairs(main.sets or{})do sets[#sets+1]=set end;table.sort(sets)
  for _,set in ipairs(sets)do if main.sets[set].offhand then found[#found+1]={w=main.sets[set],set=set}end end
  assert(#found==1,hero..': OFFHAND needs exactly one second weapon (both_hands, or one set with offhand=true), found '..#found)
  local w,set=found[1].w,found[1].set
  assert(w.hand~=main.hand,hero..': the second weapon must be in the other hand')
  local fbx=p.join(b.root,'omfue/SourceArt/Structures/TripoStaticV1',w.mesh,w.mesh..'.fbx')
  assert(p.is_file(fbx),'missing weapon '..fbx)
  local t,rot=placed(w,w.length)
  local class=require('flowhmr_styles').MESH_CLASS[w.mesh]
  return {mesh=w.mesh,fbx=fbx,bone=w.hand,scale=w.length,translation_cm=t,rotation_deg=rot,grip=w.grip,center_z=w.center_z,
    set=set,class=class}
end

-- The weapon's whole pose fitted with its mesh (scripts/flowhmr_weapon6d.py, styles.WEAPON6D; weapon-in-mocap.md 2.7, 巡檢
-- 2026-11-30: 伊達 only) on top of the line track `base` (its camera): the fitted track, or nil where the clip's prefix is
-- not listed, the kind is not a blade or a gun, the key has no painted colours, the motion is mirrored, or OM_WEAPON6D=0;
-- also nil after the fit unless styles.WEAPON6D drive (check only, the default since 2026-11-30).
-- Kept next to the line track as <key>.6d.json, fitted again when the base track, the script, the colours, the mesh or
-- the settings change.
local function weapon6d(name,key,kind,hand,base,prop_dir,mirror)
  if os.getenv('OM_WEAPON6D')=='0'or mirror or(kind~='blade'and kind~='gun')then return nil end
  local styles=require('flowhmr_styles')
  local cfg
  for pre,c in pairs(styles.WEAPON6D or{})do if name:sub(1,#pre)==pre then cfg=c end end
  if not(cfg and cfg[kind])then return nil end
  if cfg.keep_line and cfg.keep_line[key]then
    print('flowhmr weapon6d: '..key..' keeps the line track (styles.WEAPON6D keep_line)')
    return nil
  end
  local colors_file=p.join(b.root,'scripts/flowhmr_prop_colors.json')
  if not j.read(colors_file)[key]then
    print('flowhmr weapon6d: '..key..' has no painted colours, keeps the line track')
    return nil
  end
  local w=cfg[kind]
  -- A clip held with another grip (visuals grip_clips, B 2026-12-01, weapon-in-mocap.md 第十三段補充): the fit's attach is
  -- that grip's rotation, as the game draws it; every other clip keeps styles' attach (and its fit).
  local attach=w.attach
  if kind=='blade'and not key:find('#',1,true)then
    local ws_=weapon_spec(hero_option(),nil,name)
    local w0_=weapon_spec(hero_option())
    if ws_ and w0_ and table.concat(ws_.rotation_deg,',')~=table.concat(w0_.rotation_deg,',')then
      attach=table.concat(ws_.rotation_deg,',')
      print('flowhmr weapon6d: '..key..' attach '..attach..' (visuals grip_clips)')
    end
  end
  local fbx=p.join(b.root,'omfue/SourceArt/Structures/TripoStaticV1',w.mesh,w.mesh..'.fbx')
  assert(p.is_file(fbx),'flowhmr weapon6d: missing weapon '..fbx)
  local mesh_dir=p.join(prop_dir,'weapon6d_mesh');p.mkdir_p(mesh_dir)
  local npz=p.join(mesh_dir,w.mesh..'.npz')
  local mscript=p.join(b.root,'scripts/flowhmr_weapon6d_mesh.py')
  if not(p.is_file(npz)and p.attributes(npz).modification>=p.attributes(fbx).modification
    and p.attributes(npz).modification>=p.attributes(mscript).modification)then
    run_blender('flowhmr_weapon6d_mesh.py',{fbx,npz},'weapon6d mesh '..w.mesh)
  end
  local script=trial_env('OM_TRIAL_WEAPON6D')and p.absolute(trial_env('OM_TRIAL_WEAPON6D'),b.root)or p.join(b.root,'scripts/flowhmr_weapon6d.py')
  -- The camera fitted to the gloves and the feet for the clips listed (styles.WEAPON6D camera, by clip; B 2026-11-30, 巡檢,
  -- weapon-in-mocap.md 2.7 第十二段): the fit sees the video through it, the line track keeps its own.
  local cam_=cfg.camera and cfg.camera[name]
  cam_=cam_ and table.concat(cam_,',')or nil
  -- The line track by its content, not its time (B 2026-11-30: another session's edit to flowhmr_prop_hints.json tracked the
  -- line again to the same rows, and the fit made for it was fitted again): a checksum of the base file in the settings.
  local base_text=p.read(base)
  local ck_=0
  for i_=1,#base_text do ck_=(ck_*31+base_text:byte(i_))%2147483647 end
  local sig=table.concat({w.mesh,w.scale,w.grip,attach,tostring(cfg.rest_height),table.concat(w.args,' ')},'|')
    ..(cam_ and('|camera '..cam_)or'')..'|base '..#base_text..':'..ck_
  local out=p.join(prop_dir,key..'.6d.json')
  local fresh=p.is_file(out)
  for _,f in ipairs({script,colors_file,npz})do fresh=fresh and p.attributes(out).modification>=p.attributes(f).modification end
  if fresh then
    local old=j.read(out)
    fresh=old.method=='weapon6d'and type(old.weapon6d)=='table'and old.weapon6d.sig==sig and old.grip_hand==hand
  end
  if not fresh then
    local args_={'-I',script,'--name',name,'--key',key,'--kind',kind,'--grip-hand',hand,'--base',base,'--mesh',npz,
      '--scale',w.scale,'--grip',' '..w.grip,'--attach',' '..attach,'--rest-height',tostring(cfg.rest_height),'--sig',sig,
      '--out',out,'--overlay',p.join(prop_dir,key..'.6d.png')}
    if cam_ then args_[#args_+1]='--camera='..cam_ end   -- one token: the value starts with '-'
    for _,v in ipairs(w.args)do args_[#args_+1]=v end
    local result=r.run(PYTHON,args_,{cwd=b.root,check=false})
    for line in(result.stdout or''):gmatch('[^\n]+')do if line:find('OM_W6D '..key..':',1,true)then print(line)end end
    assert(result.exit_code==0 and p.is_file(out),'flowhmr weapon6d: '..key..' failed: '..tostring(result.stdout):sub(-800)..tostring(result.stderr):sub(-1200))
  end
  local track=j.read(out)
  print(('flowhmr weapon6d: %s %s fitted with its mesh (styles.WEAPON6D), iou median %s, tip error %% median %s'):format(key,kind,
    tostring(track.weapon6d.summary.iou_median),tostring(track.weapon6d.summary.tip_err_pct_median)))
  -- Check only unless styles.WEAPON6D drive (巡檢 2026-11-30, weapon-in-mocap.md 2.7 第五段: with the fitted turn the
  -- game's wrist needed 86-118 degrees, the forearm pushed 16-48 degrees off the clip's and the pistol 31-37 off its
  -- forearm, against 0 and 5-14 with the line): the fit stays as <key>.6d.json for flowhmr_weapon_check.py's contour
  -- fit, and the line drives the weapon. OM_WEAPON6D_DRIVE=1 drives with it for a trial.
  -- drive_kinds: the kinds the fit turns (styles.WEAPON6D drive_kinds; B 2026-11-30, 巡檢, 2.7 第十二段: the blade; the
  -- pistols keep the line, their fit stays for the checker). All kinds where not given.
  if not((cfg.drive or os.getenv('OM_WEAPON6D_DRIVE')=='1')and(not cfg.drive_kinds or cfg.drive_kinds[kind]))then
    print('flowhmr weapon6d: '..key..' check only (styles.WEAPON6D drive off), the line track drives the weapon')
    return nil
  end
  return track
end

-- The held prop's direction measured on the video (scripts/flowhmr_prop_track.py; 使用者 2026-11-15「武器還是歪的」),
-- per frame of the baked clip: the bake's source frame of each clip frame (report.speed.source_frames, else first + k).
-- nil when the capture has no FlowHMR camera output or the tracker finds nothing.
-- The fit with the line track's direction on the clip frames listed (styles.WEAPON6D_LINE_SPANS[key] = {spans={{a,b},...},
-- sigma=n}: clip frames from 0, both ends in; sigma the seam's Gaussian in clip frames): a weight per clip frame, 0 on the
-- spans and 1 elsewhere, smoothed, then carried to the capture's rows through the bake's source frames (before the first
-- and after the last the end weights). Where the weight is under 1 the axis, the edge, the heading and the world line are
-- the normalized blend; under 0.5 the row counts as the line's (how, the picture angle). The fit's own pose (r6d, t6d) stays
-- for the checker's contour. katana2h's eye on 伊達 AttackKW2 0-7: the fit hid the blade behind the head.
local function weapon6d_line_spans(six,line,report,ls,key)
  local sp=report.speed
  local sf={}
  if type(sp)=='table'and sp~=j.null and type(sp.source_frames)=='table'then for _,v in ipairs(sp.source_frames)do sf[#sf+1]=tonumber(v)end
  else for k=0,report.frames-1 do sf[#sf+1]=report.first+k end end
  local K=#sf
  local wk={}
  for k=1,K do wk[k]=1.0 end
  for _,ab in ipairs(ls.spans)do for k=ab[1],ab[2]do if k+1>=1 and k+1<=K then wk[k+1]=0.0 end end end
  local sig=tonumber(ls.sigma)or 0
  if sig>0 then
    local r=math.ceil(3*sig);local g,gs={},0
    for i=-r,r do g[i]=math.exp(-0.5*(i/sig)^2);gs=gs+g[i]end
    local sm={}
    for k=1,K do local a=0;for i=-r,r do a=a+g[i]*wk[math.max(1,math.min(K,k+i))]end;sm[k]=a/gs end
    wk=sm
  end
  local function at(x)
    if x<=sf[1]then return wk[1]end
    if x>=sf[K]then return wk[K]end
    for k=1,K-1 do if x<=sf[k+1]then local t=(x-sf[k])/(sf[k+1]-sf[k]);return wk[k]+(wk[k+1]-wk[k])*t end end
    return wk[K]
  end
  local fields={'torso','face_torso','heading','face_heading','world'}
  local n=0
  for i,row in ipairs(six.rows)do
    local w=at(i-1)
    local lr=line.rows[i]
    if w<0.999 and type(lr)=='table'then
      n=n+1
      for _,f in ipairs(fields)do
        local u,v=row[f],lr[f]
        if type(u)=='table'and type(v)=='table'then
          local x={w*u[1]+(1-w)*v[1],w*u[2]+(1-w)*v[2],w*u[3]+(1-w)*v[3]}
          local L=math.sqrt(x[1]^2+x[2]^2+x[3]^2)
          if L>1e-6 then row[f]={x[1]/L,x[2]/L,x[3]/L}end
        elseif w<0.5 and v~=nil then row[f]=v end
      end
      row.how=w>=0.5 and'6d'or'line';row.mix_w6d=w
      if w<0.5 and lr.img_deg~=nil then row.img_deg=lr.img_deg end
    end
  end
  six.line_spans=ls
  print(('flowhmr weapon6d: %s takes the line track on clip frames %s, %d capture rows blended (styles.WEAPON6D_LINE_SPANS)'):format(
    key,j.encode(ls.spans),n))
  return six
end

local function prop_aim(name,report,weapon,suffix)
  if options['--no-prop-track']then return nil end
  -- A synthetic weapon run (weapon-run below): no video of its own; the walk's measured direction at the held frame, every key.
  if report.synthetic=='weapon_run'then
    local from,src=tostring(report.aim_from or''):match('^([%w_]+)@([%d%.]+)$')
    if not from then return nil end
    local walk=j.read(p.join(BAKED_DIR,from..'.json'))
    local aim=prop_aim(from,walk,weapon)
    if not aim then return nil end
    local k=math.max(1,math.min(#aim.torso,math.floor(tonumber(src)-(walk.first or 0)+0.5)+1))
    local torso,conf={},{}
    for i=1,report.frames do torso[i]=aim.torso[k];conf[i]=1.0 end
    print(('flowhmr prop track: %s takes %s frame %s, %.2f %.2f %.2f (torso right, up, forward)'):format(name,from,src,aim.torso[k][1],aim.torso[k][2],aim.torso[k][3]))
    return {torso=torso,conf=conf,kind=aim.kind}
  end
  -- The second weapon held still in another capture's hand by clip (styles.OFFHAND_AIM_FROM '<clip>@<frame>', B 2026-11-28,
  -- 巡檢): the clip's own video has that hand on the hilt, so the donor's measured direction at that frame, every key.
  local held_=suffix and(require('flowhmr_styles').OFFHAND_AIM_FROM or{})[name]
  if held_ then
    local from,src=tostring(held_):match('^([%w_]+)@(%d+)$')
    assert(from,name..': styles.OFFHAND_AIM_FROM wants <clip>@<frame>, got '..tostring(held_))
    local donor=j.read(p.join(BAKED_DIR,from..'.json'))
    local aim=prop_aim(from,donor,weapon,suffix)
    assert(aim,name..': styles.OFFHAND_AIM_FROM: no '..suffix..' track for '..from)
    local k=math.max(1,math.min(#aim.torso,math.floor(tonumber(src)-(donor.first or 0)+0.5)+1))
    local torso,conf,face={},{},aim.face and aim.face[k]and{}or nil
    for i=1,report.frames do torso[i]=aim.torso[k];conf[i]=1.0;if face then face[i]=aim.face[k]end end
    print(('flowhmr prop track: %s%s takes %s frame %s, %.2f %.2f %.2f (torso right, up, forward)'):format(name,suffix,from,src,aim.torso[k][1],aim.torso[k][2],aim.torso[k][3]))
    -- Held to its forearm for the clips listed (styles.OFFHAND_AIM_FOLLOW_ARM; B 2026-11-29, 巡檢: 伊達 Critical3A's pistol
    -- kept in the torso's frame turned 7 to 32 degrees off the forearm against IdleK2's 19 while ARM_POSE_L let the arm
    -- follow the clip's shoulder): the donor's captured forearm at that frame goes with it, and retarget weapon_aim keeps
    -- the weapon's turn from it on the game's forearm every key. Off for any clip not listed.
    local ff_=nil
    if(require('flowhmr_styles').OFFHAND_AIM_FOLLOW_ARM or{})[name]==true then
      local npz_=p.join(WORK,'motions',from..'.npz')
      assert(p.is_file(npz_),name..': styles.OFFHAND_AIM_FOLLOW_ARM: no capture '..npz_)
      local res_=r.run(PYTHON,{'-I',p.join(dir,'flowhmr_forearm_at.py'),'--npz',npz_,'--frame',tostring(src),'--hand',suffix:sub(-1)},{cwd=b.root,check=false})
      local x_,y_,z_=tostring(res_.stdout):match('OM_FOREARM (%S+) (%S+) (%S+)')
      assert(res_.exit_code==0 and x_,name..': styles.OFFHAND_AIM_FOLLOW_ARM: flowhmr_forearm_at.py failed: '..tostring(res_.stdout)..tostring(res_.stderr))
      ff_={tonumber(x_),tonumber(y_),tonumber(z_)}
      print(('flowhmr prop track: %s%s held to the forearm, %s frame %s forearm %.2f %.2f %.2f (styles.OFFHAND_AIM_FOLLOW_ARM)'):format(name,suffix,from,src,ff_[1],ff_[2],ff_[3]))
    end
    return {torso=torso,conf=conf,kind=aim.kind,face=face,follow_forearm=ff_}
  end
  local styles=require('flowhmr_styles')
  local class=styles.MESH_CLASS[weapon.mesh]
  local kind=(class=='katana'or class=='nodachi'or class=='tanto')and'blade'or(class=='matchlock'or class=='dual_pistol')and'gun'
    or(class=='bow'or class=='short_bow')and'bow'or(class=='great_spear'or class=='cross_spear')and'spear'or'haft'
  -- A mirrored motion (flowhmr_synth_release.py --mirror): the video's hand on the prop is the other one, and the measured
  -- direction comes back with its right component flipped (the torso frame mirrors as (-right, up, forward)).
  local synth=p.join(WORK,'motions',name..'.synth.json')
  local mirror=p.is_file(synth)and j.read(synth).mirror==true
  local hand=(weapon.bone=='hand_l')~=mirror and'l'or'r'
  -- suffix: the second weapon's track and colours, <name>#<hand> (offhand_spec); the main weapon's as before.
  local key=name..(suffix or'')
  local prop_dir=trial_dir(TRIAL_PROP,p.join(WORK,'prop'),'prop track')
  local out=p.join(prop_dir,key..'.json');p.mkdir_p(p.parent(out))
  local script=trial_env('OM_TRIAL_PROP_SCRIPT')and p.absolute(trial_env('OM_TRIAL_PROP_SCRIPT'),b.root)or p.join(b.root,'scripts/flowhmr_prop_track.py')
  local video=p.join(FLOWHMR,'output',name,name..'_30fps.mp4')
  local fresh=p.is_file(out)and p.attributes(out).modification>=p.attributes(script).modification
    and(not p.is_file(video)or p.attributes(out).modification>=p.attributes(video).modification)
  -- The hand-marked tips (長槍 session 2026-11-17: a changed hint kept 本多 Move's old track).
  local hints=p.join(b.root,'scripts/flowhmr_prop_hints.json')
  fresh=fresh and(not p.is_file(hints)or p.attributes(out).modification>=p.attributes(hints).modification)
  -- The painted props' colours (flowhmr_prop_colors.json, 2026-11-17 彩色重拍) the same way.
  local colors=p.join(b.root,'scripts/flowhmr_prop_colors.json')
  fresh=fresh and(not p.is_file(colors)or p.attributes(out).modification>=p.attributes(colors).modification)
  -- A gun's synthetic recoil lives in the motion (om_recoil, flowhmr_prop_track.py lays it on the heading): a motion newer
  -- than the track (火槍 session 2026-11-18: 雜賀 StageVolley's 16-degree kicks never reached the game) tracks again.
  local motion=p.join(WORK,'motions',name..'.npz')
  fresh=fresh and(kind~='gun'or not p.is_file(motion)or p.attributes(out).modification>=p.attributes(motion).modification)
  -- The camera fitted with physical bounds for the clips listed (styles.CAM_CONSTRAINED, 巡檢 2026-11-18).
  local constrained=require('flowhmr_styles').CAM_CONSTRAINED[name]==true
  -- The camera refitted constrained where the free fit is no place to hold it, for the clips whose names start with a prefix
  -- listed (styles.CAM_AUTO_CONSTRAIN, B 2026-11-28, 巡檢: 伊達 only) and not in CAM_AUTO_SKIP; never with CAM_LEVEL or
  -- CAM_CONSTRAINED (their own camera rules stand). flowhmr_prop_track.py --auto-constrain-camera.
  local auto_cam=false
  do local st_=require('flowhmr_styles')
    if not constrained and not((st_.CAM_LEVEL or{})[name])and not((st_.CAM_AUTO_SKIP or{})[name])then
      for _,pre in ipairs(st_.CAM_AUTO_CONSTRAIN or{})do if name:sub(1,#pre)==pre then auto_cam=true break end end
    end
  end
  -- Its pitch held level for the clips listed (styles.CAM_LEVEL, B 2026-11-23); off for every other clip.
  local level=(require('flowhmr_styles').CAM_LEVEL or{})[name]==true
  -- The camera as given for the clips listed (styles.CAM_FIXED, B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第九段: 伊達
  -- GunAttack2G3F, fitted offline to the gloves and the ankles); off for every other clip.
  local cam_fixed=(require('flowhmr_styles').CAM_FIXED or{})[name]
  cam_fixed=cam_fixed and table.concat(cam_fixed,',')or nil
  -- An undrawn bow kept near the picture's plane for the clips listed (styles.BOW_IN_PLANE, 稻姬 CastB 2026-11-24).
  local in_plane=kind=='bow'and(require('flowhmr_styles').BOW_IN_PLANE or{})[name]==true
  -- A bow filmed side-on the whole clip, drawn frames too (styles.BOW_IN_PLANE_ALL, 玉子 R29, B 2026-12-16).
  local in_plane_all=kind=='bow'and(require('flowhmr_styles').BOW_IN_PLANE_ALL or{})[name]==true
  -- A gun leaning toward or away from the camera as the gripping forearm does for the tracks listed (styles.GUN_FOLLOW_ARM,
  -- by <clip>#<hand> or <clip>; B 2026-11-29, 巡檢: 伊達's pistols square to the arm seen from above in the game).
  local gun_arm=kind=='gun'and(require('flowhmr_styles').GUN_FOLLOW_ARM or{})[key]==true
  -- The view ray per row for the tracks listed (styles.GUN_DEPTH_GAME_ARM, by <clip>#<hand> or <clip>; B 2026-11-29, 巡檢:
  -- 伊達 AttackKW2's forearm in the game reached 20 degrees further toward the camera than FlowHMR's): the retarget leans
  -- the gun as the game's forearm does (flowhmr_ue_retarget.py weapon_aim gun_depth_game_arm).
  local view_arm=kind=='gun'and(require('flowhmr_styles').GUN_DEPTH_GAME_ARM or{})[key]==true
  -- The second gun's depth from the palm for the clips listed (styles.GUN_DEPTH_PALM, by clip; B 2026-12-01, 巡檢,
  -- weapon-in-mocap.md 第十三段第 3 項) needs the same view rays.
  if kind=='gun'and suffix and(require('flowhmr_styles').GUN_DEPTH_PALM or{})[name]==true then view_arm=true end
  -- A gun's shot kick per row handed on for the clips listed (styles.RECOIL_CLIP; B 2026-11-29, 巡檢: 伊達 GunDashKW's
  -- 16-degree kick on the picture's heading came out 2.5 degrees in 3D): retarget weapon_aim turns the barrel by it.
  local recoil_3d=kind=='gun'and(require('flowhmr_styles').RECOIL_CLIP or{})[name]~=nil
  -- A painted bow's chord from its whole paint for the clips listed (styles.BOW_PAINT_CHORD, 稻姬 IdleB2 2026-11-24).
  local paint_chord=kind=='bow'and(require('flowhmr_styles').BOW_PAINT_CHORD or{})[name]==true
  -- A painted bow's chord from its two tips where both show for the clips listed (styles.BOW_TIP_PAINT, 稻姬 CritDownB 2026-11-24).
  local tip_paint=kind=='bow'and(require('flowhmr_styles').BOW_TIP_PAINT or{})[name]==true
  -- A bow's string side from its bend on the picture for the clips listed (styles.BOW_FACE_BEND, 玉子 idle 2026-11-27).
  local face_bend=kind=='bow'and(require('flowhmr_styles').BOW_FACE_BEND or{})[name]==true
  -- A hanging pistol's 'shown' bar by clip (styles.PISTOL_SHOWN, 伊達 Idle10K 2026-11-28, 巡檢): nil for every other clip.
  local pistol_shown=kind=='gun'and(require('flowhmr_styles').PISTOL_SHOWN or{})[name]or nil
  -- The wrong-line threshold by track (styles.SPIKE_DEG, <clip>#<hand> or <clip>; B 2026-12-02, 巡檢): nil keeps 50 degrees.
  local spike=(require('flowhmr_styles').SPIKE_DEG or{})[key]
  -- --reuse-prop-track (W15 2026-12-24): the track on disk as it is, though the shared hints / colours files are newer: a
  -- check against delivered clips must read what they were made from, and never track over the shared file.
  if options['--reuse-prop-track']then assert(p.is_file(out),'--reuse-prop-track: no track '..out);fresh=true
  elseif fresh then
    local old=j.read(out)
    fresh=old.schema=='omoba.flowhmr-prop-track.v2'and old.kind==kind and old.grip_hand==hand and(old.camera_constrained==true and not(type(old.camera_auto)=='table'and old.camera_auto.refit==true))==constrained
      and(old.camera_level==true)==level and(type(old.camera_auto)=='table')==auto_cam
      and(old.bow_in_plane==true)==in_plane
      and(old.bow_in_plane_all==true)==in_plane_all
      and(old.gun_follow_arm==true)==gun_arm
      and(old.emit_view==true)==view_arm
      and(old.bow_paint_chord==true)==paint_chord
      and(old.bow_tip_paint==true)==tip_paint
      and(old.bow_face_bend==true)==face_bend
      and old.pistol_shown==pistol_shown
      and(old.camera_fixed or nil)==cam_fixed
      and old.spike_deg==spike
  end
  if not fresh then
    local args_={'-I',script,'--name',name,'--kind',kind,'--grip-hand',hand,'--out',out,'--overlay',p.join(prop_dir,key..'.png')}
    if suffix then args_[#args_+1]='--colors-key';args_[#args_+1]=key end
    if constrained then args_[#args_+1]='--constrained-camera'end
    if auto_cam then args_[#args_+1]='--auto-constrain-camera'end
    if level then args_[#args_+1]='--level-camera'end
    if cam_fixed then args_[#args_+1]='--camera='..cam_fixed end   -- one token: a value starting with '-' reads as an option
    if in_plane then args_[#args_+1]='--bow-in-plane'end
    if in_plane_all then args_[#args_+1]='--bow-in-plane-all'end
    if gun_arm then args_[#args_+1]='--gun-follow-arm'end
    if view_arm then args_[#args_+1]='--emit-view'end
    if paint_chord then args_[#args_+1]='--bow-paint-chord'end
    if tip_paint then args_[#args_+1]='--bow-tip-paint'end
    if face_bend then args_[#args_+1]='--bow-face-bend'end
    if pistol_shown then args_[#args_+1]='--pistol-shown';args_[#args_+1]=tostring(pistol_shown)end
    if spike then args_[#args_+1]='--spike-deg';args_[#args_+1]=tostring(spike)end
    -- The weapon's set length against the hero's height (visuals length): a short blade's line thresholds scale with it
    -- (flowhmr_prop_track.py SHORT_FRAC; 服部's tanto 0.21). Longer weapons track as before.
    if type(weapon.scale)=='number'then args_[#args_+1]='--length-frac';args_[#args_+1]=('%.4f'):format(weapon.scale)end
    local result=r.run(PYTHON,args_,{check=false})
    -- A failed track stops the run (協調者 2026-11-21: a --length-frac the script did not take yet left 30 minutes of
    -- retargets going on with no measured weapon); styles.NO_PROP_TRACK or --no-prop-track for a clip that runs without one.
    if result.exit_code~=0 or not p.is_file(out)then
      local msg='flowhmr prop track: none for '..name..': '..tostring(result.stderr):sub(-800)
      if(require('flowhmr_styles').NO_PROP_TRACK or{})[name]then print(msg);return nil end
      error(msg..' (list the clip in flowhmr_styles.lua NO_PROP_TRACK, or pass --no-prop-track, to go on without it)')
    end
  end
  local track=j.read(out)
  local six=weapon6d(name,key,kind,hand,out,prop_dir,mirror)
  if six then
    -- The line track kept where the fit is wrong to the eye (styles.WEAPON6D_LINE_SPANS, by key; B 2026-11-30, katana2h,
    -- 巡檢, weapon-in-mocap.md 2.7 第十二段): those clip frames take the line, the seams smoothed.
    local ls_=(require('flowhmr_styles').WEAPON6D_LINE_SPANS or{})[key]
    six=ls_ and weapon6d_line_spans(six,track,report,ls_,key)or six
    track=six
  end
  if not(type(track.found)=='number'and track.found>0)then
    if(require('flowhmr_styles').NO_PROP_TRACK or{})[name]then print('flowhmr prop track: no line in '..name);return nil end
    error('flowhmr prop track: no line in '..name..' (list it in flowhmr_styles.lua NO_PROP_TRACK, or pass --no-prop-track, to go on without it)')
  end
  local speed=type(report.speed)=='table'and type(report.speed.source_frames)=='table'and report.speed or nil
  local function unit(v)
    local len=math.sqrt(v[1]^2+v[2]^2+v[3]^2)
    if len<1e-6 then return nil end
    return {v[1]/len,v[2]/len,v[3]/len}
  end
  local torso,conf,face,how={},{},{},{}
  local upright_turn=nil
  if kind=='gun'and type(report.spine_upright)=='table'and tonumber(report.spine_upright.turn_deg)then
    -- By clip name (B 2026-11-29, 巡檢: it was the prefix 'Fh_DateMasamune_Gun'; once the pistol's lean followed the forearm
    -- (GUN_FOLLOW_ARM) the barrel ran forward along the torso, where the turn about its right is a full 6.24 degrees down:
    -- GunIdleG2F's #l went 1 -> 11-16 degrees off the video, off it 8.7 max, GunAttack3GF still wants it).
    if not six and(require('flowhmr_styles').AIM_UPRIGHT or{})[name]==true then
      -- Against the turn's sign (B 2026-11-28, GunAttack3GF: -6.24 brought the gun to 1.1 deg median / 4.1 max, the same
      -- sign as the bake's turn took it to 18.9).
      upright_turn=math.rad(-tonumber(report.spine_upright.turn_deg))
      print(('flowhmr prop track: %s aim turned %.2f deg about the torso right (styles.AIM_UPRIGHT, undoing the bake spine upright)'):format(name,math.deg(upright_turn)))
    end
  end
  local face_from_hand=not six and kind=='blade'and not suffix and(require('flowhmr_styles').FACE_FROM_HAND or{})[name]==true
  if face_from_hand then print('flowhmr prop track: '..name..' edge from the hand (styles.FACE_FROM_HAND), painted-band frames only')end
  -- A blade's axis and edge in the level heading frame too (flowhmr_prop_track.py heading; flowhmr_ue_retarget.py weapon_aim).
  local heading,face_heading,all_heading={},{},true
  local view,all_view={},true
  local recoil,any_recoil={},false
  for k=0,report.frames-1 do
    local src=speed and speed.source_frames[k+1]or(report.first+k)
    local i0=math.max(0,math.min(track.frames-1,math.floor(src)))
    local i1=math.min(track.frames-1,i0+1)
    local w=src-math.floor(src)
    local a,c=track.rows[i0+1],track.rows[i1+1]
    if type(a)~='table'or type(c)~='table'or type(a.torso)~='table'or type(c.torso)~='table'then return nil end
    local v={}
    for n=1,3 do v[n]=(1-w)*a.torso[n]+w*c.torso[n]end
    v=unit(v)or a.torso
    if mirror then v={-v[1],v[2],v[3]}end
    -- The bake's straightened spine undone on the gun's aim for the clips listed (styles.AIM_UPRIGHT prefixes, B 2026-11-28,
    -- 巡檢: 伊達's gun set, GunAttack3GF 7.5 degrees off every frame once --spine-upright turned the upper body 6.24 back): the
    -- target turned about the torso's right by the bake's turn, so the gun keeps the world line it had before.
    if upright_turn then
      local c_,s_=math.cos(upright_turn),math.sin(upright_turn)
      v={v[1],c_*v[2]+s_*v[3],-s_*v[2]+c_*v[3]}
    end
    torso[#torso+1]=v
    conf[#conf+1]=(1-w)*a.conf+w*c.conf
    how[#how+1]=w<0.5 and a.how or c.how
    local fv=false
    -- An edge the video never showed (no painted bands: flowhmr_prop_track.py starts it pointing down and leans it with the
    -- sweep) left out for the clips listed (styles.FACE_FROM_HAND, B 2026-11-28, 巡檢: forcing that guess turned 伊達's hand
    -- 68-75 degrees about the blade and every key's wrist sat at its 70-degree limit); the hand keeps FlowHMR's own turn
    -- about the blade (the game's OmWeaponAim the same with no face). A banded frame's edge is kept.
    if face_from_hand and not(a.face_how=='band'and c.face_how=='band')then
    elseif type(a.face_torso)=='table'and type(c.face_torso)=='table'then
      local f={};for n=1,3 do f[n]=(1-w)*a.face_torso[n]+w*c.face_torso[n]end
      f=unit(f);if f and mirror then f={-f[1],f[2],f[3]}end
      fv=f or false
    end
    face[#face+1]=fv
    local function lerp(key)
      if type(a[key])~='table'or type(c[key])~='table'then return false end
      local f={};for n=1,3 do f[n]=(1-w)*a[key][n]+w*c[key][n]end
      f=unit(f);if f and mirror then f={-f[1],f[2],f[3]}end
      return f or false
    end
    heading[#heading+1]=lerp('heading');face_heading[#face_heading+1]=lerp('face_heading')
    if not heading[#heading]then all_heading=false end
    if view_arm and not six then
      -- The view ray turned with the aim (mirror, AIM_UPRIGHT) so the two stay in the same frame.
      local vv=lerp('view_torso')
      if vv and upright_turn then
        local c_,s_=math.cos(upright_turn),math.sin(upright_turn)
        vv={vv[1],c_*vv[2]+s_*vv[3],-s_*vv[2]+c_*vv[3]}
      end
      view[#view+1]=vv
      if not vv then all_view=false end
    end
    if recoil_3d then
      local r_=(1-w)*(tonumber(a.recoil_deg)or 0)+w*(tonumber(c.recoil_deg)or 0)
      recoil[#recoil+1]=r_
      if math.abs(r_)>1e-6 then any_recoil=true end
    end
  end
  local any_face=false;for _,f in ipairs(face)do if f then any_face=true end end
  print(('flowhmr prop track: %s %s (%s hand in the video%s), in %d/%d capture frames'):format(name,kind,hand,mirror and', mirrored'or'',track.found,track.frames))
  return {torso=torso,conf=conf,kind=kind,how=how,face=any_face and face or nil,mirror=mirror or nil,face_from_hand=face_from_hand or nil,
    heading=all_heading and #heading>0 and heading or nil,face_heading=all_heading and any_face and face_heading or nil,
    view=view_arm and not six and all_view and #view>0 and view or nil,recoil=recoil_3d and any_recoil and recoil or nil,
    side_axis=six and six.side_axis or nil,method=six and'weapon6d'or nil}
end

-- A weapon hero's run (巡檢 2026-11-17): the library run with the weapon arm held from the hero's own walk (Fh_*_Move), the
-- held frame the walk's most confident measured one unless --hold-frame; retarget then turns the weapon to that frame's
-- measured direction (prop_aim above). Output baked/<name>.fbx like any bake.
function steps.weapon_run(name)
  local hero=hero_option()
  local from=assert(options['--from'],'--from Fh_<Hero>_Move required')
  local held=p.join(BAKED_DIR,from..'.fbx');assert(p.is_file(held),'missing '..held..' (bake the walk first)')
  local walk=j.read(p.join(BAKED_DIR,from..'.json'))
  local w=assert(weapon_spec(hero),hero..' has no weapon')
  local frame=tonumber(options['--hold-frame']or'')
  if not frame then
    local aim=assert(prop_aim(from,walk,w),'no prop track for '..from)
    local best,bc=0,-1
    for i,c in ipairs(aim.conf)do if c>bc+1e-6 then best,bc=i-1,c end end
    frame=best
  end
  local src=(walk.first or 0)+frame
  local out=p.join(trial_dir(trial_env('OM_TRIAL_BAKED'),p.join(WORK,'baked'),'weapon-run'),name..'.fbx')
  run_blender('flowhmr_synth_weapon_run.py',{'--library',LIBRARY,'--run',options['--run']or'Jog_Fwd_Loop','--hold',held,'--hold-frame',tostring(frame),
    '--side',w.bone=='hand_l'and'l'or'r','--aim-from',from..'@'..tostring(src),'--out',out,'--report',p.join(p.parent(out),name..'.json')},'weapon run')
  print(('flowhmr weapon-run: %s from %s frame %d (video frame %d)'):format(out,from,frame,src))
  return out
end

-- --hero-fbx FILE: a trial body for the hero (B 2026-11-21 模型重做試做: the arms lengthened in Blender), normalized beside
-- the hero's own copy under its own name; pair it with --retarget-dir so the shared results stay the hero's.
-- --engine omfre (W15 2026-12-24, 使用者：以後不用 Unreal): retarget without Unreal, scripts/omfre_anim/run.py in place of
-- UnrealEditor-Cmd; the same plan, the same weapon code (flowhmr_ue_retarget.py), the source FBX read as they are.
local function omfre_engine()
  local e=options['--engine']or'unreal';assert(e=='unreal'or e=='omfre','--engine takes unreal or omfre')
  return e=='omfre'
end
local function hero_fbx_option(hero,rigs)
  local trial=options['--hero-fbx']
  if omfre_engine()and not trial then return p.join(HEROES,hero,hero..'.fbx')end
  if not trial then return normalized(p.join(HEROES,hero,hero..'.fbx'),p.join(rigs,hero..'.fbx'),'mesh')end
  trial=p.absolute(trial,b.root);assert(p.is_file(trial),'missing --hero-fbx '..trial)
  assert(options['--retarget-dir'],'--hero-fbx needs its own --retarget-dir')
  return normalized(trial,p.join(rigs,'trial',hero..'-'..trial:gsub('\\','/'):match('([^/]+)%.fbx$')..'.fbx'),'mesh')
end

-- --retarget-dir DIR: retarget results somewhere else than target/flowhmr/retargeted (a trial body), read back by render.
local function retarget_dir()
  return trial_dir(options['--retarget-dir']or(trial_env('OM_TRIAL_DIR')and p.join(trial_env('OM_TRIAL_DIR'),'retargeted')),
    p.join(WORK,'retargeted'),'retargeted')
end

function steps.retarget(name)
  local hero=hero_option()
  local baked=p.join(BAKED_DIR,name..'.fbx');assert(p.is_file(baked),'missing '..baked..' (run bake)')
  local report=j.read(p.join(BAKED_DIR,name..'.json'))
  local frames={}
  for v in (options['--frames']or''):gmatch('%d+')do frames[#frames+1]=math.tointeger(tonumber(v))end
  if #frames==0 then frames={0,report.probe_frame,report.frames-1}end
  local rigs=p.join(WORK,'rigs')
  local plan={mode='retarget',tag='r'..stamp(),hero=hero,frames=frames,clip=name,
    library_fbx=omfre_engine()and LIBRARY or normalized(LIBRARY,p.join(rigs,'animation_library.fbx'),'mesh'),
    hero_fbx=hero_fbx_option(hero,rigs),
    -- A private trial (OM_TRIAL_BAKED set) normalizes into its own folder, never the shared rigs/clips (巡檢 2026-11-24).
    clip_fbx=omfre_engine()and baked or normalized(baked,p.join(trial_env('OM_TRIAL_BAKED')and p.join(BAKED_DIR,'rigs_clips')or p.join(rigs,'clips'),
      name..'.fbx'),'clip'),weapon=weapon_spec(hero,nil,name),
    -- A loop's last frame runs into its first: the two-handed fix smooths across that seam.
    -- A bake without --loop writes loop: null, which reads as true here: every delivered clip was smoothed across its seam.
    -- The omfre engine takes the bake's word; --as-unreal repeats the old way (scripts/omfre_anim/verify.py).
    loop=report.loop and(not omfre_engine()or options['--as-unreal']or type(report.loop)=='table'and next(report.loop)~=nil or report.loop==true)and true or nil,
    -- Soles on the ground, by the named rest clip's own height (scripts/omfre_anim/run.py sole_ground).
    sole_ground=omfre_engine()and not options['--as-unreal']and os.getenv('OM_SOLE_REST')or nil,
    -- One-handed weapon eased from (and, with --settle, back to) the rest clip's own line with the body (scripts/omfre_anim/run.py).
    ease_rest=omfre_engine()and not options['--as-unreal']and options['--one-hand']and true or nil,
    -- The omfre engine writes the closing key itself (add-to-game's loop_close below).
    -- A two-handed blade's angle to the ground kept, not the torso's (flowhmr_ue_retarget.py hero_aim).
    blade_level=omfre_engine()and not options['--as-unreal']and not options['--one-hand']and true or nil,
    loop_close=omfre_engine()and((require('flowhmr_styles').LOOP_CLOSE or{})[name]or type(report.loop)=='table'and next(report.loop)~=nil and not options['--as-unreal'])and true or nil}
  -- The weapon kept above the floor over a span (styles.WEAPON_FLOOR, B 2026-11-29, 巡檢: 伊達 DeathKW lying with the
  -- sword under the floor): weapon_aim raises the blade's direction so both ends stay BLADE cm above it.
  local floor_=(require('flowhmr_styles').WEAPON_FLOOR or{})[name]
  if floor_ then plan.weapon_floor={from=floor_.from,to=floor_.to,cm=floor_.blade or 1,side=floor_.side or'r',drawn=drawn_spec(hero,nil,name)}end
  -- The prop's measured axis: the two-handed fix blends it in; a one-handed weapon (any hand, a bow) takes it exactly per
  -- key (flowhmr_ue_retarget.py weapon_aim, 使用者 2026-11-17「想辦法把武器也加入動補」). --no-weapon-aim keeps the old hold.
  if plan.weapon then plan.prop_aim=prop_aim(name,report,plan.weapon)end
  -- The second weapon (styles.OFFHAND, openspec per-hand-weapon-mocap): the main one held one-handed (the other hand has
  -- its own), the second tracked from its own colours (<name>#<hand>) and aimed on its own hand (weapon_aim_2).
  if (require('flowhmr_styles').OFFHAND or{})[name]then
    assert(plan.weapon and not options['--weapon-set'],name..': OFFHAND takes the main weapon of the hero (no --weapon-set)')
    assert(not(plan.weapon.two_hand and not plan.weapon.two_hand_mode),name..': OFFHAND with a two-handed main weapon')
    plan.weapon.two_hand=nil;plan.weapon.two_hand_mode=nil
    if not plan.prop_aim then plan.prop_aim=prop_aim(name,report,plan.weapon)end
    plan.weapon2=offhand_spec(hero)
    plan.prop_aim2=prop_aim(name,report,plan.weapon2,'#'..plan.weapon2.bone:sub(-1))
    -- The second weapon kept above the floor too (styles.WEAPON_FLOOR side 'both' or its hand): drawn at its set's size.
    if plan.weapon_floor then plan.weapon_floor.drawn2=plan.weapon2.set and drawn_spec(hero,plan.weapon2.set)or nil end
    assert(plan.prop_aim and plan.prop_aim2,name..': OFFHAND needs both hands tracked')
  end
  if options['--no-weapon-aim']then plan.weapon_aim=false end
  -- The one-handed arm round the shoulder-wrist line before the wrist share (flowhmr_ue_retarget.py wrist_swivel), by hero.
  if (require('flowhmr_styles').WRIST_SWIVEL or {})[hero] then plan.wrist_swivel=true end
  -- The person lets go of the weapon (styles.WEAPON_DROP, the capture frame it leaves the hands; 火槍 session 2026-11-18:
  -- 雜賀 Death drops the gun and the hero kept both hands on it): those keys of the clip take no grip, the arms follow the
  -- person's (flowhmr_ue_retarget.py two_hand_fix weights 0).
  local styles_=require('flowhmr_styles')
  local speed_=type(report.speed)=='table'and type(report.speed.source_frames)=='table'and report.speed or nil
  local function keys_where(test)
    local list={}
    for k=0,report.frames-1 do
      if test(speed_ and speed_.source_frames[k+1]or(report.first+k))then list[#list+1]=k end
    end
    return list
  end
  local drop=styles_.WEAPON_DROP[name]
  if plan.weapon and drop then plan.weapon_drop_keys=keys_where(function(s)return s>=drop end)end
  -- The left hand off the weapon over given capture frames (styles.LEFT_RELEASE), where the measured release starts or
  -- ends late (火槍 session 2026-11-18: 雜賀 Cast's open palm from clip frame 6, SaikaCorps' order at both ends).
  local free=styles_.LEFT_RELEASE[name]
  if plan.weapon and free then
    plan.left_release_keys={}
    for _,span in ipairs(free)do
      for _,k in ipairs(keys_where(function(s)return s>=span[1]and s<=span[2]end))do plan.left_release_keys[#plan.left_release_keys+1]=k end
    end
  end
  -- The left fist's spacing and elbow side from the captured person, by hero (styles.TWOHAND_SRC).
  -- A weapon set's own entry first (hero..':'..set): 伊達's gun set holds 雜賀's matchlock, not his katana (katana2h 2026-11-19).
  local src_=options['--weapon-set']and styles_.TWOHAND_SRC[hero..':'..options['--weapon-set']]or styles_.TWOHAND_SRC[hero]
  if plan.weapon and src_ then plan.two_hand_src_spacing=src_.spacing or nil;plan.two_hand_src_pole=src_.pole or nil
    plan.two_hand_shoulder_share=src_.shoulder or nil
    -- How the shoulder share takes the wrist's extra bend (styles.TWOHAND_SHOULDER_MODE, by clip name or hero): 'ns50'.
    local mode_=(styles_.TWOHAND_SHOULDER_MODE or{})[name]or(styles_.TWOHAND_SHOULDER_MODE or{})[hero]
    if src_.shoulder and mode_ then plan.two_hand_shoulder_mode=mode_ end
    plan.two_hand_reach_match=src_.reach and not(styles_.REACH_OFF or{})[name]or nil
    plan.two_hand_right_reach=src_.right_reach or nil end
  -- Clips whose raised right hand is not lifted against the head (styles.RAISE_OFF; flowhmr_ue_retarget.py raise_right_hand).
  if plan.weapon and(styles_.RAISE_OFF or{})[name]then plan.two_hand_raise_off=true end
  -- Clips that take the person's hand spacing though their hero does not (styles.SRC_SPACING_ON).
  if plan.weapon and(styles_.SRC_SPACING_ON or{})[name]then plan.two_hand_src_spacing=true end
  -- A katana's hands-together left fist this many arms from the right one, by clip (styles.CLOSE_ARMS; flowhmr_ue_retarget.py
  -- close_t, else 0.3; 巡檢 2026-11-25: 淺井 idle 0.16, CastG kept 0.3).
  if plan.weapon and(styles_.CLOSE_ARMS or{})[name]then plan.two_hand_close_arms=styles_.CLOSE_ARMS[name]end
  -- The left fist pinned right behind the right one, by clip (styles.LEFT_PIN; B 2026-12-16, 佐佐木的雙手長刀); off for any clip not listed.
  if plan.weapon and(styles_.LEFT_PIN or{})[name]then plan.two_hand_left_pin=true end
  -- The left hand never lets go of the shaft, its place along it read as before (styles.LEFT_HOLD; B 2026-12-16, 本多長槍); off for any clip not listed.
  if plan.weapon and(styles_.LEFT_HOLD or{})[name]then plan.two_hand_left_hold=true end
  -- The left hand kept on one stretch of the shaft in front of the right one, {nearest,farthest} (styles.LEFT_RANGE; B 2026-12-16, 雜賀火槍); off for any clip not listed.
  if plan.weapon and(styles_.LEFT_RANGE or{})[name]then plan.two_hand_left_range=styles_.LEFT_RANGE[name]end
  -- The weapon's tip kept above the ground, cm (styles.TWO_HAND_TIP_FLOOR; B 2026-12-16, 本多長槍); off for any clip not listed.
  if plan.weapon and(styles_.TWO_HAND_TIP_FLOOR or{})[name]then
    plan.two_hand_tip_floor=styles_.TWO_HAND_TIP_FLOOR[name]
    if omfre_engine()and not options['--as-unreal']then plan.two_hand_tip_drawn=drawn_spec(hero,nil,name)or nil end
  end
  if plan.weapon and(styles_.ARMS_SHARE or{})[name]then plan.two_hand_arms_share=styles_.ARMS_SHARE[name]end
  -- The weapon's butt kept above the ground, cm (styles.TWO_HAND_BUTT_FLOOR; W15 2026-12-25, 前田慶次); off for any clip not listed.
  if plan.weapon and(styles_.TWO_HAND_BUTT_FLOOR or{})[name]then
    plan.two_hand_butt_floor={cm=styles_.TWO_HAND_BUTT_FLOOR[name],drawn=omfre_engine()and not options['--as-unreal']and drawn_spec(hero,nil,name)or nil}
  end
  -- The edge-reach turn's smoothing, by clip (styles.EDGE_REACH_SMOOTH {width, passes}; flowhmr_ue_retarget.py, default {5,1}).
  if plan.weapon and(styles_.EDGE_REACH_SMOOTH or{})[name]then plan.two_hand_edge_reach_smooth=styles_.EDGE_REACH_SMOOTH[name]end
  -- A half-turn tie in the edge-reach turn unwrapped the negative way, by clip (styles.EDGE_REACH_UNWRAP_NEG).
  if plan.weapon and(styles_.EDGE_REACH_UNWRAP_NEG or{})[name]then plan.two_hand_edge_reach_unwrap_neg=true end
  -- Clips that take the left-fist reach though their hero does not (styles.REACH_ON).
  if plan.weapon and(styles_.REACH_ON or{})[name]then plan.two_hand_reach_match=true end
  -- Clips whose weapon axis is smoothed more than once (styles.SMOOTH_PASSES; flowhmr_ue_retarget.py smooth_dirs).
  if plan.weapon and(styles_.SMOOTH_PASSES or{})[name]then plan.smooth_passes=styles_.SMOOTH_PASSES[name]end
  -- The loop seam spread over the keys each side of it (styles.SEAM_SMOOTH, by <clip> for the main weapon and <clip>#<hand> for
  -- the second, true or the keys each side, default 8; flowhmr_ue_retarget.py weapon_aim seam_smooth; B 2026-11-29, 巡檢:
  -- 伊達 RunKW's blade turned 6.37 degrees at the seam against 1.11 a frame, Idle10K 5.35 against 0.13). Off for any clip not listed.
  do local ss_=styles_.SEAM_SMOOTH or{}
    local k2_=plan.weapon2 and(name..'#'..plan.weapon2.bone:sub(-1))or nil
    local n_=function(v_)return type(v_)=='number'and v_ or 8 end
    if(plan.weapon and ss_[name])or(k2_ and ss_[k2_])then
      plan.seam_smooth={weapon_aim=plan.weapon and ss_[name]and n_(ss_[name])or nil,weapon_aim_2=k2_ and ss_[k2_]and n_(ss_[k2_])or nil}
    end
  end
  -- A loop's hand closed at its seam (styles.HAND_SEAM_CLOSE, by <clip> for the main weapon and <clip>#<hand> for the second;
  -- flowhmr_ue_retarget.py weapon_aim hand_seam_close; B 2026-12-11, 巡檢: 伊達 R24GunIdleF's pistol 20.8 degrees at the seam).
  do local hs_=styles_.HAND_SEAM_CLOSE or{}
    local k2_=plan.weapon2 and(name..'#'..plan.weapon2.bone:sub(-1))or nil
    local l_={}
    if plan.weapon and hs_[name]then l_[#l_+1]='weapon_aim'end
    if k2_ and hs_[k2_]then l_[#l_+1]='weapon_aim_2'end
    if #l_>0 then plan.hand_seam_close=l_ end
  end
  -- Clips whose edge roll reference is carried along the weapon axis by the least rotation (styles.ROLL_TRANSPORT;
  -- flowhmr_ue_retarget.py weapon_aim, B 2026-11-29, 巡檢): off for any clip not listed.
  if plan.weapon and(styles_.ROLL_TRANSPORT or{})[name]then plan.roll_transport=true end
  -- The second weapon held to its forearm over the bake's start blend / end settle (styles.OFFHAND_START_FOLLOW /
  -- OFFHAND_SETTLE_FOLLOW; flowhmr_ue_retarget.py weapon_aim, B 2026-11-29, 巡檢, A jb28: 伊達 GunAttack2G3F's pistol
  -- flipped from upright to level as the start blend ended; GunDashKW's settle). The bake blends on capture frames before
  -- the retime, so each span is counted in clip keys through the bake's speed.source_frames: the start keys whose capture
  -- frame is inside the first start.frames, the end keys inside the last settle.frames. Off for any clip not listed.
  if plan.weapon2 and((styles_.OFFHAND_START_FOLLOW or{})[name]or(styles_.OFFHAND_SETTLE_FOLLOW or{})[name])then
    local sp_=report.speed
    local srcf_={}
    if type(sp_)=='table'and sp_~=j.null and type(sp_.source_frames)=='table'then
      for _,v_ in ipairs(sp_.source_frames)do srcf_[#srcf_+1]=tonumber(v_)end
    else
      for k_=0,report.frames-1 do srcf_[#srcf_+1]=report.first+k_ end
    end
    if(styles_.OFFHAND_START_FOLLOW or{})[name]then
      local st_=report.start
      assert(type(st_)=='table'and st_~=j.null and tonumber(st_.frames),name..': OFFHAND_START_FOLLOW needs a bake with --start-pose and --start-blend')
      local n_=0
      for _,v_ in ipairs(srcf_)do if v_<srcf_[1]+tonumber(st_.frames)then n_=n_+1 end end
      plan.offhand_start_follow=n_
    end
    -- A number: that many last keys, the bake's own end with no settle (B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第九段:
    -- 伊達 GunAttack2G3F's last key 12.9 degrees off with the gloves' camera; a settle would also move the body).
    if type((styles_.OFFHAND_SETTLE_FOLLOW or{})[name])=='number'then
      plan.offhand_settle_follow=math.floor((styles_.OFFHAND_SETTLE_FOLLOW or{})[name])
    elseif(styles_.OFFHAND_SETTLE_FOLLOW or{})[name]then
      local se_=report.settle
      assert(type(se_)=='table'and se_~=j.null and tonumber(se_.frames),name..': OFFHAND_SETTLE_FOLLOW needs a bake with --settle')
      local n_=0
      for _,v_ in ipairs(srcf_)do if v_>srcf_[#srcf_]-tonumber(se_.frames)then n_=n_+1 end end
      plan.offhand_settle_follow=n_
    end
  end
  -- A loop's weapon roll closed at its seam on the hand, by clip (styles.ROLL_SEAM_CLOSE; flowhmr_ue_retarget.py weapon_aim).
  if plan.weapon and(styles_.ROLL_SEAM_CLOSE or{})[name]then plan.roll_seam_close=styles_.ROLL_SEAM_CLOSE[name]=='pinned'and'pinned'or true end
  -- The weapon eased in from the idle's over the bake's start blend (styles.START_AIM_BLEND; flowhmr_ue_retarget.py
  -- hero_aim; katana-mocap 2026-11-24, 村上 CastJ5R 版本三，巡檢核准): the idle's two-handed line at the start pose, from
  -- the game's idle (shared baked/retargeted, not a trial's), and the blend's length from this clip's bake report.
  -- OM_TRIAL_START_AIM="from,frames[,curve]": a private trial's own window for this clip, in place of the styles entry
  -- (katana-mocap 2026-11-24: four versions of 村上 CastJ5R without editing the shared styles four times). A trial
  -- variable, so the steps that write shared folders refuse while it is set.
  local trial_sa_=trial_env('OM_TRIAL_START_AIM')
  if trial_sa_ then
    local f_,n_,c_=trial_sa_:match('^%s*(%d+)%s*,%s*(%d+)%s*,?%s*([%a_]*)%s*$')
    assert(f_,'OM_TRIAL_START_AIM is "from,frames[,curve]", got '..trial_sa_)
    styles_.START_AIM_BLEND=styles_.START_AIM_BLEND or{}
    styles_.START_AIM_BLEND[name]={from=tonumber(f_),frames=tonumber(n_),curve=c_~=''and c_ or nil}
    print(('flowhmr retarget: OM_TRIAL_START_AIM %s for %s (private trial)'):format(trial_sa_,name))
  end
  if plan.weapon and(styles_.START_AIM_BLEND or{})[name]then
    local st=report.start
    assert(type(st)=='table'and st~=j.null and st.pose and st.frames,name..': START_AIM_BLEND needs a bake with --start-pose and --start-blend')
    local npz,at=tostring(st.pose):match('^(.-)@(%d+)$')
    assert(npz,name..': START_AIM_BLEND: the start pose '..tostring(st.pose)..' is not <npz>@<frame>')
    local idle=assert(npz:match("([^/\\]+)%.npz$"),name..': START_AIM_BLEND: no clip name in '..npz)
    local own_=p.join(BAKED_DIR,idle..'.json')  -- a trial's own idle, else the shared one
    local idle_report=j.read(p.is_file(own_)and own_ or p.join(WORK,'baked',idle..'.json'))
    -- An idle loop resampled to the hero's length (--loop-frames) lists its source frames over the loop: the nearest key is
    -- taken (B 2026-12-16, 本多／佐佐木 Idle4); a clip whose idle is neither sped nor resampled reads its key as before.
    local sped=type(idle_report.speed)=='table'and idle_report.speed.source_frames or nil
    assert((sped or idle_report.speed==nil or idle_report.speed==j.null)and(idle_report.retime==nil or idle_report.retime==j.null),name..': START_AIM_BLEND: '..idle..' is retimed, its keys are not capture frames')
    local idle_rt=j.read(p.join(options['--retarget-dir']or p.join(WORK,'retargeted'),idle..'-'..hero..'.json'))
    local lines=assert(idle_rt.two_hand_lines_final or idle_rt.two_hand_lines,name..': START_AIM_BLEND: '..idle..' has no two-handed line')
    local key=math.tointeger(tonumber(at))-idle_report.first
    if sped then
      local best=math.huge
      for i_,f_ in ipairs(sped)do local gap=math.abs(tonumber(f_)-tonumber(at));if gap<best then best=gap;key=i_-1 end end
    end
    local line=assert(lines[key+1],name..': START_AIM_BLEND: '..idle..' has no key '..key)
    -- The idle's shoulder line heading at that key (hero_aim_yaw_deg, component space): the retarget turns the idle's line
    -- by this clip's own heading at key 0 less it, so two clips baked to different fronts still meet (長槍組 2026-11-24,
    -- 本多 Rouse: the idle's front 168.5 degrees off the clip's, the idle's line came in on the other side; 巡檢核准).
    local yaws=type(idle_rt.hero_aim_yaw_deg)=='table'and idle_rt.hero_aim_yaw_deg.shoulders or nil
    local yaw=assert(type(yaws)=='table'and tonumber(yaws[key+1]),name..': START_AIM_BLEND: '..idle..' has no hero_aim_yaw_deg.shoulders at key '..key..' (retarget it again)')
    -- A table gives the weapon's own window, apart from the body's --start-blend (katana-mocap 2026-11-24, 村上 CastJ5R:
    -- the game starts the cast at 0.114 s and cut the first half of the ease; 巡檢: the ease on the game's start):
    -- {from=key, frames=n, curve='smoothstep'|'linear'|'ease_out'}. true: from 0 over the bake's blend, as before.
    local sa_=styles_.START_AIM_BLEND[name]
    local from_,frames_,curve_=0,st.frames,nil
    if type(sa_)=='table'then
      from_=math.tointeger(sa_.from or 0);frames_=math.tointeger(sa_.frames or st.frames);curve_=sa_.curve
      assert(from_ and from_>=0 and frames_ and frames_>0,name..': START_AIM_BLEND {from, frames} must be whole keys')
      assert(curve_==nil or curve_=='smoothstep'or curve_=='linear'or curve_=='ease_out',name..': START_AIM_BLEND curve is smoothstep, linear or ease_out')
    end
    plan.start_aim={line=line,frames=frames_,idle_yaw=yaw,from=from_~=0 and from_ or nil,curve=curve_}
    print(('flowhmr retarget: start aim from %s key %d (%.5f,%.5f,%.5f), shoulders %.1f deg, keys %d-%d%s'):format(idle,key,line[1],line[2],line[3],yaw,from_,from_+frames_,curve_ and(' '..curve_)or''))
  end
  -- A pole's head held flat by clip (styles.FLAT_HEAD: true for the whole clip or {first,last} keys; flowhmr_ue_retarget.py, B 2026-11-25).
  if plan.weapon and(styles_.FLAT_HEAD or{})[name]then plan.flat_head=styles_.FLAT_HEAD[name]end
  -- One-handed weapon_aim's wrist share by clip (styles.AIM_ARM: 'split50'; flowhmr_ue_retarget.py aim_arm), else 'elbow'.
  if plan.weapon and(styles_.AIM_ARM or{})[name]then plan.aim_arm=styles_.AIM_ARM[name]end
  -- Arm first past the wrist's limit, by clip (styles.ARM_PRIORITY {contact=seconds,...}; B 2026-12-02, 巡檢, weapon-in-mocap.md
  -- 第十四段補充): flowhmr_ue_retarget.py weapon_aim arm_priority. Off for any clip not listed.
  if plan.weapon and(styles_.ARM_PRIORITY or{})[name]then plan.arm_priority=styles_.ARM_PRIORITY[name]end
  -- The blade turned in the fist, the arm as the clip has it, by clip (styles.GRIP_AIM; B 2026-12-10, 巡檢, weapon-in-mocap.md
  -- 第十五段補充二十一): flowhmr_ue_retarget.py weapon_aim grip_aim, the diag turns the weapon per frame (grip_track).
  -- New heroes' profile (styles.NEW_HERO_PROFILE; B 2026-12-18, 巡檢 showreel-workflow 10.1「手不要勉強武器去旋轉」): clips whose
  -- name starts with a listed prefix turn the weapon in the palm (grip_aim) and keep the wrist within its bend / twist, unless
  -- styles.GRIP_AIM / WRIST_LIMIT name them; the delivered heroes keep the shared defaults.
  local prof_=styles_.NEW_HERO_PROFILE
  if plan.weapon and prof_ then for _,pre in ipairs(prof_.prefixes or{})do if name:sub(1,#pre)==pre then
    if prof_.grip_aim and(styles_.GRIP_AIM or{})[name]==nil then plan.grip_aim=true end
    plan.wrist_limit={prof_.wrist.bend,prof_.wrist.twist}
    -- Two-handed weapons as well: both fists within the same limits (flowhmr_ue_retarget.py two_hand_fix, OmTwoHandGrip).
    plan.two_hand_wrist_limit={prof_.wrist.bend,prof_.wrist.twist}
  end end end
  if plan.weapon and(styles_.GRIP_AIM or{})[name]then
    plan.grip_aim=true
    local g=styles_.GRIP_AIM[name];if type(g)=='table'and g.windows then plan.grip_windows=g.windows end
  end
  -- The blade's face between two anchor keys, by clip (styles.ROLL_ANCHOR {a,b}; B 2026-12-02, 巡檢): flowhmr_ue_retarget.py roll_anchor.
  if plan.weapon and(styles_.ROLL_ANCHOR or{})[name]then plan.roll_anchor=styles_.ROLL_ANCHOR[name]end
  -- The wrist's limits by clip prefix (styles.WRIST_LIMIT {bend=, twist=} degrees; B 2026-12-01, 巡檢, weapon-in-mocap.md 2.7:
  -- 使用者「手腕看起來像折斷」): flowhmr_ue_retarget.py and omfue OmWeaponAim keep the wrist within them, the forearm and the
  -- arm take the rest. The defaults (70 / 90) for every clip not listed.
  if plan.weapon then
    for pre,c in pairs(styles_.WRIST_LIMIT or{})do if name:sub(1,#pre)==pre then plan.wrist_limit={c.bend,c.twist}end end
  end
  -- The second gun's lean toward or away from the camera from the game's palm (the hand bone and the grip) in place of
  -- the forearm, for the clips listed (styles.GUN_DEPTH_PALM; B 2026-12-01, 巡檢, weapon-in-mocap.md 第十三段第 3 項): only
  -- its direction across the picture follows the line track. Off for any clip not listed.
  if(styles_.GUN_DEPTH_PALM or{})[name]==true then plan.gun_depth_palm=true end
  -- The wrist's bend past a soft limit given back to the arm for a mesh-fitted weapon (styles.WEAPON6D release {knee, cap},
  -- by clip prefix; B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第十二段): flowhmr_ue_retarget.py weapon6d_release, only
  -- where the track it gets is the fit (weapon_aim method weapon6d).
  if plan.weapon then
    for pre,c in pairs(styles_.WEAPON6D or{})do
      if name:sub(1,#pre)==pre and type(c.release)=='table'and(c.drive or os.getenv('OM_WEAPON6D_DRIVE')=='1')then plan.weapon6d_release=c.release end
    end
  end
  -- Clips whose left wrist takes the person's reach and left elbow the person's side (styles.LEFT_WRIST_FIT).
  if plan.weapon and(styles_.LEFT_WRIST_FIT or{})[name]then plan.two_hand_wrist_reach=true;plan.two_hand_src_pole=true end
  -- Clips whose left fist stays below the right one, toward the butt (styles.LEFT_BELOW; flowhmr_ue_retarget.py left_below).
  if plan.weapon and(styles_.LEFT_BELOW or{})[name]then plan.two_hand_left_below=true end
  -- The hero's own retarget chains (its manifest's retarget, FK only): the game's OmCharacterRetarget builds the target rig
  -- from them where they exist (character_retarget.lua target_chains), so the demo does too (巡檢 2026-11-19: 佐佐木 Hit's
  -- elbows 1.3-6.6 degrees off the game with the demo's auto chains + FBIK).
  local manifest_=p.join(HEROES,hero,'manifest.json')
  if p.is_file(manifest_)then local rt_=j.read(manifest_).retarget;if type(rt_)=='table'and rt_.chains then plan.target_chains=rt_ end end
  -- --hit-s SECONDS: the strike's contact; new heroes' left fist stays on the shaft within 3 keys of it (two_hand_fix).
  if options['--hit-s']then plan.two_hand_hit_s=assert(tonumber(options['--hit-s']),'--hit-s takes seconds')end
  -- The shaft lowered (degrees, + down) around the strike, by clip (styles.TWOHAND_HIT_PITCH; B 2026-12-19, 巡檢: 前田 普攻2／爆擊1
  -- 的槍頭在命中格高出目標約 20°): flowhmr_ue_retarget.py two_hand_fix, needs --hit-s.
  if(styles_.TWOHAND_HIT_PITCH or{})[name]then plan.two_hand_hit_pitch=styles_.TWOHAND_HIT_PITCH[name]end
  -- --two-hand-turn 0|90|180|270: pin the source's quarter turn instead of the per-clip vote (flowhmr_ue_retarget.py).
  if options['--two-hand-turn']then
    local turn=assert(tonumber(options['--two-hand-turn']),'--two-hand-turn takes degrees')
    assert(turn==0 or turn==90 or turn==180 or turn==270,'--two-hand-turn: 0, 90, 180 or 270')
    plan.two_hand_turn_deg=turn
  end
  local exe,file
  if not omfre_engine()then exe,file=editor(),project()end
  local out_dir=retarget_dir();p.mkdir_p(out_dir)
  -- The omfre engine writes a private folder until its output is accepted: never over the shared Unreal retargets.
  assert(not omfre_engine()or options['--retarget-dir'],'--engine omfre needs its own --retarget-dir')
  plan.result=p.join(out_dir,name..'-'..hero..'.json')
  local plan_file=omfre_engine()and p.join(out_dir,name..'-'..hero..'.plan.json')or p.join(UE_PROJECT_DIR,'retarget-'..plan.tag..'.json')
  j.write(plan_file,plan,omfre_engine())
  if p.is_file(plan.result)then os.remove(plan.result)end
  -- OM_TRIAL_RETARGET: a trial copy of flowhmr_ue_retarget.py, as render takes it (B 2026-11-21: the two-handed reach trial).
  local rt_script=p.absolute(os.getenv('OM_TRIAL_RETARGET')or p.join(b.root,'scripts/flowhmr_ue_retarget.py'),b.root)
  assert(p.is_file(rt_script),'missing retarget script '..rt_script)
  local result=omfre_engine()and r.run(PYTHON,{'-I',p.join(b.root,'scripts/omfre_anim/run.py')},
    {cwd=b.root,check=false,env={OM_FLOWHMR_RETARGET_PLAN=plan_file}})
  or r.run(exe,{file,'-run=pythonscript','-script='..rt_script,'-unattended','-nop4','-nosplash',
    '-nopause','-NullRHI','-NoSound','-NoLiveCoding','-abslog='..p.join(UE_PROJECT_DIR,'retarget-'..plan.tag..'.log')},
    {cwd=UE_PROJECT_DIR,check=false,env={OM_FLOWHMR_RETARGET_PLAN=plan_file}})
  assert(p.is_file(plan.result),'no retarget result ('..tostring(result.stderr)..'); see '..p.join(UE_PROJECT_DIR,'retarget-'..plan.tag..'.log'))
  local value=j.read(plan.result);assert(result.exit_code==0 and value.success,'retarget failed: '..tostring(value.error))
  -- The hero must keep its own size (nothing collapsed or blown up) and follow the source: a hand above the head in the
  -- source is above the head on the hero, and the pelvis drops when the source's does.
  local failures={}
  local ref_head=value.hero_ref_head_cm
  local src0,hero0=value.source_probe[tostring(frames[1])],value.hero_probe[tostring(frames[1])]
  -- The source's standing head height: the above-head margin is 8% of it, not of the frame's own head (真田 Death,
  -- 長槍 session 2026-11-18: lying on the floor the head is near zero and any hand flipped the test).
  local src_head=0
  for _,f in ipairs(frames)do src_head=math.max(src_head,value.source_probe[tostring(f)].Head[3])end
  for _,f in ipairs(frames)do
    local src,dst=value.source_probe[tostring(f)],value.hero_probe[tostring(f)]
    -- Head to the farther foot in 3D: the same body length standing or lying (a death clip ends on the floor). A deep
    -- crouch (red thunder slamming the floor) folds it to about half; a collapsed rig is far below.
    local function dist(a,c)return math.sqrt((a[1]-c[1])^2+(a[2]-c[2])^2+(a[3]-c[3])^2)end
    local span=math.max(dist(dst.Head,dst.foot_l),dist(dst.Head,dst.foot_r))
    if span<0.45*ref_head or span>1.3*ref_head then failures[#failures+1]=('frame %d: hero head-to-foot %.1f cm vs reference head %.1f cm'):format(f,span,ref_head)end
    -- A two-handed weapon puts the left hand on the shaft (two_hand_fix), so only the right hand follows the source there.
    for _,hand in ipairs(value.two_hand and {'hand_r'} or {'hand_l','hand_r'})do
      -- Only clear cases: a hand within 8% of body height of the head may land either side on a big-headed hero.
      -- With the head below half its standing height (lying, a deep crouch) up and down say nothing of the pose.
      local clear=src.Head[3]>0.5*src_head and math.abs(src[hand][3]-src.Head[3])>0.08*src_head
      if clear and (src[hand][3]>src.Head[3])~=(dst[hand][3]>dst.Head[3])then failures[#failures+1]=('frame %d: %s above-head differs'):format(f,hand)end
    end
    local src_drop,dst_drop=src0.pelvis[3]-src.pelvis[3],hero0.pelvis[3]-dst.pelvis[3]
    if src_drop>5 and dst_drop<1 then failures[#failures+1]=('frame %d: source pelvis drops %.1f cm, hero %.1f'):format(f,src_drop,dst_drop)end
    print(('flowhmr retarget: frame %d hero head %.1f pelvis %.1f hand_r %.1f hand_l %.1f cm'):format(f,dst.Head[3],dst.pelvis[3],dst.hand_r[3],dst.hand_l[3]))
  end
  assert(#failures==0,'retargeted clip does not follow the source:\n'..table.concat(failures,'\n'))
  print(('flowhmr retarget: PASS %s -> %s (%d chains, facing %+d deg) %s'):format(name,hero,value.target_rig_chains,value.facing.correction_deg,value.retargeted_clip))
  return plan.result
end

function steps.render(name,movie,diag)
  local hero=hero_option()
  local retarget_file=p.join(retarget_dir(),name..'-'..hero..'.json');assert(p.is_file(retarget_file),'run retarget first')
  assert(not options['--retarget-dir']or options['--diag-root']or not diag,'--retarget-dir needs its own --diag-root')
  local done=j.read(retarget_file);assert(done.success)
  local frames={}
  if diag=='bind' then frames={0}
  elseif diag=='yaw' then
    -- The silhouette match's frames: --frames, else the clip's first, middle and last.
    for v in (options['--frames']or''):gmatch('%d+')do frames[#frames+1]=math.tointeger(tonumber(v))end
    if #frames==0 then local n=j.read(p.join(BAKED_DIR,name..'.json')).frames;frames={0,n//2,n-1}end
  elseif movie or diag then
    -- Every frame of the clip, the hero alone from one camera (demo).
    for f=0,j.read(p.join(BAKED_DIR,name..'.json')).frames-1 do frames[#frames+1]=f end
  else
    for f in pairs(done.hero_probe)do frames[#frames+1]=math.tointeger(tonumber(f))end
    table.sort(frames)
  end
  -- --diag-root DIR: the diag renders somewhere else than target/flowhmr/diag (a before/after comparison that must not
  -- overwrite what the other sessions' checks read, 巡檢 2026-11-18).
  -- The drawn weapon's diag (side_by_side.py's acceptance video) never lands where the weapon check reads the motion's.
  assert(not(diag and options['--drawn-weapon'])or options['--diag-root'],'--drawn-weapon needs its own --diag-root')
  local diag_root=trial_dir(options['--diag-root']or(trial_env('OM_TRIAL_DIR')and p.join(trial_env('OM_TRIAL_DIR'),'diag')),
    p.join(WORK,'diag'),'render (diag)')
  local out_dir=diag and p.join(diag_root,(diag=='bind'and'bind'or name)..'-'..hero..(diag=='yaw'and'-yaw'or''))or p.join(trial_dir(trial_env('OM_TRIAL_DIR'),WORK,'render'),movie and 'movie' or 'stills',name..'-'..hero);p.mkdir_p(out_dir)
  local s=stamp();local plan_file=p.join(UE_PROJECT_DIR,'render-'..s..'.json')
  local plan={mode='render',movie=movie or nil,diag=diag,diag_yaw=tonumber(options['--diag-yaw']or''),library_head_cm=done.library_ref_head_cm,hero_head_cm=done.hero_ref_head_cm,hero=hero,frames=frames,hero_mesh=done.hero_mesh,library_mesh=done.library_mesh,source_clip=done.source_clip,
    retargeted_clip=done.retargeted_clip,out_dir=out_dir,result=p.join(out_dir,'render.json'),
    hero_facing_deg=done.facing.hero_deg,library_facing_deg=done.facing.library_deg,weapon=weapon_spec(hero,nil,name),
    -- The demo (acceptance video) hangs the weapon as the game draws it; the diag keeps the motion's (the weapon check).
    -- --drawn-weapon gives a diag the drawn weapon too (side_by_side.py's acceptance video), into its own --diag-root.
    weapon_drawn=((movie and not options['--motion-weapon'])or(diag=='clip'and options['--drawn-weapon']))and weapon_spec(hero,nil,name)and drawn_spec(hero,nil,name)or nil,
    -- The demo shows the hero the way the video saw the person (the bake's turn undone, the camera straight in front);
    -- --game-view keeps the game's facing and the three-quarter camera.
    video_view=movie and not options['--game-view'] or nil,
    bake_facing_deg=j.read(p.join(BAKED_DIR,name..'.json')).facing_deg,
    -- The weapon hidden from the key it leaves the hands (styles.WEAPON_DROP), as the game hides it.
    weapon_hide_from=done.weapon_drop_key,
    -- The blade turned in the fist per key (weapon_aim grip_aim), as the retarget left it.
    grip_track=done.grip_track}
  -- The video's own camera pitch (flowhmr_prop_track.py camera fit, [yaw, pitch, ...] radians): the render looks down or up
  -- as the video does, so the weapon's angle on the picture compares like for like (B 2026-11-18: 本多 Attack3's video looks
  -- down 21 degrees, the render 6, and a near-upright spear read 10 degrees flatter in the game; 巡檢 chose this over
  -- reprojecting in the check).
  -- The second weapon (styles.OFFHAND): hung on the other hand too; the diag records it as diag_armed_2 (the weapon check
  -- --offhand). The demo draws a set weapon as the game does (drawn_spec), a mirrored one at the motion's size.
  if plan.weapon and(require('flowhmr_styles').OFFHAND or{})[name]then
    plan.weapon2=offhand_spec(hero)
    plan.weapon_drawn2=plan.weapon_drawn and plan.weapon2.set and drawn_spec(hero,plan.weapon2.set)or nil
  end
  local track_=p.join(PROP_DIR,name..'.json')
  if p.is_file(track_)then
    local cam_=j.read(track_).camera
    -- FlowHMR's world is y up and the optical axis' up part is -sin(pitch): UE's pitch (+ up) is -pitch (B 2026-11-18).
    if type(cam_)=='table'and type(cam_[2])=='number'then plan.camera_pitch_deg=-math.deg(cam_[2])end
  end
  j.write(plan_file,plan,omfre_engine())
  if p.is_file(plan.result)then os.remove(plan.result)end
  for name in require('lfs').dir(out_dir)do if name:match('%.png$')then os.remove(p.join(out_dir,name))end end
  -- The full editor, offscreen: a commandlet's world never ticks, so posed bones would never reach the renderer.
  local exe=editor():gsub('UnrealEditor%-Cmd%.exe$','UnrealEditor.exe');local file=project()
  -- The editor runs with its own working directory: every path handed to it absolute (巡檢 2026-11-20: a trial's relative
  -- retarget script was not found and the editor idled under the lock). OM_TRIAL_RETARGET names a trial copy of
  -- flowhmr_ue_retarget.py (relative to the clone root); it must exist before the lock is taken.
  local script=p.absolute(os.getenv('OM_TRIAL_RETARGET')or p.join(b.root,'scripts/flowhmr_ue_retarget.py'),b.root)
  assert(p.is_file(script),'missing retarget script '..script)
  local abs_plan=p.absolute(plan_file,b.root)
  local render_log=p.absolute(p.join(UE_PROJECT_DIR,'render-'..s..'.log'),b.root)
  local log=run_locked(exe,{p.absolute(file,b.root),'-RenderOffscreen','-unattended','-nop4',
    '-nosplash','-NoSound','-NoLiveCoding','-abslog='..render_log},
    {cwd=UE_PROJECT_DIR,env={OM_FLOWHMR_RETARGET_PLAN=abs_plan,OM_FLOWHMR_RETARGET_SCRIPT=script},
     wait=wait_lock_seconds(3600),timeout_s=1800,stall_log=render_log,stall_s=tonumber(os.getenv('OM_RENDER_STALL_S')or'')or 300,result=plan.result},'render',out_dir)
  assert(p.is_file(plan.result),'no render result; see '..p.join(UE_PROJECT_DIR,'render-'..s..'.log')..'\n'..log:sub(-800))
  local value=j.read(plan.result);assert(value.success,'render failed: '..tostring(value.error))
  for _,still in ipairs(value.stills)do assert(p.attributes(p.join(out_dir,still)).size>10000,'empty still '..still)end
  -- The bodies the camera saw hold the retargeted pose (bone heights as retarget measured them), and the shots of one
  -- camera differ between frames: a still scene or an unrendered world would repeat the same picture.
  local h=require('tools.lua.lib.hash')
  for f,probe in pairs((diag=='bind'or diag=='yaw')and{}or value.pose_probe or {})do
    if done.hero_probe[f] then for _,bone in ipairs({'Head','hand_r','hand_l','pelvis'})do
      local want=done.hero_probe[f][bone][3]
      assert(math.abs(probe.hero[bone]-want)<2,('frame %s: rendered hero %s at %.1f cm, retarget measured %.1f'):format(f,bone,probe.hero[bone],want))
    end end
  end
  assert(value.pose_probe and next(value.pose_probe),'render recorded no pose probe')
  for _,tag in ipairs((diag=='bind'or diag=='yaw')and{}or diag and{'lib_lit','bare_lit','armed_lit'}or movie and {'movie_lit'} or {'front_lit','side_lit'})do
    local seen={}
    for _,f in ipairs(frames)do seen[h.sha256(p.join(out_dir,('%s_%03d_%s.png'):format(hero,f,tag)))]=true end
    local distinct=0;for _ in pairs(seen)do distinct=distinct+1 end
    assert(distinct>=math.min(2,#frames),tag..' stills are identical across frames')
  end
  print(('flowhmr render: %d stills in %s'):format(#value.stills,out_dir))
  return out_dir
end

function steps.add_to_game()
  refuse_in_trial('add-to-game')
  -- Baked clips into omfue through each hero's own retargeter (OmCharacterRetarget added_clips, the same path as
  -- scripts/mixamo_clips.lua): /Game/Omoba/Characters/AddedClipsV1/<hero>/<hero>_<clip>. The commandlet rebuilds a
  -- hero's folder from the plan, deleting whatever else is there, so a hero that already holds clips not listed here
  -- (Mixamo ones from mixamo_clips.lua) is refused: run those together through mixamo_clips.lua instead.
  local hero=hero_option()
  local names=clip_names('--clips required (Fh_A[,Fh_B])') -- checked before the locks
  -- A live match (UnrealEditor -game) that loaded this hero's clips keeps their uassets open through the run snapshot's
  -- Content junction, and the commandlet can neither delete nor save them (火槍 2026-11-19: 雜賀 SniperMode, Error 32 under
  -- an fx spotlight run). The import holds live_match from before it drops any library file until it is done; the lock goes
  -- as this function returns (巡檢 2026-11-19: label names the import and the hero, at most 20 minutes waiting by default,
  -- --wait-live-lock SECONDS to change it). No process is attached: the commandlet runs synchronously, so the lock counts as
  -- held for its grace (15 minutes) and a crash leaves it stale after that.
  -- --plan-only FILE (B 2026-11-21): write the commandlet's plan there and stop, nothing in omfue touched (a check of the C++
  -- through OmCharacterRetarget -OmRetargetOutput=/Game/Omoba/Scratch/...). It reads the retarget results from --retarget-dir.
  local plan_only=options['--plan-only']
  local live <close> = not plan_only and lock_lib.acquire(b.root,'live_match',{run=p.join(WORK,'game'),label='flowhmr add-to-game '..hero,
    wait_seconds=wait_lock_seconds(1200),wait_flag='--wait-live-lock',grace_seconds=900})or nil
  -- The snapshot's Content is a junction to live omfue: a game the last holder ran may still hold this hero's assets
  -- open, and the commandlet then fails to write them (Error 32, 2026-11-19). Before writing: every process the last
  -- holder attached is gone (machine_lock records them at release), then 30 s more for its handles (巡檢 2026-11-24;
  -- this replaces the import wrappers' own wait for an idle live_match, which other runs kept from ever coming).
  if live then
    local prev_run,count=lock_lib.wait_released_gone(b.root,'live_match',600)
    print(('flowhmr add-to-game: last live_match holder %s, %d process(es) gone; waiting 30 s'):format(tostring(prev_run),count))
    t.sleep_ms(30000)
  end
  -- --deliver Fh_A[,Fh_B] (巡檢 2026-11-24): the clips this run delivers, out of --clips. The rest of what the run changes in
  -- the hero's folder and in its --clips' library files goes back to git when it succeeds; the list of what was changed
  -- before is taken here, after the locks, so another group's import left uncommitted is never taken for ours
  -- (flowhmr_import_scope.lua). Without --deliver nothing is put back and the changed files are listed.
  local scope_lib=require('flowhmr_import_scope')
  local sha256=require('tools.lua.lib.hash').sha256
  local deliver
  if options['--deliver']then
    deliver={};local listed={};for _,clip in ipairs(names)do listed[clip]=true end
    for clip in options['--deliver']:gmatch('[^,]+')do assert(listed[clip],'--deliver '..clip..' is not in --clips');deliver[#deliver+1]=clip end
  end
  -- With --deliver, a clip not delivered is only a placeholder in the rebuilt folder: it goes back to git below, so it is
  -- imported without grip data (two_hand / weapon_aim) and its retarget json is not read (katana2h 2026-11-24: 淺井's game
  -- clips were imported from an older bake, their json no longer fits today's shared bake, 73 lines for 67 keys; 巡檢核准).
  local delivering={};for _,clip in ipairs(deliver or{})do delivering[clip]=true end
  local allow_stale={};for clip in(options['--allow-stale-rt']or''):gmatch('[^,]+')do
    assert(delivering[clip],'--allow-stale-rt '..clip..' is not in --deliver');allow_stale[clip]=true end
  local omfue_repo=p.join(b.root,'omfue')
  local scope_paths=scope_lib.scope(hero,names)
  local dirty_before=not plan_only and scope_lib.dirty(omfue_repo,scope_paths)or{}
  -- Any failure from here on puts back what this run changed in the hero's folder and the --clips' library files, and
  -- checks it, before live_match goes (巡檢 2026-11-24: 伊達's commandlet crashed, the lock went with 33 library files
  -- still changed and they were put back by hand 20 s later). Declared after the lock, so it closes first.
  local settled=false
  local guard <close> = not plan_only and setmetatable({},{__close=function(_,err)
    if err==nil or settled then return end
    local now=scope_lib.dirty(omfue_repo,scope_paths)
    local restored,_,left=scope_lib.settle(omfue_repo,dirty_before,now,{})
    for _,path in ipairs(restored)do print('flowhmr add-to-game: failed; put back omfue/'..path)end
    -- New files this run left (a library import that never was in git): moved aside with the evidence, not deleted.
    local stray_dir=p.join(WORK,'game',hero..'-failed-'..stamp())
    for path,code in pairs(now)do
      if code=='??'and not dirty_before[path]then
        p.mkdir_p(stray_dir);local src=p.join(omfue_repo,path)
        if p.is_file(src)then assert(os.rename(src,p.join(stray_dir,(path:gsub('[/\\]','__')))));print('flowhmr add-to-game: failed; moved aside omfue/'..path..' -> '..stray_dir)end
      end
    end
    local stray={}
    for path in pairs(scope_lib.dirty(omfue_repo,scope_paths))do if not dirty_before[path]then stray[#stray+1]=path end end
    table.sort(stray)
    for _,path in ipairs(stray)do print('flowhmr add-to-game: STILL CHANGED omfue/'..path)end
    print(('flowhmr add-to-game: failed; put back %d, left %d, still changed %d at %s, before live_match goes; do not commit'):format(#restored,#left,#stray,os.date('%H:%M:%S')))
  end})or nil
  local wanted,added={},{}
  -- --one-hand-clips A,B: clips where the free hand leaves the weapon (the walk swings the left arm, an old clip that
  -- went in without the fix): no two-hand grip on them even with --two-hand (Honda 2026-11-11).
  local one_hand={};for clip in(options['--one-hand-clips']or''):gmatch('[^,]+')do one_hand[clip]=true end
  -- --set-clips gun:Fh_A,Fh_B: those clips are gripped with the hero's gun set weapon (retarget them with --weapon-set gun).
  local set_of={}
  for set,clips in(options['--set-clips']or''):gmatch('([%w_]+):([^;]+)')do for clip in clips:gmatch('[^,]+')do set_of[clip]=set end end
  for _,clip in ipairs(names)do
    assert(clip:match('^Fh_[A-Za-z0-9_]+$'),'clip names start with Fh_: '..clip)
    local fbx=p.join(WORK,'baked',clip..'.fbx');assert(p.is_file(fbx),'missing '..fbx..' (run bake)')  -- the shared bake only
    wanted[clip]=true;added[#added+1]={name=clip,fbx=fbx}
    local placeholder=deliver~=nil and not delivering[clip]
    if placeholder then print('flowhmr add-to-game: '..clip..' not delivered: placeholder without grip data, put back after')end
    -- A delivered clip's retarget older than its bake is a retarget of an earlier take (玉子 2026-11-24: Inahime CastB c4 read
    -- the shared retargeted json of 08:08, baked 17:40, and went in with the old bow). mtimes only (cp -p keeps the old one,
    -- git checkout sets now), so only --deliver clips are checked, and --allow-stale-rt Fh_A[,Fh_B] lets one through by name,
    -- logged (巡檢 2026-11-24).
    if deliver~=nil and not placeholder then
      local rt=p.join(retarget_dir(),clip..'-'..hero..'.json')
      if p.is_file(rt)then
        local rt_t=p.attributes(rt).modification
        for _,src in ipairs({fbx,p.join(WORK,'baked',clip..'.json')})do
          if p.is_file(src)and p.attributes(src).modification>rt_t+1 then
            local why=('%s: retarget %s (%s) is older than %s (%s)'):format(clip,rt,os.date('%Y-%m-%d %H:%M:%S',rt_t),
              src,os.date('%Y-%m-%d %H:%M:%S',p.attributes(src).modification))
            if allow_stale[clip]then print('flowhmr add-to-game: --allow-stale-rt '..why)
            else error(why..'; retarget it again, or --allow-stale-rt '..clip..' if this retarget is the one to deliver')end
            break
          end
        end
      end
    end
    -- --two-hand: the commandlet puts the left hand on the weapon's shaft (OmTwoHandGrip, needs the omfue build that has
    -- it; docs/character_pipeline/flowhmr-mocap.md 9.8). Off by default: clips go in exactly as before.
    -- A clip with a weapon in each hand (styles.OFFHAND) is never gripped two-handed: the other hand holds its own.
    local offhand_clip=(require('flowhmr_styles').OFFHAND or{})[clip]
    if options['--two-hand']and not one_hand[clip]and not offhand_clip and not placeholder then
      local w=assert(weapon_spec(hero,set_of[clip],clip),hero..' has no weapon on hand_r to hold in both hands')
      assert(w.two_hand,hero..'\'s weapon is not two-handed (flowhmr_styles.lua)')
      added[#added].two_hand={translation_cm=w.translation_cm,rotation_deg=w.rotation_deg,scale=w.scale,grip=w.grip,center_z=w.center_z,
        butt_side=w.two_hand_mode=='close' or nil}
      -- The pole's line per key from the reviewed demo's retarget (flowhmr_ue_retarget.py two_hand_lines): the game clip
      -- holds the weapon as the demo does instead of guessing without the captured wrists (Honda 2026-11-11).
      local rt=p.join(retarget_dir(),clip..'-'..hero..'.json')
      local lines=p.is_file(rt)and j.read(rt).two_hand_lines
      assert(type(lines)=='table'and #lines>1,'no two_hand_lines in '..rt..': retarget '..clip..' again (it records them since 2026-11-11)')
      added[#added].two_hand.lines=lines
      -- The lines are the prop's axis measured on the video (flowhmr_ue_retarget.py two_hand_exact): no smoothing in the game.
      if j.read(rt).two_hand_exact==true then added[#added].two_hand.exact_lines=true end
      -- The right hand's line as the demo finally used it (two_hand_lines_final, already smoothed) and the left fist's bar
      -- way along the shaft (two_hand_bar_sign): the game takes the demo's choices, it does not make its own (長槍 session
      -- 2026-11-18: 真田 7 of 11 clips off the demo at their ends, FirstWarrior's left fist half a turn round).
      local final=j.read(rt).two_hand_lines_final
      if type(final)=='table'and #final==#lines then added[#added].two_hand.lines=final;added[#added].two_hand.lines_final=true end
      local bar=tonumber(j.read(rt).two_hand_bar_sign)
      if bar then added[#added].two_hand.bar_sign=bar end
      -- The wrist's extra bend at the shoulder (flowhmr_ue_retarget.py wrist_share_shoulder, 巡檢 2026-11-19): OmTwoHandGrip
      -- bShoulderShare.
      if j.read(rt).two_hand_shoulder_share then added[#added].two_hand.shoulder_share=true end
      -- Without the turn about the shoulder-wrist line, half at the elbow (styles.TWOHAND_SHOULDER_MODE ns50): bShoulderSplit.
      if j.read(rt).two_hand_shoulder_mode=='ns50'then added[#added].two_hand.shoulder_split=true end
      -- A katana's edge side per key and the mesh's edge axis (flowhmr_ue_retarget.py two_hand_faces, 使用者 2026-11-17
      -- 「記住武士刀是有正面反面的」): OmTwoHandGrip turns the right fist about the blade the same way.
      local faces=j.read(rt).two_hand_faces
      if type(faces)=='table'and #faces==#lines then
        added[#added].two_hand.faces=faces;added[#added].two_hand.edge_axis=j.read(rt).two_hand_edge_axis
      end
      -- A katana's per-key weights (two_hand_mode 'close'): the game blends the grip in and out as the demo does.
      -- And a pole's where the person's left hand leaves the shaft (flowhmr_ue_retarget.py two_hand_released_frames,
      -- 長槍 session 2026-11-18): the hero's left arm keeps its own motion there.
      -- Any key held only in part too (長槍 session 2026-11-19: 真田 BraveWarriors / FirstWarrior, none released but keys
      -- at 0.51-0.67, the game held them whole and came out 10-20 cm off the demo there).
      local partly=false
      for _,wt in ipairs(j.read(rt).two_hand_weights or {})do if tonumber(wt)and tonumber(wt)<0.999 then partly=true;break end end
      if w.two_hand_mode=='close'or(tonumber(j.read(rt).two_hand_released_frames)or 0)>0 or partly then
        local weights=j.read(rt).two_hand_weights
        assert(type(weights)=='table'and #weights==#lines,'no two_hand_weights in '..rt..': retarget '..clip..' again')
        added[#added].two_hand.weights=weights
        -- The right hand's own weights where the video's blade line turns it beyond the two-handed keys.
        local aim=j.read(rt).two_hand_aim_weights
        if type(aim)=='table'and #aim==#lines then added[#added].two_hand.aim_weights=aim end
      end
      -- The raised right hand (flowhmr_ue_retarget.py raise_right_hand, katana2h 2026-11-18): OmTwoHandGrip RaiseCm.
      local raise=j.read(rt).two_hand_raise_cm
      if type(raise)=='table'and #raise==#lines then added[#added].two_hand.raise_cm=raise end
      -- The rear hand's reach (flowhmr_ue_retarget.py right_reach, 巡檢 2026-11-19): OmTwoHandGrip RightMoveCm.
      local rmove=j.read(rt).two_hand_right_move_cm
      if type(rmove)=='table'and #rmove==#lines then added[#added].two_hand.right_move_cm=rmove end
      -- The left fist's place on the shaft and the left elbow's side as the retarget chose them from the person's hands
      -- (flowhmr_ue_retarget.py two_hand_left_t / two_hand_left_pole): OmTwoHandGrip LeftT, LeftPoles.
      local left_t,left_pole=j.read(rt).two_hand_left_t,j.read(rt).two_hand_left_pole
      if type(left_t)=='table'and #left_t==#lines then added[#added].two_hand.left_t=left_t end
      if type(left_pole)=='table'and #left_pole==#lines then added[#added].two_hand.left_pole=left_pole end
      -- New heroes' wrist limits (flowhmr_ue_retarget.py two_hand_wrist_limit): OmTwoHandGrip WristBendMaxDeg / WristTwistMaxDeg.
      local twl=j.read(rt).two_hand_wrist_limit
      local lroll=j.read(rt).two_hand_left_roll_deg
      if type(lroll)=='table'and #lroll==#lines then added[#added].two_hand.left_roll_deg=lroll end
      local lft=j.read(rt).two_hand_left_forearm_fix
      if type(lft)=='table'and #lft==#lines then added[#added].two_hand.left_forearm_fix=lft end
      if type(twl)=='table'then added[#added].two_hand.wrist_bend_max_deg,added[#added].two_hand.wrist_twist_max_deg=twl[1],twl[2]end
    end
    -- A one-handed weapon (any hand, a bow): the axis measured on the video per key, as the reviewed retarget wrote it
    -- (flowhmr_ue_retarget.py weapon_aim); omfue OmWeaponAim turns the game clip's weapon hand the same way (2026-11-17).
    if not added[#added].two_hand and not options['--no-weapon-aim']and not placeholder then
      local rt=p.join(retarget_dir(),clip..'-'..hero..'.json')
      -- A clip retargeted two-handed carries no weapon_aim: added one-handed it kept FlowHMR's own wrist (火槍 session
      -- 2026-11-18: 雜賀 Move's gun 30-40 degrees low in the game, its retarget run without --one-hand).
      assert(not(p.is_file(rt)and j.read(rt).two_hand),clip..' was retargeted two-handed but is added one-handed: retarget it again with --one-hand')
      local aim=p.is_file(rt)and j.read(rt).weapon_aim
      if type(aim)=='table'and type(aim.torso)=='table'and #aim.torso>1 then
        local w=assert(weapon_spec(hero,set_of[clip],clip),hero..' has no weapon')
        assert(w.bone==aim.bone,clip..': weapon_aim was written for '..tostring(aim.bone)..', the weapon is on '..w.bone)
        added[#added].weapon_aim={bone=w.bone,translation_cm=w.translation_cm,rotation_deg=w.rotation_deg,scale=w.scale,
          torso=aim.torso,face=aim.face,
          -- A bow's string side measured on its mesh (flowhmr_ue_retarget.py mesh_string_side), not a vote in C++.
          side_axis=aim.side_from=='mesh'and aim.side_axis or nil,
          -- A blade's tip end from its mesh (flowhmr_ue_retarget.py TIP_SIGN), not the vote.
          tip_sign=aim.tip_from=='mesh'and aim.tip_sign or nil,
          -- The arm round the shoulder-wrist line first (OmWeaponAim bWristSwivel), as the demo did.
          wrist_swivel=aim.wrist_swivel or nil,
          -- The wrist's extra bend half at the elbow, half at the shoulder (OmWeaponAim bWristSplit), as the retarget did.
          wrist_split=aim.aim_arm=='split50'or nil,
          -- The clip's own wrist limits (styles.WRIST_LIMIT, B 2026-12-01), as the retarget used them.
          wrist_bend_max_deg=aim.wrist_bend_max_deg,wrist_twist_max_deg=aim.wrist_twist_max_deg}
        -- The blade turned in the fist (styles.GRIP_AIM, flowhmr_ue_retarget.py grip_track; B 2026-12-10, weapon-in-mocap.md
        -- 第十五段補充二十一): the commandlet rolls the forearm and gives the hand its share as the retarget did, and writes
        -- the weapon's turn per key into the clip (curves OmGripQX..QW), which the game puts on the held weapon.
        local gt=(j.read(rt).grip_track or{}).weapon_aim
        if gt then
          assert(#gt.q==#aim.torso and #gt.forearm_roll_deg==#aim.torso and type(gt.wrist_q)=='table'and #gt.wrist_q==#aim.torso,
            clip..': grip_track keys do not match weapon_aim (retarget it again)')
          added[#added].weapon_aim.grip={roll_deg=gt.forearm_roll_deg,wrist_q=gt.wrist_q,q=gt.q}
          print(('flowhmr add-to-game: %s grip track (blade turned in the fist), %d keys'):format(clip,#gt.q))
        end
        print(('flowhmr add-to-game: %s weapon aim on %s, %d keys'):format(clip,w.bone,#aim.torso))
      end
      -- The second weapon's (styles.OFFHAND; flowhmr_ue_retarget.py weapon_aim_2): omfue's commandlet turns that hand too.
      if offhand_clip then
        local aim2=p.is_file(rt)and j.read(rt).weapon_aim_2
        assert(type(aim2)=='table'and type(aim2.torso)=='table'and #aim2.torso>1,clip..': OFFHAND but '..rt..' has no weapon_aim_2 (retarget it again)')
        local w2=offhand_spec(hero)
        assert(w2.bone==aim2.bone,clip..': weapon_aim_2 was written for '..tostring(aim2.bone)..', the second weapon is on '..w2.bone)
        added[#added].weapon_aim_2={bone=w2.bone,translation_cm=w2.translation_cm,rotation_deg=w2.rotation_deg,scale=w2.scale,
          torso=aim2.torso,face=aim2.face,side_axis=aim2.side_from=='mesh'and aim2.side_axis or nil,
          tip_sign=aim2.tip_from=='mesh'and aim2.tip_sign or nil,wrist_swivel=aim2.wrist_swivel or nil,
          wrist_split=aim2.aim_arm=='split50'or nil,
          wrist_bend_max_deg=aim2.wrist_bend_max_deg,wrist_twist_max_deg=aim2.wrist_twist_max_deg}
        print(('flowhmr add-to-game: %s second weapon aim on %s, %d keys'):format(clip,w2.bone,#aim2.torso))
      end
    end
    -- A loop baked open gets a closing key equal to its first in the game clip (styles.LOOP_CLOSE; omfue OmCharacterRetarget
    -- loop_close, B 2026-11-29, 巡檢: UE played 伊達 RunKW (keys-1)/30 s and jumped the last key to the first, A jb65).
    if (require('flowhmr_styles').LOOP_CLOSE or{})[clip]then
      added[#added].loop_close=true;print(('flowhmr add-to-game: %s loop closed (styles.LOOP_CLOSE)'):format(clip))
    end
    -- The commandlet reuses an existing library import of the same name: drop it unless it is the very import of this
    -- bake (its record in library_src, flowhmr_import_scope.lua; a file time is no proof, a git checkout renews it).
    local imported=p.join(b.root,'omfue/Content/Omoba/Characters/AddedClipsV1/library',clip..'.uasset')
    local why=not plan_only and scope_lib.library_stale(p.join(WORK,'library_src',clip..'.json'),fbx,imported,sha256)
    if why then assert(os.remove(imported));print('flowhmr add-to-game: re-importing '..clip..' ('..why..')')end
  end
  -- --library-clips Mx_A,...: clips already imported into AddedClipsV1/library (a Mixamo one whose source fbx is gone,
  -- 2026-11-16 玉子 Mx_Throw_Short): the commandlet reuses the library import by name, so they stay in the rebuilt folder.
  for clip in(options['--library-clips']or''):gmatch('[^,]+')do
    local imported=p.join(b.root,'omfue/Content/Omoba/Characters/AddedClipsV1/library',clip..'.uasset')
    assert(p.is_file(imported),'--library-clips: no library import '..imported)
    wanted[clip]=true;added[#added+1]={name=clip,fbx=imported}
  end
  local folder=p.join(b.root,'omfue/Content/Omoba/Characters/AddedClipsV1',hero)
  local others={}
  if p.is_directory(folder)then
    for file in require('lfs').dir(folder)do
      local clip=file:match('^'..hero..'_(.+)%.uasset$')
      if clip and not wanted[clip]then others[#others+1]=clip end
    end
  end
  assert(plan_only or #others==0,hero..' already has added clips the commandlet would delete: '..table.concat(others,', ')..
    '\nlist them too, or add the Fh_ clips through scripts/mixamo_clips.lua together with them')
  local plan=require('character_retarget').validate(b.root,{hero},'tripo_v1');plan.added_clips=added
  if plan_only then j.write(p.absolute(plan_only,b.root),plan,true);print('flowhmr add-to-game: plan only, '..plan_only);return end
  local evidence=p.join(WORK,'game',hero..'-'..stamp());p.mkdir_p(evidence)
  local plan_file,output=p.join(evidence,'plan.json'),p.join(evidence,'result.json');j.write(plan_file,plan,false)
  -- The commandlet deletes the hero's added clips before it saves the new ones: a run that fails between the two left live
  -- omfue without them (火槍 session 2026-11-18: 15 locked in a run snapshot, 5 of 雜賀's deleted from live). The clips as
  -- they were go to the evidence folder first and come back when the run fails.
  local backup=p.join(evidence,'previous');p.mkdir_p(backup)
  local kept={}
  if p.is_directory(folder)then
    for file in require('lfs').dir(folder)do
      if file:match('^'..hero..'_.+%.uasset$')then
        local src,dst=p.join(folder,file),p.join(backup,file)
        local fi=assert(io.open(src,'rb'));local data=fi:read('a');fi:close()
        local fo=assert(io.open(dst,'wb'));fo:write(data);fo:close()
        kept[#kept+1]=file
      end
    end
  end
  local exe=editor();local snapshot=require('ue_run_snapshot').prepare(b.root)
  local result=r.run(exe,{snapshot.uproject,'-run=OmCharacterRetarget','-OmRetargetPlan='..plan_file,'-OmRetargetResult='..output,
    '-unattended','-nop4','-nosplash','-nopause','-NoSound','-NoLiveCoding','-abslog='..p.join(evidence,'engine.log')},{cwd=snapshot.project_dir,check=false})
  local value=p.is_file(output)and j.read(output)or{}
  if not(result.exit_code==0 and value.success)then
    for _,file in ipairs(kept)do
      local fi=assert(io.open(p.join(backup,file),'rb'));local data=fi:read('a');fi:close()
      local fo=assert(io.open(p.join(folder,file),'wb'));fo:write(data);fo:close()
    end
    print(('flowhmr add-to-game: failed; restored %d clip(s) of %s as they were'):format(#kept,hero))
  end
  assert(result.exit_code==0 and value.success,'retarget into omfue failed: '..tostring(value.error)..' (see '..evidence..')')
  for _,clip in ipairs(names)do
    local asset=p.join(folder,hero..'_'..clip..'.uasset');assert(p.is_file(asset),'commandlet saved no '..asset)
    print('flowhmr add-to-game: '..asset)
  end
  -- Which bake each library import now holds; taken before a non-delivered clip's file goes back to git below, so a
  -- put-back one no longer matches its record and is imported again next time.
  for _,clip in ipairs(names)do
    local imported=p.join(b.root,'omfue/Content/Omoba/Characters/AddedClipsV1/library',clip..'.uasset')
    if p.is_file(imported)then scope_lib.record_library(p.join(WORK,'library_src',clip..'.json'),p.join(WORK,'baked',clip..'.fbx'),imported,sha256)end
  end
  local dirty_after=scope_lib.dirty(omfue_repo,scope_paths)
  if deliver then
    local restored,kept,left=scope_lib.settle(omfue_repo,dirty_before,dirty_after,scope_lib.deliver_paths(hero,deliver))
    settled=true  -- the delivered files stay; the check below fails the run with them listed, not put back
    for _,path in ipairs(restored)do print('flowhmr add-to-game: put back (not delivered) omfue/'..path)end
    for _,path in ipairs(left)do print('flowhmr add-to-game: WARNING left as is omfue/'..path)end
    print(('flowhmr add-to-game: put back %d, left %d; commit these %d now, by explicit path:'):format(#restored,#left,#kept))
    for _,path in ipairs(kept)do print('  omfue/'..path)end
    -- After the put-back, only the delivered clips and their library files may differ from HEAD in the hero's folder and
    -- the --clips' library files; a placeholder imported without grip data must be back as it was (巡檢 2026-11-24). The
    -- hero's folder holds one uasset per clip (the grip rides in the clip, b56966ce changed only the clip and its library
    -- file). What was already changed before this run (another group's import) is left out and listed.
    local wanted_paths=scope_lib.deliver_paths(hero,deliver)
    local stray={}
    for path in pairs(scope_lib.dirty(omfue_repo,scope_paths))do
      if not wanted_paths[path]and not dirty_before[path]then stray[#stray+1]=path end
    end
    table.sort(stray)
    for path in pairs(dirty_before)do if not wanted_paths[path]then print('flowhmr add-to-game: changed before this run, not checked omfue/'..path)end end
    for _,path in ipairs(stray)do print('flowhmr add-to-game: NOT DELIVERED BUT CHANGED omfue/'..path)end
    assert(#stray==0,('add-to-game: %d file(s) not delivered still differ from HEAD after the put-back; do not commit (see above)'):format(#stray))
  else
    settled=true
    local changed={};for path in pairs(dirty_after)do if not dirty_before[path]then changed[#changed+1]=path end end;table.sort(changed)
    print(('flowhmr add-to-game: no --deliver, nothing put back; %d file(s) changed by this run:'):format(#changed))
    for _,path in ipairs(changed)do print('  omfue/'..path)end
  end
  print(('flowhmr add-to-game: %d clip(s) for %s, saved %d; evidence %s'):format(#names,hero,value.saved or -1,evidence))
end

function steps.demo(name)
  -- Side by side: the source video (left) and the hero playing the retargeted clip (right), one mp4.
  local hero=hero_option()
  local video=p.absolute(options['--video']or p.join(WORK,'videos',name..'.mp4'),b.root);assert(p.is_file(video),'missing video '..video)
  local frames_dir=steps.render(name,true)
  local out=p.absolute(options['--out']or p.join(trial_dir(trial_env('OM_TRIAL_DIR'),WORK,'demo'),'demo',name..'-'..hero..'.mp4'),b.root);p.mkdir_p(p.parent(out))
  local report=j.read(p.join(BAKED_DIR,name..'.json'))
  -- A retimed clip (flowhmr_to_library --retime) has no single step: the bake lists each frame's source frame.
  -- JSON null reads back as a non-number, so only numbers count (2026-11-11: the retimed attacks failed here).
  local speed=report.speed or{}
  local step=type(speed.source_step)=='number'and speed.source_step or 1
  local first=type(speed.source_first)=='number'and speed.source_first or report.first or 0
  local args={'-I',p.join(b.root,'scripts/flowhmr_demo_video.py'),'--video',video,'--frames',frames_dir,'--hero',hero,'--out',out,
    '--fps',tostring(report.fps or 30),'--first',tostring(first),
    '--step',tostring(step),'--title',name,'--playback',options['--playback']or'1'}
  -- A mirrored motion (flowhmr_synth_release.py --mirror): flip the video too, so left and right still match.
  local synth=p.join(WORK,'motions',name..'.synth.json')
  if p.is_file(synth)and j.read(synth).mirror==true then args[#args+1]='--mirror-source'end
  if report.retime and type(speed.source_frames)=='table'then
    local list={};for i,v in ipairs(speed.source_frames)do list[i]=('%.2f'):format(v)end
    args[#args+1]='--source-frames';args[#args+1]=table.concat(list,',')
  end
  local result=r.run(PYTHON,args,{cwd=b.root,check=false})
  io.write(result.stdout or'');assert(result.exit_code==0 and p.is_file(out),'demo compose failed:\n'..tostring(result.stderr):sub(-1200))
  print('flowhmr demo: '..out)
  return out
end

if command=='doctor' then os.exit(steps.doctor()and 0 or 1)
elseif command=='smplx-substitute' then
  -- Build the SMPL-H-shaped body model from the user's SMPL-X file (scripts/flowhmr_smplx_to_smplh.py); never replaces a
  -- real SMPL-H model, and the source file is only read.
  local source=p.absolute(options['--smplx']or p.join(b.root,'ref/SMPLX_NEUTRAL.npz'),b.root);assert(p.is_file(source),'missing '..source)
  assert(not p.is_file(SMPLH_MODEL)or p.is_file(SMPLH_PROVENANCE),'a real SMPL-H model.npz is already installed; not replacing it')
  p.mkdir_p(p.parent(SMPLH_MODEL))
  local result=r.run(PYTHON,{'-I',p.join(b.root,'scripts/flowhmr_smplx_to_smplh.py'),source,SMPLH_MODEL,SMPLH_PROVENANCE},{cwd=b.root,check=false})
  io.write(result.stdout or'');assert(result.exit_code==0,'substitute failed:\n'..tostring(result.stderr):sub(-1200))
elseif command=='video' then steps.video(name_option())
elseif command=='infer' then steps.infer(name_option())
elseif command=='bake' then steps.bake(name_option())
elseif command=='verify-ue' then
  steps.verify_ue(clip_names('--clips required'))
elseif command=='retarget' then steps.retarget(name_option())
elseif command=='render' then steps.render(name_option())
elseif command=='demo' then steps.demo(name_option())
elseif command=='diag' then
  -- 持刀診斷 (使用者 2026-11-17): the source video, the FlowHMR bake on the library mannequin, the retargeted clip on the hero
  -- bare and armed, frame for frame (scripts/flowhmr_diag_video.py).
  local name,hero=name_option(),hero_option()
  local video=p.absolute(options['--video']or p.join(WORK,'videos',name..'.mp4'),b.root);assert(p.is_file(video),'missing video '..video)
  local frames_dir=steps.render(name,false,'clip')
  local out=p.absolute(options['--out']or p.join(trial_dir(trial_env('OM_TRIAL_DIR'),WORK,'diag'),'diag',name..'-'..hero..'.mp4'),b.root);p.mkdir_p(p.parent(out))
  local report=j.read(p.join(BAKED_DIR,name..'.json'))
  local speed=report.speed or{}
  local args={'-I',p.join(b.root,'scripts/flowhmr_diag_video.py'),'clip','--video',video,'--frames',frames_dir,'--hero',hero,'--out',out,
    '--fps',tostring(report.fps or 30),'--first',tostring(type(speed.source_first)=='number'and speed.source_first or report.first or 0),
    '--step',tostring(type(speed.source_step)=='number'and speed.source_step or 1),'--title',name}
  local synth=p.join(WORK,'motions',name..'.synth.json')
  if p.is_file(synth)and j.read(synth).mirror==true then args[#args+1]='--mirror-source'end
  if report.retime and type(speed.source_frames)=='table'then
    local list={};for i,v in ipairs(speed.source_frames)do list[i]=('%.2f'):format(v)end
    args[#args+1]='--source-frames';args[#args+1]=table.concat(list,',')
  end
  local result=r.run(PYTHON,args,{cwd=b.root,check=false})
  io.write(result.stdout or'');assert(result.exit_code==0 and p.is_file(out),'diag compose failed:\n'..tostring(result.stderr):sub(-1200))
  print('flowhmr diag: '..out)
elseif command=='diag-yaw' then
  -- The bare hero's silhouette every 10 degrees around it at a few frames, for flowhmr_weapon_check.py --align.
  print('flowhmr diag-yaw: '..steps.render(name_option(),false,'yaw'))
elseif command=='diag-bind' then
  -- The hero in its reference pose with the weapon as the game mounts it, the hand bone's and the weapon's axes drawn on.
  -- Takes any clip already retargeted to the hero (--name) for its rig and facing.
  local name,hero=name_option(),hero_option()
  local frames_dir=steps.render(name,false,'bind')
  local out=p.absolute(options['--out']or p.join(trial_dir(trial_env('OM_TRIAL_DIR'),WORK,'diag-bind'),'diag','bind-'..hero..'.png'),b.root);p.mkdir_p(p.parent(out))
  local result=r.run(PYTHON,{'-I',p.join(b.root,'scripts/flowhmr_diag_video.py'),'bind','--frames',frames_dir,'--hero',hero,'--out',out},{cwd=b.root,check=false})
  io.write(result.stdout or'');assert(result.exit_code==0 and p.is_file(out),'diag-bind compose failed:\n'..tostring(result.stderr):sub(-1200))
  print('flowhmr diag-bind: '..out)
elseif command=='add-to-game' then steps.add_to_game()
elseif command=='weapon-run' then steps.weapon_run(name_option())
elseif command=='pipeline' then
  local name=name_option();hero_option()
  local evidence={schema='omoba.flowhmr-pipeline.v1',name=name,hero=options['--hero']or'honda_tadakatsu',started=os.date('!%Y-%m-%dT%H:%M:%SZ'),steps={}}
  local file=p.join(WORK,'pipeline',name..'-'..stamp()..'.json');p.mkdir_p(p.parent(file))
  local function step(label,fn)
    print('== '..label)
    local ok,value=pcall(fn,name)
    evidence.steps[#evidence.steps+1]={step=label,ok=ok,value=ok and value or tostring(value)}
    j.write(file,evidence,true)
    if not ok then error(('pipeline stopped at %s (evidence %s):\n%s'):format(label,file,tostring(value)),0)end
  end
  if not options['--video']then step('video',steps.video)end
  step('infer',steps.infer)
  step('bake',steps.bake)
  step('verify-ue',function()steps.verify_ue({name})return true end)
  step('retarget',steps.retarget)
  step('render',steps.render)
  print('flowhmr pipeline: done '..file)
else
  error('usage: flowhmr_clip.lua doctor | pipeline | video | infer | bake | verify-ue | retarget | render | demo (see the header)',0)
end
