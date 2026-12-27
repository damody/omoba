-- ALICE 特效的看圖回歸：以人看過、核可的圖為準，套件或程式換版後自動重出圖重比，只列出變動的。
--
--   tools\lua\lua.exe scripts\omfre_accept_alice.lua [--only 名稱片段] [--also 名單檔] [--out 資料夾] [--om-fx EXE] [--om-fx-arg 參數]… [--jobs 4] [--reuse]
--   tools\lua\lua.exe scripts\omfre_accept_alice.lua --approve 判定檔 [--out 資料夾]
--
-- 重比：把核可過的特效（加上 --also 名單裡還沒核可的）全部重出圖，和上次核可的圖比。
--   沒變    圖檔一模一樣
--   微小    有變，但最明顯的一小塊平均差不到 LOOK
--   一樣近  看得出變化，但不大，而且沒有離 Unreal 更遠；多半是亂數位置不同
--   要看    變化很大，或離 Unreal 更遠，附對照圖：由上到下是 Unreal、上次核可、這次；左黑底右灰底
--   另外列出：Unreal 照片換過的、還沒核可的、出不了圖的
--   判定不是「相符」的也照樣只在變動時列出。報告是 <out>/report.tsv，對照圖在 <out>/look/。
-- 核可：看完圖後，把判定寫成檔案（每行「名稱<Tab>判定[<Tab>備註]」，名稱可只寫最後一段），這次的圖就成為新的標準。
--   微小與一樣近的不會自動核可，所以慢慢累積的偏移最後還是會被列出來。
--
-- 判定紀錄在 omfre/target/alice-accept/verdicts.tsv，核可的圖在旁邊的 approved/；都只放本機，清 target 前要先備份。
-- 沒有核可圖（換電腦或清過 target）時，雜湊相同仍算沒變，不同的一律列為要看。
-- --jobs 是同時幾個出圖或比對的程序，最多 8，每個最多 8 條執行緒（別把整台電腦用滿）。
-- --reuse 不重出圖，用 <out> 裡現有的重比。結束碼：0 沒有要看的；1 有要看的、照片換過的或出不了圖的。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json=b.lib('path'),b.lib('process'),b.lib('json')
local M={}

M.VERDICTS={['相符']=true,['小差異']=true,['刻意不同']=true,['已知差異']=true,['無法判定']=true,['不對']=true}
M.SIZE=512
M.BLOCK=16
-- 一小塊（16×16 點）三色平均差多少才值得人看，0 到 255。
M.LOOK=4
-- 變了但沒有離 Unreal 更遠時，差到這麼多才要人看；比它小的列「一樣近」。
M.ANYWAY=24
-- 整張平均差多了一成（而且超過 0.03）就算離 Unreal 更遠。
function M.farther(before,after) return after>before+math.max(0.03,before*0.1) end
local BACKS={'black','gray'}
local FIELDS={'effect','verdict','note','approved','package','photo','black','gray'}

local function at(...) return path.join(b.root,...) end
M.DEFAULTS={state=at('omfre','target','alice-accept'),approved=at('omfre','target','alice-accept','approved'),out=at('omfre','target','alice-accept','run'),
  corpus=at('omoba_art','frozen','alice-source-5128ed6f'),photos=at('omfre','target','baseline','alice','effects-source'),
  packages={at('omfre','target','packages','omfre-windows.omp'),at('omfre','target','packages','alice-windows.omp')},
  reports={at('omfre','target','packages','alice-windows.report.json'),at('omfre','target','packages','omfre-windows.report.json')},
  exe=path.join(os.getenv('OMFRE_TARGET_DIR') or at('omfre','target'),'release','om-fx.exe')}

function M.short(effect) return effect:match('[^/]+$') end

