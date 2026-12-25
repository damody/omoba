-- 磁碟用量報表：target 與 omfre/target 底下每個資料夾多大、最近什麼時候寫過、是哪條線的、比上次多了多少，
-- 以及看起來可以清的。只看，不刪任何東西；要清由那條線自己決定。
--
--   tools\lua\lua.exe scripts\disk_report.lua [--all] [--minutes 30]
--
-- --all      全部列出（平常只列前 40 大）
-- --minutes  「最近新寫」算幾分鐘內建立或改寫的檔（預設 30）；沒有上一次的結果時看這個
--
-- 約半分鐘，低優先權。結果存在 target/disk-report/last.json，下次執行和它比。
-- 同一個檔案有好幾個名字（硬連結）時，每個資料夾裡只算一次；「共用」是別的資料夾也有的部分，刪掉這裡不會多出空間。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,json,host,process=b.lib('path'),b.lib('json'),b.lib('host'),b.lib('process')
local lfs=require('lfs')
local M={SCHEMA='omoba.disk-report.v1',PART=256*1024*1024,OLD_DAYS=3,TEST_HOURS=12,LEAST=200*1024*1024}
-- 給使用者看的成品與要重新下載的工具，再久沒動也不算可以清。
local KEEP={['驗收影片']=true,ref=true,tools=true,kamon4000=true}
local PROGRAMS={'om-client.exe','omobab.exe','omoba-client-runtime.exe'}

-- 名字裡沒有線號的。取自各線狀態檔與建立它的工具；沒寫到的顯示「不明」。
local OWNERS={
  ['art-upload']='W11',['kamon4000']='W18',flowhmr='W15 動補',['script-store']='共用（每局的腳本 DLL）',['run-bin']='共用（執行副本）',
  ['server-logs']='共用（後端紀錄）',locks='共用（鎖）',land='共用（land_to_live）',snapshots='共用（原始碼快照）',['ue-run']='共用（Unreal 執行副本）',
  ['fx-family']='特效工具',['grok-video']='生成影片',['grok-image']='生成圖',['interactive-runs']='Unreal 驗證局',site='W13 官網',
  release='共用正式建置',debug='共用除錯建置',packages='W5 資產套件',['release-pkg']='W5 發佈包',['pack-cache']='W5',['own-animations']='W5',
  export='W1 匯出',['export-log']='W1 匯出',['export-raw']='W1 匯出',['export-fields']='W1 匯出',['export-ground']='W1 匯出',export2='W1 匯出',baseline='W1 基準照片',
  editor='W16',['editor-ready']='W16 試用版',['editor-smoke']='W16',erps='W19',['alice-accept']='W11',coord='協調者',
  tools='共用（NDK 等工具）',android='手機建置',['aarch64-linux-android']='手機建置',recordings='W16 編輯器的錄檔',spotlight='共用（展示局）',pipeline='共用（一條龍）',
  ['shader-cache']='共用（著色器快取）',['disk-report']='這個報表',
}
function M.owner(name)
  if OWNERS[name] then return OWNERS[name] end
  local line=name:match('^[wW](%d+)') or name:match('%-[wW](%d+)')
  if line then return 'W'..line end
  if name:match('^coord') then return '協調者' end
  if name:match('%-tests?$') or name:match('%-test%-%d') then return '測試留下的' end
  return '不明'
end

function M.size(bytes)
  if bytes>=1e9 then return ('%.1f GB'):format(bytes/1e9) end
  return ('%.0f MB'):format(bytes/1e6)
end
local function change(bytes) return (bytes<0 and '-' or '+')..M.size(math.abs(bytes)) end

local function key(path) return (path:gsub('\\','/'):gsub('^'..b.root:gsub('\\','/'):gsub('%p','%%%0')..'/','')) end

