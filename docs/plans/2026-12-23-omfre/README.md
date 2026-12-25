# omfre 計畫：Rust 前端引擎（2026-12-23，待審）

狀態：草案，等使用者審閱。本文件沒有對應的程式變更，審過之後再拆成 OpenSpec change。

附件：

- [omfue-feature-parity.md](omfue-feature-parity.md)：omfue 現有功能 576 項，是 omfre 的對等驗收清單。
- [research-findings.md](research-findings.md)：本計畫各項數字與判斷的調查依據（含查核結果）。

本文件依使用者要求不估時間，只列要做的工作、產出、驗收與先後相依。

## 1. 目標與範圍

**omfre**（open moba front rust engine）是用 Rust 寫的新前端引擎，放在新的 git submodule `omfre`，取代 Unreal 前端 `omfue` 的遊戲執行部分。

### 1.1 當前階段（本計畫的全部範圍）

Unreal 只當編輯器。美術、特效、地圖在 UE 專案裡製作，由匯出工具轉成 omfre 的檔案；對局完全在 omfre 裡跑，執行期不含任何 Unreal 程式或 `.uasset`。

完成條件：

1. omfue 目前遊戲能做到的功能，omfre 都能做到（對等清單逐項通過，或使用者明確同意不做）。
2. Windows 能以 omfre 打完一場對局並取代 omfue。
3. Android 能編譯出 APK、在實機啟動並連上對局顯示畫面（操作與手機 HUD 不在這個階段）。
4. 從 UE 專案到可玩套件的整條流程可重複執行：匯出 → 打包 → 執行。

### 1.2 最終目標（本計畫不做）

自己的編輯器，取代 UE 的編輯器角色。本計畫只保證一件事：匯出檔的格式不綁 Unreal，之後換編輯器時引擎端不用改。見第 13 節。

### 1.3 已決定的事（使用者 2026-12-23）

| 項目 | 決定 |
|---|---|
| 程式位置 | 新 submodule `omfre`，遠端 `https://github.com/damody/omfre.git`，分支 `master` |
| 資產位置 | 匯出檔與來源資料（DFX、DShader、SourceArt、音效、UI 圖、動補 FBX）放在資產 repo `omoba_art`，遠端 `https://github.com/damody/omoba_art.git`，分支 `master`；二進位檔用 Git LFS |
| 語言與 ECS | Rust；ECS 用 repo 內的 `specs` fork |
| 繪圖 API | Vulkan，所有平台都用 |
| 平台 | Windows 與 Android（其他行動平台不在本階段）。Windows 優先：Windows 達標就切換，不等 Android |
| Android 的範圍 | 這個階段做到能編譯、能執行即可；目標機型、效能目標、手機操作方式與手機 HUD 先不管 |
| 特效 | 完整支援 DreamFX 語言（`.dfs`／`.dfe`／`.dfm`）；執行期只吃文字；Cascade 不支援 |
| 引擎內建模組 | 參考 Unreal 5.8 的做法用 Rust 重寫；當前階段只做現有內容用到的，其餘報錯並指名 |
| `inherits` | 不支援，要求來源先攤平 |
| 模型 | FBX |
| 貼圖 | 來源 PNG；打包後 Windows 用 BC、Android 用 ASTC；可限制最高解析度；支援 mipmap |
| 模型 LOD | 支援 |
| 其他畫面 | 接近 omfue 即可，程式架構可以不同 |
| 功能 | 要能做到 omfue 目前能做到的所有功能（音效、角色動畫等） |
| 塔防模式 | 不做 |
| HUD 字型 | 先用開源字型 |
| Mixamo 動畫片 | 之後都會改成動補；這個階段不另外處理來源 |
| `omfgodot` | 退役 |
| 加入握手 | 先做方案丙（只比對內容身分與版本號），之後換成方案甲（比對原始碼摘要）；見第 9.1 節 |
| 內容資料 | 沿用「從 Lua 生成」的做法；能共用後端程式碼的就共用 |
| Unreal 的角色 | 當前階段是編輯器與匯出來源；`OmRuntime` 的遊戲執行部分停用 |
| 計畫寫法 | 不估時間 |

### 1.4 不在範圍內

- 權威模擬的規則與 KCP 傳輸本身。
- 執行期讀取 `.uasset`。
- 歷史前端 `omfx`（Fyrox）。`omfgodot`（Godot）退役；它依賴 `omfue/bridge`，搬動 bridge 時把它從建置與 `.gitmodules` 的使用中移除。
- Android 的目標機型、效能目標、觸控操作與手機版 HUD。
- 自己的編輯器。
- 塔防模式。omfue 的塔防指令、塔防 HUD 與 Blueprint 接線都不移植。
- 匯入 omoba 以外的 Niagara 特效所需的額外功能（清單見第 13.3 節）。

這份計畫會推翻 2026-10-05「`omfue` 是唯一需要維護的前端」的決定。切換前兩個前端並存；`AGENTS.md` 與 `README.md` 的對應段落在工作包 W12 改寫。

## 2. 現況（2026-12-23 量測，細節見 research-findings.md）

`omfue` 工作樹當天仍在被其他工作修改，下列行數與行號會漂移；W0 要先釘一個 commit 當移植基準。

### 2.1 渲染端接口

`omoba-client-runtime` 在 loopback 開 TCP，送 `proto/game.proto` 的 `RendererIpcEnvelope`。`omfue/bridge`（Rust，約 15,900 行）是這條 TCP 的用戶端，把資料投影成 frame 後以 23 個 C ABI 函式交給 Unreal。它的 `driver`、`projection`、`catalog` 都是私有模組，沒有 Rust 層級的公開 API，建置時還會執行輸出 Unreal C++ 的 codegen。所以 omfre 不能直接把它當函式庫用，要先抽出來（工作包 W8）。

外部 runtime（IPC）模式下，bridge 會把 projection 產生的 buff 事件與 ability 事件整批清空；對等清單裡有幾項只在 bridge 內建模擬模式才出現，移植時以 IPC 模式的實際資料為準。

### 2.2 特效

`omfue/DFX` 有 919 個 `.dfs`、3,586 個發射器，沒有 `.dfe` 與 `.dfm`。

