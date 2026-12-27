# 信長 MOBA 收尾交接｜2026-12-27 23:58 台灣時間

**已撤除 5 分鐘巡檢，不再續派。** 25 條線中 24 條已非執行中。W17 只負責已送出的 A2254 自然退出及首次收件。不要再次開局。本文是收尾快照，離場結果以本機 W17 最後追加的紀錄為準。

## 接手先看

1. 在實際 clone 根目錄使用 `tools\lua\lua.exe scripts\match_slots.lua` 和 `tools\lua\lua.exe scripts\build_slot.lua`。先看 `target/codex-night-1226/W17/resume72.md` 末段，再看 W11。場次消失不等於成功，未取得收據時保持未驗收。
2. 查下面六庫基準與工作樹，保留既有變更。若重新授權續工，優先完成 A2254 判讀、W19 撤票修正、W7 登入失敗清理，再處理 W9 純測例。每項獨立驗證，不批次套用舊補丁。
3. [前一批交接](README.md) 保存整合 4 現用、3 回滾、6 待驗及美術清冊。本輪沒有宣布切換遊戲包。工作線以本機 `target/codex-night-1226/` 為根，下文簡稱工作目錄。先保留整個目錄，尤其補丁、真局證據與各線 resume72.md。這些隔離檔不隨 Git clone 取得。

## Git 基準

下列為寫入本交接前核對的 HEAD、origin/master、遠端 master。五個子庫均符合主庫 gitlink。交接文件提交會使主庫再前進。

| 庫 | SHA |
|---|---|
| 主庫 | 567b7419bc6d08574bfebb63b94f232762f6ab89 |
| client | 5842ce684f3c4275f1a81f49d24333aa256860e4 |
| omfre | 69bdbf7b01dbd9d24895ac0ee8d1b93366568493 |
| omb | 69b81b13e041bc411a53b4366b1df76dc6c52410 |
| erps | bc21084056a4a22b3ad3b66d523ec0bdfcb52e80 |
| omfue | ff235c85ba804a3f5bd8a8a145895f418bdc7185 |

erps 為 detached HEAD。主庫原有 20 筆已追蹤變動，含角色設計、計畫、地圖、FlowHMR 與子庫狀態。omfre 的協調、W10、Tripo 文件及 omfue 資產和程式有本機修改。未收進本次交接，禁止整樹還原、清理或全選提交。

已合入主庫的近期功能按先後為 join102 5e0a4014、recycle ff1009e7、licenses 09f724e1、menu b971e0bf、過期確認 answer103 9cc29d37、授權全文 open126 37291aa9、首頁 home128 b12d91e4、重連 repair105 2475f006、guard106 567b7419。licenses 已涵蓋 late，不重套 current120。guard106 正式功能案例 18 過、12 篩除，僅解決可辨識的換票。詳見 W27/resume72.md 與 W13/master2127.md。

## A2254 唯一在途真局

- 23:31:18 登記埠 46800，session 2612272254，run bbd6461333be9dac04b7aa0b35af452f。23:58:15 仍有一局、四個角色程序。W4 估計 12/28 00:31:15 至 00:31:36 進清理，末收據約 00:31:41。外層沒有強制逾時，屆時若仍登記，先核宿主和管線，勿殺程序或刪鎖。
- W5 封存七件，W17 已補 input、owner，七件摘要 64b1eac3。W4 唯一連結 launch2254.json 5f20a174，W11 五件與父入口預檢通過。W17 已消耗一次許可。其他線等 W17 公開收件，不讀現場、不重用舊 permit。
- W17 首讀須核本場身分、權威終局、四角色退出、封存與時間戳。W11 只在完整雙頁後獨驗結算及傷害頁、result.leave 懸停與點擊鏈、退出結果。缺件列明最後成功步驟；合成 114 格與預檢不計真局通過。
- A2007 在第 112 格離開按鈕懸停鏈錯誤。A2133 首兩張相差 697 ms，超過 250 ms，無有效雙頁。A2254 使用隔離的有界 PNG 寫入佇列，禁止丟幀或放寬驗收。舊場都不可重送。

## 待整合與風險

