# 全英雄依武器分組動補：對應表與缺口（武器動補 session，2026-11-17）

使用者：「目前我要改的流程就是 所有人的動作要依武器分別動補」。資料來源：`scripts/flowhmr_styles.lua`（M.HEROES、M.WEAPONS、M.GRIP_OF）、`scripts/lua_data/templates/moba_tripo_hero_visuals.lua`（weapons）、`scripts/flowhmr_clip.lua` 第 314 行（類別對應到 prop_track kind）、`scripts/flowhmr_ue_retarget.py`（TIP_SIGN、EDGE_AXIS）。共 97 位英雄。

## 各類別缺口

| 類別 | 英雄數 | 遊戲有武器 mesh | 握法提示詞（GRIP_OF） | prop_track kind | tip_sign | 缺什麼 |
|---|---|---|---|---|---|---|
| katana | 37 | 6（weapon_katana） | blade | blade | 有 | 31 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表） |
| fan | 14 | 0（—） | - | haft | 無 | 14 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表）；沒有任何 mesh，TIP_SIGN 也沒有；kind 落到 haft，要新增專用 kind；扇子短小，木色遮罩難抓，建議改色重拍＋新 kind |
| tanto | 8 | 0（—） | blade | blade | 無 | 8 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表）；沒有任何 mesh，TIP_SIGN 也沒有 |
| great_spear | 7 | 2（weapon_tonbokiri） | pole | spear | 有 | 5 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表） |
| staff | 7 | 0（—） | pole | haft | 無 | 7 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表）；沒有任何 mesh，TIP_SIGN 也沒有 |
| cross_spear | 4 | 2（weapon_jumonji） | pole | spear | 有 | 2 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表） |
| unarmed | 4 | 0（—） | - | 無道具 | 不需要 | 無道具，只做身體動補（不需武器軸） |
| war_axe | 4 | 4（weapon_war_axe） | axe | haft | 有 | — |
| naginata | 3 | 0（—） | pole | haft | 無 | 3 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表）；沒有任何 mesh，TIP_SIGN 也沒有；長柄刀：刀刃朝向（EDGE_AXIS）未定義 |
| nodachi | 2 | 0（—） | blade | blade | 無 | 2 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表）；沒有任何 mesh，TIP_SIGN 也沒有；長柄刀：刀刃朝向（EDGE_AXIS）未定義 |
| caster | 2 | 0（—） | caster | 無道具 | 不需要 | 無道具，只做身體動補（不需武器軸） |
| bow | 1 | 1（weapon_yumi） | bow | bow | 有 | — |
| club | 1 | 0（—） | axe | haft | 無 | 1 位沒有武器 mesh／grip（要先產 Tripo 靜態武器並寫進 weapons 表）；沒有任何 mesh，TIP_SIGN 也沒有 |
| dual_pistol | 1 | 1（weapon_flintlock） | gun | haft | 有 | kind 落到 haft，要新增專用 kind；雙手各一把槍，kind 應為 gun、要支援雙手 |
| matchlock | 1 | 1（weapon_matchlock） | gun | gun | 有 | — |
| short_bow | 1 | 1（weapon_hankyu） | bow | bow | 有 | — |

## 英雄 → 類別 → mesh（已做完或進行中的英雄標 ★）

| 英雄 | 類別 | 握法 | 遊戲 mesh |
|---|---|---|---|
| akechi_hidemitsu | katana | blade | (無) |
| akechi_mitsuhide | katana | blade | (無) |
| ★ asai_nagamasa | katana | blade | weapon_katana |
| ★ date_masamune | katana | blade | weapon_katana |
| hachisuka_masakatsu | katana | blade | (無) |
| hashiba_hideyoshi | katana | blade | (無) |
| hirate_masahide | katana | blade | (無) |
| imagawa_yoshimoto | katana | blade | (無) |
| inaba_ittetsu | katana | blade | (無) |
| ishikawa_kazumasa | katana | blade | (無) |
| kamiizumi_nobutsuna | katana | blade | (無) |
| katakura_kagetsuna | katana | blade | (無) |
| kobayakawa_takakage | katana | blade | (無) |
| kosokabe_chikayasu | katana | blade | (無) |
| kuki_yoshitaka | katana | blade | (無) |
| maeno_nagayasu | katana | blade | (無) |
| miyamoto_musashi | katana | blade | (無) |
| miyoshi_nagayoshi | katana | blade | (無) |
| mori_ranmaru | katana | blade | (無) |
| naoe_kanetsugu | katana | blade | (無) |
| niwa_nagahide | katana | blade | (無) |
| oda_nobunaga | katana | blade | (無) |
| ryuzoji_takanobu | katana | blade | (無) |
| saito_dosan | katana | blade | (無) |
| saito_tomonobu | katana | blade | (無) |
| sakakibara_yasumasa | katana | blade | (無) |
| ★ sasaki_kojiro | katana | blade | weapon_katana |
| sassa_narimasa | katana | blade | (無) |
| sengoku_hidehisa | katana | blade | (無) |
| shima_sakon | katana | blade | (無) |
| tachibana_dosetsu | katana | blade | (無) |
| tachibana_ginchiyo | katana | blade | (無) |
| tachibana_muneshige | katana | blade | (無) |
| tokugawa_ieyasu | katana | blade | weapon_katana |
| uesugi_kenshin | katana | blade | weapon_katana |
| yagyu_muneyoshi | katana | blade | (無) |
| yamagata_masakage | katana | blade | weapon_katana |
| ashikaga_yoshiaki | fan | - | (無) |
| chacha | fan | - | (無) |
| honda_masanobu | fan | - | (無) |
| ise_hime | fan | - | (無) |
| ishida_mitsunari | fan | - | (無) |
| izumo_no_okuni | fan | - | (無) |
| kuroda_yoshitaka | fan | - | (無) |
| matsunaga_hisahide | fan | - | (無) |
| mori_motonari | fan | - | (無) |
| sanada_masayuki | fan | - | (無) |
| takeda_shingen | fan | - | (無) |
| takenaka_shigeharu | fan | - | (無) |
| ukita_hideie | fan | - | (無) |
| usami_sadamitsu | fan | - | (無) |
| fuma_kotaro | tanto | blade | (無) |
| hattori_hanzo | tanto | blade | (無) |
| kato_danzo | tanto | blade | (無) |
| kirigakure_saizo | tanto | blade | (無) |
| mochizuki_chiyome | tanto | blade | (無) |
| momochi_sandayu | tanto | blade | (無) |
| nene | tanto | blade | (無) |
| takigawa_kazumasu | tanto | blade | (無) |
| baba_nobufusa | great_spear | pole | (無) |
| ★ honda_tadakatsu | great_spear | pole | weapon_tonbokiri |
| ii_naomasa | great_spear | pole | (無) |
| maeda_keiji | great_spear | pole | weapon_tonbokiri |
| sakai_tadatsugu | great_spear | pole | (無) |
| takeda_katsuyori | great_spear | pole | (無) |
| torii_mototada | great_spear | pole | (無) |
| honganji_kennyo | staff | pole | (無) |
| koihime | staff | pole | (無) |
| otani_yoshitsugu | staff | pole | (無) |
| otomo_sorin | staff | pole | (無) |
| taigen_sessai | staff | pole | (無) |
| yamamoto_kansuke | staff | pole | (無) |
| zuiryuin_nisshu | staff | pole | (無) |
| akiyama_nobutomo | cross_spear | pole | (無) |
| kato_kiyomasa | cross_spear | pole | (無) |
| maeda_toshiie | cross_spear | pole | weapon_jumonji |
| ★ sanada_yukimura | cross_spear | pole | weapon_jumonji |
| chosokabe_motochika | unarmed | - | (無) |
| kashin_koji | unarmed | - | (無) |
| saito_yoshitatsu | unarmed | - | (無) |
| shibata_katsuie | unarmed | - | (無) |
| kojima_sadaoki | war_axe | axe | weapon_war_axe |
| murakami_yoshikiyo | war_axe | axe | weapon_war_axe |
| okuma_tomohide | war_axe | axe | weapon_war_axe |
| shimazu_yoshihiro | war_axe | axe | weapon_war_axe |
| kikuhime | naginata | pole | (無) |
| matsuhime | naginata | pole | (無) |
| mogami_yoshihime | naginata | pole | (無) |
| kakizaki_kageie | nodachi | blade | (無) |
| sakuma_morimasa | nodachi | blade | (無) |
| oichi | caster | caster | (無) |
| omatsu | caster | caster | (無) |
| inahime | bow | bow | weapon_yumi |
| ishikawa_goemon | club | axe | (無) |
| nohime | dual_pistol | gun | weapon_flintlock |
| ★ saika_magoichi | matchlock | gun | weapon_matchlock |
| ★ tamako | short_bow | bow | weapon_hankyu |

