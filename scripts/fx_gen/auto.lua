-- The rest of the cue list (docs/plans/2026-11-09-vfx-inventory.tsv) mapped onto the generated systems by rule: the
-- cue's kind (catalog), words in its id (fire, frost, poison, heal, shield, stun, ...) and the colour its row already
-- has. One effect per cue by hand (registry.lua) is the better result and always wins; this covers the hundreds left
-- (Spotlight heroes' family recipes, the other heroes' shared shapes, items) so none of them is a placeholder or a flat
-- shape any more.
--
-- M.classify(id, kind, row_text) -> { system, tint, loop, face } or nil (left as it is: gestures, sounds, links,
-- unknown kinds). One-shot kinds get one-shot systems only: a cue with no bFxLoop keeps its component 10 s
-- (OmUnitActor CatalogCue), so an endless status system there would linger.
local M = {}

-- Element by words in the id, first match wins (order matters: "fire_shield" is fire, "frost_arrow" frost).
M.ELEMENTS = {
  { "frost", { "frost", "ice", "icy", "freez", "frozen", "cold", "snow", "chill", "glacier", "blizzard", "fubuki", "hail" } },
  { "fire", { "fire", "flame", "burn", "blaze", "ignite", "ember", "inferno", "scorch", "lava", "phoenix", "explo", "bomb",
    "blast", "cannon", "foxfire", "magma", "torch", "heat" } },
  { "poison", { "poison", "venom", "toxic", "viper", "acid", "plague" } },
  { "heal", { "heal", "regen", "recover", "cure", "restor", "mend", "tango" } },
  { "lightning", { "lightning", "thunder", "shock", "static", "storm", "electric", "zap", "bolt" } },
  { "holy", { "holy", "divine", "sacred", "aurora", "godray", "bless", "halo", "angel", "sun", "light", "radian", "golden", "gold" } },
  { "dark", { "dark", "shadow", "curse", "void", "death", "soul", "ghost", "spirit", "demon", "abyss", "vendetta", "black",
    "necro", "exorcis", "oni", "night", "doom", "drain" } },
  { "water", { "water", "wave", "tide", "flood", "rain", "bubble", "aqua" } },
  { "wind", { "wind", "gust", "tornado", "cyclone", "whirl", "haste", "swift", "speed", "dash", "tempest" } },
  { "earth", { "earth", "stone", "rock", "quake", "slam", "crater", "tremor", "smash", "stomp", "boulder", "spike" } },
  { "blade", { "slash", "blade", "cut", "sword", "cleave", "strike", "crit", "fang", "claw", "stab", "arrow", "shot",
    "bullet", "spear", "katana", "tachi", "lance", "shuriken", "kunai", "dagger" } },
}
M.COLOUR = {
  fire = { 1.0, 0.32, 0.05 }, frost = { 0.45, 0.8, 1.0 }, poison = { 0.3, 1.0, 0.15 }, heal = { 0.3, 1.0, 0.4 },
  lightning = { 0.55, 0.6, 1.0 }, holy = { 1.0, 0.8, 0.35 }, dark = { 0.6, 0.25, 1.0 }, water = { 0.25, 0.6, 1.0 },
  wind = { 0.55, 1.0, 0.75 }, earth = { 1.0, 0.6, 0.25 }, blade = { 1.0, 0.55, 0.15 }, none = { 1.0, 0.6, 0.25 },
}

local function has(id, words)
  for _, w in ipairs(words) do if id:find(w, 1, true) then return true end end
  return false
end
function M.element(id)
  for _, e in ipairs(M.ELEMENTS) do if has(id, e[2]) then return e[1] end end
  return "none"
end

