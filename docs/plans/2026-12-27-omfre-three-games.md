# omfre 共用前端引擎重構計畫

2026-12-27 · 原始提案。三款遊戲的切換結果見[整合驗收](omfre-integration/README.md)。延續 [引擎分層](../../omfre/docs/engine-layers.md) 和 [MOBA 搬遷紀錄](2026-12-26-omfre-moba-crates-move.md)。

## 目標與決策

第四款遊戲應能只拿 omfre 和自己的程式、資源就開窗、載入模型、顯示 UI。三款現有遊戲各自決定升級時間。修改一款遊戲的內容或規則，不需要發行新版引擎。

建議以現有 omfre master 為整合起點，保留 Rust 原始碼 crate 和既有 Vulkan 後端。每款遊戲固定同一上游的一個提交，整合驗收時三款必須能用同一提交。先解決兩個獨立問題，分別是引擎倉庫含產品程式，以及自走棋需要另一款遊戲的 client。

箭頭代表使用方依賴提供方。虛線是有條件才成立的共用層。

```mermaid
flowchart TD
  M["omoba / client"] --> E["omfre"]
  A["rnobu-autochess / century-client、century-shot"] --> E
  K["rkks / ok-*"] --> E
  M -.-> S["信長共用表現庫（必要時獨立）"]
  A -.-> S
  S --> E
```

禁止產品之間互引、共用庫回引產品、引擎引用上層。遊戲後端、模擬、存檔和傳輸維持各自現況。這次不改腳本 ABI、不合併三套遊戲工作區、不要求共用安裝目錄。

## 現況與證據

| 工作樹 | 本次觀察 | 影響 |
|---|---|---|
| D:\omoba | omfre master 37f50dcd，client e85777f。12 個 MOBA crate 和 Android 已搬到 client。omfre/Cargo.toml 仍列 19 個 ok-*，含 ok-app、ok-street-mode、ok-studio | 沿用已拆出的 om-widgets、om-actor。先比對兩套 ok-*，避免遺失主線獨有修正 |
| D:\rnobu\omoba | 搬機包 VERSIONS.txt 標示 omfre e49d1a72、client e49d7f54。遊戲在 rnobu-autochess。century-client 和 century-shot 均引用 ../ 層級的 client 下的 om-client、om-content、om-presentation、om-world | 只換 omfre 版本仍需 MOBA 原始碼。搬機包版本是來源紀錄，需另核對本地差異 |
| D:\rkks\rkks | 遊戲 871bf328，omfre 子模組 ok-engine 75788971。產品已有自己的 crates/ok-*。引擎 workspace 使用 om-ui、ok-trace-off，目錄仍留有未列為成員的 om-game、om-content 等 | 不把整條分支併回。按能力移植差異，未列為成員的檔案也要查，不能視為目前執行時依賴 |

注意名稱碰撞。D:\omoba\client 的遠端名稱 rnobu 指 MOBA 前端，D:\rnobu 裡的 rnobu-autochess 才是自走棋。後續工單一律寫工作樹和 package。

本次從 omoba 根目錄執行 `tools\lua\lua.exe omfre\tools\check_independence.lua`，45 份 manifest，0 筆違規。檢查器的 GAME 清單只列 MOBA 套件，無法證明整個倉庫可獨立運作。例如 om-tools/src/main.rs 的預設 corpus 和 om-render/src/material/widths.rs 的測試仍指向 omoba_art。這是靜態盤點，尚未建置或跑三款遊戲。

## 邊界怎麼切

