# 全遊戲共用特效設計（第 3 節）

依 `docs/character_pipeline/vfx-requirements-all-heroes.md` 第 2、3 節、`docs/character_pipeline/vfx-design-method.md`（含 7.5 與 7.6 精緻度驗收軸）以及使用者 2026-12-20 指示（**「不要用序列圖，應該要用一張圖加程序計算」**）設計與重做全遊戲共用的 18 項特效（共 20 個 cue id、18 個 `NS_gen_*` 系統 + 隱形材質）。

- **母材質：** `omfue/DShader/Omoba/VFX/Fx/M_OmFxProc.dss`（單張 512×512 貼圖 ＋ 雙尺度滾動雜訊程序計算，`frac` 無縫取樣）、`M_OmFxShape.dss`、`M_OmFxDark.dss`、`M_OmStealthOverlay.dss`
- **材質實例：** `scripts/fx_gen/instances.lua`（`proc_*` 實例，全數 `Cols = 1` 單張 512×512 貼圖，0 序列圖）
- **特效原始碼：** `scripts/fx_gen/effects_shared.lua`（由 `effects.lua` 載入，覆寫舊版序列圖／單層共用系統，並在 `effects_alice.lua` 移除對 `NS_gen_heal` 的 `Basic_Hit` 誤覆寫）
- **Cue 登記：** `scripts/fx_gen/registry.lua`、`scripts/fx_gen/hdr_check.lua`（全數納入 `CAPPED_SYSTEMS`，HDR 最終通道 ≤ 1.8）
- **前端觸發接線（經 `land_to_live`）：** `OmStatusLook.h/.cpp`、`OmTooltipCatalog.h/.cpp`（讀取 v3 `visibility`／`states`／`tags`，支援 `slow` 標籤與排除 `debuff`／`hidden` 誤套通用增益）、`OmUnitActor.h/.cpp`（狀態特效同 `CueId` 去重、隱身進出事件、擊退擊飛落地事件）、`OmWorldBridgeActor.h/.cpp`（單幀回魔 ≥4% 觸發 `fx_mana`）、`OmStatusLookTests.cpp`

---

## 一、架構原則：單張貼圖 ＋ 程序計算（零序列圖）

舊版共用狀態與死亡特效（`fx_buff_generic`、`fx_slow`、`fx_stun`、`fx_silence`、`fx_death`）大量依賴 `4×4` 序列圖（`T_fx_smoke_sheet`、`T_fx_alice_smoke`、`T_fx_flame_sheet`）：512 貼圖切成 16 格後單格僅 128 px，放大至 190 cm 以上即出現模糊與方塊邊，且序列跳格重複感強。

本批全面廢除序列圖（**所有共用系統 0 個 `Cols > 1` 發射器**），建立 `M_OmFxProc.dss` 母材質，以**單張 512×512 滿解析度形狀貼圖 `Tex`** 搭配**雙尺度無縫程序雜訊 `Noise`（`T_fx_alice_noise`）**即時計算：

1. **雙尺度流體 UV 扭曲（Flow & Turbulence Distortion）：** 以 `ParticleRandom` 錯開每顆粒子的雙層雜訊相位，隨 `ParticleRelativeTime` 滾動與扭曲 `Tex` 的 UV，使單張雲霧、光暈、符文、護盾貼圖產生連續翻湧與呼吸感。
2. **極座標旋渦與徑向聚散（Polar Twist & Radial Pull）：** 在 shader 內對中心相對座標施加隨年齡變化的旋轉角 `Twist` 與徑向縮放 `Radial`，用單張貼圖算暈眩旋渦、緩速拖滯、回魔旋流與施法前搖的向內聚氣。
3. **程序雜訊溶解侵蝕（Procedural Noise Erosion）：** 依 `ParticleRelativeTime × Erode` 從雜訊薄弱處逐步侵蝕邊緣，使煙塵、隱形殘霧、死亡魂霧自然碎裂消散，而非整張紙片僵硬淡出。
4. **熱度色帶與邊緣保色（Procedural Color Banding）：** 以遮罩密度將顏色映射為「飽和深色邊緣 → 粒子主色 → 小比例高光芯」，並由 `hdr_check.CAPPED_SYSTEMS` 強制每個通道 ≤ 1.8，在明亮草地與河面上都不洗白。

---

## 二、方向卡與全遊戲辨識矩陣

共用特效服務全體 97 位英雄，設計目標是**「一眼辨識語意、克制不搶英雄招牌招、高頻疊加不爆白、層次質感紮實」**。

