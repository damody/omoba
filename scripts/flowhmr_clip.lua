-- Video -> FlowHMR motion -> the CC0 library skeleton -> an FBX Unreal imports (docs/character_pipeline/flowhmr-mocap.md).
--
--   tools\lua\lua.exe scripts\flowhmr_clip.lua doctor
--   tools\lua\lua.exe scripts\flowhmr_clip.lua infer --video clip.mp4 --name Fh_Slash [--static-camera] [--vggt-interval 10] [--wait-live-lock S]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua bake --name Fh_Slash [--npz motion.npz | --synthetic] [--face first|clip|none]
--                                              [--root-motion keep|inplace] [--first N] [--last N] [--blender exe]
--   tools\lua\lua.exe scripts\flowhmr_clip.lua verify-ue --clips Fh_Slash[,Fh_B] [--ue-root D:\UE5.8_Omoba]
--
-- FlowHMR is the third_party/flowhmr submodule, run by the venv target/flowhmr/venv (see the doc for setup).
-- infer writes target/flowhmr/motions/<name>.npz; bake writes target/flowhmr/baked/<name>.fbx and <name>.json
-- (scripts/flowhmr_to_library.py in Blender); verify-ue imports baked clips into a scratch project under
-- target/flowhmr/ue-verify (never omfue) and checks frame count and bone positions against the bake.
local script=debug.getinfo(1,'S').source:sub(2);local dir=assert(script:match('^(.*)[/\\]'));package.path=dir..'/?.lua;'..package.path
local b=require('_bootstrap');local p,j,r,t=b.lib('path'),b.lib('json'),b.lib('process'),b.lib('time')

local FLOWHMR=p.join(b.root,'third_party/flowhmr')
local WORK=p.join(b.root,'target/flowhmr')
local PYTHON=p.join(WORK,'venv/Scripts/python.exe')
local LIBRARY=p.join(b.root,'omfue/SourceArt/Characters/QuaterniusV1/animation_library.fbx')
local BLENDERS={p.join(b.root,'target/tools/blender/blender-4.5.9-windows-x64/blender.exe'),'C:/Program Files/Blender Foundation/Blender 4.5/blender.exe'}
local MIN_FREE_GB=50
-- Files run_v2m_demo_generation.py requires, and who provides each (manual = license or gated access, docs/character_pipeline/flowhmr-mocap.md).
local REQUIRED={
  {'checkpoints/flowhmr_latest/flowhmr_latest.ckpt','public: huggingface fafsaf1/flowhmr-0.46B (non-commercial weights license)'},
  {'ckpts/yolox/yolox_l.pth','public: YOLOX release 0.1.1rc0'},
  {'assets/body_models/smpl_neutral_J_regressor.pt','public: GVHMR asset'},
  {'assets/body_models/smplh/neutral/model.npz','MANUAL: register at mano.is.tue.mpg.de, SMPL-H (AMASS smplh_amass_neutral)'},
  {'ckpts/sam-3d-body-dinov3/model.ckpt','MANUAL: request access to huggingface facebook/sam-3d-body-dinov3'},
  {'ckpts/sam-3d-body-dinov3/assets/mhr_model.pt','MANUAL: same download as model.ckpt'},
  {'ckpts/vggt-omega/vggt_omega_1b_512.pt','MANUAL: request access to huggingface facebook/VGGT-Omega (not needed with --static-camera)',vggt=true},
}

local command=arg[1];local options={};local i=2
local FLAGS={['--static-camera']=true,['--synthetic']=true}
while i<=#arg do
  local key=arg[i];assert(key:match('^%-%-'),'unexpected argument '..key)
  if FLAGS[key] then options[key]=true;i=i+1 else options[key]=assert(arg[i+1],key..' needs a value');i=i+2 end
end
local function name_option()
  local name=assert(options['--name'],'--name required (letters, digits, _; e.g. Fh_Sword_Slash)')
  assert(name:match('^[A-Za-z][A-Za-z0-9_]*$'),'invalid --name '..name);return name
end
local function blender()
  local chosen=options['--blender'];if chosen then assert(p.is_file(chosen),'missing '..chosen);return chosen end
  for _,candidate in ipairs(BLENDERS)do if p.is_file(candidate)then return candidate end end
  error('Blender 4.5 not found; pass --blender <blender.exe>')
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

