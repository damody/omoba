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
