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
  -- Batch 12: every cast plays it under the skill's own look; dim and grey-blue so it never competes (fx_overlap_check).
  cast = { system = "NS_gen_cast", tint = { 0.32, 0.36, 0.45 } },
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
  -- delay (CueDelaySeconds): Honda's FlowHMR critical (Fh_Grok_Slash_Crit, impact 0.87, contact 1.13) lands about
  -- 0.1 s after the hit cue arrives (b28 frames: flash at the downswing's start, the spear down three frames later).
  a07r_crit = { system = "NS_gen_a07r_crit", tint = { 1.0, 0.3, 0.04 }, delay = 0.1 },
  b04w_fire_hit = { system = "NS_gen_b04w_fire_hit", tint = { 1.0, 0.32, 0.04 } },
  b06e_hit = { system = "NS_gen_b06e_hit", tint = { 1.0, 0.22, 0.03 } },
  b06e_flame_bolt = { system = "NS_gen_b06e_flame_bolt", tint = { 1.0, 0.3, 0.04 }, loop = true, face = true },
  a07t_cleave = { system = "NS_gen_heavy_hit", tint = { 1.0, 0.25, 0.06 } },
  a07w_shield = { system = "NS_gen_a07w_golden", tint = { 1.0, 0.78, 0.25 } },
  -- Batch 3: the rest of the default bot roster.
  a07d_glow = { system = "NS_gen_buff_aura", tint = { 1.0, 0.45, 0.1 } },
  a07t_eyes = { system = "NS_gen_a07t_strongest", tint = { 1.0, 0.12, 0.05 } },
  b29e_move_slow = { system = "NS_gen_slow", tint = { 0.35, 0.55, 1.0 } },
  a07e_slam = { system = "NS_gen_a07e_red_thunder", tint = { 1.0, 0.05, 0.03 } },
  c17d_heal = { system = "NS_gen_heal", tint = { 0.3, 1.0, 0.4 } },
  b04w_fire = { system = "NS_gen_b04w_flame", tint = { 1.0, 0.32, 0.04 }, loop = true, face = true },
  b04t_bullet = { system = "NS_gen_bullet", tint = { 1.0, 0.7, 0.25 }, loop = true, face = true },
  -- Batch 4: the roster's own casts, impacts and flights (c17w_chain, a tether, and b04t_gun_model, a weapon model, are not
  -- particle effects of this kind: left as they are).
  a07w_cast = { system = "NS_gen_a07w_unscathed", tint = { 1.0, 0.8, 0.3 } },
  a07d_cast = { system = "NS_gen_a07d_rouse", tint = { 1.0, 0.38, 0.06 } },
  b04e_impact = { system = "NS_gen_b04w_fire_hit", tint = { 1.0, 0.32, 0.04 } },
  -- Batch 5: built-in events and the built-in crowd control / shield (OmUnitActor SyncStatusCue fallbacks).
  fx_level_up = { system = "NS_gen_level_up", tint = { 1.0, 0.78, 0.25 } },
  fx_recall = { system = "NS_gen_recall", tint = { 0.25, 0.65, 1.0 } },
  fx_heal = { system = "NS_gen_heal", tint = { 0.3, 1.0, 0.4 } },
  fx_shield = { system = "NS_gen_guard", tint = { 0.55, 0.8, 1.0 } },
  fx_root = { system = "NS_gen_root", tint = { 0.4, 0.9, 0.35 } },
  fx_silence = { system = "NS_gen_silence", tint = { 0.65, 0.3, 1.0 } },
  fx_slow = { system = "NS_gen_slow", tint = { 0.35, 0.55, 1.0 } },
  move_slow = { system = "NS_gen_slow", tint = { 0.35, 0.55, 1.0 } },
  -- Batch 6: every projectile flight (OmNativeCombat::FlightCue; the Tint is replaced by the projectile style colour).
  fx_projectile = { system = "NS_gen_projectile", tint = { 1.0, 0.85, 0.45 } },
  -- Batch 7: projectile entities with no flight cue of their own (ranged attacks of heroes and creeps).
  fx_projectile_entity = { system = "NS_gen_projectile", tint = { 1.0, 0.55, 0.12 } },
  -- Batch 8: links between two units; the far end is the system's User.To (OmUnitActor CatalogCue).
  c17w_chain = { system = "NS_gen_chain", tint = { 1.0, 0.6, 0.85 } },
  runtime_tether = { system = "NS_gen_chain", tint = { 0.35, 0.55, 1.0 } },
  -- Batch 9: Oda Nobunaga (a25), crimson calamity and violet lightning: in-game review found the rule-mapped ones weak.
  -- Batch 9: every timed status on a hero with no look of its own (#8; OmUnitActor SyncStatusCue), and channelling (#17).
  -- Batch 13: champagne, not orange: the orange one clashed with a dozen fire / blade skills (fx_overlap_check).
  fx_buff_generic = { system = "NS_gen_aura_motes", tint = { 1.0, 0.88, 0.7 } },
  fx_channel = { system = "NS_gen_channel", tint = { 0.3, 1.0, 0.8 } },
  -- Batch 11: the ten spotlight heroes. Several kits carry their body on a cue named like audio (_vo, _sound, _voice)
  -- whose recipe is a faint sprite pop (fx_recipes/<hero>.lua). 大熊 W b26e_voice keeps its recipe: its red demon mask reads
  -- better than a pillar (the sweep's frames were taken too late to show it, batch 11).
  -- Batch 12 (fx_overlap_check): 大熊 X shockwave drew the same system as its thunder clap at the same moment.
  -- 德川 W: the net on each rooted enemy drew the same root ring as the built-in root (fx_root) on top of it.
  -- Batch 14 (preview of items with no live trigger): the new-moon sword's debuff fell back to the hero hash's orange.
  new_moon_debuff = { system = "NS_gen_debuff", tint = { 0.45, 0.2, 0.9 } },
  b26w_shockwave = { system = "NS_gen_nova_shards", tint = { 1.0, 0.35, 0.1 } },
  c03e_vo = { system = "NS_gen_nova_shards", tint = { 1.0, 0.55, 0.2 } },        -- 島津 W 震地斧
  -- Batch 13 (77 other heroes, fx_overlap_check): two looks that drew the same system at the same moment.
  c21t_flash = { system = "NS_gen_holy_strike", tint = { 0.75, 0.82, 1.0 } },     -- 宮本 R: same pillar as his E flash
  c18w_ride_fx = { system = "NS_gen_windrun", tint = { 0.75, 0.35, 1.0 } },       -- 小早川 ride: same motes as his aura
  c18d_aura_fx = { system = "NS_gen_aura_sigil", tint = { 0.75, 0.35, 1.0 } },   -- 小早川 aura: same motes as the generic buff
  -- Batch 13b: abilities whose own cues were sound-only or a faint halo (registry only, no script change).
  -- Batch 17 (preview of cues only special conditions fire): off-theme or faint in the photo.
  b03e_vajra = { system = "NS_gen_nova_shards", tint = { 1.0, 0.85, 0.3 } },       -- 齋藤朝信 W 金剛: a faint pulse
  b05w_arc = { system = "NS_gen_chain_bolt", tint = { 0.6, 0.75, 1.0 } },        -- 毛利 Q 連鎖雷: a nova at each jump read as nothing; a bold arc from one to the next
  -- Batch 25 (item attack segment, fx_overlap_check hue_clash): 蜻蛉切's mana burn drew the hash's orange on top of the
  -- generic orange crit of the same hit; it burns mana, so blue-violet.
  -- A13 服部半藏 (effects_hanzo.lua): indigo smoke and cold violet steel.
  a13t_smoke = { system = "NS_gen_a13t_smoke", tint = { 0.45, 0.35, 0.9 } },
  a13t_crit_dagger = { system = "NS_gen_a13t_slash", tint = { 0.55, 0.45, 1.0 } },
  a13t_vendetta_start = { system = "NS_gen_a13t_slash", tint = { 0.55, 0.45, 1.0 } },
  blink_dagger_start = { system = "NS_gen_a13w_poof", tint = { 0.5, 0.4, 1.0 } },
  blink_dagger_end = { system = "NS_gen_a13w_poof", tint = { 0.5, 0.4, 1.0 } },
  a13d_vendetta_crit = { system = "NS_gen_a13d_ambush", tint = { 0.55, 0.45, 1.0 } },
  a13r_forge_spirit_explode = { system = "NS_gen_a13r_iga_burst", tint = { 0.55, 0.4, 1.0 } },
  a13d_vendetta_start = { system = "NS_gen_a13d_shadow", tint = { 0.5, 0.4, 1.0 } },
  a13t_render_black = { system = "NS_gen_a13d_shadow", tint = { 0.5, 0.4, 1.0 } },
  -- B04 伊達政宗 (effects_date.lua): the one-eyed dragon's fire and the Tanegashima's black powder.
  b04w_path = { system = "NS_gen_b04w_dash", tint = { 1.0, 0.32, 0.04 } },
  b04e_blast = { system = "NS_gen_b04e_blaze", tint = { 1.0, 0.32, 0.04 } },
  b04t_shot = { system = "NS_gen_b04t_shot", tint = { 1.0, 0.6, 0.15 } },
  b04t_gun_model = { system = "NS_gen_b04t_matchlock", tint = { 1.0, 0.45, 0.1 } },
  -- C16 果心居士 (effects_kashin.lua): pale onibi souls, violet curses, the eight-gate array.
  c16w_spotlight = { system = "NS_gen_c16w_soul_sever", tint = { 0.3, 1.0, 0.9 } },
  c16e_curse_orb = { system = "NS_gen_c16e_curse_orb", tint = { 0.55, 0.2, 1.0 }, loop = true, face = true },
  c16e_ignite_debuff = { system = "NS_gen_c16e_curse", tint = { 0.55, 0.2, 1.0 } },
  c16r_spirit_glow = { system = "NS_gen_c16r_onibi", tint = { 0.3, 1.0, 0.9 } },
  c16r_spirit_hit_fx = { system = "NS_gen_c16r_soul_hit", tint = { 0.3, 1.0, 0.9 } },
  c16t_split_earth = { system = "NS_gen_c16t_eight_gates", tint = { 0.55, 0.2, 1.0 } },
  -- B01 雜賀孫市 (effects_saika.lua): black powder and amber muzzle fire.
  b01w_sniper_stance = { system = "NS_gen_b01w_sniper", tint = { 1.0, 0.75, 0.2 } },
  b01e_summon = { system = "NS_gen_b01e_muster", tint = { 1.0, 0.6, 0.2 } },
  b01r_hit = { system = "NS_gen_b01r_ball_hit", tint = { 1.0, 0.45, 0.08 } },
  b01t_flame_aura = { system = "NS_gen_b01t_three_ranks", tint = { 1.0, 0.35, 0.05 } },
  -- B06 真田幸村 (effects_sanada.lua): crimson fire and the six gold coins.
  b06w_rally_glow = { system = "NS_gen_b06w_rally", tint = { 1.0, 0.1, 0.05 } },
  b06r_guard_glow = { system = "NS_gen_b06r_mind_eye", tint = { 1.0, 0.75, 0.25 } },
  b06r_cooldown_tint = { system = "NS_gen_b06r_spent", tint = { 0.6, 0.1, 0.08 } },
  b06t_strafe = { system = "NS_gen_b06t_first_warrior", tint = { 1.0, 0.1, 0.05 } },
  b06t_hit_shake = { system = "NS_gen_b06t_cross_hit", tint = { 1.0, 0.1, 0.05 } },
  b06t_haste_glow = { system = "NS_gen_b06t_army_haste", tint = { 1.0, 0.1, 0.05 } },
  -- C17 阿市: sakura light, petals, the aurora (effects_oichi.lua).
  c17w_root_glow = { system = "NS_gen_c17w_light_bind", tint = { 1.0, 0.55, 0.8 } },
  c17w_guard_glow = { system = "NS_gen_c17w_guard", tint = { 1.0, 0.55, 0.8 } },
  c17w_break = { system = "NS_gen_c17w_break", tint = { 1.0, 0.55, 0.8 } },
  c17e_blessing_glow = { system = "NS_gen_c17e_blessing", tint = { 1.0, 0.55, 0.8 } },
  c17e_cast = { system = "NS_gen_c17e_bless_cast", tint = { 1.0, 0.55, 0.8 } },
  c17r_flash = { system = "NS_gen_c17r_flash", tint = { 1.0, 0.6, 0.85 } },
  c17t_aurora = { system = "NS_gen_c17t_aurora", tint = { 0.6, 1.0, 0.85 } },
  -- B08 淺井長政: one-stroke iai, cold blue fang waves (effects_asai.lua).
  b08w_fang = { system = "NS_gen_b08w_fang", tint = { 0.3, 0.55, 1.0 }, loop = true, face = true },
  b08d_fang = { system = "NS_gen_b08w_fang", tint = { 0.3, 0.55, 1.0 }, loop = true, face = true },
  b08t_sky_fang = { system = "NS_gen_b08t_sky_fang", tint = { 0.4, 0.5, 1.0 }, loop = true, face = true },
  b08_blade_glow = { system = "NS_gen_b08_iai_draw", tint = { 0.3, 0.55, 1.0 } },
  b08w_hit_sound = { system = "NS_gen_b08_cut_hit", tint = { 0.25, 0.55, 1.0 } },
  b08d_hit_sound = { system = "NS_gen_b08_cut_hit", tint = { 0.25, 0.55, 1.0 } },
  b08e_mana_burn = { system = "NS_gen_b08e_flash_cut", tint = { 0.3, 0.5, 1.0 } },
  b08r_soul_shield = { system = "NS_gen_b08r_soul", tint = { 0.3, 0.55, 1.0 } },
  b08r_soul_shield_burst = { system = "NS_gen_b08r_soul_burst", tint = { 0.3, 0.55, 1.0 } },
  b08d_afterimage = { system = "NS_gen_b08d_afterimage", tint = { 0.3, 0.55, 1.0 } },
  -- B29 村上義清: the great axe that breaks the earth (effects_murakami.lua).
  b29w_earthshock = { system = "NS_gen_b29w_earthshock", tint = { 1.0, 0.5, 0.15 } },
  b29e_slam = { system = "NS_gen_b29e_quake", tint = { 1.0, 0.5, 0.15 } },
  b29e_thunderclap = { system = "NS_gen_b29e_leap", tint = { 1.0, 0.5, 0.15 } },
  b29e_aura_glow = { system = "NS_gen_b29e_breaker", tint = { 1.0, 0.25, 0.08 } },
  b29e_armor_ring = { system = "NS_gen_b29e_armor_break", tint = { 0.9, 0.15, 0.1 } },
  b29r_morale_glow = { system = "NS_gen_b29r_morale", tint = { 1.0, 0.7, 0.15 } },
  b29t_strike_fall = { system = "NS_gen_b29t_rockfall", tint = { 1.0, 0.35, 0.1 } },
  -- A34 阿松: ice crystals, snow and cold mist (effects_omatsu.lua).
  a34w_frozen = { system = "NS_gen_a34w_ice_block", tint = { 0.5, 0.85, 1.0 } },
  a34w_bolt = { system = "NS_gen_a34w_frost_shard", tint = { 0.45, 0.8, 1.0 }, loop = true, face = true },
  a34w_cast = { system = "NS_gen_a34_frost_cast", tint = { 0.45, 0.8, 1.0 } },
  a34r_cast = { system = "NS_gen_a34_frost_cast", tint = { 0.45, 0.8, 1.0 } },
  a34t_refresher = { system = "NS_gen_a34_frost_cast", tint = { 0.5, 0.85, 1.0 } },
  a34e_iceberg = { system = "NS_gen_a34e_iceberg", tint = { 0.45, 0.8, 1.0 } },
  a34e_frost = { system = "NS_gen_a34_frostbite", tint = { 0.35, 0.75, 1.0 } },
  a34r_frost = { system = "NS_gen_a34_frostbite", tint = { 0.35, 0.75, 1.0 } },
  a34r_breath = { system = "NS_gen_a34r_breath", tint = { 0.55, 0.85, 1.0 }, loop = true, face = true },
  a34t_godray = { system = "NS_gen_a34t_rapid_cool", tint = { 0.5, 0.8, 1.0 } },
  a34t_debuff = { system = "NS_gen_a34t_brittle", tint = { 0.45, 0.35, 1.0 } },
  -- C15 玉子: arrows of starlight, the burst arrow's fire (effects_tamako.lua).
  c15w_frost_arrow = { system = "NS_gen_c15w_star_arrow", tint = { 1.0, 0.75, 0.3 }, loop = true, face = true },
  c15w_impact = { system = "NS_gen_c15w_star_impact", tint = { 1.0, 0.72, 0.3 } },
  c15e_burst_arrow = { system = "NS_gen_c15e_burst_launch", tint = { 1.0, 0.4, 0.06 } },
  c15e_fire = { system = "NS_gen_c15e_fire_patch", tint = { 1.0, 0.32, 0.04 } },
  c15t_arrow_glow = { system = "NS_gen_c15t_deadly_arrow", tint = { 1.0, 0.8, 0.35 } },
  c15t_arrow_attack = { system = "NS_gen_c15t_arrow_shot", tint = { 1.0, 0.85, 0.4 } },
  c15t_release = { system = "NS_gen_c15t_release", tint = { 1.0, 0.8, 0.35 } },
  -- A02 稻姬: scorpion venom and the wind (effects_inahime.lua).
  a02w_orb_projectile = { system = "NS_gen_a02w_venom_bow", tint = { 0.3, 1.0, 0.15 } },
  a02w_poison_glow = { system = "NS_gen_a02w_venom", tint = { 0.25, 1.0, 0.1 } },
  a02e_cast = { system = "NS_gen_a02e_wind_prayer", tint = { 0.3, 1.0, 0.45 } },
  a02e_bow_glow = { system = "NS_gen_a02e_wind", tint = { 0.3, 1.0, 0.45 } },
  a02t_windrun = { system = "NS_gen_a02t_meld", tint = { 0.55, 1.0, 0.75 } },
  -- B27 兒島貞興 鬼武者：赤紅烈焰、投斧 (effects_kojima.lua).
  b27w_armlet_glow = { system = "NS_gen_b27w_horse", tint = { 1.0, 0.35, 0.08 } },
  b27e_axe = { system = "NS_gen_b27e_axe", tint = { 1.0, 0.3, 0.08 }, loop = true, face = true },
  b27e_hit_sound = { system = "NS_gen_b27e_axe_hit", tint = { 1.0, 0.3, 0.08 } },
  b27r_b15w3_aura = { system = "NS_gen_b27r_oni", tint = { 1.0, 0.3, 0.08 } },
  b27r_model_grow = { system = "NS_gen_b27r_roar", tint = { 1.0, 0.3, 0.08 } },
  b27t_slam = { system = "NS_gen_b27t_slam", tint = { 1.0, 0.3, 0.08 } },
  b27t_screen_shake = { system = "NS_gen_b27t_rend", tint = { 1.0, 0.3, 0.08 } },
  -- A01 德川家康 天下人：神光金、網、雷霆刃、三河軍旗 (effects_tokugawa.lua).
  a01d_restore = { system = "NS_gen_a01d_restore", tint = { 1.0, 0.85, 0.45 } },
  a01w_holy_bolt = { system = "NS_gen_a01w_divine", tint = { 1.0, 0.85, 0.45 } },
  a01w_healing_ring = { system = "NS_gen_a01w_favour", tint = { 1.0, 0.85, 0.45 } },
  a01e_net_land = { system = "NS_gen_a01e_net_land", tint = { 1.0, 0.7, 0.3 } },
  a01e_net = { system = "NS_gen_a01e_bound", tint = { 1.0, 0.7, 0.3 } },
  a01r_lightning = { system = "NS_gen_a01r_strike", tint = { 0.4, 0.65, 1.0 } },
  a01r_thunder_sound = { system = "NS_gen_a01r_crackle", tint = { 0.4, 0.65, 1.0 } },
  a01r_vo = { system = "NS_gen_a01r_charge", tint = { 0.4, 0.65, 1.0 } },
  a01t_banner = { system = "NS_gen_a01t_banner", tint = { 1.0, 0.8, 0.35 } },
  a01t_ring = { system = "NS_gen_a01t_steadfast", tint = { 1.0, 0.8, 0.35 } },
  -- A03 石川數正 蠱術：蠱蟲、蜘蛛化、蟲群 (effects_ishikawa.lua).
  a03w_projectile = { system = "NS_gen_a03w_gu", tint = { 0.6, 1.0, 0.2 }, loop = true, face = true },
  a03w_poison_viper = { system = "NS_gen_a03w_infest", tint = { 0.6, 1.0, 0.2 } },
  a03w_tick_sound = { system = "NS_gen_a03w_sting", tint = { 0.6, 1.0, 0.2 } },
  a03e_spider_model = { system = "NS_gen_a03e_spider", tint = { 0.7, 0.4, 1.0 } },
  a03e_model_nian_creep = { system = "NS_gen_a03e_to_spider", tint = { 0.7, 0.4, 1.0 } },
  a03e_model_a03 = { system = "NS_gen_a03e_from_spider", tint = { 0.7, 0.4, 1.0 } },
  a03r_poison_viper = { system = "NS_gen_a03r_venom", tint = { 0.6, 1.0, 0.2 } },
  a03t_swarm = { system = "NS_gen_a03t_swarm", tint = { 0.7, 0.5, 1.0 }, loop = true, face = true },
  a03t_swarm_hit_sound = { system = "NS_gen_a03t_devour", tint = { 0.7, 0.5, 1.0 } },
  -- A04 竹中重治 陰陽師：水式神、冰道、霜盾、吹雪 (effects_takenaka.lua).
  a04w_ambient = { system = "NS_gen_a04w_spirit", tint = { 0.3, 0.7, 1.0 } },
  a04w_wing_sound = { system = "NS_gen_a04w_summon", tint = { 0.3, 0.7, 1.0 } },
  a04w_owner_spell_hint = { system = "NS_gen_a04w_seal", tint = { 0.3, 0.7, 1.0 } },
  a04e_ice_path = { system = "NS_gen_a04e_ice_path", tint = { 0.5, 0.85, 1.0 } },
  a04e_frozen = { system = "NS_gen_a34w_ice_block", tint = { 0.5, 0.85, 1.0 } },
  a04r_shield_glow = { system = "NS_gen_a04r_frost_shield", tint = { 0.5, 0.85, 1.0 } },
  a04r_crystal_nova = { system = "NS_gen_a04r_crystal_nova", tint = { 0.5, 0.85, 1.0 } },
  a04d_frost_glow = { system = "NS_gen_a04d_chill", tint = { 0.5, 0.85, 1.0 } },
  a04t_frost_status = { system = "NS_gen_a04t_snowed", tint = { 0.6, 0.9, 1.0 } },
  a04t_wind = { system = "NS_gen_a04t_call", tint = { 0.6, 0.9, 1.0 } },
  a04t_snow_field = { system = "NS_gen_a04t_snow_field", tint = { 0.6, 0.9, 1.0 } },
  a04t_explosion = { system = "NS_gen_a04t_gust", tint = { 0.6, 0.9, 1.0 } },
  -- A05 酒井忠次 四天王之首：血紅、三河金、反擊烈焰、假死、誓伐 (effects_sakai.lua).
  a05w_red_aura = { system = "NS_gen_a05w_might", tint = { 1.0, 0.2, 0.1 } },
  a05w_crit_sound = { system = "NS_gen_a05w_blow", tint = { 1.0, 0.2, 0.1 } },
  a05e_strafe_glow = { system = "NS_gen_a05e_courage", tint = { 1.0, 0.7, 0.2 } },
  a05r_flames = { system = "NS_gen_a05r_counter", tint = { 1.0, 0.4, 0.08 } },
  a05d_die_gesture = { system = "NS_gen_a05d_feign", tint = { 0.85, 0.9, 1.0 } },
  a05t_aura = { system = "NS_gen_a05t_oath", tint = { 1.0, 0.2, 0.15 } },
  -- A06 井伊直政 赤備え：赤鬼、赤流星、怒焰、赤炎之怒 (effects_ii.lua).
  a06w_red_greevil_glow = { system = "NS_gen_a06w_oni", tint = { 1.0, 0.3, 0.08 } },
  a06e_meteor = { system = "NS_gen_a06e_meteor", tint = { 1.0, 0.35, 0.08 }, loop = true, face = true },
  a06e_explosion = { system = "NS_gen_a06e_impact", tint = { 1.0, 0.35, 0.08 } },
  a06d_breathe_fire = { system = "NS_gen_a06d_breath", tint = { 1.0, 0.35, 0.08 }, loop = true, face = true },
  a06t_cast_sound = { system = "NS_gen_a06t_ignite", tint = { 1.0, 0.35, 0.08 } },
  a06t_hit_sound = { system = "NS_gen_a06t_flare", tint = { 1.0, 0.35, 0.08 } },
  -- A08 榊原康政 四天王：碎顱、怒嗥、剛毅大將 (effects_sakakibara.lua).
  a08w_impact_sound = { system = "NS_gen_a08w_crush", tint = { 0.6, 0.8, 1.0 } },
  a08e_roar = { system = "NS_gen_a08e_roar", tint = { 1.0, 0.9, 0.6 } },
  a08t_vo = { system = "NS_gen_a08t_guard", tint = { 0.6, 0.8, 1.0 } },
  -- A09 蜂須賀正勝 林：樹鬼、木化、林脈、深邃節觸 (effects_hachisuka.lua).
  a09w_grow_sound = { system = "NS_gen_a09w_sprout", tint = { 0.4, 1.0, 0.3 } },
  a09t_ward_sound = { system = "NS_gen_a09w_sprout", tint = { 0.4, 1.0, 0.3 } },
  a09w_poison_burst = { system = "NS_gen_a09w_spores", tint = { 0.6, 1.0, 0.2 } },
  a09e_hex = { system = "NS_gen_a09e_hex", tint = { 0.4, 1.0, 0.3 } },
  a09e_treant_model = { system = "NS_gen_a09e_sapling", tint = { 0.4, 1.0, 0.3 } },
  a09r_glow = { system = "NS_gen_a09r_sap", tint = { 0.4, 1.0, 0.3 } },
  a09r_spring = { system = "NS_gen_a09r_pulse", tint = { 0.4, 1.0, 0.3 } },
  a09t_poison_burst = { system = "NS_gen_a09t_venom_hit", tint = { 0.7, 1.0, 0.4 } },
  a09t_poison_debuff = { system = "NS_gen_a09t_venom", tint = { 0.7, 1.0, 0.4 } },
  -- A10 平手政秀 dedicated (effects_hirate.lua).
  a10d_blink_start = { system = "NS_gen_a10d_blink_out", tint = { 0.55, 0.4, 1.0 } },
  a10d_blink_end = { system = "NS_gen_a10d_blink_in", tint = { 0.55, 0.4, 1.0 } },
  a10w_freeze_animation = { system = "NS_gen_a10w_phase_cast", tint = { 1.0, 0.8, 0.35 } },
  a10w_gold_statue = { system = "NS_gen_a10w_statue", tint = { 1.0, 0.8, 0.35 }, loop = true, face = true },
  a10e_sword_wave = { system = "NS_gen_a10e_sword_wave", tint = { 1.0, 0.9, 0.55 }, loop = true, face = true },
  a10e_hit_burst = { system = "NS_gen_a10e_hit_burst", tint = { 1.0, 0.9, 0.55 } },
  a10r_fade_bolt = { system = "NS_gen_a10r_swap", tint = { 0.55, 0.4, 1.0 } },
  a10t_quake_particles = { system = "NS_gen_a10t_quake", tint = { 1.0, 0.55, 0.15 } },
  -- A11 齋藤道三 dedicated (effects_saito.lua).
  a11w_vortex = { system = "NS_gen_a11w_vortex", tint = { 0.6, 1.0, 0.4 } },
  a11e_rope = { system = "NS_gen_a11e_gaze", tint = { 0.75, 0.45, 1.0 } },
  a11e_fatal_bonds_sound = { system = "NS_gen_a11e_bind", tint = { 0.6, 1.0, 0.4 } },
  a11e_rope_flames = { system = "NS_gen_a11e_spellbound", tint = { 0.75, 0.45, 1.0 }, loop = true, face = true },
  a11t3 = { system = "NS_gen_a11t_aura", tint = { 0.6, 1.0, 0.4 }, loop = true, face = true },
  a11t2 = { system = "NS_gen_a11t_venom", tint = { 0.6, 1.0, 0.4 }, loop = true, face = true },
  a11t5b = { system = "NS_gen_a11t_bite", tint = { 0.6, 1.0, 0.4 } },
  -- A12 大谷吉繼 dedicated (effects_otani.lua).
  a12w_glow = { system = "NS_gen_a12w_flash", tint = { 0.4, 1.0, 0.85 } },
  a12w_hide_ring = { system = "NS_gen_a12w_pull", tint = { 0.4, 1.0, 0.85 } },
  a12w_burst = { system = "NS_gen_a12w_hit", tint = { 0.4, 1.0, 0.85 } },
  a12d_stack = { system = "NS_gen_a12d_stack", tint = { 0.4, 1.0, 0.85 } },
  a12d_ready = { system = "NS_gen_a12d_ready", tint = { 0.4, 1.0, 0.85 } },
  a12e_vo = { system = "NS_gen_a12e_cast", tint = { 0.4, 1.0, 0.85 } },
  a12e_heal_number = { system = "NS_gen_a12e_heal_glint", tint = { 0.4, 1.0, 0.45 } },
  a12e_mana_number = { system = "NS_gen_a12e_mana_glint", tint = { 0.3, 0.55, 1.0 } },
  a12r_burst = { system = "NS_gen_a12r_awe", tint = { 0.4, 1.0, 0.85 } },
  a12r_vortex = { system = "NS_gen_a12r_daze", tint = { 0.4, 1.0, 0.85 }, loop = true, face = true },
  a12f_arrow = { system = "NS_gen_a12f_arrow", tint = { 0.4, 1.0, 0.85 }, loop = true, face = true },
  a12f_hit = { system = "NS_gen_a12f_hit", tint = { 0.4, 1.0, 0.85 } },
  a12f_streak = { system = "NS_gen_a12f_release", tint = { 0.4, 1.0, 0.85 } },
  a12t_cast = { system = "NS_gen_a12t_cast", tint = { 0.4, 1.0, 0.85 } },
  a12t_aura = { system = "NS_gen_a12t_aura", tint = { 0.4, 1.0, 0.85 }, loop = true, face = true },
  -- A14 前田利家 dedicated (effects_maeda.lua).
  a14w_spear_cast = { system = "NS_gen_a14w_thrust", tint = { 1.0, 0.45, 0.2 } },
  a14w_impact = { system = "NS_gen_a14w_impact", tint = { 1.0, 0.45, 0.2 } },
  a14e_hit = { system = "NS_gen_a14e_hit", tint = { 1.0, 0.8, 0.35 } },
  a14e_blink_sparkles = { system = "NS_gen_a14e_vanish", tint = { 1.0, 0.6, 0.25 } },
  a14e_arrive = { system = "NS_gen_a14e_arrive", tint = { 1.0, 0.6, 0.25 } },
  a14r_stack_hit = { system = "NS_gen_a14r_stack", tint = { 1.0, 0.45, 0.2 } },
  a14t_vo = { system = "NS_gen_a14t_cast", tint = { 1.0, 0.85, 0.5 } },
  a14t_lightning = { system = "NS_gen_a14t_fury", tint = { 1.0, 0.85, 0.5 }, loop = true, face = true },
  -- A15 寧寧 dedicated (effects_nene.lua).
  a15d_vendetta_start = { system = "NS_gen_a15d_shadow", tint = { 0.55, 0.5, 1.0 }, loop = true, face = true },
  a15d_vendetta_crit = { system = "NS_gen_a15d_ambush", tint = { 0.55, 0.5, 1.0 } },
  a15e_moonfall = { system = "NS_gen_a15e_moonbeam", tint = { 0.6, 0.75, 1.0 } },
  a15r_glaive = { system = "NS_gen_a15r_shuriken", tint = { 0.6, 0.75, 1.0 }, loop = true, face = true },
  a15t_split_arrow = { system = "NS_gen_a15r_shuriken", tint = { 0.6, 0.75, 1.0 }, loop = true, face = true },
  a15t_split_hit_sound = { system = "NS_gen_a15t_hit", tint = { 0.6, 0.75, 1.0 } },
  a15t_glow = { system = "NS_gen_a15t_moon", tint = { 0.6, 0.75, 1.0 }, loop = true, face = true },
  a15t_lifesteal = { system = "NS_gen_a15t_drain", tint = { 1.0, 0.3, 0.5 } },
  -- A16 鳥居元忠 dedicated (effects_torii.lua).
  a16w_glow = { system = "NS_gen_a16w_blood", tint = { 1.0, 0.15, 0.15 }, loop = true, face = true },
  a16w_hit_sound = { system = "NS_gen_a16w_grasp", tint = { 1.0, 0.15, 0.15 } },
  a16e_vo = { system = "NS_gen_a16e_cast", tint = { 1.0, 0.15, 0.15 } },
  a16e_status_effect = { system = "NS_gen_a16e_ward", tint = { 1.0, 0.15, 0.15 }, loop = true, face = true },
  a16e_link_aura = { system = "NS_gen_a16e_link", tint = { 1.0, 0.15, 0.15 }, loop = true, face = true },
  a16t_crack_buildup = { system = "NS_gen_a16t_buildup", tint = { 1.0, 0.15, 0.15 } },
  a16t_split_earth_sound = { system = "NS_gen_a16t_burst", tint = { 1.0, 0.15, 0.15 } },
  -- A17 佐佐成政 dedicated (effects_sassa.lua).
  a17w_launch = { system = "NS_gen_a17w_launch", tint = { 1.0, 0.55, 0.2 } },
  a17w_shrapnel_field = { system = "NS_gen_a17w_field", tint = { 1.0, 0.55, 0.2 }, loop = true, face = true },
  a17e_cast_sound = { system = "NS_gen_a17e_cast", tint = { 1.0, 0.7, 0.3 } },
  a17t_cannon_glow = { system = "NS_gen_a17t_cannon", tint = { 1.0, 0.55, 0.2 }, loop = true, face = true },
  a17t_explosion = { system = "NS_gen_a17t_blast", tint = { 1.0, 0.55, 0.2 } },
  -- A18 稻葉一鐵 dedicated (effects_inaba.lua).
  a18w_link = { system = "NS_gen_a18w_drain", tint = { 1.0, 0.2, 0.2 } },
  a18r_crit_gesture = { system = "NS_gen_a18r_crit", tint = { 0.7, 0.8, 1.0 } },
  a18r_shield_glow = { system = "NS_gen_a18r_shield", tint = { 0.7, 0.8, 1.0 }, loop = true, face = true },
  a18t_wave = { system = "NS_gen_a18t_wave", tint = { 0.7, 0.8, 1.0 } },
  -- A19 黑田孝高 dedicated (effects_kuroda.lua).
  a19w_fire_field = { system = "NS_gen_a19w_field", tint = { 1.0, 0.5, 0.15 } },
  a19w_burn_glow = { system = "NS_gen_a19_burn", tint = { 1.0, 0.5, 0.15 }, loop = true, face = true },
  a19e_burn_glow = { system = "NS_gen_a19_burn", tint = { 1.0, 0.5, 0.15 }, loop = true, face = true },
  a19e_fire_bolt = { system = "NS_gen_a19e_bolt", tint = { 1.0, 0.5, 0.15 }, loop = true, face = true },
  a19t_fire_walls = { system = "NS_gen_a19t_walls", tint = { 1.0, 0.5, 0.15 }, loop = true, face = true },
  -- A20 九鬼嘉隆 dedicated (effects_kuki.lua).
  a20w_waters = { system = "NS_gen_a20w_waters", tint = { 0.3, 0.8, 1.0 }, loop = true, face = true },
  a20w_vendetta_start = { system = "NS_gen_a20w_wet", tint = { 0.3, 0.8, 1.0 }, loop = true, face = true },
  a20e_burst = { system = "NS_gen_a20e_burst", tint = { 0.3, 0.8, 1.0 } },
  a20r_wave = { system = "NS_gen_a20r_wave", tint = { 0.3, 0.8, 1.0 }, loop = true, face = true },
  a20t_tidehunter_model = { system = "NS_gen_a20t_daimyo", tint = { 0.3, 0.8, 1.0 }, loop = true, face = true },
  -- A21 瑞龍院日秀 dedicated (effects_zuiryuin.lua).
  a21d_mana_burn_number = { system = "NS_gen_a21d_steal", tint = { 0.3, 0.55, 1.0 } },
  a21w_attack_projectile = { system = "NS_gen_a21w_half_blade", tint = { 1.0, 0.5, 0.7 }, loop = true, face = true },
  a21e_burst = { system = "NS_gen_a21e_press", tint = { 0.3, 0.55, 1.0 } },
  a21r_pearl = { system = "NS_gen_a21r_pearl", tint = { 1.0, 0.5, 0.7 }, loop = true, face = true },
  a21r_natures_attendants = { system = "NS_gen_a21r_regen", tint = { 1.0, 0.5, 0.7 }, loop = true, face = true },
  a21t_overhead = { system = "NS_gen_a21t_deceived", tint = { 0.7, 0.4, 1.0 }, loop = true, face = true },
  a21t_sad_bone = { system = "NS_gen_a21t_cast", tint = { 0.7, 0.4, 1.0 } },
  -- A22 仙石秀久 dedicated (effects_sengoku.lua).
  a22w_blade_fury = { system = "NS_gen_a22w_whirl", tint = { 1.0, 0.25, 0.1 }, loop = true, face = true },
  a22w_impact_sound = { system = "NS_gen_a22w_cut", tint = { 1.0, 0.25, 0.1 } },
  a22e_bolt = { system = "NS_gen_a22e_bolt", tint = { 1.0, 0.25, 0.1 }, loop = true, face = true },
  a22e_burning = { system = "NS_gen_a22_smoulder", tint = { 1.0, 0.25, 0.1 }, loop = true, face = true },
  a22r_glow = { system = "NS_gen_a22_smoulder", tint = { 1.0, 0.25, 0.1 }, loop = true, face = true },
  a22t_fire = { system = "NS_gen_a22t_torment", tint = { 1.0, 0.25, 0.1 }, loop = true, face = true },
  -- A23 宇喜多秀家 dedicated (effects_ukita.lua).
  a23w_inject = { system = "NS_gen_a23w_inject", tint = { 1.0, 0.15, 0.45 } },
  a23w_burst = { system = "NS_gen_a23w_burst", tint = { 1.0, 0.15, 0.45 } },
  a23e_chain = { system = "NS_gen_a23e_chain", tint = { 1.0, 0.15, 0.45 }, loop = true, face = true },
  a23e_ward = { system = "NS_gen_a23e_ward", tint = { 1.0, 0.15, 0.45 }, loop = true, face = true },
  a23e_chain_break = { system = "NS_gen_a23e_break", tint = { 1.0, 0.15, 0.45 } },
  a23r_meteor_rain = { system = "NS_gen_a23r_meteors", tint = { 0.25, 1.0, 0.75 } },
  a23r_burn_fx = { system = "NS_gen_a23r_burn", tint = { 0.25, 1.0, 0.75 }, loop = true, face = true },
  a23t_cast = { system = "NS_gen_a23t_cast", tint = { 0.6, 0.8, 1.0 } },
  a23t_burn_fx = { system = "NS_gen_a23t_yomi", tint = { 0.6, 0.8, 1.0 }, loop = true, face = true },
  -- A24 佐久間盛政 dedicated (effects_sakuma.lua).
  a24d_shield_glow = { system = "NS_gen_a24d_shield", tint = { 1.0, 0.1, 0.05 } },
  a24_blood_spray = { system = "NS_gen_a24_blood_spray", tint = { 1.0, 0.1, 0.05 } },
  a24w_cast = { system = "NS_gen_a24w_cast", tint = { 1.0, 0.1, 0.05 } },
  a24w_blood_shot = { system = "NS_gen_a24w_shot", tint = { 1.0, 0.1, 0.05 }, loop = true, face = true },
  a24w_impact = { system = "NS_gen_a24w_impact", tint = { 1.0, 0.1, 0.05 } },
  a24e_blade_glow = { system = "NS_gen_a24e_blade", tint = { 1.0, 0.1, 0.05 } },
  a24e_cast = { system = "NS_gen_a24e_strike", tint = { 1.0, 0.1, 0.05 } },
  a24r_cast = { system = "NS_gen_a24r_cast", tint = { 1.0, 0.1, 0.05 } },
  a24r_aura = { system = "NS_gen_a24r_aura", tint = { 1.0, 0.1, 0.05 }, loop = true, face = true },
  a24t_slam = { system = "NS_gen_a24t_slam", tint = { 1.0, 0.1, 0.05 } },
  a24t_aura = { system = "NS_gen_a24t_aura", tint = { 1.0, 0.1, 0.05 }, loop = true, face = true },
  -- A25 織田信長 dedicated (effects_nobunaga.lua).
  a25w_cast = { system = "NS_gen_a25w_cast", tint = { 0.75, 0.6, 1.0 } },
  a25w_bolt = { system = "NS_gen_a25w_bolt", tint = { 0.75, 0.6, 1.0 }, loop = true, face = true },
  a25w_hit = { system = "NS_gen_a25w_hit", tint = { 0.75, 0.6, 1.0 } },
  a25e_spikes = { system = "NS_gen_a25e_thorns", tint = { 1.0, 0.1, 0.15 } },
  a25r_crit_sound = { system = "NS_gen_a25r_crit", tint = { 1.0, 0.1, 0.15 } },
  a25t_model_scale = { system = "NS_gen_a25t_cast", tint = { 1.0, 0.1, 0.15 } },
  a25t_victory_spin = { system = "NS_gen_a25t_barrier", tint = { 1.0, 0.1, 0.15 }, loop = true, face = true },
  a25t_tornado = { system = "NS_gen_a25t_tornado", tint = { 1.0, 0.1, 0.15 }, loop = true, face = true },
  a25t_small_tornado = { system = "NS_gen_a25t_small_tornado", tint = { 1.0, 0.1, 0.15 } },
  a25d_press_cast = { system = "NS_gen_a25d_tenka", tint = { 1.0, 0.75, 0.3 } },
  -- A26 濃姬 dedicated (effects_nohime.lua).
  a26w_flak_sound = { system = "NS_gen_a26w_flak", tint = { 1.0, 0.35, 0.3 } },
  a26w_hit_explosion = { system = "NS_gen_a26w_hit", tint = { 1.0, 0.35, 0.3 } },
  a26e_rocket_sound = { system = "NS_gen_a26e_kick", tint = { 1.0, 0.35, 0.3 } },
  a26e_smoke = { system = "NS_gen_a26e_smoke", tint = { 1.0, 0.35, 0.3 } },
  a26r_crit_gesture = { system = "NS_gen_a26r_crit", tint = { 0.9, 0.35, 1.0 } },
  a26t_bomb_arcana = { system = "NS_gen_a26t_bomb", tint = { 1.0, 0.35, 0.3 }, loop = true, face = true },
  a26t_small_bomb = { system = "NS_gen_a26t_small_bomb", tint = { 1.0, 0.35, 0.3 }, loop = true, face = true },
  a26t_big_explosion = { system = "NS_gen_a26t_big_boom", tint = { 1.0, 0.35, 0.3 } },
  a26t_small_explosion = { system = "NS_gen_a26t_small_boom", tint = { 1.0, 0.35, 0.3 } },
  a26t_overhead_bomb = { system = "NS_gen_a26t_ready", tint = { 1.0, 0.35, 0.3 }, loop = true, face = true },
  -- A27 柴田勝家 dedicated (effects_shibata.lua).
  a27ee_gold_shine = { system = "NS_gen_a27e_banner", tint = { 1.0, 0.75, 0.3 }, loop = true, face = true },
  a27r_crit_sound = { system = "NS_gen_a27r_cleave", tint = { 1.0, 0.55, 0.25 } },
  a27d_hammer = { system = "NS_gen_a27d_hammer", tint = { 1.0, 0.55, 0.25 }, loop = true, face = true },
  a27d_impact = { system = "NS_gen_a27d_impact", tint = { 1.0, 0.55, 0.25 } },
  a27t_aura = { system = "NS_gen_a27t_oni", tint = { 1.0, 0.15, 0.4 }, loop = true, face = true },
  nyx_mana_burn_flames = { system = "NS_gen_b04w_fire_hit", tint = { 0.35, 0.4, 1.0 } },
}
