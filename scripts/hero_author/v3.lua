-- Package schema v3 documents in the hero build (M1, docs/character_pipeline/schema/
-- v3-content-model-proposal.md §2.3). A package that carries v3.lua (the hero's single authoring
-- source; values, text and the data behavior) gets, per ability:
--   v3           the compiled block (values with Fixed64 raw, info line, parsed text)
--   description  the zh_TW template rendered with every rank (deprecated field)
--   extras       every static v3 value by its v3 name, plus `v2_key` aliases for the
--                host contract keys (charges.max_key, targeting_shape.radius_key, ...)
--   levels       cooldown / mana / cast point / range / required level from the info line
-- The v2 abilities.lua numbers stay until M5; any that differ from the kit fail the build,
-- and every extras key the package's Rust handlers read must exist.
local M = {}

-- root: the repo root (its docs/character_pipeline/tools holds the v3 validator and compiler).
local function tools_dir(root) return root .. "/docs/character_pipeline/tools" end

local loaded = {}
local function modules(repo_root)
  local root = tools_dir(repo_root)
  if not loaded[root] then
    PACKAGE_V3_AS_MODULE = true
    local v3 = dofile(root .. "/package_v3.lua")
    PACKAGE_V3_AS_MODULE = nil
    loaded[root] = { validator = v3, compiler = dofile(root .. "/v3_compile.lua") }
  end
  return loaded[root]
end

