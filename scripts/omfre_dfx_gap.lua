-- 特效語料的缺口清單：一份語料用到的每種模組、動態輸入、資料介面、渲染器與屬性、事件，現在能不能執行，各用了多少。
--
--   tools\lua\lua.exe scripts\omfre_dfx_gap.lua [--dfx DIR] [--doc FILE] [--out DIR] [--fx-gap EXE] [--modules DIR]
--
-- 預設對 ALICE 語料，更新 omfre/docs/spec/alice-gap.md 裡「產生的表」以下的內容（手寫的說明不動），並把逐特效的
-- 明細寫到 omfre/target/alice-gap/。專案自己的模組名稱只寫進明細，文件裡只有數量。
-- `--modules` 是 UE 匯出的專案模組（只在本機，見 omfre/docs/spec/export-niagara-graph.md），和特效一起編譯執行。
-- 先建置：cargo build --release -p dfx-runtime --example fx-gap
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')

local opts={dfx='omoba_art/frozen/alice-source-5128ed6f/DFX',doc='omfre/docs/spec/alice-gap.md',out='omfre/target/alice-gap',
  modules='omoba_art/frozen/alice-source-5128ed6f/modules',
  ['fx-gap']=(os.getenv('OMFRE_TARGET_DIR') or 'omfre/target')..'/release/examples/fx-gap.exe'}
for i=1,#arg,2 do
  local name=arg[i]:match('^%-%-(.+)$')
  assert(name and opts[name],'不認得的參數：'..arg[i])
  opts[name]=assert(arg[i+1],arg[i]..' 缺少值')
end
for name,value in pairs(opts) do opts[name]=path.absolute(value,b.root) end
local MARK='<!-- 以下由 scripts/omfre_dfx_gap.lua 產生，不要手改 -->'

local run=process.run(opts['fx-gap'],{opts.dfx,opts.out,opts.modules},{cwd=b.root})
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

-- 有特效用到它、而且那個特效跑得完，就算支援。
local needs,passed,works=rows('needs.tsv'),{},{}
for _,row in ipairs(needs) do if row[2]=='stage' and row[3]=='ok' then passed[row[1]]=true end end
for _,row in ipairs(needs) do if passed[row[1]] then works[row[2]..'\t'..row[3]]=true end end
local function supported(kind,key) return works[kind..'\t'..key] end

-- use[種類][名稱]={n=次數,systems=特效數}；blockers[特效][名稱]=擋住它的原因
local use,blockers,systems,running={},{},0,{}
local function block(file,why) blockers[file]=blockers[file] or {};blockers[file][why]=true end
for _,row in ipairs(needs) do
  local file,kind,key,n=row[1],row[2],row[3],tonumber(row[4])
  if kind=='stage' then systems=systems+1;blockers[file]=blockers[file] or {};if key=='ok' then running[#running+1]=file end end
  use[kind]=use[kind] or {}
  local item=use[kind][key] or {n=0,systems=0}
  use[kind][key]=item
  item.n=item.n+n;item.systems=item.systems+1
  if kind=='custom module' or kind=='custom dynamic input' then block(file,'專案模組')
  elseif (kind=='module' or kind=='dynamic input') and not supported(kind,key) then block(file,'缺模組 '..key)
  elseif kind=='renderer' and not supported(kind,key) then block(file,'渲染器 '..key)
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
  local done,done_uses=sum(use[kind[1]],function(key) return supported(kind[1],key) end)
  add(('| %s | %d | %d | %d | %d | %.0f%% |'):format(kind[2],all,done,all-done,uses,100*done_uses/uses))
end
for _,kind in ipairs{{'custom module','專案自訂模組'},{'custom dynamic input','專案自訂動態輸入'}} do
  local all,uses=sum(use[kind[1]],function() return true end)
  add(('| %s | %d | 直接執行 | 見下方診斷 | %d | — |'):format(kind[2],all,uses))
end
add(('\n特效 %d 個，發射器 %d 個。實際編譯並執行的結果：%s。'):format(systems,use.total.emitters.n,headline))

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
add(('| **現在：編譯並跑完 3 秒** | %d |'):format(#running))
add(('| 引擎模組、動態輸入、渲染器與所有用法都做完 | %d |'):format(runnable(true,true,true)))
local order={}
for _,kind in ipairs{'module','dynamic input'} do
  for key,item in pairs(use[kind]) do if not supported(kind,key) then order[#order+1]={why='缺模組 '..key,systems=item.systems} end end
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
local function by(kind) return function(key) return supported(kind,key) and '已支援' or '要做' end end
add('\n「已支援」是有特效用到它、而且跑得完。播放聲音與把資料交給藍圖的模組不影響粒子，直接略過，也算在內。')
listing('引擎模組','module',by('module'))
listing('引擎動態輸入','dynamic input',by('dynamic input'))
listing('資料介面（引擎模組與動態輸入的輸入裡有寫的）','data interface',by('data interface'))
listing('渲染器','renderer',function(key) return key=='ComponentRenderer' and '略過，不畫' or supported('renderer',key) and '已支援' or '要做' end)
listing('事件','event',by('event'))
listing('其他構造','other',function(key) return key=='GPU 模擬' and '走 CPU 路徑' or key=='RequiresPersistentIDs' and '要確認' or '要做' end)
listing('使用者參數型別','user parameter',by('user parameter'))
add('\n## 模組有做、但這種用法或寫法還不行\n\n| 診斷 | 內容 | 次數 | 特效 |\n|---|---|---:|---:|')
for _,key in ipairs(sorted(usage)) do
  local code,text=key:match('^(.-)\t(.*)$')
  add(('| %s | %s | %d | %d |'):format(code,(text:gsub('|','\\|')),usage[key].n,usage[key].systems))
end

local document=path.is_file(opts.doc) and path.read(opts.doc) or '# 缺口清單\n\n'
local at=document:find(MARK,1,true)
path.write(opts.doc,(at and document:sub(1,at-1) or document)..table.concat(lines,'\n')..'\n',true)
print(headline);print('更新 '..opts.doc)
