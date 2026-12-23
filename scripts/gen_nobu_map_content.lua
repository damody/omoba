-- Original map as a lua_data template (history-nobu full port): docs/character_pipeline/maps/nobu.lua
-- (scripts/gen_nobu_map.lua, read from the original nobu.vmap) -> scripts/lua_data/templates/nobu_map.lua,
-- grouped per team and lane, with the gridnav collision merged into rectangles. Build-time only.
-- The template is not included by templates.lua yet: the game-mode line wires it into moba_maps.lua
-- (docs/plans/2026-10-28-history-nobu-full-port/nobu-map-comparison.md §5).
--
--   tools\lua\lua.exe scripts\gen_nobu_map_content.lua [--check] [--source FILE] [--out FILE]
--
-- Validation (any problem fails the run): every lane waypoint lies on a passable gridnav cell and the
-- three lanes of each team are connected on the gridnav; each lane starts at its team's base and ends at
-- the enemy base; every tower and barracks stands on its own team's lane of the same name; every
-- position is inside the playable bounds (the tile grid; world_bounds is smaller than what the map uses
-- and is kept only as data), except shops the source places outside it, which are flagged; and the
-- counts equal nobu.lua's.
--
-- Orientation: Source is right-handed (screen right +x, up +y), the game's world is left-handed and its
-- camera shows screen up +x, right +y. The template therefore holds every point with x and y swapped
-- (M.orient), which makes the match look like the original map. Everything above M.orient, and
-- nobu.lua, stays in original coordinates; gen_nobu_terrain.lua swaps the ground the same way.
--
-- Cliffs: the original gridnav leaves most cliff edges open, because Dota blocks them from the tile
-- heights. `cliffs` holds those cells as separate rectangles: they block movement and nothing else
-- (moba_maps.lua marks them passes_vision). Lanes, camps, shops, bosses and structures must stay
-- reachable with a body's clearance.
--
-- Ground levels: the tile grid's corner levels as they are, one digit per corner (level + 1; the
-- lowest is -1), for the rule that low ground does not see high ground (HighGround in Rust).
local source_path = debug.getinfo(1, "S").source:sub(2)
local scripts_dir = assert(source_path:match("^(.*)[/\\]"))
package.path = scripts_dir .. "/?.lua;" .. package.path
local b = require("_bootstrap")
local serialize = require("hero_source.serialize")

local M = {}
M.SOURCE = "docs/character_pipeline/maps/nobu.lua"
M.OUT = "scripts/lua_data/templates/nobu_map.lua"
M.SIDES = { nobu = "goodguys", wl = "badguys" }        -- lane prefix -> team (織田方 nobu, 聯軍方 wl)
M.LANES = { top = "top", middle = "mid", button = "bot" }
M.BASE_REACH = 3000    -- a lane starts / ends within this of its own / the enemy fort
M.LANE_REACH = 1200    -- a tower or barracks stands within this of its own lane
M.STAND_CLEARANCE = 64 -- a cliff cell keeps this far from every camp unit, structure and spawn
M.LANE_CLEARANCE = 36  -- and this far from every lane segment (moba_maps.lua lane_clearance 30)
M.BODY_RADIUS = 32     -- body used for the reachability check
M.WALK_STEP = 32       -- grid of the reachability check
M.TREE_RADIUS = 64     -- moba_maps.lua nobu.tree_radius

local function dist(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) end
local function seg_dist(p, a, b)
  local dx, dy = b[1] - a[1], b[2] - a[2]
  local l2 = dx * dx + dy * dy
  local t = l2 > 0 and math.max(0, math.min(1, ((p[1] - a[1]) * dx + (p[2] - a[2]) * dy) / l2)) or 0
  return dist(p, { a[1] + t * dx, a[2] + t * dy })
end
local function lane_dist(p, pts)
  local best = math.huge
  for i = 2, #pts do best = math.min(best, seg_dist(p, pts[i - 1], pts[i])) end
  return best
end

local function set_of(list)
  local set = {}
  for _, value in ipairs(list) do set[value] = true end
  return set
end

