-- 特效語料的缺口清單：一份語料用到的每種模組、動態輸入、資料介面、渲染器與屬性、事件，現在能不能執行，各用了多少。
--
--   tools\lua\lua.exe scripts\omfre_dfx_gap.lua [--dfx DIR] [--doc FILE] [--out DIR] [--fx-gap EXE]
--
-- 預設對 ALICE 語料，更新 omfre/docs/spec/alice-gap.md 裡「產生的表」以下的內容（手寫的說明不動），並把逐特效的
-- 明細寫到 omfre/target/alice-gap/。專案自己的模組名稱只寫進明細，文件裡只有數量。
-- 先建置：cargo build --release -p dfx-runtime --example fx-gap
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')

local opts={dfx='omoba_art/frozen/alice-12a5f648/DFX',doc='omfre/docs/spec/alice-gap.md',out='omfre/target/alice-gap',
  ['fx-gap']=(os.getenv('OMFRE_TARGET_DIR') or 'omfre/target')..'/release/examples/fx-gap.exe'}
for i=1,#arg,2 do
  local name=arg[i]:match('^%-%-(.+)$')
  assert(name and opts[name],'不認得的參數：'..arg[i])
  opts[name]=assert(arg[i+1],arg[i]..' 缺少值')
end
for name,value in pairs(opts) do opts[name]=path.absolute(value,b.root) end
local MARK='<!-- 以下由 scripts/omfre_dfx_gap.lua 產生，不要手改 -->'

local run=process.run(opts['fx-gap'],{opts.dfx,opts.out},{cwd=b.root})
local headline=assert(run.stdout:match('([^\n]*停在的階段[^\n]*)'))

