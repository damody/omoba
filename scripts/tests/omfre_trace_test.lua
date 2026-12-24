-- 追蹤的啟動參數與建置指令。
package.path='scripts/?.lua;'..package.path
local trace=require('omfre_trace')
local backend,rest=trace.take({'--players','2','--trace','perfetto','--offscreen'})
assert(backend=='perfetto' and table.concat(rest,' ')=='--players 2 --offscreen')
assert(trace.take({'--players','1'})==nil)
assert(not pcall(trace.take,{'--trace'}) and not pcall(trace.take,{'--trace','別的'}))
assert(not pcall(trace.run,'perfetto',{'--client-exe','a.exe'}),'現成的執行檔沒有編進追蹤')

local traced,plain={},0
for _,command in ipairs(trace.commands('perfetto')) do
  local line=table.concat(command.args,' ')
  assert(line:match('^build %-%-jobs 12 '),line)
  assert(command.env.CARGO_TARGET_DIR:find('trace',1,true),'要編在自己的建置目錄')
  if line:find('trace-perfetto',1,true) then traced[#traced+1]=line else plain=plain+1 end
end
assert(#traced==3,'後端、client runtime、前端都要開：'..#traced)
assert(traced[1]:find('omobab',1,true) and traced[2]:find('omoba-client-runtime',1,true) and traced[3]:find('om-game',1,true))
assert(plain==2,'script DLL 與 moba-config 不用開：'..plain)
-- 忽略版本檢查只准出現在開 Insights 的建置。
local function flags(name) local n=0;for _,command in ipairs(trace.commands(name)) do if table.concat(command.args,' '):find('--ignore-rust-version',1,true) then n=n+1 end end return n end
assert(flags('perfetto')==0 and flags('insights')==3)
assert(trace.environment('perfetto','x').OMFRE_TARGET_DIR~=trace.environment('insights','x').OMFRE_TARGET_DIR)
print('omfre_trace_test 通過')