| 評分軸 | 目標分數 | 推導設計手段 |
|---|---|---|
| 帥氣 | 3（暴擊／繳械 4） | 命中與控制符號線條俐落、峰值 2～3 格內收束，不留雜亂拖泥帶水 |
| 華麗 | 2（升級／重生／無敵 3～4） | 高頻與常駐狀態控制在強度 1～2；里程碑事件（升級、重生）與頂級防禦（無敵）具備完整多層儀式感 |
| 美麗 | 3 | 治療、回魔、魔免、隱形採用流暢的程序噪聲流線與柔和漸層 |
| 重量感 | 2（擊退落地／定身 3～4） | 擊退落地與定身搭配 `M_OmFxDark` 平頂相乘暗層與受重力落下的碎塊 |
| 敏捷感 | 3 | 打擊火花與隱形破隱具明確速度拉伸與短壽命峰值 |
| 爆炸感 | 1（暴擊 2） | 共用普攻／暴擊嚴守第三次驗收規則，絕不搶大招風采 |
| 神秘 | 3 | 沉默禁言符、魔免護膜、隱形殘霧使用雙尺度 UV 扭曲與溶解 |
| 神聖感 | 3（無敵／升級 4） | 無敵金罩與升級金柱採用對稱上升結構與聖金配色 |

### 狀態與事件色相／形狀／高度分工表（零撞色、零混淆）

所有單體狀態與事件**一律不畫地面範圍圓環**（嚴守 `fx_gen_test.lua` 形狀盤點規則）；只有真正的範圍提示 `spell_hint`、`spell_hint_self` 依 `User.Radius` 畫精確範圍圈。狀態系統全部為無方向性（旋轉對稱），不受單位面向影響。

| 類別 | 特效 id | 掛點高度 | 主色板（HDR ≤ 1.8） | 核心識別形狀與動態 | 強度 |
|---|---|---|---|---|---|
| 普攻命中 | `fx_hit`、`fx_impact_ring` | 胸口 `z=95` | 暖琥珀橙 `(1.0, 0.45, 0.10)` | 暗底襯核 ＋ 程序放射星閃 ＋ 速度拉伸火花 ＋ 微塵溶解 | 1 |
| 暴擊命中 | `fx_crit` | 胸口 `z=95` | 銳利赤金 `(1.0, 0.62, 0.10)` | 交叉雙斬線 ＋ 碎邊光芒 `F.flare` ＋ 快慢雙組金火 | 2 |
| 通用增益 | `fx_buff_generic` | 周身 `z=25..130` | 低飽和香檳金 `(1.0, 0.88, 0.68)` | 程序流紋微霧 ＋ 上升三連箭紋 ＋ 呼吸微光 | 1.5 |
| 通用緩速 | `move_slow`、`fx_slow` | 腳踝 `z=8..85` | 寒滯靛藍 `(0.35, 0.58, 1.0)` | 腳下向內拖滯程序泥霧 ＋ 下墜箭紋 ＋ 沉重水滴 | 1.5 |
| 暈眩 | `generic_stunned`、`fx_stun` | 頭頂 `z=195..210` | 眩目金黃 `(1.0, 0.82, 0.25)` | 3 顆公轉四角星 ＋ 頭頂程序扭轉眩暈流光 ＋ 閃爍星點 | 2 |
| 沉默 | `fx_silence` | 頭頂 `z=195..220` | 禁言深紫 `(0.68, 0.30, 1.0)` | 頭頂程序波紋禁言十字封印 ＋ 鎖鏈紫霧下沉 | 2 |
| 定身 | `fx_root` | 腳踝 `z=5..80` | 束縛翠珀 `(0.42, 0.92, 0.38)` | 5 根向內斜插程序光楔 ＋ 纏繞鎖鏈流霧 ＋ 平頂暗影 | 2 |
| 繳械 | `fx_disarm` | 武器尖端 `MuzzleAt`／手部 `z=95` | 封刃赤鐵 `(0.95, 0.28, 0.22)` | 武器上交叉封刃鎖印 ＋ 程序赤灰封霧 ＋ 墜落鐵屑 | 2 |
| 魔法免疫 | `fx_magic_immune` | 軀幹 `z=95` | 秘法青玉 `(0.30, 0.88, 0.95)` | 六角蜂巢程序流動護膜 ＋ 環身秘法符點 ＋ 偏折微光 | 2 |
| 無敵 | `fx_invulnerable` | 軀幹至頭頂 `z=95..210` | 神聖白金 `(1.0, 0.84, 0.36)` | 聖金程序流光護罩 ＋ 頭頂聖輪冠冕 ＋ 上升金羽光柱 | 2.5 |
| 隱形（進／出／常駐） | `fx_invis_enter`、`fx_invis_exit`、`fx_invis` | 周身 `z=50..110` | 幽影青靛 `(0.42, 0.82, 0.96)` | 進隱向內捲收溶解霧／破隱向外掀散閃光／常駐極淡影縷 ＋ Fresnel 波紋半透明材質 | 1～2 |
| 地點施法提示 | `spell_hint` | 地面 `User.Radius` | 警示赤橙 `(1.0, 0.36, 0.08)` | 平頂微暗聚氣底 ＋ 精確半徑刻度細環 ＋ 向心收攏光條 | 2 |
| 自身施法提示 | `spell_hint_self` | 自身地面 `User.Radius` | 秘法青藍 `(0.38, 0.72, 1.0)` | 精確半徑程序細環 ＋ 向內聚氣微粒 ＋ 中心起手脈衝 | 2 |
| 通用治療 | `fx_heal` | 周身 `z=15..240` | 翠綠生機 `(0.30, 1.0, 0.45)` | 程序上捲柔光柱 ＋ 浮升十字光印 ＋ 擾動生機光點 | 2 |
| 通用回魔 | `fx_mana` | 周身 `z=20..220` | 湛藍魔力 `(0.28, 0.58, 1.0)` | 向內旋升程序魔力流 ＋ 魔力符文印記 ＋ 擾動藍晶微粒 | 2 |
| 英雄升級 | `fx_level_up` | 腳下至頭頂 `z=4..420` | 榮耀金輝 `(1.0, 0.78, 0.25)` | 平頂暗襯 ＋ 起手金芒 `F.flare` ＋ 旋升金柱 ＋ 三段升星 ＋ 雙組擾動金塵 ＋ 短動態光 | 3 |
| 英雄死亡 | `fx_death` | 地面至半空 `z=2..280` | 黯紅魂散 `(0.82, 0.14, 0.10)` | 平頂相乘暗痕 ＋ 魂核坍縮閃 ＋ 程序侵蝕散魂霧 ＋ 飄散餘燼 | 2.5 |
| 英雄重生 | `fx_respawn` | 天降至周身 `z=10..500` | 甦醒青金 `(0.20, 0.80, 1.0)` | 天降光柱 ＋ 落地光芒 `F.flare` ＋ 程序旋升光紗 ＋ 甦醒光點 ＋ 短動態光 | 3 |
| 擊退／擊飛落地 | `fx_knockback_land` | 腳下地面 `z=2..70` | 大地塵褐 `(0.88, 0.72, 0.50)` | 平頂相乘震地暗影 ＋ 貼地向外翻湧程序塵霧 ＋ 重力彈跳碎石 ＋ 落地短閃 | 2 |

