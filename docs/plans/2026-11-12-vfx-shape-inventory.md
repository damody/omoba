# 特效形狀盤點：每個 cue 需要什麼形狀（2026-11-12）

使用者回饋：「所有的特效都用圓圈很怪，應該要盤點所有特效需求後，做對應的形狀。」

這份文件先盤點，再定形狀詞彙與對應規則，最後才改特效。逐 cue 的資料在 `2026-11-12-vfx-shape-needs.tsv`，欄位依序為：cue、所屬、形狀需求、各次使用的需求、目前的系統、目前含幾個圓環 emitter。

## 怎麼判斷形狀需求

資料來源是英雄技能包（`docs/character_pipeline/packages/*/v3.lua`，不含 `_old`）和道具（`docs/character_pipeline/items/batch_I*.lua`）。依 cue 在技能資料裡的用法分類，聲音、手勢、語音、標題文字不計，共 865 個有視覺的 cue。

| 用法 | 形狀需求 |
|---|---|
| 狀態的 `cue =`，`visibility = "debuff"` | 減益狀態 |
| 狀態的 `cue =`，`visibility = "buff"` | 增益狀態 |
| 狀態帶 aura | 光環範圍 |
| 投射物或鉤子的 `cue =` | 飛行體 |
| `op = "cue"`，有 `at` 也有 `to` | 光束／連線（技能有位移時算位移軌跡） |
| `at = "point"` 或帶 radius | 範圍（圓） |
| `at = "caster"`，技能是以自身為圓心的範圍 | 自身周圍範圍（圓） |
| `at = "caster"`，技能有位移 | 位移軌跡 |
| `at = "caster"`，其他情況 | 自身施放 |
| `at = "target"／"it"／"event.target"` 等單位 | 單體命中 |

技能資料裡的範圍只有 `circle`（525 次）、`global`（22 次）和 `segment`（2 次），沒有直線或扇形的範圍；直線類技能都是用投射物表現，所以歸在飛行體。

## 盤點結果

「專屬」是有自己特效的 cue，「通用」是靠 `auto.lua` 規則套共用特效的 cue。「含圓環」是目前特效帶地面環、邊界環、光圈或衝擊環（`NE_Ring`、`NE_Edge`、`NE_Wave`、`NE_Halo`、`gen_shock`）的專屬 cue。

| 形狀需求 | cue 數 | 專屬 | 通用 | 含圓環 | 例子 |
|---|---|---|---|---|---|
| 減益狀態 | 135 | 88 | 47 | 39 | `a01e_net`、`a04e_frozen`、`a04t_frost_status` |
| 單體命中 | 129 | 109 | 20 | 61 | `a01r_lightning`、`a06e_explosion`、`a07r_crit`、`a10e_hit_burst` |
| 增益狀態 | 119 | 94 | 25 | 46 | `a02e_bow_glow`、`a05e_strafe_glow`、`a07d_glow` |
| 自身施放 | 97 | 58 | 39 | 29 | `a02e_cast`、`a12d_ready`、`a12t_cast` |
| 範圍（圓） | 88 | 65 | 23 | 59 | `a01e_net_land`、`a04t_explosion`、`a09r_spring` |
| 飛行體 | 58 | 44 | 14 | 2 | `b08d_fang`、`b08t_sky_fang` |
| 自身周圍範圍（圓） | 53 | 36 | 17 | 32 | `a05r_flames`、`a07e_slam` |
| 位移軌跡 | 47 | 32 | 15 | 20 | `a14e_arrive`、`a14e_blink_sparkles` |
| 光環範圍 | 40 | 34 | 6 | 25 | `a01t_banner`、`a05t_aura` |
| 光束／連線 | 39 | 36 | 3 | 14 | `a11e_rope`、`a28e_wave`、`b09e_link` |
| 狀態（隱藏或其他） | 34 | 26 | 8 | 7 | `a07w_shield`、`a21r_pearl` |
| 其他（未分類） | 21 | 19 | 2 | 13 | `a28t_phoenix_death`、`a30r_burning_ground` |
| 沒有位置 | 5 | 2 | 3 | 1 | `c01t_meteor_fly` |

**問題所在：** 真正需要圓的只有三類範圍，共 181 個。其餘 684 個不是範圍，其中 232 個專屬特效仍然畫了圓環，分布在 225 個系統。通用規則用的 40 個共用系統裡，也有 19 個含圓環。圓環的來源是 `kit.lua` 的 `K.burst`／`K.status`：只要給 `ring=` 就畫地面環，而過去幾乎每個特效都有給。

另外有兩個問題：

- **範圍圈大小不準：** 前端每次播放都會傳 `Radius`（技能的實際半徑）、`Duration` 和 `To`（另一端的位置），但目前沒有任何生成系統讀 `Radius`。範圍圈的大小都是寫死的，不一定等於實際範圍。
- **前端自己畫的圓：** 每個單位腳下的藍／紅選取圈，以及死亡、重生、回城、通用 buff 的佔位環，是前端程式畫的，不在生成特效裡，列在 inventory 的「需要改前端程式」清單。

## 形狀詞彙與對應規則

前端播放 cue 時，會把系統轉向「來源 → 目標」的方向（`OmUnitActor.cpp` CatalogCue 的 `Facing`），所以可以做有方向的形狀。光束可以照 `NS_gen_chain` 的作法讀 `To`。

| 形狀需求 | 用什麼形狀 | 圓環 |
|---|---|---|
| 單體命中 | 依武器分：刀用斬痕（月牙、十字，垂直於來向）、槍或箭用貫穿的火花、法術用炸開的碎片；短閃光 | 不畫 |
| 自身施放 | 從腳下往上升的光柱或粒子，加身體光 | 不畫 |
| 增益狀態 | 包住身體的光殼或光暈，粒子往上飄 | 不畫 |
| 減益狀態 | 頭上的符號（星、鎖鏈、毒滴、霜片），身上往下掉的粒子，身體染色 | 不畫 |
| 飛行體 | 頭部加拖尾（現有作法） | 不畫 |
| 光束／連線 | 從來源拉到 `To` 的光束或閃電 | 不畫 |
| 位移軌跡 | 起點到終點的殘影直線，起點與終點各一團煙或光 | 不畫 |
| 範圍（圓） | 依元素填滿地面（焦痕、冰面、毒霧、裂地），邊界環讀 `Radius` | 只有邊界一圈，大小等於實際範圍 |
| 自身周圍範圍（圓） | 同上，以自身為圓心，加一道往外推的衝擊 | 同上 |
| 光環範圍 | 很淡的地面填色，邊界環讀 `Radius` | 只有邊界一圈 |

## 下一步

1. `kit.lua`：`K.burst`／`K.status` 加 `shape` 參數，對應上表；新增四個形狀：
   - `K.slash`（有方向的斬痕）
   - `K.rise`（上升光柱）
   - `K.beam`（讀 `To`）
   - `K.dash`（殘影直線）
2. `fx_gen.lua` 依 `2026-11-12-vfx-shape-needs.tsv` 檢查：非範圍類的 cue 帶圓環就報出來，讓 `fx_gen_test` 守住這條規則。
3. 範圍類的邊界環改讀 `User.Radius`。
4. 先挑預設對戰陣容的英雄改一批，實機錄影比對改前和改後，再推到其他英雄、道具與通用系統。

## 進度

### 第一步：形狀與檢查（omoba c3012bf1）

- **新形狀：** `kit.lua` 新增 `K.slash`（斬痕）、`K.rise`（上升光柱）、`K.beam`（光束，讀 `To`）、`K.dash`（殘影直線）、`K.edge`（範圍邊界）。
- **範圍圈：** `K.burst` 的 `area = true` 和 `K.status` 的 `edge` 改讀 `User.Radius`，沒收到半徑時才用原本寫的大小。
- **檢查：** `fx_gen_test` 擋下非範圍 cue 的圓環。`fx_gen/ring_pending.lua` 是還沒修的清單（開始時 324 項），只能減少：新增的圓環會被擋下，修好的必須從清單移除。

### 第 135 批：道具第二批（新形狀）與共用特效拿掉圓環

道具第二批 9 個 cue，`scripts/fx_gen/effects_items_2.lua`，錄影在 `target/fxgen/i2/{books,tools,spear}`。驗收圖：`ingame_b135_items2.jpg`、`ingame_b135_spear.jpg`。

| 道具 | cue | 形狀 | 結果 |
|---|---|---|---|
| 雷雲之書 | `thunderstorms_cloud` | 範圍：邊界圈讀實際半徑，加煙 | 邊界圈等於技能範圍 |
| 雷雲之書 | `thunderstorms_bolt` | 單體命中：天上落雷，不畫圈 | 清楚 |
| 天雷之書 | `storm_call_lightning` | 範圍：金色落雷，邊界圈讀實際半徑 | 清楚 |
| 赤雷卷 | `red_lightning_bolt` | 光束：從施放者拉到目標的紅色閃電 | 清楚 |
| 落石之書 | `rockfall_meteor` | 範圍：邊界圈加裂地、碎石 | 清楚 |
| 爆裂彈 | `snapjaw_rocket_explosion` | 範圍：邊界圈加火焰 | 清楚 |
| 手裏劍 | `shuriken_projectile` | 飛行體：旋轉鋼星 | 清楚 |
| 軍糧丸 | `rations_restore` | 自身施放：綠色光柱上升 | 清楚，沒有圓環 |
| 蜻蛉切 | `nyx_mana_burn_flames` | 單體命中：藍色火焰往上竄 | 看得到 |

共用特效拿掉圓環。對照圖 `ingame_b135_shared_before_after.jpg`：上排是改前，下排是改後，錄影在 `target/fxgen/s1/murakami_yoshikiyo`。

| 系統 | 用在哪裡 | 改成 |
|---|---|---|
| `NS_gen_cast` | 每次施放 | 腳下的暗盤和兩道圈，換成往上升的光柱 |
| `NS_gen_fx_hit` | 每次受到傷害 | 擴散的圈換成斜向斬光 |
| `NS_gen_fx_impact_ring` | 投射物命中 | 地面圈換成星芒 |
| `NS_gen_fx_crit`、`NS_gen_item_crimson_crit` | 暴擊 | 拿掉圈，加閃光、火花 |
| `NS_gen_stun` | 所有暈眩 | 拿掉頭上的光圈，只留繞頭的星星 |
| `NS_gen_slow` | 所有緩速 | 腳下的盤和圈，換成腿部的冷光 |
| `NS_gen_guard` | 護盾 | 拿掉邊框圈和地面圈，加盾牌 |
| `NS_gen_buff_aura` | 增益 | 拿掉腳下的圈和暗盤 |
| `NS_gen_frost_status` | 冰凍狀態 | 拿掉冰盤和圈 |
| `NS_gen_poison_status` | 中毒 | 氣泡改成圓點光 |

`fx_gen_test` 也檢查施放、普攻、命中、投射物命中、暴擊、暈眩這幾個原生事件不能畫圈。待修清單從 324 項降到 277 項。

### 第 136 批：共用的單體命中與道具命中拿掉圓環

改了 10 個系統，影響 22 個 cue。錄影在 `target/fxgen/s2/{date_masamune,honda_tadakatsu,oichi}`，驗收圖 `ingame_b136_hits.jpg`。

| 系統 | 用在哪裡 | 改成 |
|---|---|---|
| `NS_gen_b04w_fire_hit` | 政宗炎跡命中、蜻蛉切燒魔、吸收大劍爆炸 | 拿掉焦痕圈，只留火焰爆開與火星 |
| `NS_gen_heavy_hit` | 忠勝斬擊等重擊 | 拿掉衝擊圈，留交叉斬光與碎片 |
| `NS_gen_holy_strike` | 阿市神罰、備前／和泉守聖光 | 拿掉地面圈，留天降光柱與光點 |
| `NS_gen_slam` | 落石、尖刺投擲 | 拿掉兩道衝擊圈，留裂坑、塵土、碎石 |
| `NS_gen_nova` | 舊版技能爆發 | 拿掉兩道圈，留光球爆開與光點 |
| `NS_gen_ice_burst` | 冰霜新星 | 拿掉暗盤與冰圈，留冰刺竄出與冷霧 |
| `NS_gen_heal` | 阿市治療、虛妄治療 | 拿掉腳下的圈，留光柱與上升光點 |
| `NS_gen_item_sakabatou_crit`、`_toxic_hit`、`_hurricane_hit` | 逆刃刀暴擊、毒大劍命中、颶風分裂命中 | 拿掉小圈，改成火花 |

圓環待修從 277 項降到 255 項。畫面上還看得到的圈來自其他待修的 cue，例如忠勝 W 的施放、阿市 R 的極光，留到後面幾批。

### 第 137 批：預設陣容前五位（村上、雜賀、阿市、淺井、本多）

