-- 每輪整合後：用登入器在本機從上一版更新到這一版。不開視窗、不開區網、不上傳，也不碰裝好的登入器。
--
--   tools\lua\lua.exe scripts\omfre_update_check.lua --from 上一包 --from-version 0.1.8 --to 這一包 --to-version 0.1.9 --to-round 1
--       [--from-round 輪次] [--behavior 行為版本] [--from-behavior 行為版本] [--trouble 1]
--
-- 加 --trouble 1 改成在更新途中依序出事（磁碟滿、下載檔壞掉、斷網、遊戲還開著），每次都要停在完整的上一版。
--
-- 有給輪次，版本號就是「0.1.9-整合1」：命令列的中文傳到 Lua 會變成亂碼，所以只填數字。
-- 「包」是有 package-report.json 與 Windows 的資料夾。行為版本沒給就用原始碼現在的 SCRIPT_BEHAVIOR_VERSION。
-- 只讀那兩包；暫存放在 omfre/target/update-check，約要 10 GB，做完會刪。通過時離開碼是 0。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,process=b.lib('path'),b.lib('process')

local function main(argv)
  local o={}
  local i=1
  while i<=#argv do
    local name=argv[i]:match('^%-%-([%w%-]+)$')
    assert(name and ({from=1,to=1,['from-version']=1,['to-version']=1,['from-round']=1,['to-round']=1,behavior=1,['from-behavior']=1,trouble=1})[name],'不認得的參數：'..argv[i])
    o[name]=assert(argv[i+1],argv[i]..' 後面要有值');i=i+2
  end
  assert(o.from and o.to and o['from-version'] and o['to-version'],'需要 --from、--from-version、--to、--to-version')
  local function version(side)
    local base,round=o[side..'-version'],o[side..'-round']
    assert(base:match('^[%w%.%-]+$'),'版本號只填英數，整合的輪次用 --'..side..'-round')
    assert(not round or round:match('^%d+$'),'輪次要是數字')
    return round and base..'-整合'..round or base
  end
  if not o.behavior then
    o.behavior=assert(p.read(p.join(b.root,'omoba-core','src','scripting','handshake.rs'),true):match('SCRIPT_BEHAVIOR_VERSION: u32 = (%d+)'),'讀不到行為版本')
  end
  local omfre=p.join(b.root,'omfre')
  local target=os.getenv('CARGO_TARGET_DIR') or p.join(omfre,'target')
  local r=process.run('cargo',{'build','--release','--offline','-j','8','-p','om-launcher','--bin','om-launcher-check','--target-dir',target},{cwd=p.join(b.root,'client'),check=false})
  if r.exit_code~=0 then error((r.stderr or ''):sub(-4000),0) end
  local work=p.join(omfre,'target','update-check')
  p.mkdir_p(work)
  local args={'--from',p.absolute(o.from),'--from-version',version('from'),'--to',p.absolute(o.to),'--to-version',version('to'),
    '--behavior',o.behavior,'--from-behavior',o['from-behavior'] or o.behavior,'--work',p.join(work,('%d-%d'):format(os.time(),math.random(1000,9999)))}
  if o.trouble then args[#args+1]='--trouble';args[#args+1]='1' end
  r=process.run(p.join(target,'release','om-launcher-check.exe'),args,{cwd=omfre,check=false})
  io.write(r.stdout or '');io.stderr:write(r.stderr or '')
  return r.exit_code
end

local ok,code=xpcall(function() return main(arg) end,function(why) return type(why)=='string' and why or debug.traceback(tostring(why)) end)
if not ok then io.stderr:write(tostring(code)..'\n');code=1 end
os.exit(code)
