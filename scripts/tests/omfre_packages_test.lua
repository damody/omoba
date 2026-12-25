local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local packages=require('omfre_packages')
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local root=path.join(b.root,'target','tests','omfre-packages-'..os.time()..'-'..math.random(0,99999))
local function made(name,id,text,missing)
  local folder=path.mkdir_p(path.join(root,name))
  path.write(path.join(folder,'omfre-windows.omp'),text,true)
  path.write(path.join(folder,'omfre-windows.report.json'),json.encode({content_id=id,failures={},missing_references=missing or {},missing_in_export={}}),true)
  return folder
end
local fixed=path.join(packages.folder(root),'omfre-windows.omp')
path.write(fixed,'very old')
assert(packages.current(root,'windows')==nil)
local day=24*3600
local first=packages.publish(root,made('a',('a'):rep(64),'one'),'windows',1000)
assert(first.id==('a'):rep(12) and path.read(first.file)=='one' and path.read(fixed)=='one')
-- 換新版後，先前拿到的版本照樣讀得到原來的內容；重打來源資料夾也不影響已發佈的。
local second=packages.publish(root,made('a',('b'):rep(64),'two'),'windows',1000)
assert(second.at==1001 and packages.current(root,'windows').name==second.name)
assert(path.read(first.file)=='one' and path.read(second.file)=='two' and path.read(fixed)=='two')
-- 有程式開著固定檔名、換不掉時，現用版仍然換好。
do
  local held=io.open(fixed,'rb')
  local third,why=packages.publish(root,made('c',('c'):rep(64),'three'),'windows',2000)
  assert(why and packages.current(root,'windows').name==third.name and path.read(fixed)=='two')
  held:close()
end
-- 缺東西的不能設成現用。
assert(not pcall(packages.publish,root,made('bad',('d'):rep(64),'x',{'缺'}),'windows',3000))
assert(packages.current(root,'windows').id==('c'):rep(12))
-- 清舊的：只留 3 份，12 小時內的都留。
do
  local same=packages.publish(root,made('c2',('c'):rep(64),'three'),'windows',2500)
  assert(same.at==2000 and path.read(fixed)=='three' and #packages.versions(root,'windows')==3)
end
packages.publish(root,made('e',('e'):rep(64),'four'),'windows',10*3600)
assert(#packages.versions(root,'windows')==4)
packages.publish(root,made('f',('f'):rep(64),'five'),'windows',4*day)
assert(not path.exists(path.join(path.parent(first.dir),'.old-'..first.name)))
assert(#packages.versions(root,'windows')==3 and not path.exists(first.file) and path.read(fixed)=='five')
-- 家紋檔：不在、和說明寫的不同、說明沒寫，都不打包。
do
  local crests=path.mkdir_p(path.join(root,'crests'))
  local sum=b.lib('hash')
  path.write(path.join(crests,'README.md'),'沒寫')
  assert(not pcall(packages.verify_crests,crests))
  path.write(path.join(crests,'crests.bin'),'new',true)
  assert(not pcall(packages.verify_crests,crests))
  local right=sum.sha256(path.join(crests,'crests.bin')):lower()
  path.write(path.join(crests,'README.md'),'SHA-256 `'..right..'`（說明）',true)
  assert(packages.verify_crests(crests)==right)
  path.write(path.join(crests,'crests.bin'),'old',true)
  assert(not pcall(packages.verify_crests,crests))
end
print('omfre_packages_test ok')