---

## 三、逐項招式設計明細

### 1. 普攻命中：`fx_hit` → `NS_gen_fx_hit`（含遠程投射物命中 `fx_impact_ring` → `NS_gen_fx_impact_ring`）
- **動機：** 全遊戲最高頻觸發的打擊回饋，在俯視鏡頭下要瞬間讀出「打中了」，且多人集火疊加時絕不爆白。
- **強度：** 1，總長 `0.28s`，峰值在第 `0～0.03s`。
- **分層（5 層，涵蓋 4 類）：**
  1. 暗部襯底 `NE_DarkCore`（地面／襯底）：胸口 `130 cm` `gen_alice_dark` alpha 0.55，壓住底色防疊白。
  2. 核心亮芯 `NE_Core`（核心）：`32 cm` `gen_shape_glow` 亮琥珀芯，2 格內收束。
  3. 主體形狀 `NE_Rays`（主體）：`125 cm` `gen_flare_rays` 放射碎邊光芒（`0.11s`），隨機角度加微幅旋轉。
  4. 二次元素 `NE_Sparks`（二次）：10 道速度拉伸 `gen_shape_streak` 向外噴射並受阻力急停。
  5. 殘留 `NE_Wisp`（殘留）：`110 cm` `gen_proc_mist`（單張柔光＋雙尺度雜訊侵蝕溶解，`0.26s`）。
- **遠程命中 `NS_gen_fx_impact_ring`：** 同強度 1（`0.28s`），主體加上斜向程序衝擊弧 `gen_shape_arc` 與收縮四角星，與近戰打擊微幅區隔，不畫地面環。

### 2. 暴擊命中：`fx_crit` → `NS_gen_fx_crit`
- **動機：** 比普通命中大一級（強度 2），配合飄字 `CRIT` 提供爽快斬擊頓點，同時遵守 7.5 第三次驗收「非大招狀態暴擊保持俐落不喧賓奪主」。
- **強度：** 2，總長 `0.36s`。
- **分層（6 層，涵蓋 4 類）：**
  1. 暗部襯底 `NE_DarkCore`：`165 cm` `gen_alice_dark` alpha 0.65（`0.18s`）。
  2. 核心亮芯 `NE_Core`：`42 cm` 亮金核（`0.07s`）。
  3. 主體斬線 `NE_CutA`、`NE_CutB`：兩道 `165 cm` 交叉銳利程序光刃（`gen_shape_beam`，±42°，錯開 `0.025s`）。
  4. 主體峰值 `NE_Flare`：`185 cm` `gen_flare_rays` 赤金光芒（`0.12s`）。
  5. 二次元素 `NE_SparksNear`、`NE_SparksFar`：近密（10 顆短火花）＋遠疏（4 道長金芒）速度拉伸加 curl noise。
  6. 殘留 `NE_Afterglow`：`140 cm` `gen_proc_mist` 程序溶解金霧（`0.32s`）。

