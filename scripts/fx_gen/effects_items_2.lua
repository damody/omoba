-- Items, second batch: the area books and thrown tools players cast in fights (vfx inventory priority 42:
-- docs/character_pipeline/items/batch_I*.lua) and the dragonfly spear's mana burn. Shapes from kit.lua (hero
-- centimetres). Each item keeps one hue of its own. A `to` cue is drawn at its source.
local F = require("fx_gen.forms")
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
  -- The states below keep the body they are on clear (S-035, 2026-12-25): their glow is on the ground (K.status foot), a
  -- shield is a thin contour (rim). Flames beside the body, not in front of it:
  local function side_flames(L, col, n) return K.flames(L, { name = "NE_SideFlames", n = n, col = K.peak(col, 1.7), r = 62, size = 80, up = 40, z = 24 }) end
  -- Harm that lingers falls and healing rises (2026-12-26): told apart by shape, not only by green against green.
  local VENOM, VENOM_HI, JADE, JADE_HI = { 0.62, 0.72, 0.04 }, { 1.25, 1.45, 0.12 }, { 0.10, 1.45, 1.05 }, { 0.85, 1.8, 1.6 }
  local function venom_pool(L) return L.ground({ name = "NE_Pool", comment = "Dark venom pool.", material = "gen_dark_flat", life = 1.0, rate = 2, loop = "Infinite", from = 105, to = 111, z = 3,
    color = "float4(0.05, 0.09, 0.01, 0.75 * " .. K.PULSE .. ")" }) end
  local function venom_shine(L) return L.sparks({ name = "NE_DripShine", comment = "Wet shine on the drops.", rate = 8, loop = "Infinite", z = 170, shape = "ring", radius = 62, speed = { 0, 4 }, up = -200, drag = 0.2,
    life = { 0.6, 0.8 }, size = { 9, 40 }, material = "gen_streak", color = ("float4(%s, %s, %s, saturate(Particles.NormalizedAge * 8.0) * %s)"):format(VENOM_HI[1], VENOM_HI[2], VENOM_HI[3], L.FADE), camera = 24 }) end
  local function light_threads(L) return L.sparks({ name = "NE_Threads", comment = "Thin threads of light going up.", rate = 8, loop = "Infinite", z = 20, shape = "ring", radius = 56, speed = { 0, 4 }, up = 230, drag = 0.4,
    life = { 0.5, 0.7 }, size = { 14, 110 }, material = "gen_streak", color = ("float4(%s, %s, %s, %s)"):format(JADE[1], JADE[2], JADE[3], L.FADE), camera = 12 }) end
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
    tint = t(STORM), col = STORM, flash = 260, area = true, ring = K.radius(600) * 2, ring_k = 1.4, sparks = { n = 12, ring = 120, speed = { 60, 140 }, up = 80, mat = "gen_proc_earth_ash", size = { 40, 80 }, k = 0.8 }, z = 250, dur = 1.2 }) end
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

  -- Item areas round the caster (vfx shape inventory 2026-11-13, batch 155): the edge at the skill's real radius.
  local FLAMEWAR = { 3.0, 1.0, 0.3 }    -- the art of war flame chapters (item_d03_fire)
  local KOUSETSU = { 3.0, 2.0, 0.6 }    -- item_kousetsusamonnji (fire_scroll_d03)
  local RESTORE = { 2.8, 2.5, 1.0 }     -- item_contemporary_armor
  local REVEAL = { 2.4, 2.4, 3.0 }      -- item_cross_spear
  local INSIGHT = { 1.6, 2.8, 3.0 }     -- the insight gems and prophet armours
  -- `item_d03_fire` (flame chapter: allies within 700 of the caster). Fire flash, the edge, flames round him.
  E.item_flame_war = function(L) return K.burst(L, { name = "NS_gen_item_flame_war", comment = "Flame chapter: orange flash, edge ring at the skill's radius, 8 flames, 0.8 s.",
    tint = t(FLAMEWAR), col = FLAMEWAR, flash = 220, flash_k = 1.3, area = true, ring = K.radius(700) * 2, ring_k = 1.3, flames = 8, flame_r = 80, dur = 0.9 }) end
  -- `fire_scroll_d03` (kousetsu samonji: allies within 700). Gold-fire flash, the edge, sparks thrown up.
  E.item_kousetsu = function(L) return K.burst(L, { name = "NS_gen_item_kousetsu", comment = "Kousetsu samonji: gold-fire flash, edge ring at the skill's radius, 14 sparks up, 0.8 s.",
    tint = t(KOUSETSU), col = KOUSETSU, star = { mat = "gen_star", size = 160, spin = true }, flash = 200, area = true, ring = K.radius(700) * 2, ring_k = 1.3,
    sparks = { n = 14, ring = 50, speed = { 60, 160 }, up = 520 }, dur = 0.9 }) end
  -- `contemporary_armor_restore` (allies within 1200 restored). Soft gold column, the edge, motes rising.
  E.item_restore = function(L) return K.burst(L, { name = "NS_gen_item_restore", comment = "Contemporary armour restore: soft gold column, edge ring at the skill's radius, 12 motes rising, 0.9 s.",
    tint = t(RESTORE), col = RESTORE, column = { w = 120, h = 380, mat = "gen_glow", life = 0.45, k = 1.4 }, flash = 180, area = true, ring = K.radius(1200) * 2, ring_k = 1.2,
    sparks = { n = 12, ring = 50, speed = { 10, 40 }, up = 300, mat = "gen_glow", size = { 8, 18 } }, dur = 1.0 }) end
  -- `reveal_map` (cross spear: enemies within 1200 revealed) and `insight_gem_reveal_map` (the insight gems, 1200). A
  -- glint over him and the edge sweeping out to the reach.
  E.item_reveal = function(L) return K.burst(L, { name = "NS_gen_item_reveal", comment = "Cross spear reveal: white star over him, edge ring sweeping to the skill's radius, 0.9 s.",
    tint = t(REVEAL), col = REVEAL, star = { mat = "gen_star", size = 200, spin = true }, z = 230, flash = 160, area = true, ring = K.radius(1200) * 2, ring_k = 1.3, dur = 1.0 }) end
  E.item_insight = function(L) return K.burst(L, { name = "NS_gen_item_insight", comment = "Insight gem reveal: cyan star over him, glints, edge ring sweeping to the skill's radius, 0.9 s.",
    tint = t(INSIGHT), col = INSIGHT, star = { mat = "gen_star", size = 180, spin = true }, z = 230, flash = 160, area = true, ring = K.radius(1200) * 2, ring_k = 1.3,
    sparks = { n = 10, ring = 30, speed = { 150, 300 }, mat = "gen_star", size = { 8, 20 } }, dur = 1.0 }) end

  -- Beams, blinks and arrivals (vfx shape inventory 2026-11-13, batch 156).
  local MOON = { 2.4, 2.6, 3.0 }        -- item_moon_mirror
  local FLASH = { 1.8, 2.6, 3.0 }       -- item_flash_ring / item_flash_shoes
  local KAMI = { 3.0, 2.4, 1.6 }        -- item_kaminaobi
  -- `moon_mirror_cast` (the moon mirror raised). A silver pillar and moon glints rising round him.
  E.item_moon_cast = function(L) return K.rise(L, { name = "NS_gen_item_moon_cast", comment = "Moon mirror cast: silver pillar from the feet, 10 glints rising, body glow; 0.8 s.",
    tint = t(MOON), col = MOON, column = { w = 80, h = 320, k = 1.3 }, motes = { n = 10, r = 40, up = 320, mat = "gen_star", size = { 8, 18 }, k = 1.5 }, glow = 150, glow_k = 0.6, dur = 0.9 }) end
  -- `moon_mirror_wave` (from the mirror's current holder to each unit it reaches, `to` it). Silver light along it.
  E.item_moon_wave = function(L) return K.beam(L, { name = "NS_gen_item_moon_wave", comment = "Moon mirror wave: silver light from the mirror to the unit, soft arc, flares; 0.5 s.",
    tint = t(MOON), col = MOON, n = 50, w = 26, core_k = 1.4, arc = 16, arc_w = 40, mat = "gen_glow", arc_k = 0.9, flare = 100, dur = 0.6 }) end
  -- `flash_ring_start` (flash ring / flash shoes: from where he stands to the point, `to` it). Afterimages along the
  -- blink, a puff where he left and a flare where he lands.
  E.item_blink = function(L) return K.dash(L, { name = "NS_gen_item_blink", comment = "Flash ring blink: 26 faint cyan afterimages along the path, puff where he left, flare where he lands; 0.6 s.",
    tint = t(FLASH), col = FLASH, n = 26, w = 34, h = 110, k = 0.8, puff = 120, puff_mat = "gen_glow", dur = 0.7 }) end
  -- `flash_ring_end` (where he lands). A cyan star and sparks; no ring.
  -- (batch 172) ALICE's NS_Shibako_Dodge where he lands: dark disc, wide cyan flare burst, glow, sparks, smoke, twinkles.
  E.item_blink_land = function(L) return K.adodge(L, { name = "NS_gen_item_blink_land", comment = "Flash ring landing (ALICE Shibako_Dodge): dark disc, wide cyan flare burst, glow, sparks, smoke, twinkles; 0.8 s.",
    tint = { 0.60, 0.87, 1.00 }, col = { 0.6, 2.0, 4.0 } }) end
  -- `kaminaobi_glaive` (he appears at the unit and strikes). A gold crossed cut and a spray of glints.
  E.item_kaminaobi = function(L) return K.slash(L, { name = "NS_gen_item_kaminaobi", comment = "Kaminaobi arrival: gold crossed cut, flash, spray of glints; 0.4 s.",
    tint = t(KAMI), col = KAMI, cut = { mat = "gen_cut_cross", size = 220, k = 1.6 }, flash = 160, spray = { n = 10, speed = { 300, 550 }, size = { 8, 26 } }, dur = 0.5 }) end

  -- Item auras and the buffs they give (vfx shape inventory 2026-11-13, batch 157). A status cue gets no radius from
  -- the runtime (OmUnitActor SyncStatusCue), so an aura's edge stays at the item's own radius.
  local BURNARMOR = { 3.0, 1.1, 0.3 }   -- flame armour, scale armour, fox-fire armour (flame_armor_aura)
  local SILVER = { 2.6, 2.7, 3.0 }      -- item_the_great_silver_armor
  local REGEN = { 0.9, 2.8, 1.1 }       -- the healing totem's regeneration on each ally
  local MINION = { 1.9, 2.8, 0.8 }      -- the sword of disease's buff on each minion
  -- `flame_armor_aura` (on the wearer: burns foes within 350 to 500 by the item). Small flames, a warm glow on the
  -- ground, the edge at 400.
  -- 2026-12-25: his body stays clear (the 150 cm glow on his chest hid him, same fault as S-035): the fire is at his
  -- feet and outside his shoulders.
  E.item_burn_armor = function(L)
    local HEAT = { 2.2, 0.62, 0.12 }
    local SIDE = "(frac(float(Particles.UniqueID) * 0.5) < 0.25 ? -1.0 : 1.0)"
    return K.status(L, { name = "NS_gen_item_burn_armor", comment = "Flame armour aura: small flames round his feet and outside his shoulders, glow on the ground, his body clear; edge ring at 400 (a status cue has no radius); loops.",
      tint = t(BURNARMOR), col = BURNARMOR, edge = 400, edge_k = 0.6, motes = { n = 4, up = 120, r = 62, size = { 4, 12 } }, extra = {
        K.flames(L, { name = "NE_FeetFlames", n = 16, col = HEAT, r = 60, size = 92, up = 40, z = 22, k = 1.25 }),
        L.emitter({ name = "NE_Shoulder", comment = "Small flames outside each shoulder, 7 a second.", material = "gen_proc_ember_plume", life = { 0.35, 0.5 }, rate = 7, loop = "Infinite", camera = 15,
          spawn = { ("Position Particles.Position = hlsl { float3(0.0, %s * 54.0, 138.0) * User.Scale };"):format(SIDE), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 60.0));" },
          update = { "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
            L.size(44, 62, "(1.0 - Particles.NormalizedAge * 0.6)"), L.color(K.c(HEAT, 1.25, K.PULSE)) } }),
        L.ground({ name = "NE_Foot", comment = "Warm glow 150 cm at his feet.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", from = 145, to = 155, z = 4, color = K.c(HEAT, 0.5, "0.5 * " .. K.PULSE) }) } })
  end
  -- `item_the_great_silver_armor` (on the wearer: foes within 450 miss). Silver threads circling him, the edge at 450.
  E.item_silver_aura = function(L) return K.status(L, { name = "NS_gen_item_silver_aura", comment = "White lacing aura: 3 silver glints circling him, faint glow at his feet, edge ring at 450; loops.",
    tint = t(SILVER), col = SILVER, foot = { size = 190, k = 0.7 }, orbit = { n = 3, r = 66, z = 110, size = 36, mat = "gen_star", speed = 2.0944 }, edge = 450, edge_k = 0.6 }) end
  -- `healing_totem_glow` (on each ally the totem heals): a green glow and green motes rising; no ring, it is a buff.
  E.item_totem_regen = function(L) return K.status(L, { name = "NS_gen_item_totem_regen", comment = "Healing totem regeneration on an ally: jade glow at the feet, four-point lights and thin threads rising round it; loops. No ring (a buff on the unit).",
    tint = { 0.1, 1.0, 0.75 }, col = JADE, foot = { size = 215, k = 0.85 }, heal_lights = { n = 9, up = 170, col = JADE_HI }, extra = { light_threads(L) } }) end
  -- `dropped_tango_aura` (on each minion the sword of disease strengthens): a sickly glow and sparks; no ring.
  E.item_minion_buff = function(L) return K.status(L, { name = "NS_gen_item_minion_buff", comment = "Sword of disease minion buff: sickly glow at its feet, sparks rising round it; loops. No ring (a buff on the unit).",
    tint = t(MINION), col = MINION, foot = { size = 170 }, motes = { n = 9, up = 140, r = 58, size = { 12, 28 }, k = 1.3 } }) end

  -- Item hits on one unit, and two that are an area round the unit struck (vfx shape inventory 2026-11-13, batch 158).
  local IZUMI = { 3.0, 2.6, 1.2 }       -- item_izuminokami_kanesada
  local BIZEN = { 2.8, 2.8, 1.6 }       -- item_bizennosafunekanemitsu
  local KOKUMO = { 1.2, 2.2, 3.0 }      -- item_kokumo
  local THIEF = { 1.6, 0.9, 3.0 }       -- item_mana_thief / the new moon sword (nyx_mana_burn)
  local SPELLBOOK = { 2.4, 1.2, 3.0 }   -- item_spell_book
  local DRAIN = { 3.0, 0.4, 0.6 }       -- item_the_great_sword_of_drain
  local YUBASHIRI = { 1.8, 2.6, 3.0 }   -- item_yubashiri
  -- `izuminokami_holy_bolt` (on the unit). A gold bolt from above, a star and sparks; no ring.
  E.item_izumi_bolt = function(L) return K.burst(L, { name = "NS_gen_item_izumi_bolt", comment = "Izuminokami holy bolt: gold bolt from above, star, sparks; no ring, 0.5 s.",
    tint = t(IZUMI), col = IZUMI, column = { w = 100, h = 420, mat = "gen_bolt", life = 0.25, k = 2.0 }, star = { mat = "gen_star", size = 150, spin = true }, sparks = { n = 8, speed = { 200, 380 }, up = 80 }, dur = 0.6 }) end
  -- `bizen_holy_bolt` (on the unit, slowing foes within 300 of it). A gold-white bolt, the edge.
  E.item_bizen_bolt = function(L) return K.burst(L, { name = "NS_gen_item_bizen_bolt", comment = "Bizen holy bolt: gold-white bolt, flash, edge ring at the skill's radius, 0.7 s.",
    tint = t(BIZEN), col = BIZEN, column = { w = 110, h = 420, mat = "gen_bolt", life = 0.28, k = 2.0 }, flash = 180, area = true, ring = K.radius(300) * 2, ring_k = 1.3, dur = 0.8 }) end
  -- `kokumo_frost_nova` (round the unit struck: 400 on the active, 225 on the proc). Frost flash, the edge, shards.
  E.item_kokumo_nova = function(L) return K.burst(L, { name = "NS_gen_item_kokumo_nova", comment = "Kokumo frost nova: frost flash, edge ring at the skill's radius, 10 shards out, 0.6 s.",
    tint = t(KOKUMO), col = KOKUMO, flash = 170, area = true, ring = K.radius(400) * 2, ring_k = 1.3, sparks = { n = 10, ring = 20, speed = { 250, 450 }, up = 80, mat = "gen_star", size = { 8, 22 } }, dur = 0.7 }) end
  -- `nyx_mana_burn` (the unit's mana burnt). A violet star drawn in and sparks thrown out; no ring.
  E.item_mana_thief = function(L) return K.burst(L, { name = "NS_gen_item_mana_thief", comment = "Mana thief burn: violet star, flash, 8 sparks out; no ring, 0.4 s; lean.",
    tint = t(THIEF), col = THIEF, star = { mat = "gen_star", size = 140, spin = true }, flash = 120, sparks = { n = 8, speed = { 200, 400 }, up = 60 }, dur = 0.5 }) end
  -- `spell_book_hit` (on the unit). An arcane crossed mark and glints; no ring.
  E.item_spellbook_hit = function(L) return K.slash(L, { name = "NS_gen_item_spellbook_hit", comment = "Spell book hit: violet crossed mark, flash, glints; 0.4 s.",
    tint = t(SPELLBOOK), col = SPELLBOOK, cut = { mat = "gen_cut_cross", size = 160, k = 1.5 }, flash = 130, spray = { n = 8, speed = { 200, 400 }, size = { 6, 18 }, mat = "gen_star" }, dur = 0.5 }) end
  -- `ta_focal_base_attack_explosion` (the drain sword's hit). A crimson cut and blood drops; no ring.
  E.item_drain_hit = function(L) return K.slash(L, { name = "NS_gen_item_drain_hit", comment = "Drain sword hit: crimson cut, flash, drops; 0.35 s; lean.",
    tint = t(DRAIN), col = DRAIN, cut = { size = 170, k = 1.5 }, flash = 110, spray = { n = 6, speed = { 200, 380 }, size = { 6, 16 } }, dur = 0.45 }) end
  -- `spike_toss` (each unit the spikes throw up). Steel spikes bursting up under it; no ring.
  E.item_spike_toss = function(L) return K.burst(L, { name = "NS_gen_item_spike_toss", comment = "Spike toss: steel spikes bursting up under the unit, flash; no ring, 0.5 s.",
    tint = t(SPIKE), col = SPIKE, flash = 110, sparks = { n = 8, ring = 30, speed = { 10, 40 }, up = 650, mat = "gen_streak", size = { 12, 100 }, k = 1.4, z = 10 }, dur = 0.6 }) end
  -- `frost_nova` (yubashiri on the unit). A frost star, cold flash and shards; no ring.
  E.item_yubashiri_frost = function(L) return K.burst(L, { name = "NS_gen_item_yubashiri_frost", comment = "Yubashiri frost: frost star, cold flash, 8 shards; no ring, 0.5 s.",
    tint = t(YUBASHIRI), col = YUBASHIRI, star = { mat = "gen_star", size = 150, spin = true }, flash = 140, sparks = { n = 8, speed = { 200, 400 }, up = 100, mat = "gen_star", size = { 6, 18 } }, dur = 0.6 }) end

  -- Item casts on the user (vfx shape inventory 2026-11-13, batch 159): a shape of their own, no ring.
  local NINJA = { 1.8, 1.2, 3.0 }       -- item_ninja_sword
  local TALISMAN = { 2.8, 2.4, 1.2 }    -- item_protection_amulet / item_magic_talisman
  local MEISO = { 1.0, 1.6, 3.0 }       -- item_the_poketto_of_meiso
  local TIGER = { 3.0, 1.8, 0.5 }       -- the tiger and soul swords (iron_talon)
  local LANTERN = { 3.0, 2.2, 1.0 }     -- item_reito_lantern
  -- `powershot_falcon_bow` (the ninja sword drawn). A violet streak drawn along his facing and a flash.
  E.item_ninja_draw = function(L) return K.slash(L, { name = "NS_gen_item_ninja_draw", comment = "Ninja sword draw: violet cut ahead, flash, glints; 0.4 s.",
    tint = t(NINJA), col = NINJA, cut = { mat = "gen_crescent", size = 220, k = 1.5 }, flash = 120, spray = { n = 8, speed = { 300, 550 }, size = { 6, 18 } }, dur = 0.5 }) end
  -- `magic_talisman_block` (a spell blocked on him). A gold shell flaring and glints.
  E.item_talisman_block = function(L) return K.burst(L, { name = "NS_gen_item_talisman_block", comment = "Talisman block: gold shell flaring, star, glints; no ring, 0.5 s.",
    tint = t(TALISMAN), col = TALISMAN, star = { mat = "gen_shield", size = 200 }, flash = 150, sparks = { n = 10, speed = { 200, 380 }, up = 100, mat = "gen_star", size = { 6, 16 } }, dur = 0.6 }) end
  -- `mana_potion` (the meditation pouch: mana restored). A blue pillar and motes rising.
  E.item_meiso = function(L) return K.rise(L, { name = "NS_gen_item_meiso", comment = "Meditation pouch: blue pillar from the feet, 10 motes rising, body glow; 0.9 s.",
    tint = t(MEISO), col = MEISO, column = { w = 70, h = 300, k = 1.2 }, motes = { n = 10, r = 35, up = 300, mat = "gen_glow", size = { 8, 16 }, k = 1.4 }, glow = 150, glow_k = 0.6, dur = 1.0 }) end
  -- `iron_talon` (the tiger and soul swords' strength on him). An amber crescent cut and a flash.
  E.item_tiger = function(L) return K.slash(L, { name = "NS_gen_item_tiger", comment = "Tiger sword: amber crescent cut, flash, sparks; 0.45 s.",
    tint = t(TIGER), col = TIGER, cut = { mat = "gen_crescent", size = 210, k = 1.6 }, flash = 140, spray = { n = 8, speed = { 250, 450 }, size = { 6, 20 } }, dur = 0.5 }) end
  -- `reito_lantern_cast` (the lantern raised). A warm flash over his hand and embers rising.
  E.item_lantern_cast = function(L) return K.rise(L, { name = "NS_gen_item_lantern_cast", comment = "Reito lantern cast: warm glow, 10 embers rising; 0.8 s.",
    tint = t(LANTERN), col = LANTERN, motes = { n = 10, r = 30, up = 260, size = { 6, 16 }, k = 1.6 }, glow = 160, glow_k = 0.8, dur = 0.9 }) end
  -- `fade_bolt_cast` (the sword of anger raised before its blast). A red pillar and sparks rising.
  E.item_anger_cast = function(L) return K.rise(L, { name = "NS_gen_item_anger_cast", comment = "Sword of anger cast: red pillar, 10 sparks rising, glow; 0.7 s.",
    tint = t(ANGER), col = ANGER, column = { w = 80, h = 280, k = 1.3 }, motes = { n = 10, r = 30, up = 320, size = { 6, 16 }, k = 1.6 }, glow = 140, glow_k = 0.6, dur = 0.8 }) end
  -- `false_promise_heal` (the drain sword heals him). Crimson motes drawn up into him and a soft glow.
  E.item_drain_heal = function(L) return K.rise(L, { name = "NS_gen_item_drain_heal", comment = "Drain sword heal: crimson glow, 8 motes rising into him; 0.7 s.",
    tint = t(DRAIN), col = DRAIN, motes = { n = 8, r = 40, up = 220, mat = "gen_glow", size = { 6, 14 }, k = 1.3 }, glow = 140, glow_k = 0.6, dur = 0.8 }) end

  -- Item buffs on a unit (vfx shape inventory 2026-11-13, batch 160): a look of their own on the body, no ring.
  local IMMUNE = { 3.0, 2.5, 1.0 }      -- the spell-immune boots and armours (item_perceive_wine)
  local MOUNTAIN = { 2.4, 1.7, 0.8 }    -- the mountain chapters (item_d01_overhead)
  local WINDCH = { 1.4, 2.8, 2.0 }      -- the wind chapters (item_d02_overhead)
  local FIRECH = { 3.0, 1.1, 0.3 }      -- the fire chapters (item_d03_overhead)
  local FIRESCROLL = { 3.0, 0.7, 0.2 }  -- the fire scroll and red spear's attack buff (fire_scroll_overhead)
  local KOUSETSUB = { 3.0, 2.0, 0.6 }   -- kousetsu samonji's attack buff (fire_scroll_d03_overhead)
  local SAKE = { 3.0, 0.5, 0.5 }        -- the sake and liquor's rage (lone_druid_rabid_glow)
  local BLOCK = { 2.8, 2.5, 1.0 }       -- contemporary armour's block (contemporary_armor_shield)
  -- `item_perceive_wine` (spell immunity from the boots and armours). A faint gold shell and glints round it.
  E.item_immune = function(L) return K.status(L, { name = "NS_gen_item_immune", comment = "Spell immunity: thin gold contour, glints rising; loops. No ground ring.",
    tint = t(IMMUNE), col = IMMUNE, rim = 176, motes = { n = 6, mat = "gen_star", up = 140, r = 66, size = { 6, 14 }, k = 1.3 } }) end
  -- `item_d01_overhead` (mountain chapter armour). Three amber stones circling low round him.
  E.item_mountain = function(L) return K.status(L, { name = "NS_gen_item_mountain", comment = "Mountain chapter armour: 3 amber stones circling low, faint glow; loops. No ring.",
    tint = t(MOUNTAIN), col = MOUNTAIN, orbit = { n = 3, r = 70, z = 60, size = 30, mat = "gen_star", speed = 1.5 }, glow = { size = 120, z = 70, k = 0.35 } }) end
  -- `item_d02_overhead` (wind chapter haste). Jade streaks rising fast round him.
  E.item_windhaste = function(L) return K.status(L, { name = "NS_gen_item_windhaste", comment = "Wind chapter haste: jade streaks rising fast round him; loops. No ring.",
    tint = t(WINDCH), col = WINDCH, motes = { n = 8, mat = "gen_streak", up = 320, size = { 8, 60 }, k = 1.2 } }) end
  -- `item_d03_overhead` (fire chapter attack). Flames at his hands and a warm glow.
  E.item_firech = function(L) return K.status(L, { name = "NS_gen_item_firech", comment = "Fire chapter attack: flames at his sides, warm glow at his feet; loops. No ring.",
    tint = t(FIRECH), col = FIRECH, foot = { size = 185 }, extra = { side_flames(L, FIRECH, 18) } }) end
  -- `fire_scroll_overhead` (fire scroll / red spear attack). A flame over his head and embers.
  E.item_firescroll_buff = function(L) return K.status(L, { name = "NS_gen_item_firescroll_buff", comment = "Fire scroll attack: flame over his head, embers rising; loops. No ring.",
    tint = t(FIRESCROLL), col = FIRESCROLL, over = { mat = "gen_proc_ember_plume", size = 70, z = 230 }, motes = { n = 4, up = 180, size = { 5, 12 }, k = 1.4 } }) end
  -- `fire_scroll_d03_overhead` (kousetsu samonji attack). A gold star over his head and gold embers.
  E.item_kousetsu_buff = function(L) return K.status(L, { name = "NS_gen_item_kousetsu_buff", comment = "Kousetsu samonji attack: gold star over his head, gold embers rising; loops. No ring.",
    tint = t(KOUSETSUB), col = KOUSETSUB, over = { mat = "gen_star", size = 60, z = 230, spin = true }, motes = { n = 4, up = 180, size = { 5, 12 }, k = 1.4 } }) end
  -- `lone_druid_rabid_glow` (sake and liquor rage). A red body glow pulsing and red motes.
  E.item_sake = function(L) return K.status(L, { name = "NS_gen_item_sake", comment = "Sake rage: red glow at his feet, red motes rising round him; loops. No ring.",
    tint = t(SAKE), col = SAKE, foot = { size = 220 }, motes = { n = 11, mat = "gen_glow", up = 150, r = 64, size = { 14, 32 }, k = 1.2 } }) end
  -- `contemporary_armor_shield` (contemporary armour's block). A soft gold shell.
  E.item_block = function(L) return K.status(L, { name = "NS_gen_item_block", comment = "Contemporary armour block: thin gold contour with glinting arcs, glow at his feet; loops. No ground ring.",
    tint = t(BLOCK), col = BLOCK, rim = 168, foot = { size = 160, k = 0.7 } }) end

  -- Item buffs on a unit, second part (vfx shape inventory 2026-11-13, batch 161): no ring.
  local AMULET = { 2.8, 2.4, 1.2 }      -- the protection amulet and magic talisman, ready (magic_talisman_protection)
  local LOGS = { 1.0, 2.6, 1.4 }        -- item_logs_big_tachi regeneration (item_spell_book_glow)
  local DARKARMOR = { 1.6, 0.8, 2.8 }   -- item_the_dark_armor regeneration (puck_dreamcoil_magic)
  local DEVIL = { 2.8, 0.5, 1.2 }       -- item_devil_supressor_armor shield (supressor_armor_shield)
  local MEISOB = { 1.0, 1.6, 3.0 }      -- the meditation pouch's regeneration (dropped_gem_ground)
  local FUBUKIB = { 2.2, 2.0, 3.0 }     -- item_fubuki_shoulders reactive armour (fubuki_frost_armor)
  local FLOODB = { 0.6, 1.7, 3.0 }      -- the flood book's rising current (flood_book_updraft)
  -- `magic_talisman_protection` (the talisman ready to block a spell). A small gold sigil turning over his head.
  E.item_amulet_ready = function(L) return K.status(L, { name = "NS_gen_item_amulet_ready", comment = "Talisman ready: small gold star turning over his head; loops, lean. No ring.",
    tint = t(AMULET), col = AMULET, over = { mat = "gen_star", size = 45, z = 230, spin = true, k = 1.2 } }) end
  -- `item_spell_book_glow` (logs big tachi regeneration). Green motes rising and a faint glow.
  E.item_logs_regen = function(L) return K.status(L, { name = "NS_gen_item_logs_regen", comment = "Logs big tachi regeneration: jade glow at his feet, four-point lights rising round him; loops. No ring.",
    tint = { 0.1, 1.0, 0.75 }, col = JADE, foot = { size = 185, k = 0.85 }, heal_lights = { n = 7, up = 150, col = JADE_HI } }) end
  -- `puck_dreamcoil_magic` (dark armour regeneration). Violet wisps circling his chest.
  E.item_darkarmor = function(L) return K.status(L, { name = "NS_gen_item_darkarmor", comment = "Dark armour regeneration: 3 violet wisps circling him, glow at his feet; loops. No ring.",
    tint = t(DARKARMOR), col = DARKARMOR, foot = { size = 175 }, orbit = { n = 3, r = 64, z = 100, size = 34, mat = "gen_glow", speed = 2.0944 } }) end
  -- `supressor_armor_shield` (devil suppressor armour shield). Three crimson plates circling him, short arcs glinting
  -- round him and a glow at his feet. His body stays clear: the shell it had hid him whole (S-035, 2026-12-25), and
  -- minions wear this too.
  E.item_devil_shield = function(L)
    local CRIMSON = { 0.95, 0.05, 0.22 }
    local TURN = "(float(Particles.UniqueID) * 2.0944 + Particles.Age * 2.0944)"
    return K.status(L, { name = "NS_gen_item_devil_shield", comment = "Devil suppressor shield: 3 crimson plates circling him, short arcs, glow at the feet, his body clear; loops. No ring.",
      tint = t(DEVIL), col = CRIMSON, motes = { n = 3, mat = "gen_glow", up = 110, r = 60, size = { 4, 10 } }, extra = {
        L.emitter({ name = "NE_Plates", comment = "3 upright plates 24 x 58 cm circling 66 cm out.", material = "gen_shape_rock", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 25,
          update = { ("Position Particles.Position = hlsl { float3(cos(%s) * 66.0, sin(%s) * 66.0, 90.0) * User.Scale };"):format(TURN, TURN),
            L.size(24, 58), L.color(K.c(CRIMSON, 1.0, "0.85")) } }),
        L.glow({ name = "NE_Rim", comment = "Short arcs 165 cm glinting round him.", material = "gen_shape_arc", life = 0.8, rate = 2.5, loop = "Infinite", z = 95, camera = 30, spin = true,
          from = 160, to = 168, color = K.c(CRIMSON, 0.8, "0.7 * " .. K.PULSE) }),
        L.ground({ name = "NE_Foot", comment = "Glow 120 cm at his feet.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", from = 115, to = 125, z = 4,
          color = K.c(CRIMSON, 0.7, "0.5 * " .. K.PULSE) }) } })
  end
  -- `dropped_gem_ground` (the meditation pouch regeneration). Blue motes rising slowly round him.
  E.item_meiso_regen = function(L) return K.status(L, { name = "NS_gen_item_meiso_regen", comment = "Meditation regeneration: blue motes rising slowly round him, glow at his feet; loops. No ring.",
    tint = t(MEISOB), col = MEISOB, foot = { size = 175 }, motes = { n = 10, mat = "gen_glow", up = 110, r = 62, size = { 12, 28 }, k = 1.3 } }) end
  -- `fubuki_frost_armor` (fubuki shoulders reactive armour). A pale frost shell and snow falling.
  E.item_fubuki_armor = function(L) return K.status(L, { name = "NS_gen_item_fubuki_armor", comment = "Fubuki reactive armour: thin frost contour, snow falling round him; loops. No ground ring.",
    tint = t(FUBUKIB), col = FUBUKIB, rim = 168, motes = { n = 7, mat = "gen_star", up = -90, r = 66, size = { 6, 12 }, k = 1.4, z = 165 } }) end
  -- `flood_book_updraft` (the flood book's rising current: crossing terrain). Water drops rising round his feet.
  E.item_flood_walk = function(L) return K.status(L, { name = "NS_gen_item_flood_walk", comment = "Flood rising current: water motes rising from his feet, swirl; loops. No ring.",
    tint = t(FLOODB), col = FLOODB, motes = { n = 8, mat = "gen_glow", up = 220, size = { 6, 14 }, k = 1.3, z = 10 }, glow = { size = 90, z = 30, k = 0.4 } }) end

  -- Item debuffs on a unit (vfx shape inventory 2026-11-13, batch 162): on the body, no ring.
  local BURNMARK = { 3.0, 1.0, 0.25 }   -- the flame armours' burn (flame_armor_burn)
  local SUKEZANE = { 0.8, 2.8, 0.4 }    -- item_sukezane poison
  local CHIDORI = { 1.8, 0.9, 3.0 }     -- item_chidori poison
  local FROSTLEG = { 1.0, 2.4, 3.0 }    -- frozen ring, kokumo, yubashiri slow (frozen_ring_ice)
  local COLD = { 1.6, 2.2, 3.0 }        -- fubuki and hurricane slow (generic_slowed_cold)
  local ROOTICE = { 1.4, 2.6, 3.0 }     -- ice storm book and kisyosen fuyuzuki root (maiden_frostbite)
  local IGNITEB = { 3.0, 1.4, 0.3 }     -- item_ignite_book burn (ignite_book_flames)
  local HEADSHOT = { 2.4, 2.4, 2.6 }    -- logs big tachi and spell book slow (sniper_headshot_slow)
  local BLIND = { 0.6, 0.6, 0.9 }       -- the white lacing's blind (item_the_great_silver_armor_b)
  local ARMORCUT = { 3.0, 0.3, 0.4 }    -- the drain sword's armour cut (great_sword_of_drain_ring)
  local PHYSAMP = { 1.8, 0.4, 2.6 }     -- the soul sword's physical amplification (necrolyte_base_attack_glow)
  E.item_burnmark = function(L) return K.status(L, { name = "NS_gen_item_burnmark", comment = "Flame armour burn: small flames licking at it, embers; loops. No ring.",
    tint = t(BURNMARK), col = BURNMARK, flames = 2, motes = { n = 3, up = 160, size = { 4, 10 }, k = 1.4 } }) end
  E.item_sukezane_poison = function(L) return K.status(L, { name = "NS_gen_item_sukezane_poison", comment = "Sukezane poison: dark sour-green pool at the feet, thick drops falling beside the body, bubbles swelling and popping; loops. No ring.",
    tint = VENOM, col = VENOM, foot = { size = 175, k = 0.42 }, drips = { n = 12, col = { 0.30, 0.40, 0.02 } }, bubbles = { col = { 0.34, 0.46, 0.03 }, hi = VENOM_HI }, extra = { venom_pool(L), venom_shine(L) } }) end
  E.item_chidori_poison = function(L) return K.status(L, { name = "NS_gen_item_chidori_poison", comment = "Chidori poison: violet crackle, violet drops dripping; loops. No ring.",
    tint = t(CHIDORI), col = CHIDORI, crackle = { size = 70, n = 3 }, drops = 3 }) end
  E.item_frost_legs = function(L) return K.status(L, { name = "NS_gen_item_frost_legs", comment = "Frost slow: cyan cold at the legs, snow drops; loops. No ring.",
    tint = t(FROSTLEG), col = FROSTLEG, glow = { size = 100, z = 30, k = 0.6 }, drops = 3 }) end
  E.item_cold_slow = function(L) return K.status(L, { name = "NS_gen_item_cold_slow", comment = "Cold slow: pale blue glow at the legs, frost motes sinking; loops. No ring.",
    tint = t(COLD), col = COLD, glow = { size = 130, z = 40, k = 0.9 }, motes = { n = 5, mat = "gen_star", up = -80, size = { 8, 16 }, k = 1.6, z = 140 } }) end
  E.item_ice_root = function(L) return K.status(L, { name = "NS_gen_item_ice_root", comment = "Ice root: frost glow at the feet, ice crackle; loops. No ring.",
    tint = t(ROOTICE), col = ROOTICE, glow = { size = 150, z = 30, k = 1.0 }, crackle = { size = 110, n = 6 } }) end
  E.item_ignite_burn = function(L) return K.status(L, { name = "NS_gen_item_ignite_burn", comment = "Ignite book burn: amber flames at its sides, glow at its feet; loops. No ring.",
    tint = t(IGNITEB), col = IGNITEB, foot = { size = 170 }, extra = { side_flames(L, IGNITEB, 14) } }) end
  E.item_headshot_slow = function(L) return K.status(L, { name = "NS_gen_item_headshot_slow", comment = "Headshot slow: grey weight glow at the legs, marks sinking round it; loops. No ring.",
    tint = t(HEADSHOT), col = HEADSHOT, glow = { size = 110, z = 40, k = 0.6 }, motes = { n = 6, mat = "gen_streak", up = -220, size = { 10, 60 }, k = 1.6, z = 220 } }) end
  E.item_blind = function(L) return K.status(L, { name = "NS_gen_item_blind", comment = "Blind: dark mist over its head; loops. No ring.",
    tint = t(BLIND), col = BLIND, over = { mat = "gen_proc_earth_ash", size = 90, z = 190, k = 0.8 } }) end
  E.item_armor_cut = function(L) return K.status(L, { name = "NS_gen_item_armor_cut", comment = "Drain sword armour cut: crimson marks sinking, faint crackle; loops. No ring.",
    tint = t(ARMORCUT), col = ARMORCUT, motes = { n = 4, mat = "gen_streak", up = -180, size = { 6, 36 }, k = 1.2, z = 200 }, crackle = { size = 60, n = 2 } }) end
  E.item_phys_amp = function(L) return K.status(L, { name = "NS_gen_item_phys_amp", comment = "Soul sword physical amplification: dark violet glow at the feet, motes sinking round it; loops. No ring.",
    tint = t(PHYSAMP), col = PHYSAMP, foot = { size = 200 }, motes = { n = 10, mat = "gen_glow", up = -100, r = 62, size = { 14, 30 }, k = 1.2, z = 170 } }) end

  -- Item projectiles in flight (vfx shape inventory 2026-11-13, batch 163): a head and a trail of their own; they loop
  -- and turn with their motion (registry `loop`, `face`).
  local FUYUZUKI = { 1.4, 2.4, 3.0 }    -- item_kisyosennfuyuzuki
  local STORMBOOK = { 1.6, 2.8, 2.4 }   -- item_storm_book
  local SADDLE = { 2.6, 1.8, 1.0 }      -- saddle_throw
  local NEBULA = { 2.0, 1.2, 3.0 }      -- item_club_of_nebula
  local ICEBLADE = { 1.8, 2.6, 3.0 }    -- item_ice_storm_book's blades
  local DART = { 1.6, 2.6, 0.8 }        -- the blowgun's dart
  local FAN = { 2.8, 2.6, 2.0 }         -- the commander's fan
  local DRAGON = { 3.0, 0.9, 0.2 }      -- the great dragon's breath
  E.item_fuyuzuki_bolt = function(L) return K.flight(L, { name = "NS_gen_item_fuyuzuki_bolt", comment = "Fuyuzuki bolt: ice star head, frost trail; loops, lean.",
    tint = t(FUYUZUKI), col = FUYUZUKI, head = { mat = "gen_star", size = 90, spin = true, k = 1.9 }, glow = 130, trail = { n = 14, size = { 6, 18 }, mat = "gen_star" } }) end
  E.item_storm_wind = function(L) return K.flight(L, { name = "NS_gen_item_storm_wind", comment = "Storm book wind: small jade swirl head, short streak trail; loops, very lean (about 28 fly at once).",
    tint = t(STORMBOOK), col = STORMBOOK, head = { mat = "gen_swirl", size = 100, spin = true, k = 0.9 }, trail = { n = 6, size = { 8, 30 }, mat = "gen_streak", k = 0.7 } }) end
  E.item_saddle = function(L) return K.flight(L, { name = "NS_gen_item_saddle", comment = "Saddle throw: spinning amber crescent, dust trail; loops, lean.",
    tint = t(SADDLE), col = SADDLE, head = { mat = "gen_crescent", size = 110, spin = true, k = 1.6 }, trail = { n = 10, size = { 10, 26 }, mat = "gen_proc_earth_ash", k = 0.6 } }) end
  E.item_nebula_wave = function(L) return K.flight(L, { name = "NS_gen_item_nebula_wave", comment = "Nebula club wave: violet swirl head, star trail; loops, lean.",
    tint = t(NEBULA), col = NEBULA, head = { mat = "gen_swirl", size = 140, spin = true, k = 1.8 }, glow = 170, trail = { n = 14, size = { 6, 18 }, mat = "gen_star" } }) end
  E.item_ice_blade = function(L) return K.flight(L, { name = "NS_gen_item_ice_blade", comment = "Ice storm blade: icy crescent head, frost trail; loops, lean.",
    tint = t(ICEBLADE), col = ICEBLADE, head = { mat = "gen_crescent", size = 100, k = 1.8 }, glow = 110, trail = { n = 12, size = { 6, 16 }, mat = "gen_star" } }) end
  E.item_dart = function(L) return K.flight(L, { name = "NS_gen_item_dart", comment = "Blowgun dart: small green streak head, faint trail; loops, lean.",
    tint = t(DART), col = DART, head = { mat = "gen_streak", size = 60, k = 2.0 }, trail = { n = 8, size = { 4, 10 } } }) end
  E.item_fan_wave = function(L) return K.flight(L, { name = "NS_gen_item_fan_wave", comment = "Commander's fan wave: pale crescent head, wind trail; loops, lean.",
    tint = t(FAN), col = FAN, head = { mat = "gen_crescent", size = 160, k = 1.5 }, glow = 140, trail = { n = 14, size = { 10, 40 }, mat = "gen_streak", k = 0.8 } }) end
  E.item_dragon_breath = function(L) return K.flight(L, { name = "NS_gen_item_dragon_breath", comment = "Great dragon breath: flame head, ember trail; loops.",
    tint = t(DRAGON), col = DRAGON, head = { mat = "gen_proc_ember_plume", size = 170, k = 1.8 }, glow = 220, trail = { n = 18, size = { 10, 36 }, up = 60 } }) end

  -- The rest of the item cues with a known shape (vfx shape inventory 2026-11-13, batch 164).
  local BIGTACHI = { 2.8, 2.8, 3.0 }    -- item_big_tachi crit ready
  local BLOWGUN = { 1.6, 2.6, 0.8 }     -- item_blowgun
  local BURROW = { 1.6, 1.2, 0.7 }      -- ninja2 underground
  local BLACKHOLE = { 1.4, 0.6, 2.6 }   -- item_logs_big_tachi black hole
  local NEBULAFIRE = { 3.0, 1.0, 0.5 }  -- item_the_club_of_nebula breath
  local HUNGER = { 3.0, 0.8, 0.2 }      -- the drain sword and overflame burns, each second
  local HURRFIELD = { 1.4, 2.8, 2.0 }   -- item_the_great_sword_of_hurricane field
  local SOULROOT = { 0.9, 2.4, 1.0 }    -- item_the_great_sword_of_soul_hyper root
  local NEWMOON = { 1.0, 0.6, 2.0 }     -- item_the_great_sword_of_xnew_moon vision
  E.item_crit_ready = function(L) return K.status(L, { name = "NS_gen_item_crit_ready", comment = "Big tachi crit ready: white glint at his blade; loops, lean. No ring.",
    tint = t(BIGTACHI), col = BIGTACHI, over = { mat = "gen_star", size = 55, z = 130, spin = true, k = 1.4 } }) end
  E.item_blowgun_shot = function(L) return K.burst(L, { name = "NS_gen_item_blowgun_shot", comment = "Blowgun shot: small green puff ahead, sparks; no ring, 0.3 s; lean.",
    tint = t(BLOWGUN), col = BLOWGUN, flash = 70, sparks = { n = 5, speed = { 200, 350 }, size = { 4, 10 } }, dur = 0.4 }) end
  E.item_burrow = function(L) return K.status(L, { name = "NS_gen_item_burrow", comment = "Underground: dust stirring at the ground, faint brown glow; loops. No ring.",
    tint = t(BURROW), col = BURROW, glow = { size = 110, z = 10, k = 0.4 }, motes = { n = 4, mat = "gen_proc_earth_ash", up = 60, size = { 20, 40 }, k = 0.6, z = 5 } }) end
  E.item_black_hole = function(L) return K.burst(L, { name = "NS_gen_item_black_hole", comment = "Logs big tachi black hole: dark violet swirl turning, flash; no ring, 0.7 s.",
    tint = t(BLACKHOLE), col = BLACKHOLE, star = { mat = "gen_swirl", size = 220, spin = true }, flash = 140, dur = 0.8 }) end
  E.item_nebula_breath = function(L) return K.slash(L, { name = "NS_gen_item_nebula_breath", comment = "Nebula club breath: flame sweep ahead, flash, embers; 0.5 s.",
    tint = t(NEBULAFIRE), col = NEBULAFIRE, cut = { mat = "gen_proc_ember_plume", size = 220, k = 1.4 }, flash = 140, spray = { n = 10, speed = { 300, 550 }, size = { 6, 18 } }, dur = 0.6 }) end
  E.item_hunger_flame = function(L) return K.burst(L, { name = "NS_gen_item_hunger_flame", comment = "Burn tick: two small flames licking up; no ring, 0.4 s; very lean (it plays every second).",
    tint = t(HUNGER), col = HUNGER, flash = 60, flames = 2, flame_r = 20, dur = 0.5 }) end
  E.item_hurricane_field = function(L) return K.status(L, { name = "NS_gen_item_hurricane_field", comment = "Hurricane field: 4 jade streaks circling, faint glow; loops. No ring.",
    tint = t(HURRFIELD), col = HURRFIELD, orbit = { n = 4, r = 110, z = 60, size = 40, mat = "gen_streak", speed = 3.0 }, glow = { size = 120, z = 50, k = 0.3 } }) end
  E.item_soul_root = function(L) return K.status(L, { name = "NS_gen_item_soul_root", comment = "Soul sword root: green glow at the feet, crackle; loops. No ring.",
    tint = t(SOULROOT), col = SOULROOT, glow = { size = 130, z = 25, k = 0.8 }, crackle = { size = 90, n = 4 } }) end
  E.item_new_moon = function(L) return K.status(L, { name = "NS_gen_item_new_moon", comment = "New moon mark: dark violet mist over its head, faint glint; loops. No ring.",
    tint = t(NEWMOON), col = NEWMOON, over = { mat = "gen_proc_earth_ash", size = 80, z = 200, k = 1.0 }, glow = { size = 90, z = 200, k = 0.4 } }) end

  -- The last item cues, classified here (vfx shape inventory 2026-11-13, batch 165).
  local JITTE = { 2.4, 2.5, 2.8 }       -- item_ronin_jitte shield
  local LANTERNW = { 3.0, 2.2, 1.0 }    -- item_reito_lantern wave
  local SUPPRESS = { 2.6, 0.6, 1.2 }    -- item_supressor_armor
  local ZIMBABWE = { 1.0, 2.8, 1.2 }    -- the zimbabwe shield
  local PIKE = { 1.4, 2.8, 2.0 }        -- item_wayumi2 hurricane pike
  local WINE = { 3.0, 2.6, 1.4 }        -- perceive wine's immunity
  local GLEIPNIR = { 3.0, 2.4, 1.0 }    -- item_gleipnir
  local FROZENBOOK = { 1.0, 2.4, 3.0 }  -- item_frozen_book
  local EARTH = { 2.4, 1.6, 0.8 }       -- item_earth_wall_book
  local THUNDERBOOK = { 2.0, 2.2, 3.0 } -- the thunderbolt book and over-lightning art of war (a07t2)
  local TELEPORT = { 1.6, 1.6, 3.0 }    -- item_the_great_sword_of_teleport
  E.item_jitte_shield = function(L) return K.status(L, { name = "NS_gen_item_jitte_shield", comment = "Ronin jitte shield: thin steel contour, glints; loops. No ground ring.",
    tint = t(JITTE), col = JITTE, rim = 164, motes = { n = 5, mat = "gen_star", up = 120, r = 62, size = { 6, 14 }, k = 1.2 } }) end
  E.item_lantern_wave = function(L) return K.beam(L, { name = "NS_gen_item_lantern_wave", comment = "Reito lantern wave: warm light from the lantern to the unit, flares; 0.5 s.",
    tint = t(LANTERNW), col = LANTERNW, n = 40, w = 24, core_k = 1.3, arc = 14, arc_w = 36, mat = "gen_glow", arc_k = 0.8, flare = 90, dur = 0.6 }) end
  E.item_suppress = function(L) return K.status(L, { name = "NS_gen_item_suppress", comment = "Suppressor armour: 2 crimson shards circling him, glow at his feet; loops. No ring.",
    tint = t(SUPPRESS), col = SUPPRESS, foot = { size = 190 }, orbit = { n = 2, r = 62, z = 95, size = 26, mat = "gen_shape_rock", speed = 3.1416, k = 0.5 } }) end
  E.item_zimbabwe = function(L) return K.status(L, { name = "NS_gen_item_zimbabwe", comment = "Zimbabwe shield: thin green contour, motes rising; loops. No ground ring.",
    tint = t(ZIMBABWE), col = ZIMBABWE, rim = 168, motes = { n = 5, mat = "gen_glow", up = 140, r = 62, size = { 6, 14 }, k = 1.2 } }) end
  E.item_pike = function(L) return K.burst(L, { name = "NS_gen_item_pike", comment = "Hurricane pike: jade swirl on the unit, streaks swept out; no ring, 0.5 s.",
    tint = t(PIKE), col = PIKE, star = { mat = "gen_swirl", size = 170, spin = true }, sparks = { n = 10, speed = { 400, 700 }, size = { 10, 60 }, mat = "gen_streak" }, dur = 0.6 }) end
  E.item_wine = function(L) return K.status(L, { name = "NS_gen_item_wine", comment = "Perceive wine immunity: gold star over his head, warm glow at his feet; loops. No ring.",
    tint = t(WINE), col = WINE, foot = { size = 205 }, over = { mat = "gen_star", size = 60, z = 230, spin = true } }) end
  E.item_gleipnir_root = function(L) return K.status(L, { name = "NS_gen_item_gleipnir_root", comment = "Gleipnir bind: gold crackle round it, gold glow at the feet; loops. No ring.",
    tint = t(GLEIPNIR), col = GLEIPNIR, glow = { size = 120, z = 30, k = 0.7 }, crackle = { size = 110, n = 6 } }) end
  E.item_gleipnir_shot = function(L) return K.flight(L, { name = "NS_gen_item_gleipnir_shot", comment = "Gleipnir shot: gold star head, crackle trail; loops, lean.",
    tint = t(GLEIPNIR), col = GLEIPNIR, head = { mat = "gen_star", size = 100, spin = true, k = 1.8 }, glow = 130, trail = { n = 12, size = { 6, 18 }, mat = "gen_bolt" } }) end
  E.item_frozen_book = function(L) return K.burst(L, { name = "NS_gen_item_frozen_book", comment = "Frozen book burst: cyan flash, frost star, shards up; no ring, 0.6 s.",
    tint = t(FROZENBOOK), col = FROZENBOOK, star = { mat = "gen_star", size = 170, spin = true }, flash = 170, sparks = { n = 12, ring = 30, speed = { 100, 250 }, up = 380, mat = "gen_star", size = { 8, 20 } }, dur = 0.7 }) end
  E.item_earth_wall = function(L) return K.burst(L, { name = "NS_gen_item_earth_wall", comment = "Earth wall rising: crack at the wall, dust thrown up, rocks; no ring, 0.8 s.",
    tint = t(EARTH), col = EARTH, crack = 220, sparks = { n = 12, ring = 60, speed = { 30, 90 }, up = 300, mat = "gen_proc_earth_ash", size = { 30, 60 }, k = 0.7 }, dur = 0.9 }) end
  E.item_thunderbook = function(L) return K.burst(L, { name = "NS_gen_item_thunderbook", comment = "Thunderbolt book: blue-white bolt from above, flash, sparks; no ring, 0.5 s.",
    tint = t(THUNDERBOOK), col = THUNDERBOOK, column = { w = 100, h = 460, mat = "gen_bolt", life = 0.25, k = 2.2 }, flash = 150, flash_k = 1.3, sparks = { n = 8, speed = { 200, 400 }, up = 60 }, dur = 0.6 }) end
  E.item_teleport_target = function(L) return K.rise(L, { name = "NS_gen_item_teleport_target", comment = "Teleport sword target: violet pillar, motes drawn up; 0.8 s.",
    tint = t(TELEPORT), col = TELEPORT, column = { w = 90, h = 340, k = 1.3 }, motes = { n = 12, r = 50, up = 380, mat = "gen_star", size = { 6, 16 }, k = 1.5 }, glow = 150, glow_k = 0.6, dur = 0.9 }) end
  -- `a12t2` (ronin jitte: a steel jitte thrown back at the hero who struck him). A spinning steel crescent.
  E.item_jitte_throw = function(L) return K.flight(L, { name = "NS_gen_item_jitte_throw", comment = "Ronin jitte throw: spinning steel crescent, short trail; loops, lean.",
    tint = t(JITTE), col = JITTE, head = { mat = "gen_crescent", size = 100, spin = true, k = 1.6 }, trail = { n = 8, size = { 6, 16 }, mat = "gen_star" } }) end
  -- Two shared states (the runtime's own events `fx_magic_immune` and `fx_invulnerable`, any hero, any source). Like the
  -- item shields above, a thin contour keeps the body clear; the two are of different sizes, so both read when they
  -- overlap: cyan with runes 166 cm, gold with a crown 176 cm.
  local TURN = K.PULSE:gsub("3.1416", "3.14159")
  local ONCE = "(1.0 - step(0.25, Emitter.Age)) * pow(1.0 - Particles.NormalizedAge, 2.0)" -- the first loop only
  local function shade(col, a) return ("float4(%.4g, %.4g, %.4g, %s)"):format(col[1], col[2], col[3], a) end
  local function contour(L, size, z, said, line, glint)
    return L.glow({ name = "NE_Contour", comment = said[1], material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = z, camera = 20,
      from = size - 3, to = size + 3, color = line }),
      L.glow({ name = "NE_Arcs", comment = said[2], material = "gen_shape_arc", life = 0.8, rate = 3, loop = "Infinite", z = z, camera = 25, spin = true,
        from = size - 3, to = size + 3, color = glint })
  end
  local function onset(L, name, said, z, camera, life, from, to, spin, color)
    return F.shape({ name = name, comment = said, material = "gen_flare_rays", z = z, camera = camera, life = life, count = 1, loop = "Infinite", dur = 1.0,
      from = from, to = to, ease = "out", rot = "random", spin = spin, color = color })
  end

  E.magic_immune = function(L)
    local CYAN = { 0.5, 1.4, 1.65 }
    local line, arcs = contour(L, 166, 98, { "Thin contour 166 cm; the middle is empty.", "Short arcs glinting along the contour." },
      shade({ 0.425, 1.19, 1.4025 }, "0.45 * " .. TURN), shade(CYAN, "0.8 * " .. TURN))
    local angle = "float(Particles.UniqueID) * 2.0944 + Emitter.Age * 2.0944" -- 3 of them, a third of a turn a second
    return L.system({ name = "NS_gen_magic_immune", comment = "Shared magic immunity (2026-12-25): thin cyan contour 166 cm with glinting arcs, 3 runes orbiting outside the shoulders, onset rays; the body stays clear; loops. No ground ring.",
      props = { "Color Tint = (0.3, 0.88, 0.95, 1.0)" }, loop = "Infinite", dur = 1.0, bounds = "box(-190.0, -190.0, -20.0, 190.0, 190.0, 270.0)",
      emitters = { onset(L, "NE_OnsetFlare", "Activation rays 175 cm (first loop only).", 98, 46, 0.18, 125, 178, 30, shade(CYAN, ONCE)), line, arcs,
        L.emitter({ name = "NE_WardRunes", comment = "3 runes orbiting outside the shoulders.", material = "gen_proc_rune", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 10,
          update = { ("Position Particles.Position = hlsl { float3(cos(%s) * 74.0, sin(%s) * 74.0, 98.0) * %s };"):format(angle, angle, L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 30.0 * %s };"):format(L.S), L.color(shade(CYAN, "0.9")) } }) } })
  end

  E.invulnerable = function(L)
    local GOLD = { 1.72, 1.22, 0.2 }
    local line, arcs = contour(L, 176, 100, { "Gold contour 176 cm.", "Gold arcs glinting along the contour." }, shade(GOLD, "0.6 * " .. TURN), shade(GOLD, "0.9 * " .. TURN))
    return L.system({ name = "NS_gen_invulnerable", comment = "Shared invulnerable (2026-12-25): thin gold contour 176 cm (outside the magic immunity one) with glinting arcs, dark contrast base on the ground, crown wheel over the head, light streaks rising outside the body, onset rays; the body stays clear; loops. No ground ring.",
      props = { "Color Tint = (1.0, 0.72, 0.14, 1.0)" }, loop = "Infinite", dur = 1.0, bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        F.dark({ name = "NE_AegisShade", comment = "Warm dark cushion 148 cm, so the gold stays rich on bright grass.", material = "gen_dark_flat", rgb = { 0.46, 0.36, 0.24 }, alpha = 0.45, life = 1.05, count = 1,
          loop = "Infinite", dur = 1.0, from = 144, to = 150, curve = "1.0" }),
        onset(L, "NE_OnsetAegis", "Golden burst rays 210 cm (first loop only).", 102, 48, 0.2, 145, 212, 28, shade(GOLD, ONCE)), line, arcs,
        F.shape({ name = "NE_CrownWheel", comment = "8-segment golden wheel 74 cm turning above the head (camera-facing).", material = "gen_shape_wheel", z = 212, camera = 40, life = 1.05, count = 1, loop = "Infinite", dur = 1.0,
          from = 72, to = 74, rot = 0, spin = 45, color = shade(GOLD, "0.92 * (0.88 + 0.12 * sin(Emitter.Age * 4.0))") }),
        F.fling({ name = "NE_SacredFeathers", comment = "8 golden light streaks a second rising outside the body.", material = "gen_shape_streak", rate = 8, loop = "Infinite", z = 20, shape = "ring", radius = 76,
          speed = { 4, 12 }, up = 220, drag = 1.5, size = { 9, 46 }, life = { 0.45, 0.7 }, camera = 5, color = shade(GOLD, L.FADE) }) } })
  end
end
