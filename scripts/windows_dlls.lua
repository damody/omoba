-- Windows 執行檔相依的 DLL：讀匯入表，補上微軟 C++ 執行元件，並確認每個相依不是在包裡就是 Windows 內建。
-- C++ 執行元件只從 Visual Studio 的 VC\Redist 取，那個資料夾就是給隨程式散布用的；不從 System32 複製，也不下載。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local lfs=require('lfs')
local M={}

-- Windows 10 以上一定有的。沒列到的一律當成缺少，確認是內建的才加進來。
local SYSTEM={}
for name in ([[advapi32 avrt bcrypt bcryptprimitives combase comctl32 comdlg32 crypt32 d3d11 d3d12 dbghelp dwmapi dxgi gdi32 hid imm32
iphlpapi kernel32 kernelbase mmdevapi ncrypt ntdll ole32 oleaut32 powrprof propsys psapi rpcrt4 secur32 setupapi shcore shell32 shlwapi
ucrtbase user32 userenv uxtheme version winhttp wininet winmm wintrust ws2_32 xinput1_4]]):gmatch('%S+') do SYSTEM[name..'.dll']=true end

function M.is_system(name)
  name=name:lower()
  return SYSTEM[name] or name:match('^api%-ms%-win%-')~=nil or name:match('^ext%-ms%-win%-')~=nil
end

function M.is_runtime(name)
  name=name:lower()
  return name:match('^vcruntime140[%w_]*%.dll$')~=nil or name:match('^msvcp140[%w_]*%.dll$')~=nil or name=='concrt140.dll'
end

