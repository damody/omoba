-- 看 net_match 的一場有沒有不同步，以及每一格放得平不平均。
--   tools\lua\lua.exe scripts\bench\net_match_sync.lua 目錄
local dir=assert(arg[1],'要給目錄')
package.path='scripts/?.lua;'..package.path
local b=require('_bootstrap')
local meta=b.lib('json').decode(b.lib('path').read(dir..'/match.json'))
for _,id in ipairs(meta.players) do
  local team=id<=5 and 1 or 2
  local counts,at={},{}
  for line in io.lines(('%s/evidence/p%d/team-%d-runtime/network-events.jsonl'):format(dir,id,team)) do
    local kind=line:match('"kind":"([^"]+)"');counts[kind]=(counts[kind] or 0)+1
    if kind=='frame-applied' then at[#at+1]=tonumber(line:match('"monotonic_us":(%d+)')) end
  end
  local gap={} for i=meta.fps*20,#at do gap[#gap+1]=(at[i]-at[i-1])/1000 end table.sort(gap)
  local function p(q) return gap[math.max(1,math.ceil(#gap*q))] or 0 end
  local odd={}
  for kind,n in pairs(counts) do if not kind:find('^frame%-') then odd[#odd+1]=kind..'='..n end end
  table.sort(odd)
  print(('玩家 %2d：套用 %d 格；間隔 p50 %.1f p95 %.1f p99 %.1f 最大 %.1f ms；%s'):format(id,#at,p(.5),p(.95),p(.99),p(1),table.concat(odd,' ')))
end
