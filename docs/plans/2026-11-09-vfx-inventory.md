# omfue 特效（VFX）缺口盤點

盤點日期 2026-11-09，master `7214e211`。盤點時只讀。生成管線見 [vfx-generator-pipeline.md](../character_pipeline/vfx-generator-pipeline.md)。完整逐列清單在 [2026-11-09-vfx-inventory.tsv](2026-11-09-vfx-inventory.tsv)（886 列，依優先分數排序）。

## 一句話結論

一局實際對戰中**最常看到的畫面全部是佔位或扁平圖**：普攻出手是 55cm 黃色圓盤、投射物是 0.2 秒色帶、死亡／復活／回城／引導是著色地面環、升級和護盾只有 HUD 文字。英雄技能方面，**預設對局的 10 位 Bot 英雄（每局必出場）82 個 cue 有 79 個沒有任何覆寫，只畫 cue 類型佔位**；花了心力做「共用族配方」的是 Spotlight 十位，但他們只有玩家選到才會出現。


## 生成進度（照本表優先順序）

| # | cue | 系統 | 預覽（VFXLite 灰背景）自評 | omoba 建置 | omfue 實機（真田幸村 spotlight 錄影） |
|---|---|---|---|---|---|
| 1 | `fx_attack` | `NS_gen_fx_attack` | 可用：前推光條＋光團 0.2 s；偏小，高頻普攻刻意壓小 | 已建 | 未單獨確認（普攻段落 1.5 fps 抽格看不出前推光條） |
| 2 | `fx_hit` | `NS_gen_fx_hit` | 良好：暗核＋橘星＋環＋火花 0.2 s，推到身體前方 | 已建 | 已見：普攻命中時目標身上的橘色閃光（`ingame_sanada_attack_death.jpg`） |
| 4 | `fx_impact_ring` | `NS_gen_fx_impact_ring` | 良好：光團＋火花＋地面環 0.3 s | 已建 | 未錄到（真田沒有投射物普攻） |
| 6 | 死亡 `fx_death` | `NS_gen_fx_death` | 良好：暗漬（留到 1 s）＋紅環＋煙＋餘燼 | 已建 | 已見（第 2 批）：真田死亡時腳下紅環與黑煙（`ingame_batch2_sanada.jpg` 46.4–46.9 s）。第 1 批沒出現的原因：死亡是實體移出世界、不是生命 0 的幀，已改由 `RemoveEntity` 觸發 |
| 9 | `fx_crit` | `NS_gen_fx_crit` | 良好：金色十字斬＋星＋環，明顯比一般命中大 | 已建 | 未錄到 |
| 18 | `cast` | `NS_gen_cast` | 良好：暗底＋雙環＋上升光條；`check` 全部通過 | 已建 | 已見：真田每次施放，腳下雙環、白藍光柱與上升光條，大小約兩個英雄寬（`ingame_sanada_w_cast_hit.jpg`）；遊戲光照下比預覽淡 |
| 27 | `a02w_poison_number`（稻姬） | `NS_gen_a02w_poison_number` | 良好：綠色毒濺＋紫邊環＋落下毒滴＋地面毒環 | 已建 | 未錄（稻姬不在本次錄影） |
| 28 | `a07r_crit`（本多忠勝） | `NS_gen_a07r_crit` | 可用：前方 380 cm 槍光（第 3 版改成短段光團鏈，斜後方也看得到）＋槍尖星芒＋碎片；仍偏細 | 已建 | 未錄 |
| 29 | `b04w_fire_hit`（伊達政宗） | `NS_gen_b04w_fire_hit` | 良好：火焰序列圖＋餘燼＋焦環（第 2 版修掉爆白） | 已建 | 未錄 |
| 30 | `b06e_hit`（真田幸村） | `NS_gen_b06e_hit` | 良好：交叉炎牙＋火焰＋火花 | 已建 | 已見：W 命中時目標身上火焰；第 2 批把 `CameraOffset` 降到 45 後火焰留在身體上，不再偏到頭頂 |
| 7 | `fx_stun`、`generic_stunned`、`b06e_stunned`、`b29w_stunned`、`c15t_stunned` | `NS_gen_stun` | 良好：頭上三顆星繞圈＋光環＋柔光，循環 | 已建 | 已見（第 3 批）：阿松 Q、村上 Q 的暈眩目標頭上星星與光環（`ingame_b3_omatsu.jpg`、`ingame_b3_murakami.jpg`）。第 2 批沒出現的原因：很多技能的暈眩 buff id 就是 `stun`，原本只對 `*_stun` 套 `fx_stun`，已補上；星星原本在名牌高度，降 40 英雄公分 |
| — | `b06e_flame_bolt`（真田 W 飛行） | `NS_gen_b06e_flame_bolt` | 可用：灰背景下不動，只看得到頭部光團 | 已建 | 已見：從槍尖到目標一道火焰尾跡（11.25 s），`bFxLoop`＋`bFxFaceMotion` |
| — | `b06t_hit_shake`（真田 R 普攻命中）、`a07t_cleave`、`b08w_hit_sound` | `NS_gen_heavy_hit` | 良好：兩道交叉斬光＋閃光＋地面衝擊環＋碎片 0.45 s | 已建 | 已見：R 期間每次普攻命中目標身上的金橘斬光與閃光（log 17 次，23.5／23.9 s） |
| — | `b06w_rally_glow`（真田 Q）、`a02e_bow_glow`、`b06r_cooldown_tint` | `NS_gen_buff_aura` | 可用（第 2 版加亮）：腳下開環＋上升光條＋身體柔光，循環 | 已建 | 已見：Q 後自己與隊友腳下橘色環與光（2.2–3.0 s，`OM_STATUS_CUE … art=1`） |
| — | `b06r_guard_glow`、`a07w_shield`、`b08r_soul_shield`、`c17w_guard_glow` | `NS_gen_guard` | 良好：身體外殼光＋外緣環＋地面環＋上升光點，循環 | 已建 | 未錄到：本多 W 的狀態是 `a07w_convert`（不是 `a07w_guard`），錄影裡沒有護盾狀態 |
| — | `a02w_poison_glow` | `NS_gen_poison_status` | 可用：綠色氣泡上升＋毒滴＋暗紫核 | 已建 | 已見：稻姬 Q 的中毒目標身上綠光與氣泡（`ingame_b3_inahime.jpg`） |
| — | `a34e_frost`、`a34r_frost`、`a34w_frozen` | `NS_gen_frost_status` | 可用：冰面圓＋霜環＋身上閃光＋落雪 | 已建 | 已見：阿松 W、E 的目標腳下霜環、冷霧與閃光（`ingame_b3_omatsu.jpg`） |
| — | 第 3 批狀態：`b01w_sniper_stance`、`b29e_aura_glow`、`b29r_morale_glow`、`c17e_blessing_glow`、`a07d_glow`、`a07t_eyes`、`b06t_strafe`、`c15t_arrow_glow`（增益光環）；`b01t_flame_aura`、`c15e_fire`（燃燒 `NS_gen_burn`）；`b29e_armor_ring`、`a34t_debuff`（`NS_gen_debuff`）；`b29e_move_slow`（`NS_gen_slow`）；`c17w_root_glow`（`NS_gen_root`）；`a34t_godray`（`NS_gen_godray`）；`a02t_windrun`、`b06t_haste_glow`（`NS_gen_windrun`）；`a02w_orb_projectile`（`NS_gen_orb`） | 見左 | 可用（`preview_batch3*.jpg`） | 已建 | 已見：`a02e_bow_glow`、`a02t_windrun`（淡）、`a07d_glow`、`a07t_eyes`、`b29e_armor_ring`、`b29r_morale_glow`、`a34t_godray`（太淡，已加亮）；其餘未錄 |
| — | 第 3 批一次性：`a07e_slam`、`b29t_strike_fall`、`b08r_soul_shield_burst`、`c17w_break`、`c17d_heal`、`b04t_shot`、`c15t_arrow_attack`、`b01r_hit`；飛行 `b04w_fire`、`b04t_bullet` | `NS_gen_slam`、`slam_small`、`nova`、`heal`、`muzzle`、共用 `b04w_fire_hit`、`b06e_flame_bolt`、`NS_gen_bullet` | 良好（`preview_batch3.jpg`） | 已建 | 已見：本多 W 的坑與震波、村上 R 的落擊（原本用大號，47 次疊滿畫面，改小號 0.55 倍）；其餘未錄 |
| — | 第 4 批：英雄自己的施放 9 個（`NS_gen_spell_cast`）、`a34e_iceberg`（`ice_burst`）、`c17r_flash`、`c17t_aurora`、`b29e_thunderclap`（`holy_strike`）、`b29e_slam`、`b29w_earthshock`、`b04e_blast`（`slam`）、`b01e_summon`（`summon`）、`b08e_mana_burn`（`nova`）、`b08d_afterimage`（`fx_crit`）、`b04w_path`、`c15e_burst_arrow`、`b04e_impact`（`b04w_fire_hit`）；飛行 `a34w_bolt`、`a34r_breath`、`c15w_frost_arrow`（`frost_bolt`）、`b08w_fang`、`b08d_fang`、`b08t_sky_fang`（`energy_bolt`） | 見左 | 良好（`preview_batch4.jpg`；飛行要實機看） | 已建 | 已見（`ingame_b4_*.jpg`）：阿松 Q 施放與寒霜彈飛行、市的天罰與極光光柱、W 施放、淺井的魔力燃燒與魂盾爆發、伊達 R 槍口煙與子彈；七位英雄的錄影 log 中這 28 個 cue 都是 `art=effect` |
| 6、12 | `fx_death`、`fx_respawn` | `NS_gen_fx_death`、`NS_gen_fx_respawn` | 良好 | 已建 | 已見：所有英雄死亡；復活在 Bot 對局 log `cue=fx_respawn unit=860 art=effect`（自己的英雄 09:32:47 死、2 秒後新實體 860 回來） |
| 10、11、13、14、15、16 | `fx_recall`（`NS_gen_recall`）、`fx_level_up`（`NS_gen_level_up`）、`fx_heal`（`NS_gen_heal`）、`fx_shield`（`NS_gen_guard`）、內建 `root`／`silence`／`slow`（`fx_root`、`fx_silence`、`fx_slow`）、`move_slow` | 見左 | 良好（`preview_batch5.jpg`） | 已建 | 回城已見於 Bot 對局 log（`OM_CUE_LOOP cue=fx_recall`）；第一版每秒重播一次（回城旗標在狀態更新之間閃斷），已改成關掉 0.4 s 才結束；升級第一版沒觸發（每個 presentation snapshot 都把 `OwnedHeroLevel` 清 0），已改用自己的計數 |
| — | `c15w_impact`、`b08d_hit_sound` | 共用 `NS_gen_fx_impact_ring`、`NS_gen_fx_hit`（換色） | 同原系統 | 已建 | 未錄 |

另有 `fx_respawn`（#12 復活）：預覽良好（青色光柱＋開環＋上升光點），已建，未錄。

第 2 批（2026-11-09 下午）也修了第 1 批的問題：發光色乘 0.6（遊戲亮地面下原本偏白）、暗核 alpha 0.75、`CameraOffset` 90→45；狀態類生成系統改掛根元件、世界縮放 1。預覽 `preview_batch2.jpg`、`preview_batch2_v2.jpg`，實機 `ingame_batch2_sanada.jpg`。

對照圖在 [docs/acceptance/2026-11-09-vfx-gen/](../acceptance/2026-11-09-vfx-gen/)。實機錄影：`record_hero_spotlight.lua --hero sanada_yukimura`，log 中 `OM_CUE … cue=cast art=effect`、`cue=b06e_hit art=effect`。

| 3、5 | `fx_projectile`（塔的射擊） | `NS_gen_projectile` | 可用（灰背景下不動） | 已建 | 未錄到：雜賀孫市的普攻錄影裡沒有。查到正式對局的 `FxProjectile` cue 只來自 `tower_fire_fx`（`omfue/bridge/src/projection.rs`），也就是只有塔；英雄與小兵的遠程普攻是投射物實體，外觀走投射物內容目錄，不經這條路徑，要另外處理 |

預設 Bot 陣容 82 個 cue：80 個已有生成特效；`c17w_chain`（連線，要 Niagara 的 Position 型參數 `To`，DreamFX 文字還沒有寫法）與 `b04t_gun_model`（武器模型外觀，不是粒子）不在本管線。

第 7 批（2026-11-09 晚上）：

- 投射物實體（英雄、小兵的遠程普攻，kind 5）：新出現的投射物在本幀 cue 處理完仍沒有任何特效時，掛上 `fx_projectile_entity`（`NS_gen_projectile`，金色，朝運動方向轉，最多 20 秒）。有自己飛行 cue 的技能投射物（例如冰箭 `c15w_frost_arrow`）不受影響。
- 清單其餘 cue 依規則接上生成系統（`scripts/fx_gen/auto.lua`，由 `fx_family.lua --ini` 合併）：依 cue 種類（effect／aura／projectile／impact／area／channel／summon）、id 裡的元素詞（火、冰、毒、雷、聖、暗、水、風、土、刀）與原有顏色挑系統與色調；沒有元素也沒有顏色的，依英雄前綴給一個固定色。保留原列的地面標記、模型與延遲，只換掉粒子欄位。結果：699 個 cue 接上生成特效；音效、語音類 45 個保持原樣（避免每句台詞多一團光）；手勢、連線等其他 52 個不在此列。
- 分布：nova 169、buff_aura 142、energy_bolt 57、spell_cast 42、fire_hit 35、holy_strike 34、其餘 220。nova 與 buff_aura 佔一半，同類技能看起來會很像，之後若要逐一調整，從這兩類開始。
- 實機：Spotlight 錄了大谷吉繼、大熊朝秀、前田慶次、濃姬、最上義姬、織田信長（`ingame_b7_spotlight_*.jpg`），技能 cue 在 log 中都是 `art=effect`，畫面上顏色與元素相符（織田信長的雷與尖刺偏弱，之後細調）；這輪發現音效列也被套上特效，已改為跳過。
- 還沒在實機看到：投射物實體的通用飛行（這條路徑刻意不寫 log，雜賀與玉子的普攻是瞬發，不產生投射物實體）、塔射擊。

第 8 批：連線 `c17w_chain`、`runtime_tether` → `NS_gen_chain`。系統宣告 `Position To`，沿著系統到 `To` 的直線在世界空間生成抖動光點；執行期 `CatalogCue` 設 `To`（腳本 cue 是目標；非腳本 cue 是另一端）。omfue 的固定版本 DreamFX 認得 Position 型別，只是建置時會掉預設值，而執行期一定會設值，所以不需要升級外掛。實機：阿市 Q「光鍊罰則」（`ingame_b8_chain_oichi.jpg`）；實際播放的是 `runtime_tether`，每 0.5 秒重播一次；`c17w_chain` 本身在這次錄影沒有發出。

第 9 批：

- 變體：nova 新增光柱、碎片、噴泉、花瓣、脈衝 5 種，buff_aura 新增頭頂光環、浮動光點、火焰、地面印記、閃光 5 種（`scripts/fx_gen/effects_variants.lua`）。`auto.lua` 先看 cue 名稱的字詞（例如 bless→光環、rage→火焰、burst→碎片、mark→脈衝），沒有就依英雄前綴固定挑一種，同一位英雄的技能風格一致、不同英雄分得開。分配後 12 個系統裡最多的是 aura_sigil 51 個；測試要求每種變體最多佔同類的 40%。
- 織田信長：`a25e_spikes`→新系統 `NS_gen_spikes`（深紅尖刺從地面竄出，加焦痕與塵土）；`a25w_cast`／`a25w_bolt`／`a25w_hit` 改為紫雷；`a25t_victory_spin`（深紅障壁）→深紅火焰光環。
- #8 通用 buff 環：英雄身上沒有專屬外觀、60 秒內會結束的狀態（施法前搖 `cast_preparation` 除外），改用 `fx_buff_generic`（金色浮動光點）。小兵與長效狀態保留原本的環，避免高負載場景多出大量 Niagara。
- #17 引導：引導期間在單位上掛 `fx_channel`（`NS_gen_channel`：光點從周圍往身體收攏、身上脈動），原本隨進度放大的青環保留；引導結束或回城時停止。前田慶次 R「瞬雷閃」實機觸發。
- 光鍊：加一條淡的深色底線，光點減亮，在遊戲光照下看得出藍色。
- 塔射擊：塔射擊的 `FxProjectile` cue 沒有起點與終點，`FlightCue` 不會執行；塔的砲彈和遠程普攻都是投射物實體，走 `fx_projectile_entity`。暫時加的拍照 log 證實這條路徑在對局中持續觸發，實體位置正確；但唯一一張在畫面內的截圖沒看到飛行光點（可能投射物存活太短），畫面仍未確認。暫時程式已移除。
- 實機：`ingame_b9_oda.jpg`、`ingame_b9_otani.jpg`、`ingame_b9_maeda_channel.jpg`、`ingame_b9_chain.jpg`；預覽 `preview_b9_variants.jpg`、`preview_b9_spikes_chain.jpg`。

第 10 批：

- 投射物實體飛行已在近景確認：暫時加的程式在投射物出現時把鏡頭固定並拉近，連拍 0.05／0.12／0.25／0.5 秒（`ingame_b10_projectile_closeup.jpg`）。投射物存活 0.5 秒以上、橫越畫面；光球與拖尾都看得到，高度在胸口；第 5 組是從塔射出的砲彈。問題是偏白、拖尾斷成一顆顆：已改為較飽和的橘色（1.0, 0.55, 0.12），拖尾每秒 160 個、核心縮小。暫時程式已移除。
- 道具：清單 119 個道具 cue 中 117 個已接上生成特效；`item_money_bag/general_sell`（賣出）與 `brave_ring_slam_gesture`（手勢）沒有畫面。實機：105 個主動道具用道具 spotlight 每次 6 個實際使用（進行中）；53 個被動道具沒有可按的主動效果。
- 全英雄巡檢：`record_hero_spotlight --all` 進行中；每招用施放前後的關鍵影格自動檢查有無特效、爆白、太淡、偏灰。

第 11 批（巡檢結果與十位英雄細調）：

- 道具巡檢：6 個一組會被商店配方互相吃掉，實際改成每次 1 個，105 個主動道具都跑過。83 個在 log 裡播出自己的生成特效；增益類多半顯示為狀態 cue（`OM_STATUS_CUE`，例如清酒、月輪鏡、村正走 `fx_buff_generic`）。仍是佔位的只有 6 個聲音 cue。實機看不到專屬畫面：泉守兼定（治療 420，沒有任何 cue）、備前長船兼光與浪人十手、無敵大太刀、轉移大太刀（被動）、林之卷軸／下忍／中忍（召喚，只看得到單位本身）、土牆書（石牆本身）、武士服（設計上沒有效果）。
- 十位英雄巡檢：`record_hero_spotlight --all` 只錄 `M.HEROES` 這十位，不是全英雄。自動檢查只標出大熊 W、E 偏灰／太淡與濃姬 E 被動太淡；`fx_layer_*` 被標成佔位是誤判（它們是地面貼圖或道具模型，沒有粒子系統）。逐張看圖另外找到「只有白色光點」的招：原因是這些招的主體 cue 名稱像音效（`_vo`／`_sound`／`_voice`），用的是 `fx_recipes/<hero>.lua` 的舊 sprite pop，濃姬 Q 的 `a26w_flak_sound` 與爆擊 `a26r_crit_gesture` 甚至沒有美術。
- 修正（`registry.lua` 第 11 批）：德川 E `a01r_vo`→新系統 `NS_gen_spikes_wide`（尖刺鋪滿 2.6 倍範圍，中央刀刃也用技能顏色）、`a01r_thunder_sound`→藍色落雷；濃姬 Q→槍口火光、爆擊→爆擊特效；大谷 Q `a12w_glow`→紫色碎石爆、W `a12e_vo`→紫色施放；大熊 W `b26e_voice`→紅色光柱；前田利家 R `a14t_vo`→金紅光柱；島津 W `c03e_vo`→土橘色碎石。光柱加粗加高、地面環加大。
- 白色光點的真正來源是第 9 批的通用狀態光環 `fx_buff_generic`：金色浮動光點增益 4.6 在遊戲光照下爆成白色棉球。已改為較小（22）、增益 2.2、橘金色（1.0, 0.62, 0.18）。
- 驗證時的陷阱：暫時加的診斷 log 證實這些腳本 cue 生成在施放者腳下、縮放 1、在播放中且可見。之前以為「看不到」，是因為我用 log 時間換算影片時間時晚了約 0.8 秒，抓到的是特效結束後的畫面。`record_hero_spotlight` 的 `*_effect` 關鍵影格也常落在特效之後，所以拿關鍵影格做的自動巡檢會低估施放瞬間的特效。暫時的位置兜底與診斷 log 都已移除，live 與 HEAD 相同。

- 抓圖時間修正（監控要求）：
  - 我自己抓圖用的腳本（暫存區，未進 repo）以「錄影開始 +1.15 秒」估算影片時間，結果晚了約 0.8 秒。
  - 錄影工具的影片時間軸本身正確：用每格實際擷取的時間戳組成。但它的「特效」關鍵影格固定取施放後 1.2 秒，一閃即逝的特效那時已經結束。
  - 已在 `record_hero_spotlight.lua` 加施放後 0.45 秒的 `_burst` 關鍵影格（原本 1.2 秒的 `_effect` 保留），測試斷言同步更新。這份測試在 HEAD 已有兩處過時斷言（英雄數 8、slot 數），與這次改動無關。
  - 道具巡檢只看 log，不受影響。
  - 更早幾批的驗收照片都是「看得到」的正面確認，不受影響；受影響的是判成看不到或偏淡的項目。這些都用 `--encode-only` 從原本的錄影重抽爆發影格重判，沒有重錄。
- 重判後的弱項表（巡檢那一輪的錄影，用爆發影格或以施放時間精確抽格）：

| 招式 | 原判 | 重判 | 處理 |
|---|---|---|---|
| 濃姬 Q 連銃 | 看不到 | 看得到（敵人身上爆炸＋子彈軌跡），施放者身上原本沒有美術 | 加槍口火光 |
| 濃姬 E 爆擊 | 太淡 | 子彈軌跡看得到，爆擊本身沒有美術 | 加爆擊特效 |
| 濃姬普攻 | 看不到 | 確實沒有特效 | 未處理 |
| 大谷 Q 智芒乍現 | 看不到 | 看得到但偏淡（細紫環） | 改寬版紫色尖刺 |
| 大谷 W 玄能通貫 | 白點 | 看得到（紫色環） | 換成紫色施放特效 |
| 德川 E 雷霆刃 | 白點 | 看得到（環＋藍色落雷），偏弱 | 改寬版藍色尖刺 |
| 大熊 W 血性狂怒 | 白點 | 看得到，紅色鬼面＋紅環，辨識度高 | 改回原本配方 |
| 大熊 E、大谷 X（被動） | 太淡／偏灰 | 被動本身沒有出招畫面 | 不處理 |
| 前田利家 R 狂怒 | 白點 | 只有淡淡大環，確實偏弱 | 改金紅光柱 |
| 島津 W 震地斧 | 偏小 | 看得到（藍色裂地環） | 加土橘碎石 |
| 阿市 Q 光鍊 | 太淡 | 0.9～1.5 秒藍白光鍊清楚 | 不需要改 |
| 織田信長 Q 導雷 | 偏灰 | 1.0 秒命中與施放的環偏白 | 紫色改得更飽和 |

  - 自動指標（亮度變化比例）會把鏡頭與角色移動也算進去，「有沒有特效」只當初篩，最後以看圖為準。

第 12 批：

- 濃姬普攻：精確抽格（`spotlight_cast` 後 0.1～1.6 秒）看得到槍口星形火光、橘色彈道與命中火花，原判「沒有特效」是抓圖時間造成，不需要補。
- 織田信長 Q 實機確認：命中與施放處的環改為明顯的紫粉色，目標上方有紫色雷柱；施放者頭上仍有一團偏白的施放核心光，可接受。
- 新工具 `scripts/fx_overlap_check.lua`：從實機 log 找同一單位、同一影格同時開始的特效，對照 CueOverrides 的系統與顏色。檢查項目：
  - 同一系統同時播兩次（`same_system`）。
  - 不同來源顏色太近（`hue_clash`）：通用 cue 對技能，或不同招式之間；同一招的幾層同色系視為一致，不標。
  - 兩個近白色疊加（`pale_stack`）。
  - 同時 5 個以上（`crowded`）。
- 十位英雄跑出的結果與處理：
  - 通用施放 `cast` 是藍色，和佐佐木、島津、前田慶次、德川、大熊、山縣的藍色技能撞色，等於把每位英雄的施放都蓋成同一種藍。已改成暗、低飽和的冷灰藍（0.32, 0.36, 0.45），只當淡淡的提示。
  - 大熊 X 的 `b26w_shockwave` 與 `b26d_thunder_clap` 同時畫同一個落雷系統。前者改為橘紅碎石。
  - 濃姬爆擊與她的橘色攻擊撞色，改為亮黃。
  - 德川 W 的網 `a01e_net` 與內建定身 `fx_root` 同時畫同一個定身環。網改為金色地面印記。
  - 保留不改：狀態類（頭頂星星、增益小光點）與技能爆發同色，但兩者的大小與位置不同；大熊兩招本來就是連招；山縣借用伊達的命中特效。

### 尚未生成或尚未實機確認（2026-11-10，對照 TSV 886 列與所有實機 log）

「已實機」是指至少一份實機 log 有 `OM_CUE … art=effect`、`OM_STATUS_CUE … art=1` 或 `OM_CUE_LOOP`。內建事件（普攻、命中、死亡等）不寫這些 log，所以要另外核對。

| 分組 | 生成且已實機 | 生成但未實機 | 舊系統／地面圖 | 沒有特效 |
|---|---|---|---|---|
| 預設 Bot 陣容（82） | 68 | 14 | 0 | 0 |
| Spotlight 十位（122） | 93 | 2 | 27（名稱像音效、保留配方的 pop） | 0 |
| 其他本體英雄（534） | 439（第 13 批後） | 55 | 6 | 33（手勢與音效） |
| 道具（121） | 93 | 26 | 0 | 3（賣出、手勢、閃現起訖） |
| 通用事件（27） | 由 `fx_*` 接手者多數已實機，見下 | | | |

通用事件中，已實機確認：
- 普攻 `fx_attack`／`fx_hit`
- 投射物 `fx_projectile_entity`
- 死亡、暈眩、通用狀態環 `fx_buff_generic`
- 引導、連線

尚未確認：
- 升級 `fx_level_up`、復活 `fx_respawn`、回城 `fx_recall`
- 護盾 `fx_shield`、治療 `fx_heal`
- 塔攻擊命中、野怪返回、召喚物出現、眼、地面傷害區
- 隱身／變形外觀
- 預設陣容的 `NS_AI_*` 規格（未接線）

