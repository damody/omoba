## ADDED Requirements

### Requirement: nobu 的畫面方向與原作相同

`nobu` 在預設鏡頭下 SHALL 與原作同方向：織田方基地在右下，聯軍方基地在左上。後端地圖與畫面地形 MUST 使用同一種座標。

#### Scenario: 俯視比對
- **WHEN** 以預設鏡頭方向俯視整張 `nobu`
- **THEN** 不經轉向或鏡射，建築、路線與水面的位置和原作一致

#### Scenario: 其他地圖不變
- **WHEN** 載入其他地圖
- **THEN** 座標、畫面與操作都和以前相同