function M.read_verdicts(file)
  local list={}
  if not path.is_file(file) then return list end
  for line in path.read(file):gmatch('[^\r\n]+') do
    local row,n={},0
    for value in (line..'\t'):gmatch('([^\t]*)\t') do n=n+1;if FIELDS[n] then row[FIELDS[n]]=value end end
    if row.effect~='effect' then list[#list+1]=row end
  end
  return list
end

function M.write_verdicts(file,list)
  table.sort(list,function(x,y) return x.effect<y.effect end)
  local lines={table.concat(FIELDS,'\t')}
  for _,row in ipairs(list) do
    local out={}
    for i,name in ipairs(FIELDS) do out[i]=(row[name] or ''):gsub('[\t\r\n]',' ') end
    lines[#lines+1]=table.concat(out,'\t')
  end
  path.mkdir_p(path.parent(file))
  path.write(file,table.concat(lines,'\n')..'\n',true)
end

-- 名單檔每行一個；有 Tab 時取看起來像路徑的那一欄，所以抽查用的名單可以直接拿來用。
function M.read_names(text)
  local names={}
  for line in text:gmatch('[^\r\n]+') do
    local found
    for value in line:gmatch('[^\t]+') do if not found and (value:find('/',1,true) or not line:find('\t',1,true)) then found=value end end
    if found and not found:match('^%s*#') then names[#names+1]=found:match('^%s*(.-)%s*$') end
  end
  return names
end

-- 判定檔套到清單上。known 是這次出過圖的特效；回傳要核可的 {effect,verdict,note}。
function M.match_verdicts(text,known)
  local by_short,whole,rows={},{},{}
  for _,effect in ipairs(known) do
    whole[effect]=effect
    local short=M.short(effect)
    if by_short[short]==nil then by_short[short]=effect elseif by_short[short]~=effect then by_short[short]=false end
  end
  for line in text:gmatch('[^\r\n]+') do
    if not line:match('^%s*#') and line:match('%S') then
      local name,verdict,note=line:match('^([^\t]+)\t([^\t]+)\t?(.*)$')
      assert(name,'判定檔每行要是「名稱<Tab>判定」：'..line)
      assert(M.VERDICTS[verdict],'不認得的判定：'..verdict)
      local effect=whole[name] or by_short[name]
      assert(effect~=false,'有兩個特效都叫 '..name..'，請寫完整路徑')
      rows[#rows+1]={effect=assert(effect,'這次沒有出過圖：'..name),verdict=verdict,note=note}
    end
  end
  return rows
end

-- old 是核可紀錄（可為 nil），now 是這次的 {photo,black,gray} 雜湊，peak 是每種底色最明顯那塊的差（算不出來是 nil），
-- far 是每種底色和 Unreal 的平均差 {上次,這次}。
function M.judge(old,now,peak,far)
  if not now.black or not now.gray then return '出不了圖' end
  if not old then return '未核可' end
  if old.photo~='' and now.photo and old.photo~=now.photo then return '照片換過' end
  local worst,farther=0,false
  for _,back in ipairs(BACKS) do
    if old[back]~=now[back] then
      if not peak[back] then return '要看' end
      worst=math.max(worst,peak[back])
      local pair=far and far[back]
      farther=farther or not pair or M.farther(pair[1],pair[2])
    end
  end
  if old.black==now.black and old.gray==now.gray then return '沒變' end
  if worst<M.LOOK then return '微小' end
  return (farther or worst>=M.ANYWAY) and '要看' or '一樣近'
end

-- ffmpeg signalstats 印出來的平均與最大值。
function M.stats(text)
  local mean,peak=text:match('signalstats%.YAVG=([%d%.]+)'),text:match('signalstats%.YMAX=([%d%.]+)')
  return tonumber(mean),tonumber(peak)
end

local function ours() return ('crop=iw:%d:0:ih-%d'):format(M.SIZE,M.SIZE) end
local function unreal() return ('crop=iw:%d:0:0'):format(M.SIZE) end
-- 一次算三個差：上次和這次、Unreal 和上次、Unreal 和這次。Unreal 那半都取自這次的圖，照片換過時才會一致。
-- 三色平均後縮成每塊一點，結果各寫進 <name>-<編號>.txt。
function M.difference_filter(name)
  local graph={('[0]format=gbrp,%s,split[a0][a1];[1]format=gbrp,split[n0][n1];[n0]%s,split[b0][b1];[n1]%s,split[u0][u1]'):format(ours(),ours(),unreal())}
  for i,pair in ipairs{'[a0][b0]','[u0][a1]','[u1][b1]'} do
    graph[#graph+1]=('%sblend=all_mode=difference,colorchannelmixer=.334:.333:.333:0:.334:.333:.333:0:.334:.333:.333,'
      ..'scale=iw/%d:ih/%d:flags=area,format=gray,signalstats,metadata=print:file=%s-%d.txt[o%d]'):format(pair,M.BLOCK,M.BLOCK,name,i,i)
  end
  return table.concat(graph,';')
end

local function ffmpeg_path() return require('record_hero_spotlight').default_ffmpeg() end
-- list 的每一項是 {before,now}；同時最多 jobs 個 ffmpeg。每對填入 peak 與 far；算不出來就留空，由 judge 當成要看。
local function measure(tool,list,folder,jobs)
  path.mkdir_p(folder)
  local running={}
  local function finish(record) while not process.wait_owned(record,60000) do end end
  for i,item in ipairs(list) do
    if #running>=jobs then finish(table.remove(running,1)) end
    local log=path.join(folder,i..'.log')
    local _,record=process.spawn_owned(tool,{'-v','error','-y','-threads','2','-i',item.before,'-i',item.now,'-filter_complex',M.difference_filter(tostring(i)),
      '-map','[o1]','-f','null','-','-map','[o2]','-f','null','-','-map','[o3]','-f','null','-'},{cwd=folder,stdout=log,stderr=log..'.err'})
    running[#running+1]=record
  end
  for _,record in ipairs(running) do finish(record) end
  for i,item in ipairs(list) do
    local mean,peak={},nil
    for k=1,3 do
      local file=path.join(folder,i..'-'..k..'.txt')
      if path.is_file(file) then local average,most=M.stats(path.read(file));mean[k]=average;if k==1 then peak=most end end
    end
    if peak and mean[2] and mean[3] then item.peak,item.far=peak,{mean[2],mean[3]} end
  end
end

local function copy(from,to) path.mkdir_p(path.parent(to));path.write(to,path.read(from,true),true,true) end
local function sha(file) return path.is_file(file) and b.lib('hash').sha256(file) or nil end
local function picture(root,effect,back) return path.join(root,effect..'_'..back..'.png') end
local function photo_of(options,effect) return path.join(options.photos,'images',(effect:gsub('^Decompiled/',''))) end

-- 照片、取景與使用者參數要成套帶著，少一樣就會比出假的差異。
local function gather(options,effect,folder)
  local from=photo_of(options,effect)
  if not path.is_file(from..'_black.png') then return nil end
  for _,tail in ipairs{'_black.png','_gray.png','.json'} do copy(from..tail,path.join(folder,'images',effect..tail)) end
  local stats=path.join(options.photos,'stats',(effect:gsub('^Decompiled/',''))..'.json')
  assert(path.is_file(stats),'照片沒有對應的統計檔（使用者參數在裡面）：'..stats)
  copy(stats,path.join(folder,'stats',effect..'.json'))
  return true
end

local function render(options,effects)
  local jobs={}
  for shard=0,options.jobs-1 do
    local folder=path.join(options.out,'shard-'..shard)
    path.mkdir_p(folder)
    local args={'batch'}
    for _,effect in ipairs(effects) do args[#args+1]=effect end
    for _,value in ipairs{'--engine',path.join(b.root,'omfre'),'--corpus',options.corpus,'--modules',path.join(options.corpus,'modules'),'--package',table.concat(options.packages,';'),
      '--body-model','model/tripo_v1/date_masamune',
      '--baseline',path.join(options.out,'base','images'),'--shard',shard..'/'..options.jobs,'--size',tostring(M.SIZE),'--out',folder} do args[#args+1]=value end
    for _,value in ipairs(options.extra) do args[#args+1]=value end
    local log=path.join(options.out,'shard-'..shard..'.log')
    local _,record=process.spawn_owned(options.exe,args,{cwd=b.root,stdout=log,stderr=log..'.err',env={RAYON_NUM_THREADS='8'}})
    jobs[#jobs+1]=record
  end
  for _,record in ipairs(jobs) do while not process.wait_owned(record,60000) do end end
end

local function sheet(tool,file,rows)
  local args,filter,n={'-v','error','-y'},{},0
  for _,row in ipairs(rows) do
    for _,back in ipairs(BACKS) do
      args[#args+1]='-i';args[#args+1]=row[back]
      filter[#filter+1]=('[%d]%s,scale=960:-1[c%d]'):format(n,row.crop,n);n=n+1
    end
  end
  for i=1,#rows do filter[#filter+1]=('[c%d][c%d]hstack,pad=iw:ih+3:0:0:color=yellow[r%d]'):format(i*2-2,i*2-1,i) end
  local all='';for i=1,#rows do all=all..'[r'..i..']' end
  filter[#filter+1]=all..'vstack=inputs='..#rows
  args[#args+1]='-filter_complex';args[#args+1]=table.concat(filter,';');args[#args+1]=file
  path.mkdir_p(path.parent(file))
  process.run(tool,args,{label='對照圖'})
end

function M.check(options)
  local approved,effects,seen={},{},{}
  local function add(effect)
    if not seen[effect] and (not options.only or effect:find(options.only,1,true)) then seen[effect]=true;effects[#effects+1]=effect end
  end
  for _,row in ipairs(M.read_verdicts(path.join(options.state,'verdicts.tsv'))) do approved[row.effect]=row;add(row.effect) end
  if options.also then for _,effect in ipairs(M.read_names(path.read(options.also))) do add(effect) end end
  assert(#effects>0,'沒有要比的特效；第一次用請給 --also 名單檔')
  -- 兩個套件都要記：只換其中一個時，裁切會悄悄退回整個方片，不會報錯。
  local ids={}
  for i,file in ipairs(options.reports) do ids[i]=json.read(file).content_id:sub(1,12) end
  local content=table.concat(ids,'+')
  local found={}
  if options.reuse then
    local last=json.read(path.join(options.out,'run.json'));content,options.jobs=last.package,last.jobs
    for _,effect in ipairs(effects) do if path.is_file(path.join(options.out,'base','images',effect..'_black.png')) then found[effect]=true end end
  else
    assert(path.is_file(options.exe),'找不到 om-fx：'..options.exe..'（用 --om-fx 指定）')
    -- 上一輪留下的圖會被當成這一輪的，所以資料夾要是新的。
    assert(not path.exists(options.out),options.out..' 已經存在；換一個 --out，或用 --reuse 重比')
    local ready={}
    for _,effect in ipairs(effects) do if gather(options,effect,path.join(options.out,'base')) then found[effect]=true;ready[#ready+1]=effect end end
    print(('%d 個特效，%d 個有 Unreal 照片；套件 %s'):format(#effects,#ready,content))
    assert(#ready>0,'沒有任何 Unreal 照片')
    json.write(path.join(options.out,'run.json'),{package=content,jobs=options.jobs,exe=options.exe,extra=table.concat(options.extra,' ')},true)
    render(options,ready)
  end
  local tool=options.ffmpeg or ffmpeg_path()
  local lines,count,look={'結果\t特效\t判定\t最明顯的差\t和 Unreal 的差（上次→這次）\t對照圖'},{},{}
  local all,changed={},{}
  for _,effect in ipairs(effects) do
    local old,item=approved[effect],{now={},files={},peak={},against={}}
    all[effect]=item
    for _,back in ipairs(BACKS) do
      for shard=0,options.jobs-1 do
        local file=picture(path.join(options.out,'shard-'..shard),effect,back)
        if path.is_file(file) then item.files[back]=file end
      end
      local file,before=item.files[back],picture(options.approved,effect,back)
      local kept=old and path.is_file(before)
      if file and kept and path.read(file,true)==path.read(before,true) then item.now[back]=old[back]
      elseif file then
        item.now[back]=sha(file)
        if kept and item.now[back]~=old[back] then changed[#changed+1]={before=before,now=file,item=item,back=back} end
      end
    end
    item.now.photo=sha(path.join(options.out,'base','images',effect..'_black.png'))
  end
  measure(tool,changed,path.join(options.out,'measure'),options.jobs)
  for _,pair in ipairs(changed) do pair.item.peak[pair.back],pair.item.against[pair.back]=pair.peak,pair.far end
  for _,effect in ipairs(effects) do
    local old,item,far=approved[effect],all[effect],{}
    local now,files,peak,against=item.now,item.files,item.peak,item.against
    for _,back in ipairs(BACKS) do
      if against[back] then far[#far+1]=('%s %.2f→%.2f'):format(back=='black' and '黑' or '灰',against[back][1],against[back][2]) end
    end
    local result=found[effect] and M.judge(old,now,peak,against) or '沒有照片'
    local file=''
    if result=='要看' or result=='照片換過' or result=='未核可' then
      local rows={{black=files.black,gray=files.gray,crop=unreal()}}
      if old and path.is_file(picture(options.approved,effect,'black')) and path.is_file(picture(options.approved,effect,'gray')) then
        rows[#rows+1]={black=picture(options.approved,effect,'black'),gray=picture(options.approved,effect,'gray'),crop=ours()}
      end
      rows[#rows+1]={black=files.black,gray=files.gray,crop=ours()}
      file=path.join(options.out,'look',M.short(effect)..'.png');sheet(tool,file,rows)
    end
    count[result]=(count[result] or 0)+1
    local worst=math.max(peak.black or 0,peak.gray or 0)
    lines[#lines+1]=table.concat({result,effect,old and old.verdict or '',worst>0 and ('%.1f'):format(worst) or '',table.concat(far,'、'),file},'\t')
    if result~='沒變' and result~='微小' and result~='一樣近' then look[#look+1]=('  %s  %s%s%s'):format(result,M.short(effect),old and '（'..old.verdict..'）' or '',#far>0 and '  '..table.concat(far,'、') or '') end
  end
  path.write(path.join(options.out,'report.tsv'),table.concat(lines,'\n')..'\n',true)
  local parts={}
  for _,name in ipairs{'沒變','微小','一樣近','要看','照片換過','未核可','出不了圖','沒有照片'} do if count[name] then parts[#parts+1]=name..' '..count[name] end end
  print(table.concat(parts,'、'))
  for _,line in ipairs(look) do print(line) end
  print('報告：'..path.join(options.out,'report.tsv'))
  return ((count['要看'] or 0)+(count['照片換過'] or 0)+(count['出不了圖'] or 0))==0 and 0 or 1
end

function M.approve(options)
  local run=json.read(path.join(options.out,'run.json'))
  local file=path.join(options.state,'verdicts.tsv')
  local list,index,known,where=M.read_verdicts(file),{},{},{}
  for i,row in ipairs(list) do index[row.effect]=i end
  for line in path.read(path.join(options.out,'report.tsv')):gmatch('[^\r\n]+') do
    local effect=line:match('^[^\t]*\t([^\t]*)')
    for shard=0,run.jobs-1 do
      local root=path.join(options.out,'shard-'..shard)
      if path.is_file(picture(root,effect,'black')) then known[#known+1]=effect;where[effect]=root end
    end
  end
  local rows=M.match_verdicts(path.read(options.approve),known)
  for _,row in ipairs(rows) do
    row.package,row.approved=run.package,os.date('%Y-%m-%d')
    row.photo=sha(path.join(options.out,'base','images',row.effect..'_black.png'))
    for _,back in ipairs(BACKS) do
      local from=picture(where[row.effect],row.effect,back)
      row[back]=sha(from);copy(from,picture(options.approved,row.effect,back))
    end
    if index[row.effect] then list[index[row.effect]]=row else list[#list+1]=row end
  end
  M.write_verdicts(file,list)
  print(('核可 %d 個，共 %d 個；%s'):format(#rows,#list,file))
  return 0
end

function M.parse(argv)
  local options={jobs=4,extra={}}
  for name,value in pairs(M.DEFAULTS) do options[name]=value end
  local i=1
  local function value() i=i+1;return (assert(argv[i],argv[i-1]..' 缺少值')) end
  while i<=#argv do
    local name=argv[i]
    if name=='--only' then options.only=value()
    elseif name=='--also' then options.also=path.absolute(value())
    elseif name=='--approve' then options.approve=path.absolute(value())
    elseif name=='--out' then options.out=path.absolute(value())
    elseif name=='--om-fx' then options.exe=path.absolute(value())
    elseif name=='--om-fx-arg' then options.extra[#options.extra+1]=value()
    elseif name=='--jobs' then options.jobs=assert(math.tointeger(tonumber(value())),'--jobs 要給整數');assert(options.jobs>0 and options.jobs<=8,'--jobs 要在 1 到 8 之間')
    elseif name=='--reuse' then options.reuse=true
    else error('不認得的參數：'..name,0) end
    i=i+1
  end
  return options
end

if arg and arg[0] and arg[0]:match('omfre_accept_alice%.lua$') then
  local options=M.parse(arg)
  os.exit(options.approve and M.approve(options) or M.check(options),true)
end
return M