| 項目 | 用量 |
|---|---|
| 來源 | `Gen` 906 個由 `scripts/fx_gen.lua` 生成；`Fx/Systems` 7 個（6 個反編譯、1 個手寫）；`CueShapes` 6 個反編譯 |
| 模擬目標 | CPU 3,541；GPU 21（全部落在用骨架取樣的 12 個系統） |
| 渲染器 | Sprite 3,499、Light 81、Mesh 4、Ribbon 2；3,586 個渲染器區塊都沒有名稱 |
| 引擎模組 | 21 種：`V2/InitializeParticle`、`ParticleState`、`EmitterState`、`SystemState`、`CameraOffset`、`SpawnBurst_Instantaneous`、`SpawnRate`、`AddVelocity`、`AddVelocityInCone`、`SolveForcesAndVelocity`、`ShapeLocation`、`Drag`、`Forces/CurlNoiseForce`、`GravityForce`、`ScaleColor`、`ScaleSpriteSize`、`ScaleSpriteSizeBySpeed`、`ScaleMeshSize`、`V2/SkeletalMeshLocation`、`GenerateLocationEvent`、`ReceiveLocationEvent` |
| Dynamic Input | 4 種：`RandomRangeFloat` 1,243、`FloatFromCurve` 32、`Vector2DFromFloat` 7、`VectorFromFloat` 4 |
| 版本釘選 | 67 處（`ScaleColor@1.0`、`V2/SkeletalMeshLocation@1.1`、`Drag@1.0`、`ShapeLocation@1.0`、`ScaleSpriteSize@1.0`） |
| 內嵌 `hlsl { }` | 18,002 條，全是單一運算式；用到 21 個函式與 4 個建構子 |
| 事件 | `OnEvent` 2 個系統（Location 事件） |
| Data Interface | `DI<SkeletalMesh>` 12 個系統；曲線 34 條（12 個檔） |
| 使用者參數 | `Color Tint` 919、`float Scale` 906、`Radius` 54、`Position To` 38、`Duration` 15、`DI<SkeletalMesh> BodyMesh` 12、`Position MuzzleAt` 10、`Size` 7、`Life` 7、`Object<MaterialInterface> Mat` 7 |
| 引擎預設資產 | 28 處，集中在 13 個非生成檔（`DefaultSpriteMaterial`、`DefaultRibbonMaterial`、`M_Gnomon_Alpha`、`S_Arrow`） |
| 其他 | 反引號名稱 773 行；4 個發射器 `Enabled = false`；enum 內部名 `NewEnumerator0`／`NewEnumerator1` 共 3,768 次 |

13 個非生成系統仍是上場內容（`DefaultGame.ini` 的 CueOverrides 引用了其中至少 5 個），Mesh／Ribbon 渲染器、Location 事件、7 個罕用模組、3 個 Dynamic Input 都只有它們在用，所以這些功能屬於「有用到」。

材質是 DreamShader 文字：162 個 `.dss`、480 個 `.dsi`。只用到 17 種 `UE.*` 節點共 244 次；ShadingModel 只有 DefaultLit 與 Unlit；BlendMode 五種；正規化後 39 種寫法；`.dsi` 的母材質 12 種。每個 `.dsi` 第一行的 `@name` 就是 `.dfs` 的 `Material` 值指向的路徑。

### 2.3 要移植的呈現邏輯

| 項目 | 量 |
|---|---|
| 手寫 C++ | 約 76,000 行：`OmRuntime` 約 66,600 行，加 `OmGenerated` 內手寫的約 9,300 行（`OmWorldBridgeActor.cpp` 約 7,500 行是 frame 同步、場景同步、HUD 發佈的中樞） |
| 依子系統 | HUD／Slate 19,532；輸入與控制 18,518；cue 與特效觸發 5,244；單位呈現 4,540；對局生命週期 4,514；動畫 3,599；地圖與場景 3,307；鏡頭 2,230；設定 2,059；戰霧與小地圖 1,222；音效 460 |
| 純模型 | 約 13,000 行不依賴引擎型別，多數有測試，可較機械地改寫 |
| 生成碼 | 約 296,000 行，其中約 280,000 行是每筆內容一個 UCLASS 的樣板，omfre 不需要對應物，只需要資料 |
| UE 自動化測試 | 356 個（檔級估計約 95 個純邏輯、60 個版面或資產、201 個需要 world） |
| 驗收輸出 | 約 150 種 `OM_*` log 標記、autopilot 的 JSONL trace 與 coverage |

幾個會影響做法的事實：

- 骨架動畫沒用動畫藍圖。`AOmAnimatedUnitActor` 以「槽位名對應動畫片段」單節點播放，選片、相位、播放速率、姿勢混合、握持都在 C++，可以讀碼移植。247 個單位類別有骨架與動畫槽。
- 對戰 HUD 幾乎全在一個 widget 裡用 Slate 手寫（主檔 7,691 行、商店 2,487 行），按鈕只送出意圖。
- 正式對局的 3D 世界沒有戰霧變暗，戰霧只畫在小地圖；看不到的單位是後端沒送。
- 音效只有 17 個 WAV（13 個合成音、4 句播報）與一條環境循環，沒有英雄語音與技能專屬音效。
- 地圖不是資產：nobu 地形由 `OmTerrainField` 在執行期從編譯進去的資料生成，資料可由 `nobu.lua` 重生。
- 專案內沒有字型檔，HUD 用 Unreal 內建字型。
- omfue 還有塔防模式，部分接線在 Blueprint；使用者決定不移植。

### 2.4 資產來源

| 類別 | 來源現況 |
|---|---|
| 靜態與蒙皮模型 | `omfue/SourceArt` 有 183 個 FBX（Tripo 角色 103、靜態物 72 等）；97 位英雄、3 種小兵、3 種野怪、建築、23 把武器、30 個特效 mesh 都有 FBX |
| 貼圖 | 特效貼圖 156 張、UI 圖都有 PNG；角色與建築只有 basecolor |
| 動畫 | **只存在 `.uasset`。** 遊戲播放的每英雄動畫是 UE IK Retargeter 加 C++ 後處理（雙手握、武器瞄準、握把曲線、迴圈收尾）的產物；共用骨架來源片約 608 支，動補來源 FBX 在不進版控的 `target/flowhmr/baked` |
| 只有 `.uasset` 的衍生物 | Props 三件、隊伍換色貼圖、LOD |
| 音效 | 17 個 WAV、4 個 OGG，有來源檔 |
| 未進版控的來源 | 16 張特效 PNG、4 個場景模型目錄 |

