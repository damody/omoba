-- 英雄動作不經 Unreal 進 omfre 的入口（W15）。實際工作在 scripts/omfre_anim/hero.py。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')

local STEPS={prep=true,bake=true,check=true,sheet=true,game=true,film=true,pack=true,bind=true}
-- 批次（scripts/omfre_anim/batch.py）：登記片名、找切點、選兩臂配合方式、整理檢查結果，或整位一次做完。
local BATCH={register=true,cut=true,tune=true,report=true,all=true}
if not(STEPS[arg[1]]or BATCH[arg[1]])or not arg[2] then
  print([[用法：tools\lua\lua.exe scripts\omfre_anim.lua <步驟> <規格.json> [片 …]
  all    一次做完：register → prep → bake → tune → game → film → pack → report，並記機器時間
  register、cut、tune、report：見 scripts/omfre_anim/batch.py 開頭
  prep   原片 → 動補與 2D 關節（自己排 live_match 鎖，一次 5 支）
  bake   剪格 → 烘焙 → 重定向 → 出手朝向 → 逐格武器檢查
  check  只重跑逐格武器檢查
  sheet  六招並排圖，出手格放大
  game   匯出成 omfre 動作檔，用 omfre 載入播放：動作圖、全槽檢查、朝向表
  film   交付影片：原片與 omfre 畫面並排
  pack   實機用的外加資產套件與動作槽綁定
  bind   <規格> <沒有覆寫的 presentation.json>：寫進 om-content 的動作綁定覆寫檔]])
  os.exit(arg[1]=='--help' and 0 or 2)
end
local python=path.join(b.root,'target/flowhmr/venv/Scripts/python.exe')
assert(path.is_file(python),'找不到動補的 Python 環境：'..python)
local words={'"'..python..'"','-X','utf8','-I','"'..path.join(b.root,BATCH[arg[1]]and'scripts/omfre_anim/batch.py'or'scripts/omfre_anim/hero.py')..'"'}
for _,word in ipairs(arg) do
  assert(not word:find('["%%&|<>^]'),'參數不能含命令列特殊字元：'..word)
  words[#words+1]='"'..word..'"'
end
-- 直接接在這個視窗上，才看得到進度。
local _,_,code=os.execute('"'..table.concat(words,' ')..'"')
os.exit(code or 1)