| 所有者 | 放在這裡 | 不能往下傳的東西 |
|---|---|---|
| omfre | om-platform、om-vk、om-render、om-assets、dfx-*、om-particles、om-audio、om-widgets、om-actor、om-trace，通用工具與測試 | 遊戲 ID、資料根預設值、角色卡格式、HUD、劇情與特定網路事件 |
| 遊戲轉接程式 | 將當局狀態轉成鏡頭、資源控制代碼、變換、姿勢、繪製與音訊命令，將輸入轉回遊戲操作 | 不把整個 ECS、模擬快照或遊戲服務傳給引擎 |
| 信長共用表現庫（暫名 nobu-view） | 兩款確實共用且帶信長語意的外觀對照、素材組合。遊戲提供解析好的資料 | 不能依賴 omoba-template-ids、後端、client 或 century-sim。若沒有這類共用邏輯，省略此庫 |
| 各產品 | MOBA 的世界投影與 HUD、自走棋的棋盤與羈絆、rkks 的卡片、街區、工作室及外部 SDK 配置 | 不得以遊戲專用 feature、範例或 build.rs 回放進引擎 |

每幀由遊戲持有主迴圈和狀態，先取平台輸入，再更新遊戲，最後以現有引擎 API 提交畫面與聲音。資源根、字型、著色器位置由啟動端給定。優先重用既有型別，跨層只補缺少的資料或小介面。保留批次提交、資源快取與既有節流，禁止為分層每幀複製整個世界。

例如自走棋 stage3d.rs 使用 Allegiance、Lighting、Unit、Look、Xform 和 Animator。先列出實際讀寫欄位。敵我由棋局判定，光源和變換轉成渲染輸入，動畫取樣優先用 om-actor。若兩款都要相同的武將外觀組合才抽到 nobu-view。不能整包搬 om-world，它還引用 omoba-template-ids。

## 遷移工單與完成條件

### P0　鎖定基線，後續各線共用

- [ ] 在隔離副本記錄三組遊戲、引擎、資源版本、Cargo.lock、編譯器、feature、啟動參數和工作樹差異。自走棋另保存搬機包檔案清單與雜湊。保留原本可跑的執行檔與配套資源。
- [ ] 對每個 workspace 取 cargo metadata 與 cargo tree，分開記錄正常、建置、開發、可選及平台依賴。另查 build.rs、include、Lua、shader、工作目錄和環境變數。記錄每個外部讀取的所有者。
- [ ] 同機固定鏡頭、解析度、種子和場景，跑下表基線。缺資源或無法啟動先列阻塞，不把跳過算作成功。

交付三份可重跑配方、依賴圖、截圖及效能資料。基線完成後 P1、P2、P3 可在各自副本開工。

### P1　建立可獨立交付的 omfre 候選版

- [ ] 對 master 的 19 個 ok-* 與 rkks 對應模組逐一列出相同、已取代、尚須移植、僅主線存在四種結果。先把需保留的產品修正接到 rkks 並測試。比對時保留原始提交對照，不能以同名覆蓋。
- [ ] 在候選分支移出產品 crate、專用工具、資源與測試。搬檔與行為修改分開提交。先做候選版，等 P2 確認差異均有歸宿才合回主線。
- [ ] om-tools 改用顯式 corpus 參數，內建最小中性測資。完整美術比對交還遊戲測試。查 om-harness、om-update、範例和打包工具有無默認產品路徑。
- [ ] 擴充現有 Lua 檢查器，核對所有 manifest 的本地 package 允許清單、別名的實際 package、路徑正規化、工作區外殘留、git 來源及遞移依賴。另加產品資源路徑掃描。用假遊戲依賴、可選別名和外部測資做反例，確保會失敗。

完成條件為乾淨目錄僅有引擎與必要工具鏈，能建置、測試、執行無遊戲素材的視窗範例，呈現模型、UI 並回應輸入。從不同工作目錄重跑。獨立檢查禁止新增豁免。

### P2　rkks 接回共用引擎

- [ ] 比對 ok-engine 和候選版的 om-render、om-vk、om-assets、om-platform、om-audio 及 shader。每個差異註明上游已有、通用能力需補、產品留用或已淘汰。先用小型測試驗證通用差異。
- [ ] 沿用主線 ok-app 的做法，在 rkks 各使用端先以 Cargo 別名 `om-ui = { package = "om-widgets", path = "../../omfre/crates/om-widgets" }` 保留 om_ui 呼叫。用 ok-dui 排版與輸入測試核對 API。以 om-trace 關閉後端的配置替代 ok-trace-off，核對巨集與建置依賴。
- [ ] rkks 自行解析 dataroot、city、角色卡、PhysX 和字型。保留 core 的獨立建置。驗收通過再改子模組追蹤設定和 gitlink，保留舊提交供回退。