## 3. 架構

```text
Unreal 專案（編輯器）
   │  匯出工具（W1）
   ▼
匯出檔：.dfs/.dfe/.dfm、.dss/.dsi、FBX、PNG、WAV、場景與對照表（文字）
   │  打包工具（W6）
   ▼
套件：Windows（BC）／Android（ASTC）
   │
   ▼
omfre ◄── RendererIpcEnvelope ── omoba-client-runtime ◄── KCP ── omobab（權威）
```

### 3.1 程序模型

- **Windows**：沿用現況，`omoba-client-runtime.exe` 與 omfre 兩個程序，經 loopback TCP 交換資料；啟動腳本只換執行檔。
- **Android**：單一 APK、單一程序。omfre 以 cdylib 加 `android_main` 啟動，在同一程序內執行函式庫化後的 client runtime。原本由 Lua 啟動器負責的事（伺服器位址、選角與加入、玩家身分、內容版本核對）要搬進 App。

### 3.2 Crate（都在 `omfre` submodule）

| Crate | 職責 |
|---|---|
| `dfx-lang` | `.dfs`／`.dfe`／`.dfm` 解析、`Parent` 與 `from` 合併、型別檢查、診斷 |
| `dfx-hlsl` | HLSL 子集前端（運算式模式、陳述式模式）；CPU 後端 |
| `dfx-runtime` | 系統／發射器／粒子三層執行、參數、事件、Data Interface、內建模組 |
| `om-vk` | Vulkan 骨幹：裝置、swapchain、資源、render graph、後處理 |
| `om-render` | 模型、地形、粒子渲染器、材質 |
| `om-assets` | 打包工具與執行期載入 |
| `om-presentation` | 由 `omfue/bridge` 抽出的呈現協定用戶端與投影，公開 Rust API |
| `om-content` | 內容資料：共用 `omoba-template-ids`／`omoba-content-model`，加上 codegen 的 Rust 輸出 |
| `om-ui` | 文字排版與字形快取（中日文）、圖集、捲動、輸入框與 IME、tooltip |
| `om-audio` | 混音後端 |
| `om-platform` | 視窗、Android 殼與生命週期、鍵鼠與觸控輸入抽象 |
| `om-client` | specs World、呈現同步、cue 觸發、鏡頭、HUD、對局生命週期 |
| `om-tools` | 特效檢視器、autopilot、擷取與錄影 |

specs 的用法：omfre 有自己的 World，元件只放呈現狀態。粒子不是 entity；每個發射器實例把粒子存在自己的 SoA 緩衝區。Vulkan 的 command pool 不是執行緒安全，渲染相關 system 放在單一渲染執行緒。

## 4. 匯出管線（Unreal 當編輯器）

匯出工具是 `OmEditor` 的 commandlet，由 `tools\lua\lua.exe scripts\<tool>.lua` 呼叫。輸出一律是不綁 Unreal 的檔案，外加一份匯出清單。

| 內容 | 匯出成 | 現況與要做的事 |
|---|---|---|
| Niagara 特效 | `.dfs`／`.dfe`／`.dfm` | 已是文字擁有；新匯入的 Niagara 用 DreamFX `decompile`。`inherits` 用 DreamFX 的攤平匯出（DreamDev 已有對應修改，要同步到 omfue 釘的版本） |
| 材質 | `.dss`／`.dsi` | 已是文字擁有；沒有 `.dss` 的 77 個角色材質套同一支樣板 |
| 模型 | FBX | 多數已有來源檔，直接用；Props 三件與只存在 UE 的模型要匯出 |
| 動畫 | 每英雄 FBX，握把曲線另存 JSON | **要新做。** 依呈現目錄（Lua 實際產出的綁定）匯出，不能用字面搜尋片名 |
| 貼圖 | PNG | 多數已有；隊伍換色結果要匯出，或在打包期依 manifest 規則重做 |
| 音效 | WAV／OGG | 已有來源檔 |
| 場景 | 文字描述檔 | **要新做。** 光源、天空、霧、後處理、場景擺放 |
| 對照表 | 文字 | **要新做。** UE 物件路徑對應到匯出檔；cue 列、輸入預設等 ini 資料 |
| 模組介面 | 文字 | **要新做。** 現用模組的輸入名、型別、enum 項目（含內部名）、預設值、版本 |

驗收：同一個 UE 專案狀態匯出兩次，結果位元相同；內容目錄引用的每個資產都能在匯出清單找到；匯出檔內沒有只有 Unreal 能解讀的欄位（例如 process-local 的型別索引）。

## 5. DreamFX 執行期

### 5.1 相容目標

語言完整支援，功能以用到的為準：

1. **語言**：`D:\DreamDev\DreamFX\Docs\language` 的每個構造都能解析與型別檢查，診斷碼沿用 DFX 的編號。
2. **功能**：現有 919 個系統用到的模組、Data Interface、渲染器都要能執行。沒做的功能在載入時報錯並指名，不默默略過。
3. **語料**：omoba 的 919 個 `.dfs` 全部通過；DreamFX 的語料（`Tests/Corpus` 72 個語言檔、`DFX/Samples`、`DFX/Modules`、`DFX/Emitters`）全部通過解析與型別檢查，其中 `.bad` 檔得到預期的診斷碼。

### 5.2 語言構造

要解析的構造（完整表列在 research-findings.md A 區）：

- 四種文件標頭與副檔名一致性；詞法規則（註解、字串跳脫、`e` 指數與 `f` 尾碼、整數與浮點字面值有別、反引號名稱、`#Region`）。
- `Settings`、`Properties`（含 `Group("…")` 與屬性清單）、六個 stack、`OnEvent`、`Stage`、`Defaults`、渲染器區塊（名稱與分號都是選填、`Bind`、`MeshBindings`）、`DynamicMesh`。
- 模組呼叫的 `disabled`、`@版本`、`as`；11 種值節點與 `box()`；16 個行內函式；`curve { }`。
- 型別與別名、`DI<X>`、`Object<T>`；L7 數值轉換規則（`int → float` 隱式、`float → int` 必須寫 `int()` 且向零截斷、連結時型別必須完全相同）。
- `from` 與 `Parent` 的合併規則；`.dfm` 的 `Usage`、`Output`、輸入屬性。

