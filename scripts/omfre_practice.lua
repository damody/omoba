-- 單人練習只用本機伺服器。英雄選單、場次登記、結束清理都由 omfre_run 負責。
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local M={}

function M.recipe(mode)
  assert(mode=='fixed' or mode=='moving' or mode=='counter','練習目標請選 fixed、moving 或 counter')
  local value=dofile(path.join(b.root,'scripts/lua_data/moba_single_player.lua'))
  -- 與 net_match 的淺井連招同一套裝備。赤雷卷先合成，再補一件雷之卷。
  local items={'lightning_scroll','intelligence_ingot','intelligence_ingot','the_red_lightning_chapter',
    'staff','staff','spell_book','rockfall_book','lightning_scroll','blowgun','the_great_sword_of_anger'}
  local show={
    start_level=18,minion_waves=false,hold_players={2,3,4,5,6,7,8,9,10},
    hold_hp_permille=mode=='counter' and 1000 or 50000,
    placements={['1']={-200,-150},['6']={-80,-60}},
    start_items={['1']=items},
  }
  if mode=='moving' then show.patrols={{player=6,a={-80,-60},b={320,240}}} end
  if mode=='counter' then show.strike_players={6} end
  value.showcase=show
  for _,p in ipairs(value.players) do
    if p.player_id==1 then p.hero='asai_nagamasa'
    elseif p.hero=='asai_nagamasa' then p.hero='murakami_yoshikiyo' end
  end
  return value
end

function M.prepare(mode,options,output)
  assert(options.server_bind=='127.0.0.1' and not options.connect and not options.server_only
    and not options.selection_bind and not options.recipe and not options.config
    and not options.managed_rounds and not options.managed_session_bootstrap
    and options.story=='FOG_2TEAM_DEMO','練習場限本機單人，不接受連線、配方或自訂伺服器設定')
  local recipe=M.recipe(mode)
  options.recipe=output..'-practice.json'
  assert(not path.exists(options.recipe),'練習配方已存在，請另選輸出目錄')
  path.mkdir_p(path.parent(output))
  path.write(options.recipe,json.encode(recipe))
end

function M.enable(plan,extra)
  -- 先檢查鎖定後的實際席位和位址，再只給這一局的後端開測試指令。
  assert(plan.mode=='host' and plan.server and plan.server_address:match('^127%.0%.0%.1:%d+$')
    and plan.human_count==1 and #plan.clients==1 and plan.clients[1].player_id==1,
    '練習場需要本機單人第一席')
  plan.server.env.OMOBA_BATTLE_LOG='1'
  plan.clients[1].unreal.env.OMOBA_PRACTICE_ROUND=plan.output
  extra[#extra+1]='-om-battle-log'
  print('練習場：目標為 6 號。左下輸入 help 看指令，tp 6 到目標旁，reset 清暫時狀態。Alt＋退格鍵重新開局。')
end

-- 只在前一局正常退出、程序都已收回後呼叫。重用同一版執行檔、DLL 和選角，重建整個世界。
function M.restart(plan,root,round)
  if not path.is_file(path.join(plan.output,'practice.restart')) then return false end
  local output=path.join(root,'round-'..round)
  assert(not path.exists(output),'練習場重開目錄已存在：'..output)
  path.mkdir_p(output)
  plan.output=output
  local spec=plan.clients[1].unreal
  spec.env.OMOBA_PRACTICE_ROUND=output
  for i=#spec.args,1,-1 do
    if spec.args[i]:match('^%-om%-loading%-shown=') then table.remove(spec.args,i)
    elseif spec.args[i]:match('^%-om%-log=') then spec.args[i]='-om-log='..path.join(output,'ue-p1.log') end
  end
  path.write(path.join(output,'launch-plan.json'),json.encode(plan))
  return true
end

return M
