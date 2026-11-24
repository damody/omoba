# 特效生成管線：ALICE 生成器 → omoba（2026-11-09）

目標：用 ALICE 專案的無 UI 特效生成器（VFX 服務），參考 Alice 的 1,425 個特效，替 omoba 生成專用特效，取代 omfue 現有的佔位圖、共用形狀與扁平圖。需求清單見 [2026-11-09-vfx-inventory.md](../plans/2026-11-09-vfx-inventory.md)。

## 結論

| 問題 | 決定 | 依據 |
|---|---|---|
| 生成器直接對 omoba 跑，還是在 VFXLite 產生再匯入 | **兩邊都只交換文字**：特效寫成 DreamFX `.dfs`、材質實例寫成 DreamShader `.dsi`，正本放 omoba；VFXLite 只用來預覽，omoba 用自己的 DreamFX 建資產。不複製任何 `.uasset`。 | omoba 的特效、材質已經全部由文字建成（[2026-11-04-dream-text-assets.md](../plans/2026-11-04-dream-text-assets.md)），`Content/Omoba/VFX/**` 被 gitignore，`dream_assets.lua ensure` 會從文字重建。服務是 ALICE 外掛，裝進 omfue 要改 omfue 外掛清單。 |
| 兩個引擎版本的資產相容 | 相容，但不依賴。`<UE_ROOT>` 與 `<VFX_UE_ROOT>` 都是 5.8.4 原始碼版、`CompatibleChangelist` 都是 55116800。 | `Engine/Build/Build.version` |
| omoba 要不要 DreamShader／DreamFX 外掛 | 已經有，限定 Editor 目標，遊戲 target 不含 Dream 模組。版本比 ALICE 舊（DreamFX 8 個檔、DreamShader 14 個檔不同，主要是反編譯保真修正）；本批產生的 `.dfs` 兩邊都建得過。 | `omfue/om.uproject`、`diff -rq` |
| 要不要 ShaderShift 改過的引擎著色器 | **不需要**。omfue 沒有 ShaderShift 外掛，生成的特效只用 omoba 自己的 `M_OmFxSprite`。 | `omfue/Plugins` |
| ALICE 的材質、貼圖 | 第一批不搬。特效只用 omoba 既有的 `M_OmFxSprite` 與 `fx_family.lua` 的貼圖，加上 `MI_gen_*` 實例。Alice 的 `.dfs` 當分層、時間軸與數值的參考。 | 避免 Alice 素材進 omoba 版控 |

## 檔案與流程

| 位置 | 內容 |
|---|---|
| `scripts/fx_gen/effects.lua` | 每個特效一個 spec（Lua），英雄公分為單位 |
| `scripts/fx_gen/lib.lua` | 產生 DreamFX 文字的積木：`system`、`emitter`、`ground`（平貼地面）、`glow`（面向鏡頭）、`sparks`（速度對齊光條）；`camera` 參數把身體高度的層往鏡頭推；`world` 讓發射器在世界空間模擬（投射物留下的尾跡，生成位置是 `Engine.Owner.Position` 加偏移）；`GAIN`（0.6）統一壓低發光色 |
| `scripts/fx_gen/instances.lua` | `MI_gen_*`：`M_OmFxSprite` 的實例（Halo／Mono 讓粒子色就是顏色） |
| `scripts/fx_gen/registry.lua` | 哪個 cue 播哪個系統、`Tint`；投射物加 `loop`／`face`（寫成 `bFxLoop`、`bFxFaceMotion`）。多個 cue 可以共用一個系統、換色 |
| `scripts/fx_gen.lua` | `--write`／`--check`／`--list` |
| `omfue/DFX/Omoba/VFX/Gen/*.dfs`、`omfue/DShader/Omoba/VFX/Gen/*.dsi` | 產生的文字（版控）；資產 `Content/Omoba/VFX/Gen/*.uasset` 不進版控（`dream_untrack.lua` 的 `WHOLE` 已加入） |
| `<ALICE_Old>\.agents\skills\alice-vfx\scripts\omoba_preview.py` | 把上面的文字、`M_OmFxSprite` 和用到的貼圖鏡像進 VFXLite 同路徑，在服務裡建置、灰背景拍照、`check` |

