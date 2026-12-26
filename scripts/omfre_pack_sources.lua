-- 打包要讀的來源，從指定的提交取到自己的資料夾；工作目錄裡別人改到一半的不會進套件（2026-12-26）。
--   take(倉庫, 提交, 路徑, 資料夾)  取出 <路徑> 底下的檔，回傳（資料夾/路徑, 完整提交編號）
--   note(報告檔, {名稱=提交})       在 om-pack 的報告開頭寫上各倉庫的提交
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
