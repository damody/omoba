-- Prompt -> mp4 with Grok Build (headless `grok -p`), for scripts/flowhmr_clip.lua (docs/character_pipeline/flowhmr-mocap.md).
--
--   tools\lua\lua.exe scripts\grok_video.lua --prompt "..." --out target\flowhmr\videos\clip.mp4 [--seconds 6|10] [--resolution 480p|720p]
--   tools\lua\lua.exe scripts\grok_video.lua --prompt-file prompt.txt --out ...
--   ... --first-frame still.png   animate this image instead of generating one (every action of a hero starts from
--   its idle's first frame: the same person in the same combat stance, flowhmr_hero_set.lua)
--
-- Grok only gets the two media tools (image_gen for the first frame, image_to_video to animate it): no shell, no
-- file edits. The tools save under ~/.grok/sessions/... and reply with the absolute path, which is copied to --out.
-- A team on Zero Data Retention cannot use the video tools (the team admin turns ZDR off, or sets
-- [tools] zdr_video_output_s3); that refusal is reported as such, not retried.
local script=debug.getinfo(1,'S').source:sub(2);local dir=assert(script:match('^(.*)[/\\]'));package.path=dir..'/?.lua;'..package.path
local b=require('_bootstrap');local p,j,r=b.lib('path'),b.lib('json'),b.lib('process')

local options={};local i=1
while i<=#arg do options[arg[i]]=assert(arg[i+1],arg[i]..' needs a value');i=i+2 end
local prompt=options['--prompt'] or (options['--prompt-file'] and assert(p.read(options['--prompt-file'])))
assert(prompt and #prompt>10,'--prompt or --prompt-file required')
local out=p.absolute(assert(options['--out'],'--out required'),b.root)
local seconds=options['--seconds'] or '6';assert(seconds=='6' or seconds=='10','--seconds is 6 or 10')
local resolution=options['--resolution'] or '720p';assert(resolution=='480p' or resolution=='720p')
local home=assert(os.getenv('USERPROFILE'),'USERPROFILE not set')
local grok=options['--grok'] or p.join(home,'.grok/bin/grok.exe');assert(p.is_file(grok),'Grok Build not found: '..grok)

-- The person must stay readable for motion capture: one subject, whole body, locked camera, plain background.
local MOCAP_RULES='One single person only. The whole body including both feet stays inside the frame for the entire clip. '
  ..'Locked-off static camera at chest height, no pan, no zoom, no cuts. Plain evenly lit studio background, flat floor. '
  ..'Realistic human proportions, natural physically plausible motion, no motion blur trails, no text.'
local work=p.join(b.root,'target/grok-video',os.date('%Y%m%d-%H%M%S'));p.mkdir_p(work)
local first_frame=options['--first-frame']
local steps
if first_frame then
  -- Copied next to the log under an ASCII name: image_to_video once failed to read a path it was given.
  local src=p.absolute(first_frame,b.root);assert(p.is_file(src),'missing --first-frame '..src)
  first_frame=p.join(work,'first'..(src:match('%.%w+$')or'.png'));p.write(first_frame,assert(p.read(src,true)),true,true)
  steps={'Make one video and nothing else. Use only this tool:',
    ('1) image_to_video with the image %s as the first frame, duration %s, resolution_name %s, and a prompt describing the motion below. '
      ..'The video starts exactly from that image: the same person, clothes, prop, pose and camera.'):format((first_frame:gsub('\\','/')),seconds,resolution)}
else
  steps={'Make one video and nothing else. Use only these tools, in this order:',
    '1) image_gen with aspect_ratio 16:9: the first frame of the video, the person standing still in the starting pose described below.',
    ('2) image_to_video with that image, duration %s, resolution_name %s, and a prompt describing the motion below.'):format(seconds,resolution)}
end
local instruction=table.concat({
  steps[1],steps[2],steps[3] or '',
  'Reply with exactly one line: VIDEO=<absolute path the image_to_video tool returned>. If a tool fails, reply ERROR=<the tool error verbatim> and stop.',
  '','Motion and scene: '..prompt,'','Constraints: '..MOCAP_RULES},'\n')
p.write(p.join(work,'instruction.txt'),instruction,true)
local tools=first_frame and 'image_to_video' or 'image_gen,image_to_video'
local result=r.run(grok,{'-p',instruction,'--tools',tools,'--allow',tools,'--max-turns','6','--output-format','plain'},{cwd=work,check=false})
local text=(result.stdout or'')..'\n'..(result.stderr or'')
p.write(p.join(work,'grok.log'),text,true)
if text:find('ZDR',1,true)or text:lower():find('zero data retention',1,true)then
  error('Grok video tools are disabled by Zero Data Retention on this Grok team account.\n'
    ..'The user (team admin) must turn ZDR off for the team, or configure [tools] zdr_video_output_s3 '
    ..'(https://docs.x.ai/build/settings/zdr-video-storage). Log: '..p.join(work,'grok.log'),0)
end
if text:find('not authenticated',1,true)or text:find('grok login',1,true)then error('Grok Build is not signed in: run `grok login` once. Log: '..p.join(work,'grok.log'),0)end
local video=text:match('VIDEO=([^\r\n]+%.mp4)')
assert(result.exit_code==0 and video and p.is_file(video),'Grok did not return a video; see '..p.join(work,'grok.log')..'\n'..text:sub(-800))
p.mkdir_p(p.parent(out));p.write(out,assert(p.read(video,true)),true,true)
j.write(p.join(work,'summary.json'),{schema='omoba.grok-video.v1',prompt=prompt,seconds=tonumber(seconds),resolution=resolution,source=video,out=out,first_frame=first_frame},false)
print('grok video: wrote '..out)