分批計畫：
1. 第 13 批：其他 77 位本體英雄逐一 spotlight。用爆發影格與 `fx_overlap_check` 篩出弱項並修正。
2. 第 14 批：被動與沒觸發到的道具共 26 個，用 `omoba_preview` 拍照驗證。
3. 第 15 批：一般對局錄影，確認小兵、塔、野怪、建築、地圖與升級／復活／回城／護盾／治療。
4. 預設陣容未實機的 14 個（多為狀態與連線），併入第 15 批的對局。

第 14 批（被動與沒觸發到的道具，預覽驗證）：

- `omoba_preview.py` 加 `--tint R,G,B`，照遊戲設定 `User.Tint`。
- 26 個「生成但未實機」的道具 cue 逐一用各自的系統與顏色在灰背景拍 0.15／0.4／0.9 秒（`preview_b14_items.jpg`），全部出圖、顏色正確。
- 唯一不對題的是新月大太刀的 `new_moon_debuff`：自動對應落到英雄雜湊的橘色，改為暗紫。
- 仍沒有特效的 3 個：賣出、手勢、閃現起訖。前兩個本來就沒有畫面；閃現 `blink_dagger_start/end` 留待第 15 批對局確認。

第 13 批（其他 77 位本體英雄逐一 spotlight，`target/fxgen/sweep77/`）：

- 77 位全部錄完，沒有失敗。其他本體英雄的 cue 由「生成且已實機」26 個增加到 439 個；另有 55 個生成但這次沒觸發，6 個舊系統或地面圖。
- 「沒有特效」的 33 個全是手勢（`*_gesture`）與音效（`*_sound`）。它們本來就只觸發動作或聲音，每個技能另有自己的可見 cue，所以不補。
- 爆發影格檢查：約 430 次技能示範中，沒有完全看不到的，17 次偏淡（不含被動）。逐張看過後分成三類：
  - 狀態外觀錯用：松姬 Q 的靜默 `c19w_silence` 沒有專屬外觀，落到通用增益光點。現在 buff id 結尾是 `_silence`／`_root`／`_slow` 的狀態改用內建的靜默、定身、緩速外觀（`OmUnitActor::SyncStatusCue`），與原本 `_stun` 的作法相同。重錄松姬後，施放 1.4 秒時伊達頭上出現紫色靜默環（`ingame_b13_silence.jpg`）。
  - 技能內容本身沒發出可見 cue（不是特效問題）：竹中 Q 水式神、瀧川 R 修羅吞世刀、鳥居 W 血魄連結、太原雪齋的技能（借用別的英雄的 cue）。這些要改 base_content 腳本，列為後續。
  - 命中點在畫面外，或本來就是細線範圍提示：平手 W、齋藤朝信 C、風魔 E。不改。
- 重疊檢查（`fx_overlap_check`）共 71 筆：
  - 通用增益光點的橘色與十幾個火焰、刀系技能撞色（22 筆）。改為香檳色，飽和度低於撞色門檻。
  - 同一時間畫同一系統：佐久間的護盾光與施放共用施放系統（另有 5 個特效同時出現），改為青色脈衝；宮本 R 與 E 同為光柱，R 改為聖光擊；小早川騎乘、光環與通用增益同為光點，騎乘改為疾風、光環改為地面印記；蜂須賀 R 與 W 同為毒數字，R 改為綠色碎片。重錄四位後，宮本與佐久間的同系統重疊消失；佐久間一次 5 個特效同時出現仍在，但已各是不同系統與顏色，保留。
  - 保留不改：頭頂暈眩星星與技能自己的暈眩、睡眠、定身外觀重疊（兩者都在表示同一個狀態）；同一位英雄同一主題的顏色（立花的雷、丹羽的火）；毛利的致盲光就是造成暈眩的那道光；閃現起訖本來就是一組。

第 13 批之二（偏淡技能追查、56 個沒觸發的 cue）：

- 四個偏淡技能的原因：
  - 竹中 Q：施放時只發音效 cue `a04w_wing_sound`。在 registry 改為藍色召喚特效。
  - 鳥居 W：施放只有語音，連結狀態是淡青色光環。施放改紅色施法光，被連結的敵人改紅色減益，鳥居自己改紅色火焰光環。
  - 以上兩招只改 registry，沒有動技能腳本，玩法不變。重錄後確認：竹中 Q 施放 1.0 秒時身邊出現藍色召喚圓頂；鳥居 W 施放時出現紅色光，之後身上有紅色火焰光環（`ingame_b13b_takenaka_torii.jpg`）。被連結敵人身上的紅色減益原本不明顯，改成紅色地面印記後很清楚（`ingame_b16_torii_takigawa.jpg`）。
  - 瀧川 R：技能本身有 `a32t_sonic_wave`，但錄影時用戶端每次按 R 都回 `Ability R rejected`，技能沒放出來。是錄影條件問題，不是缺特效。
  - 太原雪齋 Q：伺服器拒絕施放（`cast refused at settlement reason=summon_placement`）。改在離英雄較遠、兩個不同的點施放，仍然被拒。所以不是站位問題：`cast_settlement::plan_summons` 對任一塊岩石的檢查失敗（召喚數值、擁有者與隊伍、放置）就拒絕整次施放。推測是技能本身的玩法問題，不是缺特效，列為後續。
- 56 個生成了但這次沒觸發的 cue（`target/fxgen/` 下的錄影都算進去），依原因分：
  - 掛在 `visibility = "hidden"` 的狀態上，約 17 個（`a04w_ambient`、`a20w_waters`、`a21w_attack_projectile`、`a30w_call_bird`、`a35e_seal_flame`、`b07e_insight_beam`、`b10w_spirit_glow`、`b13t_tornado`、`b13d_*`、`b34e_spike_fx`、`c07t_cloud`、`c08w_poison`、`c16r_spirit_glow`、`c24w_viper_poison`、`a29t_spirit_glow` 等）。全部錄影中出現過的 300 種狀態 cue 沒有一個來自 hidden 狀態，所以這類 cue 不會送到畫面。換對局條件也觸發不了。**標記：hidden，刻意不顯示。**是否改由使用者決定，見下方後續事項。
  - 投射物上的 cue（`a24w_blood_shot`、`b24w_missile`、`b35e_sword_wave`、`a27d_hammer`）：從畫面確認時都看不到。追查後原因各不相同：
    - 佐久間 Q、上泉 W：投射物確實發出，但錄影時替身只離英雄 188，直線投射物在第 1、2 個 tick 就命中消失。新看見的實體要延後 1 個 tick 才揭露給隊伍（`visibility.rs`），所以投射物還沒被看見就結束了。它的 cue 在 `team_projector.rs` 的 `advance_flight_cues` 隨飛行一起丟掉（飛行結束時先 `held.remove`），沒有任何 log。bridge 把多個 snapshot 合成一幀時，也會再過濾掉一次（`omfue/bridge/src/lib.rs` 只對最後一個 snapshot 過濾）。錄影工具已把這兩招的距離拉到 700（`STAND_OFF`）。重錄後上泉 W 從 347 遠處施放，`b35e_sword_wave` 有播放。佐久間 Q 是第一個示範，示範前不會走位，所以仍在 199 施放，劍氣還是丟失；機制與上泉相同。
    - 柴田 X 暴虐之鎚：伺服器回 `requires has_status a27t_oni`，技能沒放出來。錄影工具新增規則：只能在另一招狀態期間施放的技能（`requires.has_status`），排在那一招之後示範。重錄後 `a27d_hammer` 有播放。
    - 秋山 Q 地靈石碑：石碑只打小兵、野怪、召喚物與首領，錄影台只有英雄替身，所以不會發射。錄影工具新增 `PROPS_HEROES`，改在有敵方小兵的 props 錄影台錄。重錄後 `b24w_missile` 播放 19 次；但被打的小兵在鏡頭外，畫面上還沒確認。
    - 後續（待使用者決定，伺服器端）：近距離命中的投射物在實戰也會丟失 cue。可以在 `emit_launch` 帶上起點與終點，`advance_flight_cues` 對沒播過就結束的飛行，改用施放者或起點補播一次。這會動到伺服器投影，所以沒做。
  - 要特定條件：連鎖要第二個目標（`b05w_arc`）、斬殺要低血量目標（`c02t_execute`）、要打建築（`b18t_spikes`）、要死亡或擊殺（`b23d_ghost_death`、`b32d_kill_message`）、要護盾被打破（`a04r_crystal_nova`）、要陷阱被觸發（`c06e_burst`）、被動觸發機率或受傷觸發（`c10r_cleave`、`b35r_lifesteal`、`b03e_vajra`、`c20w_burst`、`b11r_viper_poison_debuff`）。能用多敵人、低血量、建築附近、較長的普攻示範補錄。
  - 目標類型是 `unit_or_point` 的英雄技能（瀧川 R `a32_asura_blade`、井伊 D `a06_flame_of_anger`、香宗我部 Q `c10_black_dragon_wave`），在 spotlight 全部被用戶端拒絕。
    - 原因：用戶端 log 是 `OM_CAST ... error=Unsupported ability target type`。`AOmWorldBridgeActor::SubmitOwnedAbility` 只認得 none、unit、point 三種目標類型，所以這類技能沒有送出任何輸入。
    - 修正（只改用戶端，不動伺服器規則）：新增 `OmOwnedCastRoute::Choose`。unit_or_point 有瞄準到看得見的單位就送單位，否則送地點。另加自動測試 `Omoba.Input.OwnedCastRoute`，已在影子專案跑過，結果 Success。
    - 重錄（`target/fxgen/b16`）：三招伺服器都回 `cast ok`，用戶端沒有再被拒；`a32t_sonic_wave`、`a06d_breathe_fire`、`c10w_wave` 的 cue 都有播放紀錄。
  - 技能沒放出來或沒學：`a32t_sonic_wave`（瀧川 R 被拒）、`a06d_breathe_fire`、`c10w_wave*`、隱藏被動 `a28tw_fire_projectile`、野營回復 `natures_attendants`。
  - `a04e_f`、`b05e_lightning` 原以為是殘留列，其實是道具在用（`docs/character_pipeline/items/pilot_b.lua`）：傳送劍抵達、雷法兵書的觸發。只是 id 前綴看起來像英雄，才被歸到英雄組。保留，改併入道具驗證。

第 15 批（一般對局，`target/fxgen/b15/lane`，15 分鐘，2 位玩家視角，每 5 秒截圖）：

- 錄到的通用事件：
  - 升級 `fx_level_up` 18 次、復活 `fx_respawn` 1 次、回城 `fx_recall` 約 200 次。
  - 定身 `fx_root`、緩速 `fx_slow`、暈眩 `fx_stun` 約 940 次、通用增益 `fx_buff_generic`。
  - 召喚 `b01e_summon`、眼 `OM_WARD` 10 次。
- 截圖（`ingame_b15_lane.jpg`）：建築、兵線、小兵交戰數字、回城的橘色虛線圈、升級文字都正常出現。
- 這局沒出現：護盾 `fx_shield`、治療 `fx_heal`。
- 打野計畫的那一局（`target/fxgen/b15/jungle`）：
  - 原因：前兩次都卡在 `runtime-p1 ready timeout`。伺服器 log 有 `JoinRequest script modules rejected: SCRIPT_MODULES_HASH_MISMATCH`，用戶端送出的雜湊正是伺服器一秒後載入完成的那個。`run_moba_role_ue` 只等伺服器綁定連接埠，就啟動用戶端程序，在伺服器載入腳本前送出加入請求，被永久拒絕。split 的用戶端較晚連線，所以沒遇到。
  - 修正：`scripts/moba_role_launch.lua` 新增 `wait_server_ready`，等伺服器印出 `Lockstep TickBroadcaster spawned` 再啟動用戶端，逾時照舊繼續。附測試 `scripts/tests/moba_role_launch_ready_test.lua`。
  - 結果：重跑後打野計畫五步都完成（`ingame_b15_jungle.jpg`）。樹被砍前與砍後、野營交戰、清空、重生、樹仍倒著、樹長回來都有截圖；野怪、樹木、投射物軌跡都正常出現。
- 預設陣容 14 個未確認的 cue，這局 10 位英雄都有上場，但一個都沒出現。原因：
  - 4 個暈眩或定身狀態（`b06e_stunned`、`b29w_stunned`、`c15t_stunned`、`c17w_root_glow`）和內建的 stun／root 共用同一個狀態 key。`status_buffs.lua` 讓內建 buff 保留這個 key，所以畫面播的是內建 `fx_stun`／`fx_root`，外觀已涵蓋。`a34w_frozen` 推測也是同樣原因。
  - 3 個掛在 hidden 狀態：`a02w_orb_projectile`、`a07w_shield`、`c15e_fire`。
  - 其餘要特定條件：牽制連線 `c17w_chain`／`c17w_break`、數字事件 `a02w_poison_number`、增益中普攻 `c15t_arrow_attack`、D 技能 `c17d_heal`。

第 17 批（條件型 cue 補驗，`target/fxgen/b16`、`b17`）：

- 瀧川 R：從重錄影片逐格看，施放後 0.9 秒畫面上有紫色刀氣飛向敵人，1.2 秒把敵人拉近（`ingame_b16_takigawa_r.jpg`）。
- 實機補錄：
  - 秋山 Q 的石碑飛彈：見上。
  - 毛利 Q 的連鎖雷 `b05w_arc`：也改用 props 錄影台，讓小兵當第二個目標。重錄後播放 1 次，只有 log 確認，抽的幾幀沒拍到（`ingame_b17_akiyama_mori.jpg`）。
  - 柴田 X 的 `a27d_hammer`／`a27d_impact`、香宗我部的 `c10r_cleave`，在第 16 批重錄中都已播放。
- 其餘 23 個要特定條件的 cue，用預覽照各自的系統與顏色拍照（`preview_b17_conditional.jpg`），全部都畫得出來。兩個不對題已修正：竹中 E `a04r_crystal_nova` 原本是英雄雜湊的金色，改藍色冰爆；齋藤朝信 W `b03e_vajra` 只有淡脈衝，改金色碎片。
- 這 23 個在實機觸發所需的條件：
  - 低血量目標：`c02t_execute`
  - 打建築：`b18t_spikes`
  - 死亡、擊殺、移動事件：`b23d_ghost_death`、`b23d_ghost_blink`、`b32d_kill_message`
  - 護盾被打破：`a04r_crystal_nova`
  - 陷阱被觸發：`c06e_burst`
  - 召喚物存在時：`c13r_wind_fx`、`b16w_blink`、`b17w_burst`
  - 受傷或普攻觸發的被動：`b03e_vajra`、`c20w_burst`、`b35r_lifesteal`、`b11r_viper_poison_debuff`、`a29r_frost_fx`
  - 牽制連線：`c17w_chain`、`c17w_break`
  - 其他：數字事件 `a02w_poison_number`、增益中普攻 `c15t_arrow_attack`、D 技能 `c17d_heal`、樹精 `b22dbirda`
  - 道具：`a04e_f`、`b05e_lightning`
  - 這些需要各自搭專用場景，或靠長時間對局累積，目前只有預覽照確認。

第 18 批（可設定條件的通用錄影場景）：

- 伺服器（只在錄影台生效，正式對局不帶 showcase）：
  - `ShowcaseProp` 新增 `hp`（1..20000）與 `building`（帶 `IsBuilding`，當建築）。
  - `ShowcaseConfig` 新增 `low_hp_players`（座位血量壓在千分比以下，1..999）。
  - 驗證測試寫在 `plan.rs`，`cargo test showcase` 11 個全過。
- 錄影工具 `record_hero_spotlight.lua` 新增 `M.CONDITIONS[英雄]`，可設定：
  - `low_hp`：低血量目標
  - `props`：場景物件，可設血量與是否為建築
  - `enemies`：把會出手的敵方座位移到指定位置，用於受擊型觸發與多敵人
  - `attack`：拉長普攻示範
  - 錄影時用 `stage_for` 在原本的錄影台上合成一份錄影台（`target/spotlight-stages/<英雄>.lua`）。之後新的特效只要加一行條件就能重用。
- 被動機率 100% 沒做：腳本的 `chance` 與實例 id、隨機點共用同一條亂數。強制它需要改腳本 ABI（所有英雄 DLL），而且隊伍副本也要同步這個旗標，風險太大。改用「拉長示範」與「讓敵人持續攻擊」（多數被動有保底）。
- 結果：
  - 上杉 D `b32d_kill_message`：替身壓在 4‰ 血量，軍神期間擊殺英雄，播放 17 次。
  - 秋山 Q `b24w_missile`：鏡頭移到小兵側並拉遠，畫面確認粉紅飛彈從石碑飛向小兵，小兵跳出 -100（`ingame_b18_akiyama_mori.jpg`）。
  - 毛利 Q `b05w_arc`：有播放紀錄，小兵在 1.2 秒吃到 -500 的連鎖傷害；電弧本身在畫面上不明顯。
  - 明智秀滿 R `c02t_execute`：只有預覽確認。替身壓低血量後，被明智先前示範召喚的幻象反覆打死，輪到 R 時沒有活著的目標。
  - 上泉 E `b35r_lifesteal`：只有預覽確認。反擊確實觸發（反擊音效與動作 18 次），但吸血 cue 掛在反擊狀態的 `on_attack_hit`，這個狀態在立即反擊結算前就被移除，所以吸血特效永遠不會播。這是技能內容的時序問題。
  - 菊姬 E `b11r_viper_poison_debuff`：掛在 hidden 狀態 `b11r_rooted`，歸入「hidden，刻意不顯示」。

第 19 批（受擊型條件）與條件型 cue 的最終狀態：

- 嘗試：用 `enemies` 把會出手的 7 號座位放到英雄旁（180 遠），讓英雄持續挨打。
- 結果：
  - 7 號座位只零星出手（錄影期間只有幾組攻擊指令）。齋藤朝信 W `b03e_vajra`、長宗我部 Q `c20w_burst`、伊勢姬 D `b23d_ghost_death`／`b23d_ghost_blink` 都沒觸發。
  - 竹中的錄影因此卡住，沒有產出影片；但 `a04r_crystal_nova` 有 1 次播放紀錄。
  - 已把這些條件從 `CONDITIONS` 移除，原因寫在註解。要穩定觸發受擊型效果，需要伺服器端新增「持續攻擊指定英雄」的座位設定（現在的 strike 座位只在英雄靠近時才打，重心在示範死亡）。
- 23 個條件型 cue 的狀態：
  - 已在實機觸發（log 有播放）：
    - `b32d_kill_message`（低血量加擊殺）
    - `a04r_crystal_nova`（1 次）
    - 先前另外確認的 `b24w_missile`（畫面確認）、`b05w_arc`
  - 歸入「hidden，刻意不顯示」：`b11r_viper_poison_debuff`
  - 只有預覽確認，原因：
    - `c02t_execute`：低血量替身被明智先前示範召喚的幻象打死。
    - `b35r_lifesteal`：技能內容時序，cue 所在狀態在反擊結算前就移除。
    - `b03e_vajra`、`c20w_burst`、`b23d_ghost_death`、`b23d_ghost_blink`：要持續挨打，錄影台目前做不到，見上。
    - `b18t_spikes`：要英雄在大招期間普攻非英雄目標，而且附近有敵方建築。建築物件已支援，但自動操作的普攻只會打英雄替身。
    - `c06e_burst`：陷阱被觸發時自己受傷的流程，需要敵人踩陷阱。
    - `c13r_wind_fx`、`b16w_blink`、`b17w_burst`：要先有特定召喚物，而且由腳本狀態追蹤；通用場景物件不會寫入那些狀態。
    - `a29r_frost_fx`：要敵人在光環內花法力施法。
    - `b22dbirda`：樹精，要有樹的錄影台搭配 D。
    - `c17w_chain`、`c17w_break`、`c17d_heal`、`a02w_poison_number`、`c15t_arrow_attack`：預設陣容英雄，要牽制連線、數字事件或增益中普攻。
    - `a04e_f`、`b05e_lightning`：道具，要道具錄影搭配特定時機。

第 20～22 批（持續攻擊座位與條件修正）：

- 伺服器（只在錄影台生效）：
  - `ShowcaseConfig.assault_players`（座位 → 玩家）：被扣住的座位不論距離，持續普攻指定玩家的英雄。驗證測試、行為測試 `an_assault_seat_attacks_its_target_hero_out_of_strike_reach_and_others_stay_held` 都通過；正式對局不帶 showcase，路徑不受影響。
  - 補血規則不把攻擊座位當成「死亡示範的打手」，被攻擊的英雄會被補滿，不會在示範中途倒下。竹中、長宗我部、伊勢姬原本因此錄影中止，現在都完整錄完。
- 錄影工具條件新增：
  - `assault`：持續攻擊；被攻擊的英雄自動加入補血名單。
  - `mana`：開啟法力。錄影台原本 `mana_enabled=false`，齋藤朝信 W 要法力 ≥15% 才觸發。
  - `withhold`：該技能到自己那一段才學會。
  - `FIRST`：指定技能第一個示範。
- 結果：
  - 齋藤朝信 W `b03e_vajra`：27 次。
  - 長宗我部 Q `c20w_burst`：9 次。
  - 上泉 E `b35r_lifesteal`：19 次。cue 已從反擊狀態移到被動實際補血的那一步，只改 cue 發出位置，數值與狀態時序不動。
  - 毛利 Q `b05w_arc`：新增粗亮版連線 `NS_gen_chain_bolt`（寬約 2.3 倍、亮度約 1.25 倍）。重錄後 1.2 到 1.5 秒有一道清楚的藍白電弧從替身連到小兵（`ingame_b20_mori_arc.jpg`）。
  - 明智 R `c02t_execute`：
    - 先用 `FIRST` 排到第一個示範，再用 `withhold` 讓鏡花水月晚點學，避免幻象先打死低血量替身。
    - 之後斬殺確實發動（替身血量被設成 1，再受 750 純傷害），但 cue 綁在目標上，目標同一個 tick 就死亡移除，用戶端丟掉了這個 cue。
    - 已改成 `at = "target.position"`，只改表現；重錄後播放 1 次。
  - 竹中 E `a04r_crystal_nova`：英雄不再倒下後，護盾在示範時間內沒被打破，0 次。先前錄影卡住的那次有 1 次紀錄。
  - 伊勢姬 D：亡靈要被打死才觸發，攻擊座位只打英雄，仍是 0 次，維持只有預覽確認。（第 23 批已解決，見下）

第 23 批（死亡時的 cue、護盾與亡靈條件）：

- 死亡時的 cue：掃描 `packages/*/v3.lua` 與 `items` 中 `on_death`、`on_kill` 觸發，以及和 `kill` 寫在同一串動作的 cue，找出綁在「同一個 tick 死亡的單位」上的。共 3 處，都改成綁位置（`at = "<單位>.position"`），只改表現，不動數值：
  - 羽柴 R 鳳凰消失 `a28t_phoenix_death`（兩處）
  - 伊勢姬 D 亡靈死亡 `b23d_ghost_death`
  - 前野 E 地雷爆炸 `a36e_explosion`
  - 其餘綁定的單位不會在同一個 tick 死亡，所以不用改：明智 R 斬殺失敗的目標會存活；最上 R 蜘蛛延遲才消失；`on_kill` 觸發都綁在施法者或沒有位置。
- 竹中 E `a04r_crystal_nova`：
  - 原因：霜盾套在友方替身（2 號座位，30 倍血量）身上，攻擊座位卻在打竹中本人，所以護盾從來沒挨打。
  - 修正：錄影條件改成 `assault={[9]=2}`。
  - 重錄（`target/fxgen/b23`）：霜盾 625 點，約 4 槍打破，冰爆播放 1 次。畫面上施放後 4.6 秒護盾泡泡消失，替身周圍出現淡藍白色冰爆（`ingame_b23_takenaka_e.jpg`）；之前的橘色閃光是雜賀的槍擊命中。
- 伊勢姬 D `b23d_ghost_death`：
  - 伺服器新增 `ShowcaseConfig.assault_summons`（只在錄影台生效）。攻擊座位先打目標玩家活著的召喚物，挑離自己最近的；沒有召喚物才打英雄。
  - 驗證：座位必須是攻擊座位。測試：
    - 行為測試 `an_assault_seat_with_assault_summons_strikes_the_target_heros_summon_then_the_hero`，涵蓋三種情況：有召喚物、召喚物已死、沒開選項。
    - showcase 驗證測試 11 個全過。
  - 錄影條件新增 `summons=true`。重錄後亡靈被打死，播放 1 次。施放後 7.6 秒亡靈所在處出現紫色光環（`ingame_b23_ise_d.jpg`）。亡靈傳送 `b23d_ghost_blink` 這次沒有觸發，仍只有預覽確認。

第 24 批（尚未驗證的 7 項、指向友方的道具）：

- 尚未驗證的 7 項：
  - 野怪返回：log 有 `OM_BUFF buff=jungle_return … route=ring`，34 份。畫面上用通用狀態環顯示。改列實機確認。
  - 地面傷害區：技能的 `zone.cue`（`a30r_burning_ground`、`c07w_cloud`）都已實機播放。改列實機確認。
  - 閃現起訖：`blink_dagger_start`、`blink_dagger_end` 各 5 次 `art=effect`。改列實機確認。
  - `spell_hint`：50 份 log 有 `art=placeholder`，畫面播的是原本的地面提示。改列實機確認（舊地面圖）。
  - 通用治療 `fx_heal`：
    - 觸發條件：一次回復 4% 以上生命時播放。錄影台補滿血量不算。
    - 前田慶次那次錄影有 +1019 的回復（`final10/maeda_keiji`）。
    - 抽格確認：5.85 秒跳出 +1019，接著英雄身上升起綠色光柱（`ingame_b24_heal.jpg`）。
    - 改列實機確認。
  - 通用護盾 `fx_shield`：改列只有預覽確認。原因：
    - 它是後備外觀：`SyncStatusCue`（`OmUnitActor.cpp:2186`）只在護盾狀態（payload 帶 `shield_remaining_raw`）沒有自己的外觀時才播。
    - 目前每個護盾技能都有自己的狀態外觀，例如竹中 E 的 `a04r_shield_glow`，這些已實機確認。所以所有錄影都沒有觸發這個後備，log 裡沒有 `cue=fx_shield`。
    - 更正：第 24 批第一版寫成「執行端沒有呼叫點」，是搜尋時漏看，已改正。
  - 塔攻擊：改列只有預覽確認。原因：
    - 塔本身沒有開火特效，`OnTowerFire` 只畫除錯線。畫面上看到的是通用投射物 `fx_projectile_entity`，這個已實機確認。
    - 但一般對局的 330 張截圖裡，沒有一張剛好拍到塔在開火。
    - 要專門拍，得讓英雄走進敵方塔的射程，現有錄影台和自動操作都做不到。