## 補充說明
- 弓（yumi、hankyu）兩端都是尖端，所以不用 TIP_SIGN，正反面改用 mesh 量弦的那一側（mesh_string_side）。表中「有」指的就是這個。
- katana 37 位裡，單手和雙手持刀目前沒有資料欄位能區分，只靠各片的動作分。要分組時必須在 M.HEROES 加一個欄位，例如 grip_hands='one'|'two'。
- **單手刀英雄的原片不准出現雙手握刀**（巡檢 2026-11-20，佐佐木）：
  - 提示詞一律寫明右手（紅手套）全程單手握刀柄，左手（藍手套）不碰刀，做原本的動作，例如推掌、擺臂或護身。
  - 原因：Q 版英雄的左臂太短，搆不到單手刀的刀柄。佐佐木 Cast 的雙手段，刀上沒有一點在左手搆得到的範圍內，左手要伸直才碰得到柄（左肘 157～174°，原片 138～146°），身體判不符。加長刀柄也沒用，因為刀上離左肩最近的點在刀身那一側。
  - 已拍好、有雙手段的單手刀片要重拍。佐佐木 Cast、Idle、Hit、Critical3 的重拍由刀組負責，每支最多 2 次。
  - 雙手刀英雄（淺井、伊達）的雙手段，改用加長刀柄、左手放到柄上搆得到的最近點（方向 C）。
- war_axe 已有 mesh 和 tip_sign，但 kind 是 haft：斧頭面朝哪邊（類似刀刃朝向）還沒定義。村上和小島已有 Fh 片，還沒有人負責。
- 鎖鐮：M.WEAPONS 裡沒有這個類別，目前沒有英雄用到。
- 沒有 mesh 的類別要先跑「產 Tripo 靜態武器 → 寫進 weapons 表（mesh、grip、length、center_z）→ 量 mesh 的尖端和刃面」，才能做武器動補。這是遊戲美術的工作，不需要 Grok。

## 推進順序（計畫；凡是用到 Grok 的步驟都要先取得使用者本人同意）
估算基準：一位英雄約 15 支 Fh 片（idle、move、hit、cast、death、attack×3、critical×3、技能約 4 支），重拍率約 30%，所以一位約 20 支 Grok 影片，外加 1～2 張改色首格。

| 順序 | 組 | 範圍 | 前置工作 | Grok 估計 |
|---|---|---|---|---|
| 0 | 現有五組收尾 | 玉子（已完成）；佐佐木；伊達、淺井；雜賀；本多、真田 | 彩色追蹤 land；B 檢查讀 prop_colors.json | 已列的重拍：雜賀 5、淺井 Attack 1、伊達和淺井 Idle 2、本多 Critical3 1、佐佐木約 3～5，每支最多 5 次。約 12 支 × 平均 2 次 ≈ 25 |
| 1 | 武士刀擴大（6 位有 mesh：德川、山縣、上杉，加上已做的 3 位） | 先做有 mesh 的 3 位 | M.HEROES 加單手／雙手欄位 | 3 × 20 ≈ 60 |
| 2 | 斧（村上、小島、大熊、島津，4 位都有 mesh） | 4 位 | 定義斧頭面朝向（類似 EDGE_AXIS），新增 axe kind 或沿用 haft | 4 × 20 ≈ 80 |
| 3 | 長槍擴大（前田利家、前田慶次已有 mesh） | 2 位 | 無 | 2 × 20 ≈ 40 |
| 4 | 雙槍（濃姬） | 1 位 | kind 改 gun 並支援雙手各一把 | ≈ 20 |
| 5 | 沒有 mesh 的武士刀 31 位 | 依英雄重要度分批 | 先補 mesh 和 grip（不用 Grok） | 31 × 20 ≈ 620 |
| 6 | 扇（14 位） | | 先補 mesh，新增 fan kind；扇子短小，建議原片就用改色 | 14 × 20 ≈ 280 |
| 7 | 短刀（8 位）、棍（7 位）、薙刀（3 位）、野太刀（2 位）、大棒（1 位） | | 補 mesh；薙刀、野太刀要量刃面 | 21 × 20 ≈ 420 |
| — | 空手（4 位）、術士（2 位） | 只做身體動補 | 不需要武器 | 照一般流程 |

合計約 1,500 支 Grok 影片。建議每做完一組就請使用者驗收，再開下一組；Grok 額度和是否擴大，由使用者決定。

## 武器大小比例（2026-11-18 量測；2026-11-19 改成兩個長度並存）

使用者 2026-11-18：「你的武器大小要先對上 才能繼續動補」。巡檢代為決定：在使用者選定基準之前，遊戲武器的 mesh 大小不改；兩種基準都量、都記下來；握點位置現在就要對（差 ≤10%）。

- 相對頭高：整把武器長 ÷ 地面到頭部骨點的高度（不含頭頂）。原片用 FlowHMR 的 joint 15，遊戲用 Head bone（`hero_ref_head_cm`）。由 B 的 `scripts/flowhmr_weapon_check.py` 量（commit 1befe83f，以人物框當比例尺），輸出在 `summary.size`。有效格少於 10 格，或原片只看得到握刀手一側時，只列數字、不判定。
- 相對臂長：整把武器長 ÷ 肩到腕的長度。遊戲臂長取自 retarget 結果的 `hero_ref_arm_cm`，原片臂長取自 FlowHMR 關節；由 `scripts/flowhmr_weapon_size.py` 換算。表中的原片臂長值是把 B 量的「相對頭高」乘以該片 FlowHMR 的頭高／臂長。
- 「參考」表示原片值偏短一到兩成：刀柄握在手裡，或槍身被擋住一段。

| 英雄（武器） | 遊戲 長／頭高 | 原片 長／頭高 | 遊戲／原片 | 遊戲 長／臂長 | 原片 長／臂長 | 遊戲／原片 | 握點（從尾端算，遊戲 vs 原片） | 可信度 |
|---|---|---|---|---|---|---|---|---|
| 本多（great_spear） | 2.84 | 1.40（Attack2）、1.39（Cast） | 約 2.0 倍 | 待重跑 | 待重跑 | — | 35% vs 53%（Attack2）、42%（Cast） | 實測，有判定 |
| 真田（cross_spear） | 1.97 | 1.41（Attack2，6 格） | 約 1.4 倍 | 待重跑 | 待重跑 | — | — | 參考，格數不足 |
| 佐佐木（katana） | 1.32 | 0.39～0.43（Idle、Move、Critical2） | 約 3.2 倍 | 待重跑 | 待重跑 | — | — | 參考 |
| 淺井（katana 雙手） | 1.10 | 0.53（Attack，8 格）；畫面量 0.48～0.51 | 約 2.1 倍 | 待重跑 | 待重跑 | — | 遊戲已改 grip −0.25（fda84b2d）；原片右手在刀鐔下 | 參考，格數不足 |
| 雜賀（matchlock） | 1.16 | 0.40～0.45（Move、Attack3） | 約 2.7 倍 | 3.77 | 約 1.15～1.29 | 約 3 倍 | 20% vs 13%（Idle，在範圍內） | 參考，只看得到一側 |
| 伊達（katana） | 1.09 | 量不到（1 格） | — | 待重跑 | — | — | — | — |
| 玉子（bow） | 1.05 | 弓還沒做大小檢查 | — | 3.59 | — | — | 弓握在中段 | — |

