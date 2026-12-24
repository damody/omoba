# 參考官網（D:\omoba\target\ref\nobugg_official）格式說明

全部唯讀查閱，沒有建置、沒有啟動伺服器、沒有連外。以下路徑都相對於 `D:\omoba\target\ref\nobugg_official\`。

先講三個會影響「照格式重做」的事實：

- **沒有英雄屬性、成長、天賦、合成樹。** 英雄頁只有「技能」；道具只有價格、冷卻、耗魔、範圍、距離與說明。合成配方（recipe）在讀取時被明確跳過（`read_item.lua:17`）。
- **沒有單一道具詳細頁、沒有搜尋、沒有分頁、沒有篩選、沒有提示框。** 道具只以「商店」為單位整頁列出。
- **現行頁面不用 fancyBox、不用 Bootstrap。** 這兩個只出現在已不被路由使用的舊版 view（`list_hero.etlua`、`hero.etlua`）與語言選擇首頁。

---

## 1. 網站地圖

路由定義在 `app.moon:5-93`（原始檔）與 `app.lua:6-185`（編譯後）。兩者不一致：`app.lua` 的繁中路由多了 `/nobu` 前綴（`app.lua:14,46,78,110,142,172`），其他三個語言沒有。`nginx.conf:18-27` 把 `/` 全交給 Lapis，`/nobu/static/` 對到 `static/` 目錄，埠號 82（`config.lua:3-14`）。

| 網址樣式 | view | 說明 |
|---|---|---|
| `/` | `index` | 語言選擇頁 |
| `/{lang}/list_hero` | `list_hero2` | 英雄列表 |
| `/{lang}/hero/:hero` | `hero2` | 英雄詳細頁，`:hero` 如 `A01` |
| `/{lang}/equipment` | `equipment` | 全部商店的道具一頁列完 |
| `/{lang}/equipment/:shopname` | `shop` | 單一商店的道具 |
| `/{lang}/thanx` | `thanx` | 感謝名單 |
| `/zhtw/banpick`（僅繁中） | `banpick` | 禁選角工具 |
| `/*` | `index` | 其他全部退回語言選擇頁 |

- `{lang}` 只有四個值：`zhtw`、`zhcn`、`en`、`jp`。每個語言一條獨立路由，handler 只設兩個參數：`params.language` 與 `params.webpath`（語言前綴之後的路徑，給語言切換用），並以 `layout: false` 直接渲染。
- 沒有路由的 view：`list_hero.etlua`、`hero.etlua`（舊版）、`banpick_pk.etlua`、`banpick_pk2.etlua`、`testfb.etlua`。
- 頁面標題：凡是用共用頁首的頁面，`<title>` 一律是 `langtext["dota2nobu"][lang]`（`views/head.etlua:6`），四語分別為「Dota2 信長之野望／刀塔二 信长之野望／Dota2 Ambition Of Nobunaga／ドータ・ツー 信長の野望」（`langtext.lua:87-91`）。英雄頁、商店頁沒有各自的 title。首頁寫死「Dota2 信長之野望」（`views/index.etlua:4`）。
- `models.moon` 只有兩行 autoload，沒有任何 model。

### 編號規則

- **英雄**：一個字母加兩位數。`A` 織田軍、`B` 聯合軍、`C` 中立軍，例如 `A01`、`B13`、`C08`。網址用大寫，圖檔用小寫。
- **技能**：英雄編號加一個鍵位字母，再可選 `_old`。鍵位順序固定為 `D, F, W, E, R, T`（`views/hero2.etlua:55`）。`A01W` 是 16 版的 W 技能，`A01W_old` 是 11 版。
- **道具**：KV 檔裡 `item_` 之後的英文名，例如 `item_sake` 的鍵是 `sake`。
- **商店**：12 個固定代號，順序見 `read_item.lua:263-267`：`consumables, attributes, weapons_armor, misc, basics, support, magics, defense, weapons, artifacts, sideshop1, secretshop`。`shops.txt` 另有 `pregame`（偷買）區塊，但不在名單內、不顯示。

---

## 2. 各頁版面

### 2.1 首頁 `views/index.etlua`（97 行）

獨立頁面，不用共用頁首頁尾，載入 Bootstrap 3.3.7 與 jQuery 3.1.1（CDN）。

- `<body>` 黑底。
- 一個隱藏的 `#box`（給搜尋引擎與社群預覽用，載入後以 JS 隱藏，`:71-80`）。
- 主體是一個寬 100%、高 800px 的 `<table>`，背景圖 `static/pic/nobu.png`（808×592，`background-size:100%` 置中）。
- 表格內：`<h2>語言選擇</h2>`，下面四個 `<div><a><h1><font face="DFKai-sb">` 連結，分別連到四個語言的 `list_hero`（`:86-90`）。連結綠色，`div:hover` 變黑底。
- 有 Open Graph／Twitter 卡片的 meta（`:30-49`）。

### 2.2 英雄列表 `views/list_hero2.etlua`（177 行）

由上到下：共用頁首 → 三個滿版高度區塊（每個陣營一個）→ 共用頁尾。`<body>` 沒有 class，所以頁首是透明、白字，蓋在第一個區塊的背景上。

- **分陣營**：三個 `<div class="container full-height factionN">`，`faction1` 織田、`faction2` 聯合、`faction3` 中立，各有自己的全幅背景圖。
- **排序**：每個陣營跑 `n = 1..40`，組成 `A01`…`A40`，只列出「該語言的英雄名稱表裡有這個鍵」的英雄（`:69-89`）。所以順序是編號遞增，列不列由名稱表決定，跟 npc 資料檔無關。
- **沒有篩選、搜尋、分頁**。
- **每個區塊的結構**：`.wrapper`（寬 1170px 置中）內分兩欄。
  - `.column-2`（20%）：陣營大字標題 `<h2 class="faction-title">`，三個 `<span>`：第一個字、第二個字（有白色外框的方塊）、小字「Champion List」。陣營兩個字寫死在 view 裡（織／田、聯／合〔日文改「連」〕、中／立）。
  - `.column-8.champion-list.clN`（80%）：每 3 個英雄包成一個 `<div class="champion-box">`。
  - 聯合軍區塊左右對調（標題在右），並放兩份標題：`.mobile-show` 給手機、`.mobile-hide` 給桌機（`:97-135`）。
- **英雄卡片**：`<a href="hero/A01">` 內含 `<img>` 與 `<div class="champion-name">名字</div>`。只顯示頭像與名字，沒有其他欄位。
- **斜排效果**：`.champion-box` 用 `nth-child` 逐列改 `margin-left`，`cl1` 是 20%→0%→20% 的「＜」形，`cl2` 是 3%→23%→3% 的「＞」形（`static/css/style.css:292-385`）。
- **鍵盤**：PageDown／空白鍵、PageUp 會跳到固定的捲動位置，逐陣營翻頁（`:25-42`）。

### 2.3 英雄詳細頁 `views/hero2.etlua`（217 行）

`<body class="page">`（頁首變白底、褐字）。由上到下：

1. **橫幅** `<div class="champion-banner first-layout">`：高 450px，背景 `bg-champion1-1.jpg`（所有英雄共用同一張），內有 `<h1 class="cp-fc1">英雄名</h1>`，120px 白字加陰影。名字下方的副標「+ 織田軍」是 CSS `::after` 寫死的（`style.css:468-476`），不分陣營。
2. **英雄預覽影片**（有資料才出現，`:74-93`）：`.champion-info` 白卡片，標題 `<h2 class="champion-title">英雄預覽<span>Champion Spotlight</span></h2>`、版本標籤 `<h3 class="ver">版本：16</h3>`、`<div class="youtube-iframe"><iframe>`（800×450）。16 版與 11 版各一張卡片。
3. **技能說明 16 版**（`:96-133`）：`.champion-info` 卡片，標題「技能說明／Ability Info」、版本標籤，然後每個技能一個 `.ability-list`。
4. **技能說明 11 版**（`:136-173`）：同樣結構，取 `_old` 技能。這張卡片沒有條件判斷，沒有舊版技能時也會出現空卡片。
5. **勝率統計 16 版、11 版**（`:176-211`）：資料來自 Redis（鍵為小寫英雄編號加 `_16`／`_11`）。有資料才顯示，內容是 `<div class="stats-info">` 裡三個 `<p>`：勝率、選取率、禁用率（百分比一位小數）。標籤寫死中文。
6. **Facebook 留言**（`:214-216`）：寬 50% 置中的 `fb-comments`。
7. 共用頁尾。

**每個技能顯示的欄位**（依序）：

- 標題 `<h4 class="ability-name">`：鍵位字母＋空白＋技能名，例如「W 東照權現」。
- 圖示：100×100，圓角 5px，靠左浮動。
- 四個膠囊標籤（有值才顯示）：冷卻時間、耗魔、施法範圍、施法距離。
- 說明：原樣輸出 HTML，不跳脫。

**等級數值怎麼排**：資料檔裡以空白分隔的各等級數值，讀取時把空白換成 `/`，變成「16/14/12/10」這種單一字串（`read_hero.lua:74-85`）。沒有表格、沒有逐級欄位。說明文字裡的等級數值是語系檔內嵌的 `<font color='#5cb85c'>(75/120/165/210)</font>`；CSS 規則 `.ability-info li font` 會把它改成紅色粗體（`style.css:551-554`）。

沒有的東西：力敏智屬性、成長、血魔、攻擊、護甲、移速、天賦、背景故事、推薦出裝。

### 2.4 道具頁 `views/equipment.etlua`（83 行）與 `views/shop.etlua`（84 行）

兩頁結構相同，差別只在 `equipment` 用 `pairs` 走過全部商店（順序不固定），`shop` 只取一個商店。

1. **橫幅** `<div class="champion-banner item-banner first-layout">`：背景 `bg-item1.jpg`，`<h1 class="page-title-item">`。`equipment` 頁寫死「Equipments」，`shop` 頁是商店名。副標「+ 裝備道具」也是 CSS `::after` 寫死。
2. 每個商店一張 `.champion-info` 白卡片：`<h2 class="champion-title">商店名<span>Shop Info</span></h2>`。
3. 卡片內每個道具一個 `.ability-list`，跟技能用同一套 class：
   - `<h4 class="ability-name">` 道具名。
   - 圖示 100×100。
   - 膠囊標籤（有值才顯示）：**價格**、冷卻時間、耗魔、施法範圍、施法距離。
   - `<li class="item-dec">` 說明，原樣輸出 HTML。主動／被動沒有獨立欄位，寫在說明文字裡（例如「【使用】…」）。

商店內道具順序照 `shops.txt` 的列出順序（`read_item.lua:277-280`）。`shops.txt` 共 167 行 `"item"`，13 個區塊。

### 2.5 感謝名單 `views/thanx.etlua`（119 行）

`<div class="thanx-box">`：標題 `<h2 class="champion-title thanx-title">感謝名單<span>Thank You All</span></h2>`，接著重複「分類 `<h3 class="ver thanx-cata">` ＋ 名單 `<div class="thanx-list">`（置中、以 `<br>` 分行）」，最後 `<div class="more-thanx">` 一句話加 48px 的「謝謝」。全部寫死繁中，不隨語言變。

### 2.6 禁選角工具 `views/banpick.etlua`（370 行）

頁首被 JS 隱藏。上方有「上一步」按鈕與流程狀態文字，下面三個陣營區塊沿用列表的 class，改成 `.champion-list2`（每列 5 個、卡片寬 20%），區塊底色分別是半透明紅、綠、藍。帶 `win` 參數時名字後面附上 11／16 版勝率。`banpick_pk`、`banpick_pk2` 是不同禁選順序的變體。這頁的 JS 流程我只看了大綱，沒有逐行讀。

---

## 3. 共用頁首、導覽列、頁尾、語言切換

### 頁首 `views/head.etlua`（139 行）

- `<html lang>` 取 `langtext["html_lang"][lang]`（zh-Hant／zh-Hans／en／ja）。
- 樣式表：`reset.css`、`style.css`，再以 `media` 屬性掛 `style-pad.css`（≤1180px）與 `style-mobile.css`（≤960px）。
- 一整組 favicon（`static/image/` 下 apple／android／ms 圖示）與 `manifest.json`。
- jQuery 1.2.6（Google CDN）。
- 四段行內 JS：捲動超過 50px 給 `<header>` 加 `nav-sticky`；`.lng` 滑入顯示 `.lng-switcher`；`.item` 滑入顯示 `.item-menu`；手機漢堡選單、子選單、語言選單的開合。
- 依語言調整 `.st-title` 字級（日文 16px、英文 11px）。
- Google Analytics、Facebook SDK、Google Fonts（Tangerine、Lora、IM Fell French Canon）、justfont 雲端字型腳本。

### 導覽列 `views/nav.etlua`（99 行）

桌機版 `<nav>`，由左到右是五個 `.menu-list`：

1. 語言選擇（`.lng`）：文字取 `langtext["changelanguage"]`，下拉 `<ul class="lng-switcher">` 四個連結，各帶小國旗背景。
2. 出場英雄 → `/nobu/{lang}/list_hero`。
3. 裝備道具（`.item`）→ `/nobu/{lang}/equipment`，下拉 `<ul class="item-menu">` 列出 12 個商店。
4. Logo（置中，寬 275px）。
5. 感謝名單 → `/nobu/{lang}/thanx`。
6. Facebook 讚按鈕。

每個項目上方有一條 `.menu-line`，滑入時由 0 展開到 100% 寬。**導覽列文字只有「選擇語言」「出場英雄」有翻譯，其餘（裝備道具、12 個商店名、感謝名單）寫死繁中。**

手機版（≤1180px 時取代 `<nav>`）：`#mobile-navbar`（漢堡鈕、Logo、語言圖示）＋ `#mobile-nav`（全螢幕半透明黑底選單，主選單與商店子選單兩層）＋ `#mobile-nav-lng`（右上角小浮層，目前語言加 `current-lng`）。

### 語言切換

連結是 `/{新語言}/{webpath}`，`webpath` 由路由 handler 傳入，所以切換後停在同一頁（`views/nav.etlua:6-9`）。注意：語言連結沒有 `/nobu` 前綴，其他選單連結有，兩者不一致，我沒有查線上實際的反向代理設定。

### 頁尾 `views/footer.etlua`（62 行）

- `<footer>` 深綠底。`.quick-link`（寬 1070px）分三欄 `.ql-1/.ql-2/.ql-3`，各一個陣營：`<h3 class="ql-title">織田軍／</h3>` 後面接該陣營全部英雄的文字連結（同樣跑 1..40）。
- `<div class="copyright">©2017 WL、damody保留所有權利`。

---

## 4. 視覺樣式

### 配色（`static/css/style.css`）

| 用途 | 色碼 |
|---|---|
| 主色（褐紅）：選單文字、卡片標題、數值文字 | `#772e25` |
| 強調色（磚紅）：膠囊標籤底、頁尾標題、說明內數值 | `#c44536` |
| 輔色（青綠）：統計數字、感謝名單、版權字 | `#197278` |
| 深色：技能名、頁尾底色 | `#283d3b` |
| 淺膚色：下拉滑入底、頁尾連結、技能名底線 | `#edddd4` |
| 內文灰 | `#666`、`#888`、`#444` |
| 頁面底色 | `rgba(0,0,0,0.05)` |
| 卡片底色 | `#fff` |

陣營滑入邊框色：織田 `#c44536`、聯合 `#197278`、中立 `#473B39`。

### 字體

- 全站 `'Noto Sans', sans-serif`（`style.css:39-41`）。
- 陣營小標與統計數字用 `'Playfair Display SC', serif`。
- 首頁用 `DFKai-sb`（標楷體）。

### 背景圖（`static/image/`）

- 陣營區塊：兩層背景，上層 `bg-oda.png`／`bg-unite.png`／`bg-neutral.png`（1920×1080，`fixed`），下層 `bg-*2.jpg`（`cover`）。≤640px 改用單張 `bg-*-mb.jpg`。
- 英雄橫幅 `bg-champion1-1.jpg`、道具橫幅 `bg-item1.jpg`，都是 1920×500。

### 元件樣式

- **頁首**：固定在頂部，高 50px、上下內距 30px。捲動後（`nav-sticky`）內距歸零、白底加陰影、Logo 由 50px 縮到 30px，過場 0.3 秒。
- **英雄卡片**：寬 30%、高 32px，半透明白底、白色 1px 邊框、輕陰影，右側有「看更多」小圖示。頭像縮成 32px。滑入變全白、陰影加深、邊框換陣營色，過場 0.5 秒。
- **內容卡片 `.champion-info`**：白底、寬 90%、內距 60/30/40px、陰影 `2px 2px 10px rgba(0,0,0,0.1)`。
- **卡片標題 `.champion-title`**：22px、褐紅、字距 10px、置中；下方英文副標 12px。
- **版本標籤 `.ver`**：13px 灰字、寬 150px、灰色細框、置中。
- **技能／道具名 `.ability-name`**：20px、深色、下方 1px 淺膚色底線。
- **膠囊標籤**：標題是磚紅底白字圓角 30px；數值是淺灰底褐紅字圓角 30px，以 `margin-left:-20px` 塞到標題後面形成相連的樣子。
- **說明文字 `.ability-info li`**：16px、`#666`、行高 2em、左內距 130px（讓出圖示位置）。
- 沒有 `<table>` 樣式；全站除了首頁那個當背景容器的表格外不用表格。
- CSS 裡有一組統計圓圈樣式（`.st-box`、`.st-title`、`.st-win` 等，`style.css:555-609`）與 `.item-note`，現行 view 都沒用到。

### 響應式斷點

| 寬度 | 變化 |
|---|---|
| ≤1180px（`style-pad.css`） | 桌機導覽隱藏，改手機導覽；`.wrapper` 變 100%；陣營區塊不再滿版高度；斜排取消 |
| ≤960px（`style-mobile.css`） | 聯合軍標題切到手機版那份；卡片寬 85%；影片高 400px |
| ≤640px | 兩欄改直排；陣營背景換手機圖；標題字 64px 並加左右橫線；頁尾三欄改直排 |
| ≤480px | 英雄卡片每列 2 個；橫幅高 350px；膠囊標籤一列一個 |
| ≤360px | 英雄卡片每列 1 個；橫幅高 250px；技能圖示不再浮動 |

### JS 套件與互動

- 現行頁面：jQuery 1.2.6 加上述行內腳本。互動只有：頁首捲動變形、兩個滑入下拉、手機選單、列表頁的翻頁鍵。
- `static/fancyBox/`（2.1.5，含 buttons／thumbs／media 外掛）只被舊版 `views/list_hero.etlua:27-48` 用來把英雄頁開成 iframe 彈窗。fancyBox 本身的原始碼我沒有讀。
- 沒有提示框、搜尋、分頁。

---

## 5. 靜態資產

| 目錄 | 檔數 | 尺寸 | 命名規則 |
|---|---|---|---|
| `static/pic/hero/` | 98 | 不統一：64×64 有 49 張、180×180 有 29 張，其餘 60～500 不等 | 英雄編號小寫，`a01.png`…；a 36 張、b 36 張、c 25 張，另有 `hero.png` |
| `static/pic/items/custom/` | 197 | 64×64 有 191 張（另有 88×64、124×64 各 1） | 道具英文名，如 `agility_ingot.png` |
| `static/pic/spellicons/` 根目錄 | 294 | 以 128×128 為主（全部技能圖示中 763 張），64×64 有 144 張 | Dota 2 內建技能名（`antimage_blink.png`）或編號加鍵位（`a11d.png`） |
| `static/pic/spellicons/custom/` | 455，另有 31 個英雄子資料夾 | 同上 | 子資料夾為大寫英雄編號，檔名小寫編號加鍵位：`custom/A01/a01d.png` |
| `static/pic/spellicons/dota2/` | 32 | 同上 | `a19_e.png` 等 |
| `static/pic/nobu.png` | 1 | 808×592 | 首頁主視覺 |
| `static/image/` | 約 60 | — | 背景、Logo（1599×328）、國旗 gif（50×33）、svg 圖示、favicon 組 |

**檔名怎麼對到資料**：

- 英雄頭像：`/nobu/static/pic/hero/{編號小寫}.png`。列表顯示 32px 高。
- 技能圖示：直接用資料檔的 `AbilityTextureName` 當路徑，`spellicons/{值}.png`。例如值是 `custom/A01/a01d` 就是 `spellicons/custom/A01/a01d.png`，值是 `meepo_earthbind` 就是 `spellicons/meepo_earthbind.png`。
- 道具圖示：`AbilityTextureName` 去掉開頭的 `item_`，`items/{值}.png`。例如 `item_custom/the_red_lightning_chapter` → `items/custom/the_red_lightning_chapter.png`（`read_item.lua:26`）。
- 部分圖示檔名是亂碼（編碼壞掉的中文檔名），約十來個。
- 我沒有逐一核對每個英雄、技能、道具是否都有對應圖檔。

---

## 6. 多語言

分三層，來源各不相同：

1. **介面字串** `langtext.lua:86-295`：`langtext[鍵][語言]` 的二維表，共 35 個鍵（如 `cd`、`mana`、`radius`、`range`、`cost`、`version`、`abilityinfo`、`heropreview`、`oda_army`、`unite_army`、`neutral_army`、`changelanguage`、`heroappearances`、`html_lang`，以及一組統計用字）。每個鍵四個語言各一行。
2. **英雄名** `langtext.lua:297-674`：四張獨立的表 `en_heroname`、`zhcn_heroname`、`zhtw_heroname`、`jp_heroname`，鍵是英雄編號。數量不同：英文 96、簡中 97、日文 77、繁中 44（繁中有不少行被註解掉）。**這張表同時決定該語言的列表與頁尾會列出哪些英雄。**
3. **技能與道具的名稱、說明**：從 `addon_tchinese2.txt`、`addon_schinese2.txt`、`addon_japanese2.txt`、`addon_english2.txt` 用正規表示式抽出（檔名沒有 `2` 的那四份沒有被任何程式讀取）。鍵值命名：
   - 技能名 `DOTA_Tooltip_Ability_{編號}{鍵位}`，例如 `DOTA_Tooltip_Ability_A01W`
   - 技能說明 `…_Description`
   - 舊版 `DOTA_Tooltip_Ability_A01W_old`、`…_old_Description`
   - 道具名 `DOTA_Tooltip_Ability_item_{名}`、說明 `…_Description`
   - 檔案是 Valve KV 格式：`"lang" { "Language" "TChinese" "Tokens" { "鍵" "值" … } }`
4. **商店名**：寫死在 `read_item.lua:184-257` 的表裡。
5. **影片連結**：`langtext.lua:676-889` 的 `video[編號][版本][語言]`，目前只有繁中。

數值資料（冷卻、耗魔、範圍、距離、圖示、價格）來自 `npc/A_Oda`、`npc/B_Unified`、`npc/C_Neutral` 下每個英雄一個 KV 檔（檔名含 `_2` 的略過）與 `npc/npc_items_custom_load.txt`，同樣用正規表示式抽（`read_hero.lua:64-69`、`read_item.lua:23-28`）。每次請求都重新讀檔解析，沒有快取。

### 缺字時的行為

- 英雄名缺：顯示寫死的「未知英雄」（`views/hero2.etlua:70`）。
- 技能名、道具名缺該語言：補成空字串，仍顯示該項目（`hero2.etlua:102-104`、`shop.etlua:40-42`）。
- 舊版技能缺名稱或說明：拿新版同鍵位技能的文字，後面加「 (11版)」，英文加「 (Ver.11)」（`read_hero.lua:16-40`）。
- 整個技能沒有名稱表：該技能不顯示。
- 道具沒有說明表：view 直接取 `item["Description"][lang]`，沒有保護，推測會出錯；我沒有實際執行驗證。
- 沒有「退回其他語言」的機制。
- 語系檔讀不到時，英雄端用 `pcall` 略過，道具端沒有保護。

---

## 7. 代表性 view 片段

### 英雄列表的一個陣營區塊（`views/list_hero2.etlua:56-93`）

```html
<div class="container full-height faction1">
    <div class="wrapper">
        <div class="placeholder"></div>
        <div class="column-2">
            <h2 class="faction-title">
                <span>織</span>
                <span>田</span>
                <span>Champion List</span>
            </h2>
        </div>
        <div class="column-8 champion-list cl1"><%
        i1 = -1
        for n=1,40 do
          key = tostring(n)
          if n < 10 then key = "0"..key end
          key = "A"..key
          if heroname[key] ~= nil then
            i1 = i1 + 1
            i = key
            it = heroname[key]
            if i1 > 1 and math.fmod(i1,3) == 0 then %>
            </div><%
            end
            if math.fmod(i1,3) == 0 then %>
            <div class="champion-box"><%
            end %>
                <a href="hero/<%-i%>">
                    <img src="/nobu/static/pic/hero/<%-string.lower(i)%>.png"><div class="champion-name"><%-it%></div>
                </a><%
          end
        end%>
            </div>
        </div>
    </div>
</div>
```

### 英雄頁的橫幅與技能卡片（`views/hero2.etlua:64-71, 96-133`，略去重複的欄位判斷）

```html
<body class="page">
<header><% render("views.nav", { lang = lang, langtext = langtext, webpath = params.webpath }) %></header>
<div class="container">
  <div class="champion-banner first-layout">
    <h1 class="cp-fc1"><%-hero["name"] and hero["name"][lang] or "未知英雄"%></h1>
  </div>
  <div class="wrapper">
    <div class="champion-info">
      <h2 class="champion-title"><%-langtext["abilityinfo"][lang]%><span>Ability Info</span></h2>
      <h3 class="ver"><%-langtext["version"][lang]%>：16</h3><%
      for i, it in ipairs(skill) do
        local item = hero[params.hero..it]
        if item ~= nil and item["name"] ~= nil then %>
      <div class="ability-list">
        <h4 class="ability-name"><%=it.." "..item["name"][lang]%></h4>
        <div class="ability-box">
          <img src="../../static/pic/spellicons/<%-item["pic"]%>.png" alt="<%=item["name"][lang]%> icon" width="100" height="100">
          <div class="ability-info">
            <ul>
            <li class="ability-info-list item-info-list">
              <ul>
              <% if item["cooldown"] ~= nil then %>
                <li><span class="item-info-list-title"><%-langtext["cd"][lang]%></span><span class="item-info-list-value"><%= item["cooldown"] %></span></li>
              <% end %>
              <!-- mana、radius、range 同樣寫法 -->
              </ul>
              <li><%- item["Description"][lang] %></li>
            </ul>
          </div>
        </div>
      </div><%
        end
      end %>
    </div>
  </div>
</div>
```

### 商店頁的道具項目（`views/shop.etlua:29-44, 62-77`）

```html
<div class="champion-banner item-banner first-layout">
    <h1 class="page-title-item"><%-shop["name"][lang]%></h1>
</div>
<div class="wrapper">
  <div class="champion-info">
    <h2 class="champion-title"><%-shop["name"][lang]%><span>Shop Info</span></h2>
    <% for i, item in pairs(shop) do
         if item["name"] ~= nil then %>
    <div class="ability-list">
      <h4 class="ability-name"><%=item["name"][lang]%></h4>
      <div class="ability-box">
        <img src="../../static/pic/items/<%-item["pic"]%>.png" alt="<%=item["name"][lang]%> icon" width="100" height="100">
        <div class="ability-info">
          <ul>
            <li class="item-info-list">
            <ul>
            <% if item["cost"] ~= nil then %>
              <li><span class="item-info-list-title"><%-langtext["cost"][lang]%></span><span class="item-info-list-value"><%= item["cost"] %></span></li>
            <% end %>
            <!-- cooldown、mana、radius、range 同樣寫法 -->
            </ul>
            <ul>
            <li class="item-dec"><%- item["Description"][lang] %></li>
            </ul>
          </ul>
        </div>
      </div>
    </div>
    <% end end %>
  </div>
</div>
```

### 導覽列桌機版（`views/nav.etlua:1-39`，商店清單節錄）

```html
<nav>
  <div class="menu-list lng menu-light">
    <div class="menu-line"></div>
    <a class="lng-choose"><%-langtext["changelanguage"][lang]%></a>
    <ul class="lng-switcher">
      <li><a href="/zhtw/<%-webpath%>" class="zh-tw">繁體中文</a></li>
      <li><a href="/zhcn/<%-webpath%>" class="zh-cn">簡体中文</a></li>
      <li><a href="/en/<%-webpath%>" class="en">English</a></li>
      <li><a href="/jp/<%-webpath%>" class="ja">日本語</a></li>
    </ul>
  </div>
  <div class="menu-list menu-light">
    <div class="menu-line"></div>
    <a href="/nobu/<%-lang%>/list_hero"><%-langtext["heroappearances"][lang]%></a>
  </div>
  <div class="menu-list item menu-light">
    <div class="menu-line"></div>
    <a href="/nobu/<%-lang%>/equipment">裝備道具</a>
    <ul class="item-menu">
      <li><a href="/nobu/<%-lang%>/equipment/consumables">消耗品</a></li>
      <li><a href="/nobu/<%-lang%>/equipment/attributes">武器</a></li>
      <!-- 其餘 10 個商店 -->
    </ul>
  </div>
  <div class="menu-list logo">
    <a href="./"><img src="/nobu/static/image/logo-dota2.png"></a>
  </div>
  <div class="menu-list menu-dark">
    <div class="menu-line"></div>
    <a href="/nobu/<%-lang%>/thanx">感謝名單</a>
  </div>
</nav>
```

### 頁尾（`views/footer.etlua:2-20, 58-59`）

```html
<footer>
  <div class="quick-link">
    <div class="ql-1">
      <h3 class="ql-title"><%-langtext["oda_army"][lang]%>／</h3><%
      for n=1,40 do
        key = tostring(n)
        if n < 10 then key = "0"..key end
        key = "A"..key
        if heroname[key] ~= nil then %>
        <a href="/nobu/<%-lang%>/hero/<%-key%>"><%-heroname[key]%></a><%
        end
      end%>
    </div>
    <!-- ql-2 聯合軍（B）、ql-3 中立軍（C）同樣寫法 -->
  </div>
  <div class="copyright">©2017 WL、damody保留所有權利
</footer>
```

---

## 沒有查的部分

- 沒有實際把頁面跑起來看畫面，版面描述全部來自讀 view 與 CSS。
- `static/fancyBox/` 的 JS／CSS、`inspect.lua`、`mime.types` 沒有讀。
- `banpick*.etlua` 的禁選流程 JS、`testfb.etlua`（Facebook 登入測試頁）只看了大綱。
- `addon_*.txt`（檔名沒有 `2` 的四份）內容沒有讀；`npc/B_Unified`、`npc/C_Neutral` 與 `System_Ability` 下的檔案沒有逐一看，只抽看了 `npc/A_Oda/A01.txt`。
- 每個英雄、技能、道具是否都有圖檔，沒有逐一核對。
- `style-pad.css` 最後幾行（233 行之後若有）與 `style-mobile.css` 250 行之後沒有確認是否還有內容。
- 線上站台 `/nobu` 前綴實際如何轉送，repo 裡沒有對應設定，無法確認。