- 47 個只有預覽確認的項目，用現有條件能補錄的：
  - 指向友方單位的 4 個道具：靈都宮燈、月鏡、浪人十手、古天明平蜘蛛。
    - 上次全部沒觸發，因為友方替身在畫面外，自動操作一直回「target is outside the visible world area」。
    - 英雄技能有「目標不在畫面內就先走近」的處理，道具的路徑 `DispatchSpotlightItem` 沒有。已補上同樣的處理（omfue `OmAutoPilot`，用 `land_to_live` 經 UBT 放回）。
  - 重錄結果（`target/fxgen/b24`）：
    - `reito_lantern_cast`／`reito_lantern_wave`、`moon_mirror_cast`／`moon_mirror_wave`、`perceive_wine` 都有播放。
    - 畫面上，英雄先走到友方身邊再使用；友方身邊出現白色光點，月鏡在 1.2 秒有一道弧形波（`ingame_b24_ally_items.jpg`）。
  - 浪人十手仍沒觸發，維持只有預覽確認：
    - 輸入層回 `Owned item target is out of range`（射程 200）。
    - 試過把友方替身拉到 150，伺服器的錄影台確實用了 150，仍然被拒。原因沒查明，改動已撤回。
  - 其他項目現有條件湊不起來，原因如下：
    - 大谷 E `a12e_mana_number`：要先用 D 進入強化狀態，在持續時間內普攻，還要擲中機率。
    - 普攻命中型的道具（蜻蛉切、蜘蛛之嘯等）：道具錄影沒有普攻段。
    - 召喚物、陷阱、牽制連線、隱藏被動：見第 19 批。

第 25 批（道具錄影的普攻段、一條龍腳本）：

- 道具錄影新增 `item_spotlight.lua --attack 秒數`：
  - 道具示範完後，接一段指定秒數的普攻，打敵方替身。
  - 只在普攻命中時觸發的道具沒有可以按的使用鍵，加了 `--attack` 後只放在背包裡，靠普攻示範。沒加時照舊拒絕。
  - 測試 `item_spotlight_test` 47 項通過。
- 補錄 4 個普攻命中型道具（`target/fxgen/b25`），全部實機播放：
  - 蜻蛉切：`nyx_mana_burn_flames` 15 次，`skeleton_king_critical_strike` 15 次。
  - 蜘蛛之嘯：`skeleton_king_crit` 16 次。
  - 千鳥：`chidori_poison`。
  - 助真：`sukezane_poison`。
- 撞色檢查與重錄：
  - 蜻蛉切的燃燒法力原本用英雄雜湊的橘色，和同一擊的通用橘色暴擊撞色（相差 11 度）。燃燒法力改成藍紫色（registry）。
  - 用一條龍腳本重錄後，原本的撞色消失。
  - 剩下一筆是示範英雄真田自己的 `b01r_hit` 同時出現，不是道具本身的問題，不改。
- 浪人十手（後續事項）：輸入層 `OmWorldBridgeActor.cpp:3569` 判定超出射程。已查過的部分：
  - 射程取自道具目錄的 `CastRange`（200）。
  - 英雄位置與目標位置每個 snapshot 都會重建，不是舊資料。
  - 抽格看到英雄已經貼著友方替身，仍然被拒。
  - 30 分鐘內沒查出原因，待查：目錄發布給用戶端的 `CastRange` 數值與單位換算（`WorldUnitsToCm`），以及當下的目標列是否真的是 2 號座位。
- 一條龍腳本 `scripts/fx_pipeline.lua`：
  - 輸入英雄或道具 id，依序生成、建置、錄影，最後寫出逐 cue 的驗收報告，附撞色檢查。
  - 會標出綁在同一 tick 死亡單位上的 cue。用它掃全部英雄，現在沒有剩下的。
  - 用法與判定標準見 [vfx-generator-pipeline.md](../character_pipeline/vfx-generator-pipeline.md) 的「新內容一條龍」。
  - 測試 `fx_pipeline_test` 23 項通過。
- 召喚物、陷阱、牽制連線這類要大改錄影台的，不再追，維持只有預覽確認。

第 26 批（處理留給使用者決定的事項；巡檢依「無人值守、自己決定」的授權交辦）：

- 太原雪齋 Q 自然屏障（已修）：
  - 原因：腳本端 `parallel_world_adapter::spawn_summoned_unit`（E620）放置會擋路的召喚物時，不要求能從施放者走到。結算端 `cast_settlement::plan_summons` 卻仍要求每塊岩石都能從施放者走到。錄影台有樹，任一塊岩石在樹後面，就整次被 `summon_placement` 拒絕。
  - 修正：結算端改成與腳本端一致，`blocks_pathing` 的召喚物不要求這條路徑。傷害、數量、範圍都不變。
  - 測試 `a_pathing_blocker_need_not_be_reachable_from_its_caster`：封閉圍欄裡的岩石可以放下；會走路的召喚物則不會被放進圍欄。
  - 重錄：`cast ok`，0 次拒絕，施放後 1.6 秒立起 16 塊岩石（`ingame_b26_taigen_q.jpg`）。
  - 後續：岩石沒有模型，畫面上只有選取圈和血條。
- hidden 狀態的外觀（已做，四層改法）：
  - `scripts/status_cues.lua` 產生兩個輸出：
    - `templates/status_looks.lua`：hidden 狀態 id 對應 cue。編譯後的 v3 狀態不帶 `cue`，所以另外產生這份。
    - `status-cues-v1.json` 的 `cue_only` 清單。
  - `status_buffs.lua`：這些狀態建立 cue_only buff，排在最後，既有 buff id 不變；一律不公開。
  - `omoba-template-ids`：產生 `buff_is_cue_only`。`runtime_fact_state` 的區域外觀不使用 cue_only buff，因為區域會送給所有看得到的隊伍。
  - Unreal：`OmStatusLook::IsCueOnly`，HUD 的狀態清單跳過這些項目。
  - 敵方收不到：由既有的公開過濾保證。測試 `a_hidden_status_look_reaches_its_owner_team_only`。
  - 共 41 個 hidden 外觀。重錄竹中：兩隻式神身上的 `a04w_ambient` 都有播放，畫面上竹中身邊出現金色地面印記（`ingame_b26_takenaka_hidden_look.jpg`）。
  - 其他 hidden 外觀現在都能播放，但還沒逐一重錄，所以列為只有預覽確認。
- 近距離投射物丟失 cue（已做，只改表現）：
  - `team_projector::advance_flight_cues`：投射物在這個隊伍拿到它之前就結束時，飛行 cue 改在施放者身上播一次，持續 0.4 秒；只送給看得到施放者的隊伍。
  - 命中判定、可見規則都不變；沒拿到投射物實體的隊伍仍然拿不到。
  - 測試 `a_flight_retired_before_this_team_had_it_plays_briefly_on_a_caster_it_sees`。
  - 重錄佐久間 Q：`a24w_blood_shot` 播放，施放後 0.85 秒佐久間胸前出現白色彈光（`ingame_b26_sakuma_q.jpg`）。
- 預設陣容的 `NS_AI_*` 規格（只評估，沒改）：
  - 現況：
    - `omfue/VFXSpecs` 有 9 位英雄、221 份 JSON 規格，`bindings.draft.json` 是草稿綁定。
    - 規格的貼圖要用 AI 生成（prompt），目標資產 `/Game/AIVFX/*` 一個都不存在。
    - `OmAbilityVfxCatalog` 已有技能清單，但沒有任何路徑；消費端 `AOmUnitActor::PlayAbilityVfx` 已經寫好，有路徑就播 Cast、Area、Impact、Aura。
  - 影響：要接線，得先用另一套生成器建出 221 個 Niagara 與貼圖，再把路徑寫進 codegen。這些技能目前已由 NS_gen 的 cue 播放（預設陣容 82 項中 73 項已實機確認）。兩套同時存在時，同一技能會疊兩層特效。
  - 建議：不接線。之後若要用，先把規格轉成 `scripts/fx_gen` 的 spec，或刪掉草稿。由使用者決定。

第 27 批（hidden 外觀補錄，`target/fxgen/b27`，用 `fx_pipeline.lua` 錄 16 位英雄、4 個道具）：

- 第 26 批後會播、但還沒重錄的 hidden 外觀共 25 個，從擁有方的視角補錄。
- 實機播放 17 個：
  - 英雄：
    - `a07w_shield`、`c15e_fire`
    - `a20w_vendetta_start`、`a20w_waters`
    - `a21w_attack_projectile`、`a30w_call_bird`
    - `b07e_insight_beam`、`b10w_spirit_glow`
    - `b34e_spike_fx`、`c16r_spirit_glow`
    - `b13d_burrow_animation`、`b13d_crater_model`、`b13t_tornado`
    - `a29t_spirit_glow`、`c07t_cloud`
  - 道具：`big_tachi_crit_blur`、`item_the_great_sword_of_hurricane`。
- 掛在敵人身上的 6 個，列刻意不顯示：
  - 包括 `a35e_seal_flame`、`b11r_viper_poison_debuff`、`c08w_poison`、`c24w_viper_poison`、`new_moon_debuff`、`viper_poison_debuff`。
  - 依第 26 批的規則，只有帶著這個狀態的單位所屬的隊伍收得到。錄影是施放方的視角，所以本來就看不到。
- 仍只有預覽確認的 2 個：
  - `a02w_orb_projectile`：屬於稻姬舊版，不在可錄的名單。
  - `ninja2_burrow_crater`：在召喚出來的中忍身上，要操作召喚物遁地，現有錄影台做不到。
- 一條龍腳本修正：
  - 名稱是 `_voice`（語音）或 `_title`（大招標題文字）的 cue 也算沒有畫面。原本誤列為缺特效，本田、足利、加藤、柳生、百地、立花的報告因此結束碼為 1。
  - hidden 的說明改為「只送給帶著它的單位的隊伍」。
  - 測試 24 項通過。

後續事項：
- 太原雪齋 Q 的岩石沒有模型，畫面上只有選取圈和血條。這屬於美術資產，不在特效範圍。
- 預設陣容的 `NS_AI_*` 規格：留給使用者決定，建議不接線（評估見第 26 批）。

第 28 批（浪人十手超出射程，`target/fxgen/b28`）：

- 原因（第 24、25 批沒查出來的）：
  - 射程沒有算錯。目錄的 `CastRange` 是 200，乘 `WorldUnitsToCm` 100，和英雄、目標的位置用同一個比例。
  - 錄影台的友方替身離英雄出生點 240（第 24 批試過的 150 也一樣），英雄卻不會留在出生點：閒著時會走去普攻敵方替身。
  - b24 那次的 log：英雄在 (2304,2456)，友方替身在 (2300,2250)，距離 206，比 200 多一點。抽格看到的「貼著友方」是英雄剛走過去的那一刻，按下道具前又走回去打敵方了。
  - 輸入層照玩家的規則拒絕，不會像伺服器那樣先走近再施放，所以整段都被拒。
- 修正只改錄影台，不動數值與規則：
  - `item_spotlight.lua` 的 `ally_place`：示範的道具裡有友方單位目標、射程短到搆不到的（以英雄出生點與「走到敵方替身近戰距離 128 的位置」兩點都要在射程 9 成內判斷），就把友方替身移到英雄出生點旁邊 100（畫面上方，避開字幕）。
  - 月鏡（700）、靈都宮燈（1200）這類射程夠的不受影響。
  - 測試 `item_spotlight_test` 52 項通過。
- 重錄（`fx_pipeline.lua --item ronin_jitte`）：
  - 第一次按就被接受，施放後 0.25 秒 `ronin_jitte_shield` 播在友方替身身上，1.2 秒影格看得到紫色護盾罩（`ingame_b28_ronin_jitte.jpg`）。
  - `ronin_jitte_shield` 改列實機確認。
  - `a12t2`（反擊飛行物）要盾被敵方英雄打到才發射，錄影台的替身不會去打友方替身，維持只有預覽確認。

- 本多忠勝暴擊換成 FlowHMR 動作後的重錄（`target/fxgen/b28/honda_tadakatsu`、`honda_delay`）：
  - 新動作 `Fh_Grok_Slash_Crit`：0.87 秒開始下劈，1.13 秒落地（FlowHMR 對話 commit `66ba84e5`）。
  - 9 個 cue 中 8 個實機確認，`a07t_title` 是標題文字，刻意不顯示。撞色檢查只抓到本多自己技能的同色層，依規則不算撞色。
  - 動畫和伺服器的攻擊階段鎖在一起（`OmAnimatedUnitActor::CalculateNativeAttackPhaseCursor`）：前搖結束對到 0.87，再過 0.2 秒到 1.13。
  - 暴擊 `a07r_crit` 原本在下劈剛開始就閃，比槍落地早約 0.1 秒（3 格）。registry 加 `delay = 0.1`（寫進 `CueDelaySeconds`，`fx_family.generated_row` 新支援 delay），重錄後閃光的爆發和槍劈到最低點落在同一格（`ingame_b28_honda_crit_timing.jpg`）。
  - 美術備註（不屬於特效）：槍是另外掛上的靜態模型，下劈時槍尖落在英雄身旁，沒有朝向敵方替身。

第 29 批（本多忠勝整組 FlowHMR 動作，`target/fxgen/b29`）：
- 本多原本除了暴擊都用共用特效，這次照新動作改成專屬特效（`scripts/fx_gen/effects_honda.lua`，omoba `9e9c81c4`、omfue `f21245f4`）：
  - E 赤雷 `a07e_slam` → `NS_gen_a07e_red_thunder`：閃電打在整個範圍，震波跑到半徑 525 的實際邊緣，邊緣環停留 0.8 秒標出緩速區。舊的砸地特效只畫到範圍的三分之一（換算：1 遊戲單位 100 cm，特效單位 1 = 78 cm）。
  - 暴擊 `a07r_crit`：改成沒有方向的命中爆發（交叉斬弧、星芒、地面震波），三段爆擊（突刺、上挑、躍起重砸）都適用；`delay = 0.1` 沿用。重建時被 DreamFX 的建置安全檢查擋下（碎片壽命改了），確認是刻意重做後只對這個資產用 `-Force`。
  - D 奮起 `a07d_cast` → `NS_gen_a07d_rouse`：配合槍身八字旋轉，加上繞身旋轉的新月斬光。
  - W 毫髮無傷 `a07w_cast` → `NS_gen_a07w_unscathed`：直立槍光，加上收合的護盾殼。
  - R 戰國最強狀態 `a07t_eyes` → `NS_gen_a07t_strongest`：紅眼、戰意光、半徑 365 的濺射範圍淡環。
  - `a07t_cleave` 改成偏紅，和 R 同色系。
  - 新材質 `MI_gen_bolt`／`crescent`／`swirl`／`shield`：家族裡閃電、新月斬、漩渦、鐵盾貼圖的單色版。
- 預覽 `preview_b29_honda.jpg`（赤雷、暴擊、戰國最強，調色第二版）。
- 實機重錄（`target/fxgen/b29/honda_old_motion`）：遊戲在 14:31 啟動，live 執行檔已經在 14:26 帶著 FlowHMR 綁定重建，所以錄到的是新動作。
  - 9 個 cue 中 8 個實機確認，`a07t_title` 刻意不顯示。撞色只出現在本多自己的技能之間。
  - 時機（以 log 時間換算截圖編號，30 fps）：
    - 赤雷：第 309～311 格舉槍，第 312 格槍砸到地面，閃電與震波在同一格出現（`ingame_b29_honda_red_thunder_timing.jpg`）。
    - 暴擊：第 656 格舉槍，第 658 格槍放平、閃光出現，第 660 格槍尖碰到敵人，閃光早約 1～2 格，不調整（`ingame_b29_honda_crit_timing.jpg`）。
  - 動作端問題（已回報 FlowHMR）：有幾次暴擊（例如第 535、640 格）出現 CRIT 數字和閃光時，本多一直維持槍尖朝下、背向敵人的姿勢，看不到出手動作。
    - 原因：重新取樣時，前搖不夠的部分用 idle 站姿補上。FlowHMR 已在 omfue `477914c4` 修正，改成把短前搖放慢來填滿。
- 前搖修正後重錄（`target/fxgen/b29/honda_windup`）：
  - 8 個 cue 仍全部實機確認。
  - 第 561～578 格逐格看：第 564～565 格舉槍，第 566 格刺出時暴擊閃光同時出現，第 567～568 格槍尖到敵人。時機在 1～2 格內，`delay = 0.1` 不調整（`ingame_b29_honda_windup_crit_frames.jpg`）。
  - 暴擊前第 547～563 格（約 0.5 秒）本多停在槍尖朝下的架式，前搖只出現在出手前 2 格（`ingame_b29_honda_windup_crit.jpg`）。
    - FlowHMR 確認：這段是兩次攻擊之間的 idle，伺服器的 windup 只有約 0.1 秒，0.9 秒的前搖被壓進這 2～3 格，不是片段的問題。
    - 要看清楚前搖，只能延長伺服器的 windup，或讓表現層提早起播。兩者都會改到玩法時序或可見規則，交給使用者決定。

## 總結（2026-11-10，第 28 批後，盤點表 886 項）

| 分組 | 實機確認 | 只有預覽確認 | 刻意不顯示 | 留給使用者決定 |
|---|---|---|---|---|
| 預設 Bot 陣容（82） | 75 | 7 | 0 | 0 |
| Spotlight 十位（122） | 118 | 2 | 2 | 0 |
| 其他本體英雄（534） | 479 | 20 | 35 | 0 |
| 道具（121） | 107 | 10 | 4 | 0 |
| 通用事件（27） | 23 | 3 | 0 | 1 |
| **合計（886）** | **802** | **42** | **41** | **1** |

- 刻意不顯示 41 項：
  - 35 項是音效、手勢、賣出這類本來就沒有畫面的 cue。
  - 6 項是掛在敵人身上的 hidden 外觀。
- 只有預覽確認 42 項：
  - 要另外搭場景：牽制連線、數字事件、召喚物、陷阱、隱藏被動、特定時機的道具。
  - 浪人十手的反擊飛行物 `a12t2`（盾被敵方英雄打到才發射）、塔攻擊、通用護盾。
  - 2 個 hidden 外觀（舊版英雄、召喚物遁地）。
- 留給使用者決定：`NS_AI_*` 規格，建議不接線。

後續事項（第 26 批已修，以下保留當時的追查紀錄）：太原雪齋 Q 自然屏障整次被拒

- 重現：
  1. 執行 `tools\lua\lua.exe scripts
ecord_hero_spotlight.lua --hero taigen_sessai`。
  2. 伺服器 log 先出現 `cast ok ability='b22_natural_barrier'`，同一 tick 又出現 `cast refused at settlement ... reason=summon_placement`。
  3. 畫面上沒有任何岩石。
  - 在錄影工具改用另外兩個施放點（離英雄 400 與 600）結果一樣，所以不是站位問題。
- 拒絕位置：`omoba-core/src/runtime/native/game_processor.rs:3303`，`cast_settlement::plan_summons` 回傳 None。任何一塊岩石沒通過檢查，16 塊就整批不放。
- 推測原因（未驗證）：
  - 岩石用 `create_unit ... control = "none"` 建立，所以召喚物沒有玩家擁有者；施放者英雄卻有玩家擁有者。
  - `plan_summons` 檢查 `owners.get(owner).map(|p| p.player_id) != *player_owner` 時，兩邊不同，就整次拒絕。
  - 另一個可能：`b22w_rock` 是建築型單位，沒有移動速度等數值，`active_summon_stats`／`body_valid` 不通過。
  - 岩石 `blocks_pathing = true`，不受友方佔位影響，可以排除互相擋位。
- 要修得改規則（岩石的擁有者語意或召喚檢查），留給使用者決定。

後續事項（第 26 批已做，以下保留當時的規劃）：讓 hidden 狀態的外觀 cue 只給擁有方看到

- 現況：
  - `scripts/lua_data/templates/status_buffs.lua:53` 只給 `buff`／`debuff` 狀態建立 buff 項目。hidden 狀態沒有 buff id，`BuffVisualState::from_store`（`omoba-core/src/runtime/buff_visual_state.rs:23`）就把它丟掉，畫面端永遠收不到它的 cue。
  - 依隊伍過濾已經存在：`team_projector.rs:2131` 的 `team_safe_components_with_facts` 對非擁有隊伍只留 `buff_is_public` 的圖示。
- 只把 hidden 加進 buff 清單會有副作用：擁有方 HUD 會多出這些狀態的圖示，違反 hidden 的原意。標成 `reveal = "public"` 的也會送給敵方。
- 需要的四層改法：
  1. `status_buffs.lua`：hidden 而且有 `cue` 的狀態，建立 `cue_only = true` 的項目，並強制 `public = nil`，敵方就收不到。
  2. `omoba-template-ids/build.rs`：照 `buff_is_public` 的寫法產生 `buff_is_cue_only`。
  3. Unreal codegen：把 cue_only 帶進 buff 目錄。
  4. HUD 狀態列不畫 cue_only 的圖示，`SyncStatusCue` 照常播 cue。
- 測試：照 `team_projector.rs:2349`（`buff_visual_state_shows_every_icon_to_the_owner_team_and_public_ones_to_others`）加一個，確認 cue_only 項目只出現在擁有隊伍，敵方收不到。另外補 `status_cues_test.lua` 的對應案例。
- 注意：
  - lua_data、codegen、omfue C++ 都是 live 輸入，要走 `land_to_live`。
  - buff 數字 id 依清單順序產生，會重排，content hash 也會變。
  - 擁有者 id 為 0 的單位（`owner_player_id == 0`）連同隊都只看得到公開圖示。

還沒做：真實動作（FlowHMR）接進十位英雄後重新對準特效時機並重錄。

## 一局預設對局是什麼

- `run_ue.bat` 不帶參數 = MOBA，一位玩家選英雄，九個 Bot 補位（`scripts/unreal_entry.lua:25-30`）。
- 預設 recipe 是 `scripts/lua_data/moba_single_player.lua`（`scripts/moba_role_launch.lua:271`），它載入 `moba_role_match.lua`，Bot 陣容固定為（`scripts/lua_data/moba_role_match.lua:13-16`）：
  - 隊 1：murakami_yoshikiyo（B29 村上義清）、date_masamune（B04 伊達政宗）、saika_magoichi（B01 雜賀孫市）、oichi（C17 阿市）、asai_nagamasa（B08 淺井長政）
  - 隊 2：honda_tadakatsu（A07 本多忠勝）、sanada_yukimura（B06 真田幸村）、tamako（C15 玉子）、inahime（A02 稻姬）、omatsu（A34 阿松）
- 玩家可選 97 位本體＋95 位舊版變體（`docs/plans/2026-10-28-history-nobu-full-port/main-session-log.md` 11-06 16:40、11-07 08:55）。
- 地圖 `three_lane_training`（`moba_role_match.lua:69`），小兵 lane_melee／caster／siege／cavalry／super，野怪 guardian／river_scout／epic_guardian 等（`scripts/lua_data/templates/moba_maps.lua`）。
- 召喚師技能在預設 recipe 不開放（`scripts/lua_data/moba_summoner_loadout_example.lua:1`「Recipes that omit summoner_loadouts stay unavailable」）。
- Bot 會依角色買道具並在戰鬥中使用主動（`moba_role_match.lua:24-35`），所以道具 cue 會出現，但具體買哪些未逐一核對（推測）。

## 目前各種呈現方式（程式證據）

| 呈現 | 實際畫面 | 證據 |
|---|---|---|
| 類型佔位（無 CueOverride） | 依 catalog kind 畫環／圓盤／色帶：effect=橘圓盤 90cm 0.35s、projectile=黃色帶、aura=綠環 110cm、impact=紅圓盤、summon=青環…；sound 不畫 | `OmCueCatalog.cpp:101-111`、`OmUnitActor.cpp:236-249` |
| 通用形狀 `NS_shape_*` | 6 支泛用 Niagara 著色；272 個帶 `bKeepPlaceholder=True` 再疊佔位環 | `omfue/Config/DefaultGame.ini:35`（一行 675 筆） |
| 共用族 `NS_fx_*`＋扁平圖 | 7 支泛用系統換材質（MI_fx_*）＋地面圖（MIG_fx_*） | `scripts/fx_family.lua`、`scripts/fx_recipes/*.lua` |
| 僅地面圖 | 只有一張貼地／面向鏡頭的圖 | 同上 |
| 專屬 Niagara | **沒有**。`NS_AI_*`（預設陣容的施放/範圍/命中/光環）與 `NS_Om_Attack_*`/`NS_Om_Proj_*` 只有 JSON 規格在 `omfue/VFXSpecs/`；`OmAbilityVfxCatalog.cpp` 869 筆 Set 全部沒有 Cast/Area/Impact/Aura 路徑，`PlayAbilityVfx` 永遠回 false | `OmGenerated/Private/OmAbilityVfxCatalog.cpp`、`OmUnitActor.cpp:2005-2052` |
| Blueprint cue slot | `PresentationCueSlots`（AttackWindup/Impact/Hit/Death/Healing…）可在 Editor 填；`omfue/Content` 6929 個 uasset 都找不到此欄位字串，推測全空 | `OmUnitActor.cpp:1960-1976, 2146-2177` |

CueOverrides 用量（675 筆）：NS_shape_burst 215、NS_shape_aura 189、NS_fx_pop 86、NS_shape_trail 58、NS_shape_ring 21、NS_fx_aura 16、NS_fx_sparks 14、NS_shape_buff 9、NS_fx_stream 6、NS_shape_slash 4、NS_fx_burst 2、NS_fx_orbit 1，其餘只有地面圖或參數。

## 各類別總數

catalog 共 1095 cue（`docs/character_pipeline/presentation/cue-catalog.md`），扣掉 sound 且無覆寫的，視覺相關 856 個；加上 30 列非 catalog 的通用事件 = TSV 886 列。

| 分組 | 數量 | 目前呈現 |
|---|---|---|
| 通用事件／普攻／命中／Buff／塔／野怪／召喚／召喚師（非 catalog） | 30 | 佔位 17、共用族 7、只有 HUD 文字 4、材質覆蓋 1、未接線 1 |
| 預設 Bot 陣容 10 位英雄技能 | 82 | 類型佔位 79、共用族 3（b01r_hit、b04e_blast、b04e_impact） |
| Spotlight 十位英雄技能 | 122（含 32 個有配方的 sound cue） | 共用族 98、僅地面圖 23、類型佔位 1（b26t_rock） |
| 其他 87 位本體英雄技能 | 534 | 通用形狀 496、類型佔位 37、僅地面圖 1 |
| 舊版變體 95 位 | 0 個獨立 cue | 沿用本體 cue id（同一列） |
| 道具 | 118（＋通用表 1） | 類型佔位 117、通用形狀 1、共用族 1 |

預設陣容 82 個 cue 依 kind：aura 33、effect 34、projectile 9、impact 5、link 1。每位：阿松 11、淺井 10、村上 9、阿市 9、真田 9、本多 8、玉子 8、伊達 8、稻姬 6、雜賀 4。

## 優先順序規則

