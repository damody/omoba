# omfre 編輯器計畫提案：MCP 為本體，GPUI 是檢視器

本提案只根據三份唯讀調查寫成，沒有另外讀程式、建置或執行。凡是調查沒查到的，都標成「假設」並排進第 0 階段驗證。

暫定名稱：服務叫 `omed`（om editor daemon），介面叫 `omed-ui`。

---

## 1. 目標與不做的事

### 目標
1. **一個沒有畫面也能跑的編輯服務**。AI 能透過 MCP（模型上下文協定，AI 呼叫工具的標準介面）做完整個循環：查參數、改參數、出圖、量數字、跑檢查、產生交付清單。
2. **一份參數登記表**。特效、材質、觸發（cue）、打光、陰影、後處理、音量、HUD 樣式、玩家設定、內容呈現資料，都用同一種格式描述。MCP 與介面讀同一份表。
3. **GPUI 介面只是這份狀態的檢視器**。人在介面上拉滑桿，走的是和 AI 相同的 MCP 工具，留下相同的紀錄。
4. **把目前靠人眼的檢查換成數字**：全空、太淡、少一層、方塊糊邊、裁切框。
5. **不違反既有規則**：`land_to_live`、機器鎖、檔案所有權、內容雜湊、Lua 工作流。

### 明確不做
- 不做創作工具：沒有節點圖、曲線繪製、時間軸剪輯、場景擺放、HUD 拖拉排版。曲線只顯示與改鍵值數字。
- 不直接寫 live 輸入（`scripts/lua_data`、omfue 原始碼等），只產生 `land_to_live` 的清單。
- 不取得、釋放或刪除任何機器鎖，只查詢。
- 不代為 commit、push、改 gitlink、刪檔、呼叫 Grok。只回報「該提交哪些路徑」。
- 不改權威數值（傷害、冷卻、技能行為）。這些只顯示，標成唯讀。
- 不重寫 Lua 流程（打包、錄影、land、驗收）。服務只啟動現成腳本並回報結果。
- 不載入 `base_content.dll`，不啟動後端或 client runtime。
- 不取代 `omb-mcp`。對局狀態查詢繼續用它。
- 不碰 omfx。

---

## 2. 架構

### 2.1 兩個程序

| 程序 | Rust 版本 | 位置 | 做什麼 |
|---|---|---|---|
| `omed`（服務，本體） | 1.95.0，跟 omfre 本體相同 | omfre 主 workspace 的新 crate | 參數登記表、改動紀錄、預覽繪製、截圖量測、檢查、工作排程、MCP 伺服器 |
| `omed-ui`（介面） | 1.100.0 | 獨立 workspace `omfre/editor-ui/`，沿用 `experiments/gpui-trial/kit` 的外殼 | 連到 `omed` 顯示狀態、送出調參。不連結任何引擎 crate |

理由：
- GPUI-trial 的結論是 GPUI 要獨立 workspace 加 Rust 1.100。om-tools、om-harness、om-presentation 在 1.100 能不能編「沒查」。把引擎相依全放在 1.95 的服務，就不必驗證這件事。
- AI 只需要 `omed`。介面沒開、壞掉或還沒做完，都不影響 AI 工作。
- 服務放在主 workspace，引擎 crate 改了介面會立刻編不過，不會悄悄脫節。

替代方案（不建議）：整個編輯器做成單一 1.100 程序。好處是預覽不必跨程序；代價是全部引擎 crate 要在兩個工具鏈各編一次，且 1.100 相容性未驗證。

### 2.2 crate 切分

主 workspace（1.95）新增三個：

- **`om-tweak`**（很小，無相依）：執行期可覆寫常數的登記機制。提供 `tweak!("om-cue/trail_width_cm", 500.0, 範圍, 單位)`。功能開關關閉時展開成一般常數，遊戲正式版零成本；開啟時變成可查可改的全域表，並記下 `file!()`、`line!()`。
- **`om-editor-core`**（函式庫，不含 MCP）：參數登記表、各領域的提供者（provider）、交易與紀錄、文字回寫器、預覽階段、量測、工作排程。可單獨寫測試。
- **`om-editor`**（執行檔 `omed`）：MCP 伺服器、命令列 `--once`、實例登記檔。

獨立 workspace（1.100）：

- **`omed-ui`**：GPUI 面板。相依只有 `gpui-kit =1.1.0`、MCP 用戶端、JSON。
- **`omed-proto`**（放在 `omfre/editor-ui/proto/`，純 serde 型別，兩邊都用 path 相依引用）：參數描述、事件、工具輸入輸出的型別。假設：純 serde 的 crate 在 1.95 與 1.100 都能編。

### 2.3 和現有 crate 的關係

