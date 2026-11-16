package.path='scripts/?.lua;'..package.path
local dream=require('dream_assets')

-- A DreamFX run is judged by its own summary, not by Unreal's exit code (2026-11-16: a handled Niagara ensure
-- turned a clean full build into exit 1 and failed the recording that started it).
local dir=os.getenv('TEMP') or '.'
local function log(text)
  local name=dir..'/dream_build_outcome_test_'..tostring(math.random(1e9))..'.log'
  local f=assert(io.open(name,'wb'));f:write(text);f:close()
  return name
end
local clean=log('LogOutputDevice: Error: Ensure condition failed: StaticSwitchNode->bSetByPin\n'
  ..'LogDreamFX: Display: === DreamFX done: 727 built, 147 up to date, 0 failed | 0 error(s), 2160 warning(s) ===\n')
local failed=log('LogDreamFX: Display: === DreamFX done: 3 built, 871 up to date, 1 failed | 2 error(s), 0 warning(s) ===\n')
local crashed=log('LogWindows: Error: === Critical error: ===\n')
assert(dream.build_outcome('fx',1,clean)==0)
assert(dream.build_outcome('fx',1,failed)==1)
assert(dream.build_outcome('fx',3,crashed)==3)
assert(dream.build_outcome('fx',1,dir..'/no-such-dream-log.log')==1)
assert(dream.build_outcome('fx',0,failed)==0)
assert(dream.build_outcome('shader',1,clean)==1)
for _,name in ipairs{clean,failed,crashed} do os.remove(name) end
print('dream_build_outcome_test ok')
