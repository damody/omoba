STATUS_CUES_AS_MODULE = true
package.path = "scripts/?.lua;" .. package.path
local M = require("status_cues")
local checks = 0
local function ok(cond, name) assert(cond, name); checks = checks + 1 end

local t, ambiguous = M.table_of({
  { name = "hero", value = { abilities = {
    { id = "q", statuses = {
      { id = "q_glow", cue = "q_glow_fx" },
      { id = "q_guard", runtime_id = "q_guard:{caster}", cue = "q_guard_fx" },
      { id = "q_plain" },
      { id = "q_orb", runtime_id = "attack_orb:q", cue = "orb_fx" },
      { id = "shared", cue = "hero_fx" },
    } },
  } } },
  { name = "items/x.lua", value = { items = {
    { id = "item_sake", statuses = { { id = "sake_haste", runtime_id = "Passive_sake", cue = "sake_glow" } } },
    { id = "item_other", statuses = { { id = "shared", cue = "item_fx" } } },
    { id = "item_root", statuses = { { id = "net", cue = "net_fx" } } },
    { id = "item_root2", statuses = { { id = "net" } } },
  } } },
})
ok(t.q_glow == "q_glow_fx", "a status by its id")
ok(t.q_guard == "q_guard_fx" and t["q_guard:{caster}"] == nil, "a per-source status by its id, not its runtime id")
ok(t.sake_haste == "sake_glow" and t.Passive_sake == nil, "an item status by its id")
ok(t.shared == nil and t.net == nil, "an id with different cues shows none")
ok(#ambiguous == 2 and ambiguous[1] == "net" and ambiguous[2] == "shared", "ambiguous ids are listed")
ok(t.q_plain == nil, "no cue, no row")
ok(t.q_orb ~= nil, "an attack orb's status with a cue has its row (稻姬 蠍毒箭)")
local cue_only = M.cue_only_of({ { name = "hero", value = { abilities = { { id = "w", statuses = {
  { id = "w_ambient", visibility = "hidden", cue = "w_ambient_fx" },
  { id = "w_buff", visibility = "buff", cue = "w_buff_fx" },
  { id = "w_quiet", visibility = "hidden" },
  { id = "w_orb", visibility = "hidden", runtime_id = "attack_orb:w", cue = "orb_fx" },
} } } } } })
ok(#cue_only == 2 and cue_only[1] == "w_ambient" and cue_only[2] == "w_orb", "a hidden status with a cue is cue-only, an attack orb's too; a buff and a hidden status without a cue are not")
local looks = M.looks_of({ { name = "a", value = { statuses = {
  { id = "h1", visibility = "hidden", cue = "h1_fx" }, { id = "h2", visibility = "hidden", cue = "x" } } } },
  { name = "b", value = { statuses = { { id = "h2", visibility = "hidden", cue = "y" } } } } })
ok(looks.h1 == "h1_fx" and looks.h2 == nil, "a hidden status's look; one id with two looks shows none")
local text = M.looks_lua(looks)
ok(text:find('["h1"] = "h1_fx",', 1, true) and load(text)()({}).h1 == "h1_fx", "the generated template is a content builder")
print("status_cues_test: " .. checks .. " checks passed")
