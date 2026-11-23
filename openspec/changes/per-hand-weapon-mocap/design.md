# 設計

## 選用與武器來源

- `flowhmr_styles.lua`：`M.OFFHAND={<片名>=true}`。只有列在這裡的片才走副手通道，避免已交付的伊達槍片、濃姬以外的 both_hands 片被改到。
- `flowhmr_clip.lua offhand_spec(hero, set)`：
  - 英雄主武器 `both_hands=true`：副手 = 主武器鏡像到另一隻手（`hand_l`），grip／center_z 相同，roll 依遊戲 `weapon_l` 的鏡像規則。
  - 英雄有 `sets.<s>.offhand=true` 且這支片不是那個 set 的片：副手 = 那個 set 的武器（伊達右刀左槍：主手刀、副手槍）。
  - 都沒有或兩個都有：報錯，不猜。
  - 主手是雙手握（長槍、火槍那種 two_hand）：報錯（一隻手不能同時扶主武器又拿副武器）。刀類的「手靠近時才雙手」（two_hand_mode close，伊達的刀）在副手片裡直接關掉，主手一律單手。

## 檔名與 key

副手用手別後綴，主手的檔名、key 完全不動：

| 項目 | 主手（不變） | 副手 |
|---|---|---|
| 顏色表 | `<片名>` | `<片名>#l`（或 `#r`） |
| 追蹤 | `prop/<片名>.json` | `prop/<片名>#l.json`，`grip_hand` 為副手 |
| 重定向結果 | `weapon_aim` | `weapon_aim_2` |
| 診斷 | `diag_armed` | `diag_armed_2` |
| 檢查輸出 | `<片名>_檢核.json` | `<片名>#l_檢核.json` |
| 尺寸池 | `<片名>` | `<片名>#l` |

## 各層

1. 追蹤 `flowhmr_prop_track.py`：加 `--colors-key KEY`、`--out PATH`（預設維持片名與 `prop/<片名>.json`）。副手呼叫時 `--grip-hand` 給副手。兩把同色會搶線，所以拍片規定兩把不同色；追蹤時另一把的顏色不在這次的顏色組裡，自然排除。
2. `flowhmr_clip.lua`：`plan.weapon2`、`plan.prop_aim2`（`prop_aim` 參數化手別與檔名，快取比對含手別）。
3. `flowhmr_ue_retarget.py`：`weapon_aim(anim, spec, aim, key='weapon_aim')`；主手照舊，之後 `if plan.get('weapon2')` 對副手呼叫，`key='weapon_aim_2'`。兩次 `weapon_aim` 改的是不同手臂的骨頭（各自的 hand／lowerarm／upperarm），互不影響；`twist_state` 等狀態各自獨立。`attach_weapon` 加 tag 參數，副手 `flowhmr_weapon_2`。
4. `flowhmr_diag_capture.py armed()`：已能指定 bone；diag 端對第二個 tag 再錄一次，寫 `diag_armed_2`。
5. `flowhmr_weapon_check.py`：`--hand-slot 2` 時 render 讀 `diag_armed_2`、追蹤讀副手檔、輸出與尺寸池用副手 key；其餘判定（10° 門檻、jerk、size、grip）不變。
6. add-to-game：`added[].weapon_aim_2`，assert 副手 bone 與 `weapon_aim_2.bone` 一致。omfue commandlet：`TMap<FString,FOmWeaponAim> WeaponAims2`，主手套完再套副手。

## 回歸

- 基準：已交付武器片（live_set 34 支＋近期交付）的重定向 json、`_檢核.json` 先用現行程式輸出到私人資料夾。
- 改完用新程式再跑一次、逐檔比對（數值完全相同）。任何差異就停下來查，不交付。
- body_check 只讀骨架，不受影響，但一起比。

## 不做

- 一支片兩把以上武器、主手雙手握＋副手。
- 遊戲執行期改動（已有 `weapon_l`）。
