ITEM_SPOTLIGHT_AS_MODULE = true
package.path = "scripts/?.lua;" .. package.path
local M = require("item_spotlight")
local checks = 0
local function ok(cond, name) assert(cond, name); checks = checks + 1 end

local catalog = { items = {
  { id = "item_bomb", v3 = { bot = { kind = "enemy_point" }, text = { zh_TW = { name = "炸彈", rendered = "使用：投擲炸彈。" } } } },
  { id = "item_drink", v3 = { bot = { kind = "self_engage" }, text = { zh_TW = { name = "酒", rendered = "使用：加速。" } } } },
  { id = "item_heal", v3 = { bot = { kind = "ally_heal" }, text = { en = { name = "Heal" } } } },
  { id = "item_ring", v3 = { text = { zh_TW = { name = "戒指" } } } },
} }
local slots = M.slots(catalog, { "item_bomb", "item_drink", "item_heal" })
ok(#slots == 3 and slots[1].item_slot == 0 and slots[3].item_slot == 2, "one inventory slot per item, in order")
ok(slots[1].kind == "item" and slots[1].team == "enemy" and slots[1].target == "point", "a thrown item aims at the enemy's point")
ok(slots[2].team == "self" and slots[2].target == "none", "a self item has no target")
ok(slots[3].team == "ally" and slots[3].target == "unit" and slots[3].name == "Heal", "an ally item targets the ally; English name fallback")
ok(not pcall(M.slots, catalog, { "item_ring" }), "a passive item has nothing to press")
ok(not pcall(M.slots, catalog, { "item_nothing" }), "an unknown item is refused")
ok(not pcall(M.slots, catalog, {}), "at least one item")
ok(M.registry_id("item_napalm_bomb") == "napalm_bomb", "the authority's id drops the catalog prefix")

-- Combined items start from their components (the shop refuses a recipe without them).
local crafted = { items = {
  { id = "item_cloth" }, { id = "item_ingot" }, { id = "item_orb" },
  { id = "item_boots", recipe = { components = { "item_cloth", "item_ingot" } }, v3 = { bot = { kind = "self_engage" }, text = { en = { name = "Boots" } } } },
  { id = "item_boots_1", recipe = { components = { "item_orb", "item_boots" } }, v3 = { bot = { kind = "self_engage" }, text = { en = { name = "Boots+" } } } },
  { id = "item_bomb", v3 = { bot = { kind = "enemy_point" }, text = { en = { name = "Bomb" } } } },
} }
local start, slot_of = M.placement(crafted, { "item_bomb", "item_boots_1" })
ok(table.concat(start, ",") == "item_bomb,item_orb,item_cloth,item_ingot,item_boots,item_boots_1", "components first, depth first")
ok(slot_of.item_bomb == 0 and slot_of.item_boots_1 == 1 and slot_of.item_boots == nil, "the combined item takes the first slot its components freed")
local crafted_slots = M.slots(crafted, { "item_bomb", "item_boots_1" })
ok(crafted_slots[2].item_slot == 1 and crafted_slots[2].name == "Boots+", "the script presses the slot the item ends in")
local both = M.slots(crafted, { "item_boots", "item_boots_1" })
ok(both[1].item_slot ~= both[2].item_slot, "a shown item that is also a component is built again for the recipe")

local stage = { players = { { player_id = 1, hero = "saika_magoichi" }, { player_id = 2, hero = "x" } }, showcase = { start_level = 16 } }
local text = M.recipe(stage, "oichi", { "item_bomb", "item_drink" })
local recipe = assert(load(text))()
ok(recipe.players[1].hero == "oichi" and recipe.players[2].hero == "x", "the demonstrator plays the chosen hero")
ok(recipe.showcase.start_items["1"][1] == "bomb" and recipe.showcase.start_items["1"][2] == "drink", "start items by authority id")
ok(recipe.showcase.start_level == 16, "the rest of the stage is kept")
-- --attack: a basic attack segment after the items, held that long; an item with nothing to press only sits in
-- the inventory (it shows through the attacks); without --attack such an item is refused.
local passive = { items = { { id = "item_claw", name = "Claw", v3 = { kind = "item" } } } }
for _, row in ipairs(catalog.items or {}) do passive.items[#passive.items + 1] = row end
local with_attack = M.slots(passive, { "item_bomb", "item_claw" }, 12)
ok(#with_attack == 2 and with_attack[1].id == "item_bomb" and with_attack[2].kind == "attack" and with_attack[2].hold == 12,
  "the item, then the attack segment held 12 s")
ok(#M.slots(passive, { "item_claw" }, 8) == 1, "an on-hit item alone: just the attack segment")
ok(not pcall(M.slots, passive, { "item_claw" }), "without --attack an item with nothing to press is refused")
ok(M.ATTACK_SLOT.hold == nil, "the shared attack slot is not changed")
-- Every bot kind of the v3 vocabulary has an aim (hero spotlights read it too).
local kinds = dofile("docs/character_pipeline/tools/v3_bot.lua").KINDS
for kind in pairs(kinds) do ok(M.AIM[kind] ~= nil, "the spotlight aims bot kind " .. kind) end
-- E630: the casts needing a stage prop are marked for the prop stage.
ok(M.AIM.ally_anchor_point.team == "ally_anchor" and M.AIM.ally_anchor_point.props, "c19 奇襲 aims at an allied unit prop")
ok(M.AIM.self_area_corpses.team == "self" and M.AIM.self_area_corpses.props, "b23 亡靈之契 is a self cast near a body prop")
-- A short ally item (浪人十手, 200): the ally stand-in moves beside the demonstrator, within reach on its
-- way to the enemy stand-in; a long one (月鏡, 700) keeps the stage's place.
local function spot_stage() return { showcase = { placements = { ["1"] = { 2300, 2400 }, ["2"] = { 2300, 2160 }, ["6"] = { 2300, 2640 } } } } end
local ranged = {
  item_jitte = { v3 = { bot = { kind = "ally_engage" }, values = { { name = "cast_range", ranks = { "200" } } } } },
  item_mirror = { v3 = { bot = { kind = "ally_heal" }, values = { { name = "cast_range", ranks = { "700" } } } } },
  item_bomb = { v3 = { bot = { kind = "enemy_point" }, values = { { name = "cast_range", ranks = { "150" } } } } },
}
ok(M.cast_range(ranged.item_jitte) == 200 and M.cast_range({}) == nil, "the published cast range")
local short = spot_stage()
local beside = M.ally_place(short, ranged, { "item_jitte" })
ok(beside and beside[1] == 2200 and beside[2] == 2400 and short.showcase.placements["2"] == beside, "a 200 ally item: the ally 100 beside the place")
ok(math.type(beside[1]) == "integer", "an integer place")
local long = spot_stage()
ok(M.ally_place(long, ranged, { "item_mirror" }) == nil and long.showcase.placements["2"][2] == 2160, "a 700 ally item keeps the stage")
local enemy_only = spot_stage()
ok(M.ally_place(enemy_only, ranged, { "item_bomb" }) == nil and enemy_only.showcase.placements["2"][2] == 2160, "an enemy item keeps the ally place")
print("item_spotlight_test: " .. checks .. " checks passed")
