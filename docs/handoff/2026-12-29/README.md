# 信長 MOBA 第二輪效能交接

台灣時間 2026-12-29 凌晨，依使用者要求提前收尾。每 10 分鐘的排程已刪除，未安排自動續跑。新指示優先於舊夜班名冊中的時段與禁測說明。

**01:00 收尾確認**　25 條 W/M 對話均未執行新工作。U 的 omb、omoba-client-runtime 和 client 依序編譯成功，最後一項於 01:00:21 退出 0。專案工具確認大型建置 0、排隊 0、實機局 0。U 尚未開局，2,000 單位的流暢度與 4 ms 均未驗收。V、W 尚未執行。

**目前兩個目標都不能簽收。** 本機後端任何一次完整 tick 都不得超過 4 ms，等於 4 ms 可過。另需至少 2,000 個非地圖動態戰鬥單位同場真實互動，含操作回應及實際呈現。前端後續一律鎖 120 FPS，禁止把舊不限幀結果當作同條件基線。不得以降低模擬頻率、移除互動、抽掉尖峰或忽略缺樣來通過。

## 收尾後的 master 同步

已核對遠端 master，子庫版本為 omb `5ff2c50e`、omfre `5548dd97`、client `41165ba9`。修正相容性後 client 工作區 cargo check 通過。依使用者最後指示以編譯檢查收尾，已停止剩餘測試，未完成全套回歸。

使用者在停工後要求同步專案並上傳 master。正式交付只取 B22 已驗證範圍，保留 4 ms 與 2,000 單位兩個未完成目標。不要再次套用 land22。未把 D、U、V、W 的計量、測試用行為版本 23、未驗的 C1、server4、W27 空間索引或本機建置產物併入正式版。

同步時 omfre 遠端已前進 17 筆至 `2a0ebd53`。沿用該版 om-vk 的固定陣列及稀疏綁定，將 W4 的去重與畫面資料移交移植到新版 raw.rs。前端同時改用新版的材質路徑 Arc<str>，並將貼圖名稱交給 ImageDesc。**下方實測屬原始隔離 B22，沒有在合併上游後重新跑完整局。** 正式主倉保留原有 erps 指標，量測機本機 erps 版本不同。

## 接手順序

1. 先讀本機 [建置及對局紀錄](../../../target/opt-r2/match/status.md)、[收尾紀錄](../../../target/opt-r2/match/STOP.md) 和 [工作線名冊](../../../target/opt-r2/roster.md)。下文簡稱 R 代表 clone 根目錄的 `target/opt-r2`。此區未納 Git，包含候選、測具、隔離原碼與原始證據，請保留。其他機器只拉 Git 不能重現這批實驗。
2. 查 Git 及專案鎖。實測原始碼基準為主庫 `8444e745`、client `b1f2b5a`、omb `69b81b13`、omfre `c2d727c9`、erps `b5fbc828`。主庫原釘 omfre `27a23865`、erps `d8a3a205`。保留 omfue、角色文件、地圖與 FlowHMR 等既有變更，勿全庫暫存。
3. 先核 U 建置結果，從低兵力檢查計數、同步和操作，再升至 2,100、2,200。前端鎖 120，保留相同硬體、地圖、種子、版本、鏡頭和實體互動。每次用全新場次名稱，不能覆蓋舊證據。
4. 後端以 D120 為短測對照，逐組測試純優化、視野與副本事件保留方案。需補中後期高負載、120 FPS 完整局及同輸入重播。確認最慢 tick 的內部原因後再決定合併範圍。
5. 通過實際功能、行為差分及效能驗證的部分才可交付。依 AGENTS 走 `land_to_live.lua`、版本檢查與明確檔案清單，先推各子庫 master 再更新主庫 gitlink，核遠端 SHA。不要直接提交整個影子樹。

## 後端 4 ms 逐次實測

以 [D120](../../../target/opt-r2/match/D120/tick4.txt) 為準。這是 180 秒信長圖診斷，前端 1280×720、immediate、120 FPS、種子 1228，並非完整對局。確認三個 60 幀視窗平均間隔約 8.33 ms。外層量 State::tick 進入至返回，內層正式運算扣除傳送等待。10,783 筆完整、無漏樣、無對齊錯誤。

| 範圍 | 樣本 | 平均 ms | 最大 ms | 超過 4 ms |
|---|---:|---:|---:|---:|
| 所有呼叫，完整耗時 | 10,783 | 3.839 | 10.4463 | 4,474 |
| Playing，完整耗時 | 10,664 | 3.864 | 10.4463 | 4,474 |
| Playing，純運算 | 10,664 | 3.851 | 10.4330 | 4,406 |

最慢 tick 9188 的 dispatcher 花 3.4548 ms、match_begin 3.0389 ms、script_dispatch 0.7073 ms。此短測腳本分派最大 1.7043 ms。舊 A1 的 35.39 ms 是整個腳本分派階段，不能歸給單一 Rust DLL。外層 team_projection 包含兩隊平行投影，不要重複加總。[分段分析](../../../target/opt-r2/tick4/d120.txt) 中的超額分攤屬描述性估計。保留 [逐次明細](../../../target/opt-r2/match/D120/join.txt) 及 heap 下的 .ticks 和 .script-ns。D 為不限幀診斷，分開看。

## 完整對局 A1 與 B22

