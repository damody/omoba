-- Items, first batch: the on-hit and on-crit looks players see most (vfx inventory priority 46) and the shared
-- lifesteal and slumber (docs/character_pipeline/items/batch_I*.lua). Shapes from kit.lua (hero centimetres). Each
-- item keeps one hue of its own so two items on one hero can be told apart. Lean throughout: these repeat on every
-- hit. A `to` cue is drawn at its source.
local K = require("fx_gen.kit")

return function(E)
  local LIGHTNING = { 1.8, 2.2, 3.0 }   -- item_lightning_katana (d09)
  local HURRICANE = { 1.2, 2.6, 2.0 }   -- item_the_great_sword_of_hurricane
  local SHADOW = { 1.6, 0.9, 2.6 }      -- item_ninja_sword
  local REVERSE = { 2.6, 2.6, 2.9 }     -- item_sakabatou
  local SPIDER = { 2.7, 0.4, 0.5 }      -- item_the_scream_of_spiders / dragonfly spear crits
  local TOXIC = { 1.0, 2.6, 0.6 }       -- item_the_great_sword_of_toxic
  local LIFE = { 2.6, 0.5, 0.6 }        -- shared lifesteal
  local DREAM = { 1.4, 1.6, 2.8 }       -- slumber
  local function t(col) return { col[1] / 3, col[2] / 3, col[3] / 3 } end

  -- `d09_lightning` (lightning katana: the chain leaps from the wielder or the last struck to the next, `to` it).
  -- Lightning along the leap (K.beam).
  E.item_d09_lightning = function(L) return K.beam(L, { name = "NS_gen_item_d09_lightning", comment = "Lightning katana chain: blue-white lightning along each leap, jittered arc, flares; 0.5 s. No ring (vfx shape inventory 2026-11-12).",
    tint = t(LIGHTNING), col = LIGHTNING, n = 40, w = 18, core_k = 1.6, arc = 24, arc_w = 40, arc_k = 1.4, flare = 80, dur = 0.6 }) end

  -- `hurricane_tornado` (the hurricane sword's tornado shot in flight) and `medusa_attack_split` (each foe it strikes).
  E.item_hurricane_shot = function(L) return K.flight(L, { name = "NS_gen_item_hurricane_shot", comment = "Hurricane sword shot: jade swirl head, wind trail; loops, lean.",
    tint = t(HURRICANE), col = HURRICANE, head = { mat = "gen_swirl", size = 130, spin = true, k = 1.9 }, glow = 160, trail = { n = 14, size = { 8, 30 } } }) end
  E.item_hurricane_hit = function(L) return K.burst(L, { name = "NS_gen_item_hurricane_hit", comment = "Hurricane sword split hit: jade swirl flash, sparks, 0.35 s; lean.",
    tint = t(HURRICANE), col = HURRICANE, star = { mat = "gen_swirl", size = 160, spin = true, k = 1.7 }, sparks = { n = 8, speed = { 200, 400 } }, dur = 0.5 }) end

  -- `nyx_vendetta_start` (ninja sword stealth, faint so it does not give the wielder away) and `nyx_vendetta_strike`
  -- (the blow out of it, drawn at the wielder).
  E.item_ninja_stealth = function(L) return K.status(L, { name = "NS_gen_item_ninja_stealth", comment = "Ninja sword stealth: faint violet wisps at the feet; loops, lean.",
    tint = t(SHADOW), col = SHADOW, motes = { n = 3, mat = "gen_smoke", up = 50, size = { 14, 28 }, k = 0.5 }, alpha = 0.5 }) end
  E.item_ninja_strike = function(L) return K.burst(L, { name = "NS_gen_item_ninja_strike", comment = "Ninja sword strike: violet crossed cut, 0.4 s.", tint = t(SHADOW), col = SHADOW,
    star = { mat = "gen_cut_cross", size = 150 }, flash = 110, dur = 0.5 }) end

  -- `sakabatou_crit` (reverse-blade sword crit) and the crits `skeleton_king_crit` / `skeleton_king_critical_strike`.
  E.item_sakabatou_crit = function(L) return K.burst(L, { name = "NS_gen_item_sakabatou_crit", comment = "Reverse-blade crit: white crescent, flash, sparks, 0.4 s; lean.",
    tint = t(REVERSE), col = REVERSE, star = { mat = "gen_crescent", size = 230, k = 1.8 }, flash = 150, sparks = { n = 8, speed = { 200, 380 } }, dur = 0.5 }) end
  E.item_crimson_crit = function(L) return K.burst(L, { name = "NS_gen_item_crimson_crit", comment = "Crimson crit: crimson crossed cut, flash, 12 sparks; no ring, 0.4 s; lean.",
    tint = t(SPIDER), col = SPIDER, star = { mat = "gen_cut_cross", size = 240, k = 2.0 }, flash = 170, flash_k = 1.4, sparks = { n = 12, speed = { 150, 360 }, k = 1.6 }, dur = 0.5 }) end

  -- `toxic_venom_arrow` (toxic sword's venom shot in flight) and `toxic_venom_impact`.
  E.item_toxic_shot = function(L) return K.flight(L, { name = "NS_gen_item_toxic_shot", comment = "Toxic sword shot: venom-green head, dripping trail; loops, lean.",
    tint = t(TOXIC), col = TOXIC, head = { size = 110, k = 2.0 }, glow = 150, trail = { n = 14, size = { 8, 20 }, up = -50 } }) end
  E.item_toxic_hit = function(L) return K.burst(L, { name = "NS_gen_item_toxic_hit", comment = "Toxic sword hit: green splash, 0.4 s; lean.", tint = t(TOXIC), col = TOXIC,
    flash = 120, sparks = { n = 10, speed = { 80, 180 }, up = 140 }, dur = 0.5 }) end

  -- `generic_lifesteal` (a lifesteal hit heals the wielder). Lean: crimson motes drawn up into the wielder.
  E.item_lifesteal = function(L) return K.burst(L, { name = "NS_gen_item_lifesteal", comment = "Lifesteal: crimson glow, 6 motes rising, 0.4 s; lean.", tint = t(LIFE), col = LIFE,
    flash = 90, flash_k = 0.6, sparks = { n = 6, ring = 40, speed = { 10, 30 }, up = 220 }, z = 80, dur = 0.6 }) end

  -- `soul_adder_sleep_birth` (the slumber begins) and `generic_sleep` (asleep: stunned and invulnerable).
  E.item_sleep_start = function(L) return K.burst(L, { name = "NS_gen_item_sleep_start", comment = "Slumber begins: blue-violet swirl, motes, 0.6 s.", tint = t(DREAM), col = DREAM,
    star = { mat = "gen_swirl", size = 150, spin = true }, sparks = { n = 8, speed = { 40, 90 }, up = 120, mat = "gen_star", size = { 6, 14 } }, dur = 0.8 }) end
  E.item_sleep = function(L) return K.status(L, { name = "NS_gen_item_sleep", comment = "Asleep: blue-violet swirl over its head, loops. No ring (vfx shape inventory 2026-11-12).", tint = t(DREAM), col = DREAM,
    over = { mat = "gen_swirl", size = 100, z = 220, spin = true }, motes = { n = 2, z = 200, r = 20, up = 60, mat = "gen_star", size = { 6, 12 } } }) end
end
