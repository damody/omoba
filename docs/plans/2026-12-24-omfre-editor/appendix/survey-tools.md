# 盤點：GPUI 編輯器可重用的現有工具與對外介面（唯讀查證，未建置、未執行）

## 0. 一句話總結
- 現有唯一的 MCP 伺服器是 `omb-mcp`（rmcp 1.5.0、stdio、4 個純查詢 tool），沒有任何「改參數」或「出圖」的 MCP tool。omfre 內沒有任何 crate 用到 rmcp（grep 全 repo 的 Cargo.toml 只有 omb-mcp 一處）。
- 特效的離屏出圖、比對評分、種子固定播放，在 `om-tools` 已經是 **函式庫 API**（`Studio`／`shot`／`compare`／`sim`），可直接被編輯器或新 MCP 伺服器呼叫。
- 錄檔重播（`.omrec`）在 `om-presentation`＋`om-harness` 也是函式庫 API，`Manual` 時鐘保證可重現。
- 許多流程只有 Lua 入口或 example 程式（omfre_fx.lua、fx-overlay、fx-stats、scene_cost 等），不能當函式庫呼叫，只能開子程序。

## 1. omb-mcp（D:\omoba\omb-mcp）
- 檔案：`Cargo.toml`、`src/main.rs`(129 行)、`src/kcp_client.rs`(75)、`src/run_status.rs`(110)、`src/toon_format.rs`(8)，共 322 行。
- MCP 函式庫：`rmcp = "1.5"`，features `server`、`transport-io`；Cargo.lock 鎖在 `rmcp 1.5.0`、`rmcp-macros 1.5.0`。參數 schema 用 `schemars 1.0`。寫法是 `#[tool_router(server_handler)]`＋`#[tool(description=…)]`。
- MCP 傳輸：stdio（`server.serve(rmcp::transport::stdio())`）。對遊戲後端則用 KCP（`tokio_kcp 0.9`，預設 `127.0.0.1:57061`，環境變數 `OMB_KCP_ADDR`），每次呼叫重新連線、5 秒逾時；後端要以 `OMB_DEBUG_QUERY=1` 啟動才會回。
- 4 個 tool（全部回傳文字，JSON 轉成 TOON 格式，`toon-format 0.2`）：
  - `match_status`（無參數）：整局權威狀態（階段、勝負、時間、塔、基地、英雄 KDA／血量／位置／重生）。
  - `run_status`（`run_dir`，可空＝最新一局）：只讀本機 run 目錄（`target/split-runs`、`target/mvp-a3` 下有 `children.json` 者），autopilot 進度、各 intent 的 ACK 統計、最近問題、是否結束、最新截圖。不需伺服器。
  - `list_players`（無參數）。
  - `inspect_player_view`（`player_name`）。
- 另有命令列模式：`omb-mcp --once match_status | list_players | run_status [RUN_DIR]`。
- 註冊：`D:\omoba\.mcp.json` 以 `omoba-status` 名稱指向 `omb-mcp/target/release/omb-mcp.exe`。（本 session 該伺服器連線失敗 CONNECTION_CLOSED，未實測。）
- 可重用程度：是 bin crate，沒有 lib.rs；`run_status.rs` 的 `latest_run`／`run_status` 是純檔案讀取函式，可搬；rmcp 的 tool 寫法可照抄當新 MCP 伺服器的樣板。沒有寫入類 tool。
- 注意：omb-mcp 用 edition 2021，沒查它用哪個 toolchain 建（目錄內沒看到自己的 rust-toolchain，應跟主 repo 1.95.0；沒查 rmcp 1.5 在 1.100 的相容性）。

## 2. om-tools（D:\omoba\omfre\crates\om-tools）— bin 名 `om-fx`，同時是函式庫
`src/lib.rs` 公開模組：`assets`、`compare`、`cost`、`package`、`shot`、`sim`、`studio`、`view`（view 僅非 Android）。相依：dfx-lang、dfx-runtime、om-assets(dev)、om-harness(無預設功能)、om-platform、om-render、om-vk、bcdec_rs、glam、serde_json。