| 現有 | 編輯器怎麼用 | 需要對方改什麼 |
|---|---|---|
| `dfx-lang` | 解析 `.dfs` 成結構樹，取每個值的檔案位置供回寫 | 假設解析結果帶位置（span）；沒帶就要 W3 補 |
| `dfx-runtime` | `Instance::set/get` 即時改使用者參數；`compile_for_inspection` 取粒子屬性 | 無 |
| `om-tools` | `Studio`（載入、`draw`、`capture`）、`shot`（鏡位計畫、六時刻）、`compare`（評分、少一層多一層、並排圖）、`sim::Player` | (a) `Player` 要有可變的 `Instance` 入口（調查「沒查」）；(b) `Effect.user` 目前只套 Position，要套全部型別；(c) `batch`、`dump` 的本體從 `main.rs` 搬進函式庫 |
| `om-render` | `Materials::duplicate/set_param/set_texture/reload_file`；`ShadowStyle` | 「材質函式改了連同用它的材質重載」目前沒做，要 W2 補或編輯器自己記相依重載 |
| `om-vk` | `Quality`、`PostSettings`、離屏與 swapchain | 無 |
| `om-world` | `World::lighting` 公開欄位、`Lighting::from_scene` | 119 個常數要逐步換成 `tweak!` |
| `om-ui` | `ui.laid()` 查版面、`render::Headless` 出圖 | `style.rs` 的數值換成 `tweak!` |
| `om-cue`、`om-content` | `CueCatalog`、`CueBindings`、`PresentationTables` 唯讀顯示；`Cues::set_ability_vfx` 換表 | cue 外觀要一個執行期覆寫口（目前內嵌，改了要重編） |
| `om-presentation`、`om-harness` | `Client::replay` 加 `Manual` 時鐘重播 `.omrec`；`markers`、`compare` | 無 |
| `om-game` | 場景預覽重用它的畫面繪製（`scene_cost` 範例已這樣做） | 假設 om-game 有可被函式庫呼叫的繪製入口；沒有就先開子程序 `om-client -om-replay… -om-offscreen` |
| `om-assets` | 讀 `.omp` 套件 | `om-pack preview` 的軟體算圖在 bin 裡，要搬進函式庫才能直接呼叫 |
| Lua 腳本 | 以子程序啟動，不重寫 | 無 |

### 2.4 3D 預覽怎麼放

繪製永遠在 `omed`，因為只有它連結 om-vk。三種輸出：

1. **離屏**（AI 用，預設）：`Studio::capture` 讀回，存 PNG。不需要視窗。
2. **嵌進介面**（人用）：`omed-ui` 把預覽區的視窗代碼與矩形交給 `omed`（工具 `view_attach`），`omed` 建一個分層子視窗（`WS_EX_LAYERED`）掛在那個位置，用 `Studio::draw` 畫進自己的 swapchain。這是 GPUI-trial 實測 176 fps 的做法，差別是跨程序。**假設：Windows 允許跨程序父子視窗且效能相近，第 0 階段驗證。**
3. **備援**：若跨程序子視窗不可行，`omed` 每幀讀回後經共享記憶體交給介面當圖片顯示（GPUI-trial 量到讀回每幀約 1.45 ms，另加一次複製）。

已知限制沿用試驗結論：子視窗永遠蓋在 GPUI 上面，所以下拉選單、提示框不可以伸進預覽區。版面設計上預覽區四周不放會展開的元件。GPUI 視窗失焦掉到 36–46 fps 的問題只影響面板，不影響預覽子視窗（假設，未測）。

### 2.5 預覽階段（stage）

`omed` 內有四種預覽來源，都不啟動後端，因此不在 `live_match` 範圍：

| 階段 | 內容 | 後端 |
|---|---|---|
| `fx` | 單一特效循環播放或定格 | `Studio` + `sim::Player` |
| `scene` | 重播一段 `.omrec`，可停在任一時間 | `om-presentation` 的 `Manual` 時鐘 + om-game 繪製 |
| `hud` | HUD 版面出圖與查詢 | `om-ui` 的 `Headless` 與 `laid()` |
| `model` | 模型與動畫姿勢 | `om-pack preview`（軟體算圖） |

---

## 3. 資料模型

### 3.1 參數描述（一筆的欄位）

```
path        唯一路徑，例：fx/NS_gen_date_q/user/Tint
            mat/MI_gen_date_q_core/uniform/Emissive
            cue/date.q.impact/fx_size_cm
            world/lighting/sun_color、render/post/exposure
            render/shadow/soft_radius、audio/volumes/master
            tweak/om-cue/trail_width_cm、hud/style/bar_height
            profile/camera/zoom_max
            content/unit/date/anim/attack_1/impact_seconds
type        float | int | bool | color | vec2/3/4 | enum | string
            | asset_ref | curve | expr（行內 HLSL，只當文字）
value       目前值（含這個 session 未存的覆寫）
source_value 來源檔上的值
default     程式或母材質的預設
range       min、max、step、是否硬限制（例：非光源顏色通道上限 1.8）
unit        cm、秒、度、倍率、線性色
options     enum 的可選值
tier        A 即時 | B 改文字後重載 | C 需要 tweak 口或重編 | D 權威
authority   true 表示進內容雜湊或影響模擬（lua_data、script 行為）
origin      file、line、col 範圍；generated_by（例 scripts/fx_gen/effects_date.lua 的哪個鍵）
write_target 存檔時實際改哪個檔；null 表示只能在預覽調
owner       工作線（W2、W3…），來自機器可讀的所有權表
rev         版本號，每次變更加一
last_change 誰、何時、哪筆交易
doc、tags   說明與搜尋用標籤（英雄、cue、系統）
```

### 3.2 各領域的提供者與預估筆數（依調查的數量級）

