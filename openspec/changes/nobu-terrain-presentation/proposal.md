# nobu 地圖的地形呈現

## Why

`nobu` 地圖的規則資料（塔、兵營、樹、不可通行格）已經照原作還原，但 Unreal 畫面還是一片平地：原作的高地、懸崖、斜坡與湖都看不到，懸崖擋路的地方只看得到一排排石塊。使用者 2026-12-23 要求把原作 `nobu` 的地形做進遊戲。

## What Changes

- 從原作地圖的格子資料產生一份 Unreal 用的地形資料（等級、水面、道路），由 `scripts/gen_nobu_terrain.lua` 產出。
- Unreal 前端依這份資料畫出地面：每級 128 單位、懸崖是陡面、道路上的高低差是斜坡、水面頂點是湖。
- 單位、建築、樹、特效、點擊與鏡頭都以同一個高度函式貼在地面上。
- 其他地圖不變；伺服器規則、數值、射程與可通行判定都不變。

## Capabilities

### New Capabilities

- `map-terrain-presentation`：有高低差的地圖在前端怎麼畫、單位怎麼貼地。

## Impact

- 前端：`omfue` 的 OmRuntime、OmGenerated（`OmWorldBridgeActor`）與 `DShader/Omoba/NobuTerrainV1`。
- 工具：`scripts/gen_nobu_map.lua`（多輸出道路邊）、`scripts/gen_nobu_terrain.lua`。
- 不動 Rust、ABI 與 `nobu_map.lua`。
