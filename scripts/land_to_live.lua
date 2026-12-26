-- Landing changes into live (E143). Sessions edited live lua_data / codegen / omfue sources
-- directly and left half-finished states that broke every other session's build (E076, E107,
-- E109, E139, the 2026-10-27 lua_data minion change). Live inputs change only through here:
--
--   tools\lua\lua.exe scripts\land_to_live.lua --change SRC=LIVE[@BASE] ... [--manifest FILE.json]
--       [--checks auto|codegen,cargo,ubt] [--no-omfre] [--dry-run]
--
--   SRC   the new file (a shadow project or workspace copy)
--   LIVE  the live path it replaces (repo-relative or absolute; a new file is allowed)
--   BASE  the live file as it was when the change was started: the change is 3-way merged
--         onto the current live file (git merge-file); a conflict refuses the landing.
--         Without BASE, SRC replaces LIVE as is.
--   SRC = '-' removes LIVE (a moved or retired file). BASE is required and live must still
--         equal it; the removal is part of the candidate and lands with the batch or not at all.
--   --manifest  a JSON array of {source, live, base?} rows instead of / besides --change.
--
-- Under the repo build lock it assembles "live + these changes" outside live:
--   target/land/tree     mirror of the Rust/Lua sources (scripts, omoba-*, specs, omfue/codegen,
--                        omfue/bridge), with the changes applied
--   target/land/shadow   an Unreal shadow project synced from live (stage_ue_shadow), with the
--                        omfue changes applied and OmGenerated regenerated from the tree
-- and runs the checks the changed paths need (auto): om_codegen over the tree's lua_data, and
-- the Lua-side content loader (scripts/lua_content_check.lua: content_builder, which the Lua
-- build steps such as sync_ue_hud_manifest_labels use) over the same lua_data (E159);
-- cargo check of base_content (and of the bridge when it or the client runtime changed);
-- UBT of the shadow when omfue sources, lua_data or codegen changed; cargo check of omfre (its last
-- commit, never the files other sessions are editing) when something it is built from changed. omfre
-- not compiling is reported and does not refuse a landing: the landing of a shared API change has to
-- come before omfre's own commit for it. check_live_consistent --omfre-strict fails on it. Only when all pass, and
-- no live file changed meanwhile, are the merged files written into live, together.
-- check_live_consistent.lua runs the same checks with no changes.
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local M={}

