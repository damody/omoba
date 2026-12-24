# 參考官網 nobugg_official：資料怎麼進到頁面（唯讀調查）

根目錄：`D:\omoba\target\ref\nobugg_official`（以下路徑皆相對於此）。未改任何檔、未建置、未連網。

## 先講三個會影響設計的結論

1. **遊戲資料不進 Redis。** 英雄、技能、道具都是「每次請求當場用正則表達式重讀文字檔」。Redis 只存勝率統計。
2. **說明文字沒有變數代換。** 四個語系檔裡 `%名稱%` 形式的佔位符是 0 個；各等級數值是人工直接寫死在說明文字裡。
3. **英雄本體數值完全沒上頁面。** 英雄單位檔（`*_2.txt`，含血量、攻擊、三圍）被讀取腳本明確跳過（`read_hero.lua:43`）。頁面上只有技能。

## (1) 來源資料格式

**Valve KV 文字檔**：`"鍵" "值"` 成對，`"鍵" { ... }` 巢狀，`//` 註解，`#base "路徑"` 引入別檔，Tab 縮排、CRLF。

**npc 根目錄清單檔**
- `npc/npc_heroes_custom.txt`：只有 `#base "A_Oda\A01_2.txt"` 這類引入行，未註解的 49 行；被 `//` 註解掉的就是未開放英雄。
- `npc/npc_abilities_custom.txt`：`"DOTAAbilities" { "Version" "1" }` 加上各英雄技能檔的 `#base`。
- `npc/npc_items_custom.txt`：只有一行 `#base "npc_items_custom_load.txt"`。
- `npc/herolist.txt`：`"CustomHeroList" { "npc_dota_hero_kunkka" "1" //德川家康 ... }`，網站沒讀它。

**英雄單位檔**（例 `npc/A_Oda/A01_2.txt:2-94`）：`"DOTAHeroes" { "A01" { ... } }`，鍵有：
- 技能欄：`Ability1`～`Ability16`（A01W、A01E、A01R、magical_resistance、A01D、A01T、A01_precache）、`AbilityLayout`
- 防禦：`ArmorPhysical`、`MagicalResistance`
- 攻擊：`AttackCapabilities`、`AttackDamageMin/Max`、`AttackRate`、`AttackAnimationPoint`、`AttackAcquisitionRange`、`AttackRange`、`ProjectileSpeed`
- 屬性：`AttributePrimary`、`AttributeBaseStrength/Agility/Intelligence`、`Attribute*Gain`
- 其他：`MovementSpeed`、`MovementTurnRate`、`StatusHealth`、`StatusHealthRegen`、`StatusMana`、`StatusManaRegen`、`VisionDaytimeRange`、`VisionNighttimeRange`、`override_hero`、`ModelScale`

**技能檔**（例 `npc/A_Oda/A01.txt`）：`"DOTAAbilities" { "A01W" { ... } }`，技能鍵＝英雄代號＋熱鍵字母（W/E/R/T/D/F），舊版技能加 `_old`。
- 一般鍵：`BaseClass`、`AbilityTextureName`（圖示路徑，如 `custom/A01/a01w`）、`AbilityBehavior`、`AbilityUnitTargetType/Team`、`AbilityUnitDamageType`、`HotKeyOverride`、`MaxLevel`、`AbilityCastPoint`、`AbilityCastRange`、`AbilityDamage`、`AOERadius`。
- **各等級數值用空白分隔寫在同一個字串**：`"AbilityManaCost" "40 55 70 85"`（`A01.txt:116`）、`"AbilityCooldown" "4"`（單值代表各級相同）。
- **AbilitySpecial**（`A01.txt:174-186`）：編號子區塊，每塊一個 `var_type`（`FIELD_INTEGER`／`FIELD_FLOAT`）加一個「變數名 → 值」，值同樣空白分隔，例 `"heal" "75 120 165 210"`。
- KV 內部用單一百分號引用變數：`"AOERadius" "%radius"`（`A01.txt:204`）、`"HealAmount" "%heal"`（`A01.txt:152`）。
- 另有行為區塊 `OnSpellStart`、`Modifiers`、`precache`，網站不用。

