## ADDED Requirements

### Requirement: 沒有坡道的懸崖擋走位但不擋視野

地圖的地形矩形標為 `passes_vision` 時 SHALL 只擋走位，MUST NOT 擋視野。沒有標的矩形 MUST 兩者都擋。

#### Scenario: 走向懸崖
- **WHEN** 單位被命令走過一段沒有坡道的懸崖
- **THEN** 單位停在崖邊，不會穿過

#### Scenario: 從高處往下看
- **WHEN** 視線只跨過標為 `passes_vision` 的矩形
- **THEN** 視線不被擋住

#### Scenario: 其他地圖不變
- **WHEN** 地圖沒有標為 `passes_vision` 的矩形
- **THEN** 走位與視野都和以前相同

### Requirement: 懸崖不得切斷地圖

產生 `nobu` 資料時 SHALL 驗證雙方三路、所有野怪、王、界內商店與建築都走得到，任何一個走不到 MUST 失敗。

#### Scenario: 營地被圍住
- **WHEN** 矩形把一個營地整圈圍住
- **THEN** 產生器回報該營地走不到並失敗

### Requirement: 地形矩形上限一致

每張地圖 MUST NOT 超過 1024 個地形矩形，後端與 Unreal bridge SHALL 使用同一個數字。

#### Scenario: 超過上限
- **WHEN** 地圖有 1025 個地形矩形
- **THEN** 載入內容時拒絕該地圖
