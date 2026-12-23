-- The terrain data the Unreal presentation draws for nobu (scripts/gen_nobu_terrain.lua): up to date with
-- docs/character_pipeline/maps/nobu.lua, and in agreement with what the original mappers placed on it.
-- tools\lua\lua.exe scripts\tests\nobu_terrain_test.lua
package.path = 'scripts/?.lua;' .. package.path
GEN_NOBU_TERRAIN_AS_MODULE = true
local terrain = require('gen_nobu_terrain')
local map = assert(loadfile('docs/character_pipeline/maps/nobu.lua'))()
local g = map.tile_grid
local w = g.width + 1

local count = 0
local function test(name, fn) fn(); count = count + 1; print('PASS ' .. name) end

local water = {}
for _, k in ipairs(g.water) do water[k] = true end
-- highest and lowest ground height, in original z, over the tile a point stands on
local function ground(p)
  local i, j = (p[1] - g.origin[1]) // g.tile, (p[2] - g.origin[2]) // g.tile
  local low, high = math.huge, -math.huge
  for _, k in ipairs({ j * w + i, j * w + i + 1, (j + 1) * w + i, (j + 1) * w + i + 1 }) do
    k = math.tointeger(k)
    local z = 128 * (1 + g.vertex_levels[k + 1] - (water[k] and 1 or 0))
    low, high = math.min(low, z), math.max(high, z)
  end
  return low, high
end

test('generated_data_is_current', function()
  local f = assert(io.open(os.getenv('OM_NOBU_TERRAIN_INL') or terrain.OUT, 'rb')); local text = f:read('a'):gsub('\r\n', '\n'); f:close()
  assert(text == terrain.render(map), terrain.OUT .. ' is stale: run scripts/gen_nobu_terrain.lua')
end)

test('json_holds_the_same_arrays_as_the_unreal_file', function()
  local data = require('_bootstrap').lib('json').decode(terrain.render_json(map))
  local inl = terrain.render(map)
  local function numbers(name)
    local out = {}
    for n in inl:match(name .. '[%[%]%d]* = {(.-)};'):gmatch('%-?%d+') do out[#out + 1] = n end
    return table.concat(out, ',')
  end
  local function flat(list)
    local out = {}
    for _, v in ipairs(list) do
      if type(v) == 'table' then for _, x in ipairs(v) do out[#out + 1] = ('%d'):format(x) end else out[#out + 1] = ('%d'):format(v) end
    end
    return table.concat(out, ',')
  end
  for name, list in pairs({ Levels = data.levels, Water = data.water, RoadX = data.road_x, RoadY = data.road_y, Lanes = data.lanes, Trees = data.trees }) do
    assert(#list > 0 and numbers(name) == flat(list), name .. ' differs')
  end
end)

test('structures_and_bosses_stand_on_the_ground', function()
  local seen = 0
  for _, kind in ipairs({ 'towers', 'barracks', 'forts', 'bosses' }) do
    for _, unit in ipairs(map[kind]) do
      local low, high = ground(unit.position)
      local z = unit.position[3]
      assert(z >= low - 8 and z <= high + 40, ('%s %s at z %d, ground %d..%d'):format(kind, unit.name or unit.unit, z, low, high))
      seen = seen + 1
    end
  end
  assert(seen == 48, 'expected 48 units, saw ' .. seen)
end)

test('structures_stand_on_level_ground', function()
  for _, kind in ipairs({ 'towers', 'barracks', 'forts' }) do
    for _, unit in ipairs(map[kind]) do
      local low, high = ground(unit.position)
      assert(low == 128 and high == 128, ('%s %s stands on uneven ground %d..%d'):format(kind, unit.name, low, high))
    end
  end
end)

print(('nobu_terrain: %d passed'):format(count))
