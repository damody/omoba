-- 工作目錄改了材質、多了沒提交的檔，取出來的仍是那個提交的內容。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/../?.lua;'..package.path
local b=require('_bootstrap')
local path,process,json=b.lib('path'),b.lib('process'),b.lib('json')
local M=require('omfre_pack_sources')
local root=b.root..'/target/tests/pack-sources-'..os.time()..'-'..math.random(1e6)
local repo,out,dir=root..'/repo',root..'/out','crates/om-world/materials'
local function git(...) return process.run('git',{'-c','user.name=t','-c','user.email=t@t','-c','core.autocrlf=false','-c','commit.gpgsign=false','-C',repo,...}).stdout end
local function write(name,text) path.write(repo..'/'..dir..'/'..name,text,true,true) end
local function read(name) return path.read(out..'/'..dir..'/'..name,true) end
path.mkdir_p(repo..'/'..dir);git('init','-q')
write('a.dss','old\n');write('gone.dss','x\n');git('add','.');git('commit','-qm','1')
local first=git('rev-parse','HEAD'):match('%x+')
write('a.dss','half-done\n');write('new.dss','not committed\n')
local folder,commit=M.take(repo,first,dir,out)
assert(commit==first and read('a.dss')=='old\n' and read('gone.dss')=='x\n' and not path.exists(folder..'/new.dss'))
assert(path.read(repo..'/'..dir..'/a.dss',true)=='half-done\n','不能動到工作目錄')
-- 資料夾裡被改過的會改回來；下一個提交刪掉的檔不會留著。
path.write(folder..'/a.dss','tampered\n',true,true);M.take(repo,first,dir,out);assert(read('a.dss')=='old\n')
os.remove(repo..'/'..dir..'/gone.dss');git('add','.');git('commit','-qm','2')
M.take(repo,'HEAD',dir,out)
assert(read('a.dss')=='half-done\n' and read('new.dss')=='not committed\n' and not path.exists(folder..'/gone.dss'))
assert(git('status','--porcelain')=='','倉庫自己的 index 沒被動到')
assert(not pcall(M.take,repo,'HEAD','no/such/folder',out))
assert(not pcall(M.take,repo,'HEAD',dir,repo),'不能寫回倉庫')
-- 報告。
path.write(root..'/r.json','{\n  "failures": [],\n  "n": 1\n}\n',true,true)
M.note(root..'/r.json',{client=first})
local text=path.read(root..'/r.json',true)
assert(json.read(root..'/r.json').source_commits.client==first and text:find('"failures": []',1,true))
assert(not pcall(M.note,root..'/r.json',{client='HEAD'}))
print('omfre_pack_sources_test ok')