### 命令列（`src/main.rs`，結束碼 0 通過／1 不通過／2 用法或錯誤）
| 子命令 | 輸入 | 輸出 |
|---|---|---|
| `view <名稱或 .dfs> [--reach] [--package] [--frames N]` | 特效名或檔 | 開視窗循環播放；`.dfs/.dss/.dsi` 存檔半秒內熱重載；`--frames N` 畫 N 格自動關 |
| `batch [名稱片段…] [--out] [--baseline] [--size] [--reach] [--shard i/n] [--seed] [--body] [--only photos] [--materials packed] [--photo twice] [--package] [--modules] [--validation off]` | 語料 `<corpus>/DFX/**.dfs`（預設 `omoba_art/frozen/omfue-08acb2b0-worktree`） | 每特效 `<名>_gray.png`、`_black.png`（六個時刻橫排），有光源加 `_light.png`；`<名>.json`（鏡位計畫，可當下次 baseline）；`scores.tsv`、`failures.tsv`、`coverage.tsv`；預設輸出 `omfre/target/fx-batch` |
| `materials [--package]` | 全部材質 | 列出載入失敗與缺貼圖 |
| `dump <名稱…> [--seconds]` | 特效名 | 每個發射器／渲染器的粒子數與各屬性最小、平均、最大（文字） |
- `view` 的鍵：句點＝單格、空白＝暫停、R＝重播、B＝換底色、Esc＝離開（`view.rs` 210–230 行）。**view 沒有任何調參數的 UI**，只有鏡頭與播放控制。

### 函式庫 API（可直接呼叫，不必走命令列）
- `studio::Studio`：`new(repo, corpus, display: Option<RawDisplayHandle>, validation)`（display 傳 `None` 即離屏）、`from_packages(&[.omp], …)`、`use_packed()`、`load(&Path) -> Effect`、`floor()`、`draw(frame, scene, output, size)`（畫到指定影像，可畫進 swapchain）、**`capture(scene, size) -> Pixels`（離屏讀回）**。公開欄位：`gpu`、`materials`、`textures`、`meshes`、`post_settings`、`seed`、`body_at_origin`、`modules`、`like_baseline`、`refract_effects`。
- `studio::Effect`：`start()`／`start_with(seed) -> Player`、`emitter_name`、`uses_body`、`has_lights`、`emit(player, meshes, &mut Scene)`；公開欄位 `scale`、`moving`、`user: Vec<(String, Vec<f32>)>`（使用者參數覆寫，目前 `sim.rs:111` 只套用 `Position` 型別）。
- `sim::Player`：`tick(delta)`、`watch(camera,size)`、`finished()`、`instance()`、`draws()`；固定種子 `SEED = 1234`。底層 `dfx_runtime` 的 Instance 有 `set(name, Value) -> bool`、`set_asset`、`set_camera`、`set_view`、`set_scene`（`dfx-runtime/src/sim.rs` 930–1021 行）——執行期改使用者參數的介面存在；沒查 `Player` 有沒有把 `set` 公開轉出（`instance()` 只回 `&Instance`）。
- `shot`：`Plan`（`read(json)`／`fallback(tier,last_seen,size)`／`describe()`／`at_lights`）、`measure(&Effect) -> Extent{reach,last_seen,lit}`、`tier`、`scene(camera, gray)`、`Ground::{Gray,Black,Floor}`、**`strip(&mut Studio, file, &Plan, Ground) -> Strip{pixels, changed}`**；`STEP = 1/60`。
- `compare`：`score(ours, theirs, backdrop) -> Score{block,tone,energy,slack,base,worst,seen}`、`Score::verdict(noise)`、`Backdrop::learn`、`layers`／`gaps`（少一層／多一層）、`stack(theirs, ours)`（上下並排圖）；門檻常數 `MAX_BLOCK=1`、`NOISE_SCALE=2`、`MAX_BASE=1`、`ENERGY=0.75..=1.33`。
- `cost`：`SceneCost::frame(gpu, now, player, view, game_ms)`、`Settings::read`、`GROUPS`（12 組可輪流隱藏）、`census(rows)`；輸出是 `OM_RENDER_STATS`／`OM_SCENE_CENSUS` log 標記。
- `package`：`materials(&Package)`、`add_materials`（從 `.omp` 取材質，不需編譯器）。
- `assets`：`Textures::open/from_store/model`、`Meshes::from_store/content`。
- `view::view(Options{repo,corpus,file,packages,reach,frames})`：自己開 om-platform 視窗並佔住事件迴圈，不適合嵌進別的 UI；但 `Studio::draw` 可以。
- `batch`／`materials`／`dump` 的流程本體寫在 `main.rs`（不在 lib），要重用得搬出來或開子程序。