錄影在 `target/fxgen/s3`、`target/fxgen/s3b`，驗收圖 `ingame_b137_roster.jpg`。

| 英雄 | cue | 改成 |
|---|---|---|
| 村上義清 | `b29r_morale_glow` 士氣、`b29e_thunderclap` 起跳 | 士氣拿掉腳下圈、加身體金光；起跳拿掉衝擊圈，留塵土與碎石 |
| 雜賀孫市 | `b01w_sniper_stance` 狙擊架勢 | 準星圈換成朝前方的點狀瞄準線，地上刻度加亮 |
| 阿市 | `c17e_cast`、`c17e_blessing_glow`、`c17w_break`、`c17w_root_glow` | 祝福降下與狀態拿掉地面圈，狀態加身體光；光鍊斷裂拿掉圈；定身的三道光圈換成光鎖鏈 |
| 淺井長政 | `b08e_mana_burn`、`b08_blade_glow`、`b08r_soul_shield_burst` | 拿掉衝擊圈、地面圈、光圈 |
| 本多忠勝 | `a07r_crit`、`a07w_shield`、`a07t_eyes` | 暴擊拿掉衝擊圈；無傷拿掉腳下金圈；最強拿掉範圍圈 |

另外修了檢查本身：名字叫 `NE_Edge`、`NE_Wave`，但材質不是圓環的（例如淺井牙斬的刀口線）不再算圓環，改成只看材質。`b29e_slam`（落地震擊）和 `b08w_fang`（牙斬飛刃）原本的形狀需求分錯了，已在 TSV 改成「自身周圍範圍」和「飛行體」。

圓環待修從 255 項降到 236 項。

### 第 138 批：預設陣容另外四位（真田、玉子、稻姬、阿松）

錄影在 `target/fxgen/s4`，驗收圖 `ingame_b138_roster.jpg`。

| 英雄 | cue | 改成 |
|---|---|---|
| 真田幸村 | `b06t_hit_shake`、`b06t_strafe`、`b06w_rally_glow`、`b06r_guard_glow`、`b06r_cooldown_tint` | 拿掉衝擊圈和腳下圈。心眼冷卻原本只有腳下暗紅圈，改成頭上的暗紅餘燼往下落 |
| 玉子 | `c15w_impact`、`c15t_release` | 拿掉圈，留星爆與光芒 |
| 稻姬 | `a02w_poison_number`、`a02w_poison_glow`、`a02e_bow_glow`、`a02e_cast` | 拿掉圈與氣泡圈。疾風原本只有風紋加淡綠圈，改成風紋加往上飄的綠光點 |
| 阿松 | `a34e_iceberg`、`a34w_frozen`、`a34t_debuff`、`a34r_cast`／`a34w_cast`／`a34t_refresher` | 拿掉衝擊圈和腳下圈，留冰刺、冰殼、冰霧 |

真田的鼓舞和稻姬的毒狀態原本就刻意做得很淡（會同時掛在很多單位上），現在仍偏淡。另外兩個共用系統被這批的修改一起清掉：`a04e_frozen`、`a29w_poison_number`。

圓環待修從 236 項降到 217 項。

### 第 140 批：大谷吉繼、德川家康、大熊朝秀、山縣昌景、丹羽長秀

錄影在 `target/fxgen/s6`、`target/fxgen/s6b`，驗收圖 `ingame_b140_spotlight.jpg`。

| 英雄 | cue | 改成 |
|---|---|---|
| 大谷吉繼 | `a12d_ready`、`a12t_cast` | 拿掉圈，留光柱、符印、光點 |
| 德川家康 | `a01e_net`、`a01r_lightning`、`a01w_healing_ring` | 拿掉圈。Q 加速只剩光點，補上淡淡的身體金光 |
| 大熊朝秀 | `b26e_model_scale_up`、`b26t_burst`、`b26w_charge_fire` | 拿掉圈 |
| 山縣昌景 | `b20e_thunderclap` | 拿掉圈 |
| 丹羽長秀 | `a30e_toss`、`a30r_burning_ground`、`a30w_call_bird`、`a30w_wolf_howl` | 拿掉圈 |

- **通用增益（`fx_buff_generic`，每次上增益都會播）：** 對應的 `NS_gen_aura_motes` 拿掉腳下圈，改成身體光。測試也把它列進不可畫圈的原生事件。
- **形狀需求改正：** `a12w_glow`（智芒乍現，推開身邊 500 範圍）原本分成位移，改成「自身周圍範圍」。
- **前端佔位環：** 德川施放 R 時腳下仍有一圈藍白環，那是前端依增益種類畫的佔位環（`evt_buff_generic_ring`），屬於「需要改前端程式」清單，不在特效範圍內。

圓環待修從 202 項降到 187 項。

### 第 141 批：最上義姬、森蘭丸、佐久間盛政、上泉信綱、井伊直政

錄影在 `target/fxgen/s7`，驗收圖 `ingame_b141_heroes.jpg`。

| 英雄 | cue | 改成 |
|---|---|---|
| 最上義姬 | `b33e_web_fx`、`b33r_splash_projectile`、`b33t_spider_bite`、`b33t_web_ground` | 拿掉圈，留蛛網、爆開 |
| 森蘭丸 | `a31e_blink_start`／`_end`、`a31r_impact` | 拿掉圈，留閃光、花瓣、風 |
| 佐久間盛政 | `a24e_cast` | 拿掉圈，留斬痕、血 |
| 上泉信綱 | `b35e_explosion`、`b35r_lifesteal` | 拿掉圈 |
| 井伊直政 | `a06e_meteor`、`a06e_explosion` | 拿掉圈，留火流星、火焰 |
| 共用 | `NS_gen_aura_sigil`（通用規則的符印光環）、`big_tachi_crit_blur` | 拿掉圈，留符印與光點 |

`a24w_impact`（佐久間 Q 血彈命中後炸開半徑 300）原本分成單體命中，改成「範圍」，邊界圈保留。

圓環待修從 187 項降到 173 項。

### 第 142 批：平手政秀、服部半藏、石田三成、本願寺顯如、上杉謙信

錄影在 `target/fxgen/s8`、`target/fxgen/s8c`，驗收圖 `ingame_b142_heroes.jpg`。

| 英雄 | cue | 改成 |
|---|---|---|
| 平手政秀 | `a10e_hit_burst`、`a10w_gold_statue` | 拿掉圈 |
| 平手政秀 | `a10w_freeze_animation` 相移 | 原本是貼地收合的金色符文圈，改成三道金色光柱立在目標四周，把他定住 |
| 服部半藏 | `a13d_vendetta_crit`、`a13r_forge_spirit_explode` | 拿掉圈，留斬痕、刀刃、煙 |
| 石田三成 | `a29w_impact` | 拿掉圈 |
| 本願寺顯如 | `b25r_impact` | 拿掉圈 |
| 上杉謙信 | `b32d_brand`、`b32e_frozen`、`b32w_frostbite`、`b32d_kill_message` | 拿掉圈 |
| 上杉謙信 | `b32r_frost_burst` 霜爆 | 拿掉小圈，加閃光、碎冰 |
| 上杉謙信 | `b32t_orb` 毘沙門天化身 | 拿掉身後的光圈和腳下的圈，加身體金光、往上飄的光點 |

- **檢查範圍擴大：** 貼地的魔法陣（`gen_sigil` 平鋪在地面）也是腳下的一個圓，從這批起算進圓環檢查。不是範圍技的有 3 項，已列進待修清單「地面法陣」一組：`a04w_owner_spell_hint`、`a34t_godray`、`c16e_ignite_debuff`。
- **前端的圈：** 謙信 W 命中後目標腳下的紅環，查不到生成特效或地面規則，是前端對控制效果畫的通用環（`evt_cc_generic`），留在前端待查清單。

圓環待修從 173 項降到 164 項：這批修好 12 項，另外新增 3 項地面法陣。

### 第 143 批：大友宗麟、香宗我部親泰、立花誾千代、立花道雪、毛利元就

修好 27 個 cue。錄影在 `target/fxgen/s9`、`target/fxgen/s9b`，驗收圖 `ingame_b143_heroes.jpg`。

| 英雄 | 改了什麼 |
|---|---|
| 大友宗麟（C12） | 命中、位移、護盾拿掉圈。D 的定位標記原本只有一圈淡青色，改成頭上的小星標。矩陣網格原本是立起的圓形法陣，改成青色十字格光加火花 |
| 香宗我部親泰（C10） | 吸魔、緩速、震擊、波擊拿掉圈。R「無限圓陣」本身就是圓，法陣保留 |
| 立花誾千代（C09） | 霜刺、白熱、冰靈拿掉圈。R 冰霜新星以她為中心、半徑 300，原本分成位移，改成「自身周圍範圍」，邊界圈改讀實際半徑 |
| 立花道雪（C07） | 雷擊、雷光、雷雲、護盾拿掉圈 |
| 毛利元就（B05） | 雷擊、連鎖拿掉圈。三矢之訓的鎧甲原本只有腳下淡金圈，改成淡淡的身體金光加偶爾往上飄的光點 |

道雪 D 護盾和誾千代狀態時，腳下的雙圈是前端的增益佔位環。

圓環待修從 164 項降到 137 項。

### 第 144 批：明智秀滿、瑞龍院日秀、宇喜多秀家、竹中重治、出雲阿國

修好 21 個 cue。錄影在 `target/fxgen/s10`，驗收圖 `ingame_b144_heroes.jpg`。

| 英雄 | 改了什麼 |
|---|---|
| 明智秀滿（C02） | 閃移軌跡、斬殺、斬殺失敗、激流、暴風拿掉圈，留殘影、斬痕、水花、旋風 |
| 瑞龍院日秀（A21） | 壓制、吸魔、侍者、寶珠拿掉圈 |
| 宇喜多秀家（A23） | 注毒、爆血、鎖鏈、R 施放拿掉圈 |
| 竹中重治（A04） | 寒氣、冰晶新星、雪域狀態、靈氣拿掉圈 |
| 出雲阿國（C04） | 風之舞、蒸氣、樂音、護盾拿掉圈，留花瓣、光點、旋風 |

畫面上還看得到的圈，分別來自秀滿 R 同時觸發的其他 cue、竹中 W 的施放提示法陣（`a04w_owner_spell_hint`，已在待修清單「地面法陣」一組），以及竹中 R 雪域本身的範圍邊界。

圓環待修從 137 項降到 116 項。

### 第 145 批：風魔小太郎、立花宗茂、柳生宗嚴、真田昌幸、齋藤義龍

修好 17 個 cue。錄影在 `target/fxgen/s11`，驗收圖 `ingame_b145_heroes.jpg`。

| 英雄 | 改了什麼 |
|---|---|
| 風魔小太郎（B02） | 靈槍、陷阱、R 施放、四道雷拿掉圈 |
| 立花宗茂（C11） | 雷切、靜電連結、R 電擊狀態拿掉圈 |
| 柳生宗嚴（C24） | 斬擊、寒氣、R 爆發拿掉圈 |
| 真田昌幸（B09） | 脈衝、護盾拿掉圈。E 意念爆發的起點原本是閃光加圈，改成從他拉到目標的翠綠光束（`K.beam`） |
| 齋藤義龍（C14） | 詛咒、龍化、地火拿掉圈 |

宗茂 R 命中時的白圈，是雷環 `c11r_thunder_ring` 本身的範圍邊界（範圍技）。柳生被暈眩時腳下的藍圈，是前端的控制通用環。

圓環待修從 116 項降到 99 項。

### 第 146 批：松永久秀、松姬、小早川隆景、果心居士、伊勢姬，以及通用沉默

修好 18 個 cue。錄影在 `target/fxgen/s12`、`target/fxgen/s12c`，驗收圖 `ingame_b146_heroes.jpg`。

| 英雄 | 改了什麼 |
|---|---|
| 松永久秀（B28） | 鎖鏈、雷、命中拿掉圈 |
| 松姬（C19） | 毒、瞬移拿掉圈。Q 媚誘原本是頭上的圓形法陣，改成玫瑰色星芒加往下落的光點 |
| 小早川隆景（C18） | 騎乘、束縛、月落拿掉圈 |
| 果心居士（C16） | 魂斬、靈火、命中拿掉圈。咒影狀態拿掉貼地的咒印圈，留紫火與魂火（地面法陣一組少了 1 項） |
| 伊勢姬（B23） | 鬼影位移、鬼影消失拿掉圈 |
| 通用沉默（`fx_silence`） | 頭上的兩道封印圈改成紫色叉號，留往下落的痕跡；也加進原生事件檢查。順帶清掉 `a15w_seal`、`a35e_seal_flame` |

圓環待修從 99 項降到 82 項。

### 第 147 批：羽柴秀吉、茶茶、島左近、柴田勝家、仙石秀久，以及通用定身

修好 11 個 cue。錄影在 `target/fxgen/s13`、`target/fxgen/s13b`，驗收圖 `ingame_b147_heroes.jpg`。