-- cells -> rectangles (row runs, then stacked while the run is identical)
local function rectangles(g, cells)
  local W, H, cell = g.gridnav.width, g.gridnav.height, g.gridnav.cell
  local blocked = set_of(cells)
  local open = {} -- key "x0:x1" -> rect being extended
  local rects = {}
  for j = 0, H - 1 do
    local runs, i = {}, 0
    while i < W do
      if blocked[j * W + i] then
        local s = i
        while i < W and blocked[j * W + i] do i = i + 1 end
        runs[#runs + 1] = { s, i - 1 }
      else i = i + 1 end
    end
    local next_open = {}
    for _, run in ipairs(runs) do
      local key = run[1] .. ":" .. run[2]
      local rect = open[key]
      if rect then rect.j1 = j else rect = { i0 = run[1], i1 = run[2], j0 = j, j1 = j }; rects[#rects + 1] = rect end
      next_open[key] = rect
    end
    open = next_open
  end
  local out = {}
  for _, r in ipairs(rects) do
    out[#out + 1] = { min = { g.origin[1] + r.i0 * cell, g.origin[2] + r.j0 * cell },
      max = { g.origin[1] + (r.i1 + 1) * cell, g.origin[2] + (r.j1 + 1) * cell } }
  end
  table.sort(out, function(x, y) if x.min[2] ~= y.min[2] then return x.min[2] < y.min[2] end return x.min[1] < y.min[1] end)
  return out
end

-- passable-cell flood fill from a point; returns a cell -> true set
local function cell_of(g, p)
  local c = g.gridnav.cell
  local i, j = math.floor((p[1] - g.origin[1]) / c), math.floor((p[2] - g.origin[2]) / c)
  if i < 0 or j < 0 or i >= g.gridnav.width or j >= g.gridnav.height then return nil end
  return j * g.gridnav.width + i
end
local function flood(g, start, blocked)
  local W, H = g.gridnav.width, g.gridnav.height
  local seen, queue, head = { [start] = true }, { start }, 1
  while head <= #queue do
    local c = queue[head]; head = head + 1
    local i, j = c % W, c // W
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local ni, nj = i + d[1], j + d[2]
      if ni >= 0 and nj >= 0 and ni < W and nj < H then
        local n = nj * W + ni
        if not seen[n] and not blocked[n] then seen[n] = true; queue[#queue + 1] = n end
      end
    end
  end
  return seen
end

-- Gridnav cells on a cliff: the ground crosses a half level there (levels are whole; the drop between
-- two sits at the half) and the slope is not a ramp. The ramp weight is the one the picture uses
-- (OmTerrainField.cpp RampWeight): the nearer sloped tile edge decides, ramps are the road edges.
local function cliff_cells(g)
  local W, H, L = g.width, g.height, g.vertex_levels
  local per = g.tile // g.gridnav.cell
  local road_x, road_y = set_of(g.path_edges.x), set_of(g.path_edges.y)
  local function level(i, j) return L[j * (W + 1) + i + 1] end
  local cells = {}
  for j = 0, H - 1 do for i = 0, W - 1 do
    local a, b_, c, d = level(i, j), level(i + 1, j), level(i, j + 1), level(i + 1, j + 1)
    if a ~= b_ or a ~= c or a ~= d then
      local function height(u, v) return (a * (1 - u) + b_ * u) * (1 - v) + (c * (1 - u) + d * u) * v end
      local edges = { { a ~= b_, road_x[j * W + i], 2 }, { c ~= d, road_x[(j + 1) * W + i], -2 },
        { a ~= c, road_y[j * (W + 1) + i], 1 }, { b_ ~= d, road_y[j * (W + 1) + i + 1], -1 } }
      for y = 0, per - 1 do for x = 0, per - 1 do
        local low, high = math.huge, -math.huge
        for _, p in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
          local h = height((x + p[1]) / per, (y + p[2]) / per)
          low, high = math.min(low, h), math.max(high, h)
        end
        if math.floor(low - 0.5) < math.floor(high - 0.5) then
          local u, v = (x + 0.5) / per, (y + 0.5) / per
          local sum, ramp = 0, 0
          for _, e in ipairs(edges) do
            if e[1] then
              local at = math.abs(e[3]) == 1 and u or v
              local w = 1 / (e[3] > 0 and at or 1 - at)
              sum = sum + w; if e[2] then ramp = ramp + w end
            end
          end
          if ramp / sum < 0.5 then cells[(j * per + y) * g.gridnav.width + i * per + x] = true end
        end
      end end
    end
  end end
  return cells
end

-- cells -> few rectangles that may overlap each other and anything in `free` (cells closed anyway).
-- Repeatedly takes the first uncovered cell and the rectangle through it that covers most of the rest.
local function cover(g, cells, free)
  local W, H, cell = g.gridnav.width, g.gridnav.height, g.gridnav.cell
  local open = set_of(cells)
  local allowed = set_of(cells)
  for k in pairs(free) do allowed[k] = true end
  local out = {}
  for _, k in ipairs(cells) do
    if open[k] then
      local x, y = k % W, k // W
      local function row(x0, x1, j)
        if x0 < 0 or x1 >= W or j < 0 or j >= H then return false end
        for i = x0, x1 do if not allowed[j * W + i] then return false end end
        return true
      end
      local best, most
      local x0 = x
      while row(x0, x0, y) do
        local x1 = x
        while row(x0, x1, y) do
          local y0, y1 = y, y
          while row(x0, x1, y0 - 1) do y0 = y0 - 1 end
          while row(x0, x1, y1 + 1) do y1 = y1 + 1 end
          local n = 0
          for j = y0, y1 do for i = x0, x1 do if open[j * W + i] then n = n + 1 end end end
          if not most or n > most then most, best = n, { x0, y0, x1, y1 } end
          x1 = x1 + 1
        end
        x0 = x0 - 1
      end
      for j = best[2], best[4] do for i = best[1], best[3] do open[j * W + i] = nil end end
      out[#out + 1] = { min = { g.origin[1] + best[1] * cell, g.origin[2] + best[2] * cell },
        max = { g.origin[1] + (best[3] + 1) * cell, g.origin[2] + (best[4] + 1) * cell } }
    end
  end
  return out
end

-- The corner levels as rows of digits along +x.
local function ground_levels(g)
  local rows = {}
  for j = 0, g.height do
    local row = {}
    for i = 0, g.width do
      local digit = g.vertex_levels[j * (g.width + 1) + i + 1] + 1
      assert(digit >= 0 and digit <= 9, "ground level outside one digit")
      row[i + 1] = ("%d"):format(digit)
    end
    rows[j + 1] = table.concat(row)
  end
  return { origin = { g.origin[1], g.origin[2] }, tile = g.tile, rows = rows, source = g.source .. " vertex levels, plus one" }
end

-- Every position something stands on. A cliff cell keeps M.STAND_CLEARANCE away from it.
local function standing_positions(src)
  local out = {}
  for _, c in ipairs(src.neutral_camps) do
    out[#out + 1] = c.center
    for _, u in ipairs(c.units) do out[#out + 1] = u.position end
  end
  for _, list in ipairs({ src.towers, src.barracks, src.general_towers, src.base_units, src.spawns, src.forts, src.fountains, src.bosses }) do
    for _, x in ipairs(list) do out[#out + 1] = x.position end
  end
  return out
end

-- The cliff cells to block: those next to ground reachable from the lanes. Cliffs around ground
-- nobody walks to are left out, their outer row already closes them.
local function cliffs_of(src)
  local g = src.tile_grid
  local W, H, cell = g.gridnav.width, g.gridnav.height, g.gridnav.cell
  local walls, cliff = set_of(g.gridnav.blocked), cliff_cells(g)
  for _, p in ipairs(standing_positions(src)) do
    for k in pairs(cliff) do
      local x0, y0 = g.origin[1] + (k % W) * cell, g.origin[2] + (k // W) * cell
      local dx, dy = math.max(x0 - p[1], 0, p[1] - x0 - cell), math.max(y0 - p[2], 0, p[2] - y0 - cell)
      if dx * dx + dy * dy < M.STAND_CLEARANCE ^ 2 then cliff[k] = nil end
    end
  end
  -- nor touches a lane: the soldiers walk the authored segments
  for k in pairs(cliff) do
    local x, y = g.origin[1] + (k % W + 0.5) * cell, g.origin[2] + (k // W + 0.5) * cell
    for _, l in ipairs(src.lanes) do
      for i = 2, #l.points do
        local a, c = l.points[i - 1], l.points[i]
        -- nearest point of the segment to the cell square, by walking the segment in small steps
        if seg_dist({ x, y }, a, c) < M.LANE_CLEARANCE + cell then
          local n = math.ceil(dist(a, c) / 4)
          for s = 0, n do
            local px, py = a[1] + (c[1] - a[1]) * s / n, a[2] + (c[2] - a[2]) * s / n
            local dx, dy = math.max(0, math.abs(px - x) - cell / 2), math.max(0, math.abs(py - y) - cell / 2)
            if dx * dx + dy * dy < M.LANE_CLEARANCE ^ 2 then cliff[k] = nil break end
          end
        end
      end
    end
  end
  local closed = {}
  for k in pairs(walls) do closed[k] = true end
  for k in pairs(cliff) do closed[k] = true end
  local reach = flood(g, cell_of(g, src.lanes[1].points[1]), closed)
  local cells = {}
  for k in pairs(cliff) do
    if not walls[k] then
      local i, j = k % W, k // W
      for dj = -1, 1 do for di = -1, 1 do
        local a, c = i + di, j + dj
        if cliff[k] and a >= 0 and c >= 0 and a < W and c < H and reach[c * W + a] then cells[#cells + 1] = k; cliff[k] = nil end
      end end
    end
  end
  table.sort(cells)
  for k in pairs(cliff) do walls[k] = true end
  return cells, walls
end

-- Ground a body of `radius` reaches from a lane start, on a grid of M.WALK_STEP, with the walls,
-- cliffs and trees in the way. Returns near(position, tolerance).
local function walkable(map, src, radius)
  local g, step = src.tile_grid, M.WALK_STEP
  local W, H = g.width * g.tile // step, g.height * g.tile // step
  local ox, oy = g.origin[1], g.origin[2]
  local bad = {}
  local function block(x0, y0, x1, y1)
    for y = math.max(0, (y0 - radius - oy) // step), math.min(H - 1, (y1 + radius - oy) // step) do
      for x = math.max(0, (x0 - radius - ox) // step), math.min(W - 1, (x1 + radius - ox) // step) do
        local px, py = ox + (x + 0.5) * step, oy + (y + 0.5) * step
        local dx, dy = math.max(x0 - px, 0, px - x1), math.max(y0 - py, 0, py - y1)
        if dx * dx + dy * dy < radius * radius then bad[math.tointeger(y) * W + math.tointeger(x)] = true end
      end
    end
  end
  for _, list in ipairs({ map.terrain, map.cliffs }) do
    for _, r in ipairs(list) do block(r.min[1], r.min[2], r.max[1], r.max[2]) end
  end
  for _, t in ipairs(map.trees) do block(t[1] - M.TREE_RADIUS, t[2] - M.TREE_RADIUS, t[1] + M.TREE_RADIUS, t[2] + M.TREE_RADIUS) end
  local fine = { origin = g.origin, gridnav = { cell = step, width = W, height = H } }
  local seen = flood(fine, cell_of(fine, map.teams.goodguys.lanes.mid.waypoints[1]), bad)
  return function(p, tolerance)
    local x, y = (p[1] - ox) // step, (p[2] - oy) // step
    local n = tolerance // step
    for dy = -n, n do for dx = -n, n do
      if dx * dx + dy * dy <= n * n and seen[math.tointeger((y + dy) * W + x + dx)] then return true end
    end end
    return false
  end
end

function M.build(src)
  local g = src.tile_grid
  local map = {
    id = "nobu", schema = "nobu-map-content/1",
    source = { file = M.SOURCE, original = src.source.file, commit = src.source.commit },
    world_units_per_source_unit = src.world_units_per_source_unit,
    teams = {}, neutral_camps = {}, bosses = {}, shops = {}, trees = {},
  }
  -- playable bounds: the tile grid. world_bounds (kept as-is) is smaller than what the map uses: the
  -- badguys fountain, spawns and three camps stand above its max y.
  map.bounds = { min = { g.origin[1], g.origin[2] }, max = { g.origin[1] + g.width * g.tile, g.origin[2] + g.height * g.tile },
    source = g.source .. " tile grid extent" }
  map.world_bounds = src.bounds
  if src.minimap and #src.minimap == 2 then
    local a, c = src.minimap[1].position, src.minimap[2].position
    map.minimap_bounds = { min = { math.min(a[1], c[1]), math.min(a[2], c[2]) }, max = { math.max(a[1], c[1]), math.max(a[2], c[2]) },
      source = src.minimap[1].source .. " / " .. src.minimap[2].source }
  end
  for _, team in pairs(M.SIDES) do
    map.teams[team] = { lanes = {}, towers = {}, barracks = {}, general_towers = {}, base_units = {}, spawns = {} }
  end
  for _, l in ipairs(src.lanes) do
    local team, lane = M.SIDES[l.side], M.LANES[l.lane]
    local pts = {}
    for i, p in ipairs(l.points) do pts[i] = { p[1], p[2], source = p.source } end
    map.teams[team].lanes[lane] = { waypoints = pts, source_name = l.id }
  end
  local function put(list_name, rows, extra)
    for _, x in ipairs(rows) do
      local team = map.teams[x.team]
      if team then
        local row = { position = { x.position[1], x.position[2] }, source = x.source }
        for _, k in ipairs(extra) do row[k] = x[k] end
        table.insert(team[list_name], row)
      end
    end
  end
  put("towers", src.towers, { "lane", "tier", "unit", "name" })
  put("barracks", src.barracks, { "lane", "unit" })
  put("general_towers", src.general_towers, { "unit" })
  put("base_units", src.base_units, { "unit" })
  put("spawns", src.spawns, {})
  for _, f in ipairs(src.forts) do map.teams[f.team].fort = { position = { f.position[1], f.position[2] }, unit = f.unit, source = f.source } end
  for _, f in ipairs(src.fountains) do
    if map.teams[f.team] then map.teams[f.team].fountain = { position = { f.position[1], f.position[2] }, source = f.source } end
  end
  for _, c in ipairs(src.neutral_camps) do
    local units = {}
    for i, u in ipairs(c.units) do units[i] = { unit = u.unit, position = { u.position[1], u.position[2] }, source = u.source } end
    map.neutral_camps[#map.neutral_camps + 1] = { id = c.id, center = c.center, units = units }
  end
  for _, x in ipairs(src.bosses) do map.bosses[#map.bosses + 1] = { unit = x.unit, position = { x.position[1], x.position[2] }, source = x.source } end
  local SHOPTYPE = { [0] = "home", [1] = "side", [2] = "secret" }
  for _, s in ipairs(src.shops) do
    local inside = s.position[1] >= src.bounds.min[1] and s.position[1] <= src.bounds.max[1]
      and s.position[2] >= src.bounds.min[2] and s.position[2] <= src.bounds.max[2]
    map.shops[#map.shops + 1] = { kind = SHOPTYPE[s.shoptype] or tostring(s.shoptype), position = { s.position[1], s.position[2] },
      outside_bounds = (not inside) or nil, source = s.source }
  end
  -- E187 §5.5: each tree keeps its model kind and variant for the frontend (presentation only).
  for i, t in ipairs(g.trees) do map.trees[i] = { t[1], t[2], t[3], t[4] } end
  map.terrain = rectangles(g, g.gridnav.blocked)
  map.cliffs = cover(g, cliffs_of(src))
  map.cliffs_source = g.source .. " vertex levels and path edges (height steps that are not ramps)"
  map.ground_levels = ground_levels(g)
  map.terrain_source = g.source .. " gridnav (" .. g.gridnav.width .. "x" .. g.gridnav.height .. ", cell " .. g.gridnav.cell .. ")"
  return map
end

function M.validate(map, src)
  local problems = {}
  local function bad(s) problems[#problems + 1] = s end
  local g = src.tile_grid
  local blocked = {}
  for _, idx in ipairs(g.gridnav.blocked) do blocked[idx] = true end
  local function inside(p) return p[1] >= map.bounds.min[1] and p[1] <= map.bounds.max[1] and p[2] >= map.bounds.min[2] and p[2] <= map.bounds.max[2] end
  local enemy = { goodguys = "badguys", badguys = "goodguys" }
  for team, t in pairs(map.teams) do
    if not t.fort then bad(team .. ": no fort") end
    local reach
    for _, lane in ipairs({ "top", "mid", "bot" }) do
      local l = t.lanes[lane]
      if not l then bad(team .. ": no " .. lane .. " lane") else
        local pts = l.waypoints
        for _, p in ipairs(pts) do
          local c = cell_of(g, p)
          if not c then bad(team .. " " .. lane .. ": waypoint outside the tile grid " .. p.source)
          elseif blocked[c] then bad(team .. " " .. lane .. ": waypoint on a blocked cell " .. p.source) end
          if not inside(p) then bad(team .. " " .. lane .. ": waypoint outside the playable bounds " .. p.source) end
        end
        if t.fort and dist(pts[1], t.fort.position) > M.BASE_REACH then bad(team .. " " .. lane .. ": does not start at its base") end
        local foe = map.teams[enemy[team]]
        if foe and foe.fort and dist(pts[#pts], foe.fort.position) > M.BASE_REACH then bad(team .. " " .. lane .. ": does not end at the enemy base") end
        -- every waypoint reachable from the first on passable cells
        local start = cell_of(g, pts[1])
        if start and not blocked[start] then
          reach = reach or flood(g, start, blocked)
          for _, p in ipairs(pts) do
            local c = cell_of(g, p)
            if c and not reach[c] then bad(team .. " " .. lane .. ": waypoint not connected " .. p.source) end
          end
        end
      end
    end
    for _, kind in ipairs({ "towers", "barracks" }) do
      for _, x in ipairs(t[kind]) do
        local l = t.lanes[x.lane]
        if not l then bad(team .. " " .. kind .. " " .. x.source .. ": lane " .. tostring(x.lane) .. " is not one of the team's")
        elseif lane_dist(x.position, l.waypoints) > M.LANE_REACH then
          bad(team .. " " .. kind .. " " .. x.source .. ": not on its " .. x.lane .. " lane")
        end
        if not inside(x.position) then bad(team .. " " .. kind .. " " .. x.source .. ": outside the playable bounds") end
      end
    end
    for _, kind in ipairs({ "general_towers", "base_units", "spawns" }) do
      for _, x in ipairs(t[kind]) do if not inside(x.position) then bad(team .. " " .. kind .. " " .. x.source .. ": outside the playable bounds") end end
    end
    for _, k in ipairs({ "fort", "fountain" }) do if t[k] and not inside(t[k].position) then bad(team .. " " .. k .. ": outside the playable bounds") end end
  end
  for _, c in ipairs(map.neutral_camps) do for _, u in ipairs(c.units) do if not inside(u.position) then bad(c.id .. ": unit outside the playable bounds") end end end
  for _, x in ipairs(map.bosses) do if not inside(x.position) then bad("boss " .. x.unit .. ": outside the playable bounds") end end
  for _, s in ipairs(map.shops) do if (not inside(s.position)) ~= (s.outside_bounds == true) then bad("shop " .. s.source .. ": bounds flag") end end
  for _, tr in ipairs(map.trees) do if not inside(tr) then bad("tree outside the playable bounds at " .. tr[1] .. "," .. tr[2]) break end end
  -- counts against the source
  local function n(list) return #list end
  local towers, barracks, generals, base_units, lanes = 0, 0, 0, 0, 0
  for _, t in pairs(map.teams) do
    towers = towers + n(t.towers); barracks = barracks + n(t.barracks); generals = generals + n(t.general_towers)
    base_units = base_units + n(t.base_units)
    for _ in pairs(t.lanes) do lanes = lanes + 1 end
  end
  local checks = { { "lanes", lanes, #src.lanes }, { "towers", towers, #src.towers }, { "barracks", barracks, #src.barracks },
    { "general towers", generals, #src.general_towers }, { "base units", base_units, #src.base_units },
    { "neutral camps", #map.neutral_camps, #src.neutral_camps }, { "bosses", #map.bosses, #src.bosses },
    { "shops", #map.shops, #src.shops }, { "trees", #map.trees, #src.tile_grid.trees } }
  for _, c in ipairs(checks) do if c[2] ~= c[3] then bad(("%s: %d in the template, %d in nobu.lua"):format(c[1], c[2], c[3])) end end
  -- the terrain rectangles cover exactly the blocked cells
  local area = 0
  for _, r in ipairs(map.terrain) do area = area + (r.max[1] - r.min[1]) * (r.max[2] - r.min[2]) end
  if area ~= #g.gridnav.blocked * g.gridnav.cell * g.gridnav.cell then bad("terrain rectangles do not cover the blocked cells exactly") end
  -- the cliffs take no lane, camp, boss, shop or structure away
  local near = walkable(map, src, M.BODY_RADIUS)
  local function reached(what, p, tolerance) if not near(p, tolerance) then bad(what .. ": not reachable on foot") end end
  for team, t in pairs(map.teams) do
    for lane, l in pairs(t.lanes) do for _, p in ipairs(l.waypoints) do reached(team .. " " .. lane .. " " .. p.source, p, M.WALK_STEP) end end
    for _, kind in ipairs({ "towers", "barracks", "general_towers", "base_units", "spawns" }) do
      for _, x in ipairs(t[kind]) do reached(team .. " " .. kind .. " " .. x.source, x.position, 4 * M.WALK_STEP) end
    end
    for _, k in ipairs({ "fort", "fountain" }) do if t[k] then reached(team .. " " .. k, t[k].position, 4 * M.WALK_STEP) end end
  end
  for _, c in ipairs(map.neutral_camps) do
    for _, u in ipairs(c.units) do reached(c.id .. " " .. u.unit, u.position, 2 * M.WALK_STEP) end
  end
  for _, x in ipairs(map.bosses) do reached("boss " .. x.unit, x.position, 2 * M.WALK_STEP) end
  for _, s in ipairs(map.shops) do if not s.outside_bounds then reached("shop " .. s.source, s.position, 4 * M.WALK_STEP) end end
  return problems
end

-- The map with x and y of every point swapped: points are the tables that start with two numbers.
-- The ground level rows are a grid and are transposed.
function M.orient(value)
  if type(value) ~= "table" then return value end
  local out = {}
  for k, v in pairs(value) do out[k] = M.orient(v) end
  if type(value[1]) == "number" and type(value[2]) == "number" then out[1], out[2] = value[2], value[1] end
  if value.tile and value.rows then
    out.rows = {}
    for i = 1, #value.rows[1] do
      local row = {}
      for j, line in ipairs(value.rows) do row[j] = line:sub(i, i) end
      out.rows[i] = table.concat(row)
    end
  end
  return out
end

function M.render(map)
  local header = "-- GENERATED by scripts/gen_nobu_map_content.lua from " .. M.SOURCE .. " (original history_nobu nobu.vmap); do not edit.\n" ..
    "-- Points are {original y, original x}: see Orientation in the generator.\n" ..
    "-- Included by templates.lua (nobu_map) and read by templates/moba_maps.lua for the nobu map (E187): see\n" ..
    "-- docs/plans/2026-10-28-history-nobu-full-port/nobu-map-comparison.md §5.\n"
  local body = serialize.serialize(map, header)
  return (body:gsub("^(.-)return ", "%1local data = ", 1)) .. "return function(ctx) return data end\n"
end

function M.main(argv)
  local opts = {}
  local i = 1
  while i <= #argv do
    local a = argv[i]
    if a == "--check" then opts.check = true
    elseif a == "--source" or a == "--out" then opts[a:sub(3)] = argv[i + 1]; i = i + 1
    else error("unknown argument " .. a) end
    i = i + 1
  end
  local src = dofile(opts.source or (b.root .. "/" .. M.SOURCE))
  local map = M.build(src)
  local problems = M.validate(map, src)
  if #problems > 0 then
    for _, p in ipairs(problems) do io.stderr:write(p, "\n") end
    io.stderr:write(#problems .. " problem(s)\n")
    return 1
  end
  local out = opts.out or (b.root .. "/" .. M.OUT)
  local text = M.render(M.orient(map))
  if opts.check then
    local f = io.open(out, "rb")
    local cur = f and f:read("a"); if f then f:close() end
    if cur ~= text then io.stderr:write(out .. " is stale; run scripts/gen_nobu_map_content.lua\n"); return 1 end
    print("OK: " .. out .. " is current")
    return 0
  end
  local f = assert(io.open(out, "wb")); f:write(text); f:close()
  print(("wrote %s: 2 teams, %d terrain rectangles, %d cliff rectangles, %d camps, %d trees"):format(out, #map.terrain, #map.cliffs, #map.neutral_camps, #map.trees))
  return 0
end

if rawget(_G, "GEN_NOBU_MAP_CONTENT_AS_MODULE") then return M end
os.exit(M.main(arg))
