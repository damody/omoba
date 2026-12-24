# 「AI 優先編輯器」的 MCP 介面：本機實例調查（唯讀，未建置、未執行、未上網）

以下「事實」都附路徑；「建議」是我依事實推導的，已分開標示。

## 一、本機既有的 MCP 實例

### 1. omb-mcp（D:\omoba\omb-mcp，共 347 行）
- 設定檔：D:\omoba\.mcp.json 只有一筆 `omoba-status`，指令 `omb-mcp/target/release/omb-mcp.exe`，環境變數 `OMB_KCP_ADDR=127.0.0.1:57061`。本 session 啟動時這個伺服器回報連線失敗（Connection closed），所以我沒有實際呼叫過它。
- 做法（D:\omoba\omb-mcp\src\main.rs、Cargo.toml）：
  - 用 `rmcp` 1.5（`server`、`transport-io`），stdio 傳輸；`#[tool_router(server_handler)]` 加 `#[tool(description=…)]`，參數用 `schemars::JsonSchema` 結構，說明寫中文。
  - 只有 4 個工具，全是查詢：`match_status`、`list_players`、`inspect_player_view`、`run_status`。註解寫明「Query-only」。
  - 每次呼叫重新連線一次（註解：伺服器重啟後 MCP 仍可用），5 秒逾時，錯誤以 `Error: …` 字串回傳並提示可能原因（例如是否設了 `OMB_DEBUG_QUERY=1`）。
  - 回傳把 JSON 轉成 TOON 格式（src/toon_format.rs）以省字數。
  - 同一支程式有 `--once <工具>` 命令列模式，腳本不經 MCP 也能呼叫同一套查詢。
  - `run_status`（src/run_status.rs）只讀檔：找 `target/split-runs`、`target/mvp-a3` 底下最新的執行目錄，彙總 autopilot 的 JSONL、最近 5 筆問題、最新 4 張截圖路徑、`lifecycle.json`。註解：「Reads files only; never starts or stops anything」。
- 可借用的重點：查詢與啟動分離、每次呼叫無狀態、回傳「路徑」而不是圖檔內容、同時提供命令列入口。

### 2. UE 編輯器的 MCP（主 repo scripts\ue_mcp*.lua）
- scripts\ue_mcp.lua：用 curl 對 `http://127.0.0.1:<port>/mcp` 走 JSON-RPC（`initialize` → `tools/list`／`tools/call`，協定版本 2024-11-05），本機 token 從 `%LOCALAPPDATA%\UECP\session_token.txt` 讀，只寫進暫存標頭檔，不進 argv、stdout、報告。
- scripts\ue_mcp_endpoint.lua：從 `%LOCALAPPDATA%\UECP\instances\*.json` 找「這個專案、而且埠真的由該 UnrealEditor 程序持有」的唯一一個；找到 0 個或多個都拒絕（訊息寫 never fallback to port 30000）。`require_owned` 把一次工作流程綁定到它自己開的那個 Editor，中途身分變了就中止。
- ue_mcp.lua 對 `import_animation` 多做一層驗證（重新讀回資產資訊、存檔、查相依），不相信工具自己回報的型別；結果裡 `ok==false`、`success==false`、`verdict=='FAIL'` 都當失敗。
- scripts\generate_ue_mcp_catalog.lua：建置時從 C++ dispatch 原始碼掃出工具名稱清單，產生靜態目錄。
- 呼叫端（grep 結果）：build_ue_moba.lua、run_moba_pie_ue.lua、ue_apply_asset_recipe.lua、ue_blueprint_validation.lua、ue_pie_smoke.lua 等，都是腳本包 `--tool 名稱 --arguments JSON`。
- 可借用的重點：多個實例時「綁定到自己那個」、寫入後讀回驗證、工具目錄由程式碼產生而不手寫。
- 沒查：UE 那邊實際的工具清單（omfue\Saved\McpAutomation\tools.json）與外掛原始碼。

### 3. 其他
- D:\omoba\.claude 只有 commands\opsx、skills（openspec 四個、vfx-design、weapon-mocap）、scheduled_tasks.lock；沒有另外的 MCP 設定。
- .codex、.grok、.opencode、.ai-collab：grep「mcp」只中 `.grok/workflows/ue-ai-build.rhai` 與幾個 log；內容沒讀。
- 沒有名為 omoba-status 的目錄；它就是 omb-mcp 的伺服器名稱。

