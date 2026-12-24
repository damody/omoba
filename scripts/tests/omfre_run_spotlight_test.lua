-- omfre_run_spotlight.lua 會再啟動自己（受監督的那一次、每位英雄各一次）；--client-exe 與 --client-arg 不能在途中弄丟（W16 回報）。
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local process,lua=b.lib('process'),b.lib('platform').lua_executable
local client=require('omfre_run_client')
local script='scripts/omfre_run_spotlight.lua'
local supervise,run=process.supervise_workflow,process.run
local function start(args)
  local seen={runs={}}
  process.supervise_workflow=function(_,list) seen.supervised=list;error('停在這裡',0) end
  process.run=function(exe,list,options)
    if exe~=lua then return run(exe,list,options) end
    seen.runs[#seen.runs+1]=list
    return {exit_code=1,stdout='',stderr='假的'}
  end
  arg=args;arg[0]=script
  local ok,err=pcall(assert(loadfile(script)))
  assert(not ok,'應該停在假的程序');seen.error=tostring(err)
  process.supervise_workflow,process.run=supervise,run
  return seen
end
local function text(list) return table.concat(list,' ') end
local front='--client-exe D:/x/om-client.exe --client-arg -om-a=1 --client-arg -om-b'
local function with_front(...)
  local out={...}
  for word in front:gmatch('%S+') do out[#out+1]=word end
  out[#out+1]='--ffmpeg';out[#out+1]=lua
  return out
end

local one=start(with_front('--hero','oichi'))
assert(one.supervised,one.error)
assert(text(one.supervised)=='--hero oichi '..front..' --ffmpeg '..lua,text(one.supervised))
-- 受監督的那一次從這些參數再解析一遍，要得到同一個執行檔與同樣的參數。
local _,exe,default_exe,_,extra=client.take_client_exe(one.supervised,function() end)
assert(exe:gsub('\\','/')=='D:/x/om-client.exe' and not default_exe and text(extra)=='-om-a=1 -om-b')

local two=start(with_front('--hero','oichi','--hero','tamako','--output','target/none-'..os.time()))
assert(#two.runs==2 and not two.supervised,two.error)
for index,hero in ipairs({'oichi','tamako'}) do
  local list=text(two.runs[index])
  assert(list:find('--hero '..hero,1,true) and list:sub(-#front)==front,list)
end

local plain=start({'--hero','oichi','--ffmpeg',lua})
assert(text(plain.supervised)=='--hero oichi --ffmpeg '..lua,'沒給時不多加東西')
assert(text(client.frontend_args({'--packaged-game','p','--x','--offscreen'}))=='--packaged-game p --offscreen')
print('omfre run spotlight: passed')