解析後忽略：`Group`、`SortPriority`、`Description`、`Category`、`#Region`、`as`。
解析後報錯：`inherits`（要求攤平）、`MaterialParam`（DFX5093）、`ComponentRenderer`（omfre 沒有對應物）。

### 5.3 語言沒寫、omfre 要自己定的規格

DreamFX 是 schema 驅動的：Settings 鍵、模組輸入、enum 項目、渲染器屬性都在建置時從 Unreal 讀出，語言文件沒有封閉清單。omfre 要把下列各項凍結成自己的規格，資料由匯出工具從 UE 取得：

| 規格 | 內容 |
|---|---|
| Settings 鍵與預設值 | 系統 8 個鍵、發射器 12 個鍵 |
| 內建模組介面 | 每個模組的輸入名（含正規化規則）、型別、enum 項目與內部名、預設值、版本 |
| 已知粒子屬性與 `Engine.*` 參數 | 名稱對型別；各渲染器未寫 `Bind` 時讀哪個屬性 |
| 渲染器屬性 | 可設屬性清單；MeshRenderer 的 `Meshes`／`OverrideMaterials` 與 `MaterialUserParamBinding` 的 JSON 形式 |
| Data Interface | 每個類別認哪些 JSON 鍵、忽略哪些；函式名與引數 |
| 資產路徑 | UE 物件路徑如何對應到打包資產；28 處引擎預設資產由 omfre 自備替代品 |
| 特效識別碼 | `Root=` 與 `Name=` 如何對應到 cue 引用的鍵 |
| 隱含內容 | 未宣告 `SystemUpdate` 時等同預設的 `SystemState()` |
| 曲線求值 | 三次、線性、常數插值；沒寫的切線是 0 |
| 版本 | `@x.y` 的語意（DreamFX 文件兩處說法矛盾，要先確認） |

### 5.4 內建模組

引擎模組由 Rust 內建實作，不寫成 `.dfm`。這避開一個問題：現行 `.dfm` 語法寫不出引擎模組（輸入不能宣告列舉、只有 `Particles.*` 可寫、沒有亂數／殺粒子／生成數量／事件的寫法）。專案自己定義的 `.dfm` 模組與 Dynamic Input 仍由 `dfx-hlsl` 執行。

當前階段的內建清單：第 2.2 節的 21 個模組加 4 個 Dynamic Input，有版本差異的按版本各做一份。每個模組對照 Unreal 5.8 同名模組的輸入、預設值與運算順序重新實作，照行為重寫，不搬引擎的程式碼。沒寫到的參數仍要在介面裡宣告並給預設值，因為現有內容有少數呼叫靠預設值。

現用參數面很窄：`ShapeLocation` 只用四種形狀，`InitializeParticle` 的 12 個 Mode 多半是 Unset。工作量集中在 `InitializeParticle`、`ShapeLocation`、`AddVelocity`、`EmitterState`／`SystemState` 的生命週期、`SolveForcesAndVelocity` 的積分順序、`CurlNoiseForce` 與兩個事件模組。模組之間有先後依賴（例如 `ScaleSpriteSize` 依賴 `ParticleState` 提供的 `NormalizedAge`），要一併重現。

### 5.5 HLSL 子集

- 兩個入口：運算式模式（`.dfs` 的 `hlsl { }` 與 Dynamic Input 的 Body）與陳述式模式（Module 的 Body）。現有 18,002 條全是運算式模式。
- CPU 後端在執行期把文字編成對整批粒子運算的指令序列，Windows 與 Android 相同。
- 常數的靜態開關在編譯期折疊。`int()` 向零截斷，溢位與 NaN 的行為由 omfre 規格明定。
- 不支援的語法報錯並指出位置。

### 5.6 原生功能（當前階段）

| 類別 | 要做 |
|---|---|
| 渲染器 | Sprite、Light、Mesh、Ribbon |
| Sprite 屬性 | `Material`、`FacingMode`（含自訂朝向）、`Alignment`（含自訂與速度對齊）、`SortOrderHint`、`bSubImageBlend`、`Bind CustomSorting`、`MaterialUserParamBinding` |
| Light 屬性 | `RadiusScale`、`bUseInverseSquaredFalloff`、`bAffectsTranslucency` |
| Data Interface | 曲線、SkeletalMesh（表面隨機取樣、即時蒙皮） |
| 執行 | 迴圈與延遲、暖機、固定 tick、確定性亂數、Local／World 空間、系統與發射器兩層 Fixed Bounds、Location 事件、停用的發射器 |
| 參數 | 遊戲程式設定的使用者參數（Tint、Scale、Radius、To、Duration、Size、Life、MuzzleAt、Mat）；`Object<MaterialInterface>` 當參數換材質 |
| 可擴展性 | `QualityLevelMask`、實例數上限、畫面外剔除 |

21 個 GPU 發射器在當前階段以 CPU 路徑執行（語意相同）。GPU compute、`Stage`、`DynamicMesh`、Decal／Volume 渲染器在現有內容用量為 0，解析但不執行，列在第 13.3 節。

`BodyMesh` 在 omfue 的 C++ 裡找不到設定它的程式，推測是 Niagara 自動取附著對象的骨架網格。omfre 定為：特效附著在哪個單位，就取那個單位當下的蒙皮網格。這是推測，要在 UE 端驗證。

### 5.7 驗收

亂數序列和 Niagara 不同，不做逐顆粒子比對。每個系統三層檢查：

1. **結構**：解析成功，每個模組與變數都能解析到定義。
2. **統計**：固定時間點的粒子數、壽命分布、包圍盒、平均顏色，和 UE 傾印的數值比較。
3. **畫面**：灰背景、單一特效、固定時間點，和 UE 的照片彩色並排。只看彩色，不附灰階。

Unreal 在當前階段仍是編輯器，所以 UE 基準可以持續取得。特效檢視器（`om-tools`）同時是之後的特效預覽工具，要能熱重載文字。

## 6. 渲染

