local script = debug.getinfo(1, 'S').source:sub(2)
local dir = script:match('^(.*)[/\\]')
package.path = dir .. '/../?.lua;' .. package.path
local b = require('_bootstrap')
local path, time = b.lib('path'), b.lib('time')
local process = b.lib('process')
local scope = require('flowhmr_import_scope')

-- add-to-game puts back only what its own run changed, never another import left uncommitted (巡檢 2026-11-24).
local repo = path.join(b.root, 'target', 'import-scope-test-' .. time.monotonic_ms() .. '-' .. math.random(0, 99999))
path.mkdir_p(repo)
local checks = 0
local function check(value, message) assert(value, message); checks = checks + 1 end
local function git(...) local r = process.run('git', {...}, {cwd = repo, check = false}); assert(r.exit_code == 0, table.concat({...}, ' ') .. ': ' .. tostring(r.stderr)); return r.stdout end
local function write(rel, text)
  local full = path.join(repo, rel); path.mkdir_p(full:match('^(.*)[/\\]')); local f = assert(io.open(full, 'wb')); f:write(text); f:close()
end
local function read(rel) local f = io.open(path.join(repo, rel), 'rb'); if not f then return nil end; local s = f:read('a'); f:close(); return s end

local A = 'Content/Omoba/Characters/AddedClipsV1'
git('init', '-q'); git('config', 'user.email', 't@t'); git('config', 'user.name', 't')
for _, rel in ipairs({
  A .. '/hero_a/hero_a_Fh_X.uasset', A .. '/hero_a/hero_a_Fh_Y.uasset',
  A .. '/library/Fh_X.uasset', A .. '/library/Fh_Y.uasset', A .. '/library/Fh_Other.uasset',
  A .. '/hero_b/hero_b_Fh_Z.uasset', A .. '/library/Fh_Z.uasset',
}) do write(rel, 'v1') end
git('add', '-A'); git('commit', '-qm', 'base')

-- Another group's import of hero_b, not committed yet, before ours.
write(A .. '/hero_b/hero_b_Fh_Z.uasset', 'theirs'); write(A .. '/library/Fh_Z.uasset', 'theirs')