### 3. 通用增益：`fx_buff_generic` → `NS_gen_aura_motes`
- **動機：** 沒有專屬特效的英雄限時增益後備外觀，低調不撞色（香檳金）。
- **強度：** 1.5，循環系統（起手有 `Emitter.Age` 脈衝峰值，之後平穩呼吸）。
- **分層（4 層，0 序列圖）：**
  1. 起手峰值 `NE_StartFlare`：掛上瞬間 `145 cm` `gen_flare_rays` 一閃（`count = 1`，不循環）。
  2. 地面互動 `NE_GroundGlow`：腳下 `155 cm` 低透明度呼吸柔光（非圓環）。
  3. 主體形狀 `NE_Symbols`：每秒 3.5 枚 `gen_alice_chevrons` 沿周身緩慢上升。
  4. 二次與殘留 `NE_ProcMist` ＋ `NE_Motes`：`gen_proc_mist`（單張貼圖＋程序上捲雜訊溶解）與 8 顆 curl noise 微光點飄升。

### 4. 通用緩速：`move_slow` / `fx_slow` → `NS_gen_slow`
- **動機：** 腳下的拖滯效果，一眼讀出「步伐沉重受阻」。
- **強度：** 1.5，循環系統。
- **分層（4 層，0 序列圖）：**
  1. 地面拖滯泥霧 `NE_Mire`：腳下 `z=10` `gen_proc_swirl`（單張雲霧貼圖＋程序極座標旋流與侵蝕），呈冷靛藍色貼地翻湧。
  2. 主體符號 `NE_ChevronsDown`：腰腿間每秒 3 枚 `gen_alice_chevrons_down` 往下沉降。
  3. 二次元素 `NE_DragDrops`：每秒 10 道受重力下墜的冷藍拖曳水滴光條（速度拉伸）。
  4. 點綴 `NE_ChillGlints`：腿部周圍細小冷光閃爍。

### 5. 暈眩：`generic_stunned` / `fx_stun` → `NS_gen_stun`
- **動機：** 清單中 104 個狀態帶暈眩（80 個無專屬 cue），必須在混戰俯視鏡頭下毫秒級辨識。
- **強度：** 2，循環系統。
- **分層（5 層，0 序列圖）：**
  1. 起手峰值 `NE_StunSnap`：受暈瞬間頭頂 `z=200` `140 cm` 金色星芒峰值（`count = 1`）。
  2. 主體公轉星 `NE_OrbitStars`：頭頂 `z=202` 半徑 `46 cm`，3 顆 `gen_alice_star4` 穩定高速公轉並自轉。
  3. 次形眩暈流光 `NE_DizzySwirl`：頭頂 `z=198` 面向鏡頭的 `gen_proc_swirl`（單張柔光＋極座標旋轉扭曲），形成流動眩暈光暈（非地面圓環）。
  4. 點綴 `NE_FlickerStars`：頭肩處隨機閃現的小四角星與 curl noise 星屑。
  5. 地面襯光 `NE_GroundGlow`：腳下琥珀色低透明度呼吸柔光（`240 cm`），確保淺色草地上仍清晰。

### 6. 沉默：`fx_silence` → `NS_gen_silence`
- **動機：** 頭上的禁言符號，18 個狀態共用。
- **強度：** 2，循環系統。
- **分層（4 層，0 序列圖）：**
  1. 起手封印 `NE_SealSnap`：沉默瞬間頭頂 `z=215` 蓋下 `95 cm` 禁言十字（`fx_seal_cross`，1.4 倍縮回 1 倍）。
  2. 主體禁言印 `NE_SealCrosses`：頭頂 `z=210` 懸浮呼吸的主禁言十字印 ＋ 周圍緩慢沉降的小十字印（深紫飽和邊緣、亮芯，HDR ≤ 1.8）。
  3. 殘留封鎖霧 `NE_ProcMist`：肩頸高度 `z=145` `gen_proc_mist` 紫靛程序侵蝕霧。
  4. 二次元素 `NE_FallingRunes`：由頭頂往下飄落的細小紫晶微粒（curl noise）。

### 7. 定身：`fx_root` → `NS_gen_root`
- **動機：** 腳下的束縛，11 個英雄狀態與道具定身共用；取代舊版只有單一發射器 5 根直條的簡陋外觀。
- **強度：** 2，循環系統。
- **分層（5 層，0 序列圖，不畫地面圓環）：**
  1. 起手束縛峰值 `NE_BindSnap`：定身瞬間腳踝 `150 cm` 翠珀星芒收縮（`count = 1`）。
  2. 地面相乘暗影 `NE_GroundShade`：`135 cm` `gen_dark_flat`（`M_OmFxDark` 暖深褐相乘，alpha 0.5），壓出腳下紮根感。
  3. 主體束縛楔 `NE_Stakes`：腳踝周圍 5 根 `gen_shape_shard` 程序尖楔呈環狀立起並微幅脈衝，牢牢釘住雙腿。
  4. 次形纏繞霧 `NE_BindMist`：腳踝 `z=35` `gen_proc_wisp`（單張紋理＋程序雙尺度扭曲侵蝕）纏繞腿部。
  5. 二次元素 `NE_Sparks`：從根部往上竄出的翠綠微粒（curl noise）。

