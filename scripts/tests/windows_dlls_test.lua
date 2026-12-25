local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local D=require('windows_dlls')
local b=require('_bootstrap')
local path,platform=b.lib('path'),b.lib('platform')

assert(D.is_system('KERNEL32.dll') and D.is_system('api-ms-win-crt-math-l1-1-0.dll'))
assert(not D.is_system('VCRUNTIME140.dll') and not D.is_system('something.dll'))
assert(D.is_runtime('VCRUNTIME140_1.dll') and D.is_runtime('msvcp140.dll') and not D.is_runtime('kernel32.dll'))

-- 做一個最小的 64 位元執行檔：一般匯入 a.dll，延後載入 b.dll。
local function exe(linker,import,delay)
  local base,raw=0x1000,0x400
  local body=string.pack('<I4I4I4I4I4',0,0,0,base+100,0)..('\0'):rep(20)
  body=body..string.pack('<I4I4I4I4I4I4I4I4',1,base+120,0,0,0,0,0,0)
  body=(body..('\0'):rep(100)):sub(1,100)..import..'\0'
  body=(body..('\0'):rep(120)):sub(1,120)..delay..('\0'):rep(64)
  local dirs={}
  for i=0,15 do dirs[#dirs+1]=string.pack('<I4I4',i==1 and base or i==13 and base+40 or 0,0) end
  local optional=(string.pack('<I2BB',0x20b,14,linker)..('\0'):rep(108)):sub(1,108)..string.pack('<I4',16)..table.concat(dirs)
  local section='.rdata\0\0'..string.pack('<I4I4I4I4',#body,base,#body,raw)..('\0'):rep(16)
  local head=('MZ'..('\0'):rep(0x3a)):sub(1,0x3c)..string.pack('<I4',0x40)..'PE\0\0'..string.pack('<I2I2',0x8664,1)..('\0'):rep(12)..string.pack('<I2I2',#optional,0)..optional..section
  return (head..('\0'):rep(raw)):sub(1,raw)..body
end
local folder=path.join(b.root,'target','tests','windows-dlls-'..os.time())
path.mkdir_p(path.join(folder,'scripts'))
path.write(path.join(folder,'game.exe'),exe(44,'KERNEL32.dll','Extra.dll'),true,true)
path.write(path.join(folder,'scripts','x.dll'),exe(30,'VCRUNTIME140.dll','user32.dll'),true,true)
local names,linker=D.imports(path.join(folder,'game.exe'))
assert(table.concat(names,',')=='extra.dll,kernel32.dll' and linker[2]==44)
local missing,newest=D.missing(folder)
assert(#missing==2 and missing[1].name=='extra.dll' and missing[1].by=='game.exe' and missing[2].name=='vcruntime140.dll' and newest[2]==44)
local ok,why=pcall(D.verify,folder)
assert(not ok and why:find('extra.dll',1,true) and why:find('vcruntime140.dll',1,true))
path.write(path.join(folder,'Extra.dll'),exe(44,'kernel32.dll','user32.dll'),true,true)

-- 版本照數字比，不照字串比。
local vs=path.join(folder,'pf')
for _,v in ipairs{'14.9.1','14.44.5','v143'} do path.mkdir_p(path.join(vs,'Microsoft Visual Studio','2022','X','VC','Redist','MSVC',v,'x64','Microsoft.VC143.CRT')) end
local crt,version=D.redist({vs})
assert(crt:find('14.44.5',1,true) and version[2]==44)
assert(D.redist({path.join(folder,'none')})==nil)
print('windows_dlls_test ok')
