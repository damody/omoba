-- Items, second batch: the area books and thrown tools players cast in fights (vfx inventory priority 42:
-- docs/character_pipeline/items/batch_I*.lua) and the dragonfly spear's mana burn. Shapes from kit.lua (hero
-- centimetres). Each item keeps one hue of its own. A `to` cue is drawn at its source.
local K = require("fx_gen.kit")

return function(E)
  local STORM = { 1.5, 1.9, 3.0 }       -- item_thunderstorms
  local HEAVEN = { 2.9, 2.6, 1.4 }      -- item_the_storm_call_book
  local RED = { 3.0, 0.6, 0.5 }         -- item_the_red_lightning_chapter
  local ROCK = { 2.6, 1.5, 0.7 }        -- item_rockfall_book
  local NAPALM = { 3.0, 1.3, 0.3 }      -- item_napalm_bomb
  local STEEL = { 2.4, 2.6, 2.9 }       -- item_shuriken
  local RATION = { 1.4, 2.8, 1.0 }      -- item_rations
  local MANA = { 1.0, 1.3, 3.0 }        -- item_the_great_spear_of_dragonfly mana burn
  local function t(col) return { col[1] / 3, col[2] / 3, col[3] / 3 } end

  -- `thunderstorms_cloud` (thunderstorm book at the point, radius 600) and `thunderstorms_bolt` (each foe struck, 5 times).
  E.item_storm_cloud = function(L) return K.burst(L, { name = "NS_gen_item_storm_cloud", comment = "Thunderstorm book: storm-blue flash, edge ring at the skill's radius, storm smoke, 1.0 s.",
    tint = t(STORM), col = STORM, flash = 260, area = true, ring = K.radius(600) * 2, ring_k = 1.4, sparks = { n = 12, ring = 120, speed = { 60, 140 }, up = 80, mat = "gen_smoke", size = { 40, 80 }, k = 0.8 }, z = 250, dur = 1.2 }) end
  E.item_storm_bolt = function(L) return K.burst(L, { name = "NS_gen_item_storm_bolt", comment = "Thunderstorm strike: blue bolt from above, flash, sparks; no ring, 0.4 s; lean.",
    tint = t(STORM), col = STORM, column = { w = 90, h = 420, mat = "gen_bolt", life = 0.22, k = 2.2 }, flash = 150, flash_k = 1.4, sparks = { n = 6, speed = { 200, 400 }, up = 40 }, dur = 0.5 }) end

  -- `storm_call_lightning` (book of heavenly thunder at the point, radius 500). A gold bolt, flash, the edge.
  E.item_heaven_thunder = function(L) return K.burst(L, { name = "NS_gen_item_heaven_thunder", comment = "Heavenly thunder: gold bolt, flash, edge ring at the skill's radius, 10 sparks, 0.6 s.",
    tint = t(HEAVEN), col = HEAVEN, column = { w = 140, h = 500, mat = "gen_bolt", life = 0.3, k = 2.2 }, flash = 260, flash_k = 1.4, area = true, ring = K.radius(500) * 2, ring_k = 1.4,
    sparks = { n = 10, ring = 40, speed = { 300, 550 } }, dur = 0.8 }) end

  -- `red_lightning_bolt` (red thunder scroll: from the caster to each foe it strikes, User.To). A red lightning beam.
  E.item_red_thunder = function(L) return K.beam(L, { name = "NS_gen_item_red_thunder", comment = "Red thunder scroll: red lightning from the caster to the foe, jittered arc, flares; 0.5 s.",
    tint = t(RED), col = RED, n = 60, w = 26, core_k = 1.8, arc = 30, arc_w = 50, arc_k = 1.5, flare = 110, dur = 0.6 }) end

  -- `rockfall_meteor` (rockfall book at the point, radius 300). Amber flash, the edge, crack, rocks thrown up.
  E.item_rockfall = function(L) return K.burst(L, { name = "NS_gen_item_rockfall", comment = "Rockfall book: amber flash, edge ring at the skill's radius, crack, 12 rocks, 0.8 s.",
    tint = t(ROCK), col = ROCK, flash = 220, area = true, ring = K.radius(300) * 2, ring_k = 1.4, crack = 220, sparks = { n = 12, ring = 40, speed = { 200, 400 }, up = 260, size = { 12, 26 }, k = 1.4 }, dur = 0.9 }) end

  -- `snapjaw_rocket_explosion` (napalm bomb at the point, radius 300). Orange blast, flames, the edge.
  E.item_napalm = function(L) return K.burst(L, { name = "NS_gen_item_napalm", comment = "Napalm bomb: orange flash, edge ring at the skill's radius, 8 flames, 14 sparks, 0.8 s.",
    tint = t(NAPALM), col = NAPALM, flash = 240, flash_k = 1.4, area = true, ring = K.radius(300) * 2, ring_k = 1.4, flames = 8, flame_r = 90, sparks = { n = 14, ring = 30, speed = { 300, 600 }, up = 200 }, dur = 0.9 }) end

  -- `shuriken_projectile` (a thrown shuriken in flight). A spinning steel star with a short trail; loops, lean.
  E.item_shuriken = function(L) return K.flight(L, { name = "NS_gen_item_shuriken", comment = "Shuriken: spinning steel star, glow, short trail; loops, lean.",
    tint = t(STEEL), col = STEEL, head = { mat = "gen_star", size = 90, spin = true, k = 1.8 }, glow = 110, trail = { n = 8, size = { 6, 16 } } }) end

  -- `rations_restore` (army provision pill on the caster). A green lift: pillar, motes rising, body glow.
  E.item_rations = function(L) return K.rise(L, { name = "NS_gen_item_rations", comment = "Provision pill: green pillar from the feet, 12 motes rising, body glow; 0.9 s.",
    tint = t(RATION), col = RATION, column = { w = 70, h = 300, k = 1.2 }, motes = { n = 12, r = 35, up = 300, mat = "gen_star", size = { 8, 16 }, k = 1.5 }, glow = 160, glow_k = 0.7, dur = 1.0 }) end

  -- `nyx_mana_burn_flames` (dragonfly spear burns a foe's mana). Blue flames licking up, sparks; 0.5 s, lean.
  E.item_mana_burn = function(L) return K.burst(L, { name = "NS_gen_item_mana_burn", comment = "Mana burn: blue flash, 5 blue flames licking up, sparks; no ring, 0.5 s; lean.",
    tint = t(MANA), col = MANA, flash = 130, flash_k = 1.3, flames = 5, flame_r = 40, sparks = { n = 6, speed = { 80, 160 }, up = 160 }, dur = 0.6 }) end
end
