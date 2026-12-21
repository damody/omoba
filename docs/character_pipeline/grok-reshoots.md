# Grok 重拍紀錄

每次呼叫 Grok 生成都記一筆（weapon-mocap 技能第 4 條）。工具：`scripts/grok_video.lua`（Grok Build `image_to_video`，`--first-frame` 把參考圖當第一格）。

## 通用注意事項：walk 要寫「慢跑（jogging）」（巡檢 2026-11-25）

- walk 的規格是使用者 11-25 定的「穩健快步／小跑，步幅 Jog 85%，4 秒 loop」。但提示詞寫中文「小跑」，Grok 都會拍成走路：佐佐木 WalkN2 寫了「小跑、每一步雙腳離地」，出來還是走路；雜賀 WalkS 寫了「小跑、可以短暫騰空」，出來是快走。
- 之後所有 walk 提示詞一律寫成「慢跑（jogging）」，不用「小跑」或「走」字，並寫明每一步雙腳同時離地。持武器的手和空手擺臂的手要寫在動作段開頭，例如「刀一直在紅手套的右手，藍手套的左手空手前後擺臂」。
- 動作段建議寫法：「動作（慢跑 jogging）：第一格起立刻開始慢跑，朝畫面右方前進，全程不停、速度均勻。是慢跑（jogging），不是走路：每一步都有一段雙腳同時離地、身體騰空的時間，落地後立刻換另一隻腳；每秒約兩步半，步幅約一般慢跑的八成五，膝蓋微抬，上身挺直、不前傾；空著的手手肘彎曲、前後擺臂。」
- 佐佐木第 3 次改用 image_to_video 6 秒（不用 reference_to_video），首幀 walk_ref_left.png，算在佐佐木 10 次名額內。再不過就記已知限制，之後再評估即夢。
  - 結果（11-25，WalkN3，md5 31eda513）：還是走路，每格都有一隻腳著地；中段藍手套靠到刀柄上。不過，佐佐木 walk 記已知限制，move 留 Jog_Fwd_Loop（名額 8/10）。寫「慢跑、雙腳同時離地」也沒用，下一步評估即夢。
- 玉子 WalkT 送出前照這個寫法改；雜賀 WalkS 等步幅量完，不夠的話也照這個寫法重拍。
- 參考：跑步機大步跑（阿市、大谷、仙石，見下方 11-23 紀錄）步速夠，但身體檢查卡在手臂。
- 伊達 GunRunG5R（11-25，reference 4 秒、跑步機原地跑，提示詞寫「輕快小跑、每秒約 2.5 步、步幅約一般慢跑的八成五」；巡檢：已經拍到的照跑試跑，不過也不重拍）：不過。
  - 步幅：兩腳前後最大距離 0.47 個腿長，Jog_Fwd_Loop 是 1.42，只有 33%；骨盆上下起伏 0.072 對 Jog 0.295。看起來是小碎步原地踏。
  - 騰空：qc highest_lowest_foot_cm 3.14 cm，沒有明顯騰空（用腳踝高度判騰空對 Jog 不準，以這個數字為準）。
  - 循環：3～118 格、3.83 秒，接縫 1.1°，很好，但比規格 120 格短 5 格。
  - 量法：katana2h 的 crit_v3/stride_probe.py（Blender 4.5），輸出在 crit_v3/runs/Fh_DateMasamune_GunRunG5RF/。
- 雜賀 WalkS（11-25，image_to_video 6 秒，寫「小跑、可以短暫騰空」）：步速 75.2 cm/s，Jog 132.8，只有 57%（舊 Move 41%），不夠；不重拍，move 維持 Jog，等即夢。4 秒循環接縫 2.53°／1.8 cm 沒問題。
- 給即夢的結論：寫「步幅八成五」，Grok 出來只有 Jog 的三分之一。提示詞要直接要求大步幅、明顯雙腳騰空、骨盆有起伏；驗收照上面三項（步幅對 Jog ≥85%、騰空、120 格循環）量。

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

## 2026-11-23 動作組第一批：服部半藏整套（協調者交辦，每批最多 12 次）

使用者 11-23 動作組規格（weapon-mocap 技能）：攻擊、爆擊原片 2 秒內做完，walk 4 秒循環，idle 4／6／10 秒。服部 attack（AttackJ8G）和 cast（CastJ9G2）已交付，這批拍其餘 9 支。參考圖、提示詞在 `target/flowhmr/land/jmgrok/set/`（v4 架式參考圖；walk 參考圖把人縮到畫面三分之一高、放左側）。

| # | 時間 | 片名 | 秒數設定 | 生成秒數 | 結果 |
|---|---|---|---|---|---|
| 1 | 01:07 | Fh_HattoriHanzo_Attack2S | 6 | 45 | 成功生成 |
| 2 | 01:08 | Fh_HattoriHanzo_Attack3S | 6 | 42 | 成功生成 |
| 3 | 01:08 | Fh_HattoriHanzo_CriticalS | 6 | 49 | 成功生成 |
| 4 | 01:09 | Fh_HattoriHanzo_Critical2S | 6 | 57 | 成功生成 |
| 5 | 01:10 | Fh_HattoriHanzo_Critical3S | 6 | 48 | 成功生成 |
| 6 | 01:11 | Fh_HattoriHanzo_IdleS | 6 | 52 | 成功生成 |
| 7 | 01:12 | Fh_HattoriHanzo_Idle6S | 6 | 40 | 成功生成 |
| 8 | 01:12 | Fh_HattoriHanzo_Idle10S | 10 | 50 | 成功生成（241 格） |
| 9 | 01:13 | Fh_HattoriHanzo_WalkS | 6 | 60 | 成功生成 |

## 2026-11-23 伊達一手槍一手刀試拍（B 派工，每批最多 12 次）

使用者 11-23：伊達右手刀、左手槍兩把一直拿著，平時用刀砍、開大用槍打。先試拍 gun_idle 一支，確認拍得出「右手刀、左手單手持槍」、追蹤抓得到槍。參考圖、提示詞在 `target/flowhmr/land/date-dual/`（從伊達 Idle 第一格改圖：右紅手套銀灰刀、左藍手套螢光綠燧發手槍、洋紅槍口，3/4 側面朝畫面左方）。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 01:11 | date_dual_ref.png（改圖） | — | 槍成了現代手槍、太短，左手套有紅色袖口；不用 |
| 2 | 01:12 | date_dual_ref2.png（改圖重試：古式長槍管燧發槍、左手全藍） | — | 可用 |
| 3 | 01:13 | Fh_DateMasamune_GunIdleG | 6 | 成功生成，736×400、145 格；架式穩定，刀槍不換手不變色 |
| 4 | 01:30 | date_dual_ref3.png（改圖：改正側面朝畫面左方） | — | 可用；第 3 次的 3/4 側面 FlowHMR 把握槍手判成右手，鏡像後槍臂仍朝鏡頭，逐格 2/41 |
| 5 | 01:31 | Fh_DateMasamune_GunIdleG2 | 6 | 成功生成；正側面穩定，刀槍不換手不變色 |
| 6 | 01:43 | date_dual_ref4.png（改圖：要藍手持槍臂離鏡頭最近） | — | 不用：人變成 3/4 背面。第 5 次的片是左右相反的身體（面朝左卻是右側近鏡頭），改用水平翻轉的 GunIdleG2F 跑流程，不另拍 |
| 7 | 01:50 | Fh_DateMasamune_GunAttackG（單發射擊，後座槍口上跳） | 6 | 成功生成 |
| 8 | 01:50 | Fh_DateMasamune_GunAttack2G（腰際抬槍射擊） | 6 | 成功生成 |
| 9 | 01:51 | Fh_DateMasamune_GunAttack3G（跨步射擊） | 6 | 成功生成；跨步較晚（約 2.5 秒） |
| 10 | 01:52 | Fh_DateMasamune_GunCriticalG（瞄準重射，後仰退步） | 6 | 成功生成 |
| 11 | 01:53 | Fh_DateMasamune_GunCritical2G（單膝蹲射） | 6 | 成功生成 |
| 12 | 01:53 | Fh_DateMasamune_GunCritical3G（射擊後槍托下砸） | 6 | 成功生成 |

第 7～12 次都用 date_dual_ref3.png 當第一格，拍完水平翻轉成 `<片名>F` 再跑流程（翻轉理由見第 6 次）。這批 12 次用完；walk 和重拍改從下一批扣（B 11-23 轉達協調者規則：一批回報後可直接開下一批，單批失敗率過半先停）。

第一批結果（9 次；流程 `target/flowhmr/land/jmgrok/set/stage2.sh`，live 檢查器）：通過 3 支、沒過 6 支，失敗率超過一半，下一批前先檢討提示詞。
- **過關**：Attack2S（13/13）、CriticalS（20/21）、Critical2S（17/21，人工確認 4 格），交付流程中（omfue c62dfd08）。
- Attack3S 11/13：第 15、18 格身體連續不符。Critical3S 18/21：刃面滾轉二次差 20.35°（第 1 格，上限 20°），不融入起手也一樣。
- IdleS：Grok 原地踏步、刀貼在身前，追蹤只抓到 92～103 格，16/39；循環也只湊到 3.83 秒。
- Idle6S 39/61（第 120 格失敗、存疑 21 格）：頭轉向鏡頭、結尾沒回架式。Idle10S：中段正對鏡頭，前 30 格全部失敗。
- WalkS：Grok 推近並跟拍、第 117 格起轉身，穩定走路只有約 3.5 秒；取 4 秒循環時頭尾一定碰到推近段或轉身段（試了三種窗都不過）。

### 服部動作組第二批（上限 12 次，用了 6 次）

照第一批教訓改提示詞：idle 要求原地不踏步、刀離身體；全程側面不轉向鏡頭；walk 參考圖人放更左、要求鏡頭不動；攻擊 0.5 秒內出手。參考圖、提示詞在 `target/flowhmr/land/jmgrok/set/<片名>_ref.png`、`_prompt.txt`。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 02:15 | Fh_HattoriHanzo_Attack3S2 | 6 | 成功生成 |
| 2 | 02:16 | Fh_HattoriHanzo_Critical3S2 | 6 | 成功生成 |
| 3 | 02:17 | Fh_HattoriHanzo_IdleS2 | 6 | 成功生成 |
| 4 | 02:17 | Fh_HattoriHanzo_Idle6S2 | 6 | 成功生成 |
| 5 | 02:18 | Fh_HattoriHanzo_Idle10S2 | 10 | 成功生成 |
| 6 | 02:20 | Fh_HattoriHanzo_WalkS2 | 6 | 成功生成 |

第二批結果：通過 1 支、沒過 5 支，失敗率仍超過一半，第三批前先檢討提示詞。
- Critical3S2 逐格 18/21 過，但**撤回不交付**：玉子產並排影片時發現第 21 格刀尖方向差約 45°（檢查器記的原片 60.2° 是錯的，實際約 115°），第 30 格快速揮刀時遊戲落後約 25°（內插差 4.8° 不算數）。綁定 796b966b 已由 2e18c0df 改回，影片在未過驗收；omfue 612a8651 的資產留著。之後照技能第 7a 條：先看並排影片，才寫綁定（2303925f）。
- Attack3S2 13/13 但第 15、18 格身體連續不符，和 Attack3S 同一處，是這個招式本身的問題，要換招式。
- IdleS2 37/41：軸向急動 7.38°（第 2 格，idle 上限 3°）、循環接縫 21°。
- Idle6S2 42/61：第 138 格失敗、存疑 18 格超過 1/3。Idle10S2 87/101：中段身體不符 10 格。
- WalkS2 20/40：循環頭尾差 10.5 公分，跟拍仍在。

### 服部動作組第三批（上限 12 次，用了 6 次）

第二批檢討：Attack3 兩次都在同一處身體不符，所以換成原地斜撩；idle6／idle10 把刀固定不動，只動頭和重心；walk 依巡檢改拍原地小跑（規格是 4 秒 loop，原片步幅要 ≥1.3 m/s，放慢後仍要 ≥1.05 m/s，接縫要過；這一招最多拍 2 次）。WalkS 原片步幅 1.21 m/s，放慢後約 1.0 m/s，不過（未過驗收/服部半藏_WalkS.mp4）。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 02:55 | Fh_HattoriHanzo_Attack3S3 | 6 | 成功生成 |
| 2 | 02:56 | Fh_HattoriHanzo_Idle6S3 | 6 | 成功生成 |
| 3 | 02:57 | Fh_HattoriHanzo_Idle10S3 | 10 | 成功生成 |
| 4 | 03:17 | Fh_HattoriHanzo_RunS（原地小跑，鏡頭固定） | 6 | 成功生成；起頭推近後穩定側面小跑，刀水平在腰前 |
| 5 | 03:58 | Fh_HattoriHanzo_RunS2（原地快跑、大步、騰空） | 6 | 成功生成；步幅大，刀隨手臂前後大幅擺動 |
| 6 | 04:08 | Fh_HattoriHanzo_Idle10S4（巡檢核准重拍 1 次：只動頭和呼吸，重心、手臂不動） | 10 | 成功生成 |

（02:54 第一次送出時參考圖檔名寫錯，在本機就失敗了，沒有送到 Grok，不算次數。）

結果：
- **RunS 不過（步幅）**：原片第 145～148 格的追蹤 3D 方向錯了（畫面上刀是全長朝前，追蹤轉成朝側面約 70°），所以循環窗避開這幾格：取原片第 54～141 格（87 格），放慢 0.725 倍成 120 格（4 秒）。逐格 40/40、最大 3.3°，武器接縫一格轉 1.47°（平常 0.89°），身體頭尾差 5.3 cm，並排影片和循環兩次都看過、沒有跳動。但 add-to-game 後用遊戲資產量步幅（weapon-groups.md 的方法），只有 96.6 cm/s，是服部 Jog（141.9 cm/s）的 68%，門檻是 85%。原片估算的 1.66 m/s 偏高，不能拿來代替。不放慢的話約 133 cm/s 會過，但避開壞格之後，沒有 108 格以上、接縫又好的窗。
- RunS2 19/40～23/40：快跑時刀隨手臂大幅擺動，未確認格 20～24 格超過 1/3，刃面滾轉二次差 25～28°。
- **walk 兩次都不過，依巡檢記為已知限制**：move 槽暫時沿用素材庫 Jog_Fwd_Loop。影片放在未過驗收/服部半藏_WalkS.mp4、_RunS.mp4、_RunS2.mp4。RunS 的資產沒有 commit。
- 巡檢 11-23 定 idle_2／idle_3 的判法：只播一次、播完回 idle，不判接縫；頭尾混回 IdleJ5 的格不判（檢查器 --skip-frames、--one-shot，a83c37a7）。
  - **Idle10S4 過**：頭 30 格、尾 30 格混回 IdleJ5，中段 80/81，人工確認第 186 格刀向一致；並排影片看過。頭 12 格混合時第 25 格附近急動 3.6°（Grok 起頭推近的殘留），改成 30 格就過了。omfue b9259115，綁 idle_3。
  - Idle6S3 不過：追蹤在第 27 格之後 150 格都是「held」（沒有量到線），中段無法判定；畫面上頭也轉向鏡頭。
  - 4 秒戰鬥 idle 沿用已交付的 IdleJ5。attack_3、critical_2、critical_3、walk 記為已知限制（原因見上面各批）。
- Attack3S3 10/13：刃面滾轉二次差 49.4°（第 2 格）。
- Idle6S3 32/61：結尾沒回到架式（第 141～180 格失敗），接縫刀軸跳 52°。
- Idle10S3 99/101：中段身體連續不符（重心移到後腳），接縫跳 53°。idle 類單靠提示詞改不了「結尾回到第一格」，下一批前再想辦法。

### 佐佐木動作組第一批（巡檢 11-23：下一位英雄，上限 12 次，用了 6 次）

參考圖沿用佐佐木 katana_J3（`r2/Fh_SasakiKojiro_Critical2G_ref.png`），提示詞照服部的經驗：手套不蓋前臂、刀直刃不變長、第一格之後不推近、不轉正面；idle 刀與手臂固定。私人資料夾 `target/flowhmr/land/jmgrok/sasaki/`。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 04:09 | Fh_SasakiKojiro_AttackM（斜斬） | 6 | 成功生成；實際拍成前跨步直刺 |
| 2 | 04:10 | Fh_SasakiKojiro_Attack2M（原地斜撩） | 6 | 成功生成 |
| 3 | 04:11 | Fh_SasakiKojiro_CriticalM（上段垂直劈） | 6 | 成功生成 |
| 4 | 04:12 | Fh_SasakiKojiro_Critical2M（跨步水平橫斬） | 6 | 成功生成 |
| 5 | 04:13 | Fh_SasakiKojiro_Idle6M | 6 | 成功生成；身體幾乎不動 |
| 6 | 04:14 | Fh_SasakiKojiro_Idle10M | 10 | 成功生成；身體幾乎不動 |

結果（live 檢查器）：通過 3 支、沒過 3 支。
- **過**：AttackM 13/13（無未確認格，並排影片看過：前跨步直刺，刀向差 0.1～1.4°）、Idle6M 41/41、Idle10M 81/81（頭尾各 30 格混回 Idle 不判）。omfue 56918ee8，綁 attack、idle_2、idle_3。
- Attack2M 10/13：第 21、24 格身體連續不符。CriticalM 11/21：第 0、3、6、33 格失敗。Critical2M 17/21：第 6～21 格身體連續不符、第 30 格失敗。這三支維持舊片，影片在未過驗收/佐佐木小次郎_*.mp4。
- add-to-game 要把 11 支 Mx_ 片放在 --library-clips（佐佐木組提示）。

### 伊達雙持第二批（上限 12 次）

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 02:44 | date_dual_ref_walk.png（改圖：人站畫面最右、左方留空地） | — | 可用；人沒有縮到 1/3 |
| 2 | 02:45 | Fh_DateMasamune_GunWalkG | 6 | 成功生成；Grok 仍跟拍，步伐穩定、側面 |
| 3 | 02:46 | Fh_DateMasamune_GunAttackG2（連開兩槍、後座 15°） | 6 | 成功生成；後座仍跳到垂直，收尾槍朝下 |
| 4 | 02:47 | Fh_DateMasamune_GunAttack2G2（胸前推槍射擊） | 6 | 成功生成；大致水平 |
| 5 | 02:47 | Fh_DateMasamune_GunCritical3G2（射擊後槍管前刺） | 6 | 成功生成；中段槍豎在臉旁 |

第二批結果（5/12 次，跑完的 4 支都沒過，失敗率過半，先停拍檢討）：
- GunWalkGF：Grok 跟拍，相機擬合 0/40；改用限制相機（CAM_CONSTRAINED）後 30/40，遊戲的槍一直比原片低約 10°，6 格失敗、角速度二次差 64。
- GunAttackG2F：36/36 角度對，但只在部分視角通過 33 格。GunAttack2G2F：3/14。GunCritical3G2F：2/14、9 格未確認。
- 同時期第一批：GunCriticalGF、GunCritical2GF 改用限制相機後 23/23、38/38 過關；GunAttack3GF 22/22 過關；GunAttackGF、GunAttack2GF、GunCritical3GF 只在部分視角通過的格太多。
- 檢討：過關片的槍都在身體側面的平面內移動；沒過的有收手到胸前、前刺或前後移動，槍轉向或背離鏡頭，對視角很敏感。

### 伊達雙持第三批（B 11-23：檢討後直接開，上限 12 次）

提示詞改成手臂全程伸直、槍只在身體側面的平面內上下動；walk 改拍原地小跑（B 轉達服部 RunS 經驗）。第一格仍是 date_dual_ref3.png，拍完水平翻轉成 `<片名>F`。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 03:25 | Fh_DateMasamune_GunAttackG3（平舉射擊、整臂上跳 25°） | 6 | 成功生成；手臂伸直，槍在側面平面內 |
| 2 | 03:26 | Fh_DateMasamune_GunAttack2G3（手臂伸直斜下、腰際射擊） | 6 | 成功生成；中段槍直直朝下 |
| 3 | 03:27 | Fh_DateMasamune_GunCritical3G3（高舉 45° 重射） | 6 | 成功生成；舉高時手臂彎起、槍豎在頭旁 |
| 4 | 03:27 | Fh_DateMasamune_GunRunG3（原地小跑） | 6 | 成功生成；原地高抬腿，位置穩定 |
| 5 | 04:19 | Fh_DateMasamune_GunRunG4（要求從右跑到左、鏡頭固定） | 6 | 成功生成；仍拍成走路，鏡頭仍跟拍 |
| 6 | 04:20 | date_dual_ref_back20.png（改圖：攝影機往背側轉約 20°） | — | 不用：變成面朝右的 3/4 背面，背對鏡頭超過規則 |

第三批結果（6/12 次，B 11-23 收尾）：GunRunG3F 逐格過但遊戲步速只有 Jog 的 30%，不綁；GunAttackG3F、GunAttack2G3F 角度全對但只在部分視角通過超過 1/3；GunCritical3G3F 9/32；GunRunG4F 37/40。gun_attack、gun_critical_3、gun_move 記為已知限制（weapon-in-mocap.md 伊達一手刀一手槍一節），剩下 6 次不用。

## 2026-11-23 淺井長政動作組（B 派工、協調者決定，每批最多 12 次）

規格：attack×3、critical×3、cast 原片 2 秒（遊戲照現行 retime）；idle 4 秒循環；idle_2 6 秒、idle_3 10 秒頭尾各 30 格混回 idle 不判；walk 先不拍（Grok 拍成走路並跟拍，見伊達一節）。第一格 `target/flowhmr/land/asai-set/asai_ref.png`：從舊 Idle 第一格改圖，雙手中段架式（紅手套右手在刀鐔、藍手套左手在柄尾）、綠刀洋紅刀尖、正側面朝左、不深蹲（舊片身體不符多在深蹲大跨步）。提示詞在 `asai-set/set/`。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 05:12 | asai_ref.png（改圖） | — | 可用 |
| 2 | 05:13 | Fh_AsaiNagamasa_AttackG（正面劈） | 6 | 成功生成 |
| 3 | 05:13 | Fh_AsaiNagamasa_Attack2G（斜劈） | 6 | 成功生成 |
| 4 | 05:14 | Fh_AsaiNagamasa_Attack3G（突刺） | 6 | 成功生成；突刺幅度小 |
| 5 | 05:15 | Fh_AsaiNagamasa_CriticalG（大上段重劈） | 6 | 成功生成；動作出現晚、幅度小 |
| 6 | 05:15 | Fh_AsaiNagamasa_Critical2G（逆斜上撩） | 6 | 成功生成 |
| 7 | 05:16 | Fh_AsaiNagamasa_Critical3G（二連斬） | 6 | 成功生成 |
| 8 | 05:17 | Fh_AsaiNagamasa_CastG（刀豎臉前凝神） | 6 | 成功生成 |
| 9 | 05:18 | Fh_AsaiNagamasa_IdleG | 6 | 成功生成；穩定 |
| 10 | 05:19 | Fh_AsaiNagamasa_Idle6G | 6 | 成功生成 |
| 11 | 05:19 | Fh_AsaiNagamasa_Idle10G | 10 | 成功生成 |

淺井第一批結果（11/12 次，停拍）：10 支都沒過，主因是雙手刀左臂伸直（遊戲刀柄較短），左腕貼合試驗無效，記為已知限制（weapon-in-mocap.md 淺井動作組一節）。剩下 1 次不用。

### 伊達雙持第四批：待替換 4 槽（巡檢 11-23 交辦，上限 12 次）

gun_attack 先用既有候選片改限制相機重跑（不拍）；三個技能槽新拍，第一格 date_dual_ref3.png，拍完水平翻轉成 `<片名>F`。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 07:05 | Fh_DateMasamune_GunFireBlastG4（gun_ability_b04_fire_blast：瞄準後強力重射） | 6 | 成功生成；開槍較晚（約 2.5 秒） |
| 2 | 07:05 | Fh_DateMasamune_GunDashG4（gun_ability_b04_flame_trail_dash：衝刺急停射擊） | 6 | 成功生成；有一格槍口火光 |
| 3 | 07:06 | Fh_DateMasamune_GunTanegashimaG4（ability_b04_tanegashima：舉槍亮槍） | 6 | 成功生成；舉槍時手臂彎、槍近臉 |

第四批結果（3/12 次，暫停待巡檢決定）：限制相機重跑與新拍 6 支都沒過。GunAttackG3F（61/61、只在部分視角通過 21 格）、GunAttack2G3F（35/35、24 格）角度全對，仍卡只在部分視角通過超過 1/3；GunAttackGF 14/16。新拍：GunFireBlastG4F 19/27（身體不符 8 格，相機推算高度貼下限 0.45 身高）；GunDashG4F 17/17 但只在部分視角通過 14 格且連續偏離；GunTanegashimaG4F 29/60（槍朝上指天、短縮，追蹤失敗 23 格）。三支新拍全部失敗，照規則停拍回報。

第四批續拍（巡檢 11-23 決定 (b)：技能槽用剩下 9 次重拍；gun_attack 只 GunAttackG3F 申請例外人工確認）：

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 4 | 07:45 | Fh_DateMasamune_GunFireBlastG5（爆炎射擊，原地不走） | 6 | 成功生成；後座力後把槍垂向地面 |
| 5 | 07:46 | Fh_DateMasamune_GunFireBlastG5b（同上，另一種寫法） | 6 | 成功生成；跨步紮馬但沒走路 |
| 6 | 07:47 | Fh_DateMasamune_GunTanegashimaG5（亮槍，槍保持水平） | 6 | 成功生成；中段仍把槍舉向天空 |
| 7 | 07:48 | Fh_DateMasamune_GunTanegashimaG5b（同上，另一種寫法） | 6 | 成功生成；大致水平，中段上抬約 30° |

## 2026-11-23 真田幸村、村上義清動作組（巡檢交辦，每批最多 12 次）

### 真田動作組第一批（十文字長槍，上限 12 次，用了 8 次）

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 05:12 | Fh_SanadaYukimura_AttackY | 6 | 角度 13/13 全對；身體不符 11 格 |
| 2 | 05:13 | Fh_SanadaYukimura_Attack2Y | 6 | 13/13；身體不符 11 格 |
| 3 | 05:14 | Fh_SanadaYukimura_Attack3Y | 6 | 10/13；身體不符 5 格 |
| 4 | 05:14 | Fh_SanadaYukimura_CriticalY | 6 | 19/21；身體不符 11 格 |
| 5 | 05:15 | Fh_SanadaYukimura_Critical2Y | 6 | 21/21；身體不符 15 格 |
| 6 | 05:16 | Fh_SanadaYukimura_Critical3Y | 6 | 21/21；身體不符 12 格 |
| 7 | 05:17 | Fh_SanadaYukimura_Idle6Y | 6 | 預設 41/41 但左臂整段不符；加左腕貼合＋伸手長度對齊後通過，交付 idle_2 |
| 8 | 05:17 | Fh_SanadaYukimura_Idle10Y | 10 | 同上，加兩個開關後通過，交付 idle_3 |

### 真田動作組第二批（上限 12 次，用了 12 次）

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 07:06 | Fh_SanadaYukimura_AttackY2 | 6 | 成功生成；人物是灰衣真人、不是英雄外觀，沒進管線 |
| 2 | 07:07 | Fh_SanadaYukimura_Attack2Y2 | 6 | 同上 |
| 3 | 07:08 | Fh_SanadaYukimura_Attack3Y2 | 6 | 同上 |
| 4 | 07:08 | Fh_SanadaYukimura_CriticalY2 | 6 | 同上 |
| 5 | 07:09 | Fh_SanadaYukimura_Critical2Y2 | 6 | 同上 |
| 6 | 07:10 | Fh_SanadaYukimura_Critical3Y2 | 6 | 同上 |
| 7 | 07:21 | Fh_SanadaYukimura_AttackY3（照英雄參考圖重寫） | 6 | 13/13；身體不符 9 格 |
| 8 | 07:22 | Fh_SanadaYukimura_Attack2Y3 | 6 | 13/13；身體不符 8 格 |
| 9 | 07:22 | Fh_SanadaYukimura_Attack3Y3 | 6 | 11/13；身體不符 9 格 |
| 10 | 07:23 | Fh_SanadaYukimura_CriticalY3 | 6 | 21/21；身體不符 5 格 |
| 11 | 07:24 | Fh_SanadaYukimura_Critical2Y3 | 6 | 10/21；身體不符 12 格 |
| 12 | 07:25 | Fh_SanadaYukimura_Critical3Y3 | 6 | 19/21；身體不符 2 格 |

真田結果：idle_2、idle_3 交付（Idle6Y、Idle10Y）。攻擊、爆擊兩輪 12 支都卡身體不符：長槍寬握，刺出時原片身體轉正對鏡頭，遊戲身體跟不上；左腕貼合、伸手長度對齊兩個開關都開了也一樣。記為已知限制、停拍。

### 村上動作組第一批（大斧，上限 12 次，用了 8 次）

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 06:18 | Fh_MurakamiYoshikiyo_AttackK | 6 | 13/13；身體不符 2 格（左臂） |
| 2 | 06:19 | Fh_MurakamiYoshikiyo_Attack2K | 6 | 13/13；身體不符 8 格 |
| 3 | 06:19 | Fh_MurakamiYoshikiyo_Attack3K | 6 | 13/13；身體不符 6 格 |
| 4 | 06:20 | Fh_MurakamiYoshikiyo_CriticalK | 6 | 17/21；身體不符 8 格 |
| 5 | 06:21 | Fh_MurakamiYoshikiyo_Critical2K | 6 | 19/21；身體不符 6 格 |
| 6 | 06:21 | Fh_MurakamiYoshikiyo_Critical3K | 6 | 18/21；身體不符 15 格 |
| 7 | 06:22 | Fh_MurakamiYoshikiyo_Idle6K | 6 | 通過，交付 idle_2 |
| 8 | 06:23 | Fh_MurakamiYoshikiyo_Idle10K | 10 | 原片抓不到斧柄線，追蹤失敗 |

村上結果：idle_2 交付（Idle6K）。6 支攻擊、爆擊都卡左臂身體不符，開左腕貼合、伸手長度對齊後改善有限；Idle10K 追蹤失敗。記為已知限制、停拍。

第四批續拍結果（7/12 次，停拍）：4 支補上 prop_colors（B f119e6a4）、限制相機後仍都沒過，主因同 gun_attack：遊戲身體比原片多轉向鏡頭，平舉槍的格只在 FlowHMR 視角下才對。GunFireBlastG5F 24/27（只在視角下對 15 格＝56%）；GunFireBlastG5bF 23/41（失敗 6 格）；GunTanegashimaG5F 14/18（失敗 1 格、視角 10 格）；GunTanegashimaG5bF 42/61（失敗 12 格、視角 41 格）。重拍提示詞改不了這個問題，技能三槽記為已知限制，剩下 5 次不用。

### 兒島動作組第一批（單手戰斧，巡檢 11-23「先試 1 支」新規則，上限 12 次，用了 9 次）

參考圖沿用已交付 CastJ5R 那張（`target/flowhmr/land/axehead/reshoot/kojima_CastJ5_ref.png`），右手單握、斧直立身前；提示詞加「出招全程保持正側面，胸口不轉向鏡頭」。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 08:07 | Fh_KojimaSadaoki_Idle6K（試拍） | 6 | 人物、斧照參考圖；通過 35/41，交付候選 idle_2 |
| 2 | 08:09 | Fh_KojimaSadaoki_IdleK | 6 | 角度 40/40，但全部只在部分視角通過（遊戲斧在 3D 往鏡頭斜） |
| 3 | 08:10 | Fh_KojimaSadaoki_Idle10K | 10 | 68/81，第 216 格附近抖動 6.5°、1 格失敗 |
| 4 | 08:11 | Fh_KojimaSadaoki_AttackK | 6 | 9/13，軟格 5 格 |
| 5 | 08:11 | Fh_KojimaSadaoki_Attack2K | 6 | 9/13，軟格 7 格 |
| 6 | 08:12 | Fh_KojimaSadaoki_Attack3K | 6 | 6/13，失敗 2 格、身體不符 7 格 |
| 7 | 08:13 | Fh_KojimaSadaoki_CriticalK | 6 | 10/21，失敗 10 格、刃面滾轉跳動 |
| 8 | 08:13 | Fh_KojimaSadaoki_Critical2K | 6 | 19/21，軟格 12 格 |
| 9 | 08:14 | Fh_KojimaSadaoki_Critical3K | 6 | 19/21，軟格 9 格 |
| 10 | 11-24 09:52 | Fh_KojimaSadaoki_Idle10K2（idle_3 第 2 次、最後一次；左手改在身體外側握拳張開，不再敲胸） | 10 | 舊 Idle10K 現行流程重 bake 仍 68/81（左拳敲胸擋住右臂，第 213～237 格握斧手認成左手）。新片限制相機＋水平相機 81/81、每個視角都過、身體 0 格、最大差 9.2°、抖動最大 1.31°；只開限制相機時每個視角都過僅 4 格。頭尾融入 IdleK@57。styles CAM_CONSTRAINED 686c3f13、CAM_LEVEL dd199388（巡檢同意）；玉子放行；lhcmp 301/301（0.007 cm／0.027°）；omfue 7a592866、綁定 17483d56（玉子 land）、OmGenerated 13b2531a；HBFF 三項 Success（快照 3cae0f77f27e414c）；gitlink 484c7f59。**交付** |

相機：9 支 FlowHMR 推算俯角 −28°～+40°（原片是腰高水平拍），全部改限制相機（styles CAM_CONSTRAINED）。以前私人第一段的相機審查讀錯資料夾，從沒套用限制相機，已修。

## 2026-11-23 果心居士動作組（B 派工、巡檢同意，徒手；每批最多 12 次）

規格：attack×3、critical×3、cast 原片 2 秒；walk 4 秒循環（遊戲步幅要 Jog 85%，最多拍 2 次）；idle 4 秒循環判接縫；idle_2 6 秒、idle_3 10 秒頭尾融入 idle 不判。提示詞強調「出招全程保持正側面，胸口不轉向鏡頭」。私人輸出 `target/flowhmr/land/kashin-set/`，提示詞在 `set/`。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 09:16 | kashin_ref.png（改圖：舊 Idle 第一格改正側面、紅藍手套、施法架式） | — | 可用；Grok 畫成面朝右且身體左右相反（近鏡頭是左手），水平翻轉後面朝左、近鏡頭左手藍，一致 |
| 2 | 09:17 | Fh_KashinKoji_IdleG（試拍） | 6 | 成功生成；外觀照參考圖、鏡頭固定 |
| 3 | 09:26 | Fh_KashinKoji_Idle6G（撫鬚沉思） | 6 | 成功生成 |
| 4 | 09:26 | Fh_KashinKoji_Idle10G（雙手畫圓調息） | 10 | 成功生成；畫圓時出現白色光環特效 |
| 5 | 09:27 | Fh_KashinKoji_CastG（結印雙推） | 6 | 成功生成 |
| 6 | 09:28 | Fh_KashinKoji_AttackG（右掌推出） | 6 | 成功生成 |
| 7 | 09:29 | Fh_KashinKoji_Attack2G（左手甩出） | 6 | 成功生成 |
| 8 | 09:29 | Fh_KashinKoji_Attack3G（雙指點出） | 6 | 成功生成 |
| 9 | 09:30 | Fh_KashinKoji_CriticalG（雙掌重推） | 6 | 成功生成 |
| 10 | 09:31 | Fh_KashinKoji_Critical2G（高舉下劈） | 6 | 成功生成 |
| 11 | 09:31 | Fh_KashinKoji_Critical3G（畫圓雙推） | 6 | 成功生成 |
| 12 | 09:32 | Fh_KashinKoji_WalkG（由右往左走） | 6 | 逐格 38/39 過，但原片慢走，遊戲步速 21.3 cm/s 只有 Jog（140.4）的 15%，不過 |

第二批（B 11-23 同意 walk 第 2 次，再不過記已知限制、move 留 Jog）：

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 10:40 | Fh_KashinKoji_WalkG2（慢跑由右往左） | 6 | 逐格 42/42 過，但接近原地高抬腿跑，遊戲步速 44.1 cm/s 只有 Jog 的 31%，不過；walk 兩次用完，記已知限制，move 留 Jog |

結果：idle、idle_2、idle_3、cast、attack×3、critical×3 交付（綁定 bba77f44，omfue 853d27c4）；walk 兩次步幅不夠，記已知限制，move 留 Jog。

### 阿市動作組第一批（術士，無武器，只判身體，上限 12 次，用了 12 次）

參考圖：遊戲 FBX 在 Blender 渲染（`target/flowhmr/land/jmgrok/oichi/pose_caster.py`），正側面朝右、雙手腹前、手掌塗紅右藍左。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 09:33 | Fh_Oichi_Idle6Q（試拍） | 6 | 外觀照參考圖；41/41，交付 idle_2 |
| 2 | 09:34 | Fh_Oichi_IdleQ | 6 | 原地踏步走路，不能當 idle |
| 3 | 09:35 | Fh_Oichi_Idle10Q | 10 | 81/81，交付 idle_3 |
| 4 | 09:35 | Fh_Oichi_CastQ | 6 | 19/21，第 42、45 格左前臂不符（左手藏到身後） |
| 5 | 09:36 | Fh_Oichi_IdleQ2（IdleQ 重拍） | 6 | 還是走路，停拍 |
| 6 | 09:47 | Fh_Oichi_CastQ2（CastQ 重拍） | 6 | 檢查器過，但原片轉身背對畫面右方、遊戲也跟著轉；施法背對目標，不用 |
| 7 | 09:59 | Fh_Oichi_AttackQ | 6 | 12/13，交付 attack |
| 8 | 09:59 | Fh_Oichi_Attack2Q | 6 | 6/13，身體不符 |
| 9 | 10:00 | Fh_Oichi_Attack3Q | 6 | 11/13，交付 attack_3 |
| 10 | 10:01 | Fh_Oichi_CriticalQ | 6 | 18/21，第 6、9 格連續不符 |
| 11 | 10:02 | Fh_Oichi_Critical2Q | 6 | 12/21，轉正面，身體不符 |
| 12 | 10:03 | Fh_Oichi_Critical3Q | 6 | 7/21，轉身背對，身體不符 |

結果：idle_2、idle_3、attack、attack_3 交付。4 秒 idle 兩次都拍成走路、cast 兩次都不能用，記已知限制，維持舊片。爆擊 3 支、Attack2Q 沒過，每招還剩 1 次可重拍（下一批）。

### 阿松動作組第一批（術士，無武器，只判身體，上限 12 次，用了 10 次）

參考圖：遊戲 FBX 在 Blender 渲染（`target/flowhmr/land/jmgrok/omatsu/pose_caster.py`，同阿市），正側面朝右、雙手垂在腹前、手掌塗紅右藍左。提示詞照阿市那批改人物描述，另加「全程雙膝伸直站好，不蹲」（舊片全是兩膝外開的深蹲，styles.STAND）。頸頭前屈照阿市的做法逐片設 SPINE_LEAN。

| # | 時間 | 片名 | 秒數設定 | 結果 |
|---|---|---|---|---|
| 1 | 13:27 | Fh_Omatsu_Idle6Q（試拍） | 6 | 外觀照參考圖、站直；41/41 |
| 2 | 13:28 | Fh_Omatsu_Idle10Q | 10 | 81/81 |
| 3 | 13:29 | Fh_Omatsu_IdleQ | 6 | 站定沒走路；4 秒循環 42/42 |
| 4 | 13:29 | Fh_Omatsu_CastQ | 6 | 18/21（第 21、33、39 格不連續），過 |
| 5 | 13:30 | Fh_Omatsu_AttackQ | 6 | 7/13，第 24～36 格連續身體不符 |
| 6 | 13:31 | Fh_Omatsu_Attack2Q | 6 | 11/13，第 9、12 格連續不符；命中格出手偏 76.9° |
| 7 | 13:32 | Fh_Omatsu_Attack3Q | 6 | 13/13，命中格 6.3°，過 |
| 8 | 13:33 | Fh_Omatsu_CriticalQ | 6 | 13/21，第 39～57 格連續不符；出手偏 121° |
| 9 | 13:33 | Fh_Omatsu_Critical2Q | 6 | 18/21，第 36～42 格連續不符 |
| 10 | 13:34 | Fh_Omatsu_Critical3Q | 6 | 19/21；出手偏 28.2°，加 face-turn −28 後 0.2°，過 |
| 11 | 14:57 | Fh_Omatsu_AttackQ2（AttackQ 重拍） | 6 | 10/13，第 15～21 格連續不符；出手偏 19.9° |
| 12 | 14:58 | Fh_Omatsu_Critical2Q2（Critical2Q 重拍） | 6 | 17/21，第 33、36 格連續不符 |

結果：idle（IdleQ）、idle_2（Idle6Q）、idle_3（Idle10Q）、cast（CastQ）、attack_3（Attack3Q）、critical_3（Critical3Q，styles STRIKE_TURN_TRIM −28）交付。attack、attack_2、critical、critical_2 兩次都沒過，維持舊片（站姿合成），記已知限制。AttackQ、Critical2Q 已拍滿 2 次；Attack2Q、CriticalQ 各剩 1 次可重拍（下一批）。

### 阿市動作組第二批（idle、cast 重拍，提示詞照阿松成功的寫法，上限 12 次，用了 4 次）

巡檢 11-23：先補 idle 和 cast。第一批 IdleQ 兩次都拍成原地走路、CastQ 左手藏到身後、CastQ2 背對目標；這批照阿松 IdleQ、CastQ 的提示詞改寫（腳底全程貼地、左手全程在身體前方、絕對不轉身），提示詞在 `target/flowhmr/land/jmgrok/oichi2/`。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 18:58 | Fh_Oichi_IdleQ3 | 6 | 40/40，過（抖動 0.16） |
| 2 | 18:59 | Fh_Oichi_IdleQ4 | 6 | 40/40，過（抖動 0.07、循環接縫 0.06），選用 |
| 3 | 18:59 | Fh_Oichi_CastQ3 | 6 | 原片推出在 2.0～3.0 秒、3.5 秒收手，超過 2 秒；取原片 0.5～3.5 秒以 1.5 倍速壓成 2 秒，20/21（第 6 格），過，選用 |
| 4 | 19:00 | Fh_Oichi_CastQ4 | 6 | 18/21，第 18、21、24 格連續不符 |

結果：idle（IdleQ4，髖部約 0°，和 idle_2、idle_3 一致）、cast（CastQ3，1.5 倍速）交付。Grok 的施法常比提示詞寫的時間慢，2 秒內做不完時可取完整一招再加速壓回 2 秒。

### 阿市動作組第三批（攻擊、爆擊第二次重拍，巡檢「每支最多試 2 次」，上限 12 次，用了 4 次）

提示詞照阿松成功的寫法加「全程雙膝伸直站好，不蹲、不跨大步」；CriticalQ 拿掉「身體微微後仰」「膝蓋微彎」，Attack2Q 左手改從胸前揮出（不從身後）。起手姿勢用新的 IdleQ4。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 19:26 | Fh_Oichi_Attack2Q2（Attack2Q 重拍） | 6 | 13/13；命中格 25.3° 但出手距離 18.1 cm 未達 20 cm 不判，過，交付 attack_2 |
| 2 | 19:26 | Fh_Oichi_CriticalQ2（CriticalQ 重拍） | 6 | 21/21，命中格 1.0°，過，交付 critical |
| 3 | 19:27 | Fh_Oichi_Critical2Q2（Critical2Q 重拍） | 6 | 18/21，第 21、24、30 格不符 |
| 4 | 19:28 | Fh_Oichi_Critical3Q2（Critical3Q 重拍） | 6 | 13/21，8 格不符 |

結果：attack_2、critical 交付；critical_2、critical_3 兩次都沒過，記為已知限制、維持舊片。

### 阿市 walk（跑步機試拍，巡檢「walk 還沒有過的，寫下卡在哪裡再試一位英雄」，最多 2 次，用了 2 次）

之前的 walk 都卡在 Grok 跟拍（走過畫面）或步速不夠（原地跑只有 Jog 15～31%）。這次改拍「在跑步機上走」：人留在畫面中央、鏡頭固定，但腳著地後被履帶帶往後滑，步幅正常。步速照遊戲的算法（著地腳的滑動距離）由 diag 骨架計算，用果心兩支校正過。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 20:05 | Fh_Oichi_WalkT（跑步機快走） | 6 | 40/41、接縫 1.09°，前臂抖動 3.27°（上限 3°）；步速 71.6 cm/s，Jog 的 51%，不過 |
| 2 | 20:06 | Fh_Oichi_JogT（跑步機慢跑） | 6 | 36/41；Grok 拍成小碎步，步速 62.6 cm/s（45%），不過 |

結果：walk 兩次用完，記已知限制，move 留 Jog。跑步機解決了跟拍和接縫，只差步速；下一位英雄改試「跑步機上大步跑、每秒約 2.5 步」（細節在共用筆記 B-walk-loop-blockers.md）。

### 仙石、大谷動作組（idle、idle_2、idle_3、cast，巡檢「先補 idle、cast」，上限 12 次，用了 11 次）

參考圖用 pose_caster（雙手在腹前、正側面）。提示詞照阿市成功的寫法。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 20:20 | Fh_SengokuHidehisa_IdleQ | 6 | 33/42；第 48～72 格右手高度判不符，原片、三維追蹤、遊戲畫面都顯示手沒動（2D 偵測在兩手並排時認錯），加頸頭前屈補償後玉子同意，人工放行交付 |
| 2 | 20:21 | Fh_SengokuHidehisa_Idle6Q | 6 | 37/41；左手高度不符，格子分散，不適用放行 |
| 3 | 20:22 | Fh_SengokuHidehisa_Idle10Q | 10 | 72/81；原片雙手舉過頭（約 1.3 身高比），遊戲舉不到，不過 |
| 4 | 20:22 | Fh_SengokuHidehisa_CastQ | 6 | 出拳在 2.2 秒後；取出拳段加速 1.75／1.5／1.0 倍都在出拳段不過（左手高度、抖動 9～20°） |
| 5 | 20:23 | Fh_OtaniYoshitsugu_IdleQ | 6 | 41/41，過 |
| 6 | 20:24 | Fh_OtaniYoshitsugu_Idle6Q | 6 | 41/41，過 |
| 7 | 20:25 | Fh_OtaniYoshitsugu_Idle10Q | 10 | 81/81，過 |
| 8 | 20:25 | Fh_OtaniYoshitsugu_CastQ | 6 | 原片第 5～125 格加速 2 倍成 2 秒，檢查 20/21，但玉子看並排影片不同意：原片轉成面向鏡頭、雙手舉在臉兩側到第 57 格，遊戲在胸口且提早放下（正面對側面，2D 比對看不出高度差），不過 |
| 9 | 21:05 | Fh_SengokuHidehisa_Idle6Q2（Idle6Q 重拍，手不高過胸） | 6 | 26/41，更差 |
| 10 | 21:06 | Fh_SengokuHidehisa_Idle10Q2（Idle10Q 重拍，手不高過胸） | 10 | 71/81，第 30～54 格不符 |
| 11 | 21:11 | Fh_SengokuHidehisa_CastQ2（CastQ 重拍，出拳提早、左手不動） | 6 | 轉成面向鏡頭的 3/4 角度、沒有出拳，不能用 |

結果：大谷 idle、idle_2、idle_3 交付；cast 沒過，維持舊片。仙石 idle 人工放行交付；idle_2、idle_3、cast 兩次都沒過，記為已知限制，維持舊片。仙石的遊戲手部整體比原片低（idle 通過格也差約 0.1 身高比），疑似鎧甲肩甲讓重定向手臂偏短，沒有再查。仙石、大谷五支都加頸頭前屈補償（styles SPINE_LEAN，玉子在並排影片抓到遊戲低頭約 30°）；大谷 idle 三支頭尾互相融入，補償值統一用 IdleQ 的。

### 大谷 walk（跑步機大步跑，巡檢「下一位英雄試跑步機大步跑、每秒約 2.5 步」，最多 2 次，用了 2 次）

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 22:13 | Fh_OtaniYoshitsugu_RunT（跑步機大步跑） | 6 | 步速 174 cm/s（Jog 124%，過）；身體 32/40，連續不符第 33～36、114～117 格；接縫跳 7.4 cm，不過 |
| 2 | 22:19 | Fh_OtaniYoshitsugu_RunT2（頭尾同姿勢、兩手不被擋） | 6 | 步速 169 cm/s（121%，過）；身體 24/41，不過 |

結果：第一次步速過關，但兩次身體檢查都沒過，記為已知限制，move 留 Jog。抖動改用跑步片標準（weapon-in-mocap.md），兩次都過。細節在共用筆記 B-walk-loop-blockers.md。

### 攻擊槽補拍（巡檢 11-23 晚「攻擊槽優先，照阿市過關寫法，每支最多 2 次」，用了 10 次）

提示詞照阿市 AttackQ／Attack2Q／Attack3Q 與阿松 Attack3Q 的寫法，加「全程雙膝伸直」，參考圖用各自的 IdleQ 站姿；大谷第 2 次加「袖口綁緊、捲到手肘」。雙掌推的片用雙手中點對準（face-strike both）。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 22:29 | Fh_SengokuHidehisa_AttackQ（右直拳） | 6 | 13/13；拳在 0.30～0.43 秒伸直，玉子指出偏早，命中改 0.35／0.42、在 0.42 秒對準（偏 1.0°），交付 attack |
| 2 | 22:30 | Fh_SengokuHidehisa_Attack2Q（左拳橫揮） | 6 | 12/13，命中 −5.7°，交付 attack_2 |
| 3 | 22:31 | Fh_SengokuHidehisa_Attack3Q（雙掌猛推） | 6 | 13/13；右手對準偏 40°，改雙手中點後 0.3°，交付 attack_3 |
| 4 | 22:32 | Fh_OtaniYoshitsugu_AttackQ（右推掌） | 6 | 10/13，第 33～36 格連續不符 |
| 5 | 22:32 | Fh_OtaniYoshitsugu_Attack2Q（左手橫揮） | 6 | 6/13，第 18～36 格不符 |
| 6 | 22:33 | Fh_OtaniYoshitsugu_Attack3Q（雙手前推） | 6 | 10/13，第 15～18 格不符 |
| 7 | 22:34 | Fh_Oichi_Attack3Q2（Attack3Q 最後 1 次） | 6 | 12/13；雙手中點對準後出手偏 47°，再整體轉 −47° 才過，但玉子看身體朝鏡頭轉約 40°、不像正對著推，不交付 |
| 8 | 22:58 | Fh_OtaniYoshitsugu_AttackQ2（袖口綁緊） | 6 | 12/13，命中 6.0°，玉子同意，交付 attack（預備動作比原片小） |
| 9 | 22:58 | Fh_OtaniYoshitsugu_Attack2Q2（袖口綁緊） | 6 | 轉成面向鏡頭、蹲下，不能用 |
| 10 | 22:59 | Fh_OtaniYoshitsugu_Attack3Q2（袖口綁緊） | 6 | 10/13，第 6～9 格不符，命中偏 38°，不過 |

結果：仙石三槽、大谷 attack 交付；阿市 attack_3、大谷 attack_2／attack_3 兩次用完，記已知限制，維持舊片。

### walk 換英雄與伊達 (b) 重拍（巡檢 11-23 深夜，用了 6 次）

walk 用大谷那套「跑步機大步跑」提示詞；伊達技能槽改原地正側面、手臂完全伸直、槍口洋紅段加大（gun_critical_3 依巡檢暫不拍，實機不播暴擊）。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 23:24 | Fh_SengokuHidehisa_RunT（跑步機大步跑） | 6 | 步速 210 cm/s（Jog 150%），抖動過；身體最好 33/42，片尾右臂不符，不過 |
| 2 | 23:32 | Fh_DateMasamune_GunDashG6（急停射擊，跨一步） | 6 | 22/31，第 3、12～18 格失敗：整片遊戲槍比原片低約 15°，相機推算高度貼下限 0.45 |
| 3 | 23:33 | Fh_DateMasamune_GunTanegashimaG6（亮槍） | 6 | 13/19，舉槍經過臉旁直立段失敗（最大 71°） |
| 4 | 23:41 | Fh_Oichi_RunT（跑步機大步跑，和服下擺撩起） | 6 | 步速 133 cm/s（95%）；身體 24/42（大袖遮前臂）、接縫右前臂一格轉 19°，不過 |
| 5 | 23:47 | Fh_DateMasamune_GunDashG7（站定前傾開槍） | 6 | 16/16 沒有失敗格，但只在部分視角通過 10 格；夾角差 15～17°，不符小夾角放行第 3 條，不過 |
| 6 | 23:48 | Fh_DateMasamune_GunTanegashimaG7（水平舉槍） | 6 | 11/13 沒有失敗格，只在部分視角通過 8 格，未判 2 格；立體差多數 > 10°，不過 |

結果：walk 四位英雄步速都過（95～150%），身體都卡在手臂，記已知限制、move 留 Jog、這輪停（細節與可行拍法在共用筆記 B-walk-loop-blockers.md）。伊達火焰突進、種子島兩次用完，記已知限制，仍借雜賀片。

### 大谷 cast 重拍（巡檢 11-23 深夜「cast 每支最多 2 次」，用了 1 次）

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 00:05 | Fh_OtaniYoshitsugu_CastQ2（CastQ 重拍，結印後雙掌推出、正側面） | 6 | 13/21，第 21～42 格連續不符（推出段），不過 |

結果：大谷 cast 兩次（CastQ、CastQ2）都沒過，仙石 cast 也已兩次（CastQ、CastQ2），兩位 cast 次數用完，記已知限制、維持舊片。

### 佐佐木 attack_2 重拍（巡檢 11-24 00:04「照阿市過關寫法、拍 1 次，不過記已知限制」，用了 1 次）

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 00:14 | Fh_SasakiKojiro_Attack2Q（由右上往前下斜劈；參考圖沿用 Attack2M，提示詞照阿市／阿松加雙膝伸直、手腕不翻轉） | 6 | 9/13，第 24 格失敗（差 41.5°），第 9、12、21、24 格身體不符，不過 |

結果：Grok 實際拍成弓步、刀先高舉過頭約 1 秒再劈下，停在木人樁高度沒收回架式。相機審查 CHECK（pitch −20.7°）改限制相機追蹤 174/181 格。第一輪 retarget 只追到 9 格，是因為 retarget 固定讀共用顏色檔、看不到私人條目（B 補 prop_colors 與 CAM_CONSTRAINED 後重跑）。佐佐木 attack_2 兩次（Attack2M、Attack2Q）都沒過，記已知限制、維持舊片 Fh_SasakiKojiro_Attack2。私人資料夾 `target/flowhmr/land/jmgrok/sasaki_q/`、`runs/Fh_SasakiKojiro_Attack2Q/`，影片 未過驗收/佐佐木小次郎_Attack2Q.mp4。critical 剩 1 次，等伺服器暴擊旗標定案後再用。服部 attack_3 已拍 3 次超過上限，不再拍（草稿存在協調者筆記 hattori-attack3-draft.md）。

### 德川家康動作組第一批（B 轉達巡檢 11-24 派工：先 idle、cast，每槽最多 2 次，暴擊跳過，用了 5 次）

武器：weapon_katana 右手單手，動補長度 0.41、grip −0.27，和佐佐木相同，模型可用。參考圖用 Blender 渲染遊戲 FBX，照遊戲握法掛德川保留刀柄的刀（weapon_katana_tokugawa_ieyasu，動補長度比例），刀身塗綠、刀尖洋紅、手套右紅左藍（`target/flowhmr/land/jmgrok/tokugawa/pose_tokugawa.py`，由服部 v4 改寫；指令在同資料夾 ref.cmd.txt）。提示詞照阿市／阿松過關寫法（寫實 3D 動畫、雙膝伸直、時間分段）。私人資料夾 `target/flowhmr/land/jmgrok/tokugawa/`、`runs/Fh_TokugawaIeyasu_*`。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 01:13 | Fh_TokugawaIeyasu_IdleT（4 秒循環） | 6 | 武器 40/40，但第 54～114 格右前臂不符：參考圖要遊戲手腕彎 63°，遊戲卡 70° 上限把拳頭抬到胸口；AIM_ARM split50＋SMOOTH 2 試過更差（38/40，2 格失敗），不過 |
| 2 | 11-24 01:26 | Fh_TokugawaIeyasu_IdleT2（重拍：前臂往外下、手腕只需彎 37°） | 6 | 相機審查 CHECK（pitch 25.7°、height 1.44，Grok 開頭推近），加 CAM_CONSTRAINED 重追；42/42、最大 2.4°，過 |
| 3 | 11-24 01:34 | Fh_TokugawaIeyasu_CastT（右手刀不動、左手 0.3～0.6 秒推掌） | 6 | 取擷取第 48～108 格、起手融入 IdleT2，推到底在 0.6 秒；21/21、最大 3.9°，過 |
| 4 | 11-24 01:43 | Fh_TokugawaIeyasu_AttackT（右手直刺） | 6 | 武器 13/13，但 Grok 先舉刀過頭、收招轉成正面：第 24～30 格身體不符、命中格方向 −20.7°，不過 |
| 5 | 11-24 01:49 | Fh_TokugawaIeyasu_AttackT2（重拍：刀不舉過肩、收招保持側面） | 6 | 13/13、最大 5.9°，過；face-strike 整支偏轉 +63°（同服部 J8G），從 idle 切進時身體一次轉約 60°，玉子判可接受、記已知差異，待錄實機普攻看切換 |

結果：idle、cast、attack 交付（綁定 d1e4f7a6、0e32897b，玉子 land；omfue 339fda2e；lhcmp 三支最大 0.008 cm／0.03°；HBFF 快照 target/ue-run/68ff81389894f0b8 兩項 Success；影片 target/驗收影片/武器動補/德川家康_{IdleT2,CastT,AttackT2}.mp4；impact 0.45、contact 0.65 對 bake 後 0.60～0.70 秒刀身水平）。add-to-game 要先把私人 retarget json 複製到共用 `target/flowhmr/retargeted/`，否則不帶 weapon aim（第一次匯入就漏了，重跑補上）。idle_2、idle_3、attack_2、attack_3 待拍；暴擊槽等巡檢恢復。

### 德川家康動作組第二批（idle_2、idle_3、attack_2、attack_3，B 11-24「idle 過了可直接接著拍」，用了 4 次）

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 02:18 | Fh_TokugawaIeyasu_Idle6T（idle_2：刀手固定，頭看一眼、深呼吸） | 6 | 頭尾 30 格融入 IdleT2 不判；40/41、最大 7.5°，玉子同意，過 |
| 2 | 11-24 02:19 | Fh_TokugawaIeyasu_Idle10T（idle_3：只動頭和呼吸） | 10 | 相機審查 CHECK（pitch 26.6°）加 CAM_CONSTRAINED；71/81，未確認 10 格都是原片抓不到刀線、目視一致，玉子同意，過 |
| 3 | 11-24 02:20 | Fh_TokugawaIeyasu_Attack2T（attack_2：往前下斜劈） | 6 | Grok 仍舉刀過頭；自動出刀格抓到舉刀（44.5），--retime-key 62 後 12/13、未確認 3 格，但整支偏轉 +86°、從 idle 切進轉約 90°，玉子不同意 |
| 4 | 11-24 02:21 | Fh_TokugawaIeyasu_Attack3T（attack_3：由下往前上撩） | 6 | 相機審查 CONSTRAIN 加 CAM_CONSTRAINED；13/13、未確認 1 格，偏轉 +47°（切進轉約 40°），玉子同意，過；刀扛肩時可能穿過頭盔下緣（放大圖 tokugawa/deliver/a3t_helmet_f27_36.jpg），記已知差異 |

結果：idle_2、idle_3、attack_3 交付（綁定 91a5d616，玉子 land；omfue 7cd3f7a5；lhcmp 三支最大 0.007 cm／0.028°；HBFF 快照 target/ue-run/5e28fb0861d7fa54，HeroBodyFacesFront、NativeHeroEquipment、AttackClipVariants 都 Success；影片 target/驗收影片/武器動補/德川家康_{Idle6T,Idle10T,Attack3T}.mp4）。attack_2 只拍了 Attack2T 1 次（還剩 1 次），玉子判偏轉過大不同意，目前沒綁（不播）。暴擊槽跳過。

德川各槽總表（11-24）：

| 槽 | 用掉次數（上限 2） | 結果 |
|---|---|---|
| idle | 2（IdleT、IdleT2） | IdleT2 交付 |
| idle_2 | 1（Idle6T） | 交付 |
| idle_3 | 1（Idle10T） | 交付 |
| cast | 1（CastT） | 交付 |
| attack | 2（AttackT、AttackT2） | AttackT2 交付（切進轉約 60°） |
| attack_2 | 2（Attack2T、Attack2T2） | Attack2T2 交付（切進轉約 43°，和 Attack3T 同為上撩） |
| attack_3 | 1（Attack3T） | 交付（切進轉約 40°，刀扛肩可能穿頭盔） |
| critical、critical_2、critical_3 | 0 | 目前綁素材庫片；巡檢 11-24 恢復暴擊排程，排在 idle、cast、attack 之後拍 |
| walk | 0 | 這輪不拍（巡檢 walk 停），move 仍是 Jog_Fwd_Loop |

德川 attack_2 第 2 次（玉子 11-24 同意再拍 1 次）：

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 02:57 | Fh_TokugawaIeyasu_Attack2T2（attack_2 重拍：刀不舉過肩、腰胸高度橫揮） | 6 | 相機審查 CONSTRAIN 加 CAM_CONSTRAINED；13/13，最大差 8.1°；偏轉 +41°（從 idle 切進轉約 43°），玉子同意，過 |

結果：attack_2 交付（綁定 9608ac2e，玉子 land；omfue 85744ebc；lhcmp 37/37 格最大 0.007 cm／0.027°；HBFF 快照 target/ue-run/b2284720850e075b，HeroBodyFacesFront、NativeHeroEquipment、AttackClipVariants 都 Success，attack_2 取樣 72 筆；影片 target/驗收影片/武器動補/德川家康_Attack2T2.mp4）。Grok 實際揮成由下往上的斜撩，和 Attack3T 看起來相近，記已知差異。

### 山縣昌景動作組（B 11-24「先試 idle 1 支，過了再拍其他槽；每槽最多 2 次」）

參考圖鎧甲改灰色，避開紅手套色帶（檢查器固定把 H≤8／≥172 當紅手套）；遊戲模型不變，提示詞加「鎧甲全程維持參考圖的灰色」。提示詞由德川過關的同槽片改人物。私人資料夾 `target/flowhmr/land/jmgrok/yamagata/`、`runs/Fh_YamagataMasakage_*`。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 03:01 | Fh_YamagataMasakage_IdleT（idle） | 6 | 相機 OK；40/40、最大 3.8°，玉子同意，過 |
| 2 | 11-24 03:07 | Fh_YamagataMasakage_CastT（cast：左手推掌） | 6 | 相機 CHECK 加 CAM_CONSTRAINED；原片推完撐很久，取第 12～155 格 2 倍速，推掌 0.3～0.55 秒；25/25、最大 6.7°，玉子同意，過 |
| 3 | 11-24 03:15 | Fh_YamagataMasakage_Idle6T（idle_2） | 6 | 開頭鏡頭推近，相機 CONSTRAIN 加 CAM_CONSTRAINED（內插 slerp 105、held 53）；41/41、未確認 3 格（102、108、111），玉子目視放行 |
| 4 | 11-24 03:28 | Fh_YamagataMasakage_Idle10T（idle_3） | 10 | 相機 CHECK 加 CAM_CONSTRAINED；81/81、最大 4.5°，玉子同意，過 |
| 5 | 11-24 03:29 | Fh_YamagataMasakage_AttackT（attack：直刺） | 6 | Grok 跨弓步、刀先轉一圈舉到臉前才刺；自動出刀格抓到停住段（91.5）偏轉 +120°，--retime-key 36 後偏轉 +76°、11/13（第 6 格差 42.4°），不過 |
| 6 | 11-24 03:38 | Fh_YamagataMasakage_AttackT2（attack 重拍：雙腳並站、開頭不轉刀不舉刀） | 6 | 雙腳並站，但刀從腰後往前撈到腰高平舉就停住；相機 CHECK 加 CAM_CONSTRAINED；自動出刀格抓到 0.5，--retime-key 22＋--face-ramp 0.4 後切進只轉 15°、12/13，第 6 格身體不符；玉子判看不出是攻擊，不過 |
| 7 | 11-24 03:48 | Fh_YamagataMasakage_Attack2T（attack_2：照德川 Attack2T2 橫揮） | 6 | 刀先拉到身後再往前上揮、停到第 84 格；--retime-key 51＋--face-ramp 0.4，13/13、最大 7.6°，但第 6、18 格身體不符（身體轉向鏡頭、手臂外張），切進反向 47°、片內髖部轉約 110°，玉子不同意 |
| 8 | 11-24 03:49 | Fh_YamagataMasakage_Attack3T（attack_3：照德川 Attack3T 上撩） | 6 | 刀經頭頂轉到垂直朝上停住、雙腳跨步；10/13、第 3 格不過、身體不符 4 格，自判不過（玉子同意） |
| 9 | 11-24 04:01 | Fh_YamagataMasakage_Attack2T2（attack_2 重拍：不往後拉刀、從腰側上揮） | 6 | 刀揮到約 66° 停住、片尾才收；相機 CHECK 加 CAM_CONSTRAINED；--retime-key 93＋--face-ramp 0.4，切進只轉 16°；舊檢查器 9/13（前段存疑 4 格），玉子不放行；B 的武器檢查器扣回漸進轉角（1dce2404）後 13/13、身體全合格，玉子重判同意；contact 0.65 時偏 18.5°、伸手 19.2 cm 貼門檻，改用 contact 0.6（偏 14.4°） |
| 10 | 11-24 04:02 | Fh_YamagataMasakage_Attack3T2（attack_3 重拍：肩旁往前下斜劈） | 6 | Grok 把刀舉到頭頂、刀尖朝後停約 1.2 秒才劈；相機 CONSTRAIN；刀過頭，自判不過、未跑第二段 |
| 11 | 11-24 04:04 | Fh_YamagataMasakage_CriticalT（critical：腰側蓄力後全力前斬） | 6 | 相機 OK；蓄力時原片身體轉成 3/4 面向鏡頭；--retime-key 82＋--face-ramp 0.4，16/21、前段身體不符 6 格，自判不過（玉子同意） |
| 12 | 11-24 04:12 | Fh_YamagataMasakage_CriticalT2（critical 重拍：蓄力全程正側面、刀在腰側前方） | 6 | 相機 OK；--retime-key 67（目視原片 24fps 第 54 格手臂伸直）；開 --face-ramp 0.4 為 14/21（前段投影偏差），不開 face-ramp（整支 +71°）21/21、最大 6.0°；contact 1.1 秒偏 12.1°；切進轉約 49°，玉子同意，過 |
| 13 | 11-24 05:18 | Fh_YamagataMasakage_Critical2T（critical_2：上撩） | 6 | 一開始就跨大弓步，蓄力時刀拉到身後；自判不過，未跑第二段 |
| 14 | 11-24 05:19 | Fh_YamagataMasakage_Critical3T（critical_3：下劈） | 6 | 刀舉過頭、停在頭頂上方很久才劈；自判不過，未跑第二段 |
| 15 | 11-24 05:21 | Fh_YamagataMasakage_Critical2T2（critical_2 重拍：照 CriticalT2 腰側蓄力、往前上斜刺） | 6 | 追蹤刀角在第 79～85 格往上翻到 146°，刀舉過頭、停約 1.5 秒才放下，雙腳也跨步；自判不過，未跑第二段 |
| 16 | 11-24 05:22 | Fh_YamagataMasakage_Critical3T2（critical_3 重拍：腰側蓄力、往前下斜斬） | 6 | 刀沒過頭，但蓄力時身體轉成 3/4 面向鏡頭、雙腳跨步；RK=88、不開 face-ramp：20/21（第 33 格不過）、身體不合格 15 格、整支偏轉 +102°；不過 |

結果：idle、cast 交付（綁定 f33b77a7，玉子 land；omfue f861dd55；lhcmp IdleT 120/120、CastT 73/73，最大 0.01 cm／0.04°；HBFF 快照 target/ue-run/34dfa1121367d8c2 三項 Success；影片 target/驗收影片/武器動補/山縣昌景_{IdleT,CastT}.mp4）。critical 交付（綁定 b1db6ad1：critical_impact 0.9、critical_contact 1.1；omfue 2ca77148，OmGenerated 由 B 與本多／果心一起 commit 在 7ed34238、gitlink 557c2fbd；lhcmp 61/61，最大 0.01 cm／0.038°；HBFF 快照 target/ue-run/4221451149e7a97b，HeroBodyFacesFront、NativeHeroEquipment 都 Success，critical 取樣 122 筆都是 CriticalT2；影片 山縣昌景_CriticalT2.mp4）。第一次合跑 HBFF（cdf127abef7ed1d5）因本多 critical_2 的 pole_spacing 沿用舊值 Fail，B 修正（d744eac5）後重跑全過。已知差異：切進轉約 49°、片尾 2.0 秒刀還平舉。attack_3 兩次用完記已知限制。attack_2 交付 Attack2T2（綁定 ed567500：extra attack_2 impact 0.45、contact 0.6；omfue 89838f8b；lhcmp 37/37，最大 0.007 cm／0.029°；HBFF 快照 target/ue-run/b61f9e69d5f3bcc7 三項 Success，attack_2 取樣 74 筆都是 Attack2T2；影片 山縣昌景_Attack2T2.mp4）。山縣最後：idle、idle_2、idle_3、cast、attack_2、critical 交付；attack（維持 Mx_Sword_Inward）、attack_3（不綁）兩次用完記已知限制；critical_2、critical_3 各拍 2 次都不過（上表 13～16），記已知限制，維持素材庫片。idle_2、idle_3 交付（綁定 61f460a7，玉子 land；omfue 7adcdd97；lhcmp Idle6T 181/181、Idle10T 301/301，最大 0.008 cm／0.034°；HBFF 快照 target/ue-run/7b0ecbbdc6bf69a2 三項 Success；影片 target/驗收影片/武器動補/山縣昌景_{Idle6T,Idle10T}.mp4）。attack 兩次用完（AttackT 跨弓步偏轉 +76°；AttackT2 不像攻擊），維持 Mx_Sword_Inward，記已知限制。attack_2、attack_3 各剩 1 次（Attack2T2：不往後拉刀、從腰側上揮、0.3 秒收；Attack3T2：玉子建議改肩旁往前下斜劈，和上撩分開）。B 新增的 bake --face-ramp 讓切進時先不轉身、前搖再轉正，AttackT2 切進只轉 15°。共用 flowhmr_side_by_side.py 對只用 --speed 的片原片取錯格（first+k 沒乘 source_step），B 在 366d989a 修好；交付影片用修好的共用版產生。

山縣 critical 換 C 版（巡檢 11-24 准，katana2h）：CriticalT2 照近戰 C 重 bake（idle 髖角 −0.7° 起手、0～30 格轉 +50°、峰值 75°/s；face-ramp-from 0，山縣 critical 起手 0 秒；--retime-key 67、start-pose IdleT@58），綁定不變。逐格 21/21、身體 0 格不符、最大 6.4°；add-to-game --deliver 只放 CriticalT2（put back 21、left 0）；omfue 4607449d；lhcmp 61/61，最大 0.009 cm／0.037°；HBFF 快照 target/ue-run/5772370ddba90505 PASS，idle→critical 起手差 +50° → +0°（和伊達借用 Critical3 C 版 omfue 9c267c7a 同一次 build）。玉子放行（前段身體比原片多朝鏡頭約 3/4，是 C 的設計結果）；影片 山縣昌景_CriticalT2.mp4 換新，舊版移到 target/flowhmr/未過驗收/山縣昌景_CriticalT2_舊版A_20261124.mp4。gitlink 由 B 那次 HBFF 一起 bump。

### 德川家康暴擊（巡檢 11-24 05:14：critical、critical_2、critical_3 每槽最多 2 次，用了 6 次）

提示詞照山縣 CriticalT2 過關寫法（腰側蓄力、往前刺或斬、全程正側面、雙腳並站、刀不過頭），只換人物描述。參考圖原本沿用 IdleT2。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 05:27 | Fh_TokugawaIeyasu_CriticalT（critical：腰側蓄力、往前平刺） | 6 | 加 face-strike（轉 +46°）後武器 21/21，但第 30～57 格身體不合格、持刀手臂比原片高 25～34°。B 試過 RAISE_OFF、關手腕分擔、split50 都救不了：原片持刀握角讓遊戲手腕要彎 105～139°（上限 70°），手腕分擔把多的角度轉到肩膀，所以手臂被抬高。不過 |
| 2 | 11-24 05:28 | Fh_TokugawaIeyasu_Critical2T（critical_2：往前上斜刺） | 6 | 相機 CHECK 加 CAM_CONSTRAINED；RK=90、不開 face-ramp，face-strike +34°；21/21、身體全合格；contact 1.1 秒偏 18.3°（超過 16°），用 STRIKE_TURN_TRIM 多轉 −5°（+4° 方向會變大到 22.3°）後偏 13.3°、切進轉 31.5°，玉子同意，過 |
| 3 | 11-24 05:29 | Fh_TokugawaIeyasu_Critical3T（critical_3：往前下斜斬） | 6 | 追蹤刀角在第 100～112 格翻到 77～108°，刀舉過頭；自判不過 |
| 4 | 11-24 05:36 | Fh_TokugawaIeyasu_Critical3T2（critical_3 重拍） | 6 | 自判不過，critical_3 兩次用完記已知限制 |
| 5 | 11-24 05:56 | Fh_TokugawaIeyasu_CriticalT2（critical 重拍：參考圖改成刺出到底的姿勢） | 6 | 參考圖用遊戲握法擺刺出姿勢：前臂往鏡頭斜出 1.6、手腕彎 36°、刀和前臂夾 59°（遊戲握法刀沿指根，刀和前臂一定有夾角，做不到成一直線），雙腳並站。Grok 第 24～47 格（24fps）跨步、第 48 格左右鏡頭推近、刺出停 1.2 秒。處理見下 |
| 6 | 11-24 18:27 | Fh_TokugawaIeyasu_CriticalT3（critical 換動補片，巡檢 11-24 另開名額 1 支最多 2 次，B 排；Critical2T 提示詞只改動作兩段：胸口高度往前下方刺向膝蓋；B 逐字 diff ok，送前、送後比對一致；首格 Critical2T_ref.png） | 6 | 不能用：0.75～1.75 秒刀舉過頭往後上方甩、轉成 3/4 正面；約 2 秒下刺後跨成大弓步並停到片尾，沒收刀。往下的招式 Grok 都先舉刀（同 Critical3T／3T2） |
| 7 | 11-24 18:30 | Fh_TokugawaIeyasu_CriticalT4（同名額第 2 次：Critical2T 提示詞只改動作兩段，腰側往正前方平刺、刀尖停在腰高；B 逐字 diff ok，送前、送後比對一致；首格 Critical2T_ref.png） | 6 | 刀不過頭、全程正側面、雙腳大致並站；但 0.3～0.9 秒鏡頭推近，蓄力（0.5～1.1 秒）和推鏡重疊；1.2～1.3 秒刺出後停在前方約 3 秒，4.5 秒才收刀；刺出時前臂和刀身成一直線（CriticalT 手腕彎過頭的同一種握角）。B 選先私人救片一輪（剪掉 1.3～4.3 秒、--first 27、CAM_CONSTRAINED、C）：武器 11/21、失敗 [6, 9]、身體不合格 9 格、手腕 90°（上限 70°）、命中格偏 −37.1°，不過；照巡檢預定改拍第 3 次橫斬 |
| 8 | 11-24 19:12 | Fh_TokugawaIeyasu_CriticalT5（第 3 次，最後一次：Critical2T 提示詞只改動作兩段，照山縣 CriticalT2 橫斬寫法；B 逐字 diff ok，送前、送後比對一致；首格 Critical2T_ref.png） | 6 | 鏡頭固定、刀不過頭；但 0.5～1.5 秒蓄力時身體轉成 3/4 背對鏡頭（看得到背後家紋）、刀斜橫在身前；1.6～1.8 秒橫斬後雙腳跨開成大馬步，停在前方約 1.1 秒；斬出時前臂和刀身又成一直線（CriticalT／T4 的握角）。目視不過 |

結果（巡檢預定，B 11-24 19:2x 確認）：critical 槽停下，暫時維持 Mx_Sword_Outward，Grok 名額收回、不再加額度。已知限制記在 weapon-in-mocap.md「德川家康 critical 槽」。

**待重拍候選：德川 critical**（三次失敗原因，之後若要重拍先解決握角）
- T3（往下刺）：Grok 先舉刀過頭、轉身、跨弓步。往下的招式都會先舉刀（同 Critical3T／3T2）。
- T4（腰高平刺）：推鏡、刺出後停住約 3 秒；救片後手腕 90°、命中偏 −37°。
- T5（橫斬）：蓄力轉成 3/4 背對、斬出後大馬步。
- 共同問題：刺出或斬出時「前臂和刀身成一直線」的握角。遊戲握法刀和前臂一定有夾角（CriticalT2 參考圖量到 59°），照原片對齊會讓手腕彎過 70° 上限（T4 試跑量到 90°，命中格偏 −37°）。
- 下次方向：換握法描述，或換參考圖，例如用已過關、握角正確的德川片（Critical2T、AttackT2）第一格當參考圖；也可改成不需要伸直手臂的招式。
- 目前遊戲裡 critical（Mx_Sword_Outward）從新 idle 起手差 −61°（HBFF 快照 534537976cc28019），屬已知限制。

結果：critical_2 交付 Critical2T（綁定 5b85c221：extra critical_2 impact 0.9、contact 1.1；styles STRIKE_TURN_TRIM tokugawa_ieyasu={critical_2=-5} 由 B 在 99bd56ec 提交，巡檢同意；omfue 32b0461b；lhcmp 61/61，最大 0.007 cm／0.028°；HBFF 快照 target/ue-run/d49f87ee32f70312 三項 Success，critical_2 取樣 84 筆；影片 target/驗收影片/武器動補/德川家康_Critical2T.mp4）。critical_3 兩次用完記已知限制。critical 兩次用完記已知限制，維持 Mx_Sword_Outward（見下）。

德川 CriticalT2 的處理（玉子 11-24「裁片、修鏡頭救不了就記已知限制」）：
- 原片刺出後靜止停留 2.6～3.6 秒，用 ffmpeg 剪掉，讓收刀落在 2 秒片長內。未剪版留在 `tokugawa/ct2_uncut/`。
- 跨步在第 32～47 格（24fps），bake 用 --first 56（30fps，跨步之後）起算，RK=68。
- 從第 56 格開始：21/21、存疑和未驗證都 0、身體不合格 1 格（第 21 格左前臂，畫面差 0.475，上限 0.45），手腕最大彎 70°（剛好在上限），持刀手臂比原片低 2.7～5.9°。contact 0.87 秒偏 12.0°、1.1 秒偏 −0.2°；切進轉 41～42°。
- 從第 40 格開始：20/21、第 0 格未驗證、身體不合格 1 格，但片頭帶到跨步。
- 結論（玉子 11-24）：不採用，critical 記已知限制，維持 Mx_Sword_Outward。量烘焙後腳踝：片段第 0～9 格左腳抬起約 8 cm、位移 14 cm，右腳位移 13 cm，兩腳前後拉開到 26 cm，遊戲裡看得出跨步；左腳到第 24 格（原片約第 66 格）才並站，出刀在第 68 格，原片是邊收腳邊刺，再往後裁就沒有蓄力。CAM_CONSTRAINED 撤回；CriticalT2 片子與並排影片不進交付區。

### 前田利家動作組（B 轉達巡檢 11-24：長槍組接手前田，先 idle、cast，每批先試 1 支，每槽最多 2 次；Grok 由 B 協調，每支送前等 B ok）

參考圖用真田窄握距的同一組參數換成利家本人模型（`target/flowhmr/land/spear-recheck/reshoot/pose_spear_sanada.py`，參數見 `jmgrok/toshiie/*_ref.cmd.txt`）：weapon_jumonji length 1.22、grip −0.35，左手需伸 0.275、臂長 0.277，兩手都搆得到。提示詞照真田 Y3、德川 IdleT 寫法。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 06:21 | Fh_MaedaToshiie_IdleM（idle：持槍戰鬥架式） | 6 | 外觀、十文字槍顏色與握距照參考圖，全程正側面；2.5～4.5 秒膝蓋微沉、後腳跟略動，最後一格回到起始姿勢。交付（見下）|
| 2 | 11-24 06:45 | Fh_MaedaToshiie_Idle6M（idle_2：轉頭瞪一眼、挺胸深呼吸） | 6 | 外觀、槍、握距照參考圖，全程正側面，腳不動，手和槍固定。交付（見下）|
| 3 | 11-24 06:55 | Fh_MaedaToshiie_Idle10M（idle_3：抬頭看遠方、深呼吸、低頭再抬下巴） | 10 | 外觀、槍、握距照參考圖，全程正側面，腳、手和槍不動，只有頭在轉。交付（見下）|
| 4 | 11-24 07:05 | Fh_MaedaToshiie_CastM（cast：衝擊槍，槍頭壓低再往前上挑） | 6 | 不能用：蓄力拖到約 1.6 秒，約 2 秒挑槍時人轉成正面朝鏡頭、雙腳跨開成馬步，之後一直正面。第 2 次 CastM2 改成 1.2 秒內做完、雙腳不動、只動手臂和槍，並強調不轉正面 |
| 5 | 11-24 07:25 | Fh_MaedaToshiie_CastM2（cast 重拍：1.2 秒內、雙腳不動、強調正側面） | 6 | 不能用：約 0.4 秒轉成 3/4 正面；2.2～2.8 秒把槍舉過頭轉一圈、槍尖朝後；結尾單手伸直、3/4 正面。cast 兩次用完，記已知限制，維持 Mx_Throw_Short |

結果：idle、idle_2、idle_3 交付（綁定 63dffa25，玉子 land；omfue 451b2846 片段、bce9f5d5 codegen；主 repo 98268c6d；live 逐格 IdleM 42/42、Idle6M 41/41、Idle10M 81/81，身體 0 格不符、人工確認 0 格；IdleM 迴圈接縫刃面 2.40°（styles SMOOTH_PASSES=3，B 9cf08783，巡檢同意）；REACH_ON、LEFT_WRIST_FIT 三支（9cf08783，玉子放行）；lhcmp 124/124、181/181、301/301，最大 0.009 cm／0.044°；HBFF 快照 target/ue-run/58adec3c235746ca，HeroBodyFacesFront、NativeHeroEquipment 都 Success，idle／idle_2／idle_3 取樣 248／362／602 筆都是新片）。已知差異：左手腕在上限（彎 70°、扭 90°）：參考圖窄握距（兩拳 11～13 cm）造成，換英雄、開關修正都一樣，玉子看左手放大格後接受；往後攻擊、暴擊參考圖改中等握距（約 1.3 肩寬）。cast 兩次都轉成正面（挑槍動作），記已知限制，維持 Mx_Throw_Short。idle 槽剩 1 次沒用。

## 2026-11-24 稻姬弓組（巡檢派工，玉子；每槽最多 2 次，Grok 由 B 逐支放行）

參考圖：遊戲 inahime.fbx 在 Blender 擺姿勢（`target/flowhmr/land/inahime/pose_bow.py`）。weapon_yumi 照 weapons 表：length 1.25、grip −0.05，弦在 mesh +Z、朝身體；弓身鮮綠、兩梢洋紅、弦白；手套藍左紅右。私人輸出在 `target/flowhmr/land/inahime/`。

| # | 時間 | 片名 | 參考圖 | 秒數 | 結果 |
|---|---|---|---|---|---|
| 1 | 06:24 | Fh_Inahime_IdleB（idle 第 1 次） | 面朝左持弓待機 | 6 | Grok 自己搭箭拉弓射了兩次（第 12～40、96～110 格），不能當 idle；外觀、弓長、鏡頭都照參考圖。留作 attack 候選，但箭也是綠桿洋紅頭，和弓同色 |
| 2 | 06:31 | Fh_Inahime_IdleB2（idle 第 2 次，最後一次） | 同上；提示詞明寫沒有箭、不拉弦 | 6 | 真正的待機，追蹤 173/181（限制相機）。檢查不過：遊戲畫面看到 3/4 背面、左手把弓舉到臉前，B 查證是工具問題（朝向換算、武器瞄準把手臂抬高），修好後重跑，不重拍 |
| 3 | 06:52 | Fh_Inahime_CastB（cast 第 1 次） | 面朝右持弓（B 建議改走玉子 Idle 的方向） | 6 | 結印約 1.5 秒後兩手前指，第 96 格起又自己拉弓；取原片第 40～90 格（30fps 50～112）。追蹤 181/181、相機 OK，但檢查 7/21，遊戲畫面一樣從後方看，和 IdleB2 同一個工具問題 |

稻姬其他槽暫停，等 B 修好工具後重跑 IdleB2、CastB 驗證。

## 2026-11-24 濃姬雙槍（巡檢派工，火槍組；每槽最多 2 次，Grok 由 B 逐支放行）

提示詞在 `target/flowhmr/land/nohime-set/`。右手紅手套握綠身洋紅口的槍，左手藍手套握橘身青口的槍；片名列 `OFFHAND`，副手顏色用 `<片名>#l`。

| # | 時間 | 片名 | 參考圖 | 秒數 | 結果 |
|---|---|---|---|---|---|
| 1 | 07:05 | Fh_Nohime_IdleN（idle 第 1 次） | 無，由 Grok 生首幀 | 6 | 736×400、145 格。人物正面站，不是 3/4 側面；手套戴反（右藍左紅），槍口全程朝鏡頭。只用來端到端測試副手通道：追蹤兩手各 181/181，副手綠槍多數格差 0～4°；主手橘槍檢查器 30 格找不到原片線。不交付 |
| 2 | 07:26 | 首幀改圖 ref_v1_edit1.png（首幀改圖，不計槽次數；巡檢放行，每位英雄最多 2 次） | ref_v1.png（遊戲 nohime.fbx 在 Blender 擺姿勢，pose_pistols.py） | — | 和服換成灰色短袖練功服、長褲；兩前臂、紅右藍左手套完整露出，綠、黃兩槍與洋紅口、姿勢、相機照原圖。1152×864。濃姬各槽共用這張當首幀 |
| 3 | 07:27 | Fh_Nohime_IdleN2（idle 第 2 次，最後一次） | ref_v1_edit1.png | 6 | 640×480、145 格，3/4 側面、手套沒反、兩槍分開。角度主手 39/40、副手 40/40；身體左臂全段不符、抖動大：追蹤把主手槍向整段判反、副手前 61 格判反，B 加槍口方向手標（1ae2a8c8）後副手 PASS、身體 0 格不符；主手改烘焙範圍、B 私人改追蹤後仍不過（第 108 格差 31°、二次差 >3°），巡檢決定記已知限制，濃姬 idle 維持原片 |
| 4 | 09:09 | Fh_Nohime_CastN（cast 第 1 次） | ref_v1_edit1.png | 6 | 轉成正側面雙槍平舉朝畫面左，兩把槍前後疊在一起，主手綠槍和紅手套整段被擋，收尾轉回正面。預期主手量不到，未跑流程 |
| 5 | 09:10 | Fh_Nohime_AttackN（attack 第 1 次） | ref_v1_edit1.png | 6 | 右手綠槍朝畫面左平舉開一槍（原片約第 46 格），左手黃槍垂在腰側，兩槍不重疊。副手角度 13/13 但畫面找不到線；主手 0/13：FlowHMR 手腕投影落在槍口外，追蹤量不到槍身（同 IdleN2），B 改追蹤（5aafd52e，手套中心握點）與檢查器後主手仍差 >10°（FlowHMR 身體朝向多轉約 18°），副手 13/13；巡檢決定濃姬主手記整組已知限制，cast 第 2 次不拍 |

### 前田利家攻擊、暴擊（巡檢 11-24：attack×3、critical×3，每槽最多 2 次，先試 1 支；Grok 每支送前等 B ok）

參考圖改中等握距（`jmgrok/toshiie/Fh_MaedaToshiie_AttackM_ref.cmd.txt`：gap 1.3、g_back 0.10、twist 30，兩拳約 1.3 肩寬，左手需伸 0.233／臂長 0.277），提示詞握距改「約一個前臂長、兩肘微彎」並強調出招正側面。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 07:58 | Fh_MaedaToshiie_AttackM（attack：踏半步水平直刺） | 6 | 不能用：前 2 秒幾乎不動，之後往前走兩步、轉成 3/4 正面，槍只跟著平移、沒有刺擊。第 2 次 AttackM2 改原地出招、雙腳不動、只靠上身前傾和手臂刺、出手提早到 0.3 秒 |
| 2 | 11-24 07:59 | Fh_MaedaToshiie_AttackM2（attack 重拍：原地、雙腳不動、只靠上身和手臂刺） | 6 | 不能用：一開始就大步往前跨、轉成正面，雙手張開到幾乎一整個臂展，槍頭出畫面，結尾仍是正面。attack 兩次用完，記已知限制，維持 Mx_Spear_Thrust |

AttackM2 試動補（不用 Grok）：face-weapon 因原片兩手相距 101 cm 不作用；改 `--face-strike r` 加 face-ramp 0.3 秒（轉 +72°）後，檢查器 13/13、身體不符 2 格不連續；用綠色槍桿重跑檢查，人工確認 0 格。但並排影片前 0.3 秒（第 0～9 格）遊戲裡人朝向鏡頭、槍朝鏡頭方向伸出，只看得到約三分之一長；原片同一段是正側面、槍水平朝右。檢查器只比畫面上的 2D 角度，所以判通過。照 §7a 不放行，attack 記已知限制。暴擊是否停拍，交巡檢決定。

結果（巡檢 11-24）：attack 記已知限制，維持 Mx_Spear_Thrust（AttackM2 動補產物與並排影片移到 `target/flowhmr/land/spear-maeda/_失敗/`）。critical 三支停拍、沒用 Grok，維持 Mx_Sweep。長槍刺擊類 Grok 片 14 支全部轉正面，寫進 weapon-in-mocap.md 已知限制。省下的 6 次轉給慶次的 idle、cast；慶次 attack、critical 也先不用 Grok。本節共用了 2 次 Grok。

### 前田慶次動作組（巡檢 11-24：利家暴擊停拍省下的 6 次轉給慶次 idle、cast；慶次 attack、critical 先不用 Grok；每支送前等 B ok）

參考圖用慶次本人模型、weapon_tonbokiri（length 1.09、grip −0.09），照本多上色（綠桿、槍頭下半黃上半紫、尖端洋紅），中等握距（`target/flowhmr/land/spear-recheck/reshoot/pose_spear_keiji.py`，參數見 `jmgrok/keiji/Fh_MaedaKeiji_IdleM_ref.cmd.txt`；左手需伸 0.243／臂長 0.279）。提示詞照利家 IdleM 過關寫法。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 08:18 | Fh_MaedaKeiji_IdleM（idle：持槍戰鬥架式） | 6 | 外觀、蜻蛉切色帶、握距照參考圖，全程正側面；但腳沒固定，中段小碎步換腳。動補：左手腕貼合＋平滑 3 次、迴圈從第 45 格起算（46–166）時檢查 40/40 過、接縫 2.98°，只剩 1 格身體不符（30fps 第 79 格＝24fps 第 63 格）；巡檢附條件放行，玉子看逐格與原速影片判定遊戲整段低頭前縮（原片挺身），不放行，慶次 idle 維持現狀、記成已知限制。避開那段原片的迴圈不夠 120 格。 |
| 2 | 11-24 08:20 | Fh_MaedaKeiji_Idle6M（idle_2：抬頭大笑、聳肩深呼吸；提示詞加「最重要：雙腳全程站在原地」） | 6 | 腳固定住、全程正側面；但槍頭畫成和槍桿差不多長的巨大刀刃，尖端沒有洋紅。動補：追蹤長度 1.91 m，軸向二次差 66.8°、刃面二次差 9.2°（追蹤翻轉），第 120 格槍尖判反，左上臂、左前臂差 40～54°；不能用，重拍 Idle6M2（加「槍頭很短小，只有全長五分之一，不要畫成大刀，洋紅槍尖全程看得到」）|
| 3 | 11-24 08:50 | Fh_MaedaKeiji_Idle6M2（idle_2 重拍：加「槍頭很短小、洋紅槍尖全程看得到」） | 6 | 槍頭恢復正常大小、洋紅槍尖看得到，全程正側面；開頭 0.5 秒腳收攏一次（落在融入 IdleM 的不判格內），之後站定。動補結果待補 |
| 4 | 11-24 09:23 | Fh_MaedaKeiji_IdleM2（idle 第 2 次，最後一次：IdleM 不放行是整段低頭前縮、遊戲握距 0.33 對原片 0.53；提示詞加「挺身抬頭、上身不前傾」「藍拳只在紅拳前約一個前臂長，不滑到槍頭」，中等握距參考圖） | 6 | 挺身、握距中等、左手沒滑到槍頭；但第 18 格後槍整支變長約兩倍，前 2 秒腳有收放。動補：檢查 40/40 方向全過，但身體第 24～117 格全部不符（左上臂、左前臂差 45～74°，左肘幾乎伸直 178°）；兩手距離原片 0.43～0.46、遊戲 0.19～0.21，左手腕彎全程卡上限 70°；照原片握距、伸手長度對齊、關左手腕貼合都一樣不過。遊戲畫面整段低頭前傾（原片挺身），判斷是身體重定向造成，不是原片。不能用；慶次 idle 兩次額度用完。 |

慶次 idle 結論（巡檢 11-24）：前傾差是「動畫庫本來比 SMPL 前傾」加上「原片後仰」疊加造成；IdleM 私人試 SPINE_LEAN {0,7,7} 後前傾差 7.0° → 3.2°，但寬握距造成的左前臂不符 1 → 4 格，沒過。寬握距要靠 two_hand_fix（B-todo）；頸和頭的 5 值補償沒試。慶次 idle 記成已知限制，出招類不用 Grok；Idle10M、CastM 先不送（額度剩 2 次）。

### 島津義弘動作組（雙手戰斧，巡檢 11-24：佐佐木組接手斧組，每槽最多 2 次、每批先試 1 支，Grok 由 B 協調）

參考圖用島津自己的 FBX，照遊戲握法擺（`target/flowhmr/land/jmgrok/shimazu/pose_shimazu.py`，由德川 pose 改寫；指令在 ref.cmd.txt）：右拳在 grip −0.15（roll 0）握上段、左拳在下段，斧柄直立身前、斧刃朝前，右腕彎 65°。斧用動補長度（原 weapon_war_axe × 0.56，約身高 0.56 倍），不用遊戲畫出來 1.25 的那支，因為檢查器比動補長度。上色照村上：柄綠、刃黃、背紫、尖洋紅。第二段用 --hand both、retarget 不加 --one-hand。私人資料夾 `target/flowhmr/land/jmgrok/shimazu/`、`runs/Fh_ShimazuYoshihiro_*`。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 06:37 | Fh_ShimazuYoshihiro_IdleS（idle） | 6 | 相機 CONSTRAIN（目視平拍，加 CAM_CONSTRAINED 1dfaf2d0）；武器 40/40，但後半人物轉向鏡頭，身體不合格 37 格（左前臂），迴圈接縫 3.2°；不過 |
| 2 | 11-24 06:51 | Fh_ShimazuYoshihiro_IdleS2（idle 重拍：加重全程正側面、左前臂固定） | 6 | 全程正側面；相機 CONSTRAIN 加 CAM_CONSTRAINED（7d39a6bd）；武器 40/40、最大 2.6°，身體不合格 39 格（左肘多彎 24°）；開左腕貼合（LEFT_WRIST_FIT 392c9b0e，巡檢同意）後 40/40、身體全合格，玉子同意，過 |
| 3 | 11-24 07:49 | Fh_ShimazuYoshihiro_CastS（cast：雙手推斧指向前方） | 6 | 推出時身體轉 3/4、雙腳跨開、斧打橫，追蹤翻 180°；17/37、失敗 20 格、最大 87.4°；不過 |
| 4 | 11-24 08:04 | Fh_ShimazuYoshihiro_CastS2（cast 重拍：直立高舉再放回） | 6 | 右手放開斧柄、空手舉到頭上，人物轉向鏡頭；目視不過，未跑第二段。cast 兩次用完記已知限制，維持 Mx_Axe2_Slash |
| 5 | 11-24 09:25 | Fh_ShimazuYoshihiro_AttackS（attack：照利家 AttackM2，原地往前下斜劈） | 6 | 斧往身體後下方劈、斧柄朝畫面左方，人物轉 3/4、跨步，劈完停約 1.5 秒；動作方向錯，目視不過，未跑第二段 |
| 6 | 11-24 09:31 | Fh_ShimazuYoshihiro_AttackS2（attack 重拍：加重斧全程在身前、劈到身前一臂遠） | 6 | 方向對了（頭頂往正前方劈到腰高水平，出手約第 94 格），但跨弓步、上身轉 3/4、停約 1.5 秒；相機 OK；RK=94：11/13、失敗 [12]、身體不合格 10 格（face-strike 轉 +87°）；加 --face-ramp 0.4、左腕貼合都一樣；attack 兩次用完記已知限制，維持 Mx_Axe2_Swing，出招類停拍等利家 AttackM2 |
| 7 | 11-24 10:10 | Fh_ShimazuYoshihiro_Idle6S（idle_2 第 1 次：發呆小動作，斧柄直立、兩手貼著） | 6 | 武器 41/41、最大差 1.2°；身體不符 35 格，全在 forearm_l（左肘原片約 120°、遊戲 175°）。left_t 被推到 +14.565、109/181 格搆不到；試 LEFT_BELOW、改放上方（lb2、lb3）都不過（上方時左肘 87～102°、身體 41 格）。巡檢改第 2 案重拍 |
| 8 | 11-24 10:54 | Fh_ShimazuYoshihiro_Idle6S2（idle_2 第 2 次、最後一次：斧柄前斜約 31°、兩手隔一拳，參考圖 fwd 0.6、left_gap −0.13） | 6 | 一般 retarget 左拳中途換邊（第 90～150 格 forearm_l 差 46～53°）；加 LEFT_BELOW（B 正式化 36783a41，巡檢核准；同 commit 列 LEFT_WRIST_FIT、CAM_CONSTRAINED）後 live 41/41、每個視角都過、身體 0、最大差 1.3°、抖動 0.75°；頭尾融入 IdleS2@45，斧從直立轉到斜握（玉子逐格看順）。lhcmp 181/181（0.007 cm／0.027°）；omfue e927d1c4、綁定 312fb624（玉子 land）、OmGenerated 0f77aa28；HBFF 三項 Success（快照 1b9f2e4dcf8ce595）；gitlink 由 A 的 aed8f222 一併涵蓋。遊戲內 IdleS2⇄Idle6S2 互切錄影（`target/flowhmr/land/jmgrok/shimazu/rec_switch/run-20261124-121126`，混合 0.400 秒）：兩拳一直握在柄上、沿握把滑約一段紅握把，玉子判定通過。**交付** |
| 9 | 11-24 12:25 | Fh_ShimazuYoshihiro_Idle10S（idle_3 第 1 次：斜握，參考圖用 Idle6S2 那張，4～6 秒雙手握斧原地輕掂） | 10 | 斧一動，兩手就上下對調，斧柄中途變長，和遊戲握法對不上；目視不過，沒跑檢查（顏色條目 8250bd1b 只留紀錄）。下一次改成手和斧全程不動，個性改從頭、肩、表情演 |
| 10 | 11-24 12:28 | Fh_ShimazuYoshihiro_Idle10S2（idle_3 第 2 次、最後一次：手和斧全程不動） | 10 | 送出的提示詞被我用程式切段改壞了（少了「手腕不轉、斧不動、整把戰斧完整露出」，多了舊句殘尾）；送出時的版本存為 old_prompt/Idle10S2_prompt_as_sent_broken.txt，之後定下送拍前逐字 diff 的規則。原片第 5 秒後柄尾變長，不影響遊戲。styles 加 LEFT_BELOW、LEFT_WRIST_FIT、CAM_CONSTRAINED、SMOOTH_PASSES=3（B 4acd3584）後，共用流程 81/81、未驗證 [57, 60]、身體 0、最大差 8.2°、抖動 1.16°（不平滑時 3.37°）；頭尾融入 IdleS2@45。遊戲內左肘 164～175°，原片 122～130°，所以另錄遊戲內 idle_3（`target/flowhmr/land/jmgrok/shimazu/rec_idle3/run-20261124-151614`）：手臂自然垂下握柄，沒有往外撐的僵硬感，玉子判定通過。lhcmp 301/301（0.007 cm／0.03°）；omfue f3aefdf6；綁定 394d3651（玉子 land，和德川 idle_2／idle_3 同一次）；HBFF 由 katana2h 跑，三項 Success（快照 c3771c4999534cf6），三槽和 idle 比 idle_2 髖 −6.2°／肩 −7.4°、idle_3 −6.4°／−8.6°；OmGenerated 和 gitlink 2e5f676f 由 katana2h 一併提交。**交付** |

結果（11-24 更新）：島津三個 idle 槽都交付了：idle＝IdleS2、idle_2＝Idle6S2、idle_3＝Idle10S2。Idle6S2 片頭的頭部偏航會跳，但三槽朝向比對通過，遊戲內看不出影響。

原結果：idle 交付 IdleS2（綁定 6f426341，玉子 land；omfue fff76d82；add-to-game 要加 --two-hand，兩拳緊貼時 OmTwoHandGrip 原本報「hands never separate」，B 改成改用 retarget 給的柄線（omfue 61920f7a），engine.log 有 OM_TWO_HAND …using the given lines；lhcmp 120/120，最大 0.007 cm／0.027°；HBFF 快照 target/ue-run/a164d8ebe927d1e1 三項 Success）。SIZE_RECORD_ONLY（996cb0b4）：斧只有頭上色，檢查器量不到斧長，目視原片 0.56、遊戲 0.58。cast、attack 記已知限制（attack 上表 5～6）；critical 未拍，出招類停拍等利家 AttackM2。

### 大熊朝秀動作組（雙手戰斧，巡檢 11-24：等島津空檔先做 idle、cast）

參考圖照島津擺法（`target/flowhmr/land/jmgrok/okuma/pose_okuma.py`，斧長 0.52，右腕彎 67.5°）。第一版右手被黑色護手蓋住，B 建議改首幀；改在 Blender 把手腕 12 cm 內權重在前臂的護手面塗成手套色（cuff），沒用 Grok、不計槽次數。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 08:14 | Fh_OkumaTomohide_IdleO（idle） | 6 | 全程正側面；相機 CONSTRAIN 加 CAM_CONSTRAINED（ca567964）；武器 40/40、最大 2.0°，身體不合格 40 格（左前臂）；開左腕貼合後左肘對上，但左上臂、前臂畫面方向固定偏約 23°，仍 34 格不合格；玉子不放行，可能是狼皮斗篷遮住左臂 |

### 本多忠勝 idle_2、idle_3（巡檢 11-24：長槍組做本多發呆 idle，6 秒與 10 秒可循環，符合沉穩豪邁的個性；每槽最多 2 次，先試 1 支；Grok 每支送前等 B ok）

參考圖用本多已交付 Fh_HondaTadakatsu_Idle 原片第一格（灰衣男子、綠桿洋紅槍尖、3/4 側面跨步架式），頭尾融回 idle（start-pose Idle.npz@122，遊戲 idle 迴圈 122–186 的首格）。提示詞與參考圖在 `target/flowhmr/land/jmgrok/honda/`。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 09:55 | Fh_HondaTadakatsu_Idle6H（idle_2：挺胸深呼吸、轉頭望遠方、吐氣、轉脖子，最後回到首格） | 6 | 雙腳全程原地、握距和槍穩、挺胸；中段臉短暫轉向鏡頭。動補：抖動第 52 格 4.19° 超過上限，加 SMOOTH_PASSES=3（本多 Idle 前例，B 4a87fdd3，玉子放行）後 live 41/41、身體 0 格、最大差 2.3°、抖動最大 1.9°；lhcmp 181/181（0.011 cm／0.073°）；omfue ca74ccf8、綁定 0f7294cb（玉子 land）、codegen 46f8795c；HBFF 兩項 Success（快照 77f9f94453176661）。AttackClipVariants 補跑 Success；gitlink 由佐佐木 484c7f59 與兒島 Idle10K2 一起 bump。**交付**（玉子放行，本多忠勝_Idle6H.mp4） |
| 2 | 11-24 10:13 | Fh_HondaTadakatsu_Idle10H（idle_3：深呼吸、抬槍看槍尖、望遠方移重心、吐氣，最後回到首格可循環） | 10 | 約 7～8 秒收腳站直、轉成正對鏡頭，最後才回架式。動補：方向 81/81，但身體第 117～138 格（抬槍看槍尖）、第 228～237 格（站直轉正）不符，不能用；idle_3 剩 1 次 |
| 3 | 11-24 11:02 | Fh_HondaTadakatsu_Idle10H2（idle_3 第 2 次：拿掉抬槍和移重心，只留呼吸、望遠方、放鬆肩膀，槍全程固定，寫死不站直、不收腳、不轉正） | 10 | 全程弓步、3/4 側面、槍平舉。動補（私人顏色先漏、追蹤只找到 6 格，補色重跑）：81/81、身體 0 格，只差抖動 3.29°；加 SMOOTH_PASSES=3（B 0c86ca35，玉子放行）後 live 81/81、最大差 2.6°、抖動最大 1.92°；lhcmp 301/301（0.005 cm／0.044°）；omfue e016c536、綁定 36770a6f（玉子 land）、codegen 3cf25fb0；HBFF 三項 Success（快照 faa95ab27265405e）；gitlink d39386c8。**交付** |

### 伊達政宗平時刀模式 10 槽（巡檢 11-24：右手刀、左手燧發槍垂下；每槽最多 2 次，B 排名額，一次一支）

改圖都從 `target/flowhmr/land/date-dual/date_dual_ref3.png` 改，槍要和 R 模式是同一把。私人輸出在 `target/flowhmr/land/date-sword/`。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 10:11 | date_sword_ref（改圖：左手槍垂在身側、右手單手持刀在身前） | — | 不用：兩手畫在一起，左手的槍貼在右手刀柄旁、槍口朝前下（留檔 date_sword_ref_try1_fail.png） |
| 2 | 11-24 10:12 | date_sword_ref（改圖重試：兩手姿勢和 ref3 對調、兩手分開） | — | 可用：右手刀尖朝畫面左方，左手槍垂下、槍口朝下，同一把螢光綠洋紅槍口燧發槍。面朝左、近鏡頭的是左手（藍），身體左右正確，和 ref3 相反 |
| 3 | 11-24 10:15 | Fh_DateMasamune_IdleK（idle，首格 date_sword_ref.png，不翻轉） | 6 | 生成正常：全程正側面、刀槍不換手、槍口一直朝下；左右手判對（prop track 刀在右手、槍在左手）。但灰鋼刀只追到 51/181 格，主手逐格 6/42、38 格軟格；左手槍 42/42，全部只在 FlowHMR 視角下通過。不用，改色重拍 |
| 4 | 11-24 10:43 | Fh_DateMasamune_IdleK2（idle 重拍：首格在本機把刀身塗成亮橘、刀尖塗青，照濃姬 IdleN 配色，不另外呼叫 Grok） | 6 | 生成正常：刀身全程亮橘、刀尖青，左手綠槍朝下，正側面，雙腳不動。主手刀 38/38（最大 3.1°）；副手槍改追蹤（B 809bdd1f）、CAM_LEVEL（ca89c9fa）、診斷用追蹤俯仰（OM_DIAG_TRACK_PITCH=1）後，槍和視線夾角遊戲 27°／原片 29°，17° 落差已修，但仍 3 格超過 10°（0、69、111：11.0／11.4／16.9°），38 格全是視角下通過。原因是原片的槍本身幾乎朝鏡頭（離視線 29°），屬本質問題。當時記已知限制；後來查出是手槍長度先驗錯（tip_m 0.6 m，B ce34851b 修正），重跑後主手 38/38、副手 38/38（最大 6.5°，夾角遊戲 88.8°／原片 89.2°），玉子放行，**交付**（idle／idle_2／idle_3 三槽，omfue bffad8a5、82fb12a0，gitlink e6ae120e） |
| 5 | 11-24 12:29 | date_sword_ref_k（改圖：左手槍垂大腿外側、槍身和畫面平行；不計槽次數，B 放行） | — | 不用：和 date_sword_ref_orange.png 幾乎一樣，原圖的槍本來就側面平行。目測畫面上槍約 0.18 身高，追蹤 tip_m 0.6 m、遊戲 mesh 約 0.32 身高，疑似「朝鏡頭」是槍長對不上；Idle6K 暫不送，回報 B、巡檢 |
| 6 | 11-24 16:37 | Fh_DateMasamune_Idle6K（idle_2 第 1 次，B 放行；首格 date_sword_ref_orange.png；送出前後提示詞逐字比對一致） | 6 | 刀橘身青尖全程清楚，扛右肩時刀往畫面右方伸出、刀尖可見；左手綠槍一直垂在大腿外側、槍口朝下；雙腳不動、最後回首格。但約 1.5～4.3 秒上身和臉轉向鏡頭（接近 3/4 正面）。量 npz：髖平均 −1.3°、最大 3.8°，胸平均 +0.3°、最大 6.5°，是頭頸轉和舉刀輪廓造成的錯覺，軀幹沒轉；照 B 門檻（中段 20°／平均 10°）可用，不拍第 2 次 |

## 2026-11-24 雜賀 idle_2／idle_3（巡檢派工，火槍組；每槽最多 2 次，Grok 由 B 逐支放行）

首幀用已交付 Fh_SaikaMagoichi_Idle 第 0 格改圖（槍改綠身洋紅口、加紅右藍左手套）。提示詞、片在 `target/flowhmr/land/gun-dev/idle23/`。

| # | 時間 | 片名 | 參考圖 | 秒數 | 結果 |
|---|---|---|---|---|---|
| 1 | 10:47 | 首幀改圖 saika_ref_edit1.png（首幀改圖，不計槽次數） | idle 第 0 格 | — | 可用：姿勢、相機、服裝不變，綠槍洋紅口、紅右藍左手套 |
| 2 | 10:49 | Fh_SaikaMagoichi_Idle6S（idle_2 第 1 次） | saika_ref_edit1.png | 6 | 豎槍吹槍口。直立段槍口判反，B 加手標 15d3e654 後角度 41/41；左手滑到槍口、遊戲固定握距跟不過去，左前臂 16 格不符、二次差 16.5°，改提示詞重拍 |
| 3 | 11:18 | Fh_SaikaMagoichi_Idle10S（idle_3 第 1 次） | saika_ref_edit1.png | 10 | 張望、槍舉過頭伸懶腰、歪脖子。32/81：41 格只是雙手槍持武器手誤判；過頭段追蹤跳 27～52°、遊戲槍斜 33～41°、右肘不符，二次差 41.9° |
| 4 | 11:19 | Fh_SaikaMagoichi_Idle6S2（idle_2 第 2 次，最後一次） | saika_ref_edit1.png | 6 | 兩手握點固定、斜舉看火繩。34/41：斜舉段接近朝鏡頭、畫面不一致 27 格，二次差 47.7°；記已知限制（巡檢 11-24） |
| 5 | 11:40 | Fh_SaikaMagoichi_Idle10S2（idle_3 第 2 次，最後一次） | saika_ref_edit1.png | 10 | 槍全程在腰前：張望、低頭看火繩、打呵欠。新檢查器（e43e9ebb）角度 81/81、持武器手 0 格；不過：二次差 4.03°（第 80 格）、第 117～174 格左前臂不符。私人試 SMOOTH_PASSES=3（二次差 3.45°、p95 1.39）、LEFT_WRIST_FIT（無改善）、REACH_ON（身體不符 18 → 37 格）都不過，記已知限制 |

結論（巡檢 11-24）：雜賀 idle_2（Idle6S2）、idle_3（Idle10S2）記已知限制，兩槽維持綁 idle。雙手火繩槍彎腰、低頭的動作，原片左前臂朝鏡頭方向伸（畫面上 14～18 px），遊戲兩手固定握距、左前臂躺在畫面平面內（34～41 px）；two_hand_left_t 約 −45～−46，兩手間距除以身高原片 0.42、遊戲 0.54。REACH_ON 把左手推得更遠（0.62），身體不符 18 → 37 格。試跑在 `target/flowhmr/land/gun-dev/idle23/trial/`。

## 待重拍候選（巡檢 2026-11-24：現在不花額度，等之後有 Grok 額度、重做該英雄動作組時再考慮）

| 片 | 問題 | 現況 |
|---|---|---|
| Fh_MurakamiYoshikiyo_CastJ5R（村上 cast） | 施法時兩掌往左右和身後張開，上視一臂指向身後（和目標反方向），可讀性差。原片動作本身，非朝向問題（`target/flowhmr/land/jmgrok/bclass/Fh_MurakamiYoshikiyo_CastJ5R/peek.jpg`） | 巡檢接受，只修朝向（近戰 C，選項一）正式 bake、進遊戲 |
| Fh_HondaTadakatsu_Strongest（本多 cast，借用） | 身體第 9～33 格是馬步，原片是直立大開；玉子判為 (1) | 巡檢 11-24：已上線當過渡、不交付影片；cast_end 改 0.4（a07_red_thunder cast_time 0.2） |
| Fh_SasakiKojiro_SwallowNest（佐佐木燕巢，ability_c22） | 原片起手就朝另一個方向，0.2 秒出手（第 6 格）。HBFF 量 idle −18、起手 +132；改法 (b) 只能把一格大跳換成 3 格急轉：face ramp 第 0→3 格轉 +147°，峰值 2201°/s，逐格的身體不符多了 9、12、15 格（`target/flowhmr/land/jmgrok/p1turn/`） | 巡檢 11-24：維持現行版不進遊戲；延長起手（伺服器出手時間是玩法數值）、出刀轉回 idle 方向、部分轉身都不做；等重拍時讓起手朝前 |
| Fh_HattoriHanzo_ShadowIllusion（服部影分身，ability_a13） | 原片起手就朝另一個方向，0.2 秒出手（第 6 格）。HBFF 量 IdleJ5 0.7、起手 −111；改法 (b) 在第 0→3 格轉 −111°，峰值 1662°/s，jerk 從 25 升到 68；逐格 0/12（舊問題）→ 4/12（`target/flowhmr/land/jmgrok/p1turn/`） | 巡檢 11-24：同上，維持現行版，等重拍 |

## 2026-11-24 玉子、稻姬暴擊（巡檢：英雄暴擊不共用；Grok 每支最多 2 次、不用即夢；每支送前 B 逐字 diff）

設計：`target/flowhmr/land/tamako_crit/crit_design.md`。玉子參考圖 `tamako_crit/Fh_Tamako_Crit_ref.png`（tamako.fbx＋weapon_hankyu 0.57，`pose_bow_tamako.py mode=idle`）；稻姬用 `inahime/Fh_Inahime_IdleB2_ref.png`。箭一律黃色。

| # | 時間 | 片名 | 秒數 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 22:09 | Fh_Tamako_CritPowerT（critical：蓄力重射，第 1 次） | 6 | 動作、外觀、鏡頭都對，但第 0.88 秒才搭箭、約 3.96 秒放箭、4.4 秒收完。依 9db9c8f2 新規則（成片 ≤2 秒、切點從站姿或搭箭、壓縮 ≤1.6 倍）試切：搭箭到收完約 3.5 秒（1.75 倍），只切到放箭後 0.2 秒也要 1.65 倍，切點不合格，送第 2 次。片子留在 `land/tamako_crit/Fh_Tamako_CritPowerT.try1.mp4` |
| 2 | 11-24 22:1x | Fh_Tamako_CritSkyT（critical_2：仰角射天，第 1 次） | 6 | 不能用：1.0～1.7 秒箭弓方向亂，之後是一般水平拉弓，第 4.1 秒水平放箭，沒有仰射 |
| 3 | 11-24 22:1x | Fh_Tamako_CritLowT（critical_3：低姿蹲射，第 1 次） | 6 | 不能用：一開始就大步跨成弓步，腳有動，和普攻大跨步太像 |
| 4 | 11-24 22:1x | Fh_Inahime_CritDownB（critical_2：俯射前方地面，第 1 次） | 6 | 動作對：先水平拉滿，1.6 秒起往左下壓、瞄前方地面，第 4.1 秒放箭；腳不動、正側面朝左。依 9db9c8f2 試切：約 0.4 秒搭箭到 4.4 秒收完約 4.0 秒（2.0 倍），切點不合格，要拍第 2 次 |
| 5 | 11-24 22:2x | Fh_Tamako_CritSkyT（第 2 次，最後一次；開頭寫明射向天空） | 6 | 不能用：仍是一般水平拉弓，第 3.8 秒水平放箭，沒有仰射。兩次用完，列待重拍 |
| 6 | 11-24 22:2x | Fh_Tamako_CritLowT（第 2 次，最後一次；腳不准跨步） | 6 | 有半蹲、腳大致沒動，但約 1.3 秒搭箭、3.75 秒放箭、4.8 秒才站起（約 3.5 秒，2.2 倍），切點不合格。兩次用完，列待重拍 |
| 7 | 11-24 22:3x | Fh_Tamako_CritPowerT（第 2 次，最後一次；加「很快、從站定到放箭只有 1.2 秒」） | 6 | 0.88 秒搭箭、約 3.3 秒放箭、3.9 秒收完；從搭箭切起約 3.0 秒，壓 1.5 倍，合 9db9c8f2。動補與檢查中 |
| 8 | 11-24 22:25 | Fh_Inahime_CritDownB_ref3s（第 2 次；reference_to_video 試拍，3 秒，第一格和最後一格都釘 IdleB2_ref；grok_video 52592ec1） | 3 | 時間軸第一次照做：約 0.6 秒搭箭、1.45 秒放箭、2.2 秒回站姿，最後一格回到參考圖。但 16:9 輸出把人放大，上弓梢整段在畫面外；拉弦時箭水平，放箭後才把弓往前下甩成 45° 斜躺，沒有俯射。不能用。花費：session token 費用 costUsdTicks 102319600，image_to_video（PowerT 第 2 次）104930800；影片工具本身的費用 usage 看不到，巡檢請使用者看帳單 |
| 9 | 11-24 22:34 | Fh_Inahime_CritDownB_ref3s_v2（DownB 第 2 次，最後一次；reference_to_video、4:3、keyframe 1.0＝俯射瞄準姿勢圖 `crit/Fh_Inahime_CritDownB_kf1.0.png`） | 3 | 可用：0.4 秒搭箭，1.0～1.4 秒弓上端前傾、箭指前方地面（和姿勢圖一致），約 1.45 秒放箭，1.75 秒回站姿，最後一格回到參考圖；整把弓全程在畫面內。costUsdTicks 109282800。改名為正式片 Fh_Inahime_CritDownB 進交付流程 |
| 10 | 11-24 22:41 | Fh_Inahime_CritKyudoB（critical：弓道式高舉落拉一射，第 1 次；新參考圖 `crit/Fh_Inahime_Kyudo_ref.png` ortho 2.5、keyframe 0.33 高舉、1.0 拉滿） | 3 | 動作對：0.33～0.75 秒高舉過頭（上梢在畫面內）、1.0～1.83 秒肩高拉滿停約 0.85 秒、約 1.9 秒水平放箭、2.25 秒回站姿。依 7c1cd4a0 可見段（放箭前約 0.825 秒）只到原片 1.08 秒起，高舉看不到，不合格。costUsdTicks 108942800 |
| 11 | 11-24 22:43 | Fh_Inahime_CritTurnB（critical_3：回身蓄力、轉回正面放箭，第 1 次；keyframe 0.33 扭身、1.0 正面拉滿） | 3 | 動作對：0.25～0.83 秒扭身背向鏡頭、0.92 秒甩回正側面拉滿、約 1.45 秒放箭、1.67 秒收勢。可見段原片 0.625～1.45 秒，扭身只剩最後約 0.2 秒，不合格。costUsdTicks 110445600 |
| 12 | 11-24 22:48 | Fh_Inahime_CritTurnB（第 2 次，最後一次；keyframe 0.33 扭身、0.67 正面拉滿、1.0 放箭後） | 3 | 不合格：0.33～0.58 秒扭身，0.83～1.5 秒擺出「放箭後」姿勢但手上沒箭、沒放過箭，1.58～2.08 秒才拉弦，約 2.1 秒放箭；可見段 1.28～2.1 秒，扭身看不到。costUsdTicks 243011600（三張 keyframe 約 2.2 倍）。列待重拍，片子留著（巡檢可能用第 1 次的片救） |
| 13 | 11-24 22:49 | Fh_Inahime_CritKyudoB（第 2 次，最後一次；keyframe 0.33 高舉、0.67 拉滿、1.0 放箭後） | 3 | 不合格：0.25～0.6 秒高舉，0.75～1.25 秒先擺出空手的「放箭後」姿勢，1.25～1.8 秒才搭箭拉滿，約 1.85 秒放箭；可見段 1.03～1.85 秒，高舉看不到。costUsdTicks 138332400。列待重拍，片子留著 |

稻姬暴擊結果（巡檢 11-24）：改 critical_start 救片不行，前端把 [start, impact] 縮進伺服器前搖播（OmAnimatedUnitActor.cpp:1047），start 改 0 等於再加速 1.64 倍，超過上限。KyudoB、TurnB 列待重拍；四支片 mv -n 到 `target/flowhmr/未過驗收/`（第 1 次「放箭太晚，特徵段落在可見前搖外」，第 2 次「放箭後 keyframe 被當姿勢擺，放箭延到 1.85／2.1 秒」）。稻姬暴擊目前可用只有 DownB（第 2 次），追蹤卡在黃箭色相落進 green（交 B 查）。

免費候選（不用 Grok）：稻姬 Fh_Inahime_CriticalB（IdleB 第 1 次射箭）：IdleB 的箭和弓同色，追蹤把箭當弓線，8～13/17，放棄。Fh_Inahime_Critical2B（CastB 原片第 88～108 格，巡檢判例 6.4 55999a69）：in-plane 14/14 PASS，但起手是結印後兩臂前伸、不是 idle，待巡檢判。

reference_to_video 試拍結論（巡檢 2026-11-24）：時間軸會照提示詞做（DownB 1.45 秒放箭、2.2 秒回站姿，最後一格釘回參考圖有效）；session token 費用和 image_to_video 幾乎相同（102319600 對 104930800 ticks），影片工具本身的費用 usage 看不到。畫面比例要和參考圖一致：16:9 輸出 4:3 參考圖會放大人物、切掉弓梢；grok_video 606c51df 起預設讀第一格的比例。使用者確認帳單前，只用在已核准的名額：DownB、TurnB，以及待重拍的 SkyT、LowT、PowerT。

**暴擊補拍改用 reference_to_video**（巡檢 2026-11-24，取代「只用在已核准名額」）：費用和 image_to_video 相同，DownB 第 2 次也證明時間軸和出手方向都會照做，各組的暴擊補拍直接用它，不必再申請。做法：`grok_video.lua --tool reference --seconds 3`，比例和參考圖一致（606c51df 起預設讀第一格；4:3 參考圖就是 4:3），`--first-frame` 和 `--last-frame` 都用參考圖，需要時加 keyframe（pose 腳本照參考圖同一組相機、光源、背景產生；時間落在 1/3 秒格線上，例如 0.33、0.67、1.0；多張用逗號合在一個 `--keyframe`，fb199d17 起重複參數直接報錯）。每支最多 2 次；提示詞和「參考圖＋keyframe」並排圖先給 B 逐字比對，送出前後核 md5，送出後看 instruction.txt 裡 keyframe 數量。例：稻姬 DownB 第 2 次（1.0 秒俯射 keyframe），1.45 秒放箭、1.75 秒回站姿，不用壓速。

**reference_to_video 的 keyframe 限制**（稻姬 KyudoB／TurnB，2026-11-24）：
- 最後一張 keyframe 之後，Grok 會停頓補時間。KyudoB 第 1 次最後一張在 1.0 秒，拉滿停到 1.9 秒才放；TurnB 第 1 次 1.0 秒那張之後停到 1.45 秒。
- 「放箭後」的 keyframe 不能用來夾住出手。B 建議在 1.0 秒加一張放箭後姿勢，結果 Grok 把它當成一個要擺的姿勢：先做出空手甩臂，之後才搭箭、拉弦、真的放箭，放箭反而更晚（TurnB 2.1 秒、KyudoB 1.85 秒），兩支第 2 次都白用。三張 keyframe 的費用也較高（TurnB 243011600 ticks，約兩張時的 2.2 倍）。
- 目前有效的用法：出手就在最後一張 keyframe 附近、之後動作單純的招，例如 DownB 1.0 秒俯射瞄準、1.45 秒放箭。特徵動作要在出手前很久的招（高舉、扭身），用 keyframe 釘住特徵也拉不近出手時間，照 flowhmr-mocap 6.4「特徵動作要落在可見前搖裡」會不過。

**玉子 CritPowerT 的弓太長**（巡檢 2026-11-24）：
- 重拍備註：第 2 次（上表 7）片中的弓約 0.82 個身高，遊戲的半弓 weapon_hankyu 是 0.57（多約 43%）。之後玉子的暴擊重拍，提示詞要寫明「短的半弓，大約到腰的長度」。
- 驗收備註（巡檢 2026-11-24 改正，取代先前「弓長以設定為準、只取方向」）：照使用者 11-18 武器動補開工前第 1 條，原片和遊戲的武器大小差超過 10% 就要重拍，不能只取方向。PowerT 和 SkyT、LowT 一起列待重拍，用 reference_to_video，提示詞寫明短弓「上到頭頂、下到膝上」，每支最多 2 次、送出前逐字比對。玉子的 (a)（查 track_bow 放箭後的判讀）停掉。弓梢判讀的長度防呆（2516b390）照留；PowerT 不加進 BOW_TIP_PAINT。
- 檢查器過去對弓類片的大小一直是 None vs None（沒量到），PowerT 第 2 次的逐格 21/21 不能當過關依據；補量測後回頭量已交付的玉子 Attack／Idle 和稻姬各片（巡檢 2026-11-24）。

**玉子 CritSkyT 最後一次重拍 r3q**（巡檢核准的最後 1 次，2026-11-27；提示詞 `tamako_crit/Fh_Tamako_CritSkyT_r3q_prompt.txt` md5 47ffc971，底稿 ref3s b5cacb42，B 逐字比對兩輪 ok：第一輪發現「不橫放」連同「弓面朝鏡頭」一起被刪，補回後只差這一處）：
- 為什麼重拍：上一版 FlowHMR 骨架從原片第 24 格起把拉弦的右手解到腰側（npz 右腕在頭下 0.34 m、離骨盆 0.25 m），遊戲照骨架插腰、整段沒拉弦。鏡像（甲案）在 Blender 試渲染時右手整隻被身體擋住，改成 3/4 右前方 30°（kf2 cam_yaw=30）。
- 送出：reference_to_video 3 秒、4:3，首尾格 `kfL/ref_y30.png`（198642a6），keyframe 1.0＝`kfL/skyt_y30.png`（4fefb3f9，放箭瞬間）；EXIT 0，md5 送前送後一致，grok dir `target/grok-video/20261127-181259_2e56/`。
- 結果：新片名 Fh_Tamako_CritSkyT2（不覆蓋舊 SkyT）。紅手拉到下巴、右肘抬到肩高，放箭後停在臉邊幾格再放下，弓沒橫放、腳沒動；角度比 3/4 更接近側面。npz 右腕 21～30 格在頭下 0～0.08 m、33～60 格停在 −0.17 m（離骨盆 0.36 m），沒有掉到腰。玉子試跑 sk2_r1（BOW_TIP_PAINT 自動帶，styles 274f33b4）21/21 clip PASS、最大 8.3°，弓長 0.687 對 0.667（5 格）；並排目視右手在胸到下巴之間。玉子放行，critical_2 改用 SkyT2，走正式流程。

**真田 critical_3「下段挑槍」**（玉子 11-27 選首選；巡檢核准第 1 次，第 2 次預先核准＋一次 image edit；長槍組 `spear-maeda/sanada_c3/grok/`，B 逐字比對）：

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-27 18:43 | Fh_SanadaYukimura_Critical3G（第 1 次；底稿 Critical2Y 只換動作段，md5 df3bdbde；reference 2 秒 16:9，首尾格 Critical2Y_ref e9b18560，無關鍵格） | 2 | 不合設計：沒有先往下壓槍的蓄力，0.75～1.0 秒槍幾乎立直、槍頭出畫面（舉槍不是挑）。追蹤試跑後和候選 CriticalY3、Critical3Y3 一起交玉子，三支都不用 |
| 2 | 11-27 19:21 | Fh_SanadaYukimura_Critical3G2（第 2 次，最後一次；v2c md5 aa6832b1；keyframe 1.0＝image edit 挑到頂姿勢 e8a6fc79，槍約 13～14°） | 2 | 合設計：0.5～0.75 秒槍頭壓到樁腳前貼地蓄力，1.0 秒往前上挑約 15°、槍頭在頭高沒立起，1.5 秒起收回；腳不動、正側面、沒推近。**採用**（玉子 11-27 放行，t2turn83：固定 face-turn −83 同 Critical2Y；武器 21/21、髖每格 ≤0.45°；身體第 6～45 格不符是雙手握桿拉直手臂的已知限制）。已進遊戲：omfue 10943691（codegen cc8bb79b），HBFF hbff_i4_1127-2113 通過，gitlink 主 repo ef104b96（omfue 969e1b2e） |

- 第 1 次挑過頭的原因之一是提示詞本身矛盾（B 在 ref 上實量）：「斜 35°」會讓槍頭升到畫面外，「挑到木人樁頂」比頭頂還高，都和「不超過頭頂」衝突。第 2 次改成「挑到木人樁橫木高（約和臉同高）、約 15～20°」，並加「角度不超過 45 度、雙手不舉過肩膀」。
- 關鍵格放在出手那一刻（1.0 秒），不放在 0.67 秒的壓槍姿勢：照 KyudoB／TurnB 的經驗，最後一張關鍵格後 Grok 會停頓，壓槍那張會把出手拖晚。

**真田 cast「擎槍號令」**（巡檢 11-27 核准第 1 次＋一次 image edit，第 2 次預先核准；長槍組 `spear-maeda/sanada_cast/grok/`，B 逐字比對）：

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-27 20:53 | Fh_SanadaYukimura_CastG（第 1 次；底稿 Critical3G2c，md5 73f22ded，比對時補回被刪的握位句；keyframe 0.6＝image edit 舉到頂姿勢 9c53f07a，改圖提示詞 8448f108） | 2 | **採用**：水平舉槍過頭、停住、放回，握位紅後藍前全程不變，槍在鏡頭平面內。0.6～1.2 秒原片軀幹轉成正對鏡頭（馬步），遊戲裡髖 −77～−82、對 idle −82 差 ≤2.5°，不轉身。武器 21/21（舊 Cast 7/23）；身體第 6～60 格不符（原片舉槍段胸口對鏡頭、遊戲保持側身、手肘較彎）已知限制；玉子 11-27 目視放行。omfue efa943e3（lhcmp 0.01 cm／0.068°），綁定 827ccf34（播段 0.2～0.6），HBFF hbff_1127c 通過（cast 起手髖差 4.0°），gitlink 主 repo a0dd6565（omfue 060a4308） |

- 舊 Cast 失敗原因：原片人正對鏡頭、中段槍在頭上快速轉圈（差 19～54°）。立槍頓地版因槍長（約 500 px）超過畫面高（480）、槍頭必出畫而放棄。

### 暴擊不共用補拍：伊達、德川、山縣（巡檢 11-24 核准 7 支、每支最多 2 次，katana2h）

提示詞從已過的片改動作段（山縣照 CriticalT2、德川照 Critical2T、伊達照 date-sword/k9/base_attack.txt），全文在 `target/flowhmr/land/katana-share/crit_v3/*_as_sent.txt`；每支 B 逐字比對 ok，送前 cmp、送後比對 summary.json 都一致。處理用私人試跑（OM_TRIAL_*，`crit_v3/runs/`），色表 b203a655。自動出手格抓錯（抓到起手抬刀）的片改用目視 --retime-key。

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 21:50 | Fh_YamagataMasakage_Critical2T3（critical_2 第 1 次：腰側往前上斜刺） | 6 | 武器 21/21，但刺出後刀往上抬到高過頭、停到片尾不收，身體第 33～54 格不符。不過 |
| 2 | 11-24 21:50 | Fh_YamagataMasakage_Critical3T3（critical_3 第 1 次：寫兩連斬，實拍一次平刺） | 6 | 逐格 21/21、身體 0 格不符、最大 4.3°；壓縮 1.15 倍，可見前搖 0.72 秒（原片 0.46～1.18 秒，含壓低蓄力）。送玉子判 |
| 3 | 11-24 21:51 | Fh_TokugawaIeyasu_CriticalT6（critical 第 1 次：腰高橫斬） | 6 | RK 87：逐格 19/21、身體 1 格不符、最大 17.4°；但全程寬馬步、約 2.5 秒轉 3/4 背對，可見前搖只 0.39 秒（蓄力被切掉）。送玉子判 |
| 4 | 11-24 21:52 | Fh_TokugawaIeyasu_Critical3T3（critical_3 第 1 次：來回兩連斬） | 6 | 約 3 秒刀舉過頭，目視不過，未處理 |
| 5 | 11-24 21:53 | Fh_DateMasamune_CriticalK（critical 第 1 次，探路：腰高橫斬；首格 date_sword_ref_k.png） | 6 | 全程側面、沒跨步；RK 51：逐格 20/21（第 21 格失敗）、身體 12～24、51～60 格不符，0.3～0.6 秒刀拉到肩上刀尖朝上。不過，2K／3K 依探路規則暫不送 |
| 6 | 11-24 22:11 | Fh_TokugawaIeyasu_Critical3T4（critical_3 第 2 次，最後一次：兩刀同向、中間收刀；md5 32ea0320） | 6 | 兩刀都是明顯出手（違反暴擊單刀規則），1.7～2 秒刀拉到肩後上方；逐格 17/21、命中格方向偏 −36°。不過，德川 critical_3 兩次用完列待重拍 |
| 7 | 11-24 23:35 | Fh_TokugawaIeyasu_CriticalT7（critical 第 2 次，最後一次：T6 加「全程正側面、不露背、並站、刀往正前方」一句；reference_to_video 3 秒，首尾格都是 Critical2T_ref.png；B 逐字比對 ok，md5 6928b6b2 送前送後一致，summary 一致） | 3 | 全程正側面、沒轉身、並站（reference 首尾格有效），但前 0.8 秒幾乎不動（沒有蓄力），1.0 秒平斬後 1.2～1.5 秒把刀舉過頭再放下。目視不過；德川 critical 兩次用完列待重拍，維持 Mx_Sword_Outward |
| 8 | 11-25 18:08 | Fh_DateMasamune_AttackK2（伊達 attack 探路，巡檢 11-25 核准 1 次：k9 AttackK 去掉往肩後拉刀和踏步；reference_to_video 3 秒，首尾格 date_sword_ref_k.png；B 逐字比對 ok，md5 825938a7 送前送後一致，summary 一致） | 3 | 全程側面、腳不動、沒轉正面（沒碰到探路停止條件）；但 0.4～0.6 秒刀先往身後拉到胸口高度才往前上方斬。RK 25：逐格 9/13、失敗 9／12／15 格、身體 9～18 格不符、最大 24.8°。不過 |
| 9 | 11-25 18:19 | Fh_DateMasamune_CriticalK2（伊達 critical 第 2 次，最後一次：刀全程肩線以下、不往身後拉、腰側蓄力後橫斬；reference 3 秒，首尾格 date_sword_ref_k.png；B 逐字比對 ok，md5 8766650b 送前送後一致，summary 一致） | 3 | 全程側面、並站；0.8～1.0 秒刀從腰側往前斬出後往上挑，1.3～1.6 秒刀尖高過頭再收回。自動出手格 22.5（抓到壓刀）：逐格 20/21、身體 39～60 格不符；目視 RK 36：逐格 19/21（0 格失敗、27～36 存疑）、身體 21／27～39／60 格不符、最大 28.5°。不符多是右手肘：原片伸直約 160～175°，遊戲彎到 100～120°。不過。查因（巡檢 11-25 (b)）：關掉 weapon aim 時右肘和原片差 ≤4°，是 weapon aim 把刀從朝下翻到朝前的 100° 以上轉動丟給手肘；OM_AIM_ARM=split50／OM_WRIST_SWIVEL 都不行。手肘保護 elbow_guard（B 影子，不 commit）上限 25／15／12°：第 30～60 格修好，第 21～27 格保護在 3D 有作用但上臂轉動讓畫面肘角放大，仍差 28～47°，三種上限都過不了門檻。巡檢裁決記已知限制，critical 照舊借淺井，等即夢與 attack、walk 一起補拍 |
| 10 | 11-25 18:20 | Fh_DateMasamune_GunCritical3G5R（伊達雙持 gun_critical_3 reference 第 1 次：刀柄托槍腕、重射一槍；reference 3 秒，首尾格 date_dual_ref3.png；B 逐字比對 ok，md5 ae3234f0 送前送後一致，summary 一致） | 3 | 槍一直平舉、沒有開槍和後座力，改成右手把刀舉到頭上再往前橫斬一刀。目視不過，未處理（已翻成 *F 備查） |
| 11 | 11-25 18:26 | Fh_DateMasamune_AttackK3_kf0.33（AttackK3 0.33 秒關鍵格，image edit：只改右手和刀，收到右腰前、刀身水平；B 逐字比對 ok，md5 d912234b 送前送後一致，summary 一致） | — | 和首格並排目視：人物、服裝、相機、位置一致，刀水平在右腰前。可用 |
| 12 | 11-25 18:26 | Fh_DateMasamune_GunRunG5R（伊達雙持 gun_move reference 第 1 次：原地輕快小跑 4 秒循環；reference 4 秒，首尾格 date_dual_ref3.png；B 逐字比對 ok，md5 45654f1c 送前送後一致，summary 一致） | 4 | 全程正側面、原地跑、槍平舉、刀垂在身側。翻成 *F 私人試跑（巡檢定照 gun_walk 跑、不重拍）：步幅 0.47 腿長＝Jog_Fwd_Loop（1.42）的 33%，兩腳同時離地最多 3 cm（沒騰空），loop 115 格接縫 1.1°；逐格 5/39 過、34 格存疑。不過，move／gun_walk 維持 Jog |
| 13 | 11-25 18:27 | Fh_DateMasamune_AttackK3（伊達 attack 第 2 次，最後一次：腰前直刺；reference 3 秒，首尾格 date_sword_ref_k.png，0.33 秒關鍵格 #11，instruction 確認 timestamp_s 0.33；B 逐字比對 ok，md5 e29ace19 送前送後一致，summary 一致） | 3 | 全程幾乎不動，右手只往前推幾公分，看不出刺擊。目視不過；attack 兩次用完，列已知限制 |
| 14 | 11-25 18:36 | Fh_DateMasamune_GunCritical3G6R_kf1.0（GunCritical3 第 2 次的 1.0 秒關鍵格，image edit 從 date_dual_ref3.png 改：後座力最高點、刀朝下；巡檢核准 1 次；B 逐字比對 ok，md5 56bd468c 送前送後一致，summary 一致） | — | 槍口上跳、上身後仰對，但右手的刀整把消失、人物往右移約 1/4 畫面。不能用 |
| 15 | 11-25 18:37 | Fh_DateMasamune_GunCritical3G6R_kf1.0b（同上重改，巡檢選 (a) 再 1 次：加「右手紅手套一定握著整把銀灰色日本刀，刀不能消失；人物位置大小同原圖」；md5 3f223c31 送前送後一致，summary 一致） | — | 和 ref3 並排：刀整把在、人物位置大小一致，槍口上揚。可用 |
| 16 | 11-25 18:38 | Fh_DateMasamune_GunCritical3G6R（伊達雙持 gun_critical_3 reference 第 2 次，最後一次：動作段開頭「左手的燧發槍平舉開火，刀不舉起」，0.9 秒開槍、1.0 秒後座力最高點；reference 3 秒，首尾 ref3、1.0 秒關鍵格 #15，instruction 確認 timestamp_s 1.0；B 逐字比對 ok，md5 f084c808 送前送後一致，summary 一致） | 3 | 刀全程垂在身側刀尖朝下，槍約 0.8～1.2 秒上跳一次後回平，只開一槍。目視過。翻 *F 私人試跑：起初槍軸深度解錯（出畫面平面中位 66°、相機 pitch 12.9°），遊戲槍朝上、逐格 3/21；prop track 加水平相機（CAM_LEVEL）後逐格 21/21、最大 6.4°、身體 21/21。玉子 11-25 放行（並排要帶 --weapon-set gun，否則掛成刀組）；正式 bake 一致，進遊戲中。已知：槍軸偏出畫面平面約 49°，遊戲手臂略高於原片 |

### 本多 critical_3 重拍（巡檢 11-24 核准：本多 critical_3 重拍上限 4 次 Grok；長槍組，B 逐字比對）

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-24 23:37 | Fh_HondaTadakatsu_Critical3G（第 1 次：右側外掄圓蓄勢後前刺；reference，keyframe 1.0 前刺） | 3 | 不能用：Grok 沒把槍放到身體外側，3 秒片多出的時間自己加了轉槍 |
| 2 | 11-25 18:10 | Fh_HondaTadakatsu_Critical3G2（第 2 次 v3：同上，改 0.67 秒姿勢圖；md5 23a56745） | 3 | 不能用：第 14～20 格槍尖在身前往前下斜舉；1.0 秒只平舉、手臂沒伸直；第 30～54 格立槍擋身前、斜穿過身體、身體轉向鏡頭。和第 1 次同樣是槍不在外側、多出時間自加轉槍 |
| 3 | 11-25 18:28 | Fh_HondaTadakatsu_Critical3G3（第 3 次 v4：2 秒、扭腰後拉蓄力正前刺、不轉槍；keyframe 0.67 後拉、1.0 前刺；巡檢「這是核准的 1 次」，B 逐字比對 170e829d） | 2 | 動作照設計做、方向對，追蹤 17/21；但玉子判辨識度不過（看起來是腰高平刺，和 critical 幾乎一樣），未用，影片移到 target/flowhmr/未過驗收/本多_Fh_HondaTadakatsu_Critical3G3_辨識度不過_20261125.mp4 |
| 4 | 11-25 19:17 | Fh_HondaTadakatsu_Critical3G4（第 4 次、最後一次 v5：低掃後上挑，巡檢核准改招；reference 2 秒，keyframe 0.67 槍頭貼地雙手握桿、1.0 上挑；提示詞 09700962、kf0.67 1438873a（重畫成雙手握桿）、kf1.0 cba9d0f6、ref 2240e5e4，B 比對 ok，送前送後 md5 一致，instruction 2 張 keyframe；grok dir target/grok-video/20261125-191707_62b0/） | 2 | 目視合設計：0.5～0.75 秒槍頭壓到前下方、1.0～1.25 秒往前上方挑起、1.5 秒起收回；一次出手、沒過頭、雙腳不動。追蹤待跑。這次不過就記已知限制，不再花額度 |

第 4 次改成「低掃後上挑」（設計 honda_c3/reshoot/Fh_HondaTadakatsu_Critical3G_v5_design.md）：G3 的失敗原因（辨識度）和前兩次不同，符合巡檢「原因不同可再用 1 次」；巡檢 11-25 核准改招。


### 佐佐木 critical、attack_2、critical_2 補拍（巡檢 11-25：CriticalN、Attack2N 各再 1 次，佐佐木名額用完；B 逐字比對）

| # | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-25 19:39 | Fh_SasakiKojiro_CriticalN2（critical 最後一次：上段垂直劈改「右肩上段劈」，舉刀到右肩上方、不過頭；reference，首末幀 idle_ref.png；提示詞 f72ede36，從 CriticalN 31ea22be 改 4 處，B 逐字比對） | 2 | 已生成，待追蹤 |

- CriticalN 不過的原因：舉刀過頭那段（第 15～24 格）身體不符，retime key 31.5 和刀速峰值（32～35 格）一致，所以重拍。這次不過就維持舊片、記已知限制。
- Attack2N、Critical2N 先不重拍：retime 的自動 key 照手速猜出手格，抓到了舉刀（Attack2N 4.5、Critical2N 12.5），實際刀速峰值在第 8 格、第 22～23 格；前搖被放慢、真正的劈砍被擠到收招段，看起來像劈完回甩。佐佐木組改用 --retime-key 8.5、22.5 私人重 bake，過了就不花名額（Attack2N 的 1 次保留）。
- Critical2N 那 2 步超過 25° 的豁免（巡檢先核准後撤回）：查出來是劈完回甩，不是出手最快處，不適用 Attack2 第 86～89 格的前例。

## 2026-11-24 大谷、仙石暴擊（巡檢：英雄暴擊不共用；火槍組；每支最多 2 次、不用即夢；送前 B 逐字 diff）

提示詞底稿是已交付普攻（仙石 AttackQ、大谷 AttackQb），只換動作段；首幀 cp -p 各自普攻參考圖。片、提示詞、_as_sent 在 `target/flowhmr/land/gun-dev/crit_unarmed/`。image_to_video 6 秒。

| # | 時間 | 片名 | 秒數 | 結果 |
|---|---|---|---|---|
| 1 | 21:49 | Fh_SengokuHidehisa_CriticalQ（蓄力重拳） | 6 | 18/21；蓄力時身體背向鏡頭停約 2.5 秒，約 3 秒才出拳；收招第 27、30 格（0.9～1.0 秒，在播放範圍內）不符，不過 |
| 2 | 21:50 | Fh_SengokuHidehisa_Critical2Q（左右連拳） | 6 | 21/21，但連打 4 拳以上；出手格 110 時左拳 85～90 落在可見前搖內（兩次出手），只留右拳就和普攻右直拳同招，不過（巡檢 6675cc90） |
| 3 | 21:51 | Fh_SengokuHidehisa_Critical3Q（抓住再重擊） | 6 | 20/21；抓衣領在第 8～22 格，可見前搖只到約第 70 格，特徵動作看不到（7c1cd4a0），不過 |
| 4 | 21:52 | Fh_OtaniYoshitsugu_CriticalQ（結印後劍指刺出） | 6 | 21/21；結印在可見範圍內；但推出的是張開手掌不是劍指 |
| 5 | 21:53 | Fh_OtaniYoshitsugu_Critical2Q（左右交替推掌） | 6 | 18/21；左推 55～80、右推 110，相隔 53 格超過可見前搖，只看得到左手收回，和普攻難分，不過 |
| 6 | 21:54 | Fh_OtaniYoshitsugu_Critical3Q（蓄力重推掌） | 6 | 蓄力時手到頭頂高、身體轉成 3/4；處理到 diag 時使用者「先全部停下」，未判 |

結論：使用者 11-25 改成只做 7 位英雄的完整動作組，大谷、仙石全部停（暴擊重拍、重跑都不做），已交付的維持原狀。

## 2026-11-25 雜賀 walk／idle_2／idle_3（巡檢核准 6 次，每槽最多 2 次；reference_to_video；送前 B 逐字 diff）

提示詞、片、_as_sent、md5 前後紀錄在 `target/flowhmr/land/gun-dev/saika_full/`。idle 首尾幀都是 idle23/saika_ref_edit1.png（idle_ref.png，逐位元相同）；walk 只帶首幀。

| # | 時間 | 片名 | 首幀 | 秒數 | 結果 |
|---|---|---|---|---|---|
| 1 | 18:08 | ref_side_edit1.png（首幀改圖，不計槽次數；雜賀第 2 次改圖） | 舊 Move 第 0 格 | — | 可用：槍綠身洋紅口、紅右藍左手套、灰鞋，姿勢相機不變；機關是藍色（追蹤時留意左手） |
| 2 | 18:12 | Fh_SaikaMagoichi_Idle6S3（idle_2 第 1 次） | idle_ref.png | 6 | 24/41：掂槍時原片兩手距離 0.41、遊戲固定握距 0.20～0.29，身體 35 格不符，不過 |
| 3 | 18:14 | Fh_SaikaMagoichi_Idle10S3（idle_3 第 1 次） | idle_ref.png | 10 | 先 48/81（prop_colors 漏列，追蹤沒抓到槍）；補列 57e9a9f4 後 81/81、身體 0，抖動 5.38°；SMOOTH_PASSES=5（69c32263）後 PASS。玉子放行，omfue 3113eb97，交付 idle_3 |
| 4 | 18:17 | Fh_SaikaMagoichi_WalkS（walk 第 1 次，寫「快步小跑」） | ref_side_edit1.png | 6 | 出來是快走、不騰空；步幅 75.2 cm/s，雜賀 Jog 132.8（57%，要 85%）；接縫 2.53°；不過。巡檢：walk 不再送 Grok，等即夢，move 維持 Jog |
| 5 | 18:58 | Fh_SaikaMagoichi_Idle6S4（idle_2 第 2 次，最後一次；兩手和槍不動、只動頭視線重心） | idle_ref.png | 6 | 武器 41/41，但轉頭時上身跟著轉約 60°、左手跟槍外張，身體 10 格不符，抖動 4.6°；巡檢記已知限制（兩手固定握距），idle_2 維持綁 idle |

結論：idle_3 交付；idle_2 已知限制；walk 等即夢（walk 寫法改用 3658342b 的「慢跑」）。

### 本多 attack_2 重拍（巡檢 11-27 核准第 1 次；失敗原因不同可再 1 次；長槍組，B 逐字比對）

舊 Attack2 槍在出手中翻轉。新設計：雙手舉槍過頭蓄力，再從頭頂往前下方壓到胸口高度刺出，全程槍頭朝前、不翻轉。提示詞 72a601f7，keyframe d2a558ad（0.5 秒舉過頭）／abb49e14（1.0 秒前刺），ref 2240e5e4。

| 次 | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-27 | Fh_HondaTadakatsu_Attack2G（舉槍過頭後前刺） | 2 | **採用（片長 0.7 秒）**：槍不翻了。收槍時多一次舉槍，用片長 0.7 秒避開（取擷取格 9～38）。武器 8/8，最大差 3.1°；身體第 6、9 格記已知限制。玉子放行；omfue 537b32f1（lhcmp 0.006 cm／0.025°）；START_BLEND 拿掉 honda attack_2=false，正式 bake 從 idle@122 融入 8 格。起手修正：face-ramp −73.8→出手方向（起手髖差 0.0°），omfue 8ea3e547，HBFF hbff_1127d 通過，gitlink 2222557e。條件：A 實機看收招跳不跳、連段停不停頓，看得出問題就走第 2 次（提示詞 honda_a2/grok/Fh_HondaTadakatsu_Attack2G2_prompt.txt 305634a5，送前 B 比對）。實機 attack_2 連段兩次（A 錄影；連段在 idle 站約 0.47 秒屬正常攻速，回 idle 不跳，起手略快、不擋），玉子 11-27 實機放行；第 2 次不送（提示詞 0a9632e0 留檔未用） |

### 淺井 cast 重拍（巡檢 11-28 核准：每槽最多 2 次；katana2h，B 逐字比對）

CastG 記已知限制（weapon-in-mocap 65a0680d：豎刀時刃面要轉 130°，切換後雙手抱團）。巡檢條件：2 秒內、雙手刀不在胸前大幅轉刃、刀身方向全程一致；兩次都不過才維持舊 Fh_AsaiNagamasa_Cast（0.833 秒，11-18 bake，起手是舊 Idle@36）。不論成敗，淺井 cast 都要出交付影片（起手用 IdleG）。

| 次 | 時間 | 片名 | 秒 | 結果 |
|---|---|---|---|---|
| 1 | 11-28 01:16 | Fh_AsaiNagamasa_Cast2G（刀尖朝前凝神：刀身水平前指、刃朝下、不翻面；提示詞 62d7bf7d，第 1、3 段同 CastG，B 比對 ok；首格 asai-set/asai_ref.png，6 秒 480p；grok dir target/grok-video/20261128-011612_2d2c） | 6 | 生成。1.5～2.3 秒刀先斜上舉再放到水平前指，2.3～4.0 秒水平前指停住（刀側面整把看得到）；4.2 秒起兩手交叉、刀短暫指向鏡頭再豎起，提示詞的「往前一指」沒出現。試跑（--cut 不能剪到片尾，改 --last 96，retime 1.6:0.8 key 69）：色表缺項追蹤只抓到 33/181 格，補色表（138249ce）後重跑。玉子判辨識度不夠：刀尖只抬約 30°、腳位幾乎不動，俯視像 idle 在晃；片尾停在水平前指，沒回架式 |
| 2（最後一次） | 11-28 01:47 | Fh_AsaiNagamasa_Cast3G（凝氣突刺：刀尖抬 45° → 踏步水平前刺 → 收回架式；提示詞 32392b77，第 1、3 段同 Cast2G，B 比對 ok；reference_to_video 3 秒，首尾格 asai_ref.png，1280×720；grok dir target/grok-video/20261128-014750_8232） | 3 | 生成。刀兩度豎直過頭（0.5～0.75、1.4～1.6 秒）；0.9～1.3 秒弓步、刀柄在額頭前、刀身往後上斜（像霞之構），不是水平前刺；尾格回到架式。弓步和大幅舉刀在俯視下好認。不能用（katana2h 11-28）：兩段豎刀 edge reach phi 各跳一次（第 6→7 格 175°、第 21→22 格 135°），live 試跑雙手被抬到 1.36／1.07（原片 0.40／0.80）、武器 18/21（最大 70.6°）、身體 3/21；step 切換救回第 6 格，第 21 格武器仍差 70.7°、刃面一格翻 175°。兩次用完：淺井 cast 維持舊 Fh_AsaiNagamasa_Cast，記已知限制，起手換 IdleG 出交付影片 |

### 伊達 attack／critical 換自己的片（巡檢 11-28 預先核准：每槽最多 2 次；katana2h，B 逐字比對）

CriticalK、CriticalK2 用 HEAD 重跑仍是右前臂、右肘不符（原片肘伸直 158～170°，遊戲 73～125°）。AIM_ARM split50 讓武器 20→14/21；visuals twist ±20／±40 只轉手掌、手臂不變。B 11-28 查 diag：右肘在武器對準之前就被折（基礎 retarget 在手大幅前伸時折肘）。所以新槽提示詞都要求右手腕鎖死、右手肘彎曲，避開手臂打直。reference_to_video 3 秒，首尾格 date_sword_ref_k.png；第 1、3～5 段和 CriticalK2_as_sent 逐字相同，只換第 2 段動作。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| critical_2 | 1 | 11-28 00:47 | Fh_DateMasamune_Critical2KW（右肘彎起把刀抬到胸前、刀尖朝前上 → 肩肘下壓斜劈到腰前；提示詞 a351d60d；grok dir target/grok-video/20261128-004724_6e58） | 玉子放行（Critical2KW_b，RK 50）。第一次 add-to-game 的 lhcmp 第 18 格 109°：刃面 roll 剛好 180.0°，C++ FindBetweenNormals 挑錯轉軸；挪 RK、smooth 1.2 都不行。改 OmWeaponAim 繞刀身軸轉（omfue 69ae4eb5，巡檢同意；land 後要 build-only 才進 OmEditor.dll）。重匯後 lhcmp 61 keys 0.016 cm／0.136° 全過，omfue d05331aa；IdleK2 回歸姿勢逐 key 0 差。綁定交玉子 land，等 HBFF |
| attack_2 | 1 | 11-28 00:48 | Fh_DateMasamune_Attack2KW（肘後收 → 前推水平切出；提示詞 589e511b；grok dir target/grok-video/20261128-004835_1c05） | 不能用（玉子）：右臂打直、把刀慢慢往前上推，第 9～36 格刀幾乎停在同一斜角，沒有揮過的軌跡 |
| attack_2 | 2（上限） | 11-28 01:18 | Fh_DateMasamune_Attack2KW2（畫面平面內由下往前上撩斬，右肘微彎，「不要停在半空中慢慢推」；提示詞 85d2b165，送前送後 md5 一致；grok dir target/grok-video/20261128-011814_2a16） | 生成。軌跡清楚、在畫面平面內、整把看得到；起點是身體前下方，不是右腰後側；撩起時右臂接近打直（折肘風險）。試跑出手格 RK 28、retime 1.6:0.45，結果待補 |
| attack_3 | 1 | 11-28 02:42 | Fh_DateMasamune_Attack3KW（原地單手水平突刺，右肘微彎、手腕鎖死；提示詞 de9e8df7，第 1、3、4 行同 Attack2KW2，B 比對 ok；grok dir target/grok-video/20261128-024216_9225） | 不能用（玉子）：刀先舉到豎直再往前劈，和 attack_2、critical_2 同一條上下弧，俯視像同一招、不像突刺 |
| attack_3 | 2（上限） | 11-28 02:45 | Fh_DateMasamune_Attack3KW2（踏步水平突刺：刀全程水平不過肩，收到右腰側蓄勢 → 右腳踏步、手臂接近伸直刺出半個身長 → 停住 → 收回；提示詞 c1562fb2，第 1、3、4 行同 Attack3KW，B 比對時補回漏掉的「不要停在半空中慢慢推」；送前送後 md5 一致；首尾格 date_sword_ref_k.png；grok dir target/grok-video/20261128-024521_1e28） | 生成。0.5～0.75 秒收刀到腰側（1～2 格刀轉短、往鏡頭斜，追蹤要看），0.75～0.9 秒踏弓步水平刺到胸口高，1.0～1.5 秒停住，1.5～2.0 秒收回並站；水平直線軌跡和 attack_2／critical_2 分得開。RK 28、retime 1.6:0.45：武器 14/17（失敗第 6、9 格＝收刀往鏡頭斜），身體 12/17；玉子放行進遊戲：omfue 6fcd8b7a、綁定 47026b46、gitlink c9127bc6，HBFF 起手髖 +0°／肩 +1°；交付影片等 A 實機 |
| critical_3 | 1 | 11-28 03:19 | Fh_DateMasamune_Critical3KW（設計甲・刀槍連擊：踏步右手橫劈到腰前 → 左手舉槍到肩高、槍口朝前 → 開一槍、手腕小後座、無火光 → 收回首格架式；提示詞 b665562f，第 4 行同 Attack3KW2，B 比對 ok；首尾格 date_sword_ref_orange.png（31acc3f3，玉子指定）；送前送後 md5 一致、summary.json 實送與定稿一致；grok dir target/grok-video/20261128-031902_7e85） | 不能用：左手的槍全程垂在大腿外側沒舉起；右手的刀在第 4～5 格（8 fps）往上揮後變成一把綠槍，第 5～13 格右手伸直握著這把槍朝前，第 14 格又變回刀，之後收回架式。武器變形、舉槍換手，沒跑 pipeline |
| critical_3 | 2（上限） | 11-28 03:21 | Fh_DateMasamune_Critical3KW2（同 Critical3KW，只把手寫死：「紅手套右手握著橘色刀、刀還是刀」「藍手套左手（靠鏡頭這一側）舉起螢光綠槍開槍」，第 3 行開頭加「整支影片只有一把刀和一把槍…刀不會變成槍、右手從頭到尾不拿槍」；提示詞 3fb0fae2，B 比對 ok；送前送後 md5 一致、summary.json 一致；首尾格 orange 31acc3f3；grok dir target/grok-video/20261128-032150_f472） | 不能用，和第 1 次同樣失敗而且更糟：第 5～8 格（8 fps）轉身朝鏡頭、刀在第 8 格消失；第 9～15 格紅手套右手伸直握著刀變出來的綠槍；左手的槍全程垂在大腿外側。兩次用完，critical_3 維持借淺井 Critical3，列已知限制：Grok 在刀槍雙持時會把「舉槍開槍」接到持刀的右手上，文字寫死手和武器也擋不住，回報巡檢 |
| critical_3 | 救片 | 11-28 03:2x | Fh_DateMasamune_Attack3KW（attack_3 第 1 次那支，巡檢：先救現有片；改暴擊時間 RT 2.0:0.9、FROM 0.35、RK 32，不用 Grok） | 不收（玉子）：武器 19/21、最大 2.5°，但舉刀頂點第 18、21 格遊戲手臂抬 101°（原片 74°，手腕彎頂 70° 由肩補）；而且和 critical_2（Critical2KW）都是刀舉到頭部高度再往前下劈到腰前，後半段幾乎同一張圖，俯視看成同一招 |
| critical_3 | 3（巡檢加給，最後一次）＋關鍵格改圖 1 | 11-28 03:32／03:34 | Fh_DateMasamune_Critical3KW3（玉子定：水平大橫掃、左手槍不動；刀收到右腰後方刀尖朝後 → 踏步腰高水平從身後掃到左前方 → 停 → 收回；第 3 行例外句照 B 改成「經過身體右側、刀尖轉向畫面裡面」；提示詞 3904af32，B 比對 ok；0.9 秒關鍵格 Critical3KW3_kf0.9.png（image edit，提示詞 fcf66458，md5 c5d73b4a，grok dir target/grok-video/20261128-033241_e4e5，拳頭偏高、看起來像刺到底，B 同意用）；首尾格 orange 31acc3f3；送前送後 md5 一致、summary SAME、instruction keyframe at timestamp_s 0.9；grok dir target/grok-video/20261128-033450_17df） | 不收（玉子）：刀從頭到尾水平朝畫面左方，沒有往後蓄力、沒有橫掃，只是踏一步、手臂慢慢往前把刀遞出再收回，俯視比 attack_3 還弱、不像暴擊。刀槍沒換手（關鍵格防住了前兩次的刀變槍）。critical_3 維持借淺井 Critical3，記已知限制、驗收清單標「共用」，不再追加 |
| attack | 巡檢加給 1 次（最後一次） | 11-28 03:42 | Fh_DateMasamune_AttackKW（救片 AttackK2 卡在單手刀手腕彎曲 70° 上限：收刀段遊戲手臂抬 82°、原片 44°，玉子選不改 retarget、用加給的 1 次；腰高快速短切：拳頭收右腰側刀尖朝前下 → 腳不動、由前下往前上短弧到腰高水平 → 停 → 收回；不放關鍵格（巡檢同意）；提示詞 2ed635f3，第 1、4 行同 Critical3KW3，第 3 行換回 Critical3KW 原句，B 比對 ok；首尾格 orange 31acc3f3；送前送後 md5 一致、summary 一致；grok dir target/grok-video/20261128-034223_a420） | 不收（玉子）：0.4～0.9 秒反手把刀橫在胸前、刀尖朝後（畫面右方），0.25 秒和 1.0 秒刀正對鏡頭縮成一點，沒有往前切的軌跡；刀槍沒換手。attack 維持借淺井 Attack，記已知限制，不再追加 |
| critical | 巡檢加給 1 次（最後一次）＋關鍵格改圖 1 | 11-28 03:43／03:45 | Fh_DateMasamune_CriticalKW（救片 CriticalK 右肘解錯、卡手腕上限；玉子定畫面平面內踏步大弧斬：刀收右腰後方刀尖朝後下 → 右腳大踏步、刀經右腿旁往前畫半圈揮到胸高水平、右臂伸直 → 停 → 收回；提示詞 66228d1c，B 比對 ok；0.9 秒關鍵格 CriticalKW_kf0.9.png（image edit 提示詞 05e66037，md5 1518f207，拳頭到肩高、刀水平、大弓步，B 同意）；首尾格 orange；送前送後 md5 一致、summary SAME、keyframe at 0.9；grok dir target/grok-video/20261128-034514_ea36） | 有條件收（玉子）：前半段實拍成舉刀拉過右肩到頭後（違反提示詞、和 critical_2 相同），之後往下經右腿旁、大弓步平伸到肩高停住（辨識點），收招刀翻直。RK 27、retime 2.0:0.9：武器 17/21（失敗 15、21、54 是手抬太高，刀向差 ≤13°），左手槍 21/21；omfue 61e5ec93、綁定 1e6a1388、gitlink 4f5e59e7，HBFF 起手髖 +1°；A 實機 attack_3→critical 連續，玉子放行，已交付 |
| cast | 1＋關鍵格改圖 1 | 11-28 04:27／04:28 | Fh_DateMasamune_CastKW（巡檢 11-28 准 cast 2 次、關鍵格／image edit 各 1；玉子選方案 A 刀槍雙架：0～0.4 秒右拳胸口高把刀豎在身前、刀尖過頭頂，左手槍平舉肩高朝前 → 停到 1.0 秒 → 收回；提示詞 6cfaaaf7，B 比對 ok；0.4 秒關鍵格 CastKW_kf0.4.png（image edit 提示詞 f7a78ad2，md5 261ec272，刀紅手槍藍手、刀尖離畫面頂約 30 px、胸口轉約 3/4，B 同意）；首尾格 orange；送前送後 md5 一致、summary SAME、keyframe at 0.4；grok dir target/grok-video/20261128-042845_f13a） | 不能用：架式和握法對（刀紅手、槍藍手，沒換手），但 0.4～1.75 秒槍口上方半空多一隻漂浮的紅手套（握拳、沒有手臂）；0.25 秒刀彎成弓形和舉起的槍交叉。沒跑 pipeline |
| cast | 2（最後一次） | 11-28 04:31 | Fh_DateMasamune_CastKW2（同 CastKW，改「先豎刀、緊接著舉槍」，第 3 行開頭加正面手套句「右手戴紅手套握刀柄；左手戴藍手套握槍；兩手都連在他自己的手臂上，畫面中其他地方沒有任何手套」；關鍵格沿用 261ec272；提示詞 ecaae2fb，B 比對 ok；送前送後 md5 一致、summary SAME、keyframe at 0.4；grok dir target/grok-video/20261128-043127_048d） | 不能用（B 查證）：手和武器都對、沒有多出手套，0.4 秒到位後停到 1.6 秒，但刀往後倒約 45°。架式胸口轉約 3/4 朝鏡頭、兩臂在身前交叉，FlowHMR 身體第 6～39 格不符（第 24 格左肘 84° 對 122°、右肘 140° 對 104°），刀向差 20～25°（原片 59°、遊戲 82°）；glove_check 全片不確定是 SAM-3D-Body 手腕在交叉姿勢下估錯（比手套高 100～130 px）加整片多數決造成的誤判。沒有逐片修正開關。兩次用完，伊達 cast 維持借淺井 FangSlash，記已知限制 |
| idle_2 | 重拍 1 | 11-28 05:41 | Fh_DateMasamune_Idle6KW（巡檢 11-28：Idle6K 第 47 格扛刀上肩跳 21.7°、修不了，idle_2 重拍 2 次＋關鍵格 1；慢而小的發呆：上身正側面不轉、手腕鎖死、抬下巴斜瞄 → 刀尖小幅上抬一拳再放回 → 回架式；提示詞 36977f20，第 1、3、4 行同 Idle10K，B 比對 ok；首格 orange、6 秒 480p、不給末格、不放關鍵格；送前送後 md5 一致、summary SAME；grok dir target/grok-video/20261128-054121_f5dd） | 不能用：3～4.75 秒刀舉到豎直、再扛到右肩頭後，正是提示詞禁止的「扛上肩、舉過胸口」，動作大；其餘上身正側面、刀槍沒換手。沒跑 pipeline |

### 伊達刃面色帶重拍第一批（使用者 11-30「有需要就用 grok 生影片」，巡檢代決定分批；katana2h，B 逐字比對）

病根：伊達 KW 系列原片刀身整支橘色、只有刀尖青色，沒有照 11-21 的規則標刃面，6D 擬合翻面（C 類 5 支片偏 77～84°）；左手槍垂直貼腿被擋。第一批 1 次改圖＋2 支影片，各最多重試 1 次；過關（FlowHMR＋6D 刃面不翻面 ≥85% 格、輪廓 IoU 比現行多 0.1 以上、Critical3A 左拳不握刀柄）才送第二批 6 支（Idle6KW2、Attack3KW5、DashKW2、DeathKW、CriticalKW3、Critical2KW）。配色（B 建議，兩把不共色）：刀黃刃口／紫刀背／青刀尖，槍螢光綠身／下緣黑／洋紅槍口。提示詞在共用筆記 grok_date_*.txt。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| 參考圖 | 改圖 1 | 11-30 19:07 | date-sword/date_sword_ref_y.png（--edit-image date_sword_ref_k.png；提示詞 grok_date_refY_edit.txt md5 83ce225d，送前送後一致；圖 md5 e965f87c） | 可用：刀黃下紫上、分界清楚、加寬，刀尖青；槍綠身下緣黑、洋紅槍口。人物、握法、手腕和 ref_k 相同。槍沒有照提示詞往前離開大腿（仍垂直貼腿），不為此重試 |
| idle | 1 | 11-30 19:07 | Fh_DateMasamune_IdleKY（取代 IdleK2；reference_to_video 5 秒 720p，首尾幀 date_sword_ref_y.png；提示詞 grok_date_IdleKY.txt md5 970bd8bc，送前送後一致；片 md5 f94ef7f3） | 目視可用：正側面站定不轉身，黃刃口全程朝下、色帶清楚，左手握槍不動（槍仍貼腿）。待 B 跑 FlowHMR＋6D 判刃面 |
| critical_3 | 1 | 11-30 19:09 | Fh_DateMasamune_Critical3KY（取代 Critical3A；reference_to_video 3 秒 720p，只放首幀 date_sword_ref_y.png；提示詞 grok_date_Critical3KY.txt md5 8892ab69，送前送後一致；片 md5 658c91d5） | 目視可用：右手單手舉刀過頭 → 踏步劈到身前水平 → 停住，左手全程握槍、不碰刀柄；約 0.5 秒有一格刀朝鏡頭變細。待 B 跑 FlowHMR＋6D 判刃面 |

第一輪結果（B 11-30，私人試跑 `target/flowhmr/land/b-placeholder/ky/`，共用 baked／retargeted 未寫；上色登記 867a4a7c）：兩支都還沒過關，未接 formal。
- 刃面：現行 6D 用「手腕彎得少的一邊」選刃口上下，兩支整片選反（IdleKY 0/151、Critical3KY 0/72）。改成有色帶就用色帶決定（私人副本）後，IdleKY 151/151、Critical3KY 判得出的 72/72 全對，佔 91 格的 79%（19 格快速揮刀或刀朝鏡頭判不出）。要改共用 flowhmr_weapon6d.py，待巡檢同意。
- 輪廓 IoU：IdleKY 0.271（現行 IdleK2 0.23，只多 0.04）；Critical3KY 0.121（現行 Critical3A 0.54，變差）。角度對（主刀 19/21 在 10° 內），差在深度；手腕需求中位 81°、52 key 超過 70°，等第十二段握法偏移試驗再跑。
- Critical3KY 左手全程握槍、不握刀柄（過）；body 5 格不符（9、12、15、21、60）待看。槍：IdleKY 貼腿 6D 擬合失敗（IoU 0.04），Critical3KY 0.51；#l clip_pass 不過只因長度比例（未列 SIZE_RECORD_ONLY）。

第二輪（B 11-30，weapon-in-mocap 第十二段新做法＝主刀 6D 驅動＋握法偏移＋超限放鬆，刃面由色帶決定 0f5cc10e）：
- IdleKY 全過：刃面 151/151、輪廓 0.21→0.48（同一份新相機 6D 參考）、角度 40/40、前臂 0°。
- Critical3KY：刃面判得出 72/72（其餘 19 格照最近格補）、輪廓 0.18→0.40、身體不符 5→0、左手全程握槍；線追蹤角度 20→14/20。katana2h 看三格比對第 21 格：原片刀朝右上，新做法同，現行版水平朝左，掉格應是線追蹤錯。
- 是否用新做法接 formal：交巡檢決定。

### 伊達刃面色帶重拍第二批（巡檢 11-30：C 類主刀 4 支，各 1 次＋最多重試 1 次；katana2h，B 逐字比對 ok）

提示詞＝原片當初送 Grok 的「Motion and scene」段，只把配色句換成第一批的句子、拿掉「獨眼龍」兩處，動作一字未動（B 逐字比對 ok）。首幀 date_sword_ref_y.png（md5 e965f87c），720p；攻擊片不放末幀。送前送後提示詞 md5 一致。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| idle_2 | 1 | 11-30 20:49 | Fh_DateMasamune_Idle6KY（取代 Idle6KW2；reference 6 秒，首尾同 ref_y；提示詞 grok_date_Idle6KY.txt md5 b70eadd1；片 md5 e9ee17eb） | 目視可用但動作比提示詞大：中段刀尖抬到接近直立（提示詞只抬約 15°），前段臉稍微轉向鏡頭；刀全程在身前、色帶清楚。待 B 量 |
| attack_3 | 1 | 11-30 20:50 | Fh_DateMasamune_Attack3KY（取代 Attack3KW5；reference 3 秒，只放首幀；提示詞 md5 6fb5228a；片 md5 1b596705） | 目視可用：踏步水平前刺後停住，刀全程水平、色帶清楚，左手握槍 |
| Q | 1 | 11-30 20:52 | Fh_DateMasamune_DashKY（取代 DashKW2；reference 3 秒，只放首幀；提示詞 md5 b58fa77e；片 md5 0e2f64b3） | 目視可用：衝兩步、由右下往左上斜斬後停住 |
| death | 1 | 11-30 20:53 | Fh_DateMasamune_DeathKY（取代 DeathKW；reference 6 秒，只放首幀；提示詞 md5 6cc7eed0；片 md5 1686a70b） | 有瑕疵：約 0.6～0.75 秒一把同色帶的刀從畫面左邊飛進來刺中胸口（Grok 把「胸口被重擊」畫成飛刀），約 2～3 格；之後跪下、趴倒、刀平放頭前都照提示詞。先交 B 試追蹤，抓錯刀就用重試（改「被看不見的力量擊中、畫面裡沒有其他武器或飛行物」） |

第二批第一輪結果（B 11-30，私人試跑，起手 IdleK2@12）：主刀刃面全部由色帶判定、零翻面（Idle6KY 181/181、Attack3KY 91/91、DashKY 91/91、DeathKY 181/181）；6D 擬合 IoU 0.45／0.42／0.38／0.44；主刀逐格全過（61/61、15/15、12/12、36/36）。DeathKY 飛刀落在 bake 裁切外（從原片第 35 格開始），不影響，不重試。DashKY 副手槍追蹤失敗（89/91 格沿用前格，遊戲槍上下顛倒；共用追蹤器把亮綠槍當成陰影中的前臂），交巡檢決定修法，先不交。Idle6KY 主刀迴圈接縫刃面一格轉 3.57°，查清楚前先不交。

### 伊達 AttackKY（巡檢 12-01：AttackKW2 原片沒有一手刀一手槍；1 次＋必要時重試 1 次；katana2h，B 逐字比對 ok）

提示詞＝第 1 段照 Attack3KY（KY 配色句）、第 2 段動作和第 4 段攝影機照 AttackKW2 送出原文，第 3 段只改左手一句（全程握槍、往前離開大腿約一個拳頭、槍不貼大腿）。檔案 `grok_date_AttackKY.txt`（玉子筆記資料夾）md5 92658cba，送前送後一致。首幀 date_sword_ref_y.png（md5 e965f87c），reference 3 秒 720p，不放末幀。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-01 01:10 | Fh_DateMasamune_AttackKY（取代 AttackKW2；片 md5 e81fb524） | 目視可用：舉刀過頭、踏步往前下劈到腰高、刀水平停住，色帶清楚，左手全程握槍。拳頭在舉刀格略高過頭頂（提示詞說不過頭頂）；槍仍幾乎貼腿，沒照提示詞明顯離開。待 B 追蹤判讀 |

### 伊達爆擊重拍（第十三段第 1 項；巡檢 12-01 派工，使用者同意；每支最多 3 次；katana2h）

規格照 weapon-in-mocap.md 第十三段：右手單手握刀，刀身和前臂成一直線、不豎刀；左手全程握槍；正側面固定鏡頭、全身入鏡；慢動作（約三分之一速，進遊戲再加速）；刀刃黃邊、刀背紫邊。提示詞第 1 段照 AttackKY（KY 配色句），第 3 段改寫成單手握法、槍不離手、慢動作，第 4 段攝影機照 AttackKY。首格 date_sword_ref_y.png（md5 e965f87c），6 秒 720p，只放首格。送前、送後提示詞 md5 一致，grok_video summary 實送內容和定稿相同。提示詞檔放在玉子筆記資料夾；每次的影片和接觸表在 `target/flowhmr/land/katana-share/date_k/grok13/`。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| critical | 1 | 12-01 16:58 | Fh_DateMasamune_CriticalKY（取代 CriticalKW3；兩刀連招：前下劈接前上撩；提示詞 md5 64ea14bb；片 md5 8a1c5d8b） | 不用：拳頭舉到額頭、刀從拳頭垂下來，看起來像折腕；有一格刀尖指向鏡頭 |
| critical | 2 | 12-01 16:59 | 同上（拳頭改在肩膀高度、刀尖一律在拳頭前方；提示詞 md5 909f0703；片 md5 da8b3bab） | 不用：刀豎直、垂到拳頭下面，還繞到頭後面 |
| critical | 3 | 12-01 17:01 | 同上（動作改成大跨步弓步水平突刺，刀不高過肩膀；提示詞 md5 329cf32f；片 md5 1f0ac663） | **採用**：單手握刀、刀和前臂成一直線、刀全程水平，左手全程握槍，正側面，色帶清楚。沒有照提示詞先收手蓄勢 |
| critical_3 | 1 | 12-01 17:02 | Fh_DateMasamune_Critical3KY2（取代 Critical3A；刀先壓低指向前下方，再大踏步往前上撥到胸口高度、刀身水平；提示詞 md5 805935ed；片 md5 4538b95f） | **採用**：單手握刀、刀和前臂成一直線，左手全程握槍，色帶清楚。蓄勢時（約 1.3～1.7 秒）臉稍微轉向鏡頭，身體仍是側面 |

### 伊達戰鬥版重拍（weapon-in-mocap 第十五段；巡檢 12-02 派工，每支最多 4 次；B）

提示詞寫戰場搏殺情境（看不見的敵人在正前方、戰鬥架式、真實全速、砍穿、慣性帶走、左手自然擺動），不寫招式名，也沒有 demonstration／kata／practice／pose／slow／form 類的字。第 1 段配色句照 AttackKY14，人物描述改成兇狠；第 3、4 段照 AttackKY14，拿掉慢動作句和握法一直線句。首格 date_sword_ref_y.png（md5 e965f87c），image_to_video 6 秒 720p，真實速度。送前送後提示詞 md5 一致，summary.json 實送與定稿相同（8 次都 SAME）。提示詞、影片、接觸表在 `target/flowhmr/land/b-placeholder/combat15/`（`grok_date_<片>_try<n>.txt` 是該次實送版本）。巡檢補充：預備太長用剪的（起點落在出刀前 0.2／0.4 秒，預備段最多加速 2 倍），刀槍換手、普攻像直劈、砍完定格才重拍。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-02 21:54 | Fh_DateMasamune_AttackKY16（普攻 1 戰鬥版：連續右上往左下斜砍；提示詞 md5 9ceaf4df；片 md5 927bf921；grok dir target/grok-video/20261202-215446_175f） | 不用：有架式和踏步，但兩刀都把刀舉過頭、繞到頭後停 0.5 秒才劈，側面看是直劈，和爆擊 1 分不出來 |
| critical | 1 | 12-02 21:55 | Fh_DateMasamune_CriticalKY16（爆擊 1 戰鬥版：衝進去過頭重劈；提示詞 md5 814ecf2a；片 md5 a9ae0c94；grok dir 20261202-215543_9f06） | **候選 A**（剪 1.70～3.70 秒）：深弓步，0.2 秒內從頭後劈到地面，命中在剪片 0.44 秒，壓低後起身仰頭吼。衝刺發生在剪片起點之前；舉刀時刀繞到頭後停約 0.2 秒 |
| attack | 2 | 12-02 21:57 | 同上（改成拳頭只到右肩、刀不繞到頭後、拉刀和砍出連成一個動作；提示詞 md5 17be3b77；片 md5 181b6e6a；grok dir 20261202-215717_d8e3） | 不用：刀水平架在頭後停約 1 秒；結尾 5.5 秒起刀槍換手 |
| critical | 2 | 12-02 21:58 | 同上（衝刺和舉刀同時、拳頭停在額頭上方不停留；提示詞 md5 670168df；片 md5 4f0d0c31；grok dir 20261202-215835_8f46） | 不用：刀水平架在頭後停約 1.4 秒；劈到底後在低弓步定格約 1.3 秒 |
| attack | 3 | 12-02 22:00 | 同上（改成像甩鞭子的大圓圈、刀在右肩外側豎直；提示詞 md5 ad9f52f6；片 md5 f27bf8e8；grok dir 20261202-220004_5cfb） | 不用：前 2.75 秒架式不動；之後幾刀繞頭、再舉過頭、結尾架式定格，最好的一刀後面不到 2 秒片長 |
| critical | 3 | 12-02 22:01 | 同上（風車大圓圈；提示詞 md5 36f26a93；片 md5 7376b810；grok dir 20261202-220114_4c89） | 不用：2.0～2.25 秒出現圓環光效；左手的槍舉到刀柄旁、兩手靠在一起；劈完低弓步定格 2.5 秒 |
| attack | 4（上限） | 12-02 22:03 | 同上（回到第 1 次文字，加「起點右耳旁、終點左腰外側、拳頭不高過頭頂、斜線不是直劈」；提示詞 md5 acd23aa0；片 md5 e5f8daa8；grok dir 20261202-220327_56c9） | **候選 A**（剪 1.95～3.95 秒）：0.2 秒內出刀，命中在剪片約 0.35 秒，刀砍到左下方斜指地面，人被帶著往前走兩步，上身直立。舉刀仍高過頭（違反提示詞），剪片最後 0.1 秒開始下一刀的舉刀 |
| critical | 4（上限） | 12-02 22:04 | 同上（回到第 1 次文字，加「一到頭頂馬上劈下、前腳落地同時劈到底」；提示詞 md5 8dddb04d；片 md5 936b8e26；grok dir 20261202-220431_2604） | 不用：衝刺和舉刀同時、劈得很猛，但劈到底後低弓步定格 3 秒 |

兩支各用完 4 次。交付區 `0_動作預覽_還沒進遊戲\` 放 `普攻1_戰鬥版_候選A_原片2秒.mp4`（md5 41822883）、`爆擊1_戰鬥版_候選A_原片2秒.mp4`（md5 e2aa765f），2 秒正常速度連播兩次；舊的四個握把轉動預覽移到 `_工作資料_不用看\動作預覽_教學感_20261202\`。等使用者看動作，沒過動作關前不跑流程。

### 伊達連段重拍（weapon-in-mocap 第十五段補充：一段連砍三刀；巡檢 12-02 派工，每段最多 4 次；B）

一段 6 秒 = 三刀，每刀約 2 秒、刀不停、每刀餘勢接下一刀。普攻：斜砍→橫砍→反手上撩，腳步大致原地；爆擊：過頭重劈→大橫掃→踏步重斜劈，每擊踏步。第 1、3、4 段照 AttackKY16／CriticalKY16（第 3 段第 3 次起加「腰上沒有刀鞘、沒有第二把刀」）。首格 date_sword_ref_y.png（md5 e965f87c），image_to_video 6 秒 720p。送前送後提示詞 md5 一致，summary.json 實送與定稿相同（8 次都 SAME）。檔案在 `target/flowhmr/land/b-placeholder/combat15/`（`grok_date_<片>_try<n>.txt` 是該次實送版本）。自篩條件：三刀數得出來、節奏接近每刀 2 秒、方向不同、沒換手、沒定格或多餘走步。命中時間是影片內秒數，以 8 fps 接觸表目視估計。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-02 23:29 | Fh_DateMasamune_AttackComboKY17（普攻連段；寫「第 0～2／2～4／4～6 秒各一刀」；提示詞 md5 e4de215b；片 md5 d1065cc2；grok dir 20261202-232920_554e） | 不用：命中約 1.1／3.9／5.3 秒；2.4～3.4 秒刀架在腰前定住約 1 秒；上身轉向鏡頭；第三刀變成過頭劈，不是上撩 |
| critical | 1 | 12-02 23:30 | Fh_DateMasamune_CriticalComboKY17（爆擊連段；提示詞 md5 8f8f780b；片 md5 023905bd；grok dir 20261202-233031_c42b） | 不用：命中約 1.9／2.7／4.2 秒，三擊擠在一起；0.9～1.5 秒刀架頭上、左手舉槍朝前；4.3～4.9 秒弓步定住 |
| attack | 2 | 12-02 23:32 | 同上（改寫命中 0.5／2.5／4.5 秒、上撩由下往上、胸口不轉向鏡頭；提示詞 md5 daf82043；片 md5 eb72ba29；grok dir 20261202-233228_350f） | 不用：1.1 秒起腰間多出一把黑色刀鞘；1.25～2.25 秒刀橫在腰前定住約 1 秒 |
| critical | 2 | 12-02 23:33 | 同上（改寫命中 0.6／2.6／4.6 秒、刀不架在頭上、槍口朝下不前伸；提示詞 md5 3b9a75c9；片 md5 89ea5390；grok dir 20261202-233335_f420） | 不用：命中約 1.1／4.4 秒，第二擊看不出來；1.1～2.5 秒弓步定住；3.0～4.0 秒舉槍瞄準、刀架頭上；4.5 秒後定住到結尾 |
| attack | 3 | 12-02 23:35 | 同上（加「兩刀之間刀在身側畫半圓、沒有任何一格靜止」、腰上沒有刀鞘；提示詞 md5 64f0f1c4；片 md5 493b259f；grok dir 20261202-233512_978f） | 不用：命中約 0.8／2.4／5.0 秒（第三刀有上撩）；0.9～2.1 秒手臂前伸定住、2.5～4.1 秒刀橫在腰前定住約 1.6 秒 |
| critical | 3 | 12-02 23:36 | 同上（同樣加兩擊之間的動作、槍不出現在胸前；提示詞 md5 8cf60f49；片 md5 eb9ad6d4；grok dir 20261202-233611_f8db） | 不用：2.75～3.75 秒刀槍換手；1.6～2.4 秒、4.6 秒後都定住 |
| attack | 4（上限） | 12-02 23:37 | 同上（拿掉逐秒命中時間，改寫「每刀約 2 秒、砍完姿勢不維持超過一瞬間、兩刀之間小退半步再壓進」；提示詞 md5 efe3f98d；片 md5 aa6e9be0；grok dir 20261202-233758_e464） | 不用：命中約 1.7／3.6／5.4 秒；0.9～1.5 秒、4.4～5.25 秒刀架頭上；2.2～3.4 秒雙手交叉、槍朝前定住 |
| critical | 4（上限） | 12-02 23:39 | 同上（同樣改寫、加兩手不交換不靠在一起；提示詞 md5 60436ba0；片 md5 082b0e17；grok dir 20261202-233906_ee6b） | 不用：命中約 1.1／3.5／4.1 秒；1.1～2.0 秒弓步定住、2.25～3.25 秒雙手交叉舉槍、4.2 秒後蹲著定住到結尾 |

兩段各用完 4 次，沒有一次過篩：Grok 每次都把每刀之間的空檔拍成定格或架刀停住（0.6～1.8 秒），寫「不停」、寫兩刀之間的動作、拿掉時間點都沒改善。沒有切片、沒有交付；交付區的兩支「戰鬥版_候選A」沒動。

### 伊達六連重拍（weapon-in-mocap 第十五段補充三：連續六下、每下 1 秒；巡檢 12-03 派工，每段最多 4 次；B）

提示詞寫「連續不停的連砍、節奏快、一秒一刀」，刀來回交替（上一刀終點就是下一刀起點），沒有寫架式、蓄力、姿勢、停頓這類字。第 1、3、4 段照 AttackKY16／CriticalKY16，加「腰上沒有刀鞘、沒有第二把刀」。首格 date_sword_ref_y.png（md5 e965f87c），image_to_video 6 秒 720p。送前送後提示詞 md5 一致，summary.json 實送與定稿相同（6 次都 SAME）。檔案在 `target/flowhmr/land/b-placeholder/combat15/`（`grok_date_<片>_try<n>.txt` 是該次實送版本），切點用刀尖（青）＋紅手套的速度找最低格（`cutpts.py`）。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-03 01:05 | Fh_DateMasamune_AttackSix18（普攻六連；提示詞 md5 d4346db0；片 md5 d81b2d03；grok dir 20261203-010530_07cd） | 過篩（備用）：0.6～5.9 秒刀不停、沒換手、沒轉向，但只動手腕、幅度小，幾乎是同方向上下來回，人偏直立 |
| critical | 1 | 12-03 01:06 | Fh_DateMasamune_CriticalSix18（爆擊六連；提示詞 md5 0d57a8d1；片 md5 c212838b；grok dir 20261203-010629_f0f8） | 不用：第一劈後在弓步定住約 2 秒（1.0～3.0 秒），之後只劈一下 |
| attack | 2 | 12-03 01:08 | 同上（加「揮滿的大弧線、手臂伸展、不是只動手腕」「膝蓋深彎、身體壓低」；提示詞 md5 048852ac；片 md5 cf18df1b；grok dir 20261203-010809_b7cc） | **採用**：低架式、刀不停，切點影格 6／36／62／82／102／132，切出 5 下（原長 1.25／1.08／0.83／0.83／1.25 秒），132 之後只剩 0.5 秒不成一下。方向有橫、斜下、上撩混合，但不像提示詞那樣規則交替；2.25～2.75 秒刀上抬較慢 |
| critical | 2 | 12-03 01:09 | 同上（加「第一刀砍完不停在弓步、0～6 秒沒有任何一格停住」；提示詞 md5 94887935；片 md5 119ef6a2；grok dir 20261203-010917_83cb） | 不用：沒定格，但只砍四下、每下約 1.7 秒（要調 −40%），四下都是同方向斜劈；畫面左上角幾格有紅色殘影 |
| critical | 3 | 12-03 01:11 | 同上（加「第 1～6 秒各砍中一次」「刀不拉回肩膀蓄力、砍完不慢慢放下」；提示詞 md5 fea7de77；片 md5 f8ba1231；grok dir 20261203-011103_8593） | 不用：0.6～3.0 秒刀在身前小幅晃、只有一記過頭劈，4.4 秒後刀慢慢放下 |
| critical | 4（上限） | 12-03 01:12 | 同上（改回第 2 次文字，寫「每一下不到一秒、連砍八記」，第七、八刀接第二、三刀方向；提示詞 md5 d3bef371；片 md5 67999683；grok dir 20261203-011231_6f8e） | **採用**：0.3～4.9 秒連續過頭劈，切點影格 37／59／91／121，切出 3 下（原長 0.92／1.33／1.25 秒）；第一下從起始站姿開始長 1.375 秒（−27%）不用，4.95 秒後站直不動。三下都是過頭直劈，沒有橫掃、斜劈的變化 |

交付到 `0_動作預覽_還沒進遊戲\`：普攻六連／爆擊六連各一支整段（原速一次＋0.5 倍一次）、切片連播（切好調成 1 秒的各支依序接起來，播兩輪）、各支 `普攻_第1～5下_1秒.mp4`、`爆擊_第1～3下_1秒.mp4`（24 fps、每支 24 格，播兩次）。逐刀剪的 7 個檔移到 `_工作資料_不用看\動作預覽_逐刀剪_20261202\`。

### 伊達連砍不歸位重拍（weapon-in-mocap 第十五段補充四；巡檢 12-03 派工，每段最多 4 次；B）

提示詞寫「刀來回不停的連砍、上一刀砍到哪下一刀從那裡反方向砍回去、像畫 8 字、刀從不停下」，沒有架式、蓄力、歸位、收回、站回、原位、六下、每下這類字。第 1、3、4 段照 AttackKY16／CriticalKY16，加「腰上沒有刀鞘、沒有第二把刀」。首格 date_sword_ref_y.png（md5 e965f87c），image_to_video 6 秒 720p。送前送後提示詞 md5 一致，summary.json 實送與定稿相同（8 次都 SAME）。檔案在 `target/flowhmr/land/b-placeholder/combat15/`（`grok_date_<片>_try<n>.txt` 是該次實送版本），刀速最低格用 `cutpts.py`／`minima.py`（刀尖＋紅手套速度）找。篩片照補充三＋四：同一次生成至少三下連續可用、每下調到 1 秒不超過 ±25%、不歸位。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-03 01:19 | Fh_DateMasamune_AttackLoop19（普攻不歸位；提示詞 md5 55bc6e2e；片 md5 e1fddc5d；grok dir 20261203-011943_1bc3） | 不用：1.0 秒前是走步起手；之後上撩、下劈來回不歸位、全程側面，但刀速最低格 53／75／91／116 之間 75→91 只有 0.67 秒（要 +50%），連續可用只有兩下 |
| critical | 1 | 12-03 01:20 | Fh_DateMasamune_CriticalLoop19（爆擊不歸位；提示詞 md5 757e9acc；片 md5 9cc99cc4；grok dir 20261203-012047_c58b） | 不用：1.6～3.1、5.0～5.6 秒身體轉正對鏡頭；4.1～4.4 秒刀跑到左手 |
| attack | 2 | 12-03 01:22 | 同上（加「每一刀長度速度差不多、往下往上一樣快一樣大」；提示詞 md5 5a6f814c；片 md5 583beb6a；grok dir 20261203-012226_7f9b） | 不用：1.0～2.9、4.5 秒後胸口斜對鏡頭；2.0～2.9 秒刀豎在肩旁慢慢移動 |
| critical | 2 | 12-03 01:23 | 同上（加「髖和胸口始終朝左、前後換步、左手不碰刀」；提示詞 md5 3accd555；片 md5 a6acb2a6；grok dir 20261203-012329_6235） | 不用：3.4～3.9、5.6 秒後轉正對鏡頭；側面那段每刀 0.4～0.5 秒（要 +100%） |
| attack | 3 | 12-03 01:25 | 同上（改成刀在身體側面平面裡畫 8 字：右肩上方斜砍到前下方、反手撩回右肩上方，一來一回；提示詞 md5 0d699689；片 md5 4cbd50f2；grok dir 20261203-012504_2f6f） | 不用：不歸位、側面，但一刀只有 0.25～0.4 秒，像快速甩刀 |
| critical | 3 | 12-03 01:26 | 同上（側面平面裡斜劈→反手撩→齊腰橫掃→甩上右肩；提示詞 md5 0093f537；片 md5 4e24c234；grok dir 20261203-012601_63b4） | 不用：0～3.2 秒提著刀往前走、沒砍；4.0～4.4 秒刀垂在背後 |
| attack | 4（上限） | 12-03 01:28 | 同上（加「每一刀又大又沉、砍下撩上各將近一秒、不是快速抖動」；提示詞 md5 1fd74b30；片 md5 f0c9cb30；grok dir 20261203-012802_03d6） | 不用：仍是一刀 0.3～0.45 秒（刀速最低格 60／70／79／100／126），單刀要 +120% 以上；若一下＝一來一回（48／70／100／126，原長 0.92／1.25／1.08 秒）調幅在 ±25% 內，但每支含兩到三刀、不一致，沒照補充三切 |
| critical | 4（上限） | 12-03 01:29 | 同上（加「第一秒就砍出第一刀、不走路、刀不垂到背後」；提示詞 md5 a9e916c4；片 md5 1dbdaa98；grok dir 20261203-012911_2086） | 不用：1.5～2.4 秒刀橫架頭上停住、3.0～4.25 秒刀在前方低處停住、5.4 秒後低弓步停住；兩次都是過頭直劈，沒有橫掃、斜劈 |

兩段各用完 4 次，沒有一次過篩：普攻要嘛太慢不均（第 1 次）、要嘛一刀 0.3～0.4 秒太快（第 3、4 次）；爆擊不是轉向鏡頭就是停住、只會過頭劈。沒有切片、沒有交付；交付區上一輪（六連歸位版）的 12 個檔沒動。

### 伊達連砍砍殺版重拍（weapon-in-mocap 第十五段補充五；巡檢 12-03 派工，每段最多 4 次；B）

提示詞寫「敵兵一個接一個從畫面左方迎面衝來、一刀砍倒一個；整條右臂從肩膀揮出、轉腰發力、命中時手臂伸直手肘打開、砍穿；拳頭每刀移動很大距離、不是只轉手腕；不收刀、下一刀從停下的位置砍出；每砍倒一個往前壓半步、6 秒前進不超過一公尺半；攝影機正側面、始終朝畫面左方前進」，沒有 8 字、來回不停、轉刀、旋轉、快速、架式、歸位這類字。第 1、3、4 段照 AttackKY16／CriticalKY16，加「腰上沒有刀鞘、沒有第二把刀」。首格 date_sword_ref_y.png（md5 e965f87c），image_to_video 6 秒 720p。送前送後提示詞 md5 一致，summary.json 實送與定稿相同（6 次都 SAME）。檔案在 `target/flowhmr/land/b-placeholder/combat15/`（`grok_date_<片>_try<n>.txt` 是該次實送版本）。拳頭位移用 `fist.py`（紅手套位置，以第 0 格人物高 = 180 cm 換算），三格接觸表用 `csheet.py`。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-03 01:50 | Fh_DateMasamune_AttackKill20（普攻砍殺；提示詞 md5 76961110；片 md5 c47b7b74；grok dir 20261203-015002_1d5b） | 不用：大臂揮砍、不是轉刀，但砍完手臂伸直停住（1.4～3.1 秒約 1.75 秒、4.1～4.75、5.6 秒後） |
| critical | 1 | 12-03 01:51 | Fh_DateMasamune_CriticalKill20（爆擊砍殺；提示詞 md5 cf61b92c；片 md5 676e8346；grok dir 20261203-015113_2d81） | 不用：0.75 秒砍一刀後手臂伸直停到 3.25 秒，接著往前走到 5 秒 |
| attack | 2 | 12-03 01:52 | 同上（加「砍穿後刀不停在敵兵身上、手臂不停在前方、順勢揮過去、整段沒有任何一格停住、不走路」；提示詞 md5 76e0d212；片 md5 9d8ce51e；grok dir 20261203-015234_278a） | **採用**：切點 54／76／96／116／142，切出 4 下（原長 0.92／0.83／0.83／1.08 秒），拳頭每刀移動 69～97 cm，命中時手臂伸開，全程側面。第 4 下是從低處把刀舉回頭頂（命中格刀在頭上），比較像舉刀，確定可用的是前 3 下（斜劈下、往前上撩、往前下劈） |
| critical | 2 | 12-03 01:54 | 同上（同樣的不停住句；提示詞 md5 2dce50d8；片 md5 4c5b4981；grok dir 20261203-015404_31da） | 不用：4.5～5.1 秒轉身背對鏡頭並跳起；1.0～1.6、3.5～4.0 秒停住 |
| critical | 3 | 12-03 01:55 | 同上（橫掃改成只在身體前方掃過、雙腳不跳不轉圈；提示詞 md5 9010b6e5；片 md5 b1621464；grok dir 20261203-015553_9631） | 不用：0.9～1.75、3.1～4.4 秒手臂伸直停住；4.6～5.1 秒仍轉身跳起 |
| critical | 4（上限） | 12-03 01:57 | 同上（改用普攻第 2 次的寫法、加重力道；提示詞 md5 813b3340；片 md5 fbfc86ad；grok dir 20261203-015715_bb72） | 不用（最接近）：切點 48／70／89／109 原長 0.92／0.79／0.83 秒，但 1.5 秒附近背對鏡頭；第 2 下是往前刺出後伸直停約 0.35 秒；第 3 下是把刀往上舉、不是砍；上身偏直立、走步，沒有重砍感，也沒有橫掃 |

普攻切片、整段（原速＋0.5 倍）與接觸表放在私人資料夾 `combat15/kill20/`，等巡檢看過接觸表確認不是轉刀才交付；爆擊只做了最接近那次的接觸表。交付區沒動。

### 伊達橫 8 字連斬重拍（weapon-in-mocap 第十五段補充六；巡檢 12-05 派工，每段最多 4 次；B）

提示詞寫短：第 1 段照 AttackKY16／CriticalKY16 的外觀與配色（拿掉人物性格句），第 2 段一句情境＋一句招式（橫躺的 8 字連斬、左上往右下、繞上去、右上往左下，整條手臂加轉腰、不是只轉手腕；爆擊加「全力重擊、更大更重」），第 3 段追蹤條件（全身入鏡、淺灰單色背景、鏡頭固定、斜對鏡頭約 45 度、右手刀左手槍不換手、沒有刀鞘道具、不要光效）。不列禁用字、不寫秒數、不規定腳步與刀數。首格仍是 date_sword_ref_y.png（正側面，md5 e965f87c），image_to_video 6 秒 720p。送前送後提示詞 md5 一致，summary.json 實送與定稿相同（4 次都 SAME）。檔案在 `target/flowhmr/land/b-placeholder/combat15/`。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-05 11:45 | Fh_DateMasamune_AttackInf21（普攻橫 8 連斬；提示詞 md5 3d232711；片 md5 65d92a38；grok dir 20261205-114557_20ca） | 不用：人站直、全程正側面，手臂伸在肩高只轉手腕和前臂，是轉刀；「一開始轉成斜對鏡頭」沒有發生 |
| critical | 1 | 12-05 11:46 | Fh_DateMasamune_CriticalInf21（爆擊橫 8 連斬；提示詞 md5 397f68f7；片 md5 69a50aa5；grok dir 20261205-114639_dd66） | 不用：站直正側面，刀在頭上慢慢繞圈再往前放下，手臂以外幾乎不動 |
| attack | 2 | 12-05 11:47 | 同上（敵人改成從畫面左前方靠近鏡頭那側衝來、他轉身面向、全身投入、腳步跟著移動、身體壓低；45 度改成「因為敵人在左前方所以斜對鏡頭」；提示詞 md5 bc6c4ca1；片 md5 0a5874a2；grok dir 20261205-114753_08d4） | **挑這次**：1.0 秒起轉身斜對鏡頭、低重心寬站姿，刀在身前左右交叉畫橫 8 連斬，整條手臂跨過身體揮，沒定格、沒換手、沒多道具。身體轉得比 45 度多、接近正面；有幾段刀繞到頭邊、刀身朝鏡頭被壓短 |
| critical | 2 | 12-05 11:48 | 同上（同樣改法；提示詞 md5 990c512e；片 md5 3df35651；grok dir 20261205-114845_a42f） | **挑這次**：0～1.25 秒站著沒動，1.5 秒轉正面；2.6～5.0 秒大幅左右斜砍連斬、寬站姿，幅度比普攻大；5.25 秒後刀放低停住。身體同樣接近正面 |

兩段各用 2 次（上限 4 次，剩 2 次沒用）。接觸表在私人資料夾 `combat15/inf21/`（普攻 1.50～4.50 秒、爆擊 2.25～5.25 秒，每 3 格一張），等巡檢看過再切、再交付。交付區沒動。

### 伊達橫 8 字連斬 45° 首格重拍（weapon-in-mocap 第十五段補充七；巡檢 12-05 派工，每段最多 4 次；B）

新首格：`target/flowhmr/land/b-placeholder/combat15/ref45/date_sword_ref45_try1.png`（md5 8d0df2a5），由 date_sword_ref_y.png 用 `grok_video.lua --edit-image` 改圖（提示詞 `ref45/edit1.txt` md5 19a1215a，送前送後一致；grok dir 20261205-120435_df93）：同一人、同服裝與手套、刀槍配色不變，改成朝畫面左前方、約 3/4 正面（看得到胸口和右手的刀），刀朝前方、左手槍垂下槍口朝地。姿勢偏站直、膝蓋只微彎。提示詞照補充六寫短，情境改成「連斬正前方的敵人、刀在身體正前方畫橫 8」，追蹤段加「鏡頭固定不動、他始終面對同一個方向（和參考圖一樣朝畫面左前方），胸口、髖、腳尖和視線都朝著前方的敵人」；爆擊加「每一刀往前踏一步、身體壓低、全身重量帶刀、比普攻大得多重得多」。image_to_video 6 秒 720p，送前送後提示詞 md5 一致，summary.json 實送與定稿相同（5 次都 SAME）。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-05 12:05 | Fh_DateMasamune_AttackInf22（普攻橫 8，45° 首格；提示詞 md5 dd46fdb3；片 md5 ea23ea8b；grok dir 20261205-120520_19e2） | 不用：面向守住，但人站直、腳和腰不動，只有手臂揮；2.4～3.0 秒刀扛在肩上停住 |
| critical | 1 | 12-05 12:06 | Fh_DateMasamune_CriticalInf22（爆擊橫 8，45° 首格；提示詞 md5 cf38e86e；片 md5 e6df798b；grok dir 20261205-120613_f3d4） | 不用：寬站姿，但 1.4～2.75、5 秒後刀停在肩後；中段胸口轉向鏡頭 |
| attack | 2 | 12-05 12:07 | 同上（加「又快又狠、腳步腰和全身跟著每一刀動、刀不扛在肩上」；提示詞 md5 4e64209f；片 md5 50cfc606；grok dir 20261205-120729_9078） | 不用：前段刀在頭後繞大圈，3 秒後只在低處小幅左右擺，橫 8 不明顯 |
| critical | 2 | 12-05 12:08 | 同上（同樣加句；提示詞 md5 07879fea；片 md5 0bab3b00；grok dir 20261205-120825_b424） | **挑這次**：面向一直維持斜對鏡頭，刀從右上砍下、交叉到左肩再砍回來，看得出橫 8，邊砍邊踏步往前。上身偏直立、像走步，和普攻的重量差別不明顯；2.0～2.75 秒刀放下偏慢；4.1 秒刀朝鏡頭 |
| attack | 3 | 12-05 12:09 | 同上（加「刀從右肩高處斜砍到左腰、再從左肩高處斜砍到右腰，交叉弧線在胸口前方；邊砍邊小步往前、身體壓低」；提示詞 md5 aa3926a7；片 md5 63582d78；grok dir 20261205-120941_0f84） | **挑這次**：面向維持斜對鏡頭、低架式，刀在胸前左右交叉斜砍、看得出橫 8，沒定格、沒換手。弧線偏小、貼近身體，5.5 秒附近刀朝鏡頭被壓短 |

普攻用 3 次、爆擊用 2 次（上限各 4）。接觸表在私人資料夾 `combat15/inf22/`（兩段都取 2.75～5.75 秒、每 3 格一張），等巡檢看過再切、再交付。交付區沒動。

巡檢 12-05：普攻第 3 次放行交付（`普攻橫8_面向修正_*`），爆擊第 2 次上身直立、比普攻輕不交；爆擊用剩下 2 次重拍，提示詞只把重量寫出來。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| critical | 3 | 12-05 12:12 | Fh_DateMasamune_CriticalInf22（重量句改成「架式壓得很低、每一刀往前踏一大步、整個身體的重量砸下去、刀從頭頂上方一路砍到膝蓋以下的大弧線」；提示詞 md5 05975dfb；片 md5 4022c3ba；grok dir 20261205-121223_34f4） | 不用：動作變重（低架式、交叉大幅砍），但 Grok 把提示詞裡的「∞」畫成白色符號，整段疊在他腰前 |
| critical | 4（上限） | 12-05 12:13 | 同上（只拿掉「（∞）」、追蹤段加「畫面上不要出現任何符號、線條或文字」；提示詞 md5 1bc6dc9c；片 md5 71c013da；grok dir 20261205-121330_761f） | **挑這次**：深弓步、刀從頭頂劈到膝下，明顯比普攻重，面向守住、沒換手。但每刀幾乎都是頭頂往前下方劈、再舉回頭頂，左右交叉的橫 8 不明顯；劈到底後在低處停 0.4～0.75 秒；4.25～4.4 秒刀尖貼地、和前腳交疊 |

爆擊 4 次用完。接觸表在 `combat15/inf22/爆擊橫8_加重_接觸表.jpg`（2.75～5.75 秒），第 3 次另做一張看符號疊圖（`爆擊橫8_加重_第3次符號疊圖_接觸表.jpg`）。爆擊先不交付。

### 伊達砍 Q 彈柱子重拍（weapon-in-mocap 第十五段補充八；巡檢 12-05 派工，參考圖最多 3 次、每段最多 4 次；B）

首格參考圖：拿 `combat15/ref45/date_sword_ref45_try1.png` 用 image edit 加一根橘色 Q 彈橡膠柱子。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| 參考圖 | 1 | 12-05 14:11 | date_pillar_ref（「在他面對的方向、一個刀身遠、刀尖再過去一點」；提示詞 md5 8b41c8b1；圖 md5 df426229；grok dir 20261205-141122_8b96） | 不用：柱子放到他身體正前方（擋住腿和軀幹），而且太細 |
| 參考圖 | 2 | 12-05 14:11 | 同上（改成「畫面左側空白處、刀尖左邊留一段背景、不和人重疊、約軀幹三分之二寬、頂端到胸口」；提示詞 md5 d7f82dbb；圖 md5 5e87125d；grok dir 20261205-141157_bc7e） | **挑這張**：柱子在畫面左側、不擋人和刀，橘色素面不透明。人物整體往右移了一點，柱子頂端略高於胸口 |
| attack | 1 | 12-05 14:12 | Fh_DateMasamune_AttackPillar23（踏一步靠近、身前橫 8 斜砍連砍柱子、柱子凹晃彈回不斷不倒；提示詞 md5 95434197；片 md5 bab2bcdd；grok dir 20261205-141238_6c30） | 不用：刀大多頂在柱子上推（1.0～2.25、3.25～4.75 秒刀一直貼著），真正砍下去只有 3.0、5.5 秒兩刀，而且是舉回頭頂再劈 |
| critical | 1 | 12-05 14:13 | Fh_DateMasamune_CriticalPillar23（同上但重砍、低架式、柱子大幅彎下去再彈回、不舉回頭頂；提示詞 md5 f1a2fc68；片 md5 cd40fccd；grok dir 20261205-141328_7d50） | **挑這次**：4 刀都確實打中，柱子每刀都大幅彎曲再彈回（1.00、2.33、3.75、5.25 秒接觸），沒穿模、面向守住。但刀碰到後壓著柱子 0.5～0.75 秒才離開；每刀之間舉回頭頂（1.75～2.25、3.08～3.5、4.5～5.08 秒）；柱子是往他這邊彎 |
| attack | 2 | 12-05 14:14 | 同上（改成「打中瞬間被彈開、順勢從柱子旁邊揮過去、從下方繞上來，每刀約半秒，不貼著推」；提示詞 md5 bcff9718；片 md5 c3cb22b7；grok dir 20261205-141442_b8af） | 不用：刀直接穿過柱子（1.0～1.5、2.25、5.0 秒刀身出現在柱子另一側），柱子只微微晃 |
| critical | 2 | 12-05 14:15 | 同上（重砍版同樣改成彈開、從下方繞一大圈；提示詞 md5 58359e54；片 md5 af9152da；grok dir 20261205-141537_da09） | 不用：同樣穿模（1.25～1.5、2.25、3.25～3.5、4.75 秒），柱子只小幅傾斜，4.0～4.25、5.0～5.25 秒仍舉回頭頂 |
| attack | 3 | 12-05 14:17 | 同上（改成「刀被柱子的彈力彈回來，順著彈回的力道換邊砍下一刀，6 秒砍六刀；刀是實體，絕不穿過柱子」；提示詞 md5 7eea4744；片 md5 44df1067；grok dir 20261205-141707_7041） | 不用：兩刀之間刀往下繞再上來，最像 8 字連砍，約砍中 5 刀，但柱子反應小（頂端偏移 36～76 像素），1.75、2.75、3.75 秒刀尖像穿過柱子 |
| critical | 3 | 12-05 14:18 | 同上（重砍版同樣用彈回換邊；提示詞 md5 c8eee265；片 md5 6d966d35；grok dir 20261205-141802_1f0a） | 不用：柱子大彎 3 次，和第 1 次差不多，但 2.75～3.0、4.5～5.0 秒仍把刀舉高 |
| attack | 4（上限） | 12-05 14:19 | 同上（柱子反應改成「被打得明顯彎過去一大截、大幅搖晃、再彈回來」；提示詞 md5 a7697b8b；片 md5 e69526b4；grok dir 20261205-141917_3e9b） | **挑這次**：4 刀打中（0.92、2.42、4.33、5.33 秒接觸），柱子每刀往外彎 86～110 像素再彈回，面向守住。但第 1、2 刀打中後刀貼著柱子 0.6 秒、1.1 秒；每刀前把刀拉到右肩後方蓄力（0.5～0.75、2.0～2.25、3.75～4.0、5.0 秒）；0.92～0.96、3.5～3.6 秒刀尖像穿過柱子 |
| critical | 4（上限） | 12-05 14:20 | 同上（加「刀始終不高過頭頂」；提示詞 md5 95cf895c；片 md5 16539b20；grok dir 20261205-142010_93f7） | 不用：有從下方繞上來（2.75、4.75 秒），但第 1 刀壓著柱子 1.2 秒（1.33～2.5 秒）、3.5～4.25 秒刀穿過柱子、3.1～3.3 和 5.25～5.5 秒仍舉高，第 3 刀到片尾還沒砍完，完整的只有 2 刀 |

參考圖用 2 次、普攻 4 次、爆擊 4 次，全部用完。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/pillar23/`：`普攻砍柱子_第4次_*`、`爆擊砍柱子_第1次_*`。沒切片、沒跑動補、交付區沒動，等巡檢看過接觸表再決定。

### 伊達砍斷柱子＋瞬間重生重拍（weapon-in-mocap 第十五段補充九；巡檢 12-05 派工，每段最多 4 次；B）

首格沿用 `combat15/pillar23/date_pillar_ref_try2.png`（md5 5e87125d），不重做。

| 槽 | 次 | 時間 | 片名 | 結果 |
|---|---|---|---|---|
| attack | 1 | 12-05 15:05 | Fh_DateMasamune_AttackCut24（左右交替斜砍、一刀砍斷穿到另一側、斷半截消失、柱子瞬間重生、反方向砍回來；提示詞 md5 5e0dc3fa；片 md5 9cce9c77；grok dir 20261205-150505_3218） | 不用：砍斷 3 次（約 1.25～1.5、4.0、5.5 秒），但都從右上往下砍、沒有交替；0.75～1.25 秒刀貼在柱子上；3.25～3.75、4.75～5.25 秒舉回頭頂；最後一刀後柱子沒長回來 |
| critical | 1 | 12-05 15:05 | Fh_DateMasamune_CriticalCut24（同上，重砍、低架式、大弧線、不舉回頭頂；提示詞 md5 89bc8898；片 md5 9949129a；grok dir 20261205-150559_6c9e） | **挑這次**：砍斷 3 次（0.96、3.08、5.00 秒接觸），柱頂被砍飛、柱子當格就恢復完整，單手握刀、面向守住。但三刀都是由上往下、同一側起手；每刀砍斷後刀擱在柱頂 0.6～0.75 秒（1.0～1.75、3.08～3.75、5.0～5.75 秒）；2.5～2.92 秒舉回頭頂；斷頭在地上滾到 3.83 秒才消失 |
| attack | 2 | 12-05 15:07 | 同上（改成「正手、反手交替：第一刀右上往左下停在左下方，第二刀反手從左下往右上，砍完刀就在下一刀起點、不舉到頭頂」；提示詞 md5 88e41d15；片 md5 06965ab2；grok dir 20261205-150726_6c34） | 不用：3 刀真的砍穿、柱子斷成兩截（1.25、3.25、4.75 秒），但每刀都從右肩起手；斷掉的柱子堆在地上（2.0～2.25、3.75～4.0、5.5～6.0 秒），最後一刀後沒有重生 |
| critical | 2 | 12-05 15:08 | 同上（重砍版同樣改正手、反手交替；提示詞 md5 1a616db9；片 md5 1691da42；grok dir 20261205-150815_77d7） | 不用：1.5～2.5、5.0～6.0 秒刀擱在柱子上，3.5～4.25 秒舉回頭頂 |
| attack | 3 | 12-05 15:09 | 同上（改成上下交替：「從上往下斜劈砍斷，下一刀從下方往上斜撩砍斷，斷掉的柱子不留在地上」；提示詞 md5 b3906ce4；片 md5 cf13296e；grok dir 20261205-150943_31ad） | **挑這次**：砍斷 3 次（1.50、3.42、5.33 秒接觸），柱頂被砍飛、柱子當格就恢復完整，刀砍完一路揮到下方。但沒有往上撩，三刀都是由上往下；刀切過柱子花約 0.5 秒（1.42～2.08、3.42～4.17、5.33～6.0 秒）；1.17～1.33、2.75～3.25、4.75～5.17 秒舉回頭頂；柱子底部會掉一小片，約 0.5 秒才消失 |
| critical | 3 | 12-05 15:10 | 同上（重砍版同樣上下交替；提示詞 md5 f10c6c9c；片 md5 4192b53e；grok dir 20261205-151039_7916） | 不用：1.25～2.5 秒刀擱在柱子上，只有 4.75 秒砍斷一次，斷塊留在地上 |
| attack | 4（上限） | 12-05 15:12 | 同上（改成「右肩上方往左下、手臂交叉到左肩上方往右下，砍出 X 字」；提示詞 md5 35d92f0f；片 md5 fd4c7b57；grok dir 20261205-151208_a2ec） | 不用：每刀都把刀舉過頭頂（1.25～1.75、2.5～2.75、3.5～4.25、5.5～5.75 秒），柱子被砍矮後沒長回原高度 |
| critical | 4（上限） | 12-05 15:13 | 同上（重砍版同樣 X 字；提示詞 md5 aec999c1；片 md5 035693ee；grok dir 20261205-151305_70c3） | 不用：1.5 秒斜斬上半截掉落、砍斷感最強，但完全沒重生（柱子越砍越矮）；2.5～3.25 秒藍手套也握上刀柄；3.75～4.25 秒刀擱在殘柱上；2.75～3.25、5.0～5.25 秒舉回頭頂 |

普攻、爆擊各 4 次用完。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/cut24/`：`普攻砍斷_第3次_*`、`爆擊砍斷_第1次_*`。兩支都沒有做到左右交替，爆擊還有刀擱在柱頂的問題。沒切片、沒跑動補、交付區沒動，等巡檢看過接觸表再決定。

### 兩人單手刀打戲 10 支（weapon-in-mocap 第十五段補充十；巡檢 12-07 派工，上限 16 次；B）

文字生影片（image_gen 起始圖＋image_to_video），10 秒 720p，不用參考圖。共用 `scripts/grok_video.lua` 的固定限制是「單人」，這輪用私人包裝 `combat15/duel10/gv_duel.lua` 讀進原文、只把限制換成「兩人、各單手一把刀、全身入鏡、鏡頭固定、不見血、沒有字幕符號」，回合上限 6→10，共用檔沒改。提示詞都是同一句開頭「兩名劍士在空曠的庭院裡，各自單手握一把日本刀互相砍殺，打得激烈真實。」再加一句差別；送出前後 md5 一致，summary.json 的 prompt 都相同、seconds 10。

| 槽 | 次 | 時間 | 差別句（提示詞 md5） | 結果 |
|---|---|---|---|---|
| 01 | 1 | 12-07 01:02 | 兩人同時衝上前，刀對刀正面硬碰硬連續對砍（7edc120d；grok dir 20261207-010208_5332） | 失敗：回合用完（載入說明＋路徑重試），只出起始圖、沒出影片 |
| 01 | 2 | 12-07 01:04 | 同上（回合上限改 10；片 md5 2965abbd；20261207-010351_2eb1） | 留：10.04 秒 |
| 02 | 1 | 12-07 01:05 | 一人猛攻，另一人擋下後立刻反砍回去（9def7114；bcf3a2cf；20261207-010533_eee8） | 留 |
| 03 | 1 | 12-07 01:07 | 一人邊退邊擋，另一人一路追著砍（ab249d7d；cc7398fa；20261207-010655_837a） | 留 |
| 04 | 1 | 12-07 01:09 | 兩人繞圈對峙找空檔，突然出刀交鋒後再拉開距離（12370ce0；1e0ba38f；20261207-010904_91c0） | 留 |
| 05 | 1 | 12-07 01:11 | 兩人貼身纏鬥，刀身相抵、互相推擠、近距離劈砍（c412a429；20261207-011042_8ab8） | 失敗：Grok 讀不到自己剛產生的起始圖（image reference not readable），沒出影片 |
| 05 | 2 | 12-07 01:25 | 同上（d0f1db66；20261207-012506_a54b） | 留 |
| 06 | 1 | 12-07 01:13 | 先由左邊的人進攻，攻勢被擋住後換右邊的人進攻，來回互換（622bf9fa；130c7228；20261207-011312_c765） | 留 |
| 07 | 1 | 12-07 01:15 | 兩人用側步和閃身躲開對方的刀，再趁空檔反砍（3a1e2eb3；263938d2；20261207-011525_2a2e） | 留 |
| 08 | 1 | 12-07 01:17 | 兩人拉開距離後同時衝鋒、錯身互斬，再回身繼續砍（5d54fc95；39f13b5a；20261207-011651_1e71） | 壞片：4.7～4.9 秒兩人衣服顏色互換（人物身分跳掉） |
| 08 | 2 | 12-07 01:25 | 同上（1eb7243e；20261207-012534_3d40） | 不用：兩人同色衣服，4.0～4.7 秒錯身時身體重疊成一個人、3.9～4.3 秒刀看不見 |
| 08 | 3 | 12-07 01:28 | 同上（f742087a；20261207-012735_9733） | 留：沒有錯身，衝鋒對斬兩回 |
| 09 | 1 | 12-07 01:20 | 一人把對方逼到退無可退，對方奮力掙脫後反攻（f1e8168b；895a09be；20261207-011952_a569） | 留 |
| 10 | 1 | 12-07 01:22 | 兩人用短促快速的連續斬擊交手，刀來回不停（d829bdae；957ef38b；20261207-012136_0987） | 留 |

生成 14 次（上限 16）：沒出影片 2 次、壞片 1 支、不用 1 支。留下的 10 支都是 10.04 秒（241 格，24 fps，1280×720），放在私人資料夾 `combat15/duel10/`，檔名 `打戲01_…mp4`～`打戲10_…mp4`，各附 0.5 秒一格的接觸表。動作好壞沒有代為篩選。沒切片、沒跑動補、交付區沒動。

### 兩人單手刀互砍、不卡刀試片（weapon-in-mocap 第十五段補充十一；巡檢 12-07 派工，後更正為只做 2 支、上限 4 次；B）

照補充十用私人包裝 `combat15/duel10/gv_duel.lua`（複本在 `combat15/slash11/`），文字生影片 10 秒 720p。送出前後提示詞 md5 一致，summary.json 的 prompt 都相同。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 01 | 1 | 12-07 21:19 | 「…各自單手握一把日本刀互相砍殺，像遊戲角色互砍一樣沒有碰撞：每一刀都全力砍到底，刀直接砍過對方身體、一點都不停，兩把刀從不相碰；被砍的人不倒…整段一直在砍。」＋「兩人輪流，一人一刀。」（md5 5963c323；片 md5 b420ac40；grok dir 20261207-211947_4d5b） | 不留：兩人隔著距離，前 5 秒輪流在空中揮刀、沒砍到對方；5.25～10 秒兩把刀交叉架住不動（卡刀約 4.75 秒） |
| 02 | 1 | 12-07 21:19 | 同上開頭＋「兩人同時出刀，對著對方身體互砍。」（md5 c8a4ade5；片 md5 a77d5cf1；20261207-211948_3df1） | 不留：兩人隔著距離，1.0～3.0、5.0～7.0、8.75～10 秒兩把刀交叉架住 |
| 01 | 2 | 12-07 21:22 | 改寫：「兩名武士面對面站得很近，伸手就碰得到對方…兩人輪流，一人大力斜砍一刀，刀從對方肩膀砍進去、穿過胸口從腰側出來，像遊戲角色一樣刀穿過身體一點都不停；被砍的人身體晃一下，不見血、沒有傷口，接著換他砍回去。出刀時另一人的刀垂在身側不動。整段一直輪流砍。」（md5 2e99c3c6；20261207-212230_6b17） | 失敗：Grok 讀不到自己剛產生的起始圖（image reference not readable，重試 3 次），沒出影片 |
| 02 | 2 | 12-07 21:22 | 同上改寫，「一人連續大力斜砍三刀」（md5 5df516f7；片 md5 6b063e38；20261207-212231_e30b） | 不留：兩把刀沒再架在一起，但動作慢、像比劃；1.25～2.25 秒左邊的人刀伸到對方胸前停約 1 秒，5.75～6.5 秒右邊的人刀豎在對方身前約 0.75 秒，都超過 0.3 秒 |

4 次用完，沒有合格片。「互相砍殺」類寫法 Grok 一定生成拉開距離、架刀；改成「站很近、輪流砍、另一人刀垂著」後不再架刀，但刀會停在對方身前、沒有砍到底的揮砍。接觸表（0.25 秒一格）在私人資料夾 `combat15/slash11/`：`g01_1.jpg`、`g02_1.jpg`、`g02_2.jpg`。沒切片、沒跑動補、交付區沒動，等巡檢決定下一步。

### 一刀一個／連續斬卷藁（weapon-in-mocap 第十五段補充十二；巡檢 12-07 派工，每版最多 2 次、總上限 4 次；B）

私人包裝 `combat15/cut12/gvA.lua`、`gvB.lua`：讀共用 `scripts/grok_video.lua` 原文，把單人限制換成「主角單手一把刀、全身入鏡、鏡頭固定、不見血、沒有字幕符號」（甲版另加敵人不擋刀），回合上限 10，共用檔沒改。10 秒 720p。送出前後提示詞 md5 一致，summary.json 的 prompt 都相同。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 甲 | 1 | 12-07 21:27 | 「一名劍士單手握一把日本刀站在空曠庭院的中間，敵人一個接一個從左右衝上來。他每一刀全力砍到底，砍中的敵人當場倒地，刀不停，順勢轉身砍下一個，一刀一個，整段一直在砍。敵人手上沒有刀、不擋他的刀。不見血、沒有傷口。」（md5 ef8ae7f4；grok dir 20261207-212721_96b9） | 失敗：Grok 讀不到自己產生的起始圖（重試 3 次），沒出影片；起始圖從 Grok 工作資料夾撈出存為 `startA_3.jpg` |
| 甲 | 2 | 12-07 21:30 | 同上，改用 `startA_3.jpg` 當第一格（image_to_video；片 md5 ed3b27e2；20261207-212953_f80f） | **挑這次**：砍倒 3 人（1.6～2.0 秒往上撩、5.0～5.3 秒斜劈、7.0～7.3 秒橫砍），沒有架刀。停刀：1.96～2.7 秒刀舉在頭上不動；5.3～6.0 秒刀抵在第二人身上、6.0～6.8 秒刀平舉在半空；7.3～8.7 秒刀抵在第三人頸部跟著他倒下約 1.4 秒；8.8～10 秒沒有敵人、站著不動 |
| 甲 | 3 | 12-07 21:31 | 改寫「每一刀都快速全力揮過去、砍到底，刀不停在敵人身上也不舉著停在空中…」（md5 f8b13d49；20261207-213137_f81d） | 誤送（超過每版 2 次）：送出後立刻停掉程序，沒出影片，不計入結果 |
| 乙 | 1 | 12-07 21:27 | 「試斬：空地上一排直立的草蓆卷，一名劍士單手握一把日本刀，邊往前走邊一刀一根斜著砍斷，左上往右下、右上往左下交替，每一刀全力揮到底不停，每根草蓆卷都乾淨斷成兩截、上半截滑落。」（md5 fa880591；片 md5 6aa64e11；20261207-212722_35cb） | 不用：草蓆卷大多整根被推倒、沒斷成兩截；前 2.5 秒沒出刀；4.7～5.5、7.5～8.0、9.3～10 秒刀平舉不動；草蓆卷數量前後會變 |
| 乙 | 2 | 12-07 21:32 | 改寫「…每一刀都快速揮過去不停，草蓆卷被斜斜切成上下兩截：上半截沿著切口滑落，下半截還立在原地。」，第一格用乙第 1 次的首格（md5 f715b952；片 md5 cd088f27；20261207-213138_ba6d） | **挑這次**：砍斷 4 根（2.5、4.7、6.3、8.2 秒），上半截飛落、留下中間的木樁。停刀：3.3～3.8、5.3～5.8、7.1～7.5、9.0～10 秒砍完刀平伸在半空不動；前 1.8 秒站著沒出刀；沒有明顯左右交替 |

原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/cut12/`：`一刀一個_第2次_*`、`連續斬卷藁_第2次_*`。兩支都還有砍完刀停住超過 0.3 秒的段落，但沒有架刀。沒切片、沒跑動補、交付區沒動，等巡檢看過再決定。

### 站定斬卷藁＋刀光（weapon-in-mocap 第十五段補充十三；巡檢 12-07 派工，每支最多 2 次、總上限 4 次；B）

私人包裝 `combat15/wave13/gvN.lua`、`gvH.lua`（同補充十二的單人版限制，共用檔沒改），10 秒 720p。送出前後提示詞 md5 一致，summary.json 的 prompt 都相同。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 普通 | 1 | 12-07 21:44 | 「側面視角，一名劍士單手握一把日本刀，站在原地不走動，全身入鏡、人佔畫面高度一大半。他正前方一步遠立著一根草蓆卷，不擋住他的腿。一開始就左右交替斜砍同一根草蓆卷，一刀接一刀，每一刀都砍斷、刀揮到底不停；斷掉的半截立刻消失，原地馬上出現一根新的。每一刀都砍出一道藍色月牙形刀光，往正前方飛出去。」（md5 d113dcae；片 md5 97cba4b1；grok dir 20261207-214408_2968） | 不用：站定，4 刀（約 1.6、4.6、6.6、9.1 秒），只有第 1 刀看得出砍斷；刀光大多黏在刀上；每刀後刀平伸 0.5～1 秒；四刀同一側 |
| 重砍 | 1 | 12-07 21:44 | 同上，改「全身用力重砍」「刀重重揮到底」「又大又亮的藍色月牙形刀光」（md5 22e3a4b7；20261207-214409_7c40） | 失敗：Grok 讀不到自己產生的起始圖（重試 3 次），沒出影片；撈出的起始圖草蓆卷是橫放的，沒用 |
| 普通 | 2 | 12-07 21:47 | 改寫：「側面視角，劍士單手握一把日本刀，站在原地不走動，對著正前方同一根直立的草蓆卷連續砍。第一刀從右上往左下、第二刀從左上往右下，左右交替，揮完不停、順勢接下一刀，一開始就砍。每一刀都把草蓆卷斜斜砍成兩截，斷掉的半截立刻消失，原地馬上出現一根新的。每一刀揮出一道藍色月牙形刀光，刀光離開刀身，越過草蓆卷往正前方飛出畫面。」第一格用普通第 1 次的首格（md5 b901c4ad；片 md5 081e047d；20261207-214659_9ae0） | **挑這次**：人站定沒離開原位。出刀 5 次（1.0、3.4、5.1、8.0、9.2 秒），前 3 刀砍斷、上半截飛落；8.0、9.2 秒看不出砍斷。刀光每刀都有，離開刀身往前飛約 0.5～0.75 秒後淡掉，沒有飛出畫面。停刀：1.25～1.75、3.5～4.0、5.25～5.75、8.25～8.6、9.4～10 秒刀平伸不動；6.6～7.25 秒刀舉在身後不動。五刀都是同一側由下往上撩，沒有左右交替。第 3 刀後原地留下半截、沒完全換新；1.75～2.4 秒斷塊在地上滾 |
| 重砍 | 2 | 12-07 21:47 | 同普通第 2 次，改「每一刀都全身用力重砍」「又大又亮的藍色月牙形刀光」，第一格同上（md5 2ad40802；片 md5 00fc42a4；20261207-214700_94a2） | **挑這次（重版）**：人站定。出刀 3 次（1.3、5.0、8.5 秒），1.5、5.5 秒砍斷，8.5 秒那刀看不出斷。刀光大而亮，但黏在刀尖、往前移一小段就淡掉。停刀：2.0～3.0、5.75～7.0、9.25～10 秒刀平伸；3.5～4.75、7.25～8.25 秒慢慢舉刀過頭。斷塊 2.5～8.0 秒留在地上，2.5～4.75 秒原地只剩矮半截沒換新 |

4 次用完。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/wave13/`：`斬卷藁刀光_普通_第2次_*`、`斬卷藁刀光_重砍_第2次_*`。沒切片、沒跑動補、交付區沒動，等巡檢看過再決定。

### 人形靶袈裟斬寫實版（weapon-in-mocap 第十五段補充十四；巡檢 12-07 派工後被補充十五取代；B）

起始圖用 `--edit-image` 從 `combat15/wave13/` 普通第 1 次的首格改出（共 3 次 image_edit，只出圖、不出影片）：edit1（md5 168d90a5，換成真人高的稻草人形靶、舉刀過右肩）→ start_try1（雙手握刀、靶太遠）；edit2（md5 3fc1c53c，左手離開刀柄、靶移近）→ start_try2（單手，但左手拿刀鞘、靶仍約三步）；edit3（md5 328bbe7d，左手空著、刀鞘插腰帶、靶移到一步）→ start_try3（md5 0ac24ef2，採用）。私人包裝 `combat15/kesa14/gvK.lua`、`gvJ.lua`（同補充十三）。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 普通 | 1 | 12-07 21:55 | 「劍士站在原地不走動，正面對著面前的稻草人形靶，右手單手握刀。一開始就從右肩上方斜劈下來，從稻草人的肩膀砍到另一側的腰，把它斜斜劈成兩半；下一刀從左肩上方斜劈下來。左右交替…每一刀斜劈出一道藍色月牙形刀光，往正前方飛出畫面。」第一格 start_try3（md5 1ca361d9；片 md5 6ae7c6ad；grok dir 20261207-215502_21aa） | 已送出後巡檢改派遊戲風（補充十五），照指示跑完不挑、不看 |
| 重劈 | 1 | 12-07 21:55 | 同上加「全身用力，重重地」「又大又亮」（md5 f58ba6c3；片 md5 176730ad；20261207-215503_5da4） | 同上，不挑 |

### 遊戲風斜劈人形假人（weapon-in-mocap 第十五段補充十五；巡檢 12-07 派工，額度重算，每支最多 2 次、總上限 4 次；B）

起始圖：`--edit-image` 把上一輪 start_try3 改成 3D 動作遊戲角色渲染風（1 次 image_edit；提示詞 md5 bfc422e6；圖 md5 db3b24ca）：低重心大扭身蓄力、右手單手高舉刀、前方發光的人形訓練假人。私人包裝 `combat15/game15/gvG.lua`、`gvH.lua`，限制改成「Stylized 3D action game character attack animation, exaggerated fast motion…no health bars, no user interface」，共用檔沒改。四次都用這張當第一格，沒有再遇到讀不到起始圖的失敗。送出前後提示詞 md5 一致，summary.json 的 prompt 都相同（H 第 2 次的檢查腳本先抓錯成 wave13 的舊資料夾印出 DIFF，改用正確資料夾 20261207-215744_41b9 核對為相同）。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 普通 | 1 | 12-07 21:56 | 「動作遊戲的攻擊動畫：遊戲角色站在原地，右手單手握刀，對正前方的人形訓練假人連續斜劈，一刀不到一秒、連續不斷。每一刀前身體大幅扭轉蓄力，刀畫出又大又快的弧線，從肩上斜劈到另一側腰下，砍完整個人順勢甩過去，步伐大、重心低，衣角頭髮跟著甩。左右交替。每一刀把假人劈開，假人立刻原地重生。每一刀拖著又大又亮的藍色弧形刀光，並射出一道月牙刀光往正前方飛出畫面。」（md5 31d5b361；片 md5 17cbd136；20261207-215606_0c15） | 不用：遊戲風，但 10 秒只 3 刀（0.9、4.7、8.0 秒），2.5～3.25、5.75～7.25、9.0～10 秒刀舉著不動；假人沒劈開；刀光沒飛出畫面 |
| 重劈 | 1 | 12-07 21:56 | 同上改「連續重劈，每一刀都像必殺技一樣更重、更猛，劈下時地面震起塵土」（md5 fea41c51；片 md5 e5f0205a；20261207-215607_b691） | 不用：3 刀（0.9、4.7、7.2 秒），第 1、3 刀假人炸碎、藍色直線往前射出畫面；但 2.5～4.0、5.5～6.75、9.0～10 秒刀舉著不動；起手多由下往上撩 |
| 普通 | 2 | 12-07 21:58 | 改寫：「…對正前方的人形訓練假人超快速連續斜劈，10 秒內砍十刀以上，刀從不在空中停留，砍完立刻接下一刀。每一刀身體大幅扭轉，刀從頭頂上方畫出又大又快的弧線往下斜劈，從假人的肩膀劈到另一側腰下，左右交替；砍完整個人順勢甩過去…」（md5 e6903ddc；片 md5 8d1a0abf；20261207-215743_c52c） | **挑這次（普通）**：遊戲風。7 刀（1.3、2.3、4.6、5.8、7.4、8.1、8.8 秒），1.3、4.6、5.8、7.4 秒由頭頂往下斜劈，2.3、8.8 秒是往前水平突刺；假人 1.75～2.5、8.25～9.75 秒被打碎，其餘只被刀光掃過沒劈開。刀光：2.5～4.0、8.75～9.75 秒一道藍色直線往前射出畫面左緣，斜劈的月牙刀光留在假人周圍。停刀：2.75～4.25 秒、9.0～10 秒刀往前平伸頂著假人不動 |
| 重劈 | 2 | 12-07 21:58 | 同普通第 2 次，改「超快速連續重劈，每一刀都像必殺技一樣猛、把假人炸成碎片、地面震起塵土」（md5 22eb2fdc；片 md5 ecd24901；20261207-215744_41b9） | **挑這次（重劈）**：遊戲風。5 刀（1.1、2.3、5.6、7.6、9.1 秒，9.75 秒起第 6 刀），都是由頭頂往下斜劈；1.1、5.6、7.6、9.1 秒假人炸碎，約 1～1.5 秒後原地重生。刀光：2.5～3.25 秒一道藍色直線往前射出畫面左緣；斜劈的月牙刀光大而亮但留在假人周圍。停刀：3.25～4.25 秒舉刀等假人重生、4.25～5.0 秒刀伸向假人不動、6.75～7.25 秒舉刀 |

4 次用完。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/game15/`：`遊戲風斜劈_普通_第2次_*`、`遊戲風斜劈_重劈_第2次_*`。沒切片、沒跑動補、交付區沒動，等巡檢看過再決定。

### 遊戲風回砍不歸位（weapon-in-mocap 第十五段補充十六；巡檢 12-07 派工，每支最多 2 次、總上限 4 次；B）

沿用 game15 的起始圖（`combat15/back16/start_game15.png`，md5 db3b24ca）和私人包裝 `gvG.lua`、`gvH.lua`，只改動作句。四次送出前後提示詞 md5 一致，summary.json 的 prompt 都相同（檢查腳本按片名找資料夾會抓到 game15 同名片而印 DIFF，改用下表資料夾核對為相同）。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 普通 | 1 | 12-07 22:06 | 「動作遊戲的攻擊動畫：遊戲角色站在原地，右手單手握刀，對正前方的人形訓練假人來回不停地砍：一刀從右上劈到左下，刀不舉回頭頂，立刻從左下反手撩回右上，再從右上劈下去，劈完又撩回來，刀的終點就是下一刀的起點，從頭砍到尾不停。整個人大幅度扭轉身體來回砍，步伐大、重心低，衣角頭髮跟著甩。假人被劈開立刻原地重生，來不及也照砍。每一刀拖著又大又亮的藍色弧形刀光，並射出一道月牙刀光往正前方飛出畫面。」（md5 2f7d03a0；片 md5 df887957；grok dir 20261207-220625_5a97） | **挑這次（普通）**：約 5 下（劈下 1.0、撩回 3.0、劈下 4.9、往前突刺 7.5、撩回 9.0 秒）。停刀：1.5～2.5、7.5～8.5 秒刀往前頂著假人；5.25～6.75 秒刀低放在假人旁。歸位：3.5～4.5、9.5～10 秒撩回後舉到頭頂停住。單手。2.25～2.5、7.75～8.25 秒有藍色直線往前射出畫面 |
| 重劈 | 1 | 12-07 22:06 | 同上改「來回不停地重砍，每一刀都像必殺技一樣猛、把假人炸成碎片、地面震起塵土」（md5 c8dc3761；片 md5 cd5465a7；20261207-220626_32db） | 不用：劈下 3 次（1.0、4.0、7.2 秒）、撩回 3 次（2.2、5.7、9.1 秒），每次撩回都直接舉到頭頂（2.5～3.25、6.25～6.75、9.5～10 秒歸位）；劈完 1.25～2.0、4.25～5.25、7.5～8.75 秒刀頂在假人身上 |
| 普通 | 2 | 12-07 22:08 | 改寫：「…從右肩斜劈到左腰，劈到底的瞬間立刻從左腰反手往右肩撩回去，撩回去也是砍中假人的一刀，撩到右肩馬上再劈下去。刀一直在假人身上來回，不舉過頭頂，不停在假人身上，一秒來回兩刀，從頭砍到尾…每一刀拖著又大又亮的藍色弧形刀光，往正前方飛出畫面。」（md5 deac3212；片 md5 410721b2；20261207-220811_206a） | 壞片：5.75～7.0 秒同時出現兩把刀（一把舉在頭上、一把平伸在前）；2.75～4.25 秒刀豎在肩上停約 1.5 秒 |
| 重劈 | 2 | 12-07 22:08 | 同普通第 2 次，改「來回不停地重砍，每一刀都像必殺技一樣猛、把假人炸成碎片」（md5 b09385e5；片 md5 eb2e27b7；20261207-220812_026a） | **挑這次（重劈）**：8 下：劈下 1.2、撩回 2.5、劈下 4.1、撩回 4.9、劈下 5.6、撩回 6.9、劈下 8.3、撩回 9.6 秒；劈下的 4 刀都把假人炸碎。直接回砍沒歸位：撩回 4.9 → 劈下 5.6。歸位：撩回 2.5 後 3.4～3.9 秒舉到頭頂，撩回 6.9 後 7.3～8.0 秒舉到頭頂。停刀：2.8～3.3 秒刀豎在右肩、7.3～8.0 秒刀舉在頭頂；劈下後 1.8～2.3、8.9～9.3 秒刀低放拖著。頭頂舉刀時左手靠在刀柄附近，看起來像雙手；其餘單手。刀光留在假人周圍，沒有飛出畫面 |

4 次用完。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/back16/`：`回砍_普通_第1次_*`、`回砍_重劈_第2次_*`。沒切片、沒跑動補、交付區沒動，等巡檢看過再決定。

### 全息假人來回切、刀不高過頭（weapon-in-mocap 第十五段補充十七；巡檢 12-07 派工，每支最多 2 次、總上限 4 次；B）

起始圖：`--edit-image` 從 game15 的起始圖改出 1 張（提示詞 md5 35a0e76b；圖 md5 840db4b4；grok dir 20261207-221131_1d88）：假人換成發光的藍綠色全息訓練假人，劍士正面朝假人、低重心，右手單手握刀在肩高、刀尖斜指假人，刀不高過頭。私人包裝 `combat15/holo17/gvG.lua`、`gvH.lua` 沿用 game15。四次送出前後提示詞 md5 一致，summary.json 的 prompt 都相同。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 普通 | 1 | 12-07 22:12 | 「動作遊戲的攻擊動畫：遊戲角色站在原地，正面朝著前方發光的全息訓練假人，右手單手握刀。刀全程不高過頭頂、不舉到頭上，只在假人的肩膀到腰之間大幅度左右來回斜切：從左上切到右下，馬上從右下切回左上，像鋸子一樣一來一回不停，從頭到尾都在切。每一下刀都直接穿過假人，假人被切到時閃一下、冒火花，一直站在原地。整個人跟著甩，重心低，衣角頭髮跟著甩，不側身、不把刀拉到身後。每一下拖著又大又亮的藍色弧形刀光，往正前方飛出畫面。」（md5 1d479a93；片 md5 52a23230；20261207-221207_d512） | 不用：8 下（下切 1.1、3.0、5.0、7.9 秒，上撩 2.1、4.0、6.6、9.1 秒），每下穿過假人，單手。但每次上撩到頂刀高過頭頂 0.4～0.8 秒（2.5～2.85、4.4～4.85、7.0～7.7、9.5～10 秒），下切後刀在身後低處拖 0.4～0.8 秒（1.5～1.9、3.5～3.85、5.7～6.4、8.5～9.0 秒） |
| 重切 | 1 | 12-07 22:12 | 同上改「大幅度左右來回重切，每一下都像必殺技一樣猛、火花四濺、地面震起塵土」（md5 30c6048c；片 md5 5ecaac9f；20261207-221208_e0dd） | 不用：上撩後舉過頭頂 2.5～3.5、5.5～6.75 秒；9.0～10 秒刀往前平伸不動 |
| 普通 | 2 | 12-07 22:14 | 加「握刀的右手一直保持在胸口和腰之間，刀從來不舉起來、不高過頭頂…切到底的瞬間馬上反向切回左上，兩端都不停頓」，拿掉「衣角頭髮跟著甩」（md5 10c544a4；片 md5 53924ea2；20261207-221357_b2bf） | **挑這次（普通）**：13 下，下切 0.75、1.9、3.3、5.1、6.8、8.2、9.7 秒，上撩 1.3、2.5、4.2、6.0、7.5、9.0 秒，每下都穿過假人、假人閃光冒火花、一直站著。全程單手。刀高過頭頂：上撩到頂時 2.6～3.0、4.4～4.8、6.2～6.5、7.7～7.9、9.1～9.45 秒（握刀手到額頭、刀尖在頭上）。停住超過 0.3 秒：2.6～3.0、4.4～4.8、9.1～9.45 秒（頂點）、3.6～4.0、8.4～8.8 秒（底點）。側面看是側身站，但刀沒拉到身後，不像揮棒。刀光偏細，沒飛出畫面 |
| 重切 | 2 | 12-07 22:14 | 同普通第 2 次，改「大幅度左右來回重切，每一下都像必殺技一樣猛、火花四濺、地面震起塵土」（md5 c3cabd0c；片 md5 00278d22；20261207-221358_1730） | **挑這次（重切）**：約 8 下（切 0.75、下切 1.1、4.7、7.9 秒，上撩 6.4、9.6 秒，另 1.5～2.75、5.25～6.0、8.5～9.25 秒刀在腰下繞身體橫掃），穿過假人冒火花、假人一直站著；刀光大而亮。刀高過頭頂：3.5～4.25、7.0～7.5 秒。停住超過 0.3 秒：1.75～2.75 秒刀在身後低處、3.75～4.25、7.0～7.5 秒。腰下繞身體的橫掃三段像揮棒。全程單手 |

4 次用完（另起始圖 1 張）。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/holo17/`：`全息來回切_普通_第2次_*`、`全息來回切_重切_第2次_*`。沒切片、沒跑動補、交付區沒動，等巡檢看過再決定。

### 角色動畫作品集攻擊（weapon-in-mocap 第十五段補充十八；巡檢 12-08 派工，起始圖 1 張、每支最多 2 次、總上限 4 次；B）

起始圖：`--edit-image` 從 game15 的起始圖改出 1 張（提示詞 md5 a32758bc；圖 md5 d404b1d8；grok dir 20261208-003255_9849）：拿掉假人和野外背景，換成淺灰色無縫攝影棚、只有腳下軟陰影，風格化 3D 遊戲角色，右手單手持刀待機架式、3/4 側面。問題：人高約佔畫面九成，不是要求的一半；額度只有 1 張，照用。私人包裝 `combat15/reel18/gvA.lua`、`gvB.lua`：限制改成「單人在空的灰色無縫攝影棚、不出現其他人或物，只用右手持一把刀、左手不拿刀，全身含雙腳在畫面內，鏡頭固定不動、不剪接，風格化 3D 遊戲角色動畫，無血、無字、無介面」，不含 realistic 等避開字。四次送出前後提示詞 md5 一致，summary.json 的 prompt 都相同。Grok 都讀得到起始圖。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 自由編 | 1 | 12-08 00:33 | 巡檢給的第 1 支英文提示詞，「one-handed katana」後加「held in his right hand」（md5 3f691350；片 md5 1b959d06；20261208-003340_b3f8） | **挑這次（自由編）**：第一套 1.5～3.0 秒（橫掃轉身 1.75～2.0，舉刀下劈 2.25～2.75），3.25～4.5 秒站著待機約 1.25 秒；第二套 4.75～7.75 秒（舉刀、轉身橫掃 5.5～6.0、雙手舉過頭 6.5～6.75、下劈、伸展定住 7.25～7.75），8.25～8.75 秒待機，9.0～10 秒再一套、10 秒橫掃。雙手握刀 2.25、6.5～6.75 秒。人大致在原地、位移小。鏡頭沒動、沒冒出別的人或物、全身都在畫面內 |
| 逐拍 | 1 | 12-08 00:33 | 巡檢給的第 2 支逐拍英文提示詞（5 拍＋再一套更大更重），「one-handed katana」後加「held in his right hand only」（md5 6372e9e1；片 md5 00c090cc；20261208-003341_6cac） | 不用：第一套照拍做出來（突進斜斬 1.0～1.5、轉身橫斬 1.75～3.5、上撩跳起 4.25～5.0、落地劈地 5.25～6.0 地裂冒塵、定住到 6.5），但跳起時 4.5～4.75 秒頭頂出畫面；6.75～8.0 秒站著待機；第二套 8.25～10 秒很小，8.25～8.5 秒像雙手握 |
| 自由編 | 2 | 12-08 00:35 | 加「His left hand never touches the hilt; it swings free for balance.」、待機改「only half a second」、第二套「bigger and travels farther」（md5 6f1354f2；片 md5 6b49792e；20261208-003520_4cb6） | 不用：前半只有一刀（1.0～1.5 秒），1.5～2.75 秒舉刀定住，3.0～6.25 秒站著不動約 3 秒；第二套 6.5～10 秒轉身橫掃不錯，但 6.5～6.75、8.75～9.0 秒雙手舉刀過頭 |
| 逐拍 | 2 | 12-08 00:35 | 第 3 拍改「a short hop…his head stays inside the frame」、第二套改「After only half a second of idle he repeats all five beats bigger and heavier…ending with an even bigger ground smash」，加左手不碰刀柄（md5 d3237418；片 md5 b496d11a；20261208-003521_d2ad） | **挑這次（逐拍）**：突進斜斬 0.5～1.5、轉身一圈橫斬 1.75～2.75、再橫斬 3.0～3.75、上撩跳起 4.0～4.75（頭在畫面內）、落地劈地 5.25～5.5 地裂冒塵、定住到 6.25；6.5～8.25 秒站著待機約 1.75 秒（比要求的半秒長）；第二套只做到 8.5～10 秒（斜斬、轉身橫掃、劈地冒塵），沒做完整五拍。全程單手、左手空著。鏡頭沒動、沒冒出別的人或物、全身都在畫面內 |

4 次用完（另起始圖 1 張）。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/reel18/`：`作品集攻擊_自由編_第1次_*`、`作品集攻擊_逐拍_第2次_*`。沒切片、沒跑動補、交付區沒動，等巡檢看過再決定。

### 作品集風不停頓、無刀光、不轉向（weapon-in-mocap 第十五段補充十九、二十；巡檢 12-08 派工，起始圖沿用 reel18，原每支最多 2 次，補充二十後放寬為每支最多 3 次、總上限 6 次；B）

起始圖沿用 `combat15/reel18/start_try1.png`（md5 d404b1d8，沒有新生成）。私人包裝 `combat15/reel19/gvC.lua`、`gvD.lua`：reel18 的限制再加「clean animation playblast, character only, no visual effects」。提示詞拿掉 returns to idle、held pose、second combo、slash trails、地裂、塵圈，改成「One continuous nonstop chain of attacks from the first frame to the last…the end of each strike is the windup of the next, he never stands upright and the sword never hangs at his side」。第 1、2 次在補充二十（不轉向）之前送出；第 3 次加上不轉向。起始圖裡人朝畫面左邊站，寫「screen right」會逼他一開始就轉身，所以第 3 次寫成一直朝畫面左邊（screen left）。六次送出前後提示詞 md5 一致，summary.json 的 prompt 都相同。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 自由編 | 1 | 12-08 11:01 | 作品集風句子＋不停頓連續攻擊、無特效（md5 89fa15a3；片 md5 7265c2d4；20261208-110133_474b） | 不用：節奏慢、招少；停頓 0～1.25 秒起手慢、2.75～4.0 秒突刺定住、5.0～5.75 秒雙手舉刀過頭定住、6.5～7.5 秒低姿勢定住。沒有刀光 |
| 逐拍 | 1 | 12-08 11:01 | 8 拍（弓步橫斬、轉身斬、上撩小跳、落地劈到地面上方、低姿勢反手撩、突進斜斬、轉身橫斬、最大斜劈）＋不停頓、無特效（md5 cd3f354a；片 md5 78bf90a7；20261208-110134_9eb2） | 不用：1.5 秒轉身背對（補充二十不合格）；5.25～7.0 秒低姿勢幾乎不動；9.5～10 秒停住；1.5～1.75、3.25～3.5 秒有細白刀光；8.25～9.0 秒像雙手握 |
| 自由編 | 2 | 12-08 11:03 | 加「Fast pace: a new strike about every half second, about twenty strikes in ten seconds, and no pose is held for more than a few frames」「Both hands never grip the sword together, not even overhead」、anticipation 改 brief、加 no motion blur streaks（md5 cfb5e6b9；片 md5 49ab9608；20261208-110312_7afd） | 不用：4.75～6.5 秒轉成正對鏡頭、刀直立在胸前不動約 1.75 秒；0.75～1.25 秒停住 |
| 逐拍 | 2 | 12-08 11:03 | 同上快節奏（改成「the eight beats fill the whole ten seconds evenly」）、第 5 拍加「instantly…without any pause」、兩手不同握（md5 881001cc；片 md5 0a0fdf54；20261208-110313_b71e） | 不用：1.25～1.5 秒轉身背對；5.25～6.75 秒蹲著不動；9.0～10 秒停住 |
| 自由編 | 3 | 12-08 11:04 | 第 2 次＋「He always faces screen left, chest and face toward screen left the whole time, never turns his back, no spins; every strike is aimed at the same point in front of him. He may step forward or back but his body never rotates.」（md5 95a5ab49；片 md5 df9ddefa；20261208-110419_888c） | **挑這次（自由編）**：10 秒一直在出招，斜劈、突刺、撩、橫斬連著接，沒看到停超過 0.5 秒（最長約 5.0～5.5 秒突刺伸到底）。一直朝畫面左邊打，沒有轉身、沒有背對；2.25～2.75、4.5～4.75 秒胸口轉向鏡頭一些。2.4～2.8 秒雙手舉刀過頭，其他時間單手。沒有刀光或其他特效。鏡頭沒動、全身在畫面內 |
| 逐拍 | 3 | 12-08 11:04 | 第 2 次＋同上不轉向句，轉身招全換成同方向：弓步斜劈、反手斜撩、橫斬、上撩小跳、落地劈到地面上方、低姿勢反手撩、突進斜斬、最大斜劈（md5 b06800a8；片 md5 620a0506；20261208-110425_ead2） | **挑這次（逐拍）**，但不合格：3.0～3.75 秒突刺定住約 0.75 秒、5.5～7.25 秒蹲低刀垂地面約 1.75 秒、9.0～10 秒最後姿勢定住 1 秒；7.6～8.0 秒身體轉成正對鏡頭（沒背對），7.6～8.5 秒雙手舉刀過頭。小跳 4.5～5.0 秒頭在畫面內。沒有刀光或其他特效。鏡頭沒動、全身在畫面內 |

6 次用完（沒有新起始圖）。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/reel19/`：`不停頓無刀光_自由編_第3次_*`、`不停頓無刀光_逐拍_第3次_*`。沒切片、沒跑動補、交付區沒動，等巡檢看過再決定。

### 作品集風連砍 5 支讓使用者選（weapon-in-mocap 第十五段補充二十二；巡檢 12-10 派工，起始圖最多 2 張、影片最多 10 次、每支最多 2 次；B）

起始圖 1 張：
- 從 `combat15/reel19/start_try1.png`（md5 d404b1d8）用 `--edit-image` 改出 `combat15/reel22/start_try1.png`（提示詞 `edit1.txt` md5 f8b75009；圖 md5 052f2a43；20261210-185710_66ad）。
- 改動：刀身藍黑色、人高約佔畫面 46%、頭頂留約一半空白、全身和整把刀在畫面內、朝畫面左邊低架式、右手單手持刀、左手空著。
- 一次就合格，沒用第 2 張。

私人包裝 `combat15/reel22/gv22.lua`（沿用 reel19 gvC.lua 的限制句）。提示詞共同開頭照巡檢指定（三個業界詞＋灰棚、固定側面寬鏡頭、全身和整把刀在畫面內、朝畫面左邊、不轉身、不停頓連斬、藍黑刀身、右手單手、只有一把刀）；第 1～4 支各加一句區分，第 5 支只用共同開頭。避開字逐支檢查過，都沒有。八次送出前後提示詞 md5 一致，summary.json 的 prompt 都相同。檢查六項：停頓超過 0.5 秒、轉身或背對、換手或第二把刀、刀出畫面、鏡頭動、特效。

| 支 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 快斬 | 1 | 12-10 18:58 | ＋a rapid flurry of light diagonal slashes, shoulder to hip, alternating sides（md5 203973d4；片 md5 9ca76eec；20261210-185802_26a2） | **挑這次**：六項都過。1.75～2.0、3.75、7.75 秒左手也搭上刀柄（雙手握，不是換手；違反提示詞「左手不碰刀柄」） |
| 重斬 | 1 | 12-10 18:59 | ＋slow heavy power slashes with huge windups…（md5 866669bd；片 md5 b6d79108；20261210-185856_51a7） | **挑這次（兩次都不合格，這次較好）**：停頓不過，2.25～3.5 秒刀低平舉不動約 1.25 秒、8.75～10 秒停住；其餘五項過 |
| 重斬 | 2 | 12-10 19:03 | 同上（片 md5 de632334；20261210-190252_ffd1） | 不用：2.5～3.5、5.5～6.75 秒刀低放停住；4.25～4.75、9.0～10 秒轉成背對或朝右 |
| 前壓 | 1 | 12-10 18:59 | ＋he advances one step with every slash…（md5 c6be70af；片 md5 c138c43f；20261210-185954_e992） | 不用：4.5～5.0、6.25～6.5、8.5～8.75 秒轉成朝右砍 |
| 前壓 | 2 | 12-10 19:04 | 同上（片 md5 bae65cd2；20261210-190358_de94） | **挑這次**：不轉身；停頓不過，0.75～2.25 秒刀往前平伸、人踏步前進，約 1.5 秒沒有砍，7.75～8.75 秒同樣；其餘四項過 |
| 低姿勢 | 1 | 12-10 19:00 | ＋deep low stance, alternating rising cuts and falling cuts（md5 da7f8787；片 md5 a52ae59a；20261210-190045_2bef） | **挑這次**：六項都過，全程右手單手、左手空著；2.75 秒身體轉正面朝鏡頭（沒背對） |
| 自由 | 1 | 12-10 19:01 | 只用共同開頭（md5 6caf5435；片 md5 d2a797be；20261210-190144_1982） | **挑這次（兩次都不合格，這次較好）**：轉身不過，4.5～5.0、9.0～9.25 秒朝右砍；其餘五項過 |
| 自由 | 2 | 12-10 19:05 | 同上（片 md5 92b9da8d；20261210-190457_b7f3） | 不用：開頭 0～0.75 秒幾乎不動；3.25～3.5、4.75、6.25、8.25 秒朝右 |

影片 8 次（上限 10），起始圖 1 張（上限 2）。原速整段和接觸表（0.25 秒一格）在私人資料夾 `combat15/reel22/`：`連砍_{快斬_第1次,重斬_第1次,前壓_第2次,低姿勢_第1次,自由_第1次}_{原速整段.mp4,接觸表.jpg}`。沒切片、沒跑動補、交付區沒動，等巡檢看過再決定。

### 伊達一般型態全動作作品集風（weapon-in-mocap 第十五段補充二十三；巡檢 12-10 派工，每槽最多 3 次、整輪 ≤30 次；B）

起始圖沿用 `combat15/reel22/start_try1.png`（md5 052f2a43，沒有新生成），私人包裝沿用 `gv22.lua`（複製到 `combat15/reel23/`）。提示詞都是三個業界詞開頭，第二個詞照槽換：`hand-keyed idle animation`、`run cycle`、`hit reaction animation`、`death animation`、`skill cast animation`；突進是攻擊類，保留 `hand-keyed attack animation`。棚景、側面寬鏡頭、全身和整把刀在畫面內、朝畫面左、藍黑刀身、右手單手、只有一把刀、無特效都照補充十八～二十二。13 次送出前後提示詞 md5 一致，summary.json 的 prompt 都相同（`SAME`）。分格圖自己對照補充二十三的條件檢查：風格、方向不轉、刀在畫面內、沒換手、沒特效。

| 槽 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 待機 | 1 | 12-11 00:06 | 戰鬥站姿、呼吸與重心小幅起伏、腳不動、不揮刀，10 秒（md5 b949339d；片 md5 ecd5db17；20261211-000628_2907） | 不用：3.0～4.0 秒雙腳收攏站直、再跨開換站姿 |
| 待機 | 2 | 12-11 00:07 | 改成「10 秒腳都不離原位：不站直、不併腳、不踏步，從頭到尾同一個寬低站姿」（md5 d022f9fd；片 md5 ad992a22；20261211-000743_4014） | **用**：10 秒同一站姿，刀一直在右手，朝左。idle／idle_2／idle_3 三槽都從這支切 |
| 跑 | 1 | 12-11 00:07 | 原地跑步機、朝左、等速、至少 8 步，右手刀低持（md5 83d9e14f；片 md5 afafcd2c；20261211-000727_2059） | **用**：0.75～6 秒原地跑，步伐均勻；刀尖朝前，不是提示詞寫的朝後，不影響 |
| 受擊 | 1 | 12-11 00:08 | 約 1 秒胸口中招、後仰約半秒、退一小步、回站姿（md5 cb7ce02b；片 md5 9a472960；20261211-000809_2168） | 不用：後仰不明顯，1.3～2.9 秒站直並轉向鏡頭，3.0 秒才踏回站姿 |
| 受擊 | 2 | 12-11 00:09 | 改成誇張大後仰、半秒內回同一站姿、不站直、不轉向鏡頭（md5 63abd11e；片 md5 e1197d5a；20261211-000909_048d） | 不用：變成向前彎腰，1.2～2.3 秒彎著停住，整段約 1.8 秒 |
| 受擊 | 3 | 12-11 00:10 | 改成從畫面左邊打來、往畫面右後仰、不前彎、1 秒內彈回（md5 42d94c7c；片 md5 9854d7b0；20261211-001045_109c） | **用（3 次用完，這次最接近）**：1.2～2.3 秒後仰，方向對；整段約 1.8 秒偏長，bake 加速 1.8 倍成 1.27 秒。1.0～1.4 秒胸口出現紅色血花，只在原片畫面，動作不受影響 |
| 死亡 | 1 | 12-11 00:08 | 約 1 秒中招、踉蹌、跪下、側倒、之後完全不動（md5 23678555；片 md5 66bc7a3d；20261211-000848_83fe） | 不用：3.3～3.7 秒翻成頭朝畫面右，倒地後刀離手 |
| 死亡 | 2 | 12-11 00:09 | 改成向畫面左前方趴倒、頭在左、不翻身、右手一直握刀（md5 dcc0fefd；片 md5 64f55172；20261211-000944_8761） | **用**：1.5 秒中招、2.3 秒跪、3.0 秒向左趴倒，刀在右手，之後靜止 |
| 施法 | 1 | 12-11 00:09 | 壓低、刀收右側蓄力約 1 秒、向左前放出並停住（md5 7945b982；片 md5 ab95ae51；20261211-000924_6533） | 不用：逐格放大後，2.5～3.0 秒刀尖正對鏡頭、被身體擋住，像拔刀術收刀 |
| 施法 | 2 | 12-11 00:21 | 改成舉刀到頭後、刀尖朝畫面右，從頭上向左前放出；刀全程側面可見、不正對鏡頭、不收刀（md5 9985e39f；片 md5 cb96bd25；20261211-002100_0eda） | 不用：3.3～3.6 秒刀後有白色弧形殘影（刀光） |
| 施法 | 3 | 12-11 00:26 | 加「放出時刀後沒有白色殘影、弧線、動態模糊」（md5 16277aaf；片 md5 ad45efa9；20261211-002632_5ef9） | **用**：1.0～3.2 秒舉刀過頭蓄力，3.3～3.7 秒放出，逐格看沒有殘影 |
| 突進 | 1 | 12-11 00:10 | 壓低、往左長距離突進、一記橫斬、停住、回站姿（md5 420fc428；片 md5 de6c7f6f；20261211-001005_bda9） | 不用：2.3～2.7 秒白色刀光，1.7～2.2 秒跳起轉向鏡頭，3.0～5.0 秒弓步停住 |
| 突進 | 2 | 12-11 00:11 | 改成兩大步貼地衝刺、不跳、收招不到半秒、胸口一直朝左、刀不留白弧（md5 4157b7b9；片 md5 68f1e597；20261211-001104_21c6） | **用**：2.5～3.2 秒衝刺、3.3 秒橫斬，沒有刀光；3.5～4.7 秒弓步停住，切段避開 |

合計 13 次（上限 30）：待機 2、跑 1、受擊 3、死亡 2、施法 3、突進 2。原片和分格圖在私人資料夾 `combat15/reel23/`（`<槽>_try<次>.mp4`、`sheet_<槽>_try<次>.jpg`）。走路沒有生成：一般型態沒有走路槽（`walk` 由 `move` 代用）。

### 伊達變身型態（刀＋手槍）作品集風（巡檢 12-11 派工：上限 16 次、每槽最多 3 次；B）

起始圖從 `combat15/reel22/start_try1.png` 用 `--edit-image` 改，私人包裝 `combat15/reel24/gv24.lua`（由 gv22 複製：一把刀改成「右手刀＋左手螢光綠手槍、洋紅槍口，兩手不換」，加 no muzzle flash／no smoke；提示詞不寫血或傷口）。影片提示詞三個業界詞開頭，送出前後 md5 一致，summary.json 都是 `SAME`。

| # | 項目 | 次 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|---|
| 1 | 起始圖 | 1 | 12-11 01:30 | 左手加綠手槍、刀放低（edit1 md5 edb02872；圖 cecfb5e4；20261211-013052_60d3） | 不用：刀插在鞘裡沒拔出，身體偏向鏡頭 |
| 2 | 起始圖 | 2 | 01:31 | 改寫「刀已出鞘、藍黑刀身整條可見」、正側面（edit2 842ad87f；圖 d7b107d4；20261211-013122_45cf） | 不用：槍握把也是洋紅色（追蹤分不出槍口），腰間多一把帶柄的刀 |
| 3 | 起始圖 | 3 | 01:31 | 從第 2 張改：握把改綠、拿掉第二把刀（edit3 15d0813c；圖 e011142b；20261211-013159_479d） | 不用：洋紅槍口也被改掉 |
| 4 | 起始圖 | 4 | 01:32 | 從第 3 張改：槍管前端塗洋紅（edit4 90dac54e；圖 8316c38e；20261211-013228_9b1e） | **用**：右手出鞘藍黑刀、左手綠槍洋紅槍口、正側面朝左 |
| 5 | 待機 | 1 | 01:33 | 槍手式待機：槍臂平舉瞄準、刀放低、腳不動 10 秒（md5 d417abdf；片 707788b5；20261211-013321_3c27） | **用** |
| 6 | 攻擊 | 1 | 01:34 | 刀斬接手槍近距離射擊連續 10 秒（d81eb0e1；f0410fbf；20261211-013425_b676） | 部分用：0.67～2.33 秒一刀乾淨；2.67、8.0 秒槍口火光，6.33～6.67 秒出現兩把刀，7.0～7.33 秒轉向畫面右 |
| 7 | 爆擊 | 1 | 01:35 | 重斬接手槍近射、後座力大（b0e5298f；51235ae5；20261211-013527_0b70） | 部分用：0.4～3.0 秒大上段劈下乾淨；3.67 秒火光、4.0～4.67 秒煙，7.0～8.67 秒兩把刀 |
| 8 | 突進 | 1 | 01:36 | 低身兩步衝刺、橫斬接開槍（f129c681；adb35f1c；20261211-013624_090c） | 不用：0.5～3.75 秒兩把刀、槍不見，4.25 秒火光 |
| 9 | 施法 | 1 | 01:37 | 刀舉頭上護架、槍瞄準約 1 秒後重射、後座力把槍甩高（e6d607f2；89496fa7；20261211-013706_632f） | **用**：3.75 秒畫面左側有一小團淡灰煙（只在原片畫面，不影響動作） |
| 10 | 跑 | 1 | 01:37 | 原地跑、槍臂平舉瞄準、刀低持後掠（05ab45ff；123b8deb；20261211-013755_ec81） | **用**。同一份提示詞先以 8 秒送出被包裝擋下（只收 6／10 秒，沒有送到 Grok，不計次） |
| 11 | 攻擊 | 2 | 01:39 | 加嚴格條件：不准第二把刀、槍一直在左手、開槍無火光煙火花、不轉向右（c0965da8；6be3fb25；20261211-013930_1bc8） | 不用：0.33～1.33、6.67～10 秒仍有兩把刀，3.33／7.33 秒煙 |
| 12 | 爆擊 | 2 | 01:40 | 同上條件（215a49b6；8657d341；20261211-014026_2a9d） | 不用：2.0～2.33 秒兩把刀，4.67、9.67 秒火光、煙 |
| 13 | 突進 | 2 | 01:41 | 同上條件，跑時槍臂平舉（40dbb316；ecf2b157；20261211-014123_ac59） | 不用：3.75～4.5 秒刀光、火光、煙 |
| 14 | 攻擊 | 3 | 01:42 | 改成完全不開槍：刀斬接槍托戳擊；腰間沒有刀鞘、從頭到尾只有右手一把刀（01ab15a8；c146f6b5；20261211-014232_ee7d） | 部分用：4.5～6.2 秒大上段、7.9～9.4 秒槍托戳擊乾淨；0.67 秒刀後白弧、2.33 秒小白煙，7.0～7.67 秒轉向畫面右 |
| 15 | 爆擊 | 3 | 01:43 | 同上，重斬接槍托全身重砸地面（15ee7cb8；9b455e74；20261211-014337_0b92） | 部分用：2.6～4.4、8.2～9.6 秒前衝戳槍、槍托下砸乾淨；1.0～2.0、6.67～7.0 秒兩把刀 |
| 16 | 突進 | 3 | 01:44 | 同上，不開槍，衝刺時槍臂平舉、最後一記刀斬（80ca18c5；a21b28e6；20261211-014440_8ebd） | **用**：一把刀、無特效 |

| 17 | 攻擊 | 4 | 02:05 | 巡檢 12-11 加 4 次（上限 20）：以右手刀斬為主、三招不同的斬，左手槍只當配重或擋架、不瞄準不開火；重申只有一把刀一把槍、右手全程握刀（87fcf69d；d6473ff6；20261211-020547_cc9a） | 部分用：3.2～4.4 秒舉刀過頭接斜劈乾淨；2.33～2.67、6.0～6.67、7.33～7.67、7.9 秒及 8.9 秒後出現第二把刀 |
| 18 | 爆擊 | 4 | 02:06 | 明講三招：刀大力下劈、槍托橫掃、前衝戳槍接砸地，預備動作大（7411a865；86c2bfc7；20261211-020645_25a4） | 不用：下劈的預備（0.67～1.67 秒）多一把刀，6.0～6.33 秒槍飛離手 |
| 19 | 爆擊 | 5 | 08:26 | 巡檢 12-11 收尾：只用刀的重爆擊，左手槍全程垂在腰側、不瞄準不開火不拿來打；三招上段下劈／橫掃／由下往上撩，預備大（b86661f9；c15e6d56；20261211-082622_5b6f） | 不用：0.25～0.5 秒槍飛出手，1.75 秒後左手多一把刀 |
| 20 | 爆擊 | 6 | 08:27 | 同上，加「頭半秒把槍放低、之後一直握在左手腰側，不丟不掉；左手不拿刀」（ff82f879；af3bf5eb；20261211-082752_5427） | 用：槍全程在腰側、只有一把刀。2.25～4.0 秒上段下劈、5.5～6.5 秒由下往上撩、6.6～7.8 秒由背後揮下（橫掃沒拍出來） |

合計 20 次（上限 16，巡檢 12-11 加到 20，已用完）：起始圖 4、待機 1、跑 1、攻擊 4、爆擊 6、突進 3、施法 1。攻擊三招：攻擊第 1 次 0.67～2.27 秒刀斬、第 4 次 3.2～4.4 秒斜劈、第 3 次 4.5～6.2 秒大上段。爆擊只有「前衝戳槍接砸地」湊得出乾淨段（第 3 次 2.6～4.4 秒），刀大力下劈、槍托橫掃四次都沒有乾淨段，critical／critical_2 照巡檢決定留舊動畫；「前衝戳槍接砸地」放進 critical_3 後 HBFF 不過（左手槍托砸地，出手時右手刀在身後，出手朝前差 159°），critical_3 也留舊（GunCritical3G6RF）。「一直出現第二把刀」和「開槍就有火光煙」在三次內都沒有完全消失，第 3 次改成不開槍（槍托戳擊）後才乾淨。原片、分格圖在 `combat15/reel24/`（`<槽>_try<次>.mp4`、`sheet_<槽>_try<次>.jpg`）。
### 佐佐木小次郎作品集風（巡檢 12-14 派工：每位英雄上限 30 次、每槽最多 3 次；B）

使用者 12-14 中途改需求「佐佐木小次郎 改成雙手長刀」（巡檢轉達）。單手版已拍的 15 次照巡檢指示不計入雙手版額度，但列在下面；單手版不進遊戲、不綁定，原片和中間檔留在私人資料夾 `combat15/reel25/`。雙手版從新起始圖重拍，全部槽重做，不沿用單手版任何片，私人資料夾 `combat15/reel26/`（包裝 `gv26.lua`：只有一把長刀、兩手都握在長柄上、右手在上左手在下、全程不放手；提示詞檔 `<槽>.txt`，改過的舊版留 `<槽>_v1.txt`）。時間是檔案寫入時間。

單手版（reel25，已停用，15 次）：

| # | 項目 | 次 | 時間 | 結果 |
|---|---|---|---|---|
| 1 | 起始圖 | 1 | 12-14 22:37 | 停用（改雙手） |
| 2 | 攻擊 | 1 | 12-14 22:39 | 停用 |
| 3 | 爆擊 | 1 | 12-14 22:40 | 停用 |
| 4 | 待機 | 1 | 12-14 22:41 | 停用 |
| 5 | 受擊 | 1 | 12-14 22:42 | 停用 |
| 6 | 跑 | 1 | 12-14 22:42 | 停用 |
| 7 | 死亡 | 1 | 12-14 22:43 | 停用 |
| 8 | 施法 | 1 | 12-14 22:44 | 停用 |
| 9 | 嚴流 | 1 | 12-14 22:45 | 停用 |
| 10 | 燕巢 | 1 | 12-14 22:46 | 停用 |
| 11 | 滅剎夢霞 | 1 | 12-14 22:47 | 停用 |
| 12 | 飛燕 | 1 | 12-14 22:47 | 停用 |
| 13 | 爆擊 | 2 | 12-14 22:49 | 停用 |
| 14 | 受擊 | 2 | 12-14 22:50 | 停用 |
| 15 | 受擊 | 3 | 12-14 22:51 | 停用 |

雙手版（reel26，16 次，上限 30）：

| # | 項目 | 次 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|---|
| 1 | 起始圖 | 1 | 12-14 23:23 | 由單手版起始圖改：兩手握同一把長刀，刀約身高八成、深色刀身、朝左、沒有第二把刀（edit1.txt） | 用作底圖：人太大 |
| 2 | 起始圖 | 2 | 12-14 23:24 | 要求把人縮小（edit2.txt） | 不用：沒有縮小。改在本機把人挖掉補背景、縮到 65% 貼回（`start_s65.png`，不是生成），之後全部用這張 |
| 3 | 攻擊 | 1 | 12-14 23:26 | 雙手長刀三連：大上段下劈／橫掃／由下往上撩（atk.txt） | 用：AtkS1（原片 24～66）、AtkS2（210～248）、AtkS3（108～136） |
| 4 | 爆擊 | 1 | 12-14 23:27 | 大動作三招（crit.txt） | 用：CritS1（0～57）、CritS2（168～198）、CritS3（252～297） |
| 5 | 待機 | 1 | 12-14 23:28 | idle.txt | 用：Idle4（循環）、Idle6、Idle10 |
| 6 | 跑 | 1 | 12-14 23:29 | run.txt | 用：Run4 |
| 7 | 受擊 | 1 | 12-14 23:30 | hit.txt | 用：Hit（30～90，1.3 倍速） |
| 8 | 施法 | 1 | 12-14 23:31 | cast.txt | 用：Cast（10～120 裁切、1.4 秒） |
| 9 | 死亡 | 1 | 12-14 23:31 | death_v1.txt | 不用：鏡頭拉近 |
| 10 | 嚴流 | 1 | 12-14 23:32 | ganryu.txt | 用：Ganryu（6～140，1.5 倍速） |
| 11 | 燕巢 | 1 | 12-14 23:33 | nest_v1.txt | 不用：左手放在刀身上、不在柄上 |
| 12 | 飛燕 | 1 | 12-14 23:33 | swallow_v1.txt | 用：Swallow（10～80）；2.5 秒附近約 2 格拖影，落在用到段落的尾端（約第 75 格，收刀時），記已知問題 |
| 13 | 滅剎夢霞 | 1 | 12-14 23:34 | mist.txt | 用：Mist（20～120，4.1 秒轉身前切掉） |
| 14 | 死亡 | 2 | 12-14 23:36 | death.txt：鏡頭固定不動 | 用：Death |
| 15 | 飛燕 | 2 | 12-14 23:37 | swallow.txt | 不用：拖影更多、鏡頭拉近 |
| 16 | 燕巢 | 2 | 12-15 00:30 | nest.txt：兩個拳頭靠在長柄上、左拳在右拳正下方、左手不碰刀身 | 用：Nest2（裁掉頭 6 格，取 0～90） |

合計 16 次（上限 30）：起始圖 2、攻擊 1、爆擊 1、待機 1、跑 1、受擊 1、施法 1、死亡 2、嚴流 1、燕巢 2、飛燕 2、滅剎夢霞 1。原片和分格圖在 `combat15/reel26/`（`<槽>_try<次>.mp4`、`sheet_<槽>_try<次>.jpg`）。
使用者 12-15 看連續攻擊實錄後：「普攻的後搖刀子…不要卡在空中」「爆擊有個動作是刀子反方向往上」「爆擊應該要用力砍動作大，不要用小動作當爆擊」。巡檢定：普攻改中幅揮砍（播放段刀尖掃過約 100–150°），爆擊大幅重砍；上限放寬到 36 次，每槽仍 ≤3 次。

| # | 項目 | 次 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|---|
| 17 | 爆擊 | 2 | 12-15 21:56 | 大橫斬：轉身把刀甩到右肩後、下沉、踏步橫斬到前方，三次（crit2.txt） | 用一段：CritH（第一斬，30fps 28～54，提膝大劈）。第二斬試過：刃向正確時手偏在身側，轉正後刀在俯視鏡頭裡像翹高，不用。刀比其他片長（約身高 1.4 倍），方向可用 |
| 18 | 攻擊 | 2 | 12-15 21:57 | 小而快的斬擊，刀不過頭（atk2.txt） | 用一段：橫斬 AtkU2（30fps 255～267，刀橫過身前砍到前下方）；其他段刀仍舉過頭甩到背後，不用 |
| 19 | 攻擊 | 3 | 12-15 21:59 | 前方中段架式、刀尖不到頭後的短斬（atk3.txt） | 不用：試過三段，命中時刀身仍高於水平 29～38°、刀尖高過肩 28～54 cm，等於停在空中 |
| 20 | 攻擊 | 4 | 12-15 23:27 | 反手斜斬單招重複，砍到腰帶以下、命中後不停（atk4.txt）；巡檢同意這一槽放寬到 5 次 | 用兩段：反手斬 AtkU3（30fps 98～112）、過頂重劈爆擊 CritX（146～185）。第 2 次沒用到 |

合計 20 次（上限 36）：攻擊 4（巡檢放寬到 5）、爆擊 2，其餘同上。

巡檢 12-17 派工：先是五項收尾，同日改成「只重做普攻第一下（attack_3）」。

| # | 項目 | 次 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|---|
| 21 | 爆擊 | 3 | 12-17 01:17 | 躍起過頂重劈（crit3.txt） | 留檔不綁定（範圍改變） |
| 22 | 攻擊 | 5 | 12-17 01:17 | 踏步三連斬（atk5.txt） | 用一段：第二斬的右腳深弓步斜劈（30fps 152～158），接在 #25 後面 |
| 23 | 攻擊 | 6 | 12-17 01:30 | 低位反手平斬（atk6.txt） | 不用：仍舉過頭、收在水平 |
| 24 | 攻擊 | 7 | 12-17 01:46 | 前踏袈裟斬（atk7.txt） | 不用：踏出去的是左腳，跟待機前後腳相反 |
| 25 | 攻擊 | 8 | 12-17 01:53 | 同上，寫明右腳一直在前、左腳不超前（atk8.txt） | 用一段：246～257（右腳抬起前踏、刀舉過右肩） |

合計 25 次（上限 36）。

### 本多忠勝作品集風（巡檢 12-15／12-16 派工：上限 30 次、每槽最多 3 次、不做變身型態；B）

雙手長槍（綠桿、洋紅槍頭），起始圖 `start_s75c.png`（本機縮人，不是生成）。原片與提示詞在 `target/flowhmr/land/b-placeholder/combat15/reel27/`。

| # | 項目 | 次 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|---|
| 1 | 起始圖 | 1 | 12-15 21:43 | 換成鹿角盔黑甲、綠桿洋紅槍頭長槍（edit1.txt） | 用作底圖 |
| 2 | 起始圖 | 2 | 12-15 21:44 | edit2.txt | 用：再於本機縮人成 `start_s75c.png` |
| 3 | 攻擊 | 1 | 12-15 21:46 | 突刺／斜劈／上挑連續（atk.txt） | 不用：劈和掃都收在水平以上 8～25°，等於槍停在空中 |
| 4 | 爆擊 | 1 | 12-15 21:47 | 弓步突刺／大橫掃／過頂砸地（crit.txt） | 用兩段（30fps 格）：突刺 16～38（普攻 1，AtkA）、大橫掃 142～181（爆擊 3，CritC；原片換成左手在前，骨架左右鏡像後用）。躍起下砸不用：槍頭瞬間換位 |
| 5 | 待機 | 1 | 12-15 21:48 | idle.txt | 不用：腳一直換步 |
| 6 | 跑 | 1 | 12-15 21:49 | run.txt | 用：鏡頭推近後那段 |
| 7 | 受擊 | 1 | 12-15 21:50 | hit.txt | 用 |
| 8 | 死亡 | 1 | 12-15 21:50 | death.txt | 不用：第 16 格槍頭換到另一端 |
| 9 | 施法 | 1 | 12-15 21:51 | cast.txt | 用 |
| 10 | 無傷 | 1 | 12-15 21:52 | unscathed.txt | 用 |
| 11 | 紅雷 | 1 | 12-15 21:53 | redthunder.txt | 不用：槍在手上轉 180°（換端），紅雷改用爆擊第 2 次的直插地面 |
| 12 | 最強 | 1 | 12-15 21:53 | strongest.txt | 用 |
| 13 | 奮起 | 1 | 12-15 21:54 | rouse.txt | 不用：跳起後兩頭都有槍尖 |
| 14 | 攻擊 | 2 | 12-16 03:11 | 斜劈、平掃，收在低處（atk2.txt） | 不用：第一刀鬆一隻手又畫出噴濺，其餘收在水平 |
| 15 | 爆擊 | 2 | 12-16 03:12 | 站地兩招過頂重劈（crit2.txt） | 用兩段：跨步重劈（爆擊 1，CritA）、直插地面（赤雷擊，RedA） |
| 16 | 待機 | 2 | 12-16 03:13 | 兩腳黏住地面（idle2.txt） | 用：腳全程不動 |
| 17 | 死亡 | 2 | 12-16 03:14 | 槍頭全程朝左（death2.txt） | 用：72 格起 |
| 18 | 奮起 | 2 | 12-16 03:15 | 不轉槍，沉身後挺胸大喝（rouse2.txt） | 用：仍跳了一下，槍只有一個槍尖 |
| 19 | 攻擊 | 3 | 12-16 03:16 | 平掃、下劈，不碰地、後手不鬆（atk3.txt） | 用兩段：斜劈 138～149（收在水平以下）、平掃 194～202 |
| 20 | 爆擊 | 3 | 12-16 04:20 | 躍起過頂劈，落地深蹲、劈到底（crit3.txt，10 秒） | 用：躍起過頂劈（爆擊 2，CritB）。空中那段槍被畫短，手標補成全長 |

合計 20 次（上限 30）：起始圖 2、攻擊 3、爆擊 3、待機 2、死亡 2、奮起 2，其餘各 1。教訓：長槍提示詞要寫明「只有一個槍頭、另一頭是平的綠桿、槍頭不換邊」和「兩腳黏住地面」，不寫就會換端、長兩個槍頭或換步。

巡檢 12-17 派工（加長槍、射程 +50%，本輪至多 4 次）：

| # | 項目 | 次 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|---|
| 21 | 攻擊 | 4 | 12-17 01:40 | 前衝突刺（atk4.txt） | 不用：人留在原地、一手離槍。改用原片加真的前踏（程式前移骨盆＋低跳步） |
| 22 | 爆擊 | 4 | 12-17 01:41 | 前躍重劈（crit4.txt） | 不用：同上 |

累計 22 次（上限 30）。

### 雜賀孫市火槍作品集風（巡檢 12-16 派工：上限 30 次、每槽最多 3 次；B）

原片 `combat15/reel28/<名>_try<次>.mp4`，提示詞同資料夾，送出紀錄 `shoot1.txt`。綠色槍身、洋紅槍口；提示詞寫明「槍不開火、沒有火光和煙」。

| # | 槽 | 次 | 時間 | 內容 | 結果 |
|---|---|---|---|---|---|
| 1 | 起始圖 | 1 | 12-16 07:51 | edit1.txt | 用：本機再把槍縮短、左右翻面（不算生成） |
| 2 | 普攻 | 1 | 12-16 07:52 | atk.txt | 用兩段：跨步射（AtkB）、蹲射（AtkC）；第一發把槍架到額頭上，不用 |
| 3 | 爆擊 | 1 | 12-16 07:53 | crit.txt | 只用後躍劈腿那段（CritB）；另外兩發單手拿槍、拋槍，不用 |
| 4 | 待機 | 1 | 12-16 07:54 | idle.txt | 用 |
| 5 | 跑 | 1 | 12-16 07:55 | run.txt | 用 |
| 6 | 受擊 | 1 | 12-16 07:56 | hit.txt | 用（6 秒） |
| 7 | 死亡 | 1 | 12-16 07:57 | death.txt | 用（6 秒） |
| 8 | 雜賀眾 | 1 | 12-16 07:58 | corps.txt | 用 |
| 9 | 狙擊模式 | 1 | 12-16 07:58 | sniper.txt | 用 |
| 10 | 跪射瞄準 | 1 | 12-16 07:59 | aim.txt | 用：待機、普攻、爆擊三支 |
| 11 | 三段擊 | 1 | 12-16 08:00 | stage.txt | 用：施放、待機、普攻，另剪出普攻 1（AtkA）和施法（CastA） |
| 12 | 爆擊 | 2 | 12-16 08:02 | crit2.txt | 用兩段：深弓步震退（CritA）、躍起空中射（CritC） |

合計 12 次（上限 30）：爆擊 2，其餘各 1。寫了「不開火」，原片仍有幾格畫出火光或煙；動補只看人和槍，不影響，沒有為此重生成。槍的原片幾乎沒有後座，後座由 `styles.RECOIL_CLIP` 補。

### 玉子短弓作品集風（巡檢 12-16 派工：上限 30 次、每槽最多 3 次；B）

原片 `combat15/reel29/<名>_try<次>.mp4`，提示詞同資料夾，時間見 `shoot1.txt`、`shoot2.txt`（送出時間；起始圖兩張為約略）。綠色弓身、洋紅弓梢。

| # | 槽 | 次 | 時間 | 內容 | 結果 |
|---|---|---|---|---|---|
| 1 | 起始圖 | 1 | 12-16 12:49 | edit1.txt | 不用：已經搭箭拉弓 |
| 2 | 起始圖 | 2 | 12-16 12:50 | edit2.txt | 用：本機再去掉箭、把弓畫短（不算生成），後面動作改用多連射片的第 160 格當起始圖 |
| 3 | 普攻 | 1 | 12-16 12:51 | atk.txt | 用兩段：立射（AtkA）、跨步射（AtkB） |
| 4 | 爆擊 | 1 | 12-16 12:52 | crit.txt | 用兩段：大弓步滿拉（CritA）、深劈腿滿拉（CritC） |
| 5 | 待機 | 1 | 12-16 12:53 | idle.txt | 不用：一直半拉著弓 |
| 6 | 跑 | 1 | 12-16 12:54 | run.txt | 不用：弓會變形 |
| 7 | 受擊 | 1 | 12-16 12:55 | hit.txt | 不用 |
| 8 | 死亡 | 1 | 12-16 12:56 | death.txt | 不用：倒到畫面外 |
| 9 | 仰射 | 1 | 12-16 12:56 | sky.txt | 用：亂射（ScatA） |
| 10 | 多連射 | 1 | 12-16 12:57 | multi.txt | 用：爆裂箭（BurstA）、百箭齊發（HundA）、施法拉弓（CastA） |
| 11 | 待機 | 2 | 12-16 12:59 | idle2.txt | 用 |
| 12 | 跑 | 2 | 12-16 13:00 | run2.txt | 用 |
| 13 | 受擊 | 2 | 12-16 13:01 | hit2.txt | 用 |
| 14 | 死亡 | 2 | 12-16 13:02 | death2.txt | 用 |
| 15 | 普攻 | 2 | 12-16 13:02 | atk2.txt | 用：蹲射（AtkC） |
| 16 | 爆擊 | 2 | 12-16 13:04 | crit2.txt | 用：躍起空中射（CritB），空中的身體高度由程式補正 |

合計 16 次（上限 30）：起始圖、普攻、爆擊、待機、跑、受擊、死亡各 2，仰射、多連射各 1。另有一次修圖因參數錯誤在生成前就失敗，不算。教訓：起始圖只要有箭或拉著弓，整支待機和跑都會維持拉弓；先確定起始圖是「弓自然垂著、手上沒有箭」再送動作。

### 伊達騎馬雛形（showreel-workflow 第 8 節；巡檢 12-17 派工，騎手上限 8 次；B）

演員跨坐灰色鞍架、側面固定鏡頭，原片不畫馬。提示詞在 `target/flowhmr/land/b-placeholder/combat15/date_mount/rider/`。

| # | 項目 | 次 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|---|
| 1 | 單手刀 | 1 | 12-17 02:44 | sword.txt | 用：待機、跑、揮刀（Idle、Run、SlashA） |
| 2 | 長火槍 | 1 | 12-17 02:45 | gun.txt | 用：持槍待機、跑、開槍（GunIdle、GunRun、GunShot） |
| 3 | 切換 | 1 | 12-17 02:46 | swap.txt | 不用：背後沒有槍，槍從身側冒出來 |
| 4 | 切換 | 2 | 12-17 02:49 | swap2.txt | 用：收刀、摸背拿槍，倒放成收槍、拔刀（Stow、Draw、Back、Unsheathe） |

合計 4 次（上限 8）。另有起始圖修圖 3 張、馬的設定圖 2 張。教訓：綠色的槍有手標時追蹤會忽略手標，改用顏色追蹤就對；槍被身體擋住的「摸背」段要關掉雙手貼合，手才真的伸到背後。

### 伊達騎馬量產（巡檢 12-17 派工；平時上限 24、開大上限 15，都含雛形的 4 次；B）

提示詞在 `target/flowhmr/land/b-placeholder/combat15/date_mount/rider/`。

平時型態：

| # | 項目 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 5 | 普攻斜劈 | 12-17 07:42 | d_atk1.txt | 用：右前斜劈（AtkA） |
| 6 | 普攻橫掃 | 12-17 07:42 | d_atk2.txt | 不用：劈到頭頂上，和斜劈一樣 |
| 7 | 普攻反手 | 12-17 07:42 | d_atk3.txt | 不用：劈到頭頂上 |
| 8 | 爆擊重劈 | 12-17 07:43 | d_crit1.txt | 用：馬揚前蹄後重劈（CritA） |
| 9 | 爆擊探身 | 12-17 07:43 | d_crit2.txt | 用第一下：半身探出大劈（CritB） |
| 10 | 爆擊大橫掃 | 12-17 07:43 | d_crit3.txt | 不用：揮到一半多出第二把刀 |
| 11 | 衝刺 | 12-17 07:44 | d_dash.txt | 用：Q（Dash） |
| 12 | 待機 | 12-17 07:44 | d_idle.txt | 用：待機 2、3（Idle2、Idle3） |
| 13 | 施法 | 12-17 07:44 | d_cast.txt | 用：左掌推出＝W（CastL）、舉刀＝施法（CastS） |
| 14 | 受擊 | 12-17 07:44 | d_hit.txt | 不用：受擊時揮了刀 |
| 15 | 死亡 | 12-17 07:45 | d_death.txt | 用：死亡（Death） |
| 16 | 普攻橫掃 2 | 12-17 07:46 | d_atk2b.txt | 用：倒播成正手橫掃（AtkB），也拼出衝步大橫掃（CritC） |
| 17 | 普攻反手 2 | 12-17 07:46 | d_atk3b.txt | 用：反手劈（AtkC） |
| 18 | 受擊 2 | 12-17 07:46 | d_hitb.txt | 用：受擊（Hit） |

平時合計 18 次（上限 24）。教訓：提示詞寫「往外側橫掃」仍會劈過頭頂，要寫明刀維持在胸口高度。

開大型態：

| # | 項目 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 5 | 開槍 2 | 12-17 08:33 | g_shot2.txt | 用：槍口上挑快射（GunShot2）；原意是腰射，實際拍成肩射 |
| 6 | 開槍 3 | 12-17 08:33 | g_shot3.txt | 用：伏身瞄準（GunShot3） |
| 7 | 爆擊 3 | 12-17 08:33 | g_crit3.txt | 用：轉身蓄力重射（GunCritC）；後段會站起來，只取站起來之前 |
| 8 | 受擊 | 12-17 08:34 | g_hit.txt | 用：受擊（GunHit） |
| 9 | 爆擊 1 | 12-17 08:34 | g_crit1.txt | 用：後座掀翻上身（GunCritA） |
| 10 | 爆擊 2 | 12-17 08:34 | g_crit2.txt | 用：掄槍一圈重射（GunCritB） |
| 11 | 死亡 | 12-17 08:35 | g_death.txt | 用：死亡（GunDeath） |
| 12 | 施法 | 12-17 08:35 | g_cast.txt | 不用：演員是左手扣扳機，推出去的是右手，進遊戲會變成拿槍往前捅；改用平時的左掌推出加畫一支綠槍 |
| 13 | 衝刺 | 12-17 08:35 | g_dash.txt | 用：Q（GunDash） |

開大合計 13 次（上限 15）。教訓：起始圖要先確認是哪隻手扣扳機；提示詞寫了「不要火光」仍偶爾有火光，不影響動補。

## 2026-12-17 真田幸村作品集風（巡檢第二批第 1 位；使用者「OK了 就用這個工作流繼續吧」；上限 30 次、每槽 ≤3；B）

十文字槍（綠桿、洋紅十字槍頭），起始圖由本多起始圖改圖。原片與提示詞在 `target/flowhmr/land/b-placeholder/combat15/reel30/`。

| # | 項目 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|
| 1 | 起始圖 | 12-17 22:41 | 把本多起始圖換成紅甲真田、十字形洋紅槍頭（edit1.txt） | 用：start.png |
| 2 | 攻擊 | 12-17 22:43 | 連刺、迴身掃、挑起下壓刺連續 10 秒（atk.txt） | 用三段：連刺、後擺迴掃、挑起下壓刺 |
| 3 | 爆擊 1 | 12-17 22:44 | 躍起下刺（crit1.txt） | 用：空中舉槍時槍頭朝後是前搖 |
| 4 | 爆擊 2 | 12-17 22:45 | 頭頂迴旋後大掃（crit2.txt） | 用 |
| 5 | 爆擊 3 | 12-17 22:46 | 前衝重刺後橫掃（crit3.txt） | 不用：橫掃往身後掃 |
| 6 | 待機 | 12-17 22:47 | 腳黏地、輕快呼吸 10 秒（idle.txt） | 用：切 4／6／10 秒三支 |
| 7 | 跑 | 12-17 22:47 | 原地跑（run.txt） | 用 |
| 8 | 受擊 | 12-17 22:48 | hit.txt | 用：槍被震到直立約 1.5 秒，裁短加速 |
| 9 | 死亡 | 12-17 22:49 | 槍頭全程朝左（death.txt） | 用 |
| 10 | 施法 | 12-17 22:50 | cast.txt | 用 |
| 11 | 勇士振奮 | 12-17 22:51 | 高舉長槍呼喊（rally.txt） | 用 |
| 12 | 炎牙 | 12-17 22:51 | fangs.txt | 不用：槍橫架在肩上、伸到身後 |
| 13 | 第一勇士 | 12-17 22:52 | 頓槍蓄力後壓低架勢（warrior.txt） | 用 |
| 14 | 爆擊 3 | 12-17 22:53 | 寫明橫掃往畫面左（crit3b.txt） | 用前衝重刺那段；後面的橫掃仍往身後，不用 |
| 15 | 炎牙 | 12-17 22:54 | 單次前衝直刺，槍不上肩（fangs2.txt） | 用 |
| 16 | 爆擊 3（巡檢 12-18 退回後另給 3 次） | 12-18 02:28 | 轉身一圈、躍步，槍由後上方掄一大圈重劈到前下方（crit4.txt） | 用：轉身 68～92、躍起掄圓 130～190、劈到前下方 200 |
| 17 | 爆擊 2（同槽第 2 次） | 12-18 02:42 | 迴旋後水平大掃穿過正前方、繼續掃到另一側（crit2b.txt） | 不用：沒有迴旋，掃到正前方後又往身後收，大半時間槍頭在身後 |

目前合計 17 次（上限 30）。爆擊 3 這槽 3 次（巡檢另外加給的 3 次用了 1 次），爆擊 2 這槽 2 次。

## 2026-12-18 淺井長政作品集風（巡檢第二批第 2 位；巡檢說真田烘焙空檔可先開始；上限 30、每槽 ≤3；B）

武士刀雙手持（螢光綠刀身、洋紅刀尖、金色刀鐔、黑柄）。原片在 `target/flowhmr/land/b-placeholder/combat15/reel31/`。

| # | 項目 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|
| 1 | 起始圖 | 12-18 02:46 | 由真田起始圖改圖：深藍甲冑、金色半月前立，武士刀中段構，螢光綠刀身、洋紅刀尖（edit1.txt） | 用：start.png |
| 2 | 普攻 | 12-18 02:49 | 踏步正劈、袈裟斬、平突，連續 10 秒（atk.txt） | 待評估 |
| 3 | 爆擊 1 | 12-18 02:50 | 大上段一刀直劈到膝高（crit1.txt） | 待評估 |
| 4 | 爆擊 2 | 12-18 02:51 | 轉身一圈後水平大斬穿過正前方（crit2.txt） | 待評估：84～120 有白色刀光殘影 |
| 5 | 爆擊 3 | 12-18 02:52 | 低位拉刀、躍步斜斬到左下（crit3.txt） | 待評估 |
| 6 | 待機 | 12-18 02:53 | 中段構呼吸（idle.txt） | 待評估 |
| 7 | 跑 | 12-18 02:54 | 原地跑、刀低持朝前（run.txt） | 待評估 |
| 8 | 爆擊 2（同槽第 2 次） | 12-18 05:18 | 踏步大袈裟：右肩上方斜劈到左膝下、深弓步（crit2.txt；第 1 次有白色刀光，巡檢要求重拍） | 用：R31CritB |
| 9 | 爆擊 3（同槽第 2 次） | 12-18 05:19 | 沉身大橫斬：腰高水平斬穿過正前方（crit3.txt；第 1 次是躍起下劈，和爆擊 1 太像） | 用：R31CritC（收刀後一度單手，左手用 LEFT_HOLD 握回） |
| 10 | 受擊 | 12-18 05:20 | 中段構被擊中、退一步後回架式（hit.txt） | 用：R31Hit |
| 11 | 死亡 | 12-18 05:21 | 跪下後向前倒、刀平放（death.txt） | 用：R31Death（加速 2 倍） |
| 12 | 施法 | 12-18 05:22 | 刀直立在面前凝神、跺腳收回中段（cast.txt） | 用：R31CastA |
| 13 | 一刀．牙 | 12-18 05:23 | 拉刀到右腰、踏步水平快斬送出刀牙（fang.txt） | 用：R31FangA |
| 14 | 一刀．閃瞬 | 12-18 05:24 | 低身衝刺、斜上一閃（flash.txt） | 用：R31FlashA |
| 15 | 一刀．空牙 | 12-18 05:25 | 高舉刀蓄力、踏地垂直巨斬到地面（sky.txt） | 用：R31SkyA |
| 16 | 一刀．連牙斷空 | 12-18 05:26 | 原地六連斬（endless.txt） | 用：R31EndlessA |
| 17 | 普攻（同槽第 2 次） | 12-18 05:27 | 正劈、袈裟、平突分開、短起手（atk2.txt） | 用：普攻2 袈裟、普攻3 平突；普攻1 仍用第 1 次的正劈（第 2 次的正劈太小） |

| 18 | 普攻（同槽第 3 次，巡檢 12-18 退回：刀停在空中） | 12-18 09:20 | 正劈、袈裟都劈到刀尖低於腰、不停在空中（atk3.txt） | 用：普攻1 正劈、普攻2 袈裟 |
| 19 | 爆擊 3（同槽第 3 次，巡檢退回：命中格單手） | 12-18 09:21 | 大橫斬加「雙手整個揮擊與收勢都握在柄上」（crit3c.txt） | 用：R31CritC |

目前合計 19 次（上限 30）。普攻、爆擊 3 兩槽各 3 次（用完），爆擊 2 兩次。

## 2026-12-18 稻姬作品集風（巡檢第二批第 3 位；巡檢說淺井空檔可先準備原片；上限 30、每槽 ≤3；B）

長和弓（螢光綠弓身、洋紅弓梢、白弦），左手持。原片在 `target/flowhmr/land/b-placeholder/combat15/reel32/`。

| # | 項目 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|
| 1 | 起始圖 | 12-18 07:20 | 由玉子起始圖改圖：綠上衣、灰袴、長馬尾、比身高略長的和弓（edit1.txt） | 用 |
| 2 | 普攻 | 12-18 07:23 | 開闊站姿三種射：站射拉滿、踏步射、低身射（atk.txt） | 用：普攻1 立射（第一發）；踏步、低身兩種不清楚，另拍 #14、#15 |
| 3 | 爆擊 1 | 12-18 07:24 | 原地轉身一圈後拉滿重射（crit1.txt） | 用：爆擊1 轉身射 |
| 4 | 爆擊 2 | 12-18 07:25 | 起跳空中拉滿射、落地深蹲（crit2.txt） | 用：爆擊2 躍射（動補把人放回地上，起跳段高度由程式補回） |
| 5 | 爆擊 3 | 12-18 07:26 | 高舉弓後下壓拉到極滿、後座力（crit3.txt） | 用：爆擊3 大拉滿後仰 |
| 6 | 待機 | 12-18 07:27 | 開闊站姿呼吸（idle.txt） | 用：待機三支 |
| 7 | 跑 | 12-18 07:28 | 原地跑、弓直持身側（run.txt） | 用：跑 |
| 8 | 受擊 | 12-18 10:21 | 胸口被打、後跳一步站回（hit.txt） | 用 |
| 9 | 死亡 | 12-18 10:22 | 跪倒後往前趴下、弓仍在左手（death.txt） | 用 |
| 10 | 施法 | 12-18 10:23 | 快速拉滿弓（cast.txt） | 用 |
| 11 | 蠍毒箭 | 12-18 10:24 | 吹指、抹弦、滿弓（venom.txt） | 用 |
| 12 | 風之祈 | 12-18 10:25 | 合掌吸氣、張臂放風（pray.txt） | 用 |
| 13 | 融影術 | 12-18 10:26 | 單膝沉身躲藏、低身潛行（meld.txt） | 用 |
| 14 | 普攻（同槽第 2 次） | 12-18 10:32 | 專拍跨步射，放箭後拉弦手立刻離臉（atkB.txt） | 用：普攻2 跨步射 |
| 15 | 普攻（同槽第 3 次） | 12-18 10:33 | 專拍沉身射（atkC.txt） | 用：普攻3 沉身射 |

目前合計 15 次（上限 30）。普攻槽 3 次用完。

## 2026-12-18 濃姬雙短銃作品集風（巡檢第二批第 4 位；上限 30、每槽 ≤3；B）

右手槍：螢光綠槍身、洋紅槍口；左手槍：亮藍槍身、黃槍口；鏡頭 3/4 側前方。原片在 `target/flowhmr/land/b-placeholder/combat15/reel33/`。

| # | 項目 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|
| 1 | 起始圖 | 12-18 12:20 | 由稻姬起始圖改圖：紅色短和服、黑長髮、右手綠＋洋紅槍、左手藍＋黃槍、3/4 側前方（edit1.txt） | 用 |
| 2 | 待機 | 12-18 12:29 | 輕快站姿、雙槍垂在身側（idle.txt） | 用：待機三支 |
| 3 | 跑 | 12-18 12:30 | 原地輕跑（run.txt） | 用 |
| 4 | 普攻 右手射 | 12-18 12:32 | 右手翻腕舉槍平伸開槍（atkR.txt） | 不用：她面向鏡頭，伸向畫面右邊的是左手藍槍，拍成左手射 |
| 5 | 普攻 左手射 | 12-18 12:33 | 左手翻腕舉槍（atkL.txt） | 用：普攻 2 左手射 |
| 6 | 普攻 雙槍 | 12-18 12:34 | 右手開槍、左槍舉在臉旁戒備（atkX.txt） | 用：普攻 3 右射左戒備 |
| 7 | 爆擊 1 | 12-18 12:35 | 原地轉一圈甩槍後右手射（crit1.txt） | 用：爆擊 1 轉身甩槍射 |
| 8 | 爆擊 2 | 12-18 12:36 | 滑步側身雙槍齊射（crit2.txt） | 用：爆擊 2；第 105～110 格槍口有火光、40～60 格地上有揚塵，火光格不取 |
| 9 | 爆擊 3 | 12-18 12:37 | 躍起空中向下射（crit3.txt 第一版，存 crit3_v1.txt） | 不用：左槍平射，且 96～130 格槍口火光和煙（違反原片不出火光規則） |
| 10 | 受擊 | 12-18 12:39 | 胸口被打、後跳一步（hit.txt） | 用 |
| 11 | 死亡 | 12-18 12:40 | 跪倒側躺、雙槍在手（death.txt） | 用 |
| 12 | 施法 | 12-18 12:41 | 轉槍後雙槍交叉面前（cast.txt） | 用 |
| 13 | 連銃 | 12-18 12:42 | 張臂旋轉亂射（volley.txt） | 用 |
| 14 | 火藥踢擊 | 12-18 12:43 | 迴旋高踢（kick.txt） | 用 |
| 15 | 灼熱爆裂投擲 | 12-18 12:44 | 右手低手拋擲（bomb.txt） | 用 |
| 16 | 普攻 右手射（同槽第 2 次） | 12-18 13:08 | 加「轉右肩朝目標、只有右手綠槍瞄準」（atkR2.txt） | 用：普攻 1 右手射 |
| 17 | 爆擊 3（同槽第 2 次） | 12-18 15:34 | 改成右手綠槍向下 45°、左槍舉在頭旁，再加一句槍口前空氣全程乾淨（crit3.txt）；15:34:42 先以 8 秒送出被本機參數檢查擋下（只接受 6／10 秒），未送到 Grok、不計次 | 用：爆擊 3 右手射；仍有 88～112 格（24fps）火光和煙，合成時跳過，開槍格取火光前一格 |

目前合計 17 次（上限 30）。

## 2026-12-18 前田利家作品集風（巡檢第二批第 5 位，濃姬空檔先準備原片；B）

原片在 `target/flowhmr/land/b-placeholder/combat15/reel34/`，由真田起始圖改圖。

| # | 項目 | 時間 | 提示詞／改動 | 結果 |
|---|---|---|---|---|
| 1 | 起始圖 | 12-18 12:46 | 真田起始圖改成前田：無頭盔長馬尾、紅甲金邊（edit1.txt） | 待評估 |
| 2 | 待機 | 12-18 12:48 | idle.txt | 待評估 |
| 3 | 跑 | 12-18 12:49 | run.txt | 待評估 |
| 4 | 普攻 A | 12-18 12:50 | 高舉過頂大砸（atkA.txt） | 待評估 |
| 5 | 普攻 B | 12-18 12:51 | 大幅水平橫掃（atkB.txt） | 待評估 |
| 6 | 普攻 C | 12-18 12:52 | 長距離弓步直刺（atkC.txt） | 待評估 |
| 7 | 爆擊 1 | 12-18 12:53 | 頭頂風車一圈後斜砸到地（crit1.txt） | 待評估 |
| 8 | 爆擊 2 | 12-18 12:54 | 躍起落地下刺插地（crit2.txt） | 待評估 |
| 9 | 爆擊 3 | 12-18 12:56 | 原地轉身一圈平掃接直刺（crit3.txt） | 用：爆擊 3（轉身段 156～161 格有白色弧線，合成時跳過） |
| 10 | 受擊 | 12-18 18:26 | 胸口被打、手臂和槍往後甩、後退一步（hit.txt） | 用 |
| 11 | 死亡 | 12-18 18:27 | 後退、單膝拄槍、側倒（death.txt） | 用 |
| 12 | 施法 | 12-18 18:28 | 槍直立胸前、跺腳、槍尾拄地（cast.txt） | 用 |
| 13 | 衝擊槍 | 12-18 18:29 | 低身由後下往前上的大挑擊（impact.txt） | 用；中段有跳起，要補離地高度 |
| 14 | 神現一擊 | 12-18 18:30 | 蹲低後三步衝刺長距離直刺（divine.txt） | 用 |
| 15 | 狂怒．槍之又左 | 12-18 18:31 | 轉槍一圈、舉槍過頭怒吼（fury.txt） | 用 |
| 16 | 爆擊 2（同槽第 2 次） | 12-18 20:41 | 寫明落地時右手在槍頭側、左手在槍尾側、槍頭朝前下插地，加「插地不起塵」（crit2.txt；第一版存 crit2_v1.txt） | 用：第一版落地後兩手前後對調，遊戲裡槍頭朝後 |

目前合計 16 次（上限 30）。普攻 A 原片 111～150 格（30fps）有弧線和揚塵、爆擊 1 原片 84～110 格有白色弧線，合成時跳過或只留短暫幾格。

## 2026-12-18 戰斧四位起始圖（巡檢第一個批次；方向表待巡檢回覆，攻擊原片未生成；B）

原圖：前田起始圖。檔案在 `target/flowhmr/land/b-placeholder/combat15/reel35/`。斧柄螢光綠、斧頭洋紅、刃朝前（畫面左）、右手單手握。

| # | 英雄 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 1 | 島津義弘 | 12-18 21:01 | edit_shimazu.txt | 待用 |
| 2 | 村上義清 | 12-18 21:02 | edit_murakami.txt | 待用（頭巾蓋住頭） |
| 3 | 大熊朝秀 | 12-18 21:03 | edit_okuma.txt | 待用 |
| 4 | 小島貞興 | 12-18 21:04 | edit_kojima.txt | 待用 |

## 2026-12-18 戰斧四位原片（巡檢核可方向表後；B）

提示詞與影片在 `target/flowhmr/land/b-placeholder/combat15/reel35/`（`<英雄>_<招>.txt`、`<英雄>_<招>_try<n>.mp4`）。起始圖見上一節。每位 8 支：待機、跑、普攻三招、爆擊三招，10 秒，送出前逐字比對 SAME。

| 英雄 | 次數 | 說明 |
|---|---|---|
| 島津義弘 | 8 | 全部可用；爆擊1 躍起時頭頂出框幾格 |
| 村上義清 | 8 | 全部可用 |
| 大熊朝秀 | 10 | 人偏正面，斧頭有幾格褪色；12-19 15:50 普攻1、普攻2 重拍（try2，巡檢退回：閃光格斧還舉在肩上，改切段仍抓不到劈下格），提示詞改「不停頓、一拍劈到腰高」 |
| 小島貞興 | 10 | 普攻1、爆擊1 第一次斧往身後（畫面右）揮，重拍一次（try2）；爆擊1 try2 結尾有血花，只用之前的格 |

濃姬爆擊3 第 3 次（12-18 21:25，`reel33/crit3_try3.mp4`）：後躍、身體直立、單臂平舉射擊；開槍的是左手藍槍，爆擊3 改為左槍出彈。

## 2026-12-19 德川家康武士刀代表（第 10.2 節武士刀組，巡檢 12-19 派工；B）

方向：沉穩、重而準（小架勢、短而快的預備、一刀乾淨俐落，不花俏），和伊達的快連斬、佐佐木的長刀大弧線區分。武器沿用遊戲 weapon_katana，右手單手，藍黑刀身。檔案在 `target/flowhmr/land/b-placeholder/combat15/reel36/`（`tokugawa_<招>.txt`、`tokugawa_<招>_try<n>.mp4`），起始圖由小島起始圖改圖。

| # | 項目 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 1 | 起始圖 | 12-19 10:0x | edit1_v1.txt | 不用：人轉成 3/4 正面，腰間多一把刀柄 |
| 2 | 起始圖（第 2 次） | 12-19 10:1x | edit1.txt（強調正側面、沒有刀鞘和第二把刀） | 用（start_tokugawa.png） |
| 3～10 | 待機、跑、普攻 A／B／C、爆擊 1／2／3（各 10 秒） | 12-19 10:12～10:21 | idle／run／atkA 袈裟斬／atkB 水平橫斬／atkC 直刺／crit1 大上段直劈／crit2 逆袈裟上撩／crit3 深蹲腰斬 | 都可用；普攻 B、爆擊 3 腰間冒出刀鞘；爆擊 1 前段往身後揮，只取 6.8～9.5 秒 |
| 11～17 | 受擊、死亡、施法、東照權現、天羅地網、雷霆刃、三河之勇（各 6 秒） | 12-19 10:22～10:27 | hit／death／cast／gongen 舉刀向天／net 左臂大弧撒網／thunder 刀豎面前左掌沿刀滑過／valor 跺腳大弓步指刀怒吼 | 都可用；三河之勇跺腳時腳邊有一點揚塵 |

第 1～17 次作廢（12-19 10:50）：藍黑刀身和德川的深藏青衣甲同色，追蹤分不出刀，自動標記抓到衣擺和手臂（待機逐格 0/6）。檔案移到 `reel36/_v1_dark/`。

| # | 項目 | 時間 | 提示詞 | 結果 |
|---|---|---|---|---|
| 18 | 起始圖改刀色 | 12-19 10:55 | edit2.txt：刀身螢光綠、刀尖洋紅、刀柄黑，其餘不變 | 用（start_tokugawa_green.png） |
| 19～26 | 待機、跑、六招重拍（各 10 秒，try2） | 12-19 | 同第 3～10 次，只把刀改成綠身洋紅尖 | 待評估 |

| 27～34 | 爆擊 2 改招（try3，躍起落地斜劈，10 秒）＋受擊、死亡、施法、東照權現、天羅地網、雷霆刃、三河之勇綠刀重拍（try2，各 6 秒） | 12-19 15:1x | 爆擊 2 原為逆袈裟上撩，巡檢退回（爆擊不准往上砍）；其餘 7 支同第 11～17 次只換刀色 | 待評估 |

| 35 | 普攻 1 袈裟斬重拍（try3，10 秒） | 12-19 17:32 | 巡檢退回：原片收刀停在斜上方、從沒劈到低處，閃光格刀還舉著；提示詞改「不停頓、一拍斜劈到刀尖指地」 | 三輪都劈到左腳前，可用 |

德川上限一次性放寬到 36 次（巡檢 12-19：刀色選錯整輪重拍）；不夠可再放寬到 40（巡檢 12-19 17:2x）。目前合計 35 次。

## 2026-12-19 武士刀組第一批（山縣昌景、上杉謙信、織田信長、島左近、立花誾千代；巡檢 12-19 派工；B）

流程照德川：起始圖由德川綠刀起始圖改人物（刀身螢光綠、刀尖洋紅、右手單手），每位先拍待機驗追蹤，過了才拍其餘。檔案在 `target/flowhmr/land/b-placeholder/combat15/reel37/`，提示詞由 `reel37/gen.py` 產生。每位上限 30 次。

| 英雄 | 次數 | 內容 | 結果 |
|---|---|---|---|
| 五位 | 各 1 | 起始圖（edit_<英雄>.txt，12-19 18:18～18:20） | 都用（start_<英雄>_green.png） |
| 五位 | 各 1 | 待機（10 秒，18:21～18:25） | 山縣、上杉、信長、島左近追蹤 301/301 格都抓到刀 |
| 五位 | 各 13～14 | 跑、普攻三招、爆擊三招（各 10 秒）、受擊、死亡、施法、主動技（各 6 秒），18:30～19:24 | 山縣、上杉、信長、島左近拍完（島左近焦灼之火中途停拍）；19:24 使用者「攻擊要站在原地」，停拍 |
| 四位 | 共 13 | 原地版重拍（19:50～20:00）：山縣普攻1／普攻3／爆擊1／爆擊2，上杉普攻2／爆擊1，上杉爆擊2、信長爆擊2／爆擊3、島左近爆擊2 改單刀（巡檢：一招一刀），島左近普攻1／爆擊1／爆擊3 | 帶前衝、助跑、滑步、連斬的舊片不用 |
| 立花 | 13 | 原地版直接拍（20:05～20:15） | 拍完 |
| 上杉 | 1 | 普攻3 原地往前刺重拍（atkC try2，12-19 20:33） | 起手轉身背對鏡頭，刺出那下對，採用 |
| 島左近 | 1 | 普攻1 重拍（atkA try3，12-19 20:43）：舊片一刀揮了好幾下，改成膝高往前一記低橫斬 | 採用 |
| 三位 | 各 1 | 巡檢 12-20 退回重拍（05:00～05:04）：信長普攻3 改水平直刺（atkC try2）、立花普攻2 改腰高橫斬（atkB try2）、島左近爆擊1 改落地劈到地（crit1 try3） | 三支都採用 |

累計：山縣 19、上杉 20、信長 18、島左近 21、立花 16（各含起始圖 1 次）。

## 2026-12-20 武士刀組第二批（明智光秀、上泉信綱、柳生宗嚴、片倉景綱、立花道雪；巡檢 12-20 派工；B）

| 英雄 | 次數 | 內容 | 結果 |
|---|---|---|---|
| 五位 | 各 1 | 起始圖（綠刀洋紅尖，05:06～05:08） | 採用 |
| 五位 | 各 1 | 待機（10 秒，05:09～05:14） | 腳都沒動，採用 |
| 五位 | 共 71 | 跑、六招、受擊、死亡、施法、主動技（各 10 秒，05:15～06:29）；上泉普攻3 拍前依巡檢改成面向目標直刺 | 動補中 |

| 立花道雪 | 1 | 爆擊1 重拍（crit1b，原爆擊1 和普攻太像） | 採用 |

累計：明智 16、上泉 15、柳生 16、片倉 16、立花道雪 19（各含起始圖 1 次）。

## 2026-12-20 武士刀組第三批（宮本武藏、森蘭丸、明智秀滿、直江兼續、榊原康政；巡檢 12-20 派工；B）

| 英雄 | 次數 | 內容 | 結果 |
|---|---|---|---|
| 五位 | 共 7 | 起始圖（綠刀洋紅尖） | 採用 |
| 宮本武藏 | 15 | 待機、跑、六招、受擊、死亡、施法、主動技 4 支 | 已進遊戲；普攻3 是舊招，等重拍 |
| 宮本武藏 | 1 | 普攻3 重拍（atkC try2） | 不採用 |
| 森蘭丸 | 3 | 普攻三招 | 動補中；三招收招同姿勢、普攻B 預備刀在身後，可能要重拍 |

12-21 起使用者指示暫停 Grok（額度用完、換帳號），剩下 59 支等巡檢通知再拍。


## 2026-12-21 即夢試拍 8 招（使用者：「你改用即夢吧」；巡檢定：每招最多 2 次，試拍後巡檢看過才整批；B）

Seedance 2.5 Flash、全能參考、480P、16:9、4 秒，每支 28 點。開拍前餘額 4240。參考圖為各英雄 `start_<英雄>_green.png`，提示詞在 `target/flowhmr/land/b-placeholder/combat15/reel41/<招>.txt`、第 2 次 `<招>_try2.txt`（送出前逐字核對網頁輸入框）。第 2 次把鏡頭句改成「固定機位的全身遠景鏡頭，鏡頭從第一格到最後一格完全不動、畫面大小不變，人物始終只佔畫面高度的一半」。

| 招 | 次 | 原片四項（側面／刀光／全身／腳） | 結果 |
|---|---|---|---|
| 武藏 普攻3（直刺） | 1 | 鏡頭推近，腿出畫 | 不過 |
| 武藏 普攻3 | 2 | 全過；刺出時刀尖由低往上抬到水平 | 跑動補（`Fh_MiyamotoMusashi_R39AtkCJ`） |
| 道雪 普攻1（過頭直劈） | 1 | 鏡頭推近、腳出畫；劈下那格有殘影 | 不過 |
| 道雪 普攻1 | 2 | 劈下後整個人轉成正面對鏡頭 | 不過（2 次用完） |
| 道雪 普攻2（腰高橫斬） | 1 | 揮刀時轉正面；腰間多出刀鞘 | 不過 |
| 道雪 普攻2 | 2 | 揮刀約 5 格轉向鏡頭，之後回側面 | 邊緣，跑動補看離線姿勢（`…R38AtkBJ`） |
| 片倉 爆擊2（大力直劈） | 1 | 過；收勢略轉 3/4 | 跑動補（`…R38Crit2J`） |
| 明智 爆擊2（深蹲大橫斬） | 1 | 過；舉刀 2～3 格動態模糊 | 跑動補（`…R38Crit2J`） |
| 蘭丸 普攻A（右肩斜劈） | 1 | 過；一開始就已舉刀，收在斜下 | 跑動補（`…R39AtkAJ`） |
| 蘭丸 普攻B（胸高橫掃） | 1 | 過；實際拍成過頭劈到水平 | 跑動補（`…R39AtkBJ`） |
| 蘭丸 普攻C（胸高直刺） | 1 | 鏡頭推近；收勢刀轉向身後 | 不過 |
| 蘭丸 普攻C | 2 | 全過 | 跑動補（`…R39AtkCJ`） |

共 12 支、336 點，餘額 3904。下載檔先存 `target/flowhmr/videos/Fh_<英雄>_J41<招>.mp4`，合格的改名成 `_R38…J`／`_R39…J` 以套用新英雄設定。

離線姿勢圖（第 12～17 格，`target/flowhmr/land/b-placeholder/combat15/reel41/run41.sh`、`run41b.sh`；沒有匯入、沒有錄影）：

| 片 | 起 命中 迄（動補格） | 離線姿勢 |
|---|---|---|
| 明智 爆擊2 `R38Crit2J2` | 18 45 71 | 過：第 12 格起手臂伸直、刀水平朝前，由上往下到位 |
| 片倉 爆擊2 `R38Crit2J2` | 30 55 81 | 大致過：右手過頭直劈到地；第 14 格刀垂直朝下，第 16 格起才斜朝前低處，命中格要往後約 2 格 |
| 蘭丸 普攻A `R39AtkAJ2` | 10 39 65 | 過：右肩後方斜劈到腰高、刀尖略朝下 |
| 蘭丸 普攻B `R39AtkBJ2` | 18 45 71 | 過：過頭劈到胸高水平、手臂伸直 |
| 蘭丸 普攻C `R39AtkCJ2` | 15 32 58 | 過：肩前直刺到胸高水平；第 14 格刀正對鏡頭看不到，命中格要往後 2 格 |
| 武藏 普攻3 `R39AtkCJ2` | 30 50 76 | 過：直刺，刀尖由略低抬到水平（約 20°） |
| 道雪 普攻2 `R38AtkBJ2` | 38 55 81 | 邊緣：腰高橫掃到水平朝前，但揮刀時身體正面朝鏡頭 |

蘭丸三招：A 斜劈收在腰高、B 過頭劈收在胸高水平、C 直刺，三招可分，都沒有往上撩。


## 2026-12-21 即夢：第二批收尾與第三批森蘭丸（巡檢 12-21 決定；B）

第二批收尾（每招最多 2 次的規則下，道雪普攻1 巡檢另給 2 次）：

| 招 | 次 | 原片四項 | 處理 |
|---|---|---|---|
| 道雪 普攻1（過頭直劈） | 3 | 劈下那幾格有大片弧形殘影；收勢轉成 3/4 朝鏡頭 | 不過 |
| 道雪 普攻1 | 4 | 固定機位全身；直劈到膝高、只砍一刀；殘影縮到 3 格的動態模糊；身體約 3/4 | 跑動補（`…R38AtkAJ` → `R38AtkA2`，起 命中 迄 44 62 88），身體朝向看動補結果 |

離線姿勢（烘進現行槽名，`reel41/run41c.sh`～`run41e.sh`）：武藏 `R39AtkC2` 過；明智 `R38Crit22` 過；片倉 `R38Crit22` 命中格 57 時第 14 格刀仍垂直，改 61 後第 14 格刀斜朝前低處、過；道雪 `R38AtkB2` 過（動補結果身體側面、第 14 格刀水平朝前）。

第三批森蘭丸（第二輪提示詞從頭用；4 秒 28 點、10 秒 70 點）：

| 招 | 次 | 原片四項 | 處理 |
|---|---|---|---|
| 爆擊1（臉前橫拉再前甩） | 1 | 刀照字面變成一把綠色扇子（第 9～40 格） | 不過 |
| 爆擊1 | 2 | 刀從臉前繞到頭後再往前下甩到水平（影片第 32 格）；繞刀時身體約 3/4 背對，看動補結果 | 跑動補（命中動補 40） |
| 爆擊2（深蹲腰高大橫掃） | 1 | 蓄力時轉身背對鏡頭 | 不過 |
| 爆擊2 | 2 | 在即夢卡 99% 約 1.5 小時才出片；全程側面、深蹲停留後短舉刀劈到水平（影片第 49 格），和爆擊1、3 的差別是深蹲停留與沒有跳 | 跑動補（命中動補 61） |
| 爆擊3（原地小跳落地前下劈到水平） | 1 | 過 | 跑動補 |
| 受擊 | 1 | 過 | 跑動補 |
| 死亡 | 1 | 過（後退、跪、側倒、躺到結束） | 跑動補 |
| 施法（蓄力後前指） | 1 | 過；前指時左手也搭到刀柄（動補用單手） | 跑動補 |
| 響雨 echoing_rain | 1 | 過；收勢約 45° 朝鏡頭 | 跑動補，看動補結果 |
| 五月雨 samidare | 1 | 過；舉刀再劈到水平後停兩秒 | 跑動補 |
| 瞬步 shunpo | 1 | 過 | 跑動補 |
| 嵐 storm_arrow | 1 | 過 | 跑動補 |
| 待機（10 秒） | 1 | 過 | 跑動補 |
| 跑步（10 秒，原地） | 1 | 過 | 跑動補 |

第三批到此 14 支、476 點（上限 2500）；道雪第 3、4 次 56 點算第二批。餘額 3372。

### 12-21 巡檢退回：武藏爆擊2 與普攻3 同為單手平刺

並排圖（離線第 4～18 格）：普攻2 是雙手過頭直劈、普攻3 是單手平刺、爆擊2 是由下往上撩到平刺；爆擊2 出手後與普攻3 幾乎同一姿勢、幅度也差不多，照使用者「爆擊要大動作、不和普攻共用」重拍爆擊2。普攻2、3 整招分得出來，不重拍。

| 招式 | 第幾次 | 結果 | 處理 |
|---|---|---|---|
| 武藏 爆擊2（大幅水平橫掃，`reel41/musashi_crit2_j.txt`） | 1 | 往右後方扭身蓄力、半圈橫掃停在前方；第 30～36 格有淡綠刀光殘影，扭身時背半對鏡頭 | 先跑動補（`Fh_MiyamotoMusashi_R39Crit2J`，命中約 45），離線姿勢看過再決定 |

另：蘭丸爆擊2 第 1 次卡在 99% 超過 1 小時，巡檢定為生成失敗、不佔名額；即夢沒有退點（餘額未回升）。第三批到此 15 支、504 點，餘額 3344。

### 12-21 六招全程並排圖自判（巡檢標準：三普攻／三爆擊類型要不同、爆擊幅度大於普攻、不上撩）

- 蘭丸：普攻1 過頭劈、普攻2 也是過頭劈到平舉 → 普攻2 重拍；爆擊1 過頭劈、爆擊2 由低經垂直再劈下、爆擊3 跳起過頭劈 → 三招同類，爆擊1、2 重拍（爆擊3 跳劈留著）。
- 武藏：普攻1 單手過頭劈、普攻2 雙手過頭劈 → 普攻1 重拍；爆擊1、爆擊3 都是過頭劈到低處 → 爆擊1 重拍（爆擊2 已改橫掃）。
- 道雪（附帶看過，未重拍）：普攻3 全程刀垂在前下方幾乎不動；爆擊2 低位、幅度小。

| 招式 | 第幾次 | 結果 | 處理 |
|---|---|---|---|
| 蘭丸 普攻2 橫斬（`reel42/ran_atkB_h.txt`） | 1 | 前 40 格不動，最後由前下方往上抬到平舉，沒有橫斬、略往上 | 不過 |
| 蘭丸 普攻2 斜劈（`ran_atkB_d.txt`） | 2 | 刀扛右肩、刀尖朝後，第 33～36 格從肩上斜劈到前下方，收在前下方 | 跑動補（`R39AtkBD`，命中約 46） |
| 蘭丸 爆擊1 大幅橫掃（`ran_crit1_h.txt`） | 1 | 一開始刀已扛在右肩後，第 27 格由肩後往前下方大幅斜劈，收在前下方；實際是斜劈、幅度大 | 當斜劈用，跑動補（`R39Crit1H`，命中約 36） |
| 蘭丸 爆擊2 弓步突刺（`ran_crit2_t.txt`） | 1 | 第 42～48 格深弓步、手臂伸直平刺，幅度大 | 跑動補（`R39Crit2T`，命中約 58） |
| 武藏 普攻1 橫斬（`reel41/mus_atkA_h.txt`） | 1 | 刀由前下方舉到垂直再往前劈平，仍是直劈 | 不過 |
| 武藏 普攻1 斜劈（`mus_atkA_d.txt`） | 2 | 刀扛右肩，第 27～33 格斜劈到前下方（第 30 格有淡綠殘影） | 跑動補（`R39AtkAD`，命中約 40） |
| 武藏 爆擊1 弓步突刺（`mus_crit1_t.txt`） | 1 | 第 15～39 格蹲低收刀蓄力，第 42～45 格深弓步平刺，幅度大 | 跑動補（`R39Crit1T`，命中約 56） |

武藏爆擊2 重拍片離線看過：第 6～10 格刀拉到右肩後，第 14 格橫掃到正前方，過（烘時命中改 40）。第三批到此 22 支、728 點，餘額 3148。

### 12-21 直江兼續（第三批第二位，即夢，提示詞 `target/flowhmr/land/b-placeholder/combat15/reel43/naoe_*.txt`）

六招開拍前就照六招全程標準分類：普攻 過頭直劈（atkA）／斜劈（atkB）／平刺（atkC）；爆擊 扭身大橫掃（crit1）／弓步突刺（crit2）／後仰大劈（crit3）。技能：直江印（cast，左手推地）、履及（蹲低後站起）、劃心為籬（刀豎胸前、左手撐盾）、七柱槍（連刺三下）、愛染明王（刀舉天蓄力）。待機、跑步各 10 秒。15 支共 504 點，送出後餘額 2644；第三批累計 1232 點。

直江原片自查（全部第 1 次）：普攻1 刀舉到頭頂後劈到前下方、普攻2 刀扛右肩斜劈、普攻3 低架後平刺；爆擊1 扭身（第 18～39 格背半對鏡頭）後大橫掃到平舉、爆擊2 深弓步突刺、爆擊3 刀舉過頭拉到背後再大劈到前下方——三普攻起手不同、三爆擊類型不同且幅度大於普攻。受擊、死亡、施法、履及（蹲下後沒站起）、劃心為籬（刀沒豎直、左手前推）、七柱槍（連刺）、愛染明王（刀舉過頭）都可用。跑動補（`reel43/spec_naoe.txt`）。

### 12-21 道雪撤回交付（巡檢：有已知問題不交）：重拍 3 招，每招先只拍 1 次

普攻1 直劈、普攻2 橫掃、爆擊1 大上段劈保留。普攻3 原片刀垂在前下方幾乎不動、爆擊2／3 偏低偏小 → 普攻3 改平刺（`reel41/dosetsu_atkC_t.txt`）、爆擊2 改扭身大橫掃（`dosetsu_crit2_h.txt`）、爆擊3 改弓步突刺（`dosetsu_crit3_t.txt`）。3 支 84 點，送出後餘額 2560（下限 2000，可用 560）。第三批累計 1316 點。

| 招式 | 第幾次 | 結果 | 處理 |
|---|---|---|---|
| 道雪 普攻3 平刺 | 1 | 第 21～24 格從腰旁平刺到手臂伸直，幅度中等 | 過，烘進 `R38AtkC2`（命中 30） |
| 道雪 爆擊2 扭身橫掃 | 1 | 扭身時轉成正對鏡頭，第 51 格起刀尖直指鏡頭（只剩一點綠） | 不過，列清單；不拍第 2 次（等點數） |
| 道雪 爆擊3 弓步突刺 | 1 | 第 48～51 格深弓步平刺，幅度大（第 51 格有淡殘影） | 過，烘進 `R38Crit32`（命中 63） |

道雪因爆擊2 仍有已知問題，暫不交付。

### 12-21 蘭丸爆擊1 巡檢不過（和普攻1 同招）→ 即夢重拍 1 次

巡檢判：六招全程圖爆擊1 與普攻1 都是舉刀過頭劈到前下方，第 6～18 格逐格對得上，屬於爆擊和普攻共用，不准。重拍指定「大幅水平橫斬」（`reel42/ran_crit1_w.txt`，28 點，餘額 2532）。原片第 9～45 格刀水平收在身後腰高，第 48～51 格扭腰橫掃到身前手臂伸直，和其他五招不同類、幅度大 → 過，烘進 `R39Crit12`。第一次烘用了原片格號 24 50 76 沒乘 1.25，橫掃落在片尾、出手格刀還垂在身後（run42i 作廢）；改 37 63 89 重烘（run42j）。原交付資料夾先移到 `target/fxgen/b44_axe/held42/`，重錄定格過了再重交。第三批累計 1344 點。

### 12-21 直江普攻2 重拍（離線六招全程圖：普攻1、普攻2 同招）

離線六招全程圖第 1、2 列第 4～10、14～18 格幾乎一樣；回頭看原片，普攻2 雖然提示詞寫「刀扛右肩斜劈」，實際和普攻1 一樣把刀水平舉在頭上再直劈（第 42～45 格），先前原片自查看錯。即夢重拍 1 次改「腰高橫斬」（`reel43/naoe_atkB_h.txt`，刀收右腰後、水平掃到身前、不舉過肩），28 點，餘額 2504。同一提示詞在武藏出得來斜劈、直江卻變直劈，所以斜劈不保證，側拍要分開直劈時改用腰高橫斬。第三批累計 1372 點。

| 招式 | 第幾次 | 結果 | 處理 |
|---|---|---|---|
| 直江 普攻2 腰高橫斬 | 2（重拍 1） | 第 0～36 格刀垂在身前不動、沒有收到腰後；第 39～42 格只把刀從前下方抬到水平（往上抬，不是橫斬）；第 42 格起刀身變灰細，追蹤色丟失 | 不過，列清單；照巡檢上限不再拍。遊戲先用原普攻2 進行其他驗證，直江不交付 |

### 12-21 巡檢第 2 輪（最多 112 點）：直江普攻2、道雪爆擊2 再拍

巡檢選擇把剩下點數用來收掉掛著的英雄，榊原不拍半套。兩招都套用蘭丸爆擊1 成功的寫法（刀先水平收到身後、扭腰橫掃到身前），並加「刀身全程螢光綠、刀尖洋紅不變色」。

| 招式 | 第幾次 | 結果 | 處理 |
|---|---|---|---|
| 直江 普攻2 小幅水平橫斬（`reel43/naoe_atkB_w.txt`） | 3（重拍 2） | 第 21～39 格刀水平收在腰後，第 42～45 格掃到身前胸口高，顏色全程沒變；和普攻1 過頭劈、普攻3 平刺不同類 | 過，烘進 `R39AtkB2`（`flowhmr_tab --src-frame 22 44 66`，run43c） |
| 道雪 爆擊2 大幅水平橫斬（`reel41/dosetsu_crit2_w.txt`） | 3（重拍 2） | 第 9～24 格刀收在身後腰高，第 27～33 格扭身掃到身前手臂伸直；和爆擊1 大上段劈、爆擊3 弓步突刺不同類 | 過，烘進 `R38Crit22`（`flowhmr_tab --src-frame 12 31 52`，run41o） |

兩支各 28 點，送出後餘額 2448（下限 2000）。即夢暫停：榊原、明智秀滿、第四批等使用者決定點數。第三批累計 1428 點。
| 直江 爆擊1 深蹲下段大橫掃（`reel43/naoe_crit1_l.txt`，巡檢指定，原爆擊1 動補後和普攻1 同招） | 2（重拍 1） | 第 18 格起深蹲，第 21～45 格刀收在身後，第 48～54 格扭腰掃到身前手臂伸直、身體仍蹲低；收尾刀在胸口高而非膝高；第 51～54 格有洋紅拖影 | 過（和普攻2 腰高小橫斬以蹲姿、幅度區分），烘進 `R39Crit12`（`--src-frame 30 53 75`，run43e），拖影段看離線圖再確認。28 點，餘額 2420 |
| 道雪 爆擊3 極深弓步突刺（`reel41/dosetsu_crit3_l.txt`，巡檢 12-21：原爆擊3 和普攻3 平刺逐格對得上） | 2（重拍 1） | 第 0～30 格刀高收在右肩上方，第 33～36 格後腳伸直、身體壓到很低全力刺出；起手高度與身體高度都和普攻3（從前下方抬平刺出）分得開 | 過，烘進 `R38Crit32`（`--src-frame 22 36 58`，run41p）。28 點，餘額 2392；本輪額度放寬到 196 點，已用 112 點 |
| 直江 爆擊2 極深弓步突刺（`reel43/naoe_crit2_l.txt`，離線圖：原爆擊2 和普攻3 平刺逐格對得上；用巡檢留的備用 1 支） | 2（重拍 1） | 第 12～27 格刀高舉在頭上方，第 30～33 格壓成極深弓步全力刺出；起手高度、身體高度和普攻3 分得開 | 過，烘進 `R39Crit22`（`--src-frame 18 33 55`，run43f），起手和普攻1、爆擊3 同在頭上，離線圖再確認路徑分得開。28 點，餘額 2364；本輪已用 140/196 點 |
