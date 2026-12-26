-- Hero spotlight videos: each hero casts every ability at an enemy (and ally/self spells on its
-- team) with a caption (key, name, one line from the hero package), recorded from the real
-- authority + renderer. The stage is scripts/lua_data/moba_hero_spotlight.lua; the casts are
-- the renderer autopilot's `spotlight` profile pressing the player's own chords; the window is
-- recorded by the renderer (FOmSpotlightRecorder) and encoded here with ffmpeg to H.264 mp4.
--
--   tools/lua/lua.exe scripts/record_hero_spotlight.lua --hero saika_magoichi
--   tools/lua/lua.exe scripts/record_hero_spotlight.lua --all
--
-- Output: target/spotlight/<hero>/<hero>_spotlight.mp4, keyframes/*.png, spotlight.json (report).
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,platform=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('platform')
local lfs=require('lfs')
local M={}

M.HEROES={'tokugawa_ieyasu','yamagata_masakage','okuma_tomohide','sasaki_kojiro','otani_yoshitsugu','maeda_toshiie','nohime','kojima_sadaoki','shimazu_yoshihiro','maeda_keiji'}
-- After the abilities: basic attacks on the stand-in, then the hero's real death. DEATH_AT is where the
-- base stage's held enemies stand (scripts/lua_data/moba_hero_spotlight.lua).
M.DEATH_AT={-100,400}
-- The tree stage's held enemies stand at the same offsets from its demonstrator (moba_hero_spotlight_trees.lua).
M.TREE_DEATH_AT={-700,-600}
-- An ability only castable during another is shown right after it, or that one has run out by its turn.
-- c22 嚴流 pulls a foe still stunned by 飛燕 (c22e_stun, 1-1.5 s): shown right after it (vfx inventory batch 133).
M.SHOWN_AFTER={a12_mystic_arrow='a12_mystic_possession',c22_ganryu='c22_flying_swallow'}
-- Shown first, so it has run out by the death: b14 臨時夜晚 (up to 75 s) makes 片倉 invisible at night,
-- and the held enemies never struck him (katakura_kagetsuna 20261106-123207: death_not_shown).
-- b16 summon_hound first: flying_raid and beast_union need the hound on the stage (vfx inventory batch 97).
M.SHOWN_FIRST={b14_temporary_night=true,b16_summon_hound=true}
M.BODY_SHOWS={
  {kind='attack',name='普通攻擊',line='對敵方連續普攻',team='enemy'},
  {kind='death',name='死亡',line='被敵方擊倒',team='self',at=M.DEATH_AT},
}
M.SLOT_OF_ACTION={Q=0,W=1,E=2,R=3,extra1=4,extra2=5}
M.RECIPE='scripts/lua_data/moba_hero_spotlight.lua'
-- A hero whose abilities cross a long way: the stand-ins line up along the open top lane.
M.LANE_RECIPE='scripts/lua_data/moba_hero_spotlight_lane.lua'
M.LINE_RECIPE='scripts/lua_data/moba_hero_spotlight_line.lua'
M.LINE_HEROES={otani_yoshitsugu=true}
M.LANE_DEATH_AT={-950,400}
M.LANE_HEROES={maeda_toshiie=true}
-- A hero with a tree-target ability is shown on the nobu map, which has trees (D21: every ability
-- is demonstrated).
M.TREE_RECIPE='scripts/lua_data/moba_hero_spotlight_trees.lua'
-- A hero with an ability whose own cast condition needs a stage prop (E630: C19 奇襲 an allied
-- non-hero unit at its point, B23 亡靈之契 a body near the caster; item_spotlight.AIM `props`) is
-- shown on the prop stage: the base stage plus an allied creep and a body.
M.PROPS_RECIPE='scripts/lua_data/moba_hero_spotlight_props.lua'
-- A hero whose ability only acts on non-hero enemies: b24 地靈石碑 shoots creeps, neutrals, summons and bosses within
-- 500, never a hero (akiyama_nobutomo 20261110: on the base stage it never fired). The prop stage's enemy creep stands
-- about 420 from the stele the cast raises at the stand-in.
-- b05 連鎖雷 jumps to a second unit within its radius: the stand-in alone never shows the arc (b05w_arc).
-- b06 連牙炎突 bounces to another visible enemy within 500 (VFX acceptance batch94: the bounce was never shown);
-- the prop stage's enemy creep stands about 420 from the stand-in, every other enemy 600 or more.
M.PROPS_HEROES={akiyama_nobutomo=true,mori_motonari=true,sanada_yukimura=true}
-- A hero struck or slowing a walker in its passive: the base stage plus a patrol out of every other segment's view,
-- and whole again whenever no striker reaches it (refill_players).
M.PATROL_RECIPE='scripts/lua_data/moba_hero_spotlight_patrol.lua'
M.PATROL_HEROES={maeda_keiji=true,okuma_tomohide=true,tokugawa_ieyasu=true}
-- A hero whose summons must be seen keeping on a moving target: the base stage with the enemy stand-in walking while
-- the hero's summons live (while_summons_of; 玉子 百箭齊發, VFX acceptance 2026-11-16). Other segments hold it still.
M.FOLLOW_RECIPE='scripts/lua_data/moba_hero_spotlight_follow.lua'
M.FOLLOW_HEROES={tamako=true}
-- An enemy unit-target cast that only works on a non-hero unit (its hook leaves a hero with the effect
-- alone): aimed at the prop stage's enemy creep (team enemy_anchor, the renderer's EnemyAnchor).
M.ENEMY_ANCHOR={c06_old_murder_and_loot=true}
-- A unit prop is clicked as a unit target: a hero closer than this to it took the click (c06_old's
-- creep 114 from seat 7). Measured from every seat's place on the stage.
M.PROP_HERO_CLEARANCE=400
-- The unit props of a stage closer than PROP_HERO_CLEARANCE to a seat's place, as messages.
function M.prop_clearance_errors(stage)
  local errors={}
  local showcase=stage.showcase or {}
  for index,prop in ipairs(showcase.props or {}) do
    if prop.kind=='unit' then
      for seat,at in pairs(showcase.placements or {}) do
        local distance=math.sqrt((prop.at[1]-at[1])^2+(prop.at[2]-at[2])^2)
        if distance<M.PROP_HERO_CLEARANCE then
          errors[#errors+1]=('unit prop %d at %d,%d is %.0f from seat %s (needs %d)'):format(index,prop.at[1],prop.at[2],distance,seat,M.PROP_HERO_CLEARANCE)
        end
      end
    end
  end
  table.sort(errors)
  return errors
end
-- A hero whose passive answers to a spell: the base stage plus seat 6's scheduled casts in one circle.
M.CASTS_RECIPE='scripts/lua_data/moba_hero_spotlight_casts.lua'
M.CASTS_HEROES={yamagata_masakage=true}
-- A hero whose ability is learned only above the stage's start level (A04D_old, B19D_old: auto
-- learned at hero level 18, NOT_LEARNABLE in the source): the base stage started at LATE_LEVEL.
M.LATE_RECIPE='scripts/lua_data/moba_hero_spotlight_late.lua'
M.START_LEVEL=16
M.LATE_LEVEL=18
function M.recipe_for(package)
  local tree,props=false,package.props==true or M.PROPS_HEROES[package.hero or '']==true
  for _,slot in ipairs(package.slots) do
    if slot.team=='tree' then tree=true end
    if slot.team=='ally_anchor' or slot.team=='enemy_anchor' then props=true end
  end
  assert(not (tree and props),(package.hero or 'hero')..' needs both the tree stage and the prop stage (no stage has both yet)')
  if tree then return M.TREE_RECIPE end
  if props then
    local errors=M.prop_clearance_errors(assert(loadfile(M.PROPS_RECIPE))())
    assert(#errors==0,M.PROPS_RECIPE..': '..table.concat(errors,'; '))
    return M.PROPS_RECIPE
  end
  if package.late then
    local hero=package.hero or ''
    assert(not (M.PATROL_HEROES[hero] or M.FOLLOW_HEROES[hero] or M.LINE_HEROES[hero] or M.CASTS_HEROES[hero] or M.LANE_HEROES[hero]),
      hero..' needs the late stage and another one (no stage has both yet)')
    return M.LATE_RECIPE
  end
  if M.PATROL_HEROES[package.hero or ''] then return M.PATROL_RECIPE end
  if M.FOLLOW_HEROES[package.hero or ''] then return M.FOLLOW_RECIPE end
  if M.LINE_HEROES[package.hero or ''] then return M.LINE_RECIPE end
  if M.CASTS_HEROES[package.hero or ''] then return M.CASTS_RECIPE end
  return M.LANE_HEROES[package.hero or ''] and M.LANE_RECIPE or M.RECIPE
end
-- Recording conditions (vfx inventory batch 18): what a cue that fires only in a situation needs on the stage, as
-- data on top of the stage the hero would use anyway, reused by every hero and by any new effect:
--   low_hp   = {[seat]=permille}  seats kept at or below that share of life (an execute's threshold, a kill)
--   props    = {{kind='unit',team_of=6,at={x,y},hp=300,building=true}, ...}  extra props (a low-life or building target)
--   enemies  = {{seat=7,at={x,y}}, ...}  more held enemies placed near the stand-in (a chain's second target)
--   attack   = seconds            a longer basic attack segment (a passive's chance, a damage-taken trigger)
--   foe      = hero           who the enemy stand-in is (seat 6)
--   assault  = {[seat]=player}    a held seat that keeps attacking that player's hero wherever it is (damage taken)
--   summons  = true               the assault seats strike that hero's living summons first (a summon's death)
--   mana     = true               mana on for the match (the stage plays without it: b03 金剛 needs 15% mana)
--   withhold = {ability, ...}     abilities learned only when their own segment comes (the stage's withheld_abilities)
-- The server owns the stage fields (ShowcaseConfig: low_hp_players, prop hp / building); a passive's chance is
-- not forced (the roll shares its random stream with instance ids), it gets a longer segment instead.
-- Tried and dropped (20261110): a strike seat at the hero's side struck only now and then and stalled the run
-- (takenaka_shigeharu: no video), so damage-taken triggers stay preview-only; a low-life stand-in for c02t 斬殺 was
-- killed by the hero's own earlier illusions before the ultimate.
M.FIRST={c02_culling_slash=true}
-- Cast once before the video starts, so its first play is not the one recorded (2026-11-16 巡檢; acceptance-asai-r15:
-- the first 一刀．牙 loaded its blade wave texture and system synchronously, 0.16 s with no frame, at the very moment
-- the fang leaves the blade). The warm cast is a slot of its own, first, marked warm; the video and its keyframes
-- start at the first slot after the warm ones (M.encode). Its cooldown (7 s at level 1) is over within the next slot's
-- patience. A look only: nothing in the game warms anything.
-- 伊達 Q／W (acceptance-date-r16 4: 0.11-0.12 s on their first cast) warm the same way, in their slot order.
-- 淺井 W (acceptance-asai-r17 中 1: 0.106 s on its first cast, the blink eaten) warms too. Not R or X: their cooldowns
-- (70 s, 150 s) outlast the recording, so a warm cast left no R or X in the video (asai r18, 2026-11-16).
-- Cast again during another's status (2026-11-17 巡檢：變身大招期間 Q、W 換片): 伊達 R 種子島's gun set has its own Q／W clips.
M.AGAIN_DURING={b04_tanegashima={'b04_flame_trail_dash','b04_fire_blast'}}
M.WARM_FIRST={b08_fang_slash=true,b08_flash_cut=true,b04_flame_trail_dash=true,b04_fire_blast=true}
M.CONDITIONS={
  -- b04t 種子島 (28 s at level 1): the attack segment outlasts it, so the matchlock goes back to the katana mid-attack
  -- and the katana's own attacks follow (使用者 2026-11-17「普攻動作跟大招時的普攻動作要不同，武器也要不同」: both
  -- directions of the swap recorded; the renderer takes one attack segment only).
  -- foe: the enemy stand-in is him too, and nobody could tell who is who (coordinator, 2026-12-26).
  date_masamune={attack=34,foe='honda_tadakatsu'},
  -- b32r 神陣 answers to damage taken: seat 9 strikes him (VFX review 2026-11-15: E never fired in its segment). The
  -- stand-in is no longer kept at 0.4 % life (it died to every Q/W/X, so no stun or brand lasted; the kill message hid each
  -- segment): the X passive's kill rally is not recorded.
  uesugi_kenshin={assault={[9]=1}},
  -- c02t 斬殺: under force_kill_hp, shown first (FIRST); 鏡花水月 (illusions on each hit of the hero's idle attacks)
  -- withheld until its own segment, or its illusions kill the low-life stand-in before the ultimate.
  akechi_hidemitsu={low_hp={[6]=25},withhold={'c02_kyoka_suigetsu'}},
  -- Seat 9 (a strike seat, far from the hero's place) attacks the hero the whole recording: damage-taken triggers.
  -- a04r 冰晶新星: 冰霜庇護's shield broken by hits (on_broken). The shield goes on the ally stand-in (seat 2, the
  -- ally cast target), so the assault strikes seat 2 (625 absorb at 161 a hit: about four hits).
  takenaka_shigeharu={assault={[9]=2}},
  saito_tomonobu={assault={[9]=1},mana=true},   -- b03e 金剛: a chance after damage, with 15% mana
  chosokabe_motochika={assault={[9]=1}},        -- c20w 炎之庇護: each hit taken while it holds
  ise_hime={assault={[9]=1},summons=true},      -- b23d 亡靈之契: ghosts struck down (assault_summons) and moved
  kikuhime={attack=12},                         -- b11r 截殺術: 21% on a hit, sure on the 7th after six misses
  kamiizumi_nobutsuna={assault={[9]=1}},        -- b35r 無刀取: rolls when hit (a pity after a streak)              -- b32d 軍神: a hero kill while it holds (on_kill, victim is a hero)

}
-- Named stages besides the default (--stage NAME): a hero's conditions for one recording that shows a branch the
-- default stage never reaches. They replace the hero's CONDITIONS for that recording only; CONDITIONS stay the default.
--   execute_fail  c02t 斬殺 against a stand-in above force_kill_hp, so the execution fails and 浩瀚之力
--                 (c02t_vastness: 50 % on each hit, c02t_echo_slam_gesture) lasts through a longer attack segment
--                 (batch116, 巡檢 2026-11-20: the default stage keeps the stand-in low, so the execution always lands).
M.STAGES={
  execute_fail={akechi_hidemitsu={withhold={'c02_kyoka_suigetsu'},attack=20}},
}
-- The conditions of one hero's recording: the named stage's (M.active_stage, from --stage), else CONDITIONS.
function M.conditions(hero)
  local stage=M.active_stage
  if stage then
    local named=assert(M.STAGES[stage],'unknown --stage '..tostring(stage))
    return assert(named[hero or ''],'--stage '..stage..' has no conditions for '..tostring(hero))
  end
  return M.CONDITIONS[hero or '']
end
local function lua_literal(value)
  if type(value)=='table' then
    local parts={}
    local n=#value
    for index=1,n do parts[#parts+1]=lua_literal(value[index]) end
    local keys={}
    for key in pairs(value) do if not (math.type(key)=='integer' and key>=1 and key<=n) then keys[#keys+1]=key end end
    table.sort(keys,function(a,c) return tostring(a)<tostring(c) end)
    for _,key in ipairs(keys) do parts[#parts+1]='['..lua_literal(key)..']='..lua_literal(value[key]) end
    return '{'..table.concat(parts,',')..'}'
  elseif type(value)=='string' then return ('%q'):format(value)
  else return tostring(value) end
end
M.lua_literal=lua_literal
-- --start-item ITEM (repeatable) and --mana: what the demonstrated hero carries from the start (a clip only a critical
-- hit plays needs the item that crits), and mana costs on (what restores or burns mana). Neither given: the stage as it is.
M.start_items={}
M.mana=false
-- The stage a recording launches: recipe_for's, or a generated one with the hero's CONDITIONS and those options applied.
function M.stage_for(package,root)
  local base=M.recipe_for(package)
  local conditions=M.conditions(package.hero)
  if not conditions and #M.start_items==0 and not M.mana then return base end
  conditions=conditions or {}
  local path=require('_bootstrap').lib('path')
  root=root or require('_bootstrap').root
  local dir=path.mkdir_p(path.join(root,'target','spotlight-stages'))
  local out=path.join(dir,package.hero..(M.active_stage and ('-'..M.active_stage) or '')..(#M.start_items>0 and '-items' or '')..(M.mana and '-mana' or '')..'.lua')
  local text=table.concat({
    '-- Generated by record_hero_spotlight.stage_for ('..(M.active_stage and ('stage '..M.active_stage) or 'CONDITIONS')..') on top of '..base..'; do not edit.',
    'local stage=assert(loadfile('..lua_literal(path.join(root,base))..'))()',
    'local c='..lua_literal(conditions),
    'local s=stage.showcase',
    'if c.low_hp then s.low_hp_players=s.low_hp_players or {}; for seat,permille in pairs(c.low_hp) do s.low_hp_players[tostring(seat)]=permille end end',
    'for _,prop in ipairs(c.props or {}) do s.props=s.props or {}; s.props[#s.props+1]=prop end',
    'for _,enemy in ipairs(c.enemies or {}) do s.placements[tostring(enemy.seat)]=enemy.at end',
    -- The hero it attacks is refilled out of the death show's reach (an assault seat does not count as one), so it lives.
    'if c.assault then s.assault_players=s.assault_players or {}; s.refill_players=s.refill_players or {}; for seat,player in pairs(c.assault) do s.assault_players[tostring(seat)]=player; s.refill_players[#s.refill_players+1]=player; if c.summons then s.assault_summons=s.assault_summons or {}; s.assault_summons[#s.assault_summons+1]=seat end end end',
    'if c.mana then stage.mana_enabled=true end',
    'if c.foe then for _,seat in ipairs(stage.players) do if seat.player_id==6 then seat.hero=c.foe end end end',
    'for _,id in ipairs(c.withhold or {}) do s.withheld_abilities=s.withheld_abilities or {}; s.withheld_abilities[#s.withheld_abilities+1]=id end',
    #M.start_items>0 and "s.start_items=s.start_items or {}; s.start_items['1']="..lua_literal(M.start_items) or '',
    M.mana and 'stage.mana_enabled=true' or '',
    'return stage',''},'\n')
  path.write(out,text,true)
  return out
end
M.DEFAULT_FFMPEG='target/tools/ffmpeg/ffmpeg.exe'
-- ffmpeg on PATH first (a user install, e.g. winget's Gyan.FFmpeg), else the repo-local copy under target/tools.
-- is_file and the PATH text are parameters so the test can drive it without touching the machine.
function M.find_on_path(name,path_text,is_file)
  for dir in (path_text or ''):gmatch('[^;]+') do
    local candidate=dir:gsub('[/\\]+$','')..'/'..name
    if is_file(candidate) then return candidate end
  end
end
function M.default_ffmpeg()
  local path=require('_bootstrap').lib('path')
  return M.find_on_path('ffmpeg.exe',os.getenv('PATH'),path.is_file) or M.DEFAULT_FFMPEG
end
-- A spotlight run owns its authority port: never the shared split default (57061), so a
-- recording can neither collide with nor join another session's live match.
M.DEFAULT_PORT=57461
M.FFMPEG_SOURCE='BtbN FFmpeg-Builds (github.com/BtbN/FFmpeg-Builds/releases, ffmpeg-master-latest-win64-gpl.zip) or gyan.dev'

function M.options(args)
  local options={heroes={},output='target/spotlight',ffmpeg=M.default_ffmpeg(),ue_root=require('_bootstrap').lib('platform').ue_root(),fps=30,max_seconds=300,port=M.DEFAULT_PORT}
  local i=1
  while i<=#args do
    local key=args[i]
    if key=='--all' then options.all=true
    elseif key=='--no-build' then options.no_build=true
    elseif key=='--encode-only' then options.encode_only=true
    elseif key=='--observer-only' then options.observer_only=true
    elseif key=='--hero' then
      i=i+1
      local hero=assert(args[i],'--hero requires a hero id')
      assert(hero:match('^[%w_]+$'),'--hero requires a hero id')
      options.heroes[#options.heroes+1]=hero
    elseif key=='--output' or key=='--ffmpeg' or key=='--ue-root' or key=='--run' or key=='--packaged-game' then
      i=i+1;options[key:sub(3):gsub('%-','_')]=assert(args[i],key..' requires a value')
    elseif key=='--port' then
      i=i+1;options.port=assert(math.tointeger(tonumber(args[i] or '')),'--port must be an integer');options.port_given=true
      assert(options.port>=1024 and options.port<=65525 and options.port~=57061,'--port must be 1024..65525 and not the shared 57061')
    elseif key=='--stage' then
      i=i+1;options.stage=assert(args[i],'--stage requires a stage name')
      assert(M.STAGES[options.stage],'unknown --stage '..options.stage)
      M.active_stage=options.stage
    elseif key=='--start-item' then
      i=i+1
      local item=assert(args[i],'--start-item requires an item id')
      assert(item:match('^[%w_]+$'),'--start-item requires an item id')
      options.start_items=options.start_items or {}
      options.start_items[#options.start_items+1]=item
      assert(#options.start_items<=6,'a hero carries at most 6 items')
      M.start_items=options.start_items
    elseif key=='--mana' then options.mana=true;M.mana=true
    elseif key=='--max-seconds' then
      i=i+1;options.max_seconds=assert(math.tointeger(tonumber(args[i] or '')),'--max-seconds must be an integer')
      assert(options.max_seconds>=60 and options.max_seconds<=600,'--max-seconds must be 60..600 (a live run stays under 10 minutes)')
    else error('unknown argument: '..key) end
    i=i+1
  end
  if options.all then
    assert(#options.heroes==0,'--all and --hero are exclusive')
    for _,hero in ipairs(M.HEROES) do options.heroes[#options.heroes+1]=hero end
  end
  assert(#options.heroes>0,'choose --hero HERO (repeatable) or --all')
  assert(not options.encode_only or (#options.heroes==1 and options.run),'--encode-only re-encodes one --hero from an existing --run directory')
  return options
end

local function chars_of(text)
  local chars={}
  for _,code in utf8.codes(text) do chars[#chars+1]=utf8.char(code) end
  return chars
end

-- One caption line from a package description: the type prefix (被動／切換／引導) and
-- parenthetical details dropped, per-rank lists shown as a range (200/300/400 -> 200～400),
-- then whole clauses of the first sentence until the line says enough (MIN characters),
-- capped at MAX characters (UTF-8 code points) with an ellipsis.
function M.first_line(text,max,min)
  max,min=max or 44,min or 14
  text=tostring(text or ''):gsub('%s+',' '):gsub('^ ',''):gsub(' $','')
  for _,prefix in ipairs({'被動光環：','被動：','切換：','引導：'}) do
    if text:sub(1,#prefix)==prefix then text=text:sub(#prefix+1) break end
  end
  -- Per-rank lists are ASCII digits, so byte patterns are safe here.
  text=text:gsub('([%+%-]?%d+%.?%d*)(%%?)/[%d%./]*/([%d%.]+)(%%?)',function(first,unit,last,unit2)
    return first..unit..'～'..last..unit2
  end)
  text=text:gsub('([%+%-]?%d+%.?%d*)(%%?)/([%d%.]+)(%%?)',function(first,unit,last,unit2)
    return first..unit..'～'..last..unit2
  end)
  -- Multi-byte punctuation is handled per code point, never with byte classes.
  local clauses,current,depth={},{},0
  for _,char in ipairs(chars_of(text)) do
    if char=='（' or char=='(' then depth=depth+1
    elseif char=='）' or char==')' then depth=math.max(depth-1,0)
    elseif depth==0 then
      if char=='。' then break end
      if char=='，' or char=='；' or char=='：' then
        clauses[#clauses+1]=table.concat(current);current={}
      else current[#current+1]=char end
    end
  end
  clauses[#clauses+1]=table.concat(current)
  local line=''
  for _,clause in ipairs(clauses) do
    clause=clause:gsub('^ +',''):gsub(' +$','')
    if clause~='' then
      line=line..(line=='' and '' or '，')..clause
      if utf8.len(line)>=min then break end
    end
  end
  local chars=chars_of(line)
  if #chars<=max then return line end
  return table.concat(chars,'',1,max-1)..'…'
end

-- A package that is only a v3 document (heroes promoted from scripts/v3_test_heroes.lua) has no
-- abilities.lua or character.lua: its slots come from the content catalog (the hero row's ability
-- order, each ability's name, description and type; its team from the v3 bot kind, as the item
-- spotlight aims items). An active the bot declares it cannot aim (bot kind "none", e.g. a tree
-- target) is left out and listed in `unshown`; the other slots keep their numbers.
function M.load_v3_package(root,hero)
  local ctx=require('content_builder').new(path.join(root,'scripts','lua_data'))
  local row
  for _,entry in ipairs(ctx.include('templates/heroes.lua')) do if entry.id==hero then row=entry end end
  assert(row,'hero '..hero..' is not in the content catalog')
  local by_id={}
  for _,ability in ipairs(ctx.include('templates/abilities.lua')) do by_id[ability.id]=ability end
  ITEM_SPOTLIGHT_AS_MODULE=true
  local aim=require('item_spotlight').AIM
  local slots,unshown,props,late={},{},false,false
  for index,id in ipairs(assert(row.abilities,'hero without abilities')) do
    local ability=by_id[id]
    -- Rank 1 above the stage's start level (auto learned at 18): the late stage (recipe_for).
    local first=ability and ability.levels and ability.levels[1]
    local needs=first and first.required_hero_level or 1
    if needs>M.START_LEVEL then
      assert(needs<=M.LATE_LEVEL,id..' is learned only at hero level '..needs..', above the late stage')
      late=true
    end
    local bot=ability and ability.v3 and ability.v3.bot
    if bot and bot.kind=='none' and ability.ability_type~='passive' then
      unshown[#unshown+1]={slot=index-1,id=id,reason='bot kind none'}
    -- "" is an empty slot (an F without a D): nothing to show, the next slot keeps its number.
    elseif id~='' then
    assert(ability,'ability '..id..' of '..hero..' is not in the content catalog')
    local kind=ability.ability_type
    if kind~='passive' and kind~='toggle' and kind~='ultimate' then kind='active' end
    local team='self'
    local target=kind=='passive' or (bot and aim[bot.kind])
    if target~=true then team=target and target.team end
    if team=='enemy' and M.ENEMY_ANCHOR[id] then team='enemy_anchor' end
    if not team then
      -- A bot kind the spotlight cannot aim yet is left out and listed, not a failed script for the
      -- hero (E616). ally_anchor_point and self_area_corpses are aimed on the prop stage (E630).
      unshown[#unshown+1]={slot=index-1,id=id,reason='no spotlight aim for bot kind '..tostring(bot and bot.kind)}
    else
    if type(target)=='table' and target.props then props=true end
    slots[#slots+1]={slot=index-1,id=id,name=assert(ability.display_name,'ability without a name'),
      line=M.first_line(ability.description),kind=kind,team=team}
    end
    end
  end
  local doc=M.v3_document(root,hero)
  if doc then slots=M.with_dependents(slots,M.v3_dependents(doc,row.abilities),by_id,aim,unshown) end
  assert(#slots<=16,hero..' has more than 16 demonstrations (FOmSpotlightScript::Parse)')
  -- props: a shown slot needs the prop stage (E630, recipe_for); never part of the renderer script.
  -- late: an ability is learned only above the base stage's start level (recipe_for).
  return {hero=hero,hero_name=row.display_name or hero,title=row.title or '',slots=slots,unshown=unshown,props=props,late=late}
end

-- E595: the hero's v3 document (docs/character_pipeline/packages/<hero>/v3.lua), loaded with only
-- pure helpers like hero_author/cli.lua safe_env (a package is data); nil without one.
function M.v3_document(root,hero)
  local file=path.join(root,'docs','character_pipeline','packages',hero,'v3.lua')
  if not path.is_file(file) then return nil end
  local env={pairs=pairs,ipairs=ipairs,next=next,select=select,type=type,tostring=tostring,
    tonumber=tonumber,assert=assert,error=error,string=string,table=table,math=math,utf8=utf8}
  local doc=assert(loadfile(file,'t',env))()
  if type(doc)=='function' then doc=doc({}) end
  return doc
end

-- Every op table under NODE in document order (array entries first, then named fields sorted),
-- so add_ability ops keep the order the document grants them in.
local function each_op(node,fn,seen)
  seen=seen or {}
  if type(node)~='table' or seen[node] then return end
  seen[node]=true
  if type(node.op)=='string' then fn(node) end
  for _,value in ipairs(node) do each_op(value,fn,seen) end
  local keys={}
  for key in pairs(node) do if type(key)=='string' then keys[#keys+1]=key end end
  table.sort(keys)
  for _,key in ipairs(keys) do each_op(node[key],fn,seen) end
end

-- E595: what can only be shown after another slot of the hero row (ROW = the row's ability ids):
--   subs[id] = enabler: a row ability that is not learnable, set to a nonzero level only inside one
--     other ability and back to 0 (b26 釋放蓄力波: 蓄力波 sets it to 1 on cast and to 0 after 12 s);
--     one whose level only rises with another (a13 迷蹤步 = 影殺 level + 1) is an ordinary slot.
--   swaps = {id, from, after}: an ability a caster's cast swaps into a row slot (a13 換位之術 for
--     影惑之術 Q, c14 火龍吐息術 for 火吐息術 during 龍化).
--   summons = {template, after, abilities}: a unit template with abilities (its own `abilities` and
--     the add_ability ops of the ability that creates it, in order: b16 月月's 相移...), shown through
--     the player's summon controls after the creating ability (a36 地刺陷阱 → 引爆).
function M.v3_dependents(doc,row)
  local in_row={}
  for index,id in ipairs(row) do if id~='' then in_row[id]=index end end
  local out={subs={},swaps={},summons={}}
  local abilities=doc.abilities or {}
  for _,target in ipairs(abilities) do
    if target.learnable==false and in_row[target.id] then
      local zero,enablers,count=false,{},0
      for _,ability in ipairs(abilities) do
        each_op(ability,function(op)
          if op.op=='set_ability_level' and op.ability==target.id then
            if tonumber(op.level)==0 then zero=true
            elseif ability.id~=target.id and (op.of==nil or op.of=='caster') and not enablers[ability.id] then
              enablers[ability.id]=true;count=count+1
            end
          end
        end)
      end
      -- A level a routine raises (b16 相移 from b16_adjust) is not a cast window.
      local routine=false
      each_op(doc.routines,function(op)
        if op.op=='set_ability_level' and op.ability==target.id and tonumber(op.level)~=0 then routine=true end
      end)
      if zero and count==1 and not routine then out.subs[target.id]=next(enablers) end
      -- One usable only while another row ability's status holds (requires.has_status: a27 暴虐之鎚 in 鬼柴田's
      -- a27t_oni; its level is set once and never back to 0) is shown in that window too: cast on its own it was
      -- refused, "v3: requires has_status a27t_oni" (shibata_katsuie 20261110).
      local status=not out.subs[target.id] and type(target.requires)=='table' and target.requires.has_status
      if status then
        for _,ability in ipairs(abilities) do
          if ability.id~=target.id and in_row[ability.id] then
            for _,s in ipairs(ability.statuses or {}) do
              if s.id==status then out.subs[target.id]=ability.id end
            end
          end
        end
      end
    end
  end
  local swapped={}
  for _,ability in ipairs(abilities) do
    if in_row[ability.id] then
      each_op(ability,function(op)
        if op.op=='swap_abilities' and op.on=='caster' and in_row[op.from] and not in_row[op.to] and not swapped[op.to] then
          swapped[op.to]=true
          out.swaps[#out.swaps+1]={id=op.to,from=op.from,slot=in_row[op.from]-1,after=ability.id}
        end
      end)
    end
  end
  for _,template in ipairs(doc.unit_templates or {}) do
    local creator,as
    for _,ability in ipairs(abilities) do
      if in_row[ability.id] and not creator then
        each_op(ability,function(op)
          if op.op=='create_unit' and op.template==template.id and not creator then creator,as=ability,op.as end
        end)
      end
    end
    local list,seen={},{}
    for _,id in ipairs(template.abilities or {}) do if not seen[id] then seen[id]=true;list[#list+1]=id end end
    if creator and as then
      each_op(creator,function(op)
        if op.op=='add_ability' and op.to==as and op.ability and not seen[op.ability] then seen[op.ability]=true;list[#list+1]=op.ability end
      end)
    end
    if #list>0 then
      local targets={}
      for _,ability in ipairs(abilities) do targets[ability.id]=ability.target end
      out.summons[#out.summons+1]={template=template.id,after=creator and creator.id,abilities=list,targets=targets}
    end
  end
  return out
end

-- The aim of a summon's ability: its v3 bot kind when the spotlight can aim it, else its target
-- (summon abilities have bot kind none: the hero bot never casts them). nil when it cannot be shown.
local function summon_team(ability,target,aim)
  local bot=ability.v3 and ability.v3.bot
  if bot and bot.kind~='none' and aim[bot.kind] then return aim[bot.kind].team end
  local kind=(target and target.type) or ability.target_type or 'none'
  if kind=='none' then return 'self' end
  if kind=='point' or kind=='unit' then return target and target.team=='ally' and 'ally' or 'enemy' end
  return nil
end

-- E595: SLOTS (the hero row's demonstrations) with the dependents of DEPS: a sub-ability gets
-- `after` = its enabler, a swapped-in ability and each summon ability become slots of their own,
-- and every dependent is moved right after its enabler, so the renderer shows it while the window
-- the enabler opened is still open. A dependent whose enabler is not shown is listed in UNSHOWN.
function M.with_dependents(slots,deps,by_id,aim,unshown)
  local shown={}
  for _,slot in ipairs(slots) do shown[slot.id]=true end
  local after={}
  local function depend(enabler,slot)
    if not shown[enabler] then
      unshown[#unshown+1]={slot=slot.slot,id=slot.id,summon=slot.summon,reason='enabler '..tostring(enabler)..' not shown'}
      return
    end
    slot.after=enabler
    after[enabler]=after[enabler] or {}
    table.insert(after[enabler],slot)
  end
  local base={}
  for _,slot in ipairs(slots) do
    local enabler=deps.subs[slot.id]
    if enabler then depend(enabler,slot) else base[#base+1]=slot end
  end
  local function slot_of(id,index,extra)
    local ability=assert(by_id[id],'ability '..id..' is not in the content catalog')
    local kind=ability.ability_type
    if kind~='passive' and kind~='toggle' and kind~='ultimate' then kind='active' end
    local slot={slot=index,id=id,name=assert(ability.display_name,'ability without a name'),line=M.first_line(ability.description),kind=kind}
    for key,value in pairs(extra) do slot[key]=value end
    return slot,ability
  end
  for _,swap in ipairs(deps.swaps) do
    if by_id[swap.id] then
      local slot,ability=slot_of(swap.id,swap.slot,{})
      local bot=ability.v3 and ability.v3.bot
      slot.team=bot and aim[bot.kind] and aim[bot.kind].team or (slot.kind=='passive' and 'self') or nil
      if slot.team then depend(swap.after,slot)
      else unshown[#unshown+1]={slot=swap.slot,id=swap.id,reason='bot kind none'} end
    else unshown[#unshown+1]={slot=swap.slot,id=swap.id,reason='not in the content catalog'} end
  end
  for _,summon in ipairs(deps.summons) do
    for index,id in ipairs(summon.abilities) do
      local ability=by_id[id]
      local reason=not ability and 'not in the content catalog' or not summon.after and 'no row ability creates '..summon.template
        or index>4 and 'summon ability past SummonAbility4' or ability.ability_type=='passive' and 'summon passive' or nil
      local team=not reason and summon_team(ability,summon.targets[id],aim) or nil
      if not reason and not team then reason='summon target cannot be aimed' end
      if reason then unshown[#unshown+1]={slot=index-1,id=id,summon=summon.template,reason=reason}
      else
        local slot=slot_of(id,index-1,{summon=summon.template,team=team})
        -- A summon's ultimate-typed ability is still cast through the summon ability keys.
        if slot.kind=='ultimate' or slot.kind=='toggle' then slot.kind='active' end
        depend(summon.after,slot)
      end
    end
  end
  local out={}
  local function emit(slot)
    out[#out+1]=slot
    for _,dependent in ipairs(after[slot.id] or {}) do emit(dependent) end
    after[slot.id]=nil
  end
  for _,slot in ipairs(base) do emit(slot) end
  return out
end

function M.load_package(root,hero)
  local dir=path.join(root,'docs','character_pipeline','packages',hero)
  assert(path.is_directory(dir),'no hero package for '..hero..': '..dir)
  if not path.is_file(path.join(dir,'abilities.lua')) then return M.load_v3_package(root,hero) end
  local abilities=assert(loadfile(path.join(dir,'abilities.lua')))()({})
  local character=assert(loadfile(path.join(dir,'character.lua')))()({})
  local info=character.hero or character
  local slots={}
  for _,ability in ipairs(assert(abilities.abilities,'package has no abilities')) do
    local slot=M.SLOT_OF_ACTION[ability.action]
    assert(slot,('ability %s has unknown action %s'):format(tostring(ability.id),tostring(ability.action)))
    local kind=ability.ability_type
    if kind~='passive' and kind~='toggle' and kind~='ultimate' then kind='active' end
    local team=ability.targeting and ability.targeting.team or 'self'
    if team~='ally' and team~='enemy' and team~='both' then team='self' end
    slots[#slots+1]={slot=slot,id=ability.id,name=assert(ability.name,'ability without a name'),
      line=M.first_line(ability.description),kind=kind,team=team}
  end
  table.sort(slots,function(a,c) return a.slot<c.slot end)
  return {hero=hero,hero_name=info.display_name or hero,title=info.title or '',slots=slots}
end

-- The renderer's spotlight script (FOmSpotlightScript::Parse).
-- The radius an ability's effect covers, from its package values (exact key, its highest level).
-- Their radius is not something on the ground to show: the camera stays close.
M.NO_VIEW={c05_matsukaze=true,c05_flash_thunder=true}
-- Passives seen only in numbers and pace: attacks without them, then learned, then the same attacks (the renderer's LearnMidway).
-- Where only seat 7 of the death's strikers is within STRIKE_REACH (224; seat 9 at 335), clear of the
-- demonstration's stand-in: no other segment changes.
M.STRUCK_AT={-400,130}
-- c05 雷鳴豪槍: its slowed attacks, at ranks 1 and 4. a01D 乘勢: mana and life back under a striker's hits (mana off: life only).
-- b20 不屈: a spell at ranks 1 and 4, in the circle of moba_hero_spotlight_casts.lua, 262 from its caster and no striker near.
M.STRUCK_BOTH={c05_thunder_spear=M.STRUCK_AT,a01_realm_momentum=M.STRUCK_AT,b20_tenacity={-620,450}}
-- b04 火焰迅捷 (move speed, nothing to hit for): held still, so 種子島 right after it is not pressed mid-attack (2026-11-15:
-- the attack in flight fired a frame after the swap, with the gun still upright).
M.HOLDS_STILL={b20_tenacity=true,b04_flame_swiftness=true}
-- b27 裂地刃 reaches 1000: the death's stand-ins are hit too, and at the usual cap (2) their ripples were cut off.
-- a13 替身術 swaps with an illusion 影分身 left on its 900 circle (1058 from the hero): in view, nothing to walk to.
M.VIEW_BACK={b24_earth_stele=1.5,b05_chain_lightning=1.5,b06_flame_fangs=1.25,b22_force_of_nature=1.3,b22_old_force_of_nature=1.3,b22_wood_spirit=1.3,a13_substitution=2.9,c03_iron_hammer=1.3,a26_powder_kick=1.5,a26_scorching_bomb=1.7,b20_ruin_wave=1.35,b20_red_charge=1.35,a12_insight_flash=1.25,a01_tosho_gongen=1.4,a01_mikawa_valor=1.4,b27_rending_blade=2.7,a26_volley=1.45,a14_impact_spear=1.45,a14_divine_strike=1.6,c05_thunder_dance=1.4,c05_flash_thunder=1.5,a12_mystic_arrow=1.45,a12_scheme=1.45}
-- Ranged: hero and stand-in stand far apart, in frame from the segment's start.
M.FRAMED_HEROES={nohime=true,otani_yoshitsugu=true}
-- The stage's showcase.withheld_abilities: no rank at birth, learned in their own segment.
-- A blow's passive would show in every attack: its segment goes after the attack, before the death (M.script).
-- a12 奇計 counts casts, and nothing is cast after it: it stays beside the form it needs.
M.WITHHELD={c03_thunder_wrath=true,a14_stacked_spear=true,a26_twin_guns=true,c05_thunder_spear=true,a12_scheme=true,a26_scorching_bomb=true,b20_tenacity=true}
M.AFTER_ATTACK={c03_thunder_wrath=true,a14_stacked_spear=true,a26_twin_guns=true,c05_thunder_spear=true,a26_scorching_bomb=true,b20_tenacity=true,c25_falling_sakura=true}
-- a12 奇計 stacks on four arrows; the fifth cast, the form's 智芒乍現．遠 (slot 0), is the empowered one that stuns.
-- Only inside the 20 s form do five casts fit in a segment, and only there can arrows fly: it stays open from R, its segments short.
M.KEEPS_BUFFS={a12_mystic_arrow=true,a12_scheme=true}
-- b20 強韌 restores after each cast of his: Q in its own segment shows it (W's crown overflows at this close camera).
M.BURST={a12_mystic_arrow={5,5},a12_scheme={5,5,5,5,0},b20_tenacity={0}}
-- a13 影分身's illusions last 5 s: 替身術 has its turn while they do (they were gone by it at 4.5).
M.HOLD_FOR={a13_shadow_illusion=1.5,b20_red_charge=5,b26_unstoppable=3.5,a14_divine_strike=3,a12_mystic_possession=3.5,a12_mystic_arrow=3.5,b27_rending_blade=3.2,c22_dream_mist=2.8,a12_insight_flash=2.8}
-- c03 不動戰錘: the hero stands far from the stand-in for it, and the blast is large: out before the cast.
M.CAPTION_TOP={c05_flash_thunder=true}
M.VIEW_EARLY={c05_flash_thunder=true,c03_iron_hammer=true,a14_impact_spear=true,a14_divine_strike=true}
-- a14 on the lane stage: 衝擊槍 flies the stand-in (-300,260) along the run into seat 10 (-300,-250), and the crash and its 350 show.
-- 神現一擊 blinks 850 through the stand-in: a little aside of the run it lands at about (-123,-427). Both frames hold the hero, the target and the landing.
M.STAND_AT={b26_kozuke_valor=M.STRUCK_AT,a14_divine_strike={-335,396}}
-- b22 on the tree stage: the trees stand 107-235 below the hero (-1400,-600), under the caption when the
-- view frames the hero and the stand-in (taigen_sessai 20261106-153704: 16 times outside the view).
-- The props stage creep (-1220,650) is what b24 石碑 shoots and b05 連鎖雷 / b06 連牙炎突 jump to: frame it with the hero and the stand-in.
M.VIEW_AT={b24_earth_stele={-1080,610},b05_chain_lightning={-1080,610},b06_flame_fangs={-1080,610},b22_force_of_nature={-1510,-540},b22_old_force_of_nature={-1510,-540},b22_wood_spirit={-1510,-540},c05_flash_thunder={-580,390},a14_impact_spear={-300,75},a14_divine_strike={-230,-15},a12_mystic_arrow={-800,550},a12_scheme={-800,550}}
-- c05 瞬雷閃: a blink the eye can follow, on screen, 368 from the stand-in (inside its 600).
-- a36 地刺陷阱: under the stand-in it arms in 1.5 s and the stand-in sets it off (trigger 250) before
-- 引爆's turn; here, on the hero's row toward the stand-in, it is 350 from the stand-in and 110 from
-- the hero, and 引爆's 500 still reaches the stand-in. The view frames the hero left and the stand-in
-- right: (-950,330) above and (-720,200) toward the ally were outside it (20261106-081119, -083158).
-- b01 雜賀眾: at its usual point the gunner stood in front of the muzzle and the three blasts of 三段 covered him (acceptance-saika-r9 中 3, 巡檢 2026-11-16: a stage matter): below the firing line.
M.CAST_AT={c05_flash_thunder={-660,300},a36_spike_trap={-800,290},b01_saika_corps={-880,470}}
-- A third half at the top rank. b26: the restore is a 17% chance, hence the long one.
M.THIRD_HALF={b26_kozuke_valor={at=M.STRUCK_AT,seconds=4.5}}
-- Struck for this long the hero lives: seat 7 took 17 hits and 14 s to kill c05 at 164 a hit (out of its reach refill_players makes it whole).
M.HALF_SECONDS={c22_swallow_flash=4.5,c05_thunder_spear=4,b26_kozuke_valor=0.6}
-- Where a reach is the point (backend units from the stand-in): c22 燕閃 reaches 228 at rank 1 and 378 at rank 4.
-- A linear flight from point-blank hits on its first tick and retires before the team is shown it, so its cue never
-- plays (a24 屠戮彈 at 188: blood shot, damage and impact in one frame, sakuma_morimasa 20261110): stand off to see it fly.
M.STAND_OFF={c22_swallow_flash=330,c03_iron_hammer=420,a24_slaughter_shot=700,b35_isshun=700}
-- A melee hero stands where its weapon reaches the stand-in (backend units): the stand-in no longer comes to it,
-- and from the usual 188 the blow landed on nothing. Ranged heroes keep the usual place.
M.WEAPON_REACH={otani_yoshitsugu=340,sasaki_kojiro=130,tokugawa_ieyasu=130,yamagata_masakage=130,okuma_tomohide=120,kojima_sadaoki=120,shimazu_yoshihiro=120,maeda_toshiie=140,maeda_keiji=140}
-- Passives that answer to the hero's own casts: the segment casts them, it does not attack.
M.CASTS_OWN={}
M.LEARN_MIDWAY={b20_tenacity=true,c22_swallow_flash=true,c05_thunder_spear=true,b26_kozuke_valor=true,a14_stacked_spear=true,a26_twin_guns=true,c03_thunder_wrath=true}
-- A blow that lands this far ahead of the caster: stand there, and the first one lands on the stand-in.
function M.forward_offset(doc,id)
  for _,ability in ipairs(doc and doc.abilities or {}) do
    if ability.id==id and type(ability.values)=='table' then
      local value=ability.values.forward_offset
      if type(value)=='table' then value=value[1] end
      if type(value)=='number' then return value end
    end
  end
end

function M.view_radius(doc,id)
  if M.NO_VIEW[id] then return nil end
  for _,ability in ipairs(doc and doc.abilities or {}) do
    if ability.id==id and type(ability.values)=='table' then
      local value=ability.values.radius
      if type(value)=='number' then return value end
      if type(value)=='table' then
        local most=0
        for _,level in ipairs(value) do if type(level)=='number' then most=math.max(most,level) end end
        return most>0 and most or nil
      end
    end
  end
end

-- A skill's segment lasts as long as the skill, so what it leaves does not run into the next segment.
M.BASE_HOLD,M.MAX_HOLD,M.MAX_CHANNEL_HOLD=4.5,8,22
local function longest(value)
  if type(value)=='number' then return value end
  local most=0
  if type(value)=='table' then for _,level in ipairs(value) do if type(level)=='number' then most=math.max(most,level) end end end
  return most
end
-- A channel runs out its whole channel time (the segment's stop order cancels it, E: c01 本能寺 and
-- a23 落火 stopped at 4 s of 5.2 and 4): the cast point and the channel, a second to spare.
-- A toggle lasts until it can be turned off again: its cooldown and its lock (a17_old 大筒 locks 6 s,
-- cools 7 s; turned off at 4.5 s it stayed on, -200% move speed, and the death was never reached).
function M.hold_seconds(doc,id)
  for _,ability in ipairs(doc and doc.abilities or {}) do
    if ability.id==id and type(ability.values)=='table' then
      local most=longest(ability.values.duration)+0.5
      if ability.kind=='toggle' then
        local off=math.max(longest(ability.values.cooldown),longest(ability.values.lock))
        if off>0 then most=math.max(most,off+0.5) end
        if most>M.BASE_HOLD then return math.min(most,M.MAX_CHANNEL_HOLD) end
      end
      -- The channel's length is the value its cast names (b25 阿修羅地獄: "$duration").
      local named=type(ability.cast)=='table' and type(ability.cast.channel_time)=='string' and ability.cast.channel_time:match('^%$([%w_]+)$')
      local channel=longest(ability.values[named or 'channel_time'])
      if channel>0 then
        most=math.max(most,longest(ability.values.cast_point)+channel+1)
        if most>M.BASE_HOLD then return math.min(most,M.MAX_CHANNEL_HOLD) end
      end
      if most>M.BASE_HOLD then return math.min(most,M.MAX_HOLD) end
    end
  end
end

-- The shortest cooldown over the ability's levels (the recording learns its top rank).
function M.cooldown_seconds(doc,id)
  for _,ability in ipairs(doc and doc.abilities or {}) do
    if ability.id==id and type(ability.values)=='table' then
      local value,least=ability.values.cooldown,nil
      if type(value)=='number' then return value end
      for _,level in ipairs(type(value)=='table' and value or {}) do
        if type(level)=='number' then least=math.min(least or level,level) end
      end
      return least or 0
    end
  end
  return 0
end

function M.script(package)
  local slots={}
  for index=#package.slots,1,-1 do
    if M.SHOWN_FIRST[package.slots[index].id] then table.insert(package.slots,1,table.remove(package.slots,index)) end
  end
  for moved,after in pairs(M.SHOWN_AFTER) do
    local from,to
    for index,row in ipairs(package.slots) do
      if row.id==moved then from=index elseif row.id==after then to=index end
    end
    if from and to then
      local row=table.remove(package.slots,from)
      table.insert(package.slots,from<to and to or to+1,row)
    end
  end
  local doc=package.hero and M.v3_document(b.root,package.hero)
  for _,slot in ipairs(package.slots) do
    slot.view=M.view_radius(doc,slot.id);slot.hold=M.hold_seconds(doc,slot.id)
    if M.LEARN_MIDWAY[slot.id] then slot.learn_midway=true end
    slot.stand_off=M.STAND_OFF[slot.id] or M.forward_offset(doc,slot.id) or M.WEAPON_REACH[package.hero]
    if M.VIEW_EARLY[slot.id] or M.FRAMED_HEROES[package.hero or ''] then slot.view_early=true end
    if M.CAPTION_TOP[slot.id] then slot.caption_top=true end
    if M.WITHHELD[slot.id] then slot.withheld=true end
    if M.KEEPS_BUFFS[slot.id] then slot.keeps_buffs=true end
    slot.burst=M.BURST[slot.id]
    slot.hold=M.HOLD_FOR[slot.id] or slot.hold
    -- A both-teams cast is shown on the enemy and then the ally: the second waits for the first's
    -- cooldown, so one longer than a segment shows only the enemy (c17 光之鎖 9 s, 極光守護 87 s).
    if slot.team=='both' and M.cooldown_seconds(doc,slot.id)>M.BASE_HOLD then slot.team='enemy' end
    local stand_at,view_at=M.STAND_AT[slot.id],M.VIEW_AT[slot.id]
    if stand_at then slot.stand_x,slot.stand_y=stand_at[1],stand_at[2] end
    if view_at then slot.view_x,slot.view_y=view_at[1],view_at[2] end
    local struck=M.STRUCK_BOTH[slot.id]
    if struck then slot.struck_x,slot.struck_y=struck[1],struck[2] end
    if M.HOLDS_STILL[slot.id] then slot.holds_still=true end
    slot.view_back=M.VIEW_BACK[slot.id]
    local cast_at=M.CAST_AT[slot.id]
    if cast_at then slot.cast_x,slot.cast_y=cast_at[1],cast_at[2] end
    local third=M.THIRD_HALF[slot.id]
    if third then slot.third_x,slot.third_y,slot.third_seconds,slot.third_wait=third.at[1],third.at[2],third.seconds,third.wait end
    if M.CASTS_OWN[slot.id] then slot.casts_own=true end
    slot.half_seconds=M.HALF_SECONDS[slot.id]
    slots[#slots+1]=slot
  end
  -- Shown first, before anything earlier slots leave on the stage (c02 斬殺's low-life stand-in: the hero's own
  -- illusions from an earlier slot killed it before the ultimate, akechi_hidemitsu 20261110).
  for index=#slots,1,-1 do
    if M.FIRST[slots[index].id] then table.insert(slots,1,table.remove(slots,index)) break end
  end
  local warms={}
  for _,slot in ipairs(slots) do
    if M.WARM_FIRST[slot.id] then
      local warm={}
      for key,value in pairs(slot) do warm[key]=value end
      warm.warm=true
      warms[#warms+1]=warm
    end
  end
  for index=#warms,1,-1 do table.insert(slots,1,warms[index]) end
  -- Shown again while a status lasts (M.AGAIN_DURING): copies right after the slot that starts it.
  for index=#slots,1,-1 do
    local again=not slots[index].warm and M.AGAIN_DURING[slots[index].id]
    if again then
      for order=#again,1,-1 do
        for _,slot in ipairs(slots) do
          if slot.id==again[order] and not slot.warm then
            local copy={}
            for key,value in pairs(slot) do copy[key]=value end
            copy.after=slots[index].id
            table.insert(slots,index+1,copy)
            break
          end
        end
      end
    end
  end
  -- What needs an ability still active has its turn while it is.
  for index=1,#slots-1 do
    if slots[index+1].after==slots[index].id and slots[index].hold then slots[index].hold=math.min(slots[index].hold,M.BASE_HOLD) end
  end
  -- The death ends the recording: only the base stage has the enemies that strike it down.
  local stage=M.recipe_for(package)
  -- Every stage shows the attacks on its enemy stand-in; the death needs the held enemies at DEATH_AT,
  -- which the prop stage keeps from the base one (c18 松姬, a19 伊勢姬 had neither) and the tree stage
  -- places at the same offsets (TREE_DEATH_AT).
  if stage==M.RECIPE or stage==M.LANE_RECIPE or stage==M.LINE_RECIPE or stage==M.PATROL_RECIPE or stage==M.FOLLOW_RECIPE or stage==M.CASTS_RECIPE or stage==M.LATE_RECIPE
    or stage==M.PROPS_RECIPE or stage==M.TREE_RECIPE then
    local after_attack={}
    for index=#slots,1,-1 do
      if M.AFTER_ATTACK[slots[index].id] then table.insert(after_attack,1,table.remove(slots,index)) end
    end
    for _,show in ipairs(M.BODY_SHOWS) do
      if show.kind=='attack' and M.WEAPON_REACH[package.hero] then
        local closer={}
        for key,value in pairs(show) do closer[key]=value end
        closer.stand_off=M.WEAPON_REACH[package.hero]
        show=closer
      end
      local longer=M.conditions(package.hero) and M.conditions(package.hero).attack
      if show.kind=='attack' and longer then
        local held={}
        for key,value in pairs(show) do held[key]=value end
        held.hold=longer
        show=held
      end
      if show.kind=='death' and (stage==M.LANE_RECIPE or stage==M.TREE_RECIPE) then
        local moved={}
        for key,value in pairs(show) do moved[key]=value end
        moved.at=stage==M.TREE_RECIPE and M.TREE_DEATH_AT or M.LANE_DEATH_AT
        show=moved
      end
      slots[#slots+1]=show
      if show.kind=='attack' then
        for _,slot in ipairs(after_attack) do slots[#slots+1]=slot end
      end
    end
  end
  return {schema=1,hero=package.hero,hero_name=package.hero_name,title=package.title,
    timing=json.object({caption_lead=1.0,hold=4.5,passive=6}),slots=slots}
end

-- frames.jsonl from the renderer, sorted by frame index (workers finish out of order).
function M.read_frames(file)
  local frames={}
  for line in path.read(file):gmatch('[^\r\n]+') do
    local row=json.decode(line)
    frames[#frames+1]={frame=assert(math.tointeger(row.frame)),t=assert(tonumber(row.t))}
  end
  table.sort(frames,function(a,c) return a.frame<c.frame end)
  return frames
end

-- ffmpeg concat-demuxer list: every frame lasts until the next one was captured, so the video
-- keeps real time even when the renderer skipped or dropped a frame. The last frame is listed
-- twice (the demuxer ignores the final duration otherwise).
function M.concat_list(frames,dir,fps)
  assert(#frames>0,'no recorded frames')
  local lines={'ffconcat version 1.0'}
  local default=1/(fps or 30)
  for index,row in ipairs(frames) do
    local next_row=frames[index+1]
    local duration=next_row and math.max(next_row.t-row.t,0.001) or default
    lines[#lines+1]=("file '%s'"):format(path.join(dir,('frame_%06d.jpg'):format(row.frame)):gsub('\\','/'))
    lines[#lines+1]=('duration %.4f'):format(duration)
  end
  lines[#lines+1]=("file '%s'"):format(path.join(dir,('frame_%06d.jpg'):format(frames[#frames].frame)):gsub('\\','/'))
  return table.concat(lines,'\n')..'\n'
end

-- Keyframes: per demonstration, the caption (spotlight_slot), the burst 0.45 s after the cast
-- (spotlight_cast: a one-shot effect is over within a second, E-fx batch 11) and the effect 1.2 s after it
-- (what lands later), each mapped to the nearest recorded frame.
function M.keyframes(events,frames)
  local function nearest(t)
    local best
    for _,row in ipairs(frames) do
      if not best or math.abs(row.t-t)<math.abs(best.t-t) then best=row end
    end
    return best
  end
  local shots={}
  for _,event in ipairs(events) do
    if event.event=='spotlight_slot' or event.event=='spotlight_cast' then
      local t=tonumber(event.t) or 0
      local times=event.event=='spotlight_cast' and {{t+0.45,'burst'},{t+1.2,'effect'}} or {{t,'caption'}}
      for _,at in ipairs(times) do
        local row=nearest(at[1])
        if row then
          -- A summon's ability (E595) is named by its summon: its slot is the summon ability index.
          shots[#shots+1]={name=('%02d_%sslot%s_%s_%s'):format(#shots+1,
            type(event.summon)=='string' and event.summon:match('^[%w_]+$') and event.summon..'_' or '',event.slot,event.aim or 'self',
            at[2]),frame=row.frame}
        end
      end
    end
  end
  return shots
end

function M.read_trace(file)
  local events={}
  if not path.is_file(file) then return events end
  for line in path.read(file):gmatch('[^\r\n]+') do
    local ok,row=pcall(json.decode,line)
    if ok and type(row)=='table' then events[#events+1]=row end
  end
  return events
end

function M.ffmpeg(options)
  local exe=path.absolute(options.ffmpeg,b.root)
  assert(path.is_file(exe),('ffmpeg not found at %s. Get a Windows build from %s, put ffmpeg.exe under '..
    'target/tools/ffmpeg/ (target/ is never committed), put it on PATH, or pass --ffmpeg PATH. This tool never downloads it.'):format(exe,M.FFMPEG_SOURCE))
  return exe
end

-- What the authority's observer validation saw in one split run (E544): every client replica is
-- checked against the authority each checkpoint (omobab state::core "observer mismatch" lines).
-- {checked, mismatch = count of mismatch lines, first = the first divergent schema, or the
-- failure reason a role left (errors.md) when the run failed without a mismatch line}.
-- checked is true once the server logged an observer step for the match.
function M.observer(run_root)
  local result={checked=false,mismatch=0}
  for _,name in ipairs({'server.stdout.log','server.stderr.log'}) do
    local file=path.join(run_root,'server',name)
    if path.is_file(file) then
      for line in path.read(file):gmatch('[^\r\n]+') do
        if line:find('"metric":"observer_step"',1,true) then result.checked=true end
        if line:find('observer mismatch',1,true) then
          result.mismatch=result.mismatch+1
          result.first=result.first or line:match('schema=(0x%x+)') or 'observer mismatch'
        end
      end
    end
  end
  if not result.first then
    for _,role in ipairs({'server','p1'}) do
      local file=path.join(run_root,role,'errors.md')
      if path.is_file(file) then
        for line in path.read(file):gmatch('[^\r\n]+') do
          if not line:match('^#') and line:match('%S') then result.first=line;break end
        end
      end
      if result.first then break end
    end
  end
  return result
end

-- Writes the observer field of OUTPUT/<hero>/spotlight.json for RUN_ROOT, keeping the rest of
-- an existing report (a split run without an encoded video still gets one).
function M.write_observer(output,hero,run_root)
  local out=path.absolute(path.join(output,hero),b.root)
  path.mkdir_p(out)
  local file=path.join(out,'spotlight.json')
  local report=path.is_file(file) and json.decode(path.read(file)) or {schema_version=1,hero=hero}
  report.run=run_root
  report.observer=M.observer(run_root)
  -- The build the match launched (E583: a queue builds once; run_moba_split_local --prebuilt).
  local build=path.join(run_root,'build.json')
  report.build=path.is_file(build) and (function(r) return {commit=r.commit,as_of=r.as_of} end)(json.decode(path.read(build))) or nil
  json.write(file,report,true)
  return report
end

-- Encode one recorded run: mp4 (H.264, yuv420p, constant 30 fps), keyframe PNGs and a report.
-- What the script could not show: skipped segments, and the hero downed outside the death segment.
function M.issues(events)
  local names,issues={},{}
  for _,event in ipairs(events) do
    if event.event=='spotlight_slot' then names[event.slot]=(event.ability~='' and event.ability) or event.key end
  end
  for _,event in ipairs(events) do
    if event.event=='spotlight_skipped' then
      -- A follow-up whose enabler was not shown carries its reason and no level or cooldown; a
      -- summon's slot is the summon's, so its own ability name wins over the hero slot's.
      local why=event.reason=='enabler_not_shown' and ('its enabler %s was not shown'):format(tostring(event.after))
        or event.reason or event.level==0 and (event.summon and 'its summon does not offer it (level 0)' or 'not learned or not castable at its turn (level 0)')
        or (event.cooldown or 0)>0 and ('on cooldown %.1f s'):format(event.cooldown) or 'refused until its time ran out'
      local ability=event.ability~=nil and event.ability~='' and event.ability or names[event.slot] or '?'
      issues[#issues+1]={kind='skipped',slot=event.slot,ability=ability,reason=why,tick=event.tick}
    elseif event.event=='spotlight_finished' and event.reason and event.reason~='complete' then
      -- A recording that ended early (death_not_shown: the death segment ran out, 片倉 20261106-123207).
      issues[#issues+1]={kind='finished',reason=event.reason,tick=event.tick}
    elseif event.event=='spotlight_hero_down' then
      issues[#issues+1]={kind='hero_down',slot=event.slot,ability=names[event.slot] or '?',reason='hero downed outside the death segment',t=event.t}
    end
  end
  return issues
end

-- A channel that did not run its pulses is a segment that showed nothing of the ability.
function M.channel_issues(run_root)
  local issues={}
  local file=path.join(run_root,'server','server.stdout.log')
  if not path.is_file(file) then return issues end
  for line in path.read(file):gmatch('[^\r\n]+') do
    local ability,done,all,reason=line:match("AbilityChannel end .-ability='([%w_]+)' pulses=(%d+)/(%d+) reason=([%w_]+)")
    if ability and (reason~='completed' or done~=all) then
      issues[#issues+1]={kind='channel',ability=ability,reason=reason,pulses=done..'/'..all}
    end
  end
  return issues
end

-- 開場升級沒按成的招式（0.1.9-i4 今川：機器忙，多重箭整場 0 級，影片卻照樣錄完）。
-- 開錄前有升級沒生效，或腳本要展示的招式還是 0 級，都算沒學會；自己那一段才學的（learn_midway、withheld）不算。
function M.learn_issues(events,slots)
  local learned
  for _,event in ipairs(events) do if event.event=='spotlight_learned' then learned=event end end
  if not learned then return {} end
  local names,issues,seen={},{},{}
  for _,slot in ipairs(slots or {}) do if slot.slot and not slot.summon then names[slot.slot]=slot.id end end
  local function add(slot,level,reason)
    if seen[slot] then return end
    seen[slot]=true
    issues[#issues+1]={kind='not_learned',slot=slot,ability=names[slot] or '?',level=level,reason=reason}
  end
  for _,event in ipairs(events) do
    if event.event=='no_effect' and event.kind=='upgrade' and event.tick<=learned.tick then
      add(event.slot,learned.levels[event.slot+1],'an upgrade press before the recording had no effect')
    end
  end
  for _,slot in ipairs(slots or {}) do
    if slot.slot and slot.id and not slot.summon and not slot.learn_midway and not slot.withheld and learned.levels[slot.slot+1]==0 then
      add(slot.slot,0,'still level 0 when the recording started')
    end
  end
  return issues
end

function M.script_slots(out)
  local file=path.join(out,'spotlight-script.json')
  return path.is_file(file) and json.decode(path.read(file)).slots or {}
end

function M.encode(options,hero,run_root)
  local ffmpeg=M.ffmpeg(options)
  local seat=path.join(run_root,'p1')
  local frames_dir=path.join(seat,'spotlight-frames-p1')
  local events=M.read_trace(path.join(seat,'autopilot-p1.jsonl'))
  local finished
  for _,event in ipairs(events) do if event.event=='spotlight_finished' then finished=event end end
  local out=path.absolute(path.join(options.output,hero),b.root)
  if not finished or not path.is_file(path.join(frames_dir,'frames.jsonl')) then
    -- The renderer writes frames.jsonl as it finishes: cut off before that, there is nothing to encode.
    local issues=M.issues(events)
    issues[#issues+1]={kind='cut_off',reason='the renderer did not finish the spotlight before the time box of '..tostring(options.max_seconds)..' s retired it'}
    json.write(path.join(out,'spotlight.json'),{schema_version=1,hero=hero,run=run_root,reason='incomplete',script_reason='cut_off',issues=issues,keyframes={},observer=M.observer(run_root)},true)
    error('spotlight '..hero..': incomplete, no video; see '..path.join(out,'spotlight.json'),0)
  end
  local unlearned=M.learn_issues(events,M.script_slots(out))
  if #unlearned>0 then
    local text={}
    for _,issue in ipairs(unlearned) do text[#text+1]=('%s（第 %d 格，%s 級）'):format(issue.ability,issue.slot+1,tostring(issue.level)) end
    json.write(path.join(out,'spotlight.json'),{schema_version=1,hero=hero,run=run_root,reason='incomplete',script_reason='not_learned',issues=unlearned,keyframes={},observer=M.observer(run_root)},true)
    error('spotlight '..hero..'：招式沒學會，不出影片，請重錄：'..table.concat(text,'、')..'；詳見 '..path.join(out,'spotlight.json'),0)
  end
  local frames=M.read_frames(path.join(frames_dir,'frames.jsonl'))
  -- Before the first caption the hero is only hitting the stand-in: the video starts at it. video_start says how far trace times lie ahead of video times.
  -- A warm cast (M.WARM_FIRST) comes before it: the video starts at the first slot after the warm ones.
  local warm=0
  local script_file=path.join(path.absolute(path.join(options.output,hero),b.root),'spotlight-script.json')
  if path.is_file(script_file) then
    for _,slot in ipairs(json.decode(path.read(script_file)).slots or {}) do if slot.warm then warm=warm+1 end end
  end
  local video_start=0
  for _,event in ipairs(events) do
    if event.event=='spotlight_slot' then
      if warm==0 then video_start=tonumber(event.t) or 0;break end
      warm=warm-1
    end
  end
  if video_start>0 then
    local after={}
    for _,event in ipairs(events) do
      if not (event.event=='spotlight_slot' or event.event=='spotlight_cast') or (tonumber(event.t) or 0)>=video_start then after[#after+1]=event end
    end
    events=after
  end
  local shown={}
  for _,row in ipairs(frames) do if row.t>=video_start then shown[#shown+1]=row end end
  if #shown>0 then frames=shown else video_start=0 end
  path.mkdir_p(path.join(out,'keyframes'))
  -- Keyframes describe this run only: never leave an earlier run's frames beside them.
  for name in lfs.dir(path.join(out,'keyframes')) do
    if name:match('%.png$') then assert(os.remove(path.join(out,'keyframes',name))) end
  end
  local list=path.join(out,'frames.ffconcat')
  path.write(list,M.concat_list(frames,frames_dir,options.fps),true)
  local video=path.join(out,hero..'_spotlight.mp4')
  process.run(ffmpeg,{'-hide_banner','-loglevel','error','-y','-f','concat','-safe','0','-i',list,
    '-vf','fps='..options.fps..',scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2,format=yuv420p',
    '-c:v','libx264','-preset','medium','-crf','18','-movflags','+faststart',video},{label='ffmpeg encode'})
  local shots={}
  for _,shot in ipairs(M.keyframes(events,frames)) do
    local png=path.join(out,'keyframes',shot.name..'.png')
    process.run(ffmpeg,{'-hide_banner','-loglevel','error','-y','-i',path.join(frames_dir,('frame_%06d.jpg'):format(shot.frame)),png},{label='ffmpeg keyframe'})
    shots[#shots+1]=png
  end
  local issues=M.issues(events)
  for _,issue in ipairs(M.channel_issues(run_root)) do issues[#issues+1]=issue end
  local report={schema_version=1,hero=hero,video=video,video_start=video_start,keyframes=shots,run=run_root,frames=#frames,
    duration_seconds=frames[#frames].t-frames[1].t,reason=#issues>0 and 'incomplete' or finished.reason,
    script_reason=finished.reason,issues=issues,casts=finished.casts,skipped=finished.skipped,
    dropped=finished.dropped,observer=M.observer(run_root)}
  json.write(path.join(out,'spotlight.json'),report,true)
  return report
end

-- The authority port of the INDEX-th hero of one invocation (1-based). Consecutive heroes
-- never reuse a port, so a previous run still releasing its socket cannot collide with the
-- next one; presentation ports (port + player id) stay inside each 10-port block.
function M.run_port(options,index)
  local port=options.port+(index-1)*10
  assert(port<=65525 and (port>57070 or port<57061),'spotlight port block overlaps the shared 57061')
  return port
end

-- With the omfre frontend every match picks its own free ports (match_slots.lua) unless --port was given.
function M.drop_port(args)
  for index,value in ipairs(args) do
    if value=='--port' then table.remove(args,index);table.remove(args,index);return end
  end
end

function M.record(options,hero,index)
  local split=require('run_moba_split_local')
  local package=M.load_package(b.root,hero)
  local out=path.absolute(path.join(options.output,hero),b.root)
  path.mkdir_p(out)
  -- An earlier run's report and video must not pass for this run's, whatever becomes of it.
  os.remove(path.join(out,'spotlight.json'))
  local video=path.join(out,hero..'_spotlight.mp4')
  if path.is_file(video) then
    os.remove(video..'.previous')
    assert(os.rename(video,video..'.previous'))
  end
  local script=path.join(out,'spotlight-script.json')
  json.write(script,M.script(package),true)
  local run_root=path.join(out,'run-'..os.date('%Y%m%d-%H%M%S'))
  local args={'--recipe',M.stage_for(package),'--hero','1='..hero,'--autopilot','spotlight','--spotlight-script',script,
    '--resolution','1920x1080','--max-seconds',tostring(options.max_seconds),'--port',tostring(M.run_port(options,index or 1)),'--output',run_root,'--ue-root',options.ue_root}
  if split.enter_match and not options.port_given then M.drop_port(args) end
  if options.no_build then args[#args+1]='--no-build' end
  if options.packaged_game then args[#args+1]='--packaged-game';args[#args+1]=options.packaged_game end
  -- A batch of heroes queues with whatever else holds the machine, not fails.
  args[#args+1]='--wait-live-lock';args[#args+1]='1800'
  split.run(split.options(args))
  return M.encode(options,hero,run_root)
end

-- Arguments of one hero's own invocation (several heroes run one after another, each in its
-- own supervised workflow, so its server, runtime and renderer are retired before the next).
function M.child_args(options,hero,index)
  local args={'--hero',hero,'--output',options.output,'--ffmpeg',options.ffmpeg,'--ue-root',options.ue_root,
    '--max-seconds',tostring(options.max_seconds),'--port',tostring(M.run_port(options,index))}
  if require('run_moba_split_local').enter_match and not options.port_given then M.drop_port(args) end
  -- Only the first run builds; later heroes reuse the same artifacts.
  if options.no_build or index>1 then args[#args+1]='--no-build' end
  if options.stage then args[#args+1]='--stage';args[#args+1]=options.stage end
  for _,item in ipairs(options.start_items or {}) do args[#args+1]='--start-item';args[#args+1]=item end
  if options.mana then args[#args+1]='--mana' end
  return args
end

-- Every process a finished run owned (renderer, runtime, authority) must be gone. A retired
-- Unreal renderer takes seconds to exit, so wait up to TIMEOUT_MS before calling it a leak.
function M.assert_retired(run_root,timeout_ms,sleep_ms)
  local records={}
  for _,file in ipairs({path.join(run_root,'p1','owned-processes.json'),path.join(run_root,'server','owned-processes.json')}) do
    if path.is_file(file) then
      for _,record in ipairs(json.decode(path.read(file))) do records[#records+1]=record end
    end
  end
  local time=b.lib('time')
  local deadline=time.monotonic_ms()+(timeout_ms or 60000)
  while true do
    local alive={}
    -- Identity includes the creation token: a reused PID is not this run's process.
    for _,record in ipairs(records) do
      -- A PID whose identity cannot even be queried (access denied) was reused by another
      -- user's or a protected process: this run's processes are always ours to inspect.
      local queried,live=pcall(process.owned_alive,record)
      if queried and live then alive[#alive+1]=tostring(record.label)..' '..tostring(record.pid) end
    end
    if #alive==0 then return end
    assert(time.monotonic_ms()<deadline,'spotlight run left processes alive: '..table.concat(alive,', '))
    time.sleep_ms(sleep_ms or 1000)
  end
end

-- A renderer that never reached the demonstration (no trace or no frames, e.g. it hung while
-- starting and the time box retired it) left nothing to encode: that hero is recorded again.
function M.renderer_never_recorded(run_root)
  local seat=path.join(run_root,'p1')
  if not path.is_file(path.join(seat,'spotlight-frames-p1','frames.jsonl')) then return true end
  for _,event in ipairs(M.read_trace(path.join(seat,'autopilot-p1.jsonl'))) do
    if event.event=='spotlight_finished' then return false end
  end
  return true
end

-- 多位英雄一起錄時，值得自動重錄一次的失敗：畫面沒開起來，或招式沒學會。
function M.worth_another_try(run_root)
  if M.renderer_never_recorded(run_root) then return 'the renderer never reached the demonstration' end
  local events=M.read_trace(path.join(run_root,'p1','autopilot-p1.jsonl'))
  if #M.learn_issues(events,M.script_slots(path.parent(run_root)))>0 then return 'an ability was not learned' end
end

if arg and arg[0] and arg[0]:match('record_hero_spotlight%.lua$') then
  if arg[1]=='--help' then
    print('Usage: tools/lua/lua.exe scripts/record_hero_spotlight.lua (--hero HERO [--hero HERO...] | --all) [--output target/spotlight] [--ffmpeg PATH] [--no-build] [--max-seconds 300]')
    print('       tools/lua/lua.exe scripts/record_hero_spotlight.lua --hero HERO --encode-only --run RUN_DIRECTORY')
    print('       tools/lua/lua.exe scripts/record_hero_spotlight.lua --hero HERO --observer-only --run RUN_DIRECTORY [--output target/spotlight]')
    print('Heroes: '..table.concat(M.HEROES,', '))
    return
  end
  local options=M.options(arg)
  if options.observer_only then
    local report=M.write_observer(options.output,options.heroes[1],path.absolute(assert(options.run,'--observer-only requires --run'),b.root))
    print(('spotlight %s observer: checked=%s mismatch=%d first=%s'):format(report.hero,tostring(report.observer.checked),report.observer.mismatch,tostring(report.observer.first)))
    return
  end
  M.ffmpeg(options) -- fail before a ten-minute run when the encoder is missing
  if options.encode_only then
    local report=M.encode(options,options.heroes[1],path.absolute(options.run,b.root))
    print('spotlight '..report.hero..': '..report.video)
    return
  end
  if #options.heroes>1 then
    -- One supervised invocation per hero: returning from it retires everything that hero started.
    local failures={}
    local function latest_run(hero)
      local out=path.absolute(path.join(options.output,hero),b.root)
      local runs={}
      if path.is_directory(out) then
        for name in lfs.dir(out) do if name:match('^run%-') then runs[#runs+1]=name end end
      end
      table.sort(runs)
      return #runs>0 and path.join(out,runs[#runs]) or nil
    end
    for index,hero in ipairs(options.heroes) do
      local result
      for attempt=1,2 do
        result=process.run(platform.lua_executable,{source,table.unpack(M.child_args(options,hero,index))},
          {check=false,label='spotlight '..hero})
        io.write(result.stdout or '')
        local run=latest_run(hero)
        if run then
          local ok,err=pcall(M.assert_retired,run)
          if not ok then failures[#failures+1]=hero..': '..tostring(err) end
        end
        local why=result.exit_code~=0 and run and attempt==1 and M.worth_another_try(run)
        if not why then break end
        print('spotlight '..hero..': '..why..'; recording it again')
      end
      if result.exit_code~=0 then
        failures[#failures+1]=hero..': exit '..tostring(result.exit_code)..' '..tostring(result.stderr):sub(1,400)
        print('spotlight '..hero..' FAILED (exit '..tostring(result.exit_code)..')')
      end
    end
    assert(#failures==0,table.concat(failures,'\n'))
    return
  end
  process.supervise_workflow(source,arg)
  local hero=options.heroes[1]
  local result=M.record(options,hero,1)
  print('spotlight '..hero..': '..result.video..' ('..#result.keyframes..' keyframes, skipped '..tostring(result.skipped)..')')
end
return M
