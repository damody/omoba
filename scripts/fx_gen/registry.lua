-- Which cue plays which generated system (scripts/fx_gen/effects.lua). fx_family.lua --ini writes these rows into
-- CueOverrides in place of the cue's recipe. The systems scale themselves (User.Scale, scripts/fx_gen/lib.lua), so the
-- rows carry no EffectScale. tint is the Tint user parameter;
-- give one always: the runtime sets Tint to white when the row has none.
-- loop (bFxLoop): a looping system on something that moves (a flight), kept until it is gone; face (bFxFaceMotion):
-- turned toward that motion. Statuses need neither: SyncStatusCue keeps them until the status ends.
-- fx_attack, fx_hit, fx_impact_ring and fx_death are built-in events: OmNativeCombat::EventCue plays them only when the
-- row names an Effect (docs/plans/2026-11-09-vfx-generator-pipeline.md).
local GOLD = { 1.0, 0.75, 0.15 }
return {
  cast = { system = "NS_gen_cast", tint = { 0.1, 0.45, 0.9 } },
  fx_attack = { system = "NS_gen_fx_attack", tint = { 1.0, 0.55, 0.1 } },
  fx_hit = { system = "NS_gen_fx_hit", tint = { 1.0, 0.42, 0.08 } },
  fx_impact_ring = { system = "NS_gen_fx_impact_ring", tint = { 1.0, 0.45, 0.04 } },
  fx_crit = { system = "NS_gen_fx_crit", tint = { 1.0, 0.55, 0.05 } },
  fx_death = { system = "NS_gen_fx_death", tint = { 0.8, 0.12, 0.08 } },
  fx_respawn = { system = "NS_gen_fx_respawn", tint = { 0.15, 0.75, 1.0 } },
  -- Stuns: the generic one and the packages' own stun looks (status-cues-v1.json), all the same stars.
  fx_stun = { system = "NS_gen_stun", tint = GOLD },
  generic_stunned = { system = "NS_gen_stun", tint = GOLD },
  b06e_stunned = { system = "NS_gen_stun", tint = { 1.0, 0.45, 0.08 } },
  b29w_stunned = { system = "NS_gen_stun", tint = GOLD },
  c15t_stunned = { system = "NS_gen_stun", tint = GOLD },
  -- Default bot roster (scripts/lua_data/moba_role_match.lua), most frequent first.
  a02w_poison_number = { system = "NS_gen_a02w_poison_number", tint = { 0.25, 1.0, 0.1 } },
  a07r_crit = { system = "NS_gen_a07r_crit", tint = { 1.0, 0.3, 0.04 } },
  b04w_fire_hit = { system = "NS_gen_b04w_fire_hit", tint = { 1.0, 0.32, 0.04 } },
  b06e_hit = { system = "NS_gen_b06e_hit", tint = { 1.0, 0.22, 0.03 } },
  b06e_flame_bolt = { system = "NS_gen_b06e_flame_bolt", tint = { 1.0, 0.3, 0.04 }, loop = true, face = true },
  c15w_impact = { system = "NS_gen_fx_impact_ring", tint = { 1.0, 0.72, 0.3 } },
  b08w_hit_sound = { system = "NS_gen_heavy_hit", tint = { 0.25, 0.55, 1.0 } },
  b08d_hit_sound = { system = "NS_gen_fx_hit", tint = { 0.25, 0.55, 1.0 } },
  b06t_hit_shake = { system = "NS_gen_heavy_hit", tint = { 1.0, 0.3, 0.05 } },
  a07t_cleave = { system = "NS_gen_heavy_hit", tint = { 1.0, 0.55, 0.1 } },
  b06r_guard_glow = { system = "NS_gen_guard", tint = { 1.0, 0.5, 0.12 } },
  a07w_shield = { system = "NS_gen_guard", tint = { 1.0, 0.8, 0.3 } },
  b06w_rally_glow = { system = "NS_gen_buff_aura", tint = { 1.0, 0.3, 0.06 } },
  b06r_cooldown_tint = { system = "NS_gen_buff_aura", tint = { 0.55, 0.3, 1.0 } },
  a02e_bow_glow = { system = "NS_gen_buff_aura", tint = { 0.3, 1.0, 0.45 } },
  a02w_poison_glow = { system = "NS_gen_poison_status", tint = { 0.25, 1.0, 0.1 } },
  a34e_frost = { system = "NS_gen_frost_status", tint = { 0.35, 0.75, 1.0 } },
  a34r_frost = { system = "NS_gen_frost_status", tint = { 0.35, 0.75, 1.0 } },
  a34w_frozen = { system = "NS_gen_frost_status", tint = { 0.5, 0.85, 1.0 } },
}