```bat
tools\lua\lua.exe scripts\fx_gen.lua --write
python <ALICE_Old>\.agents\skills\alice-vfx\scripts\omoba_preview.py sync
python <ALICE_Old>\.agents\skills\alice-vfx\scripts\omoba_preview.py shoot NS_gen_fx_hit --times 0.02,0.05,0.1,0.2
python <ALICE_Old>\.agents\skills\alice-vfx\scripts\omoba_preview.py check NS_gen_fx_hit --end 0.4
tools\lua\lua.exe scripts\dream_assets.lua ensure
tools\lua\lua.exe scripts\fx_family.lua --ini omfue\Config\DefaultGame.ini
```

`fx_family.lua --ini` 讀 `registry.lua`，把登記的 cue 列改成 `Effect="/Game/Omoba/VFX/Gen/NS_gen_*"`、`EffectTint`，其他列不變（實測只有登記的列改變）。

## 尺寸

omoba 的英雄約 14000 cm（`fx_family.lua`：140 後端單位 × 100；`OmUnitActor.cpp` 的 `BodyCentreCm=7000`）。特效照 ALICE 的習慣以「英雄 180 cm」撰寫，系統自己乘 `User.Scale`（預設 78）：位置、半徑、速度、重力、sprite 尺寸、`CameraOffset` 都乘，cue 列**不寫** `EffectScale`。預覽把 `Scale` 設成 1，旁邊放 180 cm 的灰柱代表英雄。

原本用元件縮放（`EffectScale=78`）：在地上生成的 cue（`cast`）大小正確，但掛在目標身上的 script cue（`b06e_hit`）實機只有一個小點、在腳邊，元件縮放沒有生效（原因沒查到 C++ 細節）。改成系統自己縮放後，兩條路徑在實機都正確。改了常數的系統重建會報 `DFX8018`（舊資產有新文字表達不了的常數）；這些資產是文字擁有、被 gitignore，刪掉 `Content/Omoba/VFX/Gen/NS_gen_*.uasset` 再 `ensure` 從零建（omoba 的 Niagara 本來就建議從零建）。

## 觸發點

| 事件 | 路徑 | 能不能直接用 Niagara |
|---|---|---|
| 英雄技能 cue、`cast`、`fx_crit` | `OmNativeCombat::CatalogCue`：在 cue 位置生成 `Effect`，設 `Tint`、`Radius`、`Duration`、`To` | 可以，只要改 `CueOverrides` |
| 狀態（`fx_stun`、`*_stunned`、各種 `*_glow`） | `AOmUnitActor::SyncStatusCue`：沒有 `Sprite` 時掛在角色網格上，`EffectScale` 是相對網格的縮放 | 可以。生成系統（路徑在 `/Game/Omoba/VFX/Gen/`）改掛在根元件、世界縮放 1，從腳底算起，大小不再乘各英雄網格的縮放 |
| 投射物飛行（`b06e_flame_bolt` 等 projectile cue） | script cue 掛在投射物自己身上（`PlayScriptCue` 的 `AttachTo`），`bFxLoop` 讓它持續到投射物消失，`bFxFaceMotion` 每幀轉向移動方向 | 可以，系統要 `loop = "Infinite"`，尾跡用 `world` 發射器 |
| 普攻出手、受擊 `fx_hit`、投射物命中 `fx_impact_ring`、死亡、復活 | 寫死的圓盤、地面圖或環 | **原本不行**。新增 `OmNativeCombat::EventCue`：該事件的 cue 列有 `Effect` 時改走 CatalogCue，沒有就維持原樣。cue id：`fx_attack`、`fx_hit`、`fx_impact_ring`、`fx_death`、`fx_respawn` |

