-- Machine-wide exclusive locks for workloads that must not overlap (E197). Two live
-- split topologies (one authority and two Unreal renderers each) ran at the same time and
-- every result measured the other's CPU contention, because "one live match at a time"
-- relied on each session remembering to check tasklist.
--
--   live_match   everything that opens Unreal or needs the GPU to itself: matches with the Unreal frontend
--                (run_moba_role_ue, run_moba_split_local), editor exports and captures, FlowHMR inference and
--                import. Matches with the omfre frontend do NOT take it: any number run side by side, each with
--                its own registration (match_slots.lua, W17 2026-12-24), built on the functions of this file
--   performance  one performance measurement at a time (verify_moba_local_baseline)
--   fx_record    one effect recording at a time (fx_pipeline's record step, the recording and the clean-up after it;
--                batch117: two recording queues ran side by side on 2026-11-20 and one queue's clean-up deleted the
--                script DLLs of the other's running match in the same output folder)
--
-- The lock is target/locks/<name> (mkdir is atomic). owner.json names the holder's run
-- directory; every process the holder starts is attached as proc-<pid>-<token>.json with
-- its exact identity (pid, creation token, executable). The holder is alive while any
-- attached process is; when none is, the lock is stale and the next launch takes it over.
-- Before the first process is attached a lock counts as held for PREPARE_GRACE_S (or the
-- holder's own grace_seconds).
-- A launcher that starts nested launchers passes its token in the environment
-- (guard:env()); a nested launcher with that token joins the lock instead of queueing
-- behind its own parent.
--
-- A holder that ends normally removes the lock. One taken over as stale ended abnormally
-- (its processes vanished, or none was attached within the grace): the taking launcher logs
-- it, records it as previous_abnormal in its own owner.json, appends it to
-- target/locks/<name>.history.jsonl (every acquire, release and abnormal end) and writes
-- machine-lock-abnormal.json into the stale run's directory, so the next holder and a later
-- investigation both see which run was cut short.
local M = {}

M.PREPARE_GRACE_S = 300
M.POLL_MS = 2000
-- A release waits this long for its attached processes to end, then stops them and waits again.
M.RELEASE_WAIT_MS, M.RELEASE_POLL_MS = 15000, 200
M.TOKEN_ENV = {match = 'OMOBA_MATCH_SLOT', live_match = 'OMOBA_LIVE_MATCH_LOCK', performance = 'OMOBA_PERFORMANCE_LOCK', fx_record = 'OMOBA_FX_RECORD_LOCK'}
M.SCHEMA = 'omoba-machine-lock/1'
-- A take-over runs inside <lock>.reclaim; one left behind by a crashed waiter is cleared after this long.
M.RECLAIM_STALE_S, M.RECLAIM_POLL_MS = 30, 200

-- The clock and the sleep are lua-host calls, a new process each (tools/lua/lib/host.lua). Several waiters polling at
-- once, one of those processes can fail to start (0xC0000142 STATUS_DLL_INIT_FAILED, katana2h 2026-11-24: two queued
-- launches died in host.lua:103 while waiting for live_match). A failed call is retried HOST_RETRIES times with a
-- growing pause (HOST_RETRY_MS x attempt, a busy wait: the sleep itself is the failing call) before it raises.
M.HOST_RETRIES, M.HOST_RETRY_MS = 5, 500
local function busy_wait(ms) local stop = os.clock() + ms / 1000; while os.clock() < stop do end end
local function retrying(fn, what, log, spin)
  return function(...)
    local err
    for attempt = 1, M.HOST_RETRIES do
      local ok, value = pcall(fn, ...)
      if ok then return value end
      err = value
      if attempt < M.HOST_RETRIES then
        log(('[machine-lock] %s failed (%s); retry %d of %d'):format(what, tostring(err):sub(1, 160), attempt, M.HOST_RETRIES - 1))
        spin(M.HOST_RETRY_MS * attempt)
      end
    end
    error(('%s failed %d times: %s'):format(what, M.HOST_RETRIES, tostring(err)), 0)
  end
end

local function deps_of(deps)
  deps = deps or {}
  local b = require('_bootstrap')
  local log = deps.log or print
  local time = deps.time or b.lib('time')
  local spin = deps.spin or busy_wait
  return {
    path = deps.path or b.lib('path'),
    json = deps.json or b.lib('json'),
    lfs = deps.lfs or require('lfs'),
    process = deps.process or b.lib('process'),
    time = time.retrying and time or {retrying = true,
      monotonic_ms = retrying(time.monotonic_ms, 'lua-host clock', log, spin),
      sleep_ms = retrying(time.sleep_ms, 'lua-host sleep', log, spin)},
    log = log,
    getenv = deps.getenv or os.getenv,
    now = deps.now or os.time,
    used_ports = deps.used_ports,
    -- The holder's own process (lua-host caller_owned, as build_lock): alive while it is, whatever its children do.
    caller = deps.caller or function() return require('tools.lua.lib.host').call('caller_owned', {}) end,
  }
end

M.deps = deps_of

function M.dir(root, name, deps)
  local d = deps_of(deps)
  assert(M.TOKEN_ENV[name], 'unknown machine lock: ' .. tostring(name))
  return d.path.join(require('tools.lua.lib.platform').shared_root(root), 'target', 'locks', name)
end

local function read_json(d, file)
  if not d.path.is_file(file) then return nil end
  -- The holder can release between the check and the read (2026-11-24 長槍組: a waiting diag died on
  -- path.lua:50 owner.json: No such file or directory). Unreadable reads as absent: holder_alive then goes by the
  -- directory's age, so a lock taken a moment ago and not yet written still counts as held.
  local read_ok, text = pcall(d.path.read, file)
  if not read_ok then return nil end
  local ok, value = pcall(d.json.decode, text)
  return ok and type(value) == 'table' and value or nil
end

function M.read_owner(dir, deps)
  local d = deps_of(deps)
  return read_json(d, d.path.join(dir, 'owner.json'))
end

local function attached(d, dir)
  local records = {}
  if not d.path.is_directory(dir) then return records end
  for name in d.lfs.dir(dir) do
    if name:match('^proc%-.+%.json$') then
      local record = read_json(d, d.path.join(dir, name))
      if record then records[#records + 1] = record end
    end
  end
  table.sort(records, function(a, b) return tostring(a.pid) < tostring(b.pid) end)
  return records
end

function M.attached(dir, deps) return attached(deps_of(deps), dir) end

-- Whether the holder of DIR still runs; a record that no longer validates counts as gone.
function M.holder_alive(dir, owner, deps)
  local d = deps_of(deps)
  -- The launcher that took the lock still runs: it releases when it is done. Its attached children ending first is
  -- the normal end of a render, not an abnormal one (2026-11-16: a flowhmr render was taken over in the second
  -- between its UE child exiting and its own release).
  if owner and type(owner.holder) == 'table' then
    local ok, alive = pcall(d.process.owned_alive, owner.holder)
    if ok and alive then return true end
  end
  local records = attached(d, dir)
  local unknown = false
  for _, record in ipairs(records) do
    local ok, alive = pcall(d.process.owned_alive, record)
    if ok and alive then return true end
    if not ok then unknown = true end
  end
  -- A query that fails is not proof the process ended: when Windows cannot start the query process
  -- (0xC0000142, 2026-11-17 miyamoto_musashi k2) every live record would read as gone and the lock
  -- would be taken over mid-recording. Treat it as still running and ask again on the next poll.
  if unknown then return true end
  if #records > 0 then return false end
  local since = owner and tonumber(owner.acquired) or d.lfs.attributes(dir, 'modification') or 0
  local grace = owner and math.tointeger(owner.grace_seconds) or M.PREPARE_GRACE_S
  return d.now() - since < grace
end

function M.describe(dir, owner, deps)
  local d = deps_of(deps)
  local pids = {}
  for _, record in ipairs(attached(d, dir)) do pids[#pids + 1] = ('%s %s'):format(record.label or '?', tostring(record.pid)) end
  return ('run %s (%s, since %s; processes: %s)'):format(owner and owner.run or '?', owner and owner.label or 'unknown holder',
    owner and owner.acquired and os.date('!%Y-%m-%dT%H:%M:%SZ', owner.acquired) or '?',
    #pids > 0 and table.concat(pids, ', ') or 'none attached yet')
end

local function history(d, dir, row)
  row.at = row.at or d.now()
  local file = assert(io.open(dir .. '.history.jsonl', 'ab'))
  file:write(d.json.encode(row), '\n')
  file:close()
end

M.history = history

-- Why a stale holder counts as ended: its attached processes are gone, or none was attached.
local function abnormal_end(d, dir, owner)
  local records = attached(d, dir)
  local processes = {}
  for _, record in ipairs(records) do processes[#processes + 1] = {label = record.label, pid = record.pid} end
  return {event = 'abnormal_end', run = owner and owner.run, label = owner and owner.label,
    acquired = owner and owner.acquired, token = owner and owner.token, detected_at = d.now(),
    reason = #records > 0 and 'every attached process ended without the holder releasing the lock'
      or 'no process was attached within the grace', processes = processes}
end

local function remove_dir(d, dir)
  if not d.path.is_directory(dir) then return end
  for name in d.lfs.dir(dir) do
    if name ~= '.' and name ~= '..' then os.remove(d.path.join(dir, name)) end
  end
  d.lfs.rmdir(dir)
end

-- Clears the registration in DIR, whose holder is gone, and records its abnormal end in BASE.history.jsonl and in
-- the cut-short run's directory. The caller makes sure nobody else is clearing DIR. Returns the record.
function M.end_abnormal(dir, owner, deps, base)
  local d = deps_of(deps)
  local row = abnormal_end(d, dir, owner)
  d.log(('[%s] ABNORMAL END of the previous holder (%s): %s'):format(base and 'match' or dir:match('[^/\\]+$') .. '-lock',
    row.reason, M.describe(dir, owner, d)))
  remove_dir(d, dir)
  history(d, base or dir, row)
  if owner and type(owner.run) == 'string' and d.path.is_directory(owner.run) then
    pcall(d.path.write, d.path.join(owner.run, 'machine-lock-abnormal.json'), d.json.encode(row), true)
  end
  return row
end

local Guard = {}
Guard.__index = Guard
Guard.__close = function(self) self:release() end

-- Attaches a started process (an owned record) to the lock.
function Guard:attach(record, label)
  local d = self.deps
  record = d.process.validate_owned(record)
  record.label = label or record.label
  if not d.path.is_directory(self.dir) then return end
  d.path.write(d.path.join(self.dir, ('proc-%d-%s.json'):format(record.pid, record.creation_token)), d.json.encode(record), true)
end

-- Environment for nested launchers that belong to this holder.
function Guard:env()
  return {[M.TOKEN_ENV[self.name]] = self.token}
end

-- Only the holder that took the lock removes it (a joined launcher leaves it to its parent;
-- a lock taken over after this holder was considered stale is not this holder's).
function Guard:release()
  if self.released then return end
  self.released = true
  if self.joined then return end
  local d = self.deps
  local owner = read_json(d, d.path.join(self.dir, 'owner.json'))
  if owner and owner.token == self.token then
    -- The next holder starts as soon as the lock is gone: this holder's processes end first, or
    -- they still hold its ports (a spotlight server kept 57461 one second past the release and
    -- the next run's authority could not bind it, ishikawa_kazumasa 20261106-084624).
    local function any_alive()
      for _, record in ipairs(attached(d, self.dir)) do
        local ok, alive = pcall(d.process.owned_alive, record)
        if ok and alive then return record end
      end
    end
    local started = d.time.monotonic_ms()
    while any_alive() and d.time.monotonic_ms() - started < M.RELEASE_WAIT_MS do d.time.sleep_ms(M.RELEASE_POLL_MS) end
    if d.process.stop_owned then
      for _, record in ipairs(attached(d, self.dir)) do
        local ok, alive = pcall(d.process.owned_alive, record)
        if ok and alive then pcall(d.process.stop_owned, record) end
      end
      while any_alive() and d.time.monotonic_ms() - started < 2 * M.RELEASE_WAIT_MS do d.time.sleep_ms(M.RELEASE_POLL_MS) end
    end
    -- Every process this holder attached, with its identity: the next holder can check they are really gone (a
    -- survivor past the stop still holds files; add-to-game's Error 32, wait_released_gone).
    local processes = {}
    for _, record in ipairs(attached(d, self.dir)) do processes[#processes + 1] = record end
    remove_dir(d, self.dir)
    history(d, self.history_base or self.dir, {event = 'released', run = owner.run, label = owner.label, token = owner.token, processes = processes})
    if self.after_release then self.after_release() end
  end
end

-- The processes the last release recorded (scripts/flowhmr_clip.lua add-to-game, 巡檢 2026-11-24): wait until each is
-- gone by its identity (pid and creation token), at most TIMEOUT_S; returns the run released and how many it waited
-- on, or raises naming the ones still alive. No process listing: only what the holder itself attached.
function M.wait_released_gone(root, name, timeout_s, deps)
  local d = deps_of(deps)
  local file = M.dir(root, name, d) .. '.history.jsonl'
  if not d.path.is_file(file) then return nil, 0 end
  local last
  for line in d.path.read(file):gmatch('[^\n]+') do
    local ok, row = pcall(d.json.decode, line)
    if ok and type(row) == 'table' and row.event == 'released' then last = row end
  end
  if not last then return nil, 0 end
  local records = type(last.processes) == 'table' and last.processes or {}
  local function alive()
    local left = {}
    for _, record in ipairs(records) do
      local ok, yes = pcall(d.process.owned_alive, record)
      if ok and yes then left[#left + 1] = ('%s %s'):format(record.label or '?', tostring(record.pid)) end
    end
    return left
  end
  local started = d.time.monotonic_ms()
  local left = alive()
  while #left > 0 and d.time.monotonic_ms() - started < (timeout_s or 600) * 1000 do
    d.time.sleep_ms(M.RELEASE_POLL_MS * 5)
    left = alive()
  end
  assert(#left == 0, ('%s: the last holder (%s) still has processes running: %s'):format(name, tostring(last.run), table.concat(left, ', ')))
  return last.run, #records
end

-- Waiters queue first come, first served (巡檢 2026-11-24, as build_lock's E462): polling mkdir alone let whoever
-- polled first after a release win, and add-to-game waited from 18:24 while renders and split runs kept taking
-- live_match (the second starvation that day). A waiter that finds the lock taken leaves a ticket in <lock>.queue
-- (named by its time, so the names sort in arrival order) and tries the lock only when no live ticket is ahead of it.
-- A ticket is live while its waiter's process runs (the waiter's own owned record); a failed liveness query counts as
-- live; a ticket without a process record counts while its waiter keeps touching it (TICKET_STALE_S).
M.TICKET_STALE_S = 60

local function ticket_alive(d, file)
  local ticket = read_json(d, file)
  if ticket and type(ticket.holder) == 'table' then
    local ok, alive = pcall(d.process.owned_alive, ticket.holder)
    return not ok or alive
  end
  local modified = d.lfs.attributes(file, 'modification')
  return modified ~= nil and os.time() - modified <= M.TICKET_STALE_S
end

-- Whether OWN (nil: a newcomer without a ticket) may try the lock: no live ticket queued before it. Dead tickets ahead
-- are removed. Returns the decision and the labels of the live tickets ahead.
-- PASS (optional): PASS(ticket) is true for a waiter that could not go now anyway, so it holds nobody up.
local function first_in_line(d, queue, own, pass)
  if not d.path.is_directory(queue) then return true, {} end
  local names = {}
  for name in d.lfs.dir(queue) do if name:match('%.json$') then names[#names + 1] = name end end
  table.sort(names)
  local own_name = own and own:match('[^/\\]+$')
  local ahead = {}
  for _, name in ipairs(names) do
    if name == own_name then break end
    local file = d.path.join(queue, name)
    if ticket_alive(d, file) then
      local ticket = read_json(d, file)
      if not (pass and ticket and pass(ticket)) then ahead[#ahead + 1] = ticket and (ticket.label or ticket.run) or name end
    else
      os.remove(file)
    end
  end
  return #ahead == 0, ahead
end

M.first_in_line = first_in_line

-- ACQUIRED is the holder's acquire time (os.time seconds, from owner.json for a joined guard):
-- a launch measures its time limits from it (E322), so startup inside the lock counts.
local function guard(d, name, dir, token, joined, acquired)
  return setmetatable({deps = d, name = name, dir = dir, token = token, joined = joined, acquired = acquired}, Guard)
end

M.guard = guard

-- OPTIONS: run (the run directory), label, wait_seconds (0 refuses at once), wait_flag (named
-- in the refusal), grace_seconds (how long a holder that never attaches a process, such as one
-- that only runs synchronous children, counts as held; default PREPARE_GRACE_S).
-- Returns a to-be-closed guard: `local lock <close> = machine_lock.acquire(...)`.
function M.acquire(root, name, options, deps)
  local d = deps_of(deps)
  options = options or {}
  local dir = M.dir(root, name, d)
  local wait = options.wait_seconds or 0
  assert(math.type(wait) == 'integer' and wait >= 0, 'lock wait must be whole seconds')
  d.path.mkdir_p(d.path.parent(dir))
  local inherited = d.getenv(M.TOKEN_ENV[name])
  local started = d.time.monotonic_ms()
  local announced = false
  local previous
  local queue, ticket = dir .. '.queue', nil
  local function leave_queue() if ticket then os.remove(ticket); ticket = nil end end
  -- Whatever ends the wait (acquired, joined, timed out, an error) takes the ticket out of the queue.
  local _queued <close> = setmetatable({}, {__close = function() leave_queue() end})
  local function take_ticket()
    if ticket and d.path.is_file(ticket) then
      d.lfs.touch(ticket)
      return
    end
    if ticket then d.log(('[%s-lock] queue ticket removed by another waiter; queueing again'):format(name)) end
    d.path.mkdir_p(queue)
    local ok_h, holder = pcall(d.caller)
    ticket = d.path.join(queue, ('%012d-%09d-%09d.json'):format(os.time(), d.time.monotonic_ms() % 1000000000, math.random(0, 999999999)))
    d.path.write(ticket, d.json.encode({label = options.label, run = options.run, at = d.now(),
      holder = ok_h and type(holder) == 'table' and holder or nil}), true)
  end
  local function wait_or_fail(owner, ahead)
    local waiting = M.describe(dir, owner, d)
    if ahead and #ahead > 0 then waiting = waiting .. ('; queued ahead: %s'):format(table.concat(ahead, ', ')) end
    if (d.time.monotonic_ms() - started) // 1000 >= wait then
      leave_queue()
      error(('another live workload holds the %s lock: %s\nOnly one may run on this machine at a time; '
        .. 'wait for it to finish (or pass %s SECONDS). Lock: %s'):format(name, waiting,
        options.wait_flag or '--wait-live-lock', dir), 0)
    end
    if not announced then
      d.log(('[%s-lock] held by %s; waiting up to %d s'):format(name, waiting, wait))
      announced = true
    end
  end
  while true do
    local first, ahead = first_in_line(d, queue, ticket)
    if first and d.lfs.mkdir(dir) then
      leave_queue()
      local token = ('%d-%d-%d'):format(d.now(), d.time.monotonic_ms(), math.random(0, 999999999))
      local acquired = d.now()
      local ok_h, holder = pcall(d.caller)
      d.path.write(d.path.join(dir, 'owner.json'), d.json.encode({schema = M.SCHEMA, name = name,
        run = options.run, label = options.label, acquired = acquired, token = token,
        holder = ok_h and type(holder) == 'table' and holder or nil,
        grace_seconds = options.grace_seconds, previous_abnormal = previous}), true)
      history(d, dir, {event = 'acquired', run = options.run, label = options.label, token = token})
      if announced then d.log(('[%s-lock] acquired after %d s'):format(name, (d.time.monotonic_ms() - started) // 1000)) end
      return guard(d, name, dir, token, false, acquired)
    end
    local owner = read_json(d, d.path.join(dir, 'owner.json'))
    if inherited and owner and owner.token == inherited then
      leave_queue()
      return guard(d, name, dir, inherited, true, tonumber(owner.acquired))
    end
    take_ticket()
    if not d.path.is_directory(dir) then
      -- Free, but an earlier waiter goes first (or another took it between mkdir and here).
      wait_or_fail(owner, ahead)
      d.time.sleep_ms(M.POLL_MS)
    elseif not M.holder_alive(dir, owner, d) then
      -- One waiter at a time takes a stale lock over (mkdir of <lock>.reclaim is atomic), and only the stale holder it
      -- read: two waiters both removing the lock let the second remove the first's fresh one, and both ran on the GPU
      -- (2026-11-16 巡檢：flowhmr infer 與 split_local 同一秒都拿到鎖).
      local reclaim = dir .. '.reclaim'
      local rmod = d.lfs.attributes(reclaim, 'modification')
      if rmod and d.now() - rmod > M.RECLAIM_STALE_S then d.lfs.rmdir(reclaim) end
      if d.lfs.mkdir(reclaim) then
        local again = read_json(d, d.path.join(dir, 'owner.json'))
        local same = (again and again.token) == (owner and owner.token)
        if same and d.path.is_directory(dir) and not M.holder_alive(dir, again, d) then
          previous = M.end_abnormal(dir, owner, d)
        end
        d.lfs.rmdir(reclaim)
      else
        -- Another waiter is taking it over; whoever ends up holding it is a holder this launch waits for.
        wait_or_fail(owner, ahead)
        d.time.sleep_ms(M.RECLAIM_POLL_MS)
      end
    else
      wait_or_fail(owner, ahead)
      d.time.sleep_ms(M.POLL_MS)
    end
  end
end

-- `--wait-live-lock SECONDS` as an integer (nil when absent).
function M.wait_seconds(raw)
  if raw == nil then return nil end
  local seconds = type(raw) == 'string' and raw:match('^%d+$') and math.tointeger(tonumber(raw))
  assert(seconds and seconds <= 24 * 3600, '--wait-live-lock must be 0..86400 whole seconds')
  return seconds
end

return M