| 英雄 | 改了什麼 |
|---|---|
| 羽柴秀吉（A28） | W 創念在單位之間彈跳，原本是起點的閃光加圈，改成金色光束連到下一個單位。青蛙術拿掉圈；施術的爆發（`a28w_hex`，掛在 `a28w_frog_sound` 上）拿掉大綠圈。鳳凰結束拿掉圈 |
| 茶茶（C25） | 裂傷、致殘一擊、落櫻拿掉圈 |
| 島左近（A35） | R 爆發拿掉圈 |
| 柴田勝家（A27） | 金光、錘擊命中拿掉圈 |
| 仙石秀久（A22） | 刃旋、燃燒拿掉圈 |
| 通用定身（`NS_gen_root`） | 拿掉腳下暗盤和捆綁圈，只留光柱；也加進原生事件檢查 |

- **檢查的漏洞：** 名字帶 `sound` 的 cue 不在圓環檢查內，但其中少數掛了特效（例如 `a28w_frog_sound`）。這類 cue 之後在實機看到時再個別修。
- **下一批：** 死亡、重生、回城、升級這幾個原生事件的生成特效也有圈，下一批專門處理。

圓環待修從 82 項降到 71 項。

### 第 148 批：原生事件（死亡、重生、回城、升級）

這四個是前端在固定時機播的生成特效，跟前端自己畫的佔位環不同，原本也都畫了圈。驗收圖 `ingame_b148_events.jpg`：左邊改前（`target/fxgen/s8/uesugi_kenshin`），右邊改後（`target/fxgen/s14/uesugi_kenshin`）。

| 系統 | 改成 | 實機 |
|---|---|---|
| `NS_gen_level_up` | 拿掉腳下圈；三道沿身體上升的光圈改成往上升的金色星芒，留光柱 | 已確認 |
| `NS_gen_fx_death` | 拿掉紅圈，留暗痕、煙、餘燼 | 已確認 |
| `NS_gen_fx_respawn` | 拿掉張開的圈與暗盤，留光柱、光點 | 英雄錄影不會出現，未實機錄到 |
| `NS_gen_recall` | 拿掉腳下圈、收合的內圈與暗盤，留光柱、往上吸的光點 | 英雄錄影不會出現，未實機錄到 |

這四個事件也加進 `fx_gen_test` 的原生事件檢查。死亡、重生、回城另有前端自己畫的佔位環，照舊留在前端待查清單。

圓環待修仍是 71 項：這四個原生事件原本就不在清單內。

### 第 149 批：聲音／語音 cue 納入檢查，酒井、榊原、蜂須賀、齋藤、鳥居

`fx_gen_test` 現在也檢查名字帶 `sound`、`voice`、`_vo`、`title` 的 cue：這些 cue 不在形狀需求表內，但有些掛了施放瞬間的特效，一律視為非範圍，不得畫圈。新檢查找出 20 項：

- 3 項其實是範圍技，補進需求表：`a16t_split_earth_sound`（範圍）、`a26e_rocket_sound`（範圍）、`a26w_flak_sound`（自身周圍範圍）。
- 17 項聲音／語音 cue 拿掉圈；共用的 `NS_gen_nova_shards` 也拿掉圈。

錄影在 `target/fxgen/s15`，驗收圖 `ingame_b149_heroes.jpg`。第 6 格的綠色大圈是 `a09r_spring`（範圍技），保留。

| 英雄 | 改了什麼 |
|---|---|
| 酒井忠次（A05） | 暴擊、掃射光、死亡手勢拿掉圈 |
| 榊原康政（A08） | 命中、語音的施放特效拿掉圈 |
| 蜂須賀正勝（A09） | 毒、生長、護符、樹液光拿掉圈 |
| 齋藤道三（A11） | 繩索、火繩、致命束縛拿掉圈 |
| 鳥居元忠（A16） | 狀態、語音拿掉圈 |

同批也一起修了佐佐、友信、德川、竹中、大谷、前田的聲音／語音 cue，以及物品 `general_sell`、`iron_talon`、`moon_mirror_wave`。這些 cue 尚未逐一實機錄到。

圓環待修從 71 項降到 61 項（新增 17 項後再修掉 27 項）。

### 第 150 批：共用變體系統，石川、霧隱、龍造寺、織田、直江、宮本、前野、九鬼

先拿掉六個共用系統的圈。這些系統由規則（`fx_gen/auto.lua`）分配給沒有專屬特效的 cue，一次清掉 13 項：

| 系統 | 改成 |
|---|---|
| `NS_gen_nova_pulse` | 拿掉外圈，留星芒與光點 |
| `NS_gen_nova_fountain` | 拿掉地面圈，留光暈與往上噴的光點 |
| `NS_gen_nova_petals` | 拿掉地面圈，留飄落的星芒與柔光 |
| `NS_gen_spell_cast` | 拿掉繞身體的轉圈，留手上閃光、星芒與往上的火花 |
| `NS_gen_debuff` | 拿掉收縮的圈，留暗盤與往下沉的記號 |
| `NS_gen_aura_halo` | 頭頂的光環改成三顆繞頭頂轉的星，光點從星落下 |

用到這些系統的範圍技（`flood_book_water`、`item_d01_3_wind`、`stinger01`、`fire_scroll_cast`）也跟著沒有圈。它們原本的圈是固定大小，不代表真正的範圍；`c05t_aoe_hint` 系列另有 INI 家族列的地面範圍提示。

英雄 8 位，修好 19 項。錄影在 `target/fxgen/s16`，驗收圖 `ingame_b150_heroes.jpg`。

| 英雄 | 改了什麼 |
|---|---|
| 石川五右衛門（C06） | 偷取、贈與、搶奪命中與標記拿掉圈 |
| 霧隱才藏（B17） | 抵達、爆發拿掉圈；睡眠（`generic_sleep`）拿掉圈 |
| 龍造寺隆信（C13） | 漩渦、旋風拿掉圈 |
| 織田信長（A25） | 天下施放、勝利迴旋拿掉圈 |
| 直江兼續（B36） | 護盾、突刺拿掉圈 |
| 宮本武藏（C21） | 鋼牢起手拿掉圈，補閃光與鋼片；刃舞拿掉圈 |
| 前野長康（A36） | 苦酒拿掉圈，補往上冒的紅色氣泡；隱身拿掉圈 |
| 九鬼嘉隆（A20） | 濕身、大名形態拿掉圈 |

畫面上剩下的圈：直江那格是 `b36e_cast`（自身周圍範圍），保留；其他是前端的增益佔位環（log 裡 `OM_BUFF ... route=ring`：沉默、魔免、定身、`a20w_buff`、`a20t_form`），照舊留在前端待查清單。

圓環待修從 61 項降到 29 項。

### 第 151 批：加藤、稻葉、長宗我部、秋山、宇佐美、武田、太原、佐佐、齋藤朝信、寧寧

英雄 10 位，修好 14 項。錄影在 `target/fxgen/s17`，驗收圖 `ingame_b151_heroes.jpg`。

| 英雄 | 改了什麼 |
|---|---|
| 加藤段藏（C08） | 羽刃噴射、流血拿掉圈 |
| 稻葉一鐵（A18） | Q 吸取原本是敵人身上的收縮圈，改成從敵人連到他的暗紅光束（`K.beam`）；護盾拿掉圈 |
| 長宗我部元親（C20） | 鬼化、火焰護身拿掉圈 |
| 秋山信友（B24） | 力量光、石碑標記拿掉圈 |
| 宇佐美定滿（B19） | Q 水龍原本是來源處的水花加圈，改成從來源連到目標的水流光束（`K.beam`） |
| 武田信玄（B31） | 巨大化拿掉圈 |
| 太原雪齋（B22） | 鳥擊拿掉圈 |
| 佐佐成政（A17） | 爆炸拿掉圈 |
| 齋藤朝信（B03） | 金剛護身拿掉圈 |
| 寧寧（A15） | 月光拿掉圈 |

兩道光束都在實機確認有連到目標。畫面上剩下的圈：秋山那格的紅圈是 `b24e_cast`（嘲諷範圍），保留；其他是單位選取圈。

圓環待修從 29 項降到 15 項。

### 第 152 批：最後 15 項，圓環待修清空

英雄 14 位加物品雷刀，修好 15 項。錄影在 `target/fxgen/s18`，驗收圖 `ingame_b152_heroes.jpg`（英雄）與 `ingame_b152_item.jpg`（雷刀）。

| 英雄／物品 | 改了什麼 |
|---|---|
| 足利義昭（B07） | 月落拿掉圈 |
| 百地三太夫（B13） | 鐘響拿掉圈 |
| 石川數正（A03） | 蝮毒拿掉圈 |
| 本多正信（A33） | 標記拿掉圈 |
| 片倉景綱（B14） | 影纏拿掉圈 |
| 三好長慶（B10） | 魔性戰魂光環原本只有腳下的淡圈，改成往上飄的紫色魂火 |
| 柿崎景家（B30） | 護盾拿掉圈 |
| 今川義元（B15） | 巨大化拿掉圈 |
| 望月千代女（B16） | 雷環拿掉圈 |
| 伊勢姬（B23） | 治療引導拿掉腳下的平貼法陣，改成身上的翠綠光暈，留往上的光點 |
| 菊姬（B11） | 蝮毒針拿掉圈；`visibility="hidden"` 照舊 |
| 明智光秀（C01） | 隕石拿掉圈 |
| 竹中重治（A04） | 式神期間的水印原本是平貼地面的法陣，改成胸前的水光與往上濺的水滴 |
| 阿松（A34） | 急速冷卻拿掉腳下轉動的霜紋，留落雪與冷光 |
| 雷刀（`d09_lightning`） | 原本是來源處的雷柱，改成沿每一跳連到下一個目標的閃電（`K.beam`）；實機確認有連到敵人 |

`fx_channel`（引導中）也加進原生事件檢查。它本身沒有圈；伊勢姬那格的大弧線是前端畫的引導進度環或範圍提示，照舊留在前端待查清單。

`scripts/fx_gen/ring_pending.lua` 現在是空清單：不是範圍的 cue 都不再畫圈，新加的圈會被 `fx_gen_test` 擋下。

**仍未處理（前端程式，不在這次範圍）：**
- 單位腳下的選取圈。
- 增益佔位環（`OM_BUFF ... route=ring`）、控制佔位環。
- 死亡、重生、回城的佔位環。
- 引導進度環。

重生與回城的生成特效還沒在錄影裡出現過，之後剛好錄到時再確認。

### 第 153 批：補回 4 個道具範圍技的邊界圈（讀實際半徑）

第 150 批拿掉共用系統的固定圈後，有 4 個道具範圍技跟著沒了邊界。這批把它們補回來，改用讀實際半徑的邊界圈：

- **觸發處補上半徑：** 這 4 個 cue 的觸發（`docs/character_pipeline/items/`，共 9 處）原本沒帶 `radius`，前端拿不到實際範圍。這批補上 `radius = "$radius"`；風之陣用的是 `$wind_radius`。只影響表現參數，技能數值不變。變更經 `land_to_live` 放回，codegen、cargo 檢查都通過，items.dll 已重建。
- **專屬範圍特效：** 每個 cue 各給一個專屬系統（`effects_items_2.lua`，`K.burst` 的 `area = true`），邊界圈長到 `User.Radius`。預設值是該道具自己的半徑。

| cue | 道具 | 半徑 | 系統 |
|---|---|---|---|
| `flood_book_water` | 洪水書 | 400 | `NS_gen_item_flood`：水光、邊界圈、往上濺的水花 |
| `item_d01_3_wind` | 風之卷、兵法風之卷等 | 900～1000（依道具） | `NS_gen_item_wind_shock`：翠白閃光、邊界圈、往外掃的風痕 |
| `stinger01` | 疾病大太刀 | 800 | `NS_gen_item_disease`：病綠閃光、邊界圈、往上的光點 |
| `fire_scroll_cast` | 火之卷 | 700 | `NS_gen_item_fire_scroll`：橘色閃光、邊界圈、火焰 |

錄影在 `target/fxgen/b153`，驗收圖 `ingame_b153_items.jpg`：四個邊界圈都張到實際範圍，範圍大到只露出一段弧；下方是風之卷的完整畫面。

### 第 154 批：8 個道具範圍技加上實際邊界

這 8 個道具範圍技原本由規則分到非範圍的系統（`NS_gen_slam`、`NS_gen_ice_burst`、`NS_gen_b04w_fire_hit`、`NS_gen_heal`），畫面上沒有範圍邊界。這批改成：

- **觸發處補上半徑：** 7 個 cue 的 8 處觸發補上 `radius`（`docs/character_pipeline/items/batch_I1/I4/I5`）。`item_the_great_sword_of_spike` 本來就有帶。變更經 `land_to_live` 放回，items.dll 已重建。
- **專屬範圍特效：** 每個 cue 各給一個專屬系統（`effects_items_2.lua`，`K.burst area = true`），邊界圈長到 `User.Radius`。

