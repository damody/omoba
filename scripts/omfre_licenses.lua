-- 產生安裝檔要附的第三方授權：中文字型、素材、Rust 標準程式庫，以及執行檔實際連結的每個 Rust 套件。
--
--   tools\lua\lua.exe scripts\omfre_licenses.lua windows|android|launcher --out 資料夾 [--source 原始碼快照]
--
-- 產出三個檔：
--   THIRD-PARTY-LICENSES.txt  給人看的全文
--   NotoSansCJK-LICENSE.txt   中文字型的授權，原檔照抄（SIL OFL 1.1 要求隨字型散布）
--   licenses.json             App 內的授權頁用：components[] 的 texts 是 texts[] 的編號（從 0 起），同樣的全文只存一份
--
-- 套件清單取自 cargo tree（只算正常相依，不含編譯期的巨集），不是整個工作區。
-- 有套件找不到授權全文、或字型授權檔與 omfre/tools/toolchain.lua 記的雜湊不同，就失敗。
-- omfre_release.lua 與 omfre_apk.lua 會自動呼叫；素材增減時改下面的 ASSETS。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local lfs=require('lfs')
local p,process,json,hash=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('hash')
local ROOT=(b.root:gsub('\\','/'))
local M={FONT='NotoSansCJK-LICENSE.txt',TEXT='THIRD-PARTY-LICENSES.txt',DATA='licenses.json'}

-- 套件裡來源與授權都有記錄的素材。file 相對主 repo 根目錄。
local ART='omfue/SourceArt/Characters/QuaterniusV1/licenses/'
local ASSETS={
  {name='Universal Base Characters',license='CC0-1.0',url='https://quaternius.com',file=ART..'base_characters.txt'},
  {name='Modular Character Outfits - Fantasy',license='CC0-1.0',url='https://quaternius.com',file=ART..'fantasy_outfits.txt'},
  {name='Universal Animation Library',license='CC0-1.0',url='https://quaternius.com',file=ART..'animation_library.txt'},
  {name='Kenney Voiceover Pack',license='CC0-1.0',url='https://kenney.nl',file='omfue/Content/Omoba/Audio/VoiceV1/LICENSE.txt'},
}
-- 本地的 crate 裡，這幾個是別人的程式改來的；資料夾相對主 repo 根目錄。
local FORKS={specs='specs',['specs-derive']='specs',log4rs='log4rs'}

-- 標準程式庫的授權頁涵蓋所有平台；這些只在我們不出的平台連結，頁面上也沒附全文。
local ELSEWHERE={['fortanix-sgx-abi']=true}

local MIT=[[
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.]]
local ZLIB=[[
This software is provided 'as-is', without any express or implied warranty. In
no event will the authors be held liable for any damages arising from the use
of this software.

Permission is granted to anyone to use this software for any purpose, including
commercial applications, and to alter it and redistribute it freely, subject to
the following restrictions:

1. The origin of this software must not be misrepresented; you must not claim
   that you wrote the original software. If you use this software in a product,
   an acknowledgment in the product documentation would be appreciated but is
   not required.
2. Altered source versions must be plainly marked as such, and must not be
   misrepresented as being the original software.
3. This notice may not be removed or altered from any source distribution.]]

local function clean(text)
  return (text:gsub('^\239\187\191',''):gsub('\r\n?','\n'):gsub('[ \t]+\n','\n'):gsub('^%s*\n',''):gsub('%s+$',''))
end