- Vulkan 用 `ash` 穩定版，記憶體配置用 `gpu-allocator`；視窗與輸入用 `winit`。
- 線性 HDR 渲染，場景色用 `R16G16B16A16_SFLOAT`。色調映射與 bloom 要對齊 Unreal，這是特效觀感的關鍵，排在特效渲染最前面。
- 材質：`.dss` 的自訂函式本來就是 HLSL。轉譯器補上 17 種 `UE.*` 節點的實作並組出完整 shader，在打包期用 DXC 編成 SPIR-V 隨套件出貨（Android 上沒有 DXC，不能在執行期編）。需要逐支驗證的獨特材質約 25 支。
- 兩條光照路徑（DefaultLit 的簡化 PBR、Unlit）、五種混合狀態、帶自訂資料的 instancing（場景用到 `PerInstanceCustomData`）。
- Windows 啟動時檢查 BC 支援、Android 檢查 ASTC 支援，缺就報錯。
- Android 的 surface 與 swapchain 要能在 Activity 暫停與恢復之間銷毀重建。
- 效能目標：Windows 為 RTX 4060、1080p、120 fps。Android 這個階段不設效能目標。

## 7. 資產打包

打包工具是 Rust 執行檔，由 Lua 工作流呼叫。

| 資產 | 匯出檔 | 套件內 |
|---|---|---|
| 模型 | FBX | 自家二進位格式，含 LOD |
| 動畫 | FBX 加握把曲線 JSON | 自家二進位格式 |
| 貼圖 | PNG | KTX2，含完整 mip 鏈；Windows 用 BC（顏色 BC7、法線 BC5、單通道 BC4），Android 用 ASTC |
| 特效 | `.dfs`／`.dfe`／`.dfm` | 文字原樣，執行期解析 |
| 材質 | `.dss`／`.dsi` | SPIR-V 加參數表 |
| 音效 | WAV／OGG | 原樣或轉碼 |
| 字型 | 開源字型（建議思源黑體／Noto Sans CJK，SIL OFL 授權，含繁體中文與日文漢字，取 Regular 與 Bold） | 字形資料 |

- **Mipmap**：打包時離線生成並逐層壓縮。顏色貼圖在線性空間縮小；法線貼圖縮小後重新正規化。
- **解析度上限**：打包時每類貼圖設上限，超過就丟掉最上層；Android 套件可以設得比 Windows 低。執行期的畫質設定可以再跳過最上面幾層不載入，各層分開存放，降畫質不用重新打包。現有貼圖以 2048 為主。
- **模型 LOD**：打包時用 meshoptimizer 減面產生多級，蒙皮權重沿用原頂點、換裝部件邊界鎖定。執行期依螢幕佔比切換。omfue 現有的規則要對等：小兵與野怪用低 LOD 且不投影，英雄有最低 LOD 限制。
- **FBX 讀取**：用 `ufbx`，只在打包端使用。要處理 0.01 物件縮放、一個檔內多個 AnimStack、貼圖在旁邊的 `.fbm` 資料夾且檔名不固定。
- **開發模式**：只在 Windows 提供，直接讀 PNG 與 FBX、mip 在 GPU 上生成。Android 一律吃打包後的資產。

## 8. 內容資料（從 Lua 生成）

`omfue/codegen`（Rust）讀 `scripts/lua_data` 的 41 個 Lua 樣板，目前輸出 Unreal C++。omfre 的做法：

| 內容 | omfre 的做法 |
|---|---|
| 內容 ID、英雄／技能／道具／召喚師／飾品目錄 | 前後端共用：直接依賴 `omoba-template-ids` 與 `omoba-content-model` |
| 呈現用對照表（技能樣式、特效目錄、投射物樣式、狀態外觀、英雄外觀與動畫槽綁定） | 替 codegen 加一個 Rust 或資料輸出後端。這些資料目前只輸出成 C++，沒進任何中性格式 |
| 每筆內容一個 UCLASS | 不需要；改成資料，掛在 specs 元件上 |
| cue 目錄、nobu 地形與場景資料 | 另有三支 Lua 生成器，各加一個輸出格式 |

共用 crate 讓 omfre 自然納入現有的內容雜湊核對：啟動前比對各端內嵌的內容雜湊，不一致就拒絕啟動。

玩法邏輯（傷害、控制、位移）在後端與 replica 的 script 模組裡，omfre 不執行。

## 9. Android 與 client runtime

出 Android 有三個阻礙，都在 Rust 端、與渲染無關：

1. **script 模組**：replica 一定要載入 script 模組，載入器沒有 Android 分支。目前是 194 個 Windows DLL。做法：把 script 模組以 rlib 靜態連進同一個 `.so`，啟動時逐一註冊；`base_content` 要增加 rlib 形態，replica 要增加注入 registry 的入口。
2. **加入握手**：用戶端要送出 script 檔案 SHA-256 組成的集合雜湊，伺服器要求完全相同。跨平台必然不相等，靜態連結後甚至是空字串。要改比對規則，這是伺服器端與協定變更；使用者決定先丙後甲，見第 9.1 節。
3. **主迴圈不在函式庫**：client runtime 的連線、重連、catch-up、輸入、呈現發佈都在 `main.rs`。要搬進 lib 並提供一個入口，行為不變。

其他要處理的：

- 環境變數入口（script 目錄、worker 執行緒數、玩家與隊伍 ID）改成程序內參數；script 載入失敗目前是 panic，要改成可回報的錯誤。
- 伺服器位址目前只接受 IP，沒有網域名稱解析。
- 既有的網路選角與邀請機制要接進 App。
- 手機是大小核，replica 與 omfre 各自的執行緒池要一起規劃。
- log 要接到 logcat。
- Activity 暫停、背景、Wi-Fi 與行動數據切換都會觸發重連路徑。

所有 Android 結論都是讀原始碼推論，沒有實際建置驗證；工作包 W0 先做可行性驗證。

### 9.1 握手改法：先丙後甲

現況（`omoba-core/src/scripting/loader.rs`、`omb/src/transport/kcp_transport.rs`）：每個 script 模組記成 `模組名=檔案 SHA-256`，整組再雜湊一次；用戶端在 `JoinRequest.script_modules_hash` 宣告，伺服器要求字串完全相等。每個模組另外內嵌一個內容標記，載入時必須等於 host 的內容目錄。對局中另有 replica 的逐 tick 檢查點比對。重播檔與開發用的熱替換也用到這個雜湊。

