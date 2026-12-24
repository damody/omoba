-- 真的開程式：一個自己以非 0 結束、一個被腳本收掉、一個不歸這裡管。
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local b=require('_bootstrap')
local path,process,time,json=b.lib('path'),b.lib('process'),b.lib('time'),b.lib('json')
local exits=require('omfre_exit_codes')
local lua=b.lib('platform').lua_executable

assert(exits.describe(0)=='0' and exits.describe(0xC0000005):find('存取違規') and exits.describe(0xC0000001)=='0xC0000001')
local root=path.mkdir_p(path.join(b.root,'target','tests','omfre-exits-'..os.time()..'-'..time.monotonic_ms()))
local output=path.mkdir_p(path.join(root,'p1'))
local proxy,finish=exits.watch(process,time,output)
local function spawn(label,code)
  local _,record=proxy.spawn_owned(lua,{'-e',code},{cwd=b.root,stdout=path.join(output,label..'.stdout.log'),stderr=path.join(output,label..'.stderr.log')})
  return record
end
local crashed=spawn('unreal-p1','os.exit(-1073741819)')
local stopped=spawn('runtime-p1','while true do end')
local server=spawn('server','os.exit(3)')
assert(process.wait_owned(crashed,20000) and process.wait_owned(server,20000))
assert(proxy.owned_alive(stopped) and not proxy.owned_alive(crashed))
proxy.stop_owned(stopped)
local problem=finish()
assert(problem and problem:find('unreal%-p1') and problem:find('存取違規') and not problem:find('runtime') and not problem:find('server'),problem)
local rows=json.read(path.join(output,'client-exits.json')).processes
assert(#rows==2 and rows[1].exit_code==0xC0000005 and not rows[1].stopped_by_launcher and rows[2].stopped_by_launcher)
assert(rows[1].ended>=rows[1].started)
local lines=exits.report(root)
assert(#lines==2 and lines[1]:find('^p1 unreal%-p1：自己結束') and lines[2]:find('由腳本收掉'),table.concat(lines,'\n'))
print('omfre_exit_codes_test ok');print(table.concat(lines,'\n'))