| 提供者 | 筆數 | tier | 回寫目標 |
|---|---|---|---|
| 特效使用者參數 | 約 1,977 | A | `.dfs` 的 `Properties`；Gen 檔則回寫 fx_gen 規格 |
| 特效模組輸入、Settings、渲染器、曲線 | 數萬（按需展開，不全載） | B | 同上 |
| 材質 uniform 與旗標 | 約 2,127 | 數值 A、旗標 B | `.dss`／`.dsi` |
| cue 外觀 | 約 1,099 筆 × 至多 55 欄 | C（要覆寫口） | 假設回寫 `scripts/fx_gen/registry.lua`，再由 `fx_family.lua --ini` 產生 ini；registry 結構「沒查」 |
| 打光、陰影、後處理、畫質 | 約 40 | A | 目前沒有檔案來源，見 3.4 |
| 音量 | 6 | A | `profile.json` |
| 玩家設定 | 約 60 | A | `profile.json` |
| 程式常數（tweak） | 約 365 | C | Rust 原始碼的字面值，只產生修補檔 |
| HUD 樣式 | 約 47 | C | `style.rs`，同上 |
| 內容呈現（單位 378、動畫槽 3,682、掛件 96、技能 907） | 數萬 | D | `scripts/lua_data`，只經 `land_to_live` |
| 數值規則 | — | D，唯讀 | 不提供修改 |

### 3.3 三層值與交易

每個參數有三層：**來源**（磁碟上的檔）→ **工作區覆寫**（每個 session 一份，在記憶體與紀錄檔）→ **預覽**（實際畫出來的）。

- **交易**：`tx_begin` → 多次 `param_set` → `tx_commit`。提交時全部套用到預覽；任何一筆失敗（型別錯、超出硬限制、重新編譯失敗）就全部退回。沒開交易的單筆 `param_set` 視為一筆自動交易。
- **紀錄**：`omfre/target/editor/sessions/<session>/journal.jsonl`，每行一筆：交易代號、時間、操作者（哪個 AI session 或「人」）、路徑、舊值、新值、理由文字（AI 可填）、之後第一張截圖的路徑。
- **復原**：每個 session 自己的復原堆疊，`tx_undo`／`tx_redo`。服務重啟後從紀錄檔還原。
- **樂觀鎖**：`param_set` 可帶 `expect_rev`；值已被別人改過就拒絕並回傳現值。

### 3.4 回寫到文字檔

存檔（`change_save`）一律寫到 session 的工作資料夾 `omfre/target/editor/sessions/<session>/files/…`，不寫原位置。各種回寫器：

| 目標 | 做法 |
|---|---|
| 手寫的 `.dfs`（13 個） | 用解析器給的位置，只替換那個值的字元範圍，其餘位元組不動 |
| 生成的 `.dfs`（906 個） | **不寫生成檔**。需要 `fx_gen.lua` 多輸出一份「來源對照」（每個生成值來自哪個規格檔、哪一行、哪個鍵）。有對照的值就改 Lua 規格；沒對照的標成「只能預覽」，匯出成一份調整建議，由 AI 自己改規格。`fx_gen` 內部結構「沒查」，這是最大的未知 |
| `.dss`／`.dsi` | 替換 `uniform float X = 值;` 那一行的值 |
| 試做檔（`--draft`） | 直接改試做 Lua；系統名維持 `NS_draft_` 隔離 |
| 打光、陰影、後處理 | 新增一份 `data/scenes/main.tuning.json`（覆蓋在 UE 匯出的場景描述之上）。**假設：W6／W7 同意遊戲啟動時讀這份檔。**未同意前只能匯出成數值表 |
| `profile.json` | 寫暫存檔再換上，同遊戲做法 |
| tweak 常數、HUD 樣式 | 產生 Rust 原始碼的修補檔（diff），交給擁有者，不自動套用 |
| `lua_data` | 產生影子檔與 `{source, live, base}` 清單，交 `land_to_live` |

存檔後一律**讀回驗證**：重新解析寫出的檔，確認登記表的值等於預覽中的值，且除目標位置外位元組相同，才回報成功。

---

## 4. MCP 介面

### 4.1 傳輸與實例

- **主傳輸：本機 HTTP**（127.0.0.1，隨機埠）。多個 AI session 與介面要共用同一份狀態，stdio 一對一做不到。假設：`rmcp` 1.5 有可串流 HTTP 的伺服器功能；沒有就自己用 JSON-RPC 實作（`scripts/ue_mcp.lua` 已示範用戶端做法）。
- **stdio 轉接**：`omed mcp --stdio` 是一個薄轉接程式，找到執行中的服務就轉送，找不到就啟動一個。寫進 `.mcp.json` 的是這個。
- **命令列**：`omed --once <工具名> '<JSON>'`，給 Lua 腳本用，結束碼 0 通過、1 不通過、2 用法錯誤（同 `om-fx`）。
- **實例登記**：`omfre/target/editor/instances/<pid>.json` 記埠、權杖、repo 根目錄、程序啟動時間。用戶端比照 `ue_mcp_endpoint.lua`：必須找到「這個 repo、而且程序真的還在」的唯一一個；零個就啟動，多個就拒絕。不退回預設埠。
- **權杖**：隨機產生，只寫在登記檔，請求用標頭帶；不進命令列參數與紀錄。
- **回傳格式**：結構化 JSON 加一段 TOON 文字（沿用 `omb-mcp` 的省字格式）。工具說明寫中文。

### 4.2 多個 AI session 同時連