| cue | 道具 | 半徑 | 系統 |
|---|---|---|---|
| `item_the_great_sword_of_spike` | 鬼丸國綱．銘刀 | 600 | `NS_gen_item_spike`：鋼色閃光、邊界、裂地、往上刺的尖刺 |
| `overflame_chaos` | 大炎上之書 | 650 | `NS_gen_item_overflame`：紅橘閃光、邊界、火焰、火星 |
| `clockwerk_para_rocket_flare_explosion` | 鬼徹．妖刀 | 350 | `NS_gen_item_anger_blast`：紅色爆炸、邊界、碎片 |
| `ignite_book_blast` | 火計之書 | 800 | `NS_gen_item_ignite`：琥珀閃光、邊界、焦裂、火焰 |
| `healing_totem_relocate` | 療癒圖騰、玻璃光友 | 250 | `NS_gen_item_totem_move`：綠色光柱、邊界、往上的光點 |
| `ice_storm_nova` | 冰風暴之書 | 450 | `NS_gen_item_icestorm_nova`：霜光、邊界、往上的冰晶 |
| `frozen_ring_nova` | 凍牙輪 | 375 | `NS_gen_item_frozen_nova`：青色閃光、邊界、霜裂、冰片 |
| `fubuki_crystal_nova` | 吹雪護肩 | 800 | `NS_gen_item_fubuki_nova`：淡紫閃光、邊界、往外掃的冰晶 |

錄影在 `target/fxgen/b154`，驗收圖 `ingame_b154_items.jpg`：8 個邊界都依各自半徑張開，例如怒刀 350、圖騰 250 明顯比火計之書 800 小。

### 第 155 批：5 個以施放者為中心的道具範圍技

這 5 個 cue 原本由規則分到 `NS_gen_b04w_fire_hit`、`NS_gen_heal`、`NS_gen_nova_shards`，沒有範圍邊界。這批改成：

- **觸發處補上半徑：** 12 處觸發補上 `radius`（`batch_I0/I1/I3/I4/I5`、`pilot_b`），經 `land_to_live` 放回，items.dll 已重建。
- **專屬範圍特效：** 每個 cue 各給一個專屬系統，邊界圈長到 `User.Radius`。

| cue | 道具 | 半徑變數（預設值） | 系統 |
|---|---|---|---|
| `item_d03_fire` | 孫子兵法．火之章、兵法殘卷一 | `$radius`／`$buff_radius`（700） | `NS_gen_item_flame_war`：橘色閃光、邊界、火焰 |
| `fire_scroll_d03` | 紅雪左文字 | `$buff_radius`（700） | `NS_gen_item_kousetsu`：金火星芒、邊界、往上的火花 |
| `contemporary_armor_restore` | 當世具足 | `$block_radius`（1200） | `NS_gen_item_restore`：柔金光柱、邊界、往上的光點 |
| `reveal_map` | 十字槍 | `$reveal_radius`（1200） | `NS_gen_item_reveal`：頭上白色星芒、掃到範圍的邊界 |
| `insight_gem_reveal_map` | 洞察寶石系列、預言者鎧 | `$active_radius`（1200） | `NS_gen_item_insight`：頭上青色星芒、光點、掃到範圍的邊界 |

錄影在 `target/fxgen/b155`，驗收圖 `ingame_b155_items.jpg`：上排是觸發後第 6 格，1200 範圍的圈已張出畫面；下排是同三個 cue 觸發後第 2 格，可以看到圈正在張開。

### 第 156 批：光束、閃現、抵達

| cue | 道具 | 原本 | 改成 |
|---|---|---|---|
| `moon_mirror_cast` | 月輪鏡 | 共用施放 | `NS_gen_item_moon_cast`：銀色光柱、往上的月光點 |
| `moon_mirror_wave` | 月輪鏡 | `NS_gen_nova_shards` | `NS_gen_item_moon_wave`：從鏡子連到單位的銀色光束（`K.beam`，原本就帶 `to`） |
| `flash_ring_start` | 閃光輪、百里長靴 | 共用施放 | `NS_gen_item_blink`：從起點排到落點的淡青殘影、起點煙霧、落點光（`K.dash`） |
| `flash_ring_end` | 閃光輪、百里長靴 | `NS_gen_nova_pulse` | `NS_gen_item_blink_land`：落點的青色星芒與火花 |
| `kaminaobi_glaive` | 神直毘御劍 | `NS_gen_nova_fountain` | `NS_gen_item_kaminaobi`：抵達時的金色交叉斬痕與光點（`K.slash`） |

- **閃現路徑的修正：** `flash_ring_start` 原本 `at = "caster"`，前端解析時施放者已經瞬移到落點，路徑長度是 0，殘影和起點煙霧全疊在落點。改成瞬移前先 `let blink_from = position(caster)`，cue 再從 `blink_from` 畫到 `point`（`batch_I0`、`pilot_a`，經 `land_to_live` 放回）。只影響表現。
- **`K.dash` 的修正：** 這是 `K.dash` 第一次實際使用。殘影原本是沿速度方向貼齊的細條，實機完全看不到；改成面向鏡頭的柔光（`kit.lua`）。
- **commit 說明：** 第 155 批的 commit（592676b5）不小心帶進了這批的原始碼與閃現的 `to`，但沒有對應的 .dfs，所以那個 commit 單獨看時 `fx_gen_test` 會報 .dfs 過期。這個 commit 補齊。

錄影在 `target/fxgen/b156`，閃現的修正版在 `r5`。驗收圖 `ingame_b156_items.jpg`：上面是各 cue 的畫面，最下排是修正後的閃現殘影。

### 第 157 批：道具光環與光環給的增益

狀態 cue 由前端 `SyncStatusCue` 掛在單位上，拿不到執行端的半徑（`User.Radius` 只在腳本 cue 設定）。所以光環的邊界用道具自己的半徑當固定值。

| cue | 掛在誰身上 | 改成 |
|---|---|---|
| `flame_armor_aura` | 鱗片甲、狐火大鎧等的持有者 | `NS_gen_item_burn_armor`：身邊的火焰、暖光、400 的邊界。實際是 350～500，依道具不同；狀態 cue 拿不到半徑，取中間值 |
| `item_the_great_silver_armor` | 白糸威的持有者 | `NS_gen_item_silver_aura`：三顆繞身的銀光、淡光、450 的邊界 |
| `healing_totem_glow` | 圖騰回復到的每個友方 | `NS_gen_item_totem_regen`：綠色身光、往上的光點，不畫圈 |
| `dropped_tango_aura` | 疾病之劍強化的每個小兵 | `NS_gen_item_minion_buff`：病綠身光、火花，不畫圈 |

- **需求表修正：** `healing_totem_glow`、`dropped_tango_aura` 是光環給每個單位的增益，不是光環本身，從「光環範圍」改成「增益狀態」。
- **錄影：** 被動道具要加 `--attack` 才錄得到。錄影在 `target/fxgen/b157/r1`，驗收圖 `ingame_b157_items.jpg`：火鎧的火焰與邊界弧、白糸威的銀光、圖騰回復。
- **未實機錄到：** `dropped_tango_aura`。它只掛在己方小兵身上，道具 spotlight 沒有小兵。
- **待查（前端）：** 讓狀態 cue 也帶光環半徑，需要改前端 `SyncStatusCue`，這批沒有動。

### 第 158 批：道具命中，以及兩個以目標為中心的範圍

| cue | 道具 | 改成 |
|---|---|---|
| `izuminokami_holy_bolt` | 和泉守兼定 | `NS_gen_item_izumi_bolt`：從上方落下的金色雷、星芒、火花 |
| `bizen_holy_bolt` | 備前兼光 | `NS_gen_item_bizen_bolt`：金白落雷、閃光，加上 `$slow_radius`（300）的邊界 |
| `kokumo_frost_nova` | 凍雲 | `NS_gen_item_kokumo_nova`：霜光、邊界、冰片。主動用 `$active_radius`（400），觸發用 `$proc_radius`（225） |
| `nyx_mana_burn` | 偷法者、新月大太刀 | `NS_gen_item_mana_thief`：紫色星芒、閃光、火花 |
| `spell_book_hit` | 法術書 | `NS_gen_item_spellbook_hit`：紫色交叉印、光點（`K.slash`） |
| `ta_focal_base_attack_explosion` | 吉光骨食 | `NS_gen_item_drain_hit`：深紅斬痕、血滴（`K.slash`） |
| `spike_toss` | 鬼丸國綱．銘刀（被拋起的單位） | `NS_gen_item_spike_toss`：從單位腳下刺出的鋼刺 |
| `frost_nova` | 雪走 | `NS_gen_item_yubashiri_frost`：霜星、冷光、冰片 |

- **需求表修正：** `kokumo_frost_nova` 和 `bizen_holy_bolt` 在目標周圍有範圍濺射或緩速，從「單體命中」改成「範圍（圓）」。觸發處補上 `radius`（`batch_I0`、`batch_I1` 共 3 處），經 `land_to_live` 放回，items.dll 已重建。
- **錄影：** 在 `target/fxgen/b158`（r3 用 `--attack`），驗收圖 `ingame_b158_items.jpg`。吉光骨食那兩格的大火與橘圈是這把刀附帶的火鎧光環（500）。鬼丸那格的大圈是它自己的範圍技 `item_the_great_sword_of_spike`。

### 第 159 批：道具的自身施放

這批原本都由規則分到共用系統（`NS_gen_spell_cast`、`NS_gen_nova_*`、`NS_gen_heavy_hit`、`NS_gen_heal`），改成各自的形狀，都不畫圈：

| cue | 道具 | 改成 |
|---|---|---|
| `powershot_falcon_bow` | 忍者刀 | `NS_gen_item_ninja_draw`：前方的紫色斬痕、閃光（`K.slash`） |
| `magic_talisman_block` | 護符、魔除護符 | `NS_gen_item_talisman_block`：金色護殼閃一下、光點 |
| `mana_potion` | 靜心兜 | `NS_gen_item_meiso`：藍色光柱、往上的光點（`K.rise`） |
| `iron_talon` | 長曾彌虎徹、魂之大太刀 | `NS_gen_item_tiger`：琥珀斬痕、火花 |
| `reito_lantern_cast` | 靈都宮燈 | `NS_gen_item_lantern_cast`：暖光、往上的火星 |
| `fade_bolt_cast` | 鬼徹．妖刀 | `NS_gen_item_anger_cast`：紅色光柱、往上的火花 |
| `false_promise_heal` | 吉光骨食 | `NS_gen_item_drain_heal`：深紅身光、吸進身體的光點 |

錄影在 `target/fxgen/b159`，驗收圖 `ingame_b159_items.jpg`。`magic_talisman_block` 要被敵方法術打中才會觸發，道具 spotlight 沒錄到。

### 第 160 批：道具增益狀態（一）

這批原本由規則分到共用的 `NS_gen_guard`、`NS_gen_aura_sparkle`、`NS_gen_aura_motes`、`NS_gen_burn`，改成各自的身上光效，都不畫圈：

| cue | 道具 | 改成 |
|---|---|---|
| `item_perceive_wine` | 免魔靴系列、白糸威、疾病之劍等的魔免 | `NS_gen_item_immune`：淡金護殼、往上的光點 |
| `item_d01_overhead` | 山之章系列 | `NS_gen_item_mountain`：三顆繞腳邊的琥珀石 |
| `item_d02_overhead` | 風之章系列 | `NS_gen_item_windhaste`：快速往上的翠綠風痕 |
| `item_d03_overhead` | 火之章系列 | `NS_gen_item_firech`：身邊的火焰、手上的暖光 |
| `fire_scroll_overhead` | 火之卷、紅槍 | `NS_gen_item_firescroll_buff`：頭上的火苗、火星 |
| `fire_scroll_d03_overhead` | 紅雪左文字 | `NS_gen_item_kousetsu_buff`：頭上的金星、金色火星 |
| `lone_druid_rabid_glow` | 清酒、名酒 | `NS_gen_item_sake`：脈動的紅色身光 |
| `contemporary_armor_shield` | 當世具足 | `NS_gen_item_block`：柔金護殼 |

錄影在 `target/fxgen/b160`，驗收圖 `ingame_b160_items.jpg`：上面是觸發後第 15 格，下排是第 45 格。
- **畫面上的圓盤：** 孫子兵法、當世具足兩格身上的大圓盤，是護殼材質 `gen_shield` 畫出的護盾泡（免魔、格擋）。原本誤記為前端佔位環，第 161 批已更正。
- **未錄到：** `fire_scroll_overhead` 這局沒觸發。

### 第 161 批：道具增益狀態（二）