**道具檔** `npc/npc_items_custom_load.txt`（16,065 行）：`"DOTAAbilities" { "item_xxx" { ... } }`。
- 價格：`"ItemCost" "2000"`。
- 其他鍵：`ID`、`BaseClass "item_datadriven"`、`AbilityTextureName "item_custom/xxx"`、`AbilityCooldown`、`AbilityManaCost`、`AbilityCastRange`、`ItemQuality`、`SideShop`、`SecretShop`、`ItemStackable`、`ItemInitialCharges`、`ItemPurchasable`。
- 屬性加成寫在 `Modifiers → Properties`，如 `"MODIFIER_PROPERTY_STATS_INTELLECT_BONUS" "30"`。
- **配方是獨立區塊** `item_recipe_xxx`：`"ItemRecipe" "1"`、`"ItemResult" "item_the_spear_of_saddle"`、`"ItemCost" "1300"`（卷軸價），材料在 `"ItemRequirements" { "01" "item_cursed_katana;item_samurai's_badge" }`（分號分隔，多組代表多種合法）。
- **網站完全不顯示配方**：`read_item.lua:17` 把名字含 `recipe` 的直接跳過。

**商店檔** `shops.txt`：`"dota_shops" { "consumables" { "item" "item_perceive_wine" //般若湯 ... } }`，共 13 個分類（網站用 12 個，`pregame` 不用）。

**語系檔**：結構 `"lang" { "Language" "TChinese" "Tokens" { "鍵" "文字" } }`。
- `addon_tchinese.txt` 是 UTF-16LE，前 200 行是遊戲名、隊伍名（織田軍／聯合軍）、`npc_dota_hero_xxx` → 英雄名、`_hype` 英雄傳記、聊天訊息。**讀取腳本沒用這個檔。**
- 腳本實際讀的是 `addon_tchinese2.txt`、`addon_schinese2.txt`、`addon_english2.txt`、`addon_japanese2.txt`（UTF-8 帶 BOM）。
- 會用到的鍵：`DOTA_Tooltip_Ability_A01W`（技能名）、`DOTA_Tooltip_Ability_A01W_Description`（說明）、`DOTA_Tooltip_Ability_item_katana` 與其 `_Description`。

## (2) 中介結構、Redis、頁面怎麼取

**英雄**（`read_hero.lua`）
- 掃 `npc/A_Oda`、`B_Unified`、`C_Neutral` 三個資料夾（`:98-117`），跳過 `_2.txt`，從檔名取代號 `[ABC]\d\d`。
- 英雄名不是從遊戲資料來，是 `langtext.lua` 裡手寫的四張表：`en_heroname`（`:297`）、`zhcn_heroname`（`:396`）、`zhtw_heroname`（`:496`）、`jp_heroname`（`:596`）。
- 每個技能區塊用正則抽五個鍵（`:64-91`），值裡的空白換成 `/`。
- 再讀四個語系檔補技能名與說明（`:119-241`）。
- `_old` 技能缺文字時，拿新版文字加「 (11版)」／「 (Ver.11)」回填（`:16-40`）。
- 產出全域表：
  `hero[代號] = { name = {zhtw,zhcn,en,jp}, [技能鍵] = { cooldown, mana, radius, pic, range, name = {四語}, Description = {四語} } }`

**道具**（`read_item.lua`）
- 讀 `npc/npc_items_custom_load.txt`，對每個非配方 `item_xxx` 抽 `cooldown`、`mana`、`radius`、`pic`、`range`、`cost`（`:16-50`），再補四語名稱與說明（`:61-172`）。
- 讀 `shops.txt`，依 12 個商店分類重組（`:259-284`）：
  `newequiment[商店鍵] = { name = {四語}, [1..n] = 道具表 }`
- 商店的四語名稱寫死在 `read_item.lua:184-257`。

**Redis 只存勝率**（`update_redis.lua`）
- 對 `zhtw_heroname` 每位英雄打 `http://127.0.0.1:82/get_winning?hero=a01_16` 與 `..._11`，把回傳的 JSON 字串存到鍵 `a01_16`、`a01_11`（小寫代號＋版本）。
- `/get_winning` 這條路由在本 repo 的 `app.lua`／`app.moon` 都找不到，來源不明。

**頁面渲染**
- `app.lua` 的路由只設定語言與模板名，沒有任何資料邏輯。
- 模板自己叫讀取函式：`views/hero2.etlua:8` 呼叫 `read_hero()` 取 `heroes[params.hero]`；`views/shop.etlua:5,20` 呼叫 `read_item()` 取 `items[params.shopname]`；`views/equipment.etlua:33` 列全部商店。
- 勝率由 `hero2.etlua:23-41` 連 Redis 取 `GET a01_16`，連不上就回空表、不顯示該區。
- 影片連結是 `langtext.lua:676` 手寫的 `video` 表（35 位英雄有 YouTube 嵌入網址）。
- 圖片是靜態檔：`static/pic/hero/<小寫代號>.png`、`static/pic/spellicons/<pic>.png`、`static/pic/items/<pic>.png`。

**其他檔**：`inspect.lua` 是除錯用的印表函式庫；`models.moon` 只有兩行 autoload，沒有任何資料模型。