分數 = 出現頻率與可玩性：
- 非 catalog 通用事件手動給 55-100（每秒都看到的普攻／命中／投射物最前，其次死亡、暈眩、通用 buff 環、暴擊、回城、升級…）。
- 英雄／道具 cue = 陣容權重（預設 Bot 40、Spotlight 28、道具 22、其他本體 18、變體 5）＋招位（Q/W/E 8、被動 6、大招 4）＋觸發頻率（on_hit／on_attack／impact 10、狀態與施放 6、其他 3）＋現狀差距（無覆寫 12、形狀＋保留佔位 8、形狀 6、地面圖 3、共用族 0）。
- 因此預設陣容技能（最高 70）全排在其他英雄之前；Spotlight 十位因已有配方且非必出場，排在預設陣容之後。

## 前 30 優先

| # | 分 | id | 類別 | 對象 | 目前呈現 | 頻率 |
|---|---|---|---|---|---|---|
| 1 | 100 | evt_attack_impact_flash | 普攻 | 小兵／塔／野怪／非十位英雄 | 55cm 黃圓盤 0.16s（`OmUnitActor.cpp:1162-1167`；只有 Spotlight 十位有 fx_swing_/fx_strike_） | 每秒 |
| 2 | 99 | fx_hit | 命中 | 所有受傷單位 | 地面圖 blink_flash 0.25s（`OmUnitActor.cpp:1359-1378`） | 每秒 |
| 3 | 98 | evt_projectile_flight | 普攻 | 遠程小兵／塔／遠程英雄／技能投射物 | 色帶 0.2s（`OmUnitActor.cpp:1334-1344`），樣式只有 8 個 TD 投射物（`OmProjectileStyles.cpp`） | 每秒 |
| 4 | 97 | fx_impact_ring | 命中 | 投射物命中 | 地面細環 0.22s（`OmUnitActor.cpp:1409-1430`） | 每秒 |
| 5 | 96 | evt_tower_attack | 塔 | MOBA 塔／主堡 | `OnTowerFire` 只畫 debug（`OmUnitActor.cpp:1320-1332`），推測走普攻圓盤＋色帶 | 推塔時每秒 |
| 6 | 95 | evt_death | 通用事件 | 所有單位 | 紅環 180cm 0.65s（`OmUnitActor.cpp:915-921`） | 每波小兵 |
| 7 | 93 | fx_stun | Buff | 無專屬 cue 的 *_stun | NS_fx_aura＋星星圖（`OmUnitActor.cpp:2054-2058`） | 每場團戰 |
| 8 | 92 | evt_buff_generic_ring | Buff | 無 status cue 的所有狀態 | 腳下著色環（`OmUnitActor.cpp:1574`） | 每場團戰 |
| 9 | 91 | fx_crit | 命中 | 暴擊 | 地面圖 glow_crit 0.35s | 常見 |
| 10 | 90 | evt_recall | 通用事件 | 英雄回城 | 藍環 r95（`OmCombatVisualSubsystem.cpp:536-548`） | 每人每數分鐘 |
| 11 | 89 | evt_level_up | 通用事件 | 英雄升級 | 只有 HUD 文字（`OmHeroLevelFeedback.cpp:35`） | 每局十數次 |
| 12 | 88 | evt_respawn | 通用事件 | 英雄復活 | 藍環 180cm | 每次死亡 |
| 13 | 87 | evt_shield_generic | Buff | 護盾 | 只有 HUD 文字（`OmShieldPresentation.cpp:6-9`） | 團戰 |
| 14 | 86 | evt_cc_generic | Buff | 內建 stun/root/silence/slow | HUD 標籤＋通用環 | 團戰 |
| 15 | 85 | evt_heal_generic | Buff | 治療／回血 | 只有飄字 | 團戰 |
| 16 | 84 | move_slow | Buff | 引用 move_slow 的減速 | 地面鎖鏈圖 | 團戰 |
| 17 | 83 | evt_channel | 通用事件 | 引導 | 青環隨進度放大 | 團戰 |
| 18 | 82 | cast | 英雄技能 | 所有 cast 事件 | NS_fx_pop 藍星＋細環 0.12s | 每次施放 |
| 19 | 81 | evt_ability_nostyle | 英雄技能 | 無 catalog cue 也無 style 的技能 | 55-60cm 圓盤；`OmAbilityStyles.cpp` 4 個 key（sniper_mode 等）對不上 b01_* id | 每次施放 |
| 20 | 80 | evt_ai_vfx_unwired | 英雄技能 | 預設陣容 NS_AI_* 規格 | 未接線（Catalog 0 路徑） | — |
| 21 | 78 | evt_jungle_return | 野怪 | 脫戰返回 | 只有 HUD 標籤 | 常見 |
| 22 | 77 | evt_summon_appear | 召喚 | 召喚物出現 | summon 佔位環／formation 環 | 團戰 |
| 23 | 76 | spell_hint | 通用事件 | 技能預警 | 地面圖 | 團戰 |
| 24 | 75 | ground_damage_zone | 通用事件 | 地面傷害區 | Area 橘環佔位 | 團戰 |
| 25 | 74 | runtime_tether | 通用事件 | 連線 | Link 色帶佔位 | 團戰 |
| 26 | 72 | evt_status_looks | Buff | 隱身／變形／分身 | 材質覆蓋 | 少 |
| 27 | 70 | a02w_poison_number | 英雄技能 | 稻姬 A02（預設） | effect 佔位 | 每次普攻命中 |
| 28 | 70 | a07r_crit | 英雄技能 | 本多忠勝 A07（預設） | effect 佔位 | 每次觸發 |
| 29 | 70 | b04w_fire_hit | 英雄技能 | 伊達政宗 B04（預設） | impact 佔位 | 命中 |
| 30 | 70 | b06e_hit | 英雄技能 | 真田幸村 B06（預設） | impact 佔位 | 命中 |

接著是 c15w_impact（玉子）、b08w_hit_sound（淺井）、generic_stunned（道具 the_great_sword_of_anger）、b08d_hit_sound，然後是預設陣容其餘 70 多個 66-57 分的施放／狀態 cue（阿松、淺井、村上、阿市、真田、本多、玉子、伊達、稻姬、雜賀）。

## 值得注意的具體問題

1. **預設陣容的暈眩看不到星星**：狀態有專屬 cue 時優先用它（`OmUnitActor.cpp:2056-2058`），`b06e_stun→b06e_stunned`、`b29w_stun→b29w_stunned`、`c15t_stun→c15t_stunned` 都沒有覆寫，結果畫的是綠色 aura 佔位環而不是 fx_stun（`omfue/Content/Omoba/UI/status-cues-v1.json`）。
2. **雜賀孫市 style 對不上**：`OmAbilityStyles.cpp:8-11` 用 `sniper_mode`／`saika_reinforcements` 等舊 key，實際 ability id 是 `b01_*`，`HasStyle` 失敗，非 catalog 事件只剩小圓盤。
3. **舊管線規格沒接線**：`omfue/VFXSpecs/` 下預設陣容 9 位有 NS_AI_* 施放／範圍／命中／光環 JSON 規格，`VFXSpecs/projectiles` 有 NS_Om_Attack_* 普攻飛行／命中與 NS_Om_Proj_* 規格，但程式沒有引用，`OmAbilityVfxCatalog.cpp` 也沒有填路徑。
4. **普攻專屬只有十位**：`fx_swing_*`／`fx_strike_*` 只有 Spotlight 十位（`DefaultGame.ini:35`），預設 Bot 陣容與所有小兵／塔／野怪都走 #1 的圓盤。
5. **升級、護盾、治療、野怪返回、閃避只有文字**，沒有世界特效。

## 推測與未核對

- 塔與遠程小兵的普攻走 `OnAttackPhase`＋`OnProjectileCue` 的推論，沒有追 Rust 端事件來源。
- Content 內找不到 `PresentationCueSlots` 字串而推論 Blueprint slot 全空；若欄位以其他序列化形式存在則可能不準。
- `/Game/Omoba/VFX/*` 與 `CombatVfxV1` 的 uasset 不在 clone 的 Content 內，推測由 `DFX/`、`DShader/` 文字來源在建置時產生。
- 道具 cue 的實際出場率取決於 Bot 道具 build，沒有逐一核對。
- 召喚物本身的攻擊特效、眼的放置特效、範圍指示器（OmCastTargeting）沒有逐項盤點，僅列為通用事件一列或未列。

## 相關檔案

- `omfue/Config/DefaultGame.ini:35`（CueOverrides）、`:36-83`（FxAbilities 十位，48 招）
- `omfue/Plugins/OmRuntime/Source/OmRuntime/Private/OmUnitActor.cpp`、`OmCombatVisualSubsystem.cpp`、`OmCueCatalog.cpp`
- `omfue/Plugins/OmRuntime/Source/OmGenerated/Private/OmAbilityVfxCatalog.cpp`、`OmAbilityStyles.cpp`、`OmProjectileStyles.cpp`
- `omfue/Content/Omoba/UI/status-cues-v1.json`、`cast-cues-v1.json`
- `docs/character_pipeline/presentation/cue-catalog.lua`、`docs/plans/2026-10-28-history-nobu-full-port/fx-identity-table.md`

第 30 批（使用者要求：毫髮無傷讓本多發金光，大絕全身冒雷，`target/fxgen/b30/honda2`）：
- W 毫髮無傷：
  - 狀態外觀 `a07w_shield` 改用新的 `NS_gen_a07w_golden`（原本共用 `NS_gen_guard`）：身後金色大光暈、身上一層淡深金、上升金點、閃光點。施放 `a07w_cast` 也加上同樣的金光爆發。
  - 第一版金光畫在身體前面，實機把本多整個洗成淡黃色。改成大光暈畫在身後（camera offset 為負），本多變成金光前的剪影，身上只留淡淡一層。
  - 這個狀態是 `visibility = "hidden"`，金光只給本多自己的隊伍看，敵方只看得到施放那一下。可見規則沒有改。
- R 戰國最強 `a07t_eyes`：加上全身竄動的紅雷（每秒 45 道短閃電）、往地面跳的長電弧、迸出的火花。紅眼和濺射範圍環保留。
- 實機：8 個 cue 全部確認。R 啟動時會同時施放 W，W 的金光期間紅雷仍看得到；W 結束後紅雷布滿全身（`ingame_b30_honda_gold_thunder.jpg`，第 98、120、150 格是 W，第 775、900 格是 R）。預覽：`preview_b30_honda_gold.jpg`。
- 上一批調過的 E 赤雷、D 奮起顏色沒寫進 omfue `f21245f4` 的 ini，這次一起補上（omfue `49171d4e`）。
- 使用者要求大招整段持續時間都冒雷：
  - 原因：R 啟動時會同時施放 W，第 30 批的錄影裡，前 3 秒的紅雷被 W 的金光蓋得很淡。
  - 修正：全身紅雷從每秒 45 道加到 70 道並加亮，閃爍時不再完全消失（最低亮度 0.55），畫在金光前面。
  - 重錄（`target/fxgen/b30/honda3`）：R 的 8 秒每隔 20 格取樣，紅雷都很明顯（`ingame_b30_honda_r_duration.jpg`）。

## 第 31 批：本多大招改成雷電人（雷順著身體 mesh 走）

- 使用者回饋：大招的雷不夠帥、太多，要的是「順著身體 mesh 的雷電人」。
- `NS_gen_a07t_strongest` 拿掉球狀範圍隨機雷、往地上跳的長雷、身體紅光與火花；改成三個 GPU emitter，用 `SkeletalMeshLocation`（Surface、Random 三角形）在本多的蒙皮表面產生：每秒 30 道紅雷、6 道大雷、12 團淡紅光澤。往上飄的紅光從 14 道減到 6 道。
- `scripts/fx_gen/lib.lua` 新增 `gpu` emitter 選項、`M.BODY_MESH`（`DI<SkeletalMesh>`，Default source mode：attach parent，再找 owner actor 的第一個骨架元件）與 `M.ON_BODY` 取樣行。不需改 omfue C++。
- 拿掉 emitter 觸發 DreamFX 安全檢查（DFX8018），確認是刻意改版後對這一個資產用 `-Force`。
- 實機 spotlight（`target/fxgen/b31/honda4`，大招從第 764 格開始）：紅雷貼著軀幹、手腳竄動，跟著動作走，不再把整個人染成橘色。驗收圖 `docs/acceptance/2026-11-09-vfx-gen/ingame_b31_honda_lightning_body.jpg`。

## 第 32 批：本多面向修正後重錄（omfue 8c1fafa2、主 repo 25748612）

- `target/fxgen/b32/honda`：8 個 cue 全部實機確認，特效不需修改。
- 暴擊：槍尖朝向伊達政宗，`a07r_crit` 的爆光落在槍尖、敵人身上（cue 在第 119 格）。驗收圖 `ingame_b32_honda_facing_crit.jpg`。
- 赤雷擊：範圍技（以本多為中心半徑 525），砸地衝擊與赤雷落在本多周圍，cue 在第 311 格，第 314 格爆開。出手時槍尖朝後是 FlowHMR 已知的片段姿勢，不影響特效位置。驗收圖 `ingame_b32_honda_facing_slam.jpg`。

## 第 33 批：FlowHMR 四位新英雄與本多重拍片段上線後重錄（主 repo 692474c3、omfue e3c13e34）

- live omfue 的 OmGenerated 還沒重建（15:32），`target/land/shadow` 的 om_bridge.dll 內容雜湊又和 authority 不一致（9fcc2240 對 6de84313），啟動檢查拒絕。改用自己的影子專案 `stage_ue_shadow.lua --project target/fxgen/ue_shadow --sync --build`，以 `OM_UE_RUN_BINARIES` 錄影。
- 五位全部錄完（`target/fxgen/b33/<hero>`），報告中所有可見 cue 都是「實機確認」：本多 8、伊達政宗 8、雜賀孫市 4、果心居士 6、服部半藏 10。驗收圖為每個 cue 觸發後第 4 格：`ingame_b33_<hero>.jpg`。
- 本多：赤雷擊換成重拍片段後，砸地衝擊仍以本多為中心（範圍技），暴擊爆光仍在槍尖、敵人身上，特效不需修改。
- 四位新英雄目前都是通用特效（火焰命中、砸地、召喚、暴擊、光環等），位置與時機合理，還沒有專屬特效。服部半藏的 R 隱斬煙霧主要只看得到半徑 400 的範圍提示環，煙本身不明顯，是第一個值得做專屬特效的地方。

## 第 34 批：服部半藏專屬特效（伊賀忍者：靛紫煙霧、冷紫刀光）

- 新檔 `scripts/fx_gen/effects_hanzo.lua`，`instances.lua` 新增 `iai`、`cut_cross`、`mist_cuts` 三個 Mono 材質；registry 9 列：
  - `a13t_smoke` → `NS_gen_a13t_smoke`：煙往外噴到半徑 400 邊緣，整片靛紫濃煙翻滾 6 秒（含暗地面、淡紫邊環、煙中刀光），6.6 秒內散盡。
  - `a13t_crit_dagger`、`a13t_vendetta_start` → `NS_gen_a13t_slash`：X 字冷紫斬痕、暗核、斬線、碎光。
  - `blink_dagger_start`、`blink_dagger_end` → `NS_gen_a13w_poof`：忍者煙團。
  - `a13d_vendetta_crit` → `NS_gen_a13d_ambush`：兩道交叉長斬、暗爆、地環。
  - `a13r_forge_spirit_explode` → `NS_gen_a13r_iga_burst`：旋轉刃環擴到半徑 225、邊環、煙。
  - `a13d_vendetta_start`、`a13t_render_black`（狀態）→ `NS_gen_a13d_shadow`：GPU 身體 mesh 取樣的靛紫煙（影身），顯示對象沿用狀態原本的規則。
- 實機（`target/fxgen/b34/hattori_hanzo`，自己的影子專案）：10 個可見 cue 全部實機確認；煙霧、斬痕、伏擊斬、伊賀爆發、影身都看得到。驗收圖 `ingame_b34_hanzo.jpg`。
- 已知限制（未處理，屬 runtime）：W 的 `blink_dagger_start/end` 在同一 tick、半藏已瞬移到 900 外之後才送出，用戶端 `AdmitCueFx` 判定在畫面外而剔除，煙團在錄影裡看不到。要顯示需改 cue 位置（起點）或剔除規則，超出只改外觀的範圍。

## 第 35 批：伊達政宗專屬特效（獨眼龍之火、種子島黑火藥）

- 新檔 `scripts/fx_gen/effects_date.lua`；registry 換掉 3 列舊的通用對應（`b04w_path`、`b04e_blast`、`b04t_shot`），新增 `b04t_gun_model`，`b04w_fire` 改用新系統：
  - `b04w_path` → `NS_gen_b04w_dash`：起步火爆，衝刺時在世界空間留下火焰、焦痕、火星。
  - `b04w_fire` → `NS_gen_b04w_flame`（loop、face）：小火龍，旋轉新月火牙、白金核心、長火尾。
  - `b04e_blast` → `NS_gen_b04e_blaze`：半徑 500 整片燒起來，火牆衝到邊緣、24 道火柱、中央火柱、火星、焦地、黑煙，1.4 秒。
  - `b04t_shot` → `NS_gen_b04t_shot`：大槍口火光、燃燒火藥錐、停留的火藥白煙。
  - `b04t_gun_model`（狀態）→ `NS_gen_b04t_matchlock`：手邊火繩餘燼、細煙、偶爾火星（原本是不搭的青色光環）。
  - `b04w_fire_hit`、`b04e_impact` 沿用原本就是他的 `NS_gen_b04w_fire_hit`；`b04t_bullet` 沿用。
- 實機（`target/fxgen/b35/date_masamune`）：8 個可見 cue 全部實機確認。驗收圖 `ingame_b35_date.jpg`。W 畫面上的青色大圈是共用的 `area` 範圍提示，不在這次範圍。

## 第 35 批之二：本多片段再更新後重錄（omfue a440cb86、主 repo 698cbaae）

- 普攻三段各再回轉 9～12 度，爆擊 3、赤雷重烘。`target/fxgen/b35/honda_tadakatsu`：8 個可見 cue 全部實機確認。暴擊時槍朝敵人刺出、暴擊弧光落在敵人身上；赤雷擊以本多為中心爆開（範圍技），特效不需修改。驗收圖 `ingame_b35_honda_recheck.jpg`。

## 第 36 批：果心居士專屬特效（鬼火、咒影、奇門遁甲八門陣）

- 新檔 `scripts/fx_gen/effects_kashin.lua`，`instances.lua` 新增 `arcane`（六芒星咒陣）、`sigil`（八門環）、`crack`（地裂）三個 Mono 材質；registry 6 列：
  - `c16w_spotlight`（目標與施法者）→ `NS_gen_c16w_soul_sever`：淡青鬼火柱、鬼火與魂絲上升、地面鬼火環、暗紫核心。
  - `c16e_curse_orb`（loop、face）→ `NS_gen_c16e_curse_orb`：紫黑咒彈、淡青核心、世界空間紫火與咒絲尾巴。
  - `c16e_ignite_debuff`（狀態）→ `NS_gen_c16e_curse`：腳下紫黑火焰、慢轉咒環、上升咒絲。
  - `c16r_spirit_glow`（行空魂狀態）→ `NS_gen_c16r_onibi`：青綠鬼火身體、白核心、魂絲尾巴。
  - `c16r_spirit_hit_fx` → `NS_gen_c16r_soul_hit`：鬼火爆散、地環。
  - `c16t_split_earth` → `NS_gen_c16t_eight_gates`：半徑 800 整片的六芒星咒陣與反向八門環、震波到邊緣、地裂、石塊、塵、中央紫火、邊環。
- 實機（`target/fxgen/b36/kashin_koji`）：6 個可見 cue 全部實機確認。驗收圖 `ingame_b36_kashin.jpg`。

## 第 37 批：雜賀孫市專屬特效（黑火藥、琥珀火光）

- 新檔 `scripts/fx_gen/effects_saika.lua`；registry 換掉 4 列舊的通用對應：
  - `b01w_sniper_stance`（狀態）→ `NS_gen_b01w_sniper`：腳下細準星環與四個刻度、眼前偶爾的瞄準閃光。
  - `b01e_summon` → `NS_gen_b01e_muster`：煙彈現身，閃光、火藥煙、琥珀地環、火星。
  - `b01r_hit`（被動，每次普攻命中都會播）→ `NS_gen_b01r_ball_hit`：刻意做小，星光、6 點火星、2 縷煙。
  - `b01t_flame_aura`（狀態）→ `NS_gen_b01t_three_ranks`：三顆火繩火焰繞胸口轉（三段），淡火環、火星。
- 實機（`target/fxgen/b37/saika_magoichi`）：4 個可見 cue 全部實機確認。驗收圖 `ingame_b37_saika.jpg`。

## 第 38 批：真田幸村專屬特效（赤備、六文錢）

- 優先順序（預設陣容 10 位每局出場；本多、伊達、雜賀已完成）：真田幸村 → 阿市 → 淺井長政 → 村上義清 → 阿松 → 玉子 → 稻姬。
- 新檔 `scripts/fx_gen/effects_sanada.lua`；registry 換掉 6 列通用對應：
  - `b06w_rally_glow`（友軍狀態）→ `NS_gen_b06w_rally`：深紅光上升、淡紅腳環、金色火星（輕量，整波兵都會帶）。
  - `b06r_guard_glow`（心眼）→ `NS_gen_b06r_mind_eye`：淡金護殼、金腳環、額前閃光。
  - `b06r_cooldown_tint`（心眼冷卻）→ `NS_gen_b06r_spent`：只剩暗紅腳環。
  - `b06t_strafe`（R 自身）→ `NS_gen_b06t_first_warrior`：身體 mesh 取樣的深紅火焰、六枚金錢繞腰、深紅腳環、火星。
  - `b06t_hit_shake`（R 期間命中）→ `NS_gen_b06t_cross_hit`：十文字槍深紅 X 斬、火爆、暗核、震環、金火星。
  - `b06t_haste_glow`（R 全軍加速）→ `NS_gen_b06t_army_haste`：腳下世界空間深紅風痕、小紅環。
  - `b06e_flame_bolt`、`b06e_hit` 原本就是他的；`b06e_stunned` 沿用通用暈眩。
- 實機（`target/fxgen/b38/sanada_yukimura`）：7 個 cue 實機確認；`b06r_guard_glow`、`b06r_cooldown_tint` 要被敵方指定技能才會觸發，這次錄影沒有，只有預覽確認。驗收圖 `ingame_b38_sanada.jpg`。

## 第 39 批：阿市專屬特效（櫻色光芒、花瓣、極光）

- 新檔 `scripts/fx_gen/effects_oichi.lua`；registry 換掉 7 列通用對應：
  - `c17w_root_glow` → `NS_gen_c17w_light_bind`：腳踝、膝、腰三圈光環、腳下粉光。
  - `c17w_guard_glow` → `NS_gen_c17w_guard`：粉色光幕、花瓣飄落。
  - `c17w_break` → `NS_gen_c17w_break`：白粉閃光、光碎片、花瓣噴散、地環。
  - `c17e_blessing_glow` → `NS_gen_c17e_blessing`：粉金光點上升、花瓣、柔和腳環。
  - `c17e_cast` → `NS_gen_c17e_bless_cast`：粉色光柱落下、花瓣旋落、光環。
  - `c17r_flash` → `NS_gen_c17r_flash`：白色星芒、光線、光環擴到半徑 200 邊緣、花瓣。
  - `c17t_aurora` → `NS_gen_c17t_aurora`：半徑 800 邊緣綠粉白三色光幕、地面光、光點、滿場花瓣。
  - `c17w_chain` 沿用 `NS_gen_chain`（畫到另一端）；`c17d_heal` 沿用綠色治療。
- 實機（`target/fxgen/b39/oichi`）：E、R、神助一擊、範圍提示實機確認。驗收圖 `ingame_b39_oichi.jpg`。
- 已知限制（未處理，屬 runtime）：Q 光鍊在實機送出的是 `runtime_tether`（runtime fact）與內建 `fx_root`，`c17w_chain`、`c17w_root_glow`、`c17w_guard_glow`、`c17w_break` 都沒有送出，所以這四個只有預覽確認。要讓專屬特效出現需改 runtime 的 cue 對應。

## 第 40 批：淺井長政專屬特效（一刀居合、冷藍刀牙）

- 新檔 `scripts/fx_gen/effects_asai.lua`；registry 換掉 10 列通用對應：
  - `b08w_fang`、`b08d_fang`（loop、face）→ `NS_gen_b08w_fang`：平貼地面、橫跨前進方向的藍色新月（寬度依半徑 175），前緣刀線、世界空間藍痕與火星。
  - `b08t_sky_fang`（loop、face）→ `NS_gen_b08t_sky_fang`：同一做法，寬度依半徑 500。
  - `b08_blade_glow` → `NS_gen_b08_iai_draw`：腰間細刀光、小閃光、冷腳環。
  - `b08w_hit_sound`、`b08d_hit_sound` → `NS_gen_b08_cut_hit`：細長居合斬痕、藍閃、碎光。
  - `b08e_mana_burn` → `NS_gen_b08e_flash_cut`：藍色 X 斬、暗核、被燒掉的藍色魔力火、震環。
  - `b08r_soul_shield`（狀態）→ `NS_gen_b08r_soul`；`b08r_soul_shield_burst` → `NS_gen_b08r_soul_burst`。
  - `b08d_afterimage` → `NS_gen_b08d_afterimage`：殘影處的淡藍閃光、短斬痕、藍霧。
- 實機（`target/fxgen/b40/asai_nagamasa`）：10 個可見 cue 全部實機確認。驗收圖 `ingame_b40_asai.jpg`。

## 第 41 批：村上義清專屬特效（巨斧裂地）

- 新檔 `scripts/fx_gen/effects_murakami.lua`；registry 換掉 7 列通用對應：
  - `b29w_earthshock` → `NS_gen_b29w_earthshock`、`b29e_slam` → `NS_gen_b29e_quake`：焦坑、琥珀地裂、震波到半徑 550／500 邊緣、邊環、岩塊、低空塵土。
  - `b29e_thunderclap` → `NS_gen_b29e_leap`：起跳塵土、碎石。
  - `b29e_aura_glow` → `NS_gen_b29e_breaker`：暗紅標記環慢轉、紅光點。
  - `b29e_armor_ring` → `NS_gen_b29e_armor_break`：紅色裂痕腳環、紅碎片飄散。
  - `b29r_morale_glow` → `NS_gen_b29r_morale`：淡金光上升、金腳環（輕量）。
  - `b29t_strike_fall` → `NS_gen_b29t_rockfall`：琥珀巨石光落下、閃光、一道裂痕、震環到半徑 340、6 顆岩塊；每 0.1 秒一擊，刻意不放塵土。
  - `b29w_stunned`、`b29e_move_slow` 沿用通用暈眩與緩速。
- 實機（`target/fxgen/b41/murakami_yoshikiyo`）：9 個 cue 實機確認（`b29w_stunned` 暈眩是內建 `fx_stun`）。驗收圖 `ingame_b41_murakami.jpg`。