-- The colour the row already has (EffectTint, the author's or the family recipe's), unless it is white or grey.
function M.row_tint(text)
  if not text then return nil end
  local r, g, b = text:match("EffectTint=%(R=([%d%.]+),G=([%d%.]+),B=([%d%.]+)")
  r, g, b = tonumber(r), tonumber(g), tonumber(b)
  if not r then return nil end
  if math.max(r, g, b) - math.min(r, g, b) < 0.15 then return nil end
  -- The shared shapes' default colour (cue_vfx.lua), not a choice for this cue.
  if r == 1 and g == 0.8 and b == 0.5 then return nil end
  local k = 1 / math.max(r, g, b, 0.001)
  return { r * k, g * k, b * k }
end

-- A cue that names no element and has no colour of its own: one colour per hero (the id's prefix, e.g. "a13" of
-- a13d_vendetta_start), so two heroes' cues do not all come out the same orange.
M.PALETTE = {
  { 1.0, 0.55, 0.15 }, { 0.3, 0.65, 1.0 }, { 0.75, 0.35, 1.0 }, { 0.3, 1.0, 0.55 }, { 1.0, 0.3, 0.35 },
  { 1.0, 0.85, 0.3 }, { 0.3, 0.95, 1.0 }, { 1.0, 0.45, 0.8 },
}
function M.hero_hash(id)
  local prefix = id:match("^([%a]+%d+)") or id:match("^([%a]+)") or id
  local h = 0
  for i = 1, #prefix do h = (h * 31 + prefix:byte(i)) % 2147483647 end
  return h
end
function M.hero_colour(id) return M.PALETTE[M.hero_hash(id) % #M.PALETTE + 1] end

-- The nova and the buff aura each have variants (effects_variants.lua) so that two heroes' skills in one match read
-- apart: by the cue's words first, else one per hero (the id's prefix), so a hero's skills share a look.
M.NOVAS = { "NS_gen_nova", "NS_gen_nova_pillar", "NS_gen_nova_shards", "NS_gen_nova_fountain", "NS_gen_nova_petals", "NS_gen_nova_pulse" }
M.AURAS = { "NS_gen_buff_aura", "NS_gen_aura_halo", "NS_gen_aura_motes", "NS_gen_aura_flame", "NS_gen_aura_sigil", "NS_gen_aura_sparkle" }
local NOVA_WORDS = {
  { "NS_gen_nova_petals", { "petal", "flower", "sakura", "blossom", "rain", "star", "fall" } },
  { "NS_gen_nova_shards", { "wave", "burst", "explo", "shock", "quake", "blast", "break", "shatter", "storm", "field" } },
  { "NS_gen_nova_pillar", { "buff", "empower", "bless", "self", "rise", "awaken", "boost", "pray", "pillar", "up" } },
  { "NS_gen_nova_fountain", { "spring", "fountain", "splash", "geyser", "spirit", "soul" } },
  { "NS_gen_nova_pulse", { "mark", "tick", "number", "stack", "dot", "single", "pierce", "target" } },
}
local AURA_WORDS = {
  { "NS_gen_aura_halo", { "bless", "holy", "divine", "halo", "pray", "favor", "grace", "angel" } },
  { "NS_gen_aura_flame", { "rage", "fury", "berserk", "power", "might", "strength", "attack", "atk", "war", "valor", "blood", "frenzy", "roar" } },
  { "NS_gen_aura_sigil", { "stance", "field", "zone", "area", "domain", "formation" } },
  { "NS_gen_aura_motes", { "spirit", "soul", "calm", "mana", "wisdom", "mind" } },
  { "NS_gen_aura_sparkle", { "focus", "luck", "eye", "aim", "keen", "quick", "agile", "evade", "dodge" } },
}
local function words_in(id)
  local set = {}
  for w in id:gmatch("[^_]+") do set[w] = true end
  return set
end
-- A word list entry matches a whole word of the id, or the start of one ("explo" in "explosion").
local function pick(id, lists)
  local set = words_in(id)
  for _, entry in ipairs(lists) do
    for _, w in ipairs(entry[2]) do
      if set[w] then return entry[1] end
      for word in pairs(set) do if #w >= 5 and word:sub(1, #w) == w then return entry[1] end end
    end
  end
