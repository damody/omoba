-- 編輯服務 omed 的入口（client/crates/om-editor；工具說明在 omfre/docs/editor-tools.md）。
--
--   tools\lua\lua.exe scripts\omfre_editor.lua start [--build] [--allow-write] [omed 的其他參數]
--                                              在背景啟動，印出網址與登記檔；已經有一個在跑就不重開
--   tools\lua\lua.exe scripts\omfre_editor.lua try [--real] [--reset] [--effect 特效]
--                                              給人用的：開備好的那一版，不用建置（說明見 omfre/docs/editor-try.md）。
--                                              平常是練習，存檔只寫 omfre/target/editor-practice；--real 才存正式的檔；--reset 練習從頭來
--   tools\lua\lua.exe scripts\omfre_editor.lua ready [--build]    把建置結果備成 try 用的那一版
--   tools\lua\lua.exe scripts\omfre_editor.lua ui [--build] [--effect 特效]
--                                              開畫面（omfre/editor-ui）；沒有服務在跑就先啟動一個能存檔的
--   tools\lua\lua.exe scripts\omfre_editor.lua list                 執行中的服務
--   tools\lua\lua.exe scripts\omfre_editor.lua call TOOL [JSON]     呼叫一個工具，印出結果；工具回報錯誤時結束碼 1
--   tools\lua\lua.exe scripts\omfre_editor.lua tools                工具清單
--   tools\lua\lua.exe scripts\omfre_editor.lua stdio [--build]      用標準輸入輸出講 MCP；連到執行中的服務，沒有就啟動
--   tools\lua\lua.exe scripts\omfre_editor.lua stop                 停掉服務
--   tools\lua\lua.exe scripts\omfre_editor.lua record 英雄 [omfre_run_spotlight.lua 的參數]
--                                              開一局英雄展示並錄下來（約三分鐘），給 game_shot 重播；存成 omfre/target/recordings/<英雄>.omenv，其餘輸出刪掉
--
-- 預設唯讀；--allow-write 才能用會寫檔的工具。執行檔取自 CARGO_TARGET_DIR（預設 omfre/target）的 release，
-- 複製到 omfre/target/run-bin/editor 再執行，所以服務開著也能重建。共用：--work DIR 換工作資料夾（登記檔、備份）。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,process,json,time,hash=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('time'),b.lib('hash')
local M={}

local omfre=p.join(b.root,'omfre')
M.WORK=p.join(omfre,'target','editor')