死亡的觸發點：英雄與單位死亡時後端**不會**送一個生命 0 的戰鬥幀，而是直接把實體移出世界（log：最後一筆 `OM_HP` 還有 60 生命，接著 `OM_CORPSE dying=0 own=1 corpse=1`）。所以 `SynchronizeCombatFrame` 的存活→死亡分支從來不會走到，第一版掛在那裡的 `fx_death` 實機沒有出現。改成 `AOmWorldBridgeActor::RemoveEntity` 判定為死亡（`DyingThisFrame` 或自己的英雄）時，在 `BeginCorpse` 之前呼叫 `AOmUnitActor::PlayDeathEventCue()`。復活同理不會走幀分支（英雄是重新出現的新實體）。後端雖然每次重生都排 `ScriptEvent::Respawn`，實機對局（`run_moba_split_local`，自己的英雄 08:56:05 死、08:56:09 以新實體 730 回來）客戶端沒有收到任何重生的 script 事件，所以不靠它。改成 `AOmWorldBridgeActor` 記住每個友方英雄實體的擁有者（`OmFrameEntity.owner`），看到它死亡就記下這個擁有者；同一擁有者的新英雄實體出現時呼叫 `AOmUnitActor::PlayRespawnEventCue()`。只限友方：敵方英雄走出戰霧也是「新出現的實體」，會被誤判成重生。死亡與復活走 `EventCue(..., bFrequent=false)`：用較大的同時數上限，並寫 `OM_CUE … cue=fx_death／fx_respawn` 到 log（這行在畫面外剔除之前寫，所以畫面外的也記得到）。

通用事件（第 5 批）：

| cue | 觸發點 |
|---|---|
| `fx_level_up` | `AOmWorldBridgeActor` 的 HUD 段：自己英雄的等級比上次看到的高。用自己的 `LevelCueLevel`，因為 `OwnedHeroLevel` 每個 presentation snapshot 都會清 0 |
| `fx_recall` | `AOmUnitActor` 的動畫狀態 `bIsRecalling`：回城期間掛一個循環系統在根元件上，取代藍環。旗標在狀態更新之間會閃斷，關掉 0.4 s 才結束 |
| `fx_heal` | 戰鬥幀的生命差：一次回 4% 以上（自然回血遠低於此；錄影舞台的補滿除外） |
| `fx_shield`、`fx_root`、`fx_silence`、`fx_slow` | `SyncStatusCue` 的後備：沒有自己外觀的 buff，id 是內建的 `root`／`silence`／`slow`，或 payload 有 `shield_remaining_raw`（護盾） |

`AttachLoop` 建立的循環系統會寫 `OM_CUE_LOOP cue=… unit=…`。

投射物飛行（第 6 批）：`OnProjectileCue` 有起點、終點、目標，但沒有速度。`fx_projectile` 有 Effect 時，`OmNativeCombat::FlightCue` 在起點生成系統，由 `UOmCombatVisualSubsystem::TrackFlightFx` 每幀沿直線移到終點（約每秒 1300 遊戲單位，0.12–0.9 s），顏色用投射物樣式（`OmProjectileCue::Resolve`），取代 0.2 s 色帶。正式對局的這種 cue 只來自塔的射擊；英雄與小兵的遠程普攻是投射物實體，不經這裡。

更正（第 9 批）：塔射擊的 `FxProjectile` cue（`omfue/bridge/src/projection.rs` 的 `tower_fire_fx`）起點、終點都是 0，`bHasTrajectory` 為假，所以 `FlightCue` 在正式對局不會執行。塔的砲彈、英雄與小兵的遠程普攻都是投射物實體（kind 5），由 `fx_projectile_entity` 處理：新實體在本幀 cue 之後若沒有自己的特效，就掛上 `NS_gen_projectile` 迴圈，跟著實體移動、朝運動方向轉。

內建暈眩：很多技能的暈眩 buff id 就是 `stun`（不是 `<技能>_stun`），原本只有 `*_stun` 會套 `fx_stun`，`stun` 走一般著色環；`SyncStatusCue` 現在把 `stun` 也對到 `fx_stun`。

`EventCue` 改的是 `OmUnitActor.cpp`（live 輸入），經 `land_to_live` 放回。

## 本機環境（2026-11-09 這台機器）