## 二、AI session 現在實際怎麼做特效（omfre 路線）

入口：D:\omoba\scripts\omfre_fx.lua（532 行），檔頭寫「文字 → 檢視器出圖 → 套件 → 展示錄影 → 比對圖與報告，全程不開 UE」。步驟 `text,shots,pack,record,sheet,report`：

| 步 | 實際動作 | 來源 |
|---|---|---|
| text | 正式：`fx_gen.lua --write` → `tests/fx_gen_test.lua` → `fx_family.lua --apply --text-only` → `fx_family.lua --ini`。試做（`--draft 檔.lua`）：只寫到輸出資料夾的 `corpus/`，系統名強制 `NS_draft_`，檢查不會蓋到正式內容 | omfre_fx.lua、fx_gen.lua、fx_family.lua |
| shots | `om-fx batch`：每個系統灰底、黑底各六個時刻，有光源多一張受光地板；試做另出現行版 `shots-before/` | omfre\crates\om-tools |
| pack | 正式：`omfre_pipeline.lua pack check windows --build`。試做：`fx-overlay` 把文字、材質、貼圖疊進套件副本 `game/`，以 `正式系統=NS_draft_…` 替換 | omfre_fx.lua `pack_draft` |
| record | `omfre_run_spotlight.lua`（英雄）或 `item_spotlight.lua`＋`omfre_run_split.lua`（道具）；排 `live_match` 鎖，等鎖上限 7200 秒 | omfre_fx.lua |
| sheet | ffmpeg：舊版／新版／參考三方並排（5 個時刻：cue 後 0.03、0.07、0.13、0.23、0.4 秒）、命中瞬間 1:1 裁切、左舊右新示範影片；寫 `sheet.json` | omfre_fx.lua `sheet` |
| report | `fx-report.md`：cue 是否播放、分層表（發射器、材質、壽命、數量）、五類分層數、非光源顏色最大值（上限 1.8）、自評分數表 | omfre_fx.lua `report` |

- `--view`：開 `om-fx view` 循環播放，`.dfs/.dss/.dsi` 存檔半秒內熱重載；操作鍵是「左鍵拖曳轉鏡頭、滾輪遠近、空白鍵暫停、. 前進一步、R 重播、B 換背景」（om-tools\src\view.rs）。有 `--frames N` 可自動關閉且不搶前景。用套件時只有特效檔會熱重載。
- 特效的來源是 Lua 規格（scripts\fx_gen\effects_<英雄>.lua，約百個檔，加 lib.lua、kit.lua、forms.lua、instances.lua、registry.lua、hdr_check.lua），由 fx_gen.lua 生成 `omfue/DFX/Omoba/VFX/Gen/*.dfs` 與 `omfue/DShader/Omoba/VFX/Gen/MI_gen_*.dsi`；`--check` 驗磁碟上的文字等於規格輸出，`--list` 列 cue→系統→scale。生成時 `HDR.cap` 強制非光源通道 ≤ 1.8。
- cue 對應：`fx_family.lua --ini` 把配方併進 `omfue/Config/DefaultGame.ini` 的 CueOverrides；om-content 把 cue 表內嵌（`CueCatalog`、`CueBindings`），資料 `data/*.json` 由 `gen_ue_cue_table.lua --format json` 生成、不可手改（omfre\crates\om-content\README.md）。
- 既有檢查工具（事實）：
  - `om-fx batch --baseline`：和 Unreal 照片比 `block`／`tone`／`energy`，另有「少一層／多一層」檢查；結果寫 `scores.tsv`、`failures.tsv`、`coverage.tsv`，不過就 exit 1（om-tools\README.md）。
  - `om-fx materials [--package]`：載入全部材質列出失敗與缺貼圖。
  - `om-fx dump <系統> --seconds`：印每個渲染器的粒子數與每個屬性的最小／平均／最大（om-tools\src\main.rs `dump`）。
  - `cost.rs`：`OM_RENDER_STATS`、`OM_SCENE_CENSUS`，12 組可輪流隱藏（cliffs、particles、shadows…）量成本。
  - scripts\fx_overlap_check.lua：從錄影 log 找同一格同一單位的 same_system、hue_clash、pale_stack、crowded。
  - om-cue 的 `replay-cues` 範例、om-harness 的 `om-marks audit|compare|replay`：以 log 標記和 omfue 逐種比對；重播 350 秒的錄檔約 3 秒。
  - scripts\omfre_accept_perf.lua：120 fps 標準的四項前端門檻。
