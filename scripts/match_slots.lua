-- omfre 實機局的登記（W17，2026-12-24）：同一台電腦可以同時跑多場，每場一個登記資料夾，彼此不等。
--
-- 登記資料夾是 target/locks/matches/<埠區段起點>，用 mkdir 建立，所以它同時是「這一段連接埠歸這一場」的憑證。
-- 內容與 machine_lock 的鎖相同（owner.json、proc-*.json），釋放、判斷死活、異常標記都用 machine_lock 的同一套程式：
--   一場放掉時只停掛在自己資料夾上的程序；啟動器與程序都不在的登記，由下一個登記或放掉的人清掉，
--   並寫進 target/locks/matches.history.jsonl 與那一局 run 目錄的 machine-lock-abnormal.json。
-- Unreal 的局、Unreal 編輯器匯出、動補推論與匯入仍然拿 live_match，一次一個，和這裡互不相干。
--
-- 每一段 100 個埠：
--   +0 後端（UDP）；+玩家編號 畫面資料通道（TCP）；+20、+40 斷線模擬的兩隊入口（畫面通道再加玩家編號）；
--   +60 斷線模擬的控制；+61、+62 它往後端的兩個出口。
-- 42000–48999 不在 Windows 的動態埠範圍（49152 起），也避開 57061、57261、57361、57461 與 63200 這些寫死的埠。
--
-- 同時最多 4 場（使用者 2026-12-24：全機 CPU 最多用八成）；環境變數 OMOBA_MATCH_LIMIT 可調，0 為不限。
-- 滿了就先到先得排隊，沒給 --wait-live-lock 時最多等兩小時，給 0 則直接報錯。
-- `tools\lua\lua.exe scripts\match_slots.lua` 列出現在有哪幾場；
-- 加 `--uses 路徑` 查這個發佈包或執行檔現在有沒有局在用：有就列出來並以 1 結束，沒有以 0 結束。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local machine_lock=require('machine_lock')
local M={}

M.FIRST_PORT,M.LAST_PORT,M.PORT_STEP=42000,48900,100
M.MAX_PLAYER=19 -- 玩家編號再大就會碰到斷線模擬的埠
M.TOKEN_ENV=machine_lock.TOKEN_ENV.match
M.LIMIT,M.WAIT_S=4,7200
M.CPU_PERCENT=80 -- 所有場次合計的核心提示
M.MUTEX_STALE_S,M.MUTEX_WAIT_MS,M.MUTEX_POLL_MS=30,60000,100
M.POLL_MS=2000

function M.base(root,deps)
  local d=machine_lock.deps(deps)
  return d.path.join(require('tools.lua.lib.platform').shared_root(root),'target','locks','matches')
end

-- 現在有人用的埠：{udp={[埠]=true},tcp={[埠]=true}}。TCP 只看正在等連線的。
function M.parse_ports(text)
  local used={udp={},tcp={}}
  for line in text:gmatch('[^\r\n]+') do
    local kind,port,remote=line:match('^%s*(%u%u%u)%s+%S-:(%d+)%s+(%S+)')
    -- 等連線的那一行，遠端是 0.0.0.0:0 或 [::]:0；狀態欄會跟著系統語言變，不看它。
    if kind=='UDP' or (kind=='TCP' and remote:match(':0$')) then used[kind:lower()][tonumber(port)]=true end
  end
  return used
end
local function used_ports(d)
  if d.used_ports then return d.used_ports() end
  local result=d.process.run('netstat',{'-ano'},{check=false})
  assert(result.exit_code==0,'查不到現在使用中的連接埠（netstat 失敗）')
  return M.parse_ports(result.stdout or '')
end

local function taken_in(used,first,last)
  for port=first,last do
    if used.udp[port] then return port,'UDP' end
    if used.tcp[port] then return port,'TCP' end
  end
end

local function limit_of(d,name,default)
  local raw=d.getenv(name)
  if raw==nil or raw=='' then return default end
  local value=raw:match('^%d+$') and math.tointeger(tonumber(raw))
  assert(value,name..' 要是 0 以上的整數（0 為不限）')
  return value>0 and value or nil
end

-- 挑埠與清理一次只有一個人做；資料夾很快就放掉，當掉留下的 30 秒後失效。
local function mutex(d,base)
  local dir=d.path.join(d.path.mkdir_p(base),'.allocate')
  local started=d.time.monotonic_ms()
  while not d.lfs.mkdir(dir) do
    local made=d.lfs.attributes(dir,'modification')
    if made and os.time()-made>M.MUTEX_STALE_S then d.lfs.rmdir(dir)
    else
      assert(d.time.monotonic_ms()-started<M.MUTEX_WAIT_MS,'等不到配埠的順序：'..dir)
      d.time.sleep_ms(M.MUTEX_POLL_MS)
    end
  end
  return setmetatable({},{__close=function() d.lfs.rmdir(dir) end})
