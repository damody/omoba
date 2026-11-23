# 武器動補支援「每隻手一把武器」

## Why

巡檢 2026-11-24 決定：濃姬雙槍要動補，伊達之後也要刀槍雙持（右刀左槍）。
目前武器動補每支片只處理一把武器、一隻手：追蹤（`flowhmr_prop_track.py`）一次只追一隻手、顏色表以片名為 key；重定向（`flowhmr_clip.lua` → `flowhmr_ue_retarget.py weapon_aim`）只校正一根手骨；診斷（`flowhmr_diag_capture.py`）只錄一把；檢查器（`flowhmr_weapon_check.py`）只檢第一隻手；匯入（add-to-game → omfue `OmCharacterRetargetCommandlet` / `OmWeaponAim`）每支片一個 `weapon_aim`。
所以副手那把武器沒有量過、也沒有檢查，過關也不能算交付。

## What Changes

- 新增「副手武器」通道，**按片名選用**（`flowhmr_styles.lua` `OFFHAND`）：沒列的片走原本的流程，輸出逐位元不變。
- 副手武器由英雄設定推出：`both_hands=true` → 同一把鏡像到另一隻手（濃姬）；`sets.<set>.offhand=true` → 那個 set 的武器在另一隻手（伊達左槍）。主手武器照舊。
- 追蹤：副手另跑一次，顏色表 key `<片名>#l`／`#r`，輸出 `prop/<片名>#l.json`。
- 重定向：主手 `weapon_aim` 之後，對副手手骨再跑一次 `weapon_aim`，結果寫 `weapon_aim_2`。
- 診斷：同時掛兩把武器，`diag_armed`（主手，不變）之外加 `diag_armed_2`（副手手骨在前）。
- 檢查器：加 `--hand-slot 2`，讀 `diag_armed_2`、副手追蹤檔，輸出 `<片名>#l_檢核.json`，尺寸池 key 也分開。兩隻手都過才算交付。
- 匯入：add-to-game 寫 `weapon_aim_2`；omfue commandlet 讀到就對副手再套一次 `ApplyOmWeaponAim`（沒有就不變）。
- 主手雙手握（`two_hand`）和副手通道互斥。

## Impact

- 工具：`scripts/flowhmr_prop_track.py`、`flowhmr_clip.lua`、`flowhmr_ue_retarget.py`、`flowhmr_diag_capture.py`、`flowhmr_weapon_check.py`、`flowhmr_styles.lua`、`flowhmr_prop_colors.json`。
- omfue 編輯器：`OmCharacterRetargetCommandlet.cpp`（讀 `weapon_aim_2`）；遊戲執行期已在 `hand_l` 掛 `weapon_l`，不用改。
- 回歸：已交付的武器片全部重跑重定向＋檢查器，與現在的輸出比對，必須一致。
- 文件：`docs/character_pipeline/weapon-in-mocap.md`、`flowhmr-mocap.md` 拍片規則（兩把武器不同顏色）。