- 方法論的驗收要求（docs\character_pipeline\vfx-design-method.md 第 7 節）：三方並排、1080p 原尺寸裁切、一招一段示範影片、自評分數、動作與武器檢查；驗收要用原始逐格 jpg 與 `frames.jsonl` 對格號。

## 三、其他領域的參數現在放在哪（決定 MCP 能不能「設值」）

- 打光：omfre\crates\om-world\src\lighting.rs 的 `Lighting`（sun_direction、sun_color、source_angle、sky、fill、background、shadows、atmosphere、fog、clear_air），數值來自 W1 匯出的 `omfre.scene.v1` 場景描述；鏡頭 `GameCamera::PITCH/FOV/DEFAULT_ZOOM` 是程式常數。
- 後製：omfre\crates\om-vk\src\post.rs `PostSettings`（exposure 2.4、bloom 0.675、vignette 0.4、local_exposure、film），預設值寫在程式裡。
- 畫質與陰影：啟動參數／環境變數 `-om-quality`／`OM_QUALITY`、`-om-shadows`／`OM_SHADOWS`（om-game\src\stage.rs）；固定鏡位截圖 `OM_SCENE_SHOTS`、`OM_SCENE_SHOTS_DIR`、`-om-replay-shots`（om-world\src\shots.rs `SceneShots`）。
- HUD：om-ui 每個畫面重建元件樹，版面在 Rust 程式（hud\bars.rs、shop.rs…），顏色字級在 hud\style.rs 的函式（數值取自 omfue 的 C++）。可用 `ui.laid()` 以標籤查位置、文字、可見性，不需 GPU；`render::Headless` 可無視窗出圖；`--example hud -- 輸出資料夾 [寬 高] [--replay 錄檔]` 出圖（om-ui\README.md）。
- 材質：`.dss`／`.dsi` 文字，實例參數是 `uniform float X = 值;`（fx_gen.lua `instance_text`）。
- 內容呈現資料：來源是 `scripts/lua_data`，建置時內嵌進 om-content，執行期唯讀 `&'static`。
- 結論（事實）：特效與材質是文字檔、可熱重載；打光、後製、HUD 樣式、鏡頭目前是程式常數或啟動參數，沒有執行期改值的入口。HUD 版面與內容資料改了要重新建置。
- 沒查：om-audio、hud\settings.rs 的選項內容、`omfre.scene.v1` 檔案實際位置。

## 四、每一步需要的能力，與目前的缺口

「現況」是事實；「MCP 要補」是建議。

### 讀
| 需要 | 現況 | MCP 要補 |
|---|---|---|
| 列出系統、cue、材質、貼圖 | `fx_gen.lua --list`、`om-fx materials`、grep 檔案 | 統一的列舉與搜尋：依英雄、cue、系統、材質互查（cue→系統→發射器→材質→貼圖） |
| 看一個特效的結構 | omfre_fx.lua `M.layers` 用字串比對從 `.dfs` 抽發射器、材質、壽命、數量 | 由 dfx-lang 解析後回傳結構化樹，含每個參數的型別、目前值、預設值、範圍、來源檔與行號 |
| 查打光、後製、HUD 樣式目前值 | 只能讀原始碼 | 參數登記表：名稱、型別、值、單位、來源（匯出場景／程式預設） |
| 查 HUD 元件位置 | `ui.laid()` 只在測試裡用 | 以標籤查矩形、文字、可見性、是否重疊或超出畫面 |
| 查執行結果 | omb-mcp `run_status`、`match_status` | 沿用，不重做 |

### 改
| 需要 | 現況 | MCP 要補 |
|---|---|---|
| 設一個值 | 改 Lua 規格 → `fx_gen.lua --write` → 檢視器熱重載 | 設值工具直接寫回「來源」（Lua 規格或試做檔），不寫生成檔（生成檔檔頭註明不要改） |
| 即時試調 | 只有特效、材質檔可熱重載 | 打光、後製、鏡頭、HUD 樣式的執行期覆寫層（只在預覽生效，不落檔） |
| 批次、交易 | 無；多檔改到一半別人就看得到 | 一組變更一起套用或一起退回；對應 land_to_live 的「全部通過才一次寫入」 |
| 復原 | 靠 git | 編輯階段內的復原堆疊，並能列出「和來源相比改了什麼」 |
| 試做不碰正式 | `--draft` 已有命名隔離與副本套件 | 沿用：MCP 的改動預設落在試做區 |

