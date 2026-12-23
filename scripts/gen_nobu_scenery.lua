-- The fences, war banners and grass of the original nobu map as data of the Unreal presentation:
-- OmNobuScenery.inl, read by OmMapScenery.cpp. Decoration only; nothing here blocks or is sent anywhere.
--
--   tools\lua\lua.exe scripts\gen_nobu_scenery.lua [--source <history_nobu>] [--format inl|json|props|props-json] [--out FILE] [--check]
--
-- --format props writes the single objects (rocks, camps, boats) to OmNobuProps.inl.
-- --format props-json writes the same single objects to nobu-props.json for omfre (om-content).
-- --format json writes the same items for omfre (om-content) instead of the C++ array.
-- x and y are swapped against the original, like nobu_map.lua (gen_nobu_map_content.lua, Orientation).
-- Reads the placement (position, direction, kind) of the original map; no model or texture of it is used.
local source_path = debug.getinfo(1, "S").source:sub(2)
package.path = assert(source_path:match("^(.*)[/\\]")) .. "/?.lua;" .. package.path
local b = require("_bootstrap")
local M = {}
M.OUT = "omfue/Plugins/OmRuntime/Source/OmRuntime/Private/OmNobuScenery.inl"
M.FENCE = "models/props_debris/wood_fence001g.vmdl"
M.BANNERS = { ["models/armycloth/armycloth_u.vmdl"] = "BannerA", ["models/armycloth/armycloth.vmdl"] = "BannerB" }
-- The single objects: kind, size (backend units, OmMapScenery.h FPropModel) and, for what has a front, "camera": it looks
-- at the camera (from -x), turned a little by its original direction.
M.PROPS_OUT = "omfue/Plugins/OmRuntime/Source/OmRuntime/Private/OmNobuProps.inl"
M.PROPS = {
  ["models/props_rock/riveredge_rock007a.vmdl"] = { "Rock", 300 }, ["models/props_rock/riveredge_rock004a.vmdl"] = { "Rock", 200 },
  ["models/props_rock/riveredge_rock008a.vmdl"] = { "Rock", 250 }, ["maps/journey_assets/props/rocks/journey_stoneforest04.vmdl"] = { "Pillar", 330 },
  ["models/props_nature/cattails002.vmdl"] = { "Cattail", 130 }, ["models/props_debris/goldcoins_01.vmdl"] = { "Coins", 95 },
  ["models/props_gameplay/gold_bag.vmdl"] = { "Coins", 70 }, ["models/heroes/witchdoctor/witchdoctor_skull.vmdl"] = { "Bones", 85, "camera" },
  ["models/props_bones/bones_tintable_004.vmdl"] = { "Bones", 130, "camera" }, ["models/props_debris/camp_fire001.vmdl"] = { "CampFire", 120 },
  ["models/props_structures/bad_column_torch.vmdl"] = { "FireBasket", 180 }, ["models/props_structures/shopkeeper_table001.vmdl"] = { "ShopTable", 210, "camera" },
  ["models/props_structures/barrel_oct.vmdl"] = { "Barrel", 85, "camera" }, ["models/props_structures/barrel_fish.vmdl"] = { "Barrel", 85, "camera" },
  ["models/props_generic/barrel_stand_02.vmdl"] = { "Barrel", 85, "camera" }, ["models/props_debris/creep_camp001c.vmdl"] = { "Tent", 290, "camera" },
  ["models/props_debris/creep_camp001k.vmdl"] = { "Tent", 290, "camera" }, ["models/props_debris/creep_camp001g.vmdl"] = { "Rack", 190, "camera" },
  ["models/props_debris/creep_camp001h.vmdl"] = { "Rack", 190, "camera" }, ["models/props_debris/creep_camp001o.vmdl"] = { "Rack", 190, "camera" },
  ["models/props_wildlife/wildlife_turtle001.vmdl"] = { "Turtle", 190, "camera" }, ["models/props_generic/chest_treasure_02_open.vmdl"] = { "Chest", 150, "camera" },
  ["models/props_mines/bridge_mines001.vmdl"] = { "Bridge", 520 }, ["models/props_debris/wooden_boat001.vmdl"] = { "Boat", 300 },
  ["models/props_structures/boat_dragonknight.vmdl"] = { "Ship", 760 }, ["models/props_structures/ship_broken001.vmdl"] = { "Wreck", 700 },
  ["maps/reef_assets/models/props/camp/darkreef_giantclam001.vmdl"] = { "Clam", 230, "camera" },
}
-- The original keeps a few spare objects far above and beside the map.
M.PROP_CEILING = 1000
M.PROP_REACH = 8900
M.FENCE_LINK = 95    -- original fence pieces this close (units) stand in one row
M.FENCE_PIECE = 58   -- length of one original piece
M.BANNER_HEIGHT = 230
M.GRASS_WIDTH = { sparse = 80, moderate = 105, thick = 135 }

