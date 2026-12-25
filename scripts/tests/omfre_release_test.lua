local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local package_=require('omfre_release')
local b=require('_bootstrap')
local path=b.lib('path')

assert(package_.options({'--no-build','--output','x'}).output=='x')
assert(package_.options({'--no-pack'}).no_pack)
assert(not pcall(package_.options,{'--config','Shipping'}))
assert(not pcall(package_.options,{'--output'}))
assert(package_.options({'--version','0.1.9'}).version=='0.1.9')
assert(package_.options({'--version','0.1.9','--integration','12'}).version=='0.1.9-整合12')
for _,bad in ipairs{{'--version'},{'--version','v18'},{'--integration','1'},{'--version','0.1.9','--integration','x'},{'--version','0.1.9-x1'},{'--version','0.1.9','--no-build'}} do assert(not pcall(package_.options,bad)) end

-- 列出每個檔案，缺的必要檔案逐一指名。
local folder=path.join(b.root,'target','tests','omfre-package-'..os.time())
path.mkdir_p(path.join(folder,'scripts'))
for _,name in ipairs{'om-client.exe','omoba-client-runtime.exe','scripts/base_content.dll'} do path.write(path.join(folder,name),name) end
local modules={{file='base_content.dll'},{file='hero_x.dll'}}
local files,missing=package_.inspect(folder,modules,function() return 'AB' end)
assert(#files==3 and files[1].path=='om-client.exe' and files[1].size==13 and files[1].sha256=='ab')
assert(table.concat(missing,',')=='omfre-windows.omp,scripts/scripts-manifest.json,Licenses/NotoSansCJK-LICENSE.txt,Licenses/THIRD-PARTY-LICENSES.txt,Licenses/licenses.json,scripts/hero_x.dll',table.concat(missing,','))
path.mkdir_p(path.join(folder,'Licenses'))
for _,name in ipairs{'Licenses/NotoSansCJK-LICENSE.txt','Licenses/THIRD-PARTY-LICENSES.txt','Licenses/licenses.json','omfre-windows.omp','scripts/scripts-manifest.json','scripts/hero_x.dll'} do path.write(path.join(folder,name),'x') end
assert(#select(2,package_.inspect(folder,modules,function() return 'a' end))==0)
-- 模組清單拿掉來源路徑，其他欄位不動。
local json=b.lib('json')
local list=path.join(folder,'list.json')
path.write(list,json.encode({modules={{module='base_content',file='base_content.dll',sha256='ab',content_hash='cd',source='D:\\x\\base_content.dll'}}}))
package_.strip_sources(list)
local row=json.read(list).modules[1]
assert(row.source==nil and row.module=='base_content' and row.file=='base_content.dll' and row.sha256=='ab' and row.content_hash=='cd')
-- 遊戲版本的內容身分要和用戶端一致。
assert(package_.game_version('14:7902f1a5\r\n','7902f1a5f2f6ad17')=='14:7902f1a5')
assert(not pcall(package_.game_version,'14:0000f1a5','7902f1a5f2f6ad17'))
assert(not pcall(package_.game_version,'usage','7902f1a5f2f6ad17'))
print('omfre_release_test ok')