### 看
| 需要 | 現況 | MCP 要補 |
|---|---|---|
| 特效截圖 | `om-fx batch` 六時刻灰底／黑底，輸出 PNG | 指定時刻、鏡位、背景、種子出圖，回傳路徑 |
| 遊戲內截圖 | `OM_SCENE_SHOTS`、錄影逐格 jpg | 對執行中的預覽要一張指定鏡位的圖 |
| 並排 | `sheet` 步驟用 ffmpeg，裁切框 `crop` 手寫在試做檔（預設 640,200,720,540） | 並排工具自動找特效所在區域定裁切框 |
| 量數值 | `dump` 粒子屬性統計、HDR 掃描上限 1.8、`coverage.tsv` | 亮度、顏色、佔畫面面積、持續時間、粒子數的量測直接回數字 |
| 成本 | `OM_RENDER_STATS`、`OM_SCENE_CENSUS`、`omfre_accept_perf.lua` | 單一特效或單一設定的 CPU／GPU 毫秒與粒子數，改前改後對照 |

### 驗
| 需要 | 現況 | MCP 要補 |
|---|---|---|
| 和基準比 | `om-fx batch --baseline`、`scores.tsv`、少一層／多一層 | 包成工具，回傳每個系統的判定與原因 |
| 規則檢查 | fx_gen_test、`fx_gen --check`、`fx_family --check`、fx_overlap_check、hdr_check | 一個「跑全部檢查」的工具，回傳結構化結果與 exit code |
| cue 有沒有播 | report 步驟從錄影 log 判定 | 沿用；另提供用錄檔重播的快速版（不占實機鎖） |
| live 能否建置 | `check_live_consistent.lua [--ubt]` | 包成唯讀工具 |

### 交
| 需要 | 現況 | MCP 要補 |
|---|---|---|
| 存檔 | 直接寫檔 | 存到影子或試做區，並記錄每個檔的 BASE（開始編輯時的 live 內容） |
| 放回 live | `land_to_live.lua --change SRC=LIVE@BASE …` 或 `--manifest`；可 `--dry-run` | 由編輯器產生 manifest，呼叫現成腳本；不自己寫 live |
| 提交 | 人或 AI 手動 `git add <路徑>`＋`git commit -- <路徑>` | 只回報「該提交哪些路徑」；是否由 MCP 代為提交應由使用者決定 |

## 五、目前只能靠人看或手動的步驟（狀態檔與方法論裡查到的）

1. **淡的特效、面積小、只缺一層**：分數抓不到。W11-alice-check.md 第 219 行列出「分數通過、目視不對」的 4 張；W4.md 第 155 行寫「淡的特效仍要目視」。
2. **「全空」沒被自動擋下**：AUDIT-2026-12-23.md 第 264～267 行指出當時成功判定不看畫面內容，6 個全空是人工查出來的（om-tools README 現在寫全空會 exit 1；我沒核對是哪個 commit 修的）。
3. **`_light` 受光圖沒有 Unreal 照片可比**，只證明光有照到東西（om-tools README「限制」）。
4. **場景、地圖、陰影、迷霧**：W6.md、W7.md 多處寫「目視正確」「目視都相同」「只能目視」；戰爭迷霧「沒有和 omfue 並排比過」（W7.md 第 92 行）。
5. **cue 在遊戲裡的樣子**：W8-cue.md 第 43 行「等 om-client 整合後看畫面」。
6. **並排的參考圖要人挑**：方法論第 7 節 1：ALICE 參考「先排成一張圖用眼睛挑」。
7. **方塊或糊邊**：方法論第 7 節 2 靠 1:1 裁切看。
8. **帥不帥、和別人一不一樣、動作對不對**：自評分數是主觀項（第 7 節 4）。
9. **武器握法、朝向**：第 7 節 4.5 用手部特寫和原始影片比對。
10. **裁切框、每個 cue 的鏡位範圍（`reach`）**：手寫在試做檔。
11. **剪片工具在 scratchpad**（`rd_accept.py`），不是 repo 內的正式工具。
12. **打光、後製、HUD 樣式調值**：要改程式重建才看得到。