| | 方案甲：比對原始碼摘要 | 方案乙：每個平台登記允許的雜湊 | 方案丙：只比對內容身分與版本號 |
|---|---|---|---|
| 做法 | 每個 script 模組在建置時算出自己原始碼的摘要並內嵌（做法同現有的內容標記）；握手改比對 `模組名=原始碼摘要` 的集合 | 發行流程替每個平台算出整組雜湊，寫成一份清單交給伺服器；用戶端宣告平台與自己的雜湊，伺服器查清單 | 握手只比對模組名清單、內容目錄身分，加一個手動遞增的 script 版本號；程式是否相同交給逐 tick 檢查點在對局中發現 |
| 保證的強度 | 保證雙方的 script 原始碼相同，與平台、編譯器輸出無關 | 保證雙方用的是同一次發行的二進位，最嚴格 | 只保證內容資料相同；改了 script 程式卻忘記升版號，要到對局中不同步才發現 |
| 要改的地方 | script ABI 加一個欄位（所有模組重建）、194 個模組共用的建置步驟、握手與熱替換、重播檔 | 伺服器比對改成查集合、發行流程產生清單、Android 靜態連結時定義「雜湊什麼」（整個 `.so`） | 伺服器比對邏輯、版本號常數 |
| 日常開發 | 不受影響：同一份原始碼在任何機器、任何平台都得到同一個摘要 | 每次重建任一平台的用戶端都要更新伺服器的清單，本機開發很麻煩 | 最省事 |
| Android 靜態連結 | 自然支援：摘要在模組裡，不看檔案 | 可行，但 `.so` 連同 omfre 一起雜湊，omfre 改一行就要更新清單 | 自然支援 |
| 風險 | 原始碼相同但兩個平台算出不同結果時握手擋不住，要靠逐 tick 檢查點（這也是 W0 要驗證的跨架構確定性） | 營運負擔；清單過期會把正常玩家擋在外面 | 人為疏失造成對局中斷 |

使用者 2026-12-23 決定：先做方案丙，之後換成方案甲。方案乙不採用。

**第一步（丙）**，放在 W10：

- 握手改比對三樣東西：模組名清單、內容目錄身分、一個手動遞增的 script 版本號。
- 版本號是 `omoba-core` 裡的常數；改動任何 script 模組的行為就要遞增。把這條規則寫進 `AGENTS.md`，並加一個檢查：script 原始碼有變更而版本號沒變時，建置或提交前給警告。
- 現行的檔案雜湊比對保留為開發用選項（同平台、動態載入時仍可開啟），重播檔與熱替換暫時沿用它。
- 丙期間的保護網是 replica 的逐 tick 檢查點：不同步時要結束對局並給出看得懂的原因，不能只是畫面錯亂。

**第二步（甲）**，排在 Windows 切換之後、Android 對外發行之前：

- script ABI 加一個「原始碼摘要」欄位，由 194 個模組共用的建置步驟算出並內嵌；摘要涵蓋模組自己的原始碼與它依賴的共用 script 程式。
- 握手、熱替換、重播檔都改用 `模組名=原始碼摘要`；手動版本號退場。
- 這一步會改 ABI，所有模組要重建，協定版本要升。

## 10. 功能對等

[omfue-feature-parity.md](omfue-feature-parity.md) 列了 576 項，分七個範圍加完整性查核補列。用法：

- 每個工作包的驗收都對應清單裡的一組項目，做完在「狀態」欄標記。
- 清單標 low 與 medium 的項目，動工前要再開檔確認。
- 查核提出的 18 項更正列在清單文末，動工前併回原項目。
- 「有實作但沒接線」與「有協定欄位但 omfue 沒呈現」的項目不必做，清單已標明。
- 塔防模式的 7 項已標為不做。

356 個 UE 自動化測試在 W0 逐一分類為：移植成 `cargo test`、改成錄檔重播比對、改成版面斷言、或淘汰。

## 11. 工作分解

每個工作包列出要做的工作、產出與驗收。相依關係見第 11.13 節。

### W0. 基準與契約

- 釘一個 `omfue` commit 當移植基準。
- 把 `omfre` 登記為 omoba 的 submodule（遠端 repo 已建立）；把 `omoba_art` 登記為 submodule 並把來源資料搬過去。二進位檔用 Git LFS：第一次提交前先設好 `.gitattributes`（FBX、PNG、WAV、OGG、字型檔），文字檔（`.dfs`、`.dss`、`.dsi`、JSON、Lua）照一般方式進版控。
- 寫出第 5.2、5.3 節的規格清單。
- 從 UE 傾印：現用模組的介面與預設值、enum 內部名對照、919 個系統的統計值與照片、色調映射與 bloom 校正圖、nobu 地圖與英雄的對照截圖、HUD 各畫面的對照截圖。
- 錄一場實機局的 `RendererIpcEnvelope` 供重播。
- 把第 2.2 節的統計做成檢查腳本，出現新模組或新函式就失敗。
- 把 356 個測試與約 150 種 `OM_*` log 標記分類。
- Android 可行性驗證：把 `omoba-core`、`omoba-client-runtime`、specs fork 交叉編譯到 aarch64-linux-android 並在實機跑起 replica；確認 x86-64 與 aarch64 的逐 tick 雜湊一致；做一個視窗加 Vulkan 的最小 APK。
- 試用 `ufbx`、貼圖編碼器、meshoptimizer，對現有 FBX 抽樣。
- 把未進版控的來源檔提交（16 張特效 PNG、4 個模型目錄）；把動補來源 FBX 搬進 `omoba_art`。

產出：規格清單、UE 基準資料、對局錄檔、檢查腳本、測試分類表、Android 驗證結果。
驗收：規格清單涵蓋 919 個 `.dfs` 出現的每個構造；Android 驗證有明確的通過或阻礙清單。

### W1. 匯出工具

第 4 節表中標「要新做」的四項：每英雄動畫、場景描述、對照表、模組介面。另把已有來源的類別整理成同一份匯出清單。

產出：匯出 commandlet 與 Lua 入口、匯出清單格式。
驗收：見第 4 節。

### W2. 語言前端

