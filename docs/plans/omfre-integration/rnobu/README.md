# 信長自走棋前端整合

P3 候選使用 omfre `aced321018a7ba9d717319e550b0680a9df0dd12`。遊戲的 `century-view` 共用層讀取自走棋外觀資料，把棋子陣營、動作和模型提交到 `om-actor` 與 `om-render`。離屏出圖和用戶端使用同一個轉接。共同的輸入是公分座標、朝向、陣營、生死、隱身與動作進度。

## 交付

- [私人遊戲補丁](/D:/omoba/target/integration-rnobu/rnobu-autochess.patch)包含 33 個檔案，已用原版檔案執行 `git apply --no-index --check -p1`。SHA-256 為 `1FA84D8849E226B89C95900B240D0AFF62013082FA53F7F699917B165449F086`。
- [變更檔案清單](/D:/omoba/target/integration-rnobu/landing-files.txt)、[候選遊戲資料夾](/D:/omoba/target/integration-rnobu/candidate/rnobu-autochess)、[來源清單](/D:/omoba/target/integration-rnobu/handoff/VERSIONS.txt)和[換機說明](/D:/omoba/target/integration-rnobu/handoff/START-HERE.md)。補丁與美術留在本機暫存目錄。
- 遊戲基線為搬機包 `4814b5d1ec8765c4dbfaa1322236a97cdba96756`，引擎基線為 `e49d1a7289df276c197d22f7c2c89864832dc525`。搬機 ZIP SHA-256 為 `64A2FED1969237E1C69A2555DD12A77B1EAB9C6E455217E6B1181734FD3698C7`，[解壓檔案雜湊清單](/D:/omoba/target/integration-rnobu/baseline-inventory.tsv)記錄 6,863 個檔案。解壓來源沒有 Git、預建執行檔或烘焙後的動作，基線執行檔和兩個素材樣本在原包的隔離副本從頭建置。

## 依賴與外部輸入

| 輸入 | 使用位置 |
|---|---|
| `century-view` | 自走棋外觀 JSON、骨架動作選擇與混合、坐騎、武器、布標、場景光、模型快取與批次提交。自走棋打包與著色器預檢都讀這裡的材質。 |
| omfre | Windows Vulkan 後端、資產讀取、骨架、渲染、介面、音效與特效。`dfx-lang` 編譯時嵌入引擎的 `docs/spec/frozen/modules.json`，`century-shot` 的預檢讀取同一引擎的 HLSL。 |
| `omoba-sim`、`erps-client`、`erps-proto` | 用戶端沿用遊戲核心的亂數以及帳號服務。局外服務的協定從自走棋自己的 `century-meta/proto` 產生。 |
| `scripts/`、`tools/lua` 和 `tools/lua-host` | 外層倉庫提供既有重建、驗證、打包流程用的 Lua 與程序服務。素材核對工具可另外比對原包附的 `docs/character_pipeline/packages/*/v3.lua`。 |
| `omfue/SourceArt`、`Content/Omoba` 和 Unreal 物件路徑 | 開發資產暫存根目錄的相容命名，由自走棋 `century-shot stage` 建立。棋子、地形、武器、特效貼圖與聲音由 `century-content` 提供。可選的隱身材質仍能使用原有物件名稱。 |

兩份 Windows Cargo metadata 均從沒有 MOBA `client/`、`omfue/codegen`、`omoba-core` 的副本產生。`century-shot` 從 295 個套件降至 116 個，本機套件從 27 個降至 15 個。`century-client` 從 373 個降至 245 個，本機套件從 32 個降至 21 個。同名引擎套件各解析一次。已保存兩個執行目標的基線和候選 `cargo tree --edges normal,build,dev,features`。 [出圖工具依賴樹](/D:/omoba/target/integration-rnobu/final-century-shot-tree.txt) [用戶端依賴樹](/D:/omoba/target/integration-rnobu/final-century-client-tree.txt)

## 驗收

- Rust 1.100.1、Windows MSVC、Vulkan 和可產生 SPIR-V 的 DXC。兩個執行檔均建置成功，`century-client` 479 項測試通過，61 項沿用既有忽略設定。 [用戶端測試日誌](/D:/omoba/target/integration-rnobu/final-client-test.log)
- 固定 800×600，選織田信長及同一把刀，鏡頭偏航 35°，待機、移動、普攻各取 0.25 秒與 0.50 秒。再用同一角色兩個陣營，在固定棋盤鏡頭取兩格。八張 PNG 的 SHA-256 均與基線一致。 [圖檔雜湊對照](/D:/omoba/target/integration-rnobu/shot-comparison.json)
- 1600×1000、種子 1 的 3D `--shot` 基線與候選均通過。擺陣、敵我顯示、投影棋身命中、首位陣亡、戰鬥重播與結果均通過。主要對局兩版都顯示我方餘 8 位、敵方餘 0 位。候選及原版用同版局外服務的 `--walk --part guide` 也都通過。 [候選對局](/D:/omoba/target/integration-rnobu/final-client-render.log) [候選引導](/D:/omoba/target/integration-rnobu/final-guide-render.log)
- 擺陣、開戰、交戰、棋子近景、結算和系列結算的六張用戶端截圖逐像素比較。每張僅 239 像素不同，全部位在顯示程序識別碼的診斷路徑文字。 [像素差異範圍](/D:/omoba/target/integration-rnobu/client-pixel-diffs.txt)
- 兩版新手引導另以同一份測試設定將收服上限設為零。兩版都使用遊戲內貨幣完成付費單抽，把新英雄拖上場、打完並回到關卡清單。兩次招募由服務各自抽出結果。 [原版購買與上陣](/D:/omoba/target/integration-rnobu/baseline-purchase-render.log) [候選購買與上陣](/D:/omoba/target/integration-rnobu/final-purchase-render.log)
- Lua 素材檢查在空暫存根目錄使用 `--no-models` 和新 `century-shot`，檢查 97 位武將圖示、12 筆音效、186 個特效、229 張貼圖及 186 份材質，編出 14 支著色器。 [素材檢查日誌](/D:/omoba/target/integration-rnobu/final-render-assets.log)