- `<repo>` 是新 clone：沒有 Rust、沒有編過 omfue、沒有任何由文字建的資產。已用 rustup 安裝 Rust 1.95.0（`%USERPROFILE%\.cargo`，未改 PATH）與 `cbindgen 0.29.4`。
- omfue 需要 5 個 `<UE_ROOT>` 沒編過的引擎外掛（BpGeneratorUltimate 依賴的 LiveLink、Mover、MassGameplay、LevelSnapshots、ChaosVehiclesPlugin）。在 `<UE_ROOT>` 建會改寫共用引擎的 `UnrealEditor.version`／`*.modules` BuildId，ALICE 專案也在用，所以**另外複製一份 `<OMOBA_UE_ROOT>`**（208 GB，不含 `.git`、DDC、Saved），在副本裡用 `.backup` 還原 29 個 ShaderShift 改寫，建置時設 `UE_5_8_ROOT=<OMOBA_UE_ROOT>` 並加 `--bootstrap-engine`。`<UE_ROOT>` 沒有改動。
- **`<OMOBA_UE_ROOT>` 的用途**：只給這台機器的 omoba 使用（omfue 建置、land 影子、實機錄影），避免改到 ALICE 也在用的 `<UE_ROOT>`。由 `<UE_ROOT>` 複製而來，含 Intermediate，排除 `.git`、DerivedDataCache、Saved 與 ShaderShift 租約；之後在副本內建了 omfue 需要的引擎外掛。BuildId：副本是 `03f4ec13-50c2-4b0c-b245-0392e2df533c`，`<UE_ROOT>` 仍是 `de11c6e7-b577-47dd-b438-92b115231aba`，沒有改變。建置時用 `UE_5_8_ROOT=<OMOBA_UE_ROOT>` 選它。
- 實際走過的建置：`UE_5_8_ROOT=<OMOBA_UE_ROOT>`，`build_ue_moba.lua --refresh-engine`（`--bootstrap-engine` 在編輯器已存在時不會初始化）→ 引擎模組在副本內編好，omfue 編好，`dream_assets ensure` 建出 418 個文字資產（含本批 11 個 Niagara、8 個材質），0 個不是由文字建成。`land_to_live` 的影子專案外掛組合不同，第一次也要求改引擎；在副本內對影子跑一次不帶 `-NoEngineChanges` 的 `Build.bat` 後通過。
- `land_to_live` 修正：候選樹（`M.TREE`）沒有鏡像 `docs/plans/2026-10-24-omfue-month-mvp/source-index`，`hero_source_index roster --check` 在新 clone 上一律失敗、擋下所有 land；已加入鏡像清單。
- 錄影：spotlight 的時間盒上限 600 秒，冷 DDC 的 shader 暖機會超過；先單獨跑 `ue_shader_warmup`（同一份 launch plan 的參數）再錄。
- VFX 服務是共用的單一實例。另一個 ALICE session 的掃描曾 spawn 音訊 DI 的系統（`NiagaraAudioVisualizer`），服務在 `-NoSound` 下每次重播都當掉；要 `vfx_service.py --reset-state` 才能恢復。`omoba_preview.py` 每次拍照前重設場景，拍完確認服務狀態還是自己的特效。

## 品質規則（取自 alice-vfx SKILL.md，套到 omoba）

- 命中類 ≤ 0.6 s；高頻的（受擊、普攻）小而短（0.2–0.25 s），多個疊在一起不能爆白：底下墊 alpha 混合的暗核。
- 身體高度的層會被角色擋住：加 `CameraOffset`（45 英雄公分；90 在俯視鏡頭下把火焰推到頭頂）。
- 遊戲的亮地面與色調映射會把 HDR 顏色洗白：發光層照預覽亮度寫，`lib.lua` 乘 `GAIN` 0.6；暗核 alpha 0.75；火焰用 (1.7, 0.36, 0.05) 再乘 GAIN。
- 換色對齊亮度，弱通道壓低（暖色用 (1, 0.42, 0.08) 而不是 (1, 0.6, 0.25)），否則在淺地面上洗成白。
- 平貼地面的環要有一層暗底才看得出來。
- 每個特效拍時間軸、跑 `check`（coverage、white、flash、ending）。

## 實機驗證（2026-11-09）