建議優先補 1、2、7、10、12：這幾項能用量測數字取代人眼（每格每色總量、與空畫面的差、邊緣銳利度、自動定框、執行期覆寫）。8、9 仍需要人或看圖的模型判斷，MCP 能做的是把圖、影片與數字一次備齊。

## 六、多個 AI session 同時操作的既有鎖與規則，以及編輯器怎麼不違反

### 既有機制（事實）
- **機器鎖**（scripts\machine_lock.lua）：`target/locks/<名稱>` 目錄（mkdir 原子）；三種：`live_match`（任何啟動後端、client runtime 或 Unreal 的局）、`performance`（效能量測）、`fx_record`（一次一個特效錄影，含錄後清理）。
  - `owner.json` 記執行目錄；持有者啟動的程序掛成 `proc-<pid>-<token>.json`；全部程序結束就算過期，下一個接手並記成異常中止（`<名稱>.history.jsonl`、該局的 `machine-lock-abnormal.json`）。
  - 還沒掛程序的寬限 `PREPARE_GRACE_S=300` 秒。
  - 巢狀啟動用環境變數 token（`OMOBA_LIVE_MATCH_LOCK` 等）加入父鎖。
  - 等待是先到先得號碼牌（`<名稱>.queue/`）。AGENTS.md：不手動刪鎖、不刪號碼牌、不靠 tasklist 判斷；headless 批次不受限。
- **建置鎖**（scripts\build_lock.lua）：`target/locks/build_ue_moba`，`owner.txt` 記持有的 Lua 程序；持有者不在就立刻接手，否則 3 小時過期；也是排隊，token 環境變數 `OM_BUILD_LOCK_TOKEN`。
- **編譯暫停檔** `target/flowhmr/BUILD_PAUSE`：方法論 4.9 規定先拿到 `live_match` 才建暫停檔，等鎖時絕不持有；flowhmr_clip.lua、omfre_export_common.lua 會等它消失。
- **land_to_live**（scripts\land_to_live.lua）：live 輸入（`scripts/lua_data`、`omfue/codegen`、`omfue/bridge`、omfue C++ 與 Rust crate）只能經它放回。在建置鎖下於 `target/land/tree` 與 `target/land/shadow` 組出「live＋這批變更」，依變更路徑決定跑 om_codegen、Lua 內容載入、cargo check、UBT、omfre 的 cargo check（`M.needs`）；全過且期間 live 沒被別人改才 3-way merge 一次寫入；衝突就拒絕。omfre 編不過只警告不擋。`omfue/config/defaultgame.ini` 與 `omfue/content/omoba/ui/*.json` 的變更會觸發 omfre 檢查。
- **check_live_consistent.lua**：同一套檢查、零變更、dry-run，不寫 live 的輸出。
- **COORDINATION.md**（D:\omoba\omfre\docs\COORDINATION.md）：
  - 檔案所有權表：只改自己擁有的路徑；動別人的或根 `Cargo.toml` 要寫在狀態檔「需要協調」。GPUI 試驗擁有 `experiments/gpui-trial/` 與 `docs/status/GPUI-trial.md`。
  - 各 session 用自己的 `CARGO_TARGET_DIR=D:/omoba/omfre/target/<工作線>`、`CARGO_INCREMENTAL=0`，只建自己的 crate。
  - index 共用：`git add <路徑>` 後 `git commit -- <路徑>`，不 `add -A`、不 reset／rebase／force push；根 `Cargo.lock` 與 omfre gitlink 由協調者處理。
  - 12-24 追加：未提交的修改沒有保護，能編譯就提交；批次寫檔目的地用絕對路徑；暫時檔放 `target/<線>/`。
  - 不可回復或對外的動作（刪檔、force push、花錢的服務、Grok 生成、push omoba_art）不做，等使用者。
- AGENTS.md 另外規定：工作流程邏輯一律 Lua 5.4，不新增 PowerShell、Python、shell 備援；`SCRIPT_BEHAVIOR_VERSION` 在影響模擬的 script 行為改變時要加一（純外觀不在此列）。
- GPUI-trial.md 的限制：編輯器是獨立 workspace、Rust 1.100，**不能直接載入遊戲的 `base_content.dll`**（`abi_stable` 要求同一個 rustc）。

