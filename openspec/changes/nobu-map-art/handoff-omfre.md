# 給 omfre 的交接：nobu 地形與美術

基準是 omfue `08acb2b0`。以下是它之後的變更，全部已提交，沒有未提交的地圖修改。

## 提交範圍

最終版：omfue `1c6704b5`、主專案 `69ee8f45`。編號是 2026-12-24 改寫提交作者之後的；更早的編號對照見 `docs/plans/2026-12-24-author-rewrite/`。

- omfue：`7208d6f7`（柵欄、軍旗、草）、`b8a2bc27`（手繪地表與水面）、`c385985b`（松、杉、楓）、`52da3990`（打光）、`b2576239`（戰爭迷霧）、`e583ee19`（17 種小物）、`19b16cd3`（樹暗部補光、迷霧調淡、軍旗讓開）、`59185f60`（新竹、新楓、香蒲）、`33022851`（防禦塔與兵營）、`39b3e3f9`（塔放寬、隊伍色、點選半徑）、`0e309f61`（地面重做）、`88a9a7f2`（主堡、大將塔、泉水、商店）、`ee0439aa`（泉水移位）、`68d2f902`（亮度分層、商店讓開）、`acb51ec7`（泉水來源貼圖）、`1c6704b5`（碼頭棧台、迷霧裡的水面）。中間夾有其他工作的提交，請挑這幾個看。
- 主專案：`openspec/changes/nobu-map-art/` 與 `scripts/gen_nobu_*.lua` 到 `69ee8f45` 為止的提交。
- 地圖自 2026-12-26 起由 omfre 的 W6 接手；上面十六筆都已移植到 omfre，紀錄在 `omfre/docs/status/W6.md`。

## 改動落點

| 類別 | 檔案 | 內容 |
|---|---|---|
| Lua 資料與生成器 | `scripts/gen_nobu_scenery.lua` | 新增 `--format props`：95 件小物。`--format json` 的內容沒有變，仍只有柵欄、旗、草 |
| C++ 擺放資料 | `OmRuntime/Private/OmNobuProps.inl` | 小物的種類、座標、朝向、大小 |
| C++ 呈現邏輯 | `OmRuntime` 的 `OmMapScenery.h/.cpp` | 樹的外觀 `TreeLook`、讓開視線 `KeepInView`、小物的擺法 `PropModel` |
| C++ 呈現邏輯 | `OmGenerated` 的 `OmWorldBridgeActor` | 樹種替換（松、杉、楓）、小物實例化、細節層級依放大倍數 |
| C++ 呈現邏輯 | `OmRuntime` 的 `OmWorldPresentationActor` | 打光（關灰霧、雲、間接光、反射）、戰爭迷霧 |
| 材質 | `DShader/Omoba/NobuTerrainV1/` | 地表、水面、戰爭迷霧 |
| 材質 | `DShader/Omoba/Structures/TripoStaticShared/` | `M_TripoTree`（樹）、`M_MapScenery`（擺設）與各自的調色檔 `MI_canopy_*`、`MI_map_*` |
| 建築外觀 | `OmWorldBridgeActor` 的 `StructureLooks`、`SyncMapLandmarks`，材質 `M_TeamStructure` 與 `MI_team_*` | 防禦塔、兵營、主堡、大將塔、泉水、商店換新模型；洋紅處換成隊伍色；開關 `om.StructureArt` |
| 亮度分層 | `OmMapScenery` 的 `Backdrop`、`FogOfWarLight`；材質參數 `BackdropLight`、`BackdropSaturation`（地表、水、樹、擺設），迷霧材質 `Light` | 背景 0.8、彩度 0.9、迷霧 0.93、迷霧裡的水 0.85（`WaterLight`、`WaterZ`）；建築與單位不套用；亮度傳入材質前先做 2.2 次方 |
| 模型與貼圖 | `SourceArt/Structures/TripoStaticV1/` | 松、杉、楓、17 種小物、軍旗改成雙面 |

`OmTerrainField`（地形高度）在這段期間沒有改。

## 移植時要注意

- 小物的 JSON：`tools\lua\lua.exe scripts\gen_nobu_scenery.lua --format props-json`，預設寫到 `omfre/crates/om-content/data/nobu-props.json`，支援 `--check`。內容和 `OmNobuProps.inl` 相同，與 `nobu-scenery.json` 分開。
- 小物大小的意義分兩種：石柱、香蒲、火盆、武器架是高度，其他是最寬的一邊。
- 橋、船、烏龜在有水的地方浮在水面，水面比第 0 階低 98 單位。
- 戰爭迷霧用伺服器的視野格，前端不自行推算。
- 地面（2026-12-24 重做）：`M_nobu_terrain` 改讀 `SourceArt/NobuTerrainV1/T_nobu_*.png` 五張 512 像素貼圖，顏色是 sRGB，透明通道是線性的高低值。貼圖的上方對應世界的 +X，右方對應 +Y。取樣要自己給導數，否則兩份錯開的交界會出現細線。
