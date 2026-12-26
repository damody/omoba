-- The shared skill effect family (work line C, D21): a few pre-compiled Niagara systems and flat images in
-- the combat visual pool, with every cue's look as data. Scopes, durations and damage shapes come from the
-- package values at run time (the cue's radius and duration); nothing here repeats them.
--
--   tools\lua\lua.exe scripts\fx_family.lua --apply               import new images, write the instances' text, rebuild what changed
--   tools\lua\lua.exe scripts\fx_family.lua --apply --text-only   write the instances' text only, never start UE (scripts\omfre_fx.lua)
--   tools\lua\lua.exe scripts\fx_family.lua --spec OUT.json       write the commandlet spec (images to import)
--   tools\lua\lua.exe scripts\fx_family.lua --ini INI             merge the recipes into CueOverrides of INI
--   tools\lua\lua.exe scripts\fx_family.lua --check               every recipe names known images and systems, the instances' text is current
--
-- Text is the source of the assets under /Game/Omoba/VFX/Fx: the materials under omfue/DShader, the Niagara systems under omfue/DFX,
-- the instances generated here from M.IMAGES and M.MESHES. Images are the one binary input (-run=OmCueVfx -fx-family=OUT.json).
local source = debug.getinfo(1, "S").source:sub(2)
local scripts_dir = assert(source:match("^(.*)[/\\]"))
package.path = scripts_dir .. "/?.lua;" .. package.path
local b = require("_bootstrap")
local json = b.lib("json")
local path = b.lib("path")

local M = {}
M.ROOT = "/Game/Omoba/VFX/Fx"
M.ART = "omfue/SourceArt/CueReferences/gen-cue-"
M.INSTANCES = "omfue/DShader/Omoba/VFX/Fx/Instances"
M.SYSTEMS_DIR = "omfue/DFX/Omoba/VFX/Fx/Systems"

-- Reviewed images (scripts/generated_art.lua, kind cue). rot turns the image so its top is the direction
-- of travel's +X; spin (radians a second) is for flat images only.
M.IMAGES = {
  -- ALICE_Old's own effect textures (decoded from its cooked T_Glow_01 / T_Flare_01, 02, 03, 08 / T_Spark_01 R /
  -- T_Smoke_01, docs/character_pipeline/vfx-alice-reference-map.md): white on black, the particle colour is the colour.
  alice_glow = { gain = 1.2, mono = 1 }, alice_flare_01 = { gain = 1.4, mono = 1 }, alice_flare_02 = { gain = 1.4, mono = 1 },
  alice_flare_03 = { gain = 1.6, mono = 1 }, alice_flare_08 = { gain = 1.4, mono = 1 }, alice_spark_streak = { gain = 1.4, mono = 1 },
  alice_smoke = { cols = 4, gain = 0.7, mono = 1 },
  -- batch 168 (projectiles): T_Glow_01 G (the darkening glow under an effect), T_Flame_04 R (4 x 4 flame flipbook),
  -- T_Flare_09 B (a crisp four-point star) and T_SmallFlameLoop002 R (8 x 8 small flame loop).
  alice_modglow = { gain = 1.0, mono = 1 }, alice_flame = { cols = 4, gain = 1.2, mono = 1 }, alice_star4 = { gain = 1.4, mono = 1 },
  alice_flameloop = { cols = 4, gain = 1.2, mono = 1 },
  -- batch 169 (slashes): ALICE's M_BasicShape round (procedural there, drawn here): a disc fading to its edge, stretched
  -- into a slash line whose ends taper.
  alice_round = { gain = 1.0, mono = 1 },
  -- batch 170 (area bursts): T_Bubble G (ALICE's MI_Bubble_002), an 8 x 8 flipbook of a bubble cluster swelling and
  -- popping, as the fragments of NS_Mob_013_Virus_Explosion.
  alice_bubble = { cols = 4, gain = 1.0, mono = 1 },
  -- batch 171 (buffs): T_Symbol_06 R (ALICE's healing cross, MI_Symbol_01) and T_Symbol_15 R turned upside down (its
  -- triple chevron, M_Debuff_DeclineArrow, pointing up for a buff).
  alice_cross = { gain = 1.0, mono = 1 }, alice_chevrons = { gain = 1.0, mono = 1 },
  -- batch 175: T_Symbol_15 R as it is, the triple chevron pointing down (ALICE's M_Debuff_DeclineArrow: a slow).
  alice_chevrons_down = { gain = 1.0, mono = 1 },
  -- 2026-11-13 redesign (docs/character_pipeline/vfx-design-method.md): T_Noise_05, a tiling noise M_OmFxShape samples at
  -- two scales to distort and erode its procedural shapes. alice_smoke, alice_flameloop and alice_bubble were 8 x 8
  -- flipbooks squeezed into 512 (64 px a frame); they are re-cut from their source (1024, 1024, 2048) as 4 x 4 of every
  -- fourth frame (128 px a frame; the importer, OmFxFamilyBuilder.cpp, keeps images within 512), and M_OmFxSprite's
  -- Blend crossfades frame to frame.
  alice_noise = { gain = 1.0, mono = 1 },
  -- 真田 R (acceptance-sanada-r22 中 2-b: the quake cracks read as roots): angular burnt cracks drawn in code, 5 main
  -- cracks radiating as polylines with sharp turns, wide at the centre and thin at the tip, short side cracks; white on black.
  crack_scorch = { gain = 1.0, mono = 1 },
  flame_sheet = { cols = 4, gain = 1.6 },
  flame_ember = { cols = 4, gain = 1.0 }, ring_thin_fire = { gain = 1.0 },
  -- 玉子's own fire (2026-11-16 user review: "too many fires look the same, no repeats"; method 6.7): a 4 x 4 flipbook
  -- of a slender flame, gold-white core, amethyst edges, in its own colours (no mono).
  tamako_fire = { cols = 4, gain = 1.0 },
  -- 阿市's own aurora curtain (2026-11-16 user review: the aurora was poor): one curtain, mint-teal lower edge, lavender
  -- and sakura rays above, faded at both sides; in its own colours.
  oichi_aurora = { gain = 1.0 },
  oichi_sakura = { gain = 1.0 },
  -- 淺井's own blade wave (2026-11-16 user review: 一刀牙 not cool enough): a silver-edged crescent with wisteria speed
  -- streaks, in its own colours.
  asai_fang = { gain = 1.0 },
  -- 雜賀's own fire (2026-11-16 user review: his ultimate's fire looked like everyone's): a 4 x 4 gunpowder flash, a
  -- starburst, a ragged amber fireball, charcoal smoke; in its own colours.
  saika_fire = { cols = 4, gain = 1.0 },
  -- 伊達's and 真田's own fires (2026-11-16, no repeats): a dragon tongue crawling the floor; spears of fire rising
  -- straight to a point (r16; the angular crystal and the soft tongue before it were refused).
  date_fire = { cols = 4, gain = 1.0 }, sanada_fire = { cols = 4, gain = 1.0 },
  -- 2026-12-20 zero-flipbook single-texture + procedural calculation (Cols = 1, 512x512):
  date_dragon_tongue = { gain = 1.0 }, date_flint_wisp = { gain = 1.0, mono = 1 },
  saika_powder_burst = { gain = 1.0 }, saika_smoke_bomb = { gain = 1.0, mono = 1 },
  honda_quake_dust = { gain = 1.0, mono = 1 },
  sanada_flame_spear = { gain = 1.0 }, tamako_amethyst_fire = { gain = 1.0 },
  sasaki_dream_haze = { gain = 1.0, mono = 1 }, omatsu_blizzard = { gain = 1.0, mono = 1 },
  murakami_iron_dust = { gain = 1.0, mono = 1 },
  proc_ember_plume = { gain = 1.0, mono = 1 }, proc_spirit_flare = { gain = 1.0, mono = 1 },
  proc_gunpowder_haze = { gain = 1.0, mono = 1 }, proc_earth_ash = { gain = 1.0, mono = 1 },
  proc_venom_glob = { gain = 1.0, mono = 1 }, proc_wind_mist = { gain = 1.0, mono = 1 },
  -- A flat-topped round disc for dark layers (method 6.6, 村上 r5c): drawn by a script, white to r 0.7, soft to 0.96.
  dark_disc = { gain = 1.0, mono = 1 },
  -- 佐佐木小次郎's own swallow (head up) and night mist flipbook (2026-11-16, Grok): white, tinted in engine.
  sasaki_swallow = { gain = 1.0, mono = 1 }, sasaki_mist = { cols = 4, gain = 1.0, mono = 1 },
  -- A34 阿松 (redesign 2026-11-16): the snow crystal (Grok), the snow ring 雪輪 and the 加賀梅鉢 crest (drawn), the
  -- snowfall flipbook and the snow-capped iceberg (Grok, in colour).
  omatsu_flake = { gain = 1.0, mono = 1 }, omatsu_yukiwa = { gain = 1.0, mono = 1 }, omatsu_snow = { cols = 4, gain = 1.0, mono = 1 },
  omatsu_iceberg = { gain = 1.0 }, kamon_omatsu = { gain = 1.0, mono = 1 },
  -- Family crests (家紋) for buffs over the head (2026-11-16 user review): white on black, tinted per hero.
  kamon_honda = { gain = 1.0, mono = 1 },
  kamon_sanada = { gain = 1.0, mono = 1 },
  kamon_uesugi = { gain = 1.0, mono = 1 },
  kamon_oda = { gain = 1.0, mono = 1 },
  kamon_date = { gain = 1.0, mono = 1 },
  kamon_saika = { gain = 1.0, mono = 1 },
  kamon_murakami = { gain = 1.0, mono = 1 },
  kamon_azai = { gain = 1.0, mono = 1 },
  kamon_hosokawa = { gain = 1.0, mono = 1 },
  smoke_sheet = { cols = 4, gain = 0.6, mono = 1 },
  spark_star = { gain = 1.6 },
  shock_ring = { gain = 1.5 },
  crescent_slash = { rot = 0.785, gain = 1.6 },
  swallow = { rot = 0.785, gain = 1.8 },
  arcane_circle = { gain = 1.2, spin = 0.8 },
  vortex = { gain = 1.2, spin = 2.5 },
  lightning = { gain = 2.0 },
  soft_glow = { gain = 1.4, mono = 1 },
  flare_rays = { gain = 1.0, mono = 1 }, ring_mask = { gain = 1.0, mono = 1 }, kenshin_frost_fern = { gain = 1.0, mono = 1 }, -- 7.6 (2026-11-16): textured burst peak; distort_ring mask
  net = { gain = 1.0 },
  rock = { gain = 1.2, spin = 6, soft = 150 },
  throw_axe = { gain = 1.3, spin = 18 },
  war_hammer = { rot = 1.571, gain = 1.3 },
  fire_wings = { rot = 1.571, gain = 1.3, halo = 1 },
  heal_ring = { gain = 1.3, spin = 0.6 },
  iron_shield = { gain = 1.1, spin = 0.5 },
  banner_rally = { gain = 1.2, spin = 0.4 },
  dust_crack = { gain = 1.3 },
  chain_bolt = { gain = 1.8 },
  slow_chains = { gain = 1.3, spin = -0.8 },
  blink_flash = { gain = 1.5 },
  -- Drawn by scratch code, not generated: a shape that has to read against the ground, so its colours stay as drawn.
  spear_thrust = { rot = -1.571, gain = 1.0 },
  spear_thrust_blue = { rot = -1.571, gain = 1.0 },
  -- Drawn the same way, light bodies that take the cue's tint: one shape per skill.
  stack_spears = { gain = 1.0 },
  axe_arc = { gain = 1.3 },
  twin_muzzle = { rot = -1.571, gain = 1.0 },
  iai_cut = { gain = 1.0 },
  cut_cross = { gain = 1.0 },
  bolt_fork = { gain = 1.8 }, zigzag_bolt = { gain = 1.0 }, sword_wave = { rot = -1.571, gain = 1.0 }, pulse_ring = { gain = 1.0 },
  -- Ramp: red is heat, green is opacity, the cue's tint is the colour (scripts/fx_images/gen_ramp_set.lua).
  ramp_hit = { gain = 1.0, black = 0, ramp = 1 }, ramp_pops = { gain = 1.0, black = 0, ramp = 1 }, ramp_star = { gain = 1.0, black = 0, ramp = 1 }, ramp_tracer = { rot = -1.571, gain = 1.0, black = 0, ramp = 1 },
  ramp_slash = { gain = 1.0, black = 0, ramp = 1 }, ramp_bolt_hit = { gain = 1.0, black = 0, ramp = 1 }, ramp_swallow = { rot = -1.571, gain = 1.0, black = 0, ramp = 1 }, ramp_blast_deep = { gain = 1.0, black = 0, ramp = 1 }, ramp_crack = { gain = 1.0, black = 0, ramp = 1 }, ramp_crack_deep = { gain = 1.0, black = 0, ramp = 1 }, ramp_mist_cuts = { gain = 1.0, black = 0, ramp = 1 }, ramp_spear = { rot = -1.571, gain = 1.0, black = 0, ramp = 1 }, ramp_rays = { gain = 1.0, black = 0, ramp = 1 }, ramp_blast = { gain = 1.0, black = 0, ramp = 1 }, ramp_mark = { gain = 1.0, black = 0, ramp = 1 },
  -- batch110 (acceptance-batch108 中: the silence cross went one flat violet patch): dark rim, heat rising to the spine,
  -- a bright crossing and a faint mottle (R heat, G opacity, linear values stored as v^(1/2.2) since it is sRGB).
  seal_cross = { gain = 1.0, black = 0, ramp = 1 },
  -- batch112 (最上義姬's webs were cut_cross, flat white blades): an orb web, spokes, widening rings, dew beads, outlined.
  spider_web = { gain = 1.0, black = 0, ramp = 1 },
  ramp_ring_marks = { gain = 1.0, black = 0, ramp = 1 }, ramp_thin_ring = { gain = 1.0, black = 0, ramp = 1 }, ramp_band = { gain = 1.0, black = 0, ramp = 1 },
  -- Halo: brightness is opacity and the hue stays full, so a fade stays coloured over a bright ground (scripts/fx_images/gen_glow_set.lua).
  glow_tracer = { rot = -1.571, gain = 1.0, black = 0 }, glow_comet = { rot = -1.571, gain = 1.0, black = 0 }, glow_hit = { gain = 1.0, black = 0 }, glow_mark = { gain = 1.0, black = 0 }, glow_crit = { gain = 1.0, black = 0 }, glow_pops = { gain = 1.0, black = 0 }, glow_scorch = { gain = 1.0, black = 0 },
  glow_spark_burst = { gain = 1.0, black = 0, halo = 1 }, glow_blast = { gain = 1.0, black = 0 }, glow_ring_marks = { gain = 1.0, black = 0 }, glow_thin_ring = { gain = 1.0, black = 0, halo = 1 }, war_fan = { gain = 1.0 },
  quake_burst = { gain = 1.0 },
  heal_cross = { gain = 1.0 },
  heal_rise = { gain = 1.0 },
  powder_ring = { gain = 1.0 },
  mana_rune = { gain = 1.0 }, blast_flare = { gain = 1.0 }, powder_blast = { gain = 1.0 }, arcane_bolt = { gain = 1.0 }, crack_quake = { gain = 1.0 }, possession_sigil = { gain = 1.0 }, possession_flare = { gain = 1.0 }, arcane_wisp = { gain = 1.0 }, blink_trace = { gain = 1.0 }, thrust_star = { gain = 1.0 }, arc_fork = { gain = 1.0 }, crack_red = { gain = 1.0 }, crack_earth = { gain = 1.0 }, crack_gold = { gain = 1.0 }, crack_hammer = { gain = 1.0 },
  heal_cross_soft = { gain = 1.0 }, mist_cuts = { gain = 1.0 }, heal_cross_solid = { gain = 1.0 },
  pistol_flare = { rot = -1.571, gain = 1.0 },
  pistol_shot = { rot = -1.571, gain = 1.0 },
  powder_swirl = { gain = 1.0, spin = 8.98, halo = 1 },
  -- Named by CueOverrides rows or kept for later, no recipe here at the moment.
  axe_cleave = { gain = 1.0 }, mist_bands = { gain = 1.0, spin = 0.9 }, quake_ripple = { gain = 0.35 },
}

-- A recipe names a Niagara system by its source file, NS_fx_<name>.dfs.
M.SYSTEMS = {}
for entry in require("lfs").dir(path.join(b.root, M.SYSTEMS_DIR)) do
  local name = entry:match("^NS_fx_(.+)%.dfs$")
  if name then M.SYSTEMS[name] = true end
end

-- Looks shared by many cues: fields of a recipe, overridden by the cue's own row.
M.LOOKS = {
  explosion = { system = "burst", sprite = "proc_ember_plume", size = 180, life = 0.7, ground = "shock_ring", ground_size = 320, ground_seconds = 0.45, grow = 0.3 },
  explosion_small = { system = "burst", sprite = "proc_ember_plume", size = 90, life = 0.5 },
  flash = { system = "pop", sprite = "soft_glow", size = 160, life = 0.4 },
  hit_sparks = { system = "sparks" },
  flight_flame = { system = "stream", sprite = "proc_ember_plume", size = 70, life = 0.4, loop = true, face = true,
    ground = "soft_glow", ground_size = 110, ground_seconds = 20, height = 120 },
  flight_glow = { system = "stream", sprite = "soft_glow", size = 50, life = 0.35, loop = true, face = true,
    ground = "soft_glow", ground_size = 90, ground_seconds = 20, height = 120 },
  aura_ground = { ground = "arcane_circle", ground_size = 260, ground_seconds = 2 },
  slash = { ground = "crescent_slash", ground_size = 340, ground_seconds = 0.3, height = 90, grow = 0.7 },
  shockwave = { ground = "shock_ring", ground_size = 400, ground_seconds = 0.5, grow = 0.15 },
  line = { ground = "lightning", ground_size = 120, ground_seconds = 0.35, line = true },
}

local ARCANE, GREEN, BLUE, GOLD, STEEL = { 0.5, 0.1, 1.0 }, { 0.1, 0.9, 0.25 }, { 0.08, 0.3, 1.0 }, { 1.0, 0.55, 0.08 }, { 0.12, 0.5, 1.0 }
-- cue id -> its look. tint only where the image's own colour is not what the skill says.
M.RECIPES = {
  -- A12 大谷吉繼: arcane purple; insight flash, mystic pierce, awe vortex, mystic arrow, possession
  a12w_burst = { look = "flash", tint = ARCANE, sprite = "arcane_circle", size = 200, life = 0.5 },
  a12w_glow = { look = "flash", tint = ARCANE },
  a12w_hide_ring = { look = "shockwave", tint = ARCANE },
  a12e_heal_number = { look = "flash", tint = GREEN, size = 110 },
  a12e_mana_number = { look = "flash", tint = BLUE, size = 110 },
  a12r_burst = { look = "flash", tint = ARCANE, size = 240, life = 0.5, ground = "vortex", ground_size = 420, ground_seconds = 0.7 },
  a12r_vortex = { ground = "vortex", ground_size = 150, ground_seconds = 1.2, tint = ARCANE },
  a12f_arrow = { look = "flight_glow", tint = ARCANE, ground = "spark_star", ground_size = 150 },
  a12t2 = { look = "flight_glow", tint = ARCANE },
  a12t_aura = { look = "aura_ground", tint = ARCANE },
  -- C22 佐佐木小次郎: redesigned 2026-11-16 (fx_gen/effects_sasaki.lua, registry.lua).
  -- A26 濃姬: gunpowder fire and smoke
  a26w_hit_explosion = { look = "explosion_small" },
  a26e_smoke = { system = "burst", sprite = "proc_gunpowder_haze", size = 150, life = 0.8 },
  a26t_bomb_arcana = { look = "flight_flame", ground_size = 170 },
  a26t_small_bomb = { look = "flight_flame", ground_size = 80, size = 40 },
  a26t_overhead_bomb = { ground = "soft_glow", ground_size = 120, ground_seconds = 1.2, height = 220, tint = GOLD },
  a26t_big_explosion = { look = "explosion", size = 340, ground_size = 560 },
  a26t_small_explosion = { look = "explosion_small" },
  spell_hint = { ground = "glow_ring_marks", ground_size = 400, ground_seconds = 0.8, tint = { 1.0, 0.32, 0.04 } },
  -- The cue's radius is the ability's reveal radius, not a mark to draw: the cast shows in the hero's own cue.
  -- The caster's own hint ring: drawn at the skill's radius (the cue carries it), an edge only, so a wide hint (b16
  -- 1000) does not fill the screen; 150 when a cue has no radius. Who sees it and when are the package's.
  spell_hint_self = { ground = "glow_thin_ring", ground_size = 150, ground_seconds = 0.8, tint = ARCANE, alpha = 0.01 },
  move_slow = { ground = "slow_chains", ground_size = 140, ground_seconds = 1.2, tint = BLUE },
  c22w_hide_model = { system = "sparks", tint = STEEL },
  -- A01 德川家康: gold rally, healing green, thunder blade, a binding net
  a01e_net = { ground = "net", ground_size = 180, ground_seconds = 1.2 },
  a01r_lightning = { system = "pop", sprite = "lightning", size = 240, life = 0.3, tint = BLUE, ground = "blink_flash", ground_size = 160, ground_seconds = 0.25 },
  a01t_banner = { ground = "banner_rally", ground_size = 320, ground_seconds = 1.2 },
  a01t_ring = { ground = "shock_ring", ground_size = 110, ground_seconds = 1.2, tint = GOLD },
  a01w_healing_ring = { ground = "heal_ring", ground_size = 150, ground_seconds = 1.2 },
  a01w_holy_bolt = { look = "flash", tint = GREEN, size = 220, ground = "heal_ring", ground_size = 420, ground_seconds = 0.8, grow = 0.3 },
  -- B20 山縣昌景: rocks and the shattered ground
  b20e_burrow = { ground = "dust_crack", ground_size = 460, ground_seconds = 0.7, grow = 0.5 },
  b20e_thunderclap = { look = "shockwave", ground_size = 520, tint = GOLD },
  b20t_epicenter = { system = "burst", sprite = "rock", size = 110, fixed_size = true, life = 0.5, tint = { 1.0, 0.45, 0.1 }, ground = "crack_earth", ground_size = 360, ground_seconds = 0.5, grow = 0.3 },
  b20w_rock = { ground = "rock", ground_size = 110, ground_seconds = 0.7, height = 80, fly = true, system = "sparks" },
  -- B26 大熊朝秀: fire charging and bursting
  b26d_thunder_clap = { look = "shockwave", tint = { 1.0, 0.5, 0.15 } },
  b26e_model_scale_up = { look = "flash", tint = { 1.0, 0.25, 0.15 }, size = 240 },
  b26e_status_effect = { ground = "shock_ring", ground_size = 150, ground_seconds = 1.2, tint = { 1.0, 0.25, 0.15 } },
  b26t_burst = { look = "explosion", size = 240, ground = "fire_wings", ground_size = 420, grow = 0.5 },
  b26t_wings = { ground = "fire_wings", ground_size = 240, ground_seconds = 1.2 },
  b26w_charge_fire = { ground = "vortex", ground_size = 220, ground_seconds = 1.2, tint = { 1.0, 0.45, 0.1 } },
  b26w_charge_pulse = { look = "shockwave", ground_size = 360, tint = { 1.0, 0.5, 0.15 } },
  b26w_fire_explode = { look = "explosion_small" },
  b26w_shockwave = { look = "explosion", ground_size = 620 },
  b26w_slow_overhead = { ground = "slow_chains", ground_size = 130, ground_seconds = 1.2, height = 200, tint = BLUE },
  -- A14 前田利家: spear thrusts and lightning rage
  a14e_blink_sparkles = { system = "sparks", ground = "blink_flash", ground_size = 240, ground_seconds = 0.3, tint = GOLD },
  a14t_lightning = { ground = "lightning", ground_size = 240, ground_seconds = 1.2, tint = BLUE },
  a14w_impact = { look = "slash", ground = "blink_flash", tint = GOLD },
  a14w_move_slow = { ground = "slow_chains", ground_size = 140, ground_seconds = 1.2, tint = BLUE },
  -- B27 小島貞興: axe throw and ground slam
  b27e_axe = { look = "flight_glow", ground = "throw_axe", ground_size = 170, tint = STEEL },
  b27e_hit_sound = { system = "sparks", tint = STEEL },
  b27r_b15w3_aura = { ground = "iron_shield", ground_size = 180, ground_seconds = 1.2, tint = GOLD },
  b27r_model_grow = { look = "flash", tint = GOLD, size = 220 },
  b27t_move_slow = { ground = "slow_chains", ground_size = 140, ground_seconds = 1.2, tint = BLUE },
  b27t_screen_shake = { look = "shockwave", ground_size = 240, tint = GOLD },
  b27t_slam = { system = "burst", sprite = "proc_earth_ash", size = 240, life = 0.7, ground = "dust_crack", ground_size = 900, ground_seconds = 0.8, grow = 0.2 },
  b27w_armlet_glow = { ground = "soft_glow", ground_size = 180, ground_seconds = 1.2, tint = { 1.0, 0.35, 0.2 } },
  -- C03 島津義弘: iron body, quake and the great hammer
  c03e_move_slow = { ground = "slow_chains", ground_size = 140, ground_seconds = 1.2, tint = BLUE },
  c03e_thunder_clap = { system = "sparks", ground = "dust_crack", ground_size = 460, ground_seconds = 0.6, grow = 0.3, tint = GOLD },
  c03r_thunder = { system = "pop", sprite = "lightning", size = 220, life = 0.3, tint = BLUE },
  c03t_hammer = { ground = "war_hammer", ground_size = 420, ground_seconds = 5, height = 60, fly = true },
  c03t_hammer_hit = { look = "explosion_small", ground = "dust_crack", ground_size = 280, ground_seconds = 0.4, grow = 0.5 },
  c03w_grow = { look = "flash", tint = STEEL, size = 200 },
  c03w_iron_glow = { ground = "iron_shield", ground_size = 190, ground_seconds = 1.2 },
  -- C05 前田慶次: lightning spear
  c05e_bolt = { look = "flight_glow", tint = BLUE, ground = "lightning", ground_size = 150 },
  c05e_impact = { system = "pop", sprite = "lightning", size = 180, life = 0.25, tint = BLUE },
  c05r_chain_lightning = { look = "line", ground = "chain_bolt", tint = BLUE },
  c05r_tempest = { ground = "lightning", ground_size = 170, ground_seconds = 1.2, tint = BLUE },
  c05t_aoe_hint = { ground = "arcane_circle", ground_size = 400, ground_seconds = 1.5, tint = BLUE },
  c05t_aoe_hint_enemy = { ground = "arcane_circle", ground_size = 400, ground_seconds = 1.5, tint = { 1.0, 0.25, 0.2 } },
  c05t_blink_end = { look = "flash", tint = BLUE, ground = "blink_flash", ground_size = 340, ground_seconds = 0.35 },
  c05t_blink_start = { look = "flash", tint = BLUE, ground = "blink_flash", ground_size = 340, ground_seconds = 0.35 },
  c05t_eclipse_area = { ground = "vortex", ground_size = 400, ground_seconds = 1.5, tint = BLUE },
  c05w_armlet = { ground = "soft_glow", ground_size = 170, ground_seconds = 1.2, tint = BLUE },
  -- The struck flash on any unit (OmUnitActor::OnDamageCue).
  fx_impact_ring = { ground = "ramp_thin_ring", ground_size = 170, ground_seconds = 0.22, grow = 0.5, tint = { 1.0, 0.45, 0.04 } }, fx_hit = { ground = "blink_flash", ground_size = 150, ground_seconds = 0.25, height = 30, grow = 0.4, tint = { 1.0, 0.6, 0.25 } },
}

-- One file per hero (scripts/fx_recipes/<hero>.lua) holds its abilities' looks; a row replaces the same id above.
for _, hero in ipairs { "tokugawa_ieyasu", "yamagata_masakage", "okuma_tomohide", "otani_yoshitsugu", "maeda_toshiie", "nohime", "kojima_sadaoki", "shimazu_yoshihiro", "maeda_keiji", "package_cues" } do
  for id, row in pairs(dofile(scripts_dir .. "/fx_recipes/" .. hero .. ".lua").recipes) do M.RECIPES[id] = row end
end
M.RECIPES.fx_stun = { system = "stream", sprite = "spark_star", size = 60, life = 0.5, loop = true, tint = GOLD }

-- Basic attacks, generated: fx_swing_<hero> at the attacker, fx_strike_<hero> at the target (OmUnitActor::PlayAttackFx).
M.WEAPONS = {
  katana = { swing = { ground = "crescent_slash", ground_size = 170, ground_seconds = 0.16, height = 90, grow = 0.6, face_camera = 0.7 },
    strike = { system = "burst", sprite = "spark_star", size = 190, life = 0.3, ground = "crescent_slash", ground_size = 280, ground_seconds = 0.28, height = 80, grow = 0.5, face_camera = 0.7 } },
  axe = { swing = { ground = "crescent_slash", ground_size = 230, ground_seconds = 0.2, height = 110, grow = 0.6, face_camera = 0.9, ground_roll = 90 },
    strike = { system = "burst", sprite = "rock", size = 200, life = 0.4, ground = "crescent_slash", ground_size = 300, ground_seconds = 0.3, height = 90, grow = 0.4, face_camera = 0.9, ground_roll = 90 } },
  spear = { swing = { ground = "chain_bolt", ground_size = 90, ground_seconds = 0.2, line = true, no_trail = true },
    strike = { system = "pop", sprite = "spark_star", size = 200, life = 0.26, ground = "chain_bolt", ground_size = 200, ground_seconds = 0.24, height = 80, line = false, grow = 0.5, face_camera = 0.7 } },
  gun = { swing = { system = "pop", sprite = "spark_star", size = 110, life = 0.14,
      ground = "spark_star", ground_size = 90, ground_seconds = 0.2, height = 70, fly = true },
    strike = { system = "burst", sprite = "spark_star", size = 170, life = 0.3, ground = "blink_flash", ground_size = 170, ground_seconds = 0.25, height = 30, grow = 0.4 } },
  arcane = { swing = { system = "pop", sprite = "soft_glow", size = 60, life = 0.14, ground = "arcane_bolt", ground_size = 85, ground_seconds = 0.26, height = 70, fly = true, face_camera = 0.5 },
    strike = { system = "burst", sprite = "spark_star", size = 110, life = 0.28, ground = "blink_flash", ground_size = 120, ground_fixed = true, ground_seconds = 0.22, height = 30, grow = 0.4 } },
}
M.ATTACKS = {
  tokugawa_ieyasu = { "katana", { 1.0, 0.5, 0.04 }, { system = false, sprite = false, size = false, life = false, ground = "ramp_slash", ground_size = 240, ground_seconds = 0.28, height = 10, grow = 0.75, face_camera = 0.75, front = 150, ground_roll = 15 } }, yamagata_masakage = { "katana", { 1.0, 0.18, 0.015 }, { system = "pop", sprite = "ramp_hit", size = 130, life = 0.25, ground = "ramp_slash", ground_size = 230, ground_seconds = 0.28, height = 10, grow = 0.75, face_camera = 0.75, front = 150, ground_roll = -15 } },
  okuma_tomohide = { "axe", { 1.0, 0.28, 0.02 }, { system = "pop", sprite = "ramp_hit", size = 130, life = 0.25, ground = "ramp_slash", ground_size = 230, ground_seconds = 0.28, height = 10, grow = 0.75, face_camera = 0.75, front = 150, ground_roll = 15 } },
  kojima_sadaoki = { "axe", { 1.0, 0.38, 0.02 }, { system = "pop", sprite = "ramp_hit", size = 130, life = 0.25, ground = "ramp_slash", ground_size = 230, ground_seconds = 0.28, height = 10, grow = 0.75, face_camera = 0.75, front = 150, ground_roll = 15 } },
  shimazu_yoshihiro = { "axe", { 1.0, 0.09, 0.015 }, { system = "pop", sprite = "ramp_hit", size = 130, life = 0.25, ground = "ramp_slash", ground_size = 230, ground_seconds = 0.28, height = 10, grow = 0.75, face_camera = 0.75, front = 150, ground_roll = 15 } },
  maeda_toshiie = { "spear", { 1.0, 0.5, 0.04 }, { system = "pop", sprite = "ramp_hit", size = 120, life = 0.2, ground = "ramp_tracer", ground_size = 260, ground_seconds = 0.3, height = 70, lead = -125, line = false, grow = 0.85, face_camera = 0.85 } }, maeda_keiji = { "spear", { 0.03, 0.18, 1.0 }, { system = "pop", sprite = "ramp_hit", size = 120, life = 0.22, ground = "ramp_rays", ground_size = 150, ground_fixed = true, ground_seconds = 0.26, height = 80, line = false, grow = 0.4, face_camera = 0.7 } },
  nohime = { "gun", { 1.0, 0.6, 0.25 }, { system = false, sprite = false, size = false, life = false, tint = { 1, 1, 1 }, ground = "glow_hit", ground_size = 150, ground_seconds = 0.26, height = 60, grow = 0.7, face_camera = 0.85 } }, otani_yoshitsugu = { "arcane", { 0.3, 0.02, 0.85 }, { system = "pop", sprite = "ramp_hit", size = 120, life = 0.25, area = false } },
}
for hero, row in pairs(M.ATTACKS) do
  for part, recipe in pairs(M.WEAPONS[row[1]]) do
    local id = { tint = row[2] }
    for k, v in pairs(recipe) do id[k] = v end
    -- A hero's own blow where the weapon's would not read.
    if part == "strike" and row[3] then for k, v in pairs(row[3]) do id[k] = v end end
    M.RECIPES["fx_" .. part .. "_" .. hero] = id
  end
end

-- Her shots leave from the muzzle of the pistol firing now (OmUnitActor::IsFiringLeftHand), at its own height.
M.RECIPES.fx_swing_nohime.from_hand, M.RECIPES.fx_swing_nohime.height = true, nil
M.RECIPES.fx_swing_nohime.ground, M.RECIPES.fx_swing_nohime.ground_size = "glow_tracer", 170

-- 雜賀孫市's shot (2026-11-13 user review: a gun's shot must be seen, with a long tail): the gun swing flies a small
-- ball from his hand, and the generated b01_shot (scripts/fx_gen/effects_saika.lua) draws the tail over the flight.
-- Review 2026-11-15: the family's spark_star 90 floated off the barrel and a ground glow lay at his feet; only the
-- generated shot now (b01_shot), and the strike is a faint touch so 雨鐵炮's b01r_hit is the hit.
M.RECIPES.fx_swing_saika_magoichi = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, height = 70, fly = true, from_hand = true, tint = { 1.0, 0.7, 0.25 }, also = { "b01_shot" } }
M.RECIPES.fx_strike_saika_magoichi = { system = "pop", sprite = "soft_glow", size = 30, life = 0.08, height = 30, tint = { 1.0, 0.6, 0.2 } }
-- His shot in 三段 (the front end plays fx_swing_<status cue> in place of his swing while the status lasts): the crimson tracer.
M.RECIPES.fx_swing_b01t_flame_aura = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, height = 70, fly = true, from_hand = true, tint = { 1.0, 0.25, 0.1 }, also = { "b01t_shot" } }
-- 2026-11-16 user review: "近戰不應該有彈道射出…通常是有攻擊特效被動才有，不然普攻只有預設的打擊小特效". A melee hero's
-- plain attack has no row (no flight, no own swing or blow: the shared hit alone); only a status or passive that changes
-- the attack has its own look (fx_swing_<status cue>, which flies only for a shot; the package's on_attack cues). The
-- rows 淺井、真田、謙信、村上 had (b08_swing, b06_thrust, b32_swing, b29_swing and their strikes) went. A ranged hero keeps
-- its shot (7.5: an archer's or gunner's shot must be seen) but no blow of its own (阿市 c17_strike, 玉子 c15_strike went).
-- 上杉謙信's 毘沙門天 (status cue b32t_orb): his attack's own look while it lasts, at the hand, not flying (melee).
M.RECIPES.fx_swing_b32t_orb = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, tint = { 1.0, 0.8, 0.4 }, also = { "b32t_swing" } }
-- 阿市's shot (2026-11-15, r3; review: nothing flew from her to the foe): a sakura light bead from her hand over the
-- flight (c17_shot in scripts/fx_gen/effects_oichi.lua); the hit is the shared one (2026-11-16).
M.RECIPES.fx_swing_oichi = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, height = 70, fly = true, from_hand = true, tint = { 1.0, 0.6, 0.85 }, also = { "c17_shot" } }
-- 玉子's shot (redesign 2026-11-15; she had no attack look): a gold-white arrow with a long amethyst tail from her hand
-- over the flight (c15_shot in scripts/fx_gen/effects_tamako.lua); the hit is the shared one (2026-11-16).
M.RECIPES.fx_swing_tamako = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, height = 70, fly = true, from_hand = true, tint = { 1.0, 0.8, 0.45 }, also = { "c15_shot" } }
-- 稻姬's shot (redesign 2026-11-16; she had no attack look): a jade wind arrow from her hand over the flight (a02_shot
-- in scripts/fx_gen/effects_inahime.lua); the hit is the shared one. With 蠍毒箭 on (status cue a02w_orb_projectile) the
-- venom arrow, in 融影術 (status cue a02t_windrun) the shadow arrow.
M.RECIPES.fx_swing_inahime = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, height = 70, fly = true, from_hand = true, tint = { 0.6, 1.0, 0.8 }, also = { "a02_shot" } }
M.RECIPES.fx_swing_a02w_orb_projectile = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, height = 70, fly = true, from_hand = true, tint = { 0.6, 1.0, 0.1 }, also = { "a02w_shot" } }
-- Its hit (acceptance-inahime-r1f 中 1: the venom splash never played; the host orb sends no cue of its own): the front end
-- plays fx_strike_<status cue> on the struck unit in place of the attack's blow while 蠍毒箭 is on.
M.RECIPES.fx_strike_a02w_orb_projectile = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, height = 70, tint = { 0.6, 1.0, 0.1 }, also = { "a02w_poison_number" } }
M.RECIPES.fx_swing_a02t_windrun = { system = "pop", sprite = "soft_glow", size = 2, life = 0.08, height = 70, fly = true, from_hand = true, tint = { 0.4, 1.0, 0.9 }, also = { "a02t_shot" } }
-- Layers other cues play through `also`: no package names them.
-- 佐佐木小次郎 (2026-11-16 user review, "近戰一律不射彈道"; method 7.5 third review): his flying blade light (sword_wave),
-- the near iai cut and his own blow went; his plain attack is the shared hit, the crit cue of his passive stays.
-- A passive has no cast: the renderer plays this as the spotlight learns it (AOmUnitActor::PlayNamedCue).
M.RECIPES.fx_learn_c22_swallow_flash = { system = "pop", sprite = "ramp_star", size = 190, life = 0.4, tint = { 0.04, 0.22, 0.95 } }
M.RECIPES.fx_swing_tokugawa_ieyasu.tint = { 1.0, 0.5, 0.06 }
M.RECIPES.fx_layer_spear_glow = { ground = "ramp_tracer", ground_size = 480, ground_seconds = 0.5, height = 60, launch = 500, front = 120, tint = { 1.0, 0.5, 0.04 } }
-- A crit, on the unit that took it (OmUnitActor::OnCriticalHitCue).
M.RECIPES.fx_crit = { tint = { 1, 1, 1 }, ground = "glow_crit", ground_size = 180, ground_seconds = 0.35, height = 70, grow = 0.6, face_camera = 0.85 }
M.RECIPES.fx_layer_blast_scorch = { ground = "glow_scorch", ground_size = 420, ground_fixed = true, ground_seconds = 1.4, grow = 0.8 }
M.RECIPES.fx_layer_kick_ring = { ground = "glow_thin_ring", ground_size = 600, area = true, ground_fixed = true, ground_seconds = 0.4, grow = 0.6, tint = { 1.0, 0.5, 0.08 } }
M.RECIPES.fx_layer_nest_ring = { ground = "ramp_thin_ring", ground_size = 420, ground_fixed = true, ground_seconds = 0.5, grow = 0.35, tint = { 0.04, 0.22, 0.95 } }
M.RECIPES.fx_learn_b26_kozuke_valor = { system = "pop", sprite = "ramp_star", size = 190, life = 0.4, tint = { 1.0, 0.2, 0.015 } }
M.RECIPES.fx_learn_b20_tenacity = { system = "pop", sprite = "ramp_star", size = 190, life = 0.4, tint = { 1.0, 0.18, 0.015 } }
M.RECIPES.fx_learn_c03_thunder_wrath = { system = "pop", sprite = "ramp_star", size = 190, life = 0.4, tint = { 0.35, 0.02, 0.95 } }
M.RECIPES.fx_layer_mist_cuts = { ground = "ramp_mist_cuts", ground_size = 1500, area = true, ground_seconds = 1.3, grow = 0.4, tint = { 0.04, 0.22, 0.95 } }
M.RECIPES.fx_layer_possession_flare = { ground = "possession_flare", ground_size = 300, ground_fixed = true, ground_seconds = 0.55, grow = 0.45, delay = 0.05 }
M.RECIPES.fx_layer_possession_embers = { system = "burst", sprite = "ramp_pops", size = 60, life = 0.6, tint = { 0.3, 0.02, 0.85 }, delay = 0.1 }
M.RECIPES.fx_layer_quake_sparks = { system = "sparks", tint = { 1.0, 0.45, 0.1 }, delay = 0.06 }
M.RECIPES.fx_layer_powder_sparks = { system = "sparks", tint = { 1.0, 0.5, 0.08 }, delay = 0.05 }
M.RECIPES.fx_layer_giant_nodachi = { mesh = "giant_nodachi", ground_size = 150, ground_seconds = 0.9, lead = 70, launch = 71, grow = 0.2 }
M.RECIPES.fx_layer_oozutsu_cannon = { mesh = "oozutsu_cannon", ground_size = 190, ground_seconds = 0.5, lead = 130, launch = 131, grow = 0.4, face_viewer = true }
M.RECIPES.fx_layer_powder_keg = { mesh = "powder_keg", ground_size = 80, ground_seconds = 0.6, lead = 170, grow = 0.8 }
M.RECIPES.fx_layer_mana_motes = { system = "sparks", tint = { 0.25, 0.55, 1.0 }, delay = 0.08 }

