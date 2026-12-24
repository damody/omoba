# omfre 審核台（om-editor）計畫提案：以「看、比、審」為中心的 GPUI 編輯器

本提案只根據三份唯讀調查寫成，我沒有另外讀程式、沒有建置或執行。凡是調查沒查到的地方，都標成「假設」或列在第 7 節。

## 0. 一句話

AI 用自己的工具改來源檔，審核台把「改了什麼」整理成一張**變更單**（一組改動加上證據）。人打開後看前後對照、拉幾個滑桿、按核准或退回。介面上能做的事都走同一套 MCP（讓 AI 呼叫工具的協定）；唯一例外是「核准／退回」，只有人能按。

## 1. 目標與明確不做的事

### 目標
1. **看**：任選一個特效、材質、觸發（cue）、場景打光或 HUD 畫面，3 秒內看到現行版與 AI 新版的並排畫面和數字。
2. **比**：每張變更單自動列出「哪個參數從多少變成多少、來源檔在哪一行、誰改的」。這份清單由結構比對算出，不靠 AI 自己申報。
3. **調**：人可以對清單上的數字拉滑桿試調。能即時生效的當格生效；不能即時生效的標明要重載或重建。
4. **審**：核准、退回（必填意見）、核准並附微調。結果以事件送回 AI session。
5. **AI 可完整操作**：介面顯示的參數表和 MCP 能讀寫的是同一份登記表。沒開介面時 AI 照樣能查、出圖、量測、送審。

### 不做
- 不做創作功能：沒有節點圖、曲線編輯器、時間軸編排、資產匯入。曲線只顯示圖形，最多改單一鍵值。
- 不跑權威模擬，不載入 `base_content.dll`（GPUI 試驗結論：abi_stable 要求同一個 rustc）。場景畫面一律用 `.omrec` 錄檔重播。
- 不自己實作鎖、打包、錄影、land（放回 live）。這些一律呼叫現成的 Lua 入口。
- 不提供 git commit、push、bump gitlink、刪檔、Grok 生成的工具，只回報「該提交哪些路徑」。
- 不直接寫生成檔（Gen 的 906 個 `.dfs`、`cues.json` 等檔頭寫明不要手改的檔）。
- 不改數值規則與技能行為。屬於權威資料的參數只顯示，設值會被拒絕。
- 不支援 omfx、Android、遠端連線（只聽 127.0.0.1）。
- 第一版不取代 `om-fx view` 與 `omfre_fx.lua`，兩者照常可用。

## 2. 架構

### 2.1 兩個程序

| 程序 | Rust 版本 | 位置（新路徑） | 職責 |
|---|---|---|---|
| `om-editord`（服務，沒有視窗） | 1.95.0，進 omfre workspace | `omfre/crates/om-editor-core`（函式庫）、`omfre/crates/om-editord`（執行檔） | 參數登記表、變更單、離屏出圖與量測、MCP 伺服器、工作佇列（開 Lua 子程序）、檔案監看 |
| `om-editor`（GPUI 介面） | 1.100.0，獨立 workspace | `omfre/editor/`，沿用 `experiments/gpui-trial/kit` 的外殼做法 | 只負責顯示與輸入，透過本機 HTTP 呼叫服務的同一套工具，不直接碰檔案 |

拆成兩個程序有三個理由。
- **版本隔離**：服務直接 path 相依 `om-tools`、`dfx-lang`、`dfx-runtime`、`om-render`、`om-vk`、`om-world`、`om-content`、`om-harness`、`om-presentation`、`om-ui`，全部跟主體同一個 1.95。這樣就不必先證明這些 crate 在 1.100 編得過（調查只確認 om-ui、om-client、omoba-core、specs 可以）。
- **AI 優先**：AI 工作時多半沒人開介面，服務可以單獨跑。
- **介面只是客戶端**：人和 AI 走同一條路，MCP 的完整性由結構保證。

加入根 `Cargo.toml` 的 members 要請協調者處理（COORDINATION.md 規定）。

### 2.2 和既有 crate 的關係

- **特效預覽與出圖**：`om_tools::studio::Studio`（`load`、`draw`、`capture`）、`sim::Player`、`shot::{Plan, measure, strip}`、`compare::{score, layers, gaps, stack}`。
- **結構解析**：`dfx-lang` 解析 `.dfs`；`om-render` 的 `material::parse` 解析 `.dss`／`.dsi`。
- **即時改值**：`Instance::set`、`Materials::duplicate` 加 `set_param`／`set_texture`、`World::lighting`、`Scene::shadow`、`Gpu::quality`、`Studio::post_settings`、`Audio::set_volumes`。
- **場景畫面**：`om-presentation` 的 `Client::replay`（Manual 時鐘）加 `om-harness` 的 `replay::drive`，再由 om-world 畫。假設 om-game 的場景組裝能當函式庫用，`examples/scene_cost.rs` 是這麼做的；不行就退回開 `om-client -om-replay… -om-offscreen` 子程序。
- **HUD**：`om-ui` 的 `ui.laid()` 與 `render::Headless`。
- **要請擁有者開的口**（都是小改動，但不屬於本工作線）：
  1. `om-tools`：讓 `Effect.user` 對所有型別生效（目前只套 Position），或讓 `Player` 給出可變的 Instance。
  2. `om-tools`：把 `batch`、`dump` 的流程本體從 `main.rs` 搬進函式庫。
  3. `om-world`／`om-vk`／`om-game`：打光、陰影樣式、後製要有檔案來源，見 2.5。
  4. `om-render`：材質函式改動時連帶重載（`library.rs` 587 行註明還沒做）。

