# ALICE_Old 特效盤點與 omoba 參考對照（2026-11-13）

使用者指出，前幾輪的形狀修正（第 135～166 批）沒有參考 ALICE_Old 的特效，也沒有用 Dream 整理出來的 VFX 技能（`D:\ALICE_Old\.agents\skills\alice-vfx\SKILL.md`）。omoba 的生成特效目前全靠 `scripts/fx_gen/kit.lua` 自寫的形狀，加上 17 種 `gen_*` sprite 材質。這份文件盤點 ALICE_Old 全部特效，並替 omoba 每種形狀指定要抄的參考系統與材質。

盤點方式依子對話 C（alice-vfx 技能文件整理）的建議：不重建圖鑑，直接用現成資料。

- **圖鑑：** `reference/vfx-catalog.tsv`，1,660 個系統，遊戲用到的 724 個裡有 718 個經人工確認截圖可用。
- **Niagara 文字源：** `DFX/Decompiled/**.dfs`，1,425 個。
- **材質文字源：** `DShader/Decompiled`，`.dsi` 加 `.dss` 共 10,213 個。

## 1. ALICE_Old 全部特效

| 狀態 | 系統數 |
|---|---|
| 全部（Niagara 1,425／Cascade 235） | 1,660 |
| 遊戲正式使用（used） | 724 |
| used 且有反編譯 `.dfs` | 716 |
| 沒有引用（unreferenced） | 489 |
| 只在商城包展示（pack-demo） | 410 |
| 只在開發資料夾（dev-only） | 35 |

逐系統清單：[2026-11-13-vfx-alice-inventory.tsv](2026-11-13-vfx-alice-inventory.tsv)，724 個 used 系統一行一個。欄位是分類、路徑、分組、引用類型、emitter 數、截圖狀態、`.dfs` 位置、材質、引用者。

依名稱與引用者分類（只看名稱判斷，結尾帶「?」的是從引用者推斷）：

| 分類 | 系統數 | 有 `.dfs` |
|---|---|---|
| 斬擊 | 80 | 80 |
| 蓄力施放 | 88 | 88 |
| 拾取道具 | 69 | 69 |
| 命中 | 67 | 66 |
| 爆炸 | 62 | 62 |
| 飛行體 | 63 | 61 |
| 範圍提示 | 37 | 37 |
| 增益護盾（含 `NS_Debuff_*` 一整組狀態） | 33 | 33 |
| 召喚出場 | 35 | 35 |
| 光束 | 30 | 30 |
| 位移 | 24 | 24 |
| 環境 | 26 | 22 |
| 減益狀態 | 7 | 7 |
| 其他 | 103 | 102 |

## 2. omoba 形狀對 ALICE 參考系統

每種 omoba 形狀挑 3～8 個 ALICE 參考系統。條件是遊戲正式使用、截圖可用、TPS 自製（不用商城包）、emitter 不多。參考的 `.dfs` 都已反編譯，路徑寫在逐系統清單的 `dfs` 欄。

| omoba 形狀 | kit | ALICE 參考系統（emitter 數） | .dfs |
|---|---|---|---|
| 單體命中（fx_hit、技能命中） | K.burst／K.slash 無 area | `NS_Basic_Hit`（4）、`NS_Impact_Generic`（4）、`NS_CriticalHit`（4）、`NS_Shibako_SubProjectile_FireHit`（4）、`NS_Shibako_SubProjectile_IceHit`（5）、`NS_Shibako_SubProjectile_ThunderHit`（4） | 全有 |
| 斬擊 | K.slash | `NS_WG_FlySlash_L1`（2）、`NS_Koraku_ExtraSkill_CycloneSlash`（3）、`NS_Mob_021_DeepOne_Claw`（3）、`NS_WG_Slash_Hitmark`（6） | 全有 |
| 範圍爆發（area） | K.burst area=true | `NS_Elite_IceExplosion002`（3）、`NS_Mob_013_Virus_Explosion`（4）、`NS_Lea_ElectricBall_Explosion`（5） | 全有 |
| 範圍邊界／提示 | K.edge／edge | `NS_Basic_CircleHint`（2）、`NS_Hint_Circle`（1）、`NS_Mob_015_LC_Radius`（7） | 全有 |
| 增益狀態、護盾 | K.status（shell、glow、orbit） | `NS_Shield`（2）、`NS_Barrier`（4）、`NS_Item132_Heal`（4）、`NS_SmokeBuff_L`（3） | 全有 |
| 減益狀態（控制、DoT） | K.status（crackle、drops、over） | `NS_Debuff_Stun`（4）、`NS_Debuff_Poison`（5）、`NS_Debuff_Chill`（5）、`NS_Debuff_Shock`（5）、`NS_Debuff_Ignite`（3）、`NS_Debuff_Blind`（3）、`NS_Debuff_Fear`（2）、`NS_Debuff_Blooding`（1） | 全有 |
| 飛行體 | K.flight | `NS_Mob_CommonProjectile`（4）、`NS_Shibako_SubProjectile_Fire`（5）、`NS_Shibako_SubProjectile_Ice`（6）、`NS_Shibako_SubProjectile_Thunder`（4）、`NS_Lea_Arrow`（4）、`NS_Elite_Fire_Ball`（4） | 全有 |
| 光束／連線 | K.beam | `NS_Laser`（1）、`NS_Debuff_ShockLink`（2）、`NS_Elite_HealingRay_Link`（1）、`NS_Lea_Ability2_Beam`（7） | 全有 |
| 位移、閃現 | K.dash | `NS_Koraku_Special_DashWind`（5）、`NS_Shibako_Dodge`（7）、`NS_Boss_001_Teleport_Ribbon_B`（1） | 全有 |
| 施放、蓄力 | K.rise、cast | `NS_Shibako_CastSpell`（6）、`NS_Koraku_ChargeLight`（4）、`NS_Lea_Ability2_ChargeComplete`（4） | 全有 |
| 召喚出場 | summon | `NS_Mob_Appear`（2）、`NS_Lea_Drone_Spawn`（4）、`NS_SonicMatrix_Summon`（3） | 全有 |
| 原生事件（升級、重生、回城） | level_up／fx_respawn／recall | `NS_BossAlice_LevelUp`（4）、`NS_Portal`（4）、`NS_TransferPortal`（7） | 全有 |