### 可重現的離屏出圖：有
- `tests/offscreen.rs` 就是範例：`Studio::new(.., None, ..)`→`load`→`measure`→`Plan::fallback`→`strip`，斷言尺寸 `128*6 × 128` 與每格有內容。需要 Vulkan、DXC、語料與匯出貼圖。
- 種子固定（1234）、時間步固定（1/60）、鏡位由 `Plan` JSON 決定；README 記載「只換種子」1838 張有 14 張不通過（0.8%），即同種子可重現、不同種子有量化過的雜訊。
- `examples/scene_cost.rs`：用 `.omrec` 錄檔離屏量場景成本並存圖（`<錄檔> <輸出資料夾> [--ticks] [--size] [--zoom] [--quality] [--groups] [--census] [--map nobu --cameras] [--scan]`），畫面由 om-game 本體畫。只有 example，不是函式庫。另有 `examples/shadows.rs`、`surface.rs`（沒細讀）。

## 3. om-harness（D:\omoba\omfre\crates\om-harness）
- 模組：`markers`、`perf`、`compare`、`printf`、`replay`(feature)、`autopilot`(feature)。`default-features = false` 時只帶 serde_json。
- `markers`：`registry()`、`formats(name)`、`compose`、`emit`、`set_output(Box<dyn Write>)`、`set_frame`、`set_clock`、`format_line`；登記表 `src/markers.tsv`（224 行，由 `scripts/omfre_markers.lua` 產生，不手改）。巨集 `mark!`。
- `compare`：`records(log)`、`compare(left,right,levels,only) -> BTreeMap<String,Tally>`、`audit(log)`——都是吃字串的純函式，可直接當函式庫。
- `replay`：`trait Sink { fn frame(&mut self, client, poll, now) }`、`Pace::{Fixed(dur), EveryUpdate}`、`drive(path, options, pace, started, sink) -> 畫面數`；時間只看錄檔，README 寫同一錄檔每次結果相同、整場 350 秒約 3 秒跑完。`Marks::observe` 產生只依賴呈現資料的標記。
- `perf`：`Phases`、`View`、`Perf::frame(...)`，印 `OM_PERF*`。
- `autopilot`：移植自 omfue `OmAutoPilot`（lane、jungle、directed、spotlight、stage、ui_queue 等）；`AutoPilotConfig::from_args`、`AutoPilot::new(config, Sinks::files(..))`、`trait Host` 由 om-client 實作；輸出 JSONL 與 coverage，格式同 omfue。用合成輸入操作，不直接下指令。
- 命令列 `om-marks`（需 feature replay）：`compare <omfue log> <omfre log> [--level] [--marker] [--limit]`、`audit <log>…`、`replay <.omrec> [--fps 60|0] [--out log]`、`list`；結束碼 0／1／2。
- 能否當函式庫：能（全部在 lib）。出圖：本身不出圖，只出標記文字。

