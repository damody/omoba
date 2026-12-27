# omfre 三款遊戲整合驗收

三款遊戲的本機引擎已同步到 `1e4f9e46cf47ae9731102c7f72c4f137121c93d4`，MOBA client 為 `a702a6e5f004519811043ecec59ca6e75c5b873e`。自走棋是搬機工作樹，原引擎備份在 `D:/rnobu/omfre-before-e49d1a72`。子目錄保留前一輪基線。

## 依賴方向

三款遊戲都從自己的 Cargo workspace 引用同版 omfre。MOBA 更新器、範例、打光與家紋回到 client。自走棋的兩個執行目標透過 century-view 共用遊戲表現程式，不需 MOBA client。戀活的產品模組、角色卡、工作室和街區仍在 rkks。MOBA 專用來源目錄、別名、HUD、動畫排除與 UE 匯出規則在 [nobu-assets](../../../client/crates/nobu-assets/README.md)。自走棋的舊包格式由 `century-view/src/stage_assets.rs` 解讀。兩邊共用 Sources、DevStore、MeshBatches。MOBA 啟動器和 rkks Shell 採用 SystemClipboard。rkks 仍以自己的 RawPerson 路徑提交人群。引擎端的通用功能與調用方法見 [共用功能](../../../omfre/docs/shared-frontend.md)。

從 omoba 根目錄驗證。需要 Rust 1.100.1、Windows MSVC 依賴快取及下列本機工作樹。

~~~bat
tools\lua\lua.exe omfre\tools\check_independence.lua
tools\lua\lua.exe omfre\tools\tests\independence_check.lua
tools\lua\lua.exe scripts\tests\omfre_check_consumers.lua
tools\lua\lua.exe scripts\omfre_check_consumers.lua --moba client --rkks D:/rkks/rkks --autochess D:/rnobu/omoba/rnobu-autochess
~~~

引擎檢查涵蓋 25 份 Cargo.toml，違規數為 0。消費端檢查涵蓋引擎、MOBA 桌機與 Android、自走棋用戶端與出圖工具及顯示層、rkks。以離線鎖檔比對套件來源、提交與引擎檔案，Android 另外檢查沒有依賴 nobu-assets。[七份解析結果](../../../target/omfre-three-games-v2.log)均為零問題，14 項檢查器測試通過。

## 素材打包

```text
tools\lua\lua.exe scripts\omfre_pack.lua all --build --out target/verification-1e4f9e46 --check
```

[兩平台驗收](../../../target/mo-full-pack.log)各有 5,680 個項目、291 個模型、3,945 個引用。匯出缺件、套件內懸空引用、必需資產缺漏與未知材質槽均為 0。另列來源本身沒有的 `VFX_SniperMode` 與 `VFX_ThreeStage`，詳見[既有紀錄](../../../omfre/docs/status/W5.md)。42 個無目標別名的集合與前版 Windows 報告相同。完整包納入兩個新增特效，因此用固定輸入子集作二進位對照。

| 搬移前後逐位元組相同的樣本 | bytes | SHA-256 |
|---|---:|---|
| 模型與貼圖 | 6,259,549 | `6b8534404bb7fb32f045d0877939e2e17515bea2b807555393f6015877d8b29e` |
| 材質、著色器與 Clamp 貼圖 | 427,945 | `913affbf2cb4779618e64b31b0382eeda1a9da6f19bec034c8e48abe3b1d8157` |

使用引擎 `om-fx` 和產品 `omoba-fx --repo` 分別批次載入 `fixtures/fx/Point`。三張 PNG 逐檔雜湊相同，[兩種載入路徑](../../../target/om-fx-smoke.log)都無缺圖、全空畫面或 Vulkan 驗證錯誤。

## 本機交付物

以下產物位於 target，沒有替換現用遊戲套件。APK 使用除錯簽章，僅供測試。

