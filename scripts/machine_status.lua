-- 這台電腦現在在忙什麼：omfre 實機局、獨佔 Unreal 或顯示卡的工作、效能量測、大型建置，和各自在排隊的。只看，不清也不刪。
--
--   tools\lua\lua.exe scripts\machine_status.lua [--json]
--
-- 編輯服務的 machine_status 呼叫這一支。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local machine_lock,match_slots,build_slot=require('machine_lock'),require('match_slots'),require('build_slot')
local M={}

local function row(owner) return {label=owner.label or '?',run=owner.run,since=math.tointeger(owner.acquired or owner.at)} end

-- 某個鎖的持有者（沒有就是 nil）與還活著的排隊者。號碼牌已經作廢的略過，留給下一個排隊的人清。
local function lock(d,root,name)
  local dir=machine_lock.dir(root,name,d)
  local holder
  if d.path.is_directory(dir) then
    local owner=machine_lock.read_owner(dir,d)
    if machine_lock.holder_alive(dir,owner,d) then holder=row(owner or {}) end
  end
  local waiting,names={},{}
  if d.path.is_directory(dir..'.queue') then
    for file in d.lfs.dir(dir..'.queue') do if file:match('%.json$') then names[#names+1]=file end end
  end
  table.sort(names)
  for _,file in ipairs(names) do
    local read,ticket=pcall(function() return d.json.decode(d.path.read(d.path.join(dir..'.queue',file))) end)
    if read and type(ticket)=='table' and type(ticket.holder)=='table' then
      local asked,alive=pcall(d.process.owned_alive,ticket.holder)
      if not asked or alive then waiting[#waiting+1]=row(ticket) end
    end
  end
  return holder,waiting
end

function M.read(root,deps)
  local d=machine_lock.deps(deps)
  local out={matches={},building={},build_waiting={}}
  for _,one in ipairs(match_slots.list(root,d)) do
    local shown=row(one.owner);shown.port=math.tointeger(one.owner.port) or one.block
    out.matches[#out.matches+1]=shown
  end
  out.match_limit=math.tointeger(tonumber(d.getenv('OMOBA_MATCH_LIMIT') or match_slots.LIMIT))
  out.unreal,out.unreal_waiting=lock(d,root,'live_match')
  out.performance,out.performance_waiting=lock(d,root,'performance')
  local building,waiting=build_slot.list(root,deps)
  for _,one in ipairs(building) do if not one.gone then out.building[#out.building+1]={label=one.label or '?',since=one.since} end end
  for _,one in ipairs(waiting) do out.build_waiting[#out.build_waiting+1]={label=one.label or '?',since=one.since} end
  return out
end

if arg and arg[0] and arg[0]:match('machine_status%.lua$') then
  local b=require('_bootstrap')
  assert(not arg[1] or arg[1]=='--json' and not arg[2],'用法：machine_status.lua [--json]')
  local out=M.read(b.root)
  if arg[1] then print(b.lib('json').encode(out)) return end
  local function show(title,rows)
    print(('%s：%d'):format(title,#rows))
    for _,one in ipairs(rows) do print(('  %s  %s  %s'):format(one.since and os.date('%H:%M:%S',one.since) or '?',one.label,one.run or '')) end
  end
  show('omfre 實機局',out.matches)
  show('獨佔 Unreal 或顯示卡',{out.unreal});show('  在排',out.unreal_waiting)
  show('效能量測',{out.performance});show('  在排',out.performance_waiting)
  show('大型建置',out.building);show('  在排',out.build_waiting)
end
return M
