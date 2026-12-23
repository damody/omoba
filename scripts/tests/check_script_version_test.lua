-- scripts/check_script_version.lua：版本號變動後的 script 原始碼變更要被列出，其他檔案不算。
local script=debug.getinfo(1,'S').source:sub(2)
package.path=script:match('^(.*)[/\\]')..'/../?.lua;'..package.path
local M=require('check_script_version')

for file,expected in pairs{
  ['scripts/heroes/oichi/src/lib.rs']=true,['scripts/base_content/src/towers.rs']=true,['scripts/hero_dlls.lua']=true,
  ['docs/character_pipeline/packages/oichi/v3.lua']=true,['docs/character_pipeline/tools/v3_rust.lua']=true,
  ['omoba-core/src/runtime/native/dispel.rs']=true,['specs']=true,
  ['docs/character_pipeline/packages/oichi/fx.lua']=false,['scripts/base_content/src/channel_tests.rs']=false,
  ['scripts/base_content/Cargo.toml']=false,[M.VERSION_FILE]=false,
} do assert(M.is_behavior_source(file)==expected,file) end

local function text(version) return ('pub const SCRIPT_BEHAVIOR_VERSION: u32 = %d;\n'):format(version) end
local function git(committed,changed,untracked)
  return function(command)
    if command=='show' then return text(committed) end
    if command=='log' then return 'abcdef0123456789\n' end
    if command=='diff' then return changed end
    if command=='ls-files' then return untracked end
  end
end
local read=function() return text(3) end

local report=assert(M.inspect(git(3,'scripts/base_content/src/towers.rs\nscripts/base_content/README.md\n','scripts/items/src/new.rs\n'),read))
assert(#report.files==2 and report.files[1]=='scripts/base_content/src/towers.rs' and report.files[2]=='scripts/items/src/new.rs')
assert(M.describe(report,1)[1]:find('警告',1,true) and #M.describe(report,1)==3)
assert(#assert(M.inspect(git(3,'',''),read)).files==0)
local bumped=assert(M.inspect(git(2,'scripts/base_content/src/towers.rs\n',''),read))
assert(bumped.bumped_in_worktree and #bumped.files==0,'a bump in the worktree covers the pending changes')
assert(not M.inspect(git(3,'',''),function() end),'a missing version is an error, not a pass')
assert(not M.inspect(function(command) if command=='show' then return text(3) end end,read))
print('check_script_version_test ok')