local function round(x) return math.floor(x + 0.5) end

-- Rows of neighbouring fence pieces, two original pieces under each of our wider segments.
function M.fences(points)
  local used, out = {}, {}
  local function nearest(p)
    local best, best_d
    for i, q in ipairs(points) do
      if not used[i] then
        local d = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
        if d <= M.FENCE_LINK and (not best_d or d < best_d) then best, best_d = i, d end
      end
    end
    return best, best_d
  end
  local function neighbours(i)
    local n = 0
    for k, q in ipairs(points) do
      if k ~= i and not used[k] and math.sqrt((q[1] - points[i][1]) ^ 2 + (q[2] - points[i][2]) ^ 2) <= M.FENCE_LINK then n = n + 1 end
    end
    return n
  end
  local function walk(i)
    while i do
      used[i] = true
      local p = points[i]
      local k, d = nearest(p)
      if k and d > 1 then
        used[k] = true
        local q = points[k]
        out[#out + 1] = { "Fence", round((p[1] + q[1]) / 2), round((p[2] + q[2]) / 2),
          round(math.deg(math.atan(q[2] - p[2], q[1] - p[1]))), round(d + M.FENCE_PIECE) }
        i = nearest(q)
      else
        out[#out + 1] = { "Fence", round(p[1]), round(p[2]), round(p[3]), M.FENCE_PIECE }
        i = k
      end
    end
  end
  for want = 1, 2 do -- the ends of the rows first, then what is left (closed rings)
    for i = 1, #points do
      if not used[i] and (want == 2 or neighbours(i) <= 1) then walk(i) end
    end
  end
  return out
end

function M.items(entities, map)
  local fences, out = {}, {}
  for _, e in ipairs(entities) do
    local model = e.props and e.props.model
    local yaw = 90 - (e.yaw or 0) -- a direction with x and y swapped
    if model == M.FENCE then fences[#fences + 1] = { e.origin[2], e.origin[1], yaw } end
    if M.BANNERS[model] then
      out[#out + 1] = { M.BANNERS[model], round(e.origin[2]), round(e.origin[1]), round(yaw), M.BANNER_HEIGHT }
    end
  end
  for _, f in ipairs(M.fences(fences)) do out[#out + 1] = f end
  for n, p in ipairs(map.tile_grid.plants) do
    out[#out + 1] = { "Grass", p[2], p[1], (n * 137) % 360, assert(M.GRASS_WIDTH[p[3]], "unknown plant " .. tostring(p[3])) }
  end
  for _, i in ipairs(out) do i[4] = i[4] % 360 end
  table.sort(out, function(x, y)
    for k = 1, 5 do if x[k] ~= y[k] then return x[k] < y[k] end end
    return false
  end)
  return out, #fences
end

function M.props(entities)
  local out = {}
  for _, e in ipairs(entities) do
    local kind = e.props and M.PROPS[e.props.model]
    if kind and e.origin[3] < M.PROP_CEILING and math.max(math.abs(e.origin[1]), math.abs(e.origin[2])) <= M.PROP_REACH then
      local yaw = round(90 - (e.yaw or 0)) % 360
      if kind[3] == "camera" then yaw = (180 + yaw % 60 - 30) % 360 end
      out[#out + 1] = { kind[1], round(e.origin[2]), round(e.origin[1]), yaw, kind[2] }
    end
  end
  table.sort(out, function(x, y)
    for k = 1, 5 do if x[k] ~= y[k] then return x[k] < y[k] end end
    return false
  end)
  return out
end

function M.render_props(items)
  local lines = {
    "// GENERATED by scripts/gen_nobu_scenery.lua --format props from the original nobu.vmap; do not edit.",
    "// Kind, x, y (backend units, swapped against the original), yaw in degrees, size (OmMapScenery.h, FProp).",
    "constexpr FProp NobuProps[] = {" }
  for _, i in ipairs(items) do lines[#lines + 1] = ("\t{EProp::%s,%d,%d,%d,%d},"):format(table.unpack(i)) end
  lines[#lines + 1] = "};"
  return table.concat(lines, "\n") .. "\n"
end

function M.render(items)
  local lines = {
    "// GENERATED by scripts/gen_nobu_scenery.lua from the original nobu.vmap; do not edit.",
    "// Kind, x, y (backend units, swapped against the original), yaw of the long side in degrees,",
    "// size: length of a fence, height of a banner, width of a grass clump.",
    "constexpr FItem Nobu[] = {" }
  for _, i in ipairs(items) do lines[#lines + 1] = ("\t{EKind::%s,%d,%d,%d,%d},"):format(table.unpack(i)) end
  lines[#lines + 1] = "};"
  return table.concat(lines, "\n") .. "\n"
end

-- The same items as JSON for omfre: kind, x, y, yaw_deg, size as above.
function M.render_json(items, format)
  local rows = {}
  for n, i in ipairs(items) do rows[n] = { fields = { { "kind", i[1] }, { "x", i[2] }, { "y", i[3] }, { "yaw_deg", i[4] }, { "size", i[5] } } } end
  return require("presentation_json").render({ { "generated_by", "scripts/gen_nobu_scenery.lua --format " .. (format or "json") }, { "format_version", 1 },
    { "map", "nobu" }, { "items", rows } })
end

function M.main(argv)
  local source, out, check, json, props = nil, nil, false, false, false
  local i = 1
  while i <= #argv do
    if argv[i] == "--out" then i = i + 1; out = assert(argv[i], "--out needs a file")
    elseif argv[i] == "--source" then i = i + 1; source = assert(argv[i], "--source needs a folder")
    elseif argv[i] == "--check" then check = true
    elseif argv[i] == "--format" then
      i = i + 1
      assert(argv[i] == "inl" or argv[i] == "json" or argv[i] == "props" or argv[i] == "props-json", "--format is inl, json, props or props-json")
      json, props = argv[i]:match("json$") ~= nil, argv[i]:match("^props") ~= nil
    else error("unknown argument " .. argv[i]) end
    i = i + 1
  end
  out = out or b.root .. "/" .. (json and require("presentation_json").DIR .. (props and "nobu-props.json" or "nobu-scenery.json") or props and M.PROPS_OUT or M.OUT)
  source = source or b.lib("platform").require_local_path("history_nobu_root", "OMOBA_HISTORY_NOBU_ROOT",
    "The history_nobu checkout (--source)")
  local entities = require("nobu_map.world").entities(source .. "/content/dota_addons/nobu", "maps/nobu.vmap")
  local items, fences = M.items(entities, dofile(b.root .. "/docs/character_pipeline/maps/nobu.lua"))
  local text, count = (json and M.render_json or M.render)(items), {}
  for _, item in ipairs(items) do count[item[1]] = (count[item[1]] or 0) + 1 end
  if props then items = M.props(entities); text = json and M.render_json(items, "props-json") or M.render_props(items); print("props " .. #items)
  else print(("fence %d (from %d) banner %d+%d grass %d"):format(count.Fence, fences, count.BannerA, count.BannerB, count.Grass)) end
  if check then
    local f = io.open(out, "rb"); local now = f and f:read("a"):gsub("\r\n", "\n"); if f then f:close() end
    if now ~= text then io.stderr:write("stale: " .. out .. "\n"); return 1 end
    print("up to date"); return 0
  end
  local f = assert(io.open(out, "wb")); f:write(text); f:close()
  print("wrote " .. out); return 0
end

if rawget(_G, "GEN_NOBU_SCENERY_AS_MODULE") then return M end
os.exit(M.main(arg))
