-- disk_report 的比較與挑選規則；不掃磁碟。
--   tools\lua\lua.exe scripts\tests\disk_report_test.lua
package.path='scripts/?.lua;'..package.path
local M=require('disk_report')
local GB=1e9
local NOW,HOUR=2000000000,3600
local function row(key,bytes,extra)
  local out={key=key,name=key:match('([^/]+)$'),path='D:\\r\\'..key:gsub('/','\\'),bytes=bytes,shared=0,recent=0,files=1,latest=NOW,unreadable=0,parts={},marked={},found={}}
  for name,value in pairs(extra or {}) do out[name]=value end
  out.owner=M.owner(out.name)
  return out
end

assert(M.owner('w11tree12')=='W11' and M.owner('omfre-w11-split-1')=='W11' and M.owner('W0')=='W0' and M.owner('w23-ui')=='W23')
assert(M.owner('role-launch-tests')=='測試留下的' and M.owner('omfre-perf-test-1798-1')=='測試留下的' and M.owner('whatever')=='不明')

local before={folders={row('target/a',5*GB,{parts={{path='D:\\r\\target\\a\\x',bytes=1*GB}}}),row('target/gone',2*GB)}}
local now={folders={row('target/a',9*GB,{parts={{path='D:\\r\\target\\a\\x',bytes=4*GB},{path='D:\\r\\target\\a\\y',bytes=1*GB}}}),row('target/new',3*GB)}}
local changes=M.changes(now,before)
assert(#changes==3 and changes[1].key=='target/a' and changes[1].bytes==4*GB and not changes[1].new)
assert(changes[1].parts[1].name=='x' and changes[1].parts[1].bytes==3*GB and not changes[1].parts[1].unsure and changes[1].parts[2].unsure)
assert(changes[2].new and changes[3].gone and changes[3].bytes==-2*GB)

local function build(path,latest,program) return {{path=path,bytes=2*GB,shared=0,latest=latest}},{{path=path..'\\release\\om-client.exe',latest=program}} end
local function built(key,latest,program,last)
  local marked,found=build('D:\\r\\'..key:gsub('/','\\')..'\\ct',latest,program)
  return row(key,2*GB,{marked=marked,found=found,latest=last or latest})
end
local facts={now=NOW,version=14,version_at=NOW-10*HOUR,apks={},
  releases={{key='rel/2',at=NOW,bytes=GB,latest=NOW},{key='rel/1',at=NOW-HOUR,bytes=GB,latest=NOW},{key='rel/0',at=NOW-99*HOUR,bytes=GB,latest=NOW,used=true}},
  packages={{key='pkg/old',bytes=GB,latest=NOW,why='x'},{key='pkg/used',bytes=GB,latest=NOW,why='x',used=true}}}
local picked={}
for _,one in ipairs(M.candidates({folders={
  built('target/w1',NOW-20*HOUR,NOW-20*HOUR),        -- 早於現在的行為版本
  built('target/w2',NOW-HOUR,NOW-20*HOUR),           -- 正在建，不列
  built('target/w3',NOW-5*HOUR,NOW-5*HOUR),          -- 現在的版本，不列
  built('target/w4',NOW-80*HOUR,NOW-80*HOUR,NOW),    -- 三天沒動
  row('target/x-tests',GB,{latest=NOW-13*HOUR}),
  row('target/y-tests',GB,{latest=NOW-HOUR}),
  row('target/old',GB,{latest=NOW-80*HOUR}),
  row('target/linked',GB,{latest=NOW-80*HOUR,shared=GB}), -- 刪了不會多出空間
  row('target/驗收影片',GB,{latest=NOW-80*HOUR}),
}},facts)) do picked[one.path]=one.kind end
local expected={['rel/1']='舊發佈包',['pkg/old']='舊資產套件',['target/x-tests']='測試留下的',['target/old']='三天沒寫入的其他資料夾'}
local names={w1='舊行為版本的建置',w4='三天沒寫入的建置'}
local count=0
for path,kind in pairs(picked) do
  count=count+1
  local short=path:match('(w%d)[/\\]ct$')
  assert(kind==(expected[path] or names[short]),path..' '..kind)
end
assert(count==6,count)

local old=M.old_apks{{name='omfre-game.apk',latest=9},{name='omfre-game-0.1.5.apk',latest=5},{name='omfre-demo.apk',latest=3}}
assert(#old==1 and old[1].name=='omfre-game-0.1.5.apk')
print('disk_report_test 通過')
