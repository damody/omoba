-- M3' ② hero_hot_reload.lua: request file, generations and the authority's answer (no build,
-- no server: the answer is written by a fake sleep, as the authority would between ticks).
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local reload=require('hero_hot_reload')
local root=path.join(b.root,'target','hero-hot-reload-test-'..os.time()..'-'..math.random(0,999999))
local run=path.join(root,'run')
local function fixture()
  path.mkdir_p(path.join(run,'artifacts','scripts'))
  path.write(path.join(run,'artifacts','scripts','scripts-manifest.json'),'{}',true)
  local target=path.join(root,'cargo')
  path.mkdir_p(path.join(target,reload.PROFILE))
  path.write(path.join(target,reload.PROFILE,'hero_a02.dll'),'fake dll',true,true)
  path.write(path.join(target,reload.PROFILE,'hero_b29.dll'),'other dll',true,true)
  return target
end
local target=fixture()
assert(reload.row('inahime').module=='hero_a02')
assert(not pcall(reload.row,'not_a_hero'))
local hot=path.join(run,'artifacts',reload.HOT_DIR)
assert(reload.next_generation(hot,'hero_a02')==1)
local options=reload.options({'--hero','inahime','--run',run,'--no-build','--target-dir',target,'--timeout','5'})
local logs={}
local function answer(ok,module,hero)
  if not module then module,hero='hero_a02','inahime' end
  return function()
    for name in require('lfs').dir(hot) do
      local stem,generation=name:match('^(request%-'..module..'%-(%d+))%.json$')
      if stem and not path.is_file(path.join(hot,stem..'.result.json')) then
        local request=json.decode(path.read(path.join(hot,name)))
        assert(request.module==module and request.hero==hero and #request.sha256==64)
        assert(request.generation==tonumber(generation))
        assert(path.is_file(request.file) and request.file:match(module..'%.'..generation..'%.dll$'))
        path.write(path.join(hot,stem..'.result.json'),
          ok and json.encode({ok=true,tick=90}) or json.encode({ok=false,error='identity changed'}),true)
      end
    end
  end
end
local result=reload.run(options,{sleep_ms=answer(true),log=function(line) logs[#logs+1]=line end})
assert(result.ok and result.tick==90)
assert(reload.next_generation(hot,'hero_a02')==2,'each request gets a new DLL name')
local ok,message=pcall(reload.run,options,{sleep_ms=answer(false),log=function() end})
assert(not ok and tostring(message):find('identity changed',1,true),'a refusal is an error')
assert(reload.next_generation(hot,'hero_a02')==3)
local first=json.decode(path.read(path.join(hot,'request-hero_a02-1.result.json')))
assert(first.ok and first.tick==90 and first.module=='hero_a02' and first.generation==1)
assert(first.timings_ms.copy>=0 and first.timings_ms.apply>=0 and first.timings_ms.total>=first.timings_ms.copy)

-- A second hero in the same match starts at generation 1 too, and must not read the first's answer.
local second=reload.options({'--hero','murakami_yoshikiyo','--run',run,'--no-build','--target-dir',target,'--timeout','5'})
local other=reload.run(second,{sleep_ms=answer(true,'hero_b29','murakami_yoshikiyo'),log=function() end})
assert(other.ok and other.module=='hero_b29' and other.generation==1)
for _,name in ipairs{'hero_a02.1.dll','hero_a02.2.dll','hero_b29.1.dll'} do
  assert(path.is_file(path.join(hot,name)),'swapped DLLs stay for a replay: '..name)
end

-- --items: the shop items' DLL, with the reminder that equipped items keep what they did.
path.write(path.join(target,reload.PROFILE,'items.dll'),'items dll',true,true)
assert(not pcall(reload.options,{'--run',run}) and not pcall(reload.options,{'--hero','inahime','--items','--run',run}))
local said={}
local items=reload.run(reload.options({'--items','--run',run,'--no-build','--target-dir',target,'--timeout','5'}),
  {sleep_ms=answer(true,'items',nil),log=function(line) said[#said+1]=line end})
assert(items.ok and items.module=='items' and said[#said]:find(reload.ITEMS_NOTE,1,true))
for _,line in ipairs(logs) do assert(not line:find(reload.ITEMS_NOTE,1,true),'a hero needs no such note') end
for _,dir in ipairs(reload.watched_dirs(reload.target({items=true}),b.root)) do assert(path.is_directory(dir),dir) end

-- --watch: one swap per save, a failed build does not stop it, the end of the match does.
assert(not pcall(reload.options,{'--hero','inahime','--run',run,'--watch','--no-build'}))
local sources=path.join(root,'sources')
local document=path.join(sources,'v3.lua')
path.write(document,'return 1',true)
path.write(path.join(sources,'notes.md'),'x',true)
local watched=reload.options({'--hero','inahime','--run',run,'--watch','--target-dir',target,'--timeout','5'})
local builds,looks=0,0
local apply=answer(true)
local swaps=reload.watch(watched,{dirs={sources},log=function(line) logs[#logs+1]=line end,
  run=function(exe,args,opts)
    assert(exe=='cargo' and args[5]=='hero_a02' and opts.env.CARGO_TARGET_DIR==target)
    builds=builds+1
    return {exit_code=builds==2 and 101 or 0,stderr='broken'}
  end,
  sleep_ms=function(ms)
    apply()
    if ms~=reload.WATCH_MS then return end
    looks=looks+1
    if looks==2 then path.write(document,'return 2',true)
    elseif looks==4 then path.write(document,'return',true)
    elseif looks==6 then path.write(path.join(sources,'notes.md'),'y',true)
    elseif looks==8 then path.write(document,'return 3',true)
    elseif looks==10 then path.write(path.join(run,'lifecycle.json'),'{}',true) end
  end})
assert(builds==3 and swaps==2,'three saves, one of them broken')
assert(table.concat(logs,'\n'):find('broken',1,true),'a failed build is printed')

-- Without --run: the one match started with --script-hot-reload. Seats started apart keep the
-- authority's plan in <run>/server.
local function match(name,hot,inside)
  local dir=path.join(root,'matches',name)
  local at=inside and path.join(dir,inside) or dir
  path.mkdir_p(path.join(at,'artifacts','scripts'))
  path.write(path.join(at,'artifacts','scripts','scripts-manifest.json'),'{}',true)
  path.write(path.join(at,'launch-plan.json'),json.encode({server={env={OMB_SCRIPT_HOT_DIR=hot and 'x' or nil,A='1'}}}),true)
  return {owner={run=dir,port=42000,acquired=1}},at
end
local fixed=match('fixed',false)
local split,split_dir=match('split',true,'server')
local playing={fixed}
local deps={matches=function() return playing end,log=function() end}
local auto=reload.options({'--hero','inahime','--no-build','--target-dir',target,'--timeout','5'})
local function code_of(fn,...)
  local ok,problem=pcall(fn,...)
  assert(not ok and type(problem)=='table' and tostring(problem)==problem.message)
  return problem.code
end
assert(code_of(reload.run,auto,deps)=='no_match')
playing={fixed,split}
hot=path.join(split_dir,'artifacts',reload.HOT_DIR)
deps.sleep_ms=answer(true)
assert(reload.run(auto,deps).run==split_dir)
local rows=reload.matches(deps)
assert(#rows==2 and not rows[1].hot and #rows[1].swaps==0 and rows[2].hot)
assert(#rows[2].swaps==1 and rows[2].swaps[1].tick==90 and rows[2].swaps[1].module=='hero_a02')
playing={split,(match('second',true))}
assert(code_of(reload.run,auto,deps)=='several_matches')
path.write(path.join(split_dir,'lifecycle.json'),'{}',true)
assert(reload.only_match(deps):find('second',1,true),'a match that ended takes no more swaps')
assert(code_of(reload.run,reload.options({'--hero','nobody'}),deps)=='not_found')
-- Ended while the DLL was being built: said at once, not after the timeout.
local late=reload.options({'--hero','inahime','--run',split_dir,'--no-build','--target-dir',target,'--timeout','5'})
assert(code_of(reload.run,late,{log=deps.log,sleep_ms=function() error('waited') end})=='no_match')
assert(code_of(reload.run,reload.options({'--hero','inahime','--target-dir',target}),{matches=deps.matches,log=deps.log,
  run=function() return {exit_code=101,stderr='broken'} end})=='build_failed')
assert(not pcall(reload.options,{'--status','--items'}) and not pcall(reload.options,{'--items','--watch','--json'}))

print('hero_hot_reload: 7 groups passed (fake build output and authority answer)')
