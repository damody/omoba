-- 大型建置的號碼牌（build_slot.lua）：名額、先到先得、持有者消失時接手、巢狀不重複占位、用完一定放掉。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,lfs=b.lib('path'),require('lfs')
local slots=require('build_slot')
local root=path.mkdir_p(path.join(b.root,'target','build-slot-test-'..os.time()..'-'..math.random(0,99999)))
local base,queue=path.join(root,'target','locks','big-build'),path.join(root,'target','locks','big-build.queue')
local now,alive,on_sleep=1000,{},nil
local function deps(pid,extra)
  alive[pid]=true
  local d={limit=2,log=function() end,getenv=function() end,
    process={inherited={},inspect_owned=function(id) return alive[id] and {} or nil end},
    caller=function() return {pid=pid,creation_token='5',executable='C:/lua.exe'} end,
    time={monotonic_ms=function() now=now+1;return now end,sleep_ms=function(ms) now=now+ms;if on_sleep then on_sleep() end end,utc_timestamp=function() return 'T' end}}
  for key,value in pairs(extra or {}) do d[key]=value end
  return d
end
local function count(dir,pattern) local n=0;for name in lfs.dir(dir) do if name:match(pattern) then n=n+1 end end;return n end
-- 每個 acquire 模擬不同的程序：模組記得「這個程序拿著的號碼」，所以各用一份新載入的模組。
local function other() package.loaded.build_slot=nil;return require('build_slot') end

local a=other().acquire(root,'甲',deps(1))
local second=other().acquire(root,'乙',deps(2))
assert(count(base,'^%d+$')==2 and count(queue,'%.txt$')==0)
-- 滿了：等到有人放掉才拿到。
local slept=0
on_sleep=function() slept=slept+1;if slept==3 then a.release() end end
local third=other().acquire(root,'丙',deps(3))
assert(slept==3 and count(base,'^%d+$')==2)
-- 逾時會收掉自己的號碼牌，不擋後面的人。
on_sleep=nil
local ok,why=pcall(other().acquire,root,'丁',deps(4,{wait_ms=5000}))
assert(not ok and tostring(why):find('逾時',1,true) and count(queue,'%.txt$')==0)
-- 先到先得：前面還有活著的號碼牌時，就算有空位也不插隊；那個程序結束就輪到。
second.release()
path.write(path.join(queue,'000000000001-000000000001-000000001.txt'),'早來的\n9\n5\n',true)
alive[9]=true;slept=0
on_sleep=function() slept=slept+1;if slept==2 then alive[9]=nil end end
local fifth=other().acquire(root,'戊',deps(5))
assert(slept==2,'沒有插隊')
-- 持有的程序被殺或斷電：下一個接手。
alive[3]=nil;on_sleep=function() error('不該等') end
local sixth=other().acquire(root,'己',deps(6))
assert(path.read(path.join(sixth.dir,'owner.txt')):match('^己\n') and count(base,'^%d+$')==2 and count(base,'gone')==0)
third.release() -- 舊持有者就算還在跑收尾，也不能放掉別人的位子
assert(path.is_file(path.join(sixth.dir,'owner.txt')),'別人的位子不動')
-- 巢狀：同一程序與它啟動的程序都加入，不再占位，也不會放掉上層的。
local mine=other()
fifth.release()
local outer_deps=deps(7);local outer=mine.acquire(root,'外層',outer_deps)
do local inner <close> = mine.acquire(root,'內層',deps(7));assert(inner.joined) end
local token=outer_deps.process.inherited[mine.TOKEN_ENV];assert(token==outer.token)
do local child <close> = other().acquire(root,'子程序',deps(8,{getenv=function(name) return name==mine.TOKEN_ENV and token or nil end}));assert(child.joined) end
assert(count(base,'^%d+$')==2)
-- 出錯也會放。
outer.release();assert(outer_deps.process.inherited[mine.TOKEN_ENV]==nil)
assert(not pcall(function() local held <close> = other().acquire(root,'失敗',deps(10));error('建置失敗') end) and count(base,'^%d+$')==1)
-- 拿到位子的瞬間就被殺：空位放一陣子才收回。
assert(lfs.mkdir(path.join(base,'2')) or lfs.mkdir(path.join(base,'1')))
local empty=path.is_file(path.join(base,'1','owner.txt')) and '2' or '1'
on_sleep=nil
assert(not pcall(other().acquire,root,'庚',deps(11,{wait_ms=5000})),'剛拿到的不能搶')
local patient=other();patient.EMPTY_S=-1
local seventh=patient.acquire(root,'庚',deps(11,{wait_ms=5000}));assert(seventh.dir:sub(-1)==empty)
local building,waiting=slots.list(root,deps(12));assert(#building==2 and #waiting==0)
assert(other().acquire(root,'不限',deps(13,{limit=0})).token==nil)
assert(not pcall(slots.run,root,{'tools/lua/lua.exe','x.lua'}),'自己的 Lua 工具不能包')
seventh.release();sixth.release()
assert(count(base,'^%d+$')==0)
-- 建置目錄在發佈包裡就拒絕，而且不占號碼；上限關掉時也一樣要擋。
local host=path.mkdir_p(path.join(root,'pkg','host','release'))
path.write(path.join(root,'pkg','host','host.json'),'{}',true)
local function aimed(name,dir,limit) return deps(14,{limit=limit,getenv=function(key) return key==name and dir or nil end}) end
for _,dir in ipairs({path.join(root,'pkg','host'),host,path.join(root,'pkg'),path.join(root,'pkg','host')..'/'}) do
  for _,name in ipairs(slots.TARGET_ENVS) do
    local fine,why=pcall(other().acquire,root,'編進包裡',aimed(name,dir));assert(not fine and why:find(name,1,true),dir)
  end
end
assert(not pcall(other().acquire,root,'編進包裡',aimed('CARGO_TARGET_DIR',host,0)) and count(base,'^%d+$')==0)
do local fine <close> = other().acquire(root,'自己的目錄',aimed('CARGO_TARGET_DIR',path.join(root,'mine')));assert(fine.token) end
local function rm(dir) for name in lfs.dir(dir) do if name~='.' and name~='..' then local e=path.join(dir,name);if lfs.attributes(e,'mode')=='directory' then rm(e) else os.remove(e) end end end;lfs.rmdir(dir) end
rm(root)
print('build slot: passed')
