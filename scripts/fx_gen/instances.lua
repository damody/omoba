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
  alice_smoke = { parent = "M_OmFxSprite", texture = "T_fx_alice_smoke", scalars = { Cols = 8, Black = 0.04, Gain = 0.7, Mono = 1, Soft = 0 } },
  -- Batch 168: the darkening disc (alpha-blended: a near-black particle colour lays a soft shadow under a bright
  -- effect so it reads on a sunny map; batch 171: on the round disc, the glow darkened only its centre), a 4 x 4 flame flipbook, a crisp four-point star and an 8 x 8 small flame loop.
  alice_dark = { parent = "M_OmFxSprite", texture = "T_fx_alice_round", scalars = { Black = 0.0, Gain = 2.5, Halo = 1, Mono = 1 } },
  alice_flame = { parent = "M_OmFxSprite", texture = "T_fx_alice_flame", scalars = { Cols = 4, Black = 0.04, Gain = 1.2, Mono = 1 } },
  alice_star4 = { parent = "M_OmFxSprite", texture = "T_fx_alice_star4", scalars = { Black = 0.02, Gain = 1.4, Halo = 1, Mono = 1 } },
  alice_flameloop = { parent = "M_OmFxSprite", texture = "T_fx_alice_flameloop", scalars = { Cols = 8, Black = 0.04, Gain = 1.2, Mono = 1 } },
  -- Batch 169: ALICE's round shape (MI_Round_01), stretched into the slash line of NS_WG_Slash_Hitmark.
  alice_round = { parent = "M_OmFxSprite", texture = "T_fx_alice_round", scalars = { Black = 0.0, Gain = 1.0, Halo = 1, Mono = 1 } },
  -- Batch 170: ALICE's bubble cluster flipbook (MI_Bubble_002), 8 x 8 over each particle's life.
  alice_bubble = { parent = "M_OmFxSprite", texture = "T_fx_alice_bubble", scalars = { Cols = 8, Black = 0.03, Gain = 1.3, Mono = 1 } },
  -- Batch 171: ALICE's healing cross and rising triple chevron, the symbols a buff sends up.
  alice_cross = { parent = "M_OmFxSprite", texture = "T_fx_alice_cross", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  alice_chevrons = { parent = "M_OmFxSprite", texture = "T_fx_alice_chevrons", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
  -- Batch 175: the chevron pointing down, the symbol a slow sends falling.
  alice_chevrons_down = { parent = "M_OmFxSprite", texture = "T_fx_alice_chevrons_down", scalars = { Black = 0.02, Gain = 1.2, Halo = 1, Mono = 1 } },
}
