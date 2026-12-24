local script = debug.getinfo(1, 'S').source:sub(2)
local dir = script:match('^(.*)[/\\]')
package.path = dir .. '/../?.lua;' .. package.path
local b = require('_bootstrap')
-- omfre 實機局的登記（match_slots.lua，W17）：可以同時多場、埠不重複、只停自己的程序、異常只標記自己那一場。
local path, json, time, lfs = b.lib('path'), b.lib('json'), b.lib('time'), require('lfs')
local process, platform = b.lib('process'), b.lib('platform')
local lock = require('machine_lock')

local root = path.join(b.root, 'target', 'match-slots-test-' .. time.monotonic_ms() .. '-' .. math.random(0, 99999))
path.mkdir_p(root)
local checks = 0
local function check(value, message) assert(value, message); checks = checks + 1 end
local function rejects(fn, pattern)
  local ok, err = pcall(fn)
  check(not ok and tostring(err):find(pattern, 1, true), 'expected rejection with ' .. pattern .. ', got ' .. tostring(err))
end
local alive = {}
local clock = os.time()
local logs = {}
local deps = {
  process = {validate_owned = process.validate_owned, owned_alive = function(record) return alive[record.pid] == true end},
  getenv = function() return nil end,
  now = function() return clock end,
  log = function(line) logs[#logs + 1] = line end,
}
local function record(pid) return {pid = pid, executable = path.join(b.root, 'fake.exe'), creation_token = tostring(1000 + pid)} end

-- omfre matches (match_slots.lua): any number at once, each with its own registration and ports.
do
  local slots = require('match_slots')
  local base = slots.base(root)
  local stopped, used = {}, {udp = {}, tcp = {}}
  local saved_wait = lock.RELEASE_WAIT_MS
  lock.RELEASE_WAIT_MS = 50
  local senv, ticks = {}, 0
  local sdeps = {
    process = {validate_owned = process.validate_owned, owned_alive = function(rec) return alive[rec.pid] == true end,
      stop_owned = function(rec) stopped[#stopped + 1] = rec.pid; alive[rec.pid] = nil end},
    getenv = function(name) return senv[name] end, now = function() return clock end,
    log = function(line) logs[#logs + 1] = line end, used_ports = function() return used end,
    caller = function() return nil end,
    -- An in-process clock: the lua-host one costs a process per call, seconds each on a busy machine.
    time = {monotonic_ms = function() ticks = ticks + 1; return ticks end, sleep_ms = function(ms) ticks = ticks + ms end},
  }
  local function events()
    local names = {}
    for line in path.read(base .. '.history.jsonl'):gmatch('[^\n]+') do names[#names + 1] = json.decode(line).event end
    return table.concat(names, ',')
  end
  local run_a = path.mkdir_p(path.join(root, 'runs', 'match-a'))
  local a = slots.acquire(root, {run = run_a, label = 'a'}, sdeps)
  local b_ = slots.acquire(root, {run = 'D:/runs/match-b', label = 'b'}, sdeps)
  check(a.block ~= b_.block and a.port == a.block and b_.port == b_.block, 'two matches hold different port blocks at once')
  check(#slots.list(root, sdeps) == 2, 'both are listed')
  -- live_match (Unreal, FlowHMR) and the matches do not wait for each other.
  local unreal = lock.acquire(root, 'live_match', {run = 'D:/runs/unreal'}, deps)
  unreal:release()
  -- A releases: its own process is stopped, B's keeps running and stays registered.
  a:attach(record(201), 'server'); b_:attach(record(202), 'server')
  alive[201], alive[202] = true, true
  a:release()
  check(#stopped == 1 and stopped[1] == 201 and alive[202], 'a release stops only its own processes')
  check(not path.is_directory(a.dir) and path.is_directory(b_.dir) and #slots.list(root, sdeps) == 1, 'the other registration stays')
  -- A launcher that vanished with its processes: only that match is recorded as abnormal, by the next release.
  a = slots.acquire(root, {run = run_a, label = 'a'}, sdeps)
  a:attach(record(203), 'server')
  alive[203] = nil
  local c = slots.acquire(root, {run = 'D:/runs/match-c'}, sdeps)
  check(json.decode(path.read(path.join(run_a, 'machine-lock-abnormal.json'))).run == run_a and lock.read_owner(c.dir).token ~= a.token,
    'the match that vanished is marked in its run directory')
  check(path.is_directory(b_.dir) and alive[202] and events():find('abnormal_end', 1, true), 'the running match is untouched')
  c:release()
  check(select(2, events():gsub('abnormal_end', '')) == 1, 'exactly one abnormal end: ' .. events())
  -- A nested launcher joins the match of its parent and never releases it; a foreign token does not join.
  senv = b_:env()
  local joined = slots.enter(root, {run = 'x'}, sdeps)
  check(joined.joined and joined.dir == b_.dir and joined.port == b_.port, 'a child joins its match')
  joined:release()
  check(path.is_directory(b_.dir), 'a joined release keeps the registration')
  senv = {[lock.TOKEN_ENV.match] = b_.block .. '/other'}
  check(slots.join(root, sdeps) == nil, 'a token of an ended match does not join')
  senv = {}
  -- Ports another program uses are passed over; a chosen --port is used as is or refused with the reason.
  used.udp[slots.FIRST_PORT + slots.PORT_STEP + 5] = true
  local d1 = slots.acquire(root, {run = 'D:/runs/match-d'}, sdeps)
  check(d1.block ~= slots.FIRST_PORT + slots.PORT_STEP and d1.block ~= b_.block, 'a block with a used port is passed over')
  d1:release()
  local fixed = slots.acquire(root, {run = 'D:/runs/fixed', port = 57061, players = {1, 6}}, sdeps)
  check(fixed.port == 57061 and fixed.block >= slots.FIRST_PORT, 'a chosen port is used')
  rejects(function() slots.acquire(root, {run = 'x', port = 57065}, sdeps) end, 'D:/runs/fixed')
  rejects(function() slots.acquire(root, {run = 'x', port = b_.port}, sdeps) end, 'D:/runs/match-b')
  fixed:release()
  used.udp[57061] = true
  rejects(function() slots.acquire(root, {run = 'x', port = 57061}, sdeps) end, '--port 57061')
  used.udp[57061] = nil; used.tcp[57067] = true
  rejects(function() slots.acquire(root, {run = 'x', port = 57061, players = {1, 6}}, sdeps) end, '57067')
  used.tcp[57067] = nil
  -- Many matches: a warning only; the limit refuses only when it is set.
  local many, warned = {}, 0
  for index = 1, slots.WARN do many[index] = slots.acquire(root, {run = 'D:/runs/many' .. index}, sdeps) end
  local blocks = {[b_.block] = true}
  for _, slot in ipairs(many) do check(not blocks[slot.block], 'no port block twice'); blocks[slot.block] = true end
  for _, line in ipairs(logs) do if line:find('[match] 注意', 1, true) then warned = warned + 1 end end
  check(warned == 1, 'past WARN matches a warning is printed, nobody is refused: ' .. warned)
  senv = {OMOBA_MATCH_LIMIT = '2'}
  rejects(function() slots.acquire(root, {run = 'x'}, sdeps) end, 'OMOBA_MATCH_LIMIT')
  senv = {}
  for _, slot in ipairs(many) do slot:release() end
  b_:release()
  check(#slots.list(root, sdeps) == 0, 'all registrations are gone')
  -- The proxy ports of a match stay inside its block, clear of its presentation ports.
  local ports = slots.netem_ports(42300)
  check(ports.team[1] == 42320 and ports.team[2] == 42340 and ports.control == '127.0.0.1:42360'
    and ports.upstream[2] == '127.0.0.1:42362', 'proxy ports follow the block')
  local parsed = slots.parse_ports('  TCP    127.0.0.1:42001    0.0.0.0:0    LISTENING  1\n  TCP  127.0.0.1:42002  1.2.3.4:443  ESTABLISHED 2\n  UDP    [::]:42003   *:*   3\n')
  check(parsed.tcp[42001] and not parsed.tcp[42002] and parsed.udp[42003], 'netstat lines: listeners and UDP sockets')
  lock.RELEASE_WAIT_MS = saved_wait
  -- Real processes: two launchers at the same moment get different ports; one is killed, the other's server lives on.
  local script = path.join(root, 'launcher.lua')
  path.write(script, ("package.path=%q..package.path\n"):format(path.join(b.root, 'scripts'):gsub('\\', '/') .. '/?.lua;') .. [=[
local b=require('_bootstrap');local process,time,path,json=b.lib('process'),b.lib('time'),b.lib('path'),b.lib('json')
local slot <close> = require('match_slots').acquire(arg[1],{run=arg[2],label='real'})
local _,child=process.spawn_owned(b.lib('platform').lua_executable,{arg[0]:gsub('launcher%.lua$','server.lua'),nil},{cwd=b.root,stdout=arg[2]..'/server.log',stderr=arg[2]..'/server.err'})
slot:attach(child,'server')
path.write(arg[2]..'/up.json',json.encode({port=slot.port,server=child}),true)
while not path.is_file(arg[2]..'/stop') do time.sleep_ms(100) end
]=], true)
  path.write(path.join(root, 'server.lua'), ("package.path=%q..package.path\nrequire('_bootstrap').lib('time').sleep_ms(60000)\n")
    :format(path.join(b.root, 'scripts'):gsub('\\', '/') .. '/?.lua;'), true)
  local launched = {}
  for _, name in ipairs({'real-a', 'real-b'}) do
    local run = path.mkdir_p(path.join(root, 'runs', name))
    local _, rec = process.spawn_owned(platform.lua_executable, {script, root, run}, {cwd = b.root, stdout = run .. '/out.log', stderr = run .. '/err.log'})
    launched[#launched + 1] = {run = run, launcher = rec}
  end
  for _, item in ipairs(launched) do
    process.poll_owned_ready(item.launcher, 30000, function() return path.is_file(path.join(item.run, 'up.json')) end, 'launcher')
    item.up = json.read(path.join(item.run, 'up.json'))
  end
  local one, two = launched[1], launched[2]
  check(one.up.port ~= two.up.port, 'two launchers started together get different ports')
  process.stop_owned(one.launcher)
  if process.owned_alive(one.up.server) then process.stop_owned(one.up.server) end -- a real run's supervisor does this
  check(process.owned_alive(two.launcher) and process.owned_alive(two.up.server), 'killing one launcher leaves the other match running')
  check(#slots.list(root) == 1, 'the killed match no longer counts')
  path.write(path.join(two.run, 'stop'), '', true)
  check(process.wait_owned(two.launcher, 60000) and not process.owned_alive(two.up.server), 'the other match ends normally')
  check(path.is_file(path.join(one.run, 'machine-lock-abnormal.json')) and not path.is_file(path.join(two.run, 'machine-lock-abnormal.json')),
    'only the killed match is marked abnormal')
end

local function rm(target)
  for name in lfs.dir(target) do
    if name ~= '.' and name ~= '..' then
      local entry = path.join(target, name)
      if lfs.attributes(entry, 'mode') == 'directory' then rm(entry) else os.remove(entry) end
    end
  end
  lfs.rmdir(target)
end
rm(root)
print(('match slots: %d checks passed'):format(checks))