### 8. 繳械：`fx_disarm` → `NS_gen_disarm`（新增）
- **動機：** 武器上的封印，10 個狀態共用。宣告 `Position MuzzleAt = (0.0, 0.0, 95.0)`：持武器英雄由 `AOmUnitActor::HangStatusFxOnWeapon` 自動掛載於實際武器尖端／刀身；空手施法者自動退回單位根部 `z=95`（手部高度）。
- **強度：** 2，循環系統。
- **分層（4 層，0 序列圖）：**
  1. 起手鎖刃閃 `NE_LockFlare`：繳械瞬間在武器位置炸開 `130 cm` 赤鐵十字光芒（`count = 1`）。
  2. 主體交叉封刃 `NE_CrossLockA`、`NE_CrossLockB`：武器上兩道交叉 `95 cm` 程序鎖刃光束（`gen_shape_beam` ±48°，呼吸脈衝）。
  3. 次形封印紋 `NE_SealCore`：武器中心 `68 cm` `gen_proc_rune`（單張符印貼圖＋程序扭曲脈衝）。
  4. 二次與殘留 `NE_IronSparks` ＋ `NE_SealMist`：從被封武器往下墜落的暗紅鐵屑與程序侵蝕封霧。

### 9. 魔法免疫：`fx_magic_immune` → `NS_gen_magic_immune`（新增）
- **動機：** 身上的護膜，15 個狀態共用。要一眼讀出「法術偏折護膜」，並與物理護盾／金色無敵明確區分。
- **強度：** 2，循環系統。
- **分層（5 層，0 序列圖，不畫地面圓環）：**
  1. 起手展開 `NE_OpenFlare`：啟動瞬間胸口 `175 cm` 青玉放射光芒（`count = 1`）。
  2. 主體蜂巢護膜 `NE_SpellMembrane`：軀幹 `z=98` `175 cm` 面向鏡頭的 `gen_proc_shield`（單張 `T_fx_iron_shield` 六角蜂巢貼圖 ＋ `M_OmFxProc` 雙尺度流體 UV 波紋，呈現半透明流動法術薄膜）。
  3. 次形內層輪廓 `NE_InnerShell`：`155 cm` `gen_shape_shell` 程序柔邊護殼呼吸。
  4. 二次元素 `NE_OrbitRunes`：腰胸高度 3 枚青玉星點緩慢環繞。
  5. 殘留微粒 `NE_DeflectMotes`：沿護膜表面向上飄散的青白偏折光點（curl noise）。

### 10. 無敵：`fx_invulnerable` → `NS_gen_invulnerable`（新增）
- **動機：** 身上的金色護罩，9 個狀態共用；全遊戲最高等級防禦狀態，需呈現神聖不可侵犯的白金護罩。
- **強度：** 2.5，循環系統。
- **分層（5 層，0 序列圖，不畫地面圓環）：**
  1. 起手聖光峰值 `NE_AegisBurst`：啟動瞬間 `210 cm` 白金 `F.flare` 光芒（`count = 1`）。
  2. 主體金色護罩 `NE_GoldenDome`：軀幹 `z=100` `190 cm` `gen_proc_aegis`（單張柔光殼＋程序雙尺度金波流轉）搭配 `gen_shape_shell` 聖金外廓。
  3. 次形頭頂聖輪 `NE_CrownWheel`：頭頂 `z=208` `72 cm` `gen_shape_wheel` 八段程序聖輪緩慢自轉。
  4. 二次元素 `NE_GoldenPillars`：周身上升的細長白金光羽（速度拉伸）。
  5. 殘留微塵 `NE_SacredMotes`：環身緩慢飄升的聖金光點（curl noise）。

### 11. 隱形：`fx_invis_enter`、`fx_invis_exit`、`fx_invis`（新增）＋ `M_OmStealthOverlay.dss`
- **動機：** 13 個隱形狀態共用：進入與離開隱形的瞬間過渡，以及友軍／真視看到的半透明提示。
- **強度：** 進／出隱形強度 2（`0.5s` 一次性）；常駐 `fx_invis` 強度 1（極低調循環）。
- **設計：**
  - `NS_gen_invis_enter`（進入隱形）：14 道幽青光條從外向身體中心收攏 ＋ `155 cm` `gen_proc_mist` 程序溶解影霧包覆後消散 ＋ 胸口微閃收束 ＋ 地面微暗影淡出（4 層）。
  - `NS_gen_invis_exit`（離開隱形）：中心短促青白破隱星閃 ＋ `165 cm` `gen_proc_mist` 向外掀散溶解 ＋ 12 顆速度拉伸青晶微粒外散 ＋ 殘留影縷（4 層）。
  - `NS_gen_invis`（無專屬 cue 的隱形常駐）：每秒 4 縷極淡 `gen_proc_mist` 沿身側飄散 ＋ 細微幽青光點，配合升級版 `M_OmStealthOverlay.dss`（Fresnel 邊緣光加上隨時間流動的程序波紋調變）。

