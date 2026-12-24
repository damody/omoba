# Rust 1.95.0 升到 1.100.1

負責：W18。使用者 2026-12-24 決定全專案一起升。狀態：**2026-12-24 20:40 已切換**（主 repo `127dd8ab`、omfre `0535fb0`）。共用目錄的第一輪已用正式路徑建好，單人局 120 秒正常：120 fps，沒有不同步，用到的執行檔與 194 個 DLL 都只有 1.100.1 的編譯器標記。

這次只換工具鏈。不改程式、不升相依套件、不加 cargo 設定。

## 驗證結果（2026-12-24，Windows，另含 Android）

| 項目 | 結果 |
|---|---|
| 建置 | 全部編過，0 個錯誤，鎖檔不變。範圍：script 全部 DLL、`scripts/linked`、omb（含 gen-docs）、client runtime、omoba-core、omoba-sim、omfre 全部執行檔與範例、`om-site` 的資料產生器、editor-preview、omb-mcp、omfue 的 bridge／codegen／restart、Android APK |
| 載入 DLL | 後端與 client runtime 載入 1.100.1 建的全部 DLL，握手通過 |
| 實機局 | 單人與同機雙人各 120 秒，同時跑，都正常結束；每個副本約 7,000 個 tick，日誌裡沒有不符或重建。119.5、119.6、115.7 fps；後端每 tick 7.2、7.3 ms，和先前 1.95 的量測同一範圍 |
| 逐 tick 比對 | 10 場各 300 遊戲秒、輪流換上 97 位英雄，共 180,000 個 tick，兩版的摘要全部相同；預設陣容 300 秒 18,000 個 tick 也相同。完整打到分出勝負的 1 場，99,991 個 tick 相同；另 2 場打滿 216,000 個 tick 仍沒分出勝負，這種局沒有逐 tick 摘要，比沿途 10 份狀態，也相同 |
| 後端速度 | 8 場各 300 秒、兩版同時跑：每 tick 平均 2.99 → 3.03 ms，慢 1.1%；8 場都是 1.100.1 略慢（0.5% 到 1.5%）。完整長度另重量 4 輪（同一局打到分出勝負，每輪兩版各 2 份同時跑、各綁 8 個固定執行緒、每輪互換位置），新版每輪分別慢 1.1%、快 0.6%、慢 1.9%、快 14.8%。全部 16 份的中位數是 6.74 → 6.30 ms，但各輪差距大，第 4 輪影響最多，當時全機負載在 36% 到 96% 之間變動，不能說新版比較快。結論：看不出明顯差別，負載較一致的 8 場短局是慢約 1% |
| 測試 | 下表以外全部通過；沒有任何一項失敗是升級造成的 |

不過的測試：

| 測試 | 1.100.1 | 1.95 | 說明 |
|---|---|---|---|
| base_content：`a_turret_tracking_a_zigzagging_enemy_faces_the_same_in_every_replica` | 不過 | 不過 | 砲塔只轉 9 種角度，測試要 10 種；W10 已記錄 |
| omb 3 項：`…merges_nine_bots…`（兩個執行檔各一次）、`…final_recipe_is_shared…` | 不過 | 不過 | 訊息相同；測試資料違反「同隊不能有兩個相同英雄」 |
| omoba-core 2 項：`one_team_rebootstrap_…`、`corrupt_team_one_frame_…` | 滿載時逾時 | 同左 | 等背景執行緒逾時；機器不滿載時兩版各跑 8 次全過 |
| omoba-core 範例 `phase3_selective_smoke`、`phase6_boundary` | 編不過 | 編不過 | 範例沒跟上新欄位 |
| om-presentation：`a_recorded_session_replays_…` | 逾時 1 次，重跑通過 | 沒跑 | 當時機器滿載 |

沒有驗的：log4rs 自己的測試（子模組沒有鎖檔；它隨後端編過）、`map_editor`（鎖檔在升級前就過時）、`omfgodot`、歷史的 `omfx`、Unreal 前端的實機局。

## 要改的檔

工具鏈檔，`channel = "1.95.0"` 改成 `"1.100.1"`：

| 檔 | repo |
|---|---|
| `omfre/rust-toolchain.toml` | omfre |
| `rust-toolchain.toml`、`scripts/rust-toolchain.toml`、`om-trace/rust-toolchain.toml` | 主 repo |

沒有自己工具鏈檔的（omb、client runtime、omoba-core、omfue 的 Rust crate、specs、log4rs、erps、Lua 主程式工具）都跟著主 repo 根目錄那份。

說明文字：

- 主 repo：`AGENTS.md`、`README.md`、`handoff.md` 第 456、465 行；`om-trace/Cargo.toml` 的註解；`scripts/omfre_trace.lua` 與它的測試拿掉 `--ignore-rust-version`；`omoba-netem-proxy/src/evidence.rs` 記錄用的預設版本字串。
- omfre：`docs/trace.md`、`docs/trace-plan.md`、`crates/om-assets/README.md`、`experiments/gpui-trial/rust-toolchain.toml` 的註解。

不改：`gpui-trial` 自己用 1.100.0，是獨立試驗；`omfgodot` 兩份 1.95.0，是獨立專案；`erps` 壓測報告裡寫死的版本字串不影響行為；`docs/` 裡的歷史紀錄。沒有找到會檢查或寫死 Rust 版本的 Lua 腳本。

`SCRIPT_BEHAVIOR_VERSION` 不加：逐 tick 比對全部相同。

## 切換步驟

1. 協調者確認各線都已提交，並宣布「切換開始，先不要建置」。
2. W18 先提交推送 omfre，再提交推送主 repo；omfre 的 gitlink 由協調者更新。
3. W18 用正式路徑建第一輪（下面的順序），確認 `rustc --version` 是 1.100.1，再開一場單人局。
4. 協調者宣布「可以建置」。

## 切換後各線要做什麼

- **不用 `cargo clean`**：cargo 看到編譯器換了會自動全部重編，舊產物留著只占空間。
- **磁碟**：D 槽切換前剩約 400 GB。每個建置目錄重編後會多出一份，光 `scripts/target` 現在就有 80 GB；空間不夠時再清自己的建置目錄。
- **第一次建置等於全部重來**，請分批，全機同時最多兩條：
  1. W18：共用的 `scripts/target`、`omb/target`、`omoba-client-runtime/target`、omfre 預設目錄。
  2. 要開實機局的線。
  3. 其餘的線。
- **不要混用**：後端、client runtime 與 script DLL 要用同一版編。用 `--no-build` 或自己的 `CARGO_TARGET_DIR` 時，先把三者都重建過。
- 已經在跑的局不受影響，它們用的是啟動時複製的執行檔。
- Android：這台已裝 `aarch64-linux-android` 的 1.100.1；別台先跑下面第二行。

別台機器第一次：

```powershell
rustup toolchain install 1.100.1 --profile minimal
```

```powershell
rustup target add aarch64-linux-android --toolchain 1.100.1
```

## 回退

把四個工具鏈檔改回 `1.95.0` 並提交，再照同樣順序重建即可：程式與鎖檔都沒變。1.95.0 的工具鏈先不要移除。

如果回退前已經有人用了 1.100.1 才有的語法，那些改動要一起退；所以切換後頭幾天，先不要為了新功能改寫既有程式。
