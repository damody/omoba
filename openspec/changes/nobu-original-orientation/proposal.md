# nobu 畫面方向與原作一致

## Why

原作是右手座標，Unreal 是左手座標。`nobu` 直接用原作座標時，玩家看到的是原作的鏡像。

## What Changes

- 產生 `nobu_map.lua` 與 `OmNobuTerrain.inl` 時，每個點對調 x、y。
- 原作資料 `docs/character_pipeline/maps/nobu.lua` 不變。

## Capabilities

### New Capabilities

- `map-orientation`：`nobu` 的畫面方向與原作相同。

## Impact

- 只有 `nobu` 的資料與測試座標；引擎、鏡頭與其他地圖不變。
