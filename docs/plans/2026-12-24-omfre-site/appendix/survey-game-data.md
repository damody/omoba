## 先講最重要的三件事

1. **omoba 已經有一套「讀遊戲資料產生官網」的工具，但它是 Lua 寫的，不是 Rust。** 入口 `D:\omoba\scripts\build_site.lua`（269 行）加上 `D:\omoba\scripts\site\`（pages.lua 532 行、catalog_reader.lua、text_render.lua、i18n.lua、ue_icons.lua、source_supplement.lua、style.css 等共約 2,900 行）。它輸出靜態網站到 `target/site`，有 zh-TW 與 en 兩個語言資料夾、英雄頁、道具頁、商店頁、改版說明、手冊。`docs\plans\2026-10-24-omfue-month-mvp\execution-status.md:2302、2395` 記載重建結果是 512 頁；`:2735` 記載 site_build_test 2,315 項、site_text_render_test 105 項。這次要做的 Rust 版等於是它的改寫，頁面結構、文字代換規則、圖示優先順序都可以照抄。
2. **資料來源和參考官網是同一個原作。** omoba 的英雄、技能、道具來自 `history_nobu@f966720`（`D:\omoba\scripts\lua_data\templates\hero_sources.lua:5-8`），參考 repo 的 `npc/A_Oda、B_Unified、C_Neutral` 就是同一批 KV 檔。英雄編號 A01／B01／C01 在 omoba 裡原樣保留。
3. **Rust 端已經有專門給網站用的出口。** `omoba_template_ids::V3_CATALOG_JSON`（`D:\omoba\omoba-template-ids\build.rs:385-401`，註解寫明 "for UE tooltips and the website generator"），以及 `D:\omoba\omoba-template-ids\examples\export_content_catalog.rs`（把這份 JSON 寫成檔）。

以下數字取自 `D:\omoba\omfre\target\release\build\omoba-template-ids-347a60960b38e0fe\out\template_ids_gen.rs` 與 `...\om-content-2fdd18af45227ea4\out\manifest.json、presentation.json`（都是 2026-12-24 13:26 的建置產物，內容雜湊 `1c566b2a3d7ad73b`）。我沒有重新建置。

## (1) 各類資料的欄位與 Rust 讀法

**英雄**
- 型別：`omoba_content_model::HeroDefinition`（`D:\omoba\omoba-content-model\src\lib.rs:1110-1182`）：id、display_name、title、portrait、background、abilities（最多 6 格）、力敏智、primary_attribute、attack_range、base_damage、base_armor、base_hp、base_mana、move_speed、turn_speed、base_attack_time、health_regen、mana_regen、level_growth（`:1246`，三圍與攻擊、血、魔每級成長）、source_ref、test_only、variant_of。
- 編譯後查詢（`D:\omoba\omoba-template-ids\src\lib.rs:1877-1937` 與生成碼）：`hero_by_name`、`hero_display`、`hero_title`、`hero_portrait`、`hero_abilities`、`hero_stats`（`HeroStats`，`:1301`）、`hero_source_stats`（`HeroSourceStatsConst`，`:1270`，原作單位數值：三圍、成長、血、回血、魔、護甲、魔抗、攻擊上下限、攻擊間隔、射程、移速、轉身、索敵）、`hero_source_ref`、`hero_playable`，以及清單 `HERO_CATALOG_IDS`、`HERO_PLAYABLE_IDS`。
- 缺口：`background`（背景故事）沒有進編譯後的查詢函式；`title` 只有 93 位有值、多數是測試英雄；英文名不在 `V3_CATALOG_JSON` 的 heroes 列（只有 id、display_name、title、abilities），要從 v3 文件的 `hero.text.en.name` 取（例如 `D:\omoba\docs\character_pipeline\packages\saika_magoichi\v3.lua:11-14`）。「定位」欄位在正式英雄上沒有；陣營可由編號字母推得（A 織田、B 聯合、C 中立）。

**技能**
- 型別：`AbilityDefinition`（`lib.rs:22-123`）：id、display_name、icon、description、ability_type（active／ultimate／passive／toggle）、cast_type、target_type、max_level、levels（`AbilityLevel`，`:695`：required_hero_level、cooldown、mana_cost、cast_time、range）、extras、v3。
- 網站該讀的是 v3 區塊 `omoba_content_model::v3::V3Block`（`D:\omoba\omoba-content-model\src\v3.rs:24-58`）：values（每個數值有 name、unit、各級字串 ranks、raw、damage_type）、info（哪些值是冷卻、耗魔、施法距離等）、stat_lines、statuses、text（每語言 name、body、pieces、rendered）。
- 實際出現的 info 欄位：cooldown 688、mana_cost 657、cast_point 545、cast_range 385、aoe_radius 293、required_level 201、channel_time 47、charges_max 3、charge_restore 3。
- 最方便的讀法：`om_content::tooltip::TooltipCatalog::embedded()`（`D:\omoba\omfre\crates\om-content\src\tooltip.rs:153`），`ability(id)`、`hero_abilities(hero)`、`describe(entry, language, TextLevel::default(), None)`（`:236`，等級 0 會列出每一級）、`describe_hero(hero, language)`（`:277`，註解寫「選角畫面用」，等於一頁英雄的全部技能）。回傳 `TooltipDocument`（title、info、stats、body，`:101`），有 `plain()`。

**道具**
- `MobaItemConst`（`omoba-template-ids\src\lib.rs:605-641`）：catalog_id、id、name、cost、atk、hp、ms、armor、lifesteal、critical_chance、unique_passive、active、cooldown、mana_cost、consumable、charges、recipe、source_ref、test_only、modifiers。清單 `MOBA_ITEM_CATALOG`、`MOBA_ITEM_CATALOG_JSON`；`in_shop()` 判斷是否上架。
- 說明與屬性行同樣走 v3：`TooltipCatalog::item(id)`。道具 info 欄位：cost 158、cooldown 103、recipe_cost 88、mana_cost 61、cast_range 45、aoe_radius 37、cast_point 30。屬性行有 int、attack_damage、agi、str、armor、attack_speed 等 20 種。
- 商店分類：`D:\omoba\omfue\Content\Omoba\UI\item-categories-v1.json`（177 件、14 個分類，分類 id 如 weapons_armor、basics、misc、support，和參考 repo 的 `shops.txt`、`langtext.lua` 用同一組名稱）。

**飾品**：`TrinketConst`（`lib.rs:825-843`：名稱、說明、放置距離、次數、充能、持續、視野、偵測等），`TRINKET_CATALOG`、`trinket_by_name`。目前 2 個，id 都是 `training_*`。

**召喚師技能**：`SummonerSpellConst`（`lib.rs:784-792`：display_name、description、cooldown、target、operation），`SUMMONER_SPELL_CATALOG`、`summoner_spell_by_name`。目前 7 個（閃躍、復甦、護障、淨念、疾行、堅守、澄息），id 都是 `training_*_v1`。

**小兵與塔**：`creep_stats`／`creep_display`（`CreepStats`，`lib.rs:1386`：血、護甲、魔抗、攻擊、射程、移速、經驗、金錢）、`summon_stats`／`summon_display`、`tower_stats`／`tower_display`／`tower_upgrades`（`TowerStats`，`:870`）。注意 12 座 tower 是 TD 模式的塔；MOBA 的防禦塔、兵營數值在地圖資料裡。

**地圖**：`MOBA_MAPS`、`moba_map_by_name`（`MobaMapConst`，`lib.rs:94-131`：兵線、塔、兵營、主堡、泉水、出生點、商店、野怪營地、地形、草叢、邊界），另有 `moba_map_structure_stats`、`moba_map_first_wave_seconds`、`moba_map_minion_time_growth`、`moba_map_trees`。4 張：three_lane_training、three_lane_layered_training、three_lane_quick_training、nobu。信長地圖的地形與景物另在 `om_content::NobuTerrain::embedded()`、`nobu_scenery()`、`nobu_props()`。

**經濟規則**：`GAME_RULES`（`GameRulesConst`，`lib.rs:1013-1058`：起始金錢、定時給錢、賣出折價、最高等級、升級經驗表、依等級的復活秒數、小兵獎勵、擊殺獎勵、拆塔獎勵、投降規則），`ATTRIBUTE_RULES`（屬性換算），以及 `MOBA_HERO_KILL_GOLD` 等常數（`build.rs:146-163`）。

**狀態效果**：v3 的 `V3Status`（`v3.rs:107-144`：id、visibility、dispel、tags、states、values、text）。Rust 讀法 `TooltipCatalog::status(buff_id)`、`status_entry`、`entries()`。共 1,382 個，其中 960 個有說明文字（debuff 497、buff 458、隱藏 427）。

## (2) 數量

- **原作英雄 97 位**：A 36、B 36、C 25（`hero_sources.lua`），其中 75 位標 `listed_on_site = true`。
- **可選英雄 192 個** = 97 個現行版 + 85 個 `_old`（11 版技能組）+ 10 個 `_v20`。75 位有 2 套、12 位只有 1 套、10 位有 3 套。`HERO_PLAYABLE_IDS` 192、`HERO_CATALOG_IDS` 202（多出的 10 個是測試英雄，`test_only`，沒有 source_ref）。
- `D:\omoba\docs\character_pipeline\packages` 實際有 **194** 個資料夾：192 個英雄加 `hero_example`、`hero_smoke_astral_ranger`。85 個名稱含 `_old`。`_old` 與 `_v20` 是獨立英雄 id（例如 `tokugawa_ieyasu_old`），以 `variant_of` 指回本尊。
- 技能：內容目錄 907 個；帶 v3 說明的 871 個（active 509、ultimate 175、passive 165、toggle 22）。英雄技能格數：4 格 135 位、5 格 58 位、6 格 8 位、3 格 1 位。
- 道具：目錄 178 件，上架 158 件（都有 source_ref 與 v3 說明），90 件有配方。
- 其他：狀態 1,005（buff 目錄）、召喚物 103、小兵 61、塔 12、投射物 11。

## (3) 圖片資產

- 全部在 `D:\omoba\omfue\Content\Omoba\UI`，是一般 **PNG**，不經 Unreal 就能讀。該資料夾 846 個檔、481 MB。
  - `nobu-hero-<id>.png` 68 張、`nobu-ability-<id>.png` 303 張、`nobu-item-<id>.png` 156 張，都是 128×128。索引 `nobu-icons-v1.json`（719 列，另有 192 列是佔位：英雄 29、技能 143、道具 20）。
  - `gen-hero-*.png` 26 張、`gen-ability-*.png` 130 張（256×256）、`gen-loading-*.png` 86 張（832×1248 直式立繪）。索引 `generated-art-v1.json`（371 列，含提示詞、模型、SHA-256）。
  - 手工頭像如 `date-masamune-v1.png`（1254×1254）與 `*-loading-v1.png`；技能原圖 `Abilities/Source/` 54 個檔、道具原圖 `Items/Source/` 20 個檔。同資料夾的 `.uasset` 是 Unreal 匯入後的副本，網站不需要。
  - 總表 `hud-assets-v1.json`（1,491 列，kind 有 portrait、loading、ability、item、summoner、trinket；`source` 欄標 nobu／generated／空白＝手工）。
- 現成的挑圖規則在 `D:\omoba\scripts\site\ue_icons.lua:1-7`：手工美術 → 原作 nobu 圖 → 生成圖 → 佔位圖。
- Rust 端：`D:\omoba\omfre\crates\om-ui\src\hud\catalog.rs:56` 已內嵌同一份 `hud-assets-v1.json`，有 `IconKind`。
- `.omp` 套件（`D:\omoba\omfre\target\packages\omfre-windows.omp` 等）裡 UI 貼圖的鍵是 `tex/ui/<檔名>`（`om-assets\src\sources.rs:203-204`），讀法 `om_assets::Package::open_file` → `entry(name)` → `read`，`decode::decode` 可解回影像、`image::encode_png` 可存 PNG。但那是壓縮過的 GPU 格式，網站直接用原始 PNG 比較省事。我沒有打開 .omp 核對裡面實際有哪些 UI 項目。
- `D:\omoba\omoba_art` 只列了目錄（alice、flowhmr、fx、structures 等），沒有細查。

## (4) 多語言

- 遊戲文字是 **兩種語言：zh_TW 與 en**。v3 區塊的 `text` 以語言為鍵；1,029 個技能與道具條目兩種語言都齊。
- 存放位置：英雄 `docs\character_pipeline\packages\<英雄>\v3.lua`、道具 `docs\character_pipeline\items\*.lua`（8 個檔），編譯進 `scripts\lua_data\templates\authored_heroes.lua` 與 `item_texts_v3.lua`。英文用語表 `docs\character_pipeline\presentation\en-glossary.md`。
- Rust 端 `om_content::tooltip::Language` 只有 `ZhTw`、`En`（`tooltip.rs:10-14`），缺英文時退回中文。欄位標籤（冷卻／Cooldown 等）在 `tooltip.rs:517-540` 的 `info_label`、`stat_label`。
- Lua 網站的介面字串在 `D:\omoba\scripts\site\i18n.lua`（zh_TW、en）。
- **參考官網有四種（簡中、繁中、英、日），omoba 沒有簡中與日文。** 參考 repo 的 `addon_schinese2.txt`、`addon_japanese2.txt` 是原作文字，數值與 omoba 的現行版不保證一致。

## (5) 技能說明的產生方式

- 是「模板加數值代換」。作者寫 `body = "轉換為狙擊狀態 {duration} 秒：基礎攻擊力 +{attack_bonus}…"`，數值在同一份文件的 `values`（`saika_magoichi\v3.lua:19-31`）。`{@id}` 代換成另一條目的名稱。
- 編譯時（Lua）先切成 `pieces`，並算出 `rendered`（代入全部等級，如「2/3/4/5」）。只要總覽文字的話直接取 `text.<語言>.rendered`，不必自己代換。
- Rust 的代換在 **om-content**：`tooltip_text.rs` 的 `parse_template`（`:235`）、`render`（`:291`）、`format_number`（`:105`）、`TextValue::runs`（`:186`），輸出帶粗體與傷害類型的 `TextRun`，可以轉成 HTML 的 span。
- 施法前搖的規則說明另在 `om_content::ability_rules::cast_windup_lines`。
- Lua 網站對應的是 `scripts\site\text_render.lua`，測試向量在 `docs\character_pipeline\schema\v3-text-render-vectors.lua`，可拿來驗 Rust 版。
- `omfue\codegen\src` 裡沒有搜到 tooltip 字樣；UE 端的說明文字不是由 om_codegen 產生。

## (6) 和參考官網資料模型的對照

參考官網的做法（`D:\omoba\target\ref\nobugg_official`）：`read_hero.lua` 用正規表示式從 KV 檔抓 `[ABC]nn(W|E|R|T|D|F)(_old)?` 的冷卻、耗魔、範圍、施法距離、圖示名，再從 `addon_*2.txt` 抓四種語言的名稱與說明；頁面有英雄列表（分三個陣營）、英雄頁（16 版與 11 版各一區、影片、勝率）、裝備與商店頁、選角禁用頁；網址是 `/<語言>/hero/<編號>`、`/<語言>/equipment/<商店>`（`app.moon`）。

對得上：
- 英雄編號 A／B／C 加兩位數，97 位完全相同（參考 repo 的 `static/pic/hero` 也是 97 張 `a01.png` 這種檔名）。
- 16 版與 11 版兩套技能：omoba 的本尊與 `_old` 變體正好對應。
- 技能資訊列（冷卻、耗魔、範圍、施法距離）omoba 都有，而且多了施法前搖、需要等級、引導時間、傷害類型。
- 道具的價格、冷卻、耗魔、範圍、說明、商店分類、配方都有。

對不上：
- 技能鍵位：原作 W／E／R／T 加 D、F；omoba 改成 Q／W／E／R 加 D、F（`v3.lua:3`）。v3 的 `source_id` 保留原作代號（如 `B01W`），可兩種都顯示。
- omoba 多了第三套 `_v20`（10 位），參考官網沒有這一區。
- 語言少簡中與日文。
- 勝率、選取率、禁用率（參考官網從 Redis 讀）omoba 沒有資料來源；英雄介紹影片連結、Facebook 留言、贊助頁也沒有對應資料。
- 參考官網是伺服器即時產生頁面（OpenResty＋Lua＋Redis）；omoba 現有的 Lua 網站是靜態檔。Rust 版要靜態還是動態，使用者沒有指定。
- 飾品、召喚師技能、地圖、經濟規則參考官網沒有頁面；omoba 這幾類目前只有訓練用的內容。

## (7) 版權與發佈

- **原作圖**（`nobu-*.png`，527 張）：來自 history_nobu 的自製圖，英雄頭像優先取參考官網的 `static/pic/hero`（`docs\character_pipeline\presentation\nobu-icons.md:5-7`、`scripts\import_nobu_icons.lua:3、33`）。規則是只用 nobu 自製的圖，指向 Dota 內建圖示的一律改用佔位圖，所以 Valve 的圖已被排除。兩個 repo 都是 damody 的，但參考 repo 裡沒有 LICENSE 檔，授權條款我沒有查到。
- **自家生成圖**（`gen-*.png` 與手工頭像）：用 Grok 或內建生圖工具產生，提示詞、模型、雜湊記在 `generated-art-v1.json`、`*-provenance-v1.json` 與 `UI\README.md`，提示詞明寫不重現既有遊戲的美術。
- `asset-ledger.md` 記的是 3D 模型（Tripo）、參考圖（Grok）與動作，**沒有逐張記錄圖示的授權**。它的「待決定」（`:312-317`）列了三項未確認：Tripo 生成物能否商用、Mixamo 動作條款、FlowHMR 動補只限非商業用途。這三項影響的是遊戲內模型與動作；官網如果放遊戲截圖或影片就會碰到。
- 參考 repo 的 `static/pic/spellicons`（296 張）混有 Dota 內建圖示的可能，不要整包搬；用 omoba 自己篩過的那批。
- 參考 repo 的版面（CSS、fancyBox、圖片素材）若要沿用，同樣沒有授權檔可依據。

## omb 的 gen-docs（先例）

- `D:\omoba\omb\src\bin\gen_docs.rs`（175 行）加 `gen_docs_lib\`（約 1,760 行），feature `gen-docs` 引入 maud、syn、clap、quote、proc-macro2（`omb\Cargo.toml:16-18、120`）。
- 流程：載入 `base_content.dll` → 用 syn 掃 script-abi 的 trait → 掃 base_content 原始碼算覆蓋率 → 從 omoba-template-ids 讀故事的英雄與小兵 → 合併 → 用 maud 產生**單一 HTML 檔**（內嵌 CSS 與 JS，有搜尋框與深色模式）。
- 內容是給開發者看的：塔、英雄、小兵卡片，技能，腳本 API，屬性鍵，覆蓋率表。它針對 TD 故事（預設 `TD_1`），不是玩家官網。
- 可重用的部分：maud 產生 HTML 的寫法、`entity.rs` 從 omoba-template-ids 讀單位的方式、clap 參數骨架。DLL 載入與 API 掃描對官網沒有用。
- `omb\target\docs` 目前不存在，我沒有看到實際輸出檔。

## 沒有查的

- 沒有建置、沒有跑任何產生器；`target\site` 裡只有 2026-11-09 的 `source-catalog.json`（192 位英雄、867 個技能、178 件道具），沒有已產生的頁面可看。
- 沒有打開 `.omp` 套件核對內容；沒有細看 `omoba_art`。
- 沒有逐一核對 `hud-assets-v1.json` 每位可選英雄是否都有頭像與立繪。
- 沒有查 history_nobu 本身的授權；本機也沒有確認它的 clone 位置（`omoba.local.example.toml:12` 的 `history_nobu_root`）。
- 參考 repo 的 `banpick*.etlua`、`read_item.lua` 只看了檔名與行數，沒有細讀。