## 4. om-presentation（D:\omoba\omfre\crates\om-presentation）
- 公開 API（`src/lib.rs`）：`Client`（`connect(addr, Identity)`、`replay(path, ReplayClock, SessionOptions)`、`poll()`、`submit(Command)`、`advance_to(時間)`、`step()`、`status()`、`frame()`、`communication()`）、`Poll`、`ReplayClock::{Realtime{speed}, Manual}`、`Frame`（完整狀態非差異）、`Command`／`InputResult`、`RecordingReader/Writer/Header`、`Record`、`RecordKind`、`RecordingProxy`、`Session`、`SessionOptions{allow_content_mismatch,…}`、`shop_catalog` 等。
- `.omrec` 格式：`"OMRENV01"`＋u32 標頭長＋標頭 JSON（format_version、protocol_version、note）＋一個 LZ4 frame；每筆 u64 微秒、u8 方向（0 執行期→前端、1 反向、2 連上、3 斷線）、u32 長度、`RendererIpcEnvelope` protobuf。`.omenv` 是執行期直接錄的未壓縮單向版（`OMOBA_RECORD_ENVELOPES=<路徑>`）。兩種 `Client::replay` 都讀。
- 重播可重現性：`Manual` 時鐘「同一檔案、同一串時間，結果每次相同；截圖比對用這個」（README）。重播時 `submit` 一律回 `NotConnected`。
- 命令列 `omrec`：`proxy --listen --runtime --out [--seconds] [--note]`、`pack <來源> <.omrec> [--note]`、`info <檔>`、`dump <檔> [--limit]`。
- 能否當函式庫：能。出圖：本 crate 不碰渲染。
- 相關：om-game（產出 `om-client` 執行檔）有 `-om-replay=`、`-om-replay-shots=`、`-om-replay-zoom=`、`-om-replay-warm=`、`-om-shot-dir=`、`-om-offscreen`、`-om-window=`、`-om-quality=`、`-om-fps-cap=`、`-om-present=` 等啟動參數（`om-game/src/launch.rs`、grep 所得；各參數語意沒逐一讀）；`om-game/src/capture.rs` 寫 `frame_000000.jpg…` 與 `frames.jsonl`。`omfre_pipeline.lua run` 註解寫「離屏重播一段錄檔並出圖，不需伺服器、不拿機器鎖」。

## 5. 其他可重用的命令列／example（只讀檔頭）
- `om-pack`（`om-assets/src/bin/om-pack/`）：`build`、`check`、`refs`、`list`、`quality`、`preview <.omp> <模型> <圖.png> [--clip] [--variant] [--yaw] [--size]`（**軟體算圖**出 PNG，不需 GPU，各級 LOD 或動畫各時刻姿勢）、`inspect <.fbx>…`（每檔一行 JSON）、`corpus`。打包邏輯在 `om-assets` lib；preview／inspect 在 bin 內。
- `dfx-runtime/examples`（只有 example，要開子程序）：`fx-overlay <原.omp> <試做資料夾> <輸出.omp> [正式=試做]…`（把試做特效疊進套件副本）、`fx-stats [輸出]`（16 種子統計 JSON）、`fx-compare`（與 UE 基準逐系統比）、`fx-verify`、`fx-cost <DFX> <modules> <tsv>`（每特效 CPU 每 tick 時間）、`fx-bench`、`fx-gap <DFX> <輸出>`（needs.tsv、diag.tsv）。
- `om-content`：英雄／技能／道具目錄、`CueCatalog`、`CueBindings`、tooltip、status_look、信長地圖地形——函式庫，資料由 `scripts/lua_data` 建置時生成、`data/*.json` 由 Lua 產生不手改。
- `om-ui/src/hud/automation.rs`：把 omfue 元件標籤（`OmShopBuy.<id>`、`OmMinimap`…）對到 HUD 自己的標籤，給 autopilot 找位置用。