不管用哪一種基準，遊戲武器都是原片比例的 1.4～3.2 倍。原因是 Q 版頭大、手短，而 visuals 又刻意把武器放大，讓它在 MOBA 距離下看得清楚。要改成哪一邊，見巡檢轉給使用者的三個選項：遊戲武器縮小、重拍時讓原片的武器加長、或改用其他基準。

### 動補用的長度（使用者 2026-11-18「縮小遊戲武器」）

`moba_tripo_hero_visuals.lua` 的 weapons 表（length／grip）是**動補用的長度**：原片比例，動補計算（weapon_spec、武器對準、雙手握修正、檢查器的尖端比例和握點）都用它。2026-11-19 起遊戲畫出來的武器另外設定，見下一小節。以下是 11-18 縮成原片比例時的定法：

遊戲 mesh 的 length／grip 改成原片比例，基準是武器全長 ÷ 頭高，差 ≤10%；握點差也要 ≤10%。new length ＝ 原片比例 × 英雄頭高（hero_ref_head_cm）÷ 100。grip 取各武器 session 實測的握點；center_z 是 mesh 單位，會跟著 length 一起縮放，不用改。

| 英雄 | mesh | length（舊→新） | grip（舊→新） | 依據 |
|---|---|---|---|---|
| 雜賀、伊達的 gun set | matchlock | 1.0→0.44 | −0.30→−0.09 | 比例 0.52（原片 0.50，+4%）；兩手距離固定約 19 cm，右手 0.25、左手 0.68 對原片 0.16／0.72 折衷（gun-mocap） |
| 本多、前田慶次 | tonbokiri | 2.2→1.09 | −0.15→−0.09 | 比例 1.40；握點離槍尾約 41%（各片 32～53%，spear-mocap） |
| 真田、前田利家 | jumonji | 1.7→1.22 | −0.15→−0.35 | 比例 1.41；原片握在槍尾，露出約 14%（spear-mocap） |
| 淺井、伊達 | katana | 0.95→0.46 | −0.25→−0.27 | 比例 0.53；拳頭不隨刀縮，−0.27 讓拳緣離開刀鐔（katana2h） |
| 佐佐木 | katana | 1.15→0.41 | −0.40→−0.27 | 原片 0.39～0.43（刀柄在手裡，偏短），取 0.47 |
| 德川、山縣、上杉 | katana | 0.95→0.41／0.45／0.47 | −0.40→−0.27 | 依同組推算（比例 0.53，各自的頭高） |
| 玉子 | hankyu | 0.9→0.57 | 0 | B 量 Attack：弓長 ÷ 頭高 0.667（Idle 斜角修正後 0.864，可信度較低） |

未改：稻姬（yumi）、濃姬（flintlock），原片還沒量。

斧組（2026-11-20，協調者逐格目視量，巡檢核准）：檢查器量原片斧長時只抓到木色斧柄、漏掉斧頭（量到 0.19～0.41），所以改用站直或側面格目視量整把（斧頭頂到柄尾）÷ 地面到頭部的高度。小島 Idle、Hit、Critical 約 0.77，Move 約 0.53（Grok 這支畫了較小的斧）；村上 Idle、Hit 約 0.66～0.70，Move 約 0.53。握點（右手離柄尾）約 20～38%。第一次（ace40045）用目測比例；B 的檢查器改成連斧頭一起量（236b0668，除以 FlowHMR 站姿頭高）後，目測值偏長 20～30%，同日依檢查器數字再調短一次。大熊、島津沒有原片，依同組推算。量測圖在 `target/flowhmr/land/axe-size/`。

| 英雄 | mesh | length（舊→新） | grip（舊→新） | 依據 |
|---|---|---|---|---|
| 小島 | war_axe | 1.1→0.63→0.54 | −0.15→−0.20 | 比例 0.65 × 頭高 83.4 cm（檢查器：Critical 0.654、Move 0.576） |
| 村上 | war_axe | 1.1→0.58→0.47 | −0.35→−0.20 | 比例 0.551（檢查器英雄 90 百分位）× 頭高 85.5 cm |
| 大熊 | war_axe | 1.1→0.62→0.52 | 不改 −0.15 | 同組平均 0.60 × 頭高 86.5 cm |
| 島津 | war_axe | 1.25→0.67→0.56 | 不改 −0.15 | 同組平均 0.60 × 1.136（原本比同組長）× 頭高 81.8 cm |

### 檢查器量原片大小只用正側面的格（巡檢 2026-11-21 核准 P1）
- 量法基準不變：武器全長 ÷ 頭高，取 p90（1befe83f）。改的只有「哪些格拿來量」：武器視角 80° 以上的格才算；80° 以上不到 3 格，照舊用全部格。弓有自己的視角量法，不套用。英雄層級的 pool（frame_ratios）也只收這些格。
- 理由：畫面上的長度要除以 sin(武器視角) 換回實長。FlowHMR 視角估得略偏時，斜看的格會被放大。真田 Hit：正側面 88° 的 4 格量到 1.43～1.52，72～77° 的格除完變成 1.50～1.65，第 93 格 66.5° 更量到 1.93。全部格的 p90 是 1.638（差 −13.6%），只用正側面格是 1.517（差 −6.7%）。
- 回歸：pool 裡 89 支片用新舊量法各重算一次，再跑已交付 40 支（加真田 Hit 的 wfit diag）。沒有任何一支的單片大小、英雄層級大小或整支判定從過變成不過。改變的只有：
  - 真田 Hit：1.638→1.517（−13.6%→−6.7%），由不過改成過；
  - 本多 Cast 1.505→1.498、Critical2 1.588→1.602、Idle 1.503→1.485；
  - 真田 Idle 1.503→1.507；
  - 英雄層級：本多 1.505→1.498、真田 1.408→1.433、佐佐木 0.49→0.48。
  其餘都相同。

### 遊戲畫出來的長度（使用者 2026-11-19「3d人物模型的武器被縮的太短小了 要修正」）

遊戲裡看得到的武器改回 11-18 縮小前的原本長度，動補用的長度不變。兩個長度並存：

