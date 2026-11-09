-- Which cue plays which generated system (scripts/fx_gen/effects.lua). fx_family.lua --ini writes these rows into
-- CueOverrides in place of the cue's recipe. The systems scale themselves (User.Scale, scripts/fx_gen/lib.lua), so the
-- rows carry no EffectScale. tint is the Tint user parameter;
-- give one always: the runtime sets Tint to white when the row has none.
-- fx_attack, fx_hit, fx_impact_ring and fx_death are built-in events: OmNativeCombat::EventCue plays them only when the
-- row names an Effect (docs/plans/2026-11-09-vfx-generator-pipeline.md).
return {
  cast = { system = "NS_gen_cast", tint = { 0.1, 0.45, 0.9 } },
  fx_attack = { system = "NS_gen_fx_attack", tint = { 1.0, 0.55, 0.1 } },
  fx_hit = { system = "NS_gen_fx_hit", tint = { 1.0, 0.42, 0.08 } },
  fx_impact_ring = { system = "NS_gen_fx_impact_ring", tint = { 1.0, 0.45, 0.04 } },
  fx_crit = { system = "NS_gen_fx_crit", tint = { 1.0, 0.55, 0.05 } },
  fx_death = { system = "NS_gen_fx_death", tint = { 0.8, 0.12, 0.08 } },
  fx_respawn = { system = "NS_gen_fx_respawn", tint = { 0.15, 0.75, 1.0 } },
  -- Default bot roster (scripts/lua_data/moba_role_match.lua), most frequent first.
  a02w_poison_number = { system = "NS_gen_a02w_poison_number", tint = { 0.25, 1.0, 0.1 } },
  a07r_crit = { system = "NS_gen_a07r_crit", tint = { 1.0, 0.3, 0.04 } },
  b04w_fire_hit = { system = "NS_gen_b04w_fire_hit", tint = { 1.0, 0.32, 0.04 } },
  b06e_hit = { system = "NS_gen_b06e_hit", tint = { 1.0, 0.22, 0.03 } },
}