## (3) 欄位對照表

**英雄：A01 德川家康**（頁面 `views/hero2.etlua`，標籤文字取自 `langtext.lua`）

| 原始來源 | 中介欄位 | 頁面呈現 |
|---|---|---|
| 檔名 `A01.txt` | `hero["A01"]` | 網址 `/zhtw/hero/A01` |
| `langtext.lua:497` `A01 = "德川家康"` | `hero.A01.name.zhtw` | 橫幅大標題（`hero2:70`） |
| （無欄位，用代號組路徑） | — | 列表頭像 `pic/hero/a01.png`（`list_hero2:86`） |
| 區塊鍵 `"A01W"` | `hero.A01.A01W` | 依 D、F、W、E、R、T 順序列出（`hero2:55`） |
| `DOTA_Tooltip_Ability_A01W` "東照權現" | `.name.zhtw` | 技能標題「W 東照權現」（`hero2:106`） |
| `AbilityTextureName` "custom/A01/a01w" | `.pic` | 圖示 `pic/spellicons/custom/A01/a01w.png`（`hero2:108`） |
| `AbilityCooldown` "4" | `.cooldown` = "4" | 「冷卻時間」 |
| `AbilityManaCost` "40 55 70 85" | `.mana` = "40/55/70/85" | 「耗魔」 |
| `AOERadius` | `.radius` | 「施法範圍」 |
| `AbilityCastRange` "600" | `.range` = "600" | 「施法距離」 |
| `DOTA_Tooltip_Ability_A01W_Description` | `.Description.zhtw` | 說明段落，不跳脫、直接輸出 HTML（`hero2:126`） |
| `A01W_old` 區塊與對應語系鍵 | `hero.A01.A01W_old` | 「版本：11」區（`hero2:135-173`） |
| `video.A01["16"].zhtw` | 同名全域表 | 「英雄預覽」YouTube 嵌入 |
| Redis `a01_16` | `record16.winrate/pickrate/banrate` | 「勝率統計」 |
| `A01_2.txt` 全部數值 | **未讀** | **不顯示** |

**道具：赤雷卷**（頁面 `views/shop.etlua`）

| 原始來源 | 中介欄位 | 頁面呈現 |
|---|---|---|
| `shops.txt` 某分類下 `"item" "item_the_red_lightning_chapter"` | `newequiment[商店][n]` | 出現在該商店頁 |
| `read_item.lua:184-257` 商店名 | `newequiment[商店].name[lang]` | 頁面標題 |
| `DOTA_Tooltip_Ability_item_the_red_lightning_chapter` "赤雷卷" | `.name.zhtw` | 道具標題（`shop:45`） |
| `AbilityTextureName` "item_custom/the_red_lightning_chapter" | `.pic` = "custom/the_red_lightning_chapter"（去掉 `item_`） | 圖 `pic/items/custom/....png` |
| `ItemCost` "2000" | `.cost` | 「價格」 |
| `AbilityCooldown` "25" | `.cooldown` | 「冷卻時間」 |
| `AbilityManaCost` "100" | `.mana` | 「耗魔」 |
| `AbilityCastRange` "750" | `.range` | 「施法距離」 |
| `AOERadius`／`AoERadius` | `.radius` | 「施法範圍」 |
| `..._Description` "<br />智慧+10<br />【使用】…造成455傷害…" | `.Description.zhtw` | 說明段落（`shop:69`） |
| `Modifiers → Properties` 屬性加成 | **未讀** | 不顯示（靠說明文字人工寫「智慧+10」） |
| `item_recipe_*` 的 `ItemRequirements`／`ItemResult` | **未讀** | 不顯示配方 |

## (4) 變數代換規則

- **說明文字沒有任何代換。** 四個 `addon_*2.txt` 中 `%名稱%` 佔位符數量都是 0。各等級數值直接手寫，慣例是綠色字加斜線：`<font color='#5cb85c'>(75/120/165/210)</font>`（`addon_tchinese2.txt:1457`）。
- 人工維護的後果是文字與資料可能不同步；說明裡的數字並不是從 `AbilitySpecial` 來的。
- **唯一的代換在數值欄**：`AOERadius` 的值若含 `%`（如 `%radius`），去掉 `%` 後在同一技能區塊找 `"radius" "..."` 取值（`read_hero.lua:70-73`、`read_item.lua:28-31`）。
- **這個代換對技能實際上不生效。** 技能區塊的正則是非貪婪、只抓到區塊內第一個 `}` 為止（`read_hero.lua:64`），而 `AbilitySpecial` 通常在那之後。我用 Python 模擬同一組正則（不是用 Lua 實跑）：782 個技能中 54 個 `AOERadius` 是 `%變數`，解析成功 0 個。A01E 的「施法範圍」因此是空的。道具區塊抓到完整結尾，沒有這個問題。
- 各等級值的唯一轉換：空白換成 `/`（`"40 55 70 85"` → `40/55/70/85`）。
- 另一個文字處理：語系檔的 `\"` 先換成 `"`（`read_hero.lua:121`）。

