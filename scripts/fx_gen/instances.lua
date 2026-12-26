-- Material instances of the generated effects: name -> { parent, texture, scalars }. Written by scripts/fx_gen.lua to
-- omfue/DShader/Omoba/VFX/Gen/MI_gen_<name>.dsi. Textures are the family's (scripts/fx_family.lua IMAGES).
-- Halo = 1 keeps the hue whole whatever the texture's colour, Mono = 1 drops it, so the particle colour is the colour.
return {
  -- A white streak with a bright head, upright: its top follows the velocity of a velocity-aligned sprite.
  streak = { parent = "M_OmFxSprite", texture = "T_fx_glow_tracer", scalars = { Black = 0, Gain = 1.2, Halo = 1, Mono = 1 } },
  -- A soft round glow that takes any colour at full saturation.
  glow = { parent = "M_OmFxSprite", texture = "T_fx_soft_glow", scalars = { Black = 0, Gain = 1.0, Halo = 1, Mono = 1 } },
  -- A four-point star, white body.
  star = { parent = "M_OmFxSprite", texture = "T_fx_spark_star", scalars = { Black = 0.04, Gain = 1.4, Halo = 1, Mono = 1 } },
  -- A thin bright ring (2026-12-20: procedural M_OmFxShape distance-field ring so 1000-3000 cm area edges stay razor-sharp).
  ring = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Core = 0.55, Distort = 0.012, Edge = 0.45, Erode = 0.18, NScale = 2.0, Shape = 1, Width = 0.045 } },
  -- A07 本多忠勝 (effects_honda.lua): a forked lightning bolt, upright; a crescent slash; a swirl; a shield shell.
  bolt = { parent = "M_OmFxSprite", texture = "T_fx_lightning", scalars = { Black = 0.03, Gain = 1.4, Halo = 1, Mono = 1 } },
  crescent = { parent = "M_OmFxSprite", texture = "T_fx_crescent_slash", scalars = { Black = 0.02, Gain = 1.5, Halo = 1, Mono = 1 } },
  swirl = { parent = "M_OmFxSprite", texture = "T_fx_vortex", scalars = { Black = 0.03, Gain = 1.1, Halo = 1, Mono = 1 } },
  -- A13 服部半藏 (effects_hanzo.lua): a thin iai cut line, an X cut, a ring of blades.
  iai = { parent = "M_OmFxSprite", texture = "T_fx_iai_cut", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  cut_cross = { parent = "M_OmFxSprite", texture = "T_fx_cut_cross", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  mist_cuts = { parent = "M_OmFxSprite", texture = "T_fx_mist_cuts", scalars = { Black = 0.02, Gain = 1.3, Halo = 1, Mono = 1 } },
  -- C16 果心居士 (effects_kashin.lua): a hexagram array, an eight-gate ring, an earth crack.
  arcane = { parent = "M_OmFxSprite", texture = "T_fx_arcane_circle", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  sigil = { parent = "M_OmFxSprite", texture = "T_fx_possession_sigil", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  crack = { parent = "M_OmFxSprite", texture = "T_fx_crack_earth", scalars = { Black = 0.03, Gain = 1.2, Halo = 1, Mono = 1 } },
  shield = { parent = "M_OmFxSprite", texture = "T_fx_iron_shield", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  -- A soft wide shock ring (2026-12-20: procedural M_OmFxShape distance-field ring so wide area blasts never pixelate).
  shock = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Core = 0.45, Distort = 0.03, Edge = 0.55, Erode = 0.55, NScale = 2.0, Shape = 1, Width = 0.12 } },
  -- Single-frame procedural fire/smoke fallbacks (2026-12-20 zero-flipbook conversion: Cols = 1 + M_OmFxProc dual-octave noise/erosion).
  flame = { parent = "M_OmFxProc", texture = "T_fx_proc_ember_plume", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.22, Distort = 0.16, Edge = 0.26, Erode = 0.55, Gain = 1.35, Halo = 0, Mono = 1, NScale = 1.4, NSpeed = 1.4, NoiseMul = 0.42, Soft = 16 } },
  smoke = { parent = "M_OmFxProc", texture = "T_fx_proc_earth_ash", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.04, Distort = 0.16, Edge = 0.36, Erode = 0.46, Gain = 1.4, Halo = 1, Mono = 1, NScale = 1.25, NSpeed = 0.65, NoiseMul = 0.6, Soft = 20, Twist = 0.28 } },
  -- ALICE_Old's sprite textures (scripts/fx_family.lua IMAGES alice_*): a soft core glow, four flares (a 12-ray burst,
  -- a softer burst, a thin anamorphic streak, a lopsided ray burst), a spark streak and an 8 x 8 smoke flipbook.
  alice_glow = { parent = "M_OmFxSprite", texture = "T_fx_alice_glow", scalars = { Black = 0, Gain = 1.2, Halo = 1, Mono = 1 } },
  alice_flare_01 = { parent = "M_OmFxSprite", texture = "T_fx_alice_flare_01", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_flare_02 = { parent = "M_OmFxSprite", texture = "T_fx_alice_flare_02", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_flare_03 = { parent = "M_OmFxSprite", texture = "T_fx_alice_flare_03", scalars = { Black = 0.01, Gain = 1.8, Halo = 1, Mono = 1 } },
  alice_flare_08 = { parent = "M_OmFxSprite", texture = "T_fx_alice_flare_08", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_spark = { parent = "M_OmFxSprite", texture = "T_fx_alice_spark_streak", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_smoke = { parent = "M_OmFxProc", texture = "T_fx_proc_gunpowder_haze", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.05, Distort = 0.17, Edge = 0.36, Erode = 0.48, Gain = 1.35, Halo = 1, Mono = 1, NScale = 1.3, NSpeed = 0.75, NoiseMul = 0.58, Radial = -0.18, Soft = 20, Twist = 0.4 } },
  -- Batch 168: the darkening disc, single-frame procedural spirit/ember flames, crisp four-point star.
  alice_dark = { parent = "M_OmFxSprite", texture = "T_fx_alice_round", scalars = { Black = 0.0, Gain = 2.5, Halo = 1, Mono = 1 } },
  alice_flame = { parent = "M_OmFxProc", texture = "T_fx_proc_ember_plume", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.2, Distort = 0.16, Edge = 0.26, Erode = 0.54, Gain = 1.35, Halo = 0, Mono = 1, NScale = 1.4, NSpeed = 1.35, NoiseMul = 0.4, Soft = 16 } },
  alice_star4 = { parent = "M_OmFxSprite", texture = "T_fx_alice_star4", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_flameloop = { parent = "M_OmFxProc", texture = "T_fx_proc_spirit_flare", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.22, Distort = 0.18, Edge = 0.26, Erode = 0.5, Gain = 1.35, Halo = 0, Mono = 1, NScale = 1.45, NSpeed = 1.25, NoiseMul = 0.42, Soft = 16, Twist = 0.85 } },
  -- Batch 169: ALICE's round shape (MI_Round_01), stretched into the slash line of NS_WG_Slash_Hitmark.
  alice_round = { parent = "M_OmFxSprite", texture = "T_fx_alice_round", scalars = { Black = 0.0, Gain = 1.0, Halo = 1, Mono = 1 } },
  -- Batch 170: Single-frame glossy liquid/miasma droplet cluster + procedural radial swell & pop erosion (Cols = 1).
  alice_bubble = { parent = "M_OmFxProc", texture = "T_fx_proc_venom_glob", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.25, Distort = 0.16, Edge = 0.22, Erode = 0.54, Gain = 1.4, Halo = 0, Mono = 1, NScale = 1.35, NSpeed = 0.95, NoiseMul = 0.35, Radial = 0.25, Soft = 14 } },
  -- Batch 171: ALICE's healing cross and rising triple chevron, the symbols a buff sends up.
  alice_cross = { parent = "M_OmFxSprite", texture = "T_fx_alice_cross", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  alice_chevrons = { parent = "M_OmFxSprite", texture = "T_fx_alice_chevrons", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  -- Batch 175: the chevron pointing down, the symbol a slow sends falling.
  alice_chevrons_down = { parent = "M_OmFxSprite", texture = "T_fx_alice_chevrons_down", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  -- 2026-11-13 redesign (docs/character_pipeline/vfx-design-method.md): procedural shapes (M_OmFxShape) that stay sharp
  -- at any size, their outline distorted and eroded by a tiling noise. Shape: 0 glow, 1 ring, 2 arc, 3 beam, 4 shard,
  -- 5 bolt, 6 wheel, 7 flame (see the master's header).
  shape_glow = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 0, Edge = 0.6, Core = 0.6, Distort = 0.08, NScale = 1.0 } },
  shape_ring = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 1, Width = 0.14, Edge = 0.4, Core = 0.5, Distort = 0.04, Erode = 0.8, NScale = 2.0 } },
  shape_arc = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 2, Width = 0.18, Span = 0.4, Edge = 0.3, Core = 0.8, Distort = 0.03, Erode = 0.9, NScale = 1.5, NSpeed = 0.8 } },
  shape_beam = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 3, Width = 0.5, Edge = 0.5, Core = 1.0, Distort = 0.05, Erode = 0.6, NScale = 1.0, NSpeed = 1.5 } },
  shape_shard = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 4, Width = 0.22, Span = 0.45, Edge = 0.1, Core = 0.8 } },
  shape_bolt = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 5, Width = 0.2, Span = 0.35, Edge = 0.15, Core = 0.8, NScale = 1.0 } },
  shape_wheel = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 6, Width = 0.07, Span = 8, Edge = 0.2, Core = 0.8 } },
  shape_flame = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 7, Width = 0.42, Edge = 0.3, Core = 0.6, Distort = 0.6, Erode = 0.6, NScale = 1.0, NSpeed = 1.8 } },
  -- A thin bright streak for sparks (velocity-aligned: the sprite's length is its motion), and the near-black soft disc
  -- that presses the ground down under an effect (alpha-blended: the particle colour is dark).
  shape_streak = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 3, Width = 0.9, Edge = 0.6, Core = 1.6 } },
  -- 真田 r6 (review 2026-11-15): the streak's and ring's hot cores read salmon pink in red; the same shapes with no core.
  shape_streak_red = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 3, Width = 0.9, Edge = 0.5, Core = 0 } },
  shape_ring_red = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 1, Width = 0.16, Edge = 0.35, Core = 0, Distort = 0.04, Erode = 0.6, NScale = 2.0 } },
  shape_dark = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 0, Edge = 0.2, Core = 0, Distort = 0.06 } },
  -- A finer wheel for a gun reticle: 4 segments with ticks, thin.
  shape_reticle = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 6, Width = 0.09, Span = 4, Edge = 0.2, Core = 0.6 } },
  -- A thin crescent (伊達政宗's helmet moon): a slim arc, a little eroded.
  shape_crescent = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 2, Width = 0.07, Span = 0.45, Edge = 0.2, Core = 1.4, Erode = 0.5, NScale = 1.5 } },
  -- 伊達 review 2026-11-15: the thin crescent read as a pale line on the bright floor; twice as thick, a softer core.
  shape_crescent_thick = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 2, Width = 0.15, Span = 0.45, Edge = 0.25, Core = 0.9, Erode = 0.3, NScale = 1.5 } },
  -- A thick soft shell (a guard round a body): a wide ring, faintly eroded.
  shape_shell = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 1, Width = 0.24, Edge = 0.7, Core = 0.4, Distort = 0.03, Erode = 0.3, NScale = 2.5 } },
  -- A rock slab or chip (村上義清): a broad shard with no hot core, so a dark colour stays dark rock (gen_shape_shard
  -- has Core 0.8: its white core turned dark rock into pale paper, 2026-11-13 r1), a little distorted at the edge.
  -- The debug range line (forms.lua F.debug_range, OM_FX_DEBUG_RANGE=1): a hard, thin ring with no noise.
  shape_debug_ring = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 1, Width = 0.01, Edge = 0.0, Core = 0, Distort = 0, Erode = 0 } },
  -- A coin (真田 六文銭, 2026-11-15): a thick ring with no white-hot core, so gold stays gold on the bright floor.
  shape_coin = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 1, Width = 0.4, Edge = 0.25, Core = 0, Distort = 0 } },
  shape_rock = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 4, Width = 0.36, Span = 0.4, Edge = 0.06, Core = 0, Distort = 0.05 } },
  -- 村上 r3 (review 2026-11-15: the narrow rock read as paper darts): a broad, blunt slab, no core.
  shape_slab = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 4, Width = 0.75, Span = 0.4, Edge = 0.08, Core = 0, Distort = 0.08 } },
  -- The 4 x 4 fire flipbook (T_fx_flame_sheet, 128 px a frame) crossfaded frame to frame, for the redesigned fire
  -- (2026-11-13: the procedural tongue, gen_shape_flame, read as candles in three rounds; a real flame sheet kept within
  -- the resolution budget looks like fire).
  fire = { parent = "M_OmFxProc", texture = "T_fx_proc_ember_plume", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.22, Distort = 0.16, Edge = 0.26, Erode = 0.55, Gain = 1.35, Halo = 0, Mono = 1, NScale = 1.4, NSpeed = 1.4, NoiseMul = 0.42, Soft = 16 } },
  tamako_fire = { parent = "M_OmFxProc", texture = "T_fx_tamako_amethyst_fire", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.15, Distort = 0.12, Edge = 0.24, Erode = 0.52, Gain = 1.35, Halo = 0, Mono = 0, NScale = 1.45, NSpeed = 1.35, NoiseMul = 0.34, Soft = 14 } },
  -- 阿市's aurora curtain (2026-11-16): her own texture in its own colours (Mono 0).
  oichi_aurora = { parent = "M_OmFxSprite", texture = "T_fx_oichi_aurora", scalars = { Black = 0.03, Gain = 1.0, Mono = 0 } },
  oichi_sakura = { parent = "M_OmFxSprite", texture = "T_fx_oichi_sakura", scalars = { Black = 0.03, Gain = 1.0, Mono = 0 } },
  -- 淺井's blade wave (2026-11-16): his own texture in its own colours (Mono 0).
  asai_fang = { parent = "M_OmFxSprite", texture = "T_fx_asai_fang", scalars = { Black = 0.03, Gain = 1.0, Mono = 0 } },
  -- Family crests (家紋, 2026-11-16) floating over a hero's head while a buff lasts (forms.lua F.kamon), tinted.
  kamon_honda = { parent = "M_OmFxSprite", texture = "T_fx_kamon_honda", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  kamon_sanada = { parent = "M_OmFxSprite", texture = "T_fx_kamon_sanada", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  kamon_uesugi = { parent = "M_OmFxSprite", texture = "T_fx_kamon_uesugi", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  kamon_oda = { parent = "M_OmFxSprite", texture = "T_fx_kamon_oda", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  kamon_date = { parent = "M_OmFxSprite", texture = "T_fx_kamon_date", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  kamon_saika = { parent = "M_OmFxSprite", texture = "T_fx_kamon_saika", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  kamon_murakami = { parent = "M_OmFxSprite", texture = "T_fx_kamon_murakami", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  kamon_azai = { parent = "M_OmFxSprite", texture = "T_fx_kamon_azai", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  kamon_hosokawa = { parent = "M_OmFxSprite", texture = "T_fx_kamon_hosokawa", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  saika_fire = { parent = "M_OmFxProc", texture = "T_fx_saika_powder_burst", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.18, Distort = 0.14, Edge = 0.26, Erode = 0.58, Gain = 1.35, Halo = 0, Mono = 0, NScale = 1.35, NSpeed = 1.25, NoiseMul = 0.35, Radial = -0.26, Soft = 18 } },
  date_fire = { parent = "M_OmFxProc", texture = "T_fx_date_dragon_tongue", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.12, Distort = 0.13, Edge = 0.26, Erode = 0.52, Gain = 1.35, Halo = 0, Mono = 0, NScale = 1.45, NSpeed = 1.4, NoiseMul = 0.38, Soft = 15 } },
  sanada_fire = { parent = "M_OmFxProc", texture = "T_fx_sanada_flame_spear", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.1, Distort = 0.11, Edge = 0.25, Erode = 0.5, Gain = 1.35, Halo = 0, Mono = 0, NScale = 1.5, NSpeed = 1.55, NoiseMul = 0.34, Soft = 14 } },
  -- A fine ring for a big area's edge (阿市 R r7, 2026-11-16: gen_shape_ring's width is 14 % of the radius, 140 cm thick
  -- at 800).
  shape_ring_fine = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 1, Width = 0.025, Edge = 0.4, Core = 0.6, Distort = 0.01, Erode = 0.3, NScale = 2.0 } },
  -- A link of a chain of light (阿市's 光鍊, 2026-11-16): a thick ring with a bright core, no noise; drawn upright or
  -- flat along the chain, never as an area's edge.
  shape_link = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 1, Width = 0.3, Edge = 0.25, Core = 1.0, Distort = 0 } },
  -- A flat-topped dark patch for scorch (method 6.6: a dark layer needs a flat-top mask): the beam shape made wider
  -- than the sprite, so its mask stays above 0.75 to the edge, frayed by the noise; no core.
  shape_scorch = { parent = "M_OmFxShape", textures = { Noise = "T_fx_alice_noise" }, scalars = { Shape = 3, Width = 4.0, Edge = 0.0, Core = 0, Distort = 0.18, Erode = 0.5, NScale = 1.6 } },
  -- A round flat-topped dark disc (method 6.6; 村上 r5): T_fx_dark_disc, white to r 0.7 (its edge wobbling a little)
  -- then a smooth fall to 0.96, through M_OmFxDark (r5e: Modulate, the particle colour multiplies the floor; through
  -- M_OmFxSprite the fog's blue-grey in-scatter covered it, acceptance-murakami-r5d 中 1).
  -- No M_OmFxShape shape is flat-topped: shape_scorch (the beam widened) showed square slabs (r5), the ring mask
  -- |r - (1 - Width)| / Width left the centre empty at Width 0.5 (r5b) and is the glow's cone at 1.0 (r5c).
  -- 佐佐木小次郎 (2026-11-16): his swallow silhouette (head up: a ground sprite leads with it along +X) and his night
  -- mist flipbook (4 x 4, blended frame to frame); white, tinted by the particle.
  sasaki_swallow = { parent = "M_OmFxSprite", texture = "T_fx_sasaki_swallow", scalars = { Black = 0.03, Gain = 1.0, Halo = 1, Mono = 1 } },
  sasaki_mist = { parent = "M_OmFxProc", texture = "T_fx_sasaki_dream_haze", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.06, Distort = 0.15, Edge = 0.35, Erode = 0.45, Gain = 1.45, Halo = 1, Mono = 1, NScale = 1.3, NSpeed = 0.75, NoiseMul = 0.52, Soft = 22, Twist = 0.35 } },
  -- A34 阿松 (redesign 2026-11-16 / 2026-12-20 single-frame procedural snowfall).
  omatsu_flake = { parent = "M_OmFxSprite", texture = "T_fx_omatsu_flake", scalars = { Black = 0.03, Gain = 1.0, Halo = 1, Mono = 1 } },
  omatsu_yukiwa = { parent = "M_OmFxSprite", texture = "T_fx_omatsu_yukiwa", scalars = { Black = 0.03, Gain = 1.0, Halo = 1, Mono = 1 } },
  omatsu_snow = { parent = "M_OmFxProc", texture = "T_fx_omatsu_blizzard", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.08, Distort = 0.15, Edge = 0.34, Erode = 0.44, Gain = 1.45, Halo = 1, Mono = 1, NScale = 1.35, NSpeed = 0.65, NoiseMul = 0.5, Soft = 22, Twist = 0.9 } },
  omatsu_iceberg = { parent = "M_OmFxSprite", texture = "T_fx_omatsu_iceberg", scalars = { Blend = 1, Black = 0.04, Gain = 1.0, Mono = 0 } },
  kamon_omatsu = { parent = "M_OmFxSprite", texture = "T_fx_kamon_omatsu", scalars = { Black = 0.05, Gain = 1.0, Halo = 1, Mono = 1 } },
  dark_flat = { parent = "M_OmFxDark", texture = "T_fx_dark_disc", scalars = {} },
  -- 真田 r21 (acceptance-sanada-r20 中 2-b: crack_earth read as roots): cracks multiplied, and the same cracks glowing
  -- (additive) for the embers in them. r23 (acceptance-sanada-r22 中 2-b: T_fx_crack_quake read as roots too): the
  -- angular burnt cracks T_fx_crack_scorch.
  dark_quake = { parent = "M_OmFxDark", texture = "T_fx_crack_scorch", scalars = {} },
  crack_quake = { parent = "M_OmFxSprite", texture = "T_fx_crack_scorch", scalars = { Black = 0.03, Gain = 1.2, Halo = 1, Mono = 1 } },
  -- batch108 (patrol on acceptance-batch107 輕: 元親's glowing cracks still went pale pink on the river): the same cracks
  -- with the soft halo cut (Black 0.3) and the lines' opacity pushed to full (Gain 2.5), so the particle colour covers
  -- the floor instead of mixing with it: orange on any floor, over the dark copy multiplied under it.
  crack_core = { parent = "M_OmFxSprite", texture = "T_fx_crack_scorch", scalars = { Black = 0.3, Gain = 2.5, Halo = 1, Mono = 1 } },
  -- batch112: only the crack lines' centres (元親 R's hot core inside the red cracks).
  crack_core_hot = { parent = "M_OmFxSprite", texture = "T_fx_crack_scorch", scalars = { Black = 0.72, Gain = 3.0, Halo = 1, Mono = 1 } },
  -- 雜賀 r16 (acceptance-saika-r15e 中 2): ALICE smoke whose opacity is the smoke's density, not its brightness: Halo 1
  -- makes the colour the particle colour alone (the texture normalised) and the opacity the texture's value unscaled
  -- (alice_smoke: opacity 2.5 x the brightness, saturated, so a grey puff read as one flat grey disc).
  -- r16e: Gain 1.8 (the texture's density is 0.3-0.5 over most of a puff: at 1.0 a wisp at alpha 0.48 showed about 0.15).
  alice_smoke_a = { parent = "M_OmFxProc", texture = "T_fx_proc_wind_mist", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.06, Distort = 0.15, Edge = 0.34, Erode = 0.46, Gain = 1.55, Halo = 1, Mono = 1, NScale = 1.35, NSpeed = 0.9, NoiseMul = 0.52, Soft = 20, Twist = 0.65 } },
  -- Air distortion / heat shimmer (method 7.6, 2026-11-16; trial on 佐佐木 R first): the soft glow as the mask.
  distort_soft = { parent = "M_OmFxDistort", texture = "T_fx_soft_glow", scalars = { Strength = 0.12 } }, -- acceptance-honda-r14 嚴 1: 1.0 tore him apart
  -- 7.6 (acceptance-honda-r14 嚴 1): the air round a shock or heat source only; the mask is 0 inside 0.55 of the radius so the hero is never warped.
  distort_ring = { parent = "M_OmFxDistort", texture = "T_fx_ring_mask", scalars = { Strength = 0.12 } },
  -- 7.6 (acceptance r14/r11 中 1): the textured burst peak (rays and a chipped edge), tinted by the particle colour.
  -- Kenshin r12 (acceptance-kenshin-r11 中 1): frost ferns spreading on the floor under the ult (no circle: not an area).
  kenshin_frost_fern = { parent = "M_OmFxSprite", texture = "T_fx_kenshin_frost_fern", scalars = { Black = 0.02, Gain = 1.0, Halo = 1, Mono = 1 } },
  flare_rays = { parent = "M_OmFxSprite", texture = "T_fx_flare_rays", scalars = { Black = 0.02, Gain = 1.0, Halo = 1, Mono = 1 } },
  -- 2026-12-20 shared global VFX redesign ("不要用序列圖，應該要用一張圖加程序計算"): single 512x512 texture (Cols = 1) +
  -- dual-octave scrolling/eroding procedural noise in M_OmFxProc. Zero flipbooks.
  proc_mist = { parent = "M_OmFxProc", texture = "T_fx_soft_glow", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.08, Distort = 0.18, Edge = 0.38, Erode = 0.52, Gain = 1.35, Halo = 1, Mono = 1, NScale = 1.2, NSpeed = 0.65, NoiseMul = 0.85, Soft = 28 } },
  proc_wisp = { parent = "M_OmFxProc", texture = "T_fx_mist_bands", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.14, Distort = 0.15, Edge = 0.32, Erode = 0.46, Gain = 1.45, Halo = 1, Mono = 1, NScale = 1.35, NSpeed = 0.85, NoiseMul = 0.55, Soft = 24, Twist = 0.85 } },
  proc_swirl = { parent = "M_OmFxProc", texture = "T_fx_soft_glow", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.18, Distort = 0.16, Edge = 0.28, Erode = 0.44, Gain = 1.4, Halo = 1, Mono = 1, NScale = 1.55, NSpeed = 0.85, NoiseMul = 0.82, Radial = -0.25, Soft = 22, Twist = 2.6 } },
  proc_pillar = { parent = "M_OmFxProc", texture = "T_fx_glow_tracer", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.01, Core = 0.4, Distort = 0.1, Edge = 0.18, Erode = 0.45, Gain = 1.25, Halo = 1, Mono = 1, NScale = 1.5, NSpeed = 1.35, NoiseMul = 0.6, Soft = 20 } },
  proc_shield = { parent = "M_OmFxProc", texture = "T_fx_iron_shield", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.04, Core = 0.35, Distort = 0.06, Edge = 0.2, Erode = 0.15, Gain = 1.2, Halo = 1, Mono = 1, NScale = 1.5, NSpeed = 0.7, NoiseMul = 0.5, Soft = 25, Twist = 0.35 } },
  proc_aegis = { parent = "M_OmFxProc", texture = "T_fx_iron_shield", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.55, Distort = 0.05, Edge = 0.22, Erode = 0.1, Gain = 1.3, Halo = 1, Mono = 1, NScale = 1.1, NSpeed = 0.55, NoiseMul = 0.35, Radial = -0.15, Soft = 25 } },
  proc_rune = { parent = "M_OmFxProc", texture = "T_fx_mana_rune", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.45, Distort = 0.05, Edge = 0.14, Erode = 0.35, Gain = 1.35, Halo = 1, Mono = 1, NScale = 1.3, NSpeed = 0.6, NoiseMul = 0.3, Twist = 0.5 } },
  proc_chains = { parent = "M_OmFxProc", texture = "T_fx_slow_chains", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.04, Core = 0.3, Distort = 0.05, Edge = 0.15, Erode = 0.3, Gain = 1.25, Halo = 1, Mono = 1, NScale = 1.4, NSpeed = 0.6, NoiseMul = 0.35, Twist = -0.45 } },
  proc_ring_marks = { parent = "M_OmFxProc", texture = "T_fx_glow_ring_marks", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.4, Distort = 0.02, Edge = 0.14, Erode = 0.2, Gain = 1.3, Halo = 1, Mono = 1, NScale = 1.8, NSpeed = 0.8, NoiseMul = 0.25, Twist = 0.4 } },
  -- 2026-12-20 Honda / Saika / Date single-frame 512x512 signature elements (Cols = 1 + M_OmFxProc procedural noise/erosion; method 6.7 no repeats):
  proc_honda_dust = { parent = "M_OmFxProc", texture = "T_fx_honda_quake_dust", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.06, Distort = 0.16, Edge = 0.35, Erode = 0.5, Gain = 1.5, Halo = 1, Mono = 1, NScale = 1.3, NSpeed = 0.75, NoiseMul = 0.6, Radial = -0.18, Soft = 24, Twist = 0.25 } },
  proc_saika_burst = { parent = "M_OmFxProc", texture = "T_fx_saika_powder_burst", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.18, Distort = 0.14, Edge = 0.26, Erode = 0.58, Gain = 1.35, Halo = 0, Mono = 0, NScale = 1.35, NSpeed = 1.25, NoiseMul = 0.35, Radial = -0.26, Soft = 18 } },
  proc_saika_smoke = { parent = "M_OmFxProc", texture = "T_fx_saika_smoke_bomb", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.05, Distort = 0.18, Edge = 0.36, Erode = 0.46, Gain = 1.55, Halo = 1, Mono = 1, NScale = 1.25, NSpeed = 0.7, NoiseMul = 0.65, Soft = 24, Twist = 0.45 } },
  proc_date_flame = { parent = "M_OmFxProc", texture = "T_fx_date_dragon_tongue", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.12, Distort = 0.13, Edge = 0.26, Erode = 0.52, Gain = 1.35, Halo = 0, Mono = 0, NScale = 1.45, NSpeed = 1.4, NoiseMul = 0.38, Soft = 15 } },
  proc_date_wisp = { parent = "M_OmFxProc", texture = "T_fx_date_flint_wisp", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.06, Distort = 0.16, Edge = 0.34, Erode = 0.48, Gain = 1.5, Halo = 1, Mono = 1, NScale = 1.35, NSpeed = 0.9, NoiseMul = 0.5, Soft = 18, Twist = 0.75 } },
  -- 2026-12-20 Batch 2 bespoke signature & elemental sub-family single-frame 512x512 procedural materials (Cols = 1, M_OmFxProc):
  proc_sanada_flame = { parent = "M_OmFxProc", texture = "T_fx_sanada_flame_spear", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.1, Distort = 0.11, Edge = 0.25, Erode = 0.5, Gain = 1.35, Halo = 0, Mono = 0, NScale = 1.5, NSpeed = 1.55, NoiseMul = 0.34, Soft = 14 } },
  proc_tamako_fire = { parent = "M_OmFxProc", texture = "T_fx_tamako_amethyst_fire", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.15, Distort = 0.12, Edge = 0.24, Erode = 0.52, Gain = 1.35, Halo = 0, Mono = 0, NScale = 1.45, NSpeed = 1.35, NoiseMul = 0.34, Soft = 14 } },
  proc_sasaki_mist = { parent = "M_OmFxProc", texture = "T_fx_sasaki_dream_haze", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.06, Distort = 0.15, Edge = 0.35, Erode = 0.45, Gain = 1.45, Halo = 1, Mono = 1, NScale = 1.3, NSpeed = 0.75, NoiseMul = 0.52, Soft = 22, Twist = 0.35 } },
  proc_omatsu_snow = { parent = "M_OmFxProc", texture = "T_fx_omatsu_blizzard", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.08, Distort = 0.15, Edge = 0.34, Erode = 0.44, Gain = 1.45, Halo = 1, Mono = 1, NScale = 1.35, NSpeed = 0.65, NoiseMul = 0.5, Soft = 22, Twist = 0.9 } },
  proc_murakami_dust = { parent = "M_OmFxProc", texture = "T_fx_murakami_iron_dust", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.05, Distort = 0.16, Edge = 0.35, Erode = 0.48, Gain = 1.5, Halo = 1, Mono = 1, NScale = 1.3, NSpeed = 0.7, NoiseMul = 0.58, Radial = -0.22, Soft = 22, Twist = 0.25 } },
  proc_ember_plume = { parent = "M_OmFxProc", texture = "T_fx_proc_ember_plume", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.22, Distort = 0.16, Edge = 0.26, Erode = 0.55, Gain = 1.35, Halo = 0, Mono = 1, NScale = 1.4, NSpeed = 1.4, NoiseMul = 0.42, Soft = 16 } },
  proc_spirit_flare = { parent = "M_OmFxProc", texture = "T_fx_proc_spirit_flare", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.2, Distort = 0.19, Edge = 0.26, Erode = 0.52, Gain = 1.35, Halo = 0, Mono = 1, NScale = 1.45, NSpeed = 1.2, NoiseMul = 0.44, Soft = 16, Twist = 0.85 } },
  proc_gunpowder_haze = { parent = "M_OmFxProc", texture = "T_fx_proc_gunpowder_haze", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.05, Distort = 0.17, Edge = 0.36, Erode = 0.48, Gain = 1.45, Halo = 1, Mono = 1, NScale = 1.3, NSpeed = 0.8, NoiseMul = 0.58, Radial = -0.2, Soft = 20, Twist = 0.4 } },
  proc_earth_ash = { parent = "M_OmFxProc", texture = "T_fx_proc_earth_ash", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.04, Distort = 0.16, Edge = 0.36, Erode = 0.46, Gain = 1.45, Halo = 1, Mono = 1, NScale = 1.25, NSpeed = 0.65, NoiseMul = 0.6, Soft = 20, Twist = 0.28 } },
  proc_venom_glob = { parent = "M_OmFxProc", texture = "T_fx_proc_venom_glob", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.03, Core = 0.25, Distort = 0.16, Edge = 0.22, Erode = 0.54, Gain = 1.4, Halo = 0, Mono = 1, NScale = 1.35, NSpeed = 0.95, NoiseMul = 0.35, Radial = 0.25, Soft = 14 } },
  proc_wind_mist = { parent = "M_OmFxProc", texture = "T_fx_proc_wind_mist", textures = { Noise = "T_fx_alice_noise" },
    scalars = { Black = 0.02, Core = 0.06, Distort = 0.15, Edge = 0.34, Erode = 0.46, Gain = 1.5, Halo = 1, Mono = 1, NScale = 1.35, NSpeed = 1.0, NoiseMul = 0.52, Soft = 20, Twist = 0.65 } },
}
