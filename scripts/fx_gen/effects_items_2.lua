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
  local FLOOD = { 0.6, 1.7, 3.0 }       -- item_flood_book
  local WIND = { 1.4, 2.8, 2.2 }        -- the art of war wind chapters (item_d01_3_wind)
  local DISEASE = { 1.8, 2.8, 0.7 }     -- item_the_great_sword_of_disease (stinger01)
  local FIRE = { 3.0, 1.2, 0.35 }       -- item_fire_scroll

  -- The area cues the rules had drawn with a fixed ring (vfx shape inventory 2026-11-13, batch 153): each now has its
  -- edge at the skill's real radius (the cue carries `radius`; the fallback is the item's own radius).
  -- `flood_book_water` (flood book at the point, radius 400, again each tick). Water flash, the edge, splashes.
  E.item_flood = function(L) return K.burst(L, { name = "NS_gen_item_flood", comment = "Flood book: water flash, edge ring at the skill's radius, 14 splashes thrown up, 0.8 s.",
    tint = t(FLOOD), col = FLOOD, flash = 220, area = true, ring = K.radius(400) * 2, ring_k = 1.3, sparks = { n = 14, ring = 80, speed = { 60, 160 }, up = 380, mat = "gen_glow", size = { 10, 24 }, k = 1.2 }, dur = 0.9 }) end
  -- `item_d01_3_wind` (wind chapter shock round the caster, radius 900 to 1000 by the item). Wind flash, the edge,
  -- streaks swept flat outward.
  E.item_wind_shock = function(L) return K.burst(L, { name = "NS_gen_item_wind_shock", comment = "Wind chapter: jade-white flash, edge ring at the skill's radius, 18 streaks swept outward, 0.8 s.",
    tint = t(WIND), col = WIND, flash = 200, area = true, ring = K.radius(900) * 2, ring_k = 1.3, sparks = { n = 18, ring = 60, speed = { 600, 1000 }, size = { 12, 90 }, k = 1.2 }, dur = 0.9 }) end
  -- `stinger01` (sword of disease: allies within 800 of the caster). Sickly flash, the edge, motes rising.
  E.item_disease = function(L) return K.burst(L, { name = "NS_gen_item_disease", comment = "Sword of disease: sickly green flash, edge ring at the skill's radius, 12 motes rising, 0.8 s.",
    tint = t(DISEASE), col = DISEASE, flash = 200, area = true, ring = K.radius(800) * 2, ring_k = 1.3, sparks = { n = 12, ring = 60, speed = { 20, 60 }, up = 300, mat = "gen_glow", size = { 8, 20 }, k = 1.2 }, dur = 0.9 }) end
  -- `fire_scroll_cast` (fire scroll: allies within 700 of the caster). Fire flash, the edge, flames.
  E.item_fire_scroll = function(L) return K.burst(L, { name = "NS_gen_item_fire_scroll", comment = "Fire scroll: orange flash, edge ring at the skill's radius, 6 flames, 0.8 s.",
    tint = t(FIRE), col = FIRE, flash = 220, flash_k = 1.3, area = true, ring = K.radius(700) * 2, ring_k = 1.3, flames = 6, flame_r = 70, dur = 0.9 }) end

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

  -- The item areas the rules had drawn with a non-area shape (vfx shape inventory 2026-11-13, batch 154): each now has
  -- its edge at the skill's real radius (the cue carries `radius`; the fallback is the item's own radius).
  local SPIKE = { 2.5, 2.6, 2.8 }       -- item_the_great_sword_of_spike
  local OVERFLAME = { 3.0, 0.9, 0.25 }  -- item_the_overflame_art_of_war
  local ANGER = { 3.0, 0.5, 0.2 }       -- item_the_great_sword_of_anger
  local IGNITE = { 3.0, 1.6, 0.4 }      -- item_ignite_book
  local TOTEM = { 0.8, 2.8, 1.0 }       -- item_healing_totem / item_glass_mitsutomo
  local ICESTORM = { 1.6, 2.3, 3.0 }    -- item_ice_storm_book
  local FROZEN = { 0.8, 2.6, 3.0 }      -- item_frozen_ring
  local FUBUKI = { 2.2, 2.0, 3.0 }      -- item_fubuki_shoulders
  -- `item_the_great_sword_of_spike` (spikes round the caster, radius 600). Steel flash, the edge, a crack, spikes up.
  E.item_spike = function(L) return K.burst(L, { name = "NS_gen_item_spike", comment = "Sword of spikes: steel flash, edge ring at the skill's radius, crack, 14 spikes thrust up, 0.8 s.",
    tint = t(SPIKE), col = SPIKE, flash = 200, area = true, ring = K.radius(600) * 2, ring_k = 1.3, crack = 260, sparks = { n = 14, ring = 120, speed = { 20, 60 }, up = 700, mat = "gen_streak", size = { 14, 120 }, k = 1.4 }, dur = 0.9 }) end
  -- `overflame_chaos` (overflame art of war at the point, radius 650). Fire flash, the edge, flames.
  E.item_overflame = function(L) return K.burst(L, { name = "NS_gen_item_overflame", comment = "Overflame: red-orange flash, edge ring at the skill's radius, 10 flames, embers, 0.9 s.",
    tint = t(OVERFLAME), col = OVERFLAME, flash = 260, flash_k = 1.4, area = true, ring = K.radius(650) * 2, ring_k = 1.3, flames = 10, flame_r = 140, sparks = { n = 12, ring = 60, speed = { 200, 450 }, up = 260 }, dur = 1.0 }) end
  -- `clockwerk_para_rocket_flare_explosion` (sword of anger at the point, radius 350). Red blast, the edge, debris.
  E.item_anger_blast = function(L) return K.burst(L, { name = "NS_gen_item_anger_blast", comment = "Sword of anger blast: red flash, edge ring at the skill's radius, 14 sparks thrown up, 0.7 s.",
    tint = t(ANGER), col = ANGER, flash = 220, flash_k = 1.5, area = true, ring = K.radius(350) * 2, ring_k = 1.3, sparks = { n = 14, ring = 30, speed = { 300, 600 }, up = 300 }, dur = 0.8 }) end
  -- `ignite_book_blast` (ignite book at the point, radius 800). Amber flash, the edge, scorched crack, flames.
  E.item_ignite = function(L) return K.burst(L, { name = "NS_gen_item_ignite", comment = "Ignite book: amber flash, edge ring at the skill's radius, crack, 8 flames, 0.9 s.",
    tint = t(IGNITE), col = IGNITE, flash = 240, flash_k = 1.4, area = true, ring = K.radius(800) * 2, ring_k = 1.3, crack = 300, flames = 8, flame_r = 160, dur = 1.0 }) end
  -- `healing_totem_relocate` (the totem moves to the point, radius 250). Green column, the edge, motes rising.
  E.item_totem_move = function(L) return K.burst(L, { name = "NS_gen_item_totem_move", comment = "Healing totem relocate: green column, edge ring at the skill's radius, 10 motes rising, 0.8 s.",
    tint = t(TOTEM), col = TOTEM, column = { w = 110, h = 360, mat = "gen_glow", life = 0.4, k = 1.6 }, flash = 160, area = true, ring = K.radius(250) * 2, ring_k = 1.3,
    sparks = { n = 10, ring = 40, speed = { 10, 40 }, up = 300, mat = "gen_glow", size = { 8, 18 } }, dur = 0.9 }) end
  -- The three frost novas round the caster: the ice storm book (450), the frozen ring (375), the fubuki shoulders (800).
  E.item_icestorm_nova = function(L) return K.burst(L, { name = "NS_gen_item_icestorm_nova", comment = "Ice storm book nova: frost flash, edge ring at the skill's radius, 16 ice shards up, 0.8 s.",
    tint = t(ICESTORM), col = ICESTORM, flash = 220, area = true, ring = K.radius(450) * 2, ring_k = 1.4, sparks = { n = 16, ring = 60, speed = { 100, 250 }, up = 420, mat = "gen_star", size = { 10, 26 }, k = 1.3 }, dur = 0.9 }) end
  E.item_frozen_nova = function(L) return K.burst(L, { name = "NS_gen_item_frozen_nova", comment = "Frozen ring nova: cyan flash, edge ring at the skill's radius, frost crack, 12 shards, 0.8 s.",
    tint = t(FROZEN), col = FROZEN, flash = 200, area = true, ring = K.radius(375) * 2, ring_k = 1.4, crack = 200, sparks = { n = 12, ring = 40, speed = { 250, 450 }, up = 150, mat = "gen_star", size = { 8, 22 } }, dur = 0.9 }) end
  E.item_fubuki_nova = function(L) return K.burst(L, { name = "NS_gen_item_fubuki_nova", comment = "Fubuki crystal nova: pale violet flash, edge ring at the skill's radius, 18 crystals swept out, 0.9 s.",
    tint = t(FUBUKI), col = FUBUKI, flash = 240, area = true, ring = K.radius(800) * 2, ring_k = 1.4, sparks = { n = 18, ring = 60, speed = { 500, 900 }, up = 120, mat = "gen_star", size = { 10, 28 }, k = 1.3 }, dur = 1.0 }) end
end