- **畫出來的長度**集中在 `moba_tripo_hero_visuals.lua` 的 `drawn_length`，每位英雄一個數字（武器組寫成 `英雄:組`）。之後要調只改這一個數字。
- 遊戲掛武器時，網格上的握點（grip, 0, center_z）落在掌心，網格以這一點縮放（grip_transform）。所以拳頭位置、刀軸那條線、左手在軸上的位置都和動補一樣，動畫與遊戲資產不必重匯，遊戲對示範的骨架比對不變。
- **刀只拉長刀身**（`katana_hilt_kept`）：整支等比例放大會讓拳頭後的刀柄尾巴一起變長，佐佐木的刀柄會從身體另一側穿出（側面特寫 `target/flowhmr/land/weapon-size/柄尾側面_*.png`）。所以每位英雄有一把自己的網格 `weapon_katana_<英雄>`（omfue `SourceArt/Structures/TripoStaticV1/`，manifest 的 derived_from 記錄來源）：刀鐔前緣（網格 x＝−15）以後的刀身沿長度放大，刀柄和刀鐔不動，縮放仍用動補的 length，總長正好是畫出來的長度。遊戲用原刀的材質。改刀的數字要重跑 `target/flowhmr/land/weapon-size/make_long2.py` 產生新網格再匯入。
- 火槍、長槍、弓沒有刀鐔，沿長度放大；斧另做網格（見下一條）。放大後左手都還在槍身上（雜賀 Idle 136/136 格、本多 Attack 37/37 格）。
- **粗細照動補比例，只有長度照 drawn_length**（使用者 2026-11-23「3d模型的武器長度夠了，但太粗了」）：原本整支等比例放大，截面跟著變粗（本多、前田 2.0 倍，斧 2.0～2.3 倍，雜賀 2.3 倍）。改成只有網格的 X（武器軸向）用 drawn_length，Y、Z（截面）用動補的 length，也就是拳頭當初對的粗細；握點沿軸向的偏移用 X 的縮放，center_z 用截面的縮放，握點仍落在掌心、拳頭照樣包住握柄。遊戲屬性是 attachment 的 `scale_xyz`（omfue codegen，三個軸各一個數）；`drawn_length` 和 length 相同或刀類（刀身另做網格、縮放仍是 length）照舊用單一 `scale`。**斧類例外**（巡檢 2026-11-23）：斧頭在網格的截面方向，只拉 X 會把斧頭壓扁成戟，所以村上、大熊、小島、島津（`axe_head_kept`）比照刀類各有自己的網格 `weapon_axe_<英雄>`（omfue d41df1ae）：柄尾與握把纏繩（網格 x≤−6）不動，素柄 −6～5 沿 X 拉長，斧頭以柄軸（y＝0、z＝26.8）為中心等比放大 1.6 倍（巡檢裁定：1.2 倍太小像戟），縮放仍用動補 length，總長＝drawn_length。做法 `target/flowhmr/land/axe-mesh/blender/make_axe_blender.py`（Blender 從原 FBX 改頂點；UE 匯出的 FBX 匯入 omfue 時 FbxStaticMeshImport 的 UV 斷言會當掉）。改斧的數字要重做網格再匯入。刀類的 `weapon_katana_<英雄>` 只沿 X 拉長刀身，刀身寬、厚本來就是動補比例，不必重建。示範影片和驗收影片（`flowhmr_clip.lua` drawn_spec、`flowhmr_ue_retarget.py` attach_weapon）照同一規則畫。
- 驗收影片（`side_by_side.py` 的右邊）畫遊戲的長度：`flowhmr_clip.lua diag --drawn-weapon --diag-root <私人目錄>`，示範影片（demo）預設也畫遊戲的長度（`--motion-weapon` 關掉）。檢查器讀的 diag 仍畫動補的長度。

| 英雄 | mesh | 動補 length | 畫出來的長度 | 做法 |
|---|---|---|---|---|
| 雜賀、伊達的 gun set | matchlock | 0.44／0.40 | 1.0 | 沿長度放大，截面照動補（11-23），握點 −0.09 不變 |
| 本多、前田慶次 | tonbokiri | 1.09 | 2.2 | 沿長度放大，截面照動補（11-23） |
| 真田、前田利家 | jumonji | 1.22 | 1.7 | 沿長度放大，截面照動補（11-23） |
| 淺井 | katana | 0.42 | 0.95 | weapon_katana_asai_nagamasa（刀身 ×2.94） |
| 伊達 | katana | 0.46 | 0.455 | weapon_katana_date_masamune（刀身 ×0.981，11-25 對原片）；截面 Y 0.414、Z 0.386（11-29 校正，`drawn_section`） |
| 伊達的左手燧發槍（每組都掛） | flintlock | 0.32 | 0.234 | 沿長度放大；截面 Y、Z 0.14（11-29 校正，`drawn_section`），原本 0.16／0.32 |
| 佐佐木 | katana | 0.41 | 1.15 | weapon_katana_sasaki_kojiro（刀身 ×3.77） |
| 德川、山縣、上杉 | katana | 0.41／0.45／0.47 | 0.95 | weapon_katana_<英雄>（刀身 ×3.02／2.71／2.57） |
| 玉子 | hankyu | 0.57 | 0.9 | 沿長度放大，截面照動補（11-23），握在中段 |
| 小島、島津、村上、大熊 | war_axe | 0.50／0.39／0.68／0.47 | 同動補長度 | 原形 weapon_war_axe，畫出長度＝動補長度，截面等比（12-19 起；取消 weapon_axe_<英雄>） |

- 戰斧 12-19 改法（巡檢 12-19 同意，依使用者 11-25「畫出長度對齊原片量到的長度」）：11-19／11-23 定的 1.1／1.25 身高長斧（weapon_axe_<英雄>，柄拉長、斧頭 ×1.6）讓遊戲裡的斧約一個身高，單手握在柄尾揮，像長柄大斧。原片起始圖量到斧長約 0.39～0.68 身高，所以取消專用長斧、改回原形斧，畫出長度等於動補長度：小島 0.50、島津 0.39、村上 0.68、大熊 0.47。斧變短後命中格碰不到目標，用本多那套按距離前踏補，射程不改。檢查用的渲染一直畫動補長度的斧，所以之前檢查看不出遊戲裡的斧太長。比例對照圖：`target/fxgen/b44_axe/斧長比例_原片起始圖_遊戲待機.jpg`。

### 伊達武器長寬高校正（weapon-in-mocap.md 2.6，巡檢 2026-11-29 放行）

- 尺：身高（頭頂到鞋底）＝1。遊戲英雄網格高 100 單位，Head 骨 87.26（和檢核的頭高一致）。原片用正側面、站直的 Grok 格：IdleK2 第 33／42／60／90／111 格、GunIdleG2F 第 20／60／100／140 格（伊達沒有即夢片）。寬、厚用面積÷長。
- 遊戲：Blender 正交剪影，武器 FBX 套上 Attachment scale，比例和原片相同。工具在 `target/flowhmr/land/b-placeholder/wcal/`。
- 並排圖（上原片、中遊戲現在、下提案，同身高、放大 3 倍）：`target/驗收影片/伊達政宗/武器校正/伊達政宗_刀_原片遊戲並排.png`、`伊達政宗_燧發槍_原片遊戲並排.png`。

| 武器 | 項目 | 原片 | 校正前 | 校正後 |
|---|---|---|---|---|
| 刀 | 刀身長 | 0.317 | 0.297（−6%） | 不變 |
| 刀 | 柄長（柄尾到刀鐔） | 0.156 | 0.150（−4%） | 不變 |
| 刀 | 握點（手套中心到刀身根部） | 0.060 | 0.055（−8%） | 不變 |
| 刀 | 刀身寬（側面） | 0.0158 | 0.0177（+12%） | 0.0148（−6%） |
| 刀 | 柄粗（側面，逐格約 ±8%） | 0.0188 | 0.0241（+28%） | 0.0202（+7%） |
| 燧發槍 | 全長（槍托尾到槍口） | 0.234 | 0.160（−32%） | 0.233（0%） |
| 燧發槍 | 全高（擊錘頂到握把底） | 0.106 | 0.217（+105%） | 0.095（−10%） |
| 燧發槍 | 槍管粗 | 0.022（IdleK2 0.0236、GunIdleG2F 0.0203） | 0.051（+133%） | 0.0223（+1%） |