### 2.3 3D 預覽怎麼放

遵照 GPUI 試驗的結論：GPUI 用官方 Windows 平台層，3D 放 `WS_EX_LAYERED` 分層子視窗，由 om-vk 的 swapchain 畫。

- **首選（假設，P0 要驗）**：服務程序建立子視窗，掛在介面視窗底下（跨程序父子視窗），用 `Studio::draw` 畫進去。介面用 `canvas` 回報預覽區的矩形，和試驗的 `Preview::Hole` 相同。
- **備援一**：服務每格讀回後經共享記憶體交給介面當圖片顯示。試驗量到同程序讀回每格約 1.45 ms；跨程序多一次複製，還沒量。這條路同時解決「下拉選單被子視窗蓋住」。
- **備援二**：若 P0 證明 om-tools 整串在 1.100 編得過，介面可改成同程序連結 `om-editor-core`，和試驗的 `editor-child` 一樣。
- **版面規則**：預覽區上方不放會展開的選單，下拉一律往預覽區外展開。試驗裡「被蓋住」是推論、沒實測，P0 補測。
- **所有比對圖與證據圖不走即時預覽**，一律由 `Studio::capture` 離屏產生，使用固定種子 1234、步長 1/60 和 Plan JSON，所以可重現。

### 2.4 Rust 版本隔離

- `omfre/editor/` 自帶 `rust-toolchain.toml`（1.100.0）和自己的 `Cargo.lock`，GPUI 版本釘死（試驗用 `gpui-kit =1.1.0`、`gpui =0.3.0`）。
- 介面和服務之間只有 JSON，不共用任何 Rust 型別，沒有 ABI 問題。
- 各自用自己的 `CARGO_TARGET_DIR`（`omfre/target/editor`、`omfre/target/editor-ui`），`CARGO_INCREMENTAL=0`。
- 啟動入口是 `tools\lua\lua.exe scripts\omfre_editor.lua [serve|ui|once …]`。不新增根目錄 `.bat`，也不加 PowerShell 或 Python。

### 2.5 沒有檔案來源的參數

打光、`ShadowStyle`、`PostSettings`、`Quality` 目前只在程式預設值或 UE 匯出的 `data/scenes/main.json` 裡，改了沒地方存。

提案是新增一份**調校檔** `tuning.json`，只記「和預設值的差」。遊戲啟動時若套件或使用者資料夾有這份檔，就套在 `Lighting::from_scene` 與各預設值之後。這需要 om-world、om-vk、om-game 的擁有者同意，也需要使用者決定要不要走這條路（見 7.2）。在那之前，這些參數只能「試調、出圖、匯出數值」，不能存回。

## 3. 資料模型

### 3.1 參數描述（登記表的一筆）

```
id        穩定路徑，例：fx/NS_gen_date_q/Core/SpawnBurst.Count
          mat/MI_gen_date_slash/uniform.Glow
          cue/<cue 名>/fx_size_cm
          scene/lighting/sun_color、scene/post/film.toe
          profile/camera/zoom_max、hud/style/<函式名>
          pres/unit/<單位>/slot/<槽>/impact_seconds
domain    fx | material | cue | scene | quality | audio | profile | hud | presentation | const
type      f32 | i32 | bool | vec2 | vec3 | color（線性）| enum{…} | string | asset_ref | curve | expr（HLSL 運算式，只讀）
value / base / default   目前值／live 來源上的值／程式或母材質的預設值
range     min、max、step、soft（軟上限，例：非光源顏色通道 1.8）
unit      cm | s | deg | ratio | ms | 無
source    kind: lua_spec | dfs | dss | dsi | ini | json | scene_json | rust_const | runtime_only
          file、line、col、span（位元組範圍）、generated_from（生成檔指回真正來源）
tier      A 即時（下一格）| B 重載（改文字後重編該資產）| C 重建（要重新編譯執行檔）| D 權威
authority 是否進內容雜湊。scripts/lua_data 全部為 true，包含純呈現欄位
land      none | land_to_live | owner（要找擁有者）
owner     所屬工作線
writeback span（原地改字面值）| sidecar（寫調校檔）| handoff（交回 AI 改來源）| none
```

各領域對應如下，數量取自調查。

| 領域 | 約略數量 | tier | 回寫方式 |
|---|---|---|---|
| 特效使用者參數（`User.*`） | 1,977 | A | Gen 的走 handoff，手寫 `.dfs` 走 span |
| 特效模組輸入、Settings、渲染器屬性、曲線鍵 | 數萬 | B | 同上 |
| 材質 `uniform`、貼圖槽 | 2,127 | A | `.dsi`／`.dss` 走 span；Gen 的走 handoff |
| 材質旗標（混合模式等） | 每個約 12 | B | 同上 |
| cue 外觀 `CueLook` | 約 1,099 筆 × 55 欄 | C（內嵌） | handoff（來源是 `fx_gen/registry.lua`，經 `fx_family.lua --ini` 產生） |
| 打光、陰影樣式、後製、畫質 | 約 40 | A | sidecar（待 2.5 決定） |
| 音量、玩家設定檔 | 約 60 | A | span（`profile.json`） |
| HUD 樣式、各 crate 寫死常數 | 約 400 | C | 只顯示。第一版不做常數覆寫 |
| 呈現資料（動畫槽 3,682、掛件 96 等） | 數千 | D | 只顯示；人的意見走 handoff，由 AI 經 `land_to_live` 處理 |