local function rows(name)
  local list={}
  for line in path.read(path.join(opts.out,name)):gmatch('[^\r\n]+') do
    local row={}
    for field in (line..'\t'):gmatch('([^\t]*)\t') do row[#row+1]=field end
    list[#list+1]=row
  end
  table.remove(list,1)
  return list
end

-- 內建實作的清單直接讀執行期的比對式：`("/Niagara/…", "1.0" | "1.1", …) =>`。
local supported,found={},0
local function runtime(name) return path.read(path.join(b.root,'omfre/crates/dfx-runtime/src/'..name)) end
for line in runtime('modules.rs'):gmatch('[^\r\n]+') do
  if line:match('^%s*%("/Niagara/') then
    local paths,versions={},{}
    for text in line:match('^(.-)=>'):gmatch('"([^"]+)"') do
      if text:sub(1,1)=='/' then paths[#paths+1]=text else versions[#versions+1]=text end
    end
    for _,p in ipairs(paths) do for _,v in ipairs(versions) do supported[p..'@'..v]=true;found=found+1 end end
  end
end
for line in runtime('engine.rs'):gmatch('[^\r\n]+') do
  if line:match('^%s*%("%u%w*/') then
    local names,versions={},{}
    for text in line:match('^(.-)=>'):gmatch('"([^"]+)"') do
      if text:find('/',1,true) then names[#names+1]=text else versions[#versions+1]=text end
    end
    for _,p in ipairs(names) do for _,v in ipairs(versions) do supported['/Niagara/Modules/'..p..'@'..v]=true;found=found+1 end end
  end
end
-- 動態輸入：算式表的項目都是 1.0 版；其餘是同樣的比對式，路徑省略開頭。
for line in runtime('dynamic.rs'):gmatch('[^\r\n]+') do
  local names,versions={},{}
  if line:match('^%s*%(?"%u%w*/') then
    for text in (line:match('^(.-)=>') or line:match('^%s*%(?"[^"]+"')):gmatch('"([^"]+)"') do
      if text:find('/',1,true) then names[#names+1]=text else versions[#versions+1]=text end
    end
    if #versions==0 then versions[1]='1.0' end
    for _,p in ipairs(names) do for _,v in ipairs(versions) do supported['/Niagara/DynamicInputs/'..p..'@'..v]=true;found=found+1 end end
  end
end
assert(found>=120,'讀不出執行期的內建模組，modules.rs 的寫法變了')
local RENDERERS={SpriteRenderer=true,LightRenderer=true,MeshRenderer=true,RibbonRenderer=true}
local INTERFACES={Curve=true,Vector2DCurve=true,VectorCurve=true,Vector4Curve=true,ColorCurve=true,SkeletalMesh=true}

-- use[種類][名稱]={n=次數,systems=特效數}；blockers[特效][名稱]=擋住它的原因
local use,blockers,systems,running={},{},0,{}
local function block(file,why) blockers[file]=blockers[file] or {};blockers[file][why]=true end
for _,row in ipairs(rows('needs.tsv')) do
  local file,kind,key,n=row[1],row[2],row[3],tonumber(row[4])
  if kind=='stage' then systems=systems+1;blockers[file]=blockers[file] or {};if key=='ok' then running[#running+1]=file end end
  use[kind]=use[kind] or {}
  local item=use[kind][key] or {n=0,systems=0}
  use[kind][key]=item
  item.n=item.n+n;item.systems=item.systems+1
  if kind=='custom module' or kind=='custom dynamic input' then block(file,'專案模組')
  elseif (kind=='module' or kind=='dynamic input') and not supported[key] then block(file,'缺模組 '..key)
  elseif kind=='renderer' and not RENDERERS[key] then block(file,'渲染器 '..key)
  end
end

-- 診斷：缺整個模組的已由上面算，這裡只留「模組有做、這種用法沒做」與語言、介面的問題。
local usage={}
for _,row in ipairs(rows('diag.tsv')) do
  local file,severity,code,message=row[1],row[3],row[4],row[6]
  if severity=='Error' and not message:find('沒有內建實作',1,true) and code~='DFX3001' and not message:find('Renderer 還不能執行',1,true)
    and not message:find('不支援 ComponentRenderer',1,true) then
    message=message:gsub("'/Game/[^']*'","（專案資產）"):gsub("發射器 '[^']*'：?",'發射器'):gsub("Stage '[^']*'",'Stage'):gsub("執行期沒有參數 '[^']*'","執行期沒有這個參數")
    -- 一次列出多個寫法的拆開算。
    local parts={}
    local head,list=message:match('^(.-的這些寫法還不能執行：)(.*)。$')
    if not head then head,list=message:match('^(.-不會讀：)(.*)。$') end
    if head then for each in (list..'、'):gmatch('(.-)、') do parts[#parts+1]=head..each end else parts[1]=message end
    for _,text in ipairs(parts) do
      local key=code..'\t'..text
      usage[key]=usage[key] or {n=0,files={},systems=0}
      usage[key].n=usage[key].n+1
      if not usage[key].files[file] then usage[key].files[file]=true;usage[key].systems=usage[key].systems+1 end
    end
    block(file,'用法')
  end
end

local lines={MARK,''}
local function add(text) lines[#lines+1]=text end
local function sorted(list) 
  local keys={}
  for key in pairs(list or {}) do keys[#keys+1]=key end
  table.sort(keys,function(x,y) if list[x].n~=list[y].n then return list[x].n>list[y].n end return x<y end)
  return keys
end
local function sum(list,want)
  local kinds,n=0,0
  for key,item in pairs(list or {}) do if want(key) then kinds=kinds+1;n=n+item.n end end
  return kinds,n
end

add('## 規模\n')
add('停用的發射器與停用的模組不算。\n\n| 項目 | 種類 | 已支援 | 要做 | 使用次數 | 其中已支援 |\n|---|---:|---:|---:|---:|---:|')
for _,kind in ipairs{{'module','引擎模組（含版本）'},{'dynamic input','引擎動態輸入（含版本）'}} do
  local all,uses=sum(use[kind[1]],function() return true end)
  local done,done_uses=sum(use[kind[1]],function(key) return supported[key] end)
  add(('| %s | %d | %d | %d | %d | %.0f%% |'):format(kind[2],all,done,all-done,uses,100*done_uses/uses))
end
for _,kind in ipairs{{'custom module','專案自訂模組'},{'custom dynamic input','專案自訂動態輸入'}} do
  local all,uses=sum(use[kind[1]],function() return true end)
  add(('| %s | %d | 0 | %d | %d | 0%% |'):format(kind[2],all,all,uses))
end
add(('\n特效 %d 個，發射器 %d 個。拿掉專案模組、用內建介面表檢查後：%s。'):format(systems,use.total.emitters.n,headline))

-- 照使用的特效數，一次做一個，看各做多少能解鎖幾個特效。
local gate={}
for file,list in pairs(blockers) do
  local key={project=list['專案模組'],usage=list['用法']}
  local modules={}
  for why in pairs(list) do if why:find('^缺模組') or why:find('^渲染器') then modules[#modules+1]=why end end
  gate[file]={key=key,modules=modules}
end
local function runnable(done,with_project,with_usage)
  local n=0
  for _,item in pairs(gate) do
    local ok=(with_project or not item.key.project) and (with_usage or not item.key.usage)
    for _,why in ipairs(item.modules) do ok=ok and (done==true or done[why]) end
    if ok then n=n+1 end
  end
  return n
end
add('\n## 做完哪些能跑幾個\n\n| 做完 | 能執行的特效 |\n|---|---:|')
-- 拿掉專案模組後能跑的，內容不一定完整；沒有用到專案模組的才算真的能播。
local complete=0
for _,file in ipairs(running) do if not blockers[file]['專案模組'] then complete=complete+1 end end
add(('| **現在：內容完整，編譯並跑完 3 秒** | %d |'):format(complete))
add(('| 現在：先拿掉專案模組（內容可能不完整），編譯並跑完 3 秒 | %d |'):format(#running))
add(('| 引擎模組、動態輸入、渲染器與所有用法，專案模組還沒有 | %d |'):format(runnable(true,false,true)))
add(('| 再加專案模組 | %d |'):format(runnable(true,true,true)))
local order={}
for _,kind in ipairs{'module','dynamic input'} do
  for key,item in pairs(use[kind]) do if not supported[key] then order[#order+1]={why='缺模組 '..key,systems=item.systems} end end
end
table.sort(order,function(x,y) if x.systems~=y.systems then return x.systems>y.systems end return x.why<y.why end)
local done={}
for key in pairs(use.renderer) do done['渲染器 '..key]=true end
add('\n缺的引擎模組與動態輸入照「用到的特效數」由多到少做，其他都假設已完成：\n\n| 做前幾種 | 能執行的特效 |\n|---:|---:|')
for i,item in ipairs(order) do
  done[item.why]=true
  if i==20 or i==40 or i==60 or i==80 or i==100 or i==#order then add(('| %d | %d |'):format(i,runnable(done,true,true))) end
end

local function listing(title,kind,mark)
  add('\n## '..title..'\n\n| 名稱 | 次數 | 特效 | 狀態 |\n|---|---:|---:|---|')
  for _,key in ipairs(sorted(use[kind])) do
    local item=use[kind][key]
    add(('| `%s` | %d | %d | %s |'):format((key:gsub('^/Niagara/',''):gsub('|','\\|')),item.n,item.systems,mark(key)))
  end
end
local function by(list) return function(key) return list[key] and '已支援' or '要做' end end
listing('引擎模組','module',by(supported))
listing('引擎動態輸入','dynamic input',by(supported))
listing('資料介面（引擎模組與動態輸入的輸入裡有寫的）','data interface',by(INTERFACES))
listing('渲染器','renderer',function(key) return RENDERERS[key] and (key=='RibbonRenderer' and '只有 `Shape = Plane`' or '已支援，屬性見下') or '要做' end)
listing('事件','event',function() return '已支援 `LocationEvent`' end)
for i=#lines,1,-1 do
  if lines[i]:match('^\n## 事件') then break end
  if not lines[i]:match('^| `LocationEvent') then lines[i]=lines[i]:gsub('已支援 `LocationEvent`','要做') else lines[i]=lines[i]:gsub('已支援 `LocationEvent`','已支援') end
end
listing('其他構造','other',function(key) return key=='GPU 模擬' and '走 CPU 路徑' or key=='RequiresPersistentIDs' and '要確認' or '要做' end)
listing('使用者參數型別','user parameter',function(key)
  local t=key:match('^DI<(.+)>$') or key
  return (({float=1,int=1,bool=1,Vector=1,Vector2=1,Vector4=1,Color=1,Position=1,Quat=1})[t] or INTERFACES[t]) and '已支援' or '要做'
end)
add('\n## 模組有做、但這種用法或寫法還不行\n\n| 診斷 | 內容 | 次數 | 特效 |\n|---|---|---:|---:|')
for _,key in ipairs(sorted(usage)) do
  local code,text=key:match('^(.-)\t(.*)$')
  add(('| %s | %s | %d | %d |'):format(code,(text:gsub('|','\\|')),usage[key].n,usage[key].systems))
end

local document=path.is_file(opts.doc) and path.read(opts.doc) or '# 缺口清單\n\n'
local at=document:find(MARK,1,true)
path.write(opts.doc,(at and document:sub(1,at-1) or document)..table.concat(lines,'\n')..'\n',true)
print(headline);print('更新 '..opts.doc)
