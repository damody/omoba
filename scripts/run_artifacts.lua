-- Per-run content artifacts (E124). Every launch copies the current base_content build into
-- its own run directory and points the server, the client runtimes and the Unreal run
-- snapshot at that copy. A shared scripts/base_content.dll went stale whenever another
-- session rebuilt base_content between its stage and a launch, and the launch preflight
-- refused the run (E002, E106, E124); a copy that only this run reads cannot go stale, and
-- the build output is never mapped by a running server, so later builds never fail to link.
--
-- Layout: <run>/artifacts/scripts/ holds the script DLL set (M3': base_content.dll and one
-- hero_<id>.dll per hero of hero_dlls.lua) and scripts-manifest.json, which the loaders
-- follow (omoba-core scripting::loader: exactly these files, in order, each digest checked);
-- <run>/artifacts/base_content.json (profile, source, size, SHA-256, modules, set hash) and
-- <run>/artifacts/script-modules.txt (the `module=sha256` lines the set hash is taken of).
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local M={}

M.PROFILES={'debug','release'}
M.ATTEMPTS=3

local function deps_of(deps)
  deps=deps or {}
  local b=require('_bootstrap')
  return {
    path=deps.path or b.lib('path'),
    lfs=deps.lfs or require('lfs'),
    sha256=deps.sha256 or b.lib('hash').sha256,
    json=deps.json or b.lib('json'),
    copy_hashed=deps.copy_hashed or function(params) return require('tools.lua.lib.host').call('copy_hashed',params) end,
    getenv=deps.getenv or os.getenv,
    caller=deps.caller or function() return require('tools.lua.lib.host').call('caller_owned',{}) end,
    owned_alive=deps.owned_alive or b.lib('process').owned_alive,
  }
end