| cue | 道具 | 改成 |
|---|---|---|
| `magic_talisman_protection` | 護符、魔除護符（可擋法術時） | `NS_gen_item_amulet_ready`：頭上轉動的小金星 |
| `item_spell_book_glow` | 大太刀．薪 | `NS_gen_item_logs_regen`：綠色光點往上、淡身光 |
| `puck_dreamcoil_magic` | 黑漆塗五枚胴 | `NS_gen_item_darkarmor`：三團繞胸口的紫色光 |
| `supressor_armor_shield` | 制魔腹卷 | `NS_gen_item_devil_shield`：深紅護殼、電光 |
| `dropped_gem_ground` | 靜心兜（回復期間） | `NS_gen_item_meiso_regen`：慢慢往上的藍色光點 |
| `fubuki_frost_armor` | 吹雪護肩 | `NS_gen_item_fubuki_armor`：淡霜護殼、落雪 |
| `flood_book_updraft` | 水計之書（上升水流） | `NS_gen_item_flood_walk`：從腳邊往上的水光 |

錄影在 `target/fxgen/b161`，驗收圖 `ingame_b161_items.jpg`（觸發後第 40 格）。
- **護殼的樣子：** 制魔腹卷、吹雪身上的大圓盤是 `gen_shield` 護殼，也就是護盾泡，不是地面圓環。
- **更正第 160 批：** 孫子兵法、當世具足那兩格的圓盤也是這個護殼，不是前端佔位環。
- **未錄到：** `item_spell_book_glow`、`magic_talisman_protection`。後者在錄影一開始就掛上，第一次觸發落在影格之前。

### 第 162 批：道具減益狀態

11 個減益原本由規則分到共用的 `NS_gen_slow`、`NS_gen_frost_status`、`NS_gen_poison_status`、`NS_gen_burn`、`NS_gen_guard`、`NS_gen_aura_flame`，改成各自掛在單位身上的形狀，都不畫圈：

| cue | 道具 | 改成 |
|---|---|---|
| `flame_armor_burn` | 火鎧系列的燒傷 | `NS_gen_item_burnmark`：小火苗、火星 |
| `sukezane_poison` | 助真 | `NS_gen_item_sukezane_poison`：綠色毒光、滴落、氣泡 |
| `chidori_poison` | 千鳥 | `NS_gen_item_chidori_poison`：紫色電光、滴落 |
| `frozen_ring_ice` | 凍牙輪、凍雲、雪走的緩速 | `NS_gen_item_frost_legs`：腿部青色寒光、落雪 |
| `generic_slowed_cold` | 吹雪、颶風大太刀的緩速 | `NS_gen_item_cold_slow`：腿部淡藍冷光、下沉的霜點 |
| `maiden_frostbite` | 冰風暴之書、冬月的定身 | `NS_gen_item_ice_root`：腳邊霜光、冰電光 |
| `ignite_book_flames` | 火計之書的燒傷 | `NS_gen_item_ignite_burn`：琥珀火焰 |
| `sniper_headshot_slow` | 薪、法術書的緩速 | `NS_gen_item_headshot_slow`：腿部灰色重光、往下沉的記號 |
| `item_the_great_silver_armor_b` | 白糸威的致盲 | `NS_gen_item_blind`：頭上的暗霧 |
| `great_sword_of_drain_ring` | 吉光骨食的破甲 | `NS_gen_item_armor_cut`：往下沉的深紅記號、電光 |
| `necrolyte_base_attack_glow` | 菊一文字的物理增傷 | `NS_gen_item_phys_amp`：暗紫身光、下沉光點 |

- **重錄：** 第一輪錄影裡，助真、冰風暴定身、寒冷緩速、緩速標記太淡看不到，加強光暈與光點後重錄（`s1`～`s3`）。助真、千鳥、魂之大太刀三把刀的合成材料加起來超過 6 格，改成各錄一局（`r1a`～`r1c`）。
- **驗收圖：** `ingame_b162_items.jpg`，上方是觸發後第 45 格，最下排是加強後的四個。
- **畫面上的大火團不是這批的形狀：** 吉光骨食、戒杖刀兩格敵人身上的大火團，是吉光每秒燒傷都會播一次的 `axe_battle_hunger_flames`（這局 67 次，用共用的 `NS_gen_burn`），會一直疊上去。這個 cue 留到「其他」那批改成精簡版。
- **未錄到：** `flame_armor_burn`、`item_the_great_silver_armor_b`。致盲在錄影開始前就掛上了。

### 第 163 批：道具飛行體

8 個飛行體原本由規則分到共用的 `NS_gen_energy_bolt`、`NS_gen_frost_bolt`、`NS_gen_bullet`，改成各自的彈頭與尾跡（`K.flight`，會循環並跟著移動方向轉）：

| cue | 道具 | 改成 |
|---|---|---|
| `kisyosennfuyuzuki_bolt` | 桔梗仙冬月 | `NS_gen_item_fuyuzuki_bolt`：冰星彈頭、霜尾 |
| `storm_book_wind` | 狂風之書 | `NS_gen_item_storm_wind`：小的翠綠漩渦、短風痕（一次約 28 發，很精簡） |
| `saddle_throw` | 鞍切．一階 | `NS_gen_item_saddle`：旋轉的琥珀弧刃、塵尾 |
| `item_club_of_nebula_wave` | 星杵 | `NS_gen_item_nebula_wave`：紫色漩渦、星尾 |
| `ice_storm_blade` | 冰風暴之書的冰刃 | `NS_gen_item_ice_blade`：冰色弧刃、霜尾 |
| `blowgun_dart` | 吹箭 | `NS_gen_item_dart`：細小的綠色箭痕 |
| `commander_of_fan_wave` | 統率者鐵扇 | `NS_gen_item_fan_wave`：淡色弧刃、風痕 |
| `great_dragon_breath` | 巨龍 | `NS_gen_item_dragon_breath`：火焰彈頭、火星尾 |

錄影在 `target/fxgen/b163`，驗收圖 `ingame_b163_items.jpg`（觸發後第 4 格）。
- **狂風之書的黃色彗星不是這個 cue：** 第一輪看到滿畫面的黃白彗星，以為是風彈太亮，調精簡後重錄（`s2`），彗星卻沒有變化。這 28 個 cue 分別掛在 unit 41～68，也就是風彈本身；黃色彗星是前端給投射物單位的預設外觀，留在前端待查清單。第 162 批冰風暴那局的黃色彗星也是同一回事。

### 第 164 批：其他道具 cue

| cue | 道具 | 改成 | 實機 |
|---|---|---|---|
| `big_tachi_crit_blur` | 大太刀（暴擊準備好時） | `NS_gen_item_crit_ready`：刀上的白色閃光 | 已確認 |
| `blowgun_shot` | 吹箭（發射） | `NS_gen_item_blowgun_shot`：前方的小綠煙、火花 | 已確認 |
| `ninja2_burrow_crater` | 下忍（鑽地） | `NS_gen_item_burrow`：地面揚起的塵土 | 未錄到 |
| `black_hole_loop` | 戒杖刀 | `NS_gen_item_black_hole`：暗紫色轉動的漩渦 | 已確認 |
| `dragon_knight_breath_fire` | 星杵 | `NS_gen_item_nebula_breath`：前方的火焰掃擊（`K.slash`） | 有觸發，畫面上看不清 |
| `axe_battle_hunger_flames` | 吉光骨食、大炎上之書（每秒燒傷） | `NS_gen_item_hunger_flame`：兩道小火苗，很精簡 | 已確認，不再疊成大火團 |
| `item_the_great_sword_of_hurricane` | 鐵碎牙．妖刀（風場） | `NS_gen_item_hurricane_field`：四道繞圈的風痕 | 已確認 |
| `viper_poison_debuff` | 魂之大太刀（定身） | `NS_gen_item_soul_root`：腳邊綠光、電光 | 未錄到 |
| `new_moon_debuff` | 新月大太刀（視野標記） | `NS_gen_item_new_moon`：頭上的暗紫霧 | 未錄到 |

- **燒傷火團：** `axe_battle_hunger_flames` 每秒播一次。原本用共用的 `NS_gen_burn`，會在敵人身上疊成大火團（第 158、162 批的畫面），現在改成兩道小火苗。
- **registry 清理：** `new_moon_debuff` 原本在第 14 批就有一列，這次刪掉舊列，只留新列。
- **錄影：** 在 `target/fxgen/b164`。薪那局第一次 client runtime 沒等到就緒就結束，換目錄重錄（`r2b`）。驗收圖 `ingame_b164_items.jpg`：上排是觸發後第 8 格，下排是第 30 格與黑洞。

### 第 165 批：最後 12 個道具 cue（先分類）

這 12 個原本不在需求表內，這批先分類、補進表，再改成專屬形狀。

| cue | 道具 | 分類 | 改成 | 實機 |
|---|---|---|---|---|
| `ronin_jitte_shield` | 浪人十手 | 增益狀態 | `NS_gen_item_jitte_shield`：鋼色護殼、光點 | 有觸發，看不清 |
| `reito_lantern_wave` | 靈都宮燈 | 光束／連線 | `NS_gen_item_lantern_wave`：從宮燈連到單位的暖光 | 有觸發，偏淡 |
| `supressor_armor` | 魔除護符 | 增益狀態 | `NS_gen_item_suppress`：深紅身光、電光 | 未錄到 |
| `zimbabwe_shield` | 闇牙黃泉津 | 增益狀態 | `NS_gen_item_zimbabwe`：綠色護殼、光點 | 有觸發，看不清 |
| `hurricane_pike` | 改良和弓 | 單體命中 | `NS_gen_item_pike`：翠綠漩渦、往外的風痕 | 有觸發，偏淡 |
| `perceive_wine` | 平蜘蛛釜 | 增益狀態 | `NS_gen_item_wine`：頭上金星、暖光 | 已確認 |
| `gleipnir_root` | 大千鳥十文字槍 | 減益狀態 | `NS_gen_item_gleipnir_root`：金色電光、腳邊金光 | 已確認 |
| `gleipnir_projectile` | 大千鳥十文字槍 | 飛行體 | `NS_gen_item_gleipnir_shot`：金星彈頭、電光尾 | 已確認 |
| `frozen_ring_burst` | 冰爆之書 | 自身施放 | `NS_gen_item_frozen_book`：青色閃光、霜星、冰片 | 有觸發，看不清 |
| `earth_splitter_cast` | 土牆之書 | 其他 | `NS_gen_item_earth_wall`：牆邊裂地、揚塵 | 未錄到 |
| `a07t2` | 怒雷之書、兵法雷之卷 | 單體命中 | `NS_gen_item_thunderbook`：從上方落下的藍白雷 | 已確認 |
| `mass_teleport_target` | 轉移大太刀 | 其他 | `NS_gen_item_teleport_target`：紫色光柱、往上的光點 | 未錄到 |

錄影在 `target/fxgen/b165`，驗收圖 `ingame_b165_items.jpg`（觸發後第 8 格）。怒雷之書那格施放者腳下的淡色圈，是前端 `thunderbolt_charged` 的增益佔位環（`route=ring`），不是這批的形狀。

## 道具特效總結（第 153～165 批）

原本 117 個道具 cue 中，除了 `item_money_bag/general_sell`（賣出）與 `brave_ring_slam_gesture`（手勢）這兩個本來就沒有畫面，其餘都已改成專屬形狀。第 165 批 commit 後才發現漏了 `a12t2`（浪人十手被英雄打中時擲回的十手），補在第 166 批：`NS_gen_item_jitte_throw`，旋轉的鋼色弧刃，尚未錄到。只有範圍技畫邊界圈，其他都不畫圈。

- **範圍技的邊界讀實際半徑：** 共 22 個範圍 cue 的觸發處補上 `radius`（第 153～155、158 批），邊界圈長到 `User.Radius`。觸發處的變更都經 `land_to_live` 放回，items.dll 已重建。
- **光環的邊界是固定值：** 火鎧、白糸威光環是狀態 cue，前端 `SyncStatusCue` 不傳半徑，邊界用道具自己的半徑。火鎧的實際半徑依道具在 350～500 之間，目前取 400。讓光環讀實際半徑要改前端，已列入待查，道具批次之後再處理。
- **需求表修正：** 凍雲、備前改成範圍；圖騰回復、小兵增益改成增益狀態；最後 12 個新分類補進表。

**沒錄到的（道具 spotlight 沒觸發）：**
- `dropped_tango_aura`：要有己方小兵。
- `magic_talisman_block`：要被敵方法術打中。
- `fire_scroll_overhead`。
- `flame_armor_burn`。
- `item_the_great_silver_armor_b`、`magic_talisman_protection`：錄影開始前就掛上了。
- `item_spell_book_glow`。
- `ninja2_burrow_crater`。
- `viper_poison_debuff`。
- `new_moon_debuff`。
- `supressor_armor`。
- `earth_splitter_cast`。
- `mass_teleport_target`。