登記表由程式產生：解析 `.dfs`／`.dss`／`.dsi`，讀 `presentation.json` 和 cue 表，再加一張手寫的小表列出 `Lighting`、`PostSettings` 等結構欄位。範圍與單位另放一份 `ranges.toml`（名稱樣式 → 範圍），沒寫到的顯示「範圍未知」，滑桿改用相對刻度（目前值的 0.25 到 4 倍）。

### 3.2 變更單

- **身分**：`cs-<日期>-<流水號>`，放在 `omfre/target/editor/changesets/<id>/`。
- **內容**：
  - `meta.json`：標題、作者 session、目的、狀態。
  - `ops.jsonl`：每筆一個改動，欄位是參數 id、before、after、author、時間、理由、種類（`ai`、`human-tweak`、`revert`）。
  - `base.json`：每個碰到的來源檔在開始時的 SHA-256 與來源（`git:HEAD` 或檔案）。
  - `workspace/`：候選版的文字檔副本。
  - `evidence/`：圖、影片、量測、檢查結果。
  - `review.json`：人的裁決與逐筆意見。
- **狀態**：`draft` → `submitted` → `approved`／`changes_requested`／`rejected` → `landed`／`abandoned`。
- **三層疊加**：live 基準 ← 變更單候選值 ← 人的試調（還沒決定保留的滑桿值）。預覽可以切換看任一層。

### 3.3 「AI 改了什麼」怎麼算

主要路徑**不要求** AI 用 `param_set`。AI 照現行做法改 `scripts/fx_gen/effects_<英雄>.lua` 或試做檔，跑 `fx_gen`，然後呼叫 `source_sync` 告訴服務有哪些路徑或哪個 `--draft` 輸出資料夾。服務做以下事：

1. 取基準：live 檔的 `git:HEAD` 版本，或試做模式下對應的正式系統。
2. 把基準與候選都解析成結構樹。
3. 逐節點比對，產生 ops：參數改值、新增或刪除發射器、換材質、換貼圖。
4. 文字有差但結構無差的（註解、排版）另記一筆，不算參數改動。

所以清單來自檔案本身，不靠 AI 申報。

### 3.4 復原與回寫

- **復原**：每個 session 在每張變更單有自己的復原堆疊；人的試調另有一疊。復原只是往 `ops.jsonl` 追加反向的一筆，紀錄不刪。
- **span 回寫**：只替換該字面值的位元組範圍，寫在 `workspace/` 的副本上。寫完重新解析，確認該參數等於新值、其他參數都沒變，才回報成功。
- **handoff 回寫**：產生「微調單」，每筆是參數 id、舊值、新值、生成檔位置，以及推測的 Lua 規格位置（用系統名在 `effects_*.lua` 找到的行，標明是推測）。AI 改完再 `source_sync`，服務核對生成結果確實等於微調單的值才算完成。
- **衝突**：回寫或 materialize（把候選檔寫到影子區）時，若來源檔的雜湊已不等於 `base.json`，就拒絕並回報是誰改的。語意和 `land_to_live` 的 `@BASE` 相同。

## 4. MCP 介面

### 4.1 傳輸與實例

- **本機 HTTP 為主**：`http://127.0.0.1:<埠>/mcp`，JSON-RPC。多個 AI session 和介面要共用同一份狀態，所以不能每個連線各開一個 stdio 程序。假設 `rmcp` 1.5 有可用的 HTTP 伺服器傳輸，P0 驗證；不行就自己用 HTTP 包一層。
- **stdio 轉接**：`om-editord --stdio` 是薄轉接，把請求轉給常駐服務，沒開就自動啟動，方便寫進 `.mcp.json`。
- **命令列**：`om-editord --once <工具> <JSON>`，腳本不經 MCP 也能呼叫（比照 `omb-mcp --once`）。
- **實例**：一個 clone 根目錄只有一個服務。登記檔 `omfre/target/editor/instance.json` 記 pid、埠、啟動時間；token 放 `%LOCALAPPDATA%\omoba-omfre\editor\token.txt`，不進 argv 和 log。找到 0 個就啟動，找到多個或 pid 對不上就拒絕，不退回預設埠（比照 `ue_mcp_endpoint.lua`）。
- **回傳格式**：預設 TOON 文字（比照 omb-mcp），可用 `format: "json"` 切換。
- **錯誤**：一律 `Error: <原因>；<可能的處理>`。

### 4.2 多個 AI session 同時連的規則

1. 每個連線先呼叫 `session_hello(name, workline)`。名稱對應自己的復原堆疊與預設輸出資料夾 `omfre/target/<工作線>/editor/`。
2. 讀取類工具沒有狀態，可以任意並行。
3. 一張變更單只有作者 session 和人能改；別的 session 只能讀和留言。
4. 兩張變更單碰同一個來源檔是允許的。後 materialize 的那張若 BASE 已變就拒絕，需要重新 `source_sync`。
5. GPU 出圖在服務內排隊，一次畫一張；每個工具回 `queued_ms` 讓 AI 知道等了多久。
6. 設值前檢查擁有者（`owner` 欄）。不是自己工作線的來源，只允許在自己變更單的 `workspace/` 試，materialize 時列入「需要協調」。所有權表目前是 Markdown，要機器可讀得請協調者提供（見 7.2）。
7. 介面上的人也是一個 session（`human`），所以人拉滑桿時 AI 會收到 `param.changed` 事件。