完成條件為 rkks 使用候選版通過下表，無需 ok-engine 專用補丁。主線舊 ok-* 去向逐項簽核。

### P3　自走棋解除對 MOBA client 的依賴

- [ ] 先對 century-shot 建固定輸入的離屏比對，再處理 century-client。兩者共用自走棋自己的轉接程式，避免各移植一次。
- [ ] 依序替換 om-client 的陣營等判定、om-content 與 om-presentation 的資料解析及外觀選擇、om-world 的場景和角色提交。每移除一條依賴都重跑固定場景。若需共用庫，先讓兩款各接一個相同案例才擴充。
- [ ] 查清殘留 omoba-*、omfue/codegen、scripts 和資源依賴。區分前端必要項與既有非前端依賴，逐筆記錄，不能整份複製 client 當解法。

完成條件為全新副本不提供 MOBA client，兩個執行目標均能建置並通過驗收，遞移依賴也無該 client 的 crate。搬機包交付同步更新來源清單。

### P4　三款同版驗收與切換

- [ ] MOBA 從 P1 起作回歸對照，保留 client、Android 及現有啟動入口。若抽出共用庫，移除對應重複實作。盤點腳本對 omfre/target 的假設，分開記錄引擎來源和產品輸出位置。
- [ ] 固定同一候選 SHA，三款各用獨立 target 與鎖檔重建。每個遊戲的依賴圖只能有一份同名引擎 crate。測試矩陣全過才標記版本，逐款更新產品指標。

| 對象 | 必跑路徑 | 通過證據 |
|---|---|---|
| omfre | 獨立 clone、工作區測試、最小範例、反例檢查 | 無產品檔案或隱性跳過，輸入與畫面正常 |
| MOBA | 開局、選取、移動、交戰、HUD、重連、萬人壓力場景及 Android 建置 | 固定輸入的模擬結果一致，截圖與效能對照 |
| 自走棋 | century-shot 固定鏡頭、買棋、上陣、戰鬥、結算 | 棋子外觀與敵我顯示一致，結算一致 |
| rkks | 讀卡、角色顯示、UI 輸入、街區、工作室、音訊 | 同卡同鏡頭截圖、操作與播放紀錄，無資源缺漏 |

建議效能門檻待 P0 校準。相同硬體暖機後各跑三次，取各次 p95 幀時間的中位數，較基線增加超過 5% 或峰值顯存增加超過 10% 時先查明原因再放行。固定畫面差異逐張審核，記錄核准原因。未跑項目單列。

## 長期維護和回退

- 引擎倉庫只跑中性測試。由外部整合工作或各遊戲自己的 CI 取得候選 SHA 跑私有測試，回報結果。引擎無需持有遊戲源碼或其讀取權限。
- 沿用子模組固定 SHA 與 Cargo 相對路徑。自走棋在正式來源倉庫處理版本固定，搬機包仍可匯出固定版本。避免同一工作區混用 git 和 path 載入同一 crate。版本標籤附異動、遷移範例與已驗證產品版本。
- 破壞性變更先加新介面，在各產品遷移後才移除舊介面。相容轉接留在遊戲側。任一款失敗就保留其舊版，已切換者以新提交恢復該款原本的轉接程式、引擎指標、鎖檔與資源組合，無需其他遊戲跟退。
- 整合搬檔依現有協調流程安排凍結。只在隔離副本操作，不在共用目錄執行 submodule update。遵守各 repo 建置規則與 Lua 入口，涉及 omoba live 輸入時走 land_to_live。子模組先提交並推送，再更新父倉庫指標。

第一個可合併成果是 P0 的版本與測試清單，加上 P1 的中性範例及檢查器反例。第一個跨遊戲驗證點是 rkks 的 ok-dui 能在同一份 om-widgets 上跑過，同時 MOBA 的 HUD 與自走棋畫面維持基線。
