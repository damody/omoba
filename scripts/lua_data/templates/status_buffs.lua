-- Buffs the v3 statuses show (E218). Every `buff` or `debuff` status of an authored hero ability
-- (templates/authored_heroes.lua) and of a shelf item (templates/item_texts_v3.lua) becomes a buff
-- entry after the hand-written ones (templates/buffs.lua), named by the status id, with its zh_TW
-- name and the BuffStore key it is held under (`runtime_id`, `{caster}`/`{rank}` included). The
-- host shows the status by that key (omoba_template_ids::status_buff_by_key); `hidden` statuses
-- get no entry. A key a hand-written buff already names (stun, root, magic_immune) keeps that buff.
-- Numeric buff ids follow this order, so they hold within one content hash; Unreal names buffs by id.
-- `public = true`: every status held under the key is `reveal = "public"`, so every team that sees the
-- unit may show the icon (E216); otherwise only the unit's own team does.
-- `cue_only = true`: a hidden status's look (its `cue`), appended last; never public, no HUD icon.
return function(ctx)
  local M = {}
  local looks = ctx.include("templates/status_looks.lua")

  -- A status the caster's body shows (an animation overlay, as templates/buffs.lua's sniper_mode): Unreal plays the
  -- hero's state slot for it (moba_tripo_hero_visuals.lua state_slots). Presentation only.
  local overlays = {
    -- 仙石秀久 旋焰斬: the whirl (spin_whirl turns the mesh, 2026-11-12 巡檢).
    a22w_whirl = { overlay = "a22w_whirl", priority = 90 },
    -- 伊達政宗 種子島 and 雜賀孫市 狙擊模式: a slot set (gun_, aim_) and Date's matchlock while they last (2026-11-13 巡檢).
    b04t_gun = { overlay = "b04t_gun", priority = 90 },
    b01w_sniper = { overlay = "b01w_sniper", priority = 90 },
    -- 雜賀孫市 三段: the stage_ set (the rifle level the whole status, 2026-11-16 巡檢 r9).
    b01t_stage = { overlay = "b01t_stage", priority = 90 },
  }

  local function sorted_keys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
  end

  function M.apply(buffs, abilities, item_texts)
    -- key -> true while every status held under it is public (false once one is not).
    local public_key = {}
    local function note(statuses)
      for _, s in ipairs(statuses or {}) do
        if s.visibility == "buff" or s.visibility == "debuff" then
          local key = s.runtime_id or s.id
          public_key[key] = public_key[key] ~= false and s.reveal == "public"
        end
      end
    end
    for _, ability in ipairs(abilities or {}) do
      if not ability.tombstone and ability.v3 then note(ability.v3.statuses) end
    end
    for _, id in ipairs(sorted_keys(item_texts or {})) do note(item_texts[id].statuses) end
    local taken_id, taken_key = {}, {}
    for _, b in ipairs(buffs) do
      taken_id[b.id] = true
      taken_key[b.runtime_id or b.id] = true
    end
    local out = {}
    for _, b in ipairs(buffs) do
      if public_key[b.runtime_id or b.id] then
        local copy = {}
        for k, v in pairs(b) do copy[k] = v end
        copy.public = true
        b = copy
      end
      out[#out + 1] = b
    end
    local function add(statuses)
      for _, s in ipairs(statuses or {}) do
        local key = s.runtime_id or s.id
        if (s.visibility == "buff" or s.visibility == "debuff") and not taken_id[s.id] and not taken_key[key] then
          taken_id[s.id], taken_key[key] = true, true
          local name = s.text and s.text.zh_TW and s.text.zh_TW.name or s.id
          out[#out + 1] = { id = s.id, display_name = name, runtime_id = key, ue = { native_only = true, animation_overlay = overlays[s.id] },
            public = public_key[key] or nil }
        end
      end
    end
    for _, ability in ipairs(abilities or {}) do
      if not ability.tombstone and ability.v3 then add(ability.v3.statuses) end
    end
    for _, id in ipairs(sorted_keys(item_texts or {})) do add(item_texts[id].statuses) end
    -- A `hidden` status with a look of its own (`cue`) gets a cue-only entry, after every other buff so
    -- no existing buff id moves (vfx inventory batch 26). Not public, whatever its `reveal` (but see CUE_ONLY_PUBLIC): only the
    -- unit's own team receives it (buff_visual_state); the HUD draws no icon for it (status-cues-v1.json
    -- `cue_only`); the renderer plays its cue while it lasts. An attack orb's key (attack_orb:<ability>) is a status
    -- look too since 2026-11-16 (稻姬 蠍毒箭: the front end plays fx_swing_<cue> for its attacks while it lasts).
    -- The one exception (使用者 2026-11-19：島左近封火要顯示): 島左近's seal lands on an enemy, so with the rule above
    -- its flame (a35e_seal_flame) showed only to the sealed unit's team, never to his own, and on a creep to nobody.
    -- It is public: every team that sees the unit plays the flame; still no icon (cue_only). Every other hidden
    -- status keeps the rule (omoba-core team_projector tests).
    local CUE_ONLY_PUBLIC = { a35e_seal = true }
    local function add_cue_only(statuses)
      for _, s in ipairs(statuses or {}) do
        local key = s.runtime_id or s.id
        -- the compiled statuses carry no `cue`: templates/status_looks.lua (scripts/status_cues.lua) gives it
        local cue = type(s.cue) == "string" and s.cue or looks[s.id]
        if s.visibility == "hidden" and type(cue) == "string"
          and not taken_id[s.id] and not taken_key[key] then
          taken_id[s.id], taken_key[key] = true, true
          out[#out + 1] = { id = s.id, display_name = s.id, runtime_id = key, ue = { native_only = true }, cue_only = true,
            public = CUE_ONLY_PUBLIC[s.id] or nil }
        end
      end
    end
    for _, ability in ipairs(abilities or {}) do
      if not ability.tombstone and ability.v3 then add_cue_only(ability.v3.statuses) end
    end
    for _, id in ipairs(sorted_keys(item_texts or {})) do add_cue_only(item_texts[id].statuses) end
    -- The rules' presentation states (rules/vocab.rs NO_HEALTHBAR, NOT_ON_MINIMAP: "disclosed like any status"). A
    -- status's `states` puts them in the BuffStore under these keys, but with no entry here they were never sent
    -- (buff_visual_state keeps public entries only), so a hidden status's no_healthbar (加藤清正's wall, 2026-11-17)
    -- never hid the bar. Public: every team that sees the unit draws it the same way. Appended last, so no existing
    -- buff id moves; the front end shows them as no icon and no ring (OmStatusLook::IsPresentationState).
    for _, key in ipairs({ "no_healthbar", "not_on_minimap" }) do
      if not taken_id[key] and not taken_key[key] then
        taken_id[key], taken_key[key] = true, true
        out[#out + 1] = { id = key, display_name = key, ue = { native_only = true }, public = true }
      end
    end
    return out
  end

  return M
end
