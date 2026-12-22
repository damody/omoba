## 1. 資料

- [x] 1.1 證實每級 128 單位、水面等級與道路邊的順序，`gen_nobu_map.lua` 輸出道路邊
- [x] 1.2 `gen_nobu_terrain.lua` 產出 Unreal 用資料，`scripts/tests/nobu_terrain_test.lua` 核對建築與王的高度

## 2. 前端

- [x] 2.1 高度函式與網格（`OmTerrainField`），自動測試 `Om.Runtime.TerrainField`
- [x] 2.2 單位、樹、建築、地面圈、點擊與鏡頭改用高度函式
- [x] 2.3 地面與水的材質

## 3. 驗收

- [x] 3.1 `nobu` 實機截圖、與原作俯視對照、中路錄影
- [x] 3.2 其他地圖實機不變，效能在預算內