兩局都是調整上限前的不限幀 5v5，nobu、60 Hz、1 名自走玩家與 9 名機器人，種子 1228。A 是離屏失敗嘗試，排除。A1、B 均自然破堡，啟動器退出 0。A1 隊 1 勝，B 隊 2 勝。相同配方未保證每次輸入時序相同，結果只能描述這兩次觀測，不能由比賽縮短推算加速或認定行為等價。

| Playing 觀測 | A1 | B22 |
|---|---:|---:|
| 秒數 | 3,613.242 | 2,815.947 |
| 成功排入呈現的 FPS | 685.189 | 706.747 |
| 三程序 alloc 總數 | 14,868,020,479 | 10,343,107,252 |
| 三程序 realloc 總數 | 2,365,500,171 | 1,417,581,525 |
| alloc／秒 | 4,114,870 | 3,673,048 |
| realloc／秒 | 654,675 | 503,412 |
| 同輪工作集平均／峰值 GiB | 1.43／1.88 | 1.30／1.66 |
| 同輪 Private Bytes 峰值 GiB | 2.91 | 2.60 |
| 前 168,900 tick 運算均值／峰值 ms | 5.662／26.658 | 5.489／24.920 |
| 超標的 60 tick 視窗數，共 2,815 窗 | 2,783 | 2,813 |

配置率下降 10.74%，重配率下降 23.11%。前端存活堆取樣峰值由 206.20 升至 268.72 MiB。伺服器第 5 至 20 分鐘堆增長率仍接近基準。Rust 配置器計數限三個 exe，未涵蓋全部 DLL、驅動或 GPU。工作集可能重複計入共享頁，250 ms 採樣覆蓋約 99.86%。A1/B 只有完整視窗統計，不能反推逐 tick 超標數。詳見 [A/B 報告](../../../target/opt-r2/W13/AB-report.md)、[勝負核對](../../../target/opt-r2/W11/status.md)、R/match/{A1,B} 的 summary.txt、memory.csv、session 和 heap。

## 候選與風險

- B22 採 omfre 5、client 11、omb 1、主庫 5 件，共 33 檔。通過 release 合編、兩項真骨架測試、兩種子共 720 tick 的機器人輸入差分、10,488 個資產別名和四類抽樣解碼。未完成同輸入整局狀態差分。用 [W17 修正版](../../../target/opt-r2/W17/status.md) 的 land22/manifest.json，SHA256 為 `58322c3ea5cd3f3ef900e77235bf7e9ad936c1c9cc9ef1f1bbdb4b45d5e28a39`。W6 舊版註解截斷，勿用原 trial2 全套。W27 grid、sap、hits 已排除，基準與候選均未通過非有限座標防線，詳 W27/status.md。
- 純後端候選在 R/W17/server4/pure/plan.lua。與它配套的分段診斷用 server42/diagnostic，勿用舊 server4/diagnostic。W10 wave 和 W23 authority 在 s4choices 分開試驗。C1 副本事件累積推測尚未定量，先做 [雙回跳及可見性驗證](../../../target/opt-r2/retention/README.md)。W10/units2k/repro.md 的延後揭露問題需先 red 再驗 fix，不能吞掉其他 UnknownCanonical。各隊每幀新揭露 64 筆並非存量上限，需核 64 KiB 封包邊界。
- 2k 的 U 為原生兵與計量，V 再加 W4 繪製優化，W 僅作抽幀驗證。測量與驗證插樁不可混入交付。只計動態活兵，排除預置地圖物、塔、屍體、特效及投射物。每 tick 核兩隊最低存活總數 ≥2,000，另核兩隊實際位移、攻擊、掉血、死亡補員。用戶端另列已揭露入鏡繪製數、長幀、p95/p99/最大間隔、指令到確認及可見位移。入鏡繪製數不等於遮蔽後像素。詳 [兵力配置](../../../target/opt-r2/units2k/README.md)、[W19 計數](../../../target/opt-r2/W19/status.md)、[UI 驗證](../../../target/opt-r2/units2k-ui/README.md)。

## 從主庫根目錄重核

以下命令僅讀既有結果，不開新局。固定 Rust 1.100.1，使用專案 Lua 5.4。

```bat
tools\lua\lua.exe scripts\build_slot.lua
tools\lua\lua.exe scripts\match_slots.lua
tools\lua\lua.exe target\opt-r2\tick4\summary.lua target\opt-r2\match\D120\heap
tools\lua\lua.exe target\opt-r2\tick4\join.lua target\opt-r2\match\D120\heap
tools\lua\lua.exe target\opt-r2\W18\summary.lua target\opt-r2\match\B\heap target\opt-r2\match\B\session\ue-p1.log target\opt-r2\match\B\memory.csv
```

診斷摘要若因超過 4 ms 回失敗，保持原判定。下次恢復工作時先讀 STOP.md，確認 U 建置完整、無在跑場次，才用 diag-run.lua 的新標籤開始低階梯。600:2400 只有 1,801 tick，屬短測，不能替代持續壓力與完整對局。

下次獲准續跑時的低階梯範例，會啟動實窗。先確認標籤尚未使用，並核對 `match/assets.txt` 指向的資產包及 `outU/release` 仍在。250 人場只查管線，不能拿來判 2,000 人通過。確認同步與退場正常後，依序驗 500、1,000、1,500、2,100、2,200，每場換標籤，延長高兵力觀測窗。

```bat
tools\lua\lua.exe target\opt-r2\match\diag-run.lua U250_resume01 180 250 U 600:2400
```