- 做法：visuals 新增逐英雄表 `drawn_section`（畫出的 Y、Z 截面；沒列的英雄照舊等於動補 length），只列伊達。`scale_of` 三軸照畫出值，`grip_transform` 的 center_z 橫向位移改用畫出的 Z 截面；沿軸的握點和動補 length 不變，不重 retarget。`flowhmr_clip.lua` 的 drawn_spec 同步，讓驗收影片畫出一樣的尺寸。
- 燧發槍截面 0.14 的上限（巡檢）：實機截圖若左拳握不滿、手浮空，只准加到 0.17（全高約 +9%），不准再大。
- 刀鐔（B 2026-11-30 重量，巡檢交辦「刀鐔過大」）：原本寫的「原片約 0.03」是錯的。用同一把尺量 IdleK2 第 33／42／60／90／111 格（垂直刀軸的深色跨度，前 20 px 內最大），刀鐔直徑＝身高 0.050（0.0496～0.0519），對刀身寬 3.32 倍（3.30～3.42）。遊戲校正後側面 0.046、頂面 0.045，對刀身寬 3.02 倍：直徑小 8%、對刀身寬的比例小 9%，都在 ±10% 內。規則只准縮小，所以刀鐔不改。工具 `target/flowhmr/land/b-placeholder/wcal/tsuba/`；並排圖 `target/驗收影片/伊達政宗/武器校正/伊達政宗_刀鐔_原片遊戲並排.png`。
- katana2h 11-28 量的燧發槍 0.185 頭高（約 0.161 身高）是追蹤到的槍線長，不含往後下垂的槍托，所以比這次短。

### 借用別人的刀網格：drawn_as（巡檢 2026-11-24）

- 沒有自己刀網格的英雄，可以在 visuals `weapons` 的那一列寫 `drawn_as='<英雄>'`，直接借用那位英雄只拉長刀身的網格 `weapon_katana_<英雄>`，不必產新網格。visuals 的 `drawn()` 和 `scripts/flowhmr_clip.lua` 的 `drawn_spec()` 用同一條規則，只把查表用的名字換成 drawn_as，所以遊戲裡的刀、並排影片和示範影片畫出來的刀是同一把。
- **前提是刀長相同**：借用那一列的 length、grip、center_z、roll 要和被借的英雄相同，網格才會剛好落在掌心、總長才是對方的畫出長度。需要不同刀長的英雄不能用 drawn_as，因為借來的網格會連刀柄一起被拉長，要另外做網格。
- 回歸（巡檢 11-24 條件）：加 drawn_as 的查表後，3 支已交付片（德川 IdleT2 刀、雜賀 Idle 槍、玉子 Idle 弓）用 `diag --drawn-weapon` 改前改後各渲染一次，共 963 格，解碼後的像素逐位元相同；渲染輸入（render plan 去掉輸出路徑）也完全相同。PNG 檔案本身的位元組會因為編碼不同而不同，所以比對的是像素，不是檔案。紀錄在 `target/flowhmr/land/katana-share/reg/`。
- 用 `flowhmr_clip.lua` 私人副本的人（例如 `target/flowhmr/land/inahime/smooth/clip_smooth.lua`），副本不會自動帶上這一行，要先從 live 重新複製再補自己的改動。

### 沒有網格的武士刀英雄先不掛刀（巡檢 2026-11-24，已知限制）

- 範圍：weapon-groups 名單裡 31 位沒有網格的武士刀英雄。遠程 11 位（普攻、施法是右手丟擲 Mx_Throw_Short）不掛：右手要丟東西，掛刀會和丟擲衝突，看起來也像在用刀；以後要掛（例如掛在腰上）另開一案。仙石不掛，他的動補片是徒手。其餘近戰 19 位原本要用 drawn_as 借德川的刀。
- 試做織田信長時發現：近戰第一版共用普攻 `Mx_Sword_Inward` 前搖時，兩拳收在胸前、刀尖朝後下方，刀身從拳頭往後穿過軀幹和披風，每一下約 0.3～0.5 秒（實機錄影逐格 `target/flowhmr/land/katana-share/cmp/織田_改後_普攻逐格.jpg`）。待機、施法、暴擊（`Mx_Sword_Outward`）握法正確、不浮空，刀柄不穿身，粗細和德川相同。
- 找替代普攻（只改映射、不拍片，而且要和暴擊不同，因為暴擊在攻擊開始時判定，要看得出差別）：織田身上只有 Inward、Outward 和動畫庫的 Sword_Attack（11-12 已判定身體偏離正前方 40～108°）；`Mx_Sword_Slash` 在德川的錄影裡前搖一樣穿身；`Mx_Axe_Smash` 沒辦法驗；`Mx_Sword_Draw` 命中 0.9 秒，比 Inward 的 0.59 秒晚 0.31 秒。要把新的 Mixamo 片套到織田，需要不進版控的 `target/mixamo-input` 原始檔，這台機器上沒有。
- 所以撤掉織田的刀（主 repo 4f1b7c89、omfue 8c8995f8），已知會穿身的畫面不留在 live。19 位近戰要等找到不穿身的共用普攻才掛刀；drawn_as 留著，到時直接用。
- 同一次發現：德川的技能雷霆刃（`ability_a01_thunder_blade`）綁的是 `Mx_Sword_Slash`，11-20 的錄影（`target/fxgen/rd_b118/tokugawa_ieyasu`）在按下後約 14.6～15.3 秒刀身穿過軀幹；之後到約 16.9 秒還有一段刀朝後的姿勢，那支錄影沒有開動畫追蹤，判斷不了是技能收尾還是待機（疑似）。逐格 `target/flowhmr/land/katana-share/cmp/德川_雷霆刃_Mx_Sword_Slash_逐格_t14.3-17.0.jpg`。巡檢決定換片，候選依序是 `Fh_TokugawaIeyasu_CastT`、`Mx_Axe_Smash`；兩個都不合格就維持現狀、記為已知限制。
- **已處理（11-24）**：雷霆刃改綁 `{'Fh_TokugawaIeyasu_CastT',false,nil,nil,0.3,0.6}`，也就是他平常施法同一段的推掌（主 repo fc60aae4、omfue 42c989d2）。這次的順序是先放回才驗證，巡檢指出順序相反；之後一律照「影子檔 → 驗證 → 玉子確認 → 放回」。開 OM_ANIM_TRACE 的實機錄影在 `target/flowhmr/land/katana-share/tok_after/tokugawa_ieyasu/`，逐格圖是 `cmp/德川_雷霆刃_CastT_改後逐格_t14.2-15.3.jpg`：
  - trace 顯示播的是 CastT 0.3～0.6，停 0.3 秒後接普攻；刀一直在右胯前，沒有穿身。
  - 推掌在切到 CastT 後約 0.25～0.3 秒推到底。
  - 玉子四點確認通過；HBFF 的 HeroBodyFacesFront、NativeHeroEquipment 都是 Success（快照 `target/ue-run/c3bdeb918d864e2b`）。
  - 舊錄影 15.3～16.9 秒那段是雷霆刃之後接的普攻（Attack3T → AttackT2 → Attack2T2），不是技能收尾。
  - 已知差距（A，請巡檢決定，A 建議維持現狀）：打在目標身上的落雷和傷害數字是伺服器同一刻送出的，會比推掌推到底早約 0.25 秒；舊片差 0.54 秒，所以這次已經改善。
  - 玉子另記一筆：從待機進到 CastT 中段只有 0.1 秒融合，動作偏快，但被雷霆刃的煙霧和閃電蓋住，看不出來。

## Move 片改綁前先量步幅（巡檢 2026-11-20）

遊戲依片子的步幅調整播放速率（`OmAnimatedUnitActor::UpdateNativeMoveRate`）：每格較低的腳算著地腳，著地時往後滑的水平速度就是片子的步幅速度；播放倍率 = 英雄實際移動速度 ÷ 步幅速度，限制在 0.7～2.5 倍。英雄移動速度約是通用跑步（Jog_Fwd_Loop，每秒 122～142 cm）的 2.1～2.2 倍，所以 Move 片的步幅要達到該英雄 Jog 的約 85% 以上，倍率才在 2.5 倍內跟得上；不夠就會滑步。

