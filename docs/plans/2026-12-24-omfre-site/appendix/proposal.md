# 設計：用 Rust 讀遊戲資料生成官網（暫名 om-site）

本文件只是設計，沒有改任何檔、沒有建置。依據是三份唯讀調查（site／pipeline／gamedata），加上我自己補查的兩件事：
- `D:\omoba\omfre\crates\` 現有 19 個 crate，其中 `om-tools`（`crates\om-tools\Cargo.toml`）相依 om-render、om-vk、om-particles 等繪圖 crate，執行檔名是 `om-fx`。
- `D:\omoba\omfre\Cargo.lock` 裡沒有 maud、askama、minijinja、image、clap；有 `png`、`fast_image_resize`、`serde_json`。`D:\omoba\omb\Cargo.lock:1370` 有 maud（omb 的 gen-docs 在用）。

其餘沒有親自驗證的地方都標「假設」。

---

## 1. 目標與不做的事

**目標**
- 一個 Rust 執行檔，讀「和遊戲同一份」的內嵌內容資料，輸出一整個靜態網站資料夾（HTML、CSS、圖片），放到任何靜態主機就能用。
- 頁面格式比照參考官網 `D:\omoba\target\ref\nobugg_official`：語言選擇首頁、英雄列表（分三陣營）、英雄詳細頁（技能卡片）、裝備總覽、單一商店頁、感謝名單；共用頁首、導覽列、頁尾。
- 頁面上每個數值都能回溯到內容資料的欄位，頁尾印內容雜湊。

**不做**
- 不做動態部分：OpenResty／nginx、Lapis 路由、執行期模板、每次請求重讀檔、Redis、`update_redis.lua`。
- 不做勝率／選取率／禁用率（omoba 沒有資料來源）、Facebook 留言與讚按鈕、Google Analytics、justfont 雲端字型、禁選角工具（`banpick*.etlua`）。
- 不自動部署、不 push 到參考 repo、不連外。
- 不重寫參考站的正規表示式解析；omoba 不讀 KV 檔，讀已編譯的內容目錄。
- 不處理 omfx（歷史程式）。

**和既有 Lua 網站的關係（要先講清楚）**
omoba 已有 Lua 版靜態網站生成器：`D:\omoba\scripts\build_site.lua`（269 行）＋ `D:\omoba\scripts\site\`（pages.lua、catalog_reader.lua、text_render.lua、i18n.lua、ue_icons.lua、source_supplement.lua、style.css 等），輸出 `target/site`，紀錄是 512 頁（`docs\plans\2026-10-24-omfue-month-mvp\execution-status.md:2302、2395`）。這次的 Rust 版在功能上是它的改寫，差別是：
- 資料讀取改走 Rust 內嵌內容（`om_content::tooltip::TooltipCatalog::embedded()`），文字代換用遊戲內提示框同一段程式（`tooltip_text.rs`），不再另有一份 Lua 的 `text_render.lua`。
- 版面改比照參考官網。
Lua 版要不要退役，列在第 8 節給使用者決定；設計上先讓兩者並存，Rust 版輸出到不同資料夾。

---

## 2. 網站地圖與逐頁內容

### 2.1 輸出的網址結構

純靜態檔，全部用相對路徑，不帶 `/nobu` 前綴（參考站 `app.lua` 與 `app.moon` 的前綴不一致，靜態化時統一）。

| 輸出檔 | 對應參考站路由 | 參考 view |
|---|---|---|
| `index.html` | `/` | `views/index.etlua` |
| `{lang}/list_hero/index.html` | `/{lang}/list_hero` | `views/list_hero2.etlua` |
| `{lang}/hero/{編號}/index.html` | `/{lang}/hero/:hero` | `views/hero2.etlua` |
| `{lang}/equipment/index.html` | `/{lang}/equipment` | `views/equipment.etlua` |
| `{lang}/equipment/{商店}/index.html` | `/{lang}/equipment/:shopname` | `views/shop.etlua` |
| `{lang}/thanx/index.html` | `/{lang}/thanx` | `views/thanx.etlua` |
| `404.html` | `/*` 退回首頁 | — |
| `static/…` | `/nobu/static/` | — |
| `site-manifest.json` | （新增） | — |

- `{lang}` 第一版是 `zhtw`、`en`（沿用參考站代號，方便舊連結對應）。結構上保留 `zhcn`、`jp` 兩個位置。
- `{編號}` 用原作編號大寫 `A01`…`C25`，和參考站相同。omoba 的英雄 id（如 `tokugawa_ieyasu`）另外輸出一個轉址用的小檔 `{lang}/hero/{id}/index.html`（`<meta refresh>` 指向編號頁），**假設**使用者想要兩種網址都通；不要的話拿掉即可。
- 每個資料夾用 `index.html`，所以連結寫成 `hero/A01/` 這種乾淨網址，任何靜態主機都能用。

### 2.2 首頁（語言選擇）

| 參考站區塊 | omoba 能不能填 |
|---|---|
| 黑底、主視覺 `static/pic/nobu.png` 當背景 | 圖要換：改用 omoba 自己的主視覺。**假設**先用 `gen-loading-*.png` 其中一張立繪或純色底，等使用者指定 |
| 「語言選擇」標題＋四個語言連結 | 能填，只列實際有的語言（zhtw、en） |
| Open Graph／Twitter 卡片 meta | 能填標題與描述；`og:url` 需要網域（第 8 節） |
| 隱藏的 `#box`（給搜尋引擎） | 不照搬，改成正常的 `<meta name="description">` |

### 2.3 英雄列表

| 參考站區塊 | omoba 資料來源 | 狀態 |
|---|---|---|
| 三個陣營滿版區塊（織田／聯合／中立） | 編號字母 A／B／C（`hero_sources.lua`） | 能填 |
| 每陣營依編號遞增列出 | `HERO_PLAYABLE_IDS` 過濾 `variant_of` 為空的本尊，依 `hero_source_ref` 編號排序 | 能填 |
| 列不列由「該語言的英雄名稱表」決定 | 改由資料決定：預設列 `listed_on_site = true` 的 75 位；`--all-heroes` 列全部 97 位 | 能填，規則改了 |
| 英雄卡片：頭像＋名字 | 名字 `hero_display`；英文名從 v3 文件 `hero.text.en.name`；頭像見第 3.4 節 | 中文能填；**英文名不在 `V3_CATALOG_JSON` 的 heroes 列，要補一個出口**（工作包 W1） |
| 陣營大字標題兩個字＋「Champion List」 | 介面字串表 | 能填 |
| 每 3 個一組的斜排、翻頁鍵 | 樣式與一小段腳本 | 能做 |

### 2.4 英雄詳細頁

每個編號一頁，把本尊、`_old`、`_v20` 三套技能放在同一頁的不同卡片，對應參考站「版本：16」「版本：11」兩張卡片。

| 參考站區塊 | omoba 資料來源 | 狀態 |
|---|---|---|
| 橫幅＋英雄名大標 | `hero_display`／英文名 | 能填 |
| 橫幅副標「+ 織田軍」（參考站寫死、不分陣營） | 由編號字母決定陣營 | 能填，順便修掉參考站的錯 |
| 英雄預覽影片（YouTube） | 無資料 | **填不了**：預設不輸出這張卡片；保留一個可選的補充資料檔 `site/videos.toml`（編號→版本→語言→網址），有才顯示 |
| 技能說明「版本：16」 | 本尊的 `TooltipCatalog::hero_abilities(hero)` ＋ `describe(entry, lang, TextLevel::default(), None)` | 能填 |
| 技能說明「版本：11」 | `<id>_old` 變體（85 位有） | 能填；沒有變體就不輸出卡片（參考站會出空卡片，不照抄） |
| （參考站沒有）「版本：20」 | `<id>_v20` 變體（10 位有） | 能填，多一張卡片 |
| 技能標題「W 東照權現」 | 鍵位用 omoba 的 Q／W／E／R／D／F；v3 的 `source_id`（如 `B01W`）可取原作鍵位 | 能填。**假設**顯示 omoba 鍵位，原作代號放在 `title` 屬性；列在第 8 節 |
| 技能圖示 100×100 | `hud-assets-v1.json` kind=ability | 大多能填；缺的用佔位圖 |
| 四個膠囊：冷卻、耗魔、施法範圍、施法距離 | v3 `info`：cooldown、mana_cost、aoe_radius、cast_range | 能填，有值才顯示 |
| （參考站沒有）施法前搖、需要等級、引導時間、充能 | v3 `info`：cast_point、required_level、channel_time、charges_max、charge_restore | 能填，同一排膠囊接著放 |
| 各等級數值「16/14/12/10」 | v3 `values[].ranks`，`describe` 等級 0 會列出每一級 | 能填，格式一致 |
| 說明文字（參考站是手寫 HTML，數值寫死） | `TooltipDocument.body` 的 `TextRun` 轉成 `<span>`；數值由模板代換，不會和資料不同步 | 能填，而且比參考站可靠 |
| 屬性行（參考站沒有） | `TooltipDocument.stats` | 能填 |
| 勝率統計 | 無 | **不做** |
| Facebook 留言 | 無 | **不做** |
| （參考站沒有）英雄基本數值表 | `hero_stats`、`hero_source_stats`、`level_growth` | 能填。參考站沒有這一區；**假設**加一張「基本數值」卡片放在技能前面，可用 `--no-hero-stats` 關掉 |
| （參考站沒有）背景故事 | `HeroDefinition.background`，沒有進編譯後查詢 | 第一版不放 |

### 2.5 裝備總覽與商店頁

| 參考站區塊 | omoba 資料來源 | 狀態 |
|---|---|---|
| 橫幅「Equipments」／商店名 | 介面字串表；商店名 | 能填 |
| 12 個商店各一張卡片 | `omfue\Content\Omoba\UI\item-categories-v1.json`（177 件、14 個分類） | 能填。分類數是 14 不是 12，照 omoba 的；分類的顯示名稱**假設**該 json 有，沒有就在介面字串表補 |
| 商店內道具順序照 `shops.txt` | 照 `item-categories-v1.json` 的列出順序 | 能填 |
| 道具名、圖示 | `MobaItemConst.name`、`TooltipCatalog::item(id)`、`hud-assets-v1.json` kind=item | 能填；只列 `in_shop()` 的 158 件 |
| 膠囊：價格、冷卻、耗魔、施法範圍、施法距離 | v3 `info`：cost、cooldown、mana_cost、aoe_radius、cast_range | 能填 |
| 說明（參考站手寫「智慧+10」） | v3 屬性行（20 種）＋ body | 能填，數值來自資料 |
| 配方（參考站明確跳過，`read_item.lua:17`） | `MobaItemConst.recipe`（90 件有）、info `recipe_cost` | 能填。**假設**加一行「合成：A＋B＋卷軸 N 金」，材料名連到該道具在商店頁的錨點；這是超出參考站的部分 |
| `equipment` 頁商店順序不固定（`pairs`） | 固定照分類檔順序 | 修掉 |

每個道具給 `id="item-<id>"` 錨點，配方連結與將來的單一道具頁都靠它。第一版不做單一道具詳細頁（參考站也沒有）。

### 2.6 感謝名單

參考站內容全部寫死在 view。omoba 沒有對應資料。做法：讀一個手寫檔 `site/thanx.toml`（分類＋名單，每語言一份文字），檔案不存在就不輸出這頁、導覽列也不出現這一項。名單內容要使用者提供。

### 2.7 共用頁首、導覽列、頁尾

| 參考站 | omoba |
|---|---|
| 語言下拉（切換後停在同一頁，`views/nav.etlua:6-9`） | 能做：每頁知道自己在語言資料夾下的相對路徑，換語言前綴即可。目標語言沒有該頁時連到該語言的英雄列表 |
| 出場英雄、裝備道具（下拉列出商店）、Logo、感謝名單 | 能做；Logo 要換成 omoba 自己的 |
| 導覽列文字只有兩項有翻譯，其餘寫死繁中 | 全部走介面字串表，修掉 |
| 手機版漢堡選單、語言浮層 | 能做，用原生 JS 重寫，不用 jQuery 1.2.6 |
| 頁尾：三欄陣營英雄文字連結 | 能填 |
| 頁尾版權「©2017 WL、damody」 | 文字由設定檔提供；**新增**一行「內容雜湊＋內容版本＋生成時間」 |
| Facebook 讚、GA、Google Fonts、justfont | 不放；字型改用系統字型堆疊，離線也能看 |

---

## 3. 架構

### 3.1 crate 放哪

**建議：在 omfre workspace 新增一個 crate `D:\omoba\omfre\crates\om-site\`，產出獨立執行檔 `om-site`。**

理由：
- 資料讀取層要用的 `om-content`（`tooltip.rs`、`tooltip_text.rs`、`ability_rules`）就在 omfre workspace，放同一個 workspace 才能保證和遊戲用同一個版本的程式與同一份內嵌資料。
- 不做成 `om-tools` 的子指令：`om-tools` 相依 om-render、om-vk、om-particles、om-platform（`crates\om-tools\Cargo.toml`），官網生成器不需要繪圖，掛進去會讓它在沒有顯示卡的機器（例如將來的 CI）也要編繪圖堆疊，建置時間也長。
- 不放主 repo 根目錄：主 repo 沒有 om-content，放那裡就得重複一份代換邏輯，正是這次要避免的。
- 不放 omb 的 gen-docs 旁邊：那是給開發者看的 TD 文件，還要載入 `base_content.dll`，官網不需要。

**相依**
- `om-content`（提示框目錄、文字代換、信長地圖資料）
- `omoba-template-ids`，開 `compiled-content-only` feature（`om-tools` 的 dev 相依已經這樣用）：英雄數值、道具常數、`GAME_RULES`
- `omoba-content-model`（型別）
- `maud`（HTML）、`serde`／`serde_json`（manifest 與補充資料）、`toml`（設定檔，**假設** omfre lock 裡已有；沒有就用 json）、`png`＋`fast_image_resize`（omfre lock 裡已有，縮圖用）、`sha2`（資產雜湊，**假設**已有）
- 命令列解析：omfre lock 裡沒有 clap。指令很少，**建議手寫參數解析**，不新增相依。
- 不相依 `om-ui`：它內嵌了 `hud-assets-v1.json`（`om-ui\src\hud\catalog.rs:56`），但 om-ui 會拉進繪圖相依。改成 om-site 自己 `include_str!` 同一個檔。若之後想共用 `IconKind`，把那段搬到 om-content（另一個工作包，不在第一版）。

**程式切分**
```
crates/om-site/
  src/main.rs          參數解析、呼叫 lib
  src/lib.rs           build(config) -> BuildReport
  src/model.rs         SiteModel：頁面要用的全部資料（純資料，可序列化）
  src/load.rs          從內嵌內容建 SiteModel；套用覆寫
  src/icons.rs         挑圖規則、縮圖、佔位
  src/i18n.rs          介面字串表、語言代號對照
  src/render/{layout,index,hero_list,hero,equipment,thanx}.rs   maud 模板
  src/text.rs          TextRun -> HTML
  src/check.rs         連結、缺圖、HTML 結構、數值比對
  src/emit.rs          寫檔（先寫暫存資料夾，全部成功才換上）
  assets/style.css、site.js、placeholder-*.png
  tests/
```
`model.rs` 是唯一的中介結構，對應參考站的 `hero[代號]`／`newequiment[商店]` 兩張表：
- `HeroPage { code, faction, names: {lang→str}, portrait, stats, kits: [Kit { version: 16|11|20, hero_id, abilities: [AbilityCard] }] }`
- `AbilityCard { id, source_id, key, names, icon, info: [(欄位, 各級字串)], stats, body: {lang→Vec<TextRun>} }`
- `Shop { id, names, items: [ItemCard] }`、`ItemCard { id, names, icon, info, stats, body, recipe }`

渲染層只吃 `SiteModel`，不直接碰內容 crate，測試可以餵假資料。

### 3.2 資料讀取層

- 一律讀內嵌資料：`TooltipCatalog::embedded()`、`omoba_template_ids` 的 `HERO_PLAYABLE_IDS`、`hero_stats`、`hero_source_stats`、`hero_source_ref`、`MOBA_ITEM_CATALOG`、`GAME_RULES`。這些是編譯進執行檔的，和同一次建置的遊戲是同一份。
- **內容雜湊**：用啟動檢查同一個 `OM_CONTENT_CATALOG_DATA_HASH` marker（AGENTS.md E125 那個）。**假設** omoba-template-ids 或 om-content 有公開這個常數；調查裡看到的值是 `1c566b2a3d7ad73b`。若沒有公開常數，W1 補一個 `pub const`。
- **內容版本**：`omoba-core/src/scripting/handshake.rs` 的 `SCRIPT_BEHAVIOR_VERSION`。om-site 不相依 omoba-core 的話，由 Lua 包裝在呼叫時讀出、用 `--behavior-version` 傳入；**假設**這樣比多拉一個相依划算。
- 兩個值寫進每頁頁尾與 `site-manifest.json`。
- **要補的出口（W1）**：
  1. 英雄英文名：加進 `V3_CATALOG_JSON` 的 heroes 列（`omoba-template-ids\build.rs:385-401`），或在 `TooltipCatalog` 加 `hero_name(hero, lang)`。
  2. 英雄編號→陣營、`listed_on_site`：`hero_source_ref` 已有編號；`listed_on_site` 目前只在 `hero_sources.lua`，要進編譯後資料。
  3. `variant_of`：確認編譯後查得到（`HeroDefinition` 有此欄位，調查沒確認查詢函式）。
  這些改動碰到 `omoba-template-ids` 與 `scripts/lua_data`，是 live 輸入，要走 `land_to_live`；只加展示用欄位、不影響模擬，**不需要**加 `SCRIPT_BEHAVIOR_VERSION`，但要跑 `scripts\check_script_version.lua` 確認。
- 補充資料（影片、感謝名單、站台文字）放 `D:\omoba\site\`（新資料夾，手寫 toml），不混進遊戲內容。

### 3.3 模板方式

| 方案 | 優點 | 缺點 |
|---|---|---|
| askama（編譯期模板檔） | 模板是獨立 HTML 檔，設計師好改；編譯期檢查 | 新相依、proc macro 較重；omfre 與 omb 的 lock 都沒有，離線建置要先備好 |
| minijinja（執行期模板） | 模板可熱改、不必重編 | 型別錯誤到執行才知道；新相依；欄位打錯會靜默輸出空字串，和「數值逐欄相同」的驗收相衝 |
| maud（Rust 巨集寫 HTML） | 編譯期檢查、預設跳脫、沒有模板檔要打包；**omb 的 gen-docs 已在用**（`omb\Cargo.lock:1370`），本機 cargo 快取應該有（假設，沒有逐一確認快取檔） | 改版面要重編；HTML 寫在 Rust 裡 |
| 手寫字串 | 零相依 | 容易漏跳脫、難維護 |

**選 maud。** 理由：repo 已有先例與可參考的寫法（`omb\src\bin\gen_docs_lib\`）；預設跳脫可避開參考站「原樣輸出 HTML」的問題；頁面種類只有六種，改版面重編可以接受；樣式放獨立的 `style.css`，調外觀不必重編。Rust 1.95 沒有相容問題（maud 是一般 proc macro；**假設**沿用 omb lock 的同一版，W0 先確認 `cargo fetch --offline` 過得了，過不了就退回手寫字串加一個小的跳脫函式，介面不變）。

說明文字不走模板：`text.rs` 把 `TextRun` 轉成 `<span class="v">`（數值）、`<span class="dmg-physical">` 等，全部跳脫。參考站的 `<font color>` 不沿用。

### 3.4 靜態資產

**圖示來源**：`D:\omoba\omfue\Content\Omoba\UI\` 的原始 PNG（不讀 `.omp`，那是壓過的 GPU 格式），依 `hud-assets-v1.json`（1,491 列）查。

**挑圖順序**照 `scripts\site\ue_icons.lua:1-7`：手工美術 → 原作 nobu 圖 → 生成圖 → 佔位圖。用 `--icon-policy` 可改成「只用自家圖」（跳過 nobu 圖），對應第 8 節的版權決定。

**轉檔與縮圖**
- 英雄頭像：輸出 64×64 與 128×128（列表顯示 32px 高，給兩倍密度）；來源有 128、256、1254 幾種尺寸。
- 技能與道具圖示：輸出 100×100 與 200×200（頁面顯示 100×100）。
- 橫幅與陣營背景：見第 4 節。
- 格式：第一版只輸出 PNG（`png`＋`fast_image_resize` 已在 lock）。WebP 要新相依，列為之後的選項。
- 檔名用內容雜湊前 8 碼：`static/icon/ability/<id>.<hash8>.png`，可以設長效快取，也讓「資料變了才重寫」好做。
- 只複製有被頁面引用的圖，不把 481 MB 整包搬過去。

**缺圖**：`hud-assets-v1.json` 的 `nobu-icons-v1.json` 有 192 列佔位（英雄 29、技能 143、道具 20）。缺圖時用 om-site 自帶的三張佔位圖（英雄／技能／道具各一），並記進 `BuildReport.missing_icons`。預設缺圖只是警告；`--strict` 時缺圖算失敗。

### 3.5 多語言

- 現有語言：zh_TW 與 en（`om_content::tooltip::Language` 只有 `ZhTw`、`En`；1,029 個技能與道具條目兩語都齊）。第一版就做這兩種。
- 結構：`SiteLang { code: "zhtw", html_lang: "zh-Hant", content: Language::ZhTw }` 的清單；`names`／`body` 都是語言→內容的表；介面字串表 `i18n.rs` 比照 `langtext.lua` 的 35 個鍵（cd、mana、radius、range、cost、version、abilityinfo、oda_army…），並補上參考站寫死的導覽文字。來源先抄 `scripts\site\i18n.lua` 已有的，欄位標籤直接用 `tooltip.rs:517-540` 的 `info_label`／`stat_label`，和遊戲內一致。
- 缺字：遊戲端規則是缺英文退回中文，om-site 照做並在 `BuildReport.fallbacks` 記一筆；`--strict` 時退回算失敗。
- 加簡中／日文時要做的事：`Language` 加列舉值、v3 文件加文字、`SiteLang` 清單加一列。參考 repo 的 `addon_schinese2.txt`／`addon_japanese2.txt` 是原作文字，數值和 omoba 現行版不保證一致，**不建議直接匯入**。

### 3.6 輸出與部署

```
target/om-site/<輸出名>/
  index.html  404.html  site-manifest.json  build-report.json
  zhtw/{list_hero,hero/A01,equipment,equipment/<商店>,thanx}/index.html
  en/…
  static/css/style.<hash8>.css  static/js/site.<hash8>.js
  static/icon/{hero,ability,item}/…  static/image/…
```
- 預設輸出到 `D:\omoba\target\om-site\site\`（`target/` 不進版控，符合清理原則；和 Lua 版的 `target/site` 分開）。
- 寫檔流程：先寫到 `…\site.tmp-<pid>\`，檢查全過才整個換上，失敗時舊站不動。
- **確定性**：同一份內容雜湊＋同一份補充資料＋同一版 om-site，輸出要逐位元組相同（排序固定、不用雜湊表的走訪順序）。生成時間只寫進 `site-manifest.json` 與頁尾一個欄位，`--no-timestamp` 可關掉以便比對。
- 部署：只產生資料夾。放哪裡（GitHub Pages、物件儲存、自己的 nginx）由使用者決定後手動做；工具不含上傳指令。

---

## 4. 樣式

**比照到什麼程度**：版面結構、class 名稱、配色、斷點比照參考站，CSS 重新寫一份，不直接複製 `static/css/style.css`。

- class 沿用：`container full-height factionN`、`wrapper`、`column-2`／`column-8`、`champion-list clN`、`champion-box`、`champion-name`、`champion-banner first-layout`、`champion-info`、`champion-title`、`ver`、`ability-list`、`ability-name`、`ability-box`、`ability-info`、`item-info-list-title`／`-value`、`item-dec`、`quick-link ql-N`、`copyright`、`menu-list`、`menu-line`、`lng-switcher`、`item-menu`。這樣對照參考站時一目了然。
- 配色用 CSS 變數：主色 `#772e25`、強調 `#c44536`、輔色 `#197278`、深色 `#283d3b`、淺膚 `#edddd4`、卡片 `#fff`、頁面底 `rgba(0,0,0,0.05)`；陣營邊框色 `#c44536`／`#197278`／`#473B39`。
- 元件尺寸照調查：頁首高 50px、捲動 50px 後變白底縮小；內容卡片寬 90%、內距 60/30/40、陰影 `2px 2px 10px rgba(0,0,0,0.1)`；膠囊標籤圓角 30px、數值以 `margin-left:-20px` 相連；說明文字 16px、行高 2em、左內距 130px。
- 斷點照參考站：1180、960、640、480、360。合併成一個 CSS 檔用 `@media`，不分三個檔。
- 字型：`'Noto Sans TC', 'Noto Sans', system-ui, sans-serif`，不從外部載入；標題的 `Playfair Display SC` 改用系統襯線字。
- 腳本：一個原生 JS 小檔（頁首捲動、兩個下拉、手機選單、翻頁鍵），不用 jQuery、不用 fancyBox（現行 view 本來就沒用）、不用 Bootstrap。
- 修掉的地方：英雄頁副標不分陣營寫死「織田軍」、導覽列文字寫死繁中、空的 11 版卡片、說明文字不跳脫。

**為什麼不直接複製 CSS 與圖片**：參考 repo 沒有 LICENSE 檔；作者之一是使用者本人（damody），但版權列的是「WL、damody」兩人，版面與圖片素材的歸屬我沒辦法從 repo 確認。重寫一份 CSS 成本不高（原檔約六百多行），又能順便合併斷點、拿掉沒用到的樣式（`.st-box`、`.item-note` 等）。若使用者確認可以直接用，改成複製也行，生成器不受影響。

**參考站裡不要搬的東西**

| 檔案 | 原因 | 替代 |
|---|---|---|
| `static/pic/spellicons/` 根目錄 294 張、`dota2/` 32 張 | 檔名是 Dota 2 內建技能名（如 `antimage_blink.png`、`meepo_earthbind`），很可能是 Valve 的圖示 | 用 `omfue\Content\Omoba\UI` 篩過的那批（`import_nobu_icons.lua` 已排除指向 Dota 內建圖示的） |
| `static/image/logo-dota2.png` 與 favicon 組、`manifest.json` | 帶 Dota 2 字樣／商標 | omoba 自己的 Logo（要使用者提供或指定） |
| `static/pic/nobu.png`、`bg-oda.png`／`bg-unite.png`／`bg-neutral.png`、`bg-*2.jpg`、`bg-*-mb.jpg`、`bg-champion1-1.jpg`、`bg-item1.jpg` | 來源不明，可能含遊戲截圖或第三方素材；我沒有打開這些圖看內容 | 第一版用 CSS 漸層加陣營色；之後換成 omoba 立繪（`gen-loading-*.png`，832×1248）裁切或實機截圖 |
| 國旗 gif | 來源不明 | 文字標示語言，不用國旗 |
| 頁面標題「Dota2 信長之野望」等字樣 | 商標 | 站名由設定檔提供 |
| `static/fancyBox/` | 現行頁面沒用到 | 不搬 |
| GA 代碼、Facebook App ID、justfont 帳號 | 是原站的帳號 | 不搬 |

**omoba 這邊的圖也要注意**：`nobu-*.png` 527 張是原作自製圖，授權沒有文件；`asset-ledger.md:312-317` 三項未決（Tripo 商用、Mixamo、FlowHMR 非商業）影響的是模型與動作，官網若放實機截圖或影片就會碰到。所以第一版不放截圖與影片，圖示來源用 `--icon-policy` 控制。

---

## 5. 和其他計畫的關係

**資料變了自動重新生成**
- om-site 是純函式：輸入是執行檔裡的內嵌內容＋補充資料夾，輸出是資料夾。「資料變了」等於「內容雜湊變了，om-site 執行檔被重建」。
- Lua 包裝 `scripts\build_om_site.lua` 負責：比對現有 `site-manifest.json` 的 `content_hash`、`generator_version`、補充資料雜湊，相同就直接回報「已是最新」；不同才建置並執行。不做常駐監看程式。
- 比照 E190：包裝先確認 om-site 執行檔不比 cargo dep-info（`om-site.d`）列的來源舊，舊就重建。
- **假設**之後要在內容 land 之後自動觸發，掛在哪個流程由巡檢決定，這份設計不動 `land_to_live`。

**內容雜湊顯示在頁尾**
每頁頁尾一行小字：`內容 1c566b2a3d7ad73b · 行為版本 N · 生成器 0.1.0 · 2026-12-24`。同樣的值在 `site-manifest.json`，另含每個輸出檔的 SHA-256、頁數、缺圖清單。玩家回報「官網數值和遊戲不一樣」時，先比這個雜湊。

**編輯器的 MCP**
加兩個工具（掛在哪個 MCP 伺服器，**假設**是編輯器計畫那一個；`omb-mcp` 是唯讀查詢的 KCP 伺服器，`site_status` 可以放那裡，會寫檔的兩個不適合）：
- `site_build { langs?, out?, strict? }` → 回傳 `build-report.json` 的內容（頁數、耗時、缺圖、退回語言、檢查結果、內容雜湊）。
- `site_preview { page }` → 回傳某一頁的 HTML 路徑與 `file://` 位址，不啟動伺服器。全站用相對路徑，直接開檔就能看。若編輯器之後需要 HTTP 預覽，再另外決定，不在第一版。
- `site_status` → 現有輸出的內容雜湊和目前內嵌內容是否一致。
這三個都只是呼叫 `om_site::build`／讀 manifest，邏輯不重複。

**熱重載的資料覆寫**
- om-site 的 `load.rs` 分兩步：先建內嵌的 `SiteModel`，再套用可選的覆寫來源（`--overlay <路徑>`）。覆寫格式**假設**沿用熱重載計畫定的格式；那個格式我沒有查，W5 開工前要對齊。
- 用了覆寫的輸出一律標成預覽：頁首加一條「預覽：含未發佈的資料覆寫」，頁尾雜湊後面加 `+overlay:<覆寫雜湊>`，`site-manifest.json` 的 `preview = true`。Lua 包裝拒絕把 `preview = true` 的輸出放到正式輸出位置。
- 這樣企劃在編輯器改一個技能數值，就能用 `site_preview` 看官網那一頁長怎樣，但不會誤發佈。

---

## 6. 命令列介面與 Lua 包裝

**Rust 執行檔 `om-site`**
```
om-site build  --out <資料夾> [--lang zhtw,en] [--site-data <資料夾>]
               [--icons-root <omfue/Content/Omoba/UI>] [--icon-policy all|own-only]
               [--all-heroes] [--no-hero-stats] [--base-url <網址>]
               [--behavior-version N] [--overlay <路徑>] [--strict] [--no-timestamp]
om-site check  --out <資料夾>          只跑檢查（連結、缺圖、HTML 結構、manifest 雜湊）
om-site dump   --json                  印出 SiteModel（給驗收比對與除錯）
om-site hash                            印出內嵌內容雜湊
```
結束代碼：0 成功、1 檢查失敗、2 參數或輸入錯誤。報告寫 `build-report.json`，同時印一行摘要。

**Lua 包裝**（工作流程邏輯一律 Lua；不加根目錄 `.bat`、不加 PowerShell／Python）
```
tools\lua\lua.exe scripts\build_om_site.lua [--out DIR] [--lang zhtw,en] [--strict] [--force] [--check-only] [--overlay PATH]
```
做的事：
1. 讀 `SCRIPT_BEHAVIOR_VERSION`。
2. `cargo build --manifest-path omfre\Cargo.toml -p om-site --release`（尊重 `CARGO_TARGET_DIR`／`OM_RUST_RUN_BINARIES`；設 `CARGO_INCREMENTAL=0`）。
3. 比對 manifest，沒變且沒有 `--force` 就跳過。
4. 呼叫 `om-site build`，輸出到新資料夾，確認 exit 0 才換上（比照「回歸要看 exit code」）。
5. 印頁數、耗時、缺圖數、內容雜湊。
不需要 live_match 或 performance 鎖（不啟動遊戲程序）。建置要不要拿 build lock，**假設**比照其他 cargo 建置腳本的做法，W0 確認。

驗收用的第二支：`scripts\check_om_site.lua`（呼叫 `om-site check` 與數值比對測試）。

---

## 7. 分階段工作包與驗收

| 工作包 | 內容 | 可量測的驗收 |
|---|---|---|
| **W0 骨架** | 新 crate `om-site`、手寫參數解析、`hash`／`dump`、Lua 包裝骨架；確認 maud 離線可建 | `cargo build -p om-site --offline` exit 0；`om-site hash` 印出的值等於同次建置遊戲的 `OM_CONTENT_CATALOG_DATA_HASH`；`dump --json` 的英雄數 = 192 個可選 id、歸成 97 個編號 |
| **W1 資料出口** | 補英雄英文名、`listed_on_site`、`variant_of`、內容雜湊常數（經 `land_to_live`） | `check_live_consistent.lua` 過；`check_script_version.lua` 過；97 個編號都有中文名，英文名缺的列出清單（目標 0） |
| **W2 資料層** | `SiteModel`、`load.rs`、圖示挑選 | 單元測試：97 位英雄、`_old` 85、`_v20` 10 歸到正確編號；上架道具 158、有配方 90；每個技能卡片的 info 欄位數與 v3 `info` 相同 |
| **W3 英雄列表＋英雄頁** | maud 模板、`text.rs`、CSS、腳本 | 每位列出的英雄（預設 75；`--all-heroes` 97）×每語言都有一頁；頁數 = 預期值（寫死在測試裡）；每頁技能卡片數 = 該英雄技能格數（4 格 135、5 格 58、6 格 8、3 格 1 的分布吻合） |
| **W4 裝備與商店頁** | 含配方行 | 商店頁數 = 分類數（14）×語言數；158 件上架道具每件至少出現在一個商店頁；配方連結全部指得到錨點 |
| **W5 檢查器** | `check.rs`、`check_om_site.lua` | 見下方「全站驗收」 |
| **W6 首頁、感謝名單、404、頁尾雜湊、manifest** | 補充資料檔 | 頁尾雜湊字串出現在每一頁；`site-manifest.json` 列的每個檔 SHA-256 與實際相同 |
| **W7 MCP 工具與覆寫** | `site_build`／`site_preview`／`site_status`、`--overlay` | 帶覆寫改一個冷卻值 → 該頁數值改變、頁首有預覽標示、manifest `preview = true`；不帶覆寫重建 → 輸出與先前逐位元組相同 |

**全站驗收（W5 完成後每次建置都跑）**
1. **數值逐欄相同**：測試把每頁 HTML 裡帶 `data-field="<條目 id>:<欄位>"` 的節點讀回來，和 `TooltipCatalog`／`omoba_template_ids` 直接查到的值逐一比對。目標：不一致 0 筆。涵蓋欄位：技能與道具的每個 info 欄位（技能 cooldown 688、mana_cost 657、cast_point 545、cast_range 385、aoe_radius 293、required_level 201、channel_time 47…；道具 cost 158、cooldown 103、recipe_cost 88…）與英雄基本數值。
2. **文字代換一致**：用 `docs\character_pipeline\schema\v3-text-render-vectors.lua` 的測試向量驗 om-site 輸出的純文字（去標籤後）與 `TooltipDocument.plain()` 相同。
3. **沒有壞連結**：全站每個 `href`／`src` 都指得到輸出資料夾內的檔或錨點。目標 0。
4. **沒有缺圖**：每個 `<img>` 檔案存在、能解碼、尺寸符合規格。佔位圖數量印在報告裡並和上一次比較；`--strict` 下佔位圖數必須 ≤ 基準值（**假設**初始基準就是目前的 192 列佔位換算出來的數，由第一次建置定下）。
5. **HTML 驗證**：自帶的結構檢查（標籤成對、`id` 不重複、每頁有 `<title>`、`<html lang>` 正確、`<img>` 有 `alt`）目標 0 錯誤。完整的 W3C 驗證需要外部工具，列為可選，不在自動流程裡。
6. **生成時間**：資料載入＋渲染全站（約 2×(75+14+3)+1 ≈ 185 頁，`--all-heroes` 約 230 頁）目標 2 秒內；含縮圖的第一次建置目標 30 秒內，圖沒變的重建目標 5 秒內。實際數字第一次量到後寫回這張表，這三個是**假設**的目標。
7. **確定性**：同輸入連續建兩次，`--no-timestamp` 下整個資料夾逐位元組相同。
8. **輸出大小**：報告印總大小；目標 50 MB 以內（只複製被引用的圖）。
9. **不外連**：全站 HTML／CSS／JS 裡沒有 `http://`／`https://` 的資源引用（`og:url` 與選填的影片嵌入除外）。目標 0。
10. **和參考站對照**：人工項目。取德川家康（A01）英雄頁、一個商店頁、英雄列表，和參考站同頁並排截圖給使用者看；這項不能自動判定。

---

## 8. 風險與要使用者決定的事

**要使用者決定**
1. **Lua 版網站的去留**：`scripts\build_site.lua` 已能產 512 頁（含改版說明、手冊）。Rust 版是取代它、還是兩者並存各做各的？建議先並存，Rust 版驗收過後再決定。
2. **網站範圍**：第一版只做英雄、道具、感謝名單（比照參考站）。要不要加：地圖（`MOBA_MAPS` 有 4 張，3 張是訓練用）、遊戲規則／經濟（`GAME_RULES`）、狀態效果查詢（960 個有說明）、召喚師技能與飾品（目前都是 `training_*`）、新聞／改版說明（Lua 版有 changelog）、下載頁。建議第二版再加規則頁與改版說明，訓練用內容不上官網。
3. **列哪些英雄**：預設只列 `listed_on_site = true` 的 75 位，還是 97 位全列？測試英雄（10 個 `test_only`）一律不列。
4. **英雄頁的版本卡片**：一頁放 16／11／20 三套（建議，貼近參考站），還是每個變體各一頁？
5. **技能鍵位**：顯示 omoba 的 Q／W／E／R，還是原作的 W／E／R／T？建議 omoba 的。
6. **超出參考站的區塊**：英雄基本數值表、道具配方，要不要放？建議都放。
7. **語言**：先做繁中＋英文。簡中、日文要不要排入（需要翻譯來源，原作語系檔數值不保證一致）？
8. **站名、Logo、版權列文字、感謝名單內容**：需要使用者提供。「Dota2 信長之野望」字樣與 `logo-dota2.png` 不建議沿用。
9. **圖片版權**：`nobu-*.png`（527 張原作自製圖）能不能上公開官網？不能的話用 `--icon-policy own-only`，那些位置會落到生成圖或佔位圖，佔位數會上升。
10. **是否沿用參考站的樣式檔與背景圖**：建議重寫 CSS、背景先用漸層。若使用者確認那些素材可用，改成複製很容易。
11. **網域與部署**：放哪個主機、網址前綴（影響 `og:url` 與 `--base-url`）、誰來上傳。工具不自動部署。
12. **影片、勝率**：要不要準備資料來源？沒有就不出現這兩區。

**風險**
- **英文名與 `listed_on_site` 不在編譯後資料**：W1 要改 `omoba-template-ids` 與 lua_data，是 live 輸入，得走 `land_to_live` 並和其他 session 協調。若卡住，替代做法是 om-site 暫時用 `include_str!` 讀一份由 Lua 匯出的 json，但那就不算「同一份內嵌資料」，要在報告裡標明。
- **`variant_of` 與內容雜湊常數是否已公開**：調查沒確認，W0 第一件事要查。
- **maud 離線可得性**：omfre 的 lock 沒有 maud；本機快取有沒有對應版本我沒確認。退路是手寫字串。
- **圖示缺口**：192 列佔位，其中技能 143。官網上佔位圖比遊戲內顯眼，可能要另排補圖。
- **omfre 是另一批 session 正在動的 workspace**：新增 crate 要改 `omfre\Cargo.toml` 的 members 與 `Cargo.lock`，要先通知巡檢，照 submodule 提交流程（先在 omfre commit／push，再 bump gitlink）。
- **覆寫格式未定**：W7 依賴熱重載計畫的格式，那邊沒定之前只能先留介面。
- **參考站版面沒有實際跑起來看過**：版面描述全來自讀 view 與 CSS，重寫的 CSS 和原站可能有視覺落差，要靠第 10 項人工並排確認。
- **`item-categories-v1.json` 放在 `omfue/Content`**：官網生成器因此相依 UE 專案資料夾裡的檔。長期應該把商店分類搬進內容目錄；第一版先直接讀。

**這份設計沒有查的**
- `om_content` 與 `omoba_template_ids` 實際公開的函式簽名（只依調查裡列的行號）。
- `item-categories-v1.json`、`hud-assets-v1.json` 的實際欄位名。
- 熱重載與編輯器 MCP 兩個計畫的現況與介面。
- 本機 cargo 快取有沒有 maud；`toml`、`sha2` 是否已在 omfre 的 lock。
- 參考站背景圖與 Logo 的實際內容（沒有打開看）。
- omoba-status 這個 MCP 伺服器本次連線失敗，沒有用到它的資料。