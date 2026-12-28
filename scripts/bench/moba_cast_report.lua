-- 逐招量測的報表：每一招從要求施放到下一招之前，最慢的 tick 比平常多花多少、花在哪一段。
--   tools\lua\lua.exe scripts\bench\moba_cast_report.lua 執行目錄...
package.path='scripts/?.lua;'..package.path
local bench=require('moba_tick_bench')
local M={LIMIT_MS=4}
-- 招式會用到的階段；其他段（機器人、重連資料…）的起伏和招式無關。
local OWN={'dispatcher','drains','outcomes','script_dispatch','match_begin','match_finish','visibility_wave_b','team_projection'}

local function middle(list,name)
  local v={} for i,row in ipairs(list) do v[i]=row[name] or 0 end
  table.sort(v);return v[(#v+1)//2] or 0
end

function M.read(dir)
  local names,ticks=bench.rows(dir..'/ticks.csv')
  local first,out={},{}
  for line in io.lines(dir..'/casts.csv') do
    local tick,what,cast,ability=line:gsub('\r',''):match('^(%d+),(%a+),(%d+),(.+)$')
    if tick then
      first[cast]=first[cast] or {ability=ability}
      first[cast][what]=first[cast][what] or tonumber(tick)
    end
  end
  for _,row in pairs(first) do if row.asked then out[#out+1]=row end end
  table.sort(out,function(a,b) return a.asked<b.asked end)
  local quiet={}
  for _,row in ipairs(ticks) do if row.tick>300 and out[1] and row.tick<out[1].asked then quiet[#quiet+1]=row end end
  local usual={} for _,name in ipairs(names) do usual[name]=middle(quiet,name) end
  for i,cast in ipairs(out) do
    local last=math.min(#ticks,(out[i+1] and out[i+1].asked or cast.asked+180)-1)
    cast.slowest=0;cast.own=-math.huge;cast.over=0
    for at=cast.asked,last do
      local row=ticks[at]
      local own=0 for _,name in ipairs(OWN) do own=own+(row[name] or 0)-(usual[name] or 0) end
      if row.elapsed_ns>cast.slowest then cast.slowest=row.elapsed_ns end
      if row.elapsed_ns>M.LIMIT_MS*1e6 then cast.over=cast.over+1 end
      if own>cast.own then cast.own,cast.at=own,at end
    end
    local parts={}
    if ticks[cast.at] then for _,name in ipairs(names) do local more=(ticks[cast.at][name] or 0)-usual[name]
      if more>5e4 and name~='elapsed_ns' and name~='main_cycles' and not name:find('team_projection%.') and not name:find('^content') and not name:find('^wire') then parts[#parts+1]={more,name} end end end
    table.sort(parts,function(a,b) return a[1]>b[1] end)
    local text={} for k=1,math.min(5,#parts) do text[k]=('%s %.2f'):format(parts[k][2],parts[k][1]/1e6) end
    cast.where=table.concat(text,'，')
  end
  return out,usual,ticks
end

function M.main(dirs)
  local all,missed,asked,over,total={},{},0,0,0
  for _,dir in ipairs(dirs) do
    local casts,_,ticks=M.read(dir)
    for _,row in ipairs(ticks) do if row.tick>300 then total=total+1;if row.elapsed_ns>M.LIMIT_MS*1e6 then over=over+1 end end end
    for _,cast in ipairs(casts) do asked=asked+1;all[#all+1]=cast;if not cast.made then missed[#missed+1]=cast.ability end end
  end
  table.sort(all,function(a,b) return a.own>b.own end)
  print(('要求 %d 招，看到冷卻的 %d 招；全部 tick %d 個，超過 %d ms 的 %d 個'):format(asked,asked-#missed,total,M.LIMIT_MS,over))
  print(('%-34s %8s %8s %6s  %s'):format('招式','多花 ms','最慢 ms','超標','那個 tick 多在哪'))
  for i,cast in ipairs(all) do if i<=(tonumber(os.getenv('N')) or 30) then
    print(('%-34s %8.2f %8.2f %6d  %s'):format(cast.ability,cast.own/1e6,cast.slowest/1e6,cast.over,cast.where)) end end
  print('沒看到冷卻：'..table.concat(missed,' '))
end
if ...~='bench/moba_cast_report' then M.main(arg) end
return M
