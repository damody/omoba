# Grok 重拍紀錄

每次呼叫 Grok 生成都記一筆（weapon-mocap 技能第 4 條）。工具：`scripts/grok_video.lua`（Grok Build `image_to_video`，`--first-frame` 把參考圖當第一格）。

## 2026-11-22 即夢 vs Grok 對照（使用者指示，協調者交辦，上限 8 次、每題最多重試 1 次）

同一張參考圖、同一份提示詞（`target/flowhmr/land/jmgrok/<片>_ref.png`、`<片>_prompt.txt`），6 秒、480P（輸出 640×480、24fps、145 格）。`grok_video.lua` 會在提示詞後面自動加一段英文的動補拍攝限制（單人、全身入鏡、固定鏡頭、素色背景）。片存 `target/flowhmr/land/jmgrok/grok/<片>G.mp4`，跑流程用的副本在 `target/flowhmr/videos/<片>G.mp4`。

| # | 時間 | 片名 | 參考圖 | 生成秒數 | 結果 |
|---|---|---|---|---|---|
| 1 | 08:14 | Fh_HattoriHanzo_AttackJ8G | 服部 v4 刺擊 | 38 | 成功 |
| 2 | 08:15 | Fh_HattoriHanzo_CastJ8G | 服部 v4 施法起手 | 37 | 成功 |
| 3 | 08:15 | Fh_HattoriHanzo_HitJ8G | 服部 v4 架式 | 36 | 成功 |
| 4 | 08:16 | Fh_HondaTadakatsu_Attack3J3G | 本多 Attack3J r2（純綠槍柄） | 55 | 成功 |
| 5 | 08:31 | Fh_HattoriHanzo_AttackJ8G2（AttackJ8 重試，同圖同提示詞） | 服部 v4 刺擊 | 40 | 成功生成；短刀變長刀（約 3 倍）、中途轉向，大小不過，不跑流程 |

各片的檢查結果與對照表見 `weapon-in-mocap.md`「即夢 vs Grok 對照（2026-11-22）」。共 5 次，上限 8 次；CastJ8、HitJ8、本多 Attack3J3 的重試沒用（理由在對照段）。

## 2026-11-22 已知限制片 Grok 重拍（協調者核准：每支 1 次＋最多 1 次重試，總共 12 次以內）

依使用者同日新規則「改成只判角度」（Grok 片武器長度只記錄），AttackJ8G 過關後，協調者核准用 Grok 重拍已知限制片。參考圖、提示詞在 `target/flowhmr/land/jmgrok/r2/`（服部用 v4 參考圖；MoveJ9 把人移到畫面左側；佐佐木用即夢 J3 的 `katana_J3_first_frame.png`、提示詞照即夢第三批 A11／A12 再加不推近、不轉身）。佐佐木 FlyingSwallow 已用即夢 J3 交付，不拍。

| # | 時間 | 片名 | 參考圖 | 生成秒數 | 結果 |
|---|---|---|---|---|---|
| 1 | 12:51 | Fh_HattoriHanzo_HitJ9G | 服部 v4 架式 | 40 | 成功生成，640×480 |
| 2 | 12:51 | Fh_HattoriHanzo_CastJ9G | 服部 v4 施法起手 | 60 | 成功生成，640×480 |
| 3 | 12:52 | Fh_HattoriHanzo_MoveJ9G | 服部 v4 架式（人移到左側） | 59 | 成功生成，640×480 |
| 4 | 12:53 | Fh_SasakiKojiro_Critical2G | 佐佐木 katana_J3 | 47 | 成功生成，736×400 |
| 5 | 12:54 | Fh_SasakiKojiro_SwallowNestG | 佐佐木 katana_J3 | 51 | 成功生成，736×400 |
| 6 | 13:10 | Fh_HattoriHanzo_CastJ9G2（CastJ9 重試：明寫紅右藍左不互換、刀伸在胸前完整露出） | 服部 v4 施法起手 | 45 | 成功生成，640×480 |
| 7 | 13:11 | Fh_HattoriHanzo_HitJ9G2（HitJ9 重試：不蹲下、刀留在身前不舉過頭） | 服部 v4 架式 | 48 | 成功生成，640×480 |

第二批結果（7 次，上限 12 次；流程 `target/flowhmr/land/jmgrok/r2/stage1.sh`、`stage2.sh`，live 檢查器 0ecc353f＋M.SIZE_RECORD_ONLY）：
- **CastJ9G2 過關**：37/37、0 失敗、最大差 4.3°，身體比對過；左手 0.3～0.58 秒推掌，對上 cast_end 0.58。交付流程中（omfue 25fd5cf8）。
- CastJ9G：0/39 全部存疑；Grok 把左手也畫成紅手套，刀收在腰側被擋，追蹤 148 格頂替。
- HitJ9G 9/15（第 18 格失敗、刀尖反、刃面抖動 27.8°、人工格 10 格超過 1/3）；HitJ9G2 0/12（還是蹲下閃躲，相機俯角 30°，人工格 11 格）。不再拍。
- MoveJ9G 3/11：奔跑段步幅約每秒 2.4 個身高（夠），但刀身動態模糊，追蹤 71 格補間，抖動 49°。不重試（重拍同樣會模糊）。
- 佐佐木 Critical2G 17/21：第 57 格手比原片高 20°，身體第 6～18、54～60 格不符；SwallowNestG 6/12：第 30、33 格失敗、身體不符。卡在重定向後的身體姿勢，不重試。
| 8 | 00:56（11-23） | Fh_HondaTadakatsu_Attack3J4G（協調者 11-23 指示：本多 Attack3 重拍，加強全程正側面、不推近、握距一肩寬） | 本多 Attack3J r2（純綠槍柄） | 44 | 成功生成 |
| 9 | 01:01（11-23） | Fh_HondaTadakatsu_Attack3J4G2（Attack3J4 重試：刺出、收槍全程胸口朝右，握距不滑動） | 本多 Attack3J r2（純綠槍柄） | 43 | 成功生成 |

第三輪結果（協調者 11-23：本多 Attack3 1 次＋重試 1 次，從第二批剩下的 5 次扣，第二批累計 9/12 次）：
- Attack3J4G：13/13 角度對、最大差 8.9°，但只在 FlowHMR 視角過 5 格（3、6、9、12、36，超過 1/3），身體第 12～18、30～36 格左右前臂、左上臂不符；原片收槍後上身轉向鏡頭（pole_turn 43°）。不過。
- Attack3J4G2（重試）：第 52 格起整個人正對鏡頭，違反原片角度規則，不跑流程。本多 Attack3 維持已知限制。
