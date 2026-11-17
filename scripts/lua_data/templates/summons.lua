return function(ctx)
  local function copy(value)
    if type(value)~='table' then return value end
    local result={};for key,item in pairs(value)do result[key]=copy(item)end;return result
  end
  local visual=copy(ctx.include("templates/moba_native_visuals.lua").training_ranger)
  visual.height_world_units=65
  return {
    {
      id = "saika_gunner",
      ue = {native_only=true,native_visual=visual},
      display_name = "雜賀鐵炮兵",
      hp = 400.0,
      damage = 45.0,
      duration = 60.0,
      move_speed = 320.0,
      attack_range = 450.0,
      attack_interval = 1.25,
      armor = 2.0,
      magic_resistance = 0.0,
      collision_radius = 20.0,
      vision_radius = 800.0,
      follow_start_distance = 750.0,
      follow_stop_distance = 350.0,
      target_priority = "owner_focus",
    },
    -- Append-only G-3 fixed emplacement: never moves; attack +10 per owner level.
    {
      id = "lumen_sentry_turret",
      ue = {native_only=true,native_visual=visual},
      display_name = "晨光哨塔",
      hp = 350.0,
      damage = 30.0,
      duration = 30.0,
      move_speed = 0.0,
      attack_range = 600.0,
      attack_interval = 1.0,
      armor = 3.0,
      magic_resistance = 0.0,
      collision_radius = 24.0,
      vision_radius = 700.0,
      immobile = true,
      damage_per_owner_level = 10.0,
      owner_death = "expire",
    },
    -- Append-only v3 create_illusion body (omoba-core illusion.rs): the envelope replaces every
    -- number below with the copied unit's in the spawn batch, so they only bound the spawn itself.
    {
      id = "illusion",
      ue = {native_only=true,native_visual=visual},
      display_name = "幻象",
      hp = 1.0,
      damage = 0.0,
      duration = 0.0,
      move_speed = 300.0,
      attack_range = 100.0,
      attack_interval = 1.0,
      armor = 0.0,
      magic_resistance = 0.0,
      collision_radius = 24.0,
      vision_radius = 0.0,
      follow_start_distance = 750.0,
      follow_stop_distance = 350.0,
    },
    -- Append-only shared dummy (原作 dummy／majia, omoba-core dummy_unit.rs): a status and aura
    -- holder for every hero and item; the cast gives its lifetime. Heroes may author their own.
    {
      id = "dummy",
      ue = {native_only=true,native_visual=visual},
      display_name = "標記",
      dummy = true,
      immobile = true,
    },
    -- @hero_author:authored-include (scripts/hero_author.lua build): authored summons appended last.
    (function()
      local out = {}
      local visuals = ctx.include('templates/moba_native_visuals.lua')
      for _, summon in ipairs(ctx.include('templates/authored_heroes.lua').summons or {}) do
        local row = {}
        for key, value in pairs(summon) do row[key] = value end
        local profile = row.native_visual_profile
        row.native_visual_profile = nil
        if profile then
          local base = assert(visuals[profile], 'unknown native visual profile ' .. tostring(profile))
          local visual = {}
          for key, value in pairs(base) do visual[key] = value end
          row.ue = { native_only = true, native_visual = visual }
        end
        out[#out + 1] = row
      end
      -- v3 unit_templates (scripts/v3_summons.lua, E326): the summons the documents declare; an id
      -- above keeps its row. Appended here: only a table constructor's last call expands to all
      -- its values, so a second call field would cut this one to its first row (E341)
      -- A v3 row has no body of its own (the generator writes gameplay only); one listed here wears
      -- this static prop (scripts/prop_meshes.lua): the courier's 「馬」 (courier-spec-2026-11-09 §1).
      local v3_bodies = {
        courier = { native_only = true, native_visual = {
          static_mesh_asset = '/Game/Omoba/Props/courier_horse/SM_courier_horse.SM_courier_horse', height_world_units = 80 } },
        -- 玉子's deadly arrows (VFX redesign 2026-11-15): drawn as grey placeholder cubes; the unused Tripo arrow
        -- (fx_arcane_arrow: amethyst crystal, its head along +X). aim_at_target (VFX review 2026-11-16, "the arrows
        -- must keep pointing at the target"; they kept the caster's facing and piled into one): the front end points
        -- each at its target and stands it off round it, a look only.
        c15t_arrow = { native_only = true, native_visual = {
          static_mesh_asset = '/Game/Omoba/Structures/TripoStaticV1/fx_arcane_arrow/fx_arcane_arrow.fx_arcane_arrow', height_world_units = 26, z_offset_cm = 100,
          aim_at_target = true } },
      }
      for _, row in ipairs(ctx.include('templates/v3_summons.lua')) do
        if v3_bodies[row.id] and not row.ue then row.ue = v3_bodies[row.id] end
        out[#out + 1] = row
      end
      return table.unpack(out)
    end)(),
  }
end
