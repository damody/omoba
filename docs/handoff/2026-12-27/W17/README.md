# W17 WH01 隔離合併

同一執行檔逐名執行 45 例，45 過、0 敗。這組測試涵蓋同程序的所有權、退場、借用、WH01 命令新舊票根、未協商拒收與合成 v2 投票准入。正式 renderer 與 runtime 的 Offer／Echo／Confirm、KCP 主機採票、跨程序傳送和實機結算仍待驗收。

## 補丁基準

`phase8-wh01.patch` 供獨立測試根使用。從夜班 `W17/transfer0616` 的十個 Rust 模組取基準，同層建立全新來源根，再套補丁。補丁只改兩檔，W7 的退場與 WH01 修正沿用 W10、W16、W19 共同驗證的隔離所有權、票根和命令水位規則。正式工作區不適用。

| 檔案 | 基準 SHA-256 | 補丁後 SHA-256 |
|---|---|---|
| phase8.rs | 649b4d1b890f4aa03699b54b66239e54d609f7856ca3e633d492e8bee09934ba | 0c6a41edab436c29ebfe1c02fb787ec2964c63e42239fc74f5617e3f7286a425 |
| boundary15.rs | 0c1641bd4ed108cf92c7abe3c014d50bf78b95aba805153643af074596962357 | 2c5e2728a0edc0c03b6b048952909af1243c331d073e00cfc404fb3511e00a6f |

## 本機重現

需要本機 `target/codex-night-1226` 的隔離來源與已釘選的離線依賴。這份交接只包含可分享的文字變更。協調核准後取一席，使用固定 Rust 1.100.1 x86_64-pc-windows-msvc。依 `transfer0616/phase8-inputs.tsv` 驗原 34 件，保留同層相對 include 指向 W7 的兩個模組，沿用 22 件離線依賴。以 `--edition=2021 --test --emit=link -Cdebuginfo=0 -Cstrip=debuginfo -Ccodegen-units=1 -Clink-arg=/INCREMENTAL:NO -Clink-arg=/DEBUG:NONE` 連結至全新隔離輸出。

本次本機入口為 `W17/linkfinal.lua` 與 `W17/runfinal45.lua`，由 clone 根目錄的固定 Lua 執行。入口及相依指紋會指向本機隔離目錄，原名根與收據已存在時須另名，並按新產物重釘 SHA-256 和 PE 診斷紀錄。檢查無 PDB 及 CodeView，再列名核對原 45 名，以 `--exact` 與 `--test-threads=1` 逐例執行，另存退出碼及收據。公開交接不附本機執行檔、收據或絕對路徑。