- Move 片要改綁（move 從 Jog_Fwd_Loop 換成 Fh_*_Move）之前，先轉存遊戲資產的腳步位置量步幅（`target/flowhmr/land/axe-size/stride/`：dump_feet.py、run.lua，算法 `stride_speed.py`），不夠就不改綁、不交付。
- 2026-11-20 量測（每秒 cm，括號是對自己 Jog 的比例）：小島 Move 19.5（16%）、伊達 Move 32.3（25%，已綁定）、雜賀 Move 54.6（41%）、真田 Move 57.8（43%）、佐佐木 Move 37.6（26%，沒綁）、玉子 Fh_Bow_Run 135.5（100%）。伊達 Move 依巡檢裁定改回 Jog_Fwd_Loop（撤回 d6164707 的改綁）。Grok 拍的 Move 多是慢走，要用就得重拍成跑步。

## 持武器手：分時段判斷與左右手不同顏色手套（使用者 2026-11-19）

使用者看了驗收影片說：「佐佐木小次郎_Cast.mp4 拿武器的手設定錯了，可以用兩個方式改善，1. 左右手帶不同顏色的手套 2. 抓不同的時間段去判斷 當前武器在哪隻手或是雙手」。佐佐木 Cast 的原片在 0～18 格雙手握柄，第 21 格起右手放開去施法、刀換到左手；遊戲全程右手拿刀。舊的檢查器只看「武器線上被拳頭遮住的地方」，彩色刀身只到刀鐔，握在黑色刀柄上的左拳不在線上，所以判不出來就略過了。

### 1. 分時段判斷（不用重拍）
- 檢查器（`scripts/flowhmr_weapon_check.py`）每個檢查格判斷原片是右手、左手、雙手或判不出：
  - 刀類（katana、野太刀、短刀）會從刀鐔往柄尾延長 0.45 倍刀身，把刀柄也算進去，再量兩個手腕離武器多遠。
  - 近的那隻手在人框高度 15% 以內，另一隻手遠 2.5 倍以上、而且超過人框高度的 40%，才算單手；否則算雙手。
- 時段表：
  - 判不出的格，取 3 格以內最近的判斷。
  - 每 5 格多數決。
  - 不到 3 個檢查格的時段併入前一段。
  - 結果寫在檢核 json 的 `summary.hand_segments`。
- 判不過的條件：原片是單手、遊戲掛武器的卻是另一隻手，而且那一段有 2 格以上真的判斷出來，就判整支不過（`hand_segment_mismatch`）。理由會寫成「持武器手不符：第 a～b 格原片左手拿武器，遊戲掛在右手」。
- 以前「每支片都要確認原片是哪隻手握武器」只靠人看，現在交付前一律跑這一項。

### 2. 左右手不同顏色的手套（Grok 重拍）
- 拿武器的人一律戴手套：右手純紅、左手純藍，單色、沒有花紋。提示詞由 `flowhmr_styles.lua` 的 `M.GLOVES` 自動加在 `flowhmr_hero_set.lua` 的人物描述裡。
- 紅、藍要和衣服（灰）、背景（灰）、武器（綠刀身、洋紅刀尖、木色）都分得開。武器或刀尖改色時，不要用紅色或藍色。
- 追蹤時用手套顏色判斷哪隻手拿武器。手套片拍出來之後，才在追蹤和檢查器加上手套顏色的判斷。
- 方法 1 判斷不出持武器手的片，就照這條規則重拍。
- **Grok 會把手套戴反**（巡檢 2026-11-20，佐佐木 Hit 重拍片）：人面向鏡頭，紅手套卻戴在畫面右側那隻手，也就是他的左手，實際是左手持刀。檢查器以手套顏色為準，就誤判成和遊戲一樣右手持刀。刀尖剛好兩邊都朝右，所以逐格檢查也沒抓到；新版並排影片把遊戲畫面裁大以後，才看出刀和空手的位置左右相反。
  - 提示詞已加上「面向鏡頭時，紅手套在畫面左側那隻手（他的右手）」。
  - 檢查器要把手套顏色和人體的左右比對，對不上就判「不確定」，不能判通過（交 B 處理）。
  - **對不上的格超過 20% 就整支判不過**（巡檢 2026-11-29）：
    - 起因：伊達 GunRunKW。原片 40 格裡有 31 格的紅藍手套和原片人體左右對不上（`glove_side_mismatch_frames`），也就是刀和槍左右對調了，但武器角度和遊戲只差 1.8° 以內。所以逐格看角度看不出問題，片子被當成過了。
    - 規則：`flowhmr_weapon_check.py` 的 `--glove-mismatch-max`（預設 0.2）。對不上的格數除以判定格數（分母和通過率相同，不算武器離手和地面夾限段），超過上限就寫進 `clip_reasons`，`clip_pass` 為 false，並列出是哪幾格。
    - summary 另外寫 `glove_side_mismatch_share`（比例）和 `glove_side_mismatch_max`（上限）。
    - 對不上的格原本就會出現在 manual_checks 的目視清單，這次只多了整支判不過這一條。
    - 修法：改提示詞重拍；或者照上一條，把原片左右鏡像。
    - 用現有的檢核 json 掃伊達的持槍片：live 和已交付的共 22 支，主手和 `#l` 對不上的格都是 0。GunFireBlastG5F 的 `#l` 找不到有手套欄位的 json；live 用的是 G5FT，它的主手和 `#l` 都有、都是 0。只有 GunRunKW 超過上限（t2 主手 31/40、`#l` 40/40）。
  - 看驗收影片時要比對：原片和遊戲裡，武器和空手各在身體的哪一側。
  - 原片是左手持刀時，先把原片左右鏡像，原檔留成 `.raw.npz`，鏡像後重跑完整流程，不用 Grok 額度。

### 3. 刀類規則只在片子本身是刀類時套用（玉子 2026-11-21）
- 伊達（刀類英雄）演雜賀的槍組片（`Fh_SaikaMagoichi_*`，`--hero date_masamune`）時，檢查器照英雄的武器套了雙手刀的規則，每格都判「雙手段左手沒握柄」，四支都是 0 格通過（Idle 0/46、Attack 0/13、Attack3 0/13、Critical 0/21）。
- 現在刀類規則（拳頭握在刀柄上、雙手段左手要握柄、塗色刀身的大小）要英雄是刀類，**而且**片子本身也是刀類才套用。片子的武器由片名的擁有者判定（`Fh_<擁有者>_<片名>` 對到 `flowhmr_styles.lua` 的英雄武器），英雄自己的片照舊。
- 改後伊達四支：Idle 46/46、Attack 12/13、Attack3 12/13、Critical 21/21。已交付 22 支（佐佐木 6、服部 IdleJ5、本多 6、村上 Idle、玉子 2、真田 2、雜賀 4）的檢核 json、csv 和 size pool 都和改前相同。

### 4. 拳頭在握把端也算握（巡檢 2026-11-21，真田 Hit）
- 真田 Hit 第 36～45 格：右拳握在槍尾（髖旁）、左拳在槍身中段，是雙手握。但槍身顏色在右拳下面直接結束，沒有斷點可找，只量到左拳，就被判成「原片左手、遊戲右手」。
- 現在另一手腕離武器線上「遠離尖端那一端」（握把端）0.25 框高以內，也算握著。尖端方向用原片尖端判定；判不出尖端就照舊。
- 回歸：已交付 40 支有 39 支結果逐位元相同，只有真田 Hit 改判雙手（52/56 → 56/56）。真的錯手（本多 Unscathed 15～33 格原片左手、遊戲右手）照樣抓得到。
- 真田 Attack、Critical3、FirstWarrior（舊片、沒戴手套）也不再判錯手；逐格看圖確認都是雙手握、後手在槍尾，原本是誤判。

## 原片提示詞：時長與自由度（使用者 2026-11-20，Grok、即夢都適用）

使用者看了原片說：「前後搖的時間太長了，你要跟 AI 規定前搖後搖的時間點」「其實攻擊動作 2 秒是比較剛好，idle、walk 可以長一點」。另外覺得動作要帥、要像真人拼殺。