if command=='doctor' then
  local ok=true
  local function check(label,pass,detail)print(('%s %s%s'):format(pass and '[ok]  ' or '[MISS]',label,detail and (' - '..detail)or''));ok=ok and pass end
  check('third_party/flowhmr submodule',p.is_file(p.join(FLOWHMR,'run_v2m_demo_generation.py')),'git submodule update --init third_party/flowhmr')
  check('venv python',p.is_file(PYTHON),'see docs/character_pipeline/flowhmr-mocap.md section 2')
  if p.is_file(PYTHON)then
    local probe=r.run(PYTHON,{'-c','import torch,yolox;print(torch.__version__,torch.cuda.is_available())'},{check=false})
    check('torch + CUDA',probe.exit_code==0 and probe.stdout:match('True')~=nil,(probe.stdout..probe.stderr):gsub('%s+$',''):sub(-200))
  end
  for _,row in ipairs(REQUIRED)do check(row[1],p.is_file(p.join(FLOWHMR,row[1])),row[2])end
  check('Blender 4.5',pcall(blender))
  check('CC0 library fbx',p.is_file(LIBRARY),LIBRARY)
  print(ok and 'flowhmr doctor: ready' or 'flowhmr doctor: not ready (MANUAL rows need the user; see docs/character_pipeline/flowhmr-mocap.md)')
  os.exit(ok and 0 or 1)