## 第 42 批：阿松專屬特效（冰晶、雪花、冷霧）

- 新檔 `scripts/fx_gen/effects_omatsu.lua`；registry 換掉 11 列通用對應：
  - `a34w_frozen` → `NS_gen_a34w_ice_block`：高冰殼、霜環、冷霧、雪光。
  - `a34w_bolt`（loop、face）→ `NS_gen_a34w_frost_shard`：冰晶核心、雪花與冷霧尾巴。
  - `a34w_cast`、`a34r_cast`、`a34t_refresher` → `NS_gen_a34_frost_cast`：手邊冷霧、霜環、雪花炸開。
  - `a34e_iceberg` → `NS_gen_a34e_iceberg`：冰光落下、冰屑、霜環到半徑 335、冷霧外滾。
  - `a34e_frost`、`a34r_frost`（狀態）→ `NS_gen_a34_frostbite`：腳下結霜、冷霧、雪光。
  - `a34r_breath`（loop、face）→ `NS_gen_a34r_breath`：前緣淡光、世界空間冷霧與雪花漸大。
  - `a34t_godray`（R 狀態）→ `NS_gen_a34t_rapid_cool`：霜紋環慢轉、雪花落下、冷光。
  - `a34t_debuff`（魔抗減免）→ `NS_gen_a34t_brittle`：淡紫藍冰碎片、細環。
- 實機（`target/fxgen/b42/omatsu`）：9 個 cue 實機確認。`a34w_frozen` 的狀態 runtime_id 是共用 `stun`，實機播的是內建 `fx_stun`，`a34t_debuff` 這次沒疊到，兩者只有預覽確認。驗收圖 `ingame_b42_omatsu.jpg`。

## 第 43 批：玉子專屬特效（星光箭、爆裂箭火焰）

- 新檔 `scripts/fx_gen/effects_tamako.lua`；registry 換掉 7 列通用對應：
  - `c15w_frost_arrow`（loop、face）→ `NS_gen_c15w_star_arrow`：金色光痕、白星箭頭、閃光尾巴（原本是冰箭，和「亂射／starfall」不搭）。
  - `c15w_impact` → `NS_gen_c15w_star_impact`：白金星芒、光環、閃光散開。
  - `c15e_burst_arrow` → `NS_gen_c15e_burst_launch`：弓前閃光、往前噴的火焰與火星。
  - `c15e_fire`（每段火焰）→ `NS_gen_c15e_fire_patch`：半徑 170 上的火焰、焦地、火星。
  - `c15t_arrow_glow`（致命箭矢）→ `NS_gen_c15t_deadly_arrow`：直立金色光箭、光暈、閃光。
  - `c15t_arrow_attack` → `NS_gen_c15t_arrow_shot`：小金閃（頻繁，刻意小）。
  - `c15t_release` → `NS_gen_c15t_release`：白金星芒、往上射的光束、光環、閃光。
  - `c15t_stunned` 沿用通用暈眩。
- 實機（`target/fxgen/b43/tamako`）：6 個 cue 實機確認；`c15t_arrow_attack` 這次沒觸發，只有預覽確認。致命箭矢的灰色方塊是召喚物模型，不在特效範圍。驗收圖 `ingame_b43_tamako.jpg`。

## 第 44 批：稻姬專屬特效（蠍毒、風）

- 新檔 `scripts/fx_gen/effects_inahime.lua`；registry 換掉 5 列通用對應：
  - `a02w_orb_projectile`（蠍毒箭開啟）→ `NS_gen_a02w_venom_bow`：手邊毒綠光、毒液滴落、細綠煙。
  - `a02w_poison_glow`（中毒緩速）→ `NS_gen_a02w_venom`：腳下毒池、氣泡上升、綠煙。
  - `a02e_cast` → `NS_gen_a02e_wind_prayer`：淡綠旋風繞身、陣風環、風痕上升。
  - `a02e_bow_glow`（加速）→ `NS_gen_a02e_wind`：腰間繞圈風痕、淡綠腳環。
  - `a02t_windrun`（融影術）→ `NS_gen_a02t_meld`：身體 mesh 取樣的暗綠煙霧、腳下風痕。
  - `a02w_poison_number` 原本就是她的。
- 實機（`target/fxgen/b44/inahime`）：4 個 cue 實機確認；`a02w_orb_projectile` 是 hidden 狀態（只送給自己隊伍）、`a02w_poison_number` 這次沒觸發，只有預覽確認。驗收圖 `ingame_b44_inahime.jpg`。
- 預設陣容 10 位全部有專屬特效（第 29～44 批）。

## 第 44 批之二：阿市光鍊、阿松結凍的 cue 對應調查（停手未改）

- 依巡檢授權調查「只改對應」能否讓專屬特效出現，結論是兩者都不只是對應，照條件停手：
  - 阿市 `c17w_chain`：所有 tether 由 `omoba-core/src/runtime/runtime_fact_state.rs` 的 `LinkFact { key, source, source_epoch }` 送到用戶端，事件內容（`RFS1` 編碼）不含 cue 或來源技能；`omoba-client-runtime/src/presentation_bridge.rs` 一律用 `LINK_CUE_ID = "runtime_tether"`。要分出阿市的光鍊得在團隊事件的編碼裡加欄位，屬網路複製格式變更。
  - 阿市 `c17w_root_glow`、阿松 `a34w_frozen`：狀態的 `runtime_id` 是共用 `root`／`stun`，實機 `OM_STATUS_CUE buff=root cue=fx_root`、`buff=stun cue=fx_stun`，不同來源合成同一個狀態，用戶端拿不到來源。要分開需改狀態身份（影響疊加規則）或複製內容，屬規則／複製變更。
  - `c17w_guard_glow`、`c17w_break` 實機沒送出，原因同一條光鍊流程，未再深入。
- 專屬特效檔都留著（NS_gen_c17w_*、NS_gen_a34w_ice_block），之後 runtime 若帶得出來源即可直接接上。

## 第 45 批：兒島貞興專屬特效（鬼武者：赤紅烈焰、投斧）

- 新檔 `scripts/fx_gen/effects_kojima.lua`；registry 換掉 7 列通用對應：
  - `b27w_armlet_glow`（騎術）→ `NS_gen_b27w_horse`：兩臂火光、向後飄的火星、淡紅腳環。
  - `b27e_axe`（剛力擊投斧）→ `NS_gen_b27e_axe`：旋轉的赤紅弧刃、火芯、火星與暗煙尾跡。
  - `b27e_hit_sound`（命中暈眩）→ `NS_gen_b27e_axe_hit`：赤紅十字斬痕、閃光、噴出的火花、地面環。
  - `b27r_b15w3_aura`（無畏衝鋒）→ `NS_gen_b27r_oni`：身體 mesh 取樣的赤紅火焰與暗煙、腳下慢轉的印記環。
  - `b27r_model_grow`（施放）→ `NS_gen_b27r_roar`：赤紅爆環、繞身上升的小火焰、火星。
  - `b27t_slam`（裂地刃，半徑 1000）→ `NS_gen_b27t_slam`：暗色坑、赤紅裂痕、衝擊波到實際邊界、邊界環、碎石、低塵。
  - `b27t_screen_shake`（每個被打中的英雄）→ `NS_gen_b27t_rend`：腳下裂痕、碎石、塵。
  - `b27t_move_slow` 保留共用緩速。
- 第一次實機：施放火柱成了一團團橘雲、砸地塵土太多；縮小火焰、減半塵土與裂痕亮度後重錄。
- 實機（`target/fxgen/b45b/kojima_sadaoki`）：12 個 cue 全部實機確認（`b27e_axe` 這次也錄到）。驗收圖 `ingame_b45_kojima.jpg`。

## 第 46 批：德川家康專屬特效（神光金、網、雷霆刃、三河軍旗）

- 新檔 `scripts/fx_gen/effects_tokugawa.lua`；registry 換掉 10 列通用對應：
  - `a01d_restore`（天下之勢，每次受傷都播）→ `NS_gen_a01d_restore`：幾顆金色與藍色光點上升，刻意很小。
  - `a01w_holy_bolt`（東照權現，半徑 600）→ `NS_gen_a01w_divine`：白金閃光、旋轉日芒、金波到實際邊界、邊界環、範圍內光點。
  - `a01w_healing_ring`（攻速，每次施放疊一層）→ `NS_gen_a01w_favour`：淡金腳環、少量光點。
  - `a01e_net_land`（天羅地網落地）→ `NS_gen_a01e_net_land`：金色繩網交錯收緊、閃光、邊緣揚塵。半徑隨等級 300～450，但 runtime 只用 cue 半徑縮放地面貼花、不傳給 Niagara，所以網畫在一級的 300 內。
  - `a01e_net`（定身）→ `NS_gen_a01e_bound`：身上交叉的金繩、繩環。
  - `a01r_lightning`（雷擊）→ `NS_gen_a01r_strike`：藍白落雷、閃光、火花、焦環。
  - `a01r_thunder_sound`（觸發）→ `NS_gen_a01r_crackle`：手邊細小藍雷。
  - `a01r_vo`（雷霆刃施放）→ `NS_gen_a01r_charge`：身體 mesh 取樣的藍雷、腳下電環。
  - `a01t_banner`（三河軍旗，半徑 800）→ `NS_gen_a01t_banner`：腳下慢轉金印、800 邊界淡環、金痕上升。
  - `a01t_ring`（友軍護甲）→ `NS_gen_a01t_steadfast`：淡金腳環、偶爾一道光。
- 實機（`target/fxgen/b46/tokugawa_ieyasu`）：12 個 cue 全部實機確認。驗收圖 `ingame_b46_tokugawa.jpg`。
- 撞色提示：`a01d_restore` 與其他金色狀態同色相（都是他自己的金光），不改。
- R 施放時畫面上的大紫色六芒星是共用的 `spell_hint_self`（`NS_gen_nova_pillar`＋`MIG_fx_arcane_circle` 40000 cm），4 位英雄共用，不屬這批，未動。
- 兒島換成 FlowHMR 新動作後重錄（`target/fxgen/b45c/kojima_sadaoki`，影子專案重新同步，生成碼含 38 處 `Fh_KojimaSadaoki`）：13 個 cue 實機確認，雙手持斧，投斧、命中、身體赤焰、砸地位置都跟著新動作。驗收圖 `ingame_b45_kojima_fh.jpg`。
- 伊達、雜賀、果心、服部：FlowHMR 回報 live 的 OmGenerated 先前沒更新。我的影子專案自己生成內容 C++（`stage_ue_shadow.lua`），生成碼裡已經有他們的 `Fh_` 片段，所以第 34～37 批錄到的就是新動作，不必重錄。

## 第 47 批：石川數正專屬特效（蠱蟲、蜘蛛化、蟲群）

- 新檔 `scripts/fx_gen/effects_ishikawa.lua`；registry 換掉 7 列通用對應，另外給 2 個原本沒有畫面的音效 cue 加上畫面（觀看者不變）：
  - `a03w_projectile`（計步蠱）→ `NS_gen_a03w_gu`：黃綠蠱頭、紫霧、繞飛的蟲、綠色尾跡。
  - `a03w_poison_viper`（寄生）→ `NS_gen_a03w_infest`：身邊蟲群、胸口綠光、腳下紫漬。
  - `a03w_tick_sound`（每跳傷害）→ `NS_gen_a03w_sting`：小綠煙、幾隻蟲竄出。
  - `a03e_spider_model`（蜘蛛化型）→ `NS_gen_a03e_spider`：身體 mesh 取樣的紫霧、腳下淡色蛛網。
  - `a03e_model_nian_creep`／`a03e_model_a03`（變身／變回）→ `NS_gen_a03e_to_spider`／`NS_gen_a03e_from_spider`：紫煙爆開、蛛網環、蟲散開。
  - `a03r_poison_viper`（蠱惑術中毒）→ `NS_gen_a03r_venom`：綠泡、淡綠腳漬。
  - `a03t_swarm`（蟲嗜群列）→ `NS_gen_a03t_swarm`：起始半徑 300 寬的蟲雲、紫霧、綠光點。
  - `a03t_swarm_hit_sound`（蟲群穿過）→ `NS_gen_a03t_devour`：蟲爬滿全身、綠爆、紫漬。
- 蟲是 `shade` 半透明暗點；第一版太小（9 cm）看不到，放大到 16（蟲雲 30）。
- 第一次實機被擋：FlowHMR 把兒島新內容放進 live 後，影子專案的 bridge content hash 過期；重新同步影子後重錄。
- 實機（`target/fxgen/b47b/ishikawa_kazumasa`）：11 個 cue 全部實機確認。驗收圖 `ingame_b47_ishikawa.jpg`。
- 蜘蛛化時身上的粉紅泡泡不是這批的 cue（共用狀態外觀），未動。

## 第 48 批：竹中重治專屬特效（水式神、冰道、霜盾、吹雪）

- 新檔 `scripts/fx_gen/effects_takenaka.lua`；registry 換掉 12 列通用對應：
  - `a04w_ambient`（水式神本體）→ `NS_gen_a04w_spirit`：繞身水滴、藍光、腳下漣漪。
  - `a04w_wing_sound`（召喚）→ `NS_gen_a04w_summon`：水花環、噴起的水滴、藍閃光。
  - `a04w_owner_spell_hint`（式神在場時竹中身上）→ `NS_gen_a04w_seal`：腳下水印閃一下（一次性，免得循環沒有結束點）。
  - `a04e_ice_path`（凍結術）→ `NS_gen_a04e_ice_path`：腳下冰爆、冰刺、寒霧，不分方向（見下）。
  - `a04e_frozen`（被凍住）→ 共用阿松的 `NS_gen_a34w_ice_block`。實機有播出（不像阿松的被合成成共用 stun）。
  - `a04r_shield_glow`（霜之庇護）→ `NS_gen_a04r_frost_shield`：身體 mesh 取樣的冰光、繞身冰晶。
  - `a04r_crystal_nova`（霜盾碎裂，半徑 435）→ `NS_gen_a04r_crystal_nova`：冰片炸開、霜環到實際邊界、白閃、寒霧。
  - `a04d_frost_glow`（霜雀緩速）→ `NS_gen_a04d_chill`；`a04t_frost_status`（吹雪緩速）→ `NS_gen_a04t_snowed`。
  - `a04t_wind`（吹雪施放）→ `NS_gen_a04t_call`；`a04t_snow_field`（吹雪開場，半徑 835）→ `NS_gen_a04t_snow_field`；`a04t_explosion`（每 0.7 秒一跳）→ `NS_gen_a04t_gust`：全場旋轉雪痕、邊界淡環、雪花、寒霧。原本錯接到伊達的火焰命中。
  - 吹雪場地不做循環：開場 1.4 秒，之後由每跳的 gust 撐住；引導被打斷時就不會殘留假範圍。
- 冰道方向問題（未修，屬 omfue C++）：沒有目標點的 cue（`at = "caster"`，沒有 `to`），`OmUnitActor.cpp` 用 `Owner->GetActorRotation()` 當方向，跟角色實際面向不一致；第一次錄影冰道往目標反方向延伸。有 `to` 的（玉子爆裂箭）或攻擊事件裡的（伊達種子島）方向正確。所以冰道改成不分方向。要畫成真的冰道，得讓 runtime 給這類 cue 正確的面向，或在 package 給 cue 加 `to = "point"`（lua_data，走 land_to_live）。
- `a04r_crystal_nova` 這次霜盾沒被打破，只有預覽確認；`a04r_pick_sound` 維持沒有畫面。
- 實機（`target/fxgen/b48b/takenaka_shigeharu`，live 執行檔）：13 個 cue 實機確認。驗收圖 `ingame_b48_takenaka.jpg`。

## 第 49 批：酒井忠次專屬特效（血紅、三河金、反擊烈焰、假死、誓伐）

- 新檔 `scripts/fx_gen/effects_sakai.lua`；registry 換掉 5 列通用對應，另外給原本沒有畫面的 `a05w_crit_sound` 加上畫面（觀看者不變）：
  - `a05w_red_aura`（強悍之力）→ `NS_gen_a05w_might`：身體 mesh 取樣的紅光、紅痕上升。
  - `a05w_crit_sound`（強悍之力每次命中）→ `NS_gen_a05w_blow`：紅色爆點、火花、地面環。
  - `a05e_strafe_glow`（三河之勇）→ `NS_gen_a05e_courage`：金色腳環、上升的金盾光。
  - `a05r_flames`（反擊態勢，半徑 400）→ `NS_gen_a05r_counter`：噴出的火焰、火環到實際邊界、邊界環、閃光、火星。原本錯接到伊達的火焰命中。
  - `a05d_die_gesture`（假死）→ `NS_gen_a05d_feign`：身體 mesh 取樣的淡白魂煙、淡色腳環。
  - `a05t_aura`（誓伐：敵方標記與自身免傷共用）→ `NS_gen_a05t_oath`：紅色誓環與脈衝、淡紅光柱、光點；兩端一樣，看得出是一對。
- 實機調整：第一次強悍之力、三河之勇、誓伐都太淡；調亮後誓伐的旋轉印記（`gen_sigil`）在草地上仍看不見，改成亮紅環加脈衝。
- 實機（`target/fxgen/b49c/sakai_tadatsugu`）：6 個 cue 全部實機確認。驗收圖 `ingame_b49_sakai.jpg`。

## 第 48 批之二：竹中冰道恢復成一條線（cue 加 `to = "point"`）

- 依巡檢決定，只改 cue 錨點：`docs/character_pipeline/packages/takenaka_shigeharu/v3.lua` 的 `a04e_ice_path` 改成 `at = "caster", to = "point"`，用 land_to_live 放回 live（codegen、cargo 通過；lua_data 裡沒有這個 cue，英雄 Rust 在 build 時由 package 生成；UE 的 cue 目錄不記錄錨點，不必重編）。技能判定、範圍不變。
- 冰道特效 `NS_gen_a04e_ice_path` 改回沿 +X 一條線，長度等於施法距離 730；cue 有 `to` 之後 runtime 會把 +X 轉向目標點。
- 實機錄了 6 次才對（b48d～b48i），卡住的原因：
  - 在實機裡，手寫的粒子位置（spawn 或 update 階段的 `Position Particles.Position = hlsl { ... }`、Box 形狀、`Emitter.Age` 推算）都沒有離開他腳下，預覽（<VFX_UE_ROOT>）卻正常。原因沒查到；`Particles.MaterialRandom` 在實機看起來也是 0。
  - 有效的做法：粒子從腳下以固定速度沿 +X 射出，用線性阻力讓它停在第 k 個位置（位移 = 速度 ÷ 阻力，`DRAG = 12`）。速度在實機是正常的。
- 待查：其他用手寫 hlsl 位置的特效在實機可能也一樣擠在原點，例如雜賀 `b01t_three_ranks` 的繞身火繩、真田、阿松落下的冰晶、`effects.lua`／`effects_roster.lua` 的繞圈特效。之後要逐一看實機，必要時改成速度做法。
- 角色面向的統一修正（omfue C++：沒有 `to` 的 cue 改用角色實際面向）先不做，只記在這裡。
- 實機（`target/fxgen/b48i/takenaka_shigeharu`，live 執行檔）：13 個 cue 實機確認，冰道從竹中腳下穿過敵人朝目標延伸。驗收圖 `ingame_b48_takenaka_ice_path.jpg`。

## 第 50 批：井伊直政專屬特效（赤備え：赤鬼、赤流星、怒焰、赤炎之怒）

- 新檔 `scripts/fx_gen/effects_ii.lua`；registry 換掉 4 列通用對應，另外給原本沒有畫面的 `a06t_cast_sound`、`a06t_hit_sound` 加上畫面（觀看者不變；赤炎之怒本身沒有狀態外觀）：
  - `a06w_red_greevil_glow`（赤鬼之力）→ `NS_gen_a06w_oni`：身體 mesh 取樣的朱紅火焰、火星上升。
  - `a06e_meteor`（赤流星）→ `NS_gen_a06e_meteor`：火焰頭、朱紅光暈、火焰尾、火星。
  - `a06e_explosion`（命中，周圍 300 一起暈眩）→ `NS_gen_a06e_impact`：閃光、焦痕、火環到實際邊界、邊界環、火焰、火星。原本錯接到伊達的火焰命中。
  - `a06d_breathe_fire`（釋放怒焰）→ `NS_gen_a06d_breath`：起始寬度 135 的火牆、朱紅光、火星。
  - `a06t_cast_sound`（赤炎之怒施放）→ `NS_gen_a06t_ignite`：繞身火柱、火環、火星。
  - `a06t_hit_sound`（赤炎之怒每次命中，在他身上）→ `NS_gen_a06t_flare`：置中的小火焰與火花（沒有目標點的 cue 不做前方偏移）。
  - `a06e_stunned_overhead` 保留共用暈眩。
- 實機（`target/fxgen/b50/ii_naomasa`，live 執行檔）：7 個 cue 全部實機確認。驗收圖 `ingame_b50_ii.jpg`。

## 第 51 批：榊原康政專屬特效（碎顱、怒嗥、剛毅大將）

- 新檔 `scripts/fx_gen/effects_sakakibara.lua`。他的狀態都沒有外觀 cue，所以由施放的 cue 呈現：
  - `a08w_impact_sound`（碎顱打擊命中，原本沒畫面）→ `NS_gen_a08w_crush`：鋼白衝擊星、腳下裂痕、火花、衝擊環。
  - `a08e_roar`（檄文怒嗥，半徑 550）→ `NS_gen_a08e_roar`：三道聲波環依序滾到實際邊界、邊界環、揚塵、綠色回復光點。原本是通用的 nova_pillar。
  - `a08t_vo`（剛毅大將施放語音；這招沒有狀態外觀）→ `NS_gen_a08t_guard`：身體 mesh 取樣的銀光、鋼環、上升的鋼盾光。
- 實機（`target/fxgen/b51/sakakibara_yasumasa`，live 執行檔）：3 個 cue 全部實機確認。驗收圖 `ingame_b51_sakakibara.jpg`。

## 第 51 批之二：手寫粒子位置在實機是否有效（巡檢要求的查核）

- 第 48 批之二寫的「手寫 hlsl 位置在實機會擠在原點」說錯了，更正如下。逐一看已有的實機錄影（都是 live 或我的影子專案）：

| 特效 | 寫法 | 實機證據 | 結果 |
|---|---|---|---|
| 共用暈眩 `NS_gen_stun` 繞頭星星 | update 階段用 `Particles.UniqueID`、`Particles.Age` 算位置 | 井伊 b50 被暈的敵人 | 星星分散繞圈，正常 |
| 雜賀 `b01t_three_ranks` 火繩 | spawn 階段用 `Emitter.Age` 算繞圈角度 | b37 | 三團火分散在身邊，正常 |
| 真田 `b06t_first_warrior` 金幣 | 同上 | b38 | 金幣圍在腰間各處，正常 |
| 阿松 `a34e_iceberg` | update 階段只改高度 | b42 | 在目標身上播出，正常 |
| 共用定身 `fx_root` | spawn 階段固定角度 | 阿市 b39 | 光柱圍在敵人身邊，正常 |
| 共用連線 `chain`（世界空間，`MaterialRandom` 沿線） | spawn 階段 | 毛利 `b05w_arc`（第 2x 批驗收） | 整條電弧，正常 |
| `windrun`（小早川）、`orb`（2 個 cue） | 跟暈眩同一種寫法 | 這邊沒有實機錄影 | 判斷正常，未實際錄到 |

- 結論：手寫位置在實機一般是有效的，已交出的特效不必改。
- 竹中冰道失敗的版本有個共通點：都在 cue 加了 `to = "point"` 之後。第一版還沒加 `to` 時，位置有沿 +X 鋪開（只是方向錯）；加了 `to` 之後，手寫位置的版本都縮在腳下，只有速度做法有效。根因推測跟 runtime 處理帶 `to` 的 script cue 有關（`OmUnitActor.cpp` 這條路徑會設 `To` 並用它轉向），30 分鐘內沒查到確切原因，先記在這裡。之後帶 `to` 的 cue 一律用速度加阻力或形狀定位。

## 第 52 批：蜂須賀正勝專屬特效（樹鬼、木化、林脈、深邃節觸）

- 新檔 `scripts/fx_gen/effects_hachisuka.lua`；registry 換掉 7 列通用對應，另外給原本沒有畫面的 `a09w_grow_sound`、`a09t_ward_sound`（樹鬼、觸手破土）加上畫面：
  - `a09w_grow_sound`／`a09t_ward_sound` → `NS_gen_a09w_sprout`：綠環、根裂、木屑土塊、葉子噴出。這次實機沒送出（召喚物出生的 cue），只有預覽確認。
  - `a09w_poison_burst`（樹鬼命中毒）→ `NS_gen_a09w_spores`：小團綠孢子。原本錯接到稻姬的毒傷數字。
  - `a09e_hex`（木化術）→ `NS_gen_a09e_hex`：綠閃光、收攏的葉旋、葉子、木屑。
  - `a09e_treant_model`（木化狀態）→ `NS_gen_a09e_sapling`：腳下根環、繞身葉子、淡綠光。
  - `a09r_glow`（林脈層數）→ `NS_gen_a09r_sap`；`a09r_spring`（林脈衝擊，半徑 300）→ `NS_gen_a09r_pulse`：範圍內根紋、綠波到實際邊界、邊界環、噴出的葉子與木屑。
  - `a09t_poison_burst`（觸手命中）→ `NS_gen_a09t_venom_hit`；`a09t_poison_debuff`（觸手毒素）→ `NS_gen_a09t_venom`：紫漬、毒泡、滴落。
- `gen_crack` 是加光材質，暗褐色的樹根看不見；改成苔綠色後又太亮，最後用低亮度苔綠紋路。
- 實機（`target/fxgen/b52b/hachisuka_masakatsu`，live 執行檔）：7 個 cue 實機確認，2 個破土 cue 只有預覽確認。驗收圖 `ingame_b52_hachisuka.jpg`。

## 第 53 批：平手政秀專屬特效（瞬返之術、相移、荒殺陣、移形換位、震盪）

- 新檔 `scripts/fx_gen/effects_hirate.lua`；registry 換掉 8 列通用對應（`a10t_move_slow` 留共用緩速）：
  - `a10d_blink_start`／`a10d_blink_end` → `NS_gen_a10d_blink_out`／`NS_gen_a10d_blink_in`：靛紫漩渦收攏或展開、紫閃光、光點吸入或噴出。
  - `a10w_freeze_animation`（相移施放）→ `NS_gen_a10w_phase_cast`：金閃光、收攏的金色法陣、金星。
  - `a10w_gold_statue`（相移狀態：暈眩、無敵）→ `NS_gen_a10w_statue`：取樣骨架網格的金色光澤、腳下金環、金星，循環。
  - `a10e_sword_wave`（荒殺陣劍波）→ `NS_gen_a10e_sword_wave`：鋼金新月光、短拖尾，循環、精簡。
  - `a10e_hit_burst`（劍波炸開，範圍 200）→ `NS_gen_a10e_hit_burst`：十字斬光、到實際範圍邊界的衝擊環、火花。
  - `a10r_fade_bolt`（移形換位，帶 `to`）→ `NS_gen_a10r_swap`：只在施法者身上畫空間摺疊，不寫手寫位置（見第 48 批之二）。
  - `a10t_quake_particles`（震盪每跳，範圍 500）→ `NS_gen_a10t_quake`：範圍內閃爍的琥珀裂紋、到實際邊界的淡波、邊界環、揚塵；引導期間會重複播，所以保持精簡。