## 6. scripts/omfre_*.lua（30 支；只讀檔頭註解）
全部以 `tools\lua\lua.exe scripts\<名>.lua` 執行，是命令列入口，不是 Rust 函式庫。
- **特效一條龍 `omfre_fx.lua`**（532 行）：`--hero 英雄`｜`--item 道具,…`｜`--draft 試做檔.lua`，可加 `--view [系統]`、`--steps text,shots,pack,record,sheet,report`、`--out`（預設 `omfre/target/fx/<名稱>/`）、`--before`、`--no-build`、`--max-seconds`、`--run`。各步輸出：text（fx_gen 寫檔／試做只寫 `corpus/`）、shots（`om-fx batch`，圖在 `shots/`）、pack（正式走 omfre_pipeline；試做用 fx-overlay 疊到 `game/`）、record（排 live_match 鎖）、sheet（試做：舊／新／參考三方並排、1:1 裁切、左舊右新影片，在 `sheet/`）、report（`fx-report.md`）。全程不開 UE。
- 打包：`omfre_pack.lua [windows|android|all] [--build] [--check] [--no-pack] [--out]`→`omfre/target/packages/omfre-<平台>.omp`＋`.report.json`；`omfre_pipeline.lua [export|pack|check|run|all]`；`omfre_corpus.lua`（外部語料套件、needs.tsv／export-request.tsv／materials.tsv）；`omfre_release.lua`（Windows 發佈包＋SHA-256）；`omfre_apk.lua [game|demo]`。
- 驗收：`omfre_accept.lua`（只讀執行目錄；0／1／2）、`omfre_accept_perf.lua --run 目錄 [--fps 60]`（120 fps 標準，報告 `omfre-perf-p<編號>.json`）、`omfre_accept_demo.lua`、`omfre_accept_m6.lua`、`omfre_accept_selection.lua`、`omfre_reconnect.lua`。
- 跑局：`omfre_run.lua`、`omfre_run_split.lua`、`omfre_run_series.lua`、`omfre_run_spotlight.lua`、`omfre_run_client.lua`（共用層）、`omfre_exit_codes.lua`（`client-exits.json`）。
- 匯出（要開 UE、排鎖）：`omfre_export.lua`（facts／assets／manifest／check／compare／stamp）、`omfre_export_baseline.lua`、`omfre_export_alice.lua`、`omfre_export_actions.lua`、`omfre_export_modules(_check).lua`、`omfre_export_common.lua`、`omfre_niagara_graph.lua`（模組，`graph.convert`）。
- 語料統計：`omfre_dfx_census.lua`、`omfre_dfx_gap.lua`、`omfre_dfx_modules.lua`、`omfre_markers.lua [--check]`。
- 需要注意的限制（AGENTS.md）：工作流邏輯一律 Lua 5.4，不得新增 PowerShell／Python／shell fallback；實機局同機一次一組（`target/locks/live_match`）；`scripts/lua_data` 等 live 輸入要經 `land_to_live.lua`。編輯器若要「改參數寫回」會碰到這些規則。

## 7. vfx-design-method.md 驗收流程重點（docs/character_pipeline，397 行）
- 流程（第 1 節）：角色研究→方向卡（第 2 節評分軸）→招式設計（第 5 節模板：動機、參考、實現方法、**可調參數**）→寫進 `scripts/fx_gen/effects_<角色>.lua`→錄影→驗收→commit。
- 驗收（第 7 節）：
  1. **三方並排**：舊版、新版、ALICE 參考（型錄 `<ALICE_Old>\Saved\VFXCatalog\strips*` 三格時間序列，挑亮部最多的）。
  2. **放大截圖**：1080p 原尺寸裁切命中瞬間，看得出方塊或糊邊就不過。
  3. **示範影片一招一段**：左舊右新、各 640 寬、H.264；分段讀 `autopilot-p1.jsonl` 的 `spotlight_slot/cast/reset`；放 `docs/acceptance/2026-11-13-vfx-redesign/<角色>/`；剪片工具是 scratchpad 的 `rd_accept.py`（不在版控）。
  4. **自評分數**：方向卡每軸目標分與實得分並列，寫進 `docs/character_pipeline/vfx-design/<角色>.md`。
  - 4.5 動作與武器檢查、4.6 有條件通過的限制、4.7 錄影等預載、4.8 逐格 jpg 保留規則（`frames.jsonl` 一定留）、4.9 鎖順序。
- 另有 7.5（使用者歷次驗收規則）、7.6（精緻度驗收軸），本次沒逐條讀。
- 與編輯器的關係：三方並排與左舊右新目前由 `omfre_fx.lua` 的 sheet 步驟（試做）與 `compare::stack`（上下並排）產生；自評分數存在 Markdown，沒有結構化資料檔（沒查是否另有 JSON）。

