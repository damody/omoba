-- HBFF 後處理：idle、idle_2、idle_3 的身體朝向比對（巡檢 2026-11-24，長槍組 local_442edbc5 起草，B 審）。
-- 讀 Om.Runtime.HeroBodyFacesFront 寫出的 rows.csv（OM_BODY_FACING_OUT；欄位 hero,slot,clip,start,end,impact,contact,
-- time,hip,shoulder,head,hand,mesh_yaw,pole）。每個英雄每個槽取所有取樣格 hip、shoulder 的圓周平均（B 審：±180 附近不能算術平均）：
--   * idle、idle_2、idle_3 兩兩比，差（hip、shoulder 取較大者）> 門檻判不過，exit 1。三槽是同一支片時不比。
--     本多、真田的 idle 有 face_turn（−73.6°、−82.3°），idle_2／idle_3 沒有，遊戲裡互切時原地轉 70～80°（11-24 互切錄影）。
--   * idle 對 attack／attack_2／attack_3／critical／critical_2／critical_3 的第一個取樣格：只印出，不判（門檻未定）。
-- 用法：tools\lua\lua.exe scripts\hbff_idle_facing.lua <rows.csv> [--limit 10] [--attack]
local path = arg[1]
assert(path, 'usage: hbff_idle_facing.lua <rows.csv> [--limit DEG] [--attack]')
local limit, show_attack = 10.0, false
local i = 2
while arg[i] do
  if arg[i] == '--limit' then limit = assert(tonumber(arg[i + 1]), '--limit DEG'); i = i + 2
  elseif arg[i] == '--attack' then show_attack = true; i = i + 1
  else error('unknown option ' .. arg[i]) end
end

local function split(line)
  local out = {}
  for field in (line .. ','):gmatch('([^,]*),') do out[#out + 1] = field end
  return out
end

-- 角度差折回 -180..180。
local function wrap(d)
  d = (d + 180.0) % 360.0 - 180.0
  return d
end

local f = assert(io.open(path, 'r'), 'cannot open ' .. path)
local header = split((f:read('l') or ''):gsub('\r$', ''))
local col = {}
for k, name in ipairs(header) do col[name] = k end
for _, need in ipairs({ 'hero', 'slot', 'clip', 'time', 'hip', 'shoulder' }) do
  assert(col[need], 'rows.csv has no column ' .. need)
end

local idle_slots = { idle = true, idle_2 = true, idle_3 = true }
-- 已知例外（巡檢 2026-11-24）：這幾槽還綁著動畫庫片，等補拍自己的動補；綁回 Fh_ 片後就照常比。
local known = { sengoku_hidehisa = { idle_2 = true, idle_3 = true }, shimazu_yoshihiro = { idle_3 = true } }
local function library_clip(clip) return clip:find('animation_library', 1, true) or clip:find('_Mx_', 1, true) end
local attack_slots = { attack = true, attack_2 = true, attack_3 = true, critical = true, critical_2 = true, critical_3 = true }
local idle, first = {}, {}
for line in f:lines() do
  line = line:gsub('\r$', '')
  if line ~= '' then
    local r = split(line)
    local hero, slot, clip = r[col.hero], r[col.slot], r[col.clip]
    local t, hip, sh = tonumber(r[col.time]), tonumber(r[col.hip]), tonumber(r[col.shoulder])
    if hip and sh then
      if idle_slots[slot] then
        idle[hero] = idle[hero] or {}
        -- Circular sums (sin, cos): an angle near +-180 must not average to 0.
        local s = idle[hero][slot] or { clip = clip, n = 0, hs = 0.0, hc = 0.0, ss = 0.0, sc = 0.0 }
        local rh, rs = math.rad(hip), math.rad(sh)
        s.n, s.hs, s.hc, s.ss, s.sc = s.n + 1, s.hs + math.sin(rh), s.hc + math.cos(rh), s.ss + math.sin(rs), s.sc + math.cos(rs)
        idle[hero][slot] = s
      elseif attack_slots[slot] and t then
        first[hero] = first[hero] or {}
        local cur = first[hero][slot]
        if not cur or t < cur.t then first[hero][slot] = { clip = clip, t = t, hip = hip, sh = sh } end
      end
    end
  end
end
f:close()

local heroes = {}
for hero in pairs(idle) do heroes[#heroes + 1] = hero end
table.sort(heroes)
local order = { 'idle', 'idle_2', 'idle_3' }
local bad = {}
for _, hero in ipairs(heroes) do
  local s = idle[hero]
  for _, slot in ipairs(order) do
    if s[slot] then
      s[slot].hip = math.deg(math.atan(s[slot].hs, s[slot].hc))
      s[slot].sh = math.deg(math.atan(s[slot].ss, s[slot].sc))
    end
  end
  for a = 1, #order do
    for b = a + 1, #order do
      local x, y = s[order[a]], s[order[b]]
      if x and y and x.clip ~= y.clip then
        local dh, ds = wrap(y.hip - x.hip), wrap(y.sh - x.sh)
        local d = math.max(math.abs(dh), math.abs(ds))
        local excused = (known[hero] or {})[order[b]] and library_clip(y.clip)
        if d > limit and excused then
          print(('known exception (library clip): %s %s(%s) vs %s(%s): max %.1f'):format(hero, order[a], x.clip, order[b], y.clip, d))
        elseif d > limit then
          bad[#bad + 1] = ('%s %s(%s) vs %s(%s): hip %+.1f shoulder %+.1f (max %.1f > %.1f)'):format(
            hero, order[a], x.clip, order[b], y.clip, dh, ds, d, limit)
        end
      end
    end
  end
end

if show_attack then
  print('idle (mean) vs first sampled key of each attack/critical slot, report only:')
  for _, hero in ipairs(heroes) do
    local base = idle[hero].idle
    if base and first[hero] then
      local slots = {}
      for slot in pairs(first[hero]) do slots[#slots + 1] = slot end
      table.sort(slots)
      for _, slot in ipairs(slots) do
        local a = first[hero][slot]
        print(('  %s %s %s t=%.2f hip %+.0f shoulder %+.0f'):format(hero, slot, a.clip, a.t, wrap(a.hip - base.hip), wrap(a.sh - base.sh)))
      end
    end
  end
end

if #bad > 0 then
  print(('HBFF idle facing: %d pair(s) over %.0f deg'):format(#bad, limit))
  for _, line in ipairs(bad) do print('  ' .. line) end
  os.exit(1)
end
print(('HBFF idle facing: all idle / idle_2 / idle_3 within %.0f deg'):format(limit))