1. **W19 權威撤票 107**。正式 106i 有 2 敗，單次手動撤票和版本移除都可能只增一版。W19/erps107.patch 與 W19/client107.patch 分別以 bc21084、5842ce6 為基準。隔離真 loopback ERPS、SDK 雙帳號 107d 十項過，仍未正式放回。第 16 欄 version_removed_ticket_id 只允許對應票重試一次。先驗 ERPS 與 SDK，後驗前端及混版，舊服務缺欄須手動再搜，舊客戶端仍有誤排風險。服務重啟不保留標記。
2. **W7 登入**。login106.patch 的 matchmaking.rs 和 om-ui/src/queue.rs 同收，joint107b 五項只是控制切片。open_queue 失敗仍可能沿用舊帳號佇列。retire108.lua 為未驗候選，與 W19 同改 om-queue，須重新對基準。run108.lua 已補 Windows 原生庫路徑，先前 LNK1181，後因 CPU 配額停止。以新入口重新產生，不用舊 worker108.rs 或 failure108.rsp。驗舊要求失效、開啟失敗離線、手動重試與雙端換帳。
3. **W9 與 W20**。home133.patch 僅新增測例，候選 2/2，非 APK 驗收。隔離 Android 模擬器仍須驗中斷更新、重試、登入與設定保留。W23 視窗設定另核取消及重啟。
4. **玩法與動畫**。W7/W10/W16 仍需合版證明可信 KCP、跨程序投降與回大廳。W14/W18 檢查長前搖、回跳、改目標及一般局魔力，不將切片視為全局驗收。W3/W6/W26 統一處理換角首幀、快取、持久化和 owner。W1 本人片、W15 最上弓手、W24 島津復活、W25 今川取消重入均以各線證據判定，不直接換正式綁定。

## 工作線索引

每行先讀工作目錄下同名子目錄的 resume72.md。部分線最新紀錄在首段，W17 在末段。下表是查找線索，不是通過清單。roster.md 保存對話 ID，RESUME-72.md 保存歷次巡檢。W13 的 honda_astra、oichi_astra、tamako_astra 和 W14 的 coach_astra 由母線收件，未獨立核實模型。

| 線 | 分工 | 查找項 |
|---|---|---|
| M1 | 阿松跑步、服部半藏 | intake56.lua 與左肘候選 |
| M2 | 阿市跑步、果心居士 | handoff2155.md |
| M3 | 大熊朝秀專屬技能、齋藤道三 | handoff_plant5.md |
| W1 | 武田勝賴、柴田勝家組 | W3-slots163.md |
| W3 | 村上大地震撼、阿國組 | chain171.lua |
| W4 | Vulkan 繪圖骨幹與畫面節拍 | 宿主計時與退出 |
| W5 | 資產打包、發佈包與手機安裝檔 | last-exit-test2254.lua |
| W6 | 香宗我部親泰、稻葉一鐵組 | handoff1905.md |
| W7 | 連線、呈現協定與遊戲主程式 | run108.lua |
| W9 | 介面 | home133.patch |
| W10 | 兩邊模擬一致、客戶端執行期 | lobby112 雙端回大廳 |
| W11 | 實機驗收：從大廳打完整局、錄檔比對 | pixels-content2254.lua |
| W13 | 驗收檢查表、版本說明與官網 | master2127.md |
| W14 | 機器人行為樹與評測 | third177.lua |
| W15 | 加藤清正、佐久間盛政組 | resume72-palm148.lua |
| W16 | 編輯服務，兼戰旗倒下與自動學會 | login112 換登入 |
| W17 | 整合統籌：凍結、放回、重建、場次與鎖 | watch2254.lua 及 collect2254.lua |
| W18 | 後端與手機效能、效能追蹤 | interrupt-read177.lua |
| W19 | 配對伺服器與對局服務 | sdk87-landed107d.log |
| W20 | 登入器與更新、下載大小 | retry-retention-test72.json |
| W23 | 引擎獨立化與展示設定 | window72-18.log |
| W24 | 島津義弘組 | replay109.lua |
| W25 | 上泉信綱組 | handoff1905.md |
| W26 | 百地三太夫組 | mix158.inc |
| W27 | 減少記憶體配置與路徑相對化 | master131 與 status.md |

## 再開工規則

- 只做信長 MOBA 功能驗收。禁效能、靜場測試與自走棋工作。保留 omfx、omfue、Claude Tripo、七位已驗收個別動作，不再清建置。Android 限隔離模擬器。
- [角色交付清冊](W15/README.md) 與 [設計方法](../../character_pipeline/vfx-design-method.md) 先讀。先核即夢已送 11 支。交班沿用餘額紀錄 1818 點，未重新查帳，確定缺素材才用使用者 Chrome 一次一支，不重複英雄。委託頭像全重製以 Grok A 立繪為方向，舊批候選不視為已採用。
- 遵守 AGENTS.md，Rust 1.100.1、固定 Lua 5.4、CPU 八成、大型建置最多三席。影子修改經 land_to_live，模擬行為變更同步 SCRIPT_BEHAVIOR_VERSION 並跑 check_script_version.lua。W27 唯一整合者，逐件取遠端最新 master，功能驗證後先推子庫再主庫指標，核對 HEAD、追蹤點、遠端與 gitlink，不強推。不要提交 target、二進位、日誌或他人異動。