### 4.3 和 land_to_live、機器鎖的關係

- 服務自己的預覽、出圖、重播都是 headless，不拿任何機器鎖。
- 需要實機的動作（錄影、實機局、效能量測）只呼叫 `omfre_fx.lua --steps record`、`omfre_run_spotlight.lua`、`omfre_run_split.lua`、`omfre_accept_perf.lua`，由它們自己拿鎖。服務不在外層再包一次（記憶檔有巢狀拿 `live_match` 自鎖 22 分鐘的事故）。
- 鎖只提供唯讀查詢，沒有釋放或刪除。
- 寫入只到變更單的 `workspace/`。進 live 的唯一途徑是產生 manifest 後呼叫 `land_to_live.lua`，先 `--dry-run`；而且變更單必須是 `approved` 才能正式 land。
- `omfue/DFX`、`omfue/DShader` 的文字檔算不算 live 輸入，調查沒查清楚。假設算，一律走 `land_to_live`；若使用者確認不算，改成帶 BASE 檢查的直接寫入。
- 批次進行中不改共用來源（記憶檔規則）：`land` 前先查 `live_match`、`fx_record` 有沒有持有者，有就在結果裡警告並要求 `confirm_busy: true`。

### 4.4 工具清單

副作用欄的意思：「無」是只讀；「工作區」是只寫自己變更單或 `target`；「介面」是只影響人看到的畫面；「程序」是會開子程序；「live」是可能改到 live 檔。

**讀**

| 工具 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `session_hello` | name、workline | session id、工作區路徑、服務版本 | 無 |
| `catalog_search` | query、domain、kind、hero、limit | 實體清單（id、種類、來源檔、是否生成檔） | 無 |
| `entity_get` | id、depth、view（base 或變更單 id） | 結構樹：系統→發射器→模組→輸入；材質→母材質→參數 | 無 |
| `entity_links` | id、direction | 關聯圖：英雄→技能→cue→系統→發射器→材質→貼圖，反向亦可；斷掉的連結另列 | 無 |
| `param_list` | entity 或 id 前綴、tier、changed_only、view | 參數描述清單（3.1 全欄） | 無 |
| `param_get` | ids[]、view | 同上，加三層的值（base、候選、試調） | 無 |
| `param_schema` | domain | 型別、列舉值、範圍表、tier 定義 | 無 |
| `hud_layout` | 標籤或樣式、畫面大小、replay、tick | 每個元件的矩形、文字、可見性、重疊對、超出畫面者 | 無 |
| `changeset_list` | state、author | 清單與各張的改動數、檢查結果摘要 | 無 |
| `changeset_get` | id | meta、ops、證據路徑、審核狀態 | 無 |
| `changeset_diff` | id、format（params 或 text） | 參數差異表，或各檔 unified diff | 無 |
| `review_get` | id | 裁決、逐筆意見、人的微調單 | 無 |
| `lock_status` | name（`live_match`、`performance`、`fx_record`、`build_ue_moba`） | 持有者、佇列最前面、最近歷史 | 無 |
| `job_get`／`job_list` | id | 狀態、進度、exit code、log 路徑、產物路徑 | 無 |
| `ui_state` | — | 人目前選的實體、參數、變更單、預覽時刻 | 無 |

對局狀態沿用 `omoba-status`（omb-mcp），不重做。

**改**

| 工具 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `changeset_open` | title、intent、scope、base（`git:HEAD` 或路徑） | id、workspace 路徑 | 工作區 |
| `source_sync` | changeset、paths[] 或 draft 資料夾 | 算出的 ops、文字有差但結構無差的檔、解析錯誤（檔與行號） | 工作區 |
| `param_set` | changeset（或 `scratch: true` 只試不記）、[{id, value}]、reason | 每筆：是否套用、讀回值、tier、何時生效、回寫方式；D 類與超出硬範圍一律拒絕 | 工作區 |
| `param_reset` | changeset、ids[]、to（base 或 default） | 同上 | 工作區 |
| `changeset_undo`／`changeset_redo` | changeset、steps | 被復原的 ops | 工作區 |
| `note_add` | changeset、target（參數、實體或圖的格號）、text | 留言 id | 工作區 |
| `changeset_abandon` | id、reason | 狀態 | 工作區（不刪檔，只標記） |

**看**