- 實機（`target/fxgen/b53/hirate_masahide`，live 執行檔）：8 個 cue 都有出現；瞬返的漩渦在實機偏淡，但看得出來。`fx_overlap_check` 指出相移施放、共用暈眩與金像狀態同色（同一個目標、同一時間），屬預期。驗收圖 `ingame_b53_hirate.jpg`。

## 第 54 批：齋藤道三專屬特效（漩渦、陰邪凝視、邪妖萬化）

- 新檔 `scripts/fx_gen/effects_saito.lua`；registry 換掉 6 列通用對應，另外給原本沒有畫面的 `a11e_fatal_bonds_sound`（凝視命中）加上畫面。配色是毒綠加暮紫：
  - `a11w_vortex`（漩渦，範圍 500，每秒一跳、共五跳、會疊加）→ `NS_gen_a11w_vortex`：每跳 1.1 秒，紫綠雙層漩渦填滿範圍、邊界環、往內吸的光點。漩渦貼圖外圈是淡出的，所以貼圖放到邊界的 1.5 倍才填滿。
  - `a11e_rope`（凝視施放，帶 `to`）→ `NS_gen_a11e_gaze`：只在施法者身上畫頭部紫閃光、綠星、腳下暮紫環。
  - `a11e_fatal_bonds_sound` → `NS_gen_a11e_bind`：收攏的綠環、紫閃光、滴落。
  - `a11e_rope_flames`（凝視狀態）→ `NS_gen_a11e_spellbound`：腳下綠轉紫的鬼火、暮紫環，循環。
  - `a11t3`（邪妖萬化光環，範圍 1000）→ `NS_gen_a11t_aura`：腳下暮紫霧、上升綠光點、實際邊界的淡環，循環、精簡。
  - `a11t2`（光環緩速）→ `NS_gen_a11t_venom`：小毒環與滴落，循環、精簡；`a11t5b`（光環每跳打擊）→ `NS_gen_a11t_bite`：綠色十字咬痕、暮紫煙。
- 實機（`target/fxgen/b54/saito_dosan`，live 執行檔）：7 個 cue 都實機確認，沒有撞色。五跳疊起來的漩渦很醒目，但範圍正確。施放大招時的大紫色六芒星是共用的 `spell_hint_self`（已記錄的既有項目），會蓋住光環本身。驗收圖 `ingame_b54_saito.jpg`。

## 第 55 批：大谷吉繼專屬特效（智芒乍現、奇計、玄能通貫、為智畏服、玄滅箭、玄能附體）

- 新檔 `scripts/fx_gen/effects_otani.lua`；registry 換掉 15 列通用對應（語音 cue `a12w_vo`、`a12r_vo`、`a12f_arc_sound` 保留共用小光點）。配色是玄青加銀白，回血綠、回魔藍：
  - `a12w_glow`（智芒乍現，範圍 500 推開）→ `NS_gen_a12w_flash`、`a12r_burst`（為智畏服，範圍 400）→ `NS_gen_a12r_awe`、`a12w_hide_ring`（遠距版，範圍 500 拉近）→ `NS_gen_a12w_pull`：銀閃光、轉動的玄青法陣、到實際邊界的衝擊環（拉近版是從邊界收攏）、光點。
  - `a12w_burst`、`a12f_hit`（帶 `to`，只畫在命中單位上）、`a12f_streak`（帶 `to`，只畫在施法者上）、`a12d_stack`、`a12e_heal_number`、`a12e_mana_number` → 各自的小閃光加光點，保持精簡。
  - `a12d_ready`（奇計滿層）→ `NS_gen_a12d_ready`：頭頂玄青光環、銀星、腳下環、上升光點。
  - `a12e_vo`（玄能通貫施放，附體時的玄能力場也用這個 cue）→ `NS_gen_a12e_cast`：收攏的腳下環、上升光條、銀閃光。
  - `a12r_vortex`（為智畏服緩速）→ `NS_gen_a12r_daze`：腳下小漩渦、頭頂微光，循環、精簡。
  - `a12f_arrow`（玄滅箭飛行）→ `NS_gen_a12f_arrow`：玄青光彈、銀芯、世界空間拖尾，循環。
  - `a12t_cast`（玄能附體施放）→ `NS_gen_a12t_cast`：光柱、法陣、衝擊環、上升光點；`a12t_aura`（附體狀態）→ `NS_gen_a12t_aura`：繞身上升光點、淡環、銀星，循環。
- 實機（`target/fxgen/b55/otani_yoshitsugu`，live 執行檔）：17 個 cue 實機確認，`a12e_mana_number`（強化版才會回魔）這次沒觸發，只有預覽確認。`fx_overlap_check` 指出奇計與箭、奇計與遠距智芒同色，這是同一位英雄同色系，屬預期。大招時的大紫色箭頭是共用的 `spell_hint_self`（已記錄的既有項目）。驗收圖 `ingame_b55_otani.jpg`。

## 第 56 批：前田利家專屬特效（衝擊槍、神現一擊、疊擊槍術、狂怒．槍之又左）

- 新檔 `scripts/fx_gen/effects_maeda.lua`；registry 換掉 8 列通用對應（`a14w_move_slow` 留共用緩速，`a14t_title` 留共用小光點）。配色是朱紅加金，大招是白金雷光：
  - `a14w_spear_cast`（衝擊槍，帶 `to`，只畫在施法者上）→ `NS_gen_a14w_thrust`：朱紅閃光、金星、火花、短環。
  - `a14w_impact`（擊飛落地，範圍 350）→ `NS_gen_a14w_impact`：朱紅地裂、到實際邊界的衝擊環、邊界環、碎屑。
  - `a14e_hit`（神現一擊命中，帶 `to`，只畫在目標上）→ `NS_gen_a14e_hit`：金色十字斬光、白星、火花。
  - `a14e_blink_sparkles`／`a14e_arrive` → `NS_gen_a14e_vanish`／`NS_gen_a14e_arrive`：金閃光、收攏或展開的環、金星。
  - `a14r_stack_hit`（每次普攻命中）→ `NS_gen_a14r_stack`：很小的朱紅閃光和火花。
  - `a14t_vo`（狂怒施放）→ `NS_gen_a14t_cast`：0.5 秒閃爍的雷柱、白金閃光、朱紅環、火花；`a14t_lightning`（狂怒狀態）→ `NS_gen_a14t_fury`：繞身閃爍的短雷、腳下朱紅光暈、火花，循環。第一版每秒 6 道雷太少，改成每秒 14 道。
- 實機（`target/fxgen/b56/maeda_toshiie`，live 執行檔）：8 個 cue 都實機確認。`fx_overlap_check` 指出神現一擊與共用暈眩同色（同一目標同時出現），屬預期。驗收圖 `ingame_b56_maeda.jpg`。

## 第 57 批：寧寧專屬特效（迷蹤步、月擊、影風車、影月攻勢）

- 新檔 `scripts/fx_gen/effects_nene.lua`；registry 換掉 8 列通用對應（`a15w_seal` 竭印沉默留共用沉默，維持一看就懂的慣例）。配色是淡月藍加影靛：
  - `a15d_vendetta_start`（迷蹤步狀態）→ `NS_gen_a15d_shadow`：腳下飄散的靛色煙、淡月光點，循環、精簡。只換外觀，可見性仍照原本的狀態規則。
  - `a15d_vendetta_crit`（迷蹤步出手，帶 `to`，只畫在她身上）→ `NS_gen_a15d_ambush`：月色新月斬、靛閃光、火花。
  - `a15e_moonfall`（月擊每 0.1 秒落下一道，半徑 180）→ `NS_gen_a15e_moonbeam`：落下的淡月光柱、到實際 180 邊界的環、地面光暈，很精簡。光柱貼圖很窄，寬度放到 240 cm 才看得出來。
  - `a15r_glaive`（影風車彈跳飛鏢）與 `a15t_split_arrow`（影月攻勢分裂飛鏢）共用 `NS_gen_a15r_shuriken`：旋轉的月鋼星、靛色世界空間拖尾，循環。
  - `a15t_split_hit_sound` → `NS_gen_a15t_hit`；`a15t_lifesteal` → `NS_gen_a15t_drain`：小閃光，精簡。
  - `a15t_glow`（影月攻勢狀態）→ `NS_gen_a15t_moon`：頭上的淡新月、往下飄的月光點、靛色淡環，循環。
- 實機（`target/fxgen/b57/nene`，live 執行檔）：9 個有畫面的 cue 都實機確認，沒有撞色。飛鏢本身在錄影裡很小，但命中次數正常。驗收圖 `ingame_b57_nene.jpg`。

## 第 58 批：鳥居元忠專屬特效（血腥之攫、血魄連結、闇血敕令）

- 新檔 `scripts/fx_gen/effects_torii.lua`；registry 換掉 5 列通用對應，另外給原本沒有畫面的 `a16w_hit_sound`（攫取命中）、`a16t_split_earth_sound`（血魂爆發）加上畫面。配色是血紅加骨白：
  - `a16w_glow`（血腥之攫，自身強化與目標削弱共用這個 cue）→ `NS_gen_a16w_blood`：腳下翻湧的血霧、上升血光點，循環。
  - `a16w_hit_sound` → `NS_gen_a16w_grasp`：血色爪痕、骨白閃光、血滴。
  - `a16e_vo`（血魄連結施放）→ `NS_gen_a16e_cast`；`a16e_status_effect`（血魄之護）→ `NS_gen_a16e_ward`：繞身血色盾光、腳下血環，循環；`a16e_link_aura`（被連結的敵人）→ `NS_gen_a16e_link`：腳下血色法陣、上升血滴，循環。
  - `a16t_crack_buildup`（闇血敕令蓄力 1.26 秒，帶 `to`，只畫在施放原點）→ `NS_gen_a16t_buildup`：收緊的血色漩渦、往內吸的血光點、擴大的地裂。
  - `a16t_split_earth_sound`（七次血魂爆發，每次半徑 300）→ `NS_gen_a16t_burst`：血色爆閃、到實際 300 邊界的衝擊環、地裂、噴起的血、骨白魂光；連續七次，所以保持精簡。
- 第一次錄影（b58）血霧和連結法陣在草地上太淡，加亮後重錄（b58b）。
- 實機（`target/fxgen/b58b/torii_mototada`，live 執行檔）：7 個 cue 都實機確認，沒有撞色。驗收圖 `ingame_b58_torii.jpg`。

## 第 59 批：佐佐成政專屬特效（爆烈彈、疾射、大筒）

- 新檔 `scripts/fx_gen/effects_sassa.lua`；registry 換掉 4 列通用對應，另外給原本沒有畫面的 `a17e_cast_sound`（疾射施放）加上畫面；要害射擊的暈眩留共用暈眩。配色是火藥琥珀、火橘加灰色硝煙：
  - `a17w_launch`（爆烈彈發射）→ `NS_gen_a17w_launch`：槍口火光、琥珀星、火花、硝煙。
  - `a17w_shrapnel_field`（彈片區，範圍 450、10 秒，cue 帶 duration）→ `NS_gen_a17w_field`：整個範圍閃爍的火星、跳起的彈片、低矮硝煙、實際邊界的淡火環，循環。第一版火星太稀太小，改成每秒 45 顆、60 cm。
  - `a17e_cast_sound` → `NS_gen_a17e_cast`：彈開的琥珀環、火花、小團硝煙。
  - `a17t_cannon_glow`（大筒開啟）→ `NS_gen_a17t_cannon`：槍口高度的悶燒光、火星、慢慢上升的硝煙，循環、精簡。
  - `a17t_explosion`（大筒每次普攻在目標炸開，範圍 350～400，畫最小的 350）→ `NS_gen_a17t_blast`：火光、火球、到 350 邊界的火環、碎屑、硝煙，精簡。
- 實機（`target/fxgen/b59/sassa_narimasa`，live 執行檔）：5 個 cue 都實機確認，沒有撞色。驗收圖 `ingame_b59_sassa.jpg`。

## 第 60 批：稻葉一鐵專屬特效（執念壓迫、頑強戰法、無理矢理）

- 新檔 `scripts/fx_gen/effects_inaba.lua`；registry 換掉 3 列通用對應，另外給原本沒有畫面的 `a18r_crit_gesture`（頑強戰法暴擊）加上畫面；打壓與無理矢理的暈眩留共用暈眩。配色是鐵灰藍加餘燼橘，吸血用血紅：
  - `a18w_link`（執念壓迫，每命中一個敵人一次，帶 `to`，只畫在敵人身上）→ `NS_gen_a18w_drain`：收攏的血紅壓迫環、暗紅閃光、上升的生命光點，精簡。
  - `a18r_crit_gesture` → `NS_gen_a18r_crit`：武器高度的鋼星、餘燼閃光、火花。
  - `a18r_shield_glow`（魔法護盾）→ `NS_gen_a18r_shield`：繞身鋼盾光、鐵色環，循環、精簡。
  - `a18t_wave`（無理矢理，範圍 1000 全暈）→ `NS_gen_a18t_wave`：兩道到實際 1000 邊界的鐵色與餘燼衝擊波、邊界環、餘燼閃光、腳下地裂、甩出的塵土。
- 實機（`target/fxgen/b60/inaba_ittetsu`，live 執行檔）：4 個 cue 都實機確認，沒有撞色；執念壓迫的命中只有 0.3 秒，抽樣的格子裡不明顯，報告裡有計到。驗收圖 `ingame_b60_inaba.jpg`。

## 第 61 批：黑田孝高專屬特效（鬼謀．火攻、連環火、籠城之火）

- 新檔 `scripts/fx_gen/effects_kuroda.lua`；registry 換掉 5 列通用對應。被動火焰返響在 package 裡沒有 cue，這次沒有畫面（要加得改 lua_data，不在這批範圍）。配色是火橘、赤紅加暗煙：
  - `a19w_fire_field`（火攻，範圍 450：兩次爆炸相隔 1 秒，之後餘火）→ `NS_gen_a19w_field`：兩次爆閃與到實際邊界的火環、整個範圍 2.6 秒的火舌、暗煙、邊界環。
  - `a19w_burn_glow`（餘火）與 `a19e_burn_glow`（連環火）共用 `NS_gen_a19_burn`：腳下的小火舌和火星，循環、精簡。
  - `a19e_fire_bolt`（連環火飛行）→ `NS_gen_a19e_bolt`：火球、火焰芯、火星拖尾，循環。
  - `a19t_fire_walls`（籠城之火，正前方與左右 30 度三道火牆延伸約 2900，13 秒，帶 `to`）→ `NS_gen_a19t_walls`：每道 5 個燃燒點，用固定速度加線性阻力放到各自的距離，循環。
- 籠城之火試了三種寫法：
  1. 每道 9 個燃燒點，每點火焰加地面光共 54 個 emitter：建置要 10 分鐘、資產 11 MB，太重，停掉。
  2. 每道 1 個 emitter，在 hlsl 裡用 `MaterialRandom` 算速度：預覽正常，但實機全部擠在原點，變成一大團火蓋住人物（`ingame_b61_kuroda_walls_hlsl_collapsed.jpg`）。**帶 `to` 的 cue 裡，hlsl 算出來的速度也跟手寫位置一樣無效，只有固定的速度常數有效**，補充第 48 批之二的結論。
  3. 每道 5 個固定速度的燃燒點，每點散開約 360 cm，共 15 個 emitter：建置 1 分鐘、3.4 MB，實機三道火牆朝目標方向延伸（`ingame_b61_kuroda_walls.jpg`）。採用這版。
- 實機（`target/fxgen/b61b/kuroda_yoshitaka`，live 執行檔）：5 個 cue 都實機確認，沒有撞色。驗收圖 `ingame_b61_kuroda.jpg`。

## 第 62 批：九鬼嘉隆專屬特效（海賊領域、水體爆破、海賊長靴、海賊大名．參上）

- 新檔 `scripts/fx_gen/effects_kuki.lua`；registry 換掉 5 列通用對應（`a20e_move_slow` 留共用緩速）。配色是海青、深藍加白色浪花：
  - `a20w_waters`（海域旗，範圍 700 的光環，存在到被摧毀）→ `NS_gen_a20w_waters`：整個範圍的淡海青光、漣漪、浪花星點、實際邊界環，循環、精簡。第一版邊界環的生成率太低沒出現、漣漪太淡，已調整。
  - `a20w_vendetta_start`（他在海域裡穿過單位）→ `NS_gen_a20w_wet`：身上滴水、腳下小漣漪，循環、精簡。
  - `a20e_burst`（水體爆破，範圍 700）→ `NS_gen_a20e_burst`：水柱、兩道到實際邊界的波環、邊界環、甩出的水滴、浪花煙。
  - `a20r_wave`（海賊長靴的浪）→ `NS_gen_a20r_wave`：浪花新月、海青浪身、世界空間水花，循環、精簡。
  - `a20t_tidehunter_model`（海賊大名狀態）→ `NS_gen_a20t_daimyo`：腳下深藍水漩、浪花環、上升水光點，循環。
- 第一次錄影（b62）在 05:29 被外部終止（session 重啟），跟特效無關；重錄為 b62b。
- 實機（`target/fxgen/b62b/kuki_yoshitaka`，live 執行檔）：6 個 cue 都實機確認，沒有撞色。驗收圖 `ingame_b62_kuki.jpg`。

## 第 63 批：瑞龍院日秀專屬特效（竊魔、半刃擊、能量壓迫、珍珠圓盤、偽情報）

- 新檔 `scripts/fx_gen/effects_zuiryuin.lua`；registry 換掉 7 列通用對應（珍珠圓盤施放時的暈眩留共用暈眩）。配色是珍珠白加蓮粉，竊魔與能量壓迫用法力藍，偽情報用暮紫：
  - `a21d_mana_burn_number`（竊魔）→ `NS_gen_a21d_steal`：藍閃光、收攏的環、上升的藍光點。
  - `a21w_attack_projectile`（半刃擊開啟）→ `NS_gen_a21w_half_blade`：手部高度的蓮粉光、珍珠星點，循環、精簡。
  - `a21e_burst`（能量壓迫，範圍 350）→ `NS_gen_a21e_press`：壓向目標的藍環，接著爆閃、到實際 350 邊界的衝擊環、法力碎片。
  - `a21r_pearl`（圓盤射出的珍珠）→ `NS_gen_a21r_pearl`：珍珠光、蓮粉光暈、短拖尾，循環、精簡；`a21r_natures_attendants`（圓盤回血光環）→ `NS_gen_a21r_regen`：上升的蓮粉星點、淡粉環，循環。
  - `a21t_overhead`（被偽情報欺騙的敵人）→ `NS_gen_a21t_deceived`：頭上轉動的暮紫漩渦、往下飄的紫光點，循環；`a21t_sad_bone`（偽情報施放）→ `NS_gen_a21t_cast`：紫煙、珍珠閃光、紫星。
- 實機（`target/fxgen/b63/zuiryuin_nisshu`，live 執行檔）：7 個 cue 都實機確認，沒有撞色。驗收圖 `ingame_b63_zuiryuin.jpg`。

## 第 64 批：仙石秀久專屬特效（旋焰斬、焰心鼓動、沸血靈光、折磨）

- 新檔 `scripts/fx_gen/effects_sengoku.lua`；registry 換掉 5 列通用對應，另外給原本沒有畫面的 `a22w_impact_sound`（旋焰斬每跳命中）加上畫面。配色是深紅心火加金，跟黑田的橘火區分：
  - `a22w_blade_fury`（旋焰斬，範圍 335、4 秒）→ `NS_gen_a22w_whirl`：快速轉動的紅金漩渦、沿實際邊界旋轉甩出的火舌、邊界環、甩出的火星，循環。第一版火舌太稀，改成每秒 40 道。
  - `a22w_impact_sound` → `NS_gen_a22w_cut`：小紅金斬光、火花，精簡。
  - `a22e_bolt`（焰心鼓動飛彈）→ `NS_gen_a22e_bolt`：紅色火光、金星芯、火星拖尾，循環。
  - `a22e_burning`（焰心鼓動緩速）與 `a22r_glow`（沸血靈光減攻，常常很多單位同時有）共用 `NS_gen_a22_smoulder`：腳下少量上升火星、暗紅環，循環、很精簡。
  - `a22t_fire`（折磨）→ `NS_gen_a22t_torment`：附在身上的暗紅火舌、腳下紅金烙印法陣、火星，循環。
- 實機（`target/fxgen/b64/sengoku_hidehisa`，live 執行檔）：6 個 cue 都實機確認，沒有撞色。驗收圖 `ingame_b64_sengoku.jpg`。
- 動作對不上（已轉告 B）：旋焰斬的 4 秒期間角色只是伸手站著，沒有旋轉動作，特效在轉但人沒轉。

## 第 65 批：宇喜多秀家專屬特效（惡血咒、靈魂鎖縛、墜火、黃泉之焰）

- 新檔 `scripts/fx_gen/effects_ukita.lua`；registry 換掉 9 列通用對應（惡血咒的暈眩留共用暈眩）。配色：惡血咒與鎖縛用血紫紅，墜火用青綠鬼火，黃泉之焰用淡冥界藍白：
  - `a23w_inject`（惡血咒注入）→ `NS_gen_a23w_inject`；`a23w_burst`（2 秒後爆發，範圍 300）→ `NS_gen_a23w_burst`：血紫閃光、詛咒法陣、到實際 300 邊界的衝擊環、噴起的血。
  - `a23e_chain`（被鎖縛的敵人）→ `NS_gen_a23e_chain`：腰間與腳下的血紫枷環、鎖鏈星點，循環；`a23e_ward`（結界，在施放位置）→ `NS_gen_a23e_ward`：轉動的血紫法陣、柔光、上升光點，循環；`a23e_chain_break`（鎖縛被驅散）→ `NS_gen_a23e_break`：閃光與飛散的鎖鏈碎片。
  - `a23r_meteor_rain`（墜火每一波，範圍 350）→ `NS_gen_a23r_meteors`：6 道從 600 cm 落下的鬼火光條、到 350 邊界的環、範圍內的鬼火舌，精簡；`a23r_burn_fx`（墜火燃燒）→ `NS_gen_a23r_burn`：腳下小鬼火，循環。
  - `a23t_cast`（黃泉之焰施放）→ `NS_gen_a23t_cast`：淡冥界光柱、環、上升火舌；`a23t_burn_fx`（黃泉之焰狀態）→ `NS_gen_a23t_yomi`：包住身體的淡冥界火、腳下暗紫霧、光點，循環。
- 實機（`target/fxgen/b65/ukita_hideie`，live 執行檔）：9 個 cue 都實機確認，沒有撞色；鎖縛在目標身上的枷環比較淡。驗收圖 `ingame_b65_ukita.jpg`。

## 第 66 批：佐久間盛政專屬特效（血盾集陣、屠戮彈、血之突進、血之共鳴、浴血侵攻）

- 新檔 `scripts/fx_gen/effects_sakuma.lua`；registry 換掉 11 列通用對應（屠戮彈緩速留共用緩速，暈眩留共用暈眩）。配色是猩紅、黑紅加熱橘邊，跟鳥居元忠的暗血紅與骨白區分：
  - `a24d_shield_glow`（血盾每增加一次送一次）→ `NS_gen_a24d_shield`：一次性 0.9 秒的猩紅盾光與環。
  - `a24_blood_spray`（每次以血為代價施法）→ `NS_gen_a24_blood_spray`：噴出的血滴、暗色小煙。
  - `a24w_cast`／`a24w_blood_shot`／`a24w_impact`（屠戮彈發射、飛行、命中範圍 300）→ 槍口猩紅閃光與黑紅煙、猩紅彈與血拖尾（循環）、到 300 邊界的血爆。
  - `a24e_blade_glow`（血之突進前搖，刀上）→ `NS_gen_a24e_blade`；`a24e_cast`（突進命中）→ `NS_gen_a24e_strike`：猩紅十字斬、環、血滴。
  - `a24r_cast`／`a24r_aura`（血之共鳴施放與加速狀態）→ 兩道猩紅脈衝環與上升血條／繞身上升猩紅光條（循環、精簡）。
  - `a24t_slam`（浴血侵攻，範圍 500 暈眩）→ `NS_gen_a24t_slam`：到 500 邊界的血爆；`a24t_aura`（浴血 17 秒）→ `NS_gen_a24t_aura`：腳下黑紅霧、猩紅火舌、光點，循環。
- **規則：script cue 的 loop 系統不會去重**。`OmUnitActor.cpp` 230 行附近，每次送出 script cue 都開一個新實例，loop 的實例沒有 duration 時會持續 20 秒。血盾第一版做成 loop，一局送 33 次，盾光一層層疊上去（b66）。改成一次性閃光後重錄（b66b）。之後同一個 cue 會被反覆送出、又沒有 duration 的，一律做成一次性。
- 實機（`target/fxgen/b66b/sakuma_morimasa`，live 執行檔）：12 個 cue 都實機確認。`fx_overlap_check` 指出血盾和他自己其他技能同色，屬同一位英雄同色系，預期內。驗收圖 `ingame_b66_sakuma.jpg`。

## 第 67 批：織田信長專屬特效（導雷、厄災之棘、壓切、深紅障壁、天下布武）

- 新檔 `scripts/fx_gen/effects_nobunaga.lua`；registry 換掉 10 列通用對應（`a25d_message` 是全場訊息、沒有位置，留共用；厄災之棘的暈眩留共用暈眩）。配色是魔王的深紅與黑，雷用紫白，天下布武用金：
  - `a25w_cast`／`a25w_bolt`／`a25w_hit`（導雷施放、飛行、命中）→ 手邊紫光與短雷、紫色雷球與閃爍雷枝與拖尾（循環）、從天而降的雷擊。
  - `a25e_spikes`（厄災之棘，範圍 265～385，畫最小的 265）→ `NS_gen_a25e_thorns`：範圍內刺出的深紅尖刺、地裂、到邊界的環、暗色塵土。
  - `a25r_crit_sound`（壓切暴擊）→ `NS_gen_a25r_crit`：深紅十字斬、淡星、火花。
  - `a25t_model_scale`（深紅障壁施放）→ `NS_gen_a25t_cast`：深紅光柱、環、上升光點（一次性）；`a25t_victory_spin`（障壁狀態）→ `NS_gen_a25t_barrier`：繞身深紅盾光，循環；`a25t_tornado`（跟著他 7 秒、範圍 500）→ `NS_gen_a25t_tornado`：深紅漩渦、沿 500 邊界旋轉的光條、邊界環、暗塵，循環。
  - `a25t_small_tornado`（飄出去的小旋風，帶 `to`，7 秒走 350）→ `NS_gen_a25t_small_tornado`：所有粒子一次生成，用固定 +X 速度 64 cm/s 一起飄。地面朝向的漩渦在預覽裡不跟著動，拿掉只留朝鏡頭的漏斗。
  - `a25d_press_cast`（天下布武）→ `NS_gen_a25d_tenka`：金閃光、金與深紅兩道環、上升金光點。