-- 回傳 { DLL 名稱（小寫）… } 與連結器版本 {主, 次}；一般匯入和延後載入都算。
function M.imports(file)
  local f <close> = assert(io.open(file,'rb'))
  local function at(offset,size) f:seek('set',offset);return (assert(f:read(size),'檔案不完整：'..file)) end
  assert(at(0,2)=='MZ','不是 Windows 執行檔：'..file)
  local pe=string.unpack('<I4',at(0x3c,4))
  assert(at(pe,4)=='PE\0\0','不是 Windows 執行檔：'..file)
  local count=string.unpack('<I2',at(pe+6,2))
  local optional_size=string.unpack('<I2',at(pe+20,2))
  local optional=pe+24
  assert(string.unpack('<I2',at(optional,2))==0x20b,'不是 64 位元：'..file)
  local major,minor=string.unpack('BB',at(optional+2,2))
  local directories=string.unpack('<I4',at(optional+108,4))
  local sections={}
  for i=0,count-1 do
    local virtual_size,virtual,raw_size,raw=string.unpack('<I4I4I4I4',at(optional+optional_size+i*40+8,16))
    sections[#sections+1]={from=virtual,to=virtual+math.max(virtual_size,raw_size),raw=raw}
  end
  local function offset(rva)
    for _,s in ipairs(sections) do if rva>=s.from and rva<s.to then return s.raw+rva-s.from end end
    error('匯入表的位址不在任何區段：'..file)
  end
  local names,seen={},{}
  -- 目錄 1 是一般匯入（一筆 20 位元組，名稱在第 12），目錄 13 是延後載入（一筆 32 位元組，名稱在第 4）。
  for _,kind in ipairs{{1,20,12},{13,32,4}} do
    if directories>kind[1] then
      local rva=string.unpack('<I4',at(optional+112+kind[1]*8,4))
      local entry=rva~=0 and offset(rva)
      while entry do
        local name=string.unpack('<I4',at(entry+kind[3],4))
        if name==0 then break end
        f:seek('set',offset(name))
        local text=assert((f:read(256) or ''):match('^([^%z]+)%z'),'匯入表的名稱讀不懂：'..file):lower()
        if not seen[text] then seen[text]=true;names[#names+1]=text end
        entry=entry+kind[2]
      end
    end
  end
  table.sort(names)
  return names,{major,minor}
end

-- 資料夾裡全部 .exe 與 .dll（含子資料夾）。
function M.binaries(folder)
  local found={}
  local function walk(dir)
    for name in lfs.dir(dir) do
      if name~='.' and name~='..' then
        local full=dir..'/'..name
        if lfs.attributes(full,'mode')=='directory' then walk(full)
        elseif name:lower():match('%.exe$') or name:lower():match('%.dll$') then found[#found+1]=full end
      end
    end
  end
  walk(folder)
  table.sort(found)
  return found
end

-- 不在包裡（執行檔旁）也不是 Windows 內建的：{ {name=, by=第一個用到它的檔}… }；另回傳最新的連結器版本。
function M.missing(folder)
  local beside,out,seen,newest={},{},{},{0,0}
  for name in lfs.dir(folder) do beside[name:lower()]=true end
  for _,file in ipairs(M.binaries(folder)) do
    local names,linker=M.imports(file)
    if linker[1]>newest[1] or linker[1]==newest[1] and linker[2]>newest[2] then newest=linker end
    for _,name in ipairs(names) do
      if not beside[name] and not M.is_system(name) and not seen[name] then
        seen[name]=true;out[#out+1]={name=name,by=file:match('[^/\\]+$')}
      end
    end
  end
  table.sort(out,function(a,c) return a.name<c.name end)
  return out,newest
end

-- 本機最新的可轉散發資料夾：路徑、版本 {主, 次, 修訂}；沒有是 nil。
function M.redist(roots)
  local best,version
  local function each(dir,use)
    if lfs.attributes(dir,'mode')~='directory' then return end
    for name in lfs.dir(dir) do if name~='.' and name~='..' then use(name,dir..'/'..name) end end
  end
  for _,root in ipairs(roots or {os.getenv('ProgramFiles') or '',os.getenv('ProgramFiles(x86)') or ''}) do
    each(root:gsub('\\','/')..'/Microsoft Visual Studio',function(_,year) each(year,function(_,edition)
      each(edition..'/VC/Redist/MSVC',function(name,found)
        local a,c,d=name:match('^(%d+)%.(%d+)%.(%d+)$')
        if not a then return end
        a,c,d=tonumber(a),tonumber(c),tonumber(d)
        if best and (a<version[1] or a==version[1] and (c<version[2] or c==version[2] and d<=version[3])) then return end
        each(found..'/x64',function(kind,crt) if kind:match('^Microsoft%.VC%d+%.CRT$') then best,version=crt,{a,c,d} end end)
      end)
    end) end)
  end
  return best,version
end

-- 把包裡用到的 C++ 執行元件放到執行檔旁；回傳放了哪些與版本。
function M.add_runtime(folder,copy)
  local missing,linker=M.missing(folder)
  local added,crt,version={}
  -- 執行元件彼此也有相依（msvcp140 用到 vcruntime140），放完再看一次。
  while true do
    local more=false
    for _,row in ipairs(missing) do
      if M.is_runtime(row.name) then
        if not crt then
          crt,version=M.redist()
          assert(crt,'找不到 Visual Studio 的 VC\\Redist 資料夾，沒辦法附上 '..row.name)
          assert(version[1]>linker[1] or version[1]==linker[1] and version[2]>=linker[2],
            ('可轉散發的 C++ 執行元件 %d.%d 比連結器 %d.%d 舊'):format(version[1],version[2],linker[1],linker[2]))
        end
        assert(lfs.attributes(crt..'/'..row.name,'mode')=='file','可轉散發資料夾裡沒有 '..row.name..'：'..crt)
        copy(crt..'/'..row.name,folder..'/'..row.name)
        added[#added+1]=row.name;more=true
      end
    end
    if not more then break end
    missing=M.missing(folder)
  end
  return added,version and table.concat(version,'.')
end

function M.verify(folder)
  local missing=M.missing(folder)
  local lines={}
  for _,row in ipairs(missing) do lines[#lines+1]=row.name..'（'..row.by..' 要用）' end
  assert(#lines==0,'發佈包缺 DLL，玩家的電腦會開不起來：'..table.concat(lines,'、'))
end

return M
