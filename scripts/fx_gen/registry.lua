-- Which cue plays which generated system (scripts/fx_gen/effects.lua). fx_family.lua --ini writes these rows into
-- CueOverrides in place of the cue's recipe. scale is the cue's EffectScale: the systems are authored for a 180 cm hero,
-- the game's hero is about 14000 cm (fx_family.lua: 140 backend units x 100), so 78. tint is the Tint user parameter;
-- give one always: the runtime sets Tint to white when the row has none.
-- fx_attack, fx_hit, fx_impact_ring and fx_death are built-in events: OmNativeCombat::EventCue plays them only when the
-- row names an Effect (docs/plans/2026-11-09-vfx-generator-pipeline.md).
local HERO = 78
return {
  cast = { system = "NS_gen_cast", scale = HERO, tint = { 0.1, 0.45, 0.9 } },
  fx_attack = { system = "NS_gen_fx_attack", scale = HERO, tint = { 1.0, 0.55, 0.1 } },
  fx_hit = { system = "NS_gen_fx_hit", scale = HERO, tint = { 1.0, 0.42, 0.08 } },
  fx_impact_ring = { system = "NS_gen_fx_impact_ring", scale = HERO, tint = { 1.0, 0.45, 0.04 } },
  fx_crit = { system = "NS_gen_fx_crit", scale = HERO, tint = { 1.0, 0.55, 0.05 } },
  fx_death = { system = "NS_gen_fx_death", scale = HERO, tint = { 0.8, 0.12, 0.08 } },
  fx_respawn = { system = "NS_gen_fx_respawn", scale = HERO, tint = { 0.15, 0.75, 1.0 } },
  -- Default bot roster (scripts/lua_data/moba_role_match.lua), most frequent first.
  a02w_poison_number = { system = "NS_gen_a02w_poison_number", scale = HERO, tint = { 0.25, 1.0, 0.1 } },
  a07r_crit = { system = "NS_gen_a07r_crit", scale = HERO, tint = { 1.0, 0.3, 0.04 } },
  b04w_fire_hit = { system = "NS_gen_b04w_fire_hit", scale = HERO, tint = { 1.0, 0.32, 0.04 } },
  b06e_hit = { system = "NS_gen_b06e_hit", scale = HERO, tint = { 1.0, 0.22, 0.03 } },
}
