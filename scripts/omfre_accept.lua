-- omfre 一局實機的驗收總檢。只讀執行目錄，不啟動任何程序的對局。
--   技能判定用 check_hero_live_acceptance；商店、升級、小地圖、回城這些原本由單項煙霧測試檢查的操作，改看 autopilot 的紀錄。
-- 結束碼：0 通過、1 有失敗、2 沒有失敗但英雄等級不夠，部分技能無法判定。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local M={}

-- 名稱、autopilot 意圖的樣式、一般對局是否必須做到。後端接受才算數。
M.ACTIONS={
  {'移動','^move_',true},{'攻擊','^attack_',true},{'施法','^cast_',true},{'升級技能','^upgrade_',true},
  {'商店購買','^shop_buy$',true},{'商店出售','^shop_sell$',true},{'商店復原','^shop_undo$',true},
  {'快速購買','^shop_quick_buy$',true},{'小地圖移動','^minimap_move$',true},
  {'回城','^recall$',false},
}
-- 不送後端、只在本機生效的操作。
-- 聊天預設不送（會進到給人看的影片）；要驗就給前端 -om-autopilot-chat。
M.LOCAL={{'計分板','^scoreboard$',true},{'聊天','^chat_send$',false}}

local function sum(intents,pattern,field)
  local n=0
  for intent,row in pairs(intents) do if intent:match(pattern) then n=n+(row[field] or 0) end end
  return n
end

-- 前端被中途收掉（例如到了時間上限）就不會寫 coverage；改從逐筆紀錄數同樣的欄位。
function M.coverage_from_trace(trace)
  local intents={}
  for line in trace:gmatch('[^\r\n]+') do
    local event,intent=line:match('"event":"([%w_]+)"'),line:match('"autopilot_intent":"([%w_]+)"')
    local field=event=='submit' and 'attempts' or event=='not_submitted' and 'attempts' or event=='local_action' and 'local_dispatched'
      or event=='authority' and (line:find('"ack_result":"accepted"',1,true) and 'ack_accepted' or 'ack_rejected')
    if intent and field then
      local row=intents[intent] or {}
      intents[intent]=row
      row[field]=(row[field] or 0)+1
    end
  end
  return {intents=intents}
end

-- 每位真人玩家的操作與結束狀態。trace 是 autopilot 紀錄全文，coverage 是解碼後的統計，log 是前端 log。
function M.player(coverage,trace,log,has_result_shot)
  local rows={}
  local function row(name,status,detail) rows[#rows+1]={name=name,status=status,detail=detail} end
  local intents=(coverage or M.coverage_from_trace(trace)).intents
  for _,action in ipairs(M.ACTIONS) do
    local tried,accepted,rejected=sum(intents,action[2],'attempts'),sum(intents,action[2],'ack_accepted'),sum(intents,action[2],'ack_rejected')
    row(action[1],accepted>0 and 'PASS' or (tried>0 or action[3]) and 'FAIL' or 'NOT_TRIED',
      ('嘗試 %d、接受 %d、拒絕 %d'):format(tried,accepted,rejected))
  end
  for _,action in ipairs(M.LOCAL) do
    local done=sum(intents,action[2],'local_dispatched')
    row(action[1],done>0 and 'PASS' or action[3] and 'FAIL' or 'NOT_TRIED',('執行 %d'):format(done))
  end
  local winner=trace:match('"event":"match_finished"[^\n]-"winner_team":(%d+)')
  row('打到結束',winner and 'PASS' or 'FAIL',winner and '勝方 '..winner or '沒有 match_finished')
  row('結算畫面',has_result_shot and 'PASS' or 'FAIL',has_result_shot and '有截圖' or '沒有 result 截圖')
  local loaded=log:find('OM_LOADING_SCREEN dismissed',1,true)
  row('載入完成',loaded and 'PASS' or 'FAIL',loaded and '' or '沒有 OM_LOADING_SCREEN dismissed')
  return rows
end

-- 登記表核對。沒有 om-marks 時是失敗，不能當成通過。
function M.audit(tool,log)
  if not path.is_file(tool) then return 'FAIL','找不到 '..tool..'；用 cargo build --release --manifest-path client/Cargo.toml --target-dir omfre/target -p om-client --features replay --bin om-marks 建置，或以 --om-marks 指定' end
  local result=b.lib('process').run(tool,{'audit',log},{cwd=b.root,check=false})
  local lines={}
  for line in (result.stdout or ''):gmatch('[^\r\n]+') do lines[#lines+1]=line end
  return result.exit_code==0 and 'PASS' or 'FAIL',table.concat(lines,'；',1,math.min(#lines,4))
end

function M.check(root,options)
  local failed,inconclusive=false,false
  local out=options.print or print
  local function show(player,row)
    if row.status=='FAIL' then failed=true end
    out(('%-10s p%-2s %s  %s'):format(row.status,tostring(player),row.name,row.detail or ''))
  end
  local plan=json.read(path.join(root,'server','match-plan.json'))
  local humans=0
  for _,p in ipairs(plan.players) do
    if p.bot==false then
      humans=humans+1
      local id,dir=p.player_id,path.join(root,'p'..p.player_id)
      local function read(name) local file=path.join(dir,name);return path.is_file(file) and path.read(file,true) or '' end
      local trace,log=read('autopilot-p'..id..'.jsonl'),read('ue-p'..id..'.log')
      local coverage=read('autopilot-p'..id..'.coverage.json')
      local shot=trace:match('"reason":"result","file":"([^"]+)"')
      shot=shot and path.is_file(path.join(dir,shot:match('[^/\\]+$')))
      for _,row in ipairs(M.player(coverage~='' and json.decode(coverage) or nil,trace,log,shot)) do show(id,row) end
      local status,detail=M.audit(options.om_marks,path.join(dir,'ue-p'..id..'.log'))
      show(id,{name='標記格式',status=status,detail=detail})
    end
  end
  assert(humans>0,'這一局沒有真人（autopilot）玩家')
  local ok,rows,short=require('check_hero_live_acceptance').check(root,{})
  for _,r in ipairs(rows) do show(r.player,{name=r.ability,status=r.status,detail=r.detail}) end
  inconclusive=short
  return ok and not failed,inconclusive
end

if arg and arg[0] and arg[0]:match('omfre_accept%.lua$') then
  local options=b.lib('args').parse(arg)
  if arg[1]=='--help' or not options.run then
    print('用法：tools/lua/lua.exe scripts/omfre_accept.lua --run omfre_run_split 的輸出目錄 [--om-marks 檔案]')
    os.exit(options.run and 0 or arg[1]=='--help' and 0 or 1)
  end
  local ok,short=M.check(path.absolute(options.run,b.root),{
    om_marks=path.absolute(options['om-marks'] or os.getenv('OMFRE_MARKS_EXE') or 'omfre/target/release/om-marks.exe',b.root)})
  print('omfre 驗收：'..(not ok and '失敗' or short and '無法判定（對局太短）' or '通過'))
  os.exit(not ok and 1 or short and 2 or 0)
end
return M