| 工具 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `shot` | target（fx、material、scene 加 replay 與 tick、hud、model 加 clip 與 t）、view、times[]、camera（plan 或 auto 或 preset）、ground、seed、size、inline_thumb | 4.6 的圖片回傳 | 工作區 |
| `shot_strip` | fx、view、ground[] | 六個時刻橫排圖（格式同 `om-fx batch`）加 Plan JSON 路徑 | 工作區 |
| `compare` | a、b（各為 view 或 `baseline_ue` 或圖檔路徑）、layout（side、stack、diff）、crop（auto 或矩形） | 並排圖路徑、`block`／`tone`／`energy` 分數與判定、少一層／多一層、自動找到的特效範圍框、每格差異比例 | 工作區 |
| `measure` | fx、view、seconds | 每個發射器的粒子數與屬性最小、平均、最大；非光源顏色峰值；佔畫面比例；持續時間；範圍（reach） | 無 |
| `cost` | fx 或 scene、view、ticks | CPU 每 tick 毫秒、粒子數、繪製數；前後對照 | 無 |
| `clip` | fx 或 scene、a、b、seconds | 左舊右新 mp4 路徑（回傳工作代號） | 程序（ffmpeg） |
| `ui_focus` | 實體、參數或變更單、預覽時刻 | 是否有介面連著 | 介面 |

**驗**

| 工具 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `check_list` | — | 可用的檢查與各自耗時等級 | 無 |
| `check_run` | changeset、suites[] | 每項通過與否、原因、相關實體、證據路徑；慢的回工作代號 | 工作區；部分開 Lua 子程序 |
| `baseline_score` | systems[]、view | 每個系統的分數、判定、原因 | 工作區 |
| `cue_replay` | omrec、view | 哪些 cue 有播、哪些沒播、和基準的差（不占實機鎖） | 無 |
| `writeback_verify` | changeset | 重新解析候選檔，逐筆核對等於 ops；不符的列出 | 無 |
| `live_consistent` | ubt（布林） | `check_live_consistent.lua` 的結果（工作代號） | 程序 |

`check_run` 的 suites 有這些：
- `parse`：dfx-lang 與材質解析。
- `fx_gen_check`、`fx_gen_test`、`fx_family_check`：包現成 Lua。
- `hdr`：非光源通道 ≤ 1.8。
- `materials`：載入失敗與缺貼圖。
- `refs`：`om-pack refs`。
- `empty_frame`：全空。
- `faint`：淡或面積小。
- `sharpness`：方塊或糊邊。
- `overlap`：`fx_overlap_check.lua`，需要錄影 log。
- `hud_overlap`：HUD 元件重疊或超出畫面。

**交**

| 工具 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `changeset_submit` | id、summary、self_scores（方向卡各軸目標與實得）、evidence[] | 狀態 `submitted`；必要檢查沒跑或沒過就拒絕 | 工作區；介面跳通知 |
| `changeset_materialize` | id | 影子檔路徑、`{source, live, base}` manifest、需要 handoff 的微調單、需要協調的擁有者、需要重建的對象（內容雜湊會變時列出 server、runtime、bridge、omfre） | 工作區 |
| `land_dry_run` | id | 工作代號；結果含 `land_to_live --dry-run` 的 exit code 與輸出 | 程序 |
| `land` | id、confirm_busy | 工作代號；狀態須為 `approved`，否則拒絕 | live（經 `land_to_live.lua`） |
| `record_start` | id、hero 或 item、steps | 工作代號；呼叫 `omfre_fx.lua`，由它自己排鎖 | 程序（會占實機） |
| `commit_plan` | id | 該提交的路徑清單（依 repo 與子模組分組）、建議的 commit 標題、提交順序 | 無 |

**刻意沒有的工具**：`approve`、`reject`、釋放鎖、刪檔、commit、push。核准與退回只能從介面按；MCP 呼叫任何等效動作都回 `Error: 只有使用者能核准`。

### 4.5 事件訂閱與資源

- **事件**有兩種取法：
  - `events_poll(cursor, wait_ms, types[])`：長輪詢，任何客戶端都能用。
  - MCP 的資源訂閱通知：客戶端支援才有。
- **事件種類**：
  - `changeset.state`：送審、核准、退回，附意見。
  - `review.comment`
  - `param.changed`：誰、哪個參數、舊值和新值、哪一層。
  - `source.changed`：監看到來源檔被改，附是否影響某張變更單的 BASE。
  - `job.progress`、`job.done`
  - `lock.changed`
  - `ui.selection`
  - `check.done`
- **資源**（唯讀 URI）：
  - `omed://registry/schema`
  - `omed://catalog/<domain>`
  - `omed://entity/<id>`
  - `omed://param/<id>`
  - `omed://changeset/<id>`、`omed://changeset/<id>/diff`、`omed://changeset/<id>/review`
  - `omed://job/<id>/log`
  - `omed://locks/<name>`

### 4.6 截圖與量測回傳什麼

每張圖回傳的欄位：

```
path        絕對路徑（PNG）
sha256、size、seed、t（秒）、camera（位置、目標、fov）、ground、view
metrics:
  non_empty      非背景像素比例（0 就是全空）
  bbox           特效在畫面上的範圍框
  coverage       佔畫面比例
  luma_mean、luma_peak
  channel_peak   非光源通道最大值（上限 1.8）
  hue            主色相與飽和度
  sharpness      邊緣銳利度（判斷方塊或糊邊）
  vs_base        和基準同時刻相比：變動像素比例、最大差、block／tone／energy
thumb       只有 inline_thumb=true 才附，256 px 以內的縮圖
```

預設不回圖檔內容，只回路徑加數字（比照 omb-mcp 回傳截圖路徑的做法）。縮圖是選用的，讓能看圖的模型快速確認。同一組輸入出兩次，`sha256` 應該相同；不同就在結果裡標 `nondeterministic: true`。

## 5. 介面

### 5.1 版面（沿用試驗的三欄加底列）

