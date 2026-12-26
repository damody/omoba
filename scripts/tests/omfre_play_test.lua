-- 試玩入口（omfre_play.lua）：參數、挑發佈包、挑連接埠、給玩家看的說明。不開任何程序。
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local play=require('omfre_play')
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')

local options=play.options({'--package','x','--old-hud','--now'})
assert(options.package=='x' and options.old_hud and options.now and not options.check)
for _,wrong in ipairs{{'--what'},{'--package'}} do
  local ok,why=pcall(play.options,wrong)
  assert(not ok and why:find('怎麼辦',1,true),'錯誤要說怎麼辦')
end

assert(play.options({'--version','0.1.8'}).version=='0.1.8' and play.options({'--keep','--package','x','--build','y'}).build=='y')
assert(not pcall(play.options,{'--keep'}) and not pcall(play.options,{'--package','x','--version','1'}))

-- 只挑名單上通過驗收的，不看資料夾；可以退回指定的版本。
local root=path.join(b.root,'target','tests','omfre-play-'..os.time()..'-'..math.random(0,99999))
local function make(name,content,version,skip)
  local game=path.join(root,name,'Windows')
  path.mkdir_p(path.join(game,'scripts'))
  local modules={{module='base_content',file='base_content.dll',content_hash=content},{module='hero_x',file='hero_x.dll',hero='someone',content_hash=content}}
  for _,file in ipairs(play.NEEDED) do if file~=skip then path.write(path.join(game,file),json.encode({modules=modules})) end end
  for _,module in ipairs(modules) do path.write(path.join(game,'scripts',module.file),module.file) end
  -- 包裡的小程式真的會載入它，要用真的檔。
  path.write(path.join(game,'vcruntime140.dll'),path.read((os.getenv('SystemRoot') or 'C:/Windows')..'/System32/vcruntime140.dll',true),true,true)
  path.write(path.join(root,name,'package-report.json'),json.encode({game_version=version}))
end
local function passed(rows) path.write(path.join(root,'passed.json'),json.encode({versions=rows}),true) end
local ok,why=pcall(play.choose,root)
assert(not ok and why:find('讀不到通過驗收',1,true) and why:find('怎麼辦',1,true))
make('900-1','aa','14:aa')
make('1000-2','bb','15:bb')
make('1001-1','cc','15:cc')
make('1002-1','aa',nil,'om-client.exe')
passed{{name='0.1.7',package='900-1'},{name='0.1.8',package='1000-2'}}
assert(play.choose(root).name=='0.1.8' and play.choose(root).folder==path.join(root,'1000-2'),'最新的那個沒通過，不會挑到')
assert(play.choose(root,'0.1.7').version=='14:aa')
ok,why=pcall(play.choose,root,'0.1.6')
assert(not ok and why:find('0.1.8、0.1.7',1,true),why)
passed{{name='0.1.8',package='900-1'},{name='0.1.9-整合1',package='1000-2'}}
assert(play.choose(root,'1000-2').name=='0.1.9-整合1' and play.choose(root,'0.1.9-整合1').name=='0.1.9-整合1')
ok,why=pcall(play.choose,root,'0.1.9-\221\227\166X1')
assert(not ok and why:find('0.1.9-整合1（打 1000-2）、0.1.8。',1,true) and not why:find('\221\227',1,true),why)
passed{{name='壞的',package='1002-1'}}
ok,why=pcall(play.choose,root)
assert(not ok and why:find('om-client.exe',1,true))
local old=play.package(path.join(root,'900-1'))
assert(play.fits(old,'14:aa') and not play.fits(old,'15:aa'))
assert(play.package(path.join(root,'900-1','Windows')).content=='aa','直接給 Windows 資料夾也可以')

