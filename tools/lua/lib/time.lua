local M = {}
local previous_ms

function M.utc_timestamp()
  return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

function M.monotonic_ms()
  local value=require("tools.lua.lib.host").call("monotonic_ms",{}).milliseconds
  assert(math.type(value)=="integer" and value>=0, "invalid monotonic clock result")
  assert(not previous_ms or value>=previous_ms, "monotonic workflow clock moved backwards")
  previous_ms=value
  return value
end

function M.sleep_ms(ms)
  assert(ms >= 0)
  require("tools.lua.lib.host").call("sleep", { milliseconds = math.floor(ms) })
end

-- Whether FILE is there within MS (at most a minute); one helper process however long it takes.
function M.wait_file(file, ms)
  return require("tools.lua.lib.host").call("wait_file", { path = file, timeout_ms = math.floor(ms) }).found
end

function M.poll(timeout_ms, interval_ms, predicate)
  local deadline = M.monotonic_ms() + timeout_ms
  repeat
    local value = predicate()
    if value then return value end
    M.sleep_ms(interval_ms or 100)
  until M.monotonic_ms() >= deadline
  return nil
end

return M
