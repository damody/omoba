-- 把 net_match --record 1 錄下的兩隊畫面資料，用真前端重畫成左右並排的影片。
--   tools\lua\lua.exe scripts\bench\net_match_video.lua 目錄 [左邊玩家 1] [右邊玩家 6] [從第幾格 900] [幾格 600] [輸出檔]
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')
local dir=path.absolute(assert(arg[1],'要給目錄'),b.root)
local sides={tonumber(arg[2] or 1),tonumber(arg[3] or 6)}
local from,count=tonumber(arg[4] or 900),tonumber(arg[5] or 600)
local out=arg[6] and path.absolute(arg[6],b.root) or path.join(dir,'two-teams.mp4')
-- 用現在建好的前端，不用錄影當時的那一份：改了畫面可以拿同一場重畫來對照。
local game=path.join(b.root,'client/target/release/om-client.exe')
local shots={} for tick=from,from+count-1 do shots[#shots+1]=tick end
local jobs={}
for _,player in ipairs(sides) do
  local folder=path.join(dir,('frames-%d'):format(player));path.mkdir_p(folder)
  jobs[#jobs+1]={game,process.spawn(game,{'-om-replay='..path.join(dir,'screen-'..player..'.omenv'),'-om-replay-shots='..table.concat(shots,','),
    '-om-shot-dir='..folder,'-om-window=1280x720','-om-replay-draw','-om-replay-center','-om-root='..path.join(b.root,'omfre'),
    '-om-assets-file='..path.join(b.root,'omfre/target/packages/omfre-windows.omp')},
    {cwd=b.root,stdout=path.join(dir,'replay-'..player..'.out'),stderr=path.join(dir,'replay-'..player..'.log')})}
end
for _,job in ipairs(jobs) do assert(process.wait(job[2],900000),'重畫逾時') end
local ffmpeg={'-y'}
for _,player in ipairs(sides) do
  local folder=path.join(dir,('frames-%d'):format(player))
  local first for name in require('lfs').dir(folder) do if name:match('%.png$') then first=name break end end
  assert(first,'玩家 '..player..' 沒有畫出任何一格，看 replay-'..player..'.log')
  for _,v in ipairs{'-framerate','30','-start_number',tostring(from),'-i',path.join(folder,(first:gsub('%d+(%D*)$','%%d%1')))} do ffmpeg[#ffmpeg+1]=v end
end
for _,v in ipairs{'-filter_complex','hstack=inputs=2','-c:v','libx264','-crf','20','-pix_fmt','yuv420p',out} do ffmpeg[#ffmpeg+1]=v end
process.run('ffmpeg',ffmpeg,{cwd=b.root})
print(out)