```
┌ 收件匣／瀏覽 ┬──────── 預覽 ────────┬ 參數 ┐
│             │  A│B 並排、分割、閃爍、差異  │      │
│             │  時間軸：六個時刻、拖曳      │      │
├─────────────┴──────────────────────┴──────┤
│ 改動清單 │ 證據與檢查 │ 活動紀錄 │ 工作與鎖    │
├───────────────────────────────────────────┤
│ 審核列：核准｜核准並附微調｜退回（必填意見）   │
└───────────────────────────────────────────┘
```

### 5.2 各面板

| 面板 | 顯示 | 可調或可按 |
|---|---|---|
| **收件匣**（左上） | 待審變更單：標題、作者 session、改動筆數、檢查通過幾項、最差分數、等了多久 | 點選開啟；依狀態篩選 |
| **瀏覽**（左下） | 樹：英雄→技能→cue→系統→發射器→材質→貼圖；另有場景、HUD、設定三個根。生成檔有標記。可搜尋 | 點選即預覽現行版 |
| **預覽**（中） | 即時 3D。四種比較模式：並排、中線可拖的分割、按住切換閃爍、差異熱圖。背景灰、黑、受光地板。種子。場景頁可選錄檔與 tick、固定鏡位 | 播放、暫停、單步、重播、拖時間軸、轉鏡頭、縮放 |
| **參數**（右） | 選中實體的全部參數。每列有名稱、值、單位、範圍、tier 徽章（即時、重載、重建、權威）、來源檔與行號。篩選「只看改過的」 | A、B 類有滑桿或數字框、色票、開關、列舉；C 類灰底只讀；D 類上鎖並註明「要走後端流程」；每列有還原鈕 |
| **改動清單**（底，預設頁） | 這張變更單的 ops，依實體分組：舊值→新值、變化百分比、作者（AI 或人）、理由。新增或刪除的發射器、換掉的材質另成一段 | 逐筆「接受、還原、改成…」；點一筆時預覽跳到該實體，參數面板捲到該列 |
| **證據與檢查** | 檢查結果表；改前改後的量測（粒子數、峰值、佔畫面、成本）；六時刻長條圖；三方並排圖；影片；自評分數表 | 重跑檢查；開啟檔案位置；在圖上某一格留言 |
| **活動紀錄** | 所有 session 的操作時間序：誰設了什麼、跑了什麼、結果 | 「跟隨 AI」開關：預覽自動跳到 AI 剛改的實體 |
| **工作與鎖**（狀態列） | 進行中的工作、`live_match` 等鎖的持有者與佇列、服務狀態、目前 fps | 只看，不能釋放鎖 |
| **場景頁** | 打光約 10 欄、陰影樣式 5、後製約 14、畫質約 8、音量 6；固定鏡位縮圖列 | 全部即時可調；「存成調校檔」待 2.5 決定 |
| **HUD 頁** | 用錄檔出的 HUD 圖、元件框線疊圖、重疊與超出畫面清單、樣式值（只讀） | 三個縮放與顯示開關（玩家設定檔） |

### 5.3 怎麼呈現「AI 剛改了什麼」

- 樹上有改動的節點帶圓點和筆數，往上層累加，所以英雄節點看得到底下總共改了幾處。
- 參數列的值旁邊並列舊值，左邊有色條：藍色是 AI 改的，橘色是人的試調，灰色是和基準相同。
- 滑桿軌道上有一個刻痕標示基準值，一眼看出往哪邊動了多少。
- 預覽預設就是「左現行、右新版」同步播放。點改動清單的一筆，時間軸跳到差異最大的時刻（用 `vs_base` 算）。
- AI 還在工作時，活動紀錄即時捲動，被改的參數列閃一下。
- 結構性改動（多一個發射器、換材質）不顯示成一堆參數，而是一句話加展開鈕。
- 退回時必須寫意見，可以掛在某個參數或某張圖的某一格；AI 經 `review_get` 與事件拿到。
- 「核准並附微調」會把人留下的橘色值做成微調單，變更單回到 `changes_requested`。等 AI 套用並經 `writeback_verify` 核對相符後，自動轉成 `approved`，不必再審一次。若 AI 套用時多改了別的，就回到待審。

## 6. 分階段工作包與驗收

每個階段的驗收都寫成腳本可跑、看 exit code 的項目；門檻數字是提案值，待使用者確認。

### P0 可行性（先做，決定架構分支）
- **做**：
  1. 服務最小骨架加 `session_hello`，HTTP 與 stdio 轉接各接通一次。
  2. 跨程序分層子視窗，由服務用 `Studio::draw` 畫一個特效。
  3. 共享記憶體圖片的備援路線。
  4. 測 om-tools 整串在 1.100 能不能編（只編不改）。
  5. 補測下拉選單被子視窗蓋住、沒焦點掉速的原因。
- **驗收**：
  - 兩個 MCP 客戶端同時連，各呼叫 100 次，零錯誤。
  - 預覽在 1920×1080 視窗達 120 fps 以上（試驗同程序是 176）；備援路線量出每格毫秒數。
  - 交出一頁結論：選哪條預覽路線、rmcp 是否可用。