1. 連上後先 `session_open`，給名稱與工作線。服務回 session 代號、工作資料夾、專屬的預覽階段。沒開 session 只能用讀取類工具。
2. 每個 session 有自己的工作區覆寫、復原堆疊、離屏預覽。A 調的值 B 看不到，除非 B 明確 `session_follow` A。
3. 同時存在的 GPU 預覽階段上限假設為 4 個；超過就排隊並回報誰在用。
4. 存檔時記錄每個檔開始編輯時的內容雜湊（BASE）。存檔或產生清單時來源已被別人改過就拒絕，回傳差異，由 AI 決定重做。語意和 `land_to_live` 相同。
5. `param_set` 前比對所有權：`owner` 不是這個 session 的工作線時，預覽層照樣可調，但 `change_save` 只產生修補檔，並回報該找誰。**需要協調者把 `COORDINATION.md` 的所有權表另存一份機器可讀版。**
6. 人在介面上可以「按住」一個參數（`param_hold`）。按住期間 AI 改它會被拒絕並說明原因。
7. 批次進行中的保護：`job_start` 的出圖或錄影工作會登記它用到的來源檔；工作結束前，對這些檔的 `change_save` 拒絕。對應記憶檔「批次跑著時不改原始碼」。

### 4.3 和 land_to_live、機器鎖的關係

- 服務**從不**取得 `live_match`、`performance`、`fx_record`、建置鎖。預覽是檢視器與重播性質，不在鎖的範圍。
- 需要實機的動作（錄影、效能量測、打包）由 `job_start` 啟動現成 Lua 腳本，鎖由腳本自己拿。服務不在外層再包一次（曾有巢狀自鎖死 22 分鐘的事故）。
- 這類工作可能排隊數小時，一律回傳工作代號，不阻塞。
- `lock_status` 只讀 `owner.json`、佇列、歷史檔。
- live 輸入的改動只產生清單，`deliver_land` 預設帶 `--dry-run`；真正放回要呼叫端明確指定，而且仍是 `land_to_live.lua` 在做。依記憶檔規則，是否改由交給負責 land 的 session 處理，由使用者決定（見第 7 節）。

### 4.4 截圖與量測回傳給 AI 什麼

每次出圖回傳：

```
path            PNG 絕對路徑
sha256          圖檔雜湊
thumbnail       可選，inline=true 時附一張最長邊 512 的縮圖（MCP 圖片內容）
size、seed、time_seconds、camera（鏡位計畫）、ground（灰底、黑底、地板）
state_rev       出圖當下的參數版本，可對回紀錄
metrics:
  empty         是否等同空畫面（和同鏡位空場景的差異低於門檻）
  coverage      特效佔畫面比例
  bbox          特效所在矩形（自動裁切框用）
  luma_peak、luma_mean
  channel_max   各通道最大值；non_light_over_cap（是否超過 1.8）
  hue_hist      主色相分布（前三名）
  energy        每格每色總量（抓「太淡」）
  edge_sharpness 邊緣銳利度（抓方塊與糊邊；門檻待校正）
  layers        依分層檢查得到的層數
  particles     每個發射器的存活數、屬性最小／平均／最大
  cost          CPU 每 tick 毫秒、GPU 毫秒（有量才給）
warnings        例：「畫面全空」「energy 低於基準 0.75」
```

預設不附縮圖以省字數；AI 要看圖就讀路徑或開 `inline`。

### 4.5 工具清單

副作用欄：「無」＝純查詢；「預覽」＝只改這個 session 的記憶體狀態；「工作區」＝寫 `target/editor/sessions/<session>/`；「子程序」＝啟動 Lua 或其他執行檔。**沒有任何工具直接寫 live 或版控。**

**連線與工作（8 個）**

| 名稱 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `session_open` | name、line | session 代號、工作資料夾 | 工作區 |
| `session_list` | — | 各 session、未存變更數、預覽階段 | 無 |
| `session_follow` | session | 之後的讀取改看對方的覆寫 | 預覽 |
| `session_close` | discard? | 未存變更摘要 | 預覽 |
| `job_start` | kind、args | job 代號 | 子程序 |
| `job_status` | job | 狀態、進度、輸出尾段、結束碼、產物路徑 | 無 |
| `job_list` | — | 進行中與最近的工作 | 無 |
| `job_cancel` | job | 是否已停、子程序是否都結束 | 子程序 |

`job_start` 的 kind 是白名單：`fx_pipeline`（`omfre_fx.lua`）、`pack`、`record_spotlight`、`accept_perf`、`fx_batch`、`land_dry_run`、`check_live`。`job_cancel` 會確認子程序真的結束才回報（記憶檔有停不乾淨的教訓）。

**讀（11 個，全部無副作用）**

| 名稱 | 輸入 | 輸出 |
|---|---|---|
| `catalog_search` | 文字、kind（hero、cue、system、material、texture、unit、ability）、上限 | 符合項目與路徑 |
| `catalog_links` | 任一項目 | 互查鏈：英雄 → 技能 → cue → 特效系統 → 發射器 → 材質 → 貼圖，反向亦可 |
| `param_list` | 路徑前綴、tier、tags、只列已改、分頁 | 參數描述（精簡欄位） |
| `param_get` | 路徑（可多個） | 完整描述 |
| `param_schema` | 提供者名稱 | 該領域的欄位、型別、範圍 |
| `fx_tree` | 系統名 | 結構樹：系統 → 發射器 → 模組 → 輸入，含每個值的檔案位置 |
| `material_info` | 材質名 | 母材質鏈、uniform、旗標、貼圖、載入錯誤 |
| `hud_query` | 標籤或全部、畫面尺寸、錄檔時間點 | 矩形、文字、可見性、重疊與超出畫面清單 |
| `content_get` | 單位、技能或狀態代號 | 呈現資料（唯讀），標示來源 Lua 檔 |
| `lock_status` | 鎖名稱 | 持有者、佇列最前面、最近歷史 |
| `run_status` | — | 轉呼叫 `omb-mcp` 的同名查詢（不重做） |

