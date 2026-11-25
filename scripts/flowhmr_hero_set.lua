-- A hero's whole motion set from Grok videos (docs/character_pipeline/flowhmr-mocap.md 第 9 節): style-specific prompts,
-- looping idle/walk, quality gates and one demo, on top of scripts/flowhmr_clip.lua.
--
--   tools\lua\lua.exe scripts\flowhmr_hero_set.lua plan --hero honda_tadakatsu            prompts + plan, no Grok, no GPU
--   tools\lua\lua.exe scripts\flowhmr_hero_set.lua run  --hero honda_tadakatsu [--slots idle,move] [--wait-live-lock 3600]
--   tools\lua\lua.exe scripts\flowhmr_hero_set.lua qc   --hero honda_tadakatsu            gates over what run produced
--   tools\lua\lua.exe scripts\flowhmr_hero_set.lua demo --hero honda_tadakatsu [--slots ...] [--wait-live-lock 3600]
--   tools\lua\lua.exe scripts\flowhmr_hero_set.lua roster                                every hero's style and fallbacks
--
-- Output: target/flowhmr/sets/<hero>/{plan.json,prompts.md,status.json,qc.md,<hero>-set.mp4,<hero>-sheet.png}.
-- Clip names are Fh_<Hero>_<Slot> (Fh_HondaTadakatsu_Idle). A video that exists is never generated again (Grok credit):
-- pass --regenerate <slot[,slot]> to replace one on purpose. Nothing here writes omfue; adding a set to the game goes
-- through scripts/mixamo_clips.lua with the hero's other clips (flowhmr-mocap.md 第 6 節).
local script=debug.getinfo(1,'S').source:sub(2);local dir=assert(script:match('^(.*)[/\\]'));package.path=dir..'/?.lua;'..package.path
local b=require('_bootstrap');local p,j,r=b.lib('path'),b.lib('json'),b.lib('process')
local styles=require('flowhmr_styles')

local WORK=p.join(b.root,'target/flowhmr')
local LUA=p.join(b.root,'tools/lua/lua.exe')
local CLIP=p.join(b.root,'scripts/flowhmr_clip.lua')
local PYTHON=p.join(WORK,'venv/Scripts/python.exe')
local PACKAGES=p.join(b.root,'docs/character_pipeline/packages')
local VISUALS=p.join(b.root,'scripts/lua_data/templates/moba_tripo_hero_visuals.lua')
local HEROES=p.join(b.root,'omfue/SourceArt/Characters/TripoV1')
local FPS=30

local command=arg[1];local options={};local i=2
while i<=#arg do
  local key=arg[i];assert(key:match('^%-%-'),'unexpected argument '..key)
  options[key]=assert(arg[i+1],key..' needs a value');i=i+2