### P1 唯讀服務：特效與材質的讀、看
- **做**：登記表（dfx-lang 與材質解析）、`catalog_search`、`entity_get`、`entity_links`、`param_list`、`param_get`、`shot`、`shot_strip`、`measure`、`compare`、`baseline_score`、`--once`。
- **驗收**：
  - 919 個 `.dfs`、668 個 `.dss`／`.dsi` 全部進登記表；解析失敗清單和 `om-fx materials` 及既有失敗清單一致。
  - 使用者參數筆數和調查的 1,977、`uniform` 和 2,127 相差在 1% 內，差異逐筆有解釋。
  - 同一個 `shot` 請求連出兩次，`sha256` 相同；抽 50 個系統全部成立。
  - `shot_strip` 對同一系統的輸出和 `om-fx batch` 的圖逐像素相同。
  - 128 px 六時刻長條圖 p95 耗時低於 2 秒（提案值）。

### P2 GPUI 檢視器
- **做**：瀏覽樹、參數面板、即時預覽、播放控制、A 類即時調（需要 2.2 的 om-tools 小改動）、B 類在私人副本上重編。
- **驗收**：
  - 樹載入全部實體後，搜尋回應在 100 ms 內。
  - A 類滑桿從拖動到畫面改變不超過 2 格；B 類重編在 500 ms 內（比照 `om-fx view` 的半秒）。
  - 拖滑桿期間預覽維持 120 fps 以上。
  - 介面的每個操作在服務 log 都對得到一筆工具呼叫；自動化測試檢查沒有繞過 MCP 的路徑。
  - live 檔 `git status` 在整個測試前後不變。

### P3 變更單與審核
- **做**：`changeset_*`、`source_sync` 的結構比對、收件匣、改動清單、四種比較模式、審核列、事件、`note_add`、`review_get`。
- **驗收**：
  - 準備 30 筆已知的人工改動（改值、增刪發射器、換材質、只改註解），`source_sync` 抓到 30 筆中該抓的全部，前後值正確，只改註解的不算參數改動。
  - 兩個 session 改同一個來源檔，後 materialize 的那個收到衝突錯誤。
  - 經 MCP 嘗試核准一律被拒；有測試覆蓋。
  - 用一個真實的 `omfre_fx.lua --draft` 試做檔跑完整一輪：AI 送審 → 人退回附意見 → AI 收到事件 → 再送 → 核准。全程零手動複製貼上。

### P4 回寫與交付
- **做**：span 回寫（`.dsi`／`.dss`、手寫 `.dfs`、`profile.json`）、handoff 微調單、`writeback_verify`、`changeset_materialize`、`land_dry_run`、`land`、`commit_plan`、`lock_status`、`job_*`。
- **驗收**：
  - 抽 200 個參數做「寫→重新解析」，200 個都等於新值，其餘參數零變動；文字 diff 只動到字面值那幾個位元組。
  - handoff：給 AI 10 筆微調單，套用後 `writeback_verify` 全部相符。
  - `land_dry_run` 在一個樣本上 exit 0；`land` 在非 `approved` 狀態被拒。
  - 整個階段的測試不拿任何機器鎖（查 `*.history.jsonl` 沒有本服務的紀錄）。

### P5 場景：打光、陰影、後製、畫質、音量
- **前置**：2.5 的調校檔方案經使用者與各擁有者同意。
- **做**：場景頁、錄檔重播預覽、固定鏡位出圖、sidecar 回寫。
- **驗收**：
  - 約 40 個參數全部列出，逐一改值後下一格畫面有變（用 `vs_base` 自動檢查）。`max_texture` 例外，標成重載。
  - 同一錄檔、同一 tick、同一組覆寫值出圖兩次，雜湊相同。
  - 存成調校檔後，用 `om-client -om-replay…` 離屏出的圖和編輯器的圖逐像素相同。

### P6 cue、HUD、呈現資料（只讀加 handoff）
- **做**：`CueLook` 檢視（只顯示有覆寫的欄位，其餘收合）、cue→系統連結檢查、`cue_replay`、`hud_layout` 與 HUD 頁、呈現資料檢視（動畫槽時間標在時間軸上）。
- **驗收**：
  - 約 1,099 筆 cue 全部解析；引用不到系統的清單和 `om-pack refs` 一致。
  - `hud_layout` 對 `automation.rs` 裡的每個標籤都回得出矩形。
  - 對 D 類參數發 100 次 `param_set` 全部被拒，並回報正確流程。
  - `cue_replay` 對同一錄檔的結果和 `replay-cues` 範例一致。

### P7 用量測取代人眼
- **做**：`empty_frame`、`faint`、`sharpness`、自動定裁切框與 reach、`clip`、`record_start`。
- **驗收**：
  - 用已知案例回測：AUDIT 記的 6 個全空抓到 6 個；W11-alice-check 記的 4 張「分數過、目視不對」至少抓到 3 張。
  - 在 README 記載的 1,838 張通過圖上，誤報率低於 2%。
  - 自動裁切框和現有試做檔手寫的 `crop` 重疊率在 0.7 以上（抽 20 個）。

依賴順序是 P0→P1→P2→P3→P4。P5、P6、P7 在 P3 之後可以並行。P3 做完，「看 AI 做了什麼、核准或退回」就能用於特效；P4 做完才有「微調後存回」。

## 7. 風險與未決問題

### 7.1 風險