-- Sources mirrored into the candidate tree for codegen and cargo (targets excluded).
M.TREE={'rust-toolchain.toml','omoba-core','omoba-content-model','omoba-template-ids','omoba-sim',
  'omoba-client-runtime','omfre/crates/om-trace','specs','proto','scripts','omfue/codegen','omfue/bridge','omb','log4rs','erps',
  -- build scripts run the repo's own Lua (scripts/base_content/build.rs); bridge tests read the
  -- staged C ABI header.
  'tools/lua','omfue/Plugins/OmRuntime/Source/ThirdParty/OmBridge',
  -- omoba-core tests include these repo files.
  'run_2player.bat','omoba-netem-proxy','openspec',
  -- hero DLL crates generate their Rust in build.rs from the v3 documents with
  -- docs/character_pipeline/tools/v3_rust.lua (M3' ④).
  'docs/character_pipeline',
  -- hero_source_index.lua roster --check (M.GENERATED) reads the source catalog; a tree without it
  -- refuses every batch on a fresh clone, where no earlier mirror left a copy behind.
  'docs/plans/2026-10-24-omfue-month-mvp/source-index'}
M.SKIP={target=true,['.git']=true,log=true}
M.CHECKS={'codegen','cargo','ubt'}
M.CARGO_JOB_COMMIT_BYTES=5*1024*1024*1024//2

local function deps_of(deps)
  deps=deps or {}
  local b=require('_bootstrap')
  local d={root=deps.root or b.root,path=deps.path or b.lib('path'),lfs=deps.lfs or require('lfs'),
    process=deps.process or b.lib('process'),platform=deps.platform or b.lib('platform'),
    hash=deps.sha256 or b.lib('hash').sha256,json=deps.json or b.lib('json'),log=deps.log or print,
    lock=deps.lock or require('build_lock'),slot=deps.slot or deps.lock and {acquire=function() end} or require('build_slot'),shadow=deps.shadow or require('stage_ue_shadow'),
    retention=deps.retention or require('cargo_target_retention'),
    remove_tree=deps.remove_tree or function(dir) require('ue_run_snapshot').remove_tree(dir) end,
    ue_root=deps.ue_root,cargo_jobs=deps.cargo_jobs,
    mirror_omfre=deps.mirror_omfre or function(tree) return require('omfre_run_client').mirror_source(tree,b.lib('process')) end}
  return d
end

local function slash(value) return (value:gsub('\\','/')) end

-- Repo-relative, forward-slash path of a live file; refuses paths outside the repo or in target/.
function M.relative(root,file,d)
  local absolute=slash(d.path.absolute(file,root))
  local base=slash(root):gsub('/$','')..'/'
  assert(absolute:sub(1,#base):lower()==base:lower(),'live path outside the repository: '..file)
  local relative=absolute:sub(#base+1)
  assert(relative~='' and not relative:lower():match('^target/') and not relative:match('^%.git/'),
    'not a live input: '..file)
  return relative
end

function M.parse(argv)
  local options={changes={},checks='auto'}
  local i=1
  local function add(source_file,live,base) options.changes[#options.changes+1]={source=source_file,live=live,base=base} end
  while i<=#argv do
    local v=argv[i]
    if v=='--change' then
      i=i+1;local spec=assert(argv[i],'--change needs SRC=LIVE[@BASE]')
      local source_file,rest=spec:match('^(.-)=(.+)$');assert(source_file,'--change needs SRC=LIVE[@BASE]: '..spec)
      local live,base=rest:match('^(.-)@(.+)$');add(source_file,live or rest,base)
    elseif v=='--manifest' then i=i+1;options.manifest=assert(argv[i],'--manifest needs a file')
    elseif v=='--checks' then i=i+1;options.checks=assert(argv[i],'--checks needs a list')
    elseif v=='--no-omfre' then options.no_omfre=true
    elseif v=='--dry-run' then options.dry_run=true
    elseif v=='--ue-root' then i=i+1;options.ue_root=assert(argv[i],'--ue-root needs a path')
    elseif v=='--help' or v=='-h' then options.help=true
    else error('unknown argument: '..v) end
    i=i+1
  end
  return options
end

-- Which checks the changed paths need.
function M.needs(relatives)
  local need={codegen=true} -- cheap, and every landing must leave live generating
  for _,relative in ipairs(relatives) do
    local lower=relative:lower()
    local lua_data=lower:match('^scripts/lua_data/')~=nil
    local codegen=lower:match('^omfue/codegen/')~=nil
    local omfue=lower:match('^omfue/')~=nil and not codegen and not lower:match('^omfue/bridge/')
    if lua_data or codegen or omfue then need.ubt=true end
    if lua_data or codegen or lower:match('%.rs$') or lower:match('cargo%.toml$') or lower:match('cargo%.lock$') then need.cargo=true end
    -- The hero / items DLL crates generate their Rust in build.rs from the v3 documents and the
    -- generator (v3_rust.lua): a change there is a Rust change of those crates.
    if lower:match('^docs/character_pipeline/') or lower=='scripts/hero_dlls.lua' then need.cargo=true end
    if lower:match('^omfue/bridge/') or lower:match('^omoba%-client%-runtime/') then need.cargo=true;need.bridge=true end
    -- The authority: its own crate and the shared crates it is built from.
    if lower:match('^omb/') or lower:match('^log4rs/') or lower:match('^erps/') or lower:match('^omoba%-core/')
      or lower:match('^omoba%-sim/') or lower:match('^omoba%-template%-ids/') or lower:match('^scripts/script%-abi/') then
      need.cargo=true;need.server=true
    end
    -- omfre: its own crates, the shared crates and generated content, and the omfue tables it embeds.
    if lower:match('^omfre/') or lower:match('^client/') or lua_data or codegen or lower:match('^omoba%-[%w-]+/') or lower:match('^specs/')
      or lower:match('^omfue/bridge/') or lower=='omfue/config/defaultgame.ini' or lower:match('^omfue/content/omoba/ui/[^/]+%.json$') then
      need.omfre=true
    end
  end
  return need
end

local function checks_from(text,relatives)
  if text=='auto' then return M.needs(relatives) end
  local need={}
  for name in text:gmatch('[^,]+') do
    assert(name=='codegen' or name=='cargo' or name=='ubt' or name=='bridge' or name=='server' or name=='omfre','unknown check: '..name)
    need[name]=true
  end
  if need.bridge or need.server then need.cargo=true end
  return need
end

local function read(d,file) return d.path.is_file(file) and d.path.read(file,true) or nil end

-- Line endings (E171). A change made with other line endings than live (an editor or tool that
-- writes LF where the checkout has CRLF, or the reverse) used to conflict on every line of a 3-way
-- merge and to land the wrong line endings. The merge compares LF copies of all three versions, and
-- every landed file gets the line endings a git checkout of it writes.
function M.eol_of(text)
  if text:find('\r\n',1,true) then return 'crlf' end
  if text:find('\n',1,true) then return 'lf' end
  return nil
end

function M.with_eol(text,eol)
  local lf=text:gsub('\r\n','\n')
  if eol=='crlf' then return (lf:gsub('\n','\r\n')) end
  return lf
end

-- What a checkout of `relative` writes: 'crlf' or 'lf' (.gitattributes eol=, else core.autocrlf of
-- the file's repository, submodules included), 'binary' (-text), or nil for a file git does not
-- track (outside any repository, ignored, or new).
function M.checkout_eol(d,relative)
  local file=d.path.join(d.root,relative)
  local dir=d.path.parent(file)
  local name=slash(file):sub(#slash(dir)+2)
  local listed=d.process.run('git',{'-C',dir,'ls-files','--eol','--',name},{cwd=d.root,check=false,label='eol '..relative})
  if listed.exit_code~=0 then return nil end
  local line=tostring(listed.stdout or ''):match('[^\r\n]+')
  if not line then return nil end
  local index=line:match('^i/(%S*)')
  local attr=line:match('attr/(%S*)') or ''
  if attr:find('-text',1,true) or index=='-text' or index=='none' then return 'binary' end
  if attr:find('eol=crlf',1,true) then return 'crlf' end
  if attr:find('eol=lf',1,true) then return 'lf' end
  local autocrlf=d.process.run('git',{'-C',dir,'config','--get','core.autocrlf'},{cwd=d.root,check=false,label='autocrlf'})
  return (autocrlf.exit_code==0 and tostring(autocrlf.stdout or ''):match('^%s*true')) and 'crlf' or 'lf'
end

-- Tracked text files whose working copy has other line endings than a checkout writes (E171):
-- {path, worktree, expected}, over the repository and its submodules. Reported, not repaired.
function M.eol_report(d)
  local repos={''}
  local modules=d.process.run('git',{'config','--file','.gitmodules','--get-regexp','path'},{cwd=d.root,check=false,label='submodules'})
  for path in tostring(modules.stdout or ''):gmatch('%S+%s+(%S+)') do repos[#repos+1]=path end
  local rows={}
  for _,repo in ipairs(repos) do
    local dir=repo=='' and d.root or d.path.join(d.root,repo)
    local autocrlf=d.process.run('git',{'-C',dir,'config','--get','core.autocrlf'},{cwd=d.root,check=false,label='autocrlf'})
    local default=(autocrlf.exit_code==0 and tostring(autocrlf.stdout or ''):match('^%s*true')) and 'crlf' or 'lf'
    local listed=d.process.run('git',{'-C',dir,'ls-files','--eol'},{cwd=d.root,check=false,label='eol '..(repo=='' and '.' or repo)})
    for line in tostring(listed.stdout or ''):gmatch('[^\r\n]+') do
      local index,work,attr,path=line:match('^i/(%S*)%s+w/(%S*)%s+attr/(%S*)%s+(.+)$')
      if index and index~='-text' and index~='none' and index~='' and not attr:find('-text',1,true) then
        local expected=attr:find('eol=crlf',1,true) and 'crlf' or attr:find('eol=lf',1,true) and 'lf' or default
        if (work=='crlf' or work=='lf' or work=='mixed') and work~=expected then
          rows[#rows+1]={path=(repo=='' and '' or repo..'/')..path,worktree=work,expected=expected}
        end
      end
    end
  end
  return rows
end

-- The line endings `relative` lands with: the checkout's, else (no repository) live's, else the
-- change's own. nil leaves the content as is (binary).
local function landing_eol(d,relative,current,new)
  local checkout=M.checkout_eol(d,relative)
  if checkout=='binary' then return nil end
  return checkout or (current and M.eol_of(current)) or M.eol_of(new)
end

-- The merged content of every change against the current live file.
function M.plan(changes,d)
  local plan={}
  local seen={}
  for _,change in ipairs(changes) do
    local relative=M.relative(d.root,change.live,d)
    assert(not seen[relative:lower()],'the same live file twice: '..relative);seen[relative:lower()]=true
    local live=d.path.join(d.root,relative)
    local current=read(d,live)
    if change.source=='-' then
      assert(change.base,'removing '..relative..' needs its BASE')
      local base=assert(read(d,d.path.absolute(change.base,d.root)),'missing base: '..change.base)
      if current==nil then error('live file to remove does not exist: '..relative,0) end
      if current~=base then error('live file changed since its base, refusing to remove: '..relative,0) end
      plan[#plan+1]={relative=relative,live=live,content=nil,remove=true,live_before=current}
      goto continue
    end
    do
    local new=assert(read(d,d.path.absolute(change.source,d.root)),'missing change source: '..change.source)
    local eol=landing_eol(d,relative,current,new)
    local content=new
    if change.base then
      local base=assert(read(d,d.path.absolute(change.base,d.root)),'missing base: '..change.base)
      if current==nil then error('live file was removed since its base: '..relative,0) end
      local same=eol and M.with_eol(current,'lf')==M.with_eol(base,'lf') or current==base
      if not same then
        -- Merge LF copies, so a change of line endings alone is never a conflict.
        local dir=d.path.join(d.root,'target','land','merge')
        d.path.mkdir_p(dir)
        local copies={}
        for index,text in ipairs({current,base,new}) do
          copies[index]=d.path.join(dir,('%d.%s'):format(#plan+1,({'live','base','change'})[index]))
          d.path.write(copies[index],eol and M.with_eol(text,'lf') or text,true,true)
        end
        local result=d.process.run('git',{'merge-file','-p',copies[1],copies[2],copies[3]},
          {cwd=d.root,check=false,label='merge '..relative})
        assert(result.exit_code==0,'3-way merge conflict, nothing landed: '..relative)
        content=result.stdout
      end
    end
    if eol then content=M.with_eol(content,eol) end
    plan[#plan+1]={relative=relative,live=live,content=content,live_before=current}
    end
    ::continue::
  end
  return plan
end

-- Writes a row into a tree: its content, or the removal of the file.
local function apply(d,file,row)
  if row.remove then if d.path.is_file(file) then assert(os.remove(file)) end return end
  d.path.mkdir_p(d.path.parent(file))
  d.path.write(file,row.content,true,true)
end

local function write(d,file,content)
  d.path.mkdir_p(d.path.parent(file))
  d.path.write(file,content,true,true)
end

local function run(d,label,exe,args,options)
  d.log('[land] '..label)
  local result=d.process.run(exe,args,{cwd=options and options.cwd or d.root,env=options and options.env,check=false,label=label})
  if result.exit_code~=0 then
    error(('%s failed (exit %s)\n%s%s'):format(label,tostring(result.exit_code),
      tostring(result.stdout or ''):sub(-4000),tostring(result.stderr or ''):sub(-4000)),0)
  end
  return result
end

-- E329: checked-in generated files must equal what their generators produce from the candidate.
-- A file generated on a stale shadow (v3_test_heroes.lua) passed codegen, cargo and UBT and
-- landed. Each generator's --check runs with the candidate tree's own Lua, so it reads the
-- candidate's documents (docs/character_pipeline, scripts/hero_author, scripts/hero_source).
M.GENERATED={
  {label='v3 test heroes',script='scripts/v3_test_heroes.lua',args={'--check'}},
  {label='v3 summons',script='scripts/v3_summons.lua',args={'--check'}},
  {label='authored heroes',script='scripts/authored_heroes.lua',args={'--check'}},
  {label='hero source roster',script='scripts/hero_source_index.lua',args={'roster','--check'}},
}
local function generated_check(d,base,row)
  -- The tree's own lua.exe: tools/lua/lib/platform.lua takes the repo root from the interpreter.
  local lua=d.path.join(base,'tools','lua',d.platform.lua_executable:match('[^/\\]+$'))
  local args={d.path.join(base,row.script)}
  for _,arg in ipairs(row.args) do args[#args+1]=arg end
  return d.process.run(lua,args,{cwd=base,check=false,label=row.label})
end
-- A batch may not make a generated file stale. One that is already stale in live does not block
-- unrelated batches (its owner regenerates it); it is reported, and check_live_consistent (no
-- changes) fails on it.
local function check_generated(plan,tree,d)
  for _,row in ipairs(M.GENERATED) do
    d.log('[land] generated files match their generator: '..row.label)
    local result=generated_check(d,tree,row)
    if result.exit_code~=0 then
      local detail=(tostring(result.stdout or '')..tostring(result.stderr or '')):sub(-2000)
      if #plan>0 and generated_check(d,d.root,row).exit_code~=0 then
        d.log('[land] WARNING: '..row.label..' is already out of date in live; not blocking this batch: '..detail)
        d.stale_generated=d.stale_generated or {}
        d.stale_generated[#d.stale_generated+1]=row.label
      else
        error(row.label..' --check failed on the candidate (regenerate it from the current generator):\n'..detail,0)
      end
    end
  end
end

-- Builds the candidate (tree and, for ubt, shadow) and runs the checks. Raises on failure.
function M.check(plan,need,d)
  local work=d.path.join(d.root,'target','land')
  local tree=d.path.join(work,'tree')
  -- One of the machine's big builds, asked for under the build lock (build_slot.lua).
  local slot <close> = d.slot.acquire(d.root,'land_to_live 檢查',{log=d.log})
  -- Cargo jobs by the commit left (E443): a rustc or link.exe here commits about 1.3 GB, 2.5 with headroom.
  local jobs=d.cargo_jobs and d.cargo_jobs() or require('memory_admission').parallel_jobs(M.CARGO_JOB_COMMIT_BYTES,24)
  d.log(('[land] cargo runs %d parallel jobs'):format(jobs))
  -- No debug info (2026-11-08): the manifest-load tests linked a 250 MB pdb per hero DLL test, 47 GB
  -- in all, which no check reads.
  -- PATH with rustup's bin (2026-11-10): the desktop app starts processes without it, and cargo was not found.
  local platform=require('_bootstrap').lib('platform')
  local env={CARGO_TARGET_DIR=d.path.join(work,'cargo-target'),CARGO_BUILD_JOBS=tostring(jobs),
    CARGO_PROFILE_DEV_DEBUG='0',CARGO_PROFILE_TEST_DEBUG='0',PATH=platform.path_with_cargo()}
  -- The engine is settled before anything builds: only the configured omoba engine compiles omfue (engine isolation, platform.lua).
  local ue_root=need.ubt and platform.assert_omoba_engine(platform.ue_root(d.ue_root))
  for _,entry in ipairs(M.TREE) do
    local from=d.path.join(d.root,entry)
    if d.path.is_directory(from) then d.shadow.mirror(from,d.path.join(tree,entry),{root=d.root},M.SKIP)
    elseif d.path.is_file(from) then write(d,d.path.join(tree,entry),d.path.read(from,true)) end
  end
  local omfre=need.omfre and d.path.is_directory(d.path.join(d.root,'omfre','crates'))
  -- Before the changes are applied: it also writes the omfue tables omfre embeds.
  local mirrored,mirror_err=true,nil
  if omfre then mirrored,mirror_err=pcall(function() d.log('[land] omfre commit '..d.mirror_omfre(tree):sub(1,7)) end) end
  local shadow=d.path.join(work,'shadow')
  if need.ubt then d.shadow.sync(shadow,{root=d.root,log=d.log},{discard_edits=true}) end
  for _,row in ipairs(plan) do
    apply(d,d.path.join(tree,row.relative),row)
    local inside=row.relative:match('^omfue/(.+)$')
    if need.ubt and inside then apply(d,d.path.join(shadow,inside),row) end
  end
  local generated=need.ubt and d.path.join(shadow,'Plugins','OmRuntime','Source','OmGenerated')
    or d.path.join(work,'codegen-out')
  if need.codegen then
    run(d,'om_codegen over the candidate lua_data','cargo',{'run','--manifest-path',d.path.join(tree,'omfue','codegen','Cargo.toml'),
      '--','--content-root',d.path.join(tree,'scripts','lua_data'),'--out',generated},{env=env})
    -- The Lua build steps read the same templates through content_builder (E159).
    run(d,'Lua content loaders over the candidate lua_data',d.platform.lua_executable,
      {d.path.join(tree,'scripts','lua_content_check.lua'),d.path.join(tree,'scripts','lua_data')},{cwd=tree})
    check_generated(plan,tree,d)
  end
  if need.cargo then
    -- Every script DLL (base_content and the hero DLLs) is a member of the scripts workspace.
    run(d,'cargo check script DLLs','cargo',{'check','--manifest-path',d.path.join(tree,'scripts','Cargo.toml'),
      '--workspace','--features','base_content/compiled-content-only'},{env=env})
    -- E261: a DLL whose manifest panics at load aborts the host, and cargo check cannot see it.
    -- The rlibs of what a launch loads (items.dll and every hero DLL) build their manifests in tests.
    local packages={'test','--manifest-path',d.path.join(tree,'scripts','Cargo.toml'),'-p','items_impl'}
    local ok,heroes=pcall(dofile,d.path.join(tree,'scripts','hero_dlls.lua'))
    for _,row in ipairs(ok and heroes or {}) do packages[#packages+1]='-p';packages[#packages+1]=row.package..'_impl' end
    packages[#packages+1]='--lib'
    run(d,'script DLL manifests load','cargo',packages,{env=env})
  end
  if need.server then
    run(d,'cargo check omobab','cargo',{'check','--manifest-path',d.path.join(tree,'omb','Cargo.toml'),
      '-p','omobab','--features','compiled-content-only'},{env=env})
  end
  if need.bridge then
    run(d,'cargo check bridge','cargo',{'check','--manifest-path',d.path.join(tree,'omfue','bridge','Cargo.toml')},{env=env})
    if need.ubt then
      run(d,'C ABI header for the shadow','cbindgen',{'--config',d.path.join(tree,'omfue','bridge','cbindgen.toml'),'--crate','om_bridge',
        '--output',d.path.join(shadow,'Plugins','OmRuntime','Source','ThirdParty','OmBridge','include','om_bridge.h'),
        d.path.join(tree,'omfue','bridge')},{env=env})
    end
  end
  if omfre then
    local ok,err=mirrored,mirror_err
    local started=os.time()
    if ok then
      ok,err=pcall(run,d,'cargo check omfre','cargo',{'check','--manifest-path',d.path.join(tree,'omfre','Cargo.toml'),
        '--workspace'},{env=env})
      d.log(('[land] cargo check omfre took %d s'):format(os.time()-started))
      -- 遊戲程式（client/）建在引擎上，自己一個 workspace。
      if ok and d.path.is_directory(d.path.join(tree,'client','crates')) then
        started=os.time()
        ok,err=pcall(run,d,'cargo check client','cargo',{'check','--manifest-path',d.path.join(tree,'client','Cargo.toml'),'--workspace'},{env=env})
        d.log(('[land] cargo check client took %d s'):format(os.time()-started))
      end
    end
    if not ok then
      -- Name the crates first; the compiler output follows.
      local crates,seen={},{}
      for name in tostring(err):gmatch('could not compile `([^`]+)`') do
        if not seen[name] then seen[name]=true;crates[#crates+1]=name end
      end
      if #crates>0 then err='omfre crates that do not compile: '..table.concat(crates,', ')..'\n'..tostring(err) end
      if d.omfre_strict then error(err,0) end
      d.omfre_error=tostring(err)
      d.log('[land] WARNING: omfre does not compile (not blocking): '..d.omfre_error)
    end
  end
  if need.ubt then
    d.shadow.build(shadow,d.path.absolute(ue_root,d.root),{root=d.root,log=d.log,process=d.process})
  end
end

function M.run(options,deps)
  local d=deps_of(deps)
  if options.ue_root then d.ue_root=options.ue_root end
  d.omfre_strict=options.omfre_strict
  local changes={}
  for _,change in ipairs(options.changes or {}) do changes[#changes+1]=change end
  if options.manifest then
    for _,row in ipairs(d.json.decode(d.path.read(d.path.absolute(options.manifest,d.root)))) do
      changes[#changes+1]={source=assert(row.source,'manifest row needs source'),live=assert(row.live,'manifest row needs live'),base=row.base}
    end
  end
  local lock <close> = d.lock.acquire(d.root,'land_to_live '..#changes..' file(s)',{log=d.log})
  local plan=M.plan(changes,d)
  local relatives={}
  for _,row in ipairs(plan) do relatives[#relatives+1]=row.relative end
  local need=checks_from(options.checks or 'auto',relatives)
  if options.no_omfre then need.omfre=nil end
  local names={}
  for _,name in ipairs({'codegen','cargo','server','bridge','omfre','ubt'}) do if need[name] then names[#names+1]=name end end
  d.log(('[land] %d file(s); checks: %s'):format(#plan,table.concat(names,', ')))
  local ok,err=pcall(M.check,plan,need,d)
  local report={schema='omoba.land-to-live.v1',files=relatives,checks=names,passed=ok,error=not ok and tostring(err) or nil,
    landed=false,dry_run=options.dry_run==true,stale_generated=d.stale_generated,omfre_error=d.omfre_error}
  if ok and not options.dry_run and #plan>0 then
    -- Nothing is written when any live file changed while the checks ran.
    for _,row in ipairs(plan) do
      if read(d,row.live)~=row.live_before then
        report.error='live changed during the checks, nothing landed (run again): '..row.relative
        ok=false;break
      end
    end
    if ok then
      -- All or nothing on disk too (E187): a write another process blocks (EINVAL from a held file)
      -- is retried once; if it still fails, every file already written gets its pre-landing content
      -- back, so live is never left with half of a batch that only compiles as a whole.
      local written={}
      local applied,apply_err=pcall(function()
        for _,row in ipairs(plan) do
          local done,row_err=pcall(apply,d,row.live,row)
          if not done then done,row_err=pcall(apply,d,row.live,row) end
          if not done then error(row.relative..': '..tostring(row_err),0) end
          written[#written+1]=row
        end
      end)
      if applied then report.landed=true
      else
        local failed={}
        for index=#written,1,-1 do
          local row=written[index]
          local restored,restore_err=pcall(function()
            if row.live_before==nil then
              if d.path.is_file(row.live) then assert(os.remove(row.live)) end
            else write(d,row.live,row.live_before) end
          end)
          if not restored then failed[#failed+1]=row.relative..': '..tostring(restore_err) end
        end
        report.error='writing live failed, nothing landed ('..#written..' written file(s) restored): '..tostring(apply_err)
          ..(#failed>0 and ('; RESTORE FAILED, live is inconsistent: '..table.concat(failed,'; ')) or '')
        ok=false
      end
    end
  end
  d.path.mkdir_p(d.path.join(d.root,'target','land'))
  d.path.write(d.path.join(d.root,'target','land','last.json'),d.json.encode(report),true)
  M.retain(d)
  if report.landed then d.log(('[land] landed %d file(s) into live after %s'):format(#plan,table.concat(names,', ')))
  elseif report.passed and not report.error then d.log('[land] checks passed'..(options.dry_run and ' (dry run, nothing written)' or ''))
  else d.log('[land] NOT landed: '..tostring(report.error)) end
  return report
end

-- Retention, still under the build lock (2026-11-08: target/land reached 122 GB): the cargo target
-- loses the outputs cargo no longer uses and every pdb (cargo_target_retention.lua), and the shadow
-- loses the build state of targets land never builds (OmGame, seeded with the shadow; only
-- OmGameEditor is built). A failure is logged, never fails the landing.
M.SHADOW_UNUSED={'Intermediate/Build/Win64/x64/OmGame','Intermediate/Build/Win64/OmGame'}
function M.retain(d)
  local ok,err=pcall(function()
    local work=d.path.join(d.root,'target','land')
    local stats=d.retention.prune(d.path.join(work,'cargo-target'),{drop_pdb=true})
    local bytes,removed=stats.bytes,stats.removed
    for _,relative in ipairs(M.SHADOW_UNUSED) do
      local dir=d.path.join(work,'shadow',relative)
      if d.path.is_directory(dir) then
        local size=d.retention.prune(dir,{all=true,dry_run=true}).bytes
        d.remove_tree(dir)
        bytes,removed=bytes+size,removed+1
      end
    end
    if removed>0 then d.log(('[land] retention freed %.1f GB (%d entries)'):format(bytes/1e9,removed)) end
  end)
  if not ok then d.log('[land] retention failed (nothing else affected): '..tostring(err)) end
end

function M.usage()
  return 'Usage: tools/lua/lua.exe scripts/land_to_live.lua --change SRC=LIVE[@BASE] ... (SRC - removes LIVE; needs BASE) [--manifest FILE.json] [--checks auto|codegen,cargo,server,bridge,omfre,ubt] [--no-omfre] [--dry-run] [--ue-root PATH]'
end

function M.main(argv,deps)
  local options=M.parse(argv)
  if options.help then print(M.usage());return end
  assert(#options.changes>0 or options.manifest,'nothing to land; see --help (check_live_consistent.lua checks live as it is)')
  local report=M.run(options,deps)
  if not report.passed or report.error then os.exit(1) end
  return report
end

if not pcall(debug.getlocal,4,1) then M.main(arg) end
return M
