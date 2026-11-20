-- The ALICE types carried over to the rest of the generated effects (vfx batches 176 on, after the six shape classes of
-- batches 167-173; docs/plans/2026-11-12-vfx-shape-inventory.md). Loaded last, so a system listed here replaces the
-- older shape the hero or item file wrote. Each row names the system, the kit type its need calls for (the needs table
-- docs/plans/2026-11-12-vfx-shape-needs.tsv) and the colour it already had (its registry tint); `col` is that colour
-- saturated the alice-vfx way: the strongest channel to 4, the weaker ones pressed down (t / max) ^ 2.5, so a hue reads
-- as a hue on a sunny map rather than going white.
local K = require("fx_gen.kit")

local function saturate(t)
  local m = math.max(t[1], t[2], t[3], 0.001)
  local col = {}
  for i = 1, 3 do col[i] = math.floor(4.0 * (t[i] / m) ^ 2.5 * 100 + 0.5) / 100 end
  return col
end

-- 7.6 (2026-11-17): 親泰 (C10) and 宗麟 (C12) are drawn here, so their 7.6 looks (kit.lua K.v76_*) ride on these rows;
-- the same looks as V_C10 / V_C12 in effects_chikayasu.lua / effects_sorin.lua.
local V_C10 = { ground = { 0.6, 0.5, 0.75 }, smoke = { 0.22, 0.12, 0.35 } }
local V_C12 = { ground = { 0.64, 0.72, 0.74 }, smoke = { 0.12, 0.22, 0.26 } }
local function ult(v) return K.v(v, { ult = true }) end

-- kind -> function(L, name, comment, tint, col, o)
local KINDS = {
  hit = function(L, name, comment, tint, col, o)
    return K.ahit(L, { v76 = o.v76, name = name, comment = comment, tint = tint, col = col, flare = { size = o.size or 130 }, sparks = o.sparks or 14, z = o.z or 95, dur = 0.7 })
  end,
  debuff = function(L, name, comment, tint, col, o)
    return K.adebuff(L, { v76 = o.v76, name = name, comment = comment, tint = tint, col = col, smoke_k = 0.8, drift = o.drift or -60, symbol = o.symbol, symbol_up = o.symbol_up,
      flare_mat = o.flare_mat })
  end,
  buff = function(L, name, comment, tint, col, o)
    return K.abuff(L, { v76 = o.v76, name = name, comment = comment, tint = tint, col = col, symbol = o.symbol or "gen_alice_chevrons" })
  end,
  cast = function(L, name, comment, tint, col, o)
    return K.acast(L, { v76 = o.v76, name = name, comment = comment, tint = tint, col = col, z = o.z or 110 })
  end,
  area = function(L, name, comment, tint, col, o)
    -- the edge only when the runtime sent the skill's radius; without one the burst keeps to a 320 cm body-sized default
    return K.aarea(L, { name = name, comment = comment, tint = tint, col = col, fallback = o.fallback or 320, bubbles = o.bubbles or 14, only_real = true, tick = o.tick })
  end,
  flight = function(L, name, comment, tint, col, o)
    return K.aflight(L, { v76 = o.v76, no_dark = o.no_dark, name = name, comment = comment, tint = tint, col = col, z = o.z or 100, head = o.head or 60, streak = o.streak or 240, flame = o.flame })
  end,
  dodge = function(L, name, comment, tint, col, o)
    return K.adodge(L, { name = name, comment = comment, tint = tint, col = col })
  end,
  summon = function(L, name, comment, tint, col, o)
    return K.asummon(L, { name = name, comment = comment, tint = tint, col = col })
  end,
}
local WHAT = {
  hit = "a hit (ALICE Basic_Hit)", debuff = "a debuff (ALICE Debuff_*)", buff = "a buff (ALICE SmokeBuff_L / Item132_Heal)",
  cast = "a cast (ALICE Shibako_CastSpell)", area = "an area burst (ALICE ElectricBall / Virus_Explosion)",
  flight = "a flight (ALICE SubProjectile / CommonProjectile)", dodge = "a blink or dodge (ALICE Shibako_Dodge)", summon = "something called in (ALICE Drone_Spawn)",
}