### 1. 時長與時間點
- 攻擊類（Attack、Critical、Cast、技能出手）：整招限 2 秒內。提示詞要寫明每一段的時間點，例如：
  - 0～0.6 秒蓄力（前搖）。
  - 0.6～1.2 秒出手、命中。
  - 1.2～2.0 秒收勢（後搖）。
  - 之後靜止不動。
- 提示詞要寫「不要拖長蓄力和收勢」。
- 驗收看成片：成片 ≤2 秒（巡檢 2026-11-24，取代先前「原片 2 秒內做完」的寫法）：Grok 常不照時間軸、把出手拖到 4 秒左右，所以原片可以較長，切段加速後的成片在 2 秒內做完即可。條件：切點從站姿或搭箭／蓄力開始，起手接得上 idle（HBFF idle→X ≤25°）；壓縮倍率 ≤1.6 倍，超過就重拍；原片沒有出手前的預備段、切不出合格起點的也算不過。
- Idle、Move（走路）：可以長一點，照原本長度。

### 2. 招式交給 AI 發揮，只寫動補必要條件
- 提示詞不要把動作描述得太細，讓 AI 自由發揮招式，目標是帥、像真人拼殺。
- 只把動補需要的條件寫清楚：
  - 手套顏色與左右（右手紅、左手藍，見上一節）。
  - 單手或雙手持武器。
  - 固定側面拍攝、全身入鏡。
  - 人和武器都不出畫面。
  - 四周留空。

### 3. 即夢原片的已知問題（佐佐木 Critical3J／J2／J3 測試，2026-11-20）
- 檔頭寫 60 fps，實際只有約 24 fps（6 秒 145 格、4 秒 97 格）。FlowHMR 推算照實際格數換成 30 fps，不受影響；看秒數時要用實際格數換算，不要用檔頭。
- 時間點會晚：J3 提示詞要求 0～0.6 秒蓄力、0.6～1.2 秒出手、1.2～2.0 秒收勢，實際約 0～1.05、1.05～1.9、1.9～2.6 秒，每段晚 0.4～0.6 秒。先不 retime，等追蹤過了再處理。
- 刀身有發光暈邊，追蹤量得少（J3 只有一半的格數 measured），交給 B 調追蹤；調好之前不再生成新的即夢片。
- 優點：鏡頭最穩（相機擬合誤差 4.4～10 px）、動作平順（J3 原片 jerk 8.6，Grok 約 26）、手套和單手都照提示詞。比較表在 weapon-in-mocap.md 佐佐木段落與巡檢回報。
- **會自己加刀光特效（佐佐木 SwallowNestJ、FlyingSwallowJ、Attack3J、Critical2J，2026-11-20）**：四支單手重拍都沒過。即夢在揮刀時自己加了綠色刀光殘影、粉紅光圈和火花，蓋住刀身和洋紅刀尖，追蹤量不到刀線或把刀尖判反：
  - SwallowNestJ：橫掃只有一兩格，殘影很寬，幾乎每格都量不到刀線。
  - FlyingSwallowJ：粉紅光圈造成 5 格刀尖判反。
  - Critical2J：特效一直留到片尾。
- **之後的即夢提示詞必加兩句**：「不要任何刀光、殘影、光效或粒子特效，乾淨的實拍風格」；「揮刀至少 4～5 格看得清楚的刀身」。
- **直刺會暴露手肘問題**：Attack3J 刀角都對，但直刺時手腕扭轉頂到 90°，多的轉角推給手臂（wrist_share），第 15～30 格右肘不符。刺中後刀疊在木人樁上，也量不到刀線。

## 動作組盤點（使用者 2026-11-23 規格，B 盤點）

規格見 weapon-mocap 技能「動作組規格」：攻擊 3、爆擊 3、cast 1（原片 2 秒；遊戲內照現行 retime，攻擊 1.2 秒、爆擊約 2.03 秒），walk 4 秒無限循環，idle 4 秒戰鬥架式＋6 秒、10 秒發呆版。盤點腳本 `target/flowhmr/land/moveset/inventory.py`（讀 `moba_tripo_hero_visuals.lua` 的綁定、`target/flowhmr/baked/<片>.json` 的長度、驗收清單）。

**英雄爆擊不准共用**（使用者 2026-11-24）：每位英雄的 critical／critical_2／critical_3 都要是自己的片，不能和同英雄的普攻同片，也不能用 Mx_ 片或借別位英雄的片；小兵和野怪不限。2026-11-24 盤點（共用筆記 B-crit-share-scan.md）：97 位英雄裡只有 11 位完整；已動補的英雄中有 8 位要補（玉子、稻姬、伊達、德川、山縣、大谷、仙石、真田），其餘 78 位整組還是素材庫，等該英雄動補時一起做。補拍交付前現行綁定不動。

**暴擊補拍分工**（巡檢 2026-11-24）：玉子組＝玉子、稻姬；火槍組＝大谷、**仙石**（仙石原本沒有指派紀錄，他的動補片是徒手，和大谷同一套 Q 系列寫法，巡檢 11-24 指派給火槍組）；katana2h＝伊達、德川、山縣；長槍組＝真田（先用免費候選）。優先用 Grok，每支最多 2 次，合計最多 38 次，不用即夢；超過次數或還是不過，就列進待重拍，不追加。

圖例：✓ 自己的片、已在驗收清單、秒數符合；△ 已驗 Ns＝已交付但長度不符規格（idle 要 4 秒、cast 原片 2 秒）；△ 未驗＝自己的 Fh 片但沒經過逐格與身體驗收；△ 借用＝綁別人的片（伊達借淺井、稻姬借玉子）；✗ 素材庫＝Mx_／Idle_Loop 等通用片；✗ 素材庫跑步＝move 綁 Jog_Fwd_Loop、Bow_Run 等；✗ 同 idle＝idle_2／idle_3 綁和 idle 同一支；✗ 無＝沒綁。

| 英雄 | attack | attack_2 | attack_3 | critical | critical_2 | critical_3 | cast | move | idle | idle_2 | idle_3 | 缺 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 伊達政宗 | △ 借用 | △ 借用 | △ 借用 | △ 借用 | △ 借用 | △ 借用 | △ 借用 | ✗ 素材庫跑步 | △ 借用 | ✗ 同 idle | ✗ 同 idle | 11 |
| 雜賀孫市 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✗ 素材庫跑步 | ✓ | ✗ 同 idle | ✗ 同 idle | 3 |
| 果心居士 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | ✗ 素材庫跑步 | △ 未驗 | ✗ 同 idle | ✗ 同 idle | 11 |
| 服部半藏 | ✓ | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 已驗 3.7s | ✗ 素材庫跑步 | △ 已驗 1.1s | ✗ 同 idle | ✗ 同 idle | 10 |
| 淺井長政 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | ✗ 素材庫跑步 | △ 未驗 | ✗ 同 idle | ✗ 同 idle | 11 |
| 村上義清 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | ✓ | ✗ 素材庫跑步 | △ 已驗 3.23s | ✗ 同 idle | ✗ 同 idle | 10 |
| 本多忠勝 | ✓ | △ 未驗 | ✓ | ✓ | ✓ | △ 未驗 | △ 已驗 6.03s | ✗ 素材庫跑步 | △ 已驗 2.17s | ✗ 同 idle | ✗ 同 idle | 7 |
| 真田幸村 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | ✗ 無 | ✗ 無 | △ 未驗 | ✗ 素材庫跑步 | △ 已驗 2.0s | ✗ 同 idle | ✗ 同 idle | 11 |
| 稻姬 | △ 借用（已驗） | ✗ 無 | ✗ 無 | △ 借用（已驗） | ✗ 無 | ✗ 無 | ✗ 無 | △ | △ 借用（已驗） | ✗ 同 idle | ✗ 同 idle | 11 |
| 玉子 | ✓ | ✗ 無 | ✗ 無 | ✓ | ✗ 無 | ✗ 無 | ✗ 無 | △ | △ 已驗 2.0s | ✗ 同 idle | ✗ 同 idle | 9 |
| 阿松 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | ✗ 素材庫跑步 | △ 未驗 | ✗ 同 idle | ✗ 同 idle | 11 |
| 阿市 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | ✗ 素材庫跑步 | △ 未驗 | ✗ 同 idle | ✗ 同 idle | 11 |
| 仙石秀久 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | 11 |
| 德川家康 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | 11 |
| 山縣昌景 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | 11 |
| 大熊朝秀 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 素材庫跑步 | ✗ 素材庫 | ✗ 同 idle | ✗ 同 idle | 11 |
| 佐佐木小次郎 | △ 未驗 | △ 未驗 | ✓ | △ 未驗 | △ 未驗 | ✓ | ✓ | ✗ 素材庫跑步 | △ 已驗 2.63s | ✗ 同 idle | ✗ 同 idle | 8 |
| 大谷吉繼 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | 11 |
| 前田利家 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | 11 |
| 小島貞興 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | △ 未驗 | ✓ | ✗ 素材庫跑步 | △ 未驗 | ✗ 同 idle | ✗ 同 idle | 10 |
| 島津義弘 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 素材庫跑步 | ✗ 素材庫 | ✗ 同 idle | ✗ 同 idle | 11 |
| 前田慶次 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | 11 |
| 濃姬 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 無 | ✗ 無 | ✗ 素材庫 | ✗ 素材庫跑步 | ✗ 素材庫 | ✗ 同 idle | ✗ 同 idle | 11 |

