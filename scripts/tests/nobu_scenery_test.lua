-- The decoration the Unreal presentation places on nobu (scripts/gen_nobu_scenery.lua).
-- tools\lua\lua.exe scripts\tests\nobu_scenery_test.lua
package.path = 'scripts/?.lua;' .. package.path
GEN_NOBU_SCENERY_AS_MODULE = true
local scenery = require('gen_nobu_scenery')
local map = assert(loadfile('docs/character_pipeline/maps/nobu.lua'))()
local count = 0
local function test(name, fn) fn(); count = count + 1; print('PASS ' .. name) end

test('two_fence_pieces_share_a_segment_and_an_odd_one_keeps_its_own', function()
  local rows = scenery.fences({ { 0, 0, 0 }, { 60, 0, 0 }, { 120, 0, 0 }, { 180, 0, 0 }, { 240, 0, 0 }, { 900, 0, 90 } })
  local length = 0
  for _, r in ipairs(rows) do length = length + r[5] end
  assert(#rows == 4 and length == 118 * 2 + 58 * 2, 'segments ' .. #rows .. ' length ' .. length)
end)

test('positions_and_directions_are_swapped_against_the_original', function()
  local items = scenery.items({ { origin = { 100, -200, 0 }, yaw = 30, props = { model = 'models/armycloth/armycloth.vmdl' } } },
    { tile_grid = { plants = { { 5, 7, 'thick' } } } })
  assert(#items == 2 and items[1][1] == 'BannerB' and items[1][2] == -200 and items[1][3] == 100 and items[1][4] == 60)
  assert(items[2][1] == 'Grass' and items[2][2] == 7 and items[2][3] == 5)
end)

test('json_holds_the_same_items_as_the_unreal_file', function()
  local function read(path) local f = assert(io.open(path, 'rb')); local text = f:read('a'); f:close(); return text end
  local data = require('_bootstrap').lib('json').decode(read(require('presentation_json').DIR .. 'nobu-scenery.json'))
  local n = 0
  for kind, x, y, yaw, size in read(scenery.OUT):gmatch('{EKind::(%a+),(%-?%d+),(%-?%d+),(%d+),(%d+)}') do
    n = n + 1
    local i = data.items[n]
    assert(i.kind == kind and i.x == tonumber(x) and i.y == tonumber(y) and i.yaw_deg == tonumber(yaw) and i.size == tonumber(size), 'item ' .. n)
  end
  assert(n > 0 and n == #data.items)
end)

test('generated_file_holds_every_plant_and_both_sides_banners', function()
  local f = assert(io.open(os.getenv('OM_NOBU_SCENERY_INL') or scenery.OUT, 'rb')); local text = f:read('a'); f:close()
  local seen = {}
  for kind, x, y, _, size in text:gmatch('{EKind::(%a+),(%-?%d+),(%-?%d+),(%d+),(%d+)}') do
    seen[kind] = (seen[kind] or 0) + 1
    assert(math.abs(tonumber(x)) <= 9000 and math.abs(tonumber(y)) <= 9000 and tonumber(size) > 0)
    -- side A holds the far left corner of the screen, side B the near right one
    if kind == 'BannerA' then assert(tonumber(x) > 0 and tonumber(y) < 0) end
    if kind == 'BannerB' then assert(tonumber(x) < 0 and tonumber(y) > 0) end
  end
  assert(seen.Grass == #map.tile_grid.plants and seen.BannerA == 95 and seen.BannerB == 95 and seen.Fence > 0)
end)
test('single_objects_swap_axes_face_the_camera_and_skip_the_spares_in_the_sky', function()
  local tent = 'models/props_debris/creep_camp001c.vmdl'
  local items = scenery.props({ { origin = { 100, -200, 0 }, yaw = 10, props = { model = tent } },
    { origin = { 1, 2, 1250 }, yaw = 0, props = { model = tent } }, { origin = { 14700, 2, 0 }, yaw = 0, props = { model = tent } }, { origin = { 5, 6, 0 }, yaw = 0, props = { model = 'other' } } })
  assert(#items == 1 and items[1][1] == 'Tent' and items[1][2] == -200 and items[1][3] == 100 and math.abs(items[1][4] - 180) <= 30)
end)

test('every_kind_of_single_object_is_placed', function()
  local f = assert(io.open(os.getenv('OM_NOBU_PROPS_INL') or scenery.PROPS_OUT, 'rb')); local text = f:read('a'); f:close()
  local seen, n = {}, 0
  for kind in text:gmatch('{EProp::(%a+),') do seen[kind] = true; n = n + 1 end
  for _, kind in pairs(scenery.PROPS) do assert(seen[kind[1]], kind[1] .. ' missing') end
  assert(n > 80)
end)
test('props_json_holds_the_same_objects_as_the_unreal_file', function()
  local f = assert(io.open(os.getenv('OM_NOBU_PROPS_INL') or scenery.PROPS_OUT, 'rb')); local text = f:read('a'); f:close()
  local items = {}
  for kind, x, y, yaw, size in text:gmatch('{EProp::(%a+),(%-?%d+),(%-?%d+),(%d+),(%d+)}') do
    items[#items + 1] = { kind, tonumber(x), tonumber(y), tonumber(yaw), tonumber(size) }
  end
  local data = require('_bootstrap').lib('json').decode(scenery.render_json(items, 'props-json'))
  assert(data.map == 'nobu' and data.format_version == 1 and data.generated_by == 'scripts/gen_nobu_scenery.lua --format props-json')
  assert(#items > 80 and #data.items == #items)
  for n, i in ipairs(items) do
    local d = data.items[n]
    assert(d.kind == i[1] and d.x == i[2] and d.y == i[3] and d.yaw_deg == i[4] and d.size == i[5], 'item ' .. n)
  end
end)
print(count .. ' passed')
