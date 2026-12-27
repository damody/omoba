-- 打包要讀的來源，從指定的提交取到自己的資料夾；工作目錄裡別人改到一半的不會進套件（2026-12-26）。
--   take(倉庫, 提交, 路徑, 資料夾)  取出 <路徑> 底下的檔，回傳（資料夾/路徑, 完整提交編號）
--   new_effects(匯出清單, 來源資料夾, 輸出檔)  來源裡有、匯出清單沒有的 .dfs 特效，寫成另一份清單；回傳檔名列表
--   note(報告檔, {名稱=提交})       在 omoba-pack 的報告開頭寫上各倉庫的提交
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local lfs=require('lfs')
local path,process=b.lib('path'),b.lib('process')
local M={}

local function files(folder,under,out)
  for name in lfs.dir(folder) do
    if name~='.' and name~='..' then
      local full,mode=folder..'/'..name,nil
      mode=lfs.symlinkattributes(full,'mode')
      assert(mode=='directory' or mode=='file','取出的資料夾裡有連結：'..full)
      if mode=='directory' then files(full,under..name..'/',out) else out[under..name]=true end
    end
  end
  return out
end

function M.take(repository,commit,wanted,folder)
  folder=path.absolute(folder):gsub('\\','/')
  repository=path.absolute(repository):gsub('\\','/')
  assert(folder:lower()~=repository:lower() and lfs.symlinkattributes(folder,'mode')~='link','不能取到倉庫本身或連結：'..folder)
  path.mkdir_p(folder)
  local index=folder..'.index'
  os.remove(index) -- 每次用新的 index，已經在的檔也一定重寫
  local function git(...) return process.run('git',{'-c','core.autocrlf=false','-c','core.quotepath=off','-C',repository,'--work-tree='..folder,...},{env={GIT_INDEX_FILE=index}}).stdout end
  local full=git('rev-parse','--verify',commit..'^{commit}'):match('%x+')
  local listed=git('ls-tree','-r','--name-only',full,'--',wanted)
  assert(listed~='',('%s 的 %s 裡沒有 %s'):format(repository,commit,wanted))
  git('checkout',full,'--',wanted)
  os.remove(index)
  local left=files(folder..'/'..wanted,wanted..'/',{})
  for name in listed:gmatch('[^\r\n]+') do assert(left[name],'沒有取出：'..name);left[name]=nil end
  -- 上一輪留下、這個提交已經沒有的檔會被一起打進去。
  for name in pairs(left) do assert(os.remove(folder..'/'..name)) end
  return folder..'/'..wanted,full
end

-- 匯出清單是照 Unreal 的資產登錄產生的；不經 Unreal 新做的特效不在裡面，檔案進了套件，遊戲用 /Game/ 路徑卻找不到。
-- from 是 omfue（或它的取出副本），DFX/ 對應 /Game/。
function M.new_effects(manifest,from,out)
  local known,added,rows=assert(path.read(manifest,true)),{},{}
  local function visit(folder,under)
    for name in lfs.dir(folder) do
      if name~='.' and name~='..' then
        if lfs.attributes(folder..'/'..name,'mode')=='directory' then visit(folder..'/'..name,under..name..'/')
        elseif name:match('%.dfs$') and not known:find('"omfue/DFX/'..under..name..'"',1,true) then added[#added+1]=under..name end
      end
    end
  end
  visit(from..'/DFX','')
  table.sort(added)
  for i,name in ipairs(added) do
    local file=from..'/DFX/'..name
    local stem=name:gsub('%.dfs$','')
    rows[i]={aliases={('/Game/%s.%s'):format(stem,stem:match('[^/]+$'))},bytes=lfs.attributes(file,'size'),file='omfue/DFX/'..name,kind='effect',sha256=b.lib('hash').sha256(file):lower()}
  end
  if #rows>0 then
    for i,row in ipairs(rows) do rows[i]=b.lib('json').encode(row) end
    path.write(out,'{"schema":"omfre.export-manifest.v1","root":"主 repo 根目錄","entries":[\n'..table.concat(rows,',\n')..'\n],"builtin":[],"absent":[],"missing":[]}\n',true,true)
  end
  return added
end

function M.note(report,commits)
  local text=assert(path.read(report,true))
  local names={}
  for name in pairs(commits) do names[#names+1]=name end
  table.sort(names)
  for i,name in ipairs(names) do
    assert(name:match('^[%w_%-]+$') and commits[name]:match('^%x+$'),'提交編號不對：'..name)
    names[i]=('"%s": "%s"'):format(name,commits[name])
  end
  local changed,count=text:gsub('^%s*{',function() return '{\n  "source_commits": {'..table.concat(names,', ')..'},' end,1)
  assert(count==1,'看不懂的報告：'..report)
  path.write(report,changed,true,true)
end

return M
