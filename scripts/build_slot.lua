-- 大型建置的號碼牌：全機同時最多 3 個，先到先得（協調者 2026-12-24；使用者的規定是全機 CPU 最多八成）。
--
-- 大型建置：整個 workspace、整套 release、Android 與發佈包、全量測試、十幾個程序的評測。
-- 單一 crate 的 check／build／test 不用排，直接開（-j 8）。
--
--   tools\lua\lua.exe scripts\build_slot.lua                            現在誰在建、誰在排
--   tools\lua\lua.exe scripts\build_slot.lua --run [--label 名稱] cargo build --release ...   排到號碼才跑，結束自動放
--
-- 我們自己的建置工具（omfre_run、omfre_run_split、omfre_release、omfre_apk、land_to_live、build_ue_moba…）會自己排，
-- 不要再用 --run 包：它們要先拿建置鎖再拿號碼，順序反過來會互相等死。
--
-- 放在 target/locks/big-build/<1..3>/owner.txt，格式和 build_lock 相同。持有的程序結束（含被殺、斷電）時由排第一的接手。
-- 名額用 OMOBA_BUILD_LIMIT 改，0 為不限。不要手動刪號碼牌。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local M={}

M.LIMIT=3
M.WAIT_MS=3*3600*1000
M.POLL_MS=2000
M.TOKEN_ENV='OM_BUILD_SLOT_TOKEN'
-- 沒寫下持有者的空位（拿到位子的瞬間就被殺）放這麼久就收回。
M.EMPTY_S=60

local function deps_of(deps)
  deps=deps or {}
  local b=require('_bootstrap')
  return {path=deps.path or b.lib('path'),time=deps.time or b.lib('time'),lfs=deps.lfs or require('lfs'),log=deps.log or print,
    getenv=deps.getenv or os.getenv,process=deps.process or b.lib('process'),wait_ms=deps.wait_ms or M.WAIT_MS,limit=deps.limit,
    caller=deps.caller or function() return require('tools.lua.lib.host').call('caller_owned',{}) end}
end

local function limit_of(d)
  local limit=d.limit or math.tointeger(tonumber(d.getenv('OMOBA_BUILD_LIMIT') or M.LIMIT))
  assert(limit and limit>=0,'OMOBA_BUILD_LIMIT 要是 0 以上的整數')
  return limit
end

