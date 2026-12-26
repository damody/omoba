-- Which cue plays which generated system (scripts/fx_gen/effects.lua). fx_family.lua --ini writes these rows into
-- CueOverrides in place of the cue's recipe. The systems scale themselves (User.Scale, scripts/fx_gen/lib.lua), so the
-- rows carry no EffectScale. tint is the Tint user parameter;
-- give one always: the runtime sets Tint to white when the row has none.
-- loop (bFxLoop): a looping system on something that moves (a flight), kept until it is gone; face (bFxFaceMotion):
-- turned toward that motion. Statuses need neither: SyncStatusCue keeps them until the status ends.
-- fx_attack, fx_hit, fx_impact_ring and fx_death are built-in events: OmNativeCombat::EventCue plays them only when the
-- row names an Effect (docs/character_pipeline/vfx-generator-pipeline.md).
local GOLD = { 1.0, 0.75, 0.15 }
return {
  -- Batch 12: every cast plays it under the skill's own look; dim and grey-blue so it never competes (fx_overlap_check).
  cast = { system = "NS_gen_cast", tint = { 0.32, 0.36, 0.45 } },
  -- batch116-118 (patrol 2026-11-20): the shared cast in the hero's hue, hue only. Same system, so the shape, the
  -- timing and the white-hot core stay; the hero colour and the default grey-blue are both taken to the default's
  -- luminance (Rec. 709 Y 0.358), blended, and taken back to it, so the brightness stays too. acceptance-b117 rules:
  -- 60 % of the hero's main colour (bright gold/white accepted as only a little warmer); a main colour near the
  -- default (hue 165-245 deg, cyan to sky blue) uses the hero's second colour, or keeps the default when it has none.
  -- Heroes with their own cast_<code> system below keep it. scripts tint118.py, batch118.
  -- batch119 (acceptance-b118): a blend greyer than the default (HSV saturation < 0.2) counts as near it too: 瑞龍院 uses
  -- the lotus pink; 榊原 (warm-white roar, the other colours steel blue / silver / a little heal green) keeps the default.
  cast_a01 = { system = "NS_gen_cast", tint = { 0.413, 0.352, 0.257 } }, -- 德川家康: GOLD 60%
  cast_a03 = { system = "NS_gen_cast", tint = { 0.276, 0.397, 0.212 } }, -- 石川數正: VENOM 60%
  cast_a05 = { system = "NS_gen_cast", tint = { 0.582, 0.306, 0.212 } }, -- 酒井忠次: FIRE 60%（b117 通過）
  cast_a06 = { system = "NS_gen_cast", tint = { 0.778, 0.248, 0.208 } }, -- 井伊直政: SCARLET 60%
  cast_a08 = { system = "NS_gen_cast", tint = { 0.32, 0.36, 0.45 } }, -- 榊原康政: 預設灰藍（batch119: ROAR 混合後比預設還灰，其他顏色都接近預設）
  cast_a09 = { system = "NS_gen_cast", tint = { 0.207, 0.415, 0.236 } }, -- 蜂須賀正勝: LEAF 60%（b117 通過）
  cast_a10 = { system = "NS_gen_cast", tint = { 0.366, 0.311, 0.8 } }, -- 平手政秀: INDIGO 60%
  cast_a11 = { system = "NS_gen_cast", tint = { 0.221, 0.412, 0.231 } }, -- 齋藤道三: VENOM 60%
  cast_a12 = { system = "NS_gen_cast", tint = { 0.21, 0.411, 0.272 } }, -- 大谷吉繼: HEAL 60%（第二色）
  cast_a13 = { system = "NS_gen_cast", tint = { 0.36, 0.328, 0.644 } }, -- 服部半藏: STEEL 60%
  cast_a14 = { system = "NS_gen_cast", tint = { 0.604, 0.297, 0.239 } }, -- 前田利家: VERM 60%
  cast_a15 = { system = "NS_gen_cast", tint = { 0.357, 0.324, 0.703 } }, -- 寧寧: SHADE 60%（第二色）
  cast_a16 = { system = "NS_gen_cast", tint = { 0.869, 0.215, 0.266 } }, -- 鳥居元忠: BLOOD 60%
  cast_a17 = { system = "NS_gen_cast", tint = { 0.536, 0.319, 0.224 } }, -- 佐佐成政: FIRE 60%
  cast_a18 = { system = "NS_gen_cast", tint = { 0.535, 0.318, 0.231 } }, -- 稻葉一鐵: EMBER 60%（第二色）
  cast_a19 = { system = "NS_gen_cast", tint = { 0.558, 0.313, 0.218 } }, -- 黑田孝高: FIRE 60%
  cast_a21 = { system = "NS_gen_cast", tint = { 0.492, 0.312, 0.418 } }, -- 瑞龍院日秀: LOTUS 60%（第二色；batch119: PEARL 混合後比預設還灰）
  cast_a22 = { system = "NS_gen_cast", tint = { 0.771, 0.247, 0.237 } }, -- 仙石秀久: HEART 60%（b117 通過）
  cast_a23 = { system = "NS_gen_cast", tint = { 0.769, 0.224, 0.474 } }, -- 宇喜多秀家: CURSE 60%
  cast_a24 = { system = "NS_gen_cast", tint = { 0.931, 0.201, 0.223 } }, -- 佐久間盛政: SCARLET 60%
  cast_a25 = { system = "NS_gen_cast", tint = { 0.906, 0.204, 0.27 } }, -- 織田信長: CRIMSON 60%
  cast_a26 = { system = "NS_gen_cast", tint = { 0.625, 0.286, 0.286 } }, -- 濃姬: BLAST 60%
  cast_a27 = { system = "NS_gen_cast", tint = { 0.414, 0.353, 0.246 } }, -- 柴田勝家: GOLD 60%
  cast_a28 = { system = "NS_gen_cast", tint = { 0.404, 0.356, 0.244 } }, -- 羽柴秀吉: SUN 60%
  cast_a29 = { system = "NS_gen_cast", tint = { 0.202, 0.417, 0.233 } }, -- 石田三成: POISON 60%
  cast_a30 = { system = "NS_gen_cast", tint = { 0.432, 0.343, 0.284 } }, -- 丹羽長秀: EARTH 60%（第二色）
  cast_a31 = { system = "NS_gen_cast", tint = { 0.587, 0.278, 0.475 } }, -- 森蘭丸: PINK 70%（b117 通過）
  cast_a32 = { system = "NS_gen_cast", tint = { 0.439, 0.3, 0.698 } }, -- 瀧川一益: SPIRIT 60%（b116 通過）
  cast_a33 = { system = "NS_gen_cast", tint = { 0.47, 0.281, 0.795 } }, -- 本多正信: GHOST 60%
  cast_a35 = { system = "NS_gen_cast", tint = { 0.581, 0.306, 0.22 } }, -- 島左近: FIRE 60%
  cast_a36 = { system = "NS_gen_cast", tint = { 0.251, 0.39, 0.356 } }, -- 前野長康: SHADOW 60%
  cast_b02 = { system = "NS_gen_cast", tint = { 0.392, 0.327, 0.566 } }, -- 風魔小太郎: SHADOW 60%
  cast_b03 = { system = "NS_gen_cast", tint = { 0.411, 0.354, 0.243 } }, -- 齋藤朝信: GOLD 60%
  cast_b05 = { system = "NS_gen_cast", tint = { 0.411, 0.354, 0.243 } }, -- 毛利元就: GOLD 60%（第二色）
  cast_b07 = { system = "NS_gen_cast", tint = { 0.389, 0.357, 0.277 } }, -- 足利義昭: MOON 60%（第二色）
  cast_b09 = { system = "NS_gen_cast", tint = { 0.199, 0.407, 0.342 } }, -- 真田昌幸: JADE 60%
  cast_b10 = { system = "NS_gen_cast", tint = { 0.364, 0.33, 0.619 } }, -- 三好長慶: GHOST 60%
  cast_b11 = { system = "NS_gen_cast", tint = { 0.51, 0.306, 0.43 } }, -- 菊姬: SAKURA 60%
  cast_b12 = { system = "NS_gen_cast", tint = { 0.199, 0.407, 0.342 } }, -- 山本勘助: JADE 60%
  cast_b13 = { system = "NS_gen_cast", tint = { 0.417, 0.312, 0.637 } }, -- 百地三太夫: SMOKE 60%
  cast_b14 = { system = "NS_gen_cast", tint = { 0.836, 0.226, 0.262 } }, -- 片倉景綱: BLOOD 60%（第二色）
  cast_b15 = { system = "NS_gen_cast", tint = { 0.536, 0.319, 0.224 } }, -- 今川義元: FLAME 60%（第二色）
  cast_b16 = { system = "NS_gen_cast", tint = { 0.417, 0.314, 0.622 } }, -- 望月千代女: MOON 60%
  cast_b17 = { system = "NS_gen_cast", tint = { 0.221, 0.412, 0.231 } }, -- 霧隱才藏: POISON 60%（第二色）
  cast_b18 = { system = "NS_gen_cast", tint = { 0.445, 0.342, 0.259 } }, -- 小井姬: EARTH 60%
  cast_b19 = { system = "NS_gen_cast", tint = { 0.381, 0.358, 0.287 } }, -- 宇佐美定滿: MOON 60%（第二色）
  cast_b20 = { system = "NS_gen_cast", tint = { 0.736, 0.257, 0.248 } }, -- 山縣昌景: RED 60%
  cast_b21 = { system = "NS_gen_cast", tint = { 0.772, 0.243, 0.279 } }, -- 馬場信房: INTENT 60%（第二色）
  cast_b22 = { system = "NS_gen_cast", tint = { 0.231, 0.401, 0.303 } }, -- 太原雪齋: LEAF 60%
  cast_b23 = { system = "NS_gen_cast", tint = { 0.427, 0.303, 0.698 } }, -- 伊勢姬: GHOST 60%
  cast_b24 = { system = "NS_gen_cast", tint = { 0.432, 0.346, 0.256 } }, -- 秋山信友: EARTH 60%
  cast_b25 = { system = "NS_gen_cast", tint = { 0.4, 0.355, 0.261 } }, -- 本願寺顯如: GOLD 60%
  cast_b26 = { system = "NS_gen_cast", tint = { 0.608, 0.298, 0.214 } }, -- 大熊朝秀: FIRE 60%
  cast_b27 = { system = "NS_gen_cast", tint = { 0.87, 0.221, 0.205 } }, -- 兒島貞興: CRIMSON 60%
  cast_b28 = { system = "NS_gen_cast", tint = { 0.5, 0.33, 0.22 } }, -- 松永久秀: PHOENIX 60%
  cast_b30 = { system = "NS_gen_cast", tint = { 0.487, 0.279, 0.764 } }, -- 柿崎景家: SOUL 60%（第二色）
  cast_b31 = { system = "NS_gen_cast", tint = { 0.255, 0.398, 0.265 } }, -- 武田信玄: FOREST 60%
  cast_b33 = { system = "NS_gen_cast", tint = { 0.489, 0.284, 0.701 } }, -- 最上義姬: MIASMA 60%
  cast_b34 = { system = "NS_gen_cast", tint = { 0.745, 0.254, 0.246 } }, -- 武田勝賴: WRATH 60%
  cast_b35 = { system = "NS_gen_cast", tint = { 0.252, 0.393, 0.322 } }, -- 上泉信綱: LIFE 60%（第二色）
  cast_b36 = { system = "NS_gen_cast", tint = { 0.784, 0.238, 0.297 } }, -- 直江兼續: AIZEN 60%
  cast_c01 = { system = "NS_gen_cast", tint = { 0.869, 0.215, 0.266 } }, -- 明智光秀: BLOOD 60%
  cast_c02 = { system = "NS_gen_cast", tint = { 0.848, 0.221, 0.27 } }, -- 明智秀滿: EXEC 60%（第二色）
  cast_c03 = { system = "NS_gen_cast", tint = { 0.473, 0.335, 0.244 } }, -- 島津義弘: IRON 60%
  cast_c04 = { system = "NS_gen_cast", tint = { 0.546, 0.293, 0.448 } }, -- 出雲阿國: ROSE 60%
  cast_c05 = { system = "NS_gen_cast", tint = { 0.372, 0.361, 0.284 } }, -- 前田慶次: THUNDER 60%
  cast_c06 = { system = "NS_gen_cast", tint = { 0.4, 0.358, 0.238 } }, -- 石川五右衛門: COIN 60%
  cast_c07 = { system = "NS_gen_cast", tint = { 0.351, 0.344, 0.514 } }, -- 立花道雪: THUNDER 60%
  cast_c08 = { system = "NS_gen_cast", tint = { 0.42, 0.311, 0.639 } }, -- 加藤段藏: DUSK 60%
  cast_c09 = { system = "NS_gen_cast", tint = { 0.393, 0.354, 0.29 } }, -- 立花誾千代: HEAT 60%（第二色）
  cast_c10 = { system = "NS_gen_cast", tint = { 0.462, 0.29, 0.723 } }, -- 香宗我部親泰: DRAGON 60%
  cast_c11 = { system = "NS_gen_cast", tint = { 0.351, 0.344, 0.514 } }, -- 立花宗茂: THUNDER 60%
  cast_c12 = { system = "NS_gen_cast", tint = { 0.534, 0.318, 0.238 } }, -- 大友宗麟: MISSILE 60%（第二色）
  cast_c13 = { system = "NS_gen_cast", tint = { 0.25, 0.388, 0.374 } }, -- 龍造寺隆信: STORM 60%
  cast_c14 = { system = "NS_gen_cast", tint = { 0.66, 0.255, 0.49 } }, -- 齋藤義龍: CURSE 60%
  cast_c16 = { system = "NS_gen_cast", tint = { 0.495, 0.261, 0.915 } }, -- 果心居士: CURSE 60%（第二色）
  cast_c18 = { system = "NS_gen_cast", tint = { 0.455, 0.299, 0.661 } }, -- 小早川隆景: SCHEME 60%
  cast_c19 = { system = "NS_gen_cast", tint = { 0.546, 0.293, 0.448 } }, -- 松姬: ROSE 60%
  cast_c20 = { system = "NS_gen_cast", tint = { 0.668, 0.279, 0.228 } }, -- 長宗我部元親: ONI 60%
  cast_c23 = { system = "NS_gen_cast", tint = { 0.869, 0.215, 0.266 } }, -- 加藤清正: BLOOD 60%
  cast_c24 = { system = "NS_gen_cast", tint = { 0.226, 0.398, 0.356 } }, -- 柳生宗嚴: JADE 60%
  cast_c25 = { system = "NS_gen_cast", tint = { 0.866, 0.215, 0.279 } }, -- 茶茶: BLOOD 60%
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
  a07r_crit = { system = "NS_gen_a07r_crit", tint = { 1.0, 0.08, 0.03 }, delay = 0.1 },
  b04w_fire_hit = { system = "NS_gen_b04w_fire_hit", tint = { 1.0, 0.32, 0.04 } },
  b06e_hit = { system = "NS_gen_b06e_fang_hit", tint = { 1.0, 0.25, 0.04 } }, -- 真田 redesign 2026-11-15
  b06e_flame_bolt = { system = "NS_gen_b06e_fang_bolt", tint = { 1.0, 0.25, 0.04 }, loop = true, face = true }, -- 真田 redesign 2026-11-15
  a07t_cleave = { system = "NS_gen_a07t_cleave", tint = { 1.0, 0.06, 0.03 } },
  a07w_shield = { system = "NS_gen_a07w_golden", tint = { 1.0, 0.78, 0.25 } },
  a07w_convert = { system = "NS_gen_a07w_convert", tint = { 1.0, 0.78, 0.25 } },
  a07e_jolt = { system = "NS_gen_a07e_jolt", tint = { 1.0, 0.06, 0.03 } },
  -- Batch 3: the rest of the default bot roster.
  a07d_glow = { system = "NS_gen_a07d_roused", tint = { 1.0, 0.08, 0.03 } },
  a07t_eyes = { system = "NS_gen_a07t_strongest", tint = { 1.0, 0.12, 0.05 } },
  b29e_move_slow = { system = "NS_gen_b29e_sink", tint = { 1.0, 0.5, 0.15 } }, -- 村上 W slow: the ground sunk under the foe (r3: was the shared blue down-arrows)
  a07e_slam = { system = "NS_gen_a07e_red_thunder", tint = { 1.0, 0.05, 0.03 } },
  c17d_heal = { system = "NS_gen_c17d_devotion", tint = { 1.0, 0.6, 0.85 } }, -- 阿市 redesign 2026-11-13: her own sakura heal
  b04w_fire = { system = "NS_gen_b04w_flame", tint = { 1.0, 0.32, 0.04 }, loop = true, face = true },
  b04t_bullet = { system = "NS_gen_b04t_bullet", tint = { 1.0, 0.55, 0.15 }, loop = true, face = true },
  -- Batch 4: the roster's own casts, impacts and flights (c17w_chain, a tether, and b04t_gun_model, a weapon model, are not
  -- particle effects of this kind: left as they are).
  a07w_cast = { system = "NS_gen_a07w_unscathed", tint = { 1.0, 0.8, 0.3 } },
  a07d_cast = { system = "NS_gen_a07d_rouse", tint = { 1.0, 0.08, 0.03 } },
  -- r22: 伊達 W (FangSlash motion) holds the blade over his shoulder until 0.1 s after the cast cue and cuts 3 frames
  -- later (r21 frames 360 -> 363); the blaze and its hit wait for the cut.
  b04e_impact = { system = "NS_gen_b04w_fire_hit", tint = { 1.0, 0.32, 0.04 }, delay = 0.1 },
  -- Batch 5: built-in events and the built-in crowd control / shield (OmUnitActor SyncStatusCue fallbacks).
  fx_level_up = { system = "NS_gen_level_up", tint = { 1.0, 0.78, 0.25 } },
  fx_recall = { system = "NS_gen_recall", tint = { 0.25, 0.65, 1.0 } },
  fx_heal = { system = "NS_gen_heal", tint = { 0.3, 1.0, 0.45 } },
  fx_mana = { system = "NS_gen_mana", tint = { 0.28, 0.58, 1.0 } },
  fx_shield = { system = "NS_gen_guard", tint = { 0.55, 0.8, 1.0 } },
  fx_root = { system = "NS_gen_root", tint = { 0.4, 0.9, 0.35 } },
  fx_silence = { system = "NS_gen_silence", tint = { 0.65, 0.3, 1.0 } },
  fx_disarm = { system = "NS_gen_disarm", tint = { 0.95, 0.28, 0.22 } },
  fx_magic_immune = { system = "NS_gen_magic_immune", tint = { 0.3, 0.88, 0.95 } },
  fx_invulnerable = { system = "NS_gen_invulnerable", tint = { 1.0, 0.72, 0.14 } },
  fx_invis = { system = "NS_gen_invis", tint = { 0.62, 0.72, 0.82 } },
  fx_invis_enter = { system = "NS_gen_invis_enter", tint = { 0.36, 0.52, 0.96 } },
  fx_invis_exit = { system = "NS_gen_invis_exit", tint = { 0.32, 0.88, 0.98 } },
  fx_knockback_land = { system = "NS_gen_knockback_land", tint = { 0.88, 0.72, 0.5 } },
  spell_hint = { system = "NS_gen_spell_hint", tint = { 1.0, 0.36, 0.08 } },
  spell_hint_self = { system = "NS_gen_spell_hint_self", tint = { 0.38, 0.72, 1.0 } },
  fx_slow = { system = "NS_gen_slow", tint = { 0.35, 0.55, 1.0 } },
  move_slow = { system = "NS_gen_slow", tint = { 0.35, 0.55, 1.0 } },
  -- Batch 6: every projectile flight (OmNativeCombat::FlightCue; the Tint is replaced by the projectile style colour).
  fx_projectile = { system = "NS_gen_projectile", tint = { 1.0, 0.85, 0.45 } },
  -- Batch 7: projectile entities with no flight cue of their own (ranged attacks of heroes and creeps).
  fx_projectile_entity = { system = "NS_gen_projectile", tint = { 1.0, 0.55, 0.12 } },
  -- Batch 8: links between two units; the far end is the system's User.To (OmUnitActor CatalogCue).
  c17w_chain = { system = "NS_gen_c17w_chain", tint = { 1.0, 0.6, 0.85 } }, -- 阿市 redesign 2026-11-13: her own chain of light beads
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
  c03e_vo = { system = "NS_gen_nova_shards", tint = { 1.0, 0.55, 0.2 } },        -- 島津 W 震地斧
  -- Batch 13 (77 other heroes, fx_overlap_check): two looks that drew the same system at the same moment.
  c21t_flash = { system = "NS_gen_c21t_quake", tint = { 0.8, 0.87, 0.97 } },     -- 宮本 R: his own soaring quake cut (2026-11-17, was NS_gen_holy_strike)
  c18w_ride_fx = { system = "NS_gen_windrun", tint = { 0.75, 0.35, 1.0 } },       -- 小早川 ride: same motes as his aura
  c18d_aura_fx = { system = "NS_gen_aura_sigil", tint = { 0.75, 0.35, 1.0 } },   -- 小早川 aura: same motes as the generic buff
  -- Batch 13b: abilities whose own cues were sound-only or a faint halo (registry only, no script change).
  -- Batch 17 (preview of cues only special conditions fire): off-theme or faint in the photo.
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
  b04e_blast = { system = "NS_gen_b04e_blaze", tint = { 1.0, 0.32, 0.04 }, delay = 0.1 }, -- r22: waits for the cut (b04e_impact)
  b04t_shot = { system = "NS_gen_b04t_shot", tint = { 1.0, 0.6, 0.15 } },
  b04t_gun_model = { system = "NS_gen_b04t_matchlock", tint = { 1.0, 0.45, 0.1 } },
  b04t_title = { system = "NS_gen_b04t_awake", tint = { 1.0, 0.45, 0.1 } }, -- 伊達 review 2026-11-15: the ult start had no picture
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
  -- 2026-11-13 user review: his shot flies with a long tail (a layer of fx_swing_saika_magoichi, fx_family.lua), and
  -- each attack in 三段 has the ultimate's own shot (package trigger on_attack_launch).
  b01_shot = { system = "NS_gen_b01_shot", tint = { 1.0, 0.7, 0.25 } },
  b01t_volley = { system = "NS_gen_b01t_volley", tint = { 1.0, 0.25, 0.1 } },
  b01t_shot = { system = "NS_gen_b01t_shot", tint = { 1.0, 0.25, 0.1 } }, -- 雜賀 三段: his shot while it lasts (fx_swing_b01t_flame_aura)
  -- B06 真田幸村 (effects_sanada.lua): crimson fire and the six gold coins.
  b06w_rally_glow = { system = "NS_gen_b06w_rally", tint = { 1.0, 0.1, 0.04 } },
  b06w_war_cry = { system = "NS_gen_b06w_war_cry", tint = { 1.0, 0.1, 0.04 } },
  b06_thrust = { system = "NS_gen_b06_thrust", tint = { 1.0, 0.1, 0.04 } },
  b06_strike = { system = "NS_gen_b06_strike", tint = { 1.0, 0.1, 0.04 } },
  b06r_guard_glow = { system = "NS_gen_b06r_mind_eye", tint = { 1.0, 0.75, 0.25 } },
  b06r_cooldown_tint = { system = "NS_gen_b06r_spent", tint = { 0.6, 0.1, 0.08 } },
  b06t_strafe = { system = "NS_gen_b06t_first_warrior", tint = { 1.0, 0.1, 0.05 } },
  b06t_hit_shake = { system = "NS_gen_b06t_cross_hit", tint = { 1.0, 0.1, 0.05 } },
  b06t_title = { system = "NS_gen_b06t_awake", tint = { 1.0, 0.1, 0.04 } }, -- 真田 r2: the ult start at the cast
  b06t_haste_glow = { system = "NS_gen_b06t_army_haste", tint = { 1.0, 0.1, 0.05 } },
  -- C17 阿市: sakura light, petals, the aurora (effects_oichi.lua).
  c17w_root_glow = { system = "NS_gen_c17w_light_bind", tint = { 1.0, 0.55, 0.8 } },
  c17w_guard_glow = { system = "NS_gen_c17w_guard", tint = { 1.0, 0.55, 0.8 } },
  c17w_break = { system = "NS_gen_c17w_break", tint = { 1.0, 0.55, 0.8 } },
  runtime_tether_oichi = { system = "NS_gen_c17w_chain", tint = { 1.0, 0.6, 0.85 } }, -- 阿市 Q chain (r3: front end looks up runtime_tether_<hero> before the shared arc)
  c17t_charge = { system = "NS_gen_c17t_charge", tint = { 0.6, 1.0, 0.85 } }, -- 阿市 R cast at the point (r3)
  c17t_pray = { system = "NS_gen_c17t_pray", tint = { 1.0, 0.6, 0.85 } }, -- 阿市 R cast on her (r3)
  c17t_hint = { system = "NS_gen_c17t_hint", tint = { 0.6, 1.0, 0.85 } }, -- 阿市 R range warning (r5: her own, in place of the shared orange spell_hint)
  c17d_wave = { system = "NS_gen_c17d_wave", tint = { 1.0, 0.6, 0.85 } }, -- 阿市 X on her (r3: the routine cue is folded away)
  c17_shot = { system = "NS_gen_c17_shot", tint = { 1.0, 0.6, 0.85 } }, -- 阿市 attack (fx_swing_oichi also)
  c17_strike = { system = "NS_gen_c17_strike", tint = { 1.0, 0.6, 0.85 } }, -- 阿市 attack hit (fx_strike_oichi also)
  c17e_blessing_glow = { system = "NS_gen_c17e_blessing", tint = { 1.0, 0.55, 0.8 } },
  c17e_cast = { system = "NS_gen_c17e_bless_cast", tint = { 1.0, 0.55, 0.8 } },
  c17r_flash = { system = "NS_gen_c17r_flash", tint = { 1.0, 0.6, 0.85 } },
  c17t_aurora = { system = "NS_gen_c17t_aurora", tint = { 0.6, 1.0, 0.85 } },
  -- Each redesigned hero's own cast look (effects_casts.lua): the front end tries cast_<hero code> before the shared cast.
  cast_a07 = { system = "NS_gen_cast_a07", tint = { 1.0, 1.0, 1.0 } },
  cast_b04 = { system = "NS_gen_cast_b04", tint = { 1.0, 1.0, 1.0 } },
  cast_b04_tanegashima = { system = "NS_gen_cast_b04_tanegashima", tint = { 1.0, 1.0, 1.0 } }, -- 伊達 R: no glint over the ult start
  cast_b01 = { system = "NS_gen_cast_b01", tint = { 1.0, 1.0, 1.0 } },
  cast_b01_three_stage = { system = "NS_gen_cast_b01_three_stage", tint = { 1.0, 1.0, 1.0 } }, -- 雜賀 R: the three ranks firing ahead of him
  cast_b32 = { system = "NS_gen_cast_b32", tint = { 1.0, 1.0, 1.0 } },
  cast_b29 = { system = "NS_gen_cast_b29", tint = { 1.0, 1.0, 1.0 } },
  cast_c17 = { system = "NS_gen_cast_c17", tint = { 1.0, 1.0, 1.0 } },
  cast_c22 = { system = "NS_gen_cast_c22", tint = { 1.0, 1.0, 1.0 } },
  cast_c15 = { system = "NS_gen_cast_c15", tint = { 1.0, 1.0, 1.0 } },
  cast_a02 = { system = "NS_gen_cast_a02", tint = { 1.0, 1.0, 1.0 } },
  cast_b08 = { system = "NS_gen_cast_b08", tint = { 1.0, 1.0, 1.0 } },
  cast_b06 = { system = "NS_gen_cast_b06", tint = { 1.0, 1.0, 1.0 } },
  -- B08 淺井長政: one-stroke iai, moonlit silver and wisteria (redesign 2026-11-14) (effects_asai.lua).
  b08w_fang = { system = "NS_gen_b08w_fang", tint = { 0.85, 0.85, 1.0 }, loop = true, face = true },
  b08d_fang = { system = "NS_gen_b08d_fang", tint = { 0.85, 0.85, 1.0 }, loop = true, face = true }, -- 淺井 redesign 2026-11-14: its own lean fang
  b08e_path = { system = "NS_gen_b08e_path", tint = { 0.85, 0.85, 1.0 } },
  b08r_soul_cut = { system = "NS_gen_b08r_soul_cut", tint = { 0.85, 0.85, 1.0 } },
  b08t_draw = { system = "NS_gen_b08t_draw", tint = { 0.85, 0.85, 1.0 } },
  b08t_hit = { system = "NS_gen_b08t_hit", tint = { 0.85, 0.85, 1.0 } },
  b08_swing = { system = "NS_gen_b08_swing", tint = { 0.85, 0.85, 1.0 } },
  b08_strike = { system = "NS_gen_b08_strike", tint = { 0.85, 0.85, 1.0 } },
  b08_sheathe = { system = "NS_gen_b08_sheathe", tint = { 0.85, 0.85, 1.0 } },
  b08d_veil = { system = "NS_gen_b08d_veil", tint = { 0.85, 0.85, 1.0 } },
  b08t_sky_fang = { system = "NS_gen_b08t_sky_fang", tint = { 0.85, 0.85, 1.0 }, loop = true, face = true },
  b08_blade_glow = { system = "NS_gen_b08_iai_draw", tint = { 0.85, 0.85, 1.0 } },
  b08w_hit_sound = { system = "NS_gen_b08_cut_hit", tint = { 0.85, 0.85, 1.0 } },
  b08d_hit_sound = { system = "NS_gen_b08_cut_hit", tint = { 0.85, 0.85, 1.0 } },
  b08e_mana_burn = { system = "NS_gen_b08e_flash_cut", tint = { 0.85, 0.85, 1.0 } },
  b08r_soul_shield = { system = "NS_gen_b08r_soul", tint = { 0.85, 0.85, 1.0 } },
  b08r_soul_shield_burst = { system = "NS_gen_b08r_soul_burst", tint = { 0.85, 0.85, 1.0 } },
  b08d_afterimage = { system = "NS_gen_b08d_afterimage", tint = { 0.85, 0.85, 1.0 } },
  -- B29 村上義清: the great axe that breaks the earth (effects_murakami.lua).
  b29w_earthshock = { system = "NS_gen_b29w_earthshock", tint = { 1.0, 0.5, 0.15 }, delay = 0.16 }, -- 2026-12-26: the axe meets the floor 0.16 s after the cast (was 0.33)
  b29e_slam = { system = "NS_gen_b29e_quake", tint = { 1.0, 0.5, 0.15 } },
  b29e_thunderclap = { system = "NS_gen_b29e_leap", tint = { 1.0, 0.5, 0.15 } },
  b29e_aura_glow = { system = "NS_gen_b29e_breaker", tint = { 1.0, 0.25, 0.08 } },
  b29e_armor_ring = { system = "NS_gen_b29e_armor_break", tint = { 0.9, 0.15, 0.1 } },
  b29r_morale_glow = { system = "NS_gen_b29r_morale", tint = { 1.0, 0.7, 0.15 } },
  b29t_strike_fall = { system = "NS_gen_b29t_rockfall", tint = { 1.0, 0.35, 0.1 } },
  fx_channel_murakami_yoshikiyo = { system = "NS_gen_b29t_channel", tint = { 1.0, 0.5, 0.15 }, loop = true }, -- 村上 R channel (front end: fx_channel_<hero> before fx_channel)
  fx_channel_sasaki_kojiro = { system = "NS_gen_c22w_channel", tint = { 0.4, 0.8, 1.0 }, loop = true }, -- 佐佐木 Q channel: no star (acceptance-sasaki-r1c 中 2)
  b29_swing = { system = "NS_gen_b29_swing", tint = { 1.0, 1.0, 1.0 } }, -- 村上 attack (fx_swing_murakami_yoshikiyo also)
  b29_strike = { system = "NS_gen_b29_strike", tint = { 1.0, 0.5, 0.15 } }, -- 村上 attack blow (fx_strike_murakami_yoshikiyo also)
  -- A34 阿松: ice crystals, snow and cold mist (effects_omatsu.lua).
  -- A34 阿松: redesigned 2026-11-16 (effects_omatsu_snow.lua). Snow white, a pale cyan edge, plum red for R.
  a34w_frozen = { system = "NS_gen_a34w_frozen", tint = { 0.8, 0.92, 1.0 } },
  a34w_bolt = { system = "NS_gen_a34w_bolt", tint = { 0.8, 0.92, 1.0 }, loop = true, face = true },
  a34w_cast = { system = "NS_gen_a34w_cast", tint = { 0.8, 0.92, 1.0 } },
  a34r_cast = { system = "NS_gen_a34r_cast", tint = { 0.8, 0.92, 1.0 } },
  a34t_refresher = { system = "NS_gen_a34t_refresher", tint = { 0.8, 0.92, 1.0 } },
  a34e_iceberg = { system = "NS_gen_a34e_iceberg", tint = { 0.8, 0.92, 1.0 } },
  a34e_frost = { system = "NS_gen_a34e_slow", tint = { 0.8, 0.92, 1.0 } },
  a34r_frost = { system = "NS_gen_a34r_frostbite", tint = { 0.8, 0.92, 1.0 } },
  a34r_breath = { system = "NS_gen_a34r_breath", tint = { 0.8, 0.92, 1.0 }, loop = true, face = true },
  a34t_godray = { system = "NS_gen_a34t_rapid_cool", tint = { 1.0, 1.0, 1.0 } },
  a34t_debuff = { system = "NS_gen_a34t_brittle", tint = { 1.0, 1.0, 1.0 } },
  cast_a34 = { system = "NS_gen_cast_a34", tint = { 1.0, 1.0, 1.0 } },
  -- C15 玉子 (redesign 2026-11-15, docs/character_pipeline/vfx-design/tamako.md): the starlight bow (effects_tamako.lua).
  c15w_frost_arrow = { system = "NS_gen_c15w_star_arrow", tint = { 1.0, 0.75, 0.3 }, loop = true, face = true },
  c15w_impact = { system = "NS_gen_c15w_star_impact", tint = { 1.0, 0.72, 0.3 } },
  c15w_volley = { system = "NS_gen_c15w_volley", tint = { 1.0, 0.8, 0.45 } }, -- 玉子 Q each arrow's tail (r2: the projectile's own bar stood upright)
  c15w_starfall = { system = "NS_gen_c15w_starfall", tint = { 1.0, 0.8, 0.45 } }, -- 玉子 Q area (redesign 2026-11-15: the area had no look)
  c15_shot = { system = "NS_gen_c15_shot", tint = { 1.0, 0.8, 0.45 } }, -- 玉子 attack (fx_swing_tamako also)
  c15_strike = { system = "NS_gen_c15_strike", tint = { 1.0, 0.8, 0.45 } }, -- 玉子 attack hit (fx_strike_tamako also)
  c15e_burst_arrow = { system = "NS_gen_c15e_burst_launch", tint = { 1.0, 0.4, 0.06 } },
  c15e_fire = { system = "NS_gen_c15e_fire_patch", tint = { 1.0, 0.32, 0.04 } },
  c15t_arrow_glow = { system = "NS_gen_c15t_deadly_arrow", tint = { 1.0, 0.8, 0.35 } },
  c15t_arrow_attack = { system = "NS_gen_c15t_arrow_shot", tint = { 1.0, 0.85, 0.4 } },
  c15t_arrow_hit = { system = "NS_gen_c15t_arrow_hit", tint = { 1.0, 0.8, 0.45 } }, -- 玉子 R deadly arrow hit, at the struck unit (2026-11-17)
  c15t_release = { system = "NS_gen_c15t_release", tint = { 1.0, 0.8, 0.35 } },
  -- A02 稻姬 (redesign 2026-11-16, docs/character_pipeline/vfx-design/inahime.md): arrows on the wind (effects_inahime.lua).
  a02_shot = { system = "NS_gen_a02_shot", tint = { 0.6, 1.0, 0.8 } }, -- 稻姬 attack (fx_swing_inahime also)
  a02w_shot = { system = "NS_gen_a02w_shot", tint = { 0.6, 1.0, 0.1 } }, -- 稻姬 attack with 蠍毒箭 on (fx_swing_a02w_orb_projectile also)
  a02t_shot = { system = "NS_gen_a02t_shot", tint = { 0.4, 1.0, 0.9 } }, -- 稻姬 attack in 融影術 (fx_swing_a02t_windrun also)
  a02t_title = { system = "NS_gen_a02t_fade", tint = { 0.4, 1.0, 0.9 } }, -- 稻姬 R cast (2026-11-16: had no look)
  a02w_orb_projectile = { system = "NS_gen_a02w_venom_bow", tint = { 0.3, 1.0, 0.15 } },
  a02w_poison_glow = { system = "NS_gen_a02w_venom", tint = { 0.25, 1.0, 0.1 } },
  a02e_cast = { system = "NS_gen_a02e_wind_prayer", tint = { 0.3, 1.0, 0.45 } },
  a02e_bow_glow = { system = "NS_gen_a02e_wind", tint = { 0.3, 1.0, 0.45 } },
  a02t_windrun = { system = "NS_gen_a02t_meld", tint = { 0.55, 1.0, 0.75 } },
  a02r_drift = { system = "NS_gen_a02r_drift", tint = { 0.6, 1.0, 0.8 } }, -- 稻姬 遊風行身 passive look (2026-11-16 巡檢: a passive has a picture)
  b04r_swift = { system = "NS_gen_b04r_swift", tint = { 1.0, 0.32, 0.04 } }, -- 伊達 炎之迅捷 passive look (2026-11-16 巡檢)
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
  a05w_slam_gesture = { system = "NS_gen_a05w_surge", tint = { 1.0, 0.2, 0.1 } }, -- batch114: was the white placeholder disc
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
  a25r_slam_gesture = { system = "NS_gen_a25r_windup", tint = { 1.0, 0.1, 0.15 } }, -- batch114: was the white placeholder disc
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
  a27e_banner_broken = { system = "NS_gen_a27e_banner_broken", tint = { 0.42, 0.33, 0.22 } },
  a27e_banner_expired = { system = "NS_gen_a27e_banner_expired", tint = { 0.42, 0.33, 0.22 } },
  a27ee_gold_shine = { system = "NS_gen_a27e_banner", tint = { 1.0, 0.75, 0.3 }, loop = true, face = true },
  a27r_crit_sound = { system = "NS_gen_a27r_cleave", tint = { 1.0, 0.55, 0.25 } },
  a27r_echo_slam_gesture = { system = "NS_gen_a27r_windup", tint = { 1.0, 0.55, 0.25 } }, -- batch114: was the white placeholder disc
  a27d_hammer = { system = "NS_gen_a27d_hammer", tint = { 1.0, 0.55, 0.25 }, loop = true, face = true },
  a27d_impact = { system = "NS_gen_a27d_impact", tint = { 1.0, 0.55, 0.25 } },
  a27t_aura = { system = "NS_gen_a27t_oni", tint = { 1.0, 0.15, 0.4 }, loop = true, face = true },
  -- A28 羽柴秀吉 dedicated (effects_hideyoshi.lua).
  a28w_frog_sound = { system = "NS_gen_a28w_hex", tint = { 0.4, 1.0, 0.3 } },
  a28w_frog_model = { system = "NS_gen_a28w_frog", tint = { 0.4, 1.0, 0.3 }, loop = true, face = true },
  a28e_wave = { system = "NS_gen_a28e_wave", tint = { 1.0, 0.8, 0.3 } },
  a28r_swamp = { system = "NS_gen_a28r_swamp", tint = { 0.6, 0.55, 0.25 } },
  a28t_phoenix_death = { system = "NS_gen_a28t_phoenix_end", tint = { 1.0, 0.5, 0.15 } },
  a28te_meteors = { system = "NS_gen_a28te_meteors", tint = { 1.0, 0.5, 0.15 } },
  a28tw_fire_projectile = { system = "NS_gen_a28tw_fire", tint = { 1.0, 0.5, 0.15 }, loop = true, face = true },
  -- A29 石田三成 dedicated (effects_ishida.lua).
  a29w_warmup = { system = "NS_gen_a29w_warmup", tint = { 0.4, 1.0, 0.3 } },
  a29w_arrow = { system = "NS_gen_a29w_arrow", tint = { 0.4, 1.0, 0.3 }, loop = true, face = true },
  a29w_impact = { system = "NS_gen_a29w_impact", tint = { 0.4, 1.0, 0.3 } },
  a29e_overgrowth_fx = { system = "NS_gen_a29e_grip", tint = { 0.6, 0.3, 1.0 }, loop = true, face = true },
  a29r_enfeeble_fx = { system = "NS_gen_a29r_wither", tint = { 0.6, 0.3, 1.0 }, loop = true, face = true },
  a29t_spirit_glow = { system = "NS_gen_a29t_vulture", tint = { 0.6, 0.25, 1.0 }, loop = true, face = true },
  a29t_spirit_hit_fx = { system = "NS_gen_a29t_rake", tint = { 0.6, 0.25, 1.0 } },
  -- A30 丹羽長秀 dedicated (effects_niwa.lua).
  a30w_wolf_howl = { system = "NS_gen_a30w_howl", tint = { 0.47, 0.65, 1.0 } },
  a30w_call_bird = { system = "NS_gen_a30w_mark", tint = { 0.47, 0.65, 1.0 }, loop = true, face = true },
  a30e_soil_rupture = { system = "NS_gen_a30e_fang", tint = { 1.0, 0.7, 0.35 }, loop = true, face = true },
  a30e_toss = { system = "NS_gen_a30e_toss", tint = { 1.0, 0.7, 0.35 } },
  a30r_burning_ground = { system = "NS_gen_a30r_fire_sea", tint = { 1.0, 0.32, 0.05 } },
  a30t_volcano = { system = "NS_gen_a30t_volcano", tint = { 1.0, 0.45, 0.1 } },
  a30t_eruption = { system = "NS_gen_a30t_lava", tint = { 1.0, 0.45, 0.1 } },
  -- A31 森蘭丸 dedicated (effects_ranmaru.lua).
  a31w_arrow_rain = { system = "NS_gen_a31w_rain", tint = { 0.25, 0.6, 1.0 }, loop = true, face = true },
  a31e_blink_start = { system = "NS_gen_a31e_leave", tint = { 1.0, 0.45, 0.8 } },
  a31e_blink_end = { system = "NS_gen_a31e_arrive", tint = { 1.0, 0.45, 0.8 } },
  a31r_arrow = { system = "NS_gen_a31r_arrow", tint = { 0.4, 0.7, 1.0 }, loop = true, face = true },
  a31r_impact = { system = "NS_gen_a31r_impact", tint = { 0.4, 0.7, 1.0 } },
  a31t_arrow_storm = { system = "NS_gen_a31t_storm", tint = { 0.55, 0.6, 1.0 }, loop = true, face = true },
  a31t_split_arrow = { system = "NS_gen_a31t_split_arrow", tint = { 0.55, 0.6, 1.0 }, loop = true, face = true },
  a31t_split_hit = { system = "NS_gen_a31t_split_hit", tint = { 0.26, 0.72, 1.0 } },
  a31t_attack_gesture = { system = "NS_gen_a31t_loose", tint = { 0.55, 0.6, 1.0 } }, -- batch114: was the white placeholder disc
  -- A32 瀧川一益 dedicated (effects_takigawa.lua).
  a32w_thunderclap = { system = "NS_gen_a32w_slam", tint = { 0.6, 0.3, 1.0 } },
  a32e_siphon_beam = { system = "NS_gen_a32e_siphon", tint = { 0.6, 0.3, 1.0 }, loop = true, face = true },
  a32r_void_glow = { system = "NS_gen_a32r_void", tint = { 0.6, 0.25, 1.0 }, loop = true, face = true },
  a32t_sonic_wave = { system = "NS_gen_a32t_wave", tint = { 0.6, 0.25, 1.0 }, loop = true, face = true },
  -- A33 本多正信 dedicated (effects_masanobu.lua).
  a33e_ghost_glow = { system = "NS_gen_a33e_ghost", tint = { 0.6, 0.25, 1.0 }, loop = true, face = true },
  a33t_mark_glow = { system = "NS_gen_a33t_mark", tint = { 0.3, 0.65, 1.0 }, loop = true, face = true },
  -- A35 島左近 dedicated (effects_sakon.lua).
  a35w_flame_path = { system = "NS_gen_a35w_path", tint = { 1.0, 0.32, 0.05 } },
  a35e_blast = { system = "NS_gen_a35e_blaze", tint = { 1.0, 0.32, 0.05 } },
  a35t_blast = { system = "NS_gen_a35t_pulse", tint = { 1.0, 0.32, 0.05 } },
  -- A36 前野長康 dedicated (effects_maeno.lua).
  a36w_windwalk = { system = "NS_gen_a36w_fade", tint = { 0.55, 1.0, 0.75 } },
  a36e_explosion = { system = "NS_gen_a36e_spikes", tint = { 1.0, 0.85, 0.6 } },
  a36r_armlet_glow = { system = "NS_gen_a36r_brew", tint = { 1.0, 0.3, 0.35 }, loop = true, face = true },
  a36t_blood_impact = { system = "NS_gen_a36t_blow", tint = { 1.0, 0.15, 0.15 } },
  -- B02 風魔小太郎 dedicated (effects_fuma.lua).
  b02d_windwalk = { system = "NS_gen_b02d_vanish", tint = { 0.6, 0.45, 0.9 } },
  b02d_vendetta_start = { system = "NS_gen_b02d_stealth", tint = { 0.6, 0.45, 0.9 }, loop = true, face = true },
  b02d_vendetta_crit = { system = "NS_gen_b02d_ambush", tint = { 0.6, 0.45, 0.9 } },
  b02w_spirit_lance = { system = "NS_gen_b02w_haze", tint = { 0.6, 0.45, 0.9 } },
  b02e_flame_trail = { system = "NS_gen_b02e_trail", tint = { 1.0, 0.32, 0.05 }, loop = true, face = true },
  b02e_flame = { system = "NS_gen_b02e_flame", tint = { 1.0, 0.32, 0.05 } },
  b02r_shuriken = { system = "NS_gen_b02r_shuriken", tint = { 0.85, 0.9, 1.0 }, loop = true, face = true },
  b02r_trap = { system = "NS_gen_b02r_trap", tint = { 0.85, 0.9, 1.0 }, loop = true, face = true },
  b02t_cast = { system = "NS_gen_b02t_cast", tint = { 0.55, 0.6, 1.0 } },
  b02t_four_bolts = { system = "NS_gen_b02t_bolt", tint = { 0.55, 0.6, 1.0 } },
  b02t_lightning = { system = "NS_gen_b02t_crackle", tint = { 0.55, 0.6, 1.0 }, loop = true, face = true },
  -- B03 齋藤朝信 dedicated (effects_tomonobu.lua).
  b03w_split_earth = { system = "NS_gen_b03w_split", tint = { 1.0, 0.6, 0.25 } },
  b03e_vajra = { system = "NS_gen_b03e_vajra", tint = { 1.0, 0.85, 0.3 } },
  b03r_blood = { system = "NS_gen_b03r_blow", tint = { 1.0, 0.15, 0.15 } },
  b03t_glow = { system = "NS_gen_b03t_judgment", tint = { 1.0, 0.85, 0.3 }, loop = true, face = true },
  b03t_hammer = { system = "NS_gen_b03t_hammer", tint = { 1.0, 0.85, 0.3 }, loop = true, face = true },
  b03t_hit_sound = { system = "NS_gen_b03t_impact", tint = { 1.0, 0.6, 0.25 } },
  -- B05 毛利元就 dedicated (effects_motonari.lua).
  b05w_cast = { system = "NS_gen_b05w_cast", tint = { 0.55, 0.75, 1.0 } },
  b05w_arc = { system = "NS_gen_b05w_arc", tint = { 0.6, 0.75, 1.0 } },
  b05e_precast = { system = "NS_gen_b05e_precast", tint = { 0.55, 0.6, 1.0 } },
  b05e_cast = { system = "NS_gen_b05e_cast", tint = { 0.55, 0.6, 1.0 } },
  b05e_bolt = { system = "NS_gen_b05e_bolt", tint = { 0.55, 0.6, 1.0 } },
  b05e_wrath = { system = "NS_gen_b05e_wrath", tint = { 0.55, 0.6, 1.0 }, loop = true, face = true },
  b05r_armor_glow = { system = "NS_gen_b05r_armor", tint = { 1.0, 0.8, 0.35 }, loop = true, face = true },
  b05r_bolt = { system = "NS_gen_b05r_bolt", tint = { 1.0, 0.8, 0.35 } },
  b05t_burst = { system = "NS_gen_b05t_burst", tint = { 0.55, 0.6, 1.0 } },
  b05t_blinding_light = { system = "NS_gen_b05t_blind", tint = { 1.0, 0.8, 0.35 }, loop = true, face = true },
  -- B07 足利義昭 dedicated (effects_yoshiaki.lua).
  b07w_stars = { system = "NS_gen_b07w_sky", tint = { 0.3, 0.65, 1.0 } },
  b07w_impact = { system = "NS_gen_b07w_meteor", tint = { 0.3, 0.65, 1.0 } },
  b07e_insight_beam = { system = "NS_gen_b07e_gem", tint = { 0.3, 0.65, 1.0 }, loop = true, face = true },
  b07t_moonfall = { system = "NS_gen_b07t_light", tint = { 1.0, 0.85, 0.35 } },
  -- B09 真田昌幸 dedicated (effects_masayuki.lua).
  b09w_rift_glow = { system = "NS_gen_b09w_rift", tint = { 0.3, 1.0, 0.55 }, loop = true, face = true },
  b09e_link = { system = "NS_gen_b09e_link", tint = { 0.3, 1.0, 0.55 } },
  b09e_burst_glow = { system = "NS_gen_b09e_mark", tint = { 0.3, 1.0, 0.55 }, loop = true, face = true },
  b09e_pulse = { system = "NS_gen_b09e_pulse", tint = { 0.09, 0.45, 1.0 } },
  b09r_shield = { system = "NS_gen_b09r_shield", tint = { 0.3, 1.0, 0.55 }, loop = true, face = true },
  b09t_flash = { system = "NS_gen_b09t_blast", tint = { 0.3, 1.0, 0.55 } },
  -- B10 三好長慶 dedicated (effects_miyoshi.lua).
  b10w_spirit_glow = { system = "NS_gen_b10w_spirit", tint = { 0.6, 0.45, 1.0 }, loop = true, face = true },
  b10w_spirit_hit_fx = { system = "NS_gen_b10w_spirit_hit", tint = { 0.6, 0.45, 1.0 } },
  b10e_black_flame = { system = "NS_gen_b10e_flame", tint = { 0.6, 0.2, 0.9 }, loop = true, face = true },
  b10r_buff_ring = { system = "NS_gen_b10r_aura", tint = { 0.6, 0.2, 0.9 }, loop = true, face = true },
  b10t_ring = { system = "NS_gen_b10t_pressure", tint = { 0.6, 0.2, 0.9 }, loop = true, face = true },
  b10t_abyss_fx = { system = "NS_gen_b10t_abyss", tint = { 0.6, 0.2, 0.9 }, loop = true, face = true },
  -- B11 菊姬 dedicated (effects_kikuhime.lua).
  b11w_spray = { system = "NS_gen_b11w_rain", tint = { 1.0, 0.45, 0.7 } },
  b11w_hit = { system = "NS_gen_b11w_hit", tint = { 1.0, 0.45, 0.7 } },
  b11e_shell = { system = "NS_gen_b11e_breath", tint = { 0.75, 0.35, 1.0 }, loop = true, face = true },
  b11e_troll_priest_heal = { system = "NS_gen_b11e_heal", tint = { 0.3, 1.0, 0.4 } },
  b11r_viper_poison_debuff = { system = "NS_gen_b11r_pin", tint = { 0.5, 0.3, 0.9 }, loop = true, face = true },
  b11f_blade_glow = { system = "NS_gen_b11f_glint", tint = { 0.5, 0.3, 0.9 } },
  b11f_cast_sounds = { system = "NS_gen_b11f_crows", tint = { 0.5, 0.3, 0.9 } },
  b11t_echo_slam_gesture = { system = "NS_gen_b11t_windup", tint = { 0.6, 0.35, 1.0 } }, -- batch114: was the white placeholder disc
  -- B12 山本勘助 dedicated (effects_kansuke.lua).
  b12w_aoe_hint = { system = "NS_gen_b12w_hint", tint = { 0.3, 1.0, 0.55 } },
  b12w_ground_symbol = { system = "NS_gen_b12w_sigil", tint = { 0.3, 1.0, 0.55 }, loop = true, face = true },
  b12w_mana_void = { system = "NS_gen_b12w_void", tint = { 0.6, 0.25, 1.0 } },
  b12e_echo_slam = { system = "NS_gen_b12e_world", tint = { 1.0, 0.6, 0.25 } },
  b12t_sacred_light = { system = "NS_gen_b12t_frenzy", tint = { 1.0, 0.8, 0.35 }, loop = true, face = true },
  -- B13 百地三太夫 dedicated (effects_momochi.lua).
  b13w_ignite_overhead = { system = "NS_gen_b13w_senses", tint = { 0.6, 0.35, 0.95 }, loop = true, face = true },
  b13e_bell_toll = { system = "NS_gen_b13e_bell", tint = { 1.0, 0.75, 0.3 } },
  b13e_sleep_overhead = { system = "NS_gen_b13e_sleep", tint = { 0.35, 0.55, 1.0 }, loop = true, face = true },
  b13d_burrow_animation = { system = "NS_gen_b13d_burrow", tint = { 0.8, 0.55, 0.3 }, loop = true, face = true },
  b13d_crater_model = { system = "NS_gen_b13d_crater", tint = { 0.8, 0.55, 0.3 }, loop = true, face = true },
  b13t_tornado = { system = "NS_gen_b13t_storm", tint = { 0.55, 1.0, 0.75 }, loop = true, face = true },
  -- B14 片倉景綱 dedicated (effects_katakura.lua).
  b14w_blood = { system = "NS_gen_b14w_iai", tint = { 0.85, 0.9, 1.0 } },
  b14e_shadow_glow = { system = "NS_gen_b14e_shadow", tint = { 0.6, 0.25, 1.0 }, loop = true, face = true },
  b14e_wine_glow = { system = "NS_gen_b14e_immune", tint = { 1.0, 0.85, 0.3 }, loop = true, face = true },
  b14t_aura = { system = "NS_gen_b14t_cut", tint = { 0.6, 0.25, 1.0 }, loop = true, face = true },
  b14r_slam_gesture = { system = "NS_gen_b14r_windup", tint = { 0.85, 0.9, 1.0 } }, -- batch114: was the white placeholder disc
  -- B15 今川義元 dedicated (effects_imagawa.lua).
  b15w_model_grow = { system = "NS_gen_b15w_grow", tint = { 0.3, 0.95, 1.0 } },
  b15w_giant_aura = { system = "NS_gen_b15w_giant", tint = { 0.3, 0.95, 1.0 }, loop = true, face = true },
  b15e_searing_arrow_projectile = { system = "NS_gen_b15e_bow", tint = { 1.0, 0.55, 0.15 }, loop = true, face = true },
  b15d_split_arrow = { system = "NS_gen_b15d_arrow", tint = { 1.0, 0.55, 0.15 }, loop = true, face = true },
  b15d_split_hit = { system = "NS_gen_b15d_hit", tint = { 1.0, 0.55, 0.15 } },
  b15t_roar = { system = "NS_gen_b15t_roar", tint = { 1.0, 0.8, 0.3 } },
  -- B16 望月千代女 dedicated (effects_chiyome.lua).
  b16w_spin_ring = { system = "NS_gen_b16w_raid", tint = { 0.75, 0.45, 1.0 }, loop = true, face = true },
  b16w_blink = { system = "NS_gen_b16w_blink", tint = { 0.75, 0.45, 1.0 } },
  b16f_blink = { system = "NS_gen_b16w_blink", tint = { 0.75, 0.45, 1.0 } },
  b16e_leaves = { system = "NS_gen_b16e_leaves", tint = { 0.35, 1.0, 0.3 } },
  b16r_lightning_ring = { system = "NS_gen_b16r_thunder", tint = { 0.55, 0.6, 1.0 } },
  b16d_aura = { system = "NS_gen_b16d_hound", tint = { 0.75, 0.45, 1.0 }, loop = true, face = true },
  b16t_aura = { system = "NS_gen_b16t_union", tint = { 0.75, 0.45, 1.0 }, loop = true, face = true },
  -- B17 霧隱才藏 dedicated (effects_saizo.lua).
  b17w_burst = { system = "NS_gen_b17w_burst", tint = { 0.85, 0.9, 1.0 } },
  b17e_dart = { system = "NS_gen_b17e_dart", tint = { 0.3, 1.0, 0.15 }, loop = true, face = true },
  b17r_blink_out = { system = "NS_gen_b17r_out", tint = { 0.85, 0.9, 1.0 } },
  b17r_arrive = { system = "NS_gen_b17r_arrive", tint = { 0.85, 0.9, 1.0 } },
  b17t_vendetta_start = { system = "NS_gen_b17t_vanish", tint = { 0.6, 0.25, 1.0 }, loop = true, face = true },
  b17t_vendetta_crit = { system = "NS_gen_b17t_ambush", tint = { 0.6, 0.25, 1.0 } },
  -- B18 小井姬 dedicated (effects_koihime.lua).
  b18w_spikes = { system = "NS_gen_b18w_spikes", tint = { 1.0, 0.6, 0.25 } },
  b18e_spike = { system = "NS_gen_b18e_quake", tint = { 1.0, 0.6, 0.25 } },
  b18t_spikes = { system = "NS_gen_b18t_claw", tint = { 1.0, 0.45, 0.2 } },
  -- B19 宇佐美定滿 dedicated (effects_usami.lua).
  b19w_bolt = { system = "NS_gen_b19w_water", tint = { 0.25, 0.65, 1.0 } },
  b19e_spike_ring = { system = "NS_gen_b19e_fence", tint = { 0.45, 0.8, 1.0 } },
  b19e_frozen = { system = "NS_gen_b19e_frozen", tint = { 0.45, 0.8, 1.0 }, loop = true, face = true },
  b19r_moonlight = { system = "NS_gen_b19r_restore", tint = { 1.0, 0.8, 0.35 } },
  -- B20 山縣昌景 dedicated (effects_yamagata.lua).
  b20w_rock = { system = "NS_gen_b20w_throw", tint = { 1.0, 0.6, 0.25 } },
  b20w_rock_land = { system = "NS_gen_b20w_land", tint = { 1.0, 0.6, 0.25 } },
  b20e_burrow = { system = "NS_gen_b20w_throw", tint = { 1.0, 0.6, 0.25 } },
  b20e_thunderclap = { system = "NS_gen_b20e_slam", tint = { 1.0, 0.25, 0.1 } },
  b20r_restore = { system = "NS_gen_b20r_restore", tint = { 0.3, 1.0, 0.4 } },
  b20t_epicenter = { system = "NS_gen_b20t_quake", tint = { 1.0, 0.4, 0.2 } },
  -- B21 馬場信房 dedicated (effects_baba.lua).
  b21w_wave = { system = "NS_gen_b21w_wave", tint = { 0.25, 0.6, 1.0 }, loop = true, face = true },
  b21w_impact = { system = "NS_gen_b21w_hit", tint = { 0.25, 0.6, 1.0 } },
  b21e_scream = { system = "NS_gen_b21e_scream", tint = { 1.0, 0.2, 0.2 } },
  b21e_black_flame = { system = "NS_gen_b21e_intent", tint = { 1.0, 0.2, 0.2 }, loop = true, face = true },
  b21r_return = { system = "NS_gen_b21r_return", tint = { 1.0, 0.2, 0.2 } },
  b21t_aura = { system = "NS_gen_b21t_fury", tint = { 1.0, 0.2, 0.2 }, loop = true, face = true },
  -- B22 太原雪齋 dedicated (effects_sessai.lua).
  b22dbirda = { system = "NS_gen_b22d_bird", tint = { 0.4, 1.0, 0.45 }, loop = true, face = true },
  -- B23 伊勢姬 dedicated (effects_isehime.lua).
  b23d_ghost_blink = { system = "NS_gen_b23d_ghost", tint = { 0.6, 0.25, 1.0 } },
  b23d_ghost_death = { system = "NS_gen_b23d_ghost", tint = { 0.6, 0.25, 1.0 } },
  b23w_dark_rift = { system = "NS_gen_b23w_fire", tint = { 0.6, 0.25, 1.0 }, loop = true, face = true },
  b23e_bolt = { system = "NS_gen_b23e_bolt", tint = { 0.4, 0.55, 1.0 }, loop = true, face = true },
  b23r_victory_aura = { system = "NS_gen_b23r_heal", tint = { 0.3, 1.0, 0.55 }, loop = true, face = true },
  b23t_victory_anim = { system = "NS_gen_b23t_ward", tint = { 1.0, 0.8, 0.35 }, loop = true, face = true },
  -- B24 秋山信友 dedicated (effects_akiyama.lua).
  b24w_earth_split = { system = "NS_gen_b24w_raise", tint = { 1.0, 0.65, 0.25 } },
  b24w_stele_glow = { system = "NS_gen_b24w_stele", tint = { 1.0, 0.65, 0.25 }, loop = true, face = true },
  b24w_missile = { system = "NS_gen_b24w_stone", tint = { 1.0, 0.65, 0.25 }, loop = true, face = true },
  b24r_avalanche = { system = "NS_gen_b24w_stone", tint = { 1.0, 0.65, 0.25 }, loop = true, face = true },
  b24r_gesture = { system = "NS_gen_b24r_resonance", tint = { 1.0, 0.65, 0.25 } }, -- batch114: was the white placeholder disc
  b24e_cast = { system = "NS_gen_b24e_taunt", tint = { 1.0, 0.3, 0.2 } },
  b24e_target_overhead = { system = "NS_gen_b24e_mark", tint = { 1.0, 0.3, 0.2 }, loop = true, face = true },
  b24e_strength_glow = { system = "NS_gen_b24e_might", tint = { 1.0, 0.65, 0.25 }, loop = true, face = true },
  b24t_echo_slam = { system = "NS_gen_b24t_ring", tint = { 1.0, 0.65, 0.25 } },
  -- B25 本願寺顯如 dedicated (effects_kennyo.lua).
  b25w_burst = { system = "NS_gen_b25w_burst", tint = { 1.0, 0.75, 0.3 } },
  b25e_pulse = { system = "NS_gen_b25e_sutra", tint = { 1.0, 0.75, 0.3 }, loop = true, face = true },
  b25r_bolt = { system = "NS_gen_b25r_bolt", tint = { 0.9, 0.15, 0.25 }, loop = true, face = true },
  b25r_impact = { system = "NS_gen_b25r_impact", tint = { 0.9, 0.15, 0.25 } },
  b25t_ground = { system = "NS_gen_b25t_hell", tint = { 0.9, 0.15, 0.25 }, loop = true, face = true },
  -- B26 大熊朝秀 dedicated (effects_okuma.lua).
  b26w_charge_fire = { system = "NS_gen_b26w_charge", tint = { 1.0, 0.32, 0.05 }, loop = true, face = true },
  b26w_charge_pulse = { system = "NS_gen_b26w_pulse", tint = { 1.0, 0.32, 0.05 } },
  b26w_fire_explode = { system = "NS_gen_b26w_burn", tint = { 1.0, 0.32, 0.05 } },
  b26w_shockwave = { system = "NS_gen_b26w_release", tint = { 1.0, 0.32, 0.05 } },
  b26d_thunder_clap = { system = "NS_gen_b26d_clap", tint = { 0.55, 0.6, 1.0 } },
  b26e_model_scale_up = { system = "NS_gen_b26e_swell", tint = { 1.0, 0.1, 0.05 } },
  b26e_status_effect = { system = "NS_gen_b26e_fury", tint = { 1.0, 0.1, 0.05 }, loop = true, face = true },
  b26r_restore = { system = "NS_gen_b26r_restore", tint = { 0.3, 1.0, 0.4 } },
  b26t_burst = { system = "NS_gen_b26t_burst", tint = { 1.0, 0.6, 0.15 } },
  b26t_wings = { system = "NS_gen_b26t_wings", tint = { 1.0, 0.6, 0.15 }, loop = true, face = true },
  -- B28 松永久秀 dedicated (effects_matsunaga.lua).
  b28w_phoenix = { system = "NS_gen_b28w_phoenix", tint = { 1.0, 0.5, 0.1 }, loop = true, face = true },
  b28e_chain = { system = "NS_gen_b28e_shackle", tint = { 1.0, 0.35, 0.1 }, loop = true, face = true },
  b28r_flame_aura = { system = "NS_gen_b28r_mantle", tint = { 1.0, 0.5, 0.1 }, loop = true, face = true },
  b28r_fireball = { system = "NS_gen_b28r_fireball", tint = { 1.0, 0.5, 0.1 }, loop = true, face = true },
  b28t_bolt = { system = "NS_gen_b28t_serpent", tint = { 0.9, 0.2, 0.55 } },
  b28t_hit_glow = { system = "NS_gen_b28t_serpent", tint = { 0.9, 0.2, 0.55 } },
  -- B30 柿崎景家 dedicated (effects_kakizaki.lua).
  b30w_shield_glow = { system = "NS_gen_b30w_shield", tint = { 0.4, 0.6, 1.0 }, loop = true, face = true },
  b30w_blast = { system = "NS_gen_b30w_blast", tint = { 0.4, 0.6, 1.0 } },
  b30e_burn = { system = "NS_gen_b30e_burn", tint = { 0.55, 0.2, 0.85 }, loop = true, face = true },
  b30t_burn = { system = "NS_gen_b30t_burn", tint = { 1.0, 0.3, 0.08 }, loop = true, face = true },
  b30t_slash = { system = "NS_gen_b30t_slash", tint = { 1.0, 0.3, 0.08 }, loop = true, face = true },
  -- B31 武田信玄 dedicated (effects_shingen.lua).
  b31e_arrow = { system = "NS_gen_b31e_arrow", tint = { 0.4, 0.8, 0.27 }, loop = true, face = true },
  b31r_fire_burst = { system = "NS_gen_b31r_burst", tint = { 1.0, 0.2, 0.07 } },
  b31r_foxfire_aura = { system = "NS_gen_b31r_formation", tint = { 1.0, 0.2, 0.07 }, loop = true, face = true },
  b31t_model_grow = { system = "NS_gen_b31t_grow", tint = { 1.0, 0.7, 0.3 } },
  b31t_aura = { system = "NS_gen_b31t_mountain", tint = { 1.0, 0.7, 0.3 }, loop = true, face = true },
  -- B32 上杉謙信 dedicated (effects_kenshin.lua).
  b32w_frostbite_projectile = { system = "NS_gen_b32w_bolt", tint = { 0.47, 0.73, 1.0 }, loop = true, face = true },
  b32w_frostbite = { system = "NS_gen_b32w_frozen", tint = { 0.47, 0.73, 1.0 }, loop = true, face = true },
  b32e_frozen = { system = "NS_gen_b32e_frozen", tint = { 0.47, 0.73, 1.0 }, loop = true, face = true },
  b32e_ice_path = { system = "NS_gen_b32e_path", tint = { 0.47, 0.73, 1.0 } },
  b32r_frost_burst = { system = "NS_gen_b32r_burst", tint = { 0.47, 0.73, 1.0 } },
  b32d_brand = { system = "NS_gen_b32d_brand", tint = { 1.0, 0.75, 0.25 }, loop = true, face = true },
  b32t_orb = { system = "NS_gen_b32t_avatar", tint = { 1.0, 0.75, 0.25 }, loop = true, face = true },
  b32w_haste = { system = "NS_gen_b32w_haste", tint = { 0.47, 0.73, 1.0 }, loop = true, face = true }, -- 謙信 Q haste (r4: was the shared up-arrow)
  b32d_rally = { system = "NS_gen_b32d_rally", tint = { 1.0, 0.75, 0.25 }, loop = true, face = true }, -- 謙信 X rally (r4: was the shared up-arrow)
  b32w_dash = { system = "NS_gen_b32w_dash", tint = { 1.0, 1.0, 1.0 } }, -- 謙信 Q: the way from where he set off to the target cut in the air
  b32_swing = { system = "NS_gen_b32_swing", tint = { 1.0, 1.0, 1.0 } }, -- 謙信 attack (fx_swing_uesugi_kenshin also)
  b32t_swing = { system = "NS_gen_b32t_swing", tint = { 1.0, 1.0, 1.0 } }, -- 謙信 attack while 毘沙門天 lasts (fx_swing_b32t_orb also)
  b32_strike = { system = "NS_gen_b32_strike", tint = { 0.47, 0.73, 1.0 } }, -- 謙信 attack blow (fx_strike_uesugi_kenshin also)
  b32w_impact_sound = { system = "NS_gen_b32_strike", tint = { 0.47, 0.73, 1.0 } }, -- 謙信 Q hit sound: the small ice blow (r6: its placeholder drew an orange glow on the target)
  -- B33 最上義姬 dedicated (effects_yoshihime.lua).
  b33w_bow_glow = { system = "NS_gen_b33w_bow", tint = { 0.6, 0.23, 0.87 } },
  b33e_bow_glow = { system = "NS_gen_b33e_bow", tint = { 0.8, 0.8, 0.87 } },
  b33w_arrow = { system = "NS_gen_b33w_arrow", tint = { 0.33, 0.87, 0.23 }, loop = true, face = true },
  b33e_web_projectile = { system = "NS_gen_b33e_web_bolt", tint = { 0.8, 0.8, 0.87 }, loop = true, face = true },
  b33e_web_fx = { system = "NS_gen_b33e_web", tint = { 0.8, 0.8, 0.87 }, loop = true, face = true },
  b33r_orb_projectile = { system = "NS_gen_b33r_miasma", tint = { 0.6, 0.23, 0.87 }, loop = true, face = true },
  b33r_splash_projectile = { system = "NS_gen_b33r_splash", tint = { 0.6, 0.23, 0.87 } },
  b33t_web_ground = { system = "NS_gen_b33t_web_ground", tint = { 0.8, 0.8, 0.87 } },
  b33t_spider_fall = { system = "NS_gen_b33t_fall", tint = { 0.6, 0.23, 0.87 } },
  b33t_spider_attack_gesture = { system = "NS_gen_b33t_bite", tint = { 0.4, 1.0, 0.3 } }, -- batch114: was the white placeholder disc
  -- B34 武田勝賴 dedicated (effects_katsuyori.lua).
  b34w_wild_axe = { system = "NS_gen_b34w_axe", tint = { 1.0, 0.18, 0.1 }, loop = true, face = true },
  b34e_spike_fx = { system = "NS_gen_b34e_spike", tint = { 0.8, 0.53, 0.27 }, loop = true, face = true },
  b34r_howl_glow = { system = "NS_gen_b34r_frenzy", tint = { 1.0, 0.18, 0.1 }, loop = true, face = true },
  b34t_slam = { system = "NS_gen_b34t_slam", tint = { 0.8, 0.53, 0.27 } },
  -- B35 上泉信綱 dedicated (effects_nobutsuna.lua).
  b35w_aura_fx = { system = "NS_gen_b35w_focus", tint = { 0.53, 0.73, 1.0 }, loop = true, face = true },
  b35e_sword_wave = { system = "NS_gen_b35e_wave", tint = { 0.53, 0.73, 1.0 }, loop = true, face = true },
  b35e_explosion = { system = "NS_gen_b35e_burst", tint = { 0.53, 0.73, 1.0 } },
  b35r_lifesteal = { system = "NS_gen_b35r_drink", tint = { 0.47, 0.93, 0.53 } },
  b35r_attack_gesture = { system = "NS_gen_b35r_parry", tint = { 0.6, 0.8, 1.0 } }, -- batch114: was the white placeholder disc
  b35t_ribbons = { system = "NS_gen_b35t_ribbons", tint = { 0.53, 0.73, 1.0 }, loop = true, face = true },
  -- B36 直江兼續 dedicated (effects_kanetsugu.lua).
  b36w_seal = { system = "NS_gen_b36w_seal", tint = { 1.0, 0.13, 0.17 }, loop = true, face = true },
  b36w_strike = { system = "NS_gen_b36w_strike", tint = { 1.0, 0.13, 0.17 } },
  b36e_cast = { system = "NS_gen_b36e_cast", tint = { 1.0, 0.75, 0.27 } },
  b36e_shield_fx = { system = "NS_gen_b36e_shield", tint = { 1.0, 0.75, 0.27 }, loop = true, face = true },
  b36r_strike = { system = "NS_gen_b36r_strike", tint = { 1.0, 0.13, 0.17 } },
  b36t_aura_fx = { system = "NS_gen_b36t_aizen", tint = { 1.0, 0.13, 0.17 }, loop = true, face = true },
  -- C01 明智光秀 dedicated (effects_mitsuhide.lua).
  c01w_model_arquebusier = { system = "NS_gen_c01w_frenzy", tint = { 0.87, 0.08, 0.1 } },
  c01w_blood_burst = { system = "NS_gen_c01w_burst", tint = { 0.87, 0.08, 0.1 } },
  c01e_light_strike = { system = "NS_gen_c01e_pillar", tint = { 1.0, 0.36, 0.08 } },
  c01r_weapon_glow = { system = "NS_gen_c01r_charge", tint = { 1.0, 0.3, 0.1 } },
  c01t_meteor_fly = { system = "NS_gen_c01t_meteor", tint = { 1.0, 0.36, 0.08 } },
  -- batch113: the attack windups had no effect (the engine drew a white ball there).
  c01w_slam_gesture = { system = "NS_gen_c01w_windup", tint = { 0.87, 0.08, 0.1 } },
  c01r_slam_gesture = { system = "NS_gen_c01r_windup", tint = { 1.0, 0.3, 0.1 } },
  -- C02 明智秀滿 dedicated (effects_hidemitsu.lua).
  c02w_mirage_wave = { system = "NS_gen_c02w_wave", tint = { 0.27, 0.8, 0.93 }, loop = true, face = true },
  c02w_hit = { system = "NS_gen_c02w_hit", tint = { 0.27, 0.8, 0.93 } },
  c02w_screen_flash = { system = "NS_gen_c02_mirage_flash", tint = { 0.8, 0.87, 0.97 } },
  c02r_screen_flash = { system = "NS_gen_c02_mirage_flash", tint = { 0.8, 0.87, 0.97 } },
  c02e_glowing_hands = { system = "NS_gen_c02e_hands", tint = { 0.27, 0.8, 0.93 } },
  c02e_flash_path = { system = "NS_gen_c02e_flash", tint = { 0.27, 0.8, 0.93 } },
  c02t_tempest_buff = { system = "NS_gen_c02t_tempest", tint = { 0.27, 0.8, 0.93 } },
  c02t_riptide = { system = "NS_gen_c02t_riptide", tint = { 0.27, 0.8, 0.93 } },
  c02t_execute = { system = "NS_gen_c02t_execute", tint = { 0.93, 0.1, 0.12 } },
  c02t_execute_fail = { system = "NS_gen_c02t_execute_fail", tint = { 0.8, 0.87, 0.97 } },
  -- C03 島津義弘 dedicated (effects_yoshihiro.lua).
  c03w_iron_glow = { system = "NS_gen_c03w_iron", tint = { 0.9, 0.5, 0.17 } },
  c03w_grow = { system = "NS_gen_c03w_grow", tint = { 0.9, 0.5, 0.17 } },
  c03e_thunder_clap = { system = "NS_gen_c03e_clap", tint = { 0.67, 0.6, 1.0 } },
  c03r_thunder = { system = "NS_gen_c03r_thunder", tint = { 0.67, 0.6, 1.0 } },
  c03t_hammer = { system = "NS_gen_c03t_hammer", tint = { 0.9, 0.5, 0.17 } },
  c03t_hammer_hit = { system = "NS_gen_c03t_hit", tint = { 0.9, 0.5, 0.17 } },
  -- C04 出雲阿國 dedicated (effects_okuni.lua).
  c04w_wind = { system = "NS_gen_c04w_dance", tint = { 0.93, 0.33, 0.6 } },
  c04e_steam = { system = "NS_gen_c04e_wither", tint = { 0.47, 0.67, 0.33 } },
  c04e_steam_debuff = { system = "NS_gen_c04e_withered", tint = { 0.47, 0.67, 0.33 } },
  c04r_weave_ray = { system = "NS_gen_c04r_gather", tint = { 0.6, 0.3, 0.93 } },
  c04t_music = { system = "NS_gen_c04t_music", tint = { 0.93, 0.33, 0.6 } },
  c04t_shield = { system = "NS_gen_c04t_trance", tint = { 0.93, 0.33, 0.6 } },
  c04t_zap = { system = "NS_gen_c04t_zap", tint = { 0.93, 0.33, 0.6 } },
  -- C05 前田慶次 dedicated (effects_keiji.lua).
  c05w_armlet = { system = "NS_gen_c05w_matsukaze", tint = { 0.27, 0.87, 0.53 } },
  c05e_bolt = { system = "NS_gen_c05e_bolt", tint = { 0.93, 0.83, 0.4 }, loop = true, face = true },
  c05e_impact = { system = "NS_gen_c05e_impact", tint = { 0.93, 0.83, 0.4 } },
  c05r_chain_lightning = { system = "NS_gen_c05r_chain", tint = { 0.93, 0.83, 0.4 } },
  c05r_tempest = { system = "NS_gen_c05r_shock", tint = { 0.93, 0.83, 0.4 } },
  c05t_blink_start = { system = "NS_gen_c05t_blink_start", tint = { 0.93, 0.83, 0.4 } },
  c05t_blink_end = { system = "NS_gen_c05t_blink_end", tint = { 0.93, 0.83, 0.4 } },
  c05t_eclipse_area = { system = "NS_gen_c05t_eclipse", tint = { 0.53, 0.27, 0.93 } },
  -- C06 石川五右衛門 dedicated (effects_goemon.lua).
  c06w = { system = "NS_gen_c06w_hands", tint = { 1.0, 0.78, 0.2 } },
  c06e2_burst = { system = "NS_gen_c06e_steal", tint = { 1.0, 0.78, 0.2 } },
  c06e_burst = { system = "NS_gen_c06e_gift", tint = { 1.0, 0.78, 0.2 } },
  c06t_burst = { system = "NS_gen_c06t_plunder", tint = { 1.0, 0.78, 0.2 } },
  c06t2 = { system = "NS_gen_c06t_mark", tint = { 1.0, 0.78, 0.2 } },
  -- C07 立花道雪 dedicated (effects_dosetsu.lua).
  c07w_cloud = { system = "NS_gen_c07w_strike", tint = { 0.67, 0.6, 1.0 } },
  c07r_bolt = { system = "NS_gen_c07r_bolt", tint = { 0.67, 0.6, 1.0 } },
  c07t_bolt = { system = "NS_gen_c07t_bolt", tint = { 0.67, 0.6, 1.0 } },
  c07e_beam = { system = "NS_gen_c07e_fetter", tint = { 0.67, 0.6, 1.0 } },
  c07e_spark = { system = "NS_gen_c07e_spark", tint = { 0.67, 0.6, 1.0 } },
  c07t_cloud = { system = "NS_gen_c07t_cloud", tint = { 0.4, 0.47, 0.67 } },
  c07t2_static = { system = "NS_gen_c07t_static", tint = { 0.67, 0.6, 1.0 } },
  c07d_pose_freeze = { system = "NS_gen_c07d_shield", tint = { 0.67, 0.6, 1.0 } },
  c07d_attack_pose = { system = "NS_gen_c07d_blow", tint = { 0.67, 0.6, 1.0 } },
  -- C08 加藤段藏 dedicated (effects_danzo.lua).
  c08d_vendetta_start = { system = "NS_gen_c08d_step", tint = { 0.47, 0.27, 0.73 } },
  c08d_vendetta_crit = { system = "NS_gen_c08d_crit", tint = { 0.47, 0.27, 0.73 } },
  c08w_vendetta = { system = "NS_gen_c08w_hunt", tint = { 0.87, 0.1, 0.1 } },
  c08w_poison = { system = "NS_gen_c08w_bleed", tint = { 0.87, 0.1, 0.1 } },
  c08e_quill_spray = { system = "NS_gen_c08e_spray", tint = { 0.73, 0.8, 0.93 } },
  c08e_explosion = { system = "NS_gen_c08e_hit", tint = { 0.73, 0.8, 0.93 } },
  c08r_hook_throw = { system = "NS_gen_c08r_chain", tint = { 0.73, 0.8, 0.93 } },
  c08r_chain = { system = "NS_gen_c08r_chain", tint = { 0.73, 0.8, 0.93 } },
  c08t_cheese = { system = "NS_gen_c08t_swallow", tint = { 0.47, 0.27, 0.73 } },
  c08t_no_draw = { system = "NS_gen_c08t_inside", tint = { 0.47, 0.27, 0.73 } },
  -- C09 立花誾千代 dedicated (effects_ginchiyo.lua).
  c09w_ice = { system = "NS_gen_c09w_frost", tint = { 0.47, 0.73, 1.0 } },
  c09r_ice = { system = "NS_gen_c09r_frost", tint = { 0.47, 0.73, 1.0 } },
  c09e_stomp_glow = { system = "NS_gen_c09e_heat", tint = { 1.0, 0.8, 0.4 } },
  c09r_frost_nova = { system = "NS_gen_c09r_nova", tint = { 0.47, 0.73, 1.0 } },
  c09t_burst = { system = "NS_gen_c09t_break", tint = { 0.6, 0.33, 0.93 } },
  c09t_stomp_debuff = { system = "NS_gen_c09t_broken", tint = { 0.6, 0.33, 0.93 } },
  -- C10 香宗我部親泰 dedicated (effects_chikayasu.lua).
  c10w_wave = { system = "NS_gen_c10w_wave", tint = { 0.53, 0.23, 0.87 }, loop = true, face = true },
  c10w_wave_hit = { system = "NS_gen_c10w_slowed", tint = { 0.53, 0.23, 0.87 } },
  c10e_manavoid_cast = { system = "NS_gen_c10e_cast", tint = { 0.27, 0.47, 0.97 } },
  c10e_manavoid = { system = "NS_gen_c10e_drain", tint = { 0.27, 0.47, 0.97 } },
  c10r_cleave = { system = "NS_gen_c10r_cleave", tint = { 0.73, 0.8, 0.93 } },
  c10t_cast = { system = "NS_gen_c10t_cast", tint = { 0.53, 0.23, 0.87 } },
  c10t_end = { system = "NS_gen_c10t_end", tint = { 0.53, 0.23, 0.87 } },
  c10t_shake = { system = "NS_gen_c10t_shake", tint = { 0.53, 0.23, 0.87 } },
  c10t_reflection_slow = { system = "NS_gen_c10t_slowed", tint = { 0.53, 0.23, 0.87 } },
  -- C11 立花宗茂 dedicated (effects_muneshige.lua).
  c11w_bolt = { system = "NS_gen_c11w_bolt", tint = { 0.67, 0.6, 1.0 }, loop = true, face = true },
  c11w_arc_lightning = { system = "NS_gen_c11w_arc", tint = { 0.67, 0.6, 1.0 } },
  c11w_no_draw = { system = "NS_gen_c11w_lightning", tint = { 0.67, 0.6, 1.0 } },
  c11e_static_link = { system = "NS_gen_c11e_swift", tint = { 0.67, 0.6, 1.0 } },
  c11r_shock = { system = "NS_gen_c11r_shock", tint = { 0.67, 0.6, 1.0 } },
  c11r_thunder_ring = { system = "NS_gen_c11r_ring", tint = { 0.67, 0.6, 1.0 } },
  c11t_manavoid = { system = "NS_gen_c11t_drain", tint = { 0.27, 0.47, 0.97 } },
  -- C12 大友宗麟 dedicated (effects_sorin.lua).
  c12d_portrait = { system = "NS_gen_c12d_locator", tint = { 0.27, 0.8, 0.93 } },
  c12d_matrix_grid = { system = "NS_gen_c12d_grid", tint = { 0.27, 0.8, 0.93 } },
  c12w_missile = { system = "NS_gen_c12w_missile", tint = { 1.0, 0.4, 0.13 }, loop = true, face = true },
  c12w_impact = { system = "NS_gen_c12w_impact", tint = { 1.0, 0.4, 0.13 } },
  c12e_pulse_shield = { system = "NS_gen_c12e_shield", tint = { 0.27, 0.8, 0.93 } },
  c12e_blink_start = { system = "NS_gen_c12e_blink", tint = { 0.27, 0.8, 0.93 } },
  c12e_blink_end = { system = "NS_gen_c12e_blink", tint = { 0.27, 0.8, 0.93 } },
  c12r_mask = { system = "NS_gen_c12r_mask", tint = { 0.27, 0.8, 0.93 } },
  c12t_charge = { system = "NS_gen_c12t_charge", tint = { 1.0, 0.87, 0.53 } },
  c12t_beam = { system = "NS_gen_c12t_beam", tint = { 1.0, 0.87, 0.53 }, loop = true, face = true },
  -- C13 龍造寺隆信 dedicated (effects_takanobu.lua).
  c13e_wind = { system = "NS_gen_c13e_wave", tint = { 0.4, 0.8, 0.63 }, loop = true, face = true },
  c13t_vortex = { system = "NS_gen_c13t_vortex", tint = { 0.4, 0.8, 0.63 } },
  c13r_wind_fx = { system = "NS_gen_c13r_tornado", tint = { 0.4, 0.8, 0.63 } },
  -- C14 齋藤義龍 dedicated (effects_yoshitatsu.lua).
  c14w_curse = { system = "NS_gen_c14w_curse", tint = { 0.8, 0.17, 0.47 } },
  c14e_breath = { system = "NS_gen_c14e_breath", tint = { 1.0, 0.36, 0.08 }, loop = true, face = true },
  c14e_burn = { system = "NS_gen_c14e_burn", tint = { 1.0, 0.36, 0.08 } },
  c14t_burn = { system = "NS_gen_c14t_burn", tint = { 1.0, 0.36, 0.08 } },
  c14t_dragon_model = { system = "NS_gen_c14t_dragon", tint = { 1.0, 0.36, 0.08 } },
  c14t_ground_fire = { system = "NS_gen_c14t_ground_fire", tint = { 1.0, 0.36, 0.08 } },
  -- C18～C24 dedicated (effects_c18_c24.lua).
  c18w_hold_glow = { system = "NS_gen_c18w_hold", tint = { 0.63, 0.3, 0.93 } },
  c18e_blade_glow = { system = "NS_gen_c18e_glint", tint = { 0.63, 0.3, 0.93 } },
  c18t_moonfall = { system = "NS_gen_c18t_moonfall", tint = { 0.63, 0.3, 0.93 } },
  c19w_mana_mark = { system = "NS_gen_c19w_mark", tint = { 0.93, 0.33, 0.6 } },
  c19r_dart = { system = "NS_gen_c19r_dart", tint = { 0.33, 0.87, 0.23 }, loop = true, face = true },
  c19r_poison_fx = { system = "NS_gen_c19r_poison", tint = { 0.33, 0.87, 0.23 } },
  c19d_teleport_start = { system = "NS_gen_c19d_blink", tint = { 0.93, 0.33, 0.6 } },
  c19d_teleport_end = { system = "NS_gen_c19d_blink", tint = { 0.93, 0.33, 0.6 } },
  c19t_aura_fx = { system = "NS_gen_c19t_guard", tint = { 1.0, 0.75, 0.33 } },
  c20w_flame_fx = { system = "NS_gen_c20w_guard", tint = { 1.0, 0.25, 0.08 } },
  c20w_burst = { system = "NS_gen_c20w_burst", tint = { 1.0, 0.25, 0.08 } },
  c20r_ring = { system = "NS_gen_c20r_ring", tint = { 1.0, 0.25, 0.08 } },
  c20t_transform = { system = "NS_gen_c20t_transform", tint = { 1.0, 0.25, 0.08 } },
  c20t_metamorphosis = { system = "NS_gen_c20t_oni", tint = { 1.0, 0.25, 0.08 } },
  c21w_blade_fury_fx = { system = "NS_gen_c21w_storm", tint = { 0.8, 0.87, 0.97 } },
  c21e_prison_start = { system = "NS_gen_c21e_start", tint = { 0.8, 0.87, 0.97 } },
  c21e_flash = { system = "NS_gen_c21e_flash", tint = { 0.8, 0.87, 0.97 } },
  c21r_slam_gesture = { system = "NS_gen_c21r_twin", tint = { 0.8, 0.87, 0.97 } }, -- batch114: was the white placeholder disc
  c21r_crit_sound = { system = "NS_gen_c21r_crit", tint = { 0.8, 0.87, 0.97 } }, -- batch114: the passive critical had no look
  -- C22 佐佐木小次郎 (redesign 2026-11-16, effects_sasaki.lua): the V cut, swallows, the night mist.
  c22e_voice = { system = "NS_gen_c22e_voice", tint = { 0.4, 0.8, 1.0 } },
  c22e_swallow = { system = "NS_gen_c22e_swallow", tint = { 0.4, 0.8, 1.0 }, loop = true, face = true },
  c22e_impact = { system = "NS_gen_c22e_impact", tint = { 0.4, 0.8, 1.0 } },
  c22r_crit_sound = { system = "NS_gen_c22r_crit", tint = { 1.0, 1.0, 1.0 } },
  c22w_voice = { system = "NS_gen_c22w_voice", tint = { 0.4, 0.8, 1.0 } },
  c22w_swallow_ring = { system = "NS_gen_c22w_nest", tint = { 0.4, 0.8, 1.0 } },
  c22w_hide_model = { system = "NS_gen_c22w_hidden", tint = { 0.4, 0.8, 1.0 } },
  c22t_thunder_clap = { system = "NS_gen_c22t_clap", tint = { 0.4, 0.8, 1.0 } },
  c22d_cast_sound = { system = "NS_gen_c22d_cast", tint = { 0.4, 0.8, 1.0 } },
  c22d_hand_glow = { system = "NS_gen_c22d_glow", tint = { 0.4, 0.8, 1.0 } },
  c22d_return_projectile = { system = "NS_gen_c22d_return", tint = { 0.4, 0.8, 1.0 } },
  c23w_red_aura = { system = "NS_gen_c23w_rage", tint = { 0.87, 0.08, 0.1 } },
  c23w_blood_burst = { system = "NS_gen_c23w_burst", tint = { 0.87, 0.08, 0.1 } },
  c23e_wall_hit_blood = { system = "NS_gen_c23e_wall_blood", tint = { 0.87, 0.08, 0.1 } }, -- 2026-11-17: cued at the wall segment, drawn on the foe (User.To)
  c24w_slash = { system = "NS_gen_c24w_slash", tint = { 0.33, 0.87, 0.6 } },
  c24e_hit = { system = "NS_gen_c24_hit", tint = { 0.33, 0.87, 0.6 } },
  c24r_slash = { system = "NS_gen_c24_hit", tint = { 0.33, 0.87, 0.6 } },
  c24e_chill_glow = { system = "NS_gen_c24e_chill", tint = { 0.47, 0.73, 1.0 } },
  c24t_hint = { system = "NS_gen_c24t_hint", tint = { 0.33, 0.87, 0.6 } },
  c24t_burst = { system = "NS_gen_c24t_burst", tint = { 0.33, 0.87, 0.6 } },
  -- C25 茶茶 dedicated (effects_chacha.lua).
  c25e_rupture = { system = "NS_gen_c25e_rupture", tint = { 0.87, 0.08, 0.12 } },
  c25r_chaos_bolt_burst = { system = "NS_gen_c25r_blow", tint = { 0.87, 0.08, 0.12 } },
  c25t_blood_ritual = { system = "NS_gen_c25t_blossom", tint = { 1.0, 0.47, 0.67 } },
  -- Items batch 1 dedicated (effects_items_1.lua).
  d09_lightning = { system = "NS_gen_item_d09_lightning", tint = { 0.6, 0.73, 1.0 } },
  hurricane_tornado = { system = "NS_gen_item_hurricane_shot", tint = { 0.4, 0.87, 0.67 }, loop = true, face = true },
  medusa_attack_split = { system = "NS_gen_item_hurricane_hit", tint = { 0.4, 0.87, 0.67 } },
  nyx_vendetta_start = { system = "NS_gen_item_ninja_stealth", tint = { 0.53, 0.3, 0.87 } },
  nyx_vendetta_strike = { system = "NS_gen_item_ninja_strike", tint = { 0.53, 0.3, 0.87 } },
  sakabatou_crit = { system = "NS_gen_item_sakabatou_crit", tint = { 0.87, 0.87, 0.97 } },
  skeleton_king_crit = { system = "NS_gen_item_crimson_crit", tint = { 0.9, 0.13, 0.17 } },
  skeleton_king_critical_strike = { system = "NS_gen_item_crimson_crit", tint = { 0.9, 0.13, 0.17 } },
  toxic_venom_arrow = { system = "NS_gen_item_toxic_shot", tint = { 0.33, 0.87, 0.2 }, loop = true, face = true },
  toxic_venom_impact = { system = "NS_gen_item_toxic_hit", tint = { 0.33, 0.87, 0.2 } },
  generic_lifesteal = { system = "NS_gen_item_lifesteal", tint = { 0.87, 0.17, 0.2 } },
  soul_adder_sleep_birth = { system = "NS_gen_item_sleep_start", tint = { 0.47, 0.53, 0.93 } },
  generic_sleep = { system = "NS_gen_item_sleep", tint = { 0.47, 0.53, 0.93 } },
  -- Items batch 2 dedicated (effects_items_2.lua).
  thunderstorms_cloud = { system = "NS_gen_item_storm_cloud", tint = { 0.5, 0.63, 1.0 } },
  thunderstorms_bolt = { system = "NS_gen_item_storm_bolt", tint = { 0.5, 0.63, 1.0 } },
  storm_call_lightning = { system = "NS_gen_item_heaven_thunder", tint = { 0.97, 0.87, 0.47 } },
  flood_book_water = { system = "NS_gen_item_flood", tint = { 0.2, 0.57, 1.0 } },
  item_d01_3_wind = { system = "NS_gen_item_wind_shock", tint = { 0.47, 0.93, 0.73 } },
  stinger01 = { system = "NS_gen_item_disease", tint = { 0.6, 0.93, 0.23 } },
  fire_scroll_cast = { system = "NS_gen_item_fire_scroll", tint = { 1.0, 0.4, 0.12 } },
  item_the_great_sword_of_spike = { system = "NS_gen_item_spike", tint = { 0.83, 0.87, 0.93 } },
  overflame_chaos = { system = "NS_gen_item_overflame", tint = { 1.00, 0.30, 0.08 } },
  clockwerk_para_rocket_flare_explosion = { system = "NS_gen_item_anger_blast", tint = { 1.00, 0.17, 0.07 } },
  ignite_book_blast = { system = "NS_gen_item_ignite", tint = { 1.00, 0.53, 0.13 } },
  healing_totem_relocate = { system = "NS_gen_item_totem_move", tint = { 0.27, 0.93, 0.33 } },
  ice_storm_nova = { system = "NS_gen_item_icestorm_nova", tint = { 0.53, 0.77, 1.00 } },
  frozen_ring_nova = { system = "NS_gen_item_frozen_nova", tint = { 0.27, 0.87, 1.00 } },
  fubuki_crystal_nova = { system = "NS_gen_item_fubuki_nova", tint = { 0.73, 0.67, 1.00 } },
  item_d03_fire = { system = "NS_gen_item_flame_war", tint = { 1.00, 0.33, 0.10 } },
  fire_scroll_d03 = { system = "NS_gen_item_kousetsu", tint = { 1.00, 0.67, 0.20 } },
  contemporary_armor_restore = { system = "NS_gen_item_restore", tint = { 0.93, 0.83, 0.33 } },
  reveal_map = { system = "NS_gen_item_reveal", tint = { 0.80, 0.80, 1.00 } },
  insight_gem_reveal_map = { system = "NS_gen_item_insight", tint = { 0.53, 0.93, 1.00 } },
  moon_mirror_cast = { system = "NS_gen_item_moon_cast", tint = { 0.80, 0.87, 1.00 } },
  moon_mirror_wave = { system = "NS_gen_item_moon_wave", tint = { 0.80, 0.87, 1.00 } },
  flash_ring_start = { system = "NS_gen_item_blink", tint = { 0.60, 0.87, 1.00 } },
  flash_ring_end = { system = "NS_gen_item_blink_land", tint = { 0.60, 0.87, 1.00 } },
  kaminaobi_glaive = { system = "NS_gen_item_kaminaobi", tint = { 1.00, 0.80, 0.53 } },
  flame_armor_aura = { system = "NS_gen_item_burn_armor", tint = { 1.00, 0.37, 0.10 } },
  item_the_great_silver_armor = { system = "NS_gen_item_silver_aura", tint = { 0.87, 0.90, 1.00 } },
  healing_totem_glow = { system = "NS_gen_item_totem_regen", tint = { 0.30, 0.93, 0.37 } },
  dropped_tango_aura = { system = "NS_gen_item_minion_buff", tint = { 0.63, 0.93, 0.27 } },
  izuminokami_holy_bolt = { system = "NS_gen_item_izumi_bolt", tint = { 1.00, 0.87, 0.40 } },
  bizen_holy_bolt = { system = "NS_gen_item_bizen_bolt", tint = { 0.93, 0.93, 0.53 } },
  kokumo_frost_nova = { system = "NS_gen_item_kokumo_nova", tint = { 0.40, 0.73, 1.00 } },
  nyx_mana_burn = { system = "NS_gen_item_mana_thief", tint = { 0.53, 0.30, 1.00 } },
  spell_book_hit = { system = "NS_gen_item_spellbook_hit", tint = { 0.80, 0.40, 1.00 } },
  ta_focal_base_attack_explosion = { system = "NS_gen_item_drain_hit", tint = { 1.00, 0.13, 0.20 } },
  spike_toss = { system = "NS_gen_item_spike_toss", tint = { 0.83, 0.87, 0.93 } },
  frost_nova = { system = "NS_gen_item_yubashiri_frost", tint = { 0.60, 0.87, 1.00 } },
  powershot_falcon_bow = { system = "NS_gen_item_ninja_draw", tint = { 0.60, 0.40, 1.00 } },
  magic_talisman_block = { system = "NS_gen_item_talisman_block", tint = { 0.93, 0.80, 0.40 } },
  mana_potion = { system = "NS_gen_item_meiso", tint = { 0.33, 0.53, 1.00 } },
  iron_talon = { system = "NS_gen_item_tiger", tint = { 1.00, 0.60, 0.17 } },
  reito_lantern_cast = { system = "NS_gen_item_lantern_cast", tint = { 1.00, 0.73, 0.33 } },
  fade_bolt_cast = { system = "NS_gen_item_anger_cast", tint = { 1.00, 0.17, 0.07 } },
  false_promise_heal = { system = "NS_gen_item_drain_heal", tint = { 1.00, 0.13, 0.20 } },
  item_perceive_wine = { system = "NS_gen_item_immune", tint = { 1.00, 0.83, 0.33 } },
  item_d01_overhead = { system = "NS_gen_item_mountain", tint = { 0.80, 0.57, 0.27 } },
  item_d02_overhead = { system = "NS_gen_item_windhaste", tint = { 0.47, 0.93, 0.67 } },
  item_d03_overhead = { system = "NS_gen_item_firech", tint = { 1.00, 0.37, 0.10 } },
  fire_scroll_overhead = { system = "NS_gen_item_firescroll_buff", tint = { 1.00, 0.23, 0.07 } },
  fire_scroll_d03_overhead = { system = "NS_gen_item_kousetsu_buff", tint = { 1.00, 0.67, 0.20 } },
  lone_druid_rabid_glow = { system = "NS_gen_item_sake", tint = { 1.00, 0.17, 0.17 } },
  contemporary_armor_shield = { system = "NS_gen_item_block", tint = { 0.93, 0.83, 0.33 } },
  magic_talisman_protection = { system = "NS_gen_item_amulet_ready", tint = { 0.93, 0.80, 0.40 } },
  item_spell_book_glow = { system = "NS_gen_item_logs_regen", tint = { 0.33, 0.87, 0.47 } },
  puck_dreamcoil_magic = { system = "NS_gen_item_darkarmor", tint = { 0.53, 0.27, 0.93 } },
  supressor_armor_shield = { system = "NS_gen_item_devil_shield", tint = { 0.93, 0.17, 0.40 } },
  dropped_gem_ground = { system = "NS_gen_item_meiso_regen", tint = { 0.33, 0.53, 1.00 } },
  fubuki_frost_armor = { system = "NS_gen_item_fubuki_armor", tint = { 0.73, 0.67, 1.00 } },
  flood_book_updraft = { system = "NS_gen_item_flood_walk", tint = { 0.20, 0.57, 1.00 } },
  flame_armor_burn = { system = "NS_gen_item_burnmark", tint = { 1.00, 0.33, 0.08 } },
  sukezane_poison = { system = "NS_gen_item_sukezane_poison", tint = { 0.27, 0.93, 0.13 } },
  chidori_poison = { system = "NS_gen_item_chidori_poison", tint = { 0.60, 0.30, 1.00 } },
  frozen_ring_ice = { system = "NS_gen_item_frost_legs", tint = { 0.33, 0.80, 1.00 } },
  generic_slowed_cold = { system = "NS_gen_item_cold_slow", tint = { 0.53, 0.73, 1.00 } },
  maiden_frostbite = { system = "NS_gen_item_ice_root", tint = { 0.47, 0.87, 1.00 } },
  ignite_book_flames = { system = "NS_gen_item_ignite_burn", tint = { 1.00, 0.47, 0.10 } },
  sniper_headshot_slow = { system = "NS_gen_item_headshot_slow", tint = { 0.80, 0.80, 0.87 } },
  item_the_great_silver_armor_b = { system = "NS_gen_item_blind", tint = { 0.20, 0.20, 0.30 } },
  great_sword_of_drain_ring = { system = "NS_gen_item_armor_cut", tint = { 1.00, 0.10, 0.13 } },
  necrolyte_base_attack_glow = { system = "NS_gen_item_phys_amp", tint = { 0.60, 0.13, 0.87 } },
  kisyosennfuyuzuki_bolt = { system = "NS_gen_item_fuyuzuki_bolt", tint = { 0.47, 0.80, 1.00 }, loop = true, face = true },
  storm_book_wind = { system = "NS_gen_item_storm_wind", tint = { 0.53, 0.93, 0.80 }, loop = true, face = true },
  saddle_throw = { system = "NS_gen_item_saddle", tint = { 0.87, 0.60, 0.33 }, loop = true, face = true },
  item_club_of_nebula_wave = { system = "NS_gen_item_nebula_wave", tint = { 0.67, 0.40, 1.00 }, loop = true, face = true },
  ice_storm_blade = { system = "NS_gen_item_ice_blade", tint = { 0.60, 0.87, 1.00 }, loop = true, face = true },
  blowgun_dart = { system = "NS_gen_item_dart", tint = { 0.53, 0.87, 0.27 }, loop = true, face = true },
  commander_of_fan_wave = { system = "NS_gen_item_fan_wave", tint = { 0.93, 0.87, 0.67 }, loop = true, face = true },
  great_dragon_breath = { system = "NS_gen_item_dragon_breath", tint = { 1.00, 0.30, 0.07 }, loop = true, face = true },
  big_tachi_crit_blur = { system = "NS_gen_item_crit_ready", tint = { 0.93, 0.93, 1.00 } },
  blowgun_shot = { system = "NS_gen_item_blowgun_shot", tint = { 0.53, 0.87, 0.27 } },
  ninja2_burrow_crater = { system = "NS_gen_item_burrow", tint = { 0.53, 0.40, 0.23 } },
  black_hole_loop = { system = "NS_gen_item_black_hole", tint = { 0.47, 0.20, 0.87 } },
  dragon_knight_breath_fire = { system = "NS_gen_item_nebula_breath", tint = { 1.00, 0.33, 0.17 } },
  axe_battle_hunger_flames = { system = "NS_gen_item_hunger_flame", tint = { 1.00, 0.27, 0.07 } },
  item_the_great_sword_of_hurricane = { system = "NS_gen_item_hurricane_field", tint = { 0.47, 0.93, 0.67 } },
  viper_poison_debuff = { system = "NS_gen_item_soul_root", tint = { 0.30, 0.80, 0.33 } },
  new_moon_debuff = { system = "NS_gen_item_new_moon", tint = { 0.33, 0.20, 0.67 } },
  ronin_jitte_shield = { system = "NS_gen_item_jitte_shield", tint = { 0.80, 0.83, 0.93 } },
  reito_lantern_wave = { system = "NS_gen_item_lantern_wave", tint = { 1.00, 0.73, 0.33 } },
  supressor_armor = { system = "NS_gen_item_suppress", tint = { 0.87, 0.20, 0.40 } },
  zimbabwe_shield = { system = "NS_gen_item_zimbabwe", tint = { 0.33, 0.93, 0.40 } },
  hurricane_pike = { system = "NS_gen_item_pike", tint = { 0.47, 0.93, 0.67 } },
  perceive_wine = { system = "NS_gen_item_wine", tint = { 1.00, 0.87, 0.47 } },
  gleipnir_root = { system = "NS_gen_item_gleipnir_root", tint = { 1.00, 0.80, 0.33 } },
  gleipnir_projectile = { system = "NS_gen_item_gleipnir_shot", tint = { 1.00, 0.80, 0.33 }, loop = true, face = true },
  frozen_ring_burst = { system = "NS_gen_item_frozen_book", tint = { 0.33, 0.80, 1.00 } },
  earth_splitter_cast = { system = "NS_gen_item_earth_wall", tint = { 0.80, 0.53, 0.27 } },
  a07t2 = { system = "NS_gen_item_thunderbook", tint = { 0.67, 0.73, 1.00 } },
  mass_teleport_target = { system = "NS_gen_item_teleport_target", tint = { 0.53, 0.53, 1.00 } },
  a12t2 = { system = "NS_gen_item_jitte_throw", tint = { 0.80, 0.83, 0.93 }, loop = true, face = true },
  red_lightning_bolt = { system = "NS_gen_item_red_thunder", tint = { 1.0, 0.2, 0.17 } },
  rockfall_meteor = { system = "NS_gen_item_rockfall", tint = { 0.87, 0.5, 0.23 } },
  snapjaw_rocket_explosion = { system = "NS_gen_item_napalm", tint = { 1.0, 0.43, 0.1 } },
  shuriken_projectile = { system = "NS_gen_item_shuriken", tint = { 0.8, 0.87, 0.97 }, loop = true, face = true },
  rations_restore = { system = "NS_gen_item_rations", tint = { 0.47, 0.93, 0.33 } },
  nyx_mana_burn_flames = { system = "NS_gen_item_mana_burn", tint = { 0.33, 0.43, 1.0 } },
  -- batch115 (2026-11-20): the last placeholder discs and rings (scripts/cue_placeholder_scan.lua).
  a22w_spin_gesture = { system = "NS_gen_a22w_spinup", tint = { 1.0, 0.25, 0.1 } }, -- batch115: was the placeholder
  a28r_gesture = { system = "NS_gen_a28r_beckon", tint = { 0.6, 0.55, 0.25 } }, -- batch115: was the placeholder
  a31w_cast_gesture = { system = "NS_gen_a31w_volley", tint = { 0.25, 0.6, 1.0 } }, -- batch115: was the placeholder
  a32w_leap_gesture = { system = "NS_gen_a32w_takeoff", tint = { 0.6, 0.3, 1.0 } }, -- batch115: was the placeholder
  a33t_attack_gesture = { system = "NS_gen_a33t_order", tint = { 0.3, 0.65, 1.0 } }, -- batch115: was the placeholder
  b10e_hit_sound = { system = "NS_gen_b10e_hit", tint = { 0.6, 0.2, 0.9 } }, -- batch115: was the placeholder
  b10w_exorcism_sound = { system = "NS_gen_b10w_haunt", tint = { 0.6, 0.45, 1.0 }, loop = true, face = true }, -- batch115: was the placeholder
  b33e_impact_sound = { system = "NS_gen_b33e_hit", tint = { 0.8, 0.8, 0.87 } }, -- batch115: was the placeholder
  b33t_spider_run_gesture = { system = "NS_gen_b33t_skitter", tint = { 0.6, 0.23, 0.87 } }, -- batch115: was the placeholder
  b33w_impact_sound = { system = "NS_gen_b33w_hit", tint = { 0.33, 0.87, 0.23 } }, -- batch115: was the placeholder
  b34w_hit_sound = { system = "NS_gen_b34w_hit", tint = { 1.0, 0.18, 0.1 } }, -- batch115: was the placeholder
  b36r_attack_gesture = { system = "NS_gen_b36r_roar", tint = { 1.0, 0.13, 0.17 } }, -- batch115: was the placeholder
  brave_ring_slam_gesture = { system = "NS_gen_item_brave_ring", tint = { 1.0, 0.75, 0.25 } }, -- batch115: was the placeholder
  c02t_echo_slam_gesture = { system = "NS_gen_c02t_surge", tint = { 0.27, 0.8, 0.93 } }, -- batch115: was the placeholder
  c02t_leap_gesture = { system = "NS_gen_c02t_gather", tint = { 0.27, 0.8, 0.93 } }, -- batch115: was the placeholder
  c08r_cast_gesture = { system = "NS_gen_c08r_windup", tint = { 0.47, 0.27, 0.73 } }, -- batch115: was the placeholder
  c14w_cast_gesture = { system = "NS_gen_c14w_hex", tint = { 0.8, 0.17, 0.47 } }, -- batch115: was the placeholder
  c16r_exorcism_sound = { system = "NS_gen_c16r_haunt", tint = { 0.3, 1.0, 0.9 }, loop = true, face = true }, -- batch115: was the placeholder
  c23t_swap_gesture = { system = "NS_gen_c23t_swap", tint = { 0.87, 0.08, 0.1 } }, -- batch115: was the placeholder
}