**有觸發但偏淡或看不清：**
- `dragon_knight_breath_fire`（星杵的火焰掃擊）。
- `ronin_jitte_shield`。
- `zimbabwe_shield`。
- `frozen_ring_burst`。
- `reito_lantern_wave`。
- `hurricane_pike`。

**前端畫的、不在這輪範圍，留在前端待查清單：**
- 增益佔位環（`route=ring`），例如 `art_of_war_aura`、`thunderbolt_charged`、各種 lockout。
- 投射物單位的預設黃色彗星，例如狂風之書、冰風暴之書。
- 引導進度環。
- 讓狀態 cue 帶光環半徑（`SyncStatusCue`）。

## 第 167 批：ALICE 材質移植試做（單體命中、減益狀態、自身施放）

依 `docs/character_pipeline/vfx-alice-reference-map.md` 的前 25 種材質，先移植 7 張 ALICE 貼圖，改寫 kit.lua 三種型別，各套一個實機會觸發的系統，與 ALICE 參考特效並排比對。

- **貼圖來源：** ALICE 未 cook 的 `.uasset` 內嵌來源圖是 Oodle 壓縮，無法直接取用。改從 `Saved/Cooked/.../TPS/Art/FX/Textures` 的 cooked `.uexp`／`.ubulk` 解出 mip 0（加 DDS 檔頭後解碼），存成 `omfue/SourceArt/CueReferences/gen-cue-fx_alice_*.png`：glow、flare_01、flare_02、flare_03、flare_08、spark_streak、smoke（8 欄序列圖）。
- **材質：** `scripts/fx_family.lua` 的 IMAGES 新增 `alice_*`，由 omoba 自己的 DreamShader 建 `MI_fx_alice_*`／`MIG_fx_alice_*`；`scripts/fx_gen/instances.lua` 新增 `gen_alice_glow`、`gen_alice_flare_01/02/03/08`、`gen_alice_spark`、`gen_alice_smoke`（都是 `M_OmFxSprite` 實例）。沒有搬 ALICE 的 `.dfs` 或材質。
- **kit.lua 新型別：**
  - `K.ahit`（參考 NS_Basic_Hit）：光芒先放大再縮回，亮度在壽命 1/5 處衝到 10 倍；後面一層柔光，再加一顆變大的小星芒與往外甩的火花。
  - `K.adebuff`（參考 NS_Debuff_Chill／Poison）：身上慢速冒的煙序列圖、閃爍的小光芒、飄落或飄升的細光點；循環。
  - `K.acast`（參考 NS_Shibako_CastSpell）：250 cm 亮光、300 cm 星芒光爆、往上甩的 20 道火花、一團煙、淡淡的餘光。
- **套用：**

  | 型別 | 系統 | 觸發的 cue |
  |---|---|---|
  | 單體命中 | `NS_gen_fx_hit` | 每次受到傷害（前端 `fx_hit`） |
  | 減益狀態 | `NS_gen_a34_frostbite`、`NS_gen_frost_status` | `a34e_frost`、`a34r_frost`、`a29r_frost_fx` |
  | 自身施放 | `NS_gen_a34_frost_cast` | `a34w_cast`、`a34r_cast`、`a34t_refresher` |

