# omfre 夜班交付索引

2026-12-27。[已上傳的補丁、檢查與美術](../README.md) 可直接在儲存庫查閱。下表的本機交付另需 `target/codex-night-1226` 與相應的交接素材。影片、模型、遊戲包、測試執行檔及收據留在本機。

現用為整合 4，整合 3 供回滾，整合 5 未換上。整合 6（22:3f05434a54720662）凍結補驗，整合 7 為候選。正式入口未切換。以下連結的隔離成果待協調安排正式合入與驗收。[本機完整清單](../../../../target/codex-night-1226/FINAL.md)

| 線 | 本機入口 | 驗證進度 |
|---|---|---|
| W1 | [展示手冊候選](../../../../target/codex-night-1226/W1/manual.patch) | 候選來源與開局檔已查，待正式入口實走。 |
| W3 | [最小補丁](../../../../target/codex-night-1226/W3/min50.patch) · [結案位置](../../../../target/codex-night-1226/W3/FINAL.md) | 來源、Lua 模型、離線姿勢已查，待正式投影、收音與實播。 |
| W4 | [結算接線](../../../../target/codex-night-1226/W4/direct-candidate/clocked-handoff.md) | 合成鏈已跑，待真局持柄、原圖及獨立時鐘。 |
| W5 | [手機接續](../../../../target/codex-night-1226/W5/phone-plan.md) · [結案位置](../../../../target/codex-night-1226/W5/FINAL.md) | 離屏戰績有真圖，切頁、再戰、手機實測待驗。 |
| W6 | [角色與地圖收件](../../../../target/codex-night-1226/W6/status.md) | 離線骨架和步長核對，待坡地、衣袖及實播。 |
| W7 | [WH01 合修](../W17/README.md) | WH01 已通過隔離測試，正式投票路由待驗。 |
| W9 | [介面及美術](../../../../target/codex-night-1226/W9/art-review.md) | 已有畫面和模型，完整電腦與手機操作待驗。 |
| W10 | [模擬接線](../../../../target/codex-night-1226/W10/mana9-wire.lua) | 局部及模型已驗，雙端同底及實局平衡待驗。 |
| W11 | [獨立驗收](../../../../target/codex-night-1226/W11/pc-review.md) | 合成三鈕及獨立觀察已查，待同包真局。 |
| W13 | [移植現況](../../../../target/codex-night-1226/W13/port-summary.md) · [版本候選](../../../../target/codex-night-1226/W13/release.patch) | 版本稿、驗收與索引可交接，待換包及發布核定。 |
| W14 | [塔圈及對線](../../../../target/codex-night-1226/W14/tower-regression-review.md) | 離線路徑和裝令模型，待真局選敵與傷害。 |
| W15 | [動作索引](../../../../target/codex-night-1226/W15/ready/index.html) | 離線骨架與坡地風險，待實機混合。 |
| W16 | [整合收件](../../../../target/codex-night-1226/W16/intake-w17.md) | 自動學會局部案例通過，待完整世界與畫面。 |
| W17 | [收尾紀錄](../../../../target/codex-night-1226/W17/status.md) · [結案](../../../../target/codex-night-1226/W17/FINAL.md) | 工作區檢查通過，07:52 另名完整合修隔離 Rust 45 全過，舊 WH01 失敗保留。整合 6 未放行。 |
| W18 | [後端診斷](../../../../target/codex-night-1226/W18/intake-0628.md) | 既有 Lua 功能模型，待真局裝令及塔鎖定。 |
| W19 | [對局服務](../../../../target/codex-night-1226/W19/gate-handoff.md) | 隔離收據獨核，正式配對、驗席和再戰待驗。 |
| W20 | [打包與更新收尾](../../../../target/codex-night-1226/W20/status.md) | 索引與模型有證據，正式更新與貼圖包實測待驗。 |
| W23 | [展示檢查](../../../../target/codex-night-1226/W23/check.lua) | 語法和模擬配對通過，正式展示入口待實走。 |
| M1 | [阿松、服部半藏](../../../../target/codex-night-1226/M1/W13-handoff.md) | 原片、動補與離線對照，袖腿與護手仍有退件。 |
| M2 | [阿市、果心居士](../../../../target/codex-night-1226/M2/status.md) | 原片和動補可交接，袖口與正式轉場待驗。 |
| M3 | [大熊朝秀、齋藤道三](../../../../target/codex-night-1226/M3/handoff.md) | 原片、動補與轉骨，血怒轉場及落杖仍退件。 |
| W24 | [島津組 12 人](../../../../target/codex-night-1226/W24/HANDOFF.md) | 離線姿勢與轉向，濃姬碰袖，瀧川轉向候選停用。 |
| W25 | [上泉組 12 人](../../../../target/codex-night-1226/W25/manifest.json) | 離線動作和輸入模型，正式時序與實機待驗。 |
| W26 | [百地組 11 人](../../../../target/codex-night-1226/W26/index.tsv) | 離線骨架與正式橋原文核對，待真局交付、傷害與混音。 |

W3、W5、W17 結案均已收到。W3 的兩份可版控補丁、W17 的隔離合修補丁由各線交協調者。W5 聯合入口已實跑三項 Lua 離線測試。原動畫七線、35 人三分組與四個代理席位的分工見 [動畫名冊](../../../../target/codex-night-1226/ANIMATIONS.md) 及 [總清單](../../../../target/codex-night-1226/FINAL.md)。

## 本機素材與剩餘風險

- [68 張 B 頭像](../../../../target/codex-night-1226/W13/portraits-b/index.html)、[黑田 v02](../../../../target/codex-night-1226/W13/portraits-b/index-kuroda02.html)、[A／B 立繪對照](../../../../target/handoff-2026-12-26/shared-notes/W9-大廳立繪_留或換.png) 與 [英雄動作候選](../../../../target/codex-night-1226/W15/ready/index.html) 都需保留本機目錄結構。正式 HUD 遮罩與實機動作待驗。
- 整合 6 缺同包信長圖真人切頁、等候、切回、再戰、退出、重連及音效確認。手機另驗。正式投票、跨 crate 與命中聲接線仍有缺口。[驗收表](../../../../target/codex-night-1226/W13/i6-checklist.md)
- 清理已確認 37 項、保留 68 項、無失敗。清除路徑的邏輯大小約 150.447 GB。重跑路徑須先核固定輸入及清理收據。[清理總表](../../../../target/codex-night-1226/W13/cleanup-500.md)