## 3. 待移植材質（前 25 種）

omoba 現有的材質只有 17 種 `gen_*` sprite。依使用次數由多到少：`gen_glow` 372、`gen_star` 168、`gen_smoke` 86、`gen_flame` 76、`gen_streak` 74，其餘都在 70 以下。上面這些參考系統共用到 137 種材質，下表是依參考次數取前 25 種，每一種在 ALICE 的 DShader 反編譯庫裡都有文字源，可以移植成 omoba 自己的 DShader 文字源（`DShader/Decompiled/` 之下的路徑）。

| 材質 | 參考系統用到次數 | ALICE 全部 used 系統用到次數 | 文字源 | 用在哪些形狀 |
|---|---|---|---|---|
| `MI_ModulateGlow_02` | 11 | 76 | Instances/Game/TPS/Art/FX/Materials/MI_ModulateGlow_02.dsi | 位移、閃現、光束／連線、單體命中（fx_hit、技能命中）、增益狀態、護盾、施放、蓄力、飛行體 |
| `MI_Sparks_01` | 10 | 90 | Instances/Game/TPS/Art/FX/Materials/MI_Sparks_01.dsi | 位移、閃現、光束／連線、單體命中（fx_hit、技能命中）、增益狀態、護盾、斬擊、施放、蓄力、減益狀態（控制、DoT）、飛行體 |
| `M_Basic_Modulate` | 7 | 100 | Materials/Game/TPS/Art/FX/Materials/M_Basic_Modulate.dss | 位移、閃現、光束／連線、原生事件（升級、重生、回城）、召喚出場、單體命中（fx_hit、技能命中）、施放、蓄力、範圍邊界／提示 |
| `MI_Flare_01` | 7 | 38 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_01.dsi | 單體命中（fx_hit、技能命中）、增益狀態、護盾、施放、蓄力 |
| `MI_Flare_03` | 6 | 62 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_03.dsi | 單體命中（fx_hit、技能命中）、增益狀態、護盾、減益狀態（控制、DoT）、飛行體 |
| `MI_Smoke_01` | 4 | 41 | Instances/Game/TPS/Art/FX/Materials/MI_Smoke_01.dsi | 位移、閃現、單體命中（fx_hit、技能命中）、施放、蓄力、減益狀態（控制、DoT） |
| `MI_Flare_15` | 4 | 13 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_15.dsi | 單體命中（fx_hit、技能命中）、範圍爆發（area） |
| `MI_Flare_08` | 3 | 31 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_08.dsi | 位移、閃現、單體命中（fx_hit、技能命中）、飛行體 |
| `M_Sparks` | 3 | 30 | Materials/Game/TPS/Art/FX/Materials/M_Sparks.dss | 單體命中（fx_hit、技能命中）、施放、蓄力 |
| `MI_ModulateGlow_05` | 3 | 28 | Instances/Game/TPS/Art/FX/Materials/MI_ModulateGlow_05.dsi | 召喚出場、增益狀態、護盾、減益狀態（控制、DoT） |
| `M_Base` | 3 | 20 | Materials/Game/PlanetHeart/Materials/M_Base.dss | 光束／連線、單體命中（fx_hit、技能命中）、飛行體 |
| `MI_Shibako_Sparks_01` | 3 | 14 | Instances/Game/TPS/Art/FX/Materials/MI_Shibako_Sparks_01.dsi | 單體命中（fx_hit、技能命中）、飛行體 |
| `MI_Flare_25` | 3 | 14 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_25.dsi | 光束／連線、施放、蓄力、範圍邊界／提示 |
| `MI_Smoke_02` | 3 | 14 | Instances/Game/TPS/Art/FX/Materials/MI_Smoke_02.dsi | 位移、閃現、飛行體 |
| `MI_Flare_23` | 3 | 11 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_23.dsi | 召喚出場、減益狀態（控制、DoT） |
| `MI_Flare_02` | 2 | 68 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_02.dsi | 位移、閃現、施放、蓄力 |
| `MI_Round_01` | 2 | 61 | Instances/Game/TPS/Art/FX/Materials/MI_Round_01.dsi | 斬擊、減益狀態（控制、DoT） |
| `MI_Flame_04_B` | 2 | 28 | Instances/Game/TPS/Art/FX/Materials/MI_Flame_04_B.dsi | 單體命中（fx_hit、技能命中）、飛行體 |
| `MI_Flame_04_R` | 2 | 28 | Instances/Game/TPS/Art/FX/Materials/MI_Flame_04_R.dsi | 單體命中（fx_hit、技能命中）、飛行體 |
| `MI_Flare_16` | 2 | 15 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_16.dsi | 位移、閃現、飛行體 |
| `MI_Flare_10` | 2 | 9 | Instances/Game/TPS/Art/FX/Materials/MI_Flare_10.dsi | 施放、蓄力、範圍爆發（area） |
| `MI_Bubble_001` | 2 | 8 | Instances/Game/TPS/Art/FX/Temp/MaterialInstance/MI_Bubble_001.dsi | 減益狀態（控制、DoT）、範圍爆發（area） |
| `MI_Bubble_002` | 2 | 8 | Instances/Game/TPS/Art/FX/Temp/MaterialInstance/MI_Bubble_002.dsi | 減益狀態（控制、DoT）、範圍爆發（area） |
| `MI_Bubble_003` | 2 | 8 | Instances/Game/TPS/Art/FX/Temp/MaterialInstance/MI_Bubble_003.dsi | 減益狀態（控制、DoT）、範圍爆發（area） |
| `MI_Flame_04_G` | 2 | 7 | Instances/Game/TPS/Art/FX/Materials/MI_Flame_04_G.dsi | 單體命中（fx_hit、技能命中）、飛行體 |