elseif command=='infer' then
  local name=name_option();local video=p.absolute(assert(options['--video'],'--video required'),b.root)
  assert(p.is_file(video),'missing video '..video);assert(p.is_file(PYTHON),'venv missing: run doctor')
  local static=options['--static-camera']==true
  local missing=missing_files(static)
  if #missing>0 then
    local lines={};for _,row in ipairs(missing)do lines[#lines+1]='  '..row[1]..'  <- '..row[2]end
    error('FlowHMR inputs missing (third_party/flowhmr/...):\n'..table.concat(lines,'\n'),0)
  end
  local run=p.join(WORK,'runs',name..'-'..os.date('%Y%m%d-%H%M%S'));p.mkdir_p(run)
  local args={p.join(FLOWHMR,'run_v2m_demo_generation.py'),video,'--device','cuda:0'}
  if static then args[#args+1]='--static_camera' else args[#args+1]='--vggt_interval';args[#args+1]=options['--vggt-interval']or'10'end
  if options['--steps']then args[#args+1]='--steps';args[#args+1]=options['--steps']end
  -- One heavy GPU workload at a time: FlowHMR waits for (and holds off) live matches and their recordings (E197 lock).
  local lock <close> = require('machine_lock').acquire(b.root,'live_match',{run=run,label='flowhmr_clip infer '..name,
    wait_seconds=require('machine_lock').wait_seconds(options['--wait-live-lock'])or 0})
  local stdout,stderr=p.join(run,'flowhmr.stdout.log'),p.join(run,'flowhmr.stderr.log')
  local _,record=r.spawn_owned(PYTHON,args,{cwd=FLOWHMR,stdout=stdout,stderr=stderr,env={PYTHONUTF8='1',PYTHONIOENCODING='utf-8'}})
  lock:attach(record,'flowhmr python')
  print('flowhmr infer: running ('..stdout..')')
  local started=t.monotonic_ms()
  while not r.wait_owned(record,30000)do print(('flowhmr infer: %d s'):format((t.monotonic_ms()-started)//1000))end
  local log=(p.read(stdout)or'')..(p.read(stderr)or'')
  local stem=assert(video:match('([^/\\]+)%.[^.]+$'))
  local npz=p.join(FLOWHMR,'output',stem,'flowhmr_latest.npz')
  assert(log:find('ok=1 failed=0',1,true)and p.is_file(npz),'FlowHMR failed; see '..stdout..' and '..stderr..'\n'..log:sub(-1500))
  local out=p.join(WORK,'motions',name..'.npz');p.mkdir_p(p.parent(out))
  p.write(out,assert(p.read(npz,true)),true,true)
  j.write(p.join(run,'summary.json'),{schema='omoba.flowhmr-infer.v1',name=name,video=video,static_camera=static,npz=out,
    seconds=(t.monotonic_ms()-started)/1000},false)
  print('flowhmr infer: wrote '..out)

elseif command=='bake' then
  local name=name_option()
  local motion=options['--synthetic']and'synthetic'or p.absolute(options['--npz']or p.join(WORK,'motions',name..'.npz'),b.root)
  assert(motion=='synthetic'or p.is_file(motion),'missing motion '..tostring(motion)..' (run infer, or pass --npz)')
  local out=p.join(WORK,'baked',name..'.fbx');p.mkdir_p(p.parent(out))
  local args={'-b','--python-exit-code','1','-P',p.join(b.root,'scripts/flowhmr_to_library.py'),'--','--library',LIBRARY,'--motion',motion,
    '--out',out,'--report',p.join(WORK,'baked',name..'.json')}
  for _,key in ipairs({'--face','--root-motion','--first','--last','--ratio'})do if options[key]then args[#args+1]=key;args[#args+1]=options[key]end end
  local result=r.run(blender(),args,{cwd=b.root,check=false})
  for line in (result.stdout or''):gmatch('[^\n]+')do if line:find('OM_FLOWHMR',1,true)then print(line)end end
  assert(result.exit_code==0 and p.is_file(out),'bake failed: '..name..'\n'..tostring(result.stdout):sub(-1500)..tostring(result.stderr):sub(-800))
  print('flowhmr bake: wrote '..out)

elseif command=='verify-ue' then
  local engine=p.absolute(options['--ue-root']or'D:/UE5.8_Omoba',b.root)
  local editor=p.join(engine,'Engine/Binaries/Win64/UnrealEditor-Cmd.exe');assert(p.is_file(editor),'missing '..editor)
  local gb=free_gb();assert(gb>=MIN_FREE_GB,('only %.1f GB physical memory free; Unreal needs %d GB'):format(gb,MIN_FREE_GB))
  local clips,reports={},{}
  for clip in assert(options['--clips'],'--clips required'):gmatch('[^,]+')do
    local report=j.read(p.join(WORK,'baked',clip..'.json'))
    clips[#clips+1]={name=clip,fbx=p.join(WORK,'baked',clip..'.fbx'),probe_frame=report.probe_frame};reports[clip]=report
  end
  local root=p.join(WORK,'ue-verify');local project=p.join(root,'proj/FlowhmrVerify.uproject');p.mkdir_p(p.join(root,'proj/Content'))
  -- A scratch content-only project: Python scripting is enabled here only, never in omfue.
  p.write(project,j.encode({FileVersion=3,EngineAssociation='',Description='Scratch project for scripts/flowhmr_clip.lua verify-ue',
    Plugins={{Name='PythonScriptPlugin',Enabled=true},{Name='EditorScriptingUtilities',Enabled=true}}}),true)
  local stamp=os.date('%Y%m%d-%H%M%S');local plan_file,result_file=p.join(root,'plan-'..stamp..'.json'),p.join(root,'result-'..stamp..'.json')
  j.write(plan_file,{library=LIBRARY,clips=clips,result=result_file},false)
  print(('flowhmr verify-ue: %.0f GB free, importing %d clip(s) with %s'):format(gb,#clips,engine))
  local result=r.run(editor,{project,'-run=pythonscript','-script='..p.join(b.root,'scripts/flowhmr_ue_verify.py'),'-unattended','-nop4','-nosplash',
    '-nopause','-NullRHI','-NoSound','-NoLiveCoding','-abslog='..p.join(root,'engine-'..stamp..'.log')},{cwd=root,check=false,env={OM_FLOWHMR_VERIFY_PLAN=plan_file}})
  assert(p.is_file(result_file),'no verify result; see '..p.join(root,'engine-'..stamp..'.log'))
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
    print(('flowhmr verify-ue: %s %d frames %.2f s, %d bone tracks, probe frame %d matched'):format(row.name,row.frames or -1,row.seconds or -1,row.bones_tracked or -1,report.probe_frame))
  end
  assert(#failures==0,'UE import differs from the bake:\n'..table.concat(failures,'\n'))
  print('flowhmr verify-ue: PASS '..result_file)

else
  error('usage: flowhmr_clip.lua doctor | infer | bake | verify-ue (see the header)',0)
end
