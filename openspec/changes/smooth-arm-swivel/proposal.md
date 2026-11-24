# 手臂繞肩腕線的轉角（wrist_swivel）逐格限速，收刀段手肘不再一格跳

## Why

淺井 Critical3 部分交付（2026-11-24）時，lhcmp 有一格不過：第 56 格（約 1.87 秒，收刀段），右上臂差 31.5°、右前臂差 15.5°、右肘差 3.1 cm。手掌和整條左臂每格都是 0，差的只有右肘繞著「肩到手腕」那條線的位置。katana2h 查到：demo 本身在收刀段也一格一格跳，只是遊戲晚一格才跳。巡檢決定第 56 格不擋進遊戲，改開這份 proposal。

### 實測：為什麼會跳（B，私人 retarget 加除錯輸出，`target/flowhmr/land/b-placeholder/swdbg/`）

把 `flowhmr_ue_retarget.py wrist_swivel` 每格的輸入彎曲、搜到的轉角 φ、相對前一格的肘位跳動印出來。這次 retarget 的 two_hand_lines、lines_final、faces、weights 都和共用 json 逐值相同：

| key | 修正前手腕彎曲 | φ（繞肩腕線） | 肘位跳動 | 修正後彎曲 |
|---|---|---|---|---|
| 52 | 80.8° | 34.5° | +6.5° | 70.0° |
| 53 | 83.8° | 49.5° | +15.3° | 69.9° |
| 54 | 85.9° | 69.0° | +19.6° | 70.0° |
| 55 | 84.6° | 57.0° | −12.2° | 68.6° |
| 56 | 81.5° | 33.0° | **−24.3°** | 69.9° |
| 57 | 81.0° | 31.5° | −1.8° | 69.8° |
| 59 | 88.2° | 70.5° | **+31.3°** | 72.1° |
| 60 | 91.2° | 70.5° | −0.1° | 74.9° |

katana2h 原本推測「手腕彎曲剛好貼在 70° 上限附近，判斷差一格」，實測結果不是這樣：收刀段整段彎曲都在 81～91°，遠超過上限，每一格都要轉。真正的原因是：

- `wrist_swivel` 每格各自搜「能把彎曲壓到 70° 以內、轉角最小的 φ」。肘位跳動只在候選都合格時才拿來比大小。
- 這段要的 φ 對彎曲非常敏感：彎曲 81° 只要轉 33°，86° 就要轉 69°。所以手腕彎曲每格差幾度，手肘就繞肩腕線甩 15～31°。
- 遊戲的 `OmWristSwivel`（OmWeaponAim.cpp）是同一套演算法。輸入只要有一點數值差，φ 的轉折就會差一格，這就是第 56 格的來源。

### 影響範圍（B 掃描，`B-elbow-jumps-scan.json`）

用 lhcmp 的 dump_pose 倒出遊戲裡 307 支片的 demo（FlowhmrVerify 的 retargeted clip），逐格量上臂相對骨盆的變化：

- 99 支片有上臂相鄰格跳 >20° 的格子，共 563 格。其中很多是快速動作本身，例如揮砍、倒地。
- 其中「肘繞肩腕線」也跳 >20° 的，比較像 swivel 造成的：52 支片、61 條手臂（右 25、左 36）、182 格。雙手武器 44 支。
- 最多的：淺井 FlashCut（右 10 格）、Death（9）、Critical2、FangSlash（各 7）；伊達借用的淺井片也同樣出現；佐佐木 Attack（7）、服部 Attack3（6）、村上 Critical2（左 6）。
- 淺井 Critical3 右臂在第 56 格（−24.1°）、第 59 格（+31.4°）有跳，和 katana2h 量到的一致。
- 左臂的跳動大多不走 wrist_swivel，而是 OmTwoHandGrip 的左手。這份 proposal 只處理 wrist_swivel，左臂另外列出來，不在這次範圍內。

**這次能期待的效果**（A 二審）：去掉超過 20° 的單格跳動，讓遊戲和 demo 的 lhcmp 對齊。跳動會被攤到下一格，例如淺井 C3 第 56 格 −24.1° 變 −18.1°、第 59 格 31.4° 變 19.7°，但第 60 格多出 11.8° 的追趕，所以肉眼可能還看得出來。來回振盪不在這次範圍。

## What Changes

- `wrist_swivel`（python）和 `OmWristSwivel`（C++）在有逐格狀態（state／Track）的呼叫中，加上**每格轉角變化上限** `SWIVEL_STEP_MAX_DEG`（提案 20°）：搜到的 φ 如果讓肘位比前一格跳超過上限，就把 φ 收在「肘位跳動剛好等於上限」的位置。
- 被收住而沒壓到 70° 的那一點彎曲，交給後面既有的處理：`wrist_share_shoulder` 和 `OmWristShareShoulder`（OmWeaponAim.cpp:128-169）會把超過上限的彎曲改成整條手臂繞肩膀甩。**手的朝向**仍然逐格精確；但轉軸經過肩膀，**腕位會跟著移動**（A 審查更正）。OmTwoHandGrip.cpp:278 直接拿這個腕位當右手位置，所以雙手武器的握點和刀身也會跟著移。限速之後肩膀甩的量變大，腕位移動也會變大，必須量測並設上限。
- 硬上限的版本只在跳動超過上限時才生效，沒跳的片**逐 key 不變**。但收刀段的跳動是一正一負的來回（+15、+20、−12、−24、−2、+31），硬上限 20° 收不到這種振盪（A 審查）。所以上限值和限速方式（硬上限 10～20°，或軟限制），等私人試跑的數字出來再決定，見 design。
- 沒有逐格狀態的呼叫點（python 1260、1950 行，C++ OmWeaponAim.cpp:254）維持原樣，另外列為後續。

## Impact

- python：`scripts/flowhmr_ue_retarget.py`（wrist_swivel、wrist_share_shoulder 的 state）。不是 live 輸入，可以直接 commit。
- C++：`omfue/Plugins/OmRuntime/Source/OmEditor/Private/OmWeaponAim.cpp`／`.h`（OmWristSwivel）。實際會生效的呼叫點只有 `OmTwoHandGrip.cpp:268`（bShoulder 且不是 bShoulderSplit：OmWristShareShoulder 帶 Track、bSwivel=true）。bShoulderSplit 不做 swivel；weapon_aim 路徑（OmWeaponAim.cpp:254）沒有 Track，這次都不受影響。屬於 live 輸入，影子檔交玉子 `land_to_live`。
- 順序（巡檢 2026-11-24）：排在 land_blend 驗收並 commit 之後，不讓兩個沒 commit 的 C++ 改動同時留在 live。
- 已交付的片要重新 retarget 並 add-to-game 才會吃到新行為。只重做清單上有跳的片，並且用 `--deliver` 匯入。