合計 23 位英雄、253 個槽位，待補 233 個（只有 ✓ 算符合規格）。

- 沒有一位英雄整套符合。最接近的是雜賀（缺 walk、6 秒與 10 秒 idle）。
- 全部英雄共通的缺口：walk 4 秒循環（全是素材庫跑步或沒有）、6 秒與 10 秒 idle（全部和 idle 同一支或沒有）。
- 仙石、德川、山縣、大熊、大谷、前田利家、島津、前田慶次、濃姬還沒有任何自己的動補片。

### 遊戲端支援現況（2026-11-23 查碼，未實機確認）

| 功能 | 現況 | 證據 |
|---|---|---|
| 3 個攻擊、3 個爆擊輪流播 | **已支援**。伺服器每揮一次 `attack_seq` 加 1；前端以 `(entity_id<<32 \| attack_seq) % 變體數` 選 attack／attack_2／attack_3（爆擊同理）。攻擊和爆擊共用同一個計數，所以混著爆擊時各自不會照 1→2→3 走。 | `omoba-core/src/runtime/native/tick/hero_tick.rs:305`、`omfue/bridge/src/projection.rs:288`、`OmAnimatedUnitActor.cpp:871-881` |
| idle 依閒置時間觸發 6 秒、10 秒版 | **不支援**。`idle_variant_id` 是全域時鐘每秒換一次（`(tick/fps)%3+1`），和英雄站多久無關；三個 idle 又綁同一支片，換槽位時 `PlayNativeSlot` 會重播並混合，可能每秒重起一次待機。 | `projection.rs:215-216`、`OmWorldBridgeActor.cpp:6859`、`OmAnimatedUnitActor.cpp:349-372,818-819` |
| ↳ 2026-11-23 已實作（火槍 session，omfue 19efd180） | **已支援**。前端忽略 `IdleVariant`，一般待機一律播 `idle`；站滿 6 秒播一次 `idle_2`，再 10 秒播一次 `idle_3`，之後重來（6、10 秒是使用者說的片長，觸發時間是沿用的設計選擇）。攻擊、移動、施法、受擊、狀態組、死亡、隱藏會重設；沒綁片或和 idle 同一支時不播。實機確認：雜賀暫綁 Hit／Cast，照 6 秒、10 秒間隔輪流觸發（`target/flowhmr/land/gun-dev/idle/live2/match/ue-p1.log`，暫綁未提交、已還原）。**野怪與中立生物也適用、刻意保留**：牠們的 idle_3 綁了和 idle 不同的片，現在約每 16 秒播一次（以前伺服器每秒換變體時約三分之一時間在播），只是畫面表現、不影響玩法（B 2026-11-23）。 | `OmAnimatedUnitActor.cpp` `UpdateNativeIdleFidget`、`SelectNativeIdleFidget` |
| 伊達平時刀、開大換槍 | **部分**：開大（`b04t_gun` 狀態）時動作換 `gun_*` 槽位、武器 mesh 由刀換成槍（同一個 hand_r 元件換 mesh）。**沒有一手槍一手刀**；gun 組只有 gun_attack、gun_attack_3、gun_critical。 | `moba_tripo_hero_visuals.lua:26-29,151-152,371-380`、`OmAnimatedUnitActor.cpp:384-416,544-548,828-848` |

### 實作方案

1. **閒置觸發 idle（C++，前端）**：在 `AOmAnimatedUnitActor` 記錄進入一般 idle 的時間；站滿 6 秒播一次 `idle_2`（6 秒片，不循環）、站滿 10 秒（從上一次發呆結束起算）播 `idle_3`（10 秒片），播完回 `idle` 並重設計時。用既有的 `PlayNativeTransient` 播單次片。`projection.rs` 的 `idle_variant_id` 改成固定 1（Rust bridge），或前端忽略它，避免每秒換槽重播。Lua 綁定 idle_2／idle_3 給各自的片。改 omfue C++ 與 bridge 要先通知 A，經 land_to_live 放回。
2. **伊達一手槍一手刀（Lua＋C++）**：visuals 的 `sets` 允許副手（例如 `sets={gun={..., hand='hand_l', offhand=true}}`），拿掉同手斷言（:374）；C++ 給副手附件一個真的元件、平時隱藏、開大時顯示（`ShowNativeWeaponLook` 旁），武器隱藏與槍口位置跟著改。另外要新拍「右手刀、左手單手持槍」的動補片（現在借雜賀的是雙手持槍，不能用），並補 gun_attack_2、gun_critical_2／3。
3. **3 攻擊、3 爆擊**：遊戲端不用改，只缺片。攻擊、爆擊各自照 1→2→3 輪流算是可選項（要把計數拆開，牽涉伺服器，屬玩法表現，先不動）。

### 換 idle 的連動規則（巡檢 2026-11-23）

idle_2（6 秒）、idle_3（10 秒）是單次播放的發呆片，頭尾各 30 格融入「主 idle 的某一格姿勢」（bake 的 `--start-pose <idle>.npz@<格>`，記在 baked json 的 `start.pose`），播完回主 idle 才不會跳。所以：

1. **換主 idle 時，idle_2、idle_3 同一批重 bake**：`--start-pose` 改成新 idle 的 `.npz@<loop 起點>`（Grok 4 秒 idle 是 `@20`），重跑檢查、並排影片，舊片移到 `_舊版_<日期>/`。
2. **同一批放回**：新 idle、重 bake 的 idle_2、idle_3 一起匯入、一起交 land，不要拆開；只換 idle 會在 idle 和 idle_2／idle_3 互切時，從新姿勢跳回舊姿勢（例如站直跳成合掌、深蹲），髖部朝向一致也一樣。
3. **cast、新攻擊、新爆擊**的 `--start-pose` 也用新 idle。
4. 放回前比對新 idle 的髖部朝向和現用攻擊、爆擊起手（HBFF rows.csv 的 hip）；差太多就整支 `--face-turn` 轉正再 bake（阿松 IdleQ 轉 +55°、村上 Idle6K／Idle10K 轉 +50°）。

起因：兒島 IdleK（Idle6K 融入舊深蹲 idle）、阿市 IdleQ4（Idle6Q、Idle10Q 融入舊合掌 idle），兩次都是玉子在放回前抓到。
