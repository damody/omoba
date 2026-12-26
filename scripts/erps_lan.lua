-- 區網測試用的加密配對伺服器：建置、啟動、停掉。給手機和其他電腦試玩用，不對外開放。
--
--   tools\lua\lua.exe scripts\erps_lan.lua [--address lan|IP[:埠]] [--ports 個數] [--folder 資料夾] [--no-build] [--practice] [--bots-after 秒數]
--   tools\lua\lua.exe scripts\erps_lan.lua --stop [--folder 資料夾]
--
-- 預設自動找這台的區網位址，埠 50051；只在這台電腦試就給 --address 127.0.0.1。
-- 埠被別的程式占用就換下一個，最多試 --ports 個；自己指定埠時預設只試那一個。實際的位址看印出來的那一行。
-- 資料夾預設 .run-local/erps-lan（不進版控）。root.pem 是給手機的根憑證，可以給人；private 裡面都不能給人。
-- --practice 給一個人試玩：不扣信用分，上次沒打完的對局不等它回來。
-- --bots-after 沒有別的真人時等幾秒補機器人，預設 60。
-- 玩家名字的不雅字清單放 .run-local/erps-config/blocked-names.txt（只在本機，不進版控），每次啟動帶進去；沒有就不擋。
-- 憑證、帳號、評分留在資料夾，下次啟動接著用；換 IP 也不用重發根憑證。
-- 啟動後在背景執行，關掉這個視窗不會停。說明：docs/plans/2026-12-25-matchmaking/README.md。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,process,platform=b.lib('path'),b.lib('process'),b.lib('platform')

local M={PORT=50051,PORTS=9}

-- 要試的位址，照順序。
function M.addresses(address,ports)
  local host,port=address:match('^(.*):(%d+)$')
  local all={}
  for n=0,(ports or (port and 1 or M.PORTS))-1 do all[#all+1]=(host or address)..':'..((port or M.PORT)+n) end
  return all
end

-- 一個一個試到開起來。open 回傳成功與否、失敗的紀錄；只有埠聽不了才換下一個，別的錯換埠也沒用。
function M.first(addresses,open)
  for n,address in ipairs(addresses) do
    local ok,why=open(address)
    if ok then return address end
    if n==#addresses or not why:find('cannot listen on',1,true) then error('伺服器開不起來：\n'..why,0) end
  end
end

function M.main(argv)
  local folder,address,build,stop=p.join(b.root,'.run-local','erps-lan'),'lan',true,false
  local more,ports={},nil
  local i=1
  while i<=#argv do
    local v=argv[i]
    if v=='--no-build' then build=false
    elseif v=='--stop' then stop=true
    elseif v=='--practice' then more[#more+1]=v
    elseif v=='--bots-after' and math.tointeger(tonumber(argv[i+1])) then i=i+1;more[#more+1]=v;more[#more+1]=argv[i]
    elseif v=='--ports' and (math.tointeger(tonumber(argv[i+1])) or 0)>0 then i=i+1;ports=math.tointeger(tonumber(argv[i]))
    elseif (v=='--folder' or v=='--address') and argv[i+1] then
      i=i+1
      if v=='--folder' then folder=p.absolute(argv[i]) else address=argv[i] end
    else error('看不懂的參數：'..v,0) end
    i=i+1
  end
  local name=platform.is_windows and 'erps-server.exe' or 'erps-server'
  local program,record=p.join(folder,'bin',name),p.join(folder,'server.pid')
  -- 編號會被別的程式重用，所以連執行檔一起核對。
  local pid=p.is_file(record) and tonumber(p.read(record)) or nil
  local running=pid and process.inspect(pid) and pcall(process.assert_identity,pid,program)
  if stop then
    if running then process.stop(pid,program);process.wait(pid,5000);print('已停止') else print('沒有在執行') end
    os.remove(record)
    -- 直接結束的程式來不及自己清；裡面有信箱，而驗證碼已經沒用了。
    os.remove(p.join(folder,'private','mail.txt'))
    return 0
  end
  if running then error(('已經在執行（程序 %d）；要重開先加 --stop'):format(pid),0) end
  local target=os.getenv('CARGO_TARGET_DIR') or p.join(b.root,'omfre','target','erps')
  if build then
    local r=process.run('cargo',{'build','--release','--locked','-p','erps','--bin','erps-server','--features','accounts','--target-dir',target},{cwd=p.join(b.root,'erps'),check=false})
    if r.exit_code~=0 then io.stderr:write(r.stderr or '');return r.exit_code end
  end
  p.mkdir_p(p.join(folder,'bin'))
  -- 從副本執行，重新建置不會被擋。
  require('program_copy').refresh(p.join(target,'release',name),program)
  local names=p.join(platform.shared_root(b.root),'.run-local','erps-config','blocked-names.txt')
  if p.is_file(names) then p.write(p.join(folder,'blocked-names.txt'),p.read(names,true),true,true) end
  local out,log=p.join(folder,'server.out.log'),p.join(folder,'server.log')
  local addresses=M.addresses(address,ports)
  local at=M.first(addresses,function(try)
    pid=process.spawn(program,{'--lan-test',folder,try,table.unpack(more)},{cwd=folder,stdout=out,stderr=log})
    p.write(record,tostring(pid),true)
    local ready=pcall(process.poll_ready,pid,15000,function()
      return p.is_file(log) and p.read(log):find('listening',1,true)~=nil
    end,'配對伺服器')
    if ready then return true end
    os.remove(record)
    return false,p.is_file(log) and p.read(log) or ''
  end)
  if at~=addresses[1] then print('埠 '..addresses[1]:match('%d+$')..' 被別的程式占用，改用 '..at:match('%d+$')) end
  io.write(p.read(out));print('停止：同一個指令加 --stop')
  return 0
end

if arg and arg[0] and arg[0]:match('erps_lan%.lua$') then
  local ok,code=xpcall(function() return M.main(arg) end,function(e) return type(e)=='string' and e or debug.traceback(e) end)
  if not ok then io.stderr:write(tostring(code)..'\n');code=2 end
  os.exit(code)
end
return M