-- Abilities whose every look is in the recipes above.
M.FX_ABILITIES = {
  -- 玉子 (VFX redesign 2026-11-15): Q's new starfall cue carries its radius, which drew the shared cyan area ring over
  -- her own edge (c15w_starfall); her effects draw every ability.
  "c15_scatter_shot", "c15_burst_arrow", "c15_precise_light", "c15_hundred_arrows",
  -- 阿市 R 極光 (acceptance-oichi-r10 中 1): its cast's area cue drew the shared thick cyan ring over the 800 area as she
  -- raised her hands; her own fine hint ring (c17t_hint) and the aurora show the area.
  "c17_aurora_guard",
  "a01_tosho_gongen", "a01_heaven_net", "a01_thunder_blade", "a01_mikawa_valor", "a01_realm_momentum",
  "b20_rock_rush", "b20_ruin_wave", "b20_tenacity", "b20_red_charge",
  "b26_charging_wave", "b26_release_wave", "b26_blood_fury", "b26_kozuke_valor", "b26_unstoppable",
  "c22_swallow_nest", "c22_flying_swallow", "c22_swallow_flash", "c22_dream_mist", "c22_ganryu",
  -- 阿松 (redesign 2026-11-16): W's area is her own snow ring spreading to the 335 edge.
  "a34_frost_bolt", "a34_iceberg_strike", "a34_frost_breath", "a34_rapid_cooling",
  "a12_insight_flash", "a12_insight_flash_t", "a12_mystic_pierce", "a12_mystic_field", "a12_awe", "a12_awe_t", "a12_mystic_possession", "a12_scheme", "a12_mystic_arrow",
  "a14_impact_spear", "a14_divine_strike", "a14_stacked_spear", "a14_spear_fury",
  "a26_volley", "a26_powder_kick", "a26_twin_guns", "a26_scorching_bomb",
  "b27_horsemanship", "b27_mighty_strike", "b27_fearless_charge", "b27_rending_blade",
  "c03_iron_shirt", "c03_quake_axe", "c03_thunder_wrath", "c03_iron_hammer",
  "c05_matsukaze", "c05_thunder_dance", "c05_thunder_spear", "c05_flash_thunder",
}

