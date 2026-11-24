## ADDED Requirements

### Requirement: 手肘繞肩腕線的轉角每格限速

在有逐格狀態的 retarget（python `wrist_swivel`，經 `wrist_share_shoulder` 的 state）和遊戲端（C++ `OmWristSwivel` 帶 Track）中，系統 SHALL 讓肘位繞肩腕線的變化相對前一格不超過 `SWIVEL_STEP_MAX_DEG`（20°）。超過的部分改由既有的「整條手臂繞肩膀甩」吸收；手的朝向 SHALL 與限速前相同，腕位相對限速前的移動 SHALL 每格不超過 0.5 cm（試跑上限 20° 為 0.22 cm）。

#### Scenario: 收刀段手腕彎曲遠超上限
- **WHEN** 淺井 Critical3 retarget，第 52～60 格手腕彎曲為 81～91°
- **THEN** 量最終肘位繞肩腕線的變化（掃描用的指標，不只看 φ）：每格不超過上限；「相鄰兩格方向相反、兩格都超過 10°」的次數不多於現行（振盪本身留待後續，見 design）；手的朝向差 0，腕位和刀尖的移動在上限內；遊戲片和 demo 的 lhcmp 在第 56 格與限速區段最後一格都對齊

#### Scenario: 彎曲回到上限以內的那一格
- **WHEN** 前一格轉了 φ=40°，這一格的彎曲已經不超過 70°
- **THEN** 這一格不直接回到 φ=0。候選依序比：先比肘位跳動是否在上限內，再比彎曲是否合格，最後比 |φ|。所以只有真的沒有合格候選時才多甩肩膀，φ 會逐格回到 0

### Requirement: 沒跳的片逐 key 不變

任何一格的肘位跳動都沒有超過上限的片，系統 SHALL 產出與本變更前逐位元相同的 retarget 結果（json、retargeted clip）與遊戲片。

#### Scenario: 回歸
- **WHEN** 對 B-elbow-jumps-scan.json 裡沒有 swivel 跳動的已交付片（例如雜賀全組）重跑 retarget 與 add-to-game
- **THEN** retarget json 除了時間戳以外逐字相同，lhcmp 對 HEAD 為 0