`dfx-lang` 與 `dfx-hlsl` 的 CPU 後端。

驗收：919 個 `.dfs` 與 DreamFX 語料全部解析與型別檢查通過；`.bad` 檔得到預期診斷碼；`inherits` 等報錯構造得到指名的錯誤。

### W3. 特效執行期

`dfx-runtime`：三層腳本執行、參數、Location 事件、曲線與 SkeletalMesh Data Interface、21 個內建模組加 4 個 Dynamic Input。

驗收：919 個系統無頭模擬，通過第 5.7 節的統計檢查；12 個 GPU 系統以 CPU 路徑通過。

### W4. Vulkan 骨幹與特效渲染

`om-vk`、色調映射與 bloom、四種粒子渲染器、材質轉譯、引擎預設資產的替代品、特效檢視器。

驗收：919 個系統通過畫面並排。
對等清單：B 區的 cue 參數與渲染相關項目。

### W5. 資產打包

`om-assets`：FBX 讀取、LOD、KTX2 與 mip、BC 與 ASTC 兩套、解析度上限、動畫與握把曲線、隊伍換色、字型。

驗收：同一份匯出檔產出 Windows 與 Android 兩個套件；調低解析度上限後套件變小且能載入；每個模型有多級 LOD。

### W6. 世界與角色

靜態與蒙皮模型渲染、骨架動畫播放（移植 `OmAnimatedUnitActor` 的選片、相位、播放速率、姿勢混合、握持）、地形生成（移植 `OmTerrainField` 與懸崖、河流、叢林面的幾何）、場景裝飾、Props、陰影、光照與後處理設定。

驗收：nobu 地圖加全部英雄、小兵、野怪、建築可載入並播放有綁定的動畫，武器握持正確；四個鏡位對照 UE 截圖。
對等清單：A 區（模型、動畫、握持）與 E 區（地形、場景、光照）。

### W7. 呈現協定與內容資料

`om-presentation`（從 `omfue/bridge` 抽出）與 `om-content`（共用 crate 加 codegen 的 Rust 輸出後端、三支 Lua 生成器的新輸出）。

驗收：重播 W0 的錄檔，投影結果與 `omfue/bridge` 相同；內容雜湊核對納入 omfre。

### W8. 對局呈現

先移植約 13,000 行純模型並把對應測試改寫成 `cargo test`；再做 specs World、實體同步與插值、actor 的重用與回收、動畫狀態、cue 觸發規則、投射物、buff 與控制效果呈現、飄字、施法預覽、名牌與血條、選取圈、小地圖資料、樹與場景同步、鏡頭、音效與字幕、鍵鼠輸入、控制設定檔、通訊（聊天、ping、表情）、對局生命週期（載入、session 狀態、斷線重連、結算）。

移植來源：`OmUnitActor.cpp` 的 `OmNativeCombat`、`OmWorldBridgeActor.cpp`、`OmCombatVisualSubsystem`、`OmCueCatalog`、`OmPlayerActionOwnerComponent`、`OmRtsCameraPawn`、`OmAudioPresentationComponent`、`OmMatch*`。

驗收：重播錄檔時輸出相同的 `OM_CUE`／`OM_STATUS_CUE`／`OM_CUE_LOOP` log，`fx_pipeline.lua` 的報告照舊可用；13 個非生成系統的 cue 仍能觸發。
對等清單：A 區其餘、B、D、F 區。

### W9. UI 層與 HUD

`om-ui`，再做桌機 HUD：技能列、道具欄、召喚師技能、計分板、隊友卡、選取卡片、商店、tooltip、小地圖、選角、載入畫面、結算與連線終止面板、操作設定、聊天與訊號、公告、縮放與無障礙設定。

驗收：逐畫面對照 UE 截圖；版面測試改寫成斷言並通過。
對等清單：C 區。

### W10. Android

client runtime 函式庫化、script 靜態註冊、握手改成方案丙（第 9.1 節第一步）、環境變數改參數、平台殼與生命週期、log 接 logcat、Android 套件（ASTC）。玩家身分與伺服器位址先用最簡單的方式帶入（例如啟動參數或設定檔）。

這個階段不做：觸控操作、手機 HUD、網路選角接進 App、網域名稱解析、效能調校。

驗收：Windows 上行為與重構前相同（既有測試與一場實機局）；Android 能編譯出單一 APK，在實機啟動、加入 Windows 伺服器的對局並顯示對局畫面。

### W11. 工具與流程對等

autopilot（以合成輸入事件操作、輸出 JSONL trace 與 coverage）、畫面擷取與錄影、spotlight 錄影、`OM_*` log 標記、啟動腳本（單人、雙人、split）、打包與發佈腳本、驗收腳本、特效工具鏈（`fx_gen` → 匯出 → 檢視器 → 錄影 → 報告）。

驗收：autopilot 在 omfre 打完一場；`check_hero_live_acceptance.lua` 等驗收腳本對 omfre 可用；新做一個特效從文字到驗收照片全程在 omfre 檢視器完成。
對等清單：G 區。純 Unreal 的項目（資產匯入 commandlet、DDC shader 暖機、Blueprint 編譯驗收）標為不需要。

### W12. 切換

Windows 切換，不等 Android：兩個前端吃同一份錄檔比對；各畫質等級在 Windows 量幀率與顯存；把 `OmRuntime` 的遊戲執行從建置與啟動腳本移除，UE 專案保留為編輯器；移除 `omfgodot`；改寫 `AGENTS.md`、`README.md`。

驗收：對等清單全部標為已驗收或使用者同意不做；Windows 實機局自然結束並顯示結算、達到效能目標。

### 11.13 相依

```text
W0 ─┬─> W1 ─────────────┬─> W5 ─> W6 ─┐
    ├─> W2 ─> W3 ─> W4 ─┘             ├─> W8 ─> W9 ─┬─> W11 ─> W12
    ├─> W7 ───────────────────────────┘             │
    └─> W10（函式庫化與握手可先做；APK 要等 W4 之後才有畫面）
```

- W2、W7、W10 的 Rust 端重構在 W0 之後就能各自開始，互不相依。
- W4 需要 W3 的模擬輸出；W6 需要 W4 的渲染骨幹與 W5 的資產。
- W8 需要 W6（單位與動畫）與 W7（資料）。
- `om-ui` 在 W4 之後就能開始，不必等 W8。