- **實機調整：** 第一次錄影時，光暈與星芒在亮地面上幾乎被洗掉，只看得到亮度 5 以上的火花。之後把三種型別的光暈與星芒調亮 2.5～3 倍，冰凍狀態的煙、閃光與光點也調亮。`a29r_frost_fx` 要敵人在光環內花費法力才會觸發，這局沒錄到，它和 a34 冰凍共用同一型別。
- **`NS_gen_fx_hit` 重建：** DreamFX 的建置安全檢查擋下了這次重建，因為舊火花的兩個亂數範圍會被換掉。那正是這次要改的值，所以只對這一個檔案用 `-Force` 重建。
- **驗收：** 錄影在 `target/fxgen/b167/omatsu_r3`。並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b167_alice_compare.jpg`：左邊是 ALICE 目錄截圖，右邊是實機畫面。
  - 命中：敵人胸前出現橙色光球，與 ALICE 的紅色光球同型。
  - 冰凍：橫向閃光加下落冰晶，和 ALICE Chill 一樣偏淡。
  - 施法：星芒光爆加上甩火花，與 ALICE 施法同型。

## 第 168 批：飛行體改 ALICE 型別，減益加暗底

依巡檢決定，形狀類別的擴大順序是：飛行體、斬擊或光束、範圍與爆炸、增益狀態、位移、召喚。這一批是飛行體，並且順手修冰凍減益太淡的問題。

- **新貼圖：** 從 ALICE 的 cooked 檔解出 4 張，貼圖上限是 512。
  - `alice_modglow`：T_Glow_01 的 G 通道，拿來墊暗底。
  - `alice_flame`：T_Flame_04 的 R 通道，4×4 火焰序列。
  - `alice_star4`：T_Flare_09 的 B 通道，四芒星。
  - `alice_flameloop`：T_SmallFlameLoop002 的 R 通道，8×8 小火焰循環。
- **新材質實例：** `gen_alice_dark`、`gen_alice_flame`、`gen_alice_star4`、`gen_alice_flameloop`。
- **`K.aflight`：** 參考 NS_Shibako_SubProjectile_Ice／Fire、NS_Mob_CommonProjectile、NS_Lea_Arrow。由下而上的分層：
  1. 暗色柔影 `NE_Dark`
  2. 亮核 `NE_Core`
  3. 轉動的四芒星 `NE_Star`
  4. 尾跡：有 `o.streak` 時用本地的 `NE_Tail` 加 `NE_Streak`，否則用世界座標的 `NE_Trail`
  5. 甩出的火花 `NE_Sparks`
  6. 可選的火焰序列 `NE_Flame`
- **套用的系統：**
  - `NS_gen_a34w_frost_shard`（阿松 Q 寒霜彈）
  - `NS_gen_a29w_arrow`（石田三成 Q 袖毒矢）
  - `NS_gen_projectile`（所有投射物共用，帶火焰序列）
- **`K.adebuff` 改動：** 地面加一片 230 cm、50% 的暗色柔影 `NE_Dark`。顏色照通則壓低弱的通道，冰凍從 {1.2, 2.0, 2.8} 改成 {0.3, 1.4, 4.0}。
- **過程中的修正：**
  - **世界座標尾跡斷成珠子：** 飛行體一格就飛過幾百 cm，世界座標的拖尾每一格只在同一點生成，連成一串珠子。改成沿飛行方向平躺的光帶。
  - **飛行方向：** 有 `TrackFlightFx` 起訖插值的飛行沒有 Holder，`bFxFaceMotion` 不會轉向。`User.To` 也不一定是終點，冰彈的 To 在施法者那一端。最後改用 Niagara 的 `Engine.Owner.Velocity` 定方向，尾巴長度隨速度縮放。
  - **暗底的 Modulate 材質：** 照 ALICE 的 M_Basic_Modulate 寫了一個 Modulate 母材質，實機完全沒有效果，所以刪掉了。改用通則原本的寫法：用 `M_OmFxSprite`，粒子色給近黑，半透明疊上去。T_Glow_01 的暗區太集中，所以 Gain 設成 4。
  - **建置安全檢查：** `NS_gen_projectile` 舊火花的壽命範圍要換掉，被安全檢查擋下，所以只對這一個檔案用 `-Force`。`MI_gen_alice_dark` 換母材質後被判定為手改，刪掉它的 `.uasset` 後從文字源重建；這個檔案是本批自己產生、未被版控的。
- **驗收：** 共錄 5 輪，最後一輪在 `target/fxgen/b168/*_r5`。並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b168_alice_compare.jpg`。
  - **冰彈：** 亮核、四芒星，加一條指向施法者的連續光帶，和 ALICE SubProjectile_Ice 同型，通過。
  - **毒箭：** 核心與星芒有出來；第五輪沒有尾巴，第四輪有。
  - **冰凍：** 腳下有淡淡的暗圓，比第 167 批清楚，但還不夠。

**待查清單（第 168 批）：**
- **毒箭尾巴時有時無：** 第四輪有、第五輪沒有。推測這支箭飛行期間 `Engine.Owner.Velocity` 有時是 0，可能和元件被 `SetWorldLocation` 移動、Niagara 沒有算出速度有關。
- **冰凍暗底仍偏淡：** 50% 的暗圓在亮草地上只看得出一點。要再加深，或在地面加回一層冰霜色的實心圓。
- **`NS_gen_projectile` 沒在錄影裡確認：** 共用投射物這兩局沒有可辨識的畫面，之後錄到再看。

## 第 169 批：斬擊改 ALICE 型別（NS_WG_Slash_Hitmark）

- **參考的選擇：** ALICE 的斬擊參考（FlySlash_L1、CycloneSlash、DeepOne_Claw）都是網格模型做的弧形刀光，要先移植網格與材質，量太大。NS_WG_Slash_Hitmark 全用 sprite，俯視看得清楚，所以照它做。需求表裡沒有獨立的斬擊類，英雄的斬擊都記在單體命中。
- **新貼圖：** `alice_round`。ALICE 的 MI_Round_01 是 M_BasicShape 程序生成的圓，沒有貼圖；這裡照它的形狀畫一張：中心亮、往邊緣變暗的圓盤（(1−r)^0.8），拉長後兩端會變尖。材質實例是 `gen_alice_round`。
- **`K.aslash`：** 每一道斬痕有三條線，都會沿斬向急速伸長：長度在前 35% 的時間從 0.1 長到 1，緩出曲線；寬度從 0.5 長到 1。
  - 暗線：近黑、60%，墊在最底下。
  - 亮線：亮度 4 倍。
  - 光芒線：用 `gen_alice_flare_02`。

  最後甩出 5 顆光點。斬痕是對著鏡頭的 sprite，用 `rots` 在畫面上轉角度，所以不管攻擊從哪個方向來，看起來都一樣。
- **套用：**

  | 系統 | 用在哪裡 | 斬痕 |
  |---|---|---|
  | `NS_gen_c24w_slash` | 柳生 Q | 兩道交叉，翠綠 |
  | `NS_gen_c24_hit` | 柳生 W、E 命中 | 一道 |
  | `NS_gen_a13t_slash` | 服部 R 煙霧中的攻擊 | 紫色 X |

- **驗收：** 第 1 輪就通過，錄影在 `target/fxgen/b169/*_r1`。並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b169_alice_compare.jpg`，ALICE 那邊是細長斬線加光點，omoba 三個斬擊都同型。

## 第 170 批：範圍爆炸改 ALICE 型別

- **參考：** NS_Lea_ElectricBall_Explosion 是一大片 0.1 s 閃光，加一片 Flare_15（貼圖是 T_Flare_08，已移植）；NS_Mob_013_Virus_Explosion 是能量泡膨脹後碎成泡泡碎片。NS_Elite_IceExplosion002 和 ElectricBall 的目錄截圖幾乎是空的，比對只用 Virus_Explosion。MI_Flare_10 用的 T_Flare_07 沒有 `.ubulk`（資料在 `.uexp` 內），這次沒解，閃光改用已移植的柔光。
- **新貼圖：** `alice_bubble`，取 T_Bubble 的 G 通道（ALICE 的 MI_Bubble_002），8×8 的泡泡團膨脹後破掉的序列。材質實例是 `gen_alice_bubble`。
- **`K.aarea`：**
  - 地面先墊一片範圍大小的暗影。
  - 範圍大小的柔光閃一下，0.12 s。
  - 320 cm 的 flare_08 星芒，0.15 s。
  - 12～16 團泡泡從中心水平往外甩，停在邊緣附近。
  - 24 道火花。
  - 真實半徑（`User.Radius`）的邊緣環。
- **套用：** 冰山之襲 `NS_gen_a34e_iceberg`（335）、伊賀爆發 `NS_gen_a13r_iga_burst`（225）。這兩個 cue 實際都會打到範圍內所有人，所以需求表從「單體命中」改成「範圍（圓）」，才能畫邊緣環。
- **錄影過程：** 共 3 輪。
  - 第 1 輪：泡泡用球形發射，阻力又大，堆在目標頭上。
  - 第 2 輪：改成圓環發射，泡泡還是往上飄。原因是 FromPoint 從原點算方向，而發射點在原點上方 80 cm。
  - 第 3 輪：直接寫水平速度，泡泡往四周甩到邊緣，通過。
- **驗收：** 錄影在 `target/fxgen/b170/*_r3`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b170_alice_compare.jpg`。

**待查清單（第 170 批）：** 範圍的地面暗影在亮草地上看不出來，和第 168 批的冰凍暗底是同一個問題。T_Glow_01 的亮區太集中，`gen_alice_dark` 在範圍尺寸下只有中心一小塊會變暗。要換一張邊緣較平的圓盤圖，例如 `alice_round`，或另做一張實心柔邊圓。

## 第 171 批：增益狀態改 ALICE 型別

- **參考：** NS_SmokeBuff_L 是腳下的淡煙加上上升的三連 V 形箭頭；NS_Item132_Heal 是往上飄的補血十字加閃爍的小光芒。NS_Shield 和 NS_Barrier 是網格模型做的護罩，這次不搬。
- **新貼圖：**
  - `alice_cross`：T_Symbol_06 的 R 通道，補血十字。
  - `alice_chevrons`：T_Symbol_15 的 R 通道上下翻轉，變成往上指的三連 V 形箭頭。
- **暗底換貼圖：** `gen_alice_dark` 從 T_Glow_01 換成 `alice_round` 圓盤，Gain 1.6。這會影響第 168～170 批所有用到暗底的系統。
- **`K.abuff`：**
  - 地面：暗色圓盤（210 cm、40%），加一片會呼吸的柔光。
  - 腳下：慢慢冒的煙。
  - 符號：`o.symbol` 從腳邊升起並淡入淡出。補血用十字，加速或增強用箭頭。
  - 身上：閃爍的小光芒。
- **套用：**
  - `NS_gen_aura_motes`：所有增益共用的 `fx_buff_generic` 和多個自動對應的光環 cue，用 cue 自己的顏色。
  - `NS_gen_a34t_rapid_cool`：阿松 R。
  - `NS_gen_c24e_chill`：柳生 W 加速。
- **驗收：** 第 1 輪就通過，錄影在 `target/fxgen/b171/*_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b171_alice_compare.jpg`。三個增益都看得到往上飄的箭頭，和 ALICE 同型。

**待查清單（第 171 批）：** 換成圓盤貼圖之後，暗底在亮地面上仍然看不太出來，第 168、170 批同一問題還沒解。下一步可以試：
- 把暗底的 alpha 提高到 0.7 以上；
- 改用不透明度較高的實心柔邊圓；
- 或改成照通則「先壓暗、再疊飽和色」的整片地面色塊。

## 第 172 批：位移（閃現落地）改 ALICE 型別

- **參考：** NS_Shibako_Dodge：暗底、一大片 600×500 的 Flare_02 光爆（0.2 s）、柔光、15 道火花、一團煙、幾顆 Flare_16 光點。NS_Koraku_Special_DashWind 的風是網格模型、拖尾是 ribbon，這次不搬。這批沒有新增貼圖，全用已移植的材質。
- **`K.adodge`：**
  - 地面一片暗色圓盤，200→260 cm。
  - 600×500 的 flare_02 光爆，先放大再縮回。
  - 200 cm 柔光、15 道火花、一團煙。
  - 4 顆四芒星停留閃爍。
- **套用：** 服部 W 的 `NS_gen_a13w_poof`（blink_dagger_start／end），以及閃現鞋落地的 `NS_gen_item_blink_land`（flash_ring_end）。出發端沿路的殘影是 `K.dash`，維持原樣。`NS_gen_item_blink_land` 舊火花的壽命範圍要換掉，被建置安全檢查擋下，只對這一個檔案用 `-Force`。
- **驗收：** 錄 2 輪。
  - 第 1 輪服部：`blink_dagger_start` 和 `blink_dagger_end` 在同一格對本體與兩個幻影觸發，畫面上完全沒有特效。推測施法時本體隱身 0.8 秒，前端的 `TickCueFx` 遇到持有者隱藏就把特效關掉。這是前端行為，不在這次「只改外觀」的範圍內。
  - 第 2 輪改錄閃現鞋，落地處出現大片青色星芒光爆，通過。錄影在 `target/fxgen/b172/flash_r2`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b172_alice_compare.jpg`。

**待查清單（第 172 批）：** 服部 W 的閃現特效看不到。若要修，需要前端讓隱身單位上的一次性 cue 繼續播放，或把這兩個 cue 改成播在地面位置。這是前端 C++ 或 cue 規則的修改，不只是外觀。

## 第 173 批：召喚改 ALICE 型別

- **參考：** NS_Lea_Drone_Spawn 是圓筒網格光帶、180 cm 的 0.2 s 亮光，加上升的 Flare_23 星芒；NS_Mob_Appear 是依高度生成的圓筒光。圓筒在這裡用一張拉高的 `alice_round` sprite 代替，不搬網格。這批沒有新增貼圖。
- **`K.asummon`：**
  - 地面：暗色圓盤加一片柔光。
  - 光柱：360 cm 高，前 0.3 s 長高，之後慢慢變細淡出。
  - 180 cm 亮光，0.2 s。
  - 四芒星沿光柱上升，前 0.6 s 每秒 15 顆。
  - 16 道火花往上甩。
- **套用：**
  - `NS_gen_b01e_muster`：雜賀孫市 W 召來鐵砲手，琥珀色。
  - `NS_gen_a04w_summon`：竹中重治召喚水式神，水藍色。

  `NS_gen_b01e_muster` 舊火花的壽命範圍要換掉，被建置安全檢查擋下，只對這一個檔案用 `-Force`。
- **驗收：** 第 1 輪就通過，錄影在 `target/fxgen/b173/*_r1`。並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b173_alice_compare.jpg`，鐵砲手和式神都從光柱中出現，星芒沿光柱上升。

## 第 174 批：修暗底，處理毒箭尾巴

- **暗底：** `gen_alice_dark` 的 Gain 從 1.6 調到 2.5，讓圓盤內部更平、更大片；各型別的暗底也調濃。

  | 型別 | 改動 |
  |---|---|
  | 減益 | 300 cm、90% |
  | 增益 | 280 cm、85% |
  | 範圍 | 80% |
  | 閃避、召喚 | 85% |
  | 飛行體 | 60% |

  錄 2 輪（`target/fxgen/b174/*_r1`、`*_r2`）。第 1 輪範圍爆炸的整片壓暗已經清楚，減益暗圓仍偏小；第 2 輪把狀態類放大後，冰凍減益與增益腳下都有明顯的暗圓，通過。前後對照圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b174_dark_base.jpg`。
- **毒箭尾巴：** `lib.lua` 的 emitter 新增 `interp` 選項，寫成 Niagara 的 `InterpolatedSpawning = Interpolation`：世界座標的粒子會沿上一格到這一格的移動路徑分布。`K.aflight` 在有 `streak` 時多一條不靠速度的插值拖尾 `NE_Path`（300/s、0.15 s）。
  - 冰彈：兩種尾巴都有。
  - 毒箭：仍然沒有尾巴，新加的插值拖尾也沒出現。推測毒箭特效附著在投射物單位上，這個單位每格以 teleport 方式移動，Niagara 因此重設上一格的位置：速度是 0，也沒有路徑可以插值。冰彈則是前端 `TrackFlightFx` 用 SetWorldLocation 平滑移動。

**待查清單（第 174 批）：**
- **毒箭尾巴：** 要前端改投射物單位的移動方式（不用 teleport），或在移動時把位移傳給特效。這是前端的修改，不只是外觀，交給主對話決定。
- **服部 W 閃現：** 隱身單位上的特效要不要顯示，屬於可見規則，主對話已記進待使用者決定的清單，這裡不改。

## 第 175 批：推廣 ALICE 型別到 7 個最常用的共用系統

依 DefaultGame.ini 裡各系統被多少 cue 使用排序，先處理最前面還沒轉換的 7 個共用系統。

| 系統 | cue 數 | 改用 | 外觀 |
|---|---|---|---|
| `NS_gen_slow` | 15 | `K.adebuff` | 下落的 V 形箭頭；新貼圖 `alice_chevrons_down`，T_Symbol_15 原方向 |
| `NS_gen_stun` | 6 | `K.adebuff` | 頭頂四芒星閃爍，加 3 顆繞圈（`K.orbit`），參考 NS_Debuff_Stun |
| `NS_gen_poison_status` | 5 | `K.adebuff` | 綠煙，泡泡往上飄，參考 NS_Debuff_Poison |
| `NS_gen_silence` | 3 | `K.adebuff` | 紫色，十字從頭頂往下落 |
| `NS_gen_guard` | 2 | `K.abuff` | 上升箭頭，用 cue 自己的顏色 |
| `NS_gen_nova_pulse` | 4 | `K.ahit` | 單一目標或計時的小命中 |
| `NS_gen_b04w_fire_hit` | 3 | `K.ahit` | 火焰色光芒，參考 FireHit |

- **`K.adebuff` 新選項：**
  - `symbol`／`symbol_up`：從頭頂落下或從腳邊升起的符號。
  - `flare_mat`／`flare_size`／`flare_z`：改用別的光芒材質、大小與高度。
  - `extra`：額外加的 emitter。
- **驗收：** 錄 6 位英雄，錄影在 `target/fxgen/b175/*_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b175_alice_compare.jpg`。
  - 通過：暈眩（五右衛門 R）、中毒（石田 Q）、護盾（五右衛門 E）、沉默（柳生）、減速（九鬼 W）。
  - 火焰命中和伊達政宗本身的火焰拖尾疊在一起，看不出差別。
  - `nova_pulse` 這幾局沒有觸發，還沒實機確認。

## 第 176 批起：用覆寫表把 ALICE 型別推廣到其餘特效

剩下約 740 個系統，大多只被 1～2 個 cue 使用。逐一改各英雄檔的函式太慢，改成新增 `scripts/fx_gen/effects_alice.lua`，在 `effects.lua` 最後載入。
- **型別：** 依需求表（`2026-11-12-vfx-shape-needs.tsv`）的分類決定。

  | 需求分類 | 型別 |
  |---|---|
  | 單體命中 | `K.ahit` |
  | 減益狀態 | `K.adebuff` |
  | 增益狀態 | `K.abuff` |
  | 自身施放 | `K.acast` |
  | 範圍（圓）、自身周圍範圍（圓） | `K.aarea` |
  | 飛行體 | `K.aflight` |

- **顏色：** 沿用 registry 的 tint，照通則把最強的通道拉到 4，較弱的通道依 (t / max)^2.5 壓低。
- **暫不轉換：** 光束、光環、位移軌跡、隱藏狀態、數字類閃光。
- **分批：** 每批一位英雄，一局錄影就能驗證這位英雄所有改過的系統。

### 第 176 批：大谷吉繼（A12）8 個系統

| 型別 | 系統 |
|---|---|
| 飛行體 | `a12f_arrow` |
| 範圍 | `a12r_awe`、`a12w_flash`、`a12w_pull` |
| 減益 | `a12r_daze`，星芒 |
| 命中 | `a12w_hit` |
| 施放 | `a12d_ready`、`a12t_cast` |

第 1 輪就通過。錄影在 `target/fxgen/b176/otani_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b176_alice_compare.jpg`，上排是 ALICE 參考，下排是實機畫面。

### 第 177 批：佐久間盛政（A24）8 個系統

| 型別 | 系統 |
|---|---|
| 範圍 | `a24_blood_spray`、`a24d_shield`、`a24r_cast`、`a24t_slam`、`a24w_impact` |
| 命中 | `a24e_strike` |
| 飛行體 | `a24w_shot` |
| 施放 | `a24w_cast` |

- **第 1 輪：** 護盾光、R 施放、噴血這些「自身周圍範圍」的 cue 其實沒有傳真實半徑，都畫成 500 cm 的預設邊緣環和大片暗影，好幾個疊在一起很雜亂。
- **修正：** `K.edge` 加 `only_real`，邊緣環的透明度乘上 step(1, User.Radius)，沒有半徑就不畫。覆寫表的範圍型別一律打開 `only_real`，預設大小從 500 cm 改成 320 cm。
- **第 2 輪：** 每個爆發都是身體大小，加上泡泡與暗影，沒有多餘的圈，通過。錄影在 `target/fxgen/b177/sakuma_r2`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b177_alice_compare.jpg`。

### 第 178 批：風魔小太郎（B02）5 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `b02w_haze`（Q 朧） |
| 增益 | `b02d_stealth`（迷蹤步） |
| 施放 | `b02d_vanish` |
| 減益 | `b02r_trap`（E 陷阱定身）、`b02t_crackle`（R 四方導雷） |

- **退回：** 原本也轉了另外 3 個，錄影後退回原樣。
  - `b02e_flame`、`b02e_trail`：W 熾烈之徑在腳下留下的火焰。需求表把它們歸成增益，轉換後只剩一片暗圓，語意不對。
  - `b02r_shuriken`：這局錄影看不到它飛行，無法確認。
- **驗收：** 錄影在 `target/fxgen/b178/fuma_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b178_alice_compare.jpg`。

### 第 179 批：竹中重治（A04）8 個系統

| 型別 | 系統 |
|---|---|
| 減益 | `a04d_chill`、`a34w_ice_block`（凍結）、`a04t_snowed` |
| 施放 | `a04r_crystal_nova`、`a04t_call` |
| 增益 | `a04r_frost_shield`（E 霜之庇護） |
| 範圍 | `a04t_gust`、`a04t_snow_field`（R 吹雪，邊緣在真實的 835 半徑） |

覆寫表的產生工具從這批起，會跳過 cue 名稱含 trail、path、ground、number、sound、voice 的系統，避免再把地上的痕跡當成增益（第 178 批的教訓）。第 1 輪就通過，錄影在 `target/fxgen/b179/takenaka_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b179_alice_compare.jpg`。

### 第 180 批：織田信長（A25）8 個系統

| 型別 | 系統 |
|---|---|
| 施放 | `a25d_tenka`、`a25w_cast` |
| 範圍 | `a25t_tornado`、`a25e_thorns`（W 厄災之棘，真實半徑邊緣）、`a25t_cast` |
| 增益 | `a25t_barrier` |
| 飛行體 | `a25w_bolt` |
| 命中 | `a25w_hit` |

第 1 輪就通過。Q 導雷的速度是 3500，一兩格就飛到，錄影只看得到施放與命中。錄影在 `target/fxgen/b180/oda_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b180_alice_compare.jpg`。

### 第 181 批：大熊朝秀（B26）8 個系統

| 型別 | 系統 |
|---|---|
| 施放 | `b26e_swell`、`b26t_burst`（R 當者披靡） |
| 範圍 | `b26d_clap`、`b26w_pulse`（Q 蓄力波，真實 500 半徑邊緣） |
| 增益 | `b26e_fury`（W 血性狂怒）、`b26t_wings`、`b26w_charge` |
| 命中 | `b26w_burn` |

第 1 輪就通過，錄影在 `target/fxgen/b181/okuma_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b181_alice_compare.jpg`。

### 第 182 批：毛利元就（B05）8 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `b05e_bolt`（W 天雷擊）、`b05r_bolt` |
| 範圍 | `b05e_cast`、`b05e_precast`、`b05t_burst`（R 氣霸西國） |
| 減益 | `b05e_wrath`、`b05t_blind` |
| 增益 | `b05r_armor`（E 三矢之訓，全地圖友方的護甲增益） |

第 1 輪就通過。錄影在 `target/fxgen/b182/mori_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b182_alice_compare.jpg`。

### 第 183 批：最上義姬（B33）6 個系統

| 型別 | 系統 |
|---|---|
| 施放 | `b33e_bow`、`b33w_bow` |
| 減益 | `b33e_web`、`aura_sigil`（共用，另一個 cue 是 `c18d_aura_fx`，這局沒觸發） |
| 飛行體 | `b33e_web_bolt` |
| 增益 | `b33r_miasma` |

第 1 輪就通過，錄影在 `target/fxgen/b183/mogami_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b183_alice_compare.jpg`。

### 第 184 批：宇喜多秀家（A23）8 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `a23t_cast`、`a23w_burst`（Q 惡血咒爆發）、`a23w_inject` |
| 減益 | `a23e_chain`、`a23r_burn`、`a23t_yomi`（R 黃泉之焰） |
| 施放 | `a23e_break` |
| 命中（改型別） | `a23r_meteors` |

`a23r_meteors` 是 E 墜火，每 0.3 秒落一波火雨。第 1 輪照需求表用了範圍型別（0.8 s），每波都帶大光、邊緣環和泡泡，一層層疊起來，違反通則「週期扣血：每一層的壽命不超過間隔」。第 2 輪改成 220 cm 的單點命中，每波一個光芒，不再堆疊，通過。錄影在 `target/fxgen/b184/ukita_r1`、`ukita_r2`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b184_alice_compare.jpg`，最下排是火雨。

### 第 185 批：濃姬（A26）6 個系統

| 型別 | 系統 |
|---|---|
| 範圍 | `a26t_big_boom`、`a26t_small_boom` |
| 飛行體 | `a26t_bomb`、`a26t_small_bomb` |
| 增益 | `a26t_ready` |
| 命中 | `a26w_hit` |

這批被建置安全檢查擋下的，除了舊火花的壽命範圍，還有舊 `NE_Sparks` 的發射形狀（ShapeLocation）。它們都屬於被新型別換掉的同名 emitter，所以 `-Force` 的放行條件改成「遺失的值全部屬於舊的 `NE_Sparks`」，其他情況一律停下。第 1 輪就通過。畫面上的橘色虛線圈與紫色大圈是前端的施法提示和範圍提示，不是這批改的。錄影在 `target/fxgen/b185/nohime_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b185_alice_compare.jpg`。

### 第 186 批：明智秀滿（C02）6 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `c02t_riptide`、`c02_mirage_flash`、`c02t_execute_fail`、`c02w_hit` |
| 增益 | `c02e_hands`、`c02t_tempest` |

這局只觸發了 3 個 cue：Q 命中、W 幻移閃光、E 手上的增益箭頭，畫面都正常。`c02t_riptide`、`c02t_execute_fail`、`c02t_tempest` 沒有觸發，還沒實機確認；照先前的決定，沒錄到的不特別補錄，之後剛好錄到再確認。錄影在 `target/fxgen/b186/akechi_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b186_alice_compare.jpg`。

### 第 187 批：立花道雪（C07）5 個系統

| 型別 | 系統 |
|---|---|
| 自身施放 | `c07d_blow`、`c07e_spark` |
| 增益 | `c07d_shield` |
| 減益 | `c07e_fetter`、`c07t_static` |

第 1 輪就通過：W 雷電桎梏的施放閃光與敵人身上的減益光團、X 禦魔之盾的增益光柱都正常，R 雷神之怒的靜電減益也有出現。錄影在 `target/fxgen/b187/dosetsu_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b187_alice_compare.jpg`。

### 第 188 批：加藤段藏（C08）4 個系統

| 型別 | 系統 |
|---|---|
| 自身施放 | `c08w_hunt` |
| 命中 | `c08e_hit` |
| 增益 | `c08d_step` |
| 減益 | `c08t_inside` |

第 1 輪就通過：Q 血獵的施放光團、W 亂擊脫離的命中閃光、R 鬼吞之術的紫色減益漩渦、X 迷蹤步的增益暗底都正常。錄影在 `target/fxgen/b188/danzo_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b188_alice_compare.jpg`。

### 第 189 批：香宗我部親泰（C10）7 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `c10e_cast`、`c10e_drain`、`c10r_cleave`、`c10t_shake` |
| 減益 | `c10t_slowed`、`c10w_slowed` |
| 飛行體 | `c10w_wave` |

第 1 輪就通過：Q 黑龍波的飛行體與命中暗底、W 能量奪取的施放與吸取光團、R 無相天圓的震擊與緩速減益都正常。畫面上橘色的大虛線圈是前端的範圍提示，不是這批改的。`c10r_cleave` 這局沒有觸發，還沒實機確認。錄影在 `target/fxgen/b189/chikayasu_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b189_alice_compare.jpg`。

### 第 190 批：大友宗麟（C12）8 個系統

| 型別 | 系統 |
|---|---|
| 飛行體 | `c12w_missile`、`c12t_beam` |
| 命中 | `c12w_impact` |
| 自身施放 | `c12d_grid`、`c12t_charge` |
| 增益 | `c12r_mask`、`c12e_shield` |
| 減益 | `c12d_locator` |

第 1 輪就通過：Q 導彈的飛行體與命中、E 光學遮罩的增益、R 殲敵光線的蓄力與光束頭、X 定位導彈的施放光團與標記暗底都正常。`c12e_shield` 這局沒有觸發，還沒實機確認。錄影在 `target/fxgen/b190/sorin_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b190_alice_compare.jpg`。

### 第 191 批：阿市（C17）7 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `heal`、`c17w_break`、`c17e_bless_cast` |
| 增益 | `c17e_blessing`、`c17w_guard` |
| 減益 | `c17w_light_bind` |
| 範圍 | `c17r_flash` |

清單原本也把連線用的 `chain`（`runtime_tether`、`c17w_chain`）歸成增益。它其實是光束／連線，所以拿掉，之後和光束類一起處理。第 1 輪通過：W 祈勝光輝的施放與增益、E 神助一擊的範圍閃光都正常。`heal`、`c17w_break`、`c17w_guard`、`c17w_light_bind` 這局沒有觸發，還沒實機確認。錄影在 `target/fxgen/b191/oichi_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b191_alice_compare.jpg`。

### 第 192 批：德川家康（A01）6 個系統

| 型別 | 系統 |
|---|---|
| 範圍 | `a01w_divine`、`a01e_net_land` |
| 減益 | `a01e_bound` |
| 命中 | `a01r_strike` |
| 增益 | `a01w_favour` |
| 自身施放 | `a01d_restore` |

第 1 輪就通過，6 個 cue 都有觸發：
- Q 東照權現：範圍光與增益正常。
- W 天羅地網：落地範圍的金色邊緣落在技能的實際半徑上，束縛減益也正常。
- E 雷霆刃：命中正常。
- 回復：施放光團正常。

錄影在 `target/fxgen/b192/ieyasu_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b192_alice_compare.jpg`。

### 第 193 批：平手政秀（A10）5 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `a10e_hit_burst`、`a10w_phase_cast` |
| 飛行體 | `a10e_sword_wave` |
| 範圍 | `a10t_quake` |
| 增益 | `a10w_statue` |

第 1 輪的畫面正常，不過 R 震盪是持續施法，`a10t_quake_particles` 每 0.5 秒觸發一次。範圍型別的暗底會留 0.7 秒，泡泡最長 0.65 秒，觸發幾次之後就會疊黑。所以 `K.aarea` 加了 `tick` 選項，每一層的壽命都壓在一次間隔內：
- 暗底：0.9 × tick
- 泡泡：0.5～0.85 × tick
- 火花與邊緣：最多 min(0.5, 0.9 × tick)

這個 row 設成 `tick = 0.5`。這次改了 `NE_Bubbles` 的壽命範圍，它是 ALICE 型別自己產生的值，所以只對這一個檔案用 `-Force`。

第 2 輪通過。施法中段（第一次觸發後約 1.3 秒）只看得到一圈，沒有疊黑：`docs/acceptance/2026-11-09-vfx-gen/ingame_b193_quake_tick.jpg`。E 的劍氣與命中是普攻觸發的被動，所以出現在 Q 的時段裡。錄影在 `target/fxgen/b193/masahide_r2`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b193_alice_compare.jpg`。

### 第 194 批：森蘭丸（A31）4 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `a31t_split_hit`、`a31r_impact` |
| 飛行體 | `a31r_arrow`、`a31t_split_arrow` |

清單把 `a31r_arrow` 歸成減益，但它是 E 嵐矢飛行中的箭，所以改成飛行體。`a31t_storm`（R 五月雨，整段施法）與 `a31w_rain`（Q 響雨，持續 5 秒）是持續的範圍，ALICE 的範圍型別是一次爆發，套上去會縮短成 0.8 秒，所以移出這批，之後和持續範圍類一起處理。第 1 輪通過：E 嵐矢的飛行體與命中、R 分裂箭的飛行體都正常。分裂箭的命中（unit 14～16）落在鏡頭外的單位上，畫面上看不到。錄影在 `target/fxgen/b194/ranmaru_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b194_alice_compare.jpg`。

### 第 195 批：前田慶次（C05）5 個系統

| 型別 | 系統 |
|---|---|
| 命中 | `c05e_impact` |
| 飛行體 | `c05e_bolt` |
| 減益 | `c05r_shock` |
| 範圍 | `c05t_eclipse` |
| 增益 | `c05w_matsukaze` |

第 1 輪就通過，5 個 cue 都有觸發：
- Q 松風：增益正常。
- W 雷舞：追蹤雷電的飛行體與命中正常。
- R 瞬雷閃：落點範圍的紫色邊緣落在實際半徑 600 上。
- E 雷鳴豪槍：緩速減益的電光正常。

錄影在 `target/fxgen/b195/keiji_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b195_alice_compare.jpg`。

### 第 196 批：石川數正（A03）7 個系統

| 型別 | 系統 |
|---|---|
| 自身施放 | `a03e_from_spider`、`a03e_to_spider`、`item_lifesteal` |
| 增益 | `a03e_spider` |
| 減益 | `a03r_venom`、`a03w_infest` |
| 飛行體 | `a03w_gu` |

清單把 `a03t_swarm`（R 蟲嗜群列）歸成飛行體。它其實是向前滾動、半徑 300～400 的大片蟲群，不是單一飛行體，所以移出這批，維持原樣。`item_lifesteal` 是道具共用的吸血特效。第 1 輪通過：Q 計步蠱的飛行體與寄生減益、W 蜘蛛化型的變身施放與增益、R 的毒減益、吸血回饋都正常。錄影在 `target/fxgen/b196/kazumasa_r1`，並排比對圖是 `docs/acceptance/2026-11-09-vfx-gen/ingame_b196_alice_compare.jpg`。