-- Low-poly models (Tripo, asset-ledger.md), imported as static world models; a recipe's `mesh` draws one in the pool.
M.MESH_ROOT = "/Game/Omoba/Structures/TripoStaticV1"
M.MESH_SOURCE = "omfue/SourceArt/Structures/TripoStaticV1"
-- A model built from a side view has its tip along +X and its side toward -Y, so a tip leads as it is.
-- Its origin is at its foot: height is where its foot is, 0 for what stands on the ground.
-- roll = 90 shows that side to whatever the cue faces (face_viewer); tilt: about its long axis, before the roll.
M.MESHES = {
  throw_axe = {}, rocket = {}, cannon_shell = {}, arcane_arrow = { shade = 1.7, spec = 0.45 }, thunder_spear = {}, spear_head = {}, swallow = { tilt = -90 },
  giant_nodachi = { sat = 0.9, shade = 1.6, spec = 0.4 }, oozutsu_cannon = { roll = 90, sat = 0.9, shade = 1.6, spec = 0.5 }, medicine_inro = {}, armor_plate = {}, powder_keg = {}, rock_chunk = {}, fire_bomb = {}, earth_crown = { sat = 0.88, shade = 1.7, spec = 0.12 }, shock_dome = { translucent = true },
  war_hammer = { roll = 90, sat = 0.6, shade = 1.6, spec = 0.6 }, fissure_blade = { roll = 90 }, iron_bell = { roll = 90, translucent = true }, fire_wings = { roll = 90 }, thunder_sword = { roll = 90 }, war_banner = { roll = 90, sat = 1.1, shade = 1.8, spec = 0.25 },
  tower_shield = { roll = -90, sat = 0.85, shade = 1.6, spec = 0.4 }, oni_mask = { roll = -90 }, gunbai_fan = { roll = -90 }, gunsen_fan = { roll = -90 }, fury_spear = { roll = 90 }, wind_spiral = { sat = 1.2, shade = 1.9, translucent = true },
  -- Named by CueOverrides rows or kept for later, no recipe here at the moment.
  earth_spikes = {}, stone_shards = {},
}
function M.material(prefix, image) return ("%s/Instances/%s_fx_%s.%s_fx_%s"):format(M.ROOT, prefix, image, prefix, image) end
function M.system(name) return ("%s/Systems/NS_fx_%s.NS_fx_%s"):format(M.ROOT, name, name) end

