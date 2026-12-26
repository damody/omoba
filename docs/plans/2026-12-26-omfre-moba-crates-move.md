# 把信長 MOBA 的 12 個 crate 搬出 omfre

狀態：協調者 2026-12-26 核准作法。預定 2026-12-26 18:13 凍結時搬，條件見「時間」。背景見 `omfre/docs/engine-layers.md` 第 1 節。

## 要決定的三件事

| 題目 | 建議 | 理由 |
|---|---|---|
| 放哪裡 | 主 repo 的 `client/`：`client/crates/om-game` 等 12 個、`client/android/`、`client/Cargo.toml`、`client/Cargo.lock` | 和 `omfre/crates/<名稱>` 一樣深，指到 `../../../omoba-core` 的路徑**一個字都不用改**；要改的只有指到引擎的那一種 |
| 提交歷史 | 不搬。舊歷史留在 omfre，搬家提交寫明來源提交 | 把歷史併進主 repo 要改寫或合併兩邊歷史，主 repo 每天有很多人推送，風險大過好處 |
| 名稱 | crate 名稱不改 | 改名會讓搬家提交分不出「搬」和「改」 |

不改行為：這次只搬檔、改路徑。編出來的執行檔行為要和搬之前相同。

## 前提（全部做完才排日期）

1. `om-trace` 已在 `omfre/crates/om-trace`。
2. `om-assets`、`om-audio`、`om-harness`、`om-tools` 已不相依這 12 個。**這是硬條件**：不然搬完引擎會反過來指到主 repo，omfre 編不過。
3. `lua omfre\tools\check_independence.lua` 只剩這 12 個、`android/app` 與 `ok-*` 的項目。
4. `ok-*` 那 7 個與編輯器試作改相依 `om-widgets`。使用者 2026-12-26 10:04 同意，只改設定檔，W20 做。**沒改完就不能搬**：它們在 omfre 的根 workspace 裡會找不到 `om-ui`，整個 omfre 都編不過。

## 要改的東西

| 類別 | 數量 | 怎麼改 |
|---|---|---|
| 指到引擎的相依（`../om-vk` 之類） | 12 個 crate、74 處裡屬於引擎的那些 | 改成 `../../../omfre/crates/…`，程式改寫、逐檔核對 |
| `android/app` 與 `offline` | 2 份 `Cargo.toml` | 同上 |
| 測試讀 `../../target/packages`、`../../target/tools` | 5 個檔 7 處以上 | 套件與工具仍放 `omfre/target`，改成指過去 |
| 主 repo 工具寫死的 `omfre/crates`、`omfre/android` | 11 支 | 集中到一個新的小模組 `scripts/omfre_paths.lua`，之後再搬只改一處 |
| 用 `-p om-game`、`-p om-launcher` 等編譯的工具 | 9 支 | `omfre/Cargo.toml` 換成 `client/Cargo.toml` |
| 整合與發佈用的原始碼快照（`omfre_run_client.mirror_source`） | 1 處 | 多複製 `client/`。漏了會編到舊程式，所以要有測試 |
| 鎖定檔 | 1 份拆 2 份 | 由現在的 `omfre/Cargo.lock` 複製再刪減，用 `--locked` 確認第三方版本全部沒變 |
| 文件連結、`COORDINATION.md` 的檔案所有權、`AGENTS.md` | | 最後一個提交 |

編譯輸出：`client/` 用自己的 `client/target`。各線第一次要全部重編，約多用一份磁碟空間；搬完提醒大家清 `omfre/target` 裡不用的部分，不代刪。

## 各線還沒放回的修改怎麼辦

- 凍結前一輪公告日期，請各線盡量先放回。
- 來不及的修改檔用一支工具改路徑：`a/crates/om-ui/…` → `a/client/crates/om-ui/…`，套到主 repo。純文字換路徑，內容不動。
- 搬家後 omfre 舊位置沒有檔案，套舊修改會直接失敗，不會默默寫到沒人編的地方。

## 當天步驟（整合凍結時）

1. 協調者宣布凍結，12 個 crate 與 `android/` 不收任何修改。記下兩個倉庫的提交編號與工作目錄裡未提交的檔。
2. 在私人副本先完整演練一次：電腦版、手機版編譯，全部測試，三場驗收局。**演練沒全過就不搬，順延一輪。**
3. 主 repo：加入 `client/`（內容逐檔雜湊與來源相同，另外才改路徑，分兩個提交）、改工具。
4. omfre：移除 12 個與 `android/`，更新 workspace 與檢查清單。
5. 主 repo：更新 omfre 指標。3～5 連續做完再推送；推送順序是 omfre 先、主 repo 後，中間主 repo 仍指舊的 omfre 提交，別人拉下來也編得過。
6. 驗證後解除凍結，通知全線。

退回：主 repo 用一個還原提交，指標退回舊的 omfre 提交；omfre 也用還原提交。不改歷史、不強推。

## 驗收

- 12 個 crate 與手機版：編譯過、測試數量與搬之前相同、0 失敗。
- 用搬前與搬後的執行檔播同一份錄檔，出圖逐位元組相同。
- 電腦版、手機版各打一包，跑完整合腳本的三場驗收。
- omfre 單獨 clone：編譯、測試、`examples/minimal` 與 `examples/tour` 出圖。
- `tools/check_independence.lua` 剩 0 筆，清單檔刪掉。

## 時間

| 時刻（2026-12-26） | 做什麼 | 不過的話 |
|---|---|---|
| 14:13 那輪 | 前提 1、2、4 全部放回，檢查工具剩 35 筆 | 任何一項沒進來，整件順延到 22:13 |
| 14:13 之後 | 請 W17 公告：下一輪不收這 12 個 crate 與手機程式的其他修改；接著在私人副本完整演練 | 演練沒全過，順延到 22:13 |
| 17:33 | W14 的機器人交件 | 沒趕上就等搬完，用改路徑工具換到新位置再放 |
| 18:13 凍結 | 依序放：W14 的機器人 → 行為版本 21（秋山石碑、英雄合成檔重做與檢查） → 照「當天步驟」正式搬，搬家是那輪最後一個寫入 | 中途不過就不推送，順延；前兩項不受影響 |

前提沒齊就順延，不做一半。

## 還沒查清楚

- 引擎 crate 的部分測試會讀 `omfue`、`omoba_art`、主 repo `docs`（`dfx-*`、`om-assets`、`om-tools`）。單獨 clone 時這些測試會失敗，要改用小樣本或搬到主 repo。這算步驟 3 的範圍，數量還沒逐一盤點。
- 世紀自走棋若也用 `om-ui`，要一起確認。
