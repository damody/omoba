# nobu 的高地視野

## Why

原作的低處看不到高處。`nobu` 已有懸崖與坡道，但視野規則仍當成平地，站在崖下就看得到崖上。使用者 2026-12-23 決定照原作做進規則。

## What Changes

- 地圖可以帶 `ground_levels`：每個地磚角的高度等級，取自原作地圖檔。
- 低處的視野來源看不到較高處的敵方單位與地面；高處看得到低處，同高互看。
- 飛行單位與揭示類技能不受限；自己隊的單位不會因此消失。
- 只有 `nobu` 帶等級，其他地圖行為不變。

## Capabilities

### New Capabilities

- `map-high-ground-vision`：低處看不到高處。

## Impact

- Rust：`omoba-template-ids`（資料）、`omoba-core`（視野判定、戰爭迷霧取樣、道具與召喚物的目標可見判定）。
- 視野半徑、射程、傷害與封包格式不變。
