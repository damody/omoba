-- 打包登入器：編出一支可以直接給人安裝的執行檔，並確認它不缺元件、沒有帶出本機路徑。
--
--   tools\lua\lua.exe scripts\omfre_launcher_pack.lua --config launcher.json --trust 公鑰檔 --out 資料夾
--
-- 產出「omoba-launcher-setup.exe」：安裝程式、登入器、解除安裝程式都是這一支，設定與授權編在裡面，不必附別的檔。
-- 沒有程式碼簽章。公鑰檔的格式見 client/crates/om-update/src/bin/om-update-publish.rs。
-- 微軟的 C 執行元件直接編進執行檔，所以不用附 vcruntime140.dll；用 windows_dlls.lua 再確認一次。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local p,process,json,hash=b.lib('path'),b.lib('process'),b.lib('json'),b.lib('hash')
local licenses,dlls=require('omfre_licenses'),require('windows_dlls')
local TARGET='x86_64-pc-windows-msvc'

local function main(argv)
  local o={}
  local i=1
  while i<=#argv do
    local name=argv[i]:match('^%-%-(%w+)$')
    assert(name=='config' or name=='trust' or name=='out','不認得的參數：'..argv[i])
    local value=assert(argv[i+1],argv[i]..' 後面要有值');o[name]=p.absolute(value);i=i+2
  end
  assert(o.config and o.trust and o.out,'需要 --config、--trust、--out')
  local config=json.decode(p.read(o.config,true))
  assert(config.server and config.feed and type(config.updates)=='table' and #config.updates>0,'設定要有 server、feed、updates')

  local work=p.join(o.out,'work')
  licenses.write('launcher',work)
  local list=p.join(work,licenses.TEXT)
  -- 換行與空格會被 cargo 的設定吃掉，公鑰改用分號隔開。
  local trust=p.read(o.trust,true):gsub('%s*[\r\n]+%s*',';'):gsub(';+$','')
  -- 只認一把的話，那把被偷或弄丟就只能請玩家重裝。
  if not ((';'..trust):find(';%s*release%s') and (';'..trust):find(';%s*backup%s')) then print('注意：公鑰檔要有 release 與 backup 各一把；現在這樣只能拿來測試') end
  local target=p.absolute(os.getenv('CARGO_TARGET_DIR') or p.join(b.root,'omfre','target'))
  local cargo=os.getenv('CARGO_HOME') or p.join(os.getenv('USERPROFILE'),'.cargo')
  local flags={'"-Ctarget-feature=+crt-static"'}
  for _,row in ipairs{{b.root,'omoba'},{cargo,'cargo'},{target,'target'}} do
    for _,slash in ipairs{'\\','/'} do flags[#flags+1]=json.encode('--remap-path-prefix='..row[1]:gsub('[/\\]',function() return slash end)..'='..row[2]) end
  end
  local r=process.run('cargo',{'build','--release','--offline','-j','8','-p','om-launcher','--bin','om-launcher','--target',TARGET,'--target-dir',target,
    '--config',('target.%s.rustflags=[%s]'):format(TARGET,table.concat(flags,','))},
    {cwd=p.join(b.root,'client'),check=false,env={OM_LAUNCHER_CONFIG=o.config,OM_LAUNCHER_LICENSES=list,OM_UPDATE_TRUST=trust}})
  if r.exit_code~=0 then error((r.stderr or ''):sub(-4000),0) end

  local folder=p.join(o.out,'Windows')
  p.mkdir_p(folder)
  local to=p.join(folder,'omoba-launcher-setup.exe')
  local bytes=p.read(p.join(target,TARGET,'release','om-launcher.exe'),true)
  -- 設定本身可以有本機路徑（只有測試用的才會），其他地方不行。
  local text=p.read(o.config,true)
  local at=assert(bytes:find(text,1,true),'設定沒有編進執行檔')
  local rest=(bytes:sub(1,at-1)..bytes:sub(at+#text)):lower()
  for _,leak in ipairs{b.root,cargo,os.getenv('USERPROFILE')} do
    for _,slash in ipairs{'\\','/'} do
      local at=rest:find((leak:lower():gsub('[/\\]',function() return slash end)),1,true)
      assert(not at,'執行檔裡有本機路徑：'..(at and rest:sub(at,at+100):gsub('%c','.') or ''))
    end
  end
  assert(bytes:find('OM_LAUNCHER_VERSION=%d+;'),'執行檔裡沒有登入器版本')
  p.write(to,bytes,true,true)
  for _,name in ipairs((dlls.imports(to))) do assert(dlls.is_system(name),'執行檔還要另外附 '..name) end
  print(('登入器打包好了：%s（%.1f MB，SHA-256 %s）'):format(to,#bytes/1e6,hash.sha256(to)))
  return 0
end

local ok,code=xpcall(function() return main(arg) end,function(why) return type(why)=='string' and why or debug.traceback(tostring(why)) end)
if not ok then io.stderr:write(tostring(code)..'\n');code=1 end
os.exit(code)
