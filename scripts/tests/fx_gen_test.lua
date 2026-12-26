package.path='scripts/?.lua;'..package.path
local gen=require('fx_gen')
local registry=require('fx_gen.registry')
local family=require('fx_family')
local path=require('_bootstrap').lib('path')

-- The text on disk is what the specs give, and every registered cue names a system the specs write.
local files=gen.files()
local systems={}
for file,text in pairs(files) do
  local disk=assert(path.is_file(file) and path.read(file,true),'missing '..file)
  assert(disk:gsub('\r\n','\n')==text,'stale '..file..': run fx_gen.lua --write')
  local name=file:match('/(NS_gen_[%w_]+)%.dfs$')
  if name then systems[name]=true end
end
for cue,row in pairs(registry) do
  assert(systems[row.system],cue..': no generated system '..tostring(row.system))
  -- The runtime sets Tint to white when a row has none (OmUnitActor CatalogCue).
  assert(type(row.tint)=='table' and #row.tint==3,cue..': tint')
  local ini=family.ini_row(cue)
  assert(ini:find('/Game/Omoba/VFX/Gen/'..row.system..'.'..row.system,1,true),ini)
  -- The systems scale themselves: a component scale is not applied on every path (lib.lua).
  assert(not ini:find('EffectScale=',1,true) and ini:find('EffectTint=',1,true),ini)
end

-- The rule-mapped cues (fx_gen/auto.lua) name generated systems that exist; one-shot kinds never get a looping
-- status system (it would linger 10 s), flights always loop and turn with their motion.
local auto=require('fx_gen.auto')
local kinds=family.auto_rows()
local looping={NS_gen_stun=true,NS_gen_guard=true,NS_gen_buff_aura=true,NS_gen_poison_status=true,NS_gen_frost_status=true,
  NS_gen_burn=true,NS_gen_debuff=true,NS_gen_slow=true,NS_gen_root=true,NS_gen_godray=true,NS_gen_windrun=true,NS_gen_orb=true,
  NS_gen_silence=true,NS_gen_recall=true,NS_gen_aura_halo=true,NS_gen_aura_motes=true,NS_gen_aura_flame=true,NS_gen_aura_sigil=true,
  NS_gen_aura_sparkle=true,NS_gen_channel=true,NS_gen_disarm=true,NS_gen_magic_immune=true,NS_gen_invulnerable=true,NS_gen_invis=true}
local mapped=0
for id,kind in pairs(kinds) do
  local g=auto.classify(id,kind,nil)
  if g then
    mapped=mapped+1
    assert(systems[g.system],id..': no generated system '..g.system)
    if kind=='effect' or kind=='impact' or kind=='area' then assert(not looping[g.system],id..': one-shot kind on a looping system') end
    if kind=='projectile' then assert(g.loop and g.face,id..': flight must loop and face its motion') end
  end
end
-- Every cue with a look has one: a dedicated row (registry, which takes the cue out of the rules' list) or a rule. The
-- kinds with no look are sounds, gestures and the table's own notes ("-"); a sound cue the table files under a look
-- kind (`*_sound`) has none either. This holds however many cues move from the rules to dedicated rows.
local unmapped={}
for id,kind in pairs(kinds) do
  if kind~='sound' and kind~='gesture' and kind~='-' and not id:find('_sound$') and not registry[id] and not auto.classify(id,kind,nil) then
    unmapped[#unmapped+1]=id..' ('..kind..')'
  end
end
table.sort(unmapped)
assert(#unmapped==0,'cues with a look but no row or rule: '..table.concat(unmapped,', '))
assert(mapped>0,'no rule-mapped cues')
assert(auto.classify('x_frost_bolt','projectile',nil).system=='NS_gen_frost_bolt')
assert(auto.classify('x_stunned','aura',nil).system=='NS_gen_stun')
assert(auto.classify('x_fire_hit','impact',nil).system=='NS_gen_b04w_fire_hit')
assert(auto.classify('x_protect_glow','aura',nil).system=='NS_gen_guard')
assert(auto.classify('x_sound','sound',nil)==nil)
-- The nova and the buff aura are split into variants (effects_variants.lua): by words, else one per hero; no variant
-- takes more than 40% of its shape's cues, and the auras stay looping systems.
assert(auto.classify('x_holy_bless_glow','aura',nil).system=='NS_gen_aura_halo')
assert(auto.classify('x_rage','aura',nil).system=='NS_gen_aura_flame')
assert(auto.classify('x_ground_burst','effect',nil).system=='NS_gen_nova_shards')
assert(auto.classify('x_dark_mark','effect',nil).system=='NS_gen_nova_pulse')
local share={}
for id,kind in pairs(kinds) do local g=auto.classify(id,kind,nil); if g then share[g.system]=(share[g.system] or 0)+1 end end
local function spread(list) local total=0 for _,s in ipairs(list) do total=total+(share[s] or 0) end
  for _,s in ipairs(list) do assert((share[s] or 0)<=math.ceil(total*0.4),s..' takes '..tostring(share[s])..' of '..total) end end
spread(auto.NOVAS) spread(auto.AURAS)
for _,s in ipairs(auto.AURAS) do assert(looping[s],s..' must loop') end
assert(auto.classify('a12f_arc_sound','effect',nil)==nil and auto.classify('b26t_voice_roar','effect',nil)==nil)
assert(auto.classify('a12w_vo','effect',nil)==nil and auto.classify('c05w_volley','effect',nil))

-- Only an area draws a ring (docs/plans/2026-11-12-vfx-shape-inventory.md): a cue whose shape need is not an area
-- (2026-11-12-vfx-shape-needs.tsv) plays no system with a ground, edge, halo or shock ring. RING_PENDING lists the
-- ones not fixed yet; it only shrinks: a new ring is refused, and a fixed one must leave the list.
local AREA={['範圍（圓）']=true,['自身周圍範圍（圓）']=true,['光環範圍']=true}
local text_of={}
for file,text in pairs(files) do local name=file:match('/(NS_gen_[%w_]+)%.dfs$') if name then text_of[name]=text end end
-- A shield's contour is no area ring (coordinator 2026-12-26) when all three hold; any other ring sprite is still refused:
-- it stands upright facing the camera, it stays at the body's middle and not on the ground, and its radius is no more
-- than a body's width: 90 hero-cm, the median hand-to-hand width of ten heroes standing (88.5) rounded.
local BODY_WIDTH=90
local function body_contour(emitter)
  if not emitter:find('MI_gen_ring.',1,true) or emitter:find('CustomFacingVector',1,true) then return false end
  if not emitter:find('LocalSpace = true;',1,true) or emitter:find('Velocity(',1,true) then return false end
  local _,places=emitter:gsub('Particles%.Position =','')
  local z=tonumber(emitter:match('Particles%.Position = hlsl { float3%(0%.0, 0%.0, ([%d%.]+)%) %* User%.Scale };'))
  local _,sizes=emitter:gsub('Particles%.SpriteSize =','')
  local from,to=emitter:match('Particles%.SpriteSize = hlsl { float2%(1%.0, 1%.0%) %* lerp%(([%d%.]+), ([%d%.]+), Particles%.NormalizedAge%) %* User%.Scale };')
  return places==1 and sizes==1 and z~=nil and z>=60 and z<=120 and from~=nil and math.max(tonumber(from),tonumber(to))/2<=BODY_WIDTH
end
local function ringed_text(t)
  -- By material (a ring sprite, a shock ring) or by name; an "edge" or "wave" of another sprite (a cut line) is no ring.
  if not t then return false end
  local kept={}
  for emitter in t:gmatch('\n    Emitter .-\n    }\n') do if not body_contour(emitter) then kept[#kept+1]=emitter end end
  t=table.concat(kept)
  if t:find('\n    Emitter NE_Ring',1,true) or t:find('\n    Emitter NE_Halo',1,true) or t:find('MI_gen_ring.',1,true) or t:find('MI_gen_shock.',1,true) then return true end
  -- A sigil laid flat on the ground is a circle round the unit as well (an upright one is a mark); so is the
  -- procedural ring of the 2026-11-13 redesign (gen_shape_ring) laid on the ground.
  for emitter in (t..'\n    Emitter '):gmatch('\n    Emitter (.-)\n    Emitter ') do
    local flat=emitter:find('CustomFacingVector',1,true)
    if flat and (emitter:find('MI_gen_sigil.',1,true) or emitter:find('MI_gen_shape_ring.',1,true)) then return true end
  end
  return false
end
local function ringed(system) return ringed_text(text_of[system]) end
do
  local shield=text_of.NS_gen_item_block
  local function broken(from,to) local text,n=shield:gsub(from,to); assert(n>0,'the counterexample changes nothing: '..from); return text end
  assert(not ringed_text(shield),'a contour close to the body is allowed')
  assert(ringed_text(broken('Alignment = Unaligned;\n            FacingMode = FaceCamera;','Alignment = CustomAlignment;\n            FacingMode = CustomFacingVector;')),'the same ring laid flat is refused')
  assert(ringed_text(broken('float3%(0%.0, 0%.0, 95%.0%)','float3(0.0, 0.0, 4.0)')),'the same ring on the ground is refused')
  assert(ringed_text(broken('lerp%(165%.0, 171%.0','lerp(165.0, 184.0')),'the same ring wider than a body is refused')
end
local pending=require('fx_gen.ring_pending')
local wrong,fixed={},{}
local needs=path.read('docs/plans/2026-11-12-vfx-shape-needs.tsv',true):gsub('\r\n','\n')
local first=true
for line in needs:gmatch('[^\n]+') do
  if first then first=false else
    local cue,_,need=line:match('^([^\t]+)\t([^\t]*)\t([^\t]+)')
    if cue and not AREA[need] then
      local row=registry[cue] or (kinds[cue] and auto.classify(cue,kinds[cue],nil))
      local bad=row and ringed(row.system)
      if bad and not pending[cue] then wrong[#wrong+1]=cue..' ('..need..', '..row.system..')' end
      if pending[cue] and not bad then fixed[#fixed+1]=cue end
    end
  end
end
-- The runtime's own events are not in the packages' list: every cast, every hit, a projectile's impact, a critical
-- a stun and a buff are on one unit, never an area.
for _,cue in ipairs({'cast','fx_attack','fx_hit','fx_impact_ring','fx_crit','fx_stun','fx_buff_generic','fx_silence','fx_root','fx_disarm','fx_magic_immune','fx_invulnerable','fx_invis','fx_invis_enter','fx_invis_exit','fx_heal','fx_mana','fx_knockback_land','fx_death','fx_respawn','fx_level_up','fx_recall','fx_channel'}) do
  if ringed(registry[cue].system) then wrong[#wrong+1]=cue..' (native event, '..registry[cue].system..')' end
end
local need_of={}
for line in needs:gmatch('[^\n]+') do local cue,_,need=line:match('^([^\t]+)\t([^\t]*)\t([^\t]+)') if cue then need_of[cue]=need end end
-- A sound, voice or title cue has no shape need of its own (the table leaves it out), but some carry a look of their
-- own: the cast moment it is played at, on the caster. That is never an area either.
for cue,row in pairs(registry) do
  local spoken=cue:find('sound',1,true) or cue:find('voice',1,true) or cue:find('_vo$') or cue:find('_vo_',1,true) or cue:find('title',1,true)
  if spoken and not need_of[cue] then
    local bad=ringed(row.system)
    if bad and not pending[cue] then wrong[#wrong+1]=cue..' (sound or voice cue, '..row.system..')' end
    if pending[cue] and not bad then fixed[#fixed+1]=cue end
  end
end
-- The family rows' own ground sprites (fx_family.lua, fx_recipes/*.lua) draw rings too: only an area's row may use a
-- ring sprite (a hint of the area, the layers that mark one).
local AREA_ROWS={c05t_aoe_hint=true,c05t_aoe_hint_enemy=true,spell_hint=true,spell_hint_self=true,fx_layer_kick_ring=true,
  fx_layer_bomb_blast=true,fx_layer_nest_ring=true}
local ini=path.read('omfue/Config/DefaultGame.ini',true)
for cue,row in ini:gmatch('%("([%w_]+)",%(([^\n]-)%)%)') do
  for _,key in ipairs({'Ground','Sprite'}) do
    local image=row:match(key..'="[^"]*/(MIG?_fx_[%w_]+)%.')
    if image and image:find('ring',1,true) and not AREA_ROWS[cue] and not AREA[need_of[cue] or ''] then
      wrong[#wrong+1]=cue..' (family '..key..' '..image..')'
    end
  end
end
table.sort(wrong) table.sort(fixed)
assert(#wrong==0,'a ring on a cue that is not an area: '..table.concat(wrong,', '))
assert(#fixed==0,'no ring any more, take it out of fx_gen/ring_pending.lua: '..table.concat(fixed,', '))

-- Every generated system is in a folder the text-owned check reads as a whole.
local whole={}
for _,dir in ipairs(require('dream_untrack').WHOLE) do whole[dir]=true end
assert(whole['Content/Omoba/VFX/Gen'])

-- Sizes follow User.Scale; every emitter is in local space or at its owner; no length is left unscaled.
for file,text in pairs(files) do
  if file:match('%.dfs$') then
    for size in text:gmatch('Particles%.SpriteSize = hlsl {[^}]*}') do assert(size:find('User.Scale',1,true),file..': '..size) end
    -- User.Radius (float Radius = 0.0) is the runtime's world-cm radius, not a length of ours.
    local lengths=text:gsub('float Radius = 0%.0;','')
    assert(not text:find('Particles.Position = (',1,true) and not text:find('Velocity = (',1,true) and not lengths:find('Radius = %d'),file..': unscaled length')
    assert(text:find('float Scale = 78.0;',1,true),file..': Scale')
    -- In local space, or in world space with its spawn at the owner (a trail left behind, lib.lua `world`).
    local emitters=select(2,text:gsub('\n    Emitter ',''))
    local local_space=select(2,text:gsub('LocalSpace = true;',''))
    local world=select(2,text:gsub('LocalSpace = false;',''))
    local at_owner=0
    for body in text:gmatch('\n    Emitter (.-)\n    }\n') do
      -- A link (links.lua) is drawn from the owner to User.To: its places are worked out from either end.
      if body:find('LocalSpace = false;',1,true) and (body:find('Particles%.Position = hlsl {[^\n]-Engine%.Owner%.Position %+') or body:find('Particles.Position = hlsl { User.To +',1,true)) then at_owner=at_owner+1 end
    end
    assert(emitters>0 and emitters==local_space+world and world==at_owner,file..': every emitter in local space or spawned at the owner')
  end
end
-- Resolution budget (docs/character_pipeline/vfx-design-method.md, section 6). In the recording camera a hero centimetre
-- is PX_PER_CM pixels of a 1080p frame (measured on 本多忠勝's 赤雷擊 edge ring, 1346 hero-cm across). A textured sprite
-- may be drawn at most twice its texture's frame size on screen (frame px >= 0.5 x screen px), else its pixels show.
-- Procedural shapes (M_OmFxShape) have no pixels to show; smooth gradients (a soft glow) hide them, so they are exempt.
-- Enforced on the redesigned systems (comment "redesign 2026-11-13"); the older ones are counted, to be redone.
local PX_PER_CM=1.33
local SMOOTH={T_fx_soft_glow=true,T_fx_alice_glow=true,T_fx_alice_round=true,T_fx_alice_modglow=true,T_fx_glow_tracer=true,T_fx_dark_disc=true,T_fx_ring_mask=true}
local instances=require('fx_gen.instances')
local function frame_px(mat)
  local own=mat:match('/MI_gen_([%w_]+)%.')
  if not own then return nil end
  local row=instances[own]
  if not row or row.parent=='M_OmFxShape' or not row.texture or SMOOTH[row.texture] then return nil end
  local png='omfue/SourceArt/CueReferences/gen-cue-'..row.texture:gsub('^T_','')..'.png'
  local f=io.open(png,'rb'); if not f then return nil end
  local head=f:read(24); f:close()
  local w=head:byte(17)*16777216+head:byte(18)*65536+head:byte(19)*256+head:byte(20)
  return math.min(w,512)/((row.scalars and row.scalars.Cols) or 1),row.texture
end
local over,legacy={},0
for file,text in pairs(files) do
  if file:match('%.dfs$') then
    local redesigned=true
    for body in text:gmatch('\n    Emitter (.-)\n    }\n') do
      local mat=body:match('Material = "([^"]+)"')
      local px,tex=frame_px(mat or '')
      if px then
        local biggest=0
        for size in body:gmatch('Particles%.SpriteSize = hlsl {([^}]*)}') do
          for n in size:gmatch('(%d+%.%d+)') do biggest=math.max(biggest,tonumber(n)) end
        end
        local screen=biggest*PX_PER_CM
        if px<0.5*screen then
          local name=body:match('^(%S+)')
          if redesigned then over[#over+1]=('%s %s: %s %.0f px a frame drawn %.0f px'):format(file:match('[^/]+$'),name,tex,px,screen)
          else legacy=legacy+1 end
        end
      end
    end
  end
end
assert(#over==0,'textures drawn past their resolution:\n'..table.concat(over,'\n'))
print(('fx_gen_test resolution: %d older emitters over budget, to be redone'):format(legacy))
-- HDR (method 7.6 rule 8): no hero system's final colour channel (colour x the tint it is played with x every
-- coefficient; Niagara lights left out) goes over 1.8. The heroes below were over the limit when the check came in
-- (2026-11-18) and pass for now; a hero leaves the list once it is fixed, and the list only shrinks: a listed hero
-- with nothing over the limit fails here until it is taken off. b06: only the unused old b06e_hit / b06e_flame_bolt.
local hdr=require('fx_gen.hdr_check')
local KNOWN_OVER={}
local ini_tints=hdr.ini_tints(ini)
local hdr_over={}
for file,text in pairs(files) do
  local name=file:match('/(NS_gen_[%w_]+)%.dfs$')
  if name then
    local worst=hdr.scan(text,ini_tints[name])
    assert(worst<=hdr.LIMIT+1e-9,('%s: HDR %.2f > %.1f (method 7.6 rule 8)'):format(name,worst,hdr.LIMIT))
  end
end
for hero in pairs(KNOWN_OVER) do assert(hdr_over[hero],hero..': no system over the HDR limit now; take it off KNOWN_OVER') end

-- Zero-flipbook rule (2026-12-20 user directive: "不要用序列圖，應該要用一張圖加程序計算"):
-- EVERY generated system across the entire game uses only single-frame textures (Cols <= 1) + procedural calculation.
local flipbook_violations={}
for name,row in pairs(instances) do
  if row.scalars and (row.scalars.Cols or 1)>1 then
    flipbook_violations[#flipbook_violations+1]='instance MI_gen_'..name..' defines Cols='..tostring(row.scalars.Cols)
  end
end
for file,text in pairs(files) do
  if file:match('%.dfs$') then
    for mat in text:gmatch('Material = "([^"]+)"') do
      local own=mat:match('/MI_gen_([%w_]+)%.')
      local row=own and instances[own]
      if row and row.scalars and (row.scalars.Cols or 1)>1 then
        flipbook_violations[#flipbook_violations+1]=file:match('[^/]+$')..' uses flipbook MI_gen_'..own
      end
    end
  end
end
assert(#flipbook_violations==0,'flipbook used in procedural redesign:\n'..table.concat(flipbook_violations,'\n'))

print('fx_gen_test ok')