local function names(d,dir,pattern)
  local out={}
  if d.path.is_directory(dir) then for name in d.lfs.dir(dir) do if name:match(pattern) then out[#out+1]=name end end end
  table.sort(out)
  return out
end

local function read(d,file)
  local ok,text=pcall(d.path.read,file)
  return ok and text or ''
end

local function field(text,index)
  local at=0
  for line in (text..'\n'):gmatch('([^\n]*)\n') do at=at+1;if at==index then return line end end
end

-- 這個位子的持有者還在不在。
local function abandoned(d,dir)
  local text=read(d,d.path.join(dir,'owner.txt'))
  if text=='' or not text:find('\n%d+\n%d+\n') then
    local made=d.lfs.attributes(dir,'modification')
    return made~=nil and os.time()-made>M.EMPTY_S,text
  end
  return require('build_lock').holder_gone(text,d.process)~=nil,text
end

local current -- 這個 Lua 程序現在拿著的號碼

-- 發佈包與候選包的 host 資料夾排法和 cargo 的輸出一樣，對局可以從那裡跑，但不能編進去：會把驗收過的執行檔蓋掉
-- （2026-12-26 第一輪整合實際發生過）。建置目錄或它的上層有 host.json 就拒絕。
M.TARGET_ENVS={'OM_RUST_RUN_BINARIES','OMFRE_TARGET_DIR','CARGO_TARGET_DIR'}
function M.refuse_package(root,deps)
  local d=deps_of(deps)
  for _,name in ipairs(M.TARGET_ENVS) do
    local value=d.getenv(name)
    local dir=value and value~='' and (d.path.absolute(value,root):gsub('\\','/'):gsub('/+$','')) or nil
    while dir and dir:find('/') do
      if d.path.is_file(dir..'/host.json') or d.path.is_file(dir..'/host/host.json') then
        error(('%s 指到發佈包 %s 裡面，不能把那裡當建置目錄，會蓋掉包裡的執行檔。只是要用包裡的檔開局就加 --no-build；要重編請先把 host 複製到自己的資料夾並刪掉 host.json，或換一個建置目錄。'):format(name,dir),0)
      end
      dir=dir:match('^(.*)/[^/]*$')
    end
  end
end

-- 回傳要用 <close> 收的 guard：`local slot <close> = build_slot.acquire(root,'名稱')`。
-- 上層已經拿著號碼（同一程序，或由它啟動的）時直接加入，不再占一個。
function M.acquire(root,label,deps)
  local d=deps_of(deps)
  M.refuse_package(root,deps)
  local limit=limit_of(d)
  local none=setmetatable({release=function() end},{__close=function() end})
  if limit==0 then return none end
  local base,queue=d.path.join(root,'target','locks','big-build'),d.path.join(root,'target','locks','big-build.queue')
  local inherited=current or d.getenv(M.TOKEN_ENV)
  if inherited and inherited~='' then
    for _,name in ipairs(names(d,base,'^%d+$')) do
      if field(read(d,d.path.join(base,name,'owner.txt')),4)==inherited then none.joined=true;return none end
    end
  end
  d.path.mkdir_p(base);d.path.mkdir_p(queue)
  local started,holder=d.time.monotonic_ms(),d.caller()
  local ticket=d.path.join(queue,('%012d-%012d-%09d.txt'):format(os.time(),started%1000000000000,math.random(0,999999999)))
  d.path.write(ticket,('%s\n%d\n%s\n'):format(label,holder.pid,tostring(holder.creation_token)),true)
  local first_in_line,announced=require('build_lock').first_in_line,false
  local function try()
    for index=1,limit do
      local dir=d.path.join(base,tostring(index))
      if d.path.is_directory(dir) then
        local gone,text=abandoned(d,dir)
        -- 先改名再刪：改名只有一個人會成功，不會刪到別人剛拿到的位子。
        local aside=dir..'.gone-'..started..'-'..math.random(0,999999999)
        if gone and os.rename(dir,aside) then
          d.log(('[build-slot] 收回 %s 留下的位子（程序已結束）'):format(field(text,1)~='' and field(text,1) or '不明'))
          os.remove(d.path.join(aside,'owner.txt'));d.lfs.rmdir(aside)
        end
      end
      if d.lfs.mkdir(dir) then return dir end
    end
  end
  local ok,dir=pcall(function()
    while true do
      if first_in_line(queue,ticket,d.process,d.lfs) then
        local taken=try()
        if taken then return taken end
      end
      if not announced then
        local who={}
        for _,name in ipairs(names(d,base,'^%d+$')) do who[#who+1]=field(read(d,d.path.join(base,name,'owner.txt')),1) end
        d.log(('[build-slot] 大型建置已有 %d 個（%s），排隊中'):format(#who,table.concat(who,'、')))
        announced=true
      end
      assert(d.time.monotonic_ms()-started<d.wait_ms,'等大型建置的號碼逾時；現在有誰：scripts/build_slot.lua')
      d.time.sleep_ms(M.POLL_MS)
    end
  end)
  if not ok then os.remove(ticket);error(dir,0) end
  local token=('%d-%d-%d'):format(os.time(),started,math.random(0,999999999))
  d.path.write(d.path.join(dir,'owner.txt'),('%s\n%s\n%d\n%s\n%d\n%s\n%s\n'):format(label,d.time.utc_timestamp(),os.time(),token,
    holder.pid,tostring(holder.creation_token),holder.path or holder.executable or ''),true)
  os.remove(ticket)
  if announced then d.log(('[build-slot] 排到了，等了 %d 秒'):format((d.time.monotonic_ms()-started)//1000)) end
  current=token
  if d.process.inherited then d.process.inherited[M.TOKEN_ENV]=token end
  local released=false
  local function release()
    if released then return end
    released=true
    if current==token then current=nil end
    if d.process.inherited then d.process.inherited[M.TOKEN_ENV]=nil end
    -- 被當成已結束而讓人接手時，位子已經是別人的了。
    if field(read(d,d.path.join(dir,'owner.txt')),4)~=token then return end
    os.remove(d.path.join(dir,'owner.txt'));d.lfs.rmdir(dir)
  end
  return setmetatable({token=token,dir=dir,release=release},{__close=release})
end

-- 現在在建的與在排的。
function M.list(root,deps)
  local d=deps_of(deps)
  root=require('tools.lua.lib.platform').shared_root(root)
  local base,queue=d.path.join(root,'target','locks','big-build'),d.path.join(root,'target','locks','big-build.queue')
  local building,waiting={},{}
  for _,name in ipairs(names(d,base,'^%d+$')) do
    local gone,text=abandoned(d,d.path.join(base,name))
    building[#building+1]={slot=name,label=field(text,1),since=tonumber(field(text,3) or ''),gone=gone}
  end
  for _,name in ipairs(names(d,queue,'%.txt$')) do
    local text=read(d,d.path.join(queue,name))
    local pid,token=text:match('^[^\n]*\n(%d+)\n(%d+)')
    if pid and d.process.inspect_owned(math.tointeger(tonumber(pid)),token) then
      waiting[#waiting+1]={label=field(text,1),since=tonumber(name:match('^%d+'))}
    end
  end
  return building,waiting
end

function M.run(root,args)
  local label
  if args[1]=='--label' then label=args[2];args=table.move(args,3,#args,1,{}) end
  assert(args[1],'用法：build_slot.lua --run [--label 名稱] 程式 參數...')
  local name=args[1]:match('([^/\\]+)$'):lower():gsub('%.exe$','')
  assert(name~='lua','我們自己的 Lua 工具會自己排號碼，直接執行就好，不要用 --run 包')
  local command=table.concat(args,' ')
  local slot <close> = M.acquire(root,label or command:sub(1,90))
  print('[build-slot] 開始：'..command);io.stdout:flush()
  local result=require('_bootstrap').lib('process').run(args[1],table.move(args,2,#args,1,{}),{check=false,cwd='.'})
  io.write(result.stdout or '');io.stderr:write(result.stderr or '')
  return result.exit_code
end

if arg and arg[0] and arg[0]:match('build_slot%.lua$') then
  local root=require('_bootstrap').root
  if arg[1]=='--run' then
    local code=M.run(root,table.move(arg,2,#arg,1,{}))
    os.exit(code==0 and 0 or (code>0 and code<256 and code or 1),true)
  end
  assert(not arg[1],'用法：build_slot.lua [--run [--label 名稱] 程式 參數...]')
  local building,waiting=M.list(root)
  for _,row in ipairs(building) do
    print(('在建 %s  從 %s  %s%s'):format(row.slot,row.since and os.date('%H:%M:%S',row.since) or '?',row.label or '?',row.gone and '（程序已結束，下一個會接手）' or ''))
  end
  for index,row in ipairs(waiting) do print(('排隊 %d  從 %s  %s'):format(index,os.date('%H:%M:%S',row.since),row.label)) end
  print(('大型建置 %d 個在跑、%d 個在排，上限 %s'):format(#building,#waiting,os.getenv('OMOBA_BUILD_LIMIT') or M.LIMIT))
end
return M
