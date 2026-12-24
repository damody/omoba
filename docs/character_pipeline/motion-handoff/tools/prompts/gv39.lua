-- 私人包裝（B 12-19 reel39 武士刀第一批，由 reel36 gv36.lua 複製）：讀共用 scripts/grok_video.lua 原文，把動補限制換成單人灰棚風格化動畫、無特效限制後執行；不改共用檔。
local src='D:/omoba/scripts/grok_video.lua'
local f=assert(io.open(src,'rb'));local code=f:read('a');f:close()
local function swap(old,new) local s,e=code:find(old,1,true);assert(s,'not found: '..old:sub(1,40));code=code:sub(1,s-1)..new..code:sub(e+1) end
swap("local MOCAP_RULES='One single person only. The whole body including both feet stays inside the frame for the entire clip. '\n  ..'Locked-off static camera at chest height, no pan, no zoom, no cuts. Plain evenly lit studio background, flat floor. '\n  ..'Realistic human proportions, natural physically plausible motion, no motion blur trails, no text.'",
 "local MOCAP_RULES='One single character alone on an empty plain gray seamless studio stage with a soft floor shadow; no other person or object ever appears. '\n  ..'The character holds exactly one sword in the right hand only, the left hand never holds the sword. The whole body including both feet stays inside the frame for the entire clip. '\n  ..'Locked-off static wide camera, no pan, no zoom, no cuts. Stylized 3D game character animation, clean animation playblast, character only, no visual effects, no blood, no text, no subtitles, no user interface.'")
swap("the first frame of the video, the person standing still in the starting pose described below.",
 "the first frame of the video, the swordsman and the scene at the start described below.")
swap("'--max-turns','6'","'--max-turns','10'")
local fn=assert(load(code,'@'..src))
fn(...)