`record_hero_spotlight.lua --hero sanada_yukimura`（`UE_5_8_ROOT=<OMOBA_UE_ROOT>`）：

- log：`OM_CUE … cue=cast art=effect`（3 次）、`cue=b06e_hit art=effect`。
- 畫面：施放時腳下雙環、白藍光柱與上升光條；W 命中時目標胸前交叉炎牙，接著火焰；普攻命中時目標身上的橘色閃光（`fx_hit`，經 `EventCue`）。對照圖在 [docs/acceptance/2026-11-09-vfx-gen/](../acceptance/2026-11-09-vfx-gen/)。
- 問題：遊戲光照下顏色比灰背景預覽淡（預覽要改用接近遊戲的亮地面與曝光）；`CameraOffset` 90 在俯視鏡頭下把火焰推到頭頂；`fx_death` 在 1.5 fps 抽格裡沒看到，還沒確認。

## 新內容一條龍（新增英雄、技能、道具時，2026-11-10）

一支指令從生成跑到驗收報告：

```bat
tools\lua\lua.exe scripts\fx_pipeline.lua --hero HERO
tools\lua\lua.exe scripts\fx_pipeline.lua --item ITEM[,ITEM...] [--attack 15]
tools\lua\lua.exe scripts\fx_pipeline.lua --hero HERO --steps report
```

