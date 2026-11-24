-- What an add-to-game run may leave changed in omfue, and putting back the rest (巡檢 2026-11-24).
--
-- The commandlet re-saves every clip in the hero's AddedClipsV1 folder and re-imports library clips whose bake is newer,
-- so a run changes more than the clips it delivers. The import wrappers each put the rest back with git checkout, from a
-- list of changed files taken before they held the import lock: 18:17 katana2h's put back 佐佐木組's 夢霧 import of
-- 18:06, not yet committed, as if its own by-product. Here the list is taken inside add-to-game, after the locks, and only
-- this run's paths are touched: the hero's folder and the library files of its --clips.
--   scope(hero, clips)            -> omfue-relative paths the run may change
--   dirty(repo, paths)            -> {path=status} of those paths changed against git (git status --porcelain)
--   settle(repo, before, after, deliver) -> restored, kept, left: changes the run made put back with git checkout,
--     except deliver's paths; a path already changed before the run (someone else's) or new and untracked is left alone.
local M={}
local b=require('_bootstrap')
local r=b.lib('process')

local ADDED='Content/Omoba/Characters/AddedClipsV1'

function M.scope(hero,clips)
  local paths={ADDED..'/'..hero}
  for _,clip in ipairs(clips)do paths[#paths+1]=ADDED..'/library/'..clip..'.uasset' end
  return paths
end

-- The paths a run delivers: the hero's clip and its library import, for each clip it delivers.
function M.deliver_paths(hero,clips)
  local set={}
  for _,clip in ipairs(clips)do
    set[ADDED..'/'..hero..'/'..hero..'_'..clip..'.uasset']=true
    set[ADDED..'/library/'..clip..'.uasset']=true
  end
  return set
end

local function git(repo,args,label)
  local result=r.run('git',args,{cwd=repo,check=false})
  assert(result.exit_code==0,(label or 'git '..args[1])..' failed ('..result.exit_code..'): '..tostring(result.stderr))
  return result.stdout or ''
end

function M.dirty(repo,paths)
  -- --no-optional-locks: a status never takes the shared index's lock (other sessions commit in omfue meanwhile).
  local args={'--no-optional-locks','-c','core.quotepath=false','status','--porcelain=v1','-z','--untracked-files=all','--'}
  for _,path in ipairs(paths)do args[#args+1]=path end
  local out,set=git(repo,args,'git status'),{}
  local i=1
  while i<=#out do
    local z=out:find('\0',i,true) or #out+1
    local entry=out:sub(i,z-1);i=z+1
    if #entry>3 then
      local code,path=entry:sub(1,2),entry:sub(4)
      set[path]=code
      -- A rename carries its source as the next field: skip it.
      if code:find('[RC]')then local z2=out:find('\0',i,true) or #out+1;i=z2+1 end
    end
  end
  return set
end

function M.settle(repo,before,after,deliver)
  local restored,kept,left={}, {}, {}
  local names={};for path in pairs(after)do names[#names+1]=path end;table.sort(names)
  for _,path in ipairs(names)do
    local code=after[path]
    if deliver[path]then kept[#kept+1]=path
    elseif before[path]then left[#left+1]=path..' (changed before this run: not ours)'
    elseif code=='??'then left[#left+1]=path..' (new, untracked: not put back)'
    else git(repo,{'checkout','--',path},'git checkout -- '..path);restored[#restored+1]=path end
  end
  return restored,kept,left
end

-- Which bake a library import came from (巡檢 2026-11-24). The commandlet reuses library/<clip>.uasset by name, and
-- add-to-game dropped it only when the bake's time was newer than the uasset's: 18:17 a git checkout put back an older
-- library/Fh_SasakiKojiro_DreamMist.uasset with a new file time, the 18:19 import kept it, and omfue 01b43eb8 came out
-- the old motion with the new weapon aim. Now each import records the baked fbx's and the imported uasset's SHA-256
-- (<work>/library_src/<clip>.json), and the next run drops the uasset unless both still match.
--   library_stale(record_file, fbx, uasset, sha) -> nil (keep it), or why it is to be imported again
--   record_library(record_file, fbx, uasset, sha)
-- SHA is a function file -> hex digest (tools/lua/lib/hash.lua sha256).
local p=b.lib('path')
local j=b.lib('json')

function M.library_stale(record_file,fbx,uasset,sha)
  if not p.is_file(uasset)then return nil end
  local ok,rec=pcall(function()return p.is_file(record_file)and j.read(record_file)or nil end)
  if not(ok and type(rec)=='table')then return 'no record of the bake it came from' end
  if rec.fbx_sha256~=sha(fbx)then return 'the bake changed since it was imported' end
  if rec.uasset_sha256~=sha(uasset)then return 'the library file is not the one imported then (put back or replaced)' end
  return nil
end

function M.record_library(record_file,fbx,uasset,sha)
  p.mkdir_p(p.parent(record_file))
  j.write(record_file,{fbx=fbx,fbx_sha256=sha(fbx),uasset=uasset,uasset_sha256=sha(uasset),at=os.time()},true)
end

return M