| 風險 | 影響 | 對策 |
|---|---|---|
| 跨程序分層子視窗沒測過 | 預覽路線要換 | P0 先驗，備援是共享記憶體圖片或同程序連結 |
| `rmcp` 1.5 的 HTTP 伺服器傳輸沒查 | 傳輸要自己包 | P0 驗；工具層和傳輸層分開寫 |
| Gen 特效的真正來源是 Lua 程式，沒辦法原地回寫 | 人的微調要多一輪 AI | 用 handoff 加 `writeback_verify`；`fx_gen` 規格內部結構沒查，查完再評估能不能自動定位 |
| cue 外觀與 HUD 樣式是內嵌的，改了要重編 | 這兩類只能看不能即時調 | 第一版只讀；等 W12 把 cue 外觀搬走時再接 |
| `lua_data` 的呈現欄位進內容雜湊 | 一個小數字就要全部重建 | 標成 D 類，只走 handoff；`changeset_materialize` 列出要重建的對象 |
| 編輯器預覽和遊戲內實際畫面不同（預覽用未打包材質，遊戲用套件） | 人核准的不是玩家看到的 | 出圖可選 `materials: packed`；P5 用逐像素比對驗證 |
| GPUI 沒焦點時掉到 36–46 fps，原因未查 | 人切去別的視窗時預覽變慢 | 證據圖都是離屏產生，不受影響；P0 查原因 |
| 範圍與單位沒有現成資料 | 滑桿刻度不合理 | `ranges.toml` 逐步補；沒寫的用相對刻度 |
| 服務常駐占用 GPU | 影響同機的效能量測 | `performance` 鎖有持有者時，服務暫停即時預覽與出圖，工具回「效能量測中，稍後再試」 |
| 多個 session 同時要出圖 | 排隊變慢 | 單一佇列，回報等待時間；批次出圖仍建議用 `om-fx batch` |
| 各 crate 要開的口分屬不同工作線 | 進度卡在別人 | P1 不需要任何引擎改動；P2 只需 om-tools 一處小改 |

### 7.2 需要使用者決定的事

1. **調校檔**（2.5）：打光、後製、陰影樣式要不要有一份「覆寫 UE 匯出值」的檔？這等於承認這些值之後由 omfre 自己管，不再只跟 UE 匯出走。
2. **誰能核准**：只有人在介面上按才算，還是協調者 session 轉達的同意也算？本提案預設只有介面。
3. **`omfue/DFX`、`omfue/DShader` 的文字檔算不算 live 輸入**（要不要經 `land_to_live`）。
4. **程式碼放哪**：`omfre/crates/om-editor-*` 加 `omfre/editor/`，還是另開子模組？由哪條工作線擁有？
5. **所有權表機器可讀化**：要不要把 COORDINATION.md 的表另存一份資料檔給服務讀。
6. **`land` 要不要放進 MCP**：本提案放了，但限 `approved` 狀態。也可以拿掉，只留 `land_dry_run` 和 manifest，由 AI 自己呼叫 Lua。
7. **驗收門檻數字**（第 6 節的毫秒、比例、誤報率）都是提案值。
8. **要不要寫進 `.mcp.json`**（設定檔變更，需要同意）。

### 7.3 沒查、會影響設計的項目

- `scripts/fx_gen` 規格檔內部的資料結構、`registry.lua`、`fx_family.lua`。這決定 handoff 能不能自動定位到 Lua 行號。
- `sim::Player` 能不能給出可變的 Instance；`om-game` 的場景組裝能不能當函式庫呼叫。
- `data/scenes/main.json` 的實際內容，以及 `post_process_defaults` 有沒有被讀。
- `rmcp` 1.5 在 1.95 下的 HTTP 伺服器功能；om-tools、om-harness、om-presentation 在 1.100 是否編得過。
- vfx-design-method.md 的 7.5、7.6 節逐條規則。「證據與檢查」面板該有哪些固定欄位，要照這兩節補。
- UE MCP 外掛的工具清單；`omb-mcp` 本 session 連線失敗的原因。
- ALICE 語料（數千個 `.dss`／`.dsi`）要不要進登記表。本提案第一版不納入。

## 相關路徑

- 既有：
  - `D:\omoba\omfre\docs\status\GPUI-trial.md`
  - `D:\omoba\omfre\experiments\gpui-trial\kit\src\editor.rs`
  - `D:\omoba\omfre\crates\om-tools\src\{studio,shot,compare,sim}.rs`
  - `D:\omoba\omfre\crates\dfx-runtime\src\sim.rs`
  - `D:\omoba\omfre\crates\om-render\src\material\{parse,library}.rs`
  - `D:\omoba\omfre\crates\om-world\src\lighting.rs`
  - `D:\omoba\omfre\crates\om-vk\src\{post,quality}.rs`
  - `D:\omoba\omb-mcp\src\main.rs`
  - `D:\omoba\scripts\{omfre_fx,land_to_live,machine_lock,ue_mcp_endpoint}.lua`
  - `D:\omoba\omfre\docs\COORDINATION.md`
  - `D:\omoba\docs\character_pipeline\vfx-design-method.md`
- 提案新增（尚未建立）：
  - `D:\omoba\omfre\crates\om-editor-core\`
  - `D:\omoba\omfre\crates\om-editord\`
  - `D:\omoba\omfre\editor\`
  - `D:\omoba\scripts\omfre_editor.lua`
  - 執行期資料 `D:\omoba\omfre\target\editor\`