-- 區網配對伺服器（erps_lan.lua）：挑埠。不開任何程序。
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local lan=require('erps_lan')

local function list(...) return table.concat(lan.addresses(...),' ') end
assert(list('127.0.0.1:50061')=='127.0.0.1:50061','指定的埠不能自己換')
assert(list('127.0.0.1:50061',3)=='127.0.0.1:50061 127.0.0.1:50062 127.0.0.1:50063')
assert(list('lan',2)=='lan:50051 lan:50052' and #lan.addresses('lan')==lan.PORTS)

local BUSY='Error: cannot listen on 127.0.0.1:1\n(os error 10048)'
local function try(answers)
  local tried={}
  local ok,got=pcall(lan.first,{'a','b','c'},function(address)
    tried[#tried+1]=address
    local why=answers[#tried]
    return why==nil,why
  end)
  return ok,got,table.concat(tried)
end
local ok,got,tried=try{}
assert(ok and got=='a' and tried=='a')
ok,got,tried=try{BUSY,BUSY}
assert(ok and got=='c' and tried=='abc','被占用就換下一個')
ok,got,tried=try{BUSY,BUSY,BUSY}
assert(not ok and got:find('10048',1,true) and tried=='abc','都被占用要說出來')
ok,got,tried=try{'Error: root.key is damaged'}
assert(not ok and got:find('damaged',1,true) and tried=='a','別的錯誤不該換埠重試')
print('erps lan tests passed')