-- 資料夾裡（含子資料夾）名稱像授權檔的檔案。
function M.license_files(folder)
  local found={}
  local function walk(dir,inside)
    local names={}
    for name in lfs.dir(dir) do if name~='.' and name~='..' then names[#names+1]=name end end
    table.sort(names)
    for _,name in ipairs(names) do
      local full,low=dir..'/'..name,name:lower()
      local named=low:match('^licen[sc]e') or low:match('^copying') or low:match('^unlicense') or low:match('^notice') or low:match('^copyright')
      if lfs.attributes(full,'mode')=='directory' then
        if low~='target' and low~='.git' then walk(full,inside or low:match('^licen[sc]es?$')) end
      elseif (named or inside) and not low:match('%.rs$') and not low:match('%.html?$') then found[#found+1]=full end
    end
  end
  walk(folder,false)
  return found
end

-- 沒附授權檔的套件：照它宣告的授權用標準全文，版權人取 Cargo.toml 的 authors。
function M.standard(name,license,manifest,apache)
  local authors={}
  for who in ((manifest:match('\nauthors%s*=%s*(%b[])')) or ''):gmatch('"([^"]+)"') do authors[#authors+1]=who end
  local owner='Copyright (c) '..(#authors>0 and table.concat(authors,', ') or 'the '..name..' contributors')
  -- 「和」表示每一種都要守，標準全文不夠用。
  if license:find(' AND ',1,true) then return nil end
  if license:find('MIT',1,true) then return owner..'\n\n'..clean(MIT) end
  if license:find('Apache-2.0',1,true) then return owner..'\n\n'..clean(apache) end
  if license:find('Zlib',1,true) then return owner..'\n\n'..clean(ZLIB) end
  return nil
end

local function unescape(text)
  return (text:gsub('&#x(%x+);',function(n) return utf8.char(tonumber(n,16)) end):gsub('&#(%d+);',function(n) return utf8.char(tonumber(n)) end)
    :gsub('&lt;','<'):gsub('&gt;','>'):gsub('&quot;','"'):gsub('&amp;','&'))
end

-- rustup 附的標準程式庫授權頁：每個相依套件一個 <h3>，全文在 <pre>。
function M.standard_library(html,apache)
  local rows={}
  local at=assert(html:find('id="out-of-tree-dependencies"',1,true),'標準程式庫的授權頁格式變了')
  local head=html:sub(1,at)
  local starts={}
  for from,title in html:gmatch('()<h3>%s*([^<]-)%s*</h3>') do if from>at then starts[#starts+1]={from,title} end end
  for i,item in ipairs(starts) do
    local part=html:sub(item[1],(starts[i+1] or {#html+1})[1]-1)
    local texts={}
    for text in part:gmatch('<pre[^>]*>(.-)</pre>') do texts[#texts+1]=clean(unescape((text:gsub('<[^>]+>','')))) end
    local name,version=item[2]:match('([%w_%-]+)%-(%d[%w%.%+%-]*)$')
    assert(name,'標準程式庫的授權頁看不懂：'..item[2])
    local license=clean(unescape(part:match('License:</b>%s*([^<]+)') or ''))
    if #texts==0 and not ELSEWHERE[name] then texts[1]=assert(M.standard(name,license,'',apache),'標準程式庫的授權頁沒有全文：'..item[2]..'（'..license..'）') end
    if #texts>0 then rows[#rows+1]={name=name,version=version,license=license,texts=texts} end
  end
  assert(#rows>0,'標準程式庫的授權頁沒有套件')
  -- 前半是標準程式庫自己的檔案與例外。
  local own=unescape((head:gsub('<head>.-</head>',''):gsub('<[^>]+>',''))):gsub('[ \t]*\n%s*\n%s*','\n\n')
  return rows,clean(own)
end

local function capture(exe,args,cwd)
  local r=process.run(exe,args,{cwd=cwd,check=false})
  if r.exit_code~=0 then error(('%s %s 失敗：\n%s'):format(exe,args[1],(r.stderr or ''):sub(-2000)),0) end
  return r.stdout
end

-- 每個平台的執行檔由哪些 cargo 套件組成；和 omfre_run_client、run_moba_split_local、omfre_apk 建置的一樣。
local function programs(target,from)
  if target=='android' then return {{from..'/client/android/app/Cargo.toml',{},'aarch64-linux-android'}} end
  local pc='x86_64-pc-windows-msvc'
  if target=='launcher' then return {{from..'/client/Cargo.toml',{'-p','om-launcher'},pc}} end
  return {
    {from..'/client/Cargo.toml',{'-p','om-game'},pc},
    {from..'/omoba-client-runtime/Cargo.toml',{},pc},
    {from..'/scripts/Cargo.toml',require('script_dlls').cargo_packages({},from),pc},
    -- 包裡的對局服務（omfre_integration.lua 的 build_host）：後端、配對伺服器、對局代理、登入小程式。
    {from..'/omb/Cargo.toml',{'-p','omobab'},pc},
    {from..'/erps/Cargo.toml',{'-p','erps','--features','accounts'},pc},
    -- 代理不在來源快照裡，打對局服務時才放進去；那時以前就讀主 repo 的。
    {(p.is_file(from..'/omoba-match-agent/Cargo.toml') and from or ROOT)..'/omoba-match-agent/Cargo.toml',{},pc},
    {from..'/client/Cargo.toml',{'-p','om-queue','-e','normal,dev,no-proc-macro'},pc}, -- 小程式是 example，另外用到 dev 相依
  }
end

-- 解析 cargo tree 的一行「名稱 v版本 (資料夾)|授權|網址」。
function M.tree_line(line)
  line=line:gsub('%s*%(%*%)%s*$','')
  local head,license,url=line:match('^(.-)|(.-)|(.*)$')
  if not head then return nil end
  local name,version,rest=head:match('^(%S+) v(%S+)%s*(.*)$')
  if not name then return nil end
  return {name=name,version=version,license=license,url=url:gsub('%s+$',''),here=rest:match('^%(([%a]:[^%)]*)%)') or rest:match('^%((/[^%)]*)%)')}
end

local function registry()
  local home=(os.getenv('CARGO_HOME') or (os.getenv('USERPROFILE') or os.getenv('HOME'))..'/.cargo'):gsub('\\','/')
  local folders={}
  for name in lfs.dir(home..'/registry/src') do if name~='.' and name~='..' then folders[#folders+1]=home..'/registry/src/'..name end end
  return function(name,version)
    for _,folder in ipairs(folders) do
      local at=folder..'/'..name..'-'..version
      if lfs.attributes(at,'mode')=='directory' then return at end
    end
  end
end

-- 收集全部元件。target 是 windows 或 android，from 是原始碼快照（預設主 repo）；extra.runtime 是附上的微軟 C++ 執行元件。
function M.collect(target,from,extra)
  from=(from or ROOT):gsub('\\','/')
  local components,texts,index={},{},{}
  local function put(kind,row,list)
    local ids,seen={},{}
    for _,text in ipairs(list) do
      text=clean(text)
      if text~='' then
        if not index[text] then texts[#texts+1]=text;index[text]=#texts-1 end
        local id=index[text]
        if not seen[id] then seen[id]=true;ids[#ids+1]=id end
      end
    end
    components[#components+1]={kind=kind,name=row.name,version=row.version or '',license=row.license,url=row.url or '',texts=ids}
  end

  local ofl
  -- 登入器用 Windows 內建的字型，也沒有遊戲素材。
  if target~='launcher' then
    local tools=dofile(ROOT..'/omfre/tools/toolchain.lua')
    local font,want
    for _,tool in ipairs(tools) do if tool.id=='fonts' then font=tool;for _,f in ipairs(tool.files) do if f.name=='LICENSE' then want=f end end end end
    assert(want,'omfre/tools/toolchain.lua 沒有字型授權檔')
    ofl=ROOT..'/omfre/target/tools/'..font.folder..'/LICENSE'
    assert(p.is_file(ofl),'缺字型授權檔：'..ofl..'（取得方式見 omfre/tools/fetch_tools.lua）')
    assert(hash.sha256(ofl):lower()==want.sha256,'字型授權檔的內容和 toolchain.lua 記的不同：'..ofl)
    put('font',{name='思源黑體 Noto Sans CJK TC',license='OFL-1.1',url='https://github.com/notofonts/noto-cjk'},{p.read(ofl,true)})
    for _,row in ipairs(ASSETS) do
      assert(p.is_file(ROOT..'/'..row.file),'缺素材授權檔：'..row.file)
      put('asset',row,{p.read(ROOT..'/'..row.file,true)})
    end
  end

  local runtime=extra and extra.runtime
  if runtime then
    put('runtime',{name='Microsoft Visual C++ Runtime（'..table.concat(runtime.files,'、')..'）',version=runtime.version,license='Microsoft Visual Studio 可轉散發程式碼',url='https://visualstudio.microsoft.com/license-terms/'},
      {('%s\n\nCopyright (c) Microsoft Corporation. All rights reserved.\n\nUnmodified redistributable files from the Visual Studio folder VC\\Redist\\MSVC\\%s, distributed with this application under the "Distributable Code" section of the Microsoft Visual Studio license terms:\nhttps://visualstudio.microsoft.com/license-terms/'):format(table.concat(runtime.files,', '),runtime.version)})
  end

  -- 電腦版的包帶著開局用的 Lua（match_launch_files.lua）。
  if target=='windows' then
    local lua=ROOT..'/tools/lua/'
    put('tool',{name='Lua',version='5.4.8',license='MIT',url='https://www.lua.org'},{p.read(lua..'LICENSE.txt',true)})
    put('tool',{name='LuaFileSystem',version='1.9.0',license='MIT',url='https://github.com/lunarmodules/luafilesystem'},{p.read(lua..'LUAFILESYSTEM_LICENSE.txt',true)})
  end

  local sysroot=capture('rustc',{'--print','sysroot'},from..'/omfre'):gsub('%s+$',''):gsub('\\','/')
  local page=sysroot..'/share/doc/rust/COPYRIGHT-library.html'
  assert(p.is_file(page),'找不到標準程式庫的授權頁：'..page)
  local apache=p.read(ROOT..'/specs/LICENSE-APACHE',true)
  local inner,own=M.standard_library(p.read(page,true),apache)
  put('rust',{name='Rust 標準程式庫',version=capture('rustc',{'--version'},from..'/omfre'):match('%d+%.%d+%.%d+'),license='MIT OR Apache-2.0',url='https://www.rust-lang.org'},{own,apache})

  local found,problems,find={},{},registry()
  for _,row in ipairs(inner) do found[row.name..' '..row.version]={row=row,texts=row.texts} end
  for _,program in ipairs(programs(target,from)) do
    local args={'tree','--offline','--locked','--manifest-path',program[1],'-e','normal,no-proc-macro','--target',program[3],'--prefix','none','-f','{p}|{l}|{r}'}
    for _,v in ipairs(program[2]) do args[#args+1]=v end
    local count=0
    for line in capture('cargo',args,p.parent(program[1])):gmatch('[^\r\n]+') do
      local row=M.tree_line(line)
      if row then
        count=count+1
        local key=row.name..' '..row.version
        local fork=row.here and FORKS[row.name]
        if not found[key] and (fork or not row.here) then
          local folder=fork and ROOT..'/'..fork or find(row.name,row.version)
          local list={}
          if folder then for _,file in ipairs(M.license_files(folder)) do list[#list+1]=p.read(file,true) end end
          if folder and #list==0 then list[1]=M.standard(row.name,row.license,'\n'..p.read(folder..'/Cargo.toml',true):gsub('\r',''),apache) end
          if #list==0 then problems[#problems+1]=('%s（%s）'):format(key,row.license=='' and '沒寫授權' or row.license) end
          -- 這兩種授權除了附全文，還要交代原始碼在哪、寫明用了誰的成果。
          if row.license:find('MPL',1,true) then list[#list+1]=('Source code of %s %s: https://crates.io/crates/%s/%s (unmodified).'):format(row.name,row.version,row.name,row.version) end
          if row.license:find('IJG',1,true) then list[#list+1]='This software is based in part on the work of the Independent JPEG Group.' end
          found[key]={row=row,texts=list}
        end
      end
    end
    assert(count>0,'cargo tree 沒有列出套件：'..program[1])
  end
  assert(#problems==0,'這些套件沒有可用的授權全文：\n  '..table.concat(problems,'\n  '))
  local names={}
  for name in pairs(found) do names[#names+1]=name end
  table.sort(names)
  for _,name in ipairs(names) do put('rust',found[name].row,found[name].texts) end
  return {schema='omfre.licenses.v1',components=components,texts=texts},ofl
end

function M.render(data,target)
  local out={(target=='launcher' and '登入器' or '本遊戲')..'使用的第三方元件與授權','Third-party components and licenses','','一、元件清單',''}
  for _,c in ipairs(data.components) do
    local refs={}
    for _,id in ipairs(c.texts) do refs[#refs+1]='['..(id+1)..']' end
    out[#out+1]=('%s %s  %s  %s  %s'):format(c.name,c.version,c.license,c.url,table.concat(refs,' ')):gsub('  +','  ')
  end
  out[#out+1]='';out[#out+1]='二、授權全文（編號對應上面的清單）'
  for i,text in ipairs(data.texts) do
    out[#out+1]='';out[#out+1]=('='):rep(78);out[#out+1]='['..i..']';out[#out+1]=('='):rep(78);out[#out+1]='';out[#out+1]=text
  end
  return table.concat(out,'\n')..'\n'
end

-- 內容夠不夠：字型的 OFL 全文要在，每個元件都要有全文。回傳問題，沒問題是 nil。
function M.problem(text,target)
  local ok,data=pcall(json.decode,text)
  if not ok or type(data)~='table' or data.schema~='omfre.licenses.v1' then return '授權資料讀不懂' end
  local font
  for _,c in ipairs(data.components or {}) do
    if #c.texts==0 then return c.name..' 沒有授權全文' end
    for _,id in ipairs(c.texts) do if not data.texts[id+1] then return c.name..' 的授權全文編號不對' end end
    if c.kind=='font' and data.texts[c.texts[1]+1]:find('SIL OPEN FONT LICENSE',1,true) then font=true end
  end
  if not font and target~='launcher' then return '沒有中文字型的授權全文' end
end

function M.write(target,folder,from,extra)
  local data,ofl=M.collect(target,from,extra)
  p.mkdir_p(folder)
  local text=json.encode(data)
  local problem=M.problem(text,target)
  assert(not problem,problem)
  p.write(p.join(folder,M.DATA),text,true,true)
  p.write(p.join(folder,M.TEXT),M.render(data,target),true,true)
  if ofl then p.write(p.join(folder,M.FONT),p.read(ofl,true),true,true) end
  print(('[omfre-licenses] %s：%d 個元件、%d 份全文，%s'):format(target,#data.components,#data.texts,folder))
  return data
end

if arg and arg[0] and arg[0]:match('omfre_licenses%.lua$') then
  local target,out,from=arg[1]
  local i=2
  while i<=#arg do
    if arg[i]=='--out' then i=i+1;out=arg[i] elseif arg[i]=='--source' then i=i+1;from=arg[i] else error('不認得的參數：'..arg[i],0) end
    i=i+1
  end
  if not (target=='windows' or target=='android' or target=='launcher') or not out then print('用法：tools/lua/lua.exe scripts/omfre_licenses.lua windows|android|launcher --out 資料夾 [--source 原始碼快照]') return end
  M.write(target,p.absolute(out),from and p.absolute(from))
end
return M
