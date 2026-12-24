-- Imports the painted ground tiles of the nobu map (omfue/SourceArt/NobuTerrainV1/T_nobu_*.png, colour + height in
-- alpha) into /Game/Omoba/NobuTerrainV1, where M_nobu_terrain samples them.
--   tools/lua/lua.exe scripts/import_nobu_ground.lua --ue-root <ue-root>
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap');local p,r=b.lib('path'),b.lib('process')
assert(arg[1]=='--ue-root'and arg[2]and not arg[3],'Usage: tools/lua/lua.exe scripts/import_nobu_ground.lua --ue-root PATH')
local engine,project=p.absolute(arg[2],b.root),p.join(b.root,'omfue')
local art,made=p.join(project,'SourceArt/NobuTerrainV1'),p.join(project,'Content/Omoba/NobuTerrainV1')
local log=p.join(project,'Saved/Logs/import_nobu_ground.log')
local result=r.run(p.join(engine,'Engine/Binaries/Win64/UnrealEditor-Cmd.exe'),{p.join(project,'om.uproject'),'-run=ImportAssets',
 '-source='..art,'-dest=/Game/Omoba','-replaceexisting','-nosourcecontrol','-unattended','-nop4','-nosplash',
 '-NullRHI','-NoSound','-abslog='..log},{cwd=project,check=false})
assert(result.exit_code==0,'import failed, see '..log)
for _,id in ipairs({'grass','dirt','slab','litter','rock'})do
 local file=p.join(made,'T_nobu_'..id..'.uasset');local at=p.attributes(file)
 assert(at and at.modification>=p.attributes(p.join(art,'T_nobu_'..id..'.png')).modification,'not imported: '..file)
end
print('nobu ground textures PASS: 5 imported')