貼圖要另外匯入。`scripts/omoba_preview.py sync` 已有匯入貼圖的流程，可以參考。

## 4. 要套用的 alice-vfx 通則

以下是 `SKILL.md`「通則（換專案也適用）」一節，前幾輪都沒有照做：

- **命中長度：** 命中類總長 ≤ 0.6 s；提示類的長度等於傷害判定時間。
- **換色對齊亮度：** 換色時對齊參考的亮度（0.21R＋0.72G＋0.07B），不是最大通道。
- **HDR 飽和：** 三個通道都過 1 會變白；要飽和就把弱的通道壓很低。
- **亮地面上的對比：** 白天的亮地面要先用 alpha 混合的暗色 sprite 壓暗，再疊飽和色。
- **兩段式命中：** 命中被施放者自己的大招蓋住時用。
- **週期扣血：** 每一層的壽命 ≤ 間隔，另放一層壽命剛好等於間隔的常駐層，避免一層層累積爆白。
- **錄影比對：** 用遊戲實際大小錄影，和參考系統同一組鏡頭並排比對，只看彩色圖。
- **爆白量測：** 在遊戲光照下量白色像素比例。

## 5. 做法與順序

照子對話 C 的建議：抄結構、配方與材質，寫進 fx_gen，不整包搬反編譯 `.dfs`。反編譯檔引用大量 `/Game/TPS` 資產與 `NE_*` 模板，直接建會報 DFX3001、DFX5023。

1. **定配方：** 每種形狀讀參考 `.dfs` 的 emitter 分層、模組、曲線、壽命、尺寸，以及用到的 MI `.dsi` 的參數，寫成 kit.lua 的分層配方。
2. **移植材質：** 把第 3 節的材質移植成 omoba 的 DShader 文字源，在 omoba 用自己的 DreamShader 建置。
3. **驗證：** 用 `omoba_preview.py shoot／check` 與 ALICE 參考同鏡頭並排拍照，再實機錄影。
4. **先試一輪：** 從 omoba 最常出現的兩種形狀開始，也就是單體命中（`fx_hit`、技能命中）和減益狀態（控制、DoT，對 `NS_Debuff_*` 一整組），走完一輪確認流程通了再擴大。

## 6. 狀態

| 形狀 | 狀態 |
|---|---|
| 全部 | 未做（只完成盤點與對照） |