-- What every recipe answers to, so no row hides the hero (a hero stands about 140): a body effect is at most
-- 1.5 heroes, only an area skill's own mark (`area`, or a cue with a package radius) goes by its radius. A slash
-- is an arc shown to the camera, never a flat plank; a lasting effect is thin and around the body, not over it.
M.MAX_BODY = 210
M.MAX_GROUND = 420
M.MAX_AURA = 90
function M.fit(r)
  if r.mesh then
    local model = M.MESHES[r.mesh] or {}
    r.ground_roll, r.tilt = r.ground_roll or model.roll, r.tilt or model.tilt
  end
  -- Leaning toward the camera it is no plank, and it keeps the way the blow went.
  if r.ground == "crescent_slash" and not r.face_camera then
    if not r.system then r.system, r.sprite, r.size, r.life = "pop", "crescent_slash", r.ground_size, r.ground_seconds end
    r.ground, r.ground_size, r.ground_seconds, r.height, r.grow = nil, nil, nil, nil, nil
  end
  if (r.sprite == "flame_sheet" or r.sprite == "proc_ember_plume") and not r.tint then r.tint = { 1.0, 0.32, 0.05 } end
  if r.sprite == "fire_wings" and (r.system == "pop" or r.system == "burst") then r.sprite = "proc_ember_plume" end
  if (r.sprite == "flame_sheet" or r.sprite == "proc_ember_plume") and (r.system == "pop" or r.system == "burst") then r.system, r.size = "blaze", math.min(r.size or 110, 110); r.life = math.max(r.life or 0.7, 0.7) end
  if r.system == "stream" and r.loop and not r.face then
    r.system = "aura"
    -- bold: the status is the skill itself (a channel), so it may stand out more.
    r.size = math.min(r.size or M.MAX_AURA, r.bold and M.MAX_AURA * 1.6 or M.MAX_AURA)
    r.alpha = r.alpha or (r.bold and 0.9 or 0.55)
    if r.life then r.life = math.min(r.life, 0.6) end
  end
  if not r.area then
    if r.size then r.size = math.min(r.size, M.MAX_BODY) end
    if r.ground_size then r.ground_size = math.min(r.ground_size, M.MAX_GROUND) end
  end
  return r
