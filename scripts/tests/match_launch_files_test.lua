-- 發佈包自帶的開局腳本：共用資料夾在哪、和工作目錄一起算場次、一邊被關掉只影響自己、包裡不放私人檔。
-- 會真的開幾個包裡的 Lua，不開對局。
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local b=require('_bootstrap')
local launch,slots=require('match_launch_files'),require('match_slots')
local path,process,time,platform=b.lib('path'),b.lib('process'),b.lib('time'),b.lib('platform')
local work=path.mkdir_p(path.join(b.root,'target','tests','launch-files-'..os.time()..'-'..math.random(0,99999)))
local host=path.join(work,'package','host')
path.write(path.join(host,'release','omobab.exe'),'x')
path.write(path.join(host,'scripts','hero_dlls.lua'),'return {}')
local ok,why=pcall(launch.make,host)
assert(not ok and tostring(why):find('vcruntime140.dll',1,true) and not launch.has(host),'缺執行元件要停下')
path.write(path.join(work,'package','Windows','vcruntime140.dll'),path.read((os.getenv('SystemRoot') or 'C:/Windows')..'/System32/vcruntime140.dll',true),true,true)
launch.make(host)
assert(#launch.problems(host)==0)

-- 註解裡的 require 不算，追得到間接用到的。
local list=table.concat(launch.scripts(b.root),'\n')
assert(list:find('scripts/moba_host_budget.lua',1,true) and list:find('tools/lua/lib/toml.lua',1,true))

-- 帳號、金鑰、憑證、信箱紀錄、名字清單、私人資料夾都會被抓出來。
assert(#launch.private(host)==0)
for _,name in ipairs{'private/x.txt','release/host.secret','release/root.pem','accounts.jsonl','launch/mail.txt','blocked-names.txt','.run-local/a','backup.key'} do
  path.write(path.join(host,name),'x')
  assert(#launch.private(host)==1,name)
  os.remove(path.join(host,name))
end

-- 用包裡的 Lua 跑一段；env 指定共用資料夾。
local lua=path.join(launch.folder(host),'tools','lua','lua.exe')
local shared=path.mkdir_p(path.join(work,'shared'))
local function script(name,text)
  local file=path.join(work,name..'.lua')
  path.write(file,('package.path=%q..package.path\nlocal b=require("_bootstrap")\n'):format(path.join(launch.folder(host),'scripts')..'/?.lua;')..text)
  return file
end
-- 沒給共用資料夾時：放在工作目錄裡就用工作目錄的；別處就用使用者資料夾的。
local where=script('where','print(b.lib("platform").shared_root(b.root))')
assert(path.absolute((process.run(lua,{where}).stdout:gsub('%s+$',''))):lower()==path.absolute(b.root):lower())
local far=script('far',[[
local p=b.lib('platform')
p.repo_root='Q:\\demo\\host\\launch'
print(p.shared_root('Q:/demo/host/launch'))]])
local home=path.join(work,'user')
assert(process.run(lua,{far},{env={LOCALAPPDATA=home}}).stdout:gsub('[%s]+$',''):gsub('\\','/'):lower()==(home..'/omoba-play'):gsub('\\','/'):lower())

-- 包裡那份先登記一場，工作目錄這邊看得到，算進上限，配到不同的埠。
local hold=script('hold',[[
local slot <close> = require('match_slots').acquire(b.root,{run=arg[1],label='包裡',wait_seconds=0})
io.open(arg[1],'w'):write(tostring(slot.block)):close()
while true do b.lib('time').sleep_ms(200) end]])
local function start(name)
  local file=path.join(work,name..'.txt')
  local _,record=process.spawn_owned(lua,{hold,file},{cwd=work,env={OMOBA_SHARED_ROOT=shared},stdout=path.join(work,name..'.out'),stderr=path.join(work,name..'.err')})
  assert(time.poll(30000,100,function() return path.is_file(file) and path.read(file)~='' end),path.read(path.join(work,name..'.err')))
  return record,tonumber(path.read(file))
end
local first,one=start('one')
local rows=slots.list(shared)
assert(#rows==1 and rows[1].block==one)
do
  local mine <close> = slots.acquire(shared,{run=work,label='工作目錄',wait_seconds=0})
  assert(mine.block~=one)
  local limit=script('limit',[[
local ok,why=pcall(require('match_slots').acquire,b.root,{run='x',label='第三場',wait_seconds=0})
print(ok,why)]])
  local third=process.run(lua,{limit},{env={OMOBA_SHARED_ROOT=shared,OMOBA_MATCH_LIMIT='2'}}).stdout
  assert(third:find('false',1,true) and third:find('上限 2',1,true),third)
  -- 包裡那一場被直接結束，這邊的還在；反過來也一樣。
  process.stop_owned(first)
  assert(time.poll(10000,100,function() local now=slots.list(shared);return #now==1 and now[1].block==mine.block end))
end
local second,two=start('two')
do local mine <close> = slots.acquire(shared,{run=work,label='工作目錄',wait_seconds=0}) end
rows=slots.list(shared)
assert(#rows==1 and rows[1].block==two and process.owned_alive(second),'這邊放掉，包裡那一場不受影響')
process.stop_owned(second)
time.sleep_ms(300)
launch.remove(work)
print('match_launch_files tests passed')