- 實機（`target/fxgen/b67/oda_nobunaga`，live 執行檔）：11 個有畫面的 cue 都實機確認，沒有撞色。導雷的施放閃光原本 160 cm、在頭部高度，實機蓋住整顆頭（`ingame_b67_nobunaga_q.jpg`），錄影後縮成 100 cm、調暗，這個改動只有預覽確認。驗收圖 `ingame_b67_nobunaga.jpg`。

## 第 68 批：濃姬專屬特效（連銃、火藥踢擊、二丁銃、灼熱爆裂投擲）

- 新檔 `scripts/fx_gen/effects_nohime.lua`；registry 換掉 10 列通用對應（`a26t_voice` 留共用小光點，暈眩留共用暈眩）。配色是火藥爆炸的熱粉橘、蝮紫火花、灰紫硝煙，跟佐佐成政的琥珀區分：
  - `a26w_flak_sound`（連銃前搖，範圍 800）→ `NS_gen_a26w_flak`：身邊一圈槍口火光、到實際 800 邊界的淡紫環、硝煙；`a26w_hit_explosion`（每個被打中的敵人）→ `NS_gen_a26w_hit`：小火光與紫火花，精簡。
  - `a26e_rocket_sound`（火藥踢擊，範圍 300）→ `NS_gen_a26e_kick`：火光、火球、到 300 邊界的環、紫色邊界環、火花、硝煙；`a26e_smoke`（每個被踢的敵人一次，帶 `to`，只畫在她腳下）→ `NS_gen_a26e_smoke`：一團硝煙。
  - `a26r_crit_gesture`（二丁銃暴擊）→ `NS_gen_a26r_crit`：槍口紫星、火光、火花。
  - `a26t_bomb_arcana`／`a26t_small_bomb`（大炸彈與小炸彈飛行）→ 紫色炸彈光、引信火星、火星拖尾，循環；`a26t_big_explosion`／`a26t_small_explosion`（範圍都是 400）→ 大爆炸與較輕的小爆炸；`a26t_overhead_bomb`（下一次普攻射出小炸彈）→ 頭上嘶嘶作響的引信火星，循環。
- 實機（`target/fxgen/b68/nohime`，live 執行檔）：12 個 cue 都實機確認，沒有撞色。大招畫面裡的大砲道具是 B 的 `fx_layer_oozutsu_cannon`，橘色虛線環是共用的 `spell_hint`。驗收圖 `ingame_b68_nohime.jpg`。

## 第 69 批：柴田勝家專屬特效（柴田家戰旗、武者之道、暴虐之鎚、鬼柴田）

- 新檔 `scripts/fx_gen/effects_shibata.lua`；registry 換掉 4 列通用對應，另外給原本沒有畫面的 `a27r_crit_sound`（武者之道暴擊）加上畫面；暴虐之鎚的暈眩留共用暈眩。配色：戰旗用金、鎚與暴擊用厚重青銅、鬼柴田用鬼紅紫：
  - `a27ee_gold_shine`（戰旗旁友軍加攻速，常常很多單位同時有）→ `NS_gen_a27e_banner`：上升的金星點、淡金環，循環、精簡。
  - `a27r_crit_sound` → `NS_gen_a27r_cleave`：厚重青銅新月斬、地面環、火花。
  - `a27d_hammer`（暴虐之鎚飛行）→ `NS_gen_a27d_hammer`：青銅光、旋轉金新月、火花拖尾，循環；`a27d_impact`（命中暈眩）→ `NS_gen_a27d_impact`：青銅閃光、地裂、環、塵土、金火花。
  - `a27t_aura`（鬼柴田 20～28 秒）→ `NS_gen_a27t_oni`：繞身鬼紅紫火舌、腳下鬼紋法陣、火星，循環。
- 實機（`target/fxgen/b69/shibata_katsuie`，live 執行檔）：5 個 cue 都實機確認。`fx_overlap_check` 指出鎚命中和共用暈眩色相接近（18 度，同一目標同時出現），屬預期。戰旗施放時頭上的白光是共用的 `relocate_sound`。驗收圖 `ingame_b69_shibata.jpg`。

## 動作修正後重錄（B 的面向與時間軸修正，omfue c8a4bbe8、主 repo 5a402a1e）

- B 修了面向，FlowHMR 爆擊改成 0.35～1.75 秒，施法只播放出手前 0.6 秒，Sword_Attack 從 0.2 秒起播，Spell_Simple_Shoot 出手點從 0.5 秒改到 0.3 秒，命中時間都沒改。27 位已有專屬特效、動作受影響的英雄全部用 live 執行檔重錄（`target/fxgen/r1/<hero>`），結果如下：
  - FlowHMR／面向（B04、A13、B01、A07、B27、A01、C16）：爆擊與普攻的命中特效都在揮擊或刺擊到位時出現，位置正確。
  - Sword_Attack（A05、A06、A08、A09、A20、A22、A24、A25、A27）：技能與普攻特效跟舊錄影一致。
  - Spell_Simple_Shoot（A03、A04、A10、A11、A15、A16、A17、A18、A19、A21、A23）：伸手出手後約 0.2～0.3 秒目標出現命中閃光，這段是飛行時間，時機合理。
- 27 位都不需要改特效。寧寧命中時身上的粉紅光是 `a15t_lifesteal`（命中後吸血），本來就在命中時出現。井伊手上沒有武器，舊錄影也一樣。
- 錄影前 `build_ue_moba --build-only` 會跑 `dream_assets ensure`，所以錄影期間不要建置或改 `.dfs`。這次服部、德川撞到我同時建置的丹羽資產而失敗；本多一次是 300 秒錄影時限，同時建置拖慢了錄影。三位都補錄成功。
- `scripts/tests/fx_gen_test.lua` 的「規則對應 cue 數量 > 500」改成 > 300：專屬特效越多，規則對應的 cue 就越少，這個檢查只要確定規則還涵蓋大部分清單。

## 第 70 批：羽柴秀吉專屬特效（邪法、創念、縛足之沼、鳳凰召來、天火）

- 新檔 `scripts/fx_gen/effects_hideyoshi.lua`，換掉 7 列通用對應；緩速留共用。配色：術法用日金，鳳凰用橘金火，青蛙用蛙綠，沼澤用濁褐：
  - `a28w_frog_sound`（邪法，範圍 500）→ `NS_gen_a28w_hex`：金綠閃光、到 500 邊界的綠環、綠煙、金星點；`a28w_frog_model`（青蛙狀態）→ `NS_gen_a28w_frog`：腳下綠漩渦與上升泡泡，循環、精簡。
  - `a28e_wave`（創念的每一次彈跳，帶 `to`，只畫在出發點）→ `NS_gen_a28e_wave`：金閃光、環、金星點。
  - `a28r_swamp`（縛足之沼每一跳，範圍 500）→ `NS_gen_a28r_swamp`：泥泡、濁色地面光、淡邊界環，精簡。
  - `a28te_meteors`（天火每一波，範圍取最小的 700）→ `NS_gen_a28te_meteors`：落下的火條、到邊界的環、火舌。
  - `a28tw_fire_projectile`／`a28t_phoenix_death`（鳳凰火彈與鳳凰消散）→ `NS_gen_a28tw_fire`／`NS_gen_a28t_phoenix_end`。這兩個 cue 在錄影腳本裡沒有觸發，只有預覽確認。
- 實機（`target/fxgen/r1`、`target/fxgen/n1/hashiba_hideyoshi`）：第一次錄影時創念的金光在淺色地面上太淡，泥泡也偏淡；加大、加亮後重錄確認。驗收圖 `ingame_b70_hideyoshi.jpg`。

## 第 71 批：石田三成專屬特效（袖毒矢、深淵之握、衰心靈光、兀鷹群）

- 新檔 `scripts/fx_gen/effects_ishida.lua`，換掉 7 列通用對應；中毒狀態、中毒數字和靈光的緩速留共用。配色：毒矢用毒綠，鬼手、靈光、兀鷹用深淵紫：
  - `a29w_warmup`／`a29w_arrow`／`a29w_impact`（袖毒矢前搖、飛行、命中）→ 袖口聚起的綠毒霧、細綠光條與毒霧拖尾（循環）、綠色毒液濺射。
  - `a29e_overgrowth_fx`（深淵之握）→ `NS_gen_a29e_grip`：腳下深淵紋、往上抓的紫色鬼爪、紫光點，循環。
  - `a29r_enfeeble_fx`（衰心靈光，很多敵人同時有）→ `NS_gen_a29r_wither`：下沉的紫光點、淡胸口光，循環、精簡。
  - `a29t_spirit_glow`／`a29t_spirit_hit_fx`（兀鷹與兀鷹命中）→ 紫色身光、翼形新月、拖尾（循環、精簡）；三道紫爪痕。
- 實機（`target/fxgen/n1/ishida_mitsunari`）：7 個 cue 都實機確認。驗收圖 `ingame_b71_ishida.jpg`。

## 第 72 批：丹羽長秀專屬特效（狼狩之印、地之牙、火海術、紅富士）

- 新檔 `scripts/fx_gen/effects_niwa.lua`，換掉 7 列通用對應；兩個暈眩留共用。配色：狼魂用靈藍，地之牙用土褐，火海用橘紅，紅富士用熔岩色：
  - `a30w_wolf_howl`（施放）→ 藍閃光、兩道環、上升靈光；`a30w_call_bird`（被盯上的目標）→ 頭上旋轉的藍紋、腳下淡環，循環。
  - `a30e_soil_rupture`（地之牙前進）→ `NS_gen_a30e_fang`：身後竄起的岩牙（世界空間）、塵土、土色光，循環；`a30e_toss`（挑飛）→ 地裂、環、飛起的石塊與塵土。
  - `a30r_burning_ground`（火海每一跳，範圍 475，每次普攻都會產生）→ `NS_gen_a30r_fire_sea`：範圍內持續冒出的火舌、淡地面光、淡邊界環，精簡。
  - `a30t_volcano`（紅富士施放一次，引導 9～12.5 秒）→ `NS_gen_a30t_volcano`：持續 9 秒的熔岩地面光、邊界環、煙柱、噴起的熔岩火星；`a30t_eruption`（每 0.5 秒一波）→ `NS_gen_a30t_lava`：5 團落下的熔岩與落地環，精簡。
- 問題與修正：
  - 一開始岩牙用了不存在的 `gen_spike` 材質，建置失敗，改用 `gen_streak`。
  - 第一次錄影：火海的地面光是 1.6 倍邊界大小，普攻疊很多層後整個畫面都被染橘；岩牙也看不出來。地面光改成 1.2 倍並調暗，岩牙加大、加亮、加多，然後重錄（`target/fxgen/n2`）。
- 驗收圖 `ingame_b72_niwa.jpg`。

## 第 73 批：森蘭丸專屬特效（響雨、瞬步、嵐矢、五月雨）

- 新檔 `scripts/fx_gen/effects_ranmaru.lua`，換掉 8 列通用對應；緩速和暈眩留共用，五月雨的範圍提示是共用的 `spell_hint`。配色：箭用天藍，瞬步用花粉紅：
  - `a31w_arrow_rain`（響雨，範圍 700，持續 5 秒）→ `NS_gen_a31w_rain`：落下的藍箭條、地面小水環、淡邊界環，依 cue 的持續時間循環。預覽時箭太稀太細，錄影前已加密、加粗。
  - `a31e_blink_start`／`a31e_blink_end`（瞬步離開與抵達）→ 粉紅閃光、環、散開或飄落的花瓣。
  - `a31r_arrow`／`a31r_impact`（嵐矢飛行與命中）→ 長天藍光條、亮箭頭、風光點拖尾（循環）；藍閃光、環、風痕。
  - `a31t_arrow_storm`（五月雨引導，範圍 600）→ `NS_gen_a31t_storm`：天藍邊界環與上升光點，循環、精簡；`a31t_split_arrow`／`a31t_split_hit`（分裂箭，每次普攻和每一波都會射）→ 精簡的藍光條與小命中光。
- 實機（`target/fxgen/n1/mori_ranmaru`）：8 個 cue 都實機確認。驗收圖 `ingame_b73_ranmaru.jpg`。

## 第 74 批：瀧川一益專屬特效（怨靈飛翔斬、忍法．魂、幽魄刀、修羅吞世刀）

- 新檔 `scripts/fx_gen/effects_takigawa.lua`，換掉 4 列通用對應；暈眩和緩速留共用。配色是怨靈紫，刀刃邊緣用冷白：
  - `a32w_thunderclap`（兩段跳躍的落地，範圍 300）→ `NS_gen_a32w_slam`：紫閃光、地裂、到 300 邊界的環、飛起的怨靈光。
  - `a32e_siphon_beam`（魂吸，帶 `to`，只畫在施法者身上）→ `NS_gen_a32e_siphon`：被吸進身體的紫色魂光、胸口光，依 cue 的持續時間循環。
  - `a32r_void_glow`（虛空）→ `NS_gen_a32r_void`：暗紫身光、腳下虛空漩渦、上升光點，循環。
  - `a32t_sonic_wave`（刀氣，寬度從 100 擴到 500）→ `NS_gen_a32t_wave`：取中間寬度約 770 cm 的紫色新月、白色刃緣、身後撕下的怨靈光，循環。
- 實機（`target/fxgen/n1/takigawa_kazumasu`）：4 個 cue 都實機確認，魂吸畫在施法者身上，沒有塌回腳下。驗收圖 `ingame_b74_takigawa.jpg`。

## 第 75 批：本多正信專屬特效（鬼軀之步、傷害加深）

- 新檔 `scripts/fx_gen/effects_masanobu.lua`，換掉 2 列通用對應。黑暗召喚與腐化靈光沒有可見的 cue：
  - `a33e_ghost_glow` → `NS_gen_a33e_ghost`：暗紫身光、世界空間的鬼影拖尾、腳下淡漩渦，循環。
  - `a33t_mark_glow` → `NS_gen_a33t_mark`：頭上旋轉的冷藍紋章、腳下藍環，循環。
- 實機（`target/fxgen/n1/honda_masanobu`）：2 個 cue 都實機確認。驗收圖 `ingame_b75_masanobu.jpg`（放大圖）。

## 第 76 批：島左近專屬特效（焰襲、熾焰封魔、焦灼之火）

- 新檔 `scripts/fx_gen/effects_sakon.lua`，換掉 3 列通用對應；封魔留共用沉默，暈眩留共用。配色是怒焰的橘紅，底部帶深紅：
  - `a35w_flame_path`（焰襲，帶 `to`）→ `NS_gen_a35w_path`：起點火光，加上沿 +X 用固定速度丟出的 4 團火（照黑田火牆的做法，靠 drag 停下）。
  - `a35e_blast`（範圍 500）→ `NS_gen_a35e_blaze`：火閃光、到 500 邊界的環、半徑一半處的一圈火舌、往外噴的火星。
  - `a35t_blast`（焦灼之火 5 跳，範圍 500）→ `NS_gen_a35t_pulse`：深紅火環、身邊一圈火舌、地面光，精簡。
- 實機（`target/fxgen/n1/shima_sakon`）：3 個 cue 都實機確認，焰襲的火團沿衝刺路徑排開。驗收圖 `ingame_b76_sakon.jpg`。

## 第 77 批：前野長康專屬特效（潛影術、地刺陷阱、苦楚秘釀、奪命攻擊）

- 新檔 `scripts/fx_gen/effects_maeno.lua`，換掉 4 列通用對應；地刺的緩速和奪命攻擊的暈眩留共用，隱形的地雷本身不顯示。配色：潛影用灰綠，地刺用鐵土，秘釀與奪命攻擊用血紅：
  - `a36w_windwalk` → `NS_gen_a36w_fade`：吞沒他的暗煙、灰綠風痕、淡環。
  - `a36e_explosion`（範圍 500）→ `NS_gen_a36e_spikes`：地裂、到 500 邊界的環、範圍內刺出的鐵刺、塵土。
  - `a36r_armlet_glow` → `NS_gen_a36r_brew`：血紅身光、上升紅泡泡、淡紅環，循環。
  - `a36t_blood_impact` → `NS_gen_a36t_blow`：血紅十字斬、閃光、血滴。
- 實機（`target/fxgen/n1/maeno_nagayasu`）：4 個 cue 都實機確認。驗收圖 `ingame_b77_maeno.jpg`。

## 第 78 批：風魔小太郎專屬特效（風行、靈槍、火遁、手裏劍與陷阱、四雷）

- 新檔 `scripts/fx_gen/effects_fuma.lua`，換掉 11 列通用對應。配色：隱身與伏擊用暗紫，火遁用橘紅，手裏劍與陷阱用鋼白，四雷用藍紫：
  - `b02d_windwalk` → `NS_gen_b02d_vanish`、`b02d_vendetta_start` → `NS_gen_b02d_stealth`（循環）、`b02d_vendetta_crit` → `NS_gen_b02d_ambush`。
  - `b02w_spirit_lance` → `NS_gen_b02w_haze`；`b02e_flame_trail` → `NS_gen_b02e_trail`（循環）、`b02e_flame` → `NS_gen_b02e_flame`。
  - `b02r_shuriken` → `NS_gen_b02r_shuriken`、`b02r_trap` → `NS_gen_b02r_trap`（都循環）。
  - `b02t_cast` → `NS_gen_b02t_cast`、`b02t_four_bolts` → `NS_gen_b02t_bolt`、`b02t_lightning` → `NS_gen_b02t_crackle`（循環）。
- 實機（`target/fxgen/n3/fuma_kotaro`）：所有 cue 都實機確認。驗收圖 `ingame_b78_fuma.jpg`。

## 第 79 批：齋藤朝信專屬特效（裂地、金剛、血擊、審判之鎚）

- 新檔 `scripts/fx_gen/effects_tomonobu.lua`，換掉 6 列通用對應（含原本借用的 `NS_gen_nova_shards`）。配色是金與土橘，血擊用紅：
  - `b03w_split_earth` → `NS_gen_b03w_split`；`b03e_vajra` → `NS_gen_b03e_vajra`；`b03r_blood` → `NS_gen_b03r_blow`。
  - `b03t_glow` → `NS_gen_b03t_judgment`、`b03t_hammer` → `NS_gen_b03t_hammer`（都循環）、`b03t_hit_sound` → `NS_gen_b03t_impact`。
- 實機（`target/fxgen/n3/saito_tomonobu`）：所有 cue 都實機確認。驗收圖 `ingame_b79_tomonobu.jpg`。

## 第 80 批：毛利元就專屬特效（連鎖雷、三矢之雷、金甲、天罰）

- 新檔 `scripts/fx_gen/effects_motonari.lua`，換掉 10 列通用對應（含原本借用的 `NS_gen_chain_bolt`）。配色：雷用藍白，金甲與致盲用金：
  - `b05w_cast` → `NS_gen_b05w_cast`、`b05w_arc` → `NS_gen_b05w_arc`。
  - `b05e_precast` → `NS_gen_b05e_precast`、`b05e_cast` → `NS_gen_b05e_cast`、`b05e_bolt` → `NS_gen_b05e_bolt`、`b05e_wrath` → `NS_gen_b05e_wrath`（循環）。
  - `b05r_armor_glow` → `NS_gen_b05r_armor`（循環）、`b05r_bolt` → `NS_gen_b05r_bolt`。
  - `b05t_burst` → `NS_gen_b05t_burst`、`b05t_blinding_light` → `NS_gen_b05t_blind`（循環）。
- 實機（`target/fxgen/n3/mori_motonari`）：W 前搖光與目標上的落雷、E 金色雷都看得到；R 爆點在畫面外；Q 連鎖的施放閃光偏弱，之後再加強。長施法前搖（B 的 0.6 倍速保持）與特效時間對得上。驗收圖 `ingame_b80_motonari.jpg`。

## 第 81 批：足利義昭專屬特效（星瀑、洞察寶珠、君臨天下）

- 新檔 `scripts/fx_gen/effects_yoshiaki.lua`，換掉 4 列通用對應；營地回復留共用 `natures_attendants`。配色：星瀑與寶珠用星藍，君臨天下用月金：
  - `b07w_stars`（範圍 400）→ `NS_gen_b07w_sky`：到 400 邊界的星光環與閃爍星點，3 秒。
  - `b07w_impact` → `NS_gen_b07w_meteor`：4 道落星與落地環，精簡。
  - `b07e_insight_beam` → `NS_gen_b07e_gem`：頭上的小藍寶珠，循環、精簡。
  - `b07t_moonfall` → `NS_gen_b07t_light`：金色光柱、閃光、環，精簡。
- 實機（`target/fxgen/n3/ashikaga_yoshiaki`）：所有 cue 都實機確認。驗收圖 `ingame_b81_yoshiaki.jpg`。

## 第 82 批：真田昌幸專屬特效（反噬裂隙、意念爆發、實念之盾、心靈壓制）

- 新檔 `scripts/fx_gen/effects_masayuki.lua`，換掉 6 列通用對應；心靈壓制的沉默留共用，範圍提示 `spell_hint` 留共用。配色是翡翠青的意念，脈衝用深藍：
  - `b09w_rift_glow` → `NS_gen_b09w_rift`（循環）。
  - `b09e_link`（帶 `to`，只畫在他身上）→ `NS_gen_b09e_link`、`b09e_burst_glow` → `NS_gen_b09e_mark`（循環）、`b09e_pulse`（範圍 400）→ `NS_gen_b09e_pulse`。
  - `b09r_shield` → `NS_gen_b09r_shield`（循環）；`b09t_flash`（範圍 700）→ `NS_gen_b09t_blast`。
- 實機（`target/fxgen/n3/sanada_masayuki`）：所有 cue 都實機確認，心靈壓制的環到 700 邊界。驗收圖 `ingame_b82_masayuki.jpg`。

## 第 83 批：三好長慶專屬特效（亡靈之怒、亡骸之襲、魔性戰魂、深淵之力）

- 新檔 `scripts/fx_gen/effects_miyoshi.lua`，換掉 6 列通用對應；亡靈的緩速和黑炎的暈眩留共用。配色：亡靈用淡紫，黑炎與深淵用黑紫帶洋紅芯：
  - `b10w_spirit_glow` → `NS_gen_b10w_spirit`（循環、精簡，同時很多隻）、`b10w_spirit_hit_fx` → `NS_gen_b10w_spirit_hit`。
  - `b10e_black_flame` → `NS_gen_b10e_flame`（循環）。
  - `b10r_buff_ring` → `NS_gen_b10r_aura`（循環、很精簡）。
  - `b10t_ring` → `NS_gen_b10t_pressure`、`b10t_abyss_fx` → `NS_gen_b10t_abyss`（都循環）。
- 實機（`target/fxgen/n3/miyoshi_nagayoshi`）：所有 cue 都實機確認，黑炎追到目標後接上暈眩。驗收圖 `ingame_b83_miyoshi.jpg`。

## 第 84 批：菊姬專屬特效（櫻雨、調息、截殺術、鴉襲）

- 新檔 `scripts/fx_gen/effects_kikuhime.lua`，換掉 7 列通用對應。配色：櫻雨與調息用櫻粉，治療用淡綠，截殺與鴉襲用鴉黑紫：
  - `b11w_spray` → `NS_gen_b11w_rain`：粉色閃光、到 400 cm 的環、往外飄的花瓣；`b11w_hit` → `NS_gen_b11w_hit`：粉色十字斬與花瓣，精簡。
  - `b11e_shell` → `NS_gen_b11e_breath`（循環）、`b11e_troll_priest_heal` → `NS_gen_b11e_heal`。
  - `b11r_viper_poison_debuff` → `NS_gen_b11r_pin`：暗紫環與繞腳的鴉羽，循環。
  - `b11f_blade_glow` → `NS_gen_b11f_glint`、`b11f_cast_sounds` → `NS_gen_b11f_crows`。
- 實機（`target/fxgen/n4/kikuhime`）：櫻雨、調息、鴉襲實機確認；截殺術在這段錄影裡沒有觸發，尚未實機確認。驗收圖 `ingame_b84_kikuhime.jpg`。

## 第 85 批：山本勘助專屬特效（實界滑移、浮世一生、狂心）

- 新檔 `scripts/fx_gen/effects_kansuke.lua`，換掉 5 列通用對應；計略的緩速留共用，`b12w_aoe_hint` 照資料只給己方看。配色：滑移用翡翠綠，法力虛空用紫，浮世用金，狂心用赤金：
  - `b12w_aoe_hint` → `NS_gen_b12w_hint`、`b12w_ground_symbol` → `NS_gen_b12w_sigil`（循環）、`b12w_mana_void` → `NS_gen_b12w_void`。
  - `b12e_echo_slam`（範圍 700）→ `NS_gen_b12e_world`：金色閃光與兩道到 700 邊界的環。
  - `b12t_sacred_light` → `NS_gen_b12t_frenzy`：身邊赤金火舌與火星，循環。
- 實機（`target/fxgen/n4/yamamoto_kansuke`）：所有 cue 都實機確認。驗收圖 `ingame_b85_kansuke.jpg`。

## 第 86～96 批：B13～B23 專屬特效（百地、片倉、今川、望月千代女、霧隱、小井姬、宇佐美、山縣、馬場、太原雪齋、伊勢姬）

每位一個新檔，換掉對應的通用特效；暈眩、緩速、沉默、毒、範圍提示仍用共用外觀。實機錄影都在 `target/fxgen/n5/<hero>`，百地、片倉調亮後重錄在 `target/fxgen/n6/<hero>`。

