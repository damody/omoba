-- Dev hot reload of one hero DLL, or of the shop items' DLL (M3' ②, docs/plans/2026-10-28-history-nobu-full-port/
-- m3-rust-codegen-design.md §4):
--
--   tools\lua\lua.exe scripts\hero_hot_reload.lua --hero <hero id> | --items [--run <run dir>]
--       [--watch] [--no-build] [--timeout SECONDS] [--target-dir DIR] [--json]
--   tools\lua\lua.exe scripts\hero_hot_reload.lua --status [--json]
--
-- Without --run it is the one omfre match being played with --script-hot-reload; --status lists them
-- and what each has swapped. --json prints one document on stdout (progress goes to stderr), or
-- {"error":{code,message,hint}} with exit 1.
--
--   1. cargo build -p <package> --profile dev-hot (only that DLL and what it depends on; the
--      hero's build.rs generates its Rust from packages/<hero>/v3.lua as part of this)
--   2. copies the DLL to <run>/artifacts/scripts-hot/<package>.<generation>.dll: a new name, so
--      the build output is never mapped and the next build can relink it (as E125). Swapped-out
--      DLLs stay there: the accepted-input log's script_swap lines name them, and a replay of
--      the match loads them again.
--   3. writes scripts-hot/request-<package>-<generation>.json; the authority (started with
--      OMB_SCRIPT_HOT_DIR at that directory, a dev-only switch) loads it between two ticks and
--      announces the swap in the team frames, so every replica swaps at the same tick. The
--      package is in the name because generations count per package.
--   4. waits for request-<package>-<generation>.result.json, prints the tick it took effect and
--      adds timings_ms to that file: build (generation included), copy, apply (request written
--      to answer seen) and total
--
-- --watch keeps running: every save of the hero's Lua or Rust (M.watched_dirs) does the steps
-- above again, until the match ends. A build error or a refusal is printed and watching goes on.
--
-- --items: every shop item is in one DLL (docs/character_pipeline/items), so all of them are
-- replaced together and every item cast in progress ends. What an item did when it was equipped
-- is not done again (M.ITEMS_NOTE), and what the shop catalog holds (price, cooldown, cost,
-- target, plain stats) is compiled into the host: it does not change.
--
-- Only values and code may change: the catalog identity (hero and ability ids) must stay the
-- host's, and the hero must register the same abilities. Matches started without
-- OMB_SCRIPT_HOT_DIR (every formal match) never hot reload.
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json,time=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('time')
local sha256=b.lib('hash').sha256
local lfs=require('lfs')
local M={}

-- An error a program can tell apart; as text it is its message.
local Problem={__tostring=function(self) return self.message end}
local function fail(code,message,hint) error(setmetatable({code=code,message=message,hint=hint},Problem),0) end

M.PROFILE='dev-hot'
M.HOT_DIR='scripts-hot'
-- Milliseconds between two looks at the watched files.
M.WATCH_MS=500
M.ITEMS_NOTE='注意：已裝備的道具不會重跑裝備效果，要看新的裝備效果請賣掉重買或重開一局。'

function M.options(args)
  local options={build=true,timeout=60}
  local i=1
  while i<=#args do
    local key=args[i]
    if key=='--watch' then options.watch=true
    elseif key=='--no-build' then options.build=false
    elseif key=='--items' then options.items=true
    elseif key=='--status' then options.status=true
    elseif key=='--json' then options.json=true
    elseif key=='--hero' or key=='--run' or key=='--timeout' or key=='--target-dir' then
      i=i+1;options[key:sub(3):gsub('%-','_')]=assert(args[i],key..' requires a value')
    elseif key=='--help' or key=='-h' then options.help=true
    else error('unknown argument: '..key,0) end
    i=i+1
  end
  if options.help then return options end
  if options.status then
    assert(not (options.hero or options.items or options.run or options.watch),'--status takes no other option than --json')
    return options
  end
  assert(not (options.json and options.watch),'--json and --watch cannot be used together')
  assert((options.hero~=nil)~=(options.items==true),'one of --hero and --items is required')
  options.timeout=assert(tonumber(options.timeout),'--timeout must be a number')
  assert(options.build or not options.watch,'--watch rebuilds on every save; it cannot be used with --no-build')
  return options
end

-- The script_dlls.lua row to reload: the items' DLL, or the hero_dlls.lua row of a hero.
function M.target(options)
  if not options.items then return M.row(options.hero) end
  for _,module in ipairs(require('script_dlls').modules()) do
    if module.module=='items' then return module end
  end
  error('the script DLL set has no items DLL',0)
end

-- The hero_dlls.lua row of HERO.
function M.row(hero)
  for _,module in ipairs(require('script_dlls').modules()) do
    if module.hero==hero then return module end
  end
  error('hero '..hero..' has no DLL of its own (scripts/hero_dlls.lua)',0)
end

-- The next free generation of PACKAGE in HOT_DIR (1, 2, ...).
function M.next_generation(hot_dir,package_name)
  local generation=0
  if path.is_directory(hot_dir) then
    for name in lfs.dir(hot_dir) do
      local n=name:match('^'..package_name:gsub('%p','%%%0')..'%.(%d+)%.dll$')
      if n then generation=math.max(generation,tonumber(n)) end
    end
  end
  return generation+1
end

function M.target_dir(options)
  if options.target_dir then return path.absolute(options.target_dir,b.root) end
  return require('run_artifacts').rust_target(b.root,'scripts')
end

-- Builds MODULE's DLL (dev-hot) into TARGET; returns the milliseconds. hero_scenario.lua uses it too.
function M.build(module,target,run_process,log)
  local started=time.monotonic_ms()
  local args={'build','--manifest-path',path.join(b.root,'scripts','Cargo.toml'),'-p',module.module,
    '--profile',M.PROFILE,'--features',module.module..'/compiled-content-only'}
  local result=run_process('cargo',args,{cwd=b.root,check=false,env={CARGO_TARGET_DIR=target}})
  assert(result.exit_code==0,'cargo build of '..module.module..' failed\n'..(result.stderr or ''))
  local took=time.monotonic_ms()-started
  log(('[hero-hot-reload] built %s (%s) in %.1fs'):format(module.module,M.PROFILE,took/1000))
  return took
end

-- The omfre matches being played: {run,port,started,hot,swaps}. RUN is the authority's run directory
-- (<run>/server when the seats were started apart) and HOT whether it takes swaps.
function M.matches(deps)
  local list={}
  for _,row in ipairs((deps and deps.matches or function() return require('match_slots').list(b.root) end)()) do
    local owner=row.owner
    for _,dir in ipairs({owner.run,owner.run and path.join(owner.run,'server')}) do
      local file=path.join(dir,'launch-plan.json')
      local ok,plan=pcall(function() return path.is_file(file) and json.decode(path.read(file,true)) end)
      if ok and plan and plan.server then
        local hot=((plan.server.env or {}).OMB_SCRIPT_HOT_DIR or '')~='' and not path.is_file(path.join(dir,'lifecycle.json'))
        list[#list+1]={run=dir,port=owner.port,started=owner.acquired,hot=hot,swaps=M.swaps(dir)}
        break
      end
    end
  end
  return list
end

-- What was asked of the match in RUN_DIR so far, oldest first.
function M.swaps(run_dir)
  local hot_dir,list=path.join(run_dir,'artifacts',M.HOT_DIR),{}
  if not path.is_directory(hot_dir) then return list end
  for name in lfs.dir(hot_dir) do
    local file=path.join(hot_dir,name)
    local ok,result=pcall(function() return name:match('^request%-.*%.result%.json$') and json.decode(path.read(file,true)) end)
    if ok and result then
      list[#list+1]={module=result.module,generation=result.generation,ok=result.ok,tick=result.tick,error=result.error,at=lfs.attributes(file,'modification')}
    end
  end
  table.sort(list,function(x,y) return x.at<y.at end)
  return list
end

-- The run directory to reload when --run was not given.
function M.only_match(deps)
  local hot={}
  for _,row in ipairs(M.matches(deps)) do if row.hot then hot[#hot+1]=row end end
  if #hot==1 then return hot[1].run end
  if #hot==0 then fail('no_match','no match with --script-hot-reload is being played','start one: tools\\lua\\lua.exe scripts\\omfre_run.lua --script-hot-reload') end
  local runs={}
  for _,row in ipairs(hot) do runs[#runs+1]=row.run end
  fail('several_matches',#hot..' matches take hot reloads','name one as the run: '..table.concat(runs,' ; '))
end

function M.run(options,deps)
  deps=deps or {}
  local run_process=deps.run or function(exe,args,opts) return process.run(exe,args,opts) end
  local log=deps.log or print
  local found,module=pcall(M.target,options)
  if not found then fail('not_found',tostring(module),'heroes go by content id, e.g. murakami_yoshikiyo') end
  local run_dir=path.absolute(options.run or M.only_match(deps),b.root)
  if not path.is_file(path.join(run_dir,'artifacts','scripts','scripts-manifest.json')) then
    fail('no_match','not a run directory with staged script DLLs: '..run_dir)
  end
  local began=time.monotonic_ms()
  local timings={}
  local target=M.target_dir(options)
  if options.build then
    local ok,took=pcall(M.build,module,target,run_process,log)
    if not ok then fail('build_failed',tostring(took)) end
    timings.build=took
  end
  local built=path.join(target,M.PROFILE,module.file)
  if not path.is_file(built) then fail('not_built','missing build output: '..built,'drop --no-build') end
  local copying=time.monotonic_ms()
  local hot_dir=path.join(run_dir,'artifacts',M.HOT_DIR)
  path.mkdir_p(hot_dir)
  local generation=M.next_generation(hot_dir,module.module)
  local copy=path.join(hot_dir,('%s.%d.dll'):format(module.module,generation))
  path.write(copy,path.read(built,true),false,true)
  local digest=sha256(copy):lower()
  local name=('request-%s-%d'):format(module.module,generation)
  local request,result_file=path.join(hot_dir,name..'.json'),path.join(hot_dir,name..'.result.json')
  -- Written under a temporary name and renamed: the authority never reads half a request.
  path.write(request..'.partial',json.encode({schema_version=1,module=module.module,hero=options.hero,
    file=copy,sha256=digest,generation=generation}),true,true)
  assert(os.rename(request..'.partial',request))
  local requested=time.monotonic_ms()
  timings.copy=requested-copying
  log(('[hero-hot-reload] requested %s generation %d (sha256 %s)'):format(module.module,generation,digest))
  local deadline=os.time()+options.timeout
  while os.time()<=deadline do
    if path.is_file(result_file) then
      local result=json.decode(path.read(result_file))
      local now=time.monotonic_ms()
      timings.apply,timings.total=now-requested,now-began
      result.module,result.generation,result.timings_ms,result.run=module.module,generation,timings,run_dir
      path.write(result_file,json.encode(result),true)
      if result.ok then
        log(('[hero-hot-reload] %s generation %d active from tick %s (build %.1fs, copy %.1fs, apply %.1fs, total %.1fs)'):format(
          module.module,generation,tostring(result.tick),(timings.build or 0)/1000,timings.copy/1000,timings.apply/1000,timings.total/1000))
        if options.items then log('[hero-hot-reload] '..M.ITEMS_NOTE) end
      else
        fail('refused','the authority refused the hot reload: '..tostring(result.error))
      end
      return result
    end
    if path.is_file(path.join(run_dir,'lifecycle.json')) then fail('no_match','the match ended before the swap: '..run_dir) end
    (deps.sleep_ms or time.sleep_ms)(200)
  end
  fail('no_answer',('no answer from the authority within %ds; is it running with OMB_SCRIPT_HOT_DIR=%s?'):format(options.timeout,hot_dir),
    'the match must have been started with --script-hot-reload and still be running')
end

-- The hero's own sources: its v3 document (with the hand-written Rust beside it) and its crate;
-- for the items, every item document and their crate.
function M.watched_dirs(module,root)
  if not module.hero then return {path.join(root,'docs','character_pipeline','items'),path.join(root,'scripts','items','src')} end
  return {path.join(root,'docs','character_pipeline','packages',module.hero),path.join(root,'scripts','heroes',module.hero,'src')}
end

-- The text of every .lua and .rs file under DIRS, by path; nil when one cannot be read just now
-- (an editor is replacing it). Whole texts, as file times only have whole seconds.
function M.snapshot(dirs)
  local texts={}
  local function walk(dir)
    if not path.is_directory(dir) then return true end
    for name in lfs.dir(dir) do
      local file=path.join(dir,name)
      local mode=name~='.' and name~='..' and lfs.attributes(file,'mode')
      if mode=='directory' then
        if not walk(file) then return false end
      elseif mode=='file' and (name:match('%.lua$') or name:match('%.rs$')) then
        local handle=io.open(file,'rb')
        local text=handle and handle:read('a')
        if handle then handle:close() end
        if not text then return false end
        texts[file]=text
      end
    end
    return true
  end
  for _,dir in ipairs(dirs) do if not walk(dir) then return nil end end
  return texts
end

-- The files that differ between two snapshots, sorted.
function M.changed(before,after)
  local files={}
  for file,text in pairs(after) do if before[file]~=text then files[#files+1]=file end end
  for file in pairs(before) do if after[file]==nil then files[#files+1]=file end end
  table.sort(files)
  return files
end

-- Reloads the hero on every save until the match ends; returns how many swaps took effect.
function M.watch(options,deps)
  deps=deps or {}
  local log,sleep=deps.log or print,deps.sleep_ms or time.sleep_ms
  local module=M.target(options)
  local dirs=deps.dirs or M.watched_dirs(module,b.root)
  local ended=path.join(path.absolute(options.run,b.root),'lifecycle.json')
  local swapped=0
  local current=assert(M.snapshot(dirs),'cannot read the sources of '..module.module)
  assert(next(current),'no sources to watch for '..module.module)
  log('[hero-hot-reload] watching '..table.concat(dirs,' and '))
  while not path.is_file(ended) do
    sleep(M.WATCH_MS)
    local seen=M.snapshot(dirs)
    local files=seen and M.changed(current,seen) or {}
    if #files>0 then
      -- A save of several files, or half a file: wait until nothing moved for one look.
      repeat
        local last=seen
        sleep(M.WATCH_MS//5)
        seen=M.snapshot(dirs)
      until seen and last and #M.changed(last,seen)==0
      files=M.changed(current,seen)
      -- Taken before the build: a save during it is seen at the next look.
      current=seen
      if #files>0 then
        log('[hero-hot-reload] changed: '..table.concat(files,', '))
        local ok,problem=pcall(M.run,options,deps)
        if ok then swapped=swapped+1 else log('[hero-hot-reload] '..tostring(problem)) end
      end
    end
  end
  log(('[hero-hot-reload] the match ended after %d swaps'):format(swapped))
  return swapped
end

if not pcall(debug.getlocal,4,1) then
  local as_json=false
  for _,value in ipairs(arg) do as_json=as_json or value=='--json' end
  local ok,problem=pcall(function()
    local parsed,options=pcall(M.options,arg)
    if not parsed then fail('invalid_argument',tostring(options),'see --help') end
    if options.help then
      print('usage: tools\\lua\\lua.exe scripts\\hero_hot_reload.lua --hero <hero id> | --items [--run <run dir>] [--watch] [--no-build] [--timeout SECONDS] [--target-dir DIR] [--json]')
      print('       tools\\lua\\lua.exe scripts\\hero_hot_reload.lua --status [--json]')
    elseif options.status then
      local rows=M.matches()
      if as_json then print(json.encode({matches=rows}));return end
      for _,row in ipairs(rows) do print(('port %s  %s  %d swaps  %s'):format(row.port,row.hot and 'hot reload' or 'fixed',#row.swaps,row.run)) end
      print(#rows..' omfre matches')
    elseif options.watch then
      options.run=options.run or M.only_match()
      M.watch(options)
    else
      local result=M.run(options,as_json and {log=function(text) io.stderr:write(text..'\n') end} or nil)
      if options.items then result.note=M.ITEMS_NOTE end
      if as_json then print(json.encode(result)) end
    end
  end)
  if not ok then
    local row=type(problem)=='table' and problem or {code='failed',message=tostring(problem)}
    if as_json then print(json.encode({error={code=row.code,message=row.message,hint=row.hint}}))
    else io.stderr:write(row.message..(row.hint and '\n'..row.hint or '')..'\n') end
    os.exit(1)
  end
end
return M