### 12. 施法範圍提示（地點）：`spell_hint` → `NS_gen_spell_hint`（取代舊平面貼花）
- **動機：** 14 位英雄在前搖起點於目標地點顯示的範圍圈。遵守 2.3「蓄力是暗與聚」與 7.5「範圍邊緣必須精確對齊 `User.Radius`」。
- **強度：** 2，總長 `0.8s`。
- **分層（4 層，依 `User.Radius` 自動縮放）：**
  1. 地面暗聚底 `NE_DarkArea`：`gen_dark_flat` 相乘暗化範圍地面（alpha 0.38），營造前搖壓迫感。
  2. 主體精確邊界 `NE_EdgeRing`：`gen_shape_ring_fine` 程序極細銳利邊界環，直徑嚴格等於 `User.Radius * 2`（無論 300 或 835 半徑都不糊、不過粗）。
  3. 次形刻度環 `NE_TickMarks`：`gen_proc_ring_marks`（單張 `T_fx_glow_ring_marks` ＋ 程序微幅旋轉與脈衝）貼合內緣。
  4. 二次聚氣粒子 `NE_InwardMotes`：16 道橙紅光條從範圍外緣向中心聚攏。

### 13. 施法範圍提示（自身）：`spell_hint_self` → `NS_gen_spell_hint_self`（取代舊 alpha 0.01 占位貼花）
- **動機：** 以施法者自身為中心的施法範圍提示（A01 R、B16 等使用）。
- **強度：** 2，總長 `0.75s`。
- **分層（4 層，依 `User.Radius` 自動縮放）：**
  1. 地面微暗底 `NE_DarkSelf`：中心溫和相乘暗底。
  2. 主體精確邊界 `NE_EdgeRing`：`gen_shape_ring_fine` 精確標示 `User.Radius` 範圍邊緣。
  3. 次形中心脈衝 `NE_CenterFlare`：施法者腳下向身體竄起的聚氣光暈。
  4. 二次聚氣粒子 `NE_GatherMotes`：14 顆青藍微粒向施法者收攏並上升。

### 14. 通用治療：`fx_heal` → `NS_gen_heal`
- **動機：** 戰鬥幀單次回復 ≥4% 最大生命時觸發（並移除 `effects_alice.lua` 將 `NS_gen_heal` 誤覆寫為 `Basic_Hit` 的問題）。
- **強度：** 2，總長 `0.85s`。
- **分層（5 層，0 序列圖）：**
  1. 起手峰值 `NE_HealFlare`：胸口 `140 cm` 翠綠柔芒峰值（`0.12s`）。
  2. 主體光柱 `NE_HealColumn`：`130 × 280 cm` `gen_proc_mist` 翠玉程序上捲柔光柱（`0.55s`）。
  3. 次形十字印 `NE_Crosses`：6 枚 `gen_alice_cross` 沿周身浮升淡出。
  4. 二次生機微粒 `NE_VitalMotes`：16 顆翠金光點帶 curl noise 螺旋上升。
  5. 地面柔光 `NE_GroundGlow`：腳下短暫翠綠呼吸光暈（非圓環）。

### 15. 通用回魔：`fx_mana` → `NS_gen_mana`（新增）
- **動機：** 沒有專屬特效的回魔（召喚師技能澄息、回魔道具、技能回魔使法力單次跳升 ≥4% 最大法力時觸發，亦可由技能 cue 直接呼叫）。與治療（垂直翠綠光柱＋十字）明確區分為「向內旋升的湛藍魔力流＋符文」。
- **強度：** 2，總長 `0.85s`。
- **分層（5 層，0 序列圖）：**
  1. 起手星閃 `NE_ManaCore`：胸口 `120 cm` 湛藍四角星閃（`0.12s`）。
  2. 主體旋流 `NE_ManaSwirl`：胸腰處 `155 cm` `gen_proc_swirl`（單張柔光＋極座標向內旋捲程序雜訊，`0.55s`）。
  3. 次形魔力符文 `NE_ManaRunes`：4 枚 `gen_proc_rune`（`T_fx_mana_rune`）環繞上升。
  4. 二次微粒 `NE_ManaStreaks`：16 道湛藍細光條從周圍向胸口匯聚後向上飄散（curl noise）。
  5. 殘留光暈 `NE_LingerGlow`：身體中心清澈藍光餘韻。