-- { system, kind, tint, options }, batch by batch.
local ROWS = {
  -- batch 176: 大谷吉繼 (otani_yoshitsugu, A12)
  { "NS_gen_a12f_arrow", "flight", { 0.4, 1.0, 0.85 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_a12r_awe", "area", { 0.4, 1.0, 0.85 } },
  { "NS_gen_a12r_daze", "debuff", { 0.4, 1.0, 0.85 }, { flare_mat = "gen_alice_star4", drift = 60 } },
  { "NS_gen_a12w_hit", "hit", { 0.4, 1.0, 0.85 } },
  { "NS_gen_a12w_flash", "area", { 0.4, 1.0, 0.85 } },
  { "NS_gen_a12w_pull", "area", { 0.4, 1.0, 0.85 } },
  { "NS_gen_a12d_ready", "cast", { 0.4, 1.0, 0.85 } },
  { "NS_gen_a12t_cast", "cast", { 0.4, 1.0, 0.85 } },
  -- batch 177: 佐久間盛政 (sakuma_morimasa)
  { "NS_gen_a24_blood_spray", "area", { 1, 0.1, 0.05 } },
  { "NS_gen_a24d_shield", "area", { 1, 0.1, 0.05 } },
  { "NS_gen_a24e_strike", "hit", { 1, 0.1, 0.05 } },
  { "NS_gen_a24r_cast", "area", { 1, 0.1, 0.05 } },
  { "NS_gen_a24t_slam", "area", { 1, 0.1, 0.05 } },
  { "NS_gen_a24w_shot", "flight", { 1, 0.1, 0.05 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_a24w_cast", "cast", { 1, 0.1, 0.05 } },
  { "NS_gen_a24w_impact", "area", { 1, 0.1, 0.05 } },
  -- batch 178: 風魔小太郎 (fuma_kotaro); left as they were: b02e_flame / b02e_trail (fire left on the ground as he
  -- moves, not a buff) and b02r_shuriken (its flight never showed in the recording)
  { "NS_gen_b02w_haze", "hit", { 0.6, 0.45, 0.9 } },
  { "NS_gen_b02d_stealth", "buff", { 0.6, 0.45, 0.9 } },
  { "NS_gen_b02d_vanish", "cast", { 0.6, 0.45, 0.9 } },
  { "NS_gen_b02r_trap", "debuff", { 0.85, 0.9, 1 } },
  { "NS_gen_b02t_crackle", "debuff", { 0.55, 0.6, 1 } },
  -- batch 179: 竹中重治 (takenaka_shigeharu)
  { "NS_gen_a04d_chill", "debuff", { 0.5, 0.85, 1 } },
  { "NS_gen_a34w_ice_block", "debuff", { 0.5, 0.85, 1 } },
  { "NS_gen_a04r_crystal_nova", "cast", { 0.5, 0.85, 1 } },
  { "NS_gen_a04r_frost_shield", "buff", { 0.5, 0.85, 1 } },
  { "NS_gen_a04t_gust", "area", { 0.6, 0.9, 1 } },
  { "NS_gen_a04t_snowed", "debuff", { 0.6, 0.9, 1 } },
  { "NS_gen_a04t_snow_field", "area", { 0.6, 0.9, 1 } },
  { "NS_gen_a04t_call", "cast", { 0.6, 0.9, 1 } },
  -- batch 180: 織田信長 (oda_nobunaga)
  { "NS_gen_a25d_tenka", "cast", { 1, 0.75, 0.3 } },
  { "NS_gen_a25t_tornado", "area", { 1, 0.1, 0.15 } },
  { "NS_gen_a25e_thorns", "area", { 1, 0.1, 0.15 } },
  { "NS_gen_a25t_cast", "area", { 1, 0.1, 0.15 } },
  { "NS_gen_a25t_barrier", "buff", { 1, 0.1, 0.15 } },
  { "NS_gen_a25w_bolt", "flight", { 0.75, 0.6, 1 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_a25w_cast", "cast", { 0.75, 0.6, 1 } },
  { "NS_gen_a25w_hit", "hit", { 0.75, 0.6, 1 } },
  -- batch 181: 大熊朝秀 (okuma_tomohide)
  { "NS_gen_b26e_swell", "cast", { 1, 0.1, 0.05 } },
  { "NS_gen_b26d_clap", "area", { 0.55, 0.6, 1 } },
  { "NS_gen_b26e_fury", "buff", { 1, 0.1, 0.05 } },
  { "NS_gen_b26t_burst", "cast", { 1, 0.6, 0.15 } },
  { "NS_gen_b26t_wings", "buff", { 1, 0.6, 0.15 } },
  { "NS_gen_b26w_charge", "buff", { 1, 0.32, 0.05 } },
  { "NS_gen_b26w_pulse", "area", { 1, 0.32, 0.05 } },
  { "NS_gen_b26w_burn", "hit", { 1, 0.32, 0.05 } },
  -- batch 182: 毛利元就 (mori_motonari)
  { "NS_gen_b05e_bolt", "hit", { 0.55, 0.6, 1 } },
  { "NS_gen_b05e_cast", "area", { 0.55, 0.6, 1 } },
  { "NS_gen_b05e_precast", "area", { 0.55, 0.6, 1 } },
  { "NS_gen_b05e_wrath", "debuff", { 0.55, 0.6, 1 } },
  { "NS_gen_b05r_armor", "buff", { 1, 0.8, 0.35 } },
  { "NS_gen_b05r_bolt", "hit", { 1, 0.8, 0.35 } },
  { "NS_gen_b05t_blind", "debuff", { 1, 0.8, 0.35 } },
  { "NS_gen_b05t_burst", "area", { 0.55, 0.6, 1 } },
  -- batch 183: 最上義姬 (mogami_yoshihime)
  { "NS_gen_b33e_bow", "cast", { 0.8, 0.8, 0.87 } },
  { "NS_gen_b33e_web", "debuff", { 0.8, 0.8, 0.87 } },
  { "NS_gen_b33e_web_bolt", "flight", { 0.8, 0.8, 0.87 }, { no_dark = true } }, -- batch116: no dark glow in the air (7.6 rule 8)
  { "NS_gen_b33r_miasma", "buff", { 0.6, 0.23, 0.87 } },
  { "NS_gen_aura_sigil", "debuff", { 0.75, 0.35, 1 } },
  { "NS_gen_b33w_bow", "cast", { 0.6, 0.23, 0.87 } },
  -- batch 184: 宇喜多秀家 (ukita_hideie)
  { "NS_gen_a23t_cast", "hit", { 0.6, 0.8, 1 } },
  { "NS_gen_a23e_chain", "debuff", { 1, 0.15, 0.45 } },
  { "NS_gen_a23e_break", "cast", { 1, 0.15, 0.45 } },
  { "NS_gen_a23r_burn", "debuff", { 0.25, 1, 0.75 } },
  -- a23r_meteors fires every 0.3 s: an area burst (0.8 s) would stack, so each wave is one hit (alice-vfx: a periodic
  -- layer lives no longer than its interval)
  { "NS_gen_a23r_meteors", "hit", { 0.25, 1, 0.75 }, { size = 220, sparks = 10 } },
  { "NS_gen_a23t_yomi", "debuff", { 0.6, 0.8, 1 } },
  { "NS_gen_a23w_burst", "hit", { 1, 0.15, 0.45 } },
  { "NS_gen_a23w_inject", "hit", { 1, 0.15, 0.45 } },
  -- batch 185: 濃姬 (nohime)
  { "NS_gen_a26t_big_boom", "area", { 1, 0.35, 0.3 } },
  { "NS_gen_a26t_small_boom", "area", { 1, 0.35, 0.3 } },
  { "NS_gen_a26t_bomb", "flight", { 1, 0.35, 0.3 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_a26t_ready", "buff", { 1, 0.35, 0.3 } },
  { "NS_gen_a26t_small_bomb", "flight", { 1, 0.35, 0.3 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_a26w_hit", "hit", { 1, 0.35, 0.3 } },
  -- batch 186: 明智秀滿 (akechi_hidemitsu)
  { "NS_gen_c02t_riptide", "hit", { 0.27, 0.8, 0.93 } },
  { "NS_gen_c02e_hands", "buff", { 0.27, 0.8, 0.93 } },
  { "NS_gen_c02_mirage_flash", "hit", { 0.8, 0.87, 0.97 } },
  { "NS_gen_c02t_execute_fail", "hit", { 0.8, 0.87, 0.97 } },
  { "NS_gen_c02t_tempest", "buff", { 0.27, 0.8, 0.93 } },
  { "NS_gen_c02w_hit", "hit", { 0.27, 0.8, 0.93 } },
  -- batch 187: 立花道雪 (tachibana_dosetsu)
  { "NS_gen_c07d_blow", "cast", { 0.67, 0.6, 1 } },
  { "NS_gen_c07d_shield", "buff", { 0.67, 0.6, 1 } },
  { "NS_gen_c07e_fetter", "debuff", { 0.67, 0.6, 1 } },
  { "NS_gen_c07e_spark", "cast", { 0.67, 0.6, 1 } },
  { "NS_gen_c07t_static", "debuff", { 0.67, 0.6, 1 } },
  -- batch 188: 加藤段藏 (kato_danzo)
  { "NS_gen_c08d_step", "buff", { 0.47, 0.27, 0.73 } },
  { "NS_gen_c08e_hit", "hit", { 0.73, 0.8, 0.93 } },
  { "NS_gen_c08t_inside", "debuff", { 0.47, 0.27, 0.73 } },
  { "NS_gen_c08w_hunt", "cast", { 0.87, 0.1, 0.1 } },
  -- batch 189: 香宗我部親泰 (kosokabe_chikayasu)
  { "NS_gen_c10e_cast", "hit", { 0.27, 0.47, 0.97 }, { v76 = V_C10 } },
  { "NS_gen_c10r_cleave", "hit", { 0.73, 0.8, 0.93 }, { v76 = V_C10 } },
  { "NS_gen_c10e_drain", "hit", { 0.27, 0.47, 0.97 }, { v76 = V_C10 } },
  { "NS_gen_c10t_slowed", "debuff", { 0.53, 0.23, 0.87 }, { v76 = V_C10 } },
  { "NS_gen_c10t_shake", "hit", { 0.53, 0.23, 0.87 }, { v76 = V_C10 } },
  { "NS_gen_c10w_wave", "flight", { 0.53, 0.23, 0.87 }, { v76 = V_C10 } },
  { "NS_gen_c10w_slowed", "debuff", { 0.53, 0.23, 0.87 }, { v76 = V_C10 } },
  -- batch 190: 大友宗麟 (otomo_sorin)
  { "NS_gen_c12r_mask", "buff", { 0.27, 0.8, 0.93 }, { v76 = V_C12 } },
  { "NS_gen_c12t_beam", "flight", { 1, 0.87, 0.53 }, { v76 = V_C12 } },
  { "NS_gen_c12w_impact", "hit", { 1, 0.4, 0.13 }, { v76 = V_C12 } },
  { "NS_gen_c12d_grid", "cast", { 0.27, 0.8, 0.93 }, { v76 = V_C12 } },
  { "NS_gen_c12d_locator", "debuff", { 0.27, 0.8, 0.93 } },
  { "NS_gen_c12e_shield", "buff", { 0.27, 0.8, 0.93 }, { v76 = V_C12 } },
  { "NS_gen_c12t_charge", "cast", { 1, 0.87, 0.53 }, { v76 = K.v(V_C12, { ult = true, no_ground = true }) } }, -- batch119b: no untextured floor press
  { "NS_gen_c12w_missile", "flight", { 1, 0.4, 0.13 }, { v76 = V_C12 } },
  -- batch 191: 阿市 (oichi); her own rows went with her redesign (2026-11-13), the shared heal stays
  { "NS_gen_heal", "hit", { 0.3, 1, 0.4 } },
  -- batch 192: 德川家康 (tokugawa_ieyasu)
  { "NS_gen_a01w_divine", "area", { 1, 0.85, 0.45 } },
  { "NS_gen_a01e_bound", "debuff", { 1, 0.7, 0.3 } },
  { "NS_gen_a01r_strike", "hit", { 0.4, 0.65, 1 } },
  { "NS_gen_a01w_favour", "buff", { 1, 0.85, 0.45 } },
  { "NS_gen_a01d_restore", "cast", { 1, 0.85, 0.45 } },
  { "NS_gen_a01e_net_land", "area", { 1, 0.7, 0.3 } },
  -- batch 193: 平手政秀 (hirate_masahide)
  { "NS_gen_a10e_hit_burst", "hit", { 1, 0.9, 0.55 } },
  { "NS_gen_a10e_sword_wave", "flight", { 1, 0.9, 0.55 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_a10t_quake", "area", { 1, 0.55, 0.15 }, { tick = 0.5 } },
  { "NS_gen_a10w_phase_cast", "hit", { 1, 0.8, 0.35 } },
  { "NS_gen_a10w_statue", "buff", { 1, 0.8, 0.35 } },
  -- batch 194: 森蘭丸 (mori_ranmaru)
  { "NS_gen_a31t_split_hit", "hit", { 0.26, 0.72, 1 } },
  { "NS_gen_a31r_arrow", "flight", { 0.4, 0.7, 1 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_a31r_impact", "hit", { 0.4, 0.7, 1 } },
  { "NS_gen_a31t_split_arrow", "flight", { 0.55, 0.6, 1 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  -- batch 195: 前田慶次 (maeda_keiji)
  { "NS_gen_c05e_impact", "hit", { 0.93, 0.83, 0.4 } },
  { "NS_gen_c05e_bolt", "flight", { 0.93, 0.83, 0.4 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_c05r_shock", "debuff", { 0.93, 0.83, 0.4 } },
  { "NS_gen_c05t_eclipse", "area", { 0.53, 0.27, 0.93 } },
  { "NS_gen_c05w_matsukaze", "buff", { 0.27, 0.87, 0.53 } },
  -- batch 196: 石川數正 (ishikawa_kazumasa)
  { "NS_gen_a03e_from_spider", "cast", { 0.7, 0.4, 1 } },
  { "NS_gen_a03e_to_spider", "cast", { 0.7, 0.4, 1 } },
  { "NS_gen_a03e_spider", "buff", { 0.7, 0.4, 1 } },
  { "NS_gen_a03r_venom", "debuff", { 0.6, 1, 0.2 } },
  { "NS_gen_a03w_infest", "debuff", { 0.6, 1, 0.2 } },
  { "NS_gen_a03w_gu", "flight", { 0.6, 1, 0.2 } , { no_dark = true } }, -- batch117: no dark glow in the air (7.6 rule 8)
  { "NS_gen_item_lifesteal", "cast", { 0.87, 0.17, 0.2 } },
}

return function(E)
  for _, row in ipairs(ROWS) do
    local name, kind, tint, o = row[1], row[2], row[3], row[4] or {}
    local key = name:gsub("^NS_gen_", "")
    assert(E[key], "effects_alice: no effect " .. key .. " to replace")
    assert(KINDS[kind], "effects_alice: unknown kind " .. kind)
    local col = saturate(tint)
    E[key] = function(L)
      return KINDS[kind](L, name, ("%s, %s; carried over in the ALICE batches."):format(name, WHAT[kind]), tint, col, o)
    end
  end
end
