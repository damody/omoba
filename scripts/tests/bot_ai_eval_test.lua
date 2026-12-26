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
assert(rows['　扣掉正在持續施放的時間（取樣數）']=='沒有量到','0 筆不能印成 0.0%')
-- 開跑前的身分核對：副本漏同步、忘了重編、少一個模組、內容身分不同都不開跑；申報過的差異可以。
do
  local identity=require('identity')
  local path,time=b.lib('path'),b.lib('time')
  local lfs=require('lfs')
  local base=(os.getenv('TEMP') or '.'):gsub('\\','/')..'/bot_ai_identity_'..math.tointeger(time.monotonic_ms()//1)
  local copy,main,bin=base..'/copy',base..'/main',base..'/bin'
  local function put(file,data,age) path.mkdir_p(path.parent(file));path.write(file,data,true,true);lfs.touch(file,os.time()-age) end
  local skills='docs/character_pipeline/packages/x'
  for _,side in ipairs({copy,main}) do
    put(side..'/scripts/hero_dlls.lua',"return {{hero='x',package='hero_x',dir='heroes/x'}}",900)
    put(side..'/omoba-core/src/scripting/handshake.rs','pub const SCRIPT_BEHAVIOR_VERSION: u32 = 9;',900)
    put(side..'/'..skills..'/v3.lua','new skill\n',900)
  end
  put(copy..'/target/out/generated.rs','made by the build',900)
  local listed=(copy..'/omoba-core/src/scripting/handshake.rs '..copy..'/'..skills..' '..copy..'/target/out/generated.rs'):gsub('/','\\')
  local function build(name,content)
    local ext=name=='bot_ai_eval' and '.exe' or '.dll'
    put(bin..'/'..name..ext,'MZ OM_CONTENT_CATALOG_DATA_HASH='..(content or 'abc1')..'\0',300)
    put(bin..'/'..name..'.d',bin..'/'..name..ext..': '..listed..'\n',300)
  end
  for _,name in ipairs({'bot_ai_eval','base_content','items','hero_x'}) do build(name) end
  local function check(changed) return pcall(identity.check,{root=copy,official=main,bin=bin,changed=changed or {},commit='c0'}) end
  local function refused(word,changed)
    local ok,why=check(changed); assert(not ok and tostring(why):find(word,1,true),word..' 要擋下：'..tostring(why))
  end
  local ok,who=check(); assert(ok,who)
  assert(who.content=='abc1' and who.behavior==9 and who.official=='c0' and who.sources==2 and #who.changed==0 and who.modules['hero_x.dll'])
  put(copy..'/'..skills..'/v3.lua','new skill\r\n',900); assert(check(),'只差換行不算不同')
  put(copy..'/'..skills..'/v3.lua','old skill\n',900); refused('沒有申報：'..skills..'/v3.lua')
  ok,who=check({skills..'/v3.lua'}); assert(ok and who.changed[1]==skills..'/v3.lua')
  put(copy..'/'..skills..'/v3.lua','new skill\n',900); refused('申報了',{skills..'/v3.lua'})
  put(main..'/'..skills..'/extra.lua','x',900); refused(skills..'/extra.lua'); os.remove(main..'/'..skills..'/extra.lua')
  put(copy..'/omoba-core/src/scripting/handshake.rs','pub const SCRIPT_BEHAVIOR_VERSION: u32 = 9;',10); refused('要重編')
  put(copy..'/omoba-core/src/scripting/handshake.rs','pub const SCRIPT_BEHAVIOR_VERSION: u32 = 9;',900)
  for _,side in ipairs({copy,main}) do put(side..'/'..skills..'/v3.lua','newer skill\n',10) end
  refused('v3.lua') -- 技能文件同步了，模組沒重編
  for _,side in ipairs({copy,main}) do put(side..'/'..skills..'/v3.lua','new skill\n',900) end
  build('hero_x','abc2'); refused('內容身分不同'); os.remove(bin..'/hero_x.dll'); refused('缺少模組'); build('hero_x')
  put(bin..'/hero_y.dll','x',300); refused('多出模組'); os.remove(bin..'/hero_y.dll')
  put(base..'/r.json','{"seed":1,"list":[]}',0); eval.stamp(base..'/r.json',json.encode({content='abc1'}))
  assert(path.read(base..'/r.json')=='{"identity":{"content":"abc1"},"seed":1,"list":[]}')
  local function clear(dir)
    for name in lfs.dir(dir) do
      if name~='.' and name~='..' then
        local one=dir..'/'..name
        if lfs.attributes(one,'mode')=='directory' then clear(one) else assert(os.remove(one)) end
      end
    end
    assert(lfs.rmdir(dir))
  end
  clear(base)
end
print('bot_ai eval: ok')
