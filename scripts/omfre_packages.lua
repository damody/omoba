-- 共用資產套件的版本。
--
--   tools\lua\lua.exe scripts\omfre_packages.lua                                列出各版本與現用的
--   tools\lua\lua.exe scripts\omfre_packages.lua publish 資料夾 [windows|android|all]   把打好的套件設成現用
--
-- 每一版放在 omfre/target/packages/versions/<平台>/<時間>-<內容編號>/，寫好後不再更動；最新的就是現用。
-- 資料夾先用別的名字寫完再改名，所以啟動的人不會看到寫到一半的版本。每場開局時由 omfre_run_client 記下當時的版本，
-- 之後換新版不影響已經開的局，也不用等它們結束。
-- omfre/target/packages/omfre-<平台>.omp 仍然指向現用版（硬連結），給工具與測試讀；不要直接覆寫它，要換就用 publish。
-- 只留 3 份，但 12 小時內的一律保留（一場局最多幾小時）。內容和現用版相同就不另存一份。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local lfs=require('lfs')
local M={KEEP=3,KEEP_S=12*3600}

function M.folder(root) return path.join(root or b.root,'omfre','target','packages') end
local function base(root,platform) return path.join(M.folder(root),'versions',platform) end
local function file_name(platform) return 'omfre-'..platform..'.omp' end
local function report_name(platform) return 'omfre-'..platform..'.report.json' end

-- 新的在前。
function M.versions(root,platform)
  local dir,out=base(root,platform),{}
  if not path.is_directory(dir) then return out end
  for name in lfs.dir(dir) do
    local at,id=name:match('^(%d+)%-(%x+)$')
    local file=path.join(dir,name,file_name(platform))
    if at and path.is_file(file) then
      out[#out+1]={name=name,at=tonumber(at),id=id,dir=path.join(dir,name),file=file,report=path.join(dir,name,report_name(platform))}
    end
  end
  table.sort(out,function(x,y) return x.at>y.at end)
  return out
end

-- 現用版；還沒用 publish 換過就是 nil。
function M.current(root,platform) return M.versions(root,platform)[1] end

local function copy(from,to)
  local input,output=assert(io.open(from,'rb')),assert(io.open(to,'wb'))
  while true do
    local chunk=input:read(8*1024*1024)
    if not chunk then break end
    assert(output:write(chunk))
  end
  input:close();assert(output:close())
  assert(lfs.attributes(from,'size')==lfs.attributes(to,'size'),'複製不完整：'..to)
end

-- 先改名，讓它不再算一個版本；有程式開著、刪不掉時印出來，下次換版再試。
local function remove(dir)
  local gone=dir:find('.old-',1,true) and dir or path.join(path.parent(dir),'.old-'..dir:match('([^/\\]+)$'))
  if gone==dir or os.rename(dir,gone) then
    for name in lfs.dir(gone) do if name~='.' and name~='..' then os.remove(path.join(gone,name)) end end
    if lfs.rmdir(gone) then return end
  end
  print('[omfre-packages] 舊版還有程式開著，先留著：'..dir)
end

-- 固定檔名改指到這一版。有程式不肯讓它改名時回傳原因，現用版不受影響。
local function point(root,platform,version)
  for _,item in ipairs{{version.file,file_name(platform)},{version.report,report_name(platform)}} do
    local fixed=path.join(M.folder(root),item[2])
    local fresh,old=fixed..'.new',fixed..'.old'
    os.remove(fresh);os.remove(old)
    local ok,why=lfs.link(item[1],fresh,false)
    if not ok then return why end
    if path.exists(fixed) then
      ok,why=os.rename(fixed,old)
      if not ok then os.remove(fresh) return why end
    end
    ok,why=os.rename(fresh,fixed)
    if not ok then os.rename(old,fixed) return why end
    os.remove(old)
  end
end

-- 家紋只在本機、不進版控：少了它打包不會報錯，遊戲會改用通用圖案。所以打包前和同資料夾 README.md 寫的 SHA-256 核對。
function M.verify_crests(folder)
  local file=path.join(folder,'crests.bin')
  assert(path.is_file(file),'缺家紋檔，不打包：'..file)
  local want=path.read(path.join(folder,'README.md')):match('SHA%-256 `(%x+)`')
  assert(want and #want==64,'家紋的 README.md 沒寫 crests.bin 的 SHA-256：'..folder)
  local have=b.lib('hash').sha256(file):lower()
  assert(have==want:lower(),('家紋檔和 README.md 寫的不同，不打包。檔案 %s，應為 %s'):format(have,want))
  return have
end

function M.publish(root,folder,platform,now)
  local from,report=path.join(folder,file_name(platform)),path.join(folder,report_name(platform))
  local facts=json.read(report)
  local id=assert(facts.content_id,'報告沒有內容編號：'..report)
  for _,key in ipairs{'failures','missing_references','missing_in_export'} do
    assert(#(facts[key] or {})==0,('%s 的 %s 不是空的，不能設成現用'):format(report,key))
  end
  local dir=path.mkdir_p(base(root,platform))
  local latest=M.current(root,platform)
  if latest and latest.id==id:sub(1,12) then return latest,point(root,platform,latest) end
  now=math.max(now or os.time(),latest and latest.at+1 or 0)
  local name=('%d-%s'):format(now,id:sub(1,12))
  local partial=path.join(dir,'.partial-'..name)
  path.mkdir_p(partial)
  copy(from,path.join(partial,file_name(platform)));copy(report,path.join(partial,report_name(platform)))
  assert(os.rename(partial,path.join(dir,name)))
  local version=M.current(root,platform)
  assert(version.name==name,'有人同時換了更新的版本：'..version.name)
  local why=point(root,platform,version)
  for index,old in ipairs(M.versions(root,platform)) do
    if index>M.KEEP and now-old.at>M.KEEP_S then remove(old.dir) end
  end
  for name in lfs.dir(dir) do if name:match('^%.old%-') then remove(path.join(dir,name)) end end
  return version,why
end

if arg and arg[0] and arg[0]:match('omfre_packages%.lua$') then
  local usage='用法：omfre_packages.lua [publish 資料夾 [windows|android|all]]'
  if arg[1]=='publish' then
    local folder,which=path.absolute((assert(arg[2],usage))),arg[3] or 'all'
    assert(which=='all' or which=='windows' or which=='android',usage)
    for _,platform in ipairs(which=='all' and {'windows','android'} or {which}) do
      local version,why=M.publish(b.root,folder,platform)
      print(('[omfre-packages] %s 現用：%s'):format(platform,version.id))
      if why then print(('[omfre-packages] 固定檔名 %s 還指向舊版（%s）；開局不受影響，稍後再 publish 一次'):format(file_name(platform),why)) end
    end
  else
    assert(not arg[1],usage)
    for _,platform in ipairs{'windows','android'} do
      for index,v in ipairs(M.versions(b.root,platform)) do
        print(('%s  %s  %s%s'):format(platform,os.date('%m-%d %H:%M:%S',v.at),v.id,index==1 and '  現用' or ''))
      end
    end
  end
end
return M
