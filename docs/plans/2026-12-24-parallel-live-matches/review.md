唯讀審查，沒有編譯、沒有啟動程序、沒有改檔。我重讀了 `scripts/machine_lock.lua` 全檔、`scripts/tests/machine_lock_test.lua` 全檔、`omfre_run.lua`、`omfre_run_client.lua`、`omfre_run_split.lua`、`moba_host_budget.lua`，以及 `moba_role_launch.lua`、`run_moba_split_local.lua`、`run_artifacts.lua`、`verify_moba_local_baseline.lua`、`measure_headless_perf.lua`、`record_hero_spotlight.lua`、`omb/src` 的相關段落。W4、W11 的行號沒有重讀。

## 嚴重（會讓建議方案出事或做不出來）

**1. 第 5 節「第一步：暫時繞過鎖」沒有可用的做法，唯一現成的繞法正好會誤殺另一場。**
- 正確說法：這一步需要先加一個小改動（例如給實驗用的獨立鎖名或槽號參數），不能寫成「手動繞過、不改鎖」。
- `omfre_run.lua:75-76` 無條件拿 `live_match`，沒有略過的開關；`machine_lock.lua:84-88` 的鎖路徑固定。
- 手動刪鎖被 `AGENTS.md:90` 明文禁止。
- 唯一不改程式的繞法是把第一場的 token 放進環境變數，讓第二場「加入」（`machine_lock.lua:369-372`）。但加入者的程序也會寫進同一個鎖資料夾（`:181-187`，`attach` 不分加入與否），第一場放鎖時會把資料夾裡還活著的程序全部停掉（`:206-220`）。這就是草稿自己列的「誤殺別場」。

**2. 「量測一律拿全部槽」沒有對應的呼叫端分類：120 fps 量測和功能局是同一支腳本。**
- 正確說法：獨佔與否是每次執行的屬性，要加參數（例如 `--exclusive`），並決定忘了帶時的預設。草稿寫「約 20 個呼叫端逐一標類別」不夠。
- 120 fps 驗收跑的是 `omfre_run_split.lua`（`omfre_accept_perf.lua:8-12`），鎖完全沿用 `run_moba_split_local`（`omfre_run_split.lua:2`、`:39`）。
- 它只在使用者帶 `--performance-lock` 時才拿 `performance`（`run_moba_split_local.lua:31`、`:397`）；`omfre_run.lua` 完全不拿。
- 所以草稿風險表的「無畫面批次與編譯開跑前看 `performance` 鎖」保護不到現行的 120 fps 局，除非同時規定量測局一定帶 `--performance-lock`。

**3. 「要全部槽」的取得不是原子動作，草稿沒有設計。**
- 正確說法：需要一個獨佔意圖標記，占一槽的人在 mkdir 前後都要檢查它；還要處理獨佔者拿到一半就死掉的過期接手。或者改成「一個互斥資料夾保護的共用狀態檔」，不要用 N 個獨立資料夾。
- 現在的互斥靠單一 mkdir（`machine_lock.lua:355`）。N 個槽要逐一 mkdir，中間別人可以插進一槽。
- 佇列只擋「還沒拿到的人」（`:282-300`），擋不住已持有的槽，也擋不住靠 token 加入的巢狀啟動（`:369-372`）。
- 這是工作量「中到大」裡最容易做錯的一塊，草稿只寫「照搬 `:382-391`」。

**4. 自動配埠「57061＋100×k」會撞到現有的固定埠。**
- 正確說法：配埠區段要避開這些常數，或改到另一個區段；使用者自己帶 `--port` 時要和槽位配埠擇一並檢查。
- k=2 是 57261、k=3 是 57361，正是 netem 的兩個隊伍入口（`run_moba_split_local.lua:96`）。
- k=4 是 57461，是英雄特寫的預設埠（`record_hero_spotlight.lua:242`）。
- 草稿方案乙寫「2～3 槽」，從 0 起算的第三槽就會撞。

## 中等（說法與調查或程式不符）

**5. 「過期接手」那列的「最長 3 小時」引用錯了鎖。**
- `verify_moba_local_baseline.lua:23-24` 的 3 小時是 `performance` 鎖；同檔對 `live_match` 給的是 600 秒（`:22`、`:59-60`）。
- 我讀到的 `live_match` 自訂寬限最長是 1800 秒（`run_hbff.lua:95`、`dream_clone_verify.lua:88`）。
- 草稿漏了更重要的一條：寬限只在啟動器已死時才算。啟動器還活著就一律算持有（`machine_lock.lua:120-123`），卡住不退出的啟動器會無限期占槽，沒有上限。

**6. 「無畫面批次不拿任何鎖」和調查 1 矛盾，也漏了已有的讓路機制。**
- `measure_headless_perf.lua:56` 的無畫面執行每輪都拿 `live_match`；`machine_lock.lua:6-7` 的註解已過時。
- `verify_m6_batch.lua:263-267` 已經會等 `performance` 鎖。草稿把「批次看 performance 鎖」寫成全新的事，其實是把既有做法推廣到 `bot_ai/eval` 等。

**7. 方案甲把工作移到「真伺服器＋無畫面用戶端」，但沒查它用哪個埠。**
- 這類驗證不拿鎖。若它用預設 57061（`moba_role_launch.lua:11`），會和排著鎖的實機局互搶埠，後到的後端綁不上就結束（`omb/src/transport/kcp_transport.rs:1444-1446`）。
- 甲不是「零風險、當天見效」，要先確認這支工具的埠。未查證，草稿沒列。

