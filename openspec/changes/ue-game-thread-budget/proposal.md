# UE 前端遊戲執行緒進 120 fps 預算、伺服器 tick 進 16.67 ms

## Why

`nobu` 實機對局的遊戲執行緒量到 9.7–19.5 ms，超過 120 fps 的 8.33 ms。最花時間的工作幾乎都在「每收到一份伺服器快照就重算一次」：狀態查表、商店字串、未最佳化的橋接程式庫。這些答案多半和上一份快照相同。

伺服器同樣偏慢：尋路每個 tick 重算（搜尋範圍 8→16 格後更重）、狀態免疫查詢每 60 tick 一次 25 ms、v3 目錄在第一次用到時才解析（約 60 ms）、隊伍檢查點每 2 秒一次尖峰。

目標：四個鏡位客戶端 p95 ≤ 8.33 ms、p99 ≤ 16.7 ms；伺服器 tick 不超過 16.67 ms。

## What Changes

- 狀態：每個增益編號只比對一次內容表；單位身上的狀態沒變就不重算外觀；小地圖隱藏判斷同一份快照內每種狀態只算一次。
- 橋接：`om_bridge.dll` 的 dev 建置改用最佳化編譯，保留除錯斷言與溢位檢查。
- 商店：目錄內容沒變就沿用上次的解碼、簽章、推薦與快速購買清單。
- 內容表：以數字編號查詢改用索引，不再整張掃描。
- 預載：角色實際顯示的 LOD 模型在載入畫面期間載入；已知名單時只預載本局英雄的特效。
- 伺服器：尋路結果以（半徑、起終點、兩端被擋的邊）記住，答案與重算相同；免疫、狀態編號、v3 目錄表改為開局建好或記住；隊伍雜湊只在檢查點 tick 計算，除錯證據只在需要時產生。
- 量測：`OM_PERF_CAMERA_SECONDS` 指定每個鏡位停留秒數，換鏡位時輸出一行 `OM_PERF_VIEW`（該鏡位的遊戲執行緒 p50／p95／p99 與各階段耗時）。只在設定 `OM_PERF_CAMERA` 時運作。

## 不變的事

玩法、伺服器數值、射程、特效長相與出現、消失的時間點都不變。不改 Lumen、陰影等渲染設定，不動特效與動畫資產。

## Impact

- `omoba-core`：`hero_command_tick`、`moba_match`、`bots`、`dispel`、`buff_store`、`initialization`、`team_projector`、`tick_profile`；`omoba-template-ids`。
- `omfue`：`OmPresentationPreload`、`OmTooltipCatalog`、`OmUnitActor`、`OmWorldBridgeActor`、`OmShopCatalogRead`、`OmCommandBar*`、`OmPresentationPerf`、`bridge/Cargo.toml`、`codegen/src/lib.rs`。
