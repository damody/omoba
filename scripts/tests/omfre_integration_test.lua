local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local M=require('omfre_integration')
local b=require('_bootstrap')
local lfs=require('lfs')
local path,json=b.lib('path'),b.lib('json')

-- 命令列只給數字，中文在裡面組。
local options=M.options({'build','--version','0.1.9','--integration','2','--need-omb','abc','--need-omb','def','--redo','apk','--emulator'})
assert(options.name=='0.1.9-整合2' and options.slug=='0.1.9-i2' and #options.need.omb==2 and options.redo.apk and options.emulator)
assert(M.options({'status','--version','0.1.9'}).slug=='0.1.9')
for _,bad in ipairs{{'build'},{'build','--version','0.1.9','--integration','x'},{'build','--version','0.1.9','--what'},{'build','--version','0.1.9','--need-other','a'}} do assert(not pcall(M.options,bad)) end

-- 沒有先後關係的同時跑；失敗只擋住靠它的，其他照做。
do
  local tick,began,running,most=0,{},0,0
  local function job(name,needs,length,ok) return {name=name,needs=needs,length=length,ok=ok~=false} end
  local jobs={job('a',nil,3),job('b',nil,1,false),job('c',{'a'},2),job('d',{'b'},1),job('e',{'c','d'},1),job('f',{'a'},2)}
  local done={}
  local all=M.schedule(jobs,done,function(item)
    began[item.name]=tick;running=running+1;most=math.max(most,running)
    return function() if tick-began[item.name]>=item.length then running=running-1;return true,item.ok end return false end
  end,function() tick=tick+1 end,function() end)
  assert(not all and done.a and done.c and done.f and done.b==false and done.d==nil and done.e==nil)
  assert(began.a==0 and began.b==0 and began.c==began.f and began.c>=3 and not began.d and not began.e and most==2)
  -- 接著做：做完的不重跑。
  done.b=true;began={}
  assert(M.schedule(jobs,done,function(item) began[item.name]=true;return function() return true,true end end,function() end,function() end))
  assert(not began.a and began.d and began.e)
end
-- after 只等別項跑完：沒過也照做，但不會提早開；那項單獨重跑時不牽連後面的。
do
  local tick,began=0,{}
  local jobs={{name='late',after={'first'}},{name='first'}}
  local done={}
  assert(not M.schedule(jobs,done,function(item)
    began[item.name]=tick
    return function() if tick-began[item.name]>=2 then return true,item.name=='late' end return false end
  end,function() tick=tick+1 end,function() end))
  assert(began.first==0 and began.late>=2 and done.first==false and done.late)
end

local function lines(...) local rows,i={...},0;return function() i=i+1;return rows[i] end end
local hist='OM_PERF_HIST {"metric":"game_frame_interval","samples":600,"max":%d}'
local function clock(second,text) return ('[2026.12.25-23.59.%02d:000][  0]%s'):format(second,text) end
local entered,later=clock(10,'OM_LOADING_SCREEN dismissed player=1'),'[2026.12.26-00.10.20:000][  0]x'
local good,facts=M.judge(lines(entered,hist:format(78300000),'OM_PERF_SPIKE {"frame_ms":78.30}',later),600)
assert(good and facts.frames==600 and facts.over_50ms==1 and facts.played_s==670 and math.abs(facts.longest_ms-78.3)<0.01)
local function refused(least,text,...) local ok,row=M.judge(lines(...),least);assert(not ok and row.why:find(text,1,true),row.why) end
refused(0,'停住 600 毫秒',entered,hist:format(600000000))
refused(600,'只玩了 20 秒',entered,hist:format(1),clock(30,'x'))        -- 打不滿時間
refused(0,'沒有進場',hist:format(1),later)                              -- 只有載入畫面
refused(0,'沒有畫面紀錄',entered,later)
refused(0,'當掉',entered,hist:format(1),"thread 'main' panicked at x")
refused(0,'顯示卡中斷',entered,hist:format(1),'ERROR_DEVICE_LOST')
refused(0,'模組名單不符',entered,hist:format(1),'加入失敗：模組名單不符')
assert(not M.exits({processes={{label='a',exit_code=1,stopped_by_launcher=true},{label='b',exit_code=0,stopped_by_launcher=false}}}))
assert(M.exits({processes={{label='a',exit_code=101,exit_text='101',stopped_by_launcher=false}}}):find('101',1,true))
local desync,vitals=M.sync(lines('state hash mismatch','unit vitals corrected','fine'))
assert(desync==1 and vitals==1)

-- 換給使用者：上一版留著、名單加一筆；沒通過、沒看過、沒有名單都不做。
do
  local root=path.join(b.root,'target','tests','omfre-integration-'..os.time()..'-'..math.random(0,99999))
  local hash=b.lib('hash')
  path.write(root..'/candidate/package/package-report.json','{}');path.write(root..'/candidate/omfre.apk','new',true,true)
  path.write(root..'/packages/omfre.apk','old',true,true);path.mkdir_p(root..'/release-pkg')
  local state={folder=root..'/candidate',package=root..'/candidate/package',passed=true,apk_sha256=hash.sha256(root..'/candidate/omfre.apk'):lower()}
  options.accepted=true
  assert(not pcall(M.promote,options,state,root) and path.is_directory(state.package) and path.read(root..'/packages/omfre.apk')=='old')
  path.write(root..'/release-pkg/passed.json','{"versions":[{"name":"0.1.8","package":"x"}]}')
  options.accepted=nil;assert(not pcall(M.promote,options,state,root));options.accepted=true
  state.passed=false;assert(not pcall(M.promote,options,state,root));state.passed=true
  -- 驗收之後有人改了一個檔、或多放一個，都不能換上
  assert(not pcall(M.promote,options,state,root));state.fingerprint=M.fingerprint(state.package)
  path.write(state.package..'/extra/x.dll','x',true,true)
  local moved,why=pcall(M.promote,options,state,root);assert(not moved and why:find('extra/x.dll',1,true),why)
  os.remove(state.package..'/extra/x.dll');assert(lfs.rmdir(state.package..'/extra'))
  assert(table.concat(M.changed({a='1',b='2'},{a='1',b='3',c='4'}),' ')=='b c')
  M.promote(options,state,root)
  assert(path.read(root..'/packages/omfre.apk')=='new' and path.read(root..'/packages/omfre-0.1.8.apk')=='old')
  assert(path.is_file(root..'/release-pkg/0.1.9-i2/package-report.json'))
  local list=json.read(root..'/release-pkg/passed.json').versions
  assert(#list==2 and list[2].name=='0.1.9-整合2' and list[2].package=='0.1.9-i2')
  assert(not pcall(M.promote,options,state,root))
  -- 退回上一版：APK 和名單都和換上之前一樣，這一版整包回到候選資料夾，還能再換上。
  local result=M.rollback(options,state,root)
  assert(result.now=='0.1.8' and path.read(root..'/packages/omfre.apk')=='old' and path.is_file(root..'/packages/omfre-0.1.8.apk'))
  list=json.read(root..'/release-pkg/passed.json').versions
  assert(#list==1 and list[1].package=='x' and not path.exists(root..'/release-pkg/0.1.9-i2') and path.is_file(root..'/candidate/package/package-report.json'))
  assert(not pcall(M.rollback,options,state,root))
  M.promote(options,state,root)
  assert(path.read(root..'/packages/omfre.apk')=='new' and #json.read(root..'/release-pkg/passed.json').versions==2)
  -- 不是最新的一版不能退。
  path.write(root..'/release-pkg/passed.json','{"versions":[{"name":"0.1.9-整合2","package":"0.1.9-i2"},{"name":"0.1.9-整合3","package":"y"}]}',true)
  assert(not pcall(M.rollback,options,state,root) and path.read(root..'/packages/omfre.apk')=='new')
end
-- 清舊包：只刪最近三包以外的整合包；正式版、名字對不上資料夾的、不在名單裡的都不碰。
do
  local root=(b.root:gsub('\\','/'))..'/target/tests/omfre-integration-clean-'..os.time()..'-'..math.random(0,99999)
  local rows={{name='0.1.8',package='1-1'}}
  for i=1,5 do rows[#rows+1]={name='0.1.9-整合'..i,package='0.1.9-i'..i} end
  table.insert(rows,4,{name='0.1.9',package='0.1.9'});rows[2].package='other'
  for _,row in ipairs(rows) do for _,at in ipairs{'/release-pkg/','/candidates/'} do path.write(root..at..row.package..'/a/b.txt','x') end path.write(root..'/packages/omfre-'..row.package..'.apk','x') end
  path.write(root..'/release-pkg/0.1.9-i0/a.txt','x')
  path.write(root..'/release-pkg/passed.json',json.encode({versions=rows}))
  local free=function() return false end
  assert(#M.clean(false,root,free)==3 and path.exists(root..'/release-pkg/0.1.9-i2'))
  assert(not pcall(M.clean,true,root,function() return true end) and #json.read(root..'/release-pkg/passed.json').versions==7)
  M.clean(true,root,free)
  local left={}
  for _,row in ipairs(json.read(root..'/release-pkg/passed.json').versions) do left[#left+1]=row.package;assert(path.is_file(root..'/release-pkg/'..row.package..'/a/b.txt')) end
  assert(table.concat(left,' ')=='1-1 other 0.1.9 0.1.9-i3 0.1.9-i4 0.1.9-i5',table.concat(left,' '))
  assert(not path.exists(root..'/release-pkg/0.1.9-i2') and not path.exists(root..'/candidates/0.1.9-i2') and not path.exists(root..'/packages/omfre-0.1.9-i2.apk'))
  assert(path.exists(root..'/release-pkg/0.1.9-i0') and #M.clean(true,root,free)==0)
end
do
  local sources=M.sources((b.root:gsub('\\','/')),{'omoba','omb'},function() return 'AB' end)
  assert(#sources.omoba.head==40 and #sources.omb.head==40 and sources.omoba.head~=sources.omb.head)
  for _,row in ipairs(sources.omoba.uncommitted) do assert(row.sha256=='ab' or row.sha256=='deleted') end
end
-- 來源副本和凍結的提交逐檔比：內容不同、少了、多出程式檔都要抓到，只差換行不算。
do
  local folder=(b.root:gsub('\\','/'))..'/target/tests/omfre-integration-source-'..os.time()..'-'..math.random(0,99999)
  local process=b.lib('process')
  local function git(...) return process.run('git',{'-C',folder..'/repo','-c','user.name=t','-c','user.email=t@example.invalid','-c','core.autocrlf=true',...}).stdout end
  path.mkdir_p(folder..'/repo/src');process.run('git',{'init','-q',folder..'/repo'})
  for _,name in ipairs{'a.rs','b.rs','c.rs'} do path.write(folder..'/repo/src/'..name,'one\ntwo\n',true,true);path.write(folder..'/tree/src/'..name,'one\ntwo\n',true,true) end
  git('add','-A');git('commit','-qm','x');git('config','core.autocrlf','true')
  local commit=git('rev-parse','HEAD'):match('%x+')
  local function different() local out=M.differences(folder..'/repo',commit,folder..'/tree',{'src'},folder..'/index');table.sort(out);return table.concat(out,' ') end
  assert(different()=='')
  path.write(folder..'/tree/src/a.rs','one\r\ntwo\r\n',true,true);assert(different()=='')
  path.write(folder..'/tree/src/b.rs','one\nTWO\n',true,true);os.remove(folder..'/tree/src/c.rs');path.write(folder..'/tree/src/new.rs','x',true,true);path.write(folder..'/tree/src/note.txt','x',true,true)
  assert(different()=='src/b.rs src/c.rs src/new.rs',different())
  -- 整個資料夾已經從提交裡搬走：留在副本的舊檔不算；但全部都找不到就是比錯了
  path.write(folder..'/tree/moved/old.rs','x',true,true)
  assert(#M.differences(folder..'/repo',commit,folder..'/tree',{'src','moved'},folder..'/index')==3)
  assert(#M.differences(folder..'/repo',commit,folder..'/tree',{'moved'},folder..'/index')==1)
end
assert(M.options({'build','--version','0.1.9','--at-erps','abc'}).at.erps=='abc' and not pcall(M.options,{'build','--version','0.1.9','--at-other','a'}))
assert(math.type(M.driver_errors(3600000))=='integer')
print('omfre_integration_test ok')