end

-- 還活著的場次；死掉的登記在這裡清掉並留下紀錄。要在 mutex 裡呼叫（sweep=false 時只看不清）。
local function live(d,base,sweep)
  local rows={}
  if not d.path.is_directory(base) then return rows end
  local names={}
  for name in d.lfs.dir(base) do if name:match('^%d+$') then names[#names+1]=name end end
  table.sort(names)
  for _,name in ipairs(names) do
    local dir=d.path.join(base,name)
    local owner=machine_lock.read_owner(dir,d)
    if machine_lock.holder_alive(dir,owner,d) then
      rows[#rows+1]={block=tonumber(name),dir=dir,owner=owner or {}}
    elseif sweep then
      machine_lock.end_abnormal(dir,owner,d,base)
    end
  end
  return rows
end

function M.list(root,deps)
  local d=machine_lock.deps(deps)
  return live(d,M.base(root,d),false)
end

-- 現在再開一場不用排隊的空位數；不限場數時是很大的數。已經在排隊的人先算進去。
-- 上一層已經登記好的場次不用再等，所以至少有一格。
function M.free(root,deps)
  local d=machine_lock.deps(deps)
  local base=M.base(root,d)
  local limit=limit_of(d,'OMOBA_MATCH_LIMIT',M.LIMIT)
  if not limit then return 1000 end
  local count=#live(d,base,false)
  local _,ahead=machine_lock.first_in_line(d,d.path.join(base,'.queue'),nil,function(other)
    return math.type(other.limit)=='integer' and count>=other.limit end)
  return math.max(M.join(root,deps) and 1 or 0,limit-count-#ahead)
end

-- 由上一層啟動腳本登記過的場次；環境變數沒有或對不上就是 nil。
function M.join(root,deps)
  local d=machine_lock.deps(deps)
  local token=d.getenv(M.TOKEN_ENV)
  local block=token and token:match('^(%d+)/')
  if not block then return nil end
  local dir=d.path.join(M.base(root,d),block)
  local owner=machine_lock.read_owner(dir,d)
  if not owner or owner.token~=token then return nil end
  local slot=machine_lock.guard(d,'match',dir,token,true,tonumber(owner.acquired))
  slot.port,slot.block,slot.share=owner.port,tonumber(block),owner.share
  return slot
end

-- 登記一場並回傳會自動釋放的登記；slot.port 是後端的埠，slot.block 是整段的起點。
-- options：run、label、uses（原地執行、跑的時候不能動的檔案）、wait_seconds（場數滿時最多等多久）、port（使用者指定的後端埠；照用，被占就報錯）。
function M.acquire(root,options,deps)
  local d=machine_lock.deps(deps)
  options=options or {}
  local base=M.base(root,d)
  local limit=limit_of(d,'OMOBA_MATCH_LIMIT',M.LIMIT)
  local wait_ms=(options.wait_seconds or M.WAIT_S)*1000
  local ok,holder=pcall(d.caller)
  holder=ok and type(holder)=='table' and holder or nil
  local queue,ticket=d.path.join(base,'.queue'),nil
  local _queued <close> = setmetatable({},{__close=function() if ticket then os.remove(ticket) end end})
  local started,announced=d.time.monotonic_ms(),false
  while true do
    do
      local _held <close> = mutex(d,base)
      local rows=live(d,base,true)
      local first=not limit or machine_lock.first_in_line(d,queue,ticket,
        -- 自己把上限設得比較低的人（想要安靜的機器）還輪不到時，不擋住後面的。
        function(other) return math.type(other.limit)=='integer' and #rows>=other.limit end)
      if first and (not limit or #rows<limit) then
        local used=used_ports(d)
        local reserved={}
        for _,row in ipairs(rows) do reserved[row.block]=true end
        local port=options.port
        if port then
          -- 指定的埠可能落在別場的區段，或和別場指定的埠重疊。
          for _,row in ipairs(rows) do
            for _,first in ipairs{row.block,tonumber(row.owner.port) or row.block} do
              local size=first==row.block and M.PORT_STEP or M.MAX_PLAYER+1
              assert(port+M.MAX_PLAYER<first or port>=first+size,('--port %d 和正在跑的 %s 衝突（它用 %d 起的埠）；'
                ..'不要給 --port 就會自動選一個'):format(port,tostring(row.owner.run),first))
            end
          end
          assert(not used.udp[port],('--port %d 已經被別的程式占用（UDP）；不要給 --port 就會自動選一個'):format(port))
          for _,id in ipairs(options.players or {}) do
            assert(not used.tcp[port+id],('--port %d 需要的畫面資料通道 %d 已經被占用；不要給 --port 就會自動選一個'):format(port,port+id))
          end
        end
        for block=M.FIRST_PORT,M.LAST_PORT,M.PORT_STEP do
          local overlaps=port and port+M.MAX_PLAYER>=block and port<block+M.PORT_STEP
          for _,row in ipairs(rows) do
            local other=tonumber(row.owner.port)
            overlaps=overlaps or other and other~=row.block and other+M.MAX_PLAYER>=block and other<block+M.PORT_STEP
          end
          if not reserved[block] and not overlaps and not taken_in(used,block,block+M.PORT_STEP-1) then
            local dir=d.path.join(base,tostring(block))
            assert(d.lfs.mkdir(dir),'無法建立場次登記：'..dir)
            local token=('%d/%d-%d-%d'):format(block,d.now(),d.time.monotonic_ms(),math.random(0,999999999))
            local acquired=d.now()
            d.path.write(d.path.join(dir,'owner.json'),d.json.encode({schema=machine_lock.SCHEMA,name='match',run=options.run,
              label=options.label,acquired=acquired,token=token,port=port or block,uses=options.uses,share=#rows+1,
              -- 知道啟動器是誰，就看它死活；它在啟動任何程序之前被殺，登記立刻失效，不用等寬限時間。
              holder=holder,grace_seconds=holder and 0 or nil}),true)
            machine_lock.history(d,base,{event='acquired',run=options.run,label=options.label,token=token,port=port or block})
            local slot=machine_lock.guard(d,'match',dir,token,false,acquired)
            slot.port,slot.block,slot.history_base,slot.share=port or block,block,base,#rows+1
            -- 別場異常中止不必等到有人開新局才被發現。
            slot.after_release=function()
              local _swept <close> = mutex(d,base)
              live(d,base,true)
            end
            return slot
          end
        end
        error(('%d–%d 沒有空的連接埠區段'):format(M.FIRST_PORT,M.LAST_PORT+M.PORT_STEP-1),0)
      end
      if d.time.monotonic_ms()-started>=wait_ms then
        error(('同時場數已達上限 %d（OMOBA_MATCH_LIMIT），等了 %d 秒沒有空位；可用 --wait-live-lock 秒數 等久一點'):format(limit,wait_ms//1000),0)
      end
      if ticket and d.path.is_file(ticket) then d.lfs.touch(ticket)
      else
        ticket=d.path.join(d.path.mkdir_p(queue),('%012d-%09d-%09d.json'):format(os.time(),d.time.monotonic_ms()%1000000000,math.random(0,999999999)))
        d.path.write(ticket,d.json.encode({label=options.label,run=options.run,at=d.now(),holder=holder,limit=limit}),true)
      end
    end
    if not announced then d.log(('[match] 已達上限 %d 場，排隊中，最多等 %d 秒'):format(limit,wait_ms//1000));announced=true end
    d.time.sleep_ms(M.POLL_MS)
  end
end

-- 啟動腳本用：上一層已經登記就加入，否則登記新的一場。
function M.enter(root,options,deps)
  return M.join(root,deps) or M.acquire(root,options,deps)
end

-- 正在用 PATH（資料夾或檔案）的場次：登記時寫明的，加上已啟動的程序。
function M.using(root,target,deps)
  local d=machine_lock.deps(deps)
  local function norm(value) return (d.path.absolute(value,root):gsub('\\','/'):gsub('/+$',''):lower()) end
  target=norm(target)
  local found={}
  for _,row in ipairs(M.list(root,d)) do
    local files={table.unpack(row.owner.uses or {})}
    for _,record in ipairs(machine_lock.attached(row.dir,d)) do files[#files+1]=record.executable or record.path end
    for _,file in ipairs(files) do
      local name=norm(file)
      if name==target or name:sub(1,#target+1)==target..'/' then found[#found+1]=row;break end
    end
  end
  return found
end

-- 斷線模擬的埠，跟著這一場的區段走。
function M.netem_ports(block)
  local function at(offset) return '127.0.0.1:'..(block+offset) end
  return {team={[1]=block+20,[2]=block+40},control=at(60),upstream={[1]=at(61),[2]=at(62)}}
end

if arg and arg[0] and arg[0]:match('match_slots%.lua$') then
  local b=require('_bootstrap')
  local uses=arg[1]=='--uses' and assert(arg[2],'--uses 要給路徑')
  assert(uses or not arg[1],'用法：match_slots.lua [--uses 發佈包資料夾或執行檔]')
  local rows=uses and M.using(b.root,uses) or M.list(b.root)
  for _,row in ipairs(rows) do
    print(('埠 %s  從 %s 開始  %s'):format(tostring(row.owner.port or row.block),
      row.owner.acquired and os.date('%H:%M:%S',row.owner.acquired) or '?',machine_lock.describe(row.dir,row.owner)))
  end
  print((uses and '共 %d 場正在用它' or '共 %d 場 omfre 實機局'):format(#rows))
  if uses and #rows>0 then os.exit(1,true) end
end
return M
