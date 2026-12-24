# 審查：用 Rust 讀遊戲資料生成官網（om-site）設計

全程唯讀：沒有改檔、建置、啟動伺服器或連外。以下都是回頭讀程式與參考 repo 查到的；沒查的列在最後。

結論：方向可行，但有三件事會讓第一版照設計做不出來或做錯：
- **maud 在本機離線取不到。**
- **`describe()` 不回傳價格，`TextRun` 也沒有「這是數值」的標記。**
- **商店分類檔沒有店內順序，14 個分類裡有兩組重複。**

## (1) 和事實矛盾或沒有根據的主張

1. **「maud…本機 cargo 快取應該有」不成立。**
   - `C:\Users\user\.cargo\registry\cache\index.crates.io-1949cf8c6b5b557f\` 裡沒有 maud、maud_macros，整個 `~/.cargo` 也找不到。
   - `D:\omoba\omb\Cargo.lock:1370` 只是鎖檔有記 0.26.0，套件沒下載過；這和調查說的「`omb\target\docs` 不存在」吻合。
   - askama、minijinja、tera、handlebars 同樣都沒有。快取裡唯一的模板套件是 `tinytemplate-1.2.1`，功能很陽春。
   - 所以 W0 的「`cargo build -p om-site --offline` exit 0」用 maud 一定失敗。只能手寫 HTML 加跳脫函式，或由使用者同意連網下載一次。
   - 快取有的：`png-0.18.0`、`fast_image_resize-6.2.0`、`sha2-0.10.9`、`toml-0.8.23／0.9.12`、`serde_json`，也都在 `omfre\Cargo.lock`（981、2731、3341、3740 行）。設計對這幾個的假設成立。

2. **「膠囊：價格 ← v3 info cost（經 `describe`）」做不到。**
   - `D:\omoba\omfre\crates\om-content\src\tooltip.rs:242-245` 明寫 `cost`、`recipe_cost` 直接跳過，註解是「價格由商店自己顯示在道具名稱旁」。
   - 價格要另外從 `MobaItemConst.cost` 或 `entry.info`＋`entry.values` 自己取。
   - 驗收第 1 項把 cost 158、recipe_cost 88 算進「讀回比對」，來源要改寫。

3. **「`TextRun` 轉成 `<span class="v">`（數值）」沒有依據。**
   - `tooltip_text.rs:136-140` 的 `TextRun` 只有 `text`、`bold`、`damage_type`。
   - 等級 0 時 `bold` 全是 false（`tooltip_text.rs:192-207`），沒有傷害類型的數值和一般文字分不出來。
   - 參考站那種「數值紅色粗體」需要在 `TextRun` 加欄位，或由 om-site 自己走 `EntryText.body` 的 `TextPiece`（`tooltip.rs:26-29` 是公開的）。前者會動到 om-content。

4. **「v3 的 `source_id` 可取原作鍵位、放在 title 屬性」目前讀不到。**
   - `TooltipEntry`（`tooltip.rs:53-65`）公開欄位只有 id、kind、parent、max_level、values、info、stat_lines。
   - `source_id` 只在解析時用來建道具別名（`tooltip.rs:176-178`）。
   - `ability_type`（被動／大招）也不在 `TooltipEntry` 上。這兩個都要補出口，或由 om-site 自己解析 `V3_CATALOG_JSON`。

5. **「商店內順序照 `item-categories-v1.json` 的列出順序」不成立。**
   - 該檔 `items` 是「道具 id → 分類 id」的物件，鍵是字母排序（我驗過 `list == sorted`），沒有店內順序。
   - 店內順序要另找來源：原作 `shops.txt`、價格，或手排。

6. **「分類 14 個，照 omoba 的」會出現重複商店。**
   - `order` 裡同時有 `sideshop1`（4 件）與 `sideshop`（8 件）、`secretshop`（3 件）與 `secret_shop`（13 件）。
   - 兩個秘密商店的中文名都是「秘密商店」，直接照做會有兩頁同名。
   - 該檔有 177 個鍵，上架是 158 件。W4 的「商店頁數 = 14 × 語言數」要先決定合併與否。
   - 分類顯示名稱（`zh_TW`、`en`）該檔確實有，這個假設成立。

7. **「192 列佔位」引錯檔。**
   - 192 是 `nobu-icons-v1.json` 裡 `status = placeholder` 的列數。
   - 網站實際要讀的 `hud-assets-v1.json` 只有 45 列 `placeholder: true`，全部是技能，檔名都是 `ability-placeholder-v1.png`。頭像與道具 0 列。
   - 另有 72 列帶 `resource` 欄的項目，對應的 PNG 不在磁碟上（例如 `moba_sword.png`），只有 Unreal 資源路徑。這 72 列是否都是訓練用內容我沒核對。

8. **圖集沒處理。** `hud-assets-v1.json` 有 25 列技能是 4×4 圖集（`columns = 4, rows = 4`，靠 `tile` 取格）。設計只寫「縮圖」，沒寫裁格；直接縮會把 16 格縮成一張。

9. **`listed_on_site` 的意思不是「官網有列」。**
   - `D:\omoba\scripts\hero_source\catalog.lua:411`：它等於「原作 `herolist.txt` 的選角名單有這位」。
   - 75 位是原作可選名單，和參考站各語言列的 44／97／96／77 都對不上。
   - 它在 Rust 端只是 `pub(crate)` 欄位（`omoba-template-ids\src\lua_content.rs:838`），沒有輸出到編譯後資料。
   - 既有 Lua 網站也不用它，用的是 `not h.playable` 標「未上架」（`scripts\site\catalog_reader.lua:233`）。

10. **「要補 `variant_of` 出口」其實不必。**
    - 生成碼裡 `variant_of` 出現 0 次，確實沒編進去。
    - 但 `hero_source_ref` 已有（`template_ids_gen.rs:1889`，值如 `history_nobu@…:B01`）。編號加上 id 字尾 `_old`／`_v20` 就能歸組。
    - 內容雜湊也已公開：`omoba_template_ids::CONTENT_CATALOG_DATA_HASH`、`om_content::hash::content_hash()`（`om-content\src\hash.rs:33-35`），不用補常數。
    - W1 真正缺的只有英雄英文名。`build.rs:391-392` 的 heroes 列只有 id、display_name、title、abilities；192 份 `v3.lua` 都有 `en = { name`。

11. **「欄位標籤直接用 `info_label`」和「比照參考站」互相衝突。**
    - 遊戲內是「冷卻／範圍／施法前搖」（`tooltip.rs:533-547`）。
    - 參考站是「冷卻時間／施法範圍」。
    - 兩個只能選一個。

12. **W3 驗收的技能格數分布用錯母體。**
    - 「4 格 135、5 格 58、6 格 8、3 格 1」是 202 個英雄 id 的分布，不是頁面的分布；一頁放三套就對不上。
    - `describe_hero` 用 `filter_map` 跳過沒有 v3 文字的技能（`tooltip.rs:277-281`）；目錄 907 個、有說明 871 個，卡片數會少於格數。

13. **「原檔約六百多行」低估。** `style.css` 727、`style-pad.css` 234、`style-mobile.css` 251、`reset.css` 60，共 1,272 行。重寫可行，工作量大約兩倍。

14. **「熱重載與編輯器 MCP 沒查」其實有文件可依。**
    - `D:\omoba\docs\plans\2026-12-24-omfre-editor\README.md:63、117`：編輯服務暫名 `omed`，是本機 HTTP 的 MCP 伺服器。
    - `hot-reload.md:82、101`：開發模式用覆寫檔蓋過 om-content 內嵌值（含技能說明），工具叫 `data_reload`。
    - `site_build`／`site_preview` 應掛在 `omed`。覆寫檔格式那份文件有沒有定案我沒讀完。

15. **om-site 不是「純資料、不碰 Unreal 專案」。**
    - `om-content\Cargo.toml` 的 build 相依是 `omfue/codegen`（`authoring` feature）。建 om-site 等於跑一次 codegen 讀 `scripts/lua_data`，兩者都是其他 session 正在動的 live 輸入。
    - 內嵌進去的是「建置當下的 lua_data」，不保證等於已發佈版本。頁尾印雜湊是對的，但「和遊戲同一份」要寫成「和同一個雜湊的遊戲同一份」。

設計裡查證屬實的：
- `scripts\build_site.lua` 269 行、`scripts\site\` 存在。
- `omfre\crates` 19 個。
- `om-tools` 相依繪圖 crate，執行檔叫 `om-fx`。
- `TooltipCatalog` 各函式簽名與行號。
- 參考 repo 沒有 LICENSE。
- 各語言英雄名數量 96／97／44／77。

## (2) 漏掉的東西

- **正式英雄名單怎麼定。**
  - 資料上 192 個 id 全是 playable。
  - 原作選角名單是 75 位。
  - 記憶檔的 `seven-heroes-scope` 寫 11-25 起動補只錄 7 位；這條講的是動補範圍，不是官網名單，但代表多數英雄的模型和動作還沒到位。
  - 「官網列誰」設計沒有可依據的欄位，需要一份明確名單或規則（見第 4 節）。

- **`_old`／`_v20` 變體。**
  - `hud-assets-v1.json` 的變體頭像用 `art_of` 指回本尊同一張圖（例：`asai_nagamasa_old` → `nobu-hero-asai_nagamasa.png`），同一頁三張卡片不需要三張頭像。
  - 45 張佔位技能圖抽看到的兩筆都是 `_old`（`c02_old_oni_might`、`c01_old_anointing_slash`）；其餘 43 筆我沒看是哪些。
  - 變體有獨立的 `hero_stats`。「基本數值」卡片要決定每套各一份還是只放本尊。

- **說明文字是否和遊戲內一致。**
  - 走 `describe(…, TextLevel::default(), None)` 就和選角畫面同一段程式。
  - 但遊戲內提示框的 `live` 參數會加「（目前 N）」，官網沒有。
  - `per = hero_level` 的值在等級 0 會整串列出。
  - 缺英文時 `describe` 靜默退回中文（`tooltip.rs:237`），設計的 `fallbacks` 記錄得自己比 `entry.text(lang)`。
  - `values` 是 `HashMap`，要逐位元組確定就得自己排序。

- **圖示能不能不經 Unreal 取得。**
  - 能。`omfue` 版控下 `Content/Omoba/UI` 有 994 個檔，PNG 可直接讀。
  - 例外是上面的 72 列只有 Unreal 資源、25 列圖集。
  - 131 張 nobu 頭像是 128×128。`scripts\import_nobu_icons.lua:3、33` 寫明取自參考站 `static/pic/hero`，而調查說那批原圖有 49 張只有 64×64；我沒核對哪幾張被用到。
  - 英雄頁若要大頭像會糊，要改用 `gen-loading-*` 立繪裁切。

- **參考站有、omoba 沒資料的區塊。** 設計已列影片、勝率、留言、感謝名單。還漏：
  - 首頁主視覺、陣營背景 6 張、橫幅 2 張。
  - Logo 與整組 favicon、`manifest.json`。
  - 「看更多」小圖示、`hr.png`、語言與下拉的 svg 圖示。
  - 這些第一版都要有替代品，否則版面空洞。

- **SEO 與 meta。**
  - 每頁各自的 `<title>` 與 description；參考站全站同一個 title，不該照抄。
  - `<link rel="alternate" hreflang>`、canonical、`sitemap.xml`、`robots.txt`。
  - `og:image` 必須是絕對網址，沒有 `--base-url` 就不能輸出。
  - `html lang` 用 `zh-Hant`／`en`，資料夾代號用 `zhtw`，要有對照。

- **相對路徑與子目錄部署。**
  - 全相對路徑在一般頁可行。
  - `404.html` 會在任意深度被送出，相對路徑一定壞，只能用絕對前綴或內嵌樣式。
  - `<meta refresh>` 轉址頁同樣要算對層數。
  - GitHub Pages 專案頁在 `/repo/` 底下，會影響 sitemap 與 canonical。
  - 大寫 `hero/A01/` 在不分大小寫的主機和 Linux 主機行為不同，要固定一種。

- **中文字型。**
  - 設計寫 `'Noto Sans TC'…system-ui`，但 Windows 預設沒裝 Noto Sans TC。要明列 `"PingFang TC","Microsoft JhengHei","Noto Sans CJK TC"`。
  - 要內嵌網頁字型的話，一個字重數 MB，快取裡沒有字型子集化套件（只有 `ttf-parser`）。第一版用系統字型。
  - 參考站其實也沒載入 Noto Sans（head 只載 Tangerine、Lora 等），實際看到的就是系統字。

- **圖片體積。**
  - `hud-assets-v1.json` 引用的檔共 294 MB，其中立繪 196 MB、頭像 45 MB（24 張 1254×1254）。
  - 只取頭像、技能、道具並縮到 200px 以內，可遠低於 50 MB 目標。
  - 橫幅若改用立繪，要另訂尺寸與 JPEG／WebP。快取有 `image-webp`，但 `image` 不在 omfre 鎖檔。

- **增量生成。**
  - 設計只比內容雜湊、生成器版本、補充資料雜湊，漏了圖示輸入。
  - `hud-assets-v1.json` 與 PNG 改了但內容雜湊沒變時會被判成「已是最新」。manifest 要加圖示輸入雜湊。

- **參考 repo 第三方圖片的版權。**
  - 設計列了大部分，還漏 `logo-flyingV.png`、`avatar.jpg`、`ability.jpg`。
  - omoba 現用的 131 列 nobu 頭像本身就來自參考 repo，`--icon-policy own-only` 會把它們全換掉。

- **既有 Lua 版的測試。** 調查記載 site_build_test 2,315 項、site_text_render_test 105 項。Rust 版該沿用哪些，設計沒寫。

- **提交流程。** 新 crate 要改 `omfre\Cargo.toml` 的 members（1-3 行）與鎖檔。`omfre\Cargo.toml:25-30` 已設 `debug=0`、`incremental=false`，Lua 包裝不必再設 `CARGO_INCREMENTAL`。

## (3) 最小可行的第一版

內容：
- 新 crate `omfre\crates\om-site`，只相依 `om-content`、`omoba-template-ids`、`serde_json`、`png`、`fast_image_resize`、`sha2`，全部在鎖檔與快取裡，不需要連網。
- HTML 手寫字串加一個跳脫函式；介面先包好，之後要換 maud 不影響呼叫端。
- 只做繁中，不做 W1。英雄英文名缺出口，第一版不碰 live 輸入。
- 頁面：語言首頁（先只有一個連結）、英雄列表（三陣營）、英雄頁（本尊＋`_old`＋`_v20` 三張技能卡片，膠囊用遊戲內標籤）、裝備總覽、商店頁（重複分類先合併、店內依價格排序）。
- 圖示照 `hud-assets-v1.json` 取 PNG：`art_of` 共用、圖集裁格、缺檔用佔位。
- 一份新寫的 CSS，漸層背景，不搬參考站任何圖。
- 頁尾印 `CONTENT_CATALOG_DATA_HASH`。
- 檢查只做三項：連結不壞、圖檔存在、兩次輸出逐位元組相同。

暫不做：英文、感謝名單、影片、配方行、基本數值表、MCP、覆寫、404、SEO 全套、Lua 包裝的跳過判斷。

多久看得到東西（估計，沒有實測）：
- 德川家康（A01）單頁加英雄列表：一個工作階段內。
- 上面整個第一版：約 1 到 2 天。
- 最大的不確定是 om-content 第一次建置要跑 codegen 的時間，以及和其他 session 搶建置鎖。
- 更快的替代：既有 Lua 版 `scripts\build_site.lua` 換一份 CSS 當天就有畫面；但它不是 Rust，不符合使用者原話。

## (4) 需要使用者決定的事

1. **模板套件（maud 離線沒有）**
   - A. 手寫 HTML 加跳脫函式，零新相依。
   - B. 同意連網下載 maud 0.26 一次。
   - C. 用快取已有的 `tinytemplate`。
   - 建議 A：頁面只有六種，之後要換 B 不影響其他部分。

2. **官網列哪些英雄**
   - A. 97 位全列，沒做完的標「未上架」（Lua 版做法）。
   - B. 只列原作選角名單 75 位。
   - C. 另給一份手寫名單，例如目前有模型動作的那幾位。
   - 建議 C 加預設退回 A：名單放 `site/` 補充資料，沒給就全列加標記。

3. **Lua 版網站的去留**
   - A. 並存，Rust 版輸出到 `target/om-site`。
   - B. Rust 版驗收過就停用 Lua 版，把改版說明與手冊搬過來。
   - C. Lua 版留給內部（原作對照、改版說明），Rust 版專做對外官網。
   - 建議 C：兩者讀者不同。

4. **欄位標籤與鍵位**
   - A. 全用遊戲內用語（冷卻／範圍，Q／W／E／R）。
   - B. 全照參考站（冷卻時間／施法範圍，W／E／R／T）。
   - C. 遊戲內用語，`_old` 卡片另標原作鍵位。
   - 建議 A：玩家看到的和遊戲一致。C 要先補 `source_id` 出口。

5. **商店分類與店內順序**
   - A. 合併重複的兩組成 12 個，店內依價格排序。
   - B. 照現有 14 個，字母序。
   - C. 把原作 `shops.txt` 的順序編進內容資料再用。
   - 建議先 A，C 排到第二版。

6. **圖片來源**
   - A. nobu 圖、生成圖都用（現況挑圖順序）。
   - B. 只用自家手工與生成圖，其餘佔位。
   - C. 先 A，公開上線前再換 B。
   - 建議 C：參考 repo 沒有授權檔，但作者是使用者本人，由使用者確認另一位作者（版權列的 WL）是否同意。

7. **樣式與素材沿用程度**
   - A. 重寫 CSS、漸層背景，不搬任何圖。
   - B. 直接複製參考站 CSS 與背景圖，只換掉 Dota 2 字樣的 Logo。
   - C. 複製 CSS，圖全部換成 omoba 立繪。
   - 建議 A 起步：最快又沒有版權疑慮。使用者確認素材可用後再換 B。

8. **語言**
   - A. 第一版只繁中，英文等英雄英文名出口補上。
   - B. 繁中加英文，同時做 W1。
   - C. 四語，簡中與日文用原作語系檔。
   - 建議 A。C 的原作文字數值和現行版不保證一致，不建議。

9. **超出參考站的區塊（基本數值表、配方、狀態、規則）**
   - A. 嚴格比照參考站，只有技能與道具。
   - B. 加基本數值表與配方。
   - C. 再加規則與改版說明。
   - 建議第一版 A，第二版 B。

10. **站名、Logo、版權列、感謝名單、網域**
    - A. 使用者提供全部後再做首頁與頁尾。
    - B. 先用暫名「omoba」加文字 Logo，設定檔可換。
    - C. 沿用「信長之野望」字樣但拿掉 Dota 2。
    - 建議 B：不擋進度。`og:url`、sitemap 等到有網域再開。

## 沒有查的

- `item-categories-v1.json` 裡 158 件上架道具是否每件都有分類。
- 72 列只有 Unreal 資源的項目是不是全屬訓練內容。
- 技能鍵位（Q／W／E／R／D／F）在編譯後資料的來源。
- `docs\character_pipeline\schema\v3-text-render-vectors.lua` 是否存在與內容。
- `hot-reload.md` 的覆寫檔格式是否定案。
- 131 張 nobu 頭像各自的原始解析度。
- om-content 實際建置時間。
- 參考站背景圖與 Logo 的實際內容；線上站目前的樣子（沒有連外）。
- omoba-status 這個 MCP 伺服器本次連線失敗，沒有用到它的資料。