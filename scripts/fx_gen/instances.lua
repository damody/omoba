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
  -- A thin bright ring.
  ring = { parent = "M_OmFxSprite", texture = "T_fx_glow_thin_ring", scalars = { Black = 0, Gain = 1.0, Halo = 1, Mono = 1 } },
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
  -- A soft wide shock ring.
  shock = { parent = "M_OmFxSprite", texture = "T_fx_shock_ring", scalars = { Black = 0.02, Gain = 1.1, Halo = 1, Mono = 1 } },
  -- 4 x 4 fire flipbook, grey: the particle colour is the fire colour (its own orange burns white when lit).
  flame = { parent = "M_OmFxSprite", texture = "T_fx_flame_sheet", scalars = { Cols = 4, Black = 0.08, Gain = 1.0, Mono = 1 } },
  -- 4 x 4 smoke flipbook played over each particle's life.
  smoke = { parent = "M_OmFxSprite", texture = "T_fx_smoke_sheet", scalars = { Cols = 4, Black = 0.05, Gain = 0.8, Mono = 1, Soft = 0 } },
  -- ALICE_Old's sprite textures (scripts/fx_family.lua IMAGES alice_*): a soft core glow, four flares (a 12-ray burst,
  -- a softer burst, a thin anamorphic streak, a lopsided ray burst), a spark streak and an 8 x 8 smoke flipbook.
  alice_glow = { parent = "M_OmFxSprite", texture = "T_fx_alice_glow", scalars = { Black = 0, Gain = 1.2, Halo = 1, Mono = 1 } },
  alice_flare_01 = { parent = "M_OmFxSprite", texture = "T_fx_alice_flare_01", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_flare_02 = { parent = "M_OmFxSprite", texture = "T_fx_alice_flare_02", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_flare_03 = { parent = "M_OmFxSprite", texture = "T_fx_alice_flare_03", scalars = { Black = 0.01, Gain = 1.8, Halo = 1, Mono = 1 } },
  alice_flare_08 = { parent = "M_OmFxSprite", texture = "T_fx_alice_flare_08", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_spark = { parent = "M_OmFxSprite", texture = "T_fx_alice_spark_streak", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_smoke = { parent = "M_OmFxSprite", texture = "T_fx_alice_smoke", scalars = { Blend = 1, Cols = 4, Black = 0.04, Gain = 0.7, Mono = 1, Soft = 0 } },
  -- Batch 168: the darkening disc (alpha-blended: a near-black particle colour lays a soft shadow under a bright
  -- effect so it reads on a sunny map; batch 171: on the round disc, the glow darkened only its centre), a 4 x 4 flame flipbook, a crisp four-point star and an 8 x 8 small flame loop.
  alice_dark = { parent = "M_OmFxSprite", texture = "T_fx_alice_round", scalars = { Black = 0.0, Gain = 2.5, Halo = 1, Mono = 1 } },
  alice_flame = { parent = "M_OmFxSprite", texture = "T_fx_alice_flame", scalars = { Blend = 1, Cols = 4, Black = 0.04, Gain = 1.2, Mono = 1 } },
  alice_star4 = { parent = "M_OmFxSprite", texture = "T_fx_alice_star4", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_flameloop = { parent = "M_OmFxSprite", texture = "T_fx_alice_flameloop", scalars = { Blend = 1, Cols = 4, Black = 0.04, Gain = 1.2, Mono = 1 } },
  -- Batch 169: ALICE's round shape (MI_Round_01), stretched into the slash line of NS_WG_Slash_Hitmark.
  alice_round = { parent = "M_OmFxSprite", texture = "T_fx_alice_round", scalars = { Black = 0.0, Gain = 1.0, Halo = 1, Mono = 1 } },
  -- Batch 170: ALICE's bubble cluster flipbook (MI_Bubble_002), 8 x 8 over each particle's life.
  alice_bubble = { parent = "M_OmFxSprite", texture = "T_fx_alice_bubble", scalars = { Blend = 1, Cols = 4, Black = 0.03, Gain = 1.3, Mono = 1 } },
  -- Batch 171: ALICE's healing cross and rising triple chevron, the symbols a buff sends up.
  alice_cross = { parent = "M_OmFxSprite", texture = "T_fx_alice_cross", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  alice_chevrons = { parent = "M_OmFxSprite", texture = "T_fx_alice_chevrons", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  -- Batch 175: the chevron pointing down, the symbol a slow sends falling.
  alice_chevrons_down = { parent = "M_OmFxSprite", texture = "T_fx_alice_chevrons_down", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  -- 2026-11-13 redesign (docs/plans/2026-11-13-vfx-design-method.md): procedural shapes (M_OmFxShape) that stay sharp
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
  fire = { parent = "M_OmFxSprite", texture = "T_fx_flame_sheet", scalars = { Blend = 1, Cols = 4, Black = 0.08, Gain = 1.0, Mono = 1 } },
}