### 16. 英雄升級：`fx_level_up` → `NS_gen_level_up`
- **動機：** 英雄升級的里程碑回饋，在戰鬥中清晰喜悅但收尾乾淨。
- **強度：** 3，總長 `1.2s`。
- **分層（6 層，涵蓋全部 5 類 ＋ 短動態光）：**
  1. 地面相乘襯底 `NE_GroundDark`：`190 cm` `gen_dark_flat` 暖褐相乘（`0.8s`），托出金光。
  2. 核心與起手光芒 `NE_Core` ＋ `NE_PeakRays`：白金小亮芯 ＋ `240 cm` `F.flare` 榮耀金芒（3 格內回落）。
  3. 主體旋升金柱 `NE_AscendPillar`：`145 × 420 cm` `gen_proc_mist` 雙尺度向上滾動程序金柱（`0.85s`）。
  4. 次形三段升星 `NE_CrownStar1..3`：3 枚金色星徽依序沿身體竄升至頭頂。
  5. 二次與殘留 `NE_GoldSparks` ＋ `NE_LingeringMotes`：高速噴升金芒 ＋ 18 顆 curl noise 飄散金塵。
  6. 動態光 `NE_Light`：`F.light` 金色短動態光（`0.25s`，半徑 `360 cm`）。

### 17. 英雄死亡與重生：`fx_death` → `NS_gen_fx_death`、`fx_respawn` → `NS_gen_fx_respawn`
- **死亡 `NS_gen_fx_death`（強度 2.5，總長 `1.2s`，0 序列圖）：**
  1. 地面互動 `NE_DarkStain`：`230 cm` `gen_dark_flat`（`M_OmFxDark` 相乘暗化地面，取代舊版被霧洗灰的半透明黑盤）。
  2. 核心坍縮 `NE_SoulCollapse`：胸口黯紅短閃向內收縮（`0.18s`）。
  3. 主體散魂霧 `NE_SoulMist`：7 團 `gen_proc_mist`（單張貼圖＋程序雙尺度雜訊侵蝕溶解，`0.95s`）緩慢升起碎散，完全取代舊版 `gen_smoke` 序列圖。
  4. 二次與殘留 `NE_Embers`：16 顆黯紅餘燼帶 curl noise 飄升熄滅。
- **重生 `NS_gen_fx_respawn`（強度 3，總長 `1.0s`，0 序列圖）：**
  1. 地面柔光 `NE_ArrivalGlow`：腳下青白柔和落地光暈（非圓環）。
  2. 起手峰值 `NE_ArrivalRays`：`230 cm` `F.flare` 青金光芒（`0.14s`）。
  3. 主體天降光柱 `NE_SkyColumn`：`135 × 500 cm` `gen_proc_mist` 程序流紋光柱由天而降並收窄。
  4. 二次與殘留 `NE_RisingMotes` ＋ `NE_StarGlints`：20 顆青白光點螺旋上升 ＋ 6 顆四角星閃。
  5. 動態光 `NE_Light`：`F.light` 青色短動態光（`0.25s`，半徑 `350 cm`）。

### 18. 擊退、擊飛落地：`fx_knockback_land` → `NS_gen_knockback_land`（新增）
- **動機：** 被擊退／擊飛（`forced_motion`）的單位移動結束落地時激起的塵土與碎屑。
- **強度：** 2，總長 `0.65s`。
- **分層（5 層，0 序列圖）：**
  1. 地面震擊暗影 `NE_ImpactShade`：`195 cm` `gen_dark_quake`（`M_OmFxDark` 裂紋相乘暗底，`0.6s`）。
  2. 起手落地短閃 `NE_ImpactFlash`：腳底 `z=18` `135 cm` 暖沙白短閃（`0.1s`）。
  3. 主體貼地塵湧 `NE_DustBillows`：8 團 `gen_proc_mist`（單張柔雲＋程序雜訊擴散侵蝕）從腳下環狀貼地向外翻滾減速。
  4. 二次碎石 `NE_EarthChips`：12 塊 `gen_shape_slab` 程序土石碎塊向外拋出並受重力落回地面（`tumble` 翻滾）。
  5. 殘留微塵 `NE_FineDust`：10 顆細小沙塵微粒帶 curl noise 緩慢散去。

---

## 四、可見分層統計、實機 1:1 驗收與自評表

依 `vfx-design-method.md` 7.6.7 只計入 1080p 實機鏡頭下肉眼可見的發射器分層，所有 19 組共用 Niagara 系統均為 **0 個序列圖（`Cols = 1` 單張 512×512 貼圖 ＋ 程序計算）**、**最終粒子 HDR 通道 ≤ 1.8**、**非範圍項目 0 地面圓環**：

