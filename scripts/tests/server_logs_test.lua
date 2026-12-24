-- 後端紀錄檔的定期清理（server_logs.lua）：只刪過期、沒人用的 requests.log*，其他都不動。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,lfs=b.lib('path'),require('lfs')
local logs=require('server_logs')
local root=path.mkdir_p(path.join(b.root,'target','server-logs-test-'..os.time()..'-'..math.random(0,99999)))
local now=os.time()
local env,live,lines={},{},{}
local deps={now=function() return now end,getenv=function(name) return env[name] end,log=function(line) lines[#lines+1]=line end,
  live=function() return live end}
local OLD=now-10*86400
local function run(name,age)
  local dir=path.mkdir_p(path.join(root,'runs',name))
  for _,file in ipairs{'requests.log','requests.log.1','server.stdout.log','accepted-inputs.jsonl','shot.png','launch-plan.json'} do
    path.write(path.join(dir,file),name..file,true)
    lfs.touch(path.join(dir,file),age,age)
  end
  logs.note(root,path.join(dir,'requests.log'),{now=function() return age end,getenv=deps.getenv})
  return dir
end
local function has(dir,file) return path.is_file(path.join(dir,file)) end
local function notes() local n=0;for name in lfs.dir(path.join(root,'target','server-logs')) do if name:match('%.txt$') then n=n+1 end end;return n end

local old,fresh,busy=run('old',OLD),run('fresh',now-86400),run('busy',OLD)
live={path.join(root,'runs','busy')}
local direct=path.mkdir_p(path.join(root,'omb','log'))
path.write(path.join(direct,'requests.log'),'new',true)
path.write(path.join(direct,'requests.log.1'),'old',true);lfs.touch(path.join(direct,'requests.log.1'),OLD,OLD)
path.write(path.join(direct,'other.log'),'x',true);lfs.touch(path.join(direct,'other.log'),OLD,OLD)

assert(logs.clean(root,{dry_run=true},deps)==3 and has(old,'requests.log') and notes()==3,'試跑只列出')
env.OMOBA_KEEP_LOGS='1'
assert(logs.clean(root,nil,deps)==0 and has(old,'requests.log'),'除錯時不清')
env={}
local count,bytes=logs.clean(root,nil,deps)
assert(count==3 and bytes>0,'清了 '..count)
assert(not has(old,'requests.log') and not has(old,'requests.log.1'),'過期的刪掉')
for _,file in ipairs{'server.stdout.log','accepted-inputs.jsonl','shot.png','launch-plan.json'} do assert(has(old,file),file..' 不動') end
assert(has(fresh,'requests.log') and has(busy,'requests.log') and has(busy,'requests.log.1'),'還沒過期的與在跑的局不動')
assert(has(direct,'requests.log') and not has(direct,'requests.log.1') and has(direct,'other.log'),'omb/log 只清過期的 requests.log*')
assert(notes()==2,'清完的條子一起拿掉')
-- 條子過期，但紀錄檔最近還有人寫：留著，下次再看。
live={};lfs.touch(path.join(busy,'requests.log'),now,now)
logs.clean(root,nil,deps)
assert(has(busy,'requests.log') and not has(busy,'requests.log.1') and notes()==2,'最近寫過的留著')
-- 條子指到別的檔名，什麼都不刪。
logs.note(root,path.join(old,'launch-plan.json'),{now=function() return OLD end,getenv=deps.getenv})
logs.clean(root,nil,deps)
assert(has(old,'launch-plan.json'),'只認 requests.log')
env.OMOBA_LOG_DAYS='0';lfs.touch(path.join(busy,'requests.log'),now-5,now-5)
logs.clean(root,nil,deps)
assert(not has(busy,'requests.log') and not has(fresh,'requests.log'),'天數可調')

local function rm(target)
  for name in lfs.dir(target) do if name~='.' and name~='..' then
    local entry=path.join(target,name)
    if lfs.attributes(entry,'mode')=='directory' then rm(entry) else os.remove(entry) end
  end end
  lfs.rmdir(target)
end
rm(root)
print('server logs: passed')
