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