## 8. experiments/gpui-trial（D:\omoba\omfre\experiments\gpui-trial）
- 獨立 workspace（不進 omfre 根 Cargo.toml／lock），`rust-toolchain.toml` 釘 `1.100.0`（含 aarch64-linux-android 目標）；omfre 本體是 `1.95.0`。成員四個，共約 2,890 行：
  - **kit（trial-kit，397 行）**：只依賴 `gpui-kit = "=1.1.0"`，不知道自己跑在哪個平台。`lib.rs`：`init(family, cx)`（深色主題、字型兜底）、`open(...)`（透明底視窗）、`linear()` 色彩轉換、`sector()` 扇形路徑。`editor.rs`(108)：**最小編輯器外殼**——`h_resizable` 三欄：左 `tree`（`TreeState`/`TreeItem`/`ListItem`、資料夾圖示）、中預覽（`Preview::Hole` 透明洞或 `Preview::Image(Arc<RenderImage>)`，用 `canvas` 回報預覽區 `Bounds` 給宿主）、右 `v_form`＋`field`（`Input`、兩個 `Slider`、`Switch`）、底部狀態列；`Editor::scene(cx)` 把（大小、色相、旋轉）交給 3D。`hud.rs`(281)：技能列＋道具欄、`Tooltip`。`bench.rs`(110)：200 個每幀變動元件、小地圖、冷卻扇形（自訂繪製）。`text.rs`(43)：CJK 字形與輸入框（`FAMILY = "Noto Sans CJK TC"`）。
  - **bridge（trial-bridge，1,179 行＋WGSL 1,555 行）**：GPUI 的自訂 `Platform`（`Application::with_platform`＋`run_embedded`），視窗／事件迴圈歸 om-platform，畫面交 om-vk。公開 `Host`（`frame`、`event` 回傳是否用掉）、`Sink`、`SceneRenderer::add`、`text_system(family, fonts)`。依賴 `gpui =0.3.0`、`gpui_renderer_wgpu =0.3.0`（只用 CosmicTextSystem）。
  - **app（trial-app）**：三個執行檔＋共用 `scene.rs`（光線步進的假 3D 塔，`Scene3d`／`Look`）、`win.rs`（列已載入繪圖 DLL、視窗截圖、CPU 時間）、`Stats`。`native.rs`：GPUI 官方視窗 `native hud|text|bench|editor-copy|editor-child [秒]`（editor-copy 每幀讀回當圖片；editor-child 子視窗＋om-vk swapchain）。`offscreen.rs`：不開視窗 `offscreen shots|bench|readback`（GPUI 經橋接疊在 om-vk 場景上出圖）。`window.rs`：om-platform 視窗 `window hud|text|editor|bench|wgpu [秒]`。依賴 om-platform、om-ui、om-vk（path）。
  - **android（trial-android）**：cdylib，證明能連結成 `.so`，未上機。
- GPUI-trial.md 與編輯器相關的結論：編輯器「可以採用」；獨立 workspace＋Rust 1.100；官方 Windows 平台層（D3D11）＋3D 放 `WS_EX_LAYERED` 分層子視窗實測約 176 fps；子視窗永遠蓋在 GPUI 上（下拉選單伸進預覽區會被擋，推論未測），要讓選單蓋過就改每幀讀回（每幀約 1.45 ms）；**不能直接載入現有 `base_content.dll`**（abi_stable 要求同一 rustc）；GPUI 視窗沒焦點時掉到 36–46 fps（原因未查）；版本要釘死。樹、表單、滑桿、輸入框現成。
- 試驗裡 **沒有** MCP、沒有接任何真實遊戲資料（Editor 的樹是寫死的「信長地圖／上中下路／防禦塔」，3D 是假場景），也沒有接 om-tools 的 `Studio`。