-- 包自己帶的對局服務：帶著包自己的模組清單；內容不同或不完整的不算。
assert(play.host(old)==nil)
local files={}
for _,name in ipairs(play.HOST_FILES) do files[name]=path.join(root,name);path.write(files[name],name) end
play.keep_host(old,'14:aa',files)
play.keep_host(old,'14:aa',files) -- 可以重做
local kept=play.host(old)
assert(kept.version=='14:aa' and path.read(path.join(kept.folder,'release','base_content.dll'))=='base_content.dll')
local set=require('script_dlls').modules(kept.folder)
assert(#set==3 and set[3].file=='hero_x.dll' and set[3].hero=='someone','模組清單來自包')

-- 開局用的檔也在包裡；少了、被改過都會說是哪一個。帳號、評分、名字清單不在裡面。
local launch=require('match_launch_files')
assert(launch.has(kept.folder) and #launch.problems(kept.folder)==0,table.concat(launch.problems(kept.folder),'\n'))
local record=path.read(path.join(kept.folder,'launch','launch-files.json'))
for _,name in ipairs{'launch/scripts/matched_match.lua','launch/scripts/lua_data/moba_role_match.json','launch/omb/game.toml','launch/tools/lua/lua.exe','release/omobab.exe','scripts/hero_dlls.lua'} do
  assert(record:find('"'..name..'"',1,true) or record:find('"'..name:gsub('/','\\/')..'"',1,true),name)
end
assert(not record:find('run%-local') and not record:find('accounts') and not record:find('blocked'))
play.intact(old)
local script=path.join(kept.folder,'launch','scripts','matched_match.lua')
local good=path.read(script,true)
path.write(script,good..' ',true,true)
ok,why=pcall(play.intact,old)
assert(not ok and why:find('內容不符 launch/scripts/matched_match.lua',1,true) and why:find('怎麼辦',1,true),why)
os.remove(script)
ok,why=pcall(play.intact,old,'launch/')
assert(not ok and why:find('少了 launch/scripts/matched_match.lua',1,true),why)
path.write(script,good,true,true)
path.write(path.join(kept.folder,'release','base_content.dll'),'別的',true)
play.intact(old,'launch/')
assert(not pcall(play.intact,old))
path.write(path.join(kept.folder,'release','base_content.dll'),'base_content.dll',true)
old.content='zz'
assert(play.host(old)==nil)
old.content='aa'
os.remove(path.join(root,'passed.json'))
ok,why=pcall(play.choose,root)
assert(not ok and why:find('--package omfre\\target\\release-pkg\\900-1\n',1,true) and why:find('--version',1,true),why)
os.remove(path.join(kept.folder,'release','omobab.exe'))
assert(play.host(old)==nil)

assert(play.free_port({tcp={[5]=true,[6]=true}},5,3)==7)
assert(play.server_address('埠 50061 被別的程式占用，改用 50062\nERPS test server: https://127.0.0.1:50062\n')=='https://127.0.0.1:50062')
assert(not pcall(play.server_address,''))
ok,why=pcall(play.free_port,{tcp={[5]=true}},5,1)
assert(not ok and why:find('占用',1,true) and why:find('怎麼辦',1,true))

local line=table.concat(play.game_args{server='https://127.0.0.1:1',root='r',log='l'},' ')
assert(line=='-om-lobby -om-match-server=https://127.0.0.1:1 -om-match-root=r -om-log=l -om-hud-new',line)
assert(not table.concat(play.game_args{server='s',root='r',log='l',old_hud=true},' '):find('hud',1,true))

assert(play.options({'--demo'}).demo and not play.options({}).demo and not pcall(play.options,{'--keep','--demo','--package','x'}))
local ten=play.demo_heroes(assert(loadfile(path.join(b.root,'scripts/lua_data/moba_role_match.lua')))())
assert(#ten==10 and ten[1]=='murakami_yoshikiyo',table.concat(ten,','))

assert(not play.busy({},{},{}):find('正忙',1,true))
local busy=play.busy({1,2},{1},{})
assert(busy:find('2 個大型建置在跑、1 個在排',1,true) and busy:find('正忙',1,true))
assert(play.playing({{owner={run='D:\\X\\runs\\match-1\\run'}}},'d:/x/runs') and not play.playing({{owner={run='D:/x/runs2/a'}},{owner={}}},'D:/x/runs'))
b.lib('process').run('cmd',{'/c','rd','/s','/q',(root:gsub('/','\\'))})
print('omfre_play tests passed')
