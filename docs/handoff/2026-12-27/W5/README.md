# W5 結算離線驗證交接

本目錄保留 W5 自製的 Lua 入口和必要模組。從工作區根目錄執行。

```bat
tools\lua\lua.exe docs\handoff\2026-12-27\W5\check.lua
```

入口在該驗證程序內，將本機隔離測例對 W5 模組的讀取導向這份原始碼。原先固定的工作區位置改由 Lua 工具鏈解析。跨線模組和測例仍使用本機隔離目錄，入口無需搬動任何檔案。

| 模組 | 用途 |
|---|---|
| clock-tree22、raw-exits22 | 核獨立宿主時間、程序身分和回收紀錄。 |
| tree-review22、review-index22、counted22 | 綁定持柄樹、結算原文與審查索引，驗證張數及同場身分。 |
| trial-source22、trial-receipt、timing22 | 核三次按放、捕捉間隔、切頁及離場。 |
| journal-source22、journal-review22、notes22、paired-source22、manual-cross22、page-rows22、roster-cross22、cells22 | 串接 W9 畫面和版面判讀、W11 結算核對、人工註記。 |
| export-rows22 | 從釘選的本機隔離 Rust 原文產生完整節點候選文字，供版本核對。 |

## 本機依賴

需保留同一批本機 target/codex-night-1226 隔離資料。W4/direct-candidate 提供 owner_time_v2、join、trial0522、journal_scope 和 tree_scope_test。W9 提供畫面基準、版面與判讀。W11 提供 JSON、退出碼、持柄樹和結算規則。W5 隔離資料提供測例、歷史基準圖及釘選的 Rust 來源。新工作區若只有版控內這份目錄，需要先由有權存取的原工作區提供上述依賴，才能重跑。

本次聯合驗證涵蓋獨立時鐘及 10 個反例、合成持柄樹 114 張主圖與 3 張輔助圖，以及 114 格、116 次讀圖、三次按放和換場／換圖拒收。實機仍需完整節點候選編譯、原生同場持柄、獨立回收收據及人工判讀。手機 APK 的隔離實機驗收也仍待完成。