| 檔案 | SHA-256 |
|---|---|
| [獨立引擎原始碼](../../../target/omfre-1e4f9e46.zip) | `A510419946AF37502DAC05501D4BD78B2A047FA9BF1848638687917E2F5F7862` |
| [MOBA Windows](../../../target/verification-1e4f9e46/omfre-windows.omp) | `0B119ACADFCED5343DA6850E4E790246BB91FF4CD396622B3602E2C6D8C5F709` |
| [MOBA Android](../../../target/verification-1e4f9e46/omfre-android.omp) | `734694108BBD3710BF9CBD7D18D60417E0CB7C51B28628DE3BCB74011C499EC0` |
| [MOBA arm64-v8a APK](../../../target/verification-1e4f9e46/omoba-debug.apk) | `5074EBF53A3B22D62B4CEE312962C301EA3797742A745577EB934DC9E092D52F` |

## 結果

| 項目 | 實測 |
|---|---|
| 引擎 | [函式庫](../../../target/engine-all2.log) 193 項通過、2 項略過。[om-assets 含 materials](../../../target/asset-final.log) 50 項通過，包含獨立 CLI、來源隔離、三槽 FBX 與材質測試。兩組統計含重疊項目 |
| MOBA | workspace 檢查通過。om-content 與 om-presentation 的 authoring Lua 和 compiled-content-only bridge 互斥，分別跑全目標，35 及 34 項通過。其餘函式庫首次有 1 項更新器續傳測試超過傳輸預期，設定 RUST_TEST_THREADS=1 [整組重跑](../../../target/mo-repeat.log) 646 項通過、8 項略過。另跑 3 項圖示與道具、18 項素材驗證及 1 項引用規則回歸測試，均通過 |
| [自走棋](rnobu/README.md) | 隔離候選用戶端 479、顯示層 7 項通過，10 張角色與特效圖逐位元相同。正式目錄重建後 [種子 1，1600×1000 離屏對局](../../../target/auto-final-render.log) 通過。六張對照圖各差 258 個像素，範圍在程序編號文字。只有單一武將與武器樣本，其餘單位和地形有代用模型 |
| [戀活](rkks/README.md) | 隔離候選的讀卡、工作室和街區各 90 幀，固定角色圖相同。正式目錄 [UI 與 Shell](../../../target/rkks-verified.log) 64 項通過、1 項略過。[完整城市](../../../target/rkks-city-final.log) 通過，街牌切換英語改變 401 像素，切回差 0 |
| Android | 本輪 MOBA 完整除錯 APK 581.1 MB，通過[建置與簽章、對齊、ELF、授權及從 APK 讀回全部資產檢查](../../../target/mo-apk-final.log)。前一輪 Tour 在 host GPU 模擬器開窗。未測實體手機，也未將 rkks、自走棋移植成手機遊戲 |
| MapSynth | 固定上游 5a34614f。兩個配方重跑命中快取，六張現用貼圖的 SHA-256 相符，另產生兩張高度圖。Windows 與 Android 各兩包通過 om-pack check，第二次產物逐位元相同。本機 Windows Lua 請使用 ASCII 路徑，可含空白 |

## MOBA 離屏驗收

本機 1 位自動操作席位、9 位機器人，使用 `lane_v0`。第一場搭配現用套件跑 60 秒，34 筆後端接受紀錄、12 張自動截圖。首次啟動讀到了 split-src 的舊版提示，已核對執行副本與最新 release 檔案的 SHA-256 相同，Cargo 依賴清單也列出新 `mesh_batches.rs`。啟動器現依 Cargo 來源區分工作樹及快照，回歸測試通過。

第二場明確指定這次產出的 Windows 套件，跑 45 秒，後端接受 23 筆操作，產生 10 張自動截圖，未再誤報舊版。兩場皆依測試時限結束，程序啟動及清理成功，未判定勝負。可查[啟動計畫](../../../target/omfre-1e4f9e46-new-pack/launch-plan.json)、[操作紀錄](../../../target/omfre-1e4f9e46-new-pack/autopilot-p1.jsonl)與[戰鬥畫面](../../../target/omfre-1e4f9e46-new-pack/autopilot-p1-shot-006-combat-text.png)。

## 尚待驗收與發行

尚未驗完 MOBA 全局結算、重連與萬人效能，完整自走棋素材、戀活 PhysX 及實體音訊裝置亦未納入。

引擎和 MOBA client 的提交已推送到各自的 master，父倉庫以 submodule 指標鎖定版本。本文及子目錄中的 target 連結指向本機測試紀錄與產物。Git 不包含這些產物、簽章金鑰或私人遊戲素材。