**8. 驗收第 1 項驗不到「並行的實機局」。**
- 草稿自己承認實機局沒有逐 tick 比對工具（`W7.md:155`），改用無畫面驗證代替。
- 那量到的是無畫面用戶端在機器忙時的決定性，沒有經過 om-client 與畫面資料通道。
- 正確說法：第 1 項只能證明「模擬不受負載影響」。並行實機局本身只能靠第 2 項（各場副本一致 0 筆）與結束代碼。

**9. log4rs「未查證」其實可以定案：有固定檔名。**
- `omb/src/background_log.rs:171` 的測試把設定裡的 `log/requests.log` 換掉，表示 `omb/log4rs.yml` 寫了這個相對路徑。
- 後端工作目錄固定 `omb/`（`moba_role_launch.lua:594`、`omb/src/main.rs:75`），所以並行的後端會寫同一個 `omb/log/requests.log`。
- 行會交錯，是否有開檔衝突未查證。這一列應從「未查證」改成「確定共用，要改成每場各自的路徑」，工作量不是無。

**10. 核心預算那列：機制已經有，而且只是提示。**
- `--host-simulations`／`--host-renderers` 已存在（`moba_role_launch.lua:553-558`），split 已在用（`run_moba_split_local.lua:145`）。
- 它是排程提示，不是系統配額（`moba_host_budget.lua:1`、`:19`），上限是模擬 11、畫面 10（`:5-6`）。
- 「各給一半」應寫成「兩場都帶相同的全機總數」。也要說明這保證不了互不搶處理器。

**11. 發佈包原地執行，草稿只列為未查證，漏了具體衝突。**
- 發佈包不複製、原地跑（`omfre_run_client.lua:171-173`）。並行時另一條線重打或改名發佈包，會碰到執行中的檔案。W5 正準備把舊包改名 `-behavior3`。
- 非發佈包的 om-client 一律帶 `-om-root=<repo>/omfre`（`:182`），兩場共用同一個資料根。om-client 會不會往那裡寫快取未查證，草稿沒列。

**12. 「omfre 局離屏、不開視窗」只在帶 `--offscreen` 時成立。**
- 預設會開視窗（`omfre_run.lua:16`），開視窗時畫面受螢幕更新率限制（`omfre_run.lua:15`）。
- 鎖的類別分不出離屏與開視窗。第一階段若只開放離屏局，要在啟動腳本檢查，不能只靠約定。

## 輕微

**13. 第 1 節表格的顯示卡與連接埠兩列，引的不是「並行會撞」的證據。**
- `machine_lock.lua:379-381` 是過期接手的競爭錯誤，兩個等待者都刪了鎖。
- `:203-205` 是前後兩局交接時埠晚一秒放掉。
- 兩件都是單槽下的交接問題。改成多槽後接手與釋放路徑變多，應列在風險，不該當成「已修或可繞開」。

**14. 「`target/run-bin` 以內容為鍵」不對。**
- 鍵是檔名、大小、修改時間（`run_artifacts.lua:238-247`），調查 2 寫的是對的。
- 「不用改」的結論成立：有使用者標記保護（`:261-279`、`:296-300`）。

**15. 同一秒啟動兩場 `omfre_run_split` 會撞預設輸出資料夾。**
- 預設是 `target/split-runs/<秒數>-omfre`（`omfre_run_split.lua:38`），已存在就拒絕（`run_moba_split_local.lua:384`）。
- 只會讓第二場失敗，不會壞資料。並行後變得容易發生，草稿「目錄已每場獨立」漏了這個。

**16. Unreal 側少一個單例。**
- 舊的 UE 啟動器用 `target/interactive-runs/active-ue-session.json`（`verify_moba_local_baseline.lua:13-15`、`run_2player_ue.lua:84`），調查 1 已點名要另查。
- 草稿把 Unreal 排除在第一階段，結論不受影響，但應列進 Unreal 未查證清單。

**17. 幾個沒有依據的數字。**
- 「約 1～2 個工作天」「約 1 天」在三份調查裡都沒有來源。
- 驗收第 5 項「量測期間沒有任何槽被占」字面上和量測自己占槽矛盾，應寫成「沒有其他持有者」。

## 查過、草稿說對的

- 釋放只認自己的 token（`machine_lock.lua:202`）；過期接手不殺程序、會重驗 token（`:386-391`）。
- 啟動腳本只停自己記錄的程序（`moba_role_launch.lua:842-857`、`:966-972`）。
- 後端綁埠失敗會直接結束，啟動腳本等到綁定成功才開用戶端（`kcp_transport.rs:1443-1449`、`moba_role_launch.lua:772-788`）。
- `performance` 不擋實機局（`machine_lock_test.lua:97-101`）。
- 內容雜湊檢查是每場各做（`omfre_run_client.lua:174-175`）。
- 120 fps 規則與 W14 打斷紀錄（`W7.md:43-44`）。

## 一句話結論

方向站得住：分成「占一槽」與「獨佔」、先只開放 omfre 離屏功能局、量測維持獨佔。但草稿現在的寫法還不能照做，要先補四件事：第一步改成有程式支援的實驗而不是手動繞鎖、獨佔類別改成每次執行的參數並涵蓋現行 120 fps 局、設計「拿全部槽」的原子取得、配埠避開 57261／57361／57461。