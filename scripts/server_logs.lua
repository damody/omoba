-- 後端檔案紀錄（requests.log）的定期清理（使用者 2026-12-24：除非在除錯，不然要定期刪掉）。
--
-- 啟動腳本每起一個後端，就在 target/server-logs/ 記一張小條子，寫明它的紀錄檔在哪裡（note）。
-- 之後每次啟動後端時順手清（clean）：條子超過 3 天、紀錄檔也 3 天沒人寫、而且那一局沒有在跑，才刪紀錄檔。
-- 另外清 omb/log/ 裡 3 天沒人寫的 requests.log*（直接跑 omobab 時寫在那裡）。
-- 只刪 requests.log、requests.log.1、requests.log.2；錄檔、截圖、結果與 server.stdout.log 都不動。
--
-- 除錯時要留：OMOBA_KEEP_LOGS=1，或啟動時加 --keep-logs。那一局的紀錄檔不設大小上限，也不記條子，以後都不會被清掉。
-- 天數用 OMOBA_LOG_DAYS 改。手動執行：tools\lua\lua.exe scripts\server_logs.lua [--dry-run]
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local M={}

M.DAYS=3
M.FILE='requests.log'
M.KEEP_ENV='OMOBA_KEEP_LOGS'

local function deps_of(deps)
  deps=deps or {}
  local b=require('_bootstrap')
  return {path=deps.path or b.lib('path'),lfs=deps.lfs or require('lfs'),now=deps.now or os.time,getenv=deps.getenv or os.getenv,
    log=deps.log or print,remove=deps.remove or os.remove,live=deps.live}
end

function M.keep(deps) return deps_of(deps).getenv(M.KEEP_ENV)=='1' end

local function notes_dir(d,root) return d.path.join(require('tools.lua.lib.platform').shared_root(root),'target','server-logs') end

-- 記下一個後端的紀錄檔位置。每個後端一張，同時啟動也不會互相蓋掉。
function M.note(root,file,deps)
  local d=deps_of(deps)
  local dir=d.path.mkdir_p(notes_dir(d,root))
  d.path.write(d.path.join(dir,('%012d-%09d.txt'):format(d.now(),math.random(0,999999999))),d.path.absolute(file,root),true)
end

-- 正在跑的局的 run 資料夾（omfre 的場次與拿 live_match 的 Unreal 局）。
local function live_runs(d,root)
  if d.live then return d.live() end
  local lock,runs=require('machine_lock'),{}
  for _,row in ipairs(require('match_slots').list(root)) do runs[#runs+1]=row.owner.run end
  local owner=lock.read_owner(lock.dir(root,'live_match'))
  runs[#runs+1]=owner and owner.run
  return runs
end

local function under(d,file,folder)
  local function norm(value) return (value:gsub('\\','/'):lower():gsub('/+$','')) end
  return norm(file):sub(1,#norm(folder)+1)==norm(folder)..'/'
end

-- 刪一個紀錄檔與它的兩個舊檔。回傳刪了幾個、幾位元組、是不是全清完了。
local function remove_logs(d,file,cutoff,dry)
  local count,bytes,done=0,0,true
  for _,suffix in ipairs{'','.1','.2'} do
    local name=file..suffix
    local a=d.lfs.attributes(name)
    if a and a.mode=='file' then
      if a.modification>=cutoff then done=false
      elseif dry or d.remove(name) then count=count+1;bytes=bytes+a.size
      else done=false end
    end
  end
  return count,bytes,done
end

-- options.dry_run 只列出不刪。回傳刪了幾個檔、幾位元組。
function M.clean(root,options,deps)
  local d=deps_of(deps)
  options=options or {}
  if M.keep(d) then return 0,0 end
  local days=math.tointeger(tonumber(d.getenv('OMOBA_LOG_DAYS') or M.DAYS))
  assert(days and days>=0,'OMOBA_LOG_DAYS 要是 0 以上的整數')
  local cutoff=d.now()-days*86400
  local count,bytes,runs=0,0,nil
  local function sweep(file)
    -- 只認這個檔名，條子寫錯也刪不到別的東西。
    if file:match('([^/\\]+)$')~=M.FILE then return false end
    runs=runs or live_runs(d,root)
    for _,run in ipairs(runs) do if type(run)=='string' and under(d,file,run) then return false end end
    local n,size,done=remove_logs(d,file,cutoff,options.dry_run)
    count,bytes=count+n,bytes+size
    if n>0 then d.log(('[server-logs] %s %s'):format(options.dry_run and '會刪' or '已刪',file)) end
    return done
  end
  local dir=notes_dir(d,root)
  if d.path.is_directory(dir) then
    local old={}
    for name in d.lfs.dir(dir) do
      local at=tonumber(name:match('^(%d+)%-%d+%.txt$') or '')
      if at and at<cutoff then old[#old+1]=name end
    end
    table.sort(old)
    for _,name in ipairs(old) do
      local note=d.path.join(dir,name)
      local ok,file=pcall(d.path.read,note)
      -- 別的啟動腳本可能正好也在清，讀不到就算了。
      if ok and sweep(file) and not options.dry_run then d.remove(note) end
    end
  end
  local direct=d.path.join(root,'omb','log',M.FILE)
  for _,suffix in ipairs{'','.1','.2'} do
    local a=d.lfs.attributes(direct..suffix)
    if a and a.modification<cutoff then sweep(direct) break end
  end
  if count>0 then d.log(('[server-logs] %s %d 個後端紀錄檔，共 %.1f MB'):format(options.dry_run and '會刪' or '已刪',count,bytes/2^20)) end
  return count,bytes
end

if arg and arg[0] and arg[0]:match('server_logs%.lua$') then
  assert(not arg[1] or arg[1]=='--dry-run','用法：server_logs.lua [--dry-run]')
  local root=require('_bootstrap').root
  if M.keep() then print('設了 OMOBA_KEEP_LOGS=1，不清理') return end
  local count=M.clean(root,{dry_run=arg[1]=='--dry-run'})
  if count==0 then print('沒有要清的後端紀錄檔') end
end
return M
