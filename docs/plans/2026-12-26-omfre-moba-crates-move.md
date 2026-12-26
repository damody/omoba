# 把信長 MOBA 的 12 個 crate 搬出 omfre

狀態：使用者 2026-12-26 開好私人倉庫 <https://github.com/damody/rnobu>，並決定「這個專案獨有的程式或資源放 rnobu，引擎或共用的放 omfre」。目標 2026-12-26 18:13 那輪搬第一步；演練沒全過就順延到 22:13。2027-01-05 前沒搬完，就等 1 月 15 日展示後。背景見 `omfre/docs/engine-layers.md` 第 1 節。

## 要決定的三件事

| 題目 | 建議 | 理由 |
|---|---|---|
| 放哪裡 | 新的私人倉庫，當主 repo 的子模組放在 `client/`：`client/crates/om-game` 等 12 個、`client/android/`、`client/Cargo.toml`、`client/Cargo.lock` | 和 `omfre/crates/<名稱>` 一樣深，指到 `../../../omoba-core` 的路徑**一個字都不用改**；要改的只有指到引擎的那一種 |
| 提交歷史 | 不搬。舊歷史留在 omfre，搬家提交寫明來源提交 | 新倉庫從搬家那天開始，不必改寫舊歷史 |
| 名稱 | crate 名稱不改 | 改名會讓搬家提交分不出「搬」和「改」 |

不改行為：這次只搬檔、改路徑。編出來的執行檔行為要和搬之前相同。

## 前提（全部做完才能搬）

1. `om-trace` 已在 `omfre/crates/om-trace`。
2. `om-assets`、`om-audio`、`om-harness`、`om-tools` 已不相依這 12 個。**這是硬條件**：不然搬完引擎會反過來指到 omfre 外面，omfre 編不過。
3. `lua omfre\tools\check_independence.lua` 只剩這 12 個與 `android/app` 的項目，共 35 筆。
4. `ok-*` 那 7 個與編輯器試作改相依 `om-widgets`。使用者 2026-12-26 10:04 同意，只改設定檔，W20 做。**沒改完就不能搬**：它們在 omfre 的根 workspace 裡會找不到 `om-ui`，整個 omfre 都編不過。

5. 引擎裡用檔案路徑直接引用遊戲的四個檔要先處理：
   - `om-assets/src/manifest.rs` 寫死遊戲的材質資料夾：改成新舊位置都認得，兩邊都沒有就報錯（W5）
   - `om-tools/src/lib.rs` 直接引用 `om-game` 的 `texels.rs`：留在引擎，由遊戲引用（W4）
   - `om-harness/tests/` 的 `ported_cues`、`ported_world` 引用 `om-cue` 的測試支援檔：跟著搬走（W4）

## 公開與私人

omfre、omb、omfue 是私人倉庫，omoba 是公開的，維持不變。12 個 crate 與手機程式放進新的私人倉庫，主 repo 只多一個子模組指標。

1. **主 repo 裡新增的工具、文件、提交說明，都不能貼進這 12 個 crate 的程式內容。** 改路徑的工具只比對檔名與路徑寫法。
2. 推送只准到 `https://github.com/damody/rnobu`，每次推送前先確認未登入看不到它。授權檔放什麼等使用者決定，先不放。
3. 官網的 10 張圖示（散布條款沒有紀錄）跟著進私人倉庫，不受影響。
4. 掃過要搬的 397 個檔，沒有找到金鑰、憑證、密碼、真實信箱或對外伺服器位址。正式搬之前用當時的檔重掃一次。
5. omfre 改私人之前已經公開過的歷史不處理。
6. `om-trace` 從公開搬進私人的 omfre：之後只取出公開的 omoba 會編不過 `omoba-client-runtime`。後端 omb 是私人的，只取公開部分現在也編不出整個遊戲。

第二步與其他項目的分類由協調者確認後再補進來。引擎 crate 裡混著的信長部分，以及遊戲 crate 裡可以共用的部分，都另外拆，不在搬家時改行為。

## 要改的東西

| 類別 | 數量 | 怎麼改 |
|---|---|---|
| 指到引擎的相依（`../om-vk` 之類） | 12 個 crate、74 處裡屬於引擎的那些 | 改成 `../../../omfre/crates/…`，程式改寫、逐檔核對 |
| `android/app` 與 `offline` | 2 份 `Cargo.toml` | 同上 |
| 測試讀 `../../target/packages`、`../../target/tools` | 5 個檔 7 處以上 | 套件與工具仍放 `omfre/target`，改成指過去 |
| 主 repo 工具寫死的 `omfre/crates`、`omfre/android` | 和下一列合計 16 支、31 處 | 換成 `client/…`，由一支程式逐處核對次數後才改 |
| 用 `-p om-game`、`-p om-launcher` 等編譯的工具 | 同上 | `omfre/Cargo.toml` 換成 `client/Cargo.toml`；執行檔仍輸出到 `omfre/target`，大家用的位置不變 |
| 整合與發佈用的原始碼快照（`omfre_run_client.mirror_source`） | 1 處 | 多取一個倉庫，一樣只取已提交的版本。漏了會編到舊程式，所以要有測試 |
| 整合腳本、發佈紀錄與放回工具 | 3 支 | 凍結的倉庫由五個變六個，來源紀錄與發佈包都多記 `client` 的提交；放回檢查多編一次 `client/` |
| 「用戶端落後哪些提交」的提示 | 1 處 | 同時看 `client` 與 omfre。只看 omfre 會永遠說沒有落後 |
| 手機版（`omfre_apk.lua`、整合腳本的模擬器步驟） | 2 支 | 手機程式改從 `client/android` 編，套件與工具仍在 `omfre/target` |
| 子模組取出說明 | `.gitmodules`、`AGENTS.md`、新人說明 | 已有工作目錄的人要跑一次 `git submodule update --init client`，並且要有新倉庫的權限 |
| 鎖定檔 | 1 份拆 2 份 | 由現在的 `omfre/Cargo.lock` 複製再刪減，用 `--locked` 確認第三方版本全部沒變 |
| 文件連結、`COORDINATION.md` 的檔案所有權、`AGENTS.md` | | 最後一個提交 |