end
function M.nova(id, el, kind)
  local by_word = pick(id, NOVA_WORDS)
  if by_word then return by_word end
  if el == "water" or el == "wind" then return "NS_gen_nova_fountain" end
  if el == "dark" then return "NS_gen_nova" end
  if kind == "area" then return "NS_gen_nova_shards" end
  return M.NOVAS[(M.hero_hash(id) // 7) % #M.NOVAS + 1]
end
function M.aura(id)
  return pick(id, AURA_WORDS) or M.AURAS[(M.hero_hash(id) // 11) % #M.AURAS + 1]
end

-- Statuses (looping on the unit) by what the status does, then by element.
local function status(id, el)
  if has(id, { "stun", "daze" }) then return "NS_gen_stun" end
  if has(id, { "sleep" }) then return "NS_gen_stun" end
  if has(id, { "silence", "seal", "mute" }) then return "NS_gen_silence" end
  if has(id, { "root", "bind", "net", "web", "chain", "trap", "snare", "entangle" }) then return "NS_gen_root" end
  if has(id, { "slow", "cripple" }) then return "NS_gen_slow" end
  if has(id, { "shield", "guard", "armor", "armour", "barrier", "aegis", "protect", "ward", "shell" }) then return "NS_gen_guard" end
  if has(id, { "debuff", "weaken", "break", "cut", "reduc", "mark", "brand" }) then return "NS_gen_debuff" end
  if el == "fire" then return "NS_gen_burn" end
  if el == "frost" then return "NS_gen_frost_status" end
  if el == "poison" then return "NS_gen_poison_status" end
  if el == "wind" then return "NS_gen_windrun" end
  if el == "holy" and has(id, { "godray", "beam", "pillar" }) then return "NS_gen_godray" end
  if has(id, { "orb", "orbit" }) then return "NS_gen_orb" end
  return M.aura(id)
end

-- One-shot effects and impacts by what they are, then by element.
local function oneshot(id, el, kind)
  if has(id, { "summon", "spawn", "call_", "model", "appear", "corps" }) then return "NS_gen_summon" end
  if has(id, { "cast", "start", "charge", "ready", "windup", "release", "glow", "hand", "title", "begin" }) and kind ~= "impact" then
    return "NS_gen_spell_cast"
  end
  if has(id, { "heal", "regen", "recover" }) then return "NS_gen_heal" end
  if el == "fire" then return "NS_gen_b04w_fire_hit" end
  if el == "frost" then return "NS_gen_ice_burst" end
  if el == "poison" then return "NS_gen_a02w_poison_number" end
  if el == "heal" then return "NS_gen_heal" end
  if el == "holy" or el == "lightning" then return "NS_gen_holy_strike" end
  if el == "earth" then return has(id, { "small", "mini" }) and "NS_gen_slam_small" or "NS_gen_slam" end
  if el == "dark" or el == "water" or el == "wind" then return M.nova(id, el, kind) end
  if has(id, { "crit" }) then return "NS_gen_fx_crit" end
  if el == "blade" then return "NS_gen_heavy_hit" end
  if kind == "impact" or has(id, { "hit", "impact" }) then return "NS_gen_fx_impact_ring" end
  if kind == "area" then return "NS_gen_slam" end
  return M.nova(id, el, kind)
end

local function flight(id, el)
  if el == "frost" then return "NS_gen_frost_bolt" end
  if el == "fire" then return "NS_gen_b06e_flame_bolt" end
  if has(id, { "bullet", "gun", "shot", "teppo", "musket" }) then return "NS_gen_bullet" end
  return "NS_gen_energy_bolt"
end

M.KINDS = { effect = true, aura = true, projectile = true, impact = true, area = true, channel = true, summon = true }

-- Sounds and voice lines: listed as effects in the catalog, but nothing to see (a burst on every voice line reads as a
-- second cast). Their rows stay as they are (some carry the skill's model or ground mark).
M.HEARD = { sound = true, voice = true, vo = true, sfx = true, se = true, bgm = true }
function M.heard(lid)
  for word in lid:gmatch("[^_]+") do if M.HEARD[word] then return true end end
  return false
end

function M.classify(id, kind, row_text)
  if not M.KINDS[kind] or not id:match("^[%w_]+$") or id:match("^evt_") then return nil end
  local lid = id:lower()
  if M.heard(lid) then return nil end
  local el = M.element(lid)
  -- The element's colour when the id names one; else the colour the row already had; else warm orange.
  local row = { tint = el ~= "none" and M.COLOUR[el] or M.row_tint(row_text) or M.hero_colour(lid) }
  if kind == "projectile" then
    row.system, row.loop, row.face = flight(lid, el), true, true
  elseif kind == "aura" or kind == "channel" then
    row.system = status(lid, el)
  elseif kind == "summon" then
    row.system = "NS_gen_summon"
  else
    row.system = oneshot(lid, el, kind)
  end
  -- batch108 (patrol 2026-11-18): silence is one violet look whoever casts it, so a cue drawn with it carries no tint of
  -- its own (its colours are the system's; a15w_seal's gold and a35e_seal_flame's orange never showed).
  if row.system == "NS_gen_silence" then row.tint = nil end
  return row
end

-- The cues left to map: the inventory rows (id, kind) that registry.lua does not name.
function M.rows(tsv_text, registry)
  local out = {}
  local first = true
  for line in tsv_text:gmatch("[^\r\n]+") do
    if first then first = false else
      local cols = {}
      for c in (line .. "\t"):gmatch("([^\t]*)\t") do cols[#cols + 1] = c end
      local id, kind = cols[2], cols[6]
      if id and kind and not registry[id] then out[#out + 1] = { id = id, kind = kind } end
    end
  end
  return out
end

-- An existing row with its effect replaced by the generated one; the rest (ground marks for the skill's area, sounds,
-- delays) is kept. A row with no effect field gets one.
function M.patch_row(text, id, g)
  local path = ('"/Game/Omoba/VFX/Gen/%s.%s"'):format(g.system, g.system)
  local tint = g.tint and ("EffectTint=(R=%s,G=%s,B=%s,A=1)"):format(("%.3g"):format(g.tint[1]), ("%.3g"):format(g.tint[2]), ("%.3g"):format(g.tint[3]))
  if not text then
    local f = { "Effect=" .. path, tint }
    if g.loop then f[#f + 1] = "bFxLoop=True" end
    if g.face then f[#f + 1] = "bFxFaceMotion=True" end
    return ('("%s",(%s))'):format(id, table.concat(f, ","))
  end
  local head, body = text:match('^(%("[^"]+",%()(.*)%)%)$')
  assert(head, "row " .. id)
  -- Fields split at top-level commas (EffectTint=(R=..,G=..) has its own).
  local fields, depth, cur = {}, 0, {}
  for ch in body:gmatch(".") do
    if ch == "(" then depth = depth + 1 elseif ch == ")" then depth = depth - 1 end
    if ch == "," and depth == 0 then fields[#fields + 1] = table.concat(cur); cur = {} else cur[#cur + 1] = ch end
  end
  if #cur > 0 then fields[#fields + 1] = table.concat(cur) end
  local drop = { Effect = true, EffectTint = true, Sprite = true, FxSizeCm = true, FxSeconds = true, EffectScale = true,
    bKeepPlaceholder = true, bFxFixedSize = true, bFxLoop = true, bFxFaceMotion = true }
  local kept = { "Effect=" .. path, tint }
  if g.loop then kept[#kept + 1] = "bFxLoop=True" end
  if g.face then kept[#kept + 1] = "bFxFaceMotion=True" end
  for _, f in ipairs(fields) do
    local key = f:match("^(%w+)=")
    if key and not drop[key] then kept[#kept + 1] = f end
  end
  return head .. table.concat(kept, ",") .. "))"
end

return M