-- 要執行的那份副本。
function M.executable(build)
  local target=os.getenv('CARGO_TARGET_DIR') or p.join(omfre,'target')
  if build then
    for _,what in ipairs{{'-p','om-editor'},{'-p','om-world','--example','shot'},{'-p','om-game'}} do
      local args={'build','--release','--offline','--target-dir',target}
      for _,a in ipairs(what) do args[#args+1]=a end
      -- 整台機器很多線同時建置，各自設上限。
      if not os.getenv('CARGO_BUILD_JOBS') then args[#args+1]='-j';args[#args+1]='12' end
      local r=process.run('cargo',args,{cwd=p.join(b.root,'client'),check=false})
      assert(r.exit_code==0,'建置 '..what[2]..' 失敗：\n'..tostring(r.stderr))
    end
  end
  local exe=p.join(target,'release','omed.exe')
  assert(p.is_file(exe),'找不到 '..exe..'（加 --build）')
  -- 畫單位的程式與遊戲用戶端放在旁邊；沒建過就只有用到它們的工具不能用。
  local shot=p.join(target,'release','examples','shot.exe')
  local key=hash.sha256(exe):sub(1,16)
  local client=p.join(target,'release','om-client.exe')
  for _,file in ipairs{shot,client} do if p.is_file(file) then key=key..'-'..hash.sha256(file):sub(1,8) end end
  local dir=p.join(omfre,'target','run-bin','editor',key)
  for name,from in pairs{['omed.exe']=exe,['shot.exe']=p.is_file(shot) and shot or nil,['om-client.exe']=p.is_file(client) and client or nil} do
    local copy=p.join(dir,name)
    if not p.is_file(copy) then p.write(copy,p.read(from,true),false,true) end
  end
  return p.join(dir,'omed.exe')
end

local function same_path(a,c) return p.absolute(a):lower()==p.absolute(c):lower() end

-- 執行中的服務。程序已經不在的登記檔順手清掉。
function M.list(work)
  local dir,out=p.join(work or M.WORK,'instances'),{}
  if not p.is_directory(dir) then return out end
  for name in require('lfs').dir(dir) do
    if name:match('^%d+%.json$') then
      local file=p.join(dir,name)
      local ok,entry=pcall(json.read,file)
      if ok and entry.schema=='omoba.omed-instance.v1' then
        local alive=process.inspect(math.tointeger(entry.pid))
        if alive and same_path(alive.path,entry.exe) then entry.file=file;out[#out+1]=entry else os.remove(file) end
      end
    end
  end
  return out
end

-- 只能有一個：零個或多個都要人決定。
function M.find(work)
  local list=M.list(work)
  assert(#list>0,'沒有執行中的服務；先跑 omfre_editor.lua start')
  assert(#list==1,'有 '..#list..' 個服務在跑；先 stop')
  return list[1]
end

function M.start(exe,args,work)
  work=work or M.WORK
  local logs=p.join(work,'logs')
  p.mkdir_p(logs)
  local stem=p.join(logs,('%d-%06d'):format(os.time(),math.random(0,999999)))
  local full={'--work',work}
  for _,a in ipairs(args or {}) do full[#full+1]=a end
  local pid=process.spawn(exe,full,{cwd=b.root,stdout=stem..'.out',stderr=stem..'.err'})
  local file=p.join(work,'instances',pid..'.json')
  local ready=time.poll(20000,50,function()
    if not process.inspect(pid) then return 'gone' end
    local ok,entry=pcall(json.read,file)
    return ok and entry or nil
  end)
  assert(ready and ready~='gone','omed 沒有啟動：'..(p.is_file(stem..'.err') and p.read(stem..'.err',true) or ''))
  ready.file=file
  return ready
end

function M.stop(entry)
  process.stop(math.tointeger(entry.pid),entry.exe)
  os.remove(entry.file)
end

-- 送一則訊息，回傳解開的回覆。
local ordinal=0
-- SECONDS 是最久等多久，預設 120；會編譯的工具要給長一點。
function M.request(entry,method,params,work,seconds)
  ordinal=ordinal+1
  local dir=p.join(work or M.WORK,'tmp')
  p.mkdir_p(dir)
  local stem=p.join(dir,('call-%d-%d-%06d'):format(entry.pid,ordinal,math.random(0,999999)))
  -- 權杖放檔案，不出現在命令列。
  p.write(stem..'.json',json.encode({jsonrpc='2.0',id=ordinal,method=method,params=json.object(params or {})}),true,true)
  p.write(stem..'.head','Authorization: Bearer '..entry.token..'\nContent-Type: application/json\nAccept: application/json, text/event-stream\n',true,true)
  local r=process.run('curl.exe',{'--silent','--show-error','--fail-with-body','--noproxy','*','--max-time',tostring(seconds or 120),'--header','@'..stem..'.head',
    '--data-binary','@'..stem..'.json',entry.url},{cwd=b.root,check=false})
  os.remove(stem..'.json');os.remove(stem..'.head')
  assert(r.exit_code==0,'連不上 '..entry.url..'：'..tostring(r.stderr)..tostring(r.stdout))
  local reply=json.decode(r.stdout)
  assert(reply.id==ordinal,'回覆的編號不對')
  return reply
end

-- 呼叫一個工具。回傳內容與是否為錯誤。
function M.call(entry,tool,arguments,work,seconds)
  local reply=M.request(entry,'tools/call',{name=tool,arguments=json.object(arguments or {})},work,seconds)
  assert(reply.result,reply.error and reply.error.message)
  return reply.result.structuredContent,reply.result.isError,reply.result
end

-- 刪掉整個資料夾；連結不跟進去，留在原地。
local function remove_tree(dir)
  local lfs=require('lfs')
  for name in lfs.dir(dir) do
    if name~='.' and name~='..' then
      local entry=p.join(dir,name)
      if lfs.symlinkattributes(entry,'mode')=='directory' then remove_tree(entry) else os.remove(entry) end
    end
  end
  lfs.rmdir(dir)
end

local function copy_tree(from,to)
  local lfs=require('lfs')
  p.mkdir_p(to)
  for name in lfs.dir(from) do
    if name~='.' and name~='..' then
      local a,c=p.join(from,name),p.join(to,name)
      if p.is_directory(a) then copy_tree(a,c) else p.write(c,p.read(a,true),false,true) end
    end
  end
end

M.READY=p.join(omfre,'target','editor-ready')
M.PRACTICE=p.join(omfre,'target','editor-practice')

local function build_ui(target)
  local r=process.run('cargo',{'build','--release','--offline','--target-dir',target},{cwd=p.join(omfre,'editor-ui'),check=false})
  assert(r.exit_code==0,'建置畫面失敗：\n'..tostring(r.stderr))
end

-- 四個執行檔放進新的資料夾，再把 current.txt 指過去；正在用的舊版不會被動到。
function M.ready(build)
  local target=os.getenv('CARGO_TARGET_DIR') or p.join(omfre,'target')
  if build then build_ui(p.join(target,'editor-ui')) end
  local from=p.parent(M.executable(build))
  local files={['omed.exe']=p.join(from,'omed.exe'),['shot.exe']=p.join(from,'shot.exe'),['om-client.exe']=p.join(from,'om-client.exe'),
    ['omed-ui.exe']=p.join(target,'editor-ui','release','omed-ui.exe')}
  local key=''
  for _,name in ipairs{'omed.exe','shot.exe','om-client.exe','omed-ui.exe'} do
    assert(p.is_file(files[name]),'沒有 '..files[name]..'（加 --build）')
    key=key..hash.sha256(files[name]):sub(1,6)
  end
  local dir=p.join(M.READY,key)
  for name,file in pairs(files) do if not p.is_file(p.join(dir,name)) then p.write(p.join(dir,name),p.read(file,true),true,true) end end
  p.write(p.join(M.READY,'current.txt'),key..'\n',true)
  return dir
end

-- 開備好的那一版。練習用的特效與打光是副本，第一次開才複製，之後接著用。
function M.try(real,reset,rest)
  local current=p.join(M.READY,'current.txt')
  assert(p.is_file(current),'還沒有備好的版本；先跑 scripts\\omfre_editor.lua ready --build')
  local dir=p.join(M.READY,p.read(current):match('%x+'))
  local work,options,args=M.WORK,{'--allow-write'},{}
  if not real then
    work=p.join(M.PRACTICE,'work')
    if reset then
      for _,entry in ipairs(M.list(work)) do M.stop(entry) end
      if p.is_directory(M.PRACTICE) then remove_tree(M.PRACTICE) end
    end
    local effects,look=p.join(M.PRACTICE,'DFX'),p.join(M.PRACTICE,'look','main.json')
    if not p.is_file(p.join(M.PRACTICE,'copied.txt')) then
      copy_tree(p.join(b.root,'omfue','DFX'),effects)
      if p.is_directory(p.join(b.root,'scripts','fx_gen','tuning')) then copy_tree(p.join(b.root,'scripts','fx_gen','tuning'),p.join(M.PRACTICE,'tuning')) end
      local source=p.join(b.root,'client','look','main.json')
      if p.is_file(source) then p.write(look,p.read(source,true),false,true) end
      p.write(p.join(M.PRACTICE,'copied.txt'),os.date('%Y-%m-%d %H:%M')..'\n')
    end
    for name,place in pairs{['--dfx']=effects,['--tuning']=p.join(M.PRACTICE,'tuning'),['--look']=look} do options[#options+1]=name;options[#options+1]=place end
    args[1]='--practice'
  else assert(not reset,'--reset 只能重來練習的，不會動正式的檔') end
  -- 備好的版本換過之後，舊的服務不接著用。
  for _,entry in ipairs(M.list(work)) do if not same_path(entry.exe,p.join(dir,'omed.exe')) or not entry.allow_write then M.stop(entry) end end
  local entry=M.list(work)[1] or M.start(p.join(dir,'omed.exe'),options,work)
  for _,a in ipairs(rest) do args[#args+1]=a end
  return M.open(p.join(dir,'omed-ui.exe'),entry,work,args)
end

-- 開畫面。它是獨立的 workspace，建置目錄另外放，不和引擎互相清掉快取。
function M.ui(build,work,rest)
  local target=p.join(os.getenv('CARGO_TARGET_DIR') or p.join(omfre,'target'),'editor-ui')
  if build then build_ui(target) end
  local exe=p.join(target,'release','omed-ui.exe')
  assert(p.is_file(exe),'找不到 '..exe..'（加 --build，第一次約五分鐘）')
  local copy=p.join(omfre,'target','run-bin','editor-ui',hash.sha256(exe):sub(1,16),'omed-ui.exe')
  if not p.is_file(copy) then p.write(copy,p.read(exe,true),false,true) end
  local entry=M.list(work)[1] or M.start(M.executable(build),{'--allow-write'},work)
  return M.open(copy,entry,work or M.WORK,rest)
end

function M.open(exe,entry,work,rest)
  local logs=p.mkdir_p(p.join(work,'logs'))
  local args={'--work',work}
  for _,a in ipairs(rest or {}) do args[#args+1]=a end
  local pid=process.spawn(exe,args,{cwd=b.root,stdout=p.join(logs,'ui.out'),stderr=p.join(logs,'ui.err')})
  return {ui_pid=pid,url=entry.url,allow_write=entry.allow_write}
end

-- 錄到一半失敗就不蓋掉原本那份。
function M.record(hero,args)
  assert(hero and hero:match('^[%w_]+$'),'record 要給英雄 id')
  local dir=p.mkdir_p(p.join(omfre,'target','recordings'))
  local file,part=p.join(dir,hero..'.omenv'),p.join(dir,('%s-%d.part'):format(hero,os.time()))
  local runs=p.join(dir,('run-%s-%d'):format(hero,os.time()))
  local list={p.join(b.root,'scripts','omfre_run_spotlight.lua'),'--hero',hero,'--output',runs}
  for _,a in ipairs(args) do list[#list+1]=a end
  local r=process.run(p.join(b.root,'tools','lua','lua.exe'),list,{cwd=b.root,env={OMOBA_RECORD_ENVELOPES=part},check=false})
  if r.exit_code~=0 or not p.is_file(part) then
    os.remove(part)
    error('沒有錄成：'..(r.exit_code~=0 and tostring(r.stderr) or '對局有跑完，但沒有產生錄檔'),0)
  end
  os.remove(file)
  assert(os.rename(part,file))
  -- 那一局的逐格圖約 1 GB，重播用不到；失敗時才留著查原因。
  if p.is_directory(runs) then remove_tree(runs) end
  return file
end

if arg and arg[0] and arg[0]:match('omfre_editor%.lua$') then
  local ok,code=xpcall(function()
    local mode,rest,build,work=arg[1],{},false,nil
    local i=2
    while i<=#arg do
      if arg[i]=='--build' then build=true
      elseif arg[i]=='--work' then i=i+1;work=p.absolute((assert(arg[i],'--work 要給資料夾')))
      else rest[#rest+1]=arg[i] end
      i=i+1
    end
    if mode=='start' then
      local running=M.list(work)[1]
      if running then
        for _,a in ipairs(rest) do assert(a~='--allow-write' or running.allow_write,'已經有一個唯讀的服務在跑；先 stop 再用 --allow-write 啟動') end
      end
      local entry=running or M.start(M.executable(build),rest,work)
      print(json.encode({url=entry.url,pid=entry.pid,instance=entry.file,allow_write=entry.allow_write,already_running=running~=nil}))
    elseif mode=='stdio' then
      -- 子程序直接用這個程序的輸入輸出；外層那對引號是 cmd 要的。
      local command='"'..M.executable(build)..'" --stdio --work "'..(work or M.WORK)..'"'
      for _,a in ipairs(rest) do command=command..' "'..a..'"' end
      local fine,_,exit=os.execute('"'..command..'"')
      return fine and 0 or exit
    elseif mode=='ui' then print(json.encode(M.ui(build,work,rest)))
    elseif mode=='ready' then print('備好了：'..M.ready(build))
    elseif mode=='try' then
      local real,reset,others=false,false,{}
      for _,a in ipairs(rest) do if a=='--real' then real=true elseif a=='--reset' then reset=true else others[#others+1]=a end end
      M.try(real,reset,others)
      print(real and '編輯器開好了。這次存檔會寫正式的檔。' or '編輯器開好了。這是練習，存檔不會影響遊戲。')
    elseif mode=='list' then
      for _,e in ipairs(M.list(work)) do print(json.encode({url=e.url,pid=e.pid,instance=e.file,allow_write=e.allow_write})) end
    elseif mode=='stop' then
      local running=M.list(work)
      for _,e in ipairs(running) do M.stop(e);print('已停 '..math.tointeger(e.pid)) end
      if #running==0 then print('沒有服務在跑') end
    elseif mode=='record' then
      print(json.encode({recording=M.record(rest[1],{table.unpack(rest,2)})}))
    elseif mode=='tools' then
      for _,t in ipairs(M.request(M.find(work),'tools/list',nil,work).result.tools) do
        print(('%-16s %s%s'):format(t.name,({write_source='【會寫檔】',build='【會編譯】'})[t._meta['omed/effect']] or '',t.description))
      end
    elseif mode=='call' then
      local body,failed=M.call(M.find(work),assert(rest[1],'要給工具名'),rest[2] and json.decode(rest[2]),work,900)
      print(json.encode(body))
      return failed and 1 or 0
    else io.stderr:write('用法見檔頭：try | ready | start | ui | list | call | tools | stdio | record | stop\n');return 2 end
    return 0
  end,debug.traceback)
  if not ok then io.stderr:write(tostring(code)..'\n');code=2 end
  os.exit(code)
end
return M
