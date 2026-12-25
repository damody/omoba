-- Prompt -> mp4 with Grok Build (headless `grok -p`), for scripts/flowhmr_clip.lua (docs/character_pipeline/flowhmr-mocap.md).
--
--   tools\lua\lua.exe scripts\grok_video.lua --prompt "..." --out target\flowhmr\videos\clip.mp4 [--seconds 6|10] [--resolution 480p|720p]
--   tools\lua\lua.exe scripts\grok_video.lua --prompt-file prompt.txt --out ...
--   ... --first-frame still.png   animate this image instead of generating one (every action of a hero starts from
--   its idle's first frame: the same person in the same combat stance, flowhmr_hero_set.lua)
--   ... --tool reference --first-frame still.png --seconds 1..15 [--last-frame still.png] [--keyframe 1.33=pose.png[,2=b.png]]
--       [--aspect-ratio W:H]   reference_to_video instead of image_to_video (巡檢 2026-11-24): image_to_video only makes
--       6 or 10 s and Grok spreads a 2 s attack over all of it (玉子 CritPowerT released at 4.0 s). reference_to_video takes
--       1-15 s and pins exact frames: the first, the last (the idle stance again, so the clip ends back in it) and up to 4
--       inside, which Grok snaps to a 1/3 s grid. Without --tool the image_to_video instruction is unchanged.
--       --aspect-ratio defaults to the first frame's own (its PNG/JPEG size, nearest of Grok's ratios): a 16:9 video of a
--       4:3 still enlarged the person and cut the bow's top tip off (玉子 DownB 2026-11-24).
--   ... --edit-image still.png --prompt "add ..." --out edited.png   one image_edit, no video (a wooden training dummy
--   added to the idle's first frame, the start of every attack: 使用者 2026-11-10 攻擊要打木頭人，不要像表演)
--
-- Grok only gets the media tools it needs (image_gen for the first frame, image_to_video to animate it, image_edit):
-- no shell, no file edits. The tools save under ~/.grok/sessions/... and reply with the absolute path, which is copied
-- to --out. A team on Zero Data Retention cannot use the video tools (the team admin turns ZDR off, or sets
-- [tools] zdr_video_output_s3); that refusal is reported as such, not retried.
local script=debug.getinfo(1,'S').source:sub(2);local dir=assert(script:match('^(.*)[/\\]'));package.path=dir..'/?.lua;'..package.path
local b=require('_bootstrap');local p,j,r=b.lib('path'),b.lib('json'),b.lib('process')

local options={};local i=1
-- An option given twice is refused: the second used to replace the first without a word (玉子 KyudoB 2026-11-24 nearly
-- sent --keyframe twice and lost the 0.33 s pose). Several keyframes go in one --keyframe, joined by commas.
while i<=#arg do
  assert(options[arg[i]]==nil,arg[i]..' given twice (several keyframes: --keyframe 0.33=a.png,1.0=b.png)')
  options[arg[i]]=assert(arg[i+1],arg[i]..' needs a value');i=i+2
end
local prompt=options['--prompt'] or (options['--prompt-file'] and assert(p.read(options['--prompt-file'])))
assert(prompt and #prompt>10,'--prompt or --prompt-file required')
local out=p.absolute(assert(options['--out'],'--out required'),b.root)
local tool=options['--tool'] or 'image';assert(tool=='image' or tool=='reference','--tool is image or reference')
local seconds=options['--seconds'] or '6'
if tool=='image' then assert(seconds=='6' or seconds=='10','--seconds is 6 or 10')
else
  local n=math.tointeger(tonumber(seconds));assert(n and n>=1 and n<=15,'--seconds is a whole 1..15 with --tool reference')
  assert(options['--first-frame'],'--tool reference needs --first-frame')
end
assert(tool=='reference' or not(options['--last-frame']or options['--keyframe']),'--last-frame and --keyframe need --tool reference')
local resolution=options['--resolution'] or '720p';assert(resolution=='480p' or resolution=='720p')
local home=assert(os.getenv('USERPROFILE'),'USERPROFILE not set')
local grok=options['--grok'] or p.join(home,'.grok/bin/grok.exe');assert(p.is_file(grok),'Grok Build not found: '..grok)

-- The person must stay readable for motion capture: one subject, whole body, locked camera, plain background.
local MOCAP_RULES='One single person only. The whole body including both feet stays inside the frame for the entire clip. '
  ..'Locked-off static camera at chest height, no pan, no zoom, no cuts. Plain evenly lit studio background, flat floor. '
  ..'Realistic human proportions, natural physically plausible motion, no motion blur trails, no text.'
-- A random tail and an existence check keep runs started in the same second apart (spear-mocap 2026-11-18).
local work;repeat work=p.join(b.root,'target/grok-video',os.date('%Y%m%d-%H%M%S')..('_%04x'):format(math.random(0,0xffff))) until not p.exists(work);p.mkdir_p(work)
-- What Grok sees: an empty folder outside the repo whose name tells nothing of the project or the account (協調者
-- 2026-12-26). It runs there and its instruction names only paths there; the log and the summary stay in `work`.
local send;repeat send=(b.root:match('^%a:')or'D:')..('/tmp/clip-%08x'):format(math.random(0,0x7fffffff)) until not p.exists(send);p.mkdir_p(send)

local function run_grok(instruction,tools)
  local shown_root=instruction:lower():gsub('\\','/')
  assert(not shown_root:find(b.root:lower():gsub('\\','/'),1,true),'the instruction names a path inside the repo')
  p.write(p.join(work,'instruction.txt'),instruction,true)
  local result=r.run(grok,{'-p',instruction,'--tools',tools,'--allow',tools,'--max-turns','6','--output-format','plain'},{cwd=send,check=false})
  local text=(result.stdout or'')..'\n'..(result.stderr or'')
  p.write(p.join(work,'grok.log'),text,true)
  if text:find('ZDR',1,true)or text:lower():find('zero data retention',1,true)then
    error('Grok media tools are disabled by Zero Data Retention on this Grok team account.\n'
      ..'The user (team admin) must turn ZDR off for the team, or configure [tools] zdr_video_output_s3 '
      ..'(https://docs.x.ai/build/settings/zdr-video-storage). Log: '..p.join(work,'grok.log'),0)
  end
  if text:find('not authenticated',1,true)or text:find('grok login',1,true)then error('Grok Build is not signed in: run `grok login` once. Log: '..p.join(work,'grok.log'),0)end
  return result,text
end

-- Copied next to the log under an ASCII name: image_to_video once failed to read a path it was given.
local function staged(path,name)
  local src=p.absolute(path,b.root);assert(p.is_file(src),'missing '..src)
  local copy=p.join(send,name..(src:match('%.%w+$')or'.png'));p.write(copy,assert(p.read(src,true)),true,true)
  return copy,(copy:gsub('\\','/'))
end

if options['--edit-image']then
  local still,shown=staged(options['--edit-image'],'source')
  local instruction=table.concat({'Edit one image and nothing else. Use only this tool:',
    ('1) image_edit on the image %s with the edit below. Keep everything else exactly as it is: the same person, face, '
      ..'clothes, prop, pose, framing, camera, background and lighting.'):format(shown),
    'Reply with exactly one line: IMAGE=<absolute path the image_edit tool returned>. If the tool fails, reply ERROR=<the tool error verbatim> and stop.',
    '','Edit: '..prompt},'\n')
  local result,text=run_grok(instruction,'image_edit')
  local image=text:match('IMAGE=([^\r\n]+%.%w+)')
  assert(result.exit_code==0 and image and p.is_file(image),'Grok did not return an image; see '..p.join(work,'grok.log')..'\n'..text:sub(-800))
  p.mkdir_p(p.parent(out));p.write(out,assert(p.read(image,true)),true,true)
  j.write(p.join(work,'summary.json'),{schema='omoba.grok-image-edit.v1',prompt=prompt,source=still,image=image,out=out},false)
  print('grok image edit: wrote '..out)
  os.exit(0)
end

local first_frame,steps=options['--first-frame'],nil
local pinned
-- Width and height of a PNG or JPEG, or nil.
local function image_size(file)
  local f=assert(io.open(file,'rb'));local data=f:read(65536);f:close()
  if data:sub(1,8)=='\137PNG\r\n\26\n' then return string.unpack('>I4I4',data,17)end
  if data:sub(1,2)=='\255\216' then
    local i=3
    while i+8<=#data do
      local marker,len=data:byte(i+1),string.unpack('>I2',data,i+2)
      if marker>=0xC0 and marker<=0xC3 then local h,w=string.unpack('>I2I2',data,i+5);return w,h end
      i=i+2+len
    end
  end
end
local RATIOS={{'16:9',16/9},{'4:3',4/3},{'3:2',3/2},{'1:1',1},{'2:3',2/3},{'3:4',3/4},{'9:16',9/16}}
local function aspect_of(file)
  local w,h=image_size(file);assert(w and h and h>0,'cannot read the size of '..file..'; pass --aspect-ratio')
  local best,gap
  for _,r in ipairs(RATIOS)do local d=math.abs(math.log((w/h)/r[2]));if not gap or d<gap then best,gap=r[1],d end end
  return best
end
if tool=='reference' then
  local shown;first_frame,shown=staged(first_frame,'first')
  local aspect=options['--aspect-ratio']or aspect_of(first_frame)
  pinned={first_frame=first_frame,aspect_ratio=aspect}
  local args={('first_frame %s'):format(shown)}
  local keys={}
  for item in (options['--keyframe']or''):gmatch('[^,]+')do
    local at,path=item:match('^%s*([%d.]+)%s*=%s*(.-)%s*$')
    local t=assert(tonumber(at),'--keyframe SECONDS=IMAGE, got '..item);assert(t>0 and t<tonumber(seconds),'keyframe '..at..' s is not inside the clip')
    local copy,kshown=staged(path,'key'..(#keys+1))
    keys[#keys+1]={image=copy,timestamp_s=t};args[#args+1]=('keyframe %s at timestamp_s %s'):format(kshown,at)
  end
  assert(#keys<=4,'at most 4 keyframes')
  if #keys>0 then pinned.keyframes=keys end
  if options['--last-frame']then
    local copy,lshown=staged(options['--last-frame'],'last');pinned.last_frame=copy;args[#args+1]=('last_frame %s'):format(lshown)
  end
  steps={'Make one video and nothing else. Use only this tool:',
    ('1) reference_to_video with %s, no images and no voices, aspect_ratio %s, duration %s, resolution_name %s, and a prompt '
      ..'describing the motion below. The pinned frames are exact frames of this video: the same person, clothes, prop, pose and camera.')
      :format(table.concat(args,', '),aspect,seconds,resolution)}
elseif first_frame then
  local shown;first_frame,shown=staged(first_frame,'first')
  steps={'Make one video and nothing else. Use only this tool:',
    ('1) image_to_video with the image %s as the first frame, duration %s, resolution_name %s, and a prompt describing the motion below. '
      ..'The video starts exactly from that image: the same person, clothes, prop, pose and camera.'):format(shown,seconds,resolution)}
else
  steps={'Make one video and nothing else. Use only these tools, in this order:',
    '1) image_gen with aspect_ratio 16:9: the first frame of the video, the person standing still in the starting pose described below.',
    ('2) image_to_video with that image, duration %s, resolution_name %s, and a prompt describing the motion below.'):format(seconds,resolution)}
end
local instruction=table.concat({
  steps[1],steps[2],steps[3] or '',
  'Reply with exactly one line: VIDEO=<absolute path the image_to_video tool returned>. If a tool fails, reply ERROR=<the tool error verbatim> and stop.',
  '','Motion and scene: '..prompt,'','Constraints: '..MOCAP_RULES},'\n')
-- Grok intermittently cannot read back the image its own session just wrote ("image reference not readable", its session
-- path encoding; 2026-11-11 it stopped 3 of 5 trial heroes in a row). Nothing was rendered then: try again, at most 3 times.
local result,text
for attempt=1,3 do
  result,text=run_grok(instruction,tool=='reference' and 'reference_to_video' or first_frame and 'image_to_video' or 'image_gen,image_to_video')
  if not text:find('image reference not readable',1,true)then break end
  print(('grok video: image reference not readable, retry %d/3'):format(attempt))
end
local video=text:match('VIDEO=([^\r\n]+%.mp4)')
-- Grok sometimes retypes its session folder's escaped separator %5C as \5C (2026-11-17 Fh_DateMasamune_Chudan): the file is
-- there under the real name.
if video and not p.is_file(video)then
  local fixed=video:gsub('\\5C','%%5C')
  if p.is_file(fixed)then video=fixed end
end
assert(result.exit_code==0 and video and p.is_file(video),'Grok did not return a video; see '..p.join(work,'grok.log')..'\n'..text:sub(-800))
p.mkdir_p(p.parent(out));p.write(out,assert(p.read(video,true)),true,true)
j.write(p.join(work,'summary.json'),{schema='omoba.grok-video.v1',prompt=prompt,seconds=tonumber(seconds),resolution=resolution,source=video,out=out,first_frame=first_frame,tool=tool~='image' and tool or nil,pinned=pinned},false)
print('grok video: wrote '..out)