**改（12 個）**

| 名稱 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `tx_begin` | 說明文字 | 交易代號 | 預覽 |
| `param_set` | 路徑、值、expect_rev?、理由? | 舊值、新值、rev、是否需要重新編譯特效、耗時 | 預覽 |
| `param_set_many` | [{路徑、值}] | 同上（一起成功或一起失敗） | 預覽 |
| `param_reset` | 路徑或前綴 | 回到來源值的清單 | 預覽 |
| `tx_commit` | 交易 | 套用結果、失敗原因 | 預覽 |
| `tx_abort` | 交易 | — | 預覽 |
| `tx_undo`／`tx_redo` | 步數 | 被復原的變更 | 預覽 |
| `param_hold` | 路徑、on/off | — | 預覽（只給介面用） |
| `change_list` | session? | 和來源相比改了什麼：路徑、舊、新、tier、回寫目標 | 無 |
| `change_diff` | — | 每個目標檔的文字差異（不寫檔） | 無 |
| `change_save` | 路徑篩選? | 寫出的工作區檔案、BASE 雜湊、讀回驗證結果、無法回寫的清單與原因 | 工作區 |
| `draft_create` | 來源系統名 | 試做檔路徑（`NS_draft_` 命名） | 工作區 |

`param_set` 對 tier D 一律拒絕，回傳「這是權威資料，來源在哪個 Lua 檔，要走 `land_to_live`」。D 類中純呈現的欄位（例如動畫出手秒數）是否允許「只在預覽覆寫」，留到第 6 階段再決定。

**看（10 個）**

| 名稱 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `stage_set` | 種類（fx、scene、hud、model）、目標（系統名、錄檔、模型） | 階段狀態、載入錯誤 | 預覽 |
| `stage_time` | 播放、暫停、跳到秒數、單步、種子 | 目前時間 | 預覽 |
| `stage_camera` | 鏡位計畫或角度距離、背景 | 鏡位 | 預覽 |
| `shot` | 時刻、尺寸、背景、inline? | 4.4 的回傳 | 工作區（存圖） |
| `shot_strip` | 六時刻或自訂時刻表 | 橫排圖與每格量測 | 工作區 |
| `shot_compare` | 兩個來源（來源值、目前值、某筆交易之前、基準照片、參考圖）、裁切方式（自動或指定） | 並排圖路徑、逐項量測差、`compare::score` 的 block、tone、energy | 工作區 |
| `measure` | 項目（粒子、亮度、覆蓋、成本）、秒數 | 數字，不出圖 | 無 |
| `scene_shot` | 錄檔、時間、鏡位、畫質 | 整個遊戲畫面的圖與量測 | 工作區 |
| `model_shot` | 模型、片段、時間、角度 | 圖路徑 | 工作區 |
| `view_attach` | 視窗代碼、矩形 | 是否成功、實際 fps | 預覽（只給介面用） |

**驗（8 個）**

| 名稱 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `check_fx_baseline` | 系統名（可多個） | 每個系統的判定與原因（block、tone、energy、少一層、多一層、全空） | 工作區 |
| `check_fx_rules` | 系統名或英雄 | HDR 上限 1.8、五類分層數、重疊檢查、`fx_gen --check`、`fx_family --check` 的結構化結果 | 子程序 |
| `check_materials` | 套件? | 載入失敗與缺貼圖 | 無 |
| `check_refs` | — | 內容引用的資產是否都在套件（`om-pack refs`） | 子程序 |
| `check_hud` | 畫面尺寸表 | 重疊、超出畫面、文字截斷 | 無 |
| `check_cue_replay` | 錄檔 | cue 有沒有播、和 omfue 紀錄的標記差異 | 無 |
| `check_live` | ubt? | `check_live_consistent.lua` 的結果（以工作啟動） | 子程序 |
| `check_all` | 範圍 | 以上全部的彙總、整體通過與否 | 子程序 |

**交（6 個）**

| 名稱 | 輸入 | 輸出 | 副作用 |
|---|---|---|---|
| `deliver_plan` | — | 這批變更各走哪條路：直接改的檔、要 land 的檔、要交給別人的修補檔、要重新打包嗎、內容雜湊會不會變、要不要加 `SCRIPT_BEHAVIOR_VERSION`（純外觀不用） | 無 |
| `deliver_manifest` | — | `land_to_live` 用的清單檔路徑（source、live、base） | 工作區 |
| `deliver_land` | manifest、dry_run（預設 true） | job 代號 | 子程序 |
| `deliver_patches` | owner? | 給各擁有者的修補檔路徑 | 工作區 |
| `deliver_acceptance` | 英雄或系統 | 方法論第 7 節的材料包：三方並排、1:1 裁切、量測表、自評分數的空白表 | 工作區 |
| `deliver_commit_paths` | — | 建議提交的路徑清單與建議訊息（不執行 git） | 無 |

合計 55 個工具。

### 4.6 事件訂閱

HTTP 的事件串流（SSE，伺服器推送事件）。stdio 轉接則用 MCP 的通知。另提供 `events_poll(since)` 給不支援推送的用戶端。

