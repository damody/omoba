-- 從 omfue 的 C++ 抽出每個 OM_* log 標記的全部格式字串，產生 omfre 的標記登記表。
--   tools\lua\lua.exe scripts\omfre_markers.lua [--check]
-- 等級與工作包取自 omfre/docs/baseline/log-markers.md。輸出 omfre/crates/om-harness/src/markers.tsv：
--   標記 <Tab> 等級 <Tab> 工作包 <Tab> UE log 類別 <Tab> UE log 等級 <Tab> 格式（標記之後，C 的 printf 寫法）
-- 行首的時間戳、格號、類別與等級有腳本在解析，所以類別與等級也要登記。
-- --check 只比對，不寫檔；omfue 新增或改了格式時回傳 1。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')
local lfs=require('lfs')
local M={}

-- 依序列出字串常值與它所在的 UE_LOG（類別、等級）；相鄰的 TEXT("a") TEXT("b") 併成一個（UE 的長格式都這樣斷行）。
function M.literals(text)
  local out,pos,last_end={log={}},1,nil
  while true do
    local a=text:find('["/\']',pos)
    if not a then break end
    local two,char=text:sub(a,a+1),text:sub(a,a)
    if two=='//' then pos=(text:find('\n',a,true) or #text)+1
    elseif two=='/*' then pos=select(2,text:find('*/',a+2,true)) or #text;pos=pos+1
    elseif char=='/' then pos=a+1
    else
      local i=a+1
      while i<=#text and text:sub(i,i)~=char do
        if text:sub(i,i)=='\\' then i=i+1 end
        i=i+1
      end
      if char=='"' then
        local value=text:sub(a+1,i-1):gsub('\\(.)',function(c) return ({n='\n',t='\t'})[c] or c end)
        local between=last_end and text:sub(last_end+1,a-1)
        if between and between:match('^%s*%)?%s*TEXT%($') or between and between:match('^%s*$') then
          out[#out]=out[#out]..value
        else
          local head=text:sub(math.max(1,a-160),a-1)
          local category,verbosity=head:match('UE_LOG%(%s*([%w_]+)%s*,%s*([%w_]+)%s*,[^;]*$')
          out[#out+1]=value;out.log[#out]={category or 'LogTemp',verbosity or 'Display'}
        end
        last_end=i
      end
      pos=i+1
    end
  end
  return out
end

-- 先組好字串、隔一層才 UE_LOG 的標記，類別看不出來，照實際 log 寫。
M.INDIRECT={OM_PERF='LogOmWorldBridge',OM_PERF_ENABLE='LogOmWorldBridge',OM_PERF_HIST='LogOmWorldBridge',OM_PERF_VIEW='LogOmWorldBridge'}

-- 前半與後半分在兩個函式裡相接的格式（OmPresentationPerf.cpp 的 FormatCommon）。
M.TAIL={OM_PERF='^,"[%w_]+_is":".*}$'}

function M.levels(document)
  local levels={}
  for name,level,package in document:gmatch('\n| `(OM_[%u%d_]+)` | ([^ |]+) | (W%d+) |') do
    levels[name]={level=level,package=package}
  end
  return levels
end

local function sources(directory,out)
  for name in lfs.dir(directory) do
    if name~='.' and name~='..' then
      local full=path.join(directory,name)
      if path.is_directory(full) then
        -- 測試裡的字串不是遊戲會印的標記。
        sources(full,out)
      elseif name:match('%.cpp$') and not name:match('Tests?%.cpp$') or name:match('%.h$') then out[#out+1]=full end
    end
  end
  return out
end

function M.collect(root,levels)
  local rows,seen,tails={},{},{}
  local files=sources(root,{});table.sort(files)
  for _,file in ipairs(files) do
    local literals=M.literals(path.read(file))
    for index,literal in ipairs(literals) do
      for name,pattern in pairs(M.TAIL) do if literal:match(pattern) then tails[name]=tails[name] or {};table.insert(tails[name],literal) end end
      local name,rest=literal:match('^(OM_[%u%d_]+)(.*)$')
      if name and levels[name] and (rest=='' or rest:match('^[%s{:]')) then
        rest=rest:gsub('^ ',''):gsub('[\t\n]',' ')
        local key=name..'\t'..rest
        if not seen[key] then
          seen[key]=true
          rows[#rows+1]=table.concat({name,levels[name].level,levels[name].package,M.INDIRECT[name] or literals.log[index][1],literals.log[index][2],rest},'\t')
        end
      end
    end
  end
  for name,list in pairs(tails) do
    for index=#rows,1,-1 do
      if rows[index]:match('^[^\t]+')==name then
        local head=table.remove(rows,index)
        for _,tail in ipairs(list) do rows[#rows+1]=head..tail end
      end
    end
  end
  table.sort(rows)
  return rows
end

if arg and arg[0] and arg[0]:match('omfre_markers%.lua$') then
  local levels=M.levels(path.read(path.join(b.root,'omfre/docs/baseline/log-markers.md')))
  local rows=M.collect(path.join(b.root,'omfue/Plugins/OmRuntime/Source'),levels)
  local target=path.join(b.root,'omfre/crates/om-harness/src/markers.tsv')
  local text=table.concat(rows,'\n')..'\n'
  local found={}
  for _,row in ipairs(rows) do found[row:match('^[^\t]+')]=true end
  for name in pairs(levels) do if not found[name] then print('找不到格式字串：'..name) end end
  if arg[1]=='--check' then
    if path.is_file(target) and path.read(target):gsub('\r\n','\n')==text then print('標記登記表相符，'..#rows..' 種格式');return end
    print('標記登記表過期，重跑 scripts/omfre_markers.lua');os.exit(1)
  end
  path.write(target,text,true)
  print(('%d 種格式 -> %s'):format(#rows,target))
end
return M
