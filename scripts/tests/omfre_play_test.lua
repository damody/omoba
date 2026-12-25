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

-- 發佈包：同版本裡最新的；缺檔的跳過。
local root=path.join(b.root,'target','tests','omfre-play-'..os.time()..'-'..math.random(0,99999))
local function make(name,content,version,skip)
  local game=path.join(root,name,'Windows')
  path.mkdir_p(path.join(game,'scripts'))
  for _,file in ipairs(play.NEEDED) do if file~=skip then path.write(path.join(game,file),json.encode({modules={{content_hash=content}}})) end end
  path.write(path.join(root,name,'package-report.json'),json.encode({game_version=version}))
end
local ok,why=pcall(play.newest,root,'14:aa')
assert(not ok and why:find('找不到',1,true) and why:find('omfre_release.lua',1,true))
make('900-1','aa','14:aa')
make('1000-2','aa','14:aa')
make('1000-10','aa','14:aa')
make('1001-1','bb','14:bb')
make('1001-2','aa')
make('1002-1','aa','15:aa')
make('1003-1','aa',nil,'om-client.exe')
assert(play.newest(root,'14:aa').folder==path.join(root,'1000-10'),'同一秒的比後面的號碼')
assert(play.newest(root,'15:aa').folder==path.join(root,'1002-1'))
assert(play.newest(root,'14:bb').folder==path.join(root,'1001-1'))
ok,why=pcall(play.newest,root,'14:cc')
assert(not ok and why:find('配不到',1,true))
local old=play.package(path.join(root,'1001-2'))
assert(old.version==nil and play.fits(old,'14:aa') and not play.fits(old,'14:bb'),'沒寫版本的可以指定，不會自動挑')
local missing,reason=play.package(path.join(root,'1003-1'))
assert(missing==nil and reason:find('om-client.exe',1,true))
assert(play.package(path.join(root,'900-1','Windows')).content=='aa','直接給 Windows 資料夾也可以')

-- 替發佈包留的對局服務：留過的包不管現在的建置是什麼都能玩；內容不同或沒留完整的不算。
local hosts=path.join(root,'hosts')
local function kept(package) return play.host(hosts,package)~=nil end
assert(play.newest(root,nil,kept)==nil,'現在的建置不能用，又沒有留過')
local pack=play.package(path.join(root,'900-1'))
path.write(path.join(pack.game,'scripts','base_content.dll'),'dll')
local files={}
for _,name in ipairs(play.HOST_FILES) do files[name]=path.join(root,name);path.write(files[name],name) end
local none,folder=play.host(hosts,pack)
assert(none==nil and folder==path.join(hosts,'900-1'))
play.keep_host(folder,pack,'14:aa',files)
assert(play.host(hosts,pack).version=='14:aa' and path.read(path.join(folder,'release','base_content.dll'))=='dll')
assert(play.newest(root,nil,kept).folder==pack.folder)
assert(play.newest(root,'15:aa',kept).folder==path.join(root,'1002-1'),'有更新的就用更新的')
os.remove(path.join(folder,'release','omobab.exe'))
assert(not kept(pack),'缺檔就重留')

assert(play.free_port({tcp={[5]=true,[6]=true}},5,3)==7)
ok,why=pcall(play.free_port,{tcp={[5]=true}},5,1)
assert(not ok and why:find('占用',1,true) and why:find('怎麼辦',1,true))

local line=table.concat(play.game_args{server='https://127.0.0.1:1',root='r',log='l'},' ')
assert(line=='-om-lobby -om-match-server=https://127.0.0.1:1 -om-match-root=r -om-log=l -om-hud-new',line)
assert(not table.concat(play.game_args{server='s',root='r',log='l',old_hud=true},' '):find('hud',1,true))

assert(not play.busy({},{},{}):find('正忙',1,true))
local busy=play.busy({1,2},{1},{})
assert(busy:find('2 個大型建置在跑、1 個在排',1,true) and busy:find('正忙',1,true))
assert(play.playing({{owner={run='D:\\X\\runs\\match-1\\run'}}},'d:/x/runs') and not play.playing({{owner={run='D:/x/runs2/a'}},{owner={}}},'D:/x/runs'))
b.lib('process').run('cmd',{'/c','rd','/s','/q',(root:gsub('/','\\'))})
print('omfre_play tests passed')