## 12. 風險

| 風險 | 影響 | 對策 |
|---|---|---|
| 色調映射與 bloom 對不上 Unreal | 粒子行為對了，畫面仍不同 | W4 最先做，用固定色塊與單一發光 sprite 校正 |
| 內建模組和引擎行為有細微差異 | 個別特效形狀或節奏不同 | 每個模組有自己的統計測試；UE 仍是編輯器，可隨時對照 |
| CurlNoise 的雜訊場不同 | 191 個發射器軌跡不同 | 只要求視覺相近；191 個的呼叫形狀完全一致，只需校正一種設定 |
| Android 可行性沒有實測 | W10 範圍可能擴大 | W0 先做交叉編譯與實機 replica |
| x86-64 與 aarch64 的逐 tick 雜湊不一致 | 手機無法加入對局 | W0 驗證；不一致就要清查 `omoba-core` 的浮點、平行順序與迭代順序 |
| 握手協定變更牽動伺服器 | 影響所有用戶端 | 先清查伺服器還有哪些地方依賴檔案層級雜湊（已知有重播檔與熱替換），丙期間這兩處沿用檔案雜湊 |
| 丙期間改了 script 卻忘記升版號 | 對局中途不同步 | 原始碼變更而版本號沒變時給警告；不同步時結束對局並說明原因；儘早換成方案甲 |
| script 模組靜態連結的體積與符號衝突 | APK 過大或連結失敗 | W0 量測 |
| 動畫匯出後握持或迴圈不對 | 角色動作錯誤 | 匯出的是 UE 後處理後的結果；握把曲線一併匯出；W6 逐英雄對照 |
| 動補來源只在不進版控的目錄 | 清掉就沒了 | W0 搬到有版控或備份的位置 |
| 自寫 Vulkan 渲染器的範圍膨脹 | W4、W6 做不完 | 功能只做到畫面需要的程度：前向渲染、單一方向光陰影、沒有全域光照 |
| UI 層從零做 | HUD 是移植量最大的一塊，UI 層延誤會卡住 W9 | `om-ui` 在 W4 之後就開始；先做 HUD 用得到的元件 |
| HUD 與輸入控制量大（約 38,000 行） | W8、W9 是工作量大頭 | 先移植純模型與測試當骨架；按鈕只送意圖的設計照搬 |
| Android 執行期不能編 HLSL | 材質與之後的 GPU 模擬都要預編 | 當前階段特效走 CPU，文字在執行期解析不受影響；材質在打包期預編 |
| Android 裝置差異 | 部分裝置跑不動或畫面錯 | 這個階段只要求在手邊的實機能跑；機型範圍之後再定 |
| `omfue` 持續修改 | 移植來源漂移 | W0 釘 commit；移植期間 omfue 新增的功能要同步到對等清單 |
| 搬動 `omfue/bridge` 與 codegen | 影響現行啟動腳本 | W7 處理；`omfgodot` 已決定退役，一併移除 |
| 第三方 crate 版本 | `ash` 穩定版久未更新、貼圖編碼器很新、specs 上游凍結 | 鎖版本；pNext 鏈集中包在 `om-vk`；specs 問題在自己的 fork 修 |
| 兩個前端並存 | 共用協定改版時要改兩邊 | 切換前凍結協定的非必要變更 |

## 13. 之後的工作（不在當前階段）

### 13.1 自己的編輯器

當前階段為它預留的條件：匯出檔格式不綁 Unreal；特效檢視器能熱重載文字；內容資料與資產清單都是文字或中性資料檔。

### 13.2 握手換成方案甲

見第 9.1 節第二步。

### 13.3 匯入其他 Niagara 特效時會缺的功能

以 ALICE 已反編譯的 447 個特效當參考樣本統計：

| 項目 | 樣本用量 | 當前階段 |
|---|---|---|
| GPU 模擬 | 960 個發射器（六成） | 以 CPU 路徑執行；沒有 compute 後端 |
| Mesh 渲染器 | 874 個 | 有，但只做 omoba 用到的屬性 |
| Ribbon 渲染器 | 132 個 | 有，同上 |
| Decal 渲染器 | 55 個 | 沒有 |
| Component 渲染器 | 24 個 | 不支援 |
| 引擎模組 | 73 種；呼叫次數最多的 19 種佔 94%、前 30 種佔 98% | 21 種 |
| 專案自訂模組腳本 | 254 個（多數是 Scratch Pad 拆出來的） | 靠 `.dfm` 與 `dfx-hlsl` 執行；陳述式模式要完整 |
| `Stage`、`DynamicMesh` | 樣本未統計 | 解析但不執行 |

接口在當前階段就定好位置（GPU 後端、其餘渲染器），之後補實作不必改語言前端。

## 14. 要使用者決定的事

目前沒有擋住這個階段的待決事項。

延後到之後的階段再決定：Android 的目標機型與效能目標、手機的操作方式與 HUD。

## 15. 還沒查證的事

- 所有 Android 相關結論都沒有實際建置驗證。
- 21 加 4 個模組的完整介面、預設值與運算行為尚未取得；`@版本` 是選版還是只檢查。
- `ShapeLocation` 的 `NonUniformScale = (1, 1, 0.02)` 在 `ScaleMode = Default` 時是否生效。
- `BodyMesh` 在執行期如何取得來源網格。
- Niagara 曲線 Data Interface 的查表取樣方式。
- FBX 內部細節（座標軸、單位、蒙皮權重上限）與 `ufbx` 對這批檔的相容性。
- 貼圖編碼器、音效後端在 Android 的實際狀況；所有 crate 版本都沒有用 cargo 實際解析。
- 3 支 baked 動補片與已匯入版本不一致，不知道遊戲內用的是哪一版。
- 16 支有綁定的 Mixamo 片沒有來源 FBX，匯出工具會從 UE 一併匯出；它們能否隨自製引擎散布沒有查，換成動補片之前不要對外發行含這些片的套件。
- 對等清單的每一項都來自讀程式碼，沒有實際執行遊戲驗證；測試只依檔名對應，沒有逐一讀斷言。
- 使用者提到「已有人成功實現」的案例還沒看到。網路上查不到公開的 Niagara Rust 重製專案。