-- Where a launch takes its Rust binaries from: OM_RUST_RUN_BINARIES names one cargo target
-- directory (a session's own CARGO_TARGET_DIR) for every crate; otherwise each crate's own
-- target directory (omb/target, omoba-client-runtime/target, scripts/target). Every launcher
-- and preflight resolves through here, as OM_UE_RUN_BINARIES does for Unreal (E125).
function M.rust_target(root,crate,deps)
  local d=deps_of(deps)
  local env=os.getenv('OM_RUST_RUN_BINARIES')
  if env and env~='' then return d.path.absolute(env,root) end
  return d.path.join(root,crate,'target')
end
function M.rust_binary(root,crate,profile,name,deps)
  return deps_of(deps).path.join(M.rust_target(root,crate,deps),profile,name)
end

local function shared(root) return require('tools.lua.lib.platform').shared_root(root) end

local function stat(d,file)
  local a=d.lfs.attributes(file)
  return a and a.mode=='file' and {size=a.size,modification=a.modification} or nil
end

-- The newest base_content build of either profile: the frontend build makes debug, a
-- release server build makes release, and either is a build of the same sources. PREFERRED
-- wins a tie (the profile this workflow just built).
function M.built_base_content(root,deps,preferred)
  local d=deps_of(deps)
  local best
  for _,profile in ipairs(M.PROFILES) do
    local file=M.rust_binary(root,'scripts',profile,'base_content.dll',d)
    local a=stat(d,file)
    if a and (not best or a.modification>best.modification
      or (a.modification==best.modification and profile==preferred)) then
      best={file=file,profile=profile,size=a.size,modification=a.modification}
    end
  end
  return best
end

local function copy(source_file,destination)
  local input=assert(io.open(source_file,'rb'))
  local output=assert(io.open(destination,'wb'))
  while true do
    local chunk=input:read(4*1024*1024)
    if not chunk then break end
    output:write(chunk)
  end
  input:close();output:close()
end

-- Build freshness (E190). The content marker only proves the catalog data matches; a launch
-- with --no-build from a session target (OM_RUST_RUN_BINARIES) ran a server linked before
-- a gameplay fix landed, and its acceptance run failed on a divergence live had already
-- fixed. cargo writes <target>/<profile>/<name>.d beside every binary it links, listing each
-- source file rustc read (crate sources, include_str! files, generated OUT_DIR sources); a
-- source newer than the binary means cargo would relink it. Returns those sources (newest
-- first), or nil when the binary has no dep-info (not a cargo build, cannot be checked).
-- OMOBA_SOURCES_AS_OF (unix seconds, set by a launcher that starts several role launchers
-- for one match) tolerates sources changed after that moment: the authority was checked
-- when the match started, and a client started minutes later must not be refused because
-- another session landed a change meanwhile (E202). A deleted source is always stale.
-- M.sources_as_of is the same moment set in-process by a launcher that built the binaries itself
-- (run_moba_role_ue, E287): sources changed after its build started do not refuse that build.
-- OMB_DEV_MAP (scripts/map_reload.lua) replaces the compiled maps of a development match by a file, so a
-- map source newer than the binary does not matter there. Every other source is still checked.
M.MAP_SOURCES={['moba_maps.lua']=true,['nobu_map.lua']=true}
function M.is_map_source(file) return M.MAP_SOURCES[file:gsub('\\','/'):match('scripts/lua_data/templates/([^/]+)$') or '']==true end
function M.dep_info_sources(text)
  local body=text:match('^.-: (.-)\r?\n') or text:match('^.-: (.*)$') or ''
  if not body:find('\\ ',1,true) then
    local plain={}
    for file in body:gmatch('[^ ]+') do plain[#plain+1]=file:gsub('^\\\\%?\\','') end
    return plain
  end
  local sources,current={},{}
  local i=1
  while i<=#body do
    local c=body:sub(i,i)
    if c=='\\' and body:sub(i+1,i+1)==' ' then current[#current+1]=' ';i=i+1
    elseif c==' ' then
      if #current>0 then sources[#sources+1]=table.concat(current);current={} end
    else current[#current+1]=c end
    i=i+1
  end
  if #current>0 then sources[#sources+1]=table.concat(current) end
  for index,source_file in ipairs(sources) do sources[index]=source_file:gsub('^\\\\%?\\','') end
  return sources
end
-- A power cut leaves files of the right size and time holding only zero bytes (2026-12-24: 200 dep-infos of the
-- shared release build). Such a dep-info lists no sources and read as "nothing is newer". cargo writes the
-- dep-info again on any build, without compiling when the binary itself is good.
function M.require_intact(binary,dep_info_text)
  local what
  local input=io.open(binary,'rb')
  if input then
    local head=input:read(64) or '';input:close()
    if not head:find('[^%z]') then what=binary end
  end
  if not what and #M.dep_info_sources(dep_info_text:gsub('%z','')..'\n')==0 then what=binary:gsub('%.[^./\\]+$','')..'.d' end
  if what then
    error(('build output is damaged (建置產物損壞，請重建): %s\n%s\n'..
      'Build it again: drop --no-build, or run cargo build with the same CARGO_TARGET_DIR; if that does not write it again, cargo clean -p its crate first.'):format(
      binary,what),0)
  end
end
function M.stale_sources(binary,deps)
  local d=deps_of(deps)
  local built=stat(d,binary)
  local dep_info=binary:gsub('%.[^./\\]+$','')..'.d'
  if not built or not d.path.is_file(dep_info) then return nil end
  local text=d.path.read(dep_info,true)
  M.require_intact(binary,text)
  local stale={}
  local as_of=math.tointeger(tonumber(d.getenv('OMOBA_SOURCES_AS_OF') or '')) or M.sources_as_of
  local dev_map=(d.getenv('OMB_DEV_MAP') or '')~=''
  for _,source_file in ipairs(M.dep_info_sources(text)) do
    local a=stat(d,source_file)
    -- A listed directory (a tracked content root) changes time whenever any file in it is
    -- written; the files rustc actually read are listed one by one.
    -- Relative entries (deps/*.d of a test binary) have no known base and are not checked.
    if d.lfs.attributes(source_file,'mode')=='directory' or dev_map and M.is_map_source(source_file) or not source_file:match('^%a:[/\\]') and not source_file:match('^[/\\]') then
    elseif not a then stale[#stale+1]={file=source_file,missing=true,modification=math.huge}
    elseif a.modification>built.modification and not (as_of and a.modification>as_of) then
      stale[#stale+1]={file=source_file,modification=a.modification}
    end
  end
  table.sort(stale,function(a,b) return a.modification>b.modification end)
  return stale
end
-- Refuses a binary built before one of its sources changed. ROLE names it in the error.
function M.verify_current_build(role,binary,deps)
  local stale=M.stale_sources(binary,deps)
  if not stale or #stale==0 then return end
  local shown={}
  for index=1,math.min(#stale,5) do
    shown[#shown+1]='  '..stale[index].file..(stale[index].missing and ' (deleted)' or '')
  end
  error(('%s was built before %d of its sources changed: %s\n%s\n'..
    'Rebuild it (drop --no-build, or cargo build with the same CARGO_TARGET_DIR); a launch '..
    'would test code that is not the current source.'):format(role,#stale,binary,table.concat(shown,'\n')),0)
end

-- The build a run stages: the PREFERRED profile when its whole DLL set is there and no older than its sources,
-- else the newest of either, as before. The newest alone gave every release match the slower debug DLLs once
-- anyone built debug (W17).
function M.chosen_base_content(root,preferred,modules,deps)
  local d=deps_of(deps)
  -- The DLLs of a set share almost all of their sources: ask for each file once.
  local lfs,known=d.lfs,{}
  d.lfs=setmetatable({attributes=function(file,key)
    if known[file]==nil then known[file]=lfs.attributes(file) or false end
    local a=known[file]
    if key then return a and a[key] or nil end
    return a or nil
  end},{__index=lfs})
  local file=preferred and M.rust_binary(root,'scripts',preferred,'base_content.dll',d)
  local a=file and stat(d,file)
  if a then
    local current=true
    for index,module in ipairs(modules) do
      local stale=M.stale_sources(index==1 and file or d.path.join(d.path.parent(file),module.file),d)
      if not stale or #stale>0 then current=false;break end
    end
    if current then return {file=file,profile=preferred,size=a.size,modification=a.modification,checked=true} end
  end
  d.lfs=lfs
  return M.built_base_content(root,d,preferred)
end

-- Copies the current build into RUN_DIR and returns {scripts_dir, dll, manifest, profile,
-- source, sha256}. A build that relinks the DLL while it is copied is detected (size/time
-- changed) and the copy retried; the digest is of the copy, so it is what this run loads.
-- FROM names another run's staged copy instead: processes of one match on one machine (a
-- split authority and its clients) must load identical content, so a later invocation
-- copies the first one's DLL rather than whatever is newest by then.
function M.stage_base_content(root,run_dir,deps,preferred,from)
  local d=deps_of(deps)
  local modules=(deps and deps.modules) or require('script_dlls').modules()
  local scripts_dir=d.path.join(run_dir,'artifacts','scripts')
  local dll=d.path.join(scripts_dir,'base_content.dll')
  assert(not d.path.exists(dll),'run already has a staged base_content: '..dll)
  d.path.mkdir_p(scripts_dir)
  for _=1,M.ATTEMPTS do
    local built
    if from then
      local a=stat(d,from)
      assert(a,'missing base_content to share: '..from)
      built={file=from,profile='shared',size=a.size,modification=a.modification}
    else
      built=M.chosen_base_content(root,preferred,modules,d)
      assert(built,'no base_content build in scripts/target/{debug,release}; build it before launch')
    end
    -- M3': the whole DLL set comes from the directory of the chosen base_content build (or of
    -- the shared copy), so its heroes are the same build.
    local source_dir=d.path.parent(built.file)
    local sources={}
    for index,module in ipairs(modules) do
      local file=index==1 and built.file or d.path.join(source_dir,module.file)
      local a=stat(d,file)
      assert(a,('missing %s beside %s; build the script DLL set (scripts/script_dlls.lua) before launch'):format(module.file,built.file))
      if not from and not built.checked then M.verify_current_build(module.module,file,d) end
      sources[index]={module=module,file=file,size=a.size,modification=a.modification}
    end
    -- One call for the whole set (lua-host copy_hashed): a helper process per digest made this 15 seconds of the
    -- wait between hero selection and the match.
    local files={}
    for index,item in ipairs(sources) do
      files[index]={from=d.path.absolute(item.file),to=d.path.absolute(d.path.join(scripts_dir,item.module.file))}
    end
    -- Equal content is one file on disk (target/script-store), linked into every run that uses it: a run used to
    -- cost 350 MB. So never write into a staged DLL. The store drops what no run links to after 12 hours.
    local store=d.path.absolute(d.path.join(shared(root),'target','script-store'))
    local copied=d.copy_hashed({files=files,marker=M.MARKER,store=store}).files
    local unchanged=true
    for _,item in ipairs(sources) do
      local after=stat(d,item.file)
      unchanged=unchanged and after and after.size==item.size and after.modification==item.modification
    end
    if unchanged then
      local rows={}
      for index,item in ipairs(sources) do
        rows[#rows+1]={module=item.module.module,file=item.module.file,hero=item.module.hero,source=item.file,
          size=item.size,sha256=copied[index].sha256,
          content_hash=copied[index].marker~=d.json.null and copied[index].marker or nil}
        -- Every script DLL carries its content marker in its manifest (ability_kit::module); one
        -- without it is not a script DLL build of this source (the host would refuse it).
        if not rows[#rows].content_hash and not (deps and deps.modules) then
          error(('%s has no content marker: not a script DLL build of the current source; rebuild the set '..
            '(scripts/script_dlls.lua cargo_args): %s'):format(item.module.file,item.file),0)
        end
      end
      -- The host loads exactly these files in this order and checks each digest
      -- (omoba-core scripting::loader); the set hash is what the lockstep handshake compares.
      local set_file=d.path.join(run_dir,'artifacts','script-modules.txt')
      d.path.write(set_file,require('script_dlls').set_text(rows),true,true) -- binary: LF, as the host hashes it
      local set_hash=d.sha256(set_file):lower()
      d.path.write(d.path.join(scripts_dir,'scripts-manifest.json'),
        d.json.encode({schema_version=1,scope='run-script-modules',set_hash=set_hash,modules=rows}),true)
      local report={schema_version=1,scope='run-base-content',profile=built.profile,source=built.file,
        size=built.size,modification=built.modification,sha256=rows[1].sha256,dll=dll,
        modules=rows,set_hash=set_hash}
      local manifest=d.path.join(run_dir,'artifacts','base_content.json')
      d.path.write(manifest,d.json.encode(report),true)
      report.scripts_dir=scripts_dir;report.manifest=manifest
      return report
    end
    for _,item in ipairs(sources) do os.remove(d.path.join(scripts_dir,item.module.file)) end
  end
  error('the script DLLs kept changing while they were staged for this run; is a build running?',0)
end

-- Executables (E125). A running omobab.exe / omoba-client-runtime.exe locks its file, so
-- another session's cargo build failed (os error 5) or rebuilt only some binaries, and a
-- later launch mixed generations (the bridge rejected the runtime's content hash and the
-- renderer never received a frame). Launches run copies from target/run-bin/<key>/ instead;
-- <key> is derived from the sources' names, sizes and times, so a rebuild yields a new copy
-- and runs already started keep theirs. Old copies are renamed aside before deletion:
-- Windows refuses to rename a directory whose executable is running, so one in use is kept.
-- A launch that waits for the live_match lock has staged its copy but runs nothing from it yet;
-- six newer copies later it was pruned and the launch failed on "missing executable" when its
-- turn came (omfre W7 duo2, 2026-12-24). So every launcher also leaves user-<pid>-<token>.json in
-- the copy it was given, and a copy is kept while a launcher named there is alive. Nothing has to
-- remove the file: a launcher that exited, crashed or was killed no longer counts.
M.KEEP_BINARIES=6

local function fnv(text,h)
  h=h or 0xcbf29ce484222325
  for byte in text:gmatch('.') do h=((h ~ byte:byte())*0x100000001b3)&0xffffffffffffffff end
  return h
end

-- FILES: {{name=..., source=...}, ...}. Returns the key or nil when a source is missing.
function M.binaries_key(files,deps)
  local d=deps_of(deps)
  local h
  for _,file in ipairs(files) do
    local a=stat(d,file.source)
    if not a then return nil end
    h=fnv(file.name..'|'..a.size..'|'..a.modification..'\n',h)
  end
  return ('%016x'):format(h or 0)
end

local function remove_tree(d,dir)
  for name in d.lfs.dir(dir) do
    if name~='.' and name~='..' then
      local entry=d.path.join(dir,name)
      if d.lfs.attributes(entry,'mode')=='directory' then remove_tree(d,entry) else assert(os.remove(entry)) end
    end
  end
  assert(d.lfs.rmdir(dir))
end

-- Whether a launcher that was given the copy in DIR still runs. A record that cannot be read or
-- checked keeps the copy: a leftover costs disk space, a missing one costs a match.
local function in_use(d,dir)
  for name in d.lfs.dir(dir) do
    if name:match('^user%-.+%.json$') then
      local ok,alive=pcall(function() return d.owned_alive(d.json.decode(d.path.read(d.path.join(dir,name)))) end)
      if not ok or alive then return true end
    end
  end
  return false
end

-- Records this launcher as a user of the copy in DIR. False when the copy was pruned meanwhile.
local function claim(d,dir)
  local me=d.caller()
  -- io.open, not path.write: that would recreate a pruned directory without its executables.
  local file=io.open(d.path.join(dir,('user-%d-%s.json'):format(me.pid,tostring(me.creation_token))),'wb')
  if not file then return false end
  local written=file:write(d.json.encode(me))
  return file:close() and written and d.path.is_file(d.path.join(dir,'ready.txt'))
end

local function prune_binaries(d,base,current)
  local ready={}
  for name in d.lfs.dir(base) do
    local dir=d.path.join(base,name)
    if name~='.' and name~='..' and name~=current and d.path.is_directory(dir) then
      local marker=d.path.join(dir,'ready.txt')
      if name:match('^%x+$') and d.path.is_file(marker) then
        ready[#ready+1]={dir=dir,time=d.lfs.attributes(marker,'modification')}
      elseif not name:match('^%x+$') and os.time()-(d.lfs.attributes(dir,'modification') or 0)>3600 then
        ready[#ready+1]={dir=dir,time=0,stale=true}
      end
    end
  end
  table.sort(ready,function(a,b) return a.time>b.time end)
  for index,item in ipairs(ready) do
    if (item.stale or index>=M.KEEP_BINARIES) and not in_use(d,item.dir) then
      local target=item.dir:match('%.trash%-') and item.dir or item.dir..'.trash-'..os.time()
      if target==item.dir or os.rename(item.dir,target) then
        -- A launcher may have claimed the copy between the check and the rename: give it back.
        if not (target~=item.dir and in_use(d,target) and os.rename(target,item.dir)) then pcall(remove_tree,d,target) end
      end
    end
  end
end

-- Returns {dir, key, files={name=copy}}; the copies keep their names (logs and process
-- listings stay readable) and their times.
function M.stage_binaries(root,files,deps)
  local d=deps_of(deps)
  local base=d.path.join(shared(root),'target','run-bin')
  for _,file in ipairs(files) do
    if stat(d,file.source) then M.verify_current_build(file.name,file.source,d) end
  end
  d.path.mkdir_p(base)
  for attempt=1,M.ATTEMPTS do
    local key=M.binaries_key(files,d)
    if not key then
      for _,file in ipairs(files) do assert(stat(d,file.source),'missing executable: '..file.source) end
    end
    local dir=d.path.join(base,key)
    local result={dir=dir,key=key,files={}}
    for _,file in ipairs(files) do result.files[file.name]=d.path.join(dir,file.name) end
    local marker=d.path.join(dir,'ready.txt')
    if d.path.is_file(marker) and claim(d,dir) then
      local now=os.time();d.lfs.touch(marker,now,now) -- most recently used is pruned last
      prune_binaries(d,base,key)
      return result
    end
    local staging=dir..'.partial-'..os.time()..'-'..math.random(0,999999)
    d.path.mkdir_p(staging)
    for _,file in ipairs(files) do
      local copy_path=d.path.join(staging,file.name)
      copy(file.source,copy_path)
      local modified=d.lfs.attributes(file.source,'modification')
      d.lfs.touch(copy_path,modified,modified)
    end
    if M.binaries_key(files,d)==key then
      d.path.write(d.path.join(staging,'ready.txt'),key..'\n',true)
      if (os.rename(staging,dir) or d.path.is_file(marker)) and claim(d,dir) then
        if d.path.is_directory(staging) then remove_tree(d,staging) end
        prune_binaries(d,base,key)
        return result
      end
    end
    if d.path.is_directory(staging) then remove_tree(d,staging) end
  end
  error('executables kept changing while they were staged for this run; is a build running?',0)
end

-- The content catalog hash a built server, runtime or bridge carries (CONTENT_CATALOG_MARKER,
-- E125), or nil for a binary built before the marker existed.
M.MARKER='OM_CONTENT_CATALOG_DATA_HASH='
function M.content_hash(file)
  local input=assert(io.open(file,'rb'))
  local tail=''
  while true do
    local chunk=input:read(4*1024*1024)
    if not chunk then break end
    local text=tail..chunk
    local hash=text:match(M.MARKER..'(%x+);')
    if hash then input:close();return hash:lower() end
    tail=text:sub(-(#M.MARKER+80))
  end
  input:close()
  return nil
end

-- Refuses a launch whose binaries carry different content: the renderer's bridge rejects a
-- runtime whose content hash differs from its own and then shows no frame at all. ROLES is
-- {{role=..., file=...}, ...}; EXPECTED is the authority's catalog content hash. A binary
-- without a marker (built before E125) cannot be checked and is reported, not refused.
function M.verify_content(roles,expected,log)
  log=log or print
  local seen={}
  for _,item in ipairs(roles) do
    local hash=M.content_hash(item.file)
    if hash then seen[#seen+1]=item.role..'='..hash..' ('..item.file..')'
    else log('[run-artifacts] '..item.role..' has no content marker (built before E125); rebuild it to have it checked: '..item.file) end
    item.hash=hash
  end
  for _,item in ipairs(roles) do
    if item.hash and item.hash~=expected:lower() then
      error(('launch binaries carry different content: authority content=%s, %s\n'..
        'Rebuild the stale one (the renderer would reject the runtime and show no frame).'):format(
        expected,table.concat(seen,', ')),0)
    end
  end
  return roles
end

-- The commit of the rustc that built BINARY: panic locations of the standard library carry its path,
-- /rustc/<40 hex digits>/library/... nil when there is none.
function M.compiler(file)
  local input=io.open(file,'rb')
  if not input then return nil end
  local tail=''
  while true do
    local chunk=input:read(1024*1024)
    if not chunk then input:close();return nil end
    local text=tail..chunk
    for hash in text:gmatch('[/\\]rustc[/\\](%x+)[/\\]') do
      if #hash==40 then input:close();return hash end
    end
    tail=text:sub(-64)
  end
end

-- Refuses a launch whose binaries come from different compilers. abi_stable needs one rustc for the host and the
-- script DLLs, and a toolchain change alters neither the content hash nor any source file, so --no-build could still
-- pair new script DLLs with an old bridge (W17, after 1.95.0 -> 1.100.1). A file without a trace is not judged.
function M.verify_compiler(roles)
  local first
  for _,item in ipairs(roles) do
    local hash=M.compiler(item.file)
    first=first or hash and {hash=hash,item=item}
    if hash and hash~=first.hash then
      error(('launch binaries were built by different Rust compilers: %s=%s (%s), %s=%s (%s)\n'..
        'Rebuild the older one with the toolchain of rust-toolchain.toml (drop --no-build).'):format(
        first.item.role,first.hash:sub(1,9),first.item.file,item.role,hash:sub(1,9),item.file),0)
    end
  end
end

return M
