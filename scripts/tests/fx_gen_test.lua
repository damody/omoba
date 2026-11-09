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
  assert(type(row.scale)=='number' and row.scale>0,cue..': scale')
  -- The runtime sets Tint to white when a row has none (OmUnitActor CatalogCue).
  assert(type(row.tint)=='table' and #row.tint==3,cue..': tint')
  local ini=family.ini_row(cue)
  assert(ini:find('/Game/Omoba/VFX/Gen/'..row.system..'.'..row.system,1,true),ini)
  assert(ini:find('EffectScale=',1,true) and ini:find('EffectTint=',1,true),ini)
end

-- Every generated system is in a folder the text-owned check reads as a whole.
local whole={}
for _,dir in ipairs(require('dream_untrack').WHOLE) do whole[dir]=true end
assert(whole['Content/Omoba/VFX/Gen'])

-- Sizes follow the owner's scale; every emitter is in local space.
for file,text in pairs(files) do
  if file:match('%.dfs$') then
    for size in text:gmatch('Particles%.SpriteSize = hlsl {[^}]*}') do assert(size:find('Engine.Owner.Scale.x',1,true),file..': '..size) end
    local emitters=select(2,text:gsub('\n    Emitter ',''))
    local local_space=select(2,text:gsub('LocalSpace = true;',''))
    assert(emitters>0 and emitters==local_space,file..': every emitter in local space')
  end
end
print('fx_gen_test ok')