- 第三行只重讀既有錄影、重寫報告。
- `--steps` 可以只跑其中幾步：`gen`、`build`、`record`、`report`。
- 輸出在 `target\fx-pipeline\<id>\`：錄影、`fx-report.md`、`fx-report.json`。
- 結束碼：有「缺特效」的 cue 時是 1，其餘是 0。
- 測試：`scripts/tests/fx_pipeline_test.lua`。

### 步驟

| 步驟 | 做什麼 | 指令（腳本內部） |
|---|---|---|
| 1. 登記 | 新 cue 在 `scripts/fx_gen/registry.lua` 指定系統與顏色。需要新系統時，在 `effects_roster.lua` 加 spec。可以先跑一次 `--steps report`，看哪些 cue 被列為「缺特效」。 | 手動 |
| 2. gen | 寫出 `.dfs`／`.dsi` 文字，檢查文字與 spec 一致，改寫 `DefaultGame.ini` 的 cue 列 | `fx_gen.lua --write`、`tests/fx_gen_test.lua`、`fx_family.lua --ini` |
| 3. 預覽 | 灰背景拍時間軸，跑 `check`（coverage、white、flash、ending）。報告最後會列出要拍的系統。 | `python <ALICE_Old>\.agents\skills\alice-vfx\scripts\omoba_preview.py sync`／`shoot NS --times 0.05,0.2,0.45,0.9 --tint R,G,B`（ALICE_Old 的工具，不在本 repo） |
| 4. build | 從文字建 Niagara 與材質資產 | `dream_assets.lua ensure` |
| 5. record | 英雄：spotlight 錄影，套 `CONDITIONS`。道具：道具錄影，`--attack` 會加普攻段。 | `record_hero_spotlight.lua`；`item_spotlight.lua` 加 `run_moba_split_local.lua` |
| 6. report | 逐 cue 判定，附撞色與重疊檢查 | `fx_pipeline.lua` 的 report |
| 7. 驗收 | 看爆發影格（施放後 0.45 秒）與 1.2 秒影格，確認畫面上看得到 | `record_hero_spotlight` 輸出的 keyframes |
| 8. commit | 只提交自己的檔案：registry、spec、`.dfs`／`.dsi`、ini 的 cue 列、驗收圖。資產（`Content/Omoba/VFX/Gen/*.uasset`）不進版控。live 輸入走 `land_to_live`。不 push。 | git |

### 報告的判定標準

| 判定 | 條件 | 下一步 |
|---|---|---|
| 實機確認 | log 有 `OM_CUE … art=effect`、`OM_STATUS_CUE … art=1` 或 `OM_CUE_LOOP`。舊地面圖是 `art=placeholder`。 | 看影格確認畫面上看得到。看不清楚就調整亮度或大小。 |
| 要改綁位置 | cue 綁在同一 tick 死亡的單位上：`on_death` 綁 `self`，或 cue 後面三行內 `kill` 同一個單位 | 改成 `at = "<單位>.position"`，只改表現，不動數值，然後重錄 |
| 只有預覽確認 | 有特效，但錄影裡沒播 | 加錄影條件（見下），做不到就維持只有預覽確認，並寫原因 |
| 刻意不顯示（hidden） | `visibility = "hidden"` 狀態自己的 `cue` | 不處理。要給擁有方看，需要盤點文件裡的四層改法，由使用者決定。 |
| 刻意不顯示（音效、語音、手勢） | 沒有 cue 列，而且名稱是 `_sound`、`_vo*`、`_gesture` | 不處理。但如果這是該技能唯一的 cue，要在 registry 給它一個特效（見下）。 |
| 缺特效 | 沒有 cue 列，名稱也不像音效 | 回到步驟 1 |

### 這兩天學到的規則

- 抓圖時間：
  - 每次施放取兩張影格：施放後 0.45 秒（爆發）與 1.2 秒（持續效果）。
  - 偏淡的判斷看爆發影格。
  - 命中類特效 0.6 秒內結束。
- 死亡 cue 改綁位置：
  - 被殺單位在同一個 tick 移出世界，綁在它身上的 cue 會在用戶端被丟掉。
  - 斬殺、鳳凰消失、亡靈死亡、地雷爆炸都是這個原因。
  - 報告會標出「要改綁位置」。
- 名稱像音效的 cue：
  - 有些技能唯一可見的 cue 叫 `*_sound`、`*_vo`，例如竹中 Q `a04w_wing_sound`、濃姬 Q `a26w_flak_sound`。
  - 只要它是技能唯一的 cue，就要在 registry 給它系統，不能因為名稱像音效就跳過。
- 增益光環不爆白：
  - 通用增益 `fx_buff_generic` 用低飽和的香檳色（1.0, 0.88, 0.7）。
  - 光環類（`aura_sigil`、`aura_flame`）的發光層都乘 `GAIN` 0.6。
  - 多個淡色疊在一起會被 `pale_stack` 抓到。
- 撞色檢查：
  - `fx_overlap_check.lua` 的規則：
    - `same_system`：同一單位同時畫同一系統。
    - `hue_clash`：不同來源色相差 25 度內，而且都飽和。
    - `pale_stack`：兩個近白色疊在一起。
    - `crowded`：同時 5 個以上特效。
  - 報告裡已經附上檢查結果。
  - 同一個技能自己的多層同色是主題，不算撞色。
- 狀態外觀：
  - buff id 結尾是 `_stun`、`_root`、`_silence`、`_slow` 的狀態，用內建的暈眩、定身、靜默、緩速外觀（`SyncStatusCue`）。
  - 護盾狀態沒有自己的外觀時用 `fx_shield`。
- 錄影台條件（`record_hero_spotlight.lua` 的 `CONDITIONS`，只在錄影台生效）：

  | 條件 | 用途 |
  |---|---|
  | `low_hp` | 斬殺、擊殺 |
  | `props` | 場景物件，可設血量、是否為建築；只打非英雄的技能用 `PROPS_HEROES` 的小兵錄影台 |
  | `enemies` | 多敵人、連鎖 |
  | `attack` | 拉長普攻示範，給被動機率 |
  | `assault`（加 `summons`） | 持續攻擊指定玩家的英雄，或先打它的召喚物：受傷型觸發、護盾被打破、召喚物死亡 |
  | `mana` | 開法力 |
  | `withhold` | 晚學的技能，避免干擾 |

  另外還有幾個錄影設定：
  - `FIRST`：排第一個示範。
  - `STAND_OFF`：近距離投射物要拉開距離，否則還沒被看見就命中，cue 會丟失。
  - `VIEW_AT`／`VIEW_BACK`：鏡頭位置。
  - 道具錄影：`--attack`。指向友方的道具，autopilot 會先走近目標。
- 需要大改錄影台的不追，維持只有預覽確認：召喚物狀態追蹤、陷阱被踩、牽制連線、隱藏被動。
