local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local M=require('omfre_fx')
local checks=0
local function ok(cond,name) assert(cond,name);checks=checks+1 end

-- 參數：三種對象只能給一個，步驟名要認得。
local options=M.options({'--hero','x','--steps','text,report'})
ok(options.steps.text and options.steps.report and not options.steps.record,'只跑指定的步驟')
ok(M.options({'--item','a,b'}).items[2]=='b' and M.options({'--item','a'}).steps.record,'道具清單，步驟預設全部')
options=M.options({'--draft','d.lua','--view','NS_x','--no-build'})
ok(options.view and options.system=='NS_x' and options.no_build,'--view 可帶系統名')
ok(M.options({'--draft','d.lua','--view','--no-build'}).system==nil,'--view 後面是旗標時不吃掉')
ok(not pcall(M.options,{}) and not pcall(M.options,{'--hero','x','--item','y'}),'對象不能缺也不能重複')
ok(not pcall(M.options,{'--hero','x','--steps','build'}) and not pcall(M.options,{'--hero'}),'錯的步驟與缺值')

-- 試做檔：全部落在試做資料夾，引用跟著改，正式名稱擋下。
local draft=M.load_draft('omfre/crates/dfx-runtime/examples/drafts/tsubame.lua')
local files,systems=M.draft_files(draft)
ok(#systems==1 and systems[1]=='NS_draft_tsubame','試做系統名')
local text
for name,content in pairs(files) do
  ok(name:find('/Omoba/VFX/Draft/',1,true) and not content:find('gen_draft_',1,true),'寫在試做資料夾：'..name)
  if name:match('%.dfs$') then text=content end
end
ok(text:find('/Game/Omoba/VFX/Draft/MI_draft_cut.MI_draft_cut',1,true),'自己的材質指到試做資料夾')
ok(text:find('/Game/Omoba/VFX/Gen/MI_gen_shape_streak.MI_gen_shape_streak',1,true),'共用材質不動')
draft.replaces={NS_gen_x='NS_draft_none'}
ok(not pcall(M.draft_files,draft),'頂替到不存在的試做系統')
draft.replaces={}
draft.effects={function(L) return L.system({name='NS_gen_bad',comment='',props={},dur=1,bounds='box(0,0,0,1,1,1)',emitters={}}) end}
ok(not pcall(M.draft_files,draft),'試做檔不能產生正式名稱的系統')

-- 分層表每個發射器一列，每列都分得出類別。
local layers=M.layers(text)
local kinds=M.load_draft('omfre/crates/dfx-runtime/examples/drafts/tsubame.lua').layers
local count=0
for _ in pairs(kinds) do count=count+1 end
ok(#layers==count,'層數 '..#layers..' 與分類 '..count)
for _,row in ipairs(layers) do ok(kinds[row.name] and row.comment~='' and row.life~='—','分層資料 '..row.name) end

-- cue 的秒數從錄影開始那一行算起，也跨得過午夜；錄影前播的不算。
local log=table.concat({
  '[2026.12.23-23.59.50:000][ 1]LogTemp: Display: OM_CUE ability=None cue=x_hit unit=1 art=effect',
  '[2026.12.23-23.59.59:500][ 2]LogOmSpotlight: Display: OM_SPOTLIGHT recording dir=x fps=30.0',
  '[2026.12.24-00.00.01:750][ 3]LogTemp: Display: OM_CUE ability=None cue=x_hit unit=1 art=effect'},'\n')
ok(math.abs(M.cue_seconds(log,'x_hit')-2.25)<1e-6,'cue 秒數')
ok(M.cue_seconds(log,'none')==nil,'沒播的 cue')
print(('omfre_fx_test: %d checks passed'):format(checks))
