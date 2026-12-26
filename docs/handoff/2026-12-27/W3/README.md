# W3 退場、焦點與音效補丁

在 omoba clone 根目錄執行。兩份補丁分屬不同倉庫，可各自採用。先確認起點，並在整合工作區通過檢查後套用。

| 倉庫 | 起點 | 補丁 |
|---|---|---|
| client | `e85777fb9297fc3bf5f95e6f7cdd99eae2e54fc7` | [final-client.patch](final-client.patch) |
| omfre | `4484ca138a3b33d6b7e2f4078d2417a65864c730` | [final-omfre.patch](final-omfre.patch) |

```powershell
git -C client apply --check ../docs/handoff/2026-12-27/W3/final-client.patch
git -C client apply ../docs/handoff/2026-12-27/W3/final-client.patch
git -C omfre apply --check ../docs/handoff/2026-12-27/W3/final-omfre.patch
git -C omfre apply ../docs/handoff/2026-12-27/W3/final-omfre.patch
```

client 含 min50 與兩份回歸測例，並納入 W9 首次輸入前的焦點補送。涵蓋退場原因、晚到快照、換代、同格游標及首次輸入。omfre 含 W1 同源同音 80ms 納秒界線修正及手動音訊測例。各庫只套這裡的合版一次。

兩份補丁均通過 `git apply --check`，套合內容逐檔一致。五份 Rust 原始碼通過 rustfmt 解析。Lua 短驗證涵蓋最短退場、675 列音訊界線、8 組焦點狀態、12 組手勢入口及 48 組首按。Rust 測例執行、桌面焦點、正式橋、混音及信長圖仍待整合驗收。

本地重跑 Lua 和核對隔離副本需 `target/codex-night-1226/` 裡的 W3、W1、W7、W9 與既有模型依賴。入口為 `target/codex-night-1226/W3/final-merge.lua`，詳細本地記錄為同目錄的 `FINAL.md`。兩份合版補丁可直接套用，套用本身不需本地夜班目錄。