end

-- A recipe with its look applied.
function M.resolve(id)
  local row = assert(M.RECIPES[id], "no recipe for " .. id)
  local out = {}
  if row.look then for k, v in pairs(assert(M.LOOKS[row.look], id .. ": look " .. row.look)) do out[k] = v end end
  for k, v in pairs(row) do out[k] = v end
  return M.fit(out)
end

local function sorted(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end

-- Effect images kept fully resident (NeverStream) instead of streamed: only where the streaming low mip shows
-- (batch109: 元親 R's crack_core cuts the texture hard, so the blurred first mips drew as blobs for ~0.1 s).
M.NEVER_STREAM = { crack_scorch = true }

function M.spec(root)
  local textures = {}
  for _, id in ipairs(sorted(M.IMAGES)) do
    textures[#textures + 1] = { id = "fx_" .. id, file = (root and (root .. "/") or "") .. M.ART .. "fx_" .. id .. ".png",
      never_stream = M.NEVER_STREAM[id] or nil }
  end
  local meshes = {}
  for _, id in ipairs(sorted(M.MESHES)) do
    local name = "fx_" .. id
    meshes[#meshes + 1] = { id = "mesh_" .. id, file = ("%s%s/%s/%s.fbm/%s_basecolor.PNG"):format(root and (root .. "/") or "", M.MESH_SOURCE, name, name, name) }
  end
  return { schema = "omoba.fx-family.v1", textures = textures, meshes = meshes }
end

-- The instances' text: DShader/Omoba/VFX/Fx/Instances/<name>.dsi -> source. A material has only the parameters its parent declares.
local SPRITE_KEYS, GROUND_KEYS = { "Cols", "Rot", "Black", "Mono", "Gain", "Soft", "Halo", "Ramp" }, { "Cols", "Rot", "Black", "Mono", "Gain", "Spin", "Halo", "Ramp" }
local function instance_text(name, parent, texture, row, keys)
  local lines = { "/// @name " .. M.ROOT .. "/Instances/" .. name, ('#pragma instance(Parent = "%s/%s")'):format(M.ROOT, parent), "" }
  for _, key in ipairs(keys) do
    local value = row[key:lower()]
    if value then lines[#lines + 1] = ("uniform float %s = %s;"):format(key, ("%.7g"):format(value)) end
  end
  lines[#lines + 1] = ("/// @default %s/Textures/%s.%s"):format(M.ROOT, texture, texture)
  lines[#lines + 1] = "uniform Texture2D Tex;"
  return table.concat(lines, "\n") .. "\n"
end
function M.instances()
  local files = {}
  for id, row in pairs(M.IMAGES) do
    files["MI_fx_" .. id] = instance_text("MI_fx_" .. id, "M_OmFxSprite", "T_fx_" .. id, row, SPRITE_KEYS)
    files["MIG_fx_" .. id] = instance_text("MIG_fx_" .. id, "M_OmFxGround", "T_fx_" .. id, row, GROUND_KEYS)
  end
  for id, row in pairs(M.MESHES) do
    files["MIG_mesh_" .. id] = instance_text("MIG_mesh_" .. id, row.translucent and "M_OmFxMeshTranslucent" or "M_OmFxMesh", "T_mesh_" .. id, row, { "Sat", "Shade", "Spec" })
  end
  return files
end

-- Instance sources that differ from M.instances(), and those it no longer has: name -> text, or false to remove.
function M.stale_instances(dir)
  local lfs = require("lfs")
  local stale, wanted = {}, M.instances()
  for name, text in pairs(wanted) do
    if not path.is_file(path.join(dir, name .. ".dsi")) or path.read(path.join(dir, name .. ".dsi"), true):gsub("\r\n", "\n") ~= text then stale[name] = text end
  end
  for entry in lfs.dir(dir) do
    local name = entry:match("^(.+)%.dsi$")
    if name and not wanted[name] then stale[name] = false end
  end
  return stale
end

-- Every image asset, relative to the project, with its source file. The source and these settings (OmFxFamilyBuilder) are all
-- an asset holds: a reimport differs only in its GUIDs and saved hash.
function M.image_assets(root)
  local rows = {}
  local spec = M.spec(root)
  for _, field in ipairs({ "textures", "meshes" }) do
    for _, row in ipairs(spec[field]) do
      rows[#rows + 1] = { asset = "Content/Omoba/VFX/Fx/Textures/T_" .. row.id .. ".uasset", source = row.file }
    end
  end
  return rows
end

-- Imports images whose pixels changed; an unchanged one is left alone. A clean clone has only the sources.
function M.import_images(project, flags, ue_root)
  local process = b.lib("process")
  local spec = path.join(b.root, "target/fx-family/spec.json")
  path.mkdir_p(path.parent(spec))
  json.write(spec, M.spec(b.root), true)
  do
    local lock <close> = require("build_lock").acquire(b.root, "fx_family images")
    local args = { path.join(project, "om.uproject"), "-run=OmCueVfx", "-fx-family=" .. spec }
    for _, flag in ipairs(flags) do args[#args + 1] = flag end
    assert(process.run(b.lib("platform").ue_root(ue_root) .. "/Engine/Binaries/Win64/UnrealEditor-Cmd.exe", args, { cwd = project, check = false, label = "fx images" }).exit_code == 0, "image import failed")
  end
end

-- Images whose asset is missing or older than the source. Importing leaves an unchanged asset's time alone, so it touches them.
function M.stale_images(project)
  local lfs = require("lfs")
  local stale = {}
  for _, row in ipairs(M.image_assets(b.root)) do
    local asset = lfs.attributes(project .. "/" .. row.asset, "modification")
    local image = assert(lfs.attributes(row.source, "modification"), row.source)
    if not asset or asset < image then stale[#stale + 1] = row end
  end
  return stale
end

function M.ensure_images(project, flags, ue_root)
  local lfs = require("lfs")
  local stale = M.stale_images(project)
  print(("[fx-family] %d images to import"):format(#stale))
  if #stale == 0 then return end
  M.import_images(project, flags, ue_root)
  for _, row in ipairs(stale) do
    local file = project .. "/" .. row.asset
    assert(lfs.attributes(file), "not imported: " .. file)
    lfs.touch(file)
  end
end

-- Writes the instance sources that differ from M.instances() and removes those it no longer has; returns how many.
function M.write_instances()
  local dir = path.join(b.root, M.INSTANCES)
  local count = 0
  for name, text in pairs(M.stale_instances(dir)) do
    local file = path.join(dir, name .. ".dsi")
    if text then path.write(file, text, true, true) else assert(os.remove(file), file) end
    count = count + 1
  end
  print(count .. " instance source(s) changed")
  return count
end

-- Imports images, writes the text, rebuilds what is older than its text. text_only (--apply --text-only) writes the text
-- and starts no Unreal process: omfre's packer reads the texts and the PNG sources themselves (scripts/omfre_fx.lua).
function M.apply(text_only)
  if text_only then M.write_instances(); return 0 end
  local dream = require("dream_assets")
  M.import_images(path.join(b.root, "omfue"), dream.FLAGS)
  M.write_instances()
  return dream.main({ "ensure" })
end

function M.check()
  local problems = {}
  for name in pairs(M.stale_instances(path.join(b.root, M.INSTANCES))) do problems[#problems + 1] = name .. ": text is out of date, run --apply" end
  for _, id in ipairs(sorted(M.RECIPES)) do
    local r = M.resolve(id)
    if r.system and not M.SYSTEMS[r.system] then problems[#problems + 1] = id .. ": system " .. r.system end
    if r.sprite and not M.IMAGES[r.sprite] then problems[#problems + 1] = id .. ": image " .. r.sprite end
    if r.ground and not M.IMAGES[r.ground] then problems[#problems + 1] = id .. ": ground image " .. r.ground end
    if r.mesh and not M.MESHES[r.mesh] then problems[#problems + 1] = id .. ": model " .. r.mesh end
    if not r.system and not r.ground and not r.mesh then problems[#problems + 1] = id .. ": draws nothing" end
  end
  return problems
end

local function number(v) return (("%.3f"):format(v):gsub("0+$", ""):gsub("%.$", "")) end

-- One CueOverrides row. Radius and duration are not here: they arrive with the cue from the package.
-- Recipes say sizes in backend units, like the packages; the game's world is 100 cm to the unit.
M.WORLD_CM = 100
-- Cues drawn by a generated system (scripts/fx_gen/registry.lua) take that row instead of their recipe.
M.GENERATED = require("fx_gen.registry")
-- The rest of the inventory mapped by rule (scripts/fx_gen/auto.lua): cue id -> generated row, after the hand-made ones.
M.AUTO_TSV = "docs/plans/2026-11-09-vfx-inventory.tsv"
function M.auto_rows()
  local auto, out = require("fx_gen.auto"), {}
  local file = path.join(b.root, M.AUTO_TSV)
  if not path.is_file(file) then return out, {} end
  local order = {}
  for _, row in ipairs(auto.rows(path.read(file, true), M.GENERATED)) do
    if not out[row.id] then out[row.id] = row.kind; order[#order + 1] = row.id end
  end
  return out, order
end
function M.generated_row(id)
  local g = M.GENERATED[id]
  local f = { ('Effect="/Game/Omoba/VFX/Gen/%s.%s"'):format(g.system, g.system) }
  if g.tint then f[#f + 1] = ("EffectTint=(R=%s,G=%s,B=%s,A=1)"):format(number(g.tint[1]), number(g.tint[2]), number(g.tint[3])) end
  if g.loop then f[#f + 1] = "bFxLoop=True" end
  if g.face then f[#f + 1] = "bFxFaceMotion=True" end
  if g.delay then f[#f + 1] = "CueDelaySeconds=" .. number(g.delay) end
  return ('("%s",(%s))'):format(id, table.concat(f, ","))
end
function M.ini_row(id)
  if M.GENERATED[id] then return M.generated_row(id) end
  local r = M.resolve(id)
  local f = {}
  local function add(k, v) f[#f + 1] = k .. "=" .. v end
  if r.system then add("Effect", '"' .. M.system(r.system) .. '"') end
  if r.tint then add("EffectTint", ("(R=%s,G=%s,B=%s,A=%s)"):format(number(r.tint[1]), number(r.tint[2]), number(r.tint[3]), number(r.alpha or 1))) end
  if r.sprite then add("Sprite", '"' .. M.material("MI", r.sprite) .. '"') end
  if r.size then add("FxSizeCm", number(r.size * M.WORLD_CM)) end
  if r.life then add("FxSeconds", number(r.life)) end
  if r.loop then add("bFxLoop", "True") end
  if r.face then add("bFxFaceMotion", "True") end
  if r.mesh then
    add("Ground", ('"%s/Instances/MIG_mesh_%s.MIG_mesh_%s"'):format(M.ROOT, r.mesh, r.mesh))
    add("GroundMesh", ('"%s/%s/%s.%s"'):format(M.MESH_ROOT, "fx_" .. r.mesh, "fx_" .. r.mesh, "fx_" .. r.mesh))
  elseif r.ground then add("Ground", '"' .. M.material("MIG", r.ground) .. '"') end
  if r.spin then add("GroundSpin", number(r.spin)) end
  if r.tilt then add("GroundTilt", number(r.tilt)) end
  if r.scatter then add("GroundScatterCm", number(r.scatter * M.WORLD_CM)) end
  if r.scatter_size then add("GroundScatterSize", number(r.scatter_size)) end
  if r.also then add("CueAlso", '("' .. table.concat(r.also, '","') .. '")') end
  if r.spin_up then add("GroundSpinUp", number(r.spin_up)) end
  if r.face_blend then add("GroundFaceViewerBlend", number(r.face_blend)) end
  if r.from_hand then add("bFromFiringHand", "True") end
  if r.no_trail then add("bNoWeaponTrail", "True") end
  if r.ground_fixed then add("bGroundFixedSize", "True") end
  if r.delay then add("CueDelaySeconds", number(r.delay)) end
  if r.repeat_count then add("CueRepeatCount", tostring(r.repeat_count)); add("CueRepeatSeconds", number(r.repeat_seconds)); add("CueRepeatYaw", number(r.repeat_yaw)) end
  if r.launch then add("GroundLaunchCm", number(r.launch * M.WORLD_CM)) end
  if r.lead then add("GroundLeadCm", number(r.lead * M.WORLD_CM)) end
  if r.linger then add("GroundLingerSeconds", number(r.linger)) end
  if r.mesh_opacity then add("GroundMeshOpacity", number(r.mesh_opacity)) end
  if r.bounce then add("GroundBounceCm", number(r.bounce * M.WORLD_CM)); add("GroundBounceSeconds", number(r.bounce_seconds)) end
  if r.pivot then add("GroundPivotCm", number(r.pivot * M.WORLD_CM)) end
  if r.face_viewer then add("bGroundFaceViewer", "True") end
  if r.ground_size then add("GroundSizeCm", number(r.ground_size * M.WORLD_CM)) end
  if r.ground_seconds then add("GroundSeconds", number(r.ground_seconds)) end
  if r.grow then add("GroundGrow", number(r.grow)) end
  if r.line then add("bGroundLine", "True") end
  if r.from_caster then add("bGroundFromCaster", "True") end
  if r.height then add("GroundHeightCm", number(r.height * M.WORLD_CM)) end
  if r.face_camera then add("GroundFaceCamera", number(r.face_camera)) end
  if r.front then add("GroundFrontCm", number(r.front * M.WORLD_CM)) end
  if r.ground_roll then add("GroundRoll", number(r.ground_roll)) end
  if r.fly then add("bGroundFly", "True") end
  if r.fixed_size then add("bFxFixedSize", "True") end
  if r.no_damage_flash then add("bFxNoDamageFlash", "True") end
  return ('("%s",(%s))'):format(id, table.concat(f, ","))
end

-- The top-level rows of a CueOverrides=(...) value: { {id, text}... } in order.
function M.split_rows(value)
  local inner = assert(value:match("^%((.*)%)$"), "CueOverrides is not a map")
  local rows, depth, start, quoted = {}, 0, nil, false
  for i = 1, #inner do
    local c = inner:sub(i, i)
    if c == '"' then quoted = not quoted end
    if not quoted then
      if c == "(" then
        if depth == 0 then start = i end
        depth = depth + 1
      elseif c == ")" then
        depth = depth - 1
        if depth == 0 then
          local text = inner:sub(start, i)
          rows[#rows + 1] = { id = assert(text:match('^%("([^"]+)"'), text:sub(1, 40)), text = text }
        end
      end
    end
  end
  assert(depth == 0, "unbalanced CueOverrides")
  return rows
end

function M.merge_ini(text)
  local nl = text:find("\r\n", 1, true) and "\r\n" or "\n"
  local before, value, after = text:match("^(.-CueOverrides=)(%b())(.*)$")
  assert(before, "no CueOverrides in the ini")
  local rows, seen = M.split_rows(value), {}
  for _, row in ipairs(rows) do
    if M.RECIPES[row.id] or M.GENERATED[row.id] then row.text = M.ini_row(row.id); seen[row.id] = true end
  end
  -- Rule-mapped cues: their row (recipe or shared shape) gets the generated effect, keeping its ground marks; a cue
  -- with no row gets one. Done after the recipes, so a recipe row is rebuilt and then patched every time.
  local auto = require("fx_gen.auto")
  local kinds, order = M.auto_rows()
  local present = {}
  for _, row in ipairs(rows) do
    present[row.id] = true
    local kind = kinds[row.id]
    local g = kind and auto.classify(row.id, kind, row.text)
    if g then row.text = auto.patch_row(row.text, row.id, g) end
  end
  for _, id in ipairs(sorted(M.RECIPES)) do
    if not seen[id] then rows[#rows + 1] = { id = id, text = M.ini_row(id) }; seen[id] = true end
  end
  for _, id in ipairs(sorted(M.GENERATED)) do
    if not seen[id] then rows[#rows + 1] = { id = id, text = M.ini_row(id) }; present[id] = true end
  end
  for _, id in ipairs(order) do
    local g = not present[id] and auto.classify(id, kinds[id], nil)
    if g then rows[#rows + 1] = { id = id, text = auto.patch_row(nil, id, g) }; present[id] = true end
  end
  local out = {}
  for i, row in ipairs(rows) do out[i] = row.text end
  -- Their casts draw only their own cues: FxAbilities lines, in place of any earlier ones.
  after = after:gsub("[\r\n]+%+?FxAbilities=[^\r\n]*", "")
  local abilities = {}
  for _, id in ipairs(M.FX_ABILITIES) do abilities[#abilities + 1] = nl .. "+FxAbilities=" .. id end
  return before .. "(" .. table.concat(out, ",") .. ")" .. table.concat(abilities) .. after, nl
end

-- Run, not required: dream_assets requires this module while arg[0] still names it.
if (...) ~= "fx_family" and arg and arg[0] and arg[0]:match("fx_family%.lua$") then
  local i = 1
  while arg[i] do
    if arg[i] == "--spec" then
      json.write(assert(arg[i + 1], "--spec OUT"), M.spec(b.root), true); i = i + 2
    elseif arg[i] == "--ini" then
      local file = assert(arg[i + 1], "--ini INI")
      path.write(file, (M.merge_ini(path.read(file, true))), true, true); i = i + 2
    elseif arg[i] == "--apply" then
      local text_only = arg[i + 1] == "--text-only"
      assert(text_only or not arg[i + 1], "--apply takes only --text-only")
      os.exit(M.apply(text_only))
    elseif arg[i] == "--check" then
      local problems = M.check()
      for _, p in ipairs(problems) do print(p) end
      print(#problems .. " problem(s), " .. #sorted(M.RECIPES) .. " recipes")
      if #problems > 0 then os.exit(1) end
      i = i + 1
    else error("unknown argument " .. arg[i]) end
  end
end
return M