end
local function list(value)local out={};for v in (value or''):gmatch('[^,]+')do out[#out+1]=v;out[v]=true end return out end

local function camel(id)return (id:gsub('^%l',string.upper):gsub('_(%w)',function(c)return c:upper()end))end

-- ---- style -------------------------------------------------------------------------------------------------------------
local visuals_text
local function mesh_of(hero)
  visuals_text=visuals_text or p.read(VISUALS)
  return visuals_text:match('\n%s*'..hero..'={mesh=\'([%w_]+)\'')
end
local function package_hero(hero)
  local file=p.join(PACKAGES,hero,'character.lua')
  if not p.is_file(file)then return nil end
  local ok,value=pcall(function()return dofile(file)({}).hero end)
  return ok and value or nil
end
local function styles_of(hero)
  local row=styles.HEROES[hero]or{}
  local notes={}
  local weapon=row.weapon
  if not weapon then
    local mesh=mesh_of(hero)
    weapon=mesh and styles.MESH_CLASS[mesh]
    if weapon then notes[#notes+1]='weapon from omfue mesh '..mesh else weapon='katana';notes[#notes+1]='weapon unknown: katana assumed'end
  end
  local class=assert(styles.WEAPONS[weapon],'unknown weapon class '..weapon)
  local gender=row.gender;if not gender then gender=styles.DEFAULT_GENDER;notes[#notes+1]='gender defaulted to '..gender end
  if not row.build then notes[#notes+1]='no build: athletic assumed' end
  if not row.persona then notes[#notes+1]='no persona' end
  for _,item in ipairs(row.review or{})do notes[#notes+1]='review: '..item end
  local info=package_hero(hero)
  return {hero=hero,gender=gender,build=row.build or'athletic',weapon=weapon,class=class,weight=row.weight or class.weight,
    persona=row.persona,skills=row.skills or{},attacks=row.attacks,criticals=row.criticals,skill_retime=row.skill_retime or{},skill_window=row.skill_window or{},title=info and info.display_name,notes=notes,source=row.source}
end

-- ---- abilities -----------------------------------------------------------------------------------------------------------
local ORDER={Q=1,W=2,E=3,D=4,F=5,R=6,extra1=7,extra2=8}
-- A flat text of an ability definition, to look for what it does (both package formats).
local function flatten(value,out,depth)
  out=out or{};depth=depth or 0
  if depth>8 then return out end
  if type(value)=='table'then for k,v in pairs(value)do out[#out+1]=tostring(k);flatten(v,out,depth+1)end
  elseif type(value)=='string'then out[#out+1]=value end
  return out
end
-- When the server resolves an ability (A 特效維護 2026-11-11: Honda's skill clips struck 0.2-3 s after the server
-- had already dealt the damage; skill slots are not phase-locked like attacks). cast_point first, else the first
-- level's cast_time; an instant ability counts as 0.2 s so the strike still reads as a motion.
local function resolve_time(a)
  local function first_number(t,key,depth)
    if type(t)~='table'or depth>6 then return nil end
    local v=t[key]
    if type(v)=='number'then return v end
    if type(v)=='table'and type(v[1])=='number'then return v[1]end
    for _,child in pairs(t)do local found=first_number(child,key,depth+1);if found then return found end end
  end
  local t=first_number(a,'cast_point',0)or first_number(a,'cast_time',0)or 0
  return math.max(0.2,t)
end
-- Active abilities of a hero package: schema 2 (abilities.lua) or schema 3 (v3.lua).
local function abilities_of(hero)
  local out={}
  local v2,v3=p.join(PACKAGES,hero,'abilities.lua'),p.join(PACKAGES,hero,'v3.lua')
  local file=p.is_file(v2)and v2 or p.is_file(v3)and v3
  if not file then return out end
  local ok,value=pcall(function()return dofile(file)({}).abilities end)
  if not ok or type(value)~='table'then return out end
  for _,a in ipairs(value)do
    local kind=a.ability_type or a.kind
    if kind~='passive'then
      local name=a.name or(a.text and a.text.zh_TW and a.text.zh_TW.name)
      out[#out+1]={id=a.id,action=a.action or a.slot,name=name,words=table.concat(flatten(a),' '):lower(),resolve=resolve_time(a)}
    end
  end
  table.sort(out,function(x,y)return (ORDER[x.action]or 9)<(ORDER[y.action]or 9)end)
  return out
end
local function has(a,...)for _,word in ipairs({...})do if a.words:find(word,1,true)then return true end end return false end
-- A motion for an ability without hand-written text, from what it does.
local function skill_motion(a,style)
  if style.skills[a.id]then return style.skills[a.id]end
  local t=a.targeting or{}
  if has(a,'dash')or has(a,'charge')or has(a,'leap')or has(a,'blink')or has(a,'teleport')then
    return 'lunges forward in a fast two-step charge with the weapon leading, plants the feet hard'
  elseif has(a,'summon')then return 'sweeps one arm forward and points, commanding unseen troops to advance'
  elseif has(a,'projectile')or has(a,'line')or t.kind=='unit'or t.kind=='point'then
    return style.class.attack and ('aims and '..style.class.attack:gsub('^%l',string.lower))
      or 'whips the weapon forward and sends a strike flying at a target straight ahead'
  elseif has(a,'aoe')then return 'raises the weapon and brings it down into the floor in front of the body with force'
  elseif has(a,'heal')or (t.team=='ally')then return 'turns slightly and raises an open hand toward an ally beside them, holding a calm blessing gesture'
  elseif has(a,'buff')or has(a,'stat')then return 'gives a short powerful battle cry with the chest open and the weapon raised'
  end
  return 'performs a short decisive casting gesture with the weapon and the free hand toward the front'
end

-- ---- slots --------------------------------------------------------------------------------------------------------------
-- Loops search their window inside [first, last] (last < 0 counts back from the clip end). Actions trim the still
-- lead-in and tail, then face the contact frame (OmBodyFacingTests: hips and chest within 16 degrees at the hit).
local SLOTS={
  -- 使用者 2026-11-25 動作組規格：idle 與 walk 都是 4 秒循環（30 fps 120 格）；巡檢 walk 定義為穩健快步／小跑，步幅約 Jog 的 85%。
  {slot='idle',seconds=10,loop={min=120,max=120,blend=12},first=15,last=-15},
  {slot='move',seconds=6,loop={min=120,max=120,blend=4},first=30,last=-15,face='clip'},
  {slot='attack',seconds=6,trim=true,contact=true,variant=1},
  {slot='attack_2',seconds=6,trim=true,contact=true,variant=2},
  {slot='attack_3',seconds=6,trim=true,contact=true,variant=3},
  {slot='critical',seconds=6,trim=true,contact=true,variant=1},
  {slot='critical_2',seconds=6,trim=true,contact=true,variant=2},
  {slot='critical_3',seconds=6,trim=true,contact=true,variant=3},
  {slot='cast',seconds=6,trim=true,contact=true},
  {slot='hit',seconds=6,trim=true},
  {slot='death',seconds=6,trim=true,hold=24},
}
local function person(style,slot)
  local noun=style.gender=='female'and'woman'or'man'
  local text=('%s %s in plain grey training clothes'):format(styles.BUILD[style.build]or styles.BUILD.athletic,noun)
  if style.class.prop then text=text..', holding '..style.class.prop end
  if style.persona then text=text..', moving like '..style.persona end
  text=(text:gsub('^%l',string.upper))..'.'
  if style.class.prop then
    local grip=styles.GRIP_OF[style.weapon]or'default'
    -- The run carries the prop (on the shoulder for a pole) instead of holding it in the fighting grip.
    local carry=slot=='move'and styles.RUN_CARRY[grip]
    text=text..' '..(carry or styles.GRIP[grip])..' '..styles.GLOVES
    -- The weapon's working side painted (styles.EDGE_BANDS, 使用者 2026-11-21).
    if styles.EDGE_BANDS and styles.EDGE_BANDS[grip]then text=text..' '..styles.EDGE_BANDS[grip]end
  end
  return text
end
-- 使用者 2026-11-11: 跑步還是不及格，少一點提示詞讓 Grok 自由發揮. The run gets a few plain sentences instead of the
-- leg-by-leg rules (those gave jumping jacks, a stiff walk and a stomping shuffle): who, what they carry, side view, the feel.
local function run_prompt(style)
  -- 使用者 2026-11-11: 用快走的方式拍五組我來選 -> picked B, a general's fast march (Honda: Fh_HondaTadakatsu_WalkB).
  local noun=style.gender=='female'and'woman'or'man'
  local text=('%s %s in plain grey training clothes'):format(styles.BUILD[style.build]or styles.BUILD.athletic,noun)
  if style.class.prop then text=text..', with '..style.class.prop..', gripped in the right hand, held low at the side with its tip forward'end
  local bands=style.class.prop and styles.EDGE_BANDS and styles.EDGE_BANDS[styles.GRIP_OF[style.weapon]or'default']
  return (text:gsub('^%l',string.upper))..'.'..(style.class.prop and(' '..styles.GLOVES)or'')..(bands and(' '..bands)or'')..' Seen from the side, walks from the left of the frame to the right. '
    ..'A brisk, fast walk, NOT a run: one foot always on the floor. The whole body stays in frame. '
    .."A general's fast march at the head of an army: heavy, determined steps, upright and commanding."
end
local function motion(slot,style,ability,variant,custom)
  local w=styles.WEIGHT[style.weight]
  local strike=style.class.prop and'with the weapon'or'with the fists'
  if slot=='idle'then
    -- A video game combat idle: the fighting stance every other clip starts from (its first frame is their first frame).
    local guard=styles.COMBAT_GUARD[styles.GRIP_OF[style.weapon]or'default']or styles.COMBAT_GUARD.default
    return 'Holds '..guard..' for the whole clip, like a fighting game character\'s idle: breathing hard, small tense weight '
      ..'shifts and a slight bounce, menacing and ready to strike; never takes a step and never turns. '..w.idle
  elseif slot=='move'then
    -- 使用者 2026-11-10: "running on the spot" came out as jumping jacks (legs spread and closed). A real run needs
    -- ground to cover: from the far back of a deep studio toward the camera, the legs spelled out front-and-back.
    -- 使用者 2026-11-10: 拍側面比較看得出來. Side-on: the person crosses a very wide studio from one side to the other.
    return 'Seen from the side in profile, a very wide studio, the camera far back so the whole run fits: starts at the '
      ..'left edge of the frame and runs across to the right, a real running stride: '
      ..'the legs swing forward and back one after the other like a runner, each knee coming forward in front, each foot '
      ..'landing in front of the body, the body leaning forward; the legs never spread out to the sides and never move '
      ..'together, NOT jumping jacks, NOT running on the spot. Keeps running in profile across the frame without stopping or turning, '
      ..'the whole body always in frame. It is '..(w.gait or styles.GAIT[style.gender])..'. '..(w.gait and''or w.run)
  end
  local grip=styles.GRIP_OF[style.weapon]or'default'
  local base=slot:gsub('_%d+$','')
  local text
  -- Attacks and criticals hit the wooden dummy of their first frame (DUMMY_TARGET), so the target is the dummy.
  local function at_dummy(t)
    return (t:gsub('an opponent straight ahead','the wooden training dummy in front'):gsub('an opponent','the wooden training dummy')
      :gsub('a target straight ahead','the wooden training dummy in front'):gsub('straight ahead','at the wooden training dummy'))
  end
  -- Empty-handed casters (styles caster) hit the dummy with a thrown spell, not a weapon.
  local dummy=style.class.prop and styles.DUMMY_TARGET or (styles.DUMMY_TARGET:gsub('the weapon visibly hits','the magic visibly hits'))
  -- Guns and bows shoot it (使用者 2026-11-15「雜賀根本沒有開槍」: the melee sentence had him club and kick the dummy).
  local action=w.action
  if grip=='gun'or grip=='bow'then dummy,action=styles.DUMMY_SHOT,styles.SHOT_ACTION end
  if base=='attack'then
    local v=variant or 1
    -- A hero's own three (styles.HEROES attacks, 2026-11-16 佐佐木方向卡：普攻是橫斬) before the grip's.
    local own=custom or style.attacks and style.attacks[v] or style.class.attack and v==1 and style.class.attack
    text='From the combat stance, '..at_dummy(own or (styles.ATTACKS[grip]or styles.ATTACKS.default)[v])
      ..', a big exaggerated basic attack. '..dummy..' '..action
  elseif base=='critical'then
    local v=variant or 1
    local own=custom or style.criticals and style.criticals[v] or style.class.critical and v==1 and style.class.critical
    text='From the combat stance, '..at_dummy(own or (styles.CRITICALS[grip]or styles.CRITICALS.default)[v])
      ..'. A critical hit: far more powerful, violent and exaggerated than a basic attack, like a fighting game super '
      ..'move, every muscle thrown into it. '..dummy..' '..action
  elseif slot=='cast'and custom then
    -- A status's own cast (styles EXTRA_SLOTS motion, 2026-11-17 變身大招 R 期間的施法片).
    text='From the combat stance, '..custom..'.'
  elseif slot=='cast'then
    text='From the combat stance, performs a sharp, dramatic spell-casting gesture: thrusts the free hand forward with '
      ..'force and channels power for a beat with the whole body tense and the stance wide.'
  elseif slot=='hit'then
    text='From the combat stance, is suddenly struck hard in the chest by an unseen blow: '..styles.HIT[style.weight]..'.'
  elseif slot=='death'then
    return 'From the combat stance, is struck by a fatal blow, reels back dramatically, '..(style.class.prop and 'lets the weapon fall, ' or '')..'drops to the '
      ..'knees and collapses onto the floor, then lies completely still until the end of the clip. Dramatic, exaggerated '
      ..'video game death. The clip starts in exactly the combat stance of the first frame.'
  else
    text='From the combat stance, '..skill_motion(ability,style)..'. '..w.action
  end
  return text..' '..styles.GAME_STYLE..' '..styles.ENDING
end

local function plan_of(hero)
  assert(hero and hero:match('^[a-z][a-z0-9_]*$'),'--hero required')
  assert(p.is_file(p.join(HEROES,hero,hero..'.fbx')),'no Tripo rig for '..hero)
  local style=styles_of(hero)
  local rows={}
  local function add(row,ability)
    local slot_camel=row.slot:gsub('^ability_[a-z]%d+_',''):gsub('^%l',string.upper):gsub('_(%w)',function(c)return c:upper()end)
    local out={slot=row.slot,name='Fh_'..camel(hero)..'_'..slot_camel,seconds=row.seconds,loop=row.loop,trim=row.trim,
      contact=row.contact,hold=row.hold,first=row.first,last=row.last,face=row.face,
      ability=ability and ability.id,ability_name=ability and ability.name,
      variant=row.variant,from_idle=row.slot~='idle'and row.slot~='move'or nil,
      dummy=(row.base or row.slot:match('^attack')or row.slot:match('^critical'))and true or nil,
      -- The run's left hand leaves the weapon (carried on the shoulder): no two-handed grip fix on it.
      one_hand=row.slot=='move'and styles.RUN_CARRY[styles.GRIP_OF[style.weapon]or'default']and true or nil,
      prompt=row.slot=='move'and run_prompt(style)or(person(style,row.slot)..' '..motion(row.base or row.slot,style,ability,row.variant,row.motion))}
    out.retime=styles.RETIME[row.base or row.slot:match('^(%a+)')]
    if ability and ability.resolve then out.retime=('%.2f:%.2f'):format(ability.resolve+0.9,ability.resolve)end
    -- A skill whose strike follows its effect, not the cast point (styles skill_retime, total:strike seconds).
    if ability and style.skill_retime[ability.id]then out.retime=style.skill_retime[ability.id]end
    local window=ability and style.skill_window[ability.id]
    if window then out.first,out.last=window.first,window.last end
    -- Any slot's own capture window (styles.SLOT_WINDOW): a shot that barely moves after a big wind-up (雜賀 critical 2026-11-18).
    local sw=(styles.SLOT_WINDOW[hero]or{})[row.slot]
    if sw then out.first,out.last=sw.first,sw.last end
    rows[#rows+1]=out
  end
  for _,row in ipairs(SLOTS)do add(row)end
  -- A status's own attacks (styles.EXTRA_SLOTS): timed and faced as their base slot.
  for _,x in ipairs(styles.EXTRA_SLOTS[hero]or{})do
    local w=(styles.EXTRA_WINDOW[hero]or{})[x.slot]or{}
    if x.loop then add({slot=x.slot,base=x.base,motion=x.motion,seconds=6,loop=x.loop,first=x.first,last=x.last})
    else add({slot=x.slot,base=x.base,motion=x.motion,seconds=6,trim=true,contact=true,variant=1,first=w.first,last=w.last})end
    -- from: the slot reuses another slot's video (copied under its own name before run), no Grok.
    if x.from then rows[#rows].from=x.from end
    if x.start_pose==false then rows[#rows].start_pose=false end
  end
  for _,a in ipairs(abilities_of(hero))do
    add({slot='ability_'..a.id,seconds=6,trim=true,contact=true},a)
  end
  return {schema='omoba.flowhmr-hero-set.v1',hero=hero,style={gender=style.gender,build=style.build,weapon=style.weapon,
    weight=style.weight,hand=style.class.hand,persona=style.persona,notes=style.notes,source=style.source},slots=rows}
end

local function set_dir(hero)local d=p.join(WORK,'sets',hero);p.mkdir_p(d);return d end

local function write_plan(plan)
  local d=set_dir(plan.hero)
  j.write(p.join(d,'plan.json'),plan,true)
  local lines={'# '..plan.hero..' FlowHMR 動作組 prompt','',
    ('- 性別 %s、體格 %s、武器 %s（%s）'):format(plan.style.gender,plan.style.build,plan.style.weapon,plan.style.weight),
    '- 人設：'..tostring(plan.style.persona or'（未填）')}
  for _,n in ipairs(plan.style.notes)do lines[#lines+1]='- 待確認：'..n end
  lines[#lines+1]=''
  lines[#lines+1]='| 槽 | 片段 | 秒 | 處理 | prompt |';lines[#lines+1]='|---|---|---|---|---|'
  for _,row in ipairs(plan.slots)do
    local how=row.loop and('循環 '..row.loop.min..'–'..row.loop.max..' 幀')or row.trim and'裁切'..(row.contact and'＋接觸幀朝向'or'')or''
    lines[#lines+1]=('| %s%s | %s | %d | %s | %s |'):format(row.slot,row.ability_name and(' '..row.ability_name)or'',row.name,row.seconds,how,row.prompt)
  end
  p.write(p.join(d,'prompts.md'),table.concat(lines,'\n')..'\n',true)
  return d
end

-- ---- quality gates --------------------------------------------------------------------------------------------------------
-- fail: the clip is not usable as is; warn: look at it in the demo. Thresholds from the 2026-11-10 Honda run.
local function gates(row,bake,retarget)
  local out={}
  local function check(level,ok,msg)if not ok then out[#out+1]={level=level,msg=msg}end end
  if not bake then return {{level='fail',msg='no bake'}}end
  local q=bake.qc or{}
  check('fail',retarget==true,'retarget did not pass')
  check('fail',(q.jitter_max_deg or 99)<=30,('jitter spike %.1f deg/frame^2'):format(q.jitter_max_deg or -1))
  check('warn',(q.jitter_p95_deg or 99)<=3,('jittery: p95 %.1f deg/frame^2'):format(q.jitter_p95_deg or -1))
  check('warn',(q.lowest_foot_cm or 0)>=-6,('a foot goes %.1f cm under the floor'):format(q.lowest_foot_cm or 0))
  if row.loop then
    check('fail',bake.loop~=nil,'no loop window')
    check('warn',(q.loop_wrap_cm or 99)<=(q.loop_step_p95_cm or 0)*2+1.5,('loop wrap jumps %.1f cm (typical step %.1f)'):format(q.loop_wrap_cm or -1,q.loop_step_p95_cm or -1))
  end
  if row.slot=='idle'then
    check('warn',(q.foot_skate_cm_s or 0)<=10,('idle feet slide %.1f cm/s'):format(q.foot_skate_cm_s or 0))
    check('warn',(q.motion_deg or 0)>=2,'idle is frozen')
    check('warn',(q.pelvis_range_cm or 0)<=8,('idle bobs %.1f cm'):format(q.pelvis_range_cm or 0))
  elseif row.slot=='move'then
    -- A walk again (使用者 2026-11-11): one full stride pair is about a second; no flight phase to check.
    check('fail',(bake.loop and bake.loop.frames or 0)>=24,'walk cycle shorter than 0.8 s')
  elseif row.slot=='death'then
    check('fail',(q.head_end_cm or 999)<=60,('ends with the head %.0f cm up, not on the floor'):format(q.head_end_cm or -1))
  else
    check('fail',(q.motion_deg or 0)>=20,('barely moves (%.0f deg)'):format(q.motion_deg or 0))
    if row.contact then check('warn',(q.hand_peak_cm_s or 0)>=150,('weak strike: hand peak %.0f cm/s'):format(q.hand_peak_cm_s or 0))end
    check('warn',(q.seconds or 0)<=4.0,('long for a %s: %.1f s'):format(row.slot,q.seconds or 0))
  end
  return out
end

-- ---- steps ----------------------------------------------------------------------------------------------------------------
local function clip(args,log)
  local result=r.run(LUA,{CLIP,table.unpack(args)},{cwd=b.root,check=false})
  local text=(result.stdout or'')..(result.stderr or'')
  if log then local f=assert(io.open(log,'ab'));f:write('\n$ flowhmr_clip '..table.concat(args,' ')..'\n',text);f:close()end
  return result.exit_code==0,text
end
local function newer(a,b_)return p.is_file(a)and p.is_file(b_)and p.attributes(a).modification>=p.attributes(b_).modification end
local function bake_args(row,plan,face_frame,turn,smooth)
  local args={'bake','--name',row.name,'--root-motion','inplace','--hand',plan.style.hand}
  local function add(k,v)if v~=nil then args[#args+1]=k;args[#args+1]=tostring(v)end end
  add('--first',row.first);add('--last',row.last)
  if row.loop then args[#args+1]='--loop';add('--loop-min',row.loop.min);add('--loop-max',row.loop.max);add('--blend',row.loop.blend)end
  -- styles.NO_TRIM: a slot whose blow barely moves after a big wind-up keeps its whole window (雜賀 R 三段 2026-11-18: the trim
  -- kept only the raise and cut the three shots).
  if row.trim and not(styles.NO_TRIM[plan.hero]or{})[row.slot]then args[#args+1]='--trim';add('--hold',row.hold)end
  -- RETIME_SLOT false: the slot keeps the capture's own speed, no --retime at all (雜賀 critical_2 即夢重拍 2026-11-21: the
  -- take's window 22-82 already lands the shot at 0.9 s of 2.0 s).
  local retime_=(styles.RETIME_SLOT[plan.hero]or{})[row.slot]
  if retime_~=false then add('--retime',retime_ or row.retime)end
  add('--retime-windup',(styles.RETIME_WINDUP[plan.hero]or{})[row.slot])
  add('--retime-key',(styles.STRIKE_FRAME[plan.hero]or{})[row.slot])
  local speed=styles.SPEED[row.slot]or(row.ability and styles.SPEED.ability)or 1.0
  if math.abs(speed-1.0)>1e-6 then add('--speed',speed)end
  -- Every slot keeps its feet on the floor. Actions end after the follow-through (the game blends 0.2 s back to idle,
  -- 使用者 2026-11-10) and start from the combat idle's pose: the first frames ease from the idle loop's first frame.
  args[#args+1]='--ground'
  -- start_pose=false (styles EXTRA_SLOTS): a stance of its own (雜賀 狙擊 kneeling) never eases in from the standing idle,
  -- or every shot starts standing (2026-11-15 特效驗收).
  -- A made-standing take (styles.STAND) never eases in from the idle either: 阿市's idle is the wide fighting stance, and
  -- her standing attacks opened in that squat for 0.3 s (acceptance-oichi-r10 嚴 1). The game blends clips itself now.
  local blend_=(styles.START_BLEND[plan.hero]or{})[row.slot]
  if row.from_idle and plan.idle_start and row.start_pose~=false and blend_~=false and not(styles.STAND[plan.hero]or{})[row.slot]then add('--start-pose',plan.idle_start);add('--start-blend',blend_ or 8)end
  -- Capture jitter (hit and rouse p95 3.7-3.9 on Honda round 2): sigma 1 frame takes it under 3 and keeps the blow.
  -- The run loop too (Honda run p95 5.5): the smoothing wraps around the loop's seam, so start and end still meet.
  if row.trim or row.slot=='move'then add('--smooth',smooth or 1.0)end
  if face_frame then
    add('--face-frame',face_frame)
    -- Pole weapons strike along the pole, from a side-on stance: face the pole, not the hips (Honda round 2).
    if styles.FACE_POLE[plan.style.weapon]then args[#args+1]='--face-weapon'
    -- Every other weapon (and bare hands): the shoulders-to-striking-hand line onto the front at the contact; the dummy
    -- stands beside the person in the video, so the hips alone strike sideways (2026-11-11 trial heroes).
    -- A bow shoots along the bow arm: the drawing hand sits at the cheek, so the shoulders-to-it line ran sideways and turned
    -- 玉子 60-90 degrees off her target (acceptance-tamako-r4g 嚴 3). The bow hand onto the front instead.
    else add('--face-strike',(plan.style.weapon=='bow'or plan.style.weapon=='short_bow')and'l'or plan.style.hand or'r')end
  else add('--face',row.face)end
  if turn then add('--face-turn',('%.1f'):format(turn))end
  return args
end

-- Pole weapons: the turn that puts the shown pole on the front (使用者 2026-11-11 本多面向錯誤). Grok films the person
-- facing the camera with the dummy at the side, so a spear held at the dummy runs 45-70 degrees off the hips the bake
-- faces (OmBodyFacingTests on Honda: idle 48, attack 63, critical 70). Measured on the retargeted clip's per-key pole
-- (scripts/flowhmr_ue_retarget.py two_hand_lines, tip-wise, hero component space with the front on +Y): around the hit
-- (attacks and criticals: impact + 0.2 s, the game's contact; abilities: the retimed strike at the server's
-- resolution), over the first second of a cast (CastClipSeconds), or the whole clip. Degrees for --face-turn (+ turns
-- the pole toward the front by that much), and whether the tip pointed backward there (then only the line is turned).
local function pole_turn(row,plan)
  local rj=p.join(WORK,'retargeted',row.name..'-'..plan.hero..'.json')
  local lines=p.is_file(rj)and j.read(rj).two_hand_lines
  if type(lines)~='table'or #lines==0 then return nil end
  local bake=j.read(p.join(WORK,'baked',row.name..'.json'))
  local rt=type(bake.retime)=='table'and type(bake.retime.impact_s)=='number'and bake.retime or nil
  local a,b=1,#lines
  if rt then
    local hit=row.slot:match('^attack')or row.slot:match('^critical')
    local k=math.floor((rt.impact_s+(hit and 0.2 or 0))*FPS+0.5)+1
    a,b=math.max(1,k-3),math.min(#lines,k+3)
  elseif row.slot=='cast'then b=math.min(#lines,FPS+1)end
  local function wrap(d)return (d+180)%360-180 end
  local angles,s2,c2={},0,0
  for i=a,b do
    local v=lines[i];local d=wrap(math.deg(math.atan(v[2],v[1]))-90)
    angles[#angles+1]=d;s2=s2+math.sin(math.rad(2*d));c2=c2+math.cos(math.rad(2*d))
  end
  -- The line's axis (doubled-angle mean), then the sense most keys hold: one flipped key does not swing it.
  local axis=math.deg(math.atan(s2,c2))/2
  local ahead=0;for _,d in ipairs(angles)do if math.cos(math.rad(d-axis))>0 then ahead=ahead+1 end end
  local at=wrap(ahead*2>=#angles and axis or axis+180)
  local back=math.abs(at)>100
  if back then at=wrap(at+180)end
  return at,back
end

local function selected(plan)
  local want=list(options['--slots'])
  local rows={}
  for _,row in ipairs(plan.slots)do if not options['--slots']or want[row.slot]or want[row.name]then rows[#rows+1]=row end end
  assert(#rows>0,'no slot matches --slots '..tostring(options['--slots']))
  return rows
end
local function load_status(hero)
  local file=p.join(set_dir(hero),'status.json')
  return p.is_file(file)and j.read(file)or{schema='omoba.flowhmr-hero-set-status.v1',hero=hero,slots={}},file
end

-- The combat idle's first video frame: every other clip's video starts from it (grok_video.lua --first-frame), so the
-- same person stands in the same stance; and its loop's first capture frame, the pose their bakes start from.
local function idle_refs(plan)
  local idle
  for _,row in ipairs(plan.slots)do if row.slot=='idle'then idle=row end end
  if not idle then return end
  local video=p.join(WORK,'videos',idle.name..'.mp4')
  local still=p.join(set_dir(plan.hero),'idle-first-frame.png')
  if p.is_file(video)and not newer(still,video)then
    local res=r.run(PYTHON,{'-I','-c','import sys,cv2;c=cv2.VideoCapture(sys.argv[1]);ok,f=c.read();assert ok;cv2.imwrite(sys.argv[2],f)',video,still},{check=false})
    assert(res.exit_code==0 and p.is_file(still),'could not read the idle video\'s first frame: '..tostring(res.stderr))
  end
  plan.idle_still=p.is_file(still)and still or nil
  -- The same frame with a wooden dummy in front, for attacks and criticals: one image_edit per idle (kept while newer).
  local dummy=p.join(set_dir(plan.hero),'dummy-first-frame.png')
  if plan.idle_still and not newer(dummy,still)then
    local res=r.run(LUA,{p.join(b.root,'scripts/grok_video.lua'),'--edit-image',still,'--out',dummy,'--prompt',styles.DUMMY_EDIT},{cwd=b.root,check=false})
    assert(res.exit_code==0 and p.is_file(dummy),'could not add the training dummy: '..tostring(res.stdout)..tostring(res.stderr))
  end
  plan.dummy_still=p.is_file(dummy)and dummy or nil
  -- --front-dummy: the dummy between the person and the camera (styles.DUMMY_FRONT_EDIT), one image_edit per idle.
  local wants=false
  if options['--front-dummy']then for _,row in ipairs(selected(plan))do wants=wants or row.dummy==true end end
  if wants then
    local front=p.join(set_dir(plan.hero),'dummy-front-first-frame.png')
    if plan.idle_still and not newer(front,still)then
      local res=r.run(LUA,{p.join(b.root,'scripts/grok_video.lua'),'--edit-image',still,'--out',front,'--prompt',styles.DUMMY_FRONT_EDIT},{cwd=b.root,check=false})
      assert(res.exit_code==0 and p.is_file(front),'could not add the front dummy: '..tostring(res.stdout)..tostring(res.stderr))
    end
    plan.dummy_front=p.is_file(front)and front or nil
  end
  local report=p.join(WORK,'baked',idle.name..'.json')
  local npz=p.join(WORK,'motions',idle.name..'.npz')
  if p.is_file(report)and p.is_file(npz)and newer(report,npz)then
    local loop=j.read(report).loop
    plan.idle_start=npz..'@'..tostring(loop and loop.start or 0)
  else plan.idle_start=nil end
end

local function run(plan)
  local status,status_file=load_status(plan.hero)
  local regenerate=list(options['--regenerate'])
  if regenerate.all then for _,row in ipairs(plan.slots)do regenerate[row.slot]=true end end
  idle_refs(plan)
  local wait=options['--wait-live-lock']or'3600'
  local log_dir=p.join(set_dir(plan.hero),'logs');p.mkdir_p(log_dir)
  for _,row in ipairs(selected(plan))do
    local log=p.join(log_dir,row.name..'.log')
    -- The prompt the video was made from: a kept video keeps the prompt recorded with it, not today's plan.
    local previous=status.slots[row.slot]
    local kept=not regenerate[row.slot]and p.is_file(p.join(WORK,'videos',row.name..'.mp4'))
    local st={slot=row.slot,name=row.name,prompt=kept and previous and previous.prompt or row.prompt,steps={}}
    status.slots[row.slot]=st
    local function step(label,ok,text)
      st.steps[#st.steps+1]={step=label,ok=ok}
      j.write(status_file,status,true)
      if not ok then st.error=label..': '..tostring(text):sub(-600);j.write(status_file,status,true)end
      return ok
    end
    print(('== %s %s'):format(plan.hero,row.slot))
    local video=p.join(WORK,'videos',row.name..'.mp4')
    -- from (styles EXTRA_SLOTS): the slot reuses another slot's video, never Grok. Copied here (2026-11-16: a missing copy
    -- went to Grok and spent a video on 雜賀 stage_idle).
    if row.from and not p.is_file(video)then
      local source
      for _,other in ipairs(plan.slots)do if other.slot==row.from then source=p.join(WORK,'videos',other.name..'.mp4')end end
      assert(source and p.is_file(source),row.slot..' reuses '..row.from..'\'s video, which is missing: no Grok for a from slot')
      p.write(video,p.read(source,true),false,true)
    end
    if row.from and regenerate[row.slot]then error(row.slot..' reuses '..row.from..'\'s video: regenerate that slot instead',0)end
    if regenerate[row.slot]or not p.is_file(video)then
      -- --front-dummy re-shoots face the camera: the blow toward it, the body squared up (styles.FACE_FRONT).
      local prompt=options['--front-dummy']and(row.prompt..' '..styles.FACE_FRONT)or row.prompt
      st.prompt=prompt;st.front_dummy=options['--front-dummy']and true or nil
      local args={'video','--name',row.name,'--prompt',prompt,'--seconds',tostring(row.seconds)}
      if row.from_idle then
        assert(plan.idle_still,'make the idle first: every action starts from its first frame')
        args[#args+1]='--first-frame'
        args[#args+1]=row.dummy and(options['--front-dummy']and assert(plan.dummy_front,'no front dummy frame')
          or assert(plan.dummy_still,'no training dummy frame'))or plan.idle_still
      end
      local ok,text=clip(args,log)
      -- Grok refusing (ZDR, sign-in, quota) would refuse the next slot too: stop the set, spend nothing more.
      if not step('video',ok,text)then j.write(status_file,status,true);error('Grok video failed for '..row.slot..'; set stopped (see '..log..')',0)end
    end
    local npz=p.join(WORK,'motions',row.name..'.npz')
    local ok,text=true,''
    if not newer(npz,video)then ok,text=clip({'infer','--name',row.name,'--static-camera','--wait-live-lock',wait},log)end
    -- A draw without its release (styles.RELEASE): append one before baking; the script skips an npz it already did.
    local release=(styles.RELEASE[plan.hero]or{})[row.slot]
    if ok and release then
      local res=r.run(PYTHON,{'-I',p.join(b.root,'scripts/flowhmr_synth_release.py'),'--npz',npz,'--at',tostring(type(release)=='table'and release[1]or release),
        type(release)=='table'and release.mirror and'--mirror'or nil},{cwd=b.root,check=false})
      ok,text=res.exit_code==0,tostring(res.stdout)..tostring(res.stderr)
    end
    -- A take whose stance is wrong for the move (styles.STAND): straight standing legs under its upper body.
    if ok and (styles.STAND[plan.hero]or{})[row.slot]then
      local res=r.run(PYTHON,{'-I',p.join(b.root,'scripts/flowhmr_synth_stand.py'),'--npz',npz},{cwd=b.root,check=false})
      ok,text=res.exit_code==0,tostring(res.stdout)..tostring(res.stderr)
    end
    -- A gun capture whose shots barely move (styles.RECOIL): lay a recoil over each shot frame.
    local recoil=(styles.RECOIL[plan.hero]or{})[row.slot]
    if ok and recoil then
      local cmd={'-I',p.join(b.root,'scripts/flowhmr_synth_recoil.py'),'--npz',npz,'--deg',tostring(recoil.deg or 12)}
      for _,at in ipairs(recoil)do cmd[#cmd+1]='--at';cmd[#cmd+1]=tostring(at)end
      local res=r.run(PYTHON,cmd,{cwd=b.root,check=false})
      ok,text=res.exit_code==0,tostring(res.stdout)..tostring(res.stderr)
    end
    if step('infer',ok,text)then
      ok,text=clip(bake_args(row,plan),log)
      local face_frame
      -- Degrees on top of --face-strike where the game's measure disagrees with the bake's (styles.STRIKE_TURN_TRIM).
      local strike_trim=not styles.FACE_POLE[plan.style.weapon]and(styles.STRIKE_TURN_TRIM[plan.hero]or{})[row.slot]or nil
      st.strike_trim=strike_trim
      -- A slot's face frame given by hand (styles.FACE_FRAME_SLOT, capture frames): the contact found below is a frame off
      -- where the accepted take was faced (雜賀 critical_2 即夢重拍 2026-11-21: 55, the found contact 56).
      local given_face=((styles.FACE_FRAME_SLOT or{})[plan.hero]or{})[row.slot]
      if ok and given_face then face_frame=given_face;ok,text=clip(bake_args(row,plan,face_frame,strike_trim),log)
      elseif ok and row.contact then
        -- Face the clip where the blow lands: the contact frame in source frames.
        local report=j.read(p.join(WORK,'baked',row.name..'.json'))
        local contact=report.qc and report.qc.suggest_contact_s
        -- A sped-up clip: contact frames map back through the resample (source_first + frame * source_step).
        local first,stride=report.first or 0,1
        if report.speed and type(report.speed.source_step)=='number' then first,stride=report.speed.source_first,report.speed.source_step end
        local source=contact and first+contact*FPS*stride
        -- JSON null reads back as a non-nil sentinel: only a real retime table counts (2026-11-11 trial: cast crashed).
        local rt=type(report.retime)=='table'and type(report.retime.impact_s)=='number'and report.retime or nil
        -- A retimed clip faces where the game lands the blow, not where the hand speed suggests it (2026-11-11 trial:
        -- Date's attack faced 0.38 s, the game's contact is 0.65): attacks and criticals at impact + 0.2 s
        -- (MeleeHitAfterWindupSeconds), skills at the retimed strike (the server's resolution).
        -- Not for pole heroes: their pole_turn measures the shown tip at the game's contact afterwards, and moving their
        -- face frame there swung Honda's attack 3 onto its butt end (--face-weapon on hands 29 cm apart).
        if rt and not styles.FACE_POLE[plan.style.weapon]then contact=rt.impact_s+((row.slot:match('^attack')or row.slot:match('^critical'))and 0.2 or 0)end
        if contact and rt then
          -- A retimed clip: the strike's wind-up and follow-through were warped apart (flowhmr_to_library --retime).
          local c,kf,last_=contact*FPS,rt.impact_s*FPS,report.frames-1
          source=c<=kf and rt.source[1]+(rt.source_key-rt.source[1])*c/kf
            or rt.source_key+(rt.source[2]-rt.source_key)*(c-kf)/(last_-kf)
        end
        if contact then face_frame=math.floor(source+0.5);ok,text=clip(bake_args(row,plan,face_frame,strike_trim),log)end
      end
      -- One frame snapping past the jitter gate (Kashin soul sever 2026-11-11: 32.5 deg/frame^2 at sigma 1): sigma 2.
      local smooth
      if ok and row.trim then
        local q=(j.read(p.join(WORK,'baked',row.name..'.json'))or{}).qc
        if type(q)=='table'and type(q.jitter_max_deg)=='number'and q.jitter_max_deg>30 then
          smooth=2.0;ok,text=clip(bake_args(row,plan,face_frame,strike_trim,smooth),log)
          st.smooth=smooth
        end
      end
      if step('bake',ok,text)then
        ok,text=clip({'verify-ue','--clips',row.name},log)
        if step('verify-ue',ok,text)then
          ok,text=clip({'retarget','--name',row.name,'--hero',plan.hero,row.one_hand and'--one-hand'or nil},log)
          step('retarget',ok,text)
          st.retarget=ok
          -- A pole hero: turn the clip so the shown pole is on the front (pole_turn), bake and retarget once more. A hit
          -- and a death take the idle's turn: they start from its stance and have no blow of their own to aim.
          if ok and styles.FACE_POLE[plan.style.weapon]and not row.one_hand then
            local turn,back
            if row.slot=='hit'or row.slot=='death'then
              local idle=status.slots.idle
              turn=idle and type(idle.face_turn)=='table'and type(idle.face_turn.deg)=='number'and idle.face_turn.deg or nil
            else
              turn,back=pole_turn(row,plan)
              local trim=(styles.POLE_TURN_TRIM[plan.hero]or{})[row.slot]
              if turn and trim then turn=turn+trim end
            end
            st.face_turn={deg=turn,tip_back=back or nil}
            if turn and math.abs(turn)>8 then
              ok,text=clip(bake_args(row,plan,face_frame,turn,smooth),log)
              if step('face-turn bake',ok,text)then
                ok,text=clip({'verify-ue','--clips',row.name},log)
                if step('face-turn verify-ue',ok,text)then
                  ok,text=clip({'retarget','--name',row.name,'--hero',plan.hero},log)
                  step('face-turn retarget',ok,text)
                  st.retarget=ok
                  local after=ok and row.slot~='hit'and row.slot~='death'and pole_turn(row,plan)or nil
                  st.face_turn.after_deg=after
                end
              end
            end
          end
        end
      end
    end
    local bake_file=p.join(WORK,'baked',row.name..'.json')
    st.bake=p.is_file(bake_file)and j.read(bake_file)or nil
    st.gates=gates(row,st.bake,st.retarget)
    j.write(status_file,status,true)
    -- A fresh idle is what the next slots start from (its first frame and its loop's first pose).
    if row.slot=='idle'then idle_refs(plan)end
    local fails=0;for _,g in ipairs(st.gates)do if g.level=='fail'then fails=fails+1 end end
    print(('   %s: %s, %d gate(s) failed, %d warning(s)'):format(row.slot,st.error and('stopped at '..st.error:match('^[^:]+'))or'done',fails,#st.gates-fails))
  end
  -- Not a pole hero: the idle, hit and death have no blow to aim, so they take the mean turn the attacks and criticals
  -- took onto their strikes (--face-strike), to stand the way those start. Baked once more after the actions.
  if not styles.FACE_POLE[plan.style.weapon]then
    local sx,cx,n=0,0,0
    for slot,st in pairs(status.slots)do
      local fs=(slot:match('^attack')or slot:match('^critical'))and type(st.bake)=='table'and type(st.bake.face_strike)=='table'and st.bake.face_strike
      if fs and fs.used==true and type(fs.turned_deg)=='number'then sx=sx+math.sin(math.rad(fs.turned_deg));cx=cx+math.cos(math.rad(fs.turned_deg));n=n+1 end
    end
    local turn=n>0 and math.deg(math.atan(sx,cx))or nil
    for _,row in ipairs(selected(plan))do
      local st=status.slots[row.slot]
      if(row.slot=='idle'or row.slot=='hit'or row.slot=='death')and st and st.retarget then
        st.face_turn={deg=turn,from=n}
        if turn and math.abs(turn)>8 then
          local log=p.join(log_dir,row.name..'.log')
          local ok,text=clip(bake_args(row,plan,nil,turn,type(st.smooth)=='number'and st.smooth or nil),log)
          ok=ok and clip({'verify-ue','--clips',row.name},log)
          if ok then ok,text=clip({'retarget','--name',row.name,'--hero',plan.hero},log)end
          st.retarget=ok;if not ok then st.error='face-turn: '..tostring(text):sub(-600)end
          local bake_file=p.join(WORK,'baked',row.name..'.json')
          st.bake=p.is_file(bake_file)and j.read(bake_file)or nil
          st.gates=gates(row,st.bake,st.retarget)
          print(('   %s: turned %+.0f deg (the mean of %d strikes)%s'):format(row.slot,turn,n,ok and''or', FAILED'))
        end
        j.write(status_file,status,true)
      end
    end
    if turn and options['--slots']==nil then idle_refs(plan)end
  end
  return status
end

local function qc_report(plan)
  local status=load_status(plan.hero)
  local lines={'# '..plan.hero..' 動作組品質檢查','','| 槽 | 片段 | 秒 | 結果 | 抖動 p95 | 腳滑 cm/s | 建議 impact／contact | 問題 |','|---|---|---|---|---|---|---|---|'}
  local all_ok=true
  for _,row in ipairs(plan.slots)do
    local st=status.slots[row.slot]
    if st then
      st.gates=gates(row,st.bake,st.retarget)
      local q=st.bake and st.bake.qc or{}
      local fails,msgs=0,{}
      for _,g in ipairs(st.gates)do msgs[#msgs+1]=(g.level=='fail'and'✗ 'or'△ ')..g.msg;if g.level=='fail'then fails=fails+1 end end
      all_ok=all_ok and fails==0
      lines[#lines+1]=('| %s | %s | %.2f | %s | %s | %s | %s | %s |'):format(row.slot,row.name,q.seconds or 0,
        fails>0 and'不通過'or(#msgs>0 and'通過（有提醒）'or'通過'),tostring(q.jitter_p95_deg or'-'),tostring(q.foot_skate_cm_s or'-'),
        row.contact and(('%.2f／%.2f'):format(q.suggest_impact_s or -1,q.suggest_contact_s or -1))or'-',table.concat(msgs,'；'))
    else
      lines[#lines+1]=('| %s | %s | - | 未跑 | | | | |'):format(row.slot,row.name);all_ok=false
    end
  end
  local file=p.join(set_dir(plan.hero),'qc.md');p.write(file,table.concat(lines,'\n')..'\n',true)
  print(table.concat(lines,'\n'));print('flowhmr hero set qc: '..file)
  return all_ok
end

local function demo(plan)
  local status=load_status(plan.hero)
  local wait=options['--wait-live-lock']or'3600'
  local d=set_dir(plan.hero);local log=p.join(d,'logs','demo.log');p.mkdir_p(p.parent(log))
  local manifest={hero=plan.hero,style=plan.style,slots={}}
  local missing={}
  for _,row in ipairs(selected(plan))do
    local st=status.slots[row.slot]
    if st and st.retarget then
      local out=p.join(WORK,'demo',row.name..'-'..plan.hero..'.mp4')
      local ok,text=true,''
      if options['--rerender']or not newer(out,p.join(WORK,'retargeted',row.name..'-'..plan.hero..'.json'))then
        ok,text=clip({'demo','--name',row.name,'--hero',plan.hero,'--wait-live-lock',wait,
          '--playback',tostring(options['--playback']or styles.DEMO_PLAYBACK_SLOT[row.slot]or styles.DEMO_PLAYBACK)},log)
      end
      if ok then
        local q=st.bake.qc or{}
        local fails={};for _,g in ipairs(gates(row,st.bake,st.retarget))do fails[#fails+1]=(g.level=='fail'and'FAIL 'or'warn ')..g.msg end
        manifest.slots[#manifest.slots+1]={slot=row.slot,label=(row.slot:gsub('^ability_','skill ')),
          name=row.name,video=out,frames=p.join(WORK,'movie',row.name..'-'..plan.hero),loop=row.loop~=nil,seconds=q.seconds,
          prompt=st.prompt or row.prompt,gates=fails}
      else print('flowhmr hero set demo: '..row.slot..' failed: '..text:sub(-400));missing[#missing+1]=row.slot end
    end
  end
  assert(#manifest.slots>0,'nothing to show: run first')
  local file=p.join(d,'demo-manifest.json');j.write(file,manifest,true)
  local out,sheet=p.join(d,plan.hero..'-set.mp4'),p.join(d,plan.hero..'-sheet.png')
  local result=r.run(PYTHON,{'-I',p.join(b.root,'scripts/flowhmr_set_demo.py'),'--manifest',file,'--out',out,'--sheet',sheet},{cwd=b.root,check=false})
  io.write(result.stdout or'');assert(result.exit_code==0,'set demo compose failed:\n'..tostring(result.stderr):sub(-1200))
  print('flowhmr hero set demo: '..out);print('flowhmr hero set sheet: '..sheet)
  -- 2026-11-11: six slots failed and the set video quietly left them out. A partial set is an error.
  assert(#missing==0,'set demo is missing '..#missing..' slot(s): '..table.concat(missing,', '))
end

if command=='plan'then
  local plan=plan_of(options['--hero']);local d=write_plan(plan)
  print(p.read(p.join(d,'prompts.md')))
elseif command=='run'then
  local plan=plan_of(options['--hero']);write_plan(plan);run(plan);qc_report(plan)
elseif command=='qc'then
  os.exit(qc_report(plan_of(options['--hero']))and 0 or 1)
elseif command=='demo'then
  demo(plan_of(options['--hero']))
elseif command=='prompts'then
  -- Dry run over the whole roster: every hero's plan and prompts into one review list, no Grok, no GPU.
  local heroes={}
  for hero in require('lfs').dir(HEROES)do
    if hero:match('^[a-z]')and not styles.NOT_HEROES[hero]and p.is_file(p.join(HEROES,hero,hero..'.fbx'))then heroes[#heroes+1]=hero end
  end
  table.sort(heroes)
  local out=p.absolute(options['--out']or p.join(WORK,'sets','prompts-all.md'),b.root)
  local summary={'# FlowHMR 全角色 prompt 審閱清單（dry-run，未送 Grok）','',
    '產生：`tools\\lua\\lua.exe scripts\\flowhmr_hero_set.lua prompts`。風格資料：`scripts/flowhmr_styles.lua`。','',
    '| 英雄 | 性別 | 體格 | 武器（重量） | 雙手 | 槽數 | 來源 | 待確認 |','|---|---|---|---|---|---|---|---|'}
  local detail={}
  local slots,missing_grip=0,0
  for _,hero in ipairs(heroes)do
    local plan=plan_of(hero);write_plan(plan)
    local st=plan.style
    local reviews={}
    for _,n in ipairs(st.notes)do reviews[#reviews+1]=n end
    summary[#summary+1]=('| %s | %s | %s | %s（%s） | %s | %d | %s | %s |'):format(hero,st.gender,st.build,st.weapon,st.weight,
      st.hand=='both'and st.weapon~='dual_pistol'and'是'or'', #plan.slots,st.source or'',table.concat(reviews,'；'))
    detail[#detail+1]='';detail[#detail+1]='## '..hero;detail[#detail+1]=''
    detail[#detail+1]='人設：'..tostring(st.persona or'（未填）');detail[#detail+1]=''
    for _,row in ipairs(plan.slots)do
      slots=slots+1
      local has_prop=styles.WEAPONS[st.weapon].prop~=nil
      if has_prop and not row.prompt:find('Grip rule:',1,true)then missing_grip=missing_grip+1 end
      detail[#detail+1]=('- **%s**%s（%d 秒，加速 ×%s）：%s'):format(row.slot,row.ability_name and(' '..row.ability_name)or'',row.seconds,
        tostring(styles.SPEED[row.slot]or(row.ability and styles.SPEED.ability)or 1),row.prompt)
    end
  end
  summary[#summary+1]=''
  summary[#summary+1]=('共 %d 位英雄、%d 段影片；有道具的 prompt 全部帶握法規則：%s（缺 %d 段）。'):format(#heroes,slots,
    missing_grip==0 and'是'or'否',missing_grip)
  p.mkdir_p(p.parent(out));p.write(out,table.concat(summary,'\n')..'\n'..table.concat(detail,'\n')..'\n',true)
  print(('flowhmr hero set prompts: %d heroes, %d clips, grip rule missing in %d -> %s'):format(#heroes,slots,missing_grip,out))
  os.exit(missing_grip==0 and 0 or 1)
elseif command=='roster'then
  local count=0
  for hero in require('lfs').dir(HEROES)do
    if hero:match('^[a-z]')and not styles.NOT_HEROES[hero]and p.is_file(p.join(HEROES,hero,hero..'.fbx'))then
      local s=styles_of(hero);count=count+1
      print(('%-22s %-6s %-8s %-12s %-6s %d skills  %s'):format(hero,s.gender,s.build,s.weapon,s.weight,#abilities_of(hero),table.concat(s.notes,'; ')))
    end
  end
  print(count..' heroes')
else
  error('usage: flowhmr_hero_set.lua plan|run|qc|demo|roster --hero <id> (see the header)',0)
end