local paths = scope.scope('hero_a', {'Fh_X', 'Fh_Y'})
check(#paths == 3 and paths[1] == A .. '/hero_a', 'scope: hero folder and the clips\' library files')
local before = scope.dirty(repo, paths)
check(next(before) == nil, 'before: nothing of ours changed, hero_b is outside the scope')

-- The run: delivers Fh_X, re-saves Fh_Y, re-imports Fh_Y's library file, writes a new untracked file.
write(A .. '/hero_a/hero_a_Fh_X.uasset', 'new'); write(A .. '/library/Fh_X.uasset', 'new')
write(A .. '/hero_a/hero_a_Fh_Y.uasset', 'resaved'); write(A .. '/library/Fh_Y.uasset', 'reimported')
write(A .. '/hero_a/hero_a_Fh_New.uasset', 'stray')
local after = scope.dirty(repo, paths)
check(after[A .. '/hero_a/hero_a_Fh_Y.uasset'] == ' M' and after[A .. '/hero_a/hero_a_Fh_New.uasset'] == '??', 'after: status codes read')
check(after[A .. '/library/Fh_Other.uasset'] == nil and after[A .. '/hero_b/hero_b_Fh_Z.uasset'] == nil, 'after: other paths not read')

local restored, kept, left = scope.settle(repo, before, after, scope.deliver_paths('hero_a', {'Fh_X'}))
check(#restored == 2 and #kept == 2 and #left == 1, ('settle: 2 restored, 2 kept, 1 left (got %d %d %d)'):format(#restored, #kept, #left))
check(read(A .. '/hero_a/hero_a_Fh_Y.uasset') == 'v1' and read(A .. '/library/Fh_Y.uasset') == 'v1', 'not delivered: back to git')
check(read(A .. '/hero_a/hero_a_Fh_X.uasset') == 'new' and read(A .. '/library/Fh_X.uasset') == 'new', 'delivered: kept')
check(read(A .. '/hero_b/hero_b_Fh_Z.uasset') == 'theirs' and read(A .. '/library/Fh_Z.uasset') == 'theirs', 'another group\'s import: untouched')
check(read(A .. '/hero_a/hero_a_Fh_New.uasset') == 'stray', 'untracked new file: left')

-- A path of ours already changed before the run (an earlier import of the same hero not committed): left alone.
write(A .. '/hero_a/hero_a_Fh_Y.uasset', 'earlier')
local before2 = scope.dirty(repo, paths)
write(A .. '/hero_a/hero_a_Fh_Y.uasset', 'earlier+run')
local after2 = scope.dirty(repo, paths)
local r2, _, l2 = scope.settle(repo, before2, after2, scope.deliver_paths('hero_a', {'Fh_X'}))
check(#r2 == 0 and read(A .. '/hero_a/hero_a_Fh_Y.uasset') == 'earlier+run', 'changed before: not put back')
local found = false; for _, line in ipairs(l2) do if line:find('changed before', 1, true) then found = true end end
check(found, 'changed before: listed')

-- A deleted tracked file of ours comes back.
os.remove(path.join(repo, A .. '/library/Fh_Y.uasset'))
local after3 = scope.dirty(repo, paths)
check(after3[A .. '/library/Fh_Y.uasset'] == ' D', 'deleted: read')
scope.settle(repo, before2, after3, scope.deliver_paths('hero_a', {'Fh_X'}))
check(read(A .. '/library/Fh_Y.uasset') == 'v1', 'deleted: restored')

-- A library import is reused only while it is the very import of the current bake (巡檢 2026-11-24: a git checkout put
-- back an older DreamMist library file with a new file time, the next import kept it; omfue 01b43eb8).
do
  local sha = function(file) return 'h:' .. (read(file:sub(#repo + 2)) or '') end
  local rec = path.join(repo, 'library_src', 'Fh_X.json')
  local fbx_rel, lib_rel = 'baked/Fh_X.fbx', A .. '/library/Fh_X.uasset'
  local fbx, lib = path.join(repo, fbx_rel), path.join(repo, lib_rel)
  write(fbx_rel, 'bake 1'); write(lib_rel, 'import of bake 1')
  check(scope.library_stale(rec, fbx, lib, sha) == 'no record of the bake it came from', 'no record: import again')
  scope.record_library(rec, fbx, lib, sha)
  check(scope.library_stale(rec, fbx, lib, sha) == nil, 'recorded and unchanged: reused')
  -- git checkout puts back the committed (older) library file: its time is new, its content is not this import.
  git('add', '-A'); git('commit', '-qm', 'library of bake 0', '--allow-empty')
  write(lib_rel, 'import of bake 0')
  check(scope.library_stale(rec, fbx, lib, sha):find('not the one imported', 1, true), 'a put-back library file is imported again')
  write(lib_rel, 'import of bake 1')
  check(scope.library_stale(rec, fbx, lib, sha) == nil, 'the recorded import back in place: reused')
  write(fbx_rel, 'bake 2')
  check(scope.library_stale(rec, fbx, lib, sha):find('bake changed', 1, true), 'a new bake: imported again')
  os.remove(lib)
  check(scope.library_stale(rec, fbx, lib, sha) == nil, 'no library file: nothing to drop, the commandlet imports')
  path.write(rec, 'not json', true)
  write(lib_rel, 'x')
  check(scope.library_stale(rec, fbx, lib, sha) == 'no record of the bake it came from', 'an unreadable record: import again')
end

local lfs = require('lfs')
local function rm(target)
  for name in lfs.dir(target) do
    if name ~= '.' and name ~= '..' then
      local entry = path.join(target, name)
      if lfs.attributes(entry, 'mode') == 'directory' then rm(entry) else os.remove(entry) end
    end
  end
  lfs.rmdir(target)
end
-- git marks its objects read-only; os.remove fails on them under Windows.
process.run('attrib', {'-R', path.join(repo, '*'), '/S', '/D'}, {check = false})
rm(repo)

print(('flowhmr_import_scope_test: %d checks passed'):format(checks))