3D 用戶端這輪只製作織田信長及武器作對照，其他棋子和地形會顯示原有代用物。完整烘焙、正式試玩包與跨機效能數據仍待全資產驗收。原版 `--shot-level` 的升星按鈕檢查會在成功重播與結算後中止，該路徑未列入通過項目。

## 重跑固定輸入

從各自的 `omoba` 目錄以各自的 `CARGO_TARGET_DIR` 建置，`OM_DXC` 指向能產生 SPIR-V 的執行檔。用基線既有的 `century-content/tools/build_derived.lua --only oda_nobunaga,weapon_katana --no-stage` 重建兩個樣本，兩版的 `century-shot stage` 讀取同一份只含這兩筆的 [測試資產清單](/D:/omoba/target/integration-rnobu/shot-fixture/omfre-stage.json)，各自建立暫存根目錄。棋盤敵我用 [測試場景](/D:/omoba/target/integration-rnobu/shot-fixture/fx/scenes.json)。

```text
century-shot units OUT --root ASSETS --visuals VISUALS --only oda_nobunaga --slots idle,move,attack --at 0.25,0.5 --yaw 35 --size 800x600
century-shot skill OUT --root ASSETS --fx FIXTURE_FX --visuals VISUALS --only oda_nobunaga --scene oda-sides --zoom 11 --at 0.25,0.5 --size 800x600 --no-fx
nobu-autochess --shot OUT --size 1600x1000 --seed 1 --local --assets ASSETS --visuals VISUALS --fx GAME_FX
nobu-autochess --walk OUT --part guide --size 1600x1000 --seed 1 --server-exe META_EXE --server-data META_DATA --assets ASSETS --visuals VISUALS --fx GAME_FX
```

`VISUALS` 和 `GAME_FX` 來自遊戲的 `century-content`。重跑購買路徑時，將 `META_DATA` 指向 `century-meta/data` 的新測試副本，只把 `rules.toml` 的 `[capture]` 區段中 `cap` 設為 `0`。每次引導都由工具啟動本機服務及新的臨時存檔。

## 後續共用移植

`om-actor::ik::solve_two_bone` 接收骨架、模型空間姿勢、相鄰三根骨的索引、目標與伸展限制。自走棋和 MOBA 各自決定何時釘住或放開腳與該用哪條腿。`om-render::View` 共用透視鏡頭的包圍球裁切和畫面佔比，兩款遊戲用原本的呼叫與批次策略。

依序在各倉庫根目錄使用 `git apply --no-index -p1` 處理 [引擎補丁](/D:/omoba/target/integration-rnobu/shared-engine.patch)、[MOBA 用戶端補丁](/D:/omoba/target/integration-rnobu/shared-moba-client.patch)及[自走棋追加補丁](/D:/omoba/target/integration-rnobu/shared-rnobu.patch)。自走棋追加補丁接在本頁前述的 33 檔補丁之後。引擎 IK 測試和 View 測試各通過一項。自走棋的弓弦與鎖腳 6 項測試均通過。 [IK 測試](/D:/omoba/target/integration-rnobu/shared-engine-ik.log) [視錐測試](/D:/omoba/target/integration-rnobu/shared-engine-view.log) [自走棋測試](/D:/omoba/target/integration-rnobu/shared-rnobu-view.log)

追加補丁後，`century-shot` 重新建置並重跑八張固定來源圖，SHA-256 全與原版相同。 [共用移植圖檔雜湊對照](/D:/omoba/target/integration-rnobu/shared-shot-comparison.json)

## 1e4f9e46 複驗

自走棋顯示層提供舊素材包轉接，從目錄建立 Sources 後交給共用 DevStore。用戶端與出圖工具使用相同模型、貼圖及特效別名，繪製使用共用 MeshBatches。新舊讀法對照的 10 張圖片相同，含角色動作、敵我與八陣圖粒子。[測試細節](../../../../target/integration-rnobu-batches/VERIFY.md)及[正式用戶端重跑](../../../../target/auto-final-render.log)。