function M.scan(root,minutes)
  local folders,loose={},{}
  for _,base in ipairs{p.join(root,'target'),p.join(root,'omfre','target')} do
    for name in lfs.dir(base) do
      local file=p.join(base,name)
      if name~='.' and name~='..' and lfs.symlinkattributes(file,'mode')~='link' then
        local facts=lfs.attributes(file)
        if facts and facts.mode=='directory' then folders[#folders+1]=file
        elseif facts then loose[#loose+1]=facts.size end
      end
    end
  end
  local started=os.time()
  local rows=host.call('folder_sizes',{paths=folders,marker='.rustc_info.json',find=PROGRAMS,part_bytes=M.PART,since=started-minutes*60}).folders
  local sum=0
  for _,size in ipairs(loose) do sum=sum+size end
  for _,row in ipairs(rows) do
    row.key,row.name=key(row.path),row.path:match('([^/\\]+)$');row.owner=M.owner(row.name)
  end
  table.sort(rows,function(x,y) if x.bytes~=y.bytes then return x.bytes>y.bytes end return x.key<y.key end)
  return {schema=M.SCHEMA,at=started,minutes=minutes,folders=rows,loose_bytes=sum}
end

-- 每個資料夾和它底下夠大的一層各變了多少；`before` 是上一次的結果。
function M.changes(now,before)
  local old,out={},{}
  for _,row in ipairs(before.folders) do old[row.key]=row end
  for _,row in ipairs(now.folders) do
    local was=old[row.key]
    old[row.key]=nil
    local one={key=row.key,owner=row.owner,bytes=row.bytes-(was and was.bytes or 0),new=was==nil,parts={}}
    local parts={}
    for _,part in ipairs(was and was.parts or {}) do parts[part.path]=part.bytes end
    for _,part in ipairs(row.parts) do
      -- 上次不到門檻的沒有記錄，只能說它現在多大。
      local grew=part.bytes-(parts[part.path] or 0)
      if grew>=1e8 then one.parts[#one.parts+1]={name=part.path:match('([^/\\]+)$'),bytes=grew,unsure=was~=nil and parts[part.path]==nil} end
    end
    table.sort(one.parts,function(x,y) return x.bytes>y.bytes end)
    out[#out+1]=one
  end
  for _,row in pairs(old) do out[#out+1]={key=row.key,owner=row.owner,bytes=-row.bytes,gone=true,parts={}} end
  table.sort(out,function(x,y) if x.bytes~=y.bytes then return x.bytes>y.bytes end return x.key<y.key end)
  return out
end

-- 看起來可以清的。`facts`：now、version、version_at（這一版行為版本進版本庫的時間）、releases、packages、apks，各項的 used 是有沒有局在用。
function M.candidates(report,facts)
  local out,seen={},{}
  local function add(kind,path,row,why)
    local size=row.bytes-(row.shared or 0)
    if size>=M.LEAST and not seen[path] then seen[path]=true;out[#out+1]={kind=kind,path=path,bytes=size,latest=row.latest,why=why} end
  end
  local stale=facts.now-M.OLD_DAYS*86400
  for _,row in ipairs(report.folders) do
    local built={}
    for _,build in ipairs(row.marked) do
      local newest
      for _,file in ipairs(row.found) do
        if file.path:sub(1,#build.path+1)==build.path..'\\' then newest=math.max(newest or 0,file.latest) end
      end
      if build.latest<stale then add('三天沒寫入的建置',key(build.path),build,'上次寫入 '..os.date('%m-%d %H:%M',build.latest));built[#built+1]=build.path
      elseif newest and newest<facts.version_at and build.latest<facts.now-2*3600 then
        add('舊行為版本的建置',key(build.path),build,('遊戲程式是 %s 建的，早於版本 %d'):format(os.date('%m-%d %H:%M',newest),facts.version))
      end
    end
    if row.owner=='測試留下的' and row.latest<facts.now-M.TEST_HOURS*3600 then add('測試留下的',row.key,row,'上次寫入 '..os.date('%m-%d %H:%M',row.latest)) end
    if not KEEP[row.name] and row.latest<stale and #built==0 and row.latest>0 then add('三天沒寫入的其他資料夾',row.key,row,'上次寫入 '..os.date('%m-%d %H:%M',row.latest)) end
  end
  for index,one in ipairs(facts.releases) do
    if index>1 and not one.used then add('舊發佈包',one.key,one,'不是最新的'..(one.at<facts.version_at and ('；早於版本 '..facts.version) or '')) end
  end
  for _,one in ipairs(facts.packages) do if not one.used then add('舊資產套件',one.key,one,one.why) end end
  for _,one in ipairs(facts.apks) do add('舊安裝檔',one.key,one,'同一種有更新的') end
  local order={['舊發佈包']=1,['舊資產套件']=2,['舊安裝檔']=3,['測試留下的']=4,['舊行為版本的建置']=5,['三天沒寫入的建置']=6,['三天沒寫入的其他資料夾']=7}
  table.sort(out,function(x,y)
    if x.kind~=y.kind then return order[x.kind]<order[y.kind] end
    if x.bytes~=y.bytes then return x.bytes>y.bytes end
    return x.path<y.path
  end)
  return out
end

-- 安裝檔 omfre-<種類>[-其他].apk：同一種只有最新的不算舊。
function M.old_apks(files)
  local newest,out={},{}
  for _,file in ipairs(files) do
    file.sort=file.name:match('^(omfre%-%a+)') or file.name
    if not newest[file.sort] or file.latest>newest[file.sort] then newest[file.sort]=file.latest end
  end
  for _,file in ipairs(files) do if file.latest<newest[file.sort] then out[#out+1]=file end end
  return out
end

function M.facts(root,report)
  local slots,packages=require('match_slots'),require('omfre_packages')
  local out={now=report.at,releases={},packages={},apks={}}
  local handshake=p.read(p.join(root,'omoba-core','src','scripting','handshake.rs'))
  out.version=math.tointeger(assert(handshake:match('SCRIPT_BEHAVIOR_VERSION: u32 = (%d+)')))
  local log=process.run('git',{'-C',root,'log','-1','--format=%ct','-GSCRIPT_BEHAVIOR_VERSION: u32','--','omoba-core/src/scripting/handshake.rs'},{check=false})
  out.version_at=tonumber((log.stdout or ''):match('%d+')) or 0
  local sizes={}
  for _,row in ipairs(report.folders) do for _,part in ipairs(row.parts) do sizes[part.path:gsub('\\','/'):lower()]=part end end
  local function used(file) return #slots.using(root,file)>0 end
  local base=p.join(root,'omfre','target','release-pkg')
  if p.is_directory(base) then
    for name in lfs.dir(base) do
      local at=tonumber(name:match('^(%d+)%-%d+$'))
      local size=at and sizes[(p.join(base,name):gsub('\\','/')):lower()]
      if size then out.releases[#out.releases+1]={key=key(p.join(base,name)),at=at,bytes=size.bytes,shared=size.shared,latest=size.latest,used=used(p.join(base,name))} end
    end
    table.sort(out.releases,function(x,y) return x.at>y.at end)
  end
  for _,platform in ipairs{'windows','android'} do
    for index,one in ipairs(packages.versions(root,platform)) do
      if index>packages.KEEP then
        local kept=report.at-one.at<=packages.KEEP_S
        out.packages[#out.packages+1]={key=key(one.dir),bytes=lfs.attributes(one.file,'size'),latest=one.at,used=used(one.dir),
          why='不在最新 '..packages.KEEP..' 份裡'..(kept and '；換版工具要滿 12 小時才會自動清' or '；下次換版時會自動清')}
      end
    end
  end
  local files={}
  if p.is_directory(packages.folder(root)) then
    for name in lfs.dir(packages.folder(root)) do
      if name:match('%.apk$') then
        local file=p.join(packages.folder(root),name)
        local facts=lfs.attributes(file)
        files[#files+1]={name=name,key=key(file),bytes=facts.size,latest=facts.modification}
      end
    end
  end
  out.apks=M.old_apks(files)
  return out
end

function M.save(root,report)
  local file=p.join(root,'target','disk-report','last.json')
  local fresh=file..'.new-'..report.at
  p.write(fresh,json.encode(report),true)
  os.remove(file);assert(os.rename(fresh,file))
end
function M.load(root)
  local ok,report=pcall(json.read,p.join(root,'target','disk-report','last.json'))
  return ok and report.schema==M.SCHEMA and report or nil
end

local function when(at) return at>0 and os.date('%m-%d %H:%M',at) or '（空的）' end

function M.show(report,before,facts,all)
  local total,recent=report.loose_bytes,0
  for _,row in ipairs(report.folders) do total=total+row.bytes;recent=recent+row.recent end
  print(('%s 掃完 %d 個資料夾，合計 %s；最近 %d 分鐘新寫 %s'):format(os.date('%m-%d %H:%M',report.at),#report.folders,M.size(total),report.minutes,M.size(recent)))
  print('\n大小        最近寫入     最近新寫    共用       哪條線 | 資料夾')
  for index,row in ipairs(report.folders) do
    if all or index<=40 then
      print(('%-10s  %s  %-9s  %-9s  %s | %s%s'):format(M.size(row.bytes),when(row.latest),row.recent>=1e6 and M.size(row.recent) or '-',row.shared>=1e6 and M.size(row.shared) or '-',row.owner,row.key,
        row.unreadable>0 and ('（%d 個子資料夾讀不到）'):format(math.tointeger(row.unreadable)) or ''))
    end
  end
  if not all and #report.folders>40 then print(('其餘 %d 個較小的加 --all 看'):format(#report.folders-40)) end
  local busy={}
  for _,row in ipairs(report.folders) do if row.recent>=1e8 then busy[#busy+1]=row end end
  table.sort(busy,function(x,y) return x.recent>y.recent end)
  print(('\n最近 %d 分鐘新寫最多的（改寫的檔也算，所以不等於淨增加）'):format(report.minutes))
  for index,row in ipairs(busy) do
    if index<=8 then
      print(('%-10s  %s | %s'):format(M.size(row.recent),row.owner,row.key))
      table.sort(row.parts,function(x,y) return x.recent>y.recent end)
      for at,part in ipairs(row.parts) do if at<=3 and part.recent>=1e8 then print(('              其中 %s %s'):format(M.size(part.recent),part.path:match('([^/\\]+)$'))) end end
    end
  end
  if before then
    print(('\n比上次（%s）的變化'):format(os.date('%m-%d %H:%M',before.at)))
    local shown=0
    for _,one in ipairs(M.changes(report,before)) do
      if math.abs(one.bytes)>=1e8 then
        shown=shown+1
        print(('%-10s  %s | %s%s'):format(change(one.bytes),one.owner,one.key,one.gone and '（不見了）' or one.new and '（新的）' or ''))
        for index,part in ipairs(one.parts) do if index<=3 then print(('              其中 %s %s%s'):format(change(part.bytes),part.name,part.unsure and '（上次不到 256 MB，沒有記錄）' or '')) end end
      end
    end
    if shown==0 then print('沒有哪個資料夾變了 100 MB 以上') end
  else print('\n這是第一次，沒有上一次可以比；看上面的「最近新寫」') end
  print('\n看起來可以清的（只是列出，沒有刪；清之前要問那條線）')
  local kind,sum=nil,0
  for _,one in ipairs(M.candidates(report,facts)) do
    if one.kind~=kind then kind=one.kind;print('〔'..kind..'〕') end
    sum=sum+one.bytes
    print(('  %-10s  %s  （%s）'):format(M.size(one.bytes),one.path,one.why))
  end
  print('  合計 '..M.size(sum))
end

if arg and arg[0] and arg[0]:match('disk_report%.lua$') then
  local all,minutes,i=false,30,1
  while arg[i] do
    if arg[i]=='--all' then all=true
    elseif arg[i]=='--minutes' then i=i+1;minutes=assert(math.tointeger(tonumber(arg[i])),'--minutes 要給整數')
    else error('用法：disk_report.lua [--all] [--minutes 30]') end
    i=i+1
  end
  local before=M.load(b.root)
  local report=M.scan(b.root,minutes)
  M.show(report,before,M.facts(b.root,report),all)
  M.save(b.root,report)
end
return M
