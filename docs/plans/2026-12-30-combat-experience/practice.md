# 單人練習場

在 Windows 開發版大廳的「加入對局」頁面按練習按鈕，接著選英雄。已經在等連線、選角或練習時，不能再開第二場。選角與練習會開獨立視窗，結束後回到原大廳。只有本機有完整啟動工具與後端的專案版才提供這組按鈕。

| 按鈕 | 啟動參數 | 對手 |
|---|---|---|
| 固定木樁 | `fixed` | 6 號英雄站定，血量 50 倍，不會還手 |
| 移動木樁 | `moving` | 6 號英雄沿固定路線來回走，血量 50 倍 |
| 敵方還手 | `counter` | 正常血量，靠近時會反擊 |

第一席為玩家，其餘九席由伺服器控制。開局 18 級，不出兵，帶赤雷卷、落石、雷之卷、吹箭與鬼撤。可在左下角對戰事件視窗輸入 `help`。這些指令沿用原有測試局機制，未開測試指令的伺服器不會接受。

| 操作 | 效果 |
|---|---|
| `level 25`、`gold 5000`、`item blowgun` | 升級、加金錢、取得道具，仍受背包規則限制 |
| `cd off`、`mana on`、`refill on` | 免冷卻、持續補魔、持續回血 |
| `revive`、`tp 6` | 復活、到目標旁 |
| `reset` | 清除暫時狀態與當下動作，保留本局 |
| Alt＋退格鍵 | 回到場上再按。結束本局，沿用同一份選角和程式重新開場，清除投射物和待處理輸入。額外購買、金錢與測試指令也會一併重置。 |

## 本機啟動與核對

從專案根目錄執行。第一條命令預設淺井長政，第二條開選角。第一次建置需要一段時間，現成版本可加 `--no-build`，來源過期會拒絕開場。

```powershell
.\target\coord72\lua-guard.exe (Resolve-Path scripts/omfre_run.lua).Path --practice fixed
.\target\coord72\lua-guard.exe (Resolve-Path scripts/omfre_run.lua).Path --practice moving --interactive-selection
.\target\coord72\lua-guard.exe (Resolve-Path scripts/tests/omfre_practice_test.lua).Path --lock
```

`--practice` 放在第一項。可以用 `--hero 1=saika_magoichi` 直接選角。只接受回環位址，不能指定外部伺服器或自訂配方。局內不走配對服務。開局檔位於 `target/omfre-runs`，重開的程序紀錄分放在該局的 `round-2`、`round-3` 等目錄，沿用原有 DLL 和執行檔副本。

## 2026-12-30 本機功能驗證

實際啟動單人練習三次，都由啟動器在時限結束時收回，未跑完整場。紀錄在 `target/combat-1230/practice/`。第一場建立之後，共用通訊程式的變更導致最新整合建置失敗，因此後兩場沿用第一場封存的遊戲執行檔、後端、執行期與腳本，沒有驗證之後的整合版。

| 場景 | 證據 |
|---|---|
| 固定木樁 | `live1/ue-p1.log` 收到 help 回覆，55 秒後正常清理 |
| 移動木樁 | `live4-selection/ue.log` 淺井選角、鎖定、定案各一次。`live4/ue-p1.log` 升級、加錢、免冷卻、補魔、補血、清狀態、傳送七項均回報 Applied，金錢從 2000 增為 7000。未逐格比對巡邏路徑 |
| 敵方還手 | `live5/ue-p1.log` 雜賀孫市在第 83 格死亡，復活指令後第 230 格復活，第 551 格擊殺數增加 |

三種配方通過伺服器鎖定驗證。大廳測例驗證未開放、連線中及已在練習時不能另開。實際點擊桌面大廳按鈕尚未驗證。

## 同日補驗

- 通訊程式修正後，改用 20:54:10 的整合前端（SHA256 前八碼 `882BDB43`），與第一局封存後端、執行期及腳本重新打反擊局。見 `live6/ue-p1.log`，第 83 格死亡，第 217 格復活。用同局 `screen-1.omenv` 重播，`shots/tick-110.png` 與 `tick-160.png` 顯示首殺通知擋住死亡回顧，`tick-240.png` 顯示復活後已收合。
- 21:03:43 的前端（`F04AB272`）用同一錄檔覆驗，首殺通知與回顧在 1280×720 及 960×540 都已分開。可對照[原版](../../../target/combat-1230/practice/live6/shots/tick-110.png)、[修正版](../../../target/combat-1230/practice/live6/fix720/tick-110.png)與[小視窗](../../../target/combat-1230/practice/live6/fix540/tick-110.png)。這版逐筆傷害來源缺資料仍顯示未知，右側分類統計可見來源。
- 21:05:23 的前端（`6EADC8CA`）同錄檔覆驗，[首殺](../../../target/combat-1230/practice/live6/final720/tick-110.png)顯示「當下　致死 物理傷害 117」，[第二次死亡](../../../target/combat-1230/practice/live6/final720/tick-750.png)可見多次物理傷害，不再重複列出同筆生命變化。這是錄檔重播驗證，沒有另開新版後端。
- 離屏測試副本只增加鍵盤事件與自動結束，輸入走遊戲的 `Session::event`。第一局加錢至 7000，送出左 Alt 與退格事件後，啟動器正常收回第一局、啟動相同配方的第二局。約 4.6 秒後，新局第 42 格金錢恢復 2000，第 221 格主動結束。見 [第一局](../../../target/combat-1230/practice/live7/ue-p1.log)及[第二局](../../../target/combat-1230/practice/live7/round-2/ue-p1.log)，兩局的 `lifecycle.json` 都記載啟動與清理成功。未經實體鍵盤操作。