| 批 | 英雄 | 檔案 | cue | 實機結果 |
|---|---|---|---|---|
| 86 | B13 百地三太夫 | `effects_momochi.lua` | 感官破壞煙、催眠鐘聲、沉睡月牙、遁地塵土、地洞、暴風（6） | 感官破壞、鐘聲確認；暴風調亮後重錄，看得到繞圈的風痕，地面旋風與邊界環仍看不到，原因未查明；遁地時本人隱形 |
| 87 | B14 片倉景綱 | `effects_katakura.lua` | 拔刀斬、影武者暗影、夜間魔免、影切（4） | 第一次太淡，調大調亮後重錄：居合斬與紅光在目標上清楚可見 |
| 88 | B15 今川義元 | `effects_imagawa.lua` | 巨人化光柱、巨人外殼、烈焰箭、多重箭飛行與命中、虛張聲勢（6） | 全部確認，喝聲環到 500 邊界 |
| 89 | B16 望月千代女 | `effects_chiyome.lua` | 飛襲令旋紋、忍犬躍擊／相移、落葉散華、迅雷、忍犬、獸靈同化（7） | 落葉、相移、忍犬確認；飛襲令加成、迅雷升級閃光、獸靈同化在錄影中沒觸發 |
| 90 | B17 霧隱才藏 | `effects_saizo.lua` | 霧爆、毒鏢、霧步離開／落地、隱身、伏擊（6） | 毒鏢、霧步、伏擊確認；死亡守衛沒有敵人走進，霧爆沒觸發 |
| 91 | B18 小井姬 | `effects_koihime.lua` | 地襲尖刺、迴響震波、魔爪（3） | 地襲、迴響確認；魔爪在錄影中沒有出手 |
| 92 | B19 宇佐美定滿 | `effects_usami.lua` | 水龍、冰茅圍籬、冰封、越後流回復（4） | 全部確認；車懸的引導維持原本的占位 |
| 93 | B20 山縣昌景 | `effects_yamagata.lua` | 投岩、落岩、壞毀波、強韌回復、赤備震地（6） | 全部確認 |
| 94 | B21 馬場信房 | `effects_baba.lua` | 破空波飛行與命中、殺意咆哮與身焰、反擊、怒意（6） | 全部確認 |
| 95 | B22 太原雪齋 | `effects_sessai.lua` | 喚醒之樹的鳥靈（1） | 錄影中沒有施放喚樹，尚未實機確認 |
| 96 | B23 伊勢姬 | `effects_isehime.lua` | 亡魂出現／消散、聚靈火、靈魂飛彈、英靈治療與庇佑引導（6） | 全部確認 |

後續處理（同批）：

- 毛利元就 Q 連鎖：施放與彈跳的閃光加上雷紋、放大調亮（`NS_gen_b05w_cast` 230 cm、`NS_gen_b05w_arc` 160 cm），重錄 `target/fxgen/n6/mori_motonari` 確認他身上有明顯的藍白閃光。
- 菊姬截殺術：錄影腳本 `record_hero_spotlight.lua` 的 `CONDITIONS` 加上 `kikuhime={attack=12}`，重錄 `target/fxgen/n6/kikuhime`。普攻段確實觸發了截殺術（log 有分身），但定身狀態 `b11r_rooted` 在資料裡是 `visibility = "hidden"`，前端完全收不到這個狀態，cue 沒有出現。這是可見性規則，這批沒有動，特效本身仍未實機確認。

驗收圖 `ingame_b86_momochi.jpg`～`ingame_b96_isehime.jpg`（太原雪齋沒有可看的畫面，沒有附圖），毛利重錄另附 `ingame_b80b_motonari.jpg`。

另外：千代女召喚忍犬時滿畫面的紫色網，是共用 `spell_hint_self` 的既有外觀，舊錄影 `sweep77` 也一樣，這批沒有動它。

## 第 97 批：滿畫面特效修正、補觸發、百地暴風

巡檢交代的四項，實機錄影在 `target/fxgen/n7/<hero>`：

- 伊達政宗 E 火焰強襲 `NS_gen_b04e_blaze`（`effects_date.lua`）：原本 50 多團 140～260 cm 的火，鏡頭一近就蓋滿畫面。改成牆 18 團 70→130 cm、火柱 14 團 110→65 cm、中央 10 團 140→80 cm、閃光 260→340 cm、煙 6 團 120→220 cm，範圍仍是 500。伊達與山縣（錄影中伊達替身會放這招）重錄後，是 500 範圍內零散的小火團加上邊界環。
- 共用 `spell_hint_self`（`scripts/fx_family.lua`）：前端本來就照 cue 帶來的半徑畫地面圖，千代女召喚忍犬的半徑是 1000，用實心的 `arcane_circle` 魔法陣就撐成滿畫面的紫網。改成只畫邊緣的 `glow_thin_ring`；沒帶半徑時預設 150（原本 400）。給誰看、什麼時候出現都沒動。德川、千代女、大谷、齋藤道三重錄，都只剩身邊的細環，沒有副作用。
- 百地暴風看不到地面旋風和邊界環：風痕（高度 60 cm 以上）看得到，貼地的層（4～6 cm）看不到。暴風眼是 dummy 單位，原點比地面低，貼地的圖被埋住。旋風與邊界環抬到 50 cm 後重錄，看得到整片旋風。
- 沒觸發的 cue（錄影腳本 `record_hero_spotlight.lua`）：
  - 千代女：`SHOWN_FIRST` 先召喚忍犬，飛襲令加成 `b16w_spin_ring`、忍犬躍擊 `b16w_blink`、獸靈同化 `b16t_aura` 都觸發了。迅雷的升級閃光 `b16r_lightning_ring` 第一次用 `withhold` 沒出現，第二次改成 `LEARN_MIDWAY`＋`WITHHELD`，在 `target/fxgen/n8/mochizuki_chiyome` 實機確認迅雷的閃光出現；但這個設定讓她在普攻段之前就死亡、重生，最後的普攻段也拍歪了，所以錄影腳本只保留「先召喚忍犬」，迅雷的設定改回原狀。
  - 太原雪齋：`SHOWN_FIRST` 先放喚樹，施放音效有出現，但前端與伺服器 log 都沒有 `b22dbirda`。以樹為目標的 cue 看起來沒有送出，錄影腳本無法解決（先放喚樹的設定沒有幫助，已改回），仍未實機確認。
  - 霧隱才藏：守衛段拉到 6 秒仍沒有霧爆。偵測光環帶有「排除隱形」等條件，被固定住的替身可能不在偵測對象內。錄影腳本沒有能讓敵人走進守衛範圍的設定，仍未實機確認。
  - 小井姬：魔爪段拉到 12 秒，log 裡仍沒有任何 `b18t_spikes`，魔爪沒有出手，仍未實機確認。這兩項延長沒有幫助，已改回原狀。

第 97 批驗收圖：`ingame_b97_date_blaze.jpg`、`ingame_b97_chiyome_hint.jpg`、`ingame_b97_tokugawa_hint.jpg`、`ingame_b97_momochi_storm.jpg`。

## 第 98～102 批：B24～B30 專屬特效（秋山、本願寺顯如、大熊、松永、柿崎）

B27 小島貞興、B29 村上義清原本就有專屬特效，沒有動。每位一個新檔；暈眩、緩速、沉默仍用共用外觀。

| 批 | 英雄 | 檔案 | cue | 實機結果 |
|---|---|---|---|---|
| 98 | B24 秋山信友 | `effects_akiyama.lua` | 石碑升起、石碑、飛石（石碑與反擊共用）、嘲諷環、嘲諷記號、力量、石環（8） | 全部觸發；`target/fxgen/n8/akiyama_nobutomo` |
| 99 | B25 本願寺顯如 | `effects_kennyo.lua` | 退魔擊、經文、惡力飛行與命中、阿修羅地獄（5） | 退魔擊、惡力確認；經文與地獄第一次太淡，調大調亮後重錄 `target/fxgen/n9/honganji_kennyo` 仍不明顯（經文飛得很快，地獄中心旋渦在錄影角度下很淡），兩次後記下待查。地獄範圍 1000～1200，只畫邊界與中心旋渦，不鋪滿整片 |
| 100 | B26 大熊朝秀 | `effects_okuma.lua` | 蓄力火焰、每跳火環與燒傷、釋放火爆、雷擊、血性狂怒與膨脹、回復、當者披靡與焰翼（10） | 全部確認；`target/fxgen/n8/okuma_tomohide` |
| 101 | B28 松永久秀 | `effects_matsunaga.lua` | 火鳳、焰鎖、火流焰與火球、蛇火（5） | 火鳳、焰鎖確認；蛇火偏淡，調大調亮後重錄 `target/fxgen/n9/matsunaga_hisahide`，目標上看得到洋紅火光 |
| 102 | B30 柿崎景家 | `effects_kakizaki.lua` | 逆壓之盾與盾爆、碎魂劍燃燒、煉獄斬與燃燒（5） | 盾爆、煉獄斬確認；護盾和燃燒偏淡，調亮後重錄 `target/fxgen/n9/kakizaki_kageie`：碎魂燃燒與煉獄燃燒看得到，護盾仍偏淡 |

驗收圖 `ingame_b98_akiyama.jpg`、`ingame_b99_kennyo.jpg`、`ingame_b100_okuma.jpg`、`ingame_b101_matsunaga.jpg`、`ingame_b102_kakizaki.jpg`。

## 第 103～108 批：B31～B36 專屬特效（武田信玄、上杉謙信、最上義姬、武田勝賴、上泉信綱、直江兼續），顯如與柿崎第二次調亮

錄影在 `target/fxgen/n10/<hero>`。

| 批 | 英雄 | 模組 | 內容（cue 數） | 實機 |
|---|---|---|---|---|
| 103 | B31 武田信玄 | `effects_shingen.lua` | 林的箭、火陣施放與火陣、山的施放與金殼（5） | W 綠光、E 火舌與 500 邊界火環、R 金柱與金殼都看得到 |
| 104 | B32 上杉謙信 | `effects_kenshin.lua` | 冰彈、兩種冰封、冰道、霜爆、軍神烙印、毘沙門天（7） | 冰道裂紋、毘沙門天金球確認；烙印不明顯 |
| 105 | B33 最上義姬 | `effects_yoshihime.lua` | 拉弓兩種、毒箭、蛛網彈與蛛網、霧毒幻化與濺射、蛛網地面、蜘蛛離開（9） | 全部觸發，拉弓紫光、霧毒球、R 蛛網地面確認 |
| 106 | B34 武田勝賴 | `effects_katsuyori.lua` | 怒擊斧、刺針、狂斬、天目吼（4） | 全部觸發；天目吼每次施放都畫滿 500 半徑、刺針邊界環偏大，下一批收斂 |
| 107 | B35 上泉信綱 | `effects_nobutsuna.lua` | 劍之極意、劍氣與爆裂、吸血、飛天（5） | 劍氣十字爆裂與 500 環、飛天銀帶確認 |
| 108 | B36 直江兼續 | `effects_kanetsugu.lua` | 直江印與打擊、劃心為籬施放與護盾、七柱槍、愛染明王（6） | 直江印、400 金環、槍擊確認；愛染明王太淡，下一批調亮 |

顯如（`b25e_sutra` 經文 90→130 cm、亮度 1.1→1.6；`b25t_hell` 邊界、漩渦、火焰都加亮）與柿崎護盾（亮度 1.0→1.7）第二次調亮後重錄：顯如的經文飛得快，畫面上仍幾乎看不到；地獄的中心在畫面外，只看得到幾團火。柿崎的護盾只看得到腳下的環。兩位都已試兩次，先記下，不再卡在這裡。

`scripts/tests/fx_gen_test.lua`：專屬列把越來越多 cue 從規則拿走，規則對應數掉到 294，門檻從 300 降到 200。

驗收圖 `ingame_b103_shingen.jpg`～`ingame_b108_kanetsugu.jpg`。

## 第 109～117 批：C01～C08 專屬特效（明智光秀、明智秀滿、島津義弘、出雲阿國、前田慶次、石川五右衛門、立花道雪、加藤段藏），勝賴與直江修正

錄影在 `target/fxgen/n11/<hero>`。

| 批 | 英雄 | 模組 | 內容（cue 數） | 實機 |
|---|---|---|---|---|
| 109 | C01 明智光秀 | `effects_mitsuhide.lua` | 血刃亂舞與血爆、地焰火柱、血火層數、隕石（5） | 血刃環繞、300 火柱與火焰、隕石落地環確認 |
| 110 | C02 明智秀滿 | `effects_hidemitsu.lua` | 蜃氣波與命中、幻影斬閃光、湖渡手光與閃移、暴風、激流、處刑兩種（10） | 處刑十字、蜃氣波確認；W 閃移的落點水花沒看到；R 的暴風與激流這次沒觸發 |
| 111 | C03 島津義弘 | `effects_yoshihiro.lua` | 鐵布衫與巨大化、震地雷擊、暴雷、戰錘出發與打擊（6） | 全部確認；`c03e_vo` 原有碎片列與新震地斧疊在一起，看起來沒有衝突 |
| 112 | C04 出雲阿國 | `effects_okuni.lua` | 神速之舞、凋零舞步與緩速、聚曳之舞、巫魅之舞施放、魅惑與跳傷（7） | 500 凋零環、聚曳收束環、魅惑漩渦確認 |
| 113 | C05 前田慶次 | `effects_keiji.lua` | 松風、雷舞彈與落雷、雷鳴豪槍與緩速、瞬雷閃起落、日蝕區（8） | 全部觸發；範圍提示照舊用 fx_family 的地面環 |
| 114 | C06 石川五右衛門 | `effects_goemon.lua` | 大盜快手、偷天換日、贈禮、豪奪與豪奪標記（5） | 全部觸發；金幣偏小，不明顯 |
| 115 | C07 立花道雪 | `effects_dosetsu.lua` | 天雷降、雷電桎梏與跳電、雷霆閃電、雷雲與落雷、靜電、禦魔之盾與出手（9） | 350 雷擊環、雷雲、禦魔之盾確認 |
| 116 | C08 加藤段藏 | `effects_danzo.lua` | 迷蹤步與出手、血獵與流血、亂擊脫離與命中、飛鳶鎖、鬼吞與吞下（10） | 血獵、飛鳶鎖光、鬼吞漩渦確認；迷蹤步是隱形，只留淡淡的煙 |
| 117 | B34 勝賴、B36 直江修正 | | 天目吼地面環亮度 1.0→0.45、裂紋縮小；刺針邊界環調淡；愛染明王火焰 8→12／秒、亮度 1.0→1.5、光環加亮 | 天目吼不再畫滿畫面；狂斬與愛染明王火焰都看得到 |

`scripts/tests/fx_gen_test.lua` 改測覆蓋：每個有視覺的 cue（音效、手勢、表格說明列和 `*_sound` 除外）都必須有專屬列或規則對應，不再用規則對應數門檻。

驗收圖 `ingame_b109_mitsuhide.jpg`～`ingame_b116_danzo.jpg`、`ingame_b117_katsuyori_naoe.jpg`。

## 第 118～124 批：C09～C14 專屬特效（立花誾千代、香宗我部親泰、立花宗茂、大友宗麟、龍造寺隆信、齋藤義龍），共用 `kit.lua`；FlowHMR 第二批重錄

從這批起，新模組改用 `scripts/fx_gen/kit.lua` 組合常見形狀：飛行物（`K.flight`）、一次性爆發（`K.burst`）、身上的狀態（`K.status`）、地面漩渦（`K.swirl`）、火舌（`K.flames`）、環繞（`K.orbit`）。C15 玉子、C16 果心居士原本就有專屬列，跳過。錄影在 `target/fxgen/n12/<hero>`。

| 批 | 英雄 | 模組 | 內容（cue 數） | 實機 |
|---|---|---|---|---|
| 118 | C09 立花誾千代 | `effects_ginchiyo.lua` | 霜刺、白熱、冰靈霜爆與寒意、破甲爆發與破甲（6） | 霜爆環、破甲 800 紫環與裂紋確認；霜刺偏淡 |
| 119 | C10 香宗我部親泰 | `effects_chikayasu.lua` | 黑龍波與緩速、能量奪取兩段、迴響劍、無相天圓施放／結束／打擊／緩速（9） | 黑龍波、600 邊界環確認 |
| 120 | C11 立花宗茂 | `effects_muneshige.lua` | 雷切彈、落雷、雷化、雷之疾、雷擊暈眩、雷之眼、西國無雙吸魔（7） | 雷切落雷、雷之眼 450 環確認 |
| 121 | C12 大友宗麟 | `effects_sorin.lua` | 定位、矩陣、導彈與命中、脈衝盾、空間撕裂、光學遮罩、充能、殲敵光線（10） | 導彈、命中、光線確認；光線頭太大，第 124 批縮小 |
| 122 | C13 龍造寺隆信 | `effects_takanobu.lua` | 龍捲波、龍捲之漩渦、龍捲風（3） | 龍捲波太大太白，第 124 批縮小調淡；漩渦只看得到上升的風 |
| 123 | C14 齋藤義龍 | `effects_yoshitatsu.lua` | 火靈詛咒、火龍吐息與燃燒、火龍化身、地面火、燃燒（6） | 火龍化身光環與火焰確認；Q 詛咒與 W 吐息在畫面上不明顯 |
| 124 | C12、C13 修正 | | 光線頭 256→150 cm、光暈 260→180；龍捲波漩渦 513→300 cm、亮度 0.6 | 重錄 `target/fxgen/r4/<hero>`，兩者都不再蓋過畫面 |

FlowHMR 第二批（B 的 omfue 2eab55b5／主 repo f2369acb）換動作後重錄 `target/fxgen/r3/<hero>`，淺井第一次 client 啟動失敗，重試成功（`target/fxgen/r4/asai_nagamasa`）：真田 W 火焰在槍尖刺出時命中、村上 Q／W 裂地與斧頭落地同步、淺井刀牙與揮刀同步、阿市與阿松空手施法時特效照常出現，命中時間都不用改。

驗收圖 `ingame_b118_ginchiyo.jpg`～`ingame_b123_yoshitatsu.jpg`、`ingame_b124_sorin_takanobu_fix.jpg`、`reshoot2_<hero>.jpg`。

## 第 125～131 批：C18～C24 專屬特效（小早川隆景、松姬、長宗我部元親、宮本武藏、佐佐木小次郎、加藤清正、柳生宗嚴）

同一個模組 `effects_c18_c24.lua`（kit.lua 組合）。小早川的騎乘與光環（第 4 批）、武藏的 `c21t_flash` 已經是專屬列，沒有動；松姬毒與柳生毒以外的緩速／毒照舊共用。錄影在 `target/fxgen/n13/<hero>`。

| 批 | 英雄 | 內容（cue 數） | 實機 |
|---|---|---|---|
| 125 | C18 小早川隆景 | 單馬沓履定身、雙車出手光、肆砲碾沙月落（3） | 月落環與裂紋確認 |
| 126 | C19 松姬 | 媚誘目光、癱瘓毒鏢與毒、奇襲起落、不容侵犯（6） | 全部觸發；整體偏小，媚誘印記只看得到小環 |
| 127 | C20 長宗我部元親 | 炎之加護與爆發、炎之舞、鬼若子變身與形態（5） | 300 爆發火環、550 炎之舞環確認 |
| 128 | C21 宮本武藏 | 弧月斬、連環鋼破起手與每擊（3） | 弧月三片環繞、鋼破十字斬確認 |
| 129 | C22 佐佐木小次郎 | 嚴流手光與拉回、燕巢與隱身、飛燕與命中、滅剎夢霞（7） | 燕巢 435 環、飛燕月牙、夢霞 750 環確認；拉回這次沒觸發 |
| 130 | C23 加藤清正 | 穢血狂暴、血爆（3） | 血爆十字斬確認；狂暴火焰偏淡 |
| 131 | C24 柳生宗嚴 | 神取、浮舟與每擊、全劍、最期一生印記與爆發（6） | 十字斬、最期一生光柱確認 |

驗收圖 `ingame_b125_takakage.jpg`～`ingame_b131_muneyoshi.jpg`。

## 第 132 批：C25 茶茶專屬特效（C 系列完成）

`effects_chacha.lua`（kit.lua）：血刃裂傷、重創、落櫻散華（3）。錄影 `target/fxgen/n14/chacha`：E 重創十字斬與環確認；W 血刃與 R 落櫻偏淡。驗收圖 `ingame_b132_chacha.jpg`。

A、B、C 三個系列（36＋36＋25 位）的專屬特效到這批都已做過一輪；偏淡或沒觸發的項目都記在上面各批的表格裡。

## 第 133 批：收尾修正（偏淡加亮、沒觸發補錄）

巡檢指示：偏淡的加亮、放大或換對比色，沒觸發的調錄影腳本，每項最多試 2 次。重錄 `target/fxgen/f1/<hero>`。

| 英雄 | 改了什麼 | 結果 |
|---|---|---|
| B25 本願寺顯如 | 經文 130→190 cm、亮度 1.6→2.2，拖尾加大；地獄邊界亮度 1.3→2.2 | 地獄的漩渦與火焰看得到；經文飛得太快，仍幾乎看不到，**已試 2 次** |
| B30 柿崎景家 | 護盾 190→230 cm，改白鋼色（深色盔甲上的對比色），加一層光暈 | 護盾清楚 |
| B32 上杉謙信 | 軍神烙印 80→140 cm、亮度 1.0→1.8，腳下加金環 | 烙印掛在鏡頭外的單位上（unit 58，不是替身），畫面上看不到，**已試 2 次** |
| C02 明智秀滿 | W 閃移的殘影 200→300 cm、水花 14→22、環 240→380 | 落點在鏡頭外，仍看不到，**已試 2 次**。R 的暴風與激流只在斬殺「失敗」時出現，錄影要讓斬殺成功，兩者在同一段錄影裡二選一，不再處理 |
| C06 石川五右衛門 | 金幣 8～14→18～30 cm、亮度 1.3→1.9，閃光 160→220 | 偷天換日、豪奪的金光清楚 |
| C14 齋藤義龍 | 詛咒印記 90→150 cm、亮度 1.7，地環加亮；吐息頭 160→230、光暈 300 | 詛咒印記清楚；吐息仍只看得到小火團，**已試 2 次** |
| C19 松姬 | 媚誘印記 90→150、毒加光暈、奇襲花瓣加大、不容侵犯盾加亮 | 媚誘印記看得到；不容侵犯仍不明顯，**已試 2 次** |
| C22 佐佐木小次郎 | 錄影腳本：嚴流排在飛燕後面（`SHOWN_AFTER`） | 兩段隔約 4.7 秒，飛燕暈眩（1～1.5 秒）早已結束，拉回仍沒觸發；要觸發得在暈眩中施放，錄影的段落間隔做不到，**已試 2 次** |
| C23 加藤清正 | 狂暴火焰 8→14／秒、亮度 1.6，環加大 | 狂暴火焰看得到 |
| C25 茶茶 | 裂傷環 120→150、血滴加倍、加光暈；落櫻星 140→220、花瓣 12→22 | 裂傷掛在畫面外的敵人上，落櫻仍不明顯，**已試 2 次** |
| C09 立花誾千代 | 霜刺環 120→150、加冰光、霜片加大 | 霜刺清楚 |
| C13 龍造寺隆信 | 漩渦 340→460 cm、亮度 1.0→1.8 | 漩渦清楚 |

霧隱、小井姬、雪齋、菊姬、半藏 W、阿市 Q、阿松結凍屬於 runtime 或可見性的問題，照舊不碰。

## 第 134 批：道具第一批（命中、暴擊類最常見的 8 項）

`scripts/fx_gen/effects_items_1.lua`，13 個 cue，每種道具一個專屬色。錄影：`--item` 分三局（命中道具一局最多放 3 項，否則合成材料會超過 6 格背包），`target/fxgen/i1/{active,onhitA2,onhitB2}`。第一次偏淡的項目加亮一次後重錄（第二次）。驗收圖 `ingame_b134_items1.jpg`。

| 道具 | cue | 結果 |
|---|---|---|
| 御魂 | `soul_adder_sleep_birth`、`generic_sleep` | 藍紫漩渦在頭上、腳下光環，清楚 |
| 蜘蛛之嘯／蜻蛉切 | `skeleton_king_crit`、`skeleton_king_critical_strike` | 紅刃十字星 240 cm，清楚 |
| 共用吸血 | `generic_lifesteal` | 攻擊者身上紅光，清楚 |
| 毒大劍 | `toxic_venom_impact` | 綠色濺射，清楚 |
| 毒大劍 | `toxic_venom_arrow` | 飛行時間很短，看不出來；已試 2 次 |
| 逆刃刀 | `sakabatou_crit` | 白色月牙與光環，看得到（暴擊隨機，第二局沒觸發） |
| 閃電刀 | `d09_lightning` | 攻擊者身上閃光看得到，電柱仍不明顯；已試 2 次 |
| 颶風大劍 | `hurricane_tornado`、`medusa_attack_split` | 淡灰漩渦，分裂命中的目標多半在畫面外；已試 2 次 |
| 忍者刀 | `nyx_vendetta_start`、`nyx_vendetta_strike` | 前端沒有收到 `ninja_sword_walk` 狀態（隱形中），兩個 cue 都沒出現；記進待查清單 |

## Runtime 待查清單（特效這邊不動 runtime）

下列 cue 的特效已做好，但伺服器或前端沒有把 cue 送出，問題不在特效本身，留給 runtime 處理：

| cue | 英雄 | 現象 | 記錄處 |
|---|---|---|---|
| `b22dbirda` | B22 太原雪齋 喚樹 | 技能有施放（施放音效出現），前端與伺服器 log 都沒有這個 cue；以樹為目標的 cue 看起來沒有送出 | 第 97 批，`target/fxgen/n7/taigen_sessai` |
| `c17w_chain` | C17 阿市 Q 光鍊 | 實際播放的是 `runtime_tether`，`c17w_chain` 本身沒有發出 | 第 8 批 |
| `nyx_vendetta_start`／`nyx_vendetta_strike` | 忍者刀 迷蹤步 | 施放音效 `powershot_falcon_bow` 有出現，但前端 log 沒有 `ninja_sword_walk` 狀態；隱形狀態下的 status cue 可能沒送給自己 | 第 134 批，`target/fxgen/i1/active` |

### 已試 2 次、不再重錄（英雄）

| 項目 | 原因 |
|---|---|
| C14 齋藤義龍 W 吐息 | 頭部 160→230 cm、加光暈後仍只看得到小火團 |
| C19 松姬 R 不容侵犯 | 盾加亮兩次仍不明顯 |
| B25 本願寺顯如 經文 | 經文飛得太快，放大到 190 cm 仍幾乎看不到 |
| B32 上杉謙信 烙印 | 烙印掛在鏡頭外的單位（unit 58），畫面上看不到 |
| C02 明智秀滿 W | 閃移落點在鏡頭外 |
| C02 明智秀滿 R 暴風 | 只在斬殺失敗時出現，錄影要讓斬殺成功，兩者二選一 |
| C22 佐佐木小次郎 拉回 | 兩段隔約 4.7 秒，飛燕暈眩只有 1～1.5 秒，拉回條件不成立 |
| C25 茶茶 W／R | 裂傷掛在畫面外的敵人上，落櫻加大後仍不明顯 |

### 需要改前端程式（特效這邊不動）

小兵、防禦塔、野怪、主堡，以及下列原生事件，目前都由前端程式直接畫佔位或沒有特效，要接上專屬特效得改前端程式：`evt_tower_attack`、`evt_jungle_return`、`evt_summon_appear`、`evt_ward`、`evt_attack_impact_flash`、`evt_projectile_flight`、`evt_buff_generic_ring`、`evt_status_looks`、`evt_ability_nostyle`、`evt_ai_vfx_unwired`、`evt_shield_generic`、`evt_heal_generic`、`evt_cc_generic`。
