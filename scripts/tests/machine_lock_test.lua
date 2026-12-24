local script = debug.getinfo(1, 'S').source:sub(2)
local dir = script:match('^(.*)[/\\]')
package.path = dir .. '/../?.lua;' .. package.path
local b = require('_bootstrap')
local path, json, time, lfs = b.lib('path'), b.lib('json'), b.lib('time'), require('lfs')
local process, platform = b.lib('process'), b.lib('platform')
local lock = require('machine_lock')

-- E197: one holder of live_match (and one performance measurement) per machine. omfre matches register side by side
-- instead (match_slots.lua, W17); their checks are in match_slots_test.lua.
local root = path.join(b.root, 'target', 'machine-lock-test-' .. time.monotonic_ms() .. '-' .. math.random(0, 99999))
path.mkdir_p(root)
local checks = 0
local function check(value, message) assert(value, message); checks = checks + 1 end
local function rejects(fn, pattern)
  local ok, err = pcall(fn)
  check(not ok and tostring(err):find(pattern, 1, true), 'expected rejection with ' .. pattern .. ', got ' .. tostring(err))
end
local alive = {}
local env = {}
local clock = os.time()
local logs = {}
local deps = {
  process = {validate_owned = process.validate_owned, owned_alive = function(record) return alive[record.pid] == true end},
  getenv = function(name) return env[name] end,
  now = function() return clock end,
  log = function(line) logs[#logs + 1] = line end,
}
local function record(pid) return {pid = pid, executable = path.join(b.root, 'fake.exe'), creation_token = tostring(1000 + pid)} end
local dir_of = lock.dir(root, 'live_match')
local saved_poll = lock.POLL_MS
lock.POLL_MS = 10

do
  local held <close> = lock.acquire(root, 'live_match', {run = 'D:/runs/first', label = 'first'}, deps)
  check(path.is_directory(dir_of), 'lock directory exists while held')
  local owner = json.decode(path.read(path.join(dir_of, 'owner.json')))
  check(owner.run == 'D:/runs/first' and owner.token == held.token and owner.schema == lock.SCHEMA, 'owner names the run')
  check(held.acquired == clock and owner.acquired == clock, 'the guard carries its acquire time (E322)')
  -- Freshly taken, nothing attached yet: held for the preparation grace.
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/second'}, deps) end, 'run D:/runs/first')
  held:attach(record(41), 'server')
  alive[41] = true
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/second'}, deps) end, 'server 41')
  -- Waiting is bounded by --wait-live-lock.
  local started = time.monotonic_ms()
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/second', wait_seconds = 1}, deps) end, '--wait-live-lock')
  check(time.monotonic_ms() - started >= 1000, 'a waiting launch polls until its wait expires')
  -- A nested launcher with the holder's token joins; its release leaves the lock to the holder.
  env[lock.TOKEN_ENV.live_match] = held:env()[lock.TOKEN_ENV.live_match]
  local child = lock.acquire(root, 'live_match', {run = 'D:/runs/first/p1'}, deps)
  check(child.joined, 'the child joins its parent lock')
  check(child.acquired == held.acquired, 'a joined guard measures from the holder acquire time')
  child:attach(record(42), 'unreal-p1')
  child:release()
  check(path.is_file(path.join(dir_of, 'proc-42-1042.json')), 'a joined release keeps the holder lock')
  env = {}
end
check(not path.is_directory(dir_of), 'closing the holder guard releases the lock')

-- A failing launch releases the lock too.
check(not pcall(function()
  local held <close> = lock.acquire(root, 'live_match', {run = 'D:/runs/failing'}, deps)
  error('launch failed')
end) and not path.is_directory(dir_of), 'an error inside the guarded launch releases the lock')

-- Every attached process gone: the lock is stale and taken over (and that is logged).
local crashed_run = path.mkdir_p(path.join(root, 'runs', 'crashed'))
local crashed = lock.acquire(root, 'live_match', {run = crashed_run}, deps)
crashed:attach(record(51), 'server')
alive[51] = false
local after = lock.acquire(root, 'live_match', {run = 'D:/runs/after'}, deps)
check(json.decode(path.read(path.join(dir_of, 'owner.json'))).run == 'D:/runs/after', 'a stale lock is taken over')
check(logs[#logs]:find('ABNORMAL END', 1, true) and logs[#logs]:find(crashed_run, 1, true), 'the takeover logs an abnormal end naming the run')
-- The abnormal end is visible to the next holder, to the history and in the cut-short run.
local previous = json.decode(path.read(path.join(dir_of, 'owner.json'))).previous_abnormal
check(previous and previous.run == crashed_run and previous.reason:find('every attached process', 1, true)
  and previous.processes[1].label == 'server' and previous.processes[1].pid == 51, 'the new owner records the abnormal end')
local marker = json.decode(path.read(path.join(crashed_run, 'machine-lock-abnormal.json')))
check(marker.event == 'abnormal_end' and marker.run == crashed_run, 'the cut-short run directory is marked')
crashed:release()
check(path.is_directory(dir_of), 'the stale holder does not release the lock now held by another run')
after:release()

-- Nothing attached past the grace: stale; a holder may set its own grace.
local idle = lock.acquire(root, 'live_match', {run = 'D:/runs/idle'}, deps)
clock = clock + lock.PREPARE_GRACE_S + 1
local next_run = lock.acquire(root, 'live_match', {run = 'D:/runs/next'}, deps)
check(not idle.joined and next_run.token ~= idle.token, 'an idle lock past the grace is taken over')
check(json.decode(path.read(path.join(dir_of, 'owner.json'))).previous_abnormal.reason:find('no process was attached', 1, true),
  'an idle takeover names its reason')
next_run:release()
local long = lock.acquire(root, 'live_match', {run = 'D:/runs/baseline', grace_seconds = 3 * 3600}, deps)
clock = clock + lock.PREPARE_GRACE_S + 1
rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/other'}, deps) end, 'D:/runs/baseline')
long:release()

-- Locks are independent: a performance measurement does not block a live match.
local perf = lock.acquire(root, 'performance', {run = 'D:/runs/perf', wait_flag = '(rerun later)'}, deps)
local match = lock.acquire(root, 'live_match', {run = 'D:/runs/match'}, deps)
rejects(function() lock.acquire(root, 'performance', {run = 'D:/runs/perf2', wait_flag = '(rerun later)'}, deps) end, '(rerun later)')
match:release();perf:release()

local events = {}
for line in path.read(dir_of .. '.history.jsonl'):gmatch('[^\n]+') do events[#events + 1] = json.decode(line).event end
local joined_events = table.concat(events, ',')
check(joined_events:find('acquired,released', 1, true) and joined_events:find('abnormal_end,acquired', 1, true),
  'the history records acquires, releases and abnormal ends: ' .. joined_events)
check(lock.wait_seconds(nil) == nil and lock.wait_seconds('30') == 30, 'wait seconds parse')
rejects(function() lock.wait_seconds('-1') end, 'whole seconds')

-- A liveness query that fails is not an ended process (0xC0000142 made every live record of a running
-- recording read as gone, 2026-11-17 miyamoto_musashi k2): the lock stays with its holder.
do
  local failing = {}
  for k, v in pairs(deps) do failing[k] = v end
  local broken = true
  failing.process = {validate_owned = process.validate_owned, owned_alive = function(rec)
    if rec.pid == 71 and broken then error('STATUS_DLL_INIT_FAILED') end
    return alive[rec.pid] == true
  end}
  local busy = lock.acquire(root, 'live_match', {run = 'D:/runs/busy'}, failing)
  busy:attach(record(71), 'unreal-p1')
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/intruder', wait_seconds = 0}, failing) end, 'D:/runs/busy')
  check(json.decode(path.read(path.join(dir_of, 'owner.json'))).token == busy.token, 'a failed liveness query keeps the holder lock')
  broken = false
  busy:release()
  check(not path.is_directory(dir_of), 'the holder still releases its lock')
end

-- Real processes: the token reaches a spawned child, and an exited child is a gone holder.
lock.POLL_MS = saved_poll
local real = lock.acquire(root, 'live_match', {run = 'D:/runs/real'})
local out = path.join(root, 'child.log')
local _, child = process.spawn_owned(platform.lua_executable,
  {'-e', ("io.write(os.getenv(%q) or 'missing')"):format(lock.TOKEN_ENV.live_match)},
  {cwd = b.root, stdout = out, stderr = out, env = real:env()})
real:attach(child, 'child')
process.wait_owned(child, 15000)
check(path.read(out) == real.token, 'a spawned launcher receives the holder token: ' .. tostring(path.read(out)))
-- The launcher that took the lock (this test process) still runs: its child exiting is not an abnormal end
-- (2026-11-16: a render was taken over between its UE child exiting and its own release).
rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/early'}, {log = function() end}) end, 'D:/runs/real')
-- Once the launcher is gone too (here: its recorded identity no longer matches a live process) the lock is stale.
local owner_file = path.join(dir_of, 'owner.json')
local real_owner = json.decode(path.read(owner_file))
check(type(real_owner.holder) == 'table' and real_owner.holder.pid, 'the owner records the launcher process')
real_owner.holder.creation_token = 'gone'
path.write(owner_file, json.encode(real_owner), true)
local successor = lock.acquire(root, 'live_match', {run = 'D:/runs/successor'}, {log = function() end})
check(successor.token ~= real.token, 'an exited holder process frees the lock')
successor:release()

-- Taking over is atomic: one waiter at a time (<lock>.reclaim), and only the stale holder it read.
do
  local racing = {}
  for k, v in pairs(deps) do racing[k] = v end
  racing.caller = function() return nil end
  local stale = lock.acquire(root, 'live_match', {run = 'D:/runs/stale'}, racing)
  stale:attach(record(61), 'server')
  alive[61] = false
  -- Another waiter holds the reclaim mutex: this one does not touch the lock.
  clock = os.time() -- the mutex age is its directory time
  lfs.mkdir(dir_of .. '.reclaim')
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/blocked', wait_seconds = 0}, racing) end, 'D:/runs/stale')
  check(json.decode(path.read(path.join(dir_of, 'owner.json'))).token == stale.token, 'a waiter without the reclaim mutex leaves the lock')
  -- A reclaim mutex left by a crashed waiter expires.
  clock = clock + lock.RECLAIM_STALE_S + 1
  local winner = lock.acquire(root, 'live_match', {run = 'D:/runs/winner'}, racing)
  check(winner.token ~= stale.token and not path.is_directory(dir_of .. '.reclaim'), 'an expired reclaim mutex is cleared')
  winner:attach(record(62), 'server')
  alive[62] = false
  -- The lock changes hands between the stale check and the mutex: the late waiter must not remove the new lock.
  local fresh_token
  local late = {}
  for k, v in pairs(racing) do late[k] = v end
  late.process = {validate_owned = process.validate_owned, owned_alive = function(rec)
    if rec.pid == 62 and not fresh_token then
      -- The other waiter takes the lock over right now.
      for file in lfs.dir(dir_of) do if file ~= '.' and file ~= '..' then os.remove(path.join(dir_of, file)) end end
      fresh_token = 'other-waiter'
      path.write(path.join(dir_of, 'owner.json'), json.encode({schema = lock.SCHEMA, name = 'live_match',
        run = 'D:/runs/other', acquired = clock, token = fresh_token}), true)
      return false
    end
    return alive[rec.pid] == true
  end}
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/late', wait_seconds = 0}, late) end, 'D:/runs/other')
  check(json.decode(path.read(path.join(dir_of, 'owner.json'))).token == fresh_token, 'the late waiter leaves the new holder lock')
  winner:release()
  for file in lfs.dir(dir_of) do if file ~= '.' and file ~= '..' then os.remove(path.join(dir_of, file)) end end
  lfs.rmdir(dir_of)
  alive[61], alive[62] = nil, nil
end

-- A release ends its own attached processes before the lock goes (a server still bound to its
-- port made the next run's authority fail, 20261106-084624).
do
  local stopped = {}
  local ending = {
    process = {validate_owned = process.validate_owned, owned_alive = function(record) return alive[record.pid] == true end,
      stop_owned = function(record) stopped[#stopped + 1] = record.pid; alive[record.pid] = nil end},
    getenv = function() return nil end, now = function() return clock end, log = function() end,
  }
  local saved_wait = lock.RELEASE_WAIT_MS
  lock.RELEASE_WAIT_MS = 50
  local holder = lock.acquire(root, 'live_match', {run = 'D:/runs/ending'}, ending)
  holder:attach(record(41), 'server')
  alive[41] = true
  holder:release()
  check(#stopped == 1 and stopped[1] == 41 and not path.is_directory(dir_of), 'a release stops its live attached process, then frees the lock')
  lock.RELEASE_WAIT_MS = saved_wait
end

-- The holder releases between the waiter's check of owner.json and its read (2026-11-24 長槍組: a waiting diag died on
-- path.lua:50 owner.json: No such file or directory). The waiter neither dies nor takes a lock that is still held.
do
  local owner_file = path.join(dir_of, 'owner.json')
  local race
  local racy = setmetatable({read = function(file)
    if race and file == owner_file then local r = race; race = nil; r() end
    return path.read(file)
  end}, {__index = path})
  local racing = setmetatable({path = racy}, {__index = deps})
  -- The whole lock goes between the check and the read: the waiter takes it on its next poll, no abnormal end.
  local first = lock.acquire(root, 'live_match', {run = 'D:/runs/released'}, deps)
  first:attach(record(71), 'server')
  alive[71] = true
  local logged = #logs
  race = function()
    for file in lfs.dir(dir_of) do if file ~= '.' and file ~= '..' then os.remove(path.join(dir_of, file)) end end
    lfs.rmdir(dir_of)
    alive[71] = nil
  end
  local next_ = lock.acquire(root, 'live_match', {run = 'D:/runs/next', wait_seconds = 5}, racing)
  local owner = json.decode(path.read(owner_file))
  check(race == nil and owner.run == 'D:/runs/next' and owner.token == next_.token, 'a waiter takes a lock released mid-read')
  check(owner.previous_abnormal == nil and #logs == logged or not logs[#logs]:find('ABNORMAL', 1, true), 'a lock released mid-read is no abnormal end')
  next_:release()
  -- Only owner.json is gone while the holder's process still runs: the waiter keeps waiting, the lock stays the holder's.
  local held = lock.acquire(root, 'live_match', {run = 'D:/runs/held'}, deps)
  held:attach(record(72), 'server')
  alive[72] = true
  local saved = path.read(owner_file)
  race = function() os.remove(owner_file) end
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/waiter', wait_seconds = 1}, racing) end, '--wait-live-lock')
  check(race == nil and path.is_directory(dir_of) and path.is_file(path.join(dir_of, 'proc-72-1072.json')), 'an unreadable owner.json does not hand over a held lock')
  path.write(owner_file, saved, true)
  alive[72] = nil
  held:release()
  -- A lock directory made a moment ago, owner.json not yet written: still held for the preparation grace.
  check(lfs.mkdir(dir_of), 'a fresh lock directory')
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/early', wait_seconds = 1}, deps) end, '--wait-live-lock')
  check(path.is_directory(dir_of) and not path.is_file(owner_file), 'a fresh lock without owner.json is not taken over')
  lfs.rmdir(dir_of)
end

-- The release records its attached processes; add-to-game waits on exactly those (巡檢 2026-11-24, Error 32).
do
  local saved_wait = lock.RELEASE_WAIT_MS
  lock.RELEASE_WAIT_MS = 50
  local w = lock.acquire(root, 'live_match', {run = 'D:/runs/w1', label = 'w1'}, deps)
  w:attach(record(61), 'unreal')
  alive[61] = false
  w:release()
  local run_, count_ = lock.wait_released_gone(root, 'live_match', 1, deps)
  check(run_ == 'D:/runs/w1' and count_ == 1, 'the release recorded its process and it is gone')
  alive[61] = true
  rejects(function() lock.wait_released_gone(root, 'live_match', 1, deps) end, 'unreal 61')
  alive[61] = false
  local none = lock.acquire(root, 'live_match', {run = 'D:/runs/w2'}, deps)
  none:release()
  local run2, count2 = lock.wait_released_gone(root, 'live_match', 1, deps)
  check(run2 == 'D:/runs/w2' and count2 == 0, 'a release with nothing attached waits on nothing')
  lock.RELEASE_WAIT_MS = saved_wait
end

-- Waiters queue first come, first served (巡檢 2026-11-24: add-to-game waited behind renders and split runs that kept
-- taking live_match the moment it was released).
do
  local queue = dir_of .. '.queue'
  local function queued() local n = 0; if path.is_directory(queue) then for f in lfs.dir(queue) do if f:match('%.json$') then n = n + 1 end end end; return n end
  local function ticket(stamp, pid, label)
    path.mkdir_p(queue)
    local file = path.join(queue, ('%012d-000000000-000000000.json'):format(stamp))
    path.write(file, json.encode({label = label, holder = pid and record(pid) or nil}), true)
    return file
  end
  -- Held; a waiter queues (here: a ticket of a live process); a newcomer goes behind it.
  local held = lock.acquire(root, 'live_match', {run = 'D:/runs/held', label = 'held'}, deps)
  local early = ticket(1, 81, 'add-to-game sasaki')
  alive[81] = true
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/render', label = 'render', wait_seconds = 0}, deps) end, 'queued ahead: add-to-game sasaki')
  check(queued() == 1, 'a newcomer that gives up takes its ticket back out')
  -- The holder releases while a later waiter polls: the free lock stays for the earlier waiter, and the later one
  -- takes it only once that waiter's process is gone.
  local polls, free_while_waiting = 0, false
  local stepping = setmetatable({time = {monotonic_ms = time.monotonic_ms, sleep_ms = function()
    polls = polls + 1
    if polls == 1 then held:release() end
    if polls == 3 then free_while_waiting = not path.is_directory(dir_of) end
    if polls == 5 then alive[81] = false end
    time.sleep_ms(1)
  end}}, {__index = deps})
  local later = lock.acquire(root, 'live_match', {run = 'D:/runs/later', label = 'later', wait_seconds = 30}, stepping)
  check(free_while_waiting and polls >= 5, 'the later waiter waited on a free lock while the earlier waiter lived: ' .. polls)
  check(not path.is_file(early) and queued() == 0, 'the dead earlier ticket is cleared and the winner left the queue')
  later:release()
  alive[81] = nil
  -- A dead ticket does not block anyone: its waiter's process is gone.
  ticket(2, 82, 'killed waiter')
  alive[82] = false
  local through = lock.acquire(root, 'live_match', {run = 'D:/runs/through', wait_seconds = 0}, deps)
  check(queued() == 0, 'a dead ticket is removed and the lock taken at once')
  through:release()
  -- A ticket without a process record counts while its waiter keeps touching it.
  local quiet = ticket(3, nil, 'no record')
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/x', wait_seconds = 0}, deps) end, 'queued ahead: no record')
  lfs.touch(quiet, os.time() - lock.TICKET_STALE_S - 5, os.time() - lock.TICKET_STALE_S - 5)
  local after_quiet = lock.acquire(root, 'live_match', {run = 'D:/runs/y', wait_seconds = 0}, deps)
  check(queued() == 0, 'an untouched ticket past TICKET_STALE_S is removed')
  -- A waiter that gives up (timeout) leaves no ticket behind.
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/z', wait_seconds = 1}, deps) end, '--wait-live-lock')
  check(queued() == 0, 'a timed-out waiter takes its ticket out')
  after_quiet:release()
  -- A nested launcher with the holder's token still joins at once, whatever is queued.
  local parent = lock.acquire(root, 'live_match', {run = 'D:/runs/parent'}, deps)
  ticket(4, 83, 'queued')
  alive[83] = true
  env[lock.TOKEN_ENV.live_match] = parent.token
  local nested = lock.acquire(root, 'live_match', {run = 'D:/runs/parent/p1', wait_seconds = 0}, deps)
  check(nested.joined, 'a nested launcher joins its parent past the queue')
  env = {}
  nested:release();parent:release()
  alive[83] = false
  local cleared = lock.acquire(root, 'live_match', {run = 'D:/runs/cleared', wait_seconds = 0}, deps)
  cleared:release()
  alive[83] = nil
end

-- A lua-host call that fails to start (0xC0000142, katana2h 2026-11-24: two waiters died in host.lua:103) is retried
-- and the wait goes on; one that keeps failing raises, and the waiter's ticket goes with it.
do
  local fails, spins, retried = 0, 0, {}
  local flaky = setmetatable({
    time = {monotonic_ms = time.monotonic_ms, sleep_ms = function(ms)
      if fails > 0 then fails = fails - 1; error('invalid omoba-lua-host response (exit 0xC0000142 STATUS_DLL_INIT_FAILED)') end
      time.sleep_ms(1)
    end},
    spin = function() spins = spins + 1 end,
    log = function(line) retried[#retried + 1] = line end,
  }, {__index = deps})
  local held = lock.acquire(root, 'live_match', {run = 'D:/runs/holder', label = 'holder'}, deps)
  held:attach(record(91), 'server')
  alive[91] = true
  local polls = 0
  local releasing = setmetatable({time = {monotonic_ms = time.monotonic_ms, sleep_ms = function(ms)
    polls = polls + 1
    if polls == 1 then fails = 2 end
    if fails > 0 then fails = fails - 1; error('invalid omoba-lua-host response (exit 0xC0000142 STATUS_DLL_INIT_FAILED)') end
    if polls >= 4 then alive[91] = false; held:release() end
    time.sleep_ms(1)
  end}}, {__index = flaky})
  local waiter = lock.acquire(root, 'live_match', {run = 'D:/runs/waiter', wait_seconds = 30}, releasing)
  local retry_lines = 0
  for _, line in ipairs(retried) do if line:find('lua-host sleep failed', 1, true) then retry_lines = retry_lines + 1 end end
  check(waiter.token and spins == 2 and retry_lines == 2, ('two failed sleeps were retried and the wait went on (spins %d, logged %d)'):format(spins, retry_lines))
  waiter:release()
  alive[91] = nil
  -- Failing every time: raises after HOST_RETRIES attempts, the ticket is taken out.
  local blocker = lock.acquire(root, 'live_match', {run = 'D:/runs/blocker'}, deps)
  blocker:attach(record(92), 'server')
  alive[92] = true
  fails, spins = 1000, 0
  rejects(function() lock.acquire(root, 'live_match', {run = 'D:/runs/doomed', wait_seconds = 30}, flaky) end, 'lua-host sleep failed ' .. lock.HOST_RETRIES .. ' times')
  check(spins == lock.HOST_RETRIES - 1, 'the pause grows between attempts, none after the last: ' .. spins)
  local left = 0
  if path.is_directory(dir_of .. '.queue') then for f in lfs.dir(dir_of .. '.queue') do if f:match('%.json$') then left = left + 1 end end end
  check(left == 0, 'a waiter that died of the host failures leaves no ticket')
  fails = 0
  alive[92] = nil
  blocker:release()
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
print(('machine lock: %d checks passed'):format(checks))
