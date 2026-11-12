-- Cues that still play a ring though they are not an area (fx_gen_test: docs/plans/2026-11-12-vfx-shape-inventory.md).
-- Fixed ones leave this list; nothing is added to it. Grouped by shape need, then the system it plays now.
return {
  -- 單體命中 (79)
  a17t_explosion = 'NS_gen_a17t_blast',
  b07t_moonfall = 'NS_gen_b07t_light',
  b13e_bell_toll = 'NS_gen_b13e_bell',
  b22dbirda = 'NS_gen_b22d_bird',
  -- 減益狀態 (73)
  a03r_poison_viper = 'NS_gen_a03r_venom',
  a33t_mark_glow = 'NS_gen_a33t_mark',
  b14e_shadow_glow = 'NS_gen_b14e_shadow',
  b24w_stele_glow = 'NS_gen_b24w_stele',
  -- 增益狀態 (57)
  a15t_glow = 'NS_gen_a15t_moon',
  a18r_shield_glow = 'NS_gen_a18r_shield',
  b10r_buff_ring = 'NS_gen_b10r_aura',
  b24e_strength_glow = 'NS_gen_b24e_might',
  b30w_shield_glow = 'NS_gen_b30w_shield',
  c20t_metamorphosis = 'NS_gen_c20t_oni',
  c20w_flame_fx = 'NS_gen_c20w_guard',
  -- 自身施放 (42)
  b03e_vajra = 'NS_gen_b03e_vajra',
  b15w_model_grow = 'NS_gen_b15w_grow',
  b16r_lightning_ring = 'NS_gen_b16r_thunder',
  b23r_victory_aura = 'NS_gen_b23r_heal',
  b31t_model_grow = 'NS_gen_b31t_grow',
  -- 位移軌跡 (23)
  c08e_quill_spray = 'NS_gen_c08e_spray',
  -- 光束／連線 (17)
  a18w_link = 'NS_gen_a18w_drain',
  b19w_bolt = 'NS_gen_b19w_water',
  d09_lightning = 'NS_gen_item_d09_lightning',
  -- 狀態（隱藏/其他） (14)
  b11r_viper_poison_debuff = 'NS_gen_b11r_pin',
  c08w_poison = 'NS_gen_c08w_bleed',
  -- 其他 (14)
  -- 文字/無位置 (3)
  c01t_meteor_fly = 'NS_gen_c01t_meteor',
  -- 飛行體 (2)
  -- 地面法陣 (3): a sigil laid flat on the ground, counted as a ring from 2026-11-13 (vfx shape inventory, batch 142)
  a04w_owner_spell_hint = 'NS_gen_a04w_seal',
  a34t_godray = 'NS_gen_a34t_rapid_cool',
  -- 聲音／語音 cue (17): a look on a sound, voice or title cue, counted from 2026-11-13 (vfx shape inventory, batch 149)
}