編譯輸出：工具編出來的執行檔位置不變（`omfre/target/release`）。直接在 `client/` 打 cargo 會用 `client/target`。第一次都要全部重編。**不要清 `omfre/target`，也不要在 omfre 跑整個 `cargo clean`**：`omfre/target/export` 與 `own-animations` 是打包要用的，不在任何倉庫裡。

## 各線還沒放回的修改怎麼辦

- 凍結前一輪公告日期，請各線盡量先放回。
- 來不及的修改檔改在 `client/` 裡套用。新倉庫裡的資料夾名稱和 omfre 相同（`crates/om-ui/…`），修改檔通常不用改；剛好改到相依路徑那幾行的會衝突，要手動處理。
- 搬家後 omfre 舊位置沒有檔案，套舊修改會直接失敗，不會默默寫到沒人編的地方。

## 當天步驟（整合凍結時）

1. 協調者宣布凍結六個倉庫，12 個 crate 與 `android/` 不收任何修改。記下各倉庫的提交編號與工作目錄裡未提交的檔。
2. 確認演練之後沒有新的改動沒被涵蓋；有的話在私人副本重跑一次。
3. 前面的項目（機器人、行為版本 21）都放完後、搬家之前，先編一份用戶端留著，並用它錄一份檔。搬完再編一份，播同一份錄檔比對。
4. 新倉庫：第一個提交放原樣的檔（逐檔雜湊與 omfre 相同），第二個提交才改路徑、加 workspace 設定與鎖定檔。推送。
5. omfre：移除 12 個 crate 與 `android/`，更新 workspace 與檢查清單。推送。
6. 主 repo：一個提交同時加入 `client` 子模組、更新 omfre 指標、改工具。最後推送。中間主 repo 仍指舊的 omfre 提交，別人拉下來也編得過。
7. 驗證後解除凍結，通知全線取出新的子模組。

退回：主 repo 用一個還原提交，退回舊的 omfre 指標並拿掉子模組；omfre 也用還原提交；新倉庫留著不動。不改歷史、不強推。

## 驗收

- 12 個 crate 與手機版：編譯過、測試數量與搬之前相同、0 失敗。
- 用**同一輪、搬家前後**的用戶端播同一份錄檔，出圖逐位元組相同。18:13 會先放機器人與行為版本 21，不能拿 14:13 那輪的包來比：版本不同，舊錄檔會被擋，畫面也會不同。
- **素材包**：搬前搬後各打一次，Windows 與 Android 的雜湊都要相同。打包工具找不到遊戲的材質資料夾時不會報錯，只有這樣抓得到少東西。
- 用文字搜尋再掃一次 `#[path`、`include_str!`、`include_bytes!` 與 `crates/om-`，兩邊都沒有指到搬走的位置。檢查工具只看 `Cargo.toml`，抓不到這些。
- 電腦版、手機版各打一包，跑完整合腳本的三場驗收。
- omfre 單獨 clone：編譯、測試、`examples/minimal` 與 `examples/tour` 出圖。
- `tools/check_independence.lua` 剩 0 筆，清單檔刪掉。

## 時間

| 順序 | 做什麼 | 狀態 |
|---|---|---|
| 1 | 前提 1、2、4 放回，檢查工具剩 35 筆 | 目標 2026-12-26 14:13 那輪 |
| 2 | 在私人副本完整演練，用本機的空倉庫當遠端，不在 GitHub 建立任何東西 | 前提放回後開始 |
| 3 | 使用者開好私人倉庫 | 完成：`rnobu`，私人、空的 |
| 4 | 第一步：12 個 crate 與手機程式，排在那輪最後一個寫入 | 目標 18:13，沒過就 22:13 |
| 5 | 第二步：信長的文件、`look/`、`editor-ui/`、做素材的工具 | 之後的輪次。各線正在寫狀態檔，先公告新路徑再搬 |

- 演練沒全過，或前提沒齊，就順延，不做一半。
- **期限是 2027-01-05**：那天前沒搬完，就等 1 月 15 日的現場展示結束後再搬。
- 每輪都要留一個隨時能展示的版本；搬家那輪也一樣，前一輪的驗收包不刪。

## 還沒查清楚

- 引擎 crate 的部分測試會讀 `omfue`、`omoba_art`、主 repo `docs`（`dfx-*`、`om-assets`、`om-tools`）。單獨 clone 時這些測試會失敗，要改用小樣本，或搬到遊戲那邊。這算步驟 3 的範圍，數量還沒逐一盤點。
- 世紀自走棋若也用 `om-ui`，要一起確認。
