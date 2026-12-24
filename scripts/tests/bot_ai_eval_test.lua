-- scripts/bot_ai：配方只多 bot_ai 一欄；評估工具的陣容由種子決定、指標加總正確。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/../?.lua;'..package.path
local b=require('_bootstrap')
local json=b.lib('json')
local root=(b.root:gsub('\\','/'))
local eval=dofile(root..'/scripts/bot_ai/eval.lua')
local function load(name) return assert(loadfile(root..'/scripts/'..name))() end
for _,name in ipairs({'single_player.lua','two_player.lua'}) do
  local new,old=load('bot_ai/'..name),load('lua_data/moba_'..name)
  assert(new.bot_ai.version=='v2' and old.bot_ai==nil)
  new.bot_ai=nil
  assert(json.encode(new)==json.encode(old),name..' 只能多 bot_ai')
end
assert(not pcall(dofile(root..'/scripts/bot_ai/recipe.lua').plan,'moba_single_player.lua',{typo=1}),'不認得的欄位要擋下')
local options={map='nobu',roster='mixed'}
local function seats(variant,seed)
  local out={} for _,p in ipairs(eval.plan(root,options,variant,seed).players) do out[#out+1]=p.hero end
  return table.concat(out,',')
end
assert(seats('v1',3)==seats('v2',3),'新舊用同一組英雄')
assert(seats('v1',3)~=seats('v1',4) and not seats('v1',3):find('_old',1,true))
local hero={role='mid',deaths=1,kills=0,tower_deaths=1,outnumbered_deaths=0,idle_deaths=0,last_hits=5,neutrals=0,apm=60,recalls=2,
  recalls_threatened=1,tower_hits=3,hero_damage=100,retarget_ticks={6,60},react_ticks={}}
local report={input_ticks=100,shared_ticks=20,shared_max=3,game_seconds=600,finished=true,hz=120,fight={samples=1,attackers=4,focused=3},
  bots_us={mean_per_tick=50,p99=100,max=200},step_ms_mean=1,vanish_steps={10,30},heroes={hero}}
local rows={} for _,row in ipairs(eval.rows(eval.summary({report}))) do rows[row[1]]=row[2] end
assert(rows['有指令的 tick 中，兩台以上同時下的比例']=='20.0%')
assert(rows['其中不到 100 毫秒的比例']=='50.0%')
assert(rows['每 10 分鐘補刀：mid']=='5.0' and rows['每 10 分鐘塔下死亡']=='1.00')
assert(rows['被打著回城的比例']=='50.0%' and rows['團戰中打同一目標的比例（取樣數）']=='75.0%（1）')
print('bot_ai eval: ok')