| 項目 | Cue ID | 系統名稱 | 可見層數（涵蓋類別數） | 序列圖數 | 實機驗證證據（1:1 截圖／Log） |
|---|---|---|---|---|---|
| 普攻／投射命中 | `fx_hit`、`fx_impact_ring` | `NS_gen_fx_hit`、`NS_gen_fx_impact_ring` | 5 層（5 類） | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/01_fx_hit_1to1.jpg` |
| 暴擊命中 | `fx_crit` | `NS_gen_fx_crit` | 6 層（5 類） | 0 | `fx_gen_test`、`dream_assets ensure` |
| 通用增益 | `fx_buff_generic` | `NS_gen_aura_motes` | 5 層（4 類） | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/07_fx_buff_generic_1to1.jpg` |
| 通用緩速 | `move_slow`、`fx_slow` | `NS_gen_slow` | 4 層（4 類） | 0 | `ise_hime_r1`（`b23e_shock` 經 `tags={"slow"}` 自動觸發 `fx_slow`） |
| 暈眩 | `generic_stunned`、`fx_stun` | `NS_gen_stun` | 5 層（4 類） | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/04_fx_stun_1to1.jpg` |
| 沉默 | `fx_silence` | `NS_gen_silence` | 4 層（4 類） | 0 | `Om.Runtime.StatusCue`、`fx_gen_test` |
| 定身 | `fx_root` | `NS_gen_root` | 5 層（4 類） | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/05_fx_root_1to1.jpg` |
| 繳械 | `fx_disarm` | `NS_gen_disarm` | 5 層（4 類，`MuzzleAt` 武器掛點） | 0 | `Om.Runtime.WeaponStatusFx`、`Om.Runtime.StatusCue` |
| 魔法免疫 | `fx_magic_immune` | `NS_gen_magic_immune` | 5 層（4 類） | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/02_fx_magic_immune_1to1.jpg` |
| 無敵 | `fx_invulnerable` | `NS_gen_invulnerable` | 6 層（5 類） | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/03_fx_invulnerable_1to1.jpg` |
| 隱形（進／出／常駐） | `fx_invis_enter`、`fx_invis_exit`、`fx_invis` | `NS_gen_invis_*` ＋ `M_OmStealthOverlay` | 4 層／4 層／2 層＋波紋 Fresnel | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/06_fx_invis_stealth_overlay_1to1.jpg` |
| 地點施法提示 | `spell_hint` | `NS_gen_spell_hint` | 4 層（4 類，對齊 `User.Radius`） | 0 | `fx_gen_test`、`dream_assets ensure` |
| 自身施法提示 | `spell_hint_self` | `NS_gen_spell_hint_self` | 4 層（4 類，對齊 `User.Radius`） | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/08_spell_hint_self_800_full.jpg` |
| 通用治療 | `fx_heal` | `NS_gen_heal` | 5 層（4 類） | 0 | `fx_gen_test`（已移除 `effects_alice.lua` 誤覆寫） |
| 通用回魔 | `fx_mana` | `NS_gen_mana` | 5 層（4 類） | 0 | `OmWorldBridgeActor` 單幀回魔 ≥4% 觸發、`fx_gen_test` |
| 英雄升級 | `fx_level_up` | `NS_gen_level_up` | 6 層（5 類＋短動態光） | 0 | `fx_gen_test`、`dream_assets ensure` |
| 英雄死亡／重生 | `fx_death`、`fx_respawn` | `NS_gen_fx_death`、`NS_gen_fx_respawn` | 6 層／5 層（5 類） | 0 | `docs/acceptance/2026-11-13-vfx-redesign/shared-global/09_fx_death_1to1.jpg` |
| 擊退／擊飛落地 | `fx_knockback_land` | `NS_gen_knockback_land` | 5 層（4 類） | 0 | `Om.Runtime.ForcedMotionArc`、`OmUnitActor::FinishForcedMotion` |

### 方向卡自評對照

| 評分軸 | 目標分數 | 實機自評 | 實機檢視結論 |
|---|---|---|---|
| 帥氣 | 3（暴擊／繳械 4） | 3.5（暴擊／繳械 4） | 1:1 裁切下星閃、尖楔、聖輪與三連箭紋邊緣銳利無方塊感，峰值收束俐落 |
| 華麗 | 2（升級／重生／無敵 3～4） | 2（無敵／升級／重生 3.5） | 高頻普攻與常駐增益克制不搶戲；無敵聖金罩與頭頂八段聖輪層次飽滿 |
| 美麗 | 3 | 3.5 | `M_OmFxProc` 雙尺度 FBM 雜訊滾動與柔邊侵蝕消除序列圖跳格感，隱形波紋自然 |
| 重量感 | 2（擊退落地／定身 3～4） | 3 | `M_OmFxDark` 平頂相乘暗底在明亮草地上穩定壓出對比，不再泛灰或被草地吞沒 |
| 敏捷感 | 3 | 3.5 | 打擊火花與進／破隱向心外散光條具清晰速度拉伸 |
| 爆炸感 | 1（暴擊 2） | 1（暴擊 2） | 普攻與暴擊嚴守強度上限，多人交戰不爆白 |
| 神秘 | 3 | 3.5 | 魔免六角流光護膜、隱形捲收霧與沉默紫印辨識度高 |
| 神聖感 | 3（無敵／升級 4） | 4 | 無敵改用暖聖金配暗襯底後，在淺色草地上呈現飽滿金輝而非慘白 |

### 預載提示（4.7 固定聲明）

開局前約 55 秒預載未完成時，首次施放仍可能卡頓，遊戲內預熱策略待使用者決定。
