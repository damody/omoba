-- 發佈包自帶的「開局用的檔」：開局腳本、Lua、英雄名單與配方、後端設定。試玩指定版本時只讀包裡這一份，
-- 工作目錄被改到一半也不影響（2026-12-26，為 1 月 15 日展示）。
--
-- 放在 <發佈包>/host/launch，排法和 repo 根目錄一樣，所以腳本不用改就能在裡面跑：
--   scripts/*.lua、tools/lua         從指定的提交取；只放三支入口用得到的，由 require 一路追下去
--   scripts/lua_data/moba_role_match.json   名單與配方，打包時就算好。原本的 .lua 開局時還會去讀整套物品與技能資料
--   omb/                             後端開起來會讀的設定（工作目錄就是它），見 M.OMB
--   tools/lua-host/omoba-lua-host.exe  Lua 工具用的小程式。**不是從提交編的**，是打包那台電腦現用的那一個（原始碼比它新會先自動重編）；
--                    太舊、不認得包裡的 Lua 時，打包最後的自我測試會失敗
--   launch-files.json                每個檔的大小與雜湊，也包含旁邊 host/release 的程式與遊戲模組；另記兩個提交
-- 不在裡面、還是用這台電腦的：場次登記與配埠（target/locks）、帳號與評分（.run-local/omfre-play）、
-- 不雅字清單（.run-local/erps-config，沒有就不擋）。玩家資料一律不進包，做完會再掃一次（M.private）。
-- 這台電腦有 omoba 的工作目錄、包又放在裡面時，用那個目錄；沒有就用使用者資料夾的 omoba-play。包本身開局時不會被寫入。
--
--   tools\lua\lua.exe scripts\match_launch_files.lua --check 發佈包資料夾     比對雜湊，少了或不符就列出來
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local lfs=require('lfs')
local path,json,platform,process=b.lib('path'),b.lib('json'),b.lib('platform'),b.lib('process')
local M={SCHEMA=1,FOLDER='launch',ENTRIES={'omfre_play','matched_match','erps_lan'},RECIPE='scripts/lua_data/moba_role_match'}
M.MAP='nobu' -- 信長圖；綠底的快速圖只給開發用（使用者 2026-12-26）
M.OMB={'game.toml','log4rs.yml','player_profile.json','item-configs/items.json'}
M.RUNTIME={'vcruntime140.dll'}
M.LUA={'lua.exe','lua54.dll','lfs.dll','LICENSE.txt','LUAFILESYSTEM_LICENSE.txt'}

function M.folder(host) return path.join(host,M.FOLDER) end
function M.has(host) return path.is_file(path.join(M.folder(host),platform.LAUNCH_FILES)) end

-- 這些入口會用到的腳本，從 root 底下的原始碼一路追 require。
function M.scripts(root,entries)
  local list,seen={},{}
  local function visit(name,from)
    if name=='lfs' or name:match('%.$') or seen[name] then return end
    seen[name]=true
    local file=name:match('^tools%.') and name:gsub('%.','/')..'.lua' or 'scripts/'..name:gsub('%.','/')..'.lua'
    assert(path.is_file(path.join(root,file)),(from or '入口')..' 要用的 '..file..' 不在這個提交裡')
    list[#list+1]=file
    local text=path.read(path.join(root,file)):gsub('%-%-[^\n]*','')
    for other in text:gmatch('require%s*%(?%s*[\'"]([%w_%.]+)[\'"]') do visit(other,file) end
    for other in text:gmatch('[%.%s]lib%s*%(?%s*[\'"]([%w_]+)[\'"]') do visit('tools.lua.lib.'..other,file) end
  end
  for _,name in ipairs(entries or M.ENTRIES) do visit(name) end
  table.sort(list)
  return list
end

-- 從提交取出檔案到 folder。另用一份 index，不動倉庫的。
local function take(repository,commit,folder,wanted)
  local index=folder..'.index'
  os.remove(index)
  local function git(...)
    return process.run('git',{'-c','core.autocrlf=false','-C',repository,'--work-tree='..folder,...},{env={GIT_INDEX_FILE=index}}).stdout
  end
  local full=git('rev-parse','--verify',commit..'^{commit}'):match('%x+')
  git('checkout',full,'--',table.unpack(wanted))
  os.remove(index)
  return full
end

local function each_file(folder,under,visit)
  local names={}
  for name in lfs.dir(folder) do if name~='.' and name~='..' then names[#names+1]=name end end
  table.sort(names)
  for _,name in ipairs(names) do
    local full=path.join(folder,name)
    if path.is_directory(full) then each_file(full,under..name..'/',visit) else visit(under..name,full) end
  end
end

-- 只刪自己做的資料夾，不跟著連結走。
function M.remove(folder)
  if not lfs.symlinkattributes(folder) then return end
  assert(lfs.symlinkattributes(folder,'mode')=='directory','不是一般資料夾，不刪：'..folder)
  for name in lfs.dir(folder) do
    if name~='.' and name~='..' then
      local full=path.join(folder,name)
      if lfs.symlinkattributes(full,'mode')=='directory' then M.remove(full) else assert(os.remove(full)) end
    end
  end
  assert(lfs.rmdir(folder))
end

-- 在 host 資料夾裡做這一份；release 要先放好。sources：{omoba=提交, omb=提交}，沒給的用現在的 HEAD。
-- 全部做完才寫 launch-files.json，做到一半的不會被當成有。
function M.make(host,sources,root)
  sources,root=sources or {},root or b.root
  local folder,work=M.folder(host),path.absolute(path.join(host,'launch-source'))
  M.remove(folder);M.remove(work)
  path.mkdir_p(path.join(work,'omb'))
  local commits={
    omoba=take(root,sources.omoba or 'HEAD',work,{':(glob)scripts/*.lua','scripts/lua_data','tools/lua'}),
    omb=take(path.join(root,'omb'),sources.omb or 'HEAD',path.join(work,'omb'),M.OMB)}
  local function copy(from,name) path.write(path.join(folder,name),path.read(from,true),true,true) end
  local wanted=M.scripts(work)
  for _,name in ipairs(M.LUA) do wanted[#wanted+1]='tools/lua/'..name end
  for _,name in ipairs(M.OMB) do wanted[#wanted+1]='omb/'..name end
  for _,name in ipairs(wanted) do copy(path.join(work,name),name) end
  copy(b.lib('host').executable(),'tools/lua-host/omoba-lua-host.exe')
  -- 微軟的執行元件：沒裝過的電腦要靠包自己帶的那一份。遊戲旁邊本來就有，這裡的程式也要用。
  local game=path.is_directory(path.join(path.parent(host),'Windows')) and path.join(path.parent(host),'Windows') or path.parent(host)
  for _,name in ipairs(M.RUNTIME) do
    local from=path.join(game,name)
    assert(path.is_file(from),'發佈包缺少微軟執行元件，沒裝過的電腦會開不起來：'..from)
    copy(from,'tools/lua-host/'..name)
    path.write(path.join(host,'release',name),path.read(from,true),true,true)
  end
  path.write(path.join(folder,M.RECIPE..'.json'),json.encode(assert(loadfile(path.join(work,M.RECIPE..'.lua')))()),true)
  M.remove(work)
  local found=M.private(host)
  assert(#found==0,'這些檔不可以進發佈包：'..table.concat(found,'、'))
  local names,files={},{}
  local function note(prefix) return function(name,full) names[#names+1]=prefix..name;files[#files+1]=full end end
  each_file(folder,'launch/',note(''))
  each_file(path.join(host,'release'),'release/',note(''))
  each_file(path.join(host,'scripts'),'scripts/',note(''))
  local rows={}
  for i,digest in ipairs(b.lib('hash').sha256_many(files)) do
    rows[i]={file=names[i],size=lfs.attributes(files[i],'size'),sha256=digest:lower()}
  end
  path.write(path.join(folder,platform.LAUNCH_FILES),json.encode({schema_version=M.SCHEMA,commits=commits,local_builds={'launch/tools/lua-host/omoba-lua-host.exe'},files=rows}),true)
  -- 用包裡的 Lua 把每支腳本讀過一次、叫一次小程式；少帶了什麼，打包當下就會知道。
  local tried=process.run(path.join(folder,'tools','lua','lua.exe'),{path.join(folder,'scripts','match_launch_files.lua'),'--self-test'},{cwd=folder,check=false})
  if tried.exit_code~=0 then
    os.remove(path.join(folder,platform.LAUNCH_FILES))
    error('包裡開局用的檔自己跑不起來：\n'..(tried.stderr or '')..(tried.stdout or ''),0)
  end
  return commits
end

-- 不該出現在包裡的檔名：帳號、金鑰、憑證、信箱紀錄、私人資料夾、名字清單。
local PRIVATE={'^private$','^%.run%-local$','accounts','secret','%.pem$','%.key$','%.pfx$','^mail','blocked%-names','password','credential','^%.env','%.jsonl$','%.log$','^state%.json$'}
function M.private(folder)
  local found={}
  each_file(folder,'',function(name)
    for part in name:lower():gmatch('[^/]+') do
      for _,pattern in ipairs(PRIVATE) do if part:match(pattern) then found[#found+1]=name;return end end
    end
  end)
  return found
end

function M.self_test()
  assert(platform.packaged,'只能在包裡跑')
  package.loaded.match_launch_files=M
  for _,row in ipairs(json.read(path.join(b.root,platform.LAUNCH_FILES)).files) do
    local name=row.file:match('^launch/(.+%.lua)$')
    if name then assert(loadfile(path.join(b.root,name))) end
  end
  for _,name in ipairs(M.ENTRIES) do require(name) end
  local recipe=require('moba_role_launch').load_recipe({recipe=M.RECIPE..'.json',hero_selections={}})
  assert(recipe.map_id==M.MAP,'玩家只玩 '..M.MAP..' 這張圖，配方卻是 '..tostring(recipe.map_id))
  b.lib('host').call('caller_owned',{})
end

-- 少了的與雜湊不符的檔，一行一個；空的表示完好。
-- under 給 'launch/' 就只看腳本那些小檔。
function M.problems(host,under)
  local ok,record=pcall(json.read,path.join(M.folder(host),platform.LAUNCH_FILES))
  if not ok or type(record)~='table' or type(record.files)~='table' or #record.files==0 then return {'launch/'..platform.LAUNCH_FILES..' 讀不出來'} end
  if record.schema_version~=M.SCHEMA then return {'launch/'..platform.LAUNCH_FILES..' 是別的格式（'..tostring(record.schema_version)..'）'} end
  local bad,rows,files={},{},{}
  for _,row in ipairs(record.files) do
    local file=path.join(host,row.file)
    local size=lfs.attributes(file,'size')
    if under and row.file:sub(1,#under)~=under then -- 這次不看
    elseif not size then bad[#bad+1]='少了 '..row.file
    elseif size~=row.size then bad[#bad+1]='內容不符 '..row.file
    else rows[#rows+1]=row;files[#files+1]=file end
  end
  for i,digest in ipairs(b.lib('hash').sha256_many(files)) do
    if digest:lower()~=rows[i].sha256 then bad[#bad+1]='內容不符 '..rows[i].file end
  end
  return bad
end

if arg and arg[0] and arg[0]:match('match_launch_files%.lua$') then
  if arg[1]=='--self-test' then M.self_test();return end
  assert(arg[1]=='--check' and arg[2] and not arg[3],'用法：match_launch_files.lua --check 發佈包資料夾')
  local host=path.join(path.absolute(arg[2]),'host')
  if not M.has(host) then print('這個包沒有自帶開局用的檔（舊包）');os.exit(1,true) end
  local bad=M.problems(host)
  for _,line in ipairs(bad) do print(line) end
  print(#bad==0 and '完好' or ('共 %d 個檔有問題'):format(#bad))
  if #bad>0 then os.exit(1,true) end
end
return M