-- a direction is cast at a point like a vector (the same as generate.lua's TARGET_TYPE); unit_or_point
-- as is (line B c38a574a: a unit clicked is checked as a unit target, anything else as a point;
-- v3_rust.lua reads `cx.target_point()`, a unit's position, E338); its unit_target / heroes-only
-- wait for the content model to take them on a unit_or_point
-- a tree target is a point the host snaps to a standing tree's centre (targets_tree, line B E403)
local V3_TARGET_TYPE = { none = "none", unit = "unit", point = "point", direction = "point", vector = "point", unit_or_point = "unit_or_point", tree = "point" }
local CHANNEL_ANCHOR = { none = "self", point = "point", vector = "point", unit = "unit" }

-- A v3 channel (`cast.channel_time`) as the host's pulse channel (omoba-content-model
-- ChannelDelivery): `on_channel_tick` every its `interval` for the channel's time, or, without
-- ticks, the fewest equal pulses of at most 10 s (the host's longest interval) that span it.
-- Writes the per-rank extras channel_interval / channel_pulses / channel_radius into `extras`.
local function channel_delivery(id, ab, extras, max_level)
  local function per_rank(expr, what)
    local name = type(expr) == "string" and expr:match("^%$([%w_]+)$")
    local nums = assert(name and extras[name], id .. ": channel " .. what .. " must be one plain value ($name), got " .. tostring(expr))
    local out = {}
    for i = 1, max_level do out[i] = assert(nums[i] or nums[#nums], id .. ": " .. name .. " has no rank " .. i) end
    return out
  end
  local time = per_rank(ab.cast.channel_time, "channel_time")
  local tick = ab.events and ab.events.on_channel_tick
  local interval, pulses = {}, {}
  for i = 1, max_level do
    if tick then
      interval[i] = per_rank(tick.interval, "on_channel_tick.interval")[i]
      pulses[i] = math.floor(time[i] / interval[i] + 1e-6)
    else
      pulses[i] = math.ceil(time[i] / 10 - 1e-6)
      interval[i] = time[i] / pulses[i]
    end
    assert(pulses[i] >= 1, id .. ": channel shorter than one pulse")
  end
  local target = ab.target or { type = "none" }
  -- the host's channel area: the cast's aoe radius, else none (0)
  local radius = target.aoe_radius ~= nil and per_rank(target.aoe_radius, "target.aoe_radius") or nil
  if not radius then radius = {} for i = 1, max_level do radius[i] = 0 end end
  extras.channel_interval, extras.channel_pulses, extras.channel_radius = interval, pulses, radius
  local anchor = assert(CHANNEL_ANCHOR[target.type or "none"], id .. ": no channel anchor for target " .. tostring(target.type))
  return { anchor = anchor, interval_key = "channel_interval", pulses_key = "channel_pulses",
    radius_key = anchor ~= "unit" and "channel_radius" or nil }
end
local function has(list, v)
  for _, x in ipairs(list or {}) do if x == v then return true end end
  return false
end

-- `cost.charges` as the host's stored charges (omoba-content-model AbilityCharges): `max` and
-- `restore` name per-rank values (the row's extras), the uses start full, one per caster;
-- `on_rank_up = "keep_restart"` is the extras flag the host reads (comp/hero.rs KEEP_COUNT_KEY).
-- Any other form stops the build rather than lose the rule.
local function charges_delivery(id, ab, extras, max_level)
  local ch = ab.cost and ab.cost.charges
  if ch == nil then return nil end
  local function key(v, what)
    local name = type(v) == "string" and v:match("^%s*%$([%w_]+)%s*$")
    assert(name and extras[name], id .. ": charges." .. what .. " must name a per-rank value, got " .. tostring(v))
    return name
  end
  for k in pairs(ch) do
    assert(k == "max" or k == "restore" or k == "initial" or k == "scope" or k == "on_rank_up", id .. ": charges." .. tostring(k) .. " has no host form")
  end
  local max_key, recharge_key = key(ch.max, "max"), key(ch.restore, "restore")
  assert(ch.initial == nil or ch.initial == ch.max, id .. ": charges.initial other than max has no host form")
  assert(ch.scope == nil or ch.scope == "instance", id .. ": charges.scope " .. tostring(ch.scope) .. " has no host form")
  assert(ch.on_rank_up == nil or ch.on_rank_up == "keep_restart", id .. ": charges.on_rank_up " .. tostring(ch.on_rank_up) .. " has no host form")
  if ch.on_rank_up == "keep_restart" then
    local flag = {}
    for i = 1, max_level do flag[i] = 1 end
    extras.custom_charges_rank_up_keep_count = flag
  end
  return { max_key = max_key, recharge_key = recharge_key }
end

-- The content row of an ability that only the v3 document has (a test hero's every ability, a
-- hero's `slot = "sub"` ability that swap_abilities brings in): levels, extras and text from the
-- compiled document. opts.ue: the row's `ue` table (test heroes are UE native-only).
-- a quoted value of a single rank (a document-wide or template number) repeated to the quoting block's ranks
-- (om_codegen: every value of a block has its max level's ranks; the tooltip shows one number when they are equal)
local function fit_ranks(value, n)
  if value.per == "hero_level" or type(value.ranks) ~= "table" or #value.ranks ~= 1 or (n or 1) <= 1 then return value end
  local out = {}
  for k, v in pairs(value) do out[k] = v end
  out.ranks, out.raw = {}, {}
  for i = 1, n do out.ranks[i] = value.ranks[1]; out.raw[i] = value.raw and value.raw[1] end
  return out
end

function M.ability_row(package, ab, compiled, opts)
  local id = ab.id
  local block = assert(compiled.abilities[id], package .. ": v3 has no compiled ability " .. id)
  local target = ab.target or { type = "none" }
  local levels = {}
  for i, lv in ipairs(assert(compiled.levels[id], id .. ": no levels")) do
    levels[i] = { cooldown = lv.cooldown or 0, mana_cost = lv.mana_cost or 0, cast_time = lv.cast_time or 0,
      range = lv.range or 0, required_hero_level = lv.required_hero_level }
  end
  local extras = {}
  for name, nums in pairs(compiled.extras[id] or {}) do
    if not M.RESERVED[name] then extras[name] = nums end
  end
  local channel = ab.cast and ab.cast.channel_time ~= nil and channel_delivery(id, ab, extras, block.max_level) or nil
  local charges = charges_delivery(id, ab, extras, block.max_level)
  -- a line the bot aims (v3_bot enemy_line): the host's line shape reads the width from extras
  -- `shape_width` (bots/abilities.rs), the named value times its scale (a radius is half a width)
  local targeting_shape
  local bot = block.bot
  if type(bot) == "table" and bot.kind == "enemy_line" and bot.line_width then
    local nums = bot.line_width_owner and (compiled.extras[bot.line_width_owner] or {})[bot.line_width] or extras[bot.line_width]
    assert(nums, id .. ": bot line width `" .. bot.line_width .. "` has no per-rank numbers")
    assert(extras.shape_width == nil, id .. ": a value named shape_width collides with the line width")
    local widths = {}
    for i, n in ipairs(nums) do widths[i] = n * (bot.line_width_scale or 1) end
    extras.shape_width = widths
    targeting_shape = { kind = "line", width_key = "shape_width" }
  end
  -- A text can quote a value of the whole document (shared), a unit template or a status ({shared.hp_gate},
  -- {b07e_cannon.hp}). The game's catalog carries no owners, so the ability carries the values it quotes, as an
  -- item does (gen_item_v3.lua; Om.Runtime.TooltipBridgeCatalog: "{shared.hp_gate} has no value", 2026-11-18).
  local quoted = {}
  for _, text in pairs(block.text or {}) do
    for _, piece in ipairs(type(text) == "table" and text.pieces or {}) do
      local owner = piece.owner and piece.owner ~= id and (compiled.owner_values or {})[piece.owner]
      if owner then
        quoted[piece.owner] = quoted[piece.owner] or {}
        quoted[piece.owner][piece.value] = true
      end
    end
  end
  for owner, names in pairs(quoted) do
    block.owner_values = block.owner_values or {}
    block.owner_values[owner] = {}
    for _, value in ipairs(compiled.owner_values[owner].values) do
      if names[value.name] then table.insert(block.owner_values[owner], fit_ranks(value, block.max_level)) end
    end
  end
  return {
    id = id,
    authored_package = package,
    display_name = block.text.zh_TW.name,
    description = compiled.description[id],
    -- the host's ability type, as the authored rows have it: a toggle is one (its cast toggles,
    -- event.ability.is_toggle), an ultimate by its tag
    ability_type = ab.kind == "passive" and "passive" or ab.kind == "toggle" and "toggle"
      or has(ab.tags, "ultimate") and "ultimate" or "active",
    target_type = assert(V3_TARGET_TYPE[target.type], id .. ": unmapped v3 target type " .. tostring(target.type)),
    unit_target = target.type == "unit" and (target.team == "ally" or target.team == "enemy") and target.team or nil,
    pierces_magic_immunity = has(block.ability_flags, "pierce_magic_immune") or nil,
    targets_tree = target.type == "tree" or nil,
    -- a unit target of heroes only: the host refuses any other unit on every cast path (a pulse
    -- channel runs no execute; line B E414)
    targets_heroes_only = target.type == "unit" and type(target.types) == "table" and #target.types == 1
      and target.types[1] == "hero" or nil,
    -- `requires.has_status`: the status the caster must hold; a bot casts only then (line B E472)
    requires_status = type(ab.requires) == "table" and type(ab.requires.has_status) == "string" and ab.requires.has_status or nil,
    -- tag `no_cast_trigger`: its casts are not "an ability used" for hooks that exclude it
    -- (the host's EVENT_ABILITY_TAG reads this row; line B 55577725)
    no_cast_trigger = has(ab.tags, "no_cast_trigger") or nil,
    cast_type = channel and "channeled" or "instant",
    channel = channel,
    charges = charges,
    targeting_shape = targeting_shape,
    max_level = block.max_level,
    levels = levels,
    extras = extras,
    ue = opts and opts.ue or nil,
    -- the compiled v3 block (status dispel classes, values, text: V3_CATALOG_JSON)
    v3 = block,
  }
end

-- Validates and compiles a package's v3.lua table; errors name the first problems.
function M.compile(repo_root, kit)
  local m = modules(repo_root)
  local errors = m.validator.validate_doc(kit)
  assert(#errors == 0, "v3.lua is not a valid v3 document:\n" .. table.concat(errors, "\n", 1, math.min(#errors, 20)))
  assert(kit.kind == "hero" or kit.kind == "items", "v3.lua must be a hero or item document")
  return m.compiler.compile(kit, { names = m.compiler.item_names(repo_root .. "/docs/character_pipeline/items") })
end

-- Host contract keys an entry references (omoba-content-model *_key fields).
function M.host_keys(entry)
  local keys = {}
  local function add(k) if type(k) == "string" then keys[k] = true end end
  add(entry.targeting_reach_key)
  for _, field in ipairs({ "targeting_shape", "channel", "charges", "cast_cooldown_refund", "attack_orb" }) do
    local t = entry[field]
    if type(t) == "table" then
      for k, v in pairs(t) do if type(k) == "string" and k:match("_key$") then add(v) end end
    end
  end
  return keys
end

-- Extras keys omoba-core reads by name (not through a *_key field): kept under their v2
-- name whenever the v2 generator emitted them.
M.ENGINE_KEYS = {
  summon_owner_cap = true,                       -- omoba-core summon_owner_cap.rs EXTRA_KEY
  attack_orb_attack_speed_slow_constant = true,  -- omoba-core attack_orb.rs ATTACK_SPEED_CONSTANT_KEY
}

-- omoba-core AbilityLevelData flattens extras next to these per-rank fields, so an extras key
-- may not reuse them; the kit's cooldown / mana cost already become `levels`.
M.RESERVED = { cooldown = true, mana_cost = true, cast_time = true, range = true,
  cast_interrupt_on_damage = true, required_hero_level = true }

-- The v2 generator stores a few host keys converted; an alias gets the same conversion.
local CONVERT = {
  shape_half_angle = function(v) return math.rad(v) end,
  attack_orb_move_slow = function(v) return v / 100 end,
  attack_orb_attack_slow = function(v) return v / 100 end,
}

local function same(a, b)
  return math.abs(a - b) <= 1e-6 * math.max(1, math.abs(a), math.abs(b))
end

local function list_text(t)
  local out = {}
  for i, v in ipairs(t or {}) do out[i] = tostring(v) end
  return "{" .. table.concat(out, ", ") .. "}"
end

-- entry: the v2 ability_entry result; compiled: M.compile result. Mutates entry.
function M.apply(entry, compiled)
  local id = entry.id
  local block = compiled.abilities[id]
  assert(block, "v3.lua has no ability " .. id)
  assert(block.max_level == entry.max_level, id .. ": kit max_level " .. block.max_level .. " differs from abilities.lua " .. entry.max_level)
  local v2_extras = entry.extras or {}
  local extras = {}
  for name, nums in pairs(compiled.extras[id] or {}) do
    if not M.RESERVED[name] then extras[name] = nums end
  end
  local host = M.host_keys(entry)
  for key in pairs(M.ENGINE_KEYS) do if v2_extras[key] then host[key] = true end end
  for _, row in ipairs(block.values or {}) do
    if row.v2_key then
      assert(row.ranks, id .. ": value " .. row.name .. " has v2_key but no static ranks")
      assert(not host[row.v2_key] or extras[row.v2_key] == nil or row.v2_key == row.name,
        id .. ": v2_key " .. row.v2_key .. " collides with a v3 value name")
      local conv = CONVERT[row.v2_key] or function(v) return v end
      local nums = {}
      for i = 1, entry.max_level do nums[i] = conv(compiled.extras[id][row.name][i] or compiled.extras[id][row.name][1]) end
      local old = v2_extras[row.v2_key]
      if old then
        for i = 1, entry.max_level do
          assert(same(nums[i], old[i]), id .. ": v3 " .. row.name .. " " .. list_text(nums) .. " differs from abilities.lua "
            .. row.v2_key .. " " .. list_text(old) .. " (fix the v2 copy, the kit is the source)")
        end
      end
      -- only host contract keys keep their v2 name; handlers read the v3 name
      if host[row.v2_key] then extras[row.v2_key] = nums end
    end
  end
  -- omoba-core reads the stored-charges rank-up policy as an extras flag (comp/hero.rs KEEP_COUNT_KEY)
  local mapped = {}
  if block.charges_on_rank_up == "keep_restart" then
    local flag = {}
    for i = 1, entry.max_level do flag[i] = 1 end
    local old = v2_extras.custom_charges_rank_up_keep_count
    if old then for i = 1, entry.max_level do assert(same(old[i], 1), id .. ": abilities.lua charges_rank_up_keep_count is not 1") end end
    extras.custom_charges_rank_up_keep_count = flag
    mapped.custom_charges_rank_up_keep_count = true
  end
  -- every number the v2 generator emitted must have a v3 home (no number left behind)
  for _, row in ipairs(block.values or {}) do if row.v2_key then mapped[row.v2_key] = true end end
  local orphans = {}
  for key in pairs(v2_extras) do if not mapped[key] then orphans[#orphans + 1] = key end end
  table.sort(orphans)
  assert(#orphans == 0, id .. ": abilities.lua numbers without a kit value (add v2_key to the value that replaces each): "
    .. table.concat(orphans, ", "))
  for key in pairs(host) do
    assert(extras[key], id .. ": host key " .. key .. " needs a kit value with v2_key = \"" .. key .. "\"")
  end
  for name, nums in pairs(extras) do
    for i = 1, entry.max_level do
      if nums[i] == nil then nums[i] = nums[#nums] end
    end
  end
  entry.extras = extras
  -- levels: the info line is the source; the v2 copy must agree
  local lv = compiled.levels[id] or {}
  for i = 1, entry.max_level do
    local old, new = entry.levels[i], lv[i] or {}
    for _, f in ipairs({ "cooldown", "mana_cost", "cast_time", "range" }) do
      local v = new[f]
      if v == nil then
        assert((old[f] or 0) == 0, id .. ": abilities.lua " .. f .. "[" .. i .. "] = " .. tostring(old[f]) .. " but the kit has no " .. f)
      else
        assert(same(v, old[f] or 0), id .. ": kit " .. f .. "[" .. i .. "] = " .. v .. " differs from abilities.lua " .. tostring(old[f]))
        old[f] = v
      end
    end
    if new.required_hero_level ~= nil then
      assert(old.required_hero_level == nil or old.required_hero_level == new.required_hero_level,
        id .. ": kit required_level[" .. i .. "] differs from abilities.lua")
      old.required_hero_level = new.required_hero_level
    end
  end
  entry.description = compiled.description[id] or entry.description
  entry.display_name = block.text and block.text.zh_TW and block.text.zh_TW.name or entry.display_name
  entry.v3 = block
end

-- Every `extra...("key"` read in the package's Rust files must exist in some ability's extras,
-- and no string literal may still name a replaced v2 key (consts, match arms and payload keys
-- read extras too, so a leftover literal is a read that would fail at run time).
function M.check_rust_keys(rust_texts, entries)
  local have, replaced = {}, {}
  for _, e in ipairs(entries) do
    for k in pairs(e.extras or {}) do have[k] = true end
    for _, row in ipairs(e.v3 and e.v3.values or {}) do
      if row.v2_key and row.v2_key ~= row.name then replaced[row.v2_key] = row.name end
    end
  end
  local missing = {}
  for file, text in pairs(rust_texts) do
    for key in text:gmatch('extra[%w_]*%s*%(%s*[%w_]*%s*,?%s*"([%w_]+)"') do
      if not have[key] then missing[#missing + 1] = file .. ": " .. key end
    end
    for key in text:gmatch('"([%w_]+)"') do
      if replaced[key] and not have[key] then
        missing[#missing + 1] = file .. ": \"" .. key .. "\" is a replaced v2 key (now \"" .. replaced[key] .. "\")"
      end
    end
  end
  local seen, unique = {}, {}
  for _, m in ipairs(missing) do if not seen[m] then seen[m] = true; unique[#unique + 1] = m end end
  missing = unique
  table.sort(missing)
  assert(#missing == 0, "Rust handlers read extras keys the kit does not produce (rename them to the v3 value names):\n"
    .. table.concat(missing, "\n"))
end

return M