| 事件 | 內容 |
|---|---|
| `param_changed` | session、操作者、路徑、舊值、新值、rev、交易 |
| `tx_committed`／`tx_aborted`／`tx_undone` | 交易摘要 |
| `source_changed` | 磁碟上的來源檔被外部改了（別的 session、git），哪些參數受影響 |
| `stage_changed` | 階段、目標、時間、載入錯誤 |
| `shot_taken` | 路徑、量測摘要 |
| `check_finished` | 判定 |
| `job_progress`／`job_finished` | 進度、結束碼 |
| `lock_changed` | 鎖的持有者變了 |
| `session_opened`／`session_closed` | — |

### 4.7 資源（MCP resources，可用網址讀取的唯讀資料）

- `omed://params/<路徑前綴>`：參數表
- `omed://fx/<系統>`：結構樹
- `omed://journal/<session>`：變更紀錄
- `omed://shots/<session>/latest`：最近的截圖清單
- `omed://checks/latest`：最近一次檢查結果
- `omed://catalog/heroes`、`cues`、`materials`：目錄
- `omed://tools`：工具目錄。由程式產生，比照 `generate_ue_mcp_catalog.lua`，不手寫

---

## 5. 介面（omed-ui）

介面沒有自己的狀態，啟動時讀全部、之後靠事件更新。每個操作都是一次 MCP 呼叫，操作者記為「人」。

| 面板 | 顯示 | 可調 |
|---|---|---|
| **目錄樹**（左） | 英雄 → 技能 → cue → 特效系統 → 發射器；另有材質、場景、HUD、設定分頁。有未存變更的節點加標記與數量 | 搜尋、篩選「只看改過的」「只看某個 session 改的」 |
| **預覽**（中） | 3D 子視窗；時間列（播放、暫停、單步、六個時刻的刻度）；背景切換；量測小字（粒子數、覆蓋、最亮值、毫秒） | 鏡位、時間、種子、背景 |
| **參數**（右） | 選中節點的參數表：名稱、控制元件（滑桿、數字框、色塊、開關、下拉）、單位、來源值。tier 用文字標籤：「即時」「重載」「需重編」「權威」。權威與無回寫目標的列是灰的，滑鼠移上去顯示原因與該走的流程 | 值；重設回來源；按住不讓 AI 改 |
| **變更紀錄**（下，可收合） | 時間軸：每筆交易一列，操作者色塊、說明、改了幾個參數、之後的截圖縮圖。展開看逐項「舊 → 新」 | 單筆復原；點一筆把預覽切到「那筆之前／之後」 |
| **比對** | 來源值與目前值並排或上下切換；差異量測表；三方並排（舊、新、參考） | 選比對對象、裁切框（預設自動） |
| **檢查** | 最近一次各項檢查的通過與否、原因、相關圖 | 重跑 |
| **工作與鎖** | 進行中的工作、進度、輸出尾段；三把機器鎖與建置鎖的持有者與佇列（唯讀） | 取消自己的工作 |
| **Session 列**（頂） | 目前連線的 AI session、各自未存變更數、正在看哪個階段 | 選擇跟隨哪個 session |

**怎麼呈現「AI 剛改了什麼」**：
1. 被改的參數列閃一下並留下該 session 的色條，色條在 30 秒內淡出；旁邊小字顯示「舊值 → 新值」。
2. 參數不在目前畫面時，目錄樹上對應節點冒出數字；頂列顯示「W4 剛改了 3 個參數」，點了跳過去。
3. 跟隨模式：選定一個 AI session 後，預覽與參數面板自動跟著它切換目標。
4. 按住某個鍵時預覽暫時顯示來源值，放開回到目前值。
5. 每筆交易若 AI 有填理由，顯示在時間軸上。
6. 人不同意時，單筆復原並按住該參數；AI 下次改會收到拒絕與原因。

---

## 6. 分階段工作包與驗收

每階段結束都要能用 `omed --once` 從命令列重現驗收，不依賴介面。

### 第 0 階段：驗證假設（短，只做試驗，不寫正式碼）
1. `rmcp` 1.5 的 HTTP 伺服器在 1.95 可用；一個 stdio 轉接加兩個同時連線的用戶端都能呼叫同一個工具。
2. 跨程序分層子視窗：1.95 的程序把 swapchain 畫進 1.100 GPUI 視窗的預覽區。
3. `sim::Player` 能不能取得可變的 `Instance`；不能的話需要 om-tools 改幾行。
4. `dfx-lang` 解析結果有沒有每個值的檔案位置。
5. `fx_gen` 能不能輸出「生成值 → 規格檔位置」對照；讀 `fx_gen.lua`、`lib.lua`、`registry.lua` 的結構。
6. om-game 的畫面繪製能不能被函式庫呼叫。
7. `omfue/DFX`、`omfue/DShader` 算不算要經 `land_to_live` 的 live 輸入（問協調者）。

驗收：每項有「可行／不可行＋替代做法」的書面結論；第 2 項量到 fps 與輸入延遲；寫進 `docs/status/`。

### 第 1 階段：唯讀服務加特效出圖
內容：`om-editor-core` 與 `omed`；特效、材質、打光、後處理、陰影、音量、設定檔的提供者；讀取類 11 個工具、`stage_set`、`shot`、`shot_strip`、`measure`、`session_*`；實例登記；`--once`。