## (5) 動態才需要的部分，與可直接搬進生成器的部分

**只有動態網站才需要，靜態生成可拿掉**
- OpenResty／nginx（`nginx.conf`）、Lapis 路由（`app.lua`／`app.moon`）、etlua 執行期模板。
- 每次請求重讀並用正則解析所有檔案（`hero2.etlua:8`、`shop.etlua:5`）。
- Redis 與 `update_redis.lua`：只為勝率統計。靜態站可在生成時讀一份統計檔寫進頁面，或整區省略。
- Facebook 留言與按讚外掛（`hero2.etlua:215`）是第三方前端腳本，與資料無關。
- `banpick*.etlua` 的禁選頁同樣讀 Redis（未細讀其互動邏輯）。

**可直接變成生成器邏輯**
- 解析來源 → 建 `hero`／`newequiment` 兩個中介結構（建議改用真正的結構化讀取，不要照抄正則）。
- 語言迴圈：四語 × 頁面種類。每語輸出 `list_hero`、`hero/<代號>`、`equipment`、`equipment/<商店>`、`thanx`，加一個首頁。
- 欄位有值才輸出該列；各等級值用 `/` 串接。
- 舊版技能缺文字時的回填規則。
- 陣營分組（A 織田／B 聯合／C 中立）與每三個一組的排版（`list_hero2.etlua:67-90`）。
- 圖片路徑規則：小寫代號、技能圖示路徑、道具圖去前綴。
- 介面字串表 `langtext`、英雄名表、影片表、商店名表：都是靜態對照資料。
- `static/` 整包（CSS、JS、圖片、fancyBox）原樣複製。
- 語言切換連結是 `/<語言>/<同一路徑>`（`views/nav.etlua:6-9`），靜態輸出時用相同目錄結構即可。

**注意路由前綴不一致**：`app.lua` 的繁中是 `/nobu/zhtw/...`、其他語言沒有 `/nobu`；`app.moon` 是 `/zhtw/...`。模板裡的圖片路徑也混用 `/nobu/static/`、`../../static/`、`../../nobu/static/`。靜態化時要統一。

## (6) 資料量

| 項目 | 數量 | 備註 |
|---|---|---|
| 英雄資料檔 | 97 位 | A 36、B 36、C 25；技能檔與單位檔各 97 個 |
| 遊戲內開放英雄 | 49 位 | `npc_heroes_custom.txt` 未註解的 `#base` |
| 網站列出的英雄 | 繁中 44、簡中 97、英 96、日 77 | 依各語言 heroname 表；繁中有 53 位被註解掉 |
| 英雄頭像 | 98 張 | `static/pic/hero` |
| 網站會抓的技能區塊 | 790 個 | 現行版 431、舊版 `_old` 359（我的模擬正則配到 782） |
| 英雄技能檔全部頂層區塊 | 962 個 | 含 precache、隱藏技能等 |
| 技能文字 | 繁中 793、簡中 790、英 425、日約 387 | 名稱＋說明成對 |
| 技能圖示 | 945 張 | `static/pic/spellicons` |
| 道具區塊 | 245 個 | 配方 90、非配方 155（全部有 `ItemCost`） |
| 商店 | 12 個分類、143 個欄位 | 不重複道具名 137；其中 4 個在道具檔找不到 |
| 道具文字 | 繁中 191、簡中 188、英約 165、日約 160 | |
| 道具圖 | 197 張 | `static/pic/items` |
| 英雄影片 | 35 位 | `langtext.lua:676` |
| 語言 | 4 種 | zhtw、zhcn、en、jp |

找不到的 4 個道具名：`variety_tachi`、`ninja_protection`（basics）、`insight_gem_s`、`ancient_doll`（sideshop1）。

## 沒查的

- `views/index.etlua`、`head.etlua`、`footer.etlua`、`thanx.etlua`、`banpick*.etlua` 的版面內容與 `static/css`、`static/js` 沒細讀。
- `npc/System_Ability`、`npc_units_custom_load.txt`、`npc_abilities_override.txt`、`npc_heroes_override.txt` 沒讀；網站也沒用它們。
- 正則行為是用 Python 模擬得出的，沒有實際跑 Lua／Lapis。
- 沒比對 omoba 自己的遊戲資料格式；那不在這一步範圍內。