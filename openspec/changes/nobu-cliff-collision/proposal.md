# nobu 地圖的懸崖擋路

## Why

`nobu` 的畫面已有懸崖，但原作 gridnav 沒有標出大多數懸崖邊（Dota 由高低差自動擋住），單位能直接走上懸崖。

## What Changes

- 地圖的地形矩形多一個 `passes_vision` 欄位：只擋走位、不擋視野。沒寫就和以前一樣兩者都擋。
- `nobu` 多 622 個懸崖矩形，由 `scripts/gen_nobu_map_content.lua` 從原作等級與道路邊產生。
- 每張地圖的地形矩形上限由 512 提高到 1024，後端與 Unreal bridge 一致。

## Capabilities

### New Capabilities

- `map-cliff-collision`：沒有坡道的高低差擋走位、不擋視野。

## Impact

- Rust：`omoba-template-ids`、`omoba-core` 的 `moba_map_layout`、`omfue/bridge` 的上限常數。
- 其他地圖的資料與行為不變；高地視野不在這次範圍。
