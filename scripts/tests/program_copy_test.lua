-- 執行用副本（program_copy.lua）：相同不重寫、被占住會等、等不到就說清楚。
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local copy=require('program_copy')
local b=require('_bootstrap')
local path,time=b.lib('path'),b.lib('time')
local root=path.join(b.root,'target','tests','program-copy-'..os.time()..'-'..math.random(0,99999))
local from,to=path.join(root,'new.exe'),path.join(root,'bin','run.exe')
path.write(from,'one\r\n\0x',false,true)

copy.refresh(from,to)
assert(path.read(to,true)=='one\r\n\0x')

local write,sleep=path.write,time.sleep_ms
local tries,busy=0,0
path.write=function(file,...)
  if file==to then tries=tries+1;if tries<=busy then error(file..': Permission denied') end end
  return write(file,...)
end
time.sleep_ms=function() end

copy.refresh(from,to)
assert(tries==0,'內容相同不該重寫')

write(from,'two',true,true);busy=3
copy.refresh(from,to)
assert(tries==4 and path.read(to,true)=='two','被占住要重試到成功')

write(from,'three',true,true);tries,busy=0,math.huge
local ok,why=pcall(copy.refresh,from,to,0)
assert(not ok and why:find('Permission denied',1,true) and path.read(to,true)=='two')
path.write,time.sleep_ms=write,sleep
print('program copy tests passed')