驗收：
- `param_list` 回傳的特效使用者參數數量與 grep 統計相差不超過 1%（約 1,977）；材質 uniform 同理（約 2,127）。
- 抽 50 個參數，`origin` 的檔案與行號逐一核對全對。
- `shot_strip` 對 20 個特效的輸出與 `om-fx batch` 同種子逐位元組相同。
- 6 個已知全空的案例（AUDIT-2026-12-23 提到的那類）`empty` 全部為真；隨機 100 個正常特效 `empty` 全部為假。
- 服務常駐後單張 256×256 截圖從呼叫到回傳低於 300 毫秒（門檻為假設，待實測調整）。
- 兩個用戶端同時連線各出 50 張圖，沒有互相影響（各自的種子與結果可重現）。

### 第 2 階段：即時調參、交易、紀錄、存檔
內容：改動類 12 個工具；tier A 與 B；`.dfs`（手寫）、`.dss`、`.dsi`、試做檔的回寫器；讀回驗證；`shot_compare`；事件串流。

驗收：
- `param_set` 改使用者參數後下一張圖的像素確實變了，且 `Instance::get` 讀回等於設定值；100 個隨機參數全過。
- 回寫往返測試：對全部手寫 `.dfs` 與 505 個 `.dsi`，每檔隨機改一個值再存檔，除該值的字元範圍外位元組完全相同；改回原值後整檔相同。
- 交易中故意放一筆超出硬限制的值，整筆退回，預覽與改之前的圖逐位元組相同。
- 服務強制結束再啟動，復原堆疊與未存變更完整還原。
- 兩個 session 改同一個檔：後存的那個被拒絕並拿到差異。
- 對生成的 `.dfs` 呼叫 `change_save`：有來源對照的寫到 Lua 規格且 `fx_gen --check` 通過；沒有對照的出現在「無法回寫」清單。沒有任何生成檔被改。

### 第 3 階段：GPUI 介面
內容：`omed-ui` 八個面板；預覽子視窗；變更呈現。

驗收：
- 介面啟動時連結的引擎 crate 數為 0（`cargo tree` 檢查）。
- 載入全部約 4,000 個 A 類參數的清單，捲動不低於 60 fps。
- 預覽子視窗不低於 120 fps（對齊專案的 120 fps 標準；試驗值 176）。
- AI 經 MCP 改一個值，到介面上該列亮起的時間低於 100 毫秒。
- 介面上拉滑桿產生的紀錄，格式與 AI 呼叫的完全相同（只有操作者欄不同）。
- 關掉介面，AI 進行中的交易與工作不受影響。

### 第 4 階段：引擎的覆寫口、場景與 HUD 預覽
內容：`om-tweak`；請各擁有者把常數換成 `tweak!`（先做 om-cue 49 個與 `style.rs` 47 個，其餘逐步）；cue 外觀的執行期覆寫口；`scene` 與 `hud` 階段；`scene_shot`、`hud_query`、`check_hud`；打光的 `main.tuning.json`。

驗收：
- 關閉 tweak 功能開關時，遊戲執行檔與換之前的效能量測差異在雜訊內（用 `omfre_accept_perf.lua` 的四項數字比）。
- 同一段錄檔同一時間點 `scene_shot` 兩次，圖逐位元組相同。
- 改 `world/lighting/sun_color` 後存檔、重開，遊戲端讀到相同的值（比對截圖）。
- `hud_query` 在 3 種解析度下回傳的矩形與 `--example hud` 出圖的位置一致；故意把一個元件加寬到重疊，`check_hud` 抓到。
- tweak 參數登記數量與 `tweak!` 呼叫次數相等。

### 第 5 階段：檢查與交付
內容：驗證類 8 個、交付類 6 個、`job_*`；`lock_status`；自動裁切框；邊緣銳利度門檻校正。

驗收：
- `check_fx_baseline` 對全部語料的判定與 `om-fx batch --baseline` 的 `scores.tsv` 一致。
- W11-alice-check 列的「分數通過、目視不對」4 張，新量測（energy、layers）至少抓到 3 張；同時對已通過的樣本誤報率低於 2%。
- 自動裁切框對 30 個已有手寫 `crop` 的試做案例，框住特效的比例不低於手寫的。
- `deliver_manifest` 產生的清單 `land_to_live --dry-run` 能接受；故意在產生後改 live，被拒絕。
- 用編輯器完整走一次某個道具特效的調整（從試做到材料包），全程不手動改檔；`deliver_acceptance` 的材料符合方法論第 7 節 1、2、4 項的格式。
- 服務的任何工具都不出現在 `target/locks/*.history.jsonl` 的取得紀錄裡（鎖只由 Lua 腳本取得）。

### 第 6 階段：內容呈現資料與 cue 綁定
內容：`PresentationTables` 的唯讀面板（單位、動畫槽、掛件、技能 cue 樣式）；決定是否開放「預覽內覆寫」；`lua_data` 的影子檔與清單；`status-cues`、`cast-cues` 的顯示。

驗收：
- 面板顯示的單位 378、技能 907、動畫槽 3,682，與建置產物 `presentation.json` 相同。
- 對任何 D 類參數呼叫 `param_set`，100% 被拒絕並指出來源檔。
- `deliver_plan` 對包含 `lua_data` 的變更正確標示「內容雜湊會變、四個元件要重建」。

---

## 7. 風險與未決問題