### 編輯器要怎麼做（建議）
1. **預覽不拿 `live_match`**：編輯器的預覽是檢視器／重播性質（同 `om-fx view`、錄檔重播），不啟動後端或 client runtime，就不在鎖的範圍內。凡是要開實機局、錄影、量效能的工具，一律呼叫現成的 Lua 入口（`omfre_run_spotlight.lua`、`omfre_run_split.lua`、`omfre_fx.lua --steps record`、`omfre_accept_perf.lua`），由它們自己拿鎖。MCP 不自己實作鎖，也不在外層再包一次（記憶檔記有巢狀拿 `live_match` 自鎖死 22 分鐘的事故）。
2. **鎖只給查詢**：提供「誰持有、佇列最前面是誰、歷史」的唯讀工具（讀 `owner.json`、`*.queue/`、`*.history.jsonl`），不提供釋放或刪除。
3. **寫入只到影子或試做區**：預設寫 `omfre/target/<線>/` 或試做 `corpus/`；要進 live 輸入時產生 `{source, live, base}` manifest 交給 `land_to_live.lua`，先 `--dry-run`。不屬於 live 輸入的路徑（例如 `scripts/fx_gen/*.lua`）仍要遵守所有權與「批次跑著時不改原始碼」。
4. **每個 MCP 連線有身分與自己的工作區**：session 名稱對應自己的目標資料夾與復原堆疊；兩個 session 改同一個來源檔時，以開始編輯時的 BASE 做衝突偵測，衝突就拒絕（和 land_to_live 同一個語意）。
5. **所有權檢查**：設值前比對 COORDINATION.md 的所有權表，不是自己的路徑就拒絕並回報該找誰。這張表目前是 Markdown，要機器可讀需要協調者另外提供。
6. **長時間動作不阻塞**：排隊等鎖最長可達數小時（`LOCK_WAIT=7200`），這類工具應回傳工作代號，另有查詢進度的工具。
7. **不可回復的動作不進工具集**：刪檔、提交、push、bump gitlink、Grok 生成預設不提供，或只回報建議的指令。
8. **建置隔離**：編輯器自己的 workspace、自己的 `CARGO_TARGET_DIR`，以 path 相依引用 om-vk、om-render、dfx-runtime 等 crate 的已提交版本；這些 crate 分屬 W2／W3／W4，要加執行期覆寫入口得請各擁有者提供。
9. **與 Lua 規定的相容**：MCP 伺服器本身是 Rust（omb-mcp 已是先例），流程邏輯仍呼叫 Lua 腳本，不在 Rust 裡重寫一份 land、錄影、打包。

## 七、對 MCP 伺服器形狀的建議（依上述實例）
- 沿用 omb-mcp 的做法：`rmcp`、stdio、`schemars` 參數、中文說明、TOON 回傳、`--once` 命令列入口。
- 圖與影片一律回傳絕對路徑加量測數字，不回傳圖檔內容。
- 讀取類工具無狀態、每次重新查；修改類工具綁定連線身分與工作區。
- 參數清單由程式產生（比照 generate_ue_mcp_catalog.lua），介面上顯示的每個參數與 MCP 能改的是同一份登記表，介面只是這份表的顯示與滑桿。
- 寫入後讀回驗證再回報成功（比照 ue_mcp.lua 的 `verified_animation`）。
- 若同機有多個編輯器實例，比照 ue_mcp_endpoint.lua：以登記檔加程序身分找唯一實例，找不到唯一就拒絕，不退回預設埠。

## 八、沒查的項目
- docs\plans\2026-12-23-omfre\README.md 與 research-findings.md 的內容（只確認檔案存在）。
- scripts\fx_pipeline.lua、omfre_run_spotlight.lua、omfre_pipeline.lua、omfre_pack.lua 的細節（只讀了被 omfre_fx.lua 引用的部分與檔頭）。
- W9.md、W3-fx.md、ALICE-fx.md、COORDINATOR.md 全文（只做關鍵字搜尋）。
- om-audio、om-vk README 的量測章節、hud\automation.rs。
- experiments\gpui-trial 的程式碼（只讀 GPUI-trial.md）。
- UE MCP 外掛的工具清單。
- omb-mcp 的 kcp_client.rs、toon_format.rs 內容。
- omoba-status 伺服器本 session 連線失敗的原因（沒有排查，例如執行檔是否存在）。