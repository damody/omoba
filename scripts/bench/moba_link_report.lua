-- 讀 moba_link_match 的結果：每位玩家任何連續一秒收加發幾個封包、多大，副本有沒有退件、重建、不一致。
--   tools\lua\lua.exe scripts/bench/moba_link_report.lua 目錄 [從第幾毫秒起算，預設玩家加入後 8 秒]
local function read(f) local h=io.open(f,'rb') if not h then return '' end local t=h:read('a') h:close() return t end
for i=1,#arg do local dir=arg[i] if dir:match('^%d+$') then break end
  local from=tonumber(arg[#arg])
  local flows={}
  for line in io.lines(dir..'/relay.csv') do
    local ms,flow,way,size,lost=line:match('(%d+),(%d+),(%d+),(%d+),(%d+)')
    ms,flow,way,size=tonumber(ms),tonumber(flow),tonumber(way),tonumber(size)
    flows[flow]=flows[flow] or {first=ms} local f=flows[flow]
    f[#f+1]={ms=ms,way=way,size=size,lost=lost=='1'}
  end
  print('== '..dir)
  for id,f in pairs(flows) do
    local start=(from or f.first+8000)
    local tail,count,most,bytes,largest={},{[0]=0,0},{[0]=0,0,all=0},{[0]=0,0},0
    local n,sum={[0]=0,0},0 local head=1 local gap,last={[0]=0,0},{}
    for _,p in ipairs(f) do if p.ms>=start then
      tail[#tail+1]=p count[p.way]=count[p.way]+1 n[p.way]=n[p.way]+1 bytes[p.way]=bytes[p.way]+p.size largest=math.max(largest,p.size)
      if last[p.way] then gap[p.way]=math.max(gap[p.way],p.ms-last[p.way]) end last[p.way]=p.ms
      while tail[head].ms<=p.ms-1000 do count[tail[head].way]=count[tail[head].way]-1 head=head+1 end
      most[0]=math.max(most[0],count[0]) most[1]=math.max(most[1],count[1]) most.all=math.max(most.all,count[0]+count[1])
    end end
    local seconds=(f[#f].ms-start)/1000
    print(('玩家 %d：%.0f 秒，下行每秒平均 %.1f 最多 %d、上行 %.1f 最多 %d、合計最多 %d；下行 %.1f KB/s 上行 %.2f KB/s；最大封包 %d；最久沒封包 下 %d 上 %d ms'):format(
      id,seconds,n[1]/seconds,most[1],n[0]/seconds,most[0],most.all,bytes[1]/seconds/1024,bytes[0]/seconds/1024,largest,gap[1],gap[0]))
  end
  for team=1,2 do
    local log=read(dir..'/client-'..team..'.log')
    local kinds={}
    for line in log:gmatch('[^\r\n]+') do if line:find(' WARN ',1,true) or line:find('ERROR',1,true) then
      local text=line:gsub('^%[.-%] ?',''):gsub('%d+','#'):sub(1,110)
      if not text:find('hero_command') then kinds[text]=(kinds[text] or 0)+1 end end end
    local events=read(dir..'/evidence/team-'..team..'-runtime/network-events.jsonl')
    local steps={} for us in events:gmatch('STEP_US_(%d+)') do steps[#steps+1]=tonumber(us) end table.sort(steps)
    local at={} for t in events:gmatch('"kind":"frame%-applied"[^\n]-"monotonic_us":(%d+)') do at[#at+1]=tonumber(t) end
    local late={} for k=301,#at do late[#late+1]=at[k]-at[k-1] end table.sort(late)
    local function c(s) local n=0 for _ in events:gmatch('"kind":"'..s..'"') do n=n+1 end return n end
    print(('隊 %d：套用 %d 格；重建 %d；套用一格中位 %.2f 最慢 %.2f ms；兩格間隔 p50 %.1f p95 %.1f p99 %.1f 最大 %.1f ms'):format(team,#at,c('rebase%-applied'),(steps[#steps//2+1] or 0)/1000,(steps[#steps] or 0)/1000,
      (late[#late//2+1] or 0)/1000,(late[#late*95//100+1] or 0)/1000,(late[#late*99//100+1] or 0)/1000,(late[#late] or 0)/1000))
    for text,n in pairs(kinds) do print('   ',n,text) end
  end
  local s=read(dir..'/server.out') local slow for v in s:gmatch('slowest packet so far ([^\r\n]-)  ') do slow=v end print('編碼最慢：'..tostring(slow))
end
-- 代替畫面的那一端：自己英雄多久開始動、多久放出招，別的英雄出手多久才看到，畫面資料間隔。
for i=1,#arg do local dir=arg[i] if dir:match('^%d+$') then break end
  local move,cast,strike,gap,lost,refused,set={},{},{},{},0,0,0
  for team=1,2 do local h=io.open(dir..'/watch-'..team..'.csv') if h then
    -- 後端走到哪個 tick：最近五秒裡最早到的那份畫面資料。線路單程的固定時間不含在內。
    local clock,first={},1
    for line in h:lines() do local k,a,b,c=line:match('^(%a),(%d+),(%d+),?(%-?%d*)')
      a,b,c=tonumber(a),tonumber(b),tonumber(c)
      if k=='m' then move[#move+1]=a/1000 elseif k=='x' then lost=lost+1 elseif k=='h' then set=set+1
      elseif k=='c' then cast[#cast+1]=a/1000 elseif k=='y' then refused=refused+1
      elseif k=='p' then
        clock[#clock+1]={a,a-b*1e6/60}
        while clock[first][1]<a-5e6 do first=first+1 end
        if b>400 then gap[#gap+1]=c/1000 end
      elseif k=='a' and b>400 and #clock>0 then
        local least=math.huge for n=first,#clock do least=math.min(least,clock[n][2]) end
        strike[#strike+1]=(a-(b*1e6/60-(c/1024*1e6))-least)/1000
      end
    end
    h:close()
  end end
  local function row(t) table.sort(t) local function at(p) return t[math.max(1,math.ceil(#t*p))] or 0 end return ('%d 次 中位 %.0f p95 %.0f 最大 %.0f ms'):format(#t,at(.5),at(.95),at(1)) end
  if #gap>0 then print(('%s 按下→開始動 %s（沒動 %d）；按下→放出招 %s（沒放 %d）；別的英雄出手→看到 %s；畫面資料間隔 %s；補正標記 %d 列'):format(dir:match('[^/\\]+$'),row(move),lost,row(cast),refused,row(strike),row(gap),set)) end
end
