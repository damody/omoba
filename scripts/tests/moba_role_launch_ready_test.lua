package.path='scripts/?.lua;'..package.path
local launch=require('moba_role_launch')
local b=require('_bootstrap')
local path=b.lib('path')

-- A runtime started on a bound port but before the authority's script registry is loaded is refused for good
-- (SCRIPT_MODULES_HASH_MISMATCH): the launcher waits for the tick broadcaster line first.
local dir=path.mkdir_p(path.join(b.root,'target','tests','moba_role_launch_ready'))
local out=path.join(dir,'server.stdout.log')
local now=0
local fake_time={monotonic_ms=function() return now end,sleep_ms=function(ms) now=now+ms end}
local alive=true
local fake_process={owned_alive=function() return alive end}

-- Ready once the line shows up (here: written after a few polls).
path.write(out,'KCP listener bound on 127.0.0.1:57061\n',true)
local polls=0
local slow_time={monotonic_ms=fake_time.monotonic_ms,sleep_ms=function(ms)
  now=now+ms;polls=polls+1
  if polls==5 then path.write(out,'KCP listener bound on 127.0.0.1:57061\n'..launch.SERVER_READY_LINE..' at 60Hz\n',true) end
end}
assert(launch.wait_server_ready({},out,fake_process,slow_time)==true)
assert(polls==5,'returned before the authority was ready')

-- Never ready: give up at the timeout and go on as before.
now=0
path.write(out,'KCP listener bound on 127.0.0.1:57061\n',true)
assert(launch.wait_server_ready({},out,fake_process,fake_time)==false)
assert(now>=launch.SERVER_READY_TIMEOUT_MS)

-- An authority that exits while starting is an error, not a wait.
now=0;alive=false
local ok,err=pcall(launch.wait_server_ready,{},out,fake_process,fake_time)
assert(not ok and tostring(err):find('exited before it was ready',1,true),tostring(err))

print('moba_role_launch_ready_test ok')