### 風險
1. **生成檔的回寫是最大的坑**。906 個特效與大量材質是 `fx_gen` 的產物，而 `fx_gen` 規格的結構沒查。若規格大量使用函式組合（kit、forms），一個生成值可能由多個規格值算出來，無法一對一回寫。屆時編輯器對這批只能「預覽調參＋輸出調整建議」，價值會打折。第 0 階段第 5 項要先回答。
2. **跨程序子視窗**未驗證。不可行時走共享記憶體，預覽 fps 與延遲會變差。
3. **tier C 需要別人改 crate**。約 365 個常數與 cue 覆寫口分屬 W2、W3、W4、W6、W7、W9。對方沒空時第 4 階段會拖。緩解：`om-tweak` 做到替換一個常數只改一行。
4. **預覽和遊戲畫面不一致**。`fx` 階段是檢視器，沒有遊戲裡的打光、鏡頭、cue 的尺寸與綁定。AI 在檢視器調好的值進遊戲可能不對。緩解：`scene` 階段用錄檔重播；實機確認仍走現成的錄影流程。
5. **兩個 Rust 版本共用型別**。`omed-proto` 若引入較新語法會在 1.95 編不過。緩解：這個 crate 只放 serde 結構，CI 兩邊都編。
6. **GPU 資源**。多個 session 各一個 `Studio`，加上同機還有實機局在跑，顯示記憶體可能不夠，也可能影響別人的效能量測。緩解：階段數上限；`performance` 鎖被持有時，服務暫停繪製（只讀鎖狀態，不取得）。
7. **服務常駐期間來源檔被改**（別的 session、`fx_gen --write`、git）。要靠檔案監看與 BASE 雜湊；監看漏掉時會顯示舊值。存檔前一定重算雜湊。
8. **工具數量多**。55 個工具的說明會佔 AI 的上下文。緩解：stdio 轉接可用參數只開放某幾組（例如只開讀與看）。
9. **GPUI 版本要釘死**（試驗結論），升級成本未知；視窗失焦掉幀的原因未查。
10. **量測門檻沒有依據**。邊緣銳利度、`empty` 的差異門檻、300 毫秒等數字都是暫定，要用現有語料校正後才有意義。

### 未決問題（需要使用者或協調者決定）
1. **編輯器放哪裡、誰擁有**：新 crate 要動 omfre 根 `Cargo.toml`，依 `COORDINATION.md` 要協調者處理；需要開一條新工作線。
2. **`omfue/DFX`、`omfue/DShader` 的文字檔**算不算要經 `land_to_live` 的 live 輸入？這決定手寫特效與材質能不能由 `change_save` 之後直接複製回去。
3. **打光與後處理存到哪**：新增 `main.tuning.json` 蓋在 UE 匯出之上，還是把值寫回匯出流程？前者要遊戲端多讀一個檔。
4. **cue 外觀的正式來源**：`build.rs` 註解說 W12 切換時會從 omfue 的 ini 搬走。編輯器的 cue 回寫要等搬完再做，還是先對 `registry.lua`？
5. **`deliver_land` 要不要能真的放回**（非 dry-run）：記憶檔記載 land 目前交由特定 session 處理。建議預設只產生清單。
6. **D 類的純呈現欄位**（動畫出手秒數、掛件位置）要不要允許在預覽內覆寫。允許的話要另外做一層不進雜湊的覆蓋，並清楚標示「遊戲裡不會生效，直到 land」。
7. **所有權表的機器可讀版**由誰維護。
8. **介面要不要支援 Android 或遠端**：本提案假設只在 Windows 開發機上用。
9. **縮圖要不要預設內嵌**：內嵌讓有視覺能力的 AI 少一步，但每張圖多耗上下文。本提案預設不內嵌。
10. **和方法論的關係**：編輯器的量測能取代第 7 節哪幾項人工檢查，哪幾項（帥不帥、握法、朝向）維持人看，要使用者確認後寫回方法論文件。

### 本提案沒查、只當假設的事項
`rmcp` 的 HTTP 功能、`dfx-lang` 的位置資訊、`sim::Player` 的可變入口、`fx_gen` 規格結構與 `registry.lua`、om-game 的函式庫繪製入口、跨程序子視窗、om-tools 在 1.100 的相容性（本架構刻意避開）、`data/scenes/main.json` 的實際內容、UE MCP 外掛的工具清單。

---

## 相關檔案路徑
- D:\omoba\omfre\docs\status\GPUI-trial.md
- D:\omoba\omfre\experiments\gpui-trial\kit\src\editor.rs（介面外殼的起點）
- D:\omoba\omfre\crates\om-tools\src\{studio,shot,compare,sim,view}.rs
- D:\omoba\omfre\crates\dfx-runtime\src\sim.rs（`Instance::set`）
- D:\omoba\omfre\crates\om-render\src\material\library.rs（`set_param`、`reload_file`）
- D:\omoba\omfre\crates\om-world\src\lighting.rs、D:\omoba\omfre\crates\om-vk\src\{post,quality}.rs
- D:\omoba\omfre\crates\om-content\src\{cue,presentation}.rs、build.rs
- D:\omoba\omfre\crates\om-ui\src\hud\style.rs
- D:\omoba\omb-mcp\src\main.rs（MCP 伺服器樣板）、D:\omoba\.mcp.json
- D:\omoba\scripts\{ue_mcp,ue_mcp_endpoint,generate_ue_mcp_catalog}.lua（實例綁定、讀回驗證、工具目錄生成的先例）
- D:\omoba\scripts\{omfre_fx,land_to_live,machine_lock,build_lock,check_live_consistent,fx_gen,fx_family}.lua
- D:\omoba\omfre\docs\COORDINATION.md
- D:\omoba\docs\character_pipeline\vfx-design-method.md