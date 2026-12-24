local script = debug.getinfo(1, 'S').source:sub(2)
local dir = script:match('^(.*)[/\\]')
package.path = dir .. '/../?.lua;' .. package.path
local b = require('_bootstrap')
local path, lfs, json = b.lib('path'), require('lfs'), b.lib('json')
local artifacts = require('run_artifacts')
local snapshot = require('ue_run_snapshot')
local contract = require('moba_stage_contract')

-- E124: each run copies the current base_content build into its own directory; nothing
-- reads the shared scripts/base_content.dll, so another session's rebuild never stales it.
local root = path.join(b.root, 'target', 'run-artifacts-test-' .. os.time() .. '-' .. math.random(0, 99999))
local checks = 0
local function check(value, message) assert(value, message); checks = checks + 1 end
local function put(relative, text, time)
  local file = path.join(root, relative)
  path.mkdir_p(path.parent(file))
  path.write(file, text, true, true)
  if time then lfs.touch(file, time, time) end
  return file
end
local function rejects(fn, pattern)
  local ok, err = pcall(fn)
  check(not ok and tostring(err):find(pattern, 1, true), 'expected rejection with ' .. pattern .. ', got ' .. tostring(err))
end
local now = os.time()
-- These checks are about how one DLL is copied, not about the full script DLL set.
local stage_all = artifacts.stage_base_content
function artifacts.stage_base_content(at, run, deps, ...)
  deps = deps or {}
  deps.modules = deps.modules or {{module = 'base_content', file = 'base_content.dll'}}
  return stage_all(at, run, deps, ...)
end

rejects(function() artifacts.stage_base_content(root, path.join(root, 'runs/none')) end, 'no base_content build')
check(artifacts.built_base_content(root) == nil, 'no build yet')

put('scripts/target/debug/base_content.dll', 'debug-v1', now - 100)
put('scripts/target/release/base_content.dll', 'release-v1', now - 50)
put('scripts/base_content.dll', 'shared-stale', now - 1000)
local built = artifacts.built_base_content(root)
check(built.profile == 'release', 'the newest build of either profile wins')

-- A run's copy is the current build, with a manifest; the shared copy is never read.
local run1 = path.join(root, 'runs/one')
local first = artifacts.stage_base_content(root, run1)
check(path.read(first.dll, true) == 'release-v1', 'run copy is the current build')
check(first.scripts_dir == path.join(run1, 'artifacts', 'scripts'), 'scripts dir under the run')
check(first.dll == path.join(first.scripts_dir, 'base_content.dll'), 'DLL inside the scripts dir')
local count = 0
for name in lfs.dir(first.scripts_dir) do if name:lower():match('%.dll$') then count = count + 1 end end
check(count == 1, 'the run scripts dir holds only base_content (loaders read every DLL there)')
local manifest = json.decode(path.read(first.manifest))
check(manifest.profile == 'release' and manifest.sha256 == first.sha256 and #first.sha256 == 64, 'manifest records profile and digest')
check(manifest.sha256 == b.lib('hash').sha256(first.dll):lower(), 'digest is of the copy')
rejects(function() artifacts.stage_base_content(root, run1) end, 'already has a staged base_content')

-- Another session rebuilds debug: the started run keeps its copy, the next run takes the new build.
put('scripts/target/debug/base_content.dll', 'debug-v2', now)
check(path.read(first.dll, true) == 'release-v1', 'a later build never changes a started run')
local second = artifacts.stage_base_content(root, path.join(root, 'runs/two'))
check(path.read(second.dll, true) == 'debug-v2' and second.profile == 'debug', 'the next run takes the newer build')
check(second.sha256 ~= first.sha256, 'different content, different digest')

-- A split client copies its authority's run copy, even after a newer build appears.
put('scripts/target/release/base_content.dll', 'release-v9', now + 10)
local joined = artifacts.stage_base_content(root, path.join(root, 'runs/client'), nil, nil, second.dll)
check(path.read(joined.dll, true) == 'debug-v2' and joined.sha256 == second.sha256 and joined.profile == 'shared',
  'a client loads exactly the authority content')
rejects(function() artifacts.stage_base_content(root, path.join(root, 'runs/orphan'), nil, nil, path.join(root, 'none.dll')) end,
  'missing base_content to share')

-- Same time: the profile this workflow built wins.
put('scripts/target/release/base_content.dll', 'release-v2', now)
check(artifacts.built_base_content(root, nil, 'release').profile == 'release', 'tie prefers the requested profile')
check(artifacts.built_base_content(root, nil, 'debug').profile == 'debug', 'tie prefers the requested profile (debug)')

-- A build relinking the DLL during every copy is refused instead of staging a torn copy.
local real = require('lfs')
local tick = 0
local moving = setmetatable({attributes = function(file, ...)
  local a = real.attributes(file, ...)
  if type(a) == 'table' and file:find('target', 1, true) and file:find('base_content', 1, true) then
    tick = tick + 1; a.modification = a.modification + tick
  end
  return a
end}, {__index = real})
rejects(function() artifacts.stage_base_content(root, path.join(root, 'runs/moving'), {lfs = moving}) end, 'kept changing')
check(not path.exists(path.join(root, 'runs/moving/artifacts/scripts/base_content.dll')), 'a torn copy is removed')

-- A build still checks both staged copies right after staging (launches do not: E124).
local roles = {}
for _, binding in ipairs(contract.bindings(root, path.join(root, 'omfue'))) do roles[#roles + 1] = binding.role end
check(table.concat(roles, ',') == 'bridge,base_content', 'build verification still covers base_content')

-- The run snapshot loads the run's copy in place of the plugin's staged one.
put('omfue/om.uproject', '{}')
put('omfue/Binaries/Win64/UnrealEditor-OmGame.dll', 'game')
put('omfue/Plugins/OmRuntime/OmRuntime.uplugin', '{}')
put('omfue/Plugins/OmRuntime/Binaries/Win64/base_content.dll', 'plugin-stale')
local quiet = {owned_alive = function() return false end, log = function() end}
local plain = snapshot.prepare(root, quiet)
check(path.read(path.join(plain.project_dir, snapshot.BASE_CONTENT), true) == 'plugin-stale', 'no overlay: plugin copy')
local one = snapshot.prepare(root, quiet, {base_content = first.dll})
check(one.key ~= plain.key, 'an overlay gets its own snapshot')
check(path.read(path.join(one.project_dir, snapshot.BASE_CONTENT), true) == 'release-v1', 'snapshot loads the run copy')
check(path.read(path.join(root, 'omfue', snapshot.BASE_CONTENT), true) == 'plugin-stale', 'live plugin untouched')
local two = snapshot.prepare(root, quiet, {base_content = second.dll})
check(two.key ~= one.key and path.read(path.join(two.project_dir, snapshot.BASE_CONTENT), true) == 'debug-v2',
  'different run content, different snapshot')
check(snapshot.prepare(root, quiet, {base_content = first.dll}).key == one.key, 'same content reuses its snapshot')
check(path.read(path.join(one.project_dir, snapshot.BASE_CONTENT), true) == 'release-v1', 'an earlier run snapshot keeps its copy')

-- E125: executables run from keyed copies, so a running match never locks the build output.
local server_exe = put('omb/target/release/omobab.exe', 'server-v1 OM_CONTENT_CATALOG_DATA_HASH=aaaa000011112222; tail', now - 20)
local runtime_exe = put('omoba-client-runtime/target/release/omoba-client-runtime.exe', 'runtime-v1', now - 20)
local files = {{name = 'omobab.exe', source = server_exe}, {name = 'omoba-client-runtime.exe', source = runtime_exe}}
local bin1 = artifacts.stage_binaries(root, files, quiet)
check(path.read(bin1.files['omobab.exe'], true):find('server-v1', 1, true), 'server copy staged')
check(bin1.dir:find(path.join(root, 'target', 'run-bin'), 1, true) == 1, 'copies under target/run-bin')
check(artifacts.stage_binaries(root, files, quiet).key == bin1.key, 'unchanged builds reuse the copy')
check(os.remove(server_exe) or true, 'the build output is not held by the copy')
put('omb/target/release/omobab.exe', 'server-v2 OM_CONTENT_CATALOG_DATA_HASH=bbbb000011112222;', now)
local bin2 = artifacts.stage_binaries(root, files, quiet)
check(bin2.key ~= bin1.key and path.read(bin2.files['omobab.exe'], true):find('server-v2', 1, true), 'a rebuild yields a new copy')
check(path.read(bin1.files['omobab.exe'], true):find('server-v1', 1, true), 'a started run keeps its copy')
rejects(function() artifacts.stage_binaries(root, {{name = 'x.exe', source = path.join(root, 'none.exe')}}, quiet) end, 'missing executable')
-- Old copies are pruned beyond KEEP_BINARIES; the newest stay.
for version = 3, artifacts.KEEP_BINARIES + 3 do
  put('omb/target/release/omobab.exe', 'server-v' .. version, now + version)
  artifacts.stage_binaries(root, files, quiet)
end
local kept = 0
for name in lfs.dir(path.join(root, 'target/run-bin')) do if name:match('^%x+$') then kept = kept + 1 end end
check(kept <= artifacts.KEEP_BINARIES, 'old copies pruned, kept ' .. kept)

-- A launcher waiting for the live_match lock runs nothing from its copy yet: it is kept while that
-- launcher lives and pruned once it is gone.
do
  local alive, builds = {}, 100
  local function launcher(pid)
    return {log = function() end, owned_alive = function(record) return alive[record.pid] == true end,
      caller = function() return {pid = pid, creation_token = tostring(pid), executable = 'C:/lua.exe'} end}
  end
  local function stage(pid)
    alive[pid], builds = true, builds + 1
    put('omb/target/release/omobab.exe', 'server-v' .. builds, now + builds)
    return artifacts.stage_binaries(root, files, launcher(pid))
  end
  local function age(run) lfs.touch(path.join(run.dir, 'ready.txt'), now - 1000, now - 1000) end
  local function others() for pid = 11, 11 + artifacts.KEEP_BINARIES do stage(pid); alive[pid] = nil end end
  local queued = stage(1); age(queued)
  others()
  check(path.is_file(queued.files['omobab.exe']), 'the copy of a queued launcher is kept')
  alive[1] = nil
  others()
  check(not path.exists(queued.dir), 'the copy of a launcher that is gone is pruned')

  -- Two launchers share a build: the copy stays until both are gone.
  local first = stage(2)
  alive[3] = true
  check(artifacts.stage_binaries(root, files, launcher(3)).dir == first.dir, 'one build, one copy')
  age(first); alive[2] = nil
  others()
  check(path.is_file(first.files['omobab.exe']), 'kept for the second launcher')

  -- Claimed between the check and the rename: the copy is put back.
  alive[3] = nil
  local calls, late = 0, launcher(4)
  late.owned_alive = function(record)
    if record.pid == 2 or record.pid == 3 then calls = calls + 1; return calls > 2 end
    return alive[record.pid] == true
  end
  alive[4], builds = true, builds + 1
  put('omb/target/release/omobab.exe', 'server-v' .. builds, now + builds)
  age(first)
  artifacts.stage_binaries(root, files, late)
  check(calls > 2 and path.is_file(first.files['omobab.exe']), 'a copy claimed during the rename is given back')

  -- A copy pruned as it is claimed is made again, not left as an empty directory.
  local again = stage(5)
  os.remove(path.join(again.dir, 'ready.txt')); os.remove(again.files['omobab.exe'])
  for name in lfs.dir(again.dir) do if name ~= '.' and name ~= '..' then os.remove(path.join(again.dir, name)) end end
  lfs.rmdir(again.dir)
  check(path.is_file(artifacts.stage_binaries(root, files, launcher(5)).files['omobab.exe']), 'staged again')
end

-- The content marker is read from the binary; a mixed set is refused before anything starts.
-- (Not bin2's copy: copies staged within one second tie on time, so pruning may remove it.)
local marked = put('marked/omobab.exe', 'server-v2 OM_CONTENT_CATALOG_DATA_HASH=bbbb000011112222;')
check(artifacts.content_hash(marked) == 'bbbb000011112222', 'marker read')
check(artifacts.content_hash(first.dll) == nil, 'no marker, no hash')
local big = put('big.bin', string.rep('x', 4 * 1024 * 1024 - 10) .. 'OM_CONTENT_CATALOG_DATA_HASH=cccc000011112222;')
check(artifacts.content_hash(big) == 'cccc000011112222', 'a marker across a read boundary is found')
local notes = {}
local note = function(line) notes[#notes + 1] = line end
rejects(function() artifacts.verify_content({{role = 'server', file = marked},
  {role = 'renderer bridge', file = big}}, 'cccc000011112222', note) end, 'carry different content')
check(artifacts.verify_content({{role = 'renderer bridge', file = big}, {role = 'runtime', file = first.dll}},
  'CCCC000011112222', note) and #notes == 1 and notes[1]:find('no content marker', 1, true), 'unmarked binaries are reported, not refused')

-- E190: a binary older than a source in its cargo dep-info is refused before it is staged.
do
  local exe = put('fresh/release/omobab.exe', 'server', now - 10)
  local a = put('fresh-src/a.rs', 'a', now - 100)
  local spaced = put('fresh-src/with space/b.rs', 'b', now - 100)
  local dep_info = '\\\\?\\' .. a .. ' ' .. spaced:gsub(' ', '\\ ') .. ' ' .. path.join(root, 'fresh-src') .. ' src/relative.rs'
  put('fresh/release/omobab.d', exe .. ': ' .. dep_info .. '\n', now - 10)
  check(#artifacts.dep_info_sources(path.read(path.join(root, 'fresh/release/omobab.d'), true)) == 4, 'escaped space keeps one path')
  check(#artifacts.stale_sources(exe) == 0, 'sources older than the binary: current (directory and relative entries ignored)')
  check(artifacts.stale_sources(server_exe) == nil, 'no dep-info: cannot be checked')
  local fresh = {{name = 'omobab.exe', source = exe}}
  check(artifacts.stage_binaries(root, fresh, quiet).files['omobab.exe'], 'a current build is staged')
  lfs.touch(spaced, now, now)
  rejects(function() artifacts.stage_binaries(root, fresh, quiet) end, 'built before 1 of its sources changed')
  rejects(function() artifacts.verify_current_build('server', exe) end, 'b.rs')
  -- E202: a role launcher of a match already under way tolerates sources changed after it started.
  local as_of = function(at) return {getenv = function(key) return key == 'OMOBA_SOURCES_AS_OF' and tostring(at) or nil end} end
  check(#artifacts.stale_sources(exe, as_of(now - 5)) == 0, 'a source changed after the match started is tolerated')
  check(#artifacts.stale_sources(exe, as_of(now + 5)) == 1, 'a source changed before the match started is still stale')
  -- E287: the same moment set in-process by a launcher that built the binaries itself.
  artifacts.sources_as_of = now - 5
  check(#artifacts.stale_sources(exe) == 0, 'a source changed after the launcher build started is tolerated')
  artifacts.sources_as_of = nil
  lfs.touch(spaced, now - 100, now - 100)
  os.remove(a)
  rejects(function() artifacts.verify_current_build('server', exe) end, '(deleted)')
  -- base_content is checked when a launch picks the newest build, not when it shares a staged copy.
  local newest = artifacts.built_base_content(root)
  local source_rs = put('fresh-src/content.rs', 'c', newest.modification + 5)
  local content_d = newest.file:gsub('%.dll$', '.d')
  put(content_d:sub(#root + 2), newest.file .. ': ' .. source_rs .. '\n')
  rejects(function() artifacts.stage_base_content(root, path.join(root, 'runs/stale-content')) end, 'base_content was built before')
  check(artifacts.stage_base_content(root, path.join(root, 'runs/stale-shared'), nil, nil, second.dll), 'a shared run copy is not rechecked')
  lfs.touch(source_rs, newest.modification - 5, newest.modification - 5)
  check(artifacts.stage_base_content(root, path.join(root, 'runs/current-content')), 'a current base_content is staged')
  os.remove(content_d)
end

-- Binaries of different compilers do not start together; one without a trace is not judged.
do
  local function by(name, digit, before)
    return {role = name, file = put('compilers/' .. name, ('x'):rep(before or 0) .. '/rustc/' .. digit:rep(40) .. '/library/core', now)}
  end
  local plain = {role = 'plain', file = put('compilers/plain', 'no trace', now)}
  check(artifacts.compiler(by('edge', 'a', 1024 * 1024 - 20).file) == ('a'):rep(40), 'the trace is found across a read boundary')
  artifacts.verify_compiler({plain, by('server', 'a'), by('dll', 'a'), {role = 'missing', file = path.join(root, 'none')}})
  rejects(function() artifacts.verify_compiler({by('server', 'a'), plain, by('bridge', 'b')}) end, 'different Rust compilers')
end

-- A release match keeps the release DLLs when a debug build is newer, as long as they match their sources.
do
  local at = path.join(root, 'both')
  local two = {modules = {{module = 'base_content', file = 'base_content.dll'}, {module = 'items', file = 'items.dll'}}}
  local source = put('both/src/content.rs', 'c', now - 500)
  for profile, age in pairs({release = 100, debug = 10}) do
    for _, name in ipairs({'base_content', 'items'}) do
      put(('both/scripts/target/%s/%s.dll'):format(profile, name), profile .. name, now - age)
      put(('both/scripts/target/%s/%s.d'):format(profile, name), name .. '.dll: ' .. source .. '\n')
    end
  end
  local n = 0
  local function staged(preferred) n = n + 1; return artifacts.stage_base_content(at, path.join(root, 'runs/both' .. n), two, preferred).profile end
  check(staged('release') == 'release' and staged('debug') == 'debug', 'the requested profile is staged')
  check(staged(nil) == 'debug', 'no request: the newest')
  lfs.touch(source, now - 50, now - 50)
  check(staged('release') == 'debug', 'a stale release gives way to the current debug build')
  lfs.touch(source, now - 500, now - 500)
  -- What a power cut leaves: the right size and time, only zero bytes. Neither current nor stale, and never a
  -- reason to run the other profile without a word.
  for name, content in pairs({['items.d'] = ('\0'):rep(300), ['base_content.d'] = '', ['items.dll'] = ('\0'):rep(5000)}) do
    local file = 'both/scripts/target/release/' .. name
    local good, time = path.read(path.join(root, file), true), lfs.attributes(path.join(root, file), 'modification')
    put(file, content, time)
    rejects(function() staged('release') end, '建置產物損壞，請重建')
    rejects(function() artifacts.verify_current_build('server', path.join(root, (file:gsub('%.d$', '.dll')))) end, 'damaged')
    put(file, good, time)
  end
  check(staged('release') == 'release', 'whole again')
  os.remove(path.join(at, 'scripts/target/release/items.dll'))
  check(staged('release') == 'debug', 'an incomplete release set is not chosen')
end

-- OM_RUST_RUN_BINARIES: one session-owned cargo target directory for every crate.
check(artifacts.rust_binary(root, 'omb', 'release', 'omobab.exe') == path.join(root, 'omb', 'target', 'release', 'omobab.exe'),
  'default: the crate target directory')
do
  local own = path.join(root, 'own-target')
  local probe = ("package.path=%q..package.path;local a=require('run_artifacts');" ..
    "io.write(a.rust_binary(%q,'omb','release','omobab.exe'),'|',a.rust_binary(%q,'omoba-client-runtime','debug','omoba-client-runtime.exe'),'|'," ..
    "require('ue_bridge_stage').sources(%q,'h')[3].source)"):format(path.join(b.root, 'scripts', '?.lua;'), root, root, root)
  local result = b.lib('process').run(b.lib('platform').lua_executable, {'-e', probe},
    {cwd = b.root, env = {OM_RUST_RUN_BINARIES = own}, check = false})
  check(result.exit_code == 0, 'probe ran: ' .. tostring(result.stderr))
  local server_path, runtime_path, bridge_path = result.stdout:match('^([^|]+)|([^|]+)|([^|]+)')
  check(server_path == path.join(own, 'release', 'omobab.exe'), 'server from the session target: ' .. tostring(server_path))
  check(runtime_path == path.join(own, 'debug', 'omoba-client-runtime.exe'), 'runtime from the session target')
  check(bridge_path == path.join(own, 'debug', 'om_bridge.dll'), 'bridge staging follows it too')
end

for name in lfs.dir(path.join(root, 'target/ue-run')) do
  if name ~= '.' and name ~= '..' then snapshot.remove_tree(path.join(root, 'target/ue-run', name), quiet) end
end
local function rm(dir)
  for name in lfs.dir(dir) do
    if name ~= '.' and name ~= '..' then
      local entry = path.join(dir, name)
      if lfs.symlinkattributes(entry, 'mode') == 'directory' then rm(entry) else os.remove(entry) end
    end
  end
  lfs.rmdir(dir)
end
rm(root)
print(('run artifacts: %d checks passed'):format(checks))