## 9. 對編輯器的重用判斷（事實整理）
| 能力 | 現成位置 | 函式庫可呼叫 | 可重現離屏出圖 |
|---|---|---|---|
| 特效載入＋播放＋離屏截圖 | om-tools `Studio`/`sim::Player`/`shot::strip` | 是 | 是（種子 1234、1/60 步、Plan JSON） |
| 特效畫進自己的 swapchain（預覽子視窗） | `Studio::draw(frame, scene, output, size)` | 是 | — |
| 與基準比對、評分、並排圖 | om-tools `compare` | 是 | 是（吃 `Pixels`） |
| 批次出圖＋scores.tsv | `om-fx batch`（邏輯在 main.rs） | 否，只有命令列 | 是 |
| 粒子屬性統計 | `om-fx dump`、example `fx-stats` | 否，只有命令列／example | 不出圖，出文字／JSON |
| 執行期改特效使用者參數 | dfx-runtime Instance `set(name, Value)` | 是（底層）；`Studio::Effect.user` 目前只套 Position | — |
| 錄檔重播成畫面資料 | om-presentation `Client::replay`＋om-harness `replay::drive` | 是 | 資料可重現；出圖要靠 om-game |
| 錄檔離屏出整局畫面 | `om-client -om-replay…`、example `scene_cost` | 否，執行檔／example | 是（Manual 時鐘） |
| 模型／動畫預覽圖 | `om-pack preview`（軟體算圖） | 否，在 bin 內 | 是（不需 GPU） |
| log 標記比對／稽核 | om-harness `compare`、`markers` | 是 | 不適用 |
| 對局即時狀態查詢 | omb-mcp 4 個 tool | 僅 MCP／`--once` | 不適用 |
| 特效一條龍、打包、驗收 | scripts/omfre_*.lua | 否，Lua 命令列 | 部分（shots、sheet） |
| 樹／表單／滑桿／開關／輸入框／可調欄寬／預覽區定位 | gpui-trial `kit/src/editor.rs` | 是（試驗碼） | `offscreen shots` 可出 UI 圖 |

## 10. 沒查或沒確認的項目
- 沒建置、沒執行任何工具；所有行為描述來自原始碼與 README／註解。
- `omoba-status` MCP 本 session 連線失敗，未實測 tool 輸出。
- 沒查 rmcp 1.5.0 能否在 Rust 1.100 編過；沒查 om-tools／om-harness／om-presentation 在 1.100 是否編得過（GPUI-trial.md 只記載 om-ui、om-client、omoba-core、specs 用 1.100 編得過）。
- 沒查 `sim::Player` 是否公開可變的 Instance（改使用者參數要不要改 om-tools）。
- 沒逐一讀 om-client 的 `-om-replay*` 參數語意、`examples/shadows.rs`／`surface.rs`、autopilot 各子模組內容、`om-cue`、`om-world`。
- vfx-design-method.md 的 7.5、7.6 節與第 2–6 節沒逐條讀；沒查 `fx_gen` 的「可調參數」在 Lua 內的實際資料結構（編輯器要顯示／調整的參數來源）。
- 沒查 `scripts/fx_pipeline.lua`、`fx_gen.lua` 本體，只知 omfre_fx.lua 以模組方式引用它。

## 相關檔案路徑
- D:\omoba\omb-mcp\src\main.rs、D:\omoba\omb-mcp\Cargo.toml、D:\omoba\.mcp.json
- D:\omoba\omfre\crates\om-tools\README.md、src\{lib,main,studio,shot,compare,sim,cost,package,assets,view}.rs、tests\offscreen.rs、examples\scene_cost.rs
- D:\omoba\omfre\crates\om-harness\README.md、src\{replay,markers,compare,perf}.rs、src\autopilot\、src\bin\om-marks.rs
- D:\omoba\omfre\crates\om-presentation\README.md、src\{lib,recording,client}.rs、src\bin\omrec.rs
- D:\omoba\omfre\crates\om-assets\src\bin\om-pack\{main,preview,inspect}.rs
- D:\omoba\omfre\crates\dfx-runtime\examples\fx-*.rs、D:\omoba\omfre\crates\dfx-runtime\src\sim.rs
- D:\omoba\omfre\crates\om-game\src\{launch,capture}.rs
- D:\omoba\scripts\omfre_fx.lua、omfre_pack.lua、omfre_pipeline.lua、omfre_accept*.lua 等
- D:\omoba\docs\character_pipeline\vfx-design-method.md
- D:\omoba\omfre\docs\status\GPUI-trial.md
- D:\omoba\omfre\experiments\gpui-trial\{Cargo.toml,rust-toolchain.toml}、kit\src\{lib,editor,hud,bench,text}.rs、bridge\src\{lib,host,platform,render,dispatcher}.rs、app\src\{lib,scene,win}.rs、app\src\bin\{native,offscreen,window}.rs