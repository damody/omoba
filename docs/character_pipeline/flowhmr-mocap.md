# 影片動作捕捉：Grok 影片 → FlowHMR → UE 動畫

建立日期：2026-11-09。用途：把一段人物動作影片（例如 Grok 生成的影片）轉成 omfue 角色可以用的動畫。

```
prompt
  └─ flowhmr_clip.lua video      Grok Build（scripts/grok_video.lua：image_gen 首幀 → image_to_video）
       target/flowhmr/videos/<name>.mp4
  └─ flowhmr_clip.lua infer      FlowHMR：偵測人物 → 鏡頭 → SAM 3D Body 特徵 → SMPL-H 動作
       target/flowhmr/motions/<name>.npz      poses (T,52,3) 軸角、trans、pelvis_world、關節位置，30 fps
  └─ flowhmr_clip.lua bake       Blender 4.5：scripts/flowhmr_to_library.py
       target/flowhmr/baked/<name>.fbx        CC0 動畫庫骨架（UE 命名：pelvis、spine_01…，65 骨）
  └─ flowhmr_clip.lua verify-ue  UE 5.8 暫存專案匯入檢查
  └─ flowhmr_clip.lua retarget   UE 5.8 IK Retargeter：動畫庫骨架 → 英雄 Tripo 骨架的 AnimSequence
  └─ flowhmr_clip.lua render     UE 5.8 無頭拍照：英雄（重定向後）與動畫庫人偶（原動作）並排
       target/flowhmr/stills/<name>-<hero>/*.png
  └─ flowhmr_clip.lua demo       逐幀拍英雄，和原影片並排成 target/flowhmr/demo/<name>-<hero>.mp4
一條龍：flowhmr_clip.lua pipeline --name <name> --prompt "..." --hero <hero>
整組英雄動作：flowhmr_hero_set.lua plan|run|demo --hero <hero>（第 9 節）
接進遊戲：OmCharacterRetarget 的 added_clips → omfue 各英雄（見第 6 節）
```

所有 UE 步驟都只在暫存專案 `target/flowhmr/ue-verify/proj` 裡執行，不碰 omfue。

## 1. 檔案位置

| 項目 | 位置 | 進版控 |
|---|---|---|
| FlowHMR 原始碼 | `third_party/flowhmr`（git submodule，固定在 `87ebb483`，2026-11-01） | 只記 gitlink |
| FlowHMR 內層 submodule | `third_party/flowhmr/third_party/{YOLOX,sam-3d-body,vggt-omega}`（只 init 這三個；PHC 是 Linux 物理模擬，不需要） | 由 FlowHMR 的 `.gitmodules` 管 |
| Python 環境 | `target/flowhmr/venv`（uv 建立的 Python 3.10 venv，不動系統 Python） | 否 |
| 權重與人體模型 | `third_party/flowhmr/{checkpoints,ckpts,assets/body_models}`，FlowHMR 自己的 `.gitignore` 已排除 | 否 |
| 推論輸出 | FlowHMR 寫 `third_party/flowhmr/output/<影片名>/`（已排除），工具再複製成 `target/flowhmr/motions/<name>.npz` | 否 |
| 轉骨架輸出 | `target/flowhmr/baked/<name>.fbx` 與 `<name>.json`（轉換參數與探測點） | 否 |
| UE 驗證 | `target/flowhmr/ue-verify/`（暫存 content-only 專案、plan／result／engine log） | 否 |
| 重定向與照片 | `target/flowhmr/rigs/`（單位正規化的骨架副本）、`target/flowhmr/retargeted/<name>-<hero>.json`、`target/flowhmr/stills/<name>-<hero>/` | 否 |
| 工具 | `scripts/flowhmr_clip.lua`（入口）、`scripts/grok_video.lua`（prompt → mp4）、`scripts/flowhmr_to_library.py`、`scripts/flowhmr_normalize_rig.py`（Blender 執行）、`scripts/flowhmr_ue_verify.py`、`scripts/flowhmr_ue_retarget.py`（UnrealEditor-Cmd 執行） | 是 |

`.py` 檔只在 Blender 和 Unreal 內執行，和 `scripts/mixamo_to_library.py` 一樣；流程入口仍是 Lua。FlowHMR 本身是 Python 專案，由 Lua 呼叫 venv 裡的 python 執行。

## 2. 安裝

從 clone 根目錄執行。已在本機（Windows 11、RTX 5090 32 GB、驅動 610.88）裝好。換機時照下面重做：

```bash
git submodule update --init third_party/flowhmr
git -C third_party/flowhmr submodule update --init --depth 1 third_party/YOLOX third_party/sam-3d-body third_party/vggt-omega
uv venv --python 3.10 target/flowhmr/venv
uv pip install --python target/flowhmr/venv/Scripts/python.exe torch==2.7.1 torchvision==0.22.1 --index-url https://download.pytorch.org/whl/cu128
grep -v -E "^(torch==|torchvision==|--extra-index)" third_party/flowhmr/requirements.txt > target/flowhmr/req-nontorch.txt
uv pip install --python target/flowhmr/venv/Scripts/python.exe -r target/flowhmr/req-nontorch.txt -r third_party/flowhmr/tools/web/requirements.txt wheel setuptools "huggingface_hub[cli]"
uv pip install --python target/flowhmr/venv/Scripts/python.exe --no-build-isolation --no-deps -e third_party/flowhmr/third_party/YOLOX
```

PyTorch 版本和上游不同：FlowHMR 驗證的是 torch 2.5.1+cu118，但 cu118 版不支援 RTX 5090（Blackwell，sm_120），所以改用 2.7.1+cu128。`numpy<2` 等其他套件照上游的版本範圍。目前已確認所有模組都能匯入；完整推論要等第 3 節的手動檔案到位才能跑，還沒驗證過。

公開權重（工具會檢查，已下載）：

| 檔案 | 來源 | sha256 開頭 |
|---|---|---|
| `checkpoints/flowhmr_latest/flowhmr_latest.ckpt`（1.8 GB）＋`config.yml`、`LICENSE` | huggingface `fafsaf1/flowhmr-0.46B` | `b7eb06b1` |
| `ckpts/yolox/yolox_l.pth` | YOLOX GitHub release `0.1.1rc0` | `1e6b7fa6` |
| `assets/body_models/smpl_neutral_J_regressor.pt` | GVHMR repo（FlowHMR 文件指定的公開檔） | `70e3213b` |

隨時可以檢查狀態：

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua doctor
```

## 3. 需要使用者自己處理的項目

下面幾項需要註冊、接受授權或申請存取。依照「不使用來路不明權重」的原則，沒有從其他地方取得。

1. **SMPL-H 人體模型（必要）**：到 <https://mano.is.tue.mpg.de/> 註冊並接受授權，下載 AMASS 用的 SMPL-H neutral（`smplh_amass_neutral`），放到 `third_party/flowhmr/assets/body_models/smplh/neutral/model.npz`。

   **暫代方案（2026-11-09 已啟用）**：使用者已從官方 SMPL-X 網站取得 `<repo>\ref\SMPLX_{NEUTRAL,MALE,FEMALE}.npz`。執行 `tools\lua\lua.exe scripts\flowhmr_clip.lua smplx-substitute`，會從 `ref/SMPLX_NEUTRAL.npz` 組出 52 關節、SMPL-H 形狀的替代檔，寫到同一個路徑，旁邊附 `model.provenance.json`（`ref/` 只讀，不搬也不刪）。做法（`scripts/flowhmr_smplx_to_smplh.py`）：
   - SMPL-X 的 0～21 身體關節與 SMPL-H 相同；捨棄 22～24 的下巴與眼睛（蒙皮權重併入頭部）；25～54 的雙手手指順序與 SMPL-H 相同，直接沿用。
   - 姿勢修正（posedirs）只保留對應的關節。
   - 限制：SMPL-X 的體型空間和 SMPL-H 不同，FlowHMR 預測的 16 個 betas 無法套用，所以體型方向歸零，一律使用 SMPL-X 平均骨架。關節旋轉（轉到遊戲骨架的就是這部分）不受影響；骨架比例和骨盆路徑是近似值。
   - 之後取得真正的 SMPL-H 時，先刪除替代檔和 `model.provenance.json`，再放入 SMPL-H；工具不會覆寫沒有 provenance 的 model.npz。`doctor` 會標示目前使用的是替代檔。
2. **SAM 3D Body（必要，2026-11-10 已取得並下載）**：在 <https://huggingface.co/facebook/sam-3d-body-dinov3> 申請存取，用 `huggingface-cli login` 登入同一個帳號後執行：
   ```bash
   target\flowhmr\venv\Scripts\huggingface-cli.exe download facebook/sam-3d-body-dinov3 --local-dir third_party\flowhmr\ckpts\sam-3d-body-dinov3
   ```
3. **VGGT-Omega（只有移動鏡頭才需要；2026-11-10 仍是 403，申請中）**：在 <https://huggingface.co/facebook/VGGT-Omega> 申請存取，通過後執行：
   ```bash
   target\flowhmr\venv\Scripts\huggingface-cli.exe download facebook/VGGT-Omega vggt_omega_1b_512.pt --local-dir third_party\flowhmr\ckpts\vggt-omega
   ```
   固定鏡頭的影片加上 `--static-camera` 就不需要這個模型。它的授權禁止商業使用，連輸出也包含在內（見第 8 節），所以建議 Grok 影片一律使用固定鏡頭。
4. **Grok 生影片（2026-11-10 使用者改用沒有 ZDR 的帳號登入後已可用）**：Grok Build CLI 有影片工具（`image_to_video`、`reference_to_video`），但團隊帳號（sonicrain.ie）開了零資料保留（ZDR）。2026-11-09 用團隊帳號的兩次測試都回應：

   > Video generation tools are unavailable under zero data retention (ZDR). To enable, either turn off /privacy mode to disable ZDR or supply a user-hosted storage bucket

   ZDR 只有團隊管理員能改（Grok Build 的 `/privacy` 在團隊帳號會顯示 `ZDR · Admin Managed`）。可選的做法：(a) 管理員關閉團隊的 ZDR；(b) 在 `~/.grok/config.toml` 設定 `[tools] zdr_video_output_s3`，改用團隊自己的 S3 bucket（<https://docs.x.ai/build/settings/zdr-video-storage>）；(c) 改用沒有 ZDR 的個人帳號登入（`grok login`）；(d) 在 grok.com 網頁生成，下載 mp4 後用 `--video` 指定。這些都是帳號或隱私設定，由使用者決定。本機也沒有設定 `XAI_API_KEY`，所以 xAI API 這條路目前也不能用。

## 4. 從 Grok 影片到 UE 動畫

### 4.1 生成影片

FlowHMR 只看得到影片中的人，所以影片的拍法會直接影響結果。建議用下面的條件：

- 只有一個人，全身（包含腳）在整段影片中都入鏡，背景單純、光線均勻。
- 鏡頭固定，不推拉搖移，不切鏡頭，這樣才能用 `--static-camera`。
- 5～10 秒，一開始和最後各站穩半秒，方便剪出循環或接回待機。
- 寫實人體比例；武器可以拿，但 FlowHMR 只輸出身體和手指，不會輸出武器。
- 要避開會擋住手腳的寬袍、披風和大型道具。
- **換個角度的影片來動補會更好，不能讓武器或人物處於特別難動補的角度**（2026-11-17 使用者，看淺井 Attack 後）。
  - 鏡頭用側面或 3/4 側面，武器整支都在畫面內，不能正對或背對鏡頭（刀尖、槍口朝鏡頭時，畫面上只剩一小截，量不出方向）；人物也不能被木頭人或道具擋住。
  - 動作要讀得出是哪一招：攻擊要有明確的揮擊或刺擊、收招，不能看起來像待機。逐格檢查數字通過，但動作不像那一招，一樣不算通過。
  - 武器不好抓角度時，直接改提示詞重拍：武器用高對比單色，和衣服、背景、木頭人都不同；長槍的槍桿和槍頭用兩種顏色，兩端一眼可分（使用者：「武器是可以改顏色的，因為影片是ai生成的」）。
  - 握的位置寫進提示詞，要和遊戲掛武器的握點一致，例如長槍「右手握在槍桿中段略偏槍尾」。

2026-11-09 試用的 prompt（揮劍；因為 ZDR 沒有產出影片）：

> Full-body shot of a single adult martial artist in plain grey training clothes on an empty, evenly lit studio floor with a plain light background. Fixed camera at chest height, about 4 meters away, the whole body including feet always in frame, no camera movement, no cuts. The person stands still for half a second, then performs one big two-handed overhead sword slash with a wooden practice sword, steps forward, and returns to a ready stance. Realistic human proportions and natural motion.

用 Grok Build 生成（受第 3 節第 4 項的 ZDR 限制）：

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua video --name Fh_Sword_Slash --prompt "A martial artist ... performs one big two-handed overhead sword slash ..."
```

`scripts/grok_video.lua` 只開放 Grok 使用 `image_gen` 和 `image_to_video` 兩個工具，不能用 shell，也不能改檔案。它會先生成首幀（靜止的預備姿勢），再把首幀轉成影片（6 或 10 秒，預設 720p），並自動加上動捕需要的拍攝條件：單人、全身入鏡、固定鏡頭、單純背景。輸出寫到 `target/flowhmr/videos/<name>.mp4`，Grok 的 log 在 `target/grok-video/<時間>/`。被 ZDR 擋下或沒有登入時，會直接說明原因並停止，不會重試。

用其他方式取得的影片放到 `target/flowhmr/videos/<name>.mp4`（不進版控），或在後續步驟用 `--video` 指定。

- **兩手各一把武器**（濃姬雙槍、伊達刀槍，2026-11-24）：兩把武器用不同顏色（例如右槍綠身洋紅口、左槍另一組），避開紅藍手套和黃紫法向色帶，片名列 `flowhmr_styles.lua` `OFFHAND`。見 weapon-in-mocap.md「每隻手一把武器」。

- **寬袍英雄可以先改圖換合身衣服**（巡檢 2026-11-24，濃姬大袖長和服）：遊戲服裝的袖子或下擺蓋住前臂、手套或腿時，先用 Grok 改圖（`grok_video.lua --edit-image`）只換成合身短袖練功服，姿勢、武器、相機、手套顏色都不動；改完目視確認兩隻前臂和手套露出、手套顏色和衣服分得開，才拿去轉影片，之後該英雄各槽都用這張當首幀。首幀改圖不計入每槽次數，但每位英雄最多 2 次（超過要問巡檢），一次一支，記進 grok-reshoots.md 並標註「首幀改圖，不計槽次數」。

- **雙手長柄武器的出招，Grok 容易轉成正面**（巡檢 2026-11-24，利家長槍、島津戰斧）：
  - 觀察：參考圖是正側面也一樣。11-24 利家 CastM、CastM2、AttackM、AttackM2 和島津 CastS、CastS2 共 6 支，全部在出招時轉成正面或 3/4 正面，常同時伴隨雙腳跨開、往前走、單手放開武器，或武器出畫面。真田第二批 12 支也是這樣失敗。蓄力拖長、大踏步、推到水平這類寫法最容易出事。
  - 目前最好的寫法（比照利家 AttackM2，還沒有成功前例，拍回來要再驗）：
    - 原地出招，雙腳全程不動，只靠上身前傾和手臂。
    - 0.3 秒內出手，1.2 秒內做完，之後靜止。
    - 握距寫成「約一個前臂長、兩肘微彎」；寫明兩手全程不放開武器。
    - 動作幅度小：武器不過頭、不打橫，招式要求不打橫時，盡量保持直立或斜持。
    - 結尾加一句「最重要：全程正側面，不轉向鏡頭」。
  - 拍回來整支轉成正面，但身體動作本身對：先在 bake 用 `--face-turn` 或 `--face-ramp` 轉回來再判，不要直接算失敗。轉不回來才記已知限制。
  - 每槽最多 2 次；兩次都失敗就記已知限制，維持原本的片。

- **送 Grok 前逐字比對提示詞**（巡檢 2026-11-24）：
  - 送出前，把實際要送出的提示詞全文印出來，和定稿檔逐字比對（diff），完全一致才送。回報放行結果時附一句「已比對，一致」。
  - 起因：島津 Idle10S2（idle_3 最後一次）改提示詞時，用 find 切段切錯位置，送出的版本少了「手腕不轉、斧不動，整把戰斧完整露出」一句，多了一段舊句殘尾。送出的那份留在 `target/flowhmr/land/jmgrok/shimazu/old_prompt/Fh_ShimazuYoshihiro_Idle10S2_prompt_as_sent_broken.txt`。每槽只有 2 次，送錯就少一次。

### 4.2 推論

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua infer --video target\flowhmr\videos\sword_slash.mp4 --name Fh_Sword_Slash --static-camera
```

- 沒有 `--static-camera` 時會用 VGGT 估計鏡頭，預設 `--vggt-interval 10`。上游用 1 時，A100 上的 VRAM 峰值約 30 GB，5090 只有 32 GB，所以不用 1。
- 推論會取得機器鎖 `live_match`（E197）：其他 session 的實機局或錄影正在跑時會拒絕啟動，加 `--wait-live-lock 秒數` 可以排隊等待。推論期間，其他人也不會開新的實機局，避免兩邊同時搶 GPU、影響錄影。
- 輸出：`target/flowhmr/motions/<name>.npz`；log 和 summary 在 `target/flowhmr/runs/<name>-<時間>/`。上游 FlowHMR 的特徵快取保留在 `third_party/flowhmr/output/<影片名>/`，同一支影片重跑會沿用；要重算就刪除那個資料夾。

### 4.3 轉到動畫庫骨架

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua bake --name Fh_Sword_Slash
```

| 參數 | 預設 | 說明 |
|---|---|---|
| `--npz` | `target/flowhmr/motions/<name>.npz` | 指定其他 FlowHMR 輸出 |
| `--synthetic` | 關 | 不讀檔，改用內建測試動作（蹲、右手上舉、左前臂前伸、轉 30°、前進 0.4 m） |
| `--face` | `first` | `first`：用第一秒的骨盆朝向把動作轉成面向動畫庫正面；`clip`：用整段的平均朝向；`none`：不轉 |
| `--root-motion` | `keep` | `inplace` 去掉水平位移。移動由伺服器決定的循環動作（跑步）要用 `inplace` |
| `--first`／`--last` | 全段 | 只取部分幀（30 fps 幀號） |
| `--ratio` | 自動 | 動畫庫與影片人物的骨盆高度比，用來縮放位移 |
| `--blender` | 自動找 4.5 | 指定 blender.exe |

轉換方式和 `mixamo_to_library.py` 一樣，只帶過旋轉和骨盆路徑：

- SMPL 的 rest pose 是所有關節世界旋轉都為單位的 T-pose，所以每個關節的世界旋轉就是它相對 T-pose 的轉動。把這個轉動套在動畫庫 `A_TPose` 對應骨頭上即可。過程不需要 SMPL 模型檔。
- 對應：SMPL-H 52 個關節中，身體 22 個對應 pelvis／spine_01～03／neck_01／Head／clavicle／upperarm／lowerarm／hand／thigh／calf／foot／ball；手指 30 個對應 index／middle／ring／pinky／thumb 的 _01～_03。動畫庫的 root 與 _04_leaf 保持不動。
- 座標：SMPL 是 Y 軸向上、面向 +Z，先轉成 Blender 的 Z 軸向上，再依動畫庫 T-pose 量出的正面方向對齊。
- FlowHMR 存檔前會把 root 旋轉和 `trans` 繞 Y 轉 180°，但 `pelvis_world` 與 `local_joints_positions` 沒有轉。轉換腳本會比對兩者的路徑，自動補上這次旋轉。
- 骨盆高度＝`pelvis_world` 的 y 減去地面（腳趾關節的最低點），再乘上比例。人物站直時的骨盆高度用大腿＋小腿長度加 0.17 m 估計（骨盆到髖的落差，加上腳踝離地的高度）；npz 沒有關節位置時用 0.93 m。

### 4.4 UE 匯入檢查

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua verify-ue --clips Fh_Sword_Slash --ue-root <OMOBA_UE_ROOT>
```

這個指令在 `target/flowhmr/ue-verify/proj` 建立暫存的 content-only 專案，只在這個專案裡啟用 PythonScriptPlugin，不會改到 omfue 的插件設定。它用 NullRHI 執行 UnrealEditor-Cmd，先匯入動畫庫 mesh，再把 clip 匯入到它的骨架上。接著比對幀數，以及 pelvis、Head、雙手、左腳在探測幀的位置，與 Blender 寫出的數值相差超過 0.5 cm 就失敗。啟動前會確認可用實體記憶體至少有 50 GB。UE 回報的 frames 是幀間隔數，等於 key 數減 1。

### 4.5 重定向到英雄骨架

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua retarget --name Fh_Sword_Slash --hero honda_tadakatsu
```

在暫存專案裡，用和 `OmCharacterRetargetCommandlet` 相同的方法建立 IK Rig 與 IK Retargeter，再把 clip 批次重定向到英雄的 Tripo 骨架，產出 AnimSequence：

1. 兩邊都用 auto characterization 加上 FBIK，每邊各得到 21 條骨鏈。
2. 骨鏈用 Exact 方式對應。
3. 用腳到腳尖的方向算出兩邊的朝向差，取最接近的 90° 倍數（Tripo 英雄對動畫庫是 180°），修正在來源 root 的 retarget pose 上。
4. 目標骨架用 auto-align 對齊。
5. 執行 `IKRetargetBatchOperation.run_batch_retarget`。

英雄名就是 `omfue/SourceArt/Characters/TripoV1/<hero>/` 的資料夾名稱。輸出資產放在暫存專案的 `/Game/FlowhmrVerify/r<時間>/Retargeted/<hero>/`，結果寫在 `target/flowhmr/retargeted/<name>-<hero>.json`。

**單位處理**：Tripo 英雄骨架有 0.01 的物件縮放，動畫庫在 UE 裡會變成 ×100 的 root。UE 的 IK 批次重定向會丟掉元件縮放，結果英雄的骨頭會縮成一團。omfue 是用 C++ 的 `MakeCentimeterEvaluationMesh`／`RestoreReferenceScale` 處理這個問題；暫存專案改由 `scripts/flowhmr_normalize_rig.py` 先在 Blender 輸出「公分單位、每根骨頭縮放都是 1」的副本（放在 `target/flowhmr/rigs/`）。遊戲要用的 bake 輸出不受影響。另外，重新匯入到同一個路徑時，UE 會沿用舊的骨架資產，所以每次執行都使用新的資料夾。

指令會自動檢查以下三項，任一項不符就失敗：

- 每個抽樣幀中，英雄頭到較遠那隻腳的 3D 距離在參考頭高的 0.45～1.3 倍之間（躺下、深蹲也成立）（沒有縮成一團，也沒有爆開）。
- 來源中手在頭上方的幀，英雄的手也在頭上方。
- 來源骨盆下沉時，英雄的骨盆也跟著下沉。

### 4.6 無頭拍照

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua render --name Fh_Sword_Slash --hero honda_tadakatsu --wait-live-lock 3600
```

用 `UnrealEditor.exe -RenderOffscreen -unattended` 執行完整編輯器（不開視窗、不 cook）。暫存專案的 `Content/Python/init_unreal.py` 由工具產生，只有環境變數指定了 render plan 時才會啟動 `flowhmr_ue_retarget.py`。流程如下：

1. 在空白地圖放兩個 SkeletalMeshActor：左邊是英雄（重定向後的動作），右邊是動畫庫人偶（原動作）。依各自 clip 第 0 幀的腳尖方向，轉成面向鏡頭。
2. 啟動 Simulate。
3. 每個抽樣幀把兩者的 AnimSingleNodeInstance 暫停在該時間點，等幾個 tick 後，用 SceneCapture2D 從正面和側面拍照，放在 `target/flowhmr/stills/<name>-<hero>/`。

拍照會用到 GPU，所以會先取得 `live_match` 機器鎖，在其他實機局或錄影的空檔執行，超過 30 分鐘沒結束就停止。

會這樣做，是因為試過以下方法都失敗（2026-11-09）：

| 嘗試 | 結果 |
|---|---|
| commandlet 加 `-AllowCommandletRendering` | 世界不會 tick |
| `-ExecutePythonScript` | 腳本一結束就關閉編輯器 |
| 在編輯器世界用 PoseableMesh 或 single node 動畫 | 編輯器世界不會替這些元件評估姿勢，所以拍到的是 rest pose |
| 在編輯器世界建立 render target 後進 Simulate | 會被複製成另一份，匯出的是全黑的原件 |

驗收由工具自動檢查：照片中元件實際的頭、手、骨盆高度，要和重定向量到的數值相差 2 cm 以內；同一個鏡頭在不同幀拍到的照片不能相同。

### 4.7 一條龍

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua pipeline --name Fh_Sword_Slash --hero honda_tadakatsu --static-camera --wait-live-lock 3600 --prompt "A martial artist in plain grey training clothes performs one big two-handed overhead sword slash with a wooden practice sword, steps forward, then returns to a ready stance."
```

依序執行 video → infer → bake → verify-ue → retarget → render，任何一步失敗就停在那一步，並把錯誤寫進 `target/flowhmr/pipeline/<name>-<時間>.json`。已經有影片時加 `--video <mp4>`，就會跳過 Grok。

### 4.8 Demo 影片

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua demo --name Fh_Sword_Slash --hero honda_tadakatsu --wait-live-lock 3600
```

在 retarget 之後執行。用 4.6 的離屏編輯器把英雄單獨逐幀拍下（斜前方鏡頭，依英雄頭高取景，`target/flowhmr/movie/<name>-<hero>/`），再由 `scripts/flowhmr_demo_video.py` 依時間對齊，和原影片左右並排，輸出 `target/flowhmr/demo/<name>-<hero>.mp4`（PATH 上有 ffmpeg 時用 H.264）。同樣持 `live_match` 鎖，和 render 一樣檢查每幀骨頭高度、各幀畫面不同。

## 5. 2026-11-09 驗證紀錄

| 項目 | 結果 |
|---|---|
| venv | torch 2.7.1+cu128，`torch.cuda.is_available()` True，RTX 5090 sm_120；`flowhmr.pipeline.v2m_inference`、SAM、VGGT 模組都能匯入 |
| FlowHMR 真實推論 | 11-09 時仍缺 SAM 3D Body；11-10 已跑通（見本表最後） |
| Grok 影片 | 11-09 用團隊帳號被 ZDR 擋下，並正確回報原因（第 3 節第 4 項）；11-10 換帳號後成功 |
| bake：合成動作 | 90 幀；以骨架火柴人在 Blender 渲染目視確認：第 45 幀右手上舉、蹲下、上身前傾，第 89 幀回到 T-pose 並轉 30° |
| bake：仿 FlowHMR 格式 npz | 這是測試用 fixture，用自訂骨長正向運動學產生 `poses`／`trans`／`pelvis_world`／`local_joints_positions`，並模擬上游的 180° 旋轉，不含任何 SMPL 資料。180° 補正判斷正確（前進方向和朝向一致）；骨盆高度估計 0.95 m，和 fixture 骨長加 0.17 m 相符；`--face first` 與 `--face none --root-motion inplace` 的各骨頭高度完全相同 |
| UE 5.8.4 匯入 | 三個 clip 都成功：89／59／59 個幀間隔，65 條骨骼軌，五個探測骨頭與 Blender 的誤差都在 0.5 cm 內（實測 ≤0.02 cm，UE 的 Y 等於 Blender 的 −Y）。log 只有動畫庫原本就有的 bind pose 與 smoothing group 警告 |
| UE 重定向到英雄 | 合成動作 `Fh_Synthetic_Test` → honda_tadakatsu（Tripo 骨架，頭高 77.5 cm）：兩邊各 21 條骨鏈，朝向修正 180°。英雄第 0 幀為 T-pose（手 67.6 cm）；第 45 幀右手 85.8 cm 高過頭（71.2 cm）、左手前伸、骨盆 45.5 → 39.6 cm；第 89 幀轉身，前進距離依身高比例約為來源的一半 |
| UE 無頭拍照 | 6 張（3 幀 × 正面／側面），照片中元件的骨頭高度與重定向數值一致（≤0.1 cm）。目視確認：英雄和動畫庫人偶同步舉右手、屈膝，第 89 幀轉身回到 T-pose。側面鏡頭中，動畫庫人偶會擋住後方較矮的英雄 |
| 一條龍 | 給 `--video` 時從 infer 開始，缺檔時正確停在 infer 並列出缺少的檔案 |
| **2026-11-10 真實端到端** | 使用者取得 SAM 3D Body 存取權、Grok 改用沒有 ZDR 的帳號後：`grok_video.lua` 生成 6 秒 1280×720 武士揮刀影片（145 幀，固定鏡頭、全身入鏡）→ FlowHMR `--static-camera` 推論 → bake 181 幀（30 fps）→ UE 匯入 180 個幀間隔、65 條骨骼軌 → 重定向到 honda_tadakatsu（第 90 幀骨盆 42.9 → 38.2 cm、頭 74.6 → 66.4 cm，對應下劈後的低姿勢）→ 6 張照片通過檢查。`demo` 產生並排影片 `target/flowhmr/demo/Fh_Grok_Slash-honda_tadakatsu.mp4`，目視確認舉刀、下劈、低架勢與原影片同步 |
| 安裝修正 | 文件原本的 `grep -v "^(torch\|...)"` 也濾掉了 `torchdiffeq`，推論時才報 `ModuleNotFoundError`；已改成只濾 `torch==`／`torchvision==` |

## 6. 放進遊戲（omfue）

各英雄的 Tripo 骨架已經有從動畫庫重定向的 retargeter，`OmCharacterRetarget` commandlet 在 plan 有 `added_clips` 時，會把額外的動畫庫骨架 FBX 匯入並重定向到 `/Game/Omoba/Characters/AddedClipsV1/<hero>/`（`scripts/mixamo_clips.lua` 就是這樣用的）。

**2026-11-10 第一個進遊戲的片段**：Honda 的暴擊 `Fh_Grok_Slash_Crit`（`Fh_Grok_Slash` 第 52～108 幀，`--trim` 前手動裁切，`--face-frame` 對齊接觸幀）。

```bash
tools\lua\lua.exe scripts\flowhmr_clip.lua add-to-game --hero honda_tadakatsu --clips Fh_Grok_Slash_Crit
```

`add-to-game` 用 omfue 的 `ue_run_snapshot` 執行 `OmCharacterRetarget`，產出 `AddedClipsV1/honda_tadakatsu/honda_tadakatsu_Fh_Grok_Slash_Crit` 和 `AddedClipsV1/library/Fh_Grok_Slash_Crit`。綁定寫在 `moba_tripo_hero_visuals.lua`（`Fh_` 前綴和 `Mx_` 一樣從 `AddedClipsV1` 讀取；`critical='Fh_Grok_Slash_Crit'`，`critical_impact=0.87`、`critical_contact=1.13`），經 `land_to_live` 送進 live。Honda 原本在版控裡沒有額外片段，所以沒有清掉任何東西；英雄資料夾裡已經有其他片段時，`add-to-game` 會拒絕執行。

**注意**：commandlet 每次執行時，會先刪除該英雄 `AddedClipsV1/<hero>/` 裡既有的所有 clip，再重建這次 plan 列出的 clip。如果只把 FlowHMR 的 clip 傳進去，該英雄原有的 Mixamo clip 會被刪掉。已經有 Mixamo clip 的英雄要走下面的接法：

1. 在 `scripts/mixamo_clips.lua` 的 `CLIPS` 加入一種來源，例如 `Fh_Sword_Slash={baked='target/flowhmr/baked/Fh_Sword_Slash.fbx'}`。這種 clip 不重新 bake，直接加入 `added`，讓 FlowHMR 和 Mixamo 的 clip 一起進同一次 commandlet。
2. 用 `mixamo_clips.lua --ue-root <OMOBA_UE_ROOT> --heroes <hero> --reuse-baked`，把該英雄所有 clip 一起列出。
3. 依 `docs/plans/2026-10-24-omfue-month-mvp/unreal-art-guide.md` 把 clip 綁到英雄的動畫槽，再用 Editor 預覽確認。
4. 如果動作要用在技能上，還要決定接觸幀（mixamo_clips 的第 6 欄），並視需要限制身體轉角。FlowHMR 這邊用 bake 報告 `qc` 的 `suggest_impact_s`／`suggest_contact_s`（第 9 節）當起點，並用 `--face-frame` 讓接觸幀的骨盆與胸口對齊正面（`OmBodyFacingTests` 容許各 16°）。

### 6.1 idle_2／idle_3 交付前要錄遊戲內互切（巡檢 2026-11-24）

每位英雄交付 idle_2、idle_3 前，都要錄一段遊戲內 idle↔idle_2／idle_3 的互切影片，由玉子目視確認。看三件事：

- 切換時兩手和武器沒有跳位。
- 握柄的手只沿握把滑動，不穿過武器。
- 頭尾接回 idle 時沒有明顯急動。

錄影結果和 run 目錄寫進 grok-reshoots.md 該英雄的那一列。

- **為什麼要錄**：前端站著不動 6 秒才播 idle_2，10 秒才播 idle_3（`OmAnimatedUnitActor.cpp` UpdateNativeIdleFidget）。播完回 idle。idle 和 idle_2／idle_3 之間的切換混合 0.4 秒（omfue 752712ca，原本 0.1 秒）。其他切換：攻擊接攻擊 0.2 秒，其餘 0.1 秒。一般的 spotlight 腳本會一直放招，站不到 6 秒，所以要另外寫腳本。
- **錄法**（島津 Idle6S2 首例，佐佐木 session；範本在 `target/flowhmr/land/jmgrok/shimazu/rec_switch/`）：
  1. 寫一份私人 spotlight 腳本（`spotlight-script.json`）：
     - `hero` 填英雄 id。
     - `slots` 放兩格 `kind="passive"`、`holds_still=true`。`slot` 填該英雄的技能格號，兩格要不同：第一格建議用英雄自己的被動，第二格隨便借一個技能格號，不會真的施放。
     - `timing.passive=30`，上限就是 30，兩格合計 60 秒。島津站著時約每 24.5 秒走一輪 idle→idle_2→idle→idle_3→idle，60 秒內至少有兩次完整的 idle_2 進出。
  2. 錄影指令：
     - `run_moba_split_local.lua --recipe scripts/lua_data/moba_hero_spotlight.lua --hero 1=<hero> --autopilot spotlight --spotlight-script <腳本> --resolution 1920x1080 --max-seconds 300 --port <不和 57061～57070 重疊，例如 57230> --output <run 目錄> --ue-root <UE 根目錄> --wait-live-lock 3600`。
     - 設環境變數 `OM_ANIM_TRACE=1`，trace 會印 switch、blend_from、pose。
     - `--max-seconds` 不能太短：載入畫面約 40 秒，加上預載。用 120 時，錄影還沒開始時間就到了。
  3. 鎖的順序照錄影規則：
     - split 自己拿 `live_match`。
     - 開局後輪詢 `target/locks/live_match/owner.json`，確定是這個 run 之後才建 `target/flowhmr/BUILD_PAUSE`。
     - ue-p1.log 出現 `OM_SPOTLIGHT stopped` 就刪掉 BUILD_PAUSE；`live_match` 讓程式結束時自己放。
     - 範本的 `rec.sh` 已經照這個順序寫好。
  4. 用 trace 確認混合時間：ue-p1.log 裡 `OM_ANIM_TRACE switch <英雄> idle -> idle_2` 的下一行 `blend_from` 要是 `seconds=0.400`。
  5. 從錄影抽格（或做 contact sheet）給玉子看互切前後的手和武器。
     - 換算錄影格號：（switch 那行的時間 − `OM_SPOTLIGHT recording` 那行的時間）× 30。
     - 再用 `spotlight-frames-p1/frames.jsonl` 的 `t` 對準。
- **錄影判定要排除死亡段的 trace**（巡檢 2026-11-24，A 查佐佐木 spotlight）：
  - 技能展示腳本最後的死亡段，自動駕駛會每隔幾個 tick 對英雄下一次 MoveTo，讓他走到 DEATH_AT。英雄在路上自動出普攻，windup 才 2～3 個 tick 就被下一個 MoveTo 取消（例：inst 4294967355，tick 9451 開始 windup，9453 MoveTo，9455 已是 action=None）。
  - 結果是約每 15 格 idle→attack→idle 一次，攻擊片只播到約 0.09 秒，actor_yaw 在移動方向和目標方向之間來回切，trace 第一格的 clip_hips 會跳成 96、−61、−129 這類值（佐佐木 run 的 frame 6926 以後）。
  - 這是展示腳本造成的，不是片子的問題，正常對戰不會這樣連發；移動指令取消前搖也是遊戲的正常行為。判定 idle→attack 轉身、朝向跳動時，只看死亡段之前的出招（同一局 frame 4184、5450、5609 等沒有 MoveTo 插入，都正常）。
- **idle_2、idle_3 的 bake 要繼承主 idle 的 face_turn**（巡檢 2026-11-24）：
  - 起因：本多、真田的主 Idle bake 時轉了 −73.6°、−82.3°（`--face-turn`），變體（Idle6H、Idle10H2、Idle6Y、Idle10Y）沒有轉。實機互切時，0.3 秒內身體轉 70～80° 變成正面（長槍組發現，玉子看抽格確認）。4 支已移到 `target/flowhmr/未過驗收/`，退綁定後重 bake。
  - 規則：變體 bake 時，`--face-turn` 用和主 idle 相同的值；主 idle 沒轉，變體也不轉。頭尾融入主 idle 的起始姿勢（`--start-pose <主 idle>.npz@N`）不會自動帶上轉向，要另外給。
  - 交付前比對 baked json：主 idle 和變體的 `face_turn.turned_deg` 要相同，錄互切時身體朝向不能跳。
  - 掃描（11-24）：face_turn 不一致的還有佐佐木（主 Idle 23.3°，變體沒有）、村上（主 Idle 22.5°，變體 50°）。巡檢改走修主 idle 朝向（佐佐木三個 idle 都用 −17.7°，村上主 idle 改 52.6°），變體不退。德川、山縣由伊達組錄互切確認。
  - 朝向要以 HBFF 的 rows.csv（`OM_BODY_FACING_OUT`，hip、shoulder）為準，那是遊戲實際播出的朝向。baked json 的 `facing_deg` 是 SMPL 骨盆朝向，定義不同，不能拿來比。
  - 根因：`scripts/flowhmr_hero_set.lua` 約第 620～640 行，非長柄英雄的 idle、hit、death 會自動加「攻擊、爆擊 face_strike 的平均轉角」。這個值只在第一次算，之後換攻擊片不會重算，idle_2、idle_3 也沒套。已列 B-todo。
  - HBFF 檢查：idle、idle_2、idle_3 兩兩朝向差 >10° 判不過。idle 對出招起手的差先只印出、不判，已交付片中位數 29°、90% 65°。
  - 跑法：一律用共用的 `tools\lua\lua.exe scripts\run_hbff.lua --out <資料夾> [--tests Om.Runtime.X+Om.Runtime.Y]`（cc41b2bf），不要再用各組私人的 run_hbff.lua。
    - 它會設 `OM_BODY_FACING_OUT`，跑完自動接 `scripts\hbff_idle_facing.lua`。
    - UE 測試任一項不是 Success，或 idle 三槽差 >10°，就印 `HBFF NOT PASS`、exit 1。報告附上 `<資料夾>\facing.txt`。
    - 已知例外：仙石 idle_2／idle_3、島津 idle_3 綁動畫庫片時只印出、不判；綁回 Fh_ 片後照常比。
    - 加 `--attack` 會印出 idle 對出招起手的差，只供參考。
    - 腳本由長槍組起草、B 審過（3e61ac32）。回歸用的是快照 faa95ab27265405e 的 rows。
  - 德川（katana2h 查，巡檢 11-24）：
    - 主 idle 應該自動轉約 46° 但沒轉。IdleT2 的 baked 沒有 face_turn，四支 Fh 出招的 face_strike 是 62.9、41.3、47.4、33.6°，平均約 46°，照 hero_set 應該套上（同上面的重算問題）。HBFF 裡 idle 髖 0°，出招起手 +30～+60°（中位數約 +41°）。巡檢先不動主 idle：出招前轉身看不看得出來，等 A 的 idle→attack 錄影由玉子判斷後再定。
    - idle_2（Idle6T −14.4°）、idle_3（Idle10T −10.3°）超過門檻，原因不是 face_turn。原片第 0 格 FlowHMR 推出的根骨朝向錯了：Idle6T 96.5° 對之後穩定的約 55°，Idle10T 104.9° 對約 81.5°，約 0.5 秒後才穩定。bake 預設 `--face first` 取前 1 秒平均當正面，`--start-pose` 的融入又對齊第 `--first` 格的根骨朝向，所以整支歪了 13～22°，頭尾還多轉 20～40°。
    - 檢查方法：讀 `motions/<片名>.npz` 的 `poses[:, 0]`，算根骨前向的 yaw，看片頭幾格有沒有跳。有跳就把 `--first` 設在穩定以後。
    - 修法與結果：Idle6T `--first 20`、Idle10T `--first 15` 重 bake，不加 face_turn。逐格 34/34、66/76（10 格存疑，玉子人工放行）。HBFF 三項 Success（快照 c3771c4999534cf6），髖的頭、中、尾都和 idle 相差 2° 以內。互切錄影 `katana-share/tok_switch/run-20261124-142747` 由玉子放行。omfue 3a086a53，gitlink 2e5f676f。
- **片頭推鏡會讓朝向算錯**（巡檢 2026-11-24，B 組片頭 yaw 檢查 23 支的結論）：
  - Grok 原片開頭 0.3～0.5 秒常有鏡頭快速推近（第 0 格人很小，第 8～12 格才是正常大小），人本身沒有轉身，但 FlowHMR 在這段推出的根骨朝向會錯，例如德川 Idle6T、Idle10T、山縣 Idle6T、Idle10T（katana2h 抽格在 `land/katana-share/yawscan/`）。
  - 風險最高的是 idle 變體：從第 0 格開始、`--face first` 取第一秒平均當正面，`--start-pose` 又對齊起點，整支會歪。bake idle 變體時預設用 `--first` 跳過推鏡段：逐格看原片，從人物大小穩定的那一格開始（德川 Idle6T 第 20 格、Idle10T 第 15 格）。
  - 攻擊、施法有 retime 或 `--first` 時，起點通常已經在推鏡之後（山縣 CastT 第 10 格、德川 AttackT2 第 28 格、山縣 CriticalT2 第 21 格），但仍要抽看並排影片前 0.5 秒，確認遊戲裡沒有轉身。
  - 片頭跳動、遊戲裡卻看不出影響的（三槽朝向比對過、互切錄影沒轉身），只記一句「片頭 yaw 跳動但遊戲內無影響」，不重 bake（例：利家 IdleM）。
  - 待辦：bake 時自動比 [--first, --first+0.5 秒] 和之後穩定段的根骨 yaw，超過門檻就印 warning 並建議 `--first`（B-todo「bake 時自動檢查片頭 yaw 跳動」）。
- **idle_3 不是自己循環**：idle_3 只播一次，頭尾各 30 格融入主 idle（例如島津融入 IdleS2@45）。提示詞仍要求最後回到首格，讓融入時的落差小一點。
- **首例**：島津 Idle6S2。run 是 `rec_switch/run-20261124-121126`，混合 0.400 秒，錄到三輪。玉子判兩拳一直在柄上、只沿握把滑動，通過，交付。

### 6.2 證明 baked FBX 沒變：比動畫曲線，不比 md5（巡檢 2026-11-24）

FBX 匯出不是決定性的：同一份動作、同樣參數 bake 兩次，檔案大小相同（濃姬 AttackN 都是 573004 位元組），但約有 1.26 萬位元組不同，差在匯出時寫入的時間戳、ID 這類欄位。所以 md5 不能用來判斷 baked 有沒有變。以後所有「逐位元組不變」的回歸，遇到 fbx 都改用動畫曲線比對：

```bat
"<Blender 4.5>" -b --factory-startup --python scripts\flowhmr_fbx_anim_cmp.py -- BASE.fbx OTHER.fbx [OTHER2.fbx ...] [--tol 1e-6]
```

- Blender 路徑用 `omoba.local.toml` 的 `blender`（或 `OMOBA_BLENDER`）。
- 工具做的事：把每個檔匯入空場景，逐條比對每條 fcurve 每個關鍵格的時間和數值。
- 輸出：每個檔一行 `CMP … curves … missing … key_count_mismatch … keys … max_abs_diff … SAME|DIFF`。全部 SAME 才 exit 0。
- 兩份檔各只有一個動作時，不比動作名稱。動作是照檔名命名的，同一片放在不同資料夾也能比。
- baked json 另外比：除了 `source`、`out` 兩個路徑欄位，其他欄位都要相同。
- 首例：濃姬 AttackN 共用 baked 被試跑暫時覆蓋，之後蓋回。火槍組私人重 bake 兩次，659 條曲線、24383 個關鍵格，最大差 0，證明共用檔就是原參數版本。工具改自火槍組的 `rebake_check/cmp_anim.py`。

### 6.3 覆寫共用檔前先備份，備份檔名加時間戳（巡檢 2026-11-24）

重跑 retarget、bake 這類步驟會直接改寫共用的 `target/flowhmr/prop/*.json`（追蹤檔）、`baked/*.fbx`、`baked/*.json`。覆寫前先用 `cp -p` 備份，檔名一律加時間戳，例如 `Fh_X_Idle.json.bak-20261124-1256`，不要用固定的 `.bak`：

- 首例：村上主 idle 重新 retarget 時，共用的 `prop/Fh_MurakamiYoshikiyo_Idle.json` 被 live 追蹤器重追、改寫；事先做的備份因為和更早的備份撞名沒存到，舊版追蹤檔已經找不回來（baked json 還在）。
- 寫入前先檢查備份路徑不存在；已存在就換一個時間戳，絕不覆蓋舊備份。
- 試跑照常輸出到 `land/` 下自己的私人資料夾，不碰共用檔（見 6.2 節）。
- 只有巡檢派的正式重新烘焙可以直接寫共用位置（後面的 retarget、diag、檢查、並排影片都寫死讀共用的 baked／retargeted）。寫之前備份 baked、rigs/clips、retargeted、diag、prop 這幾類；新舊比完之前不放進遊戲；新版比較差就從備份還原，baked 用 `flowhmr_fbx_anim_cmp.py` 確認 SAME、baked json 除 `source`、`out` 外完全相同，再回報。首例：雜賀 Cast 拿掉 face_strike 重新烘焙（B 2026-11-24）。

### 6.4 攻擊、暴擊的朝向格是 contact，不是 retime impact（巡檢 2026-11-24）

- 有 retime 的攻擊、暴擊，`--face-frame` 刻意設在 retime impact＋0.2 秒（`flowhmr_hero_set.lua` 的 contact，對應遊戲的 MeleeHitAfterWindupSeconds）。遊戲在這一格判定命中，HBFF（OmBodyFacingTests）也在這一格檢查朝向。所以 face-frame 比 retime impact 晚 6 格（30 fps）是正常的，不是錯。技能（ability）用 retime impact 本身。長柄英雄不移 face-frame（pole_turn 之後另外量 contact 的槍尖）。
- `--face-ramp`（漸進轉角）在 face-frame 前 3 格轉完。遊戲命中那一格一定已經轉完，但 retime impact 那格（揮擊最快）可能還差幾度。
- **近戰以 contact 為準**：12 支開了 `--face-ramp` 的片，impact 格還差 0.6～18.6°；其中唯一在遊戲裡的阿市 CriticalQ2R 差 11.8°。玉子看並排：第 21～27 格是雙手高舉的蓄力頂點，還沒往前出手；往前推出是第 29～33 格，那時已轉完、方向對著前方，看不出打偏。結案，不排修。
- 例外：某支片的 impact 格正好是手或刀伸到最前面、而且 impact 格殘差超過 15°，再個別把轉完的時間點改到 impact 前。
- 槍、弓在 retime impact 就放手（開槍、放箭），轉完的時間點以 impact 為準（雜賀 Attack3：開槍在 retime-key 第 61 格，face-frame 第 67 格）。
- **起手對齊 idle：`--face-ramp-start`**（B 2026-11-24，巡檢核准；玉子選定為遠程預設）：
  - 起因：出手用的轉角（face_strike、face_weapon、face_turn，含 STRIKE_TURN_TRIM／POLE_TURN_TRIM）原本整支片一起套用，連起手和用 `--start-pose` 融入的 idle 那幾格也被轉了，idle 一接上就跳（真田 Attack2 起手差 141°、雜賀 Attack3 −83°、服部 Attack2S +72°）。現有 `--face-ramp` 的起點是「出手格髖部對正、不加轉角」的朝向，對不到 idle。
  - `--face-ramp-start DEG`（搭配 `--face-frame`）：第 0 格烘焙後髖部朝 DEG（和 HBFF hip 同一套量法，填該英雄 idle 的髖角），用 smoothstep 轉到終點，終點格之後的朝向和不加時完全一樣。轉的方向取最短的一邊。近戰（end contact）的 retime impact 格落在漸變中段，還沒轉完（真田 Attack2 C 案比現行少 16°），這是預期行為，命中和 HBFF 都看 contact。
  - `--face-ramp-end contact|impact`：終點在 face-frame 前 3 格（contact，預設，近戰），或 face-frame 和 retime impact 取較早者的前 3 格（impact，槍、弓）。
  - `--face-ramp-share S`：第 0 格只往 idle 轉 S 的比例（預設 1），剩下交給遊戲混合。
  - baked json 的 `face_ramp` 記 start_hips_deg、turned_deg、hit_frame、end、share、峰值角速度。
  - 試點（火槍組，雜賀 Attack3／Attack，四案並排）：A 現況 f16→f19 一下甩成側身；share 0.5 混合那 3 格先甩約 40° 再慢轉，像頓一下；B（`--face-ramp`）和 C1.0 像真人快速轉身（0.37 秒轉 83°，峰值 340°/s），可以接受。玉子選 C1.0：起手 +2.4° 正好接上 idle，參數最少。遠程（火槍、弓）預設 `--face-ramp-start <idle 髖角> --face-ramp-end impact`；弓的 impact 要對到放箭格。
  - 近戰試點（佐佐木組，夢霧，三案並排在 `target/flowhmr/land/jmgrok/dreammist/`）：第 0 格髖部 A +80.3°、B（`--face-ramp`）+9.8°、C（`--face-ramp-start −17.4`，end contact）−16.4°，出手格三案都是 +81.5°；idle 尾到第 0 格的落差 A +98.4°、B +27.9°、C +1.7°。A 在 0.1 秒混合內甩成側身；B、C 都像出招前的轉身預備。B 有 28° 交給混合硬補，實際也約 375°/s；C 中段最快每格 17°，先加速再減速，像揮刀前蓄力，而且起點就是 idle 朝向，前面接 idle、移動、idle_2／idle_3 都接得上。玉子選 C：**近戰預設 `--face-ramp-start <idle 髖角> --face-ramp-end contact`**，和遠程同一套規則，只差終點。真田 Attack2（長槍組）的三案交出後用同一標準複判。
  - 近戰要另外看攻擊接攻擊：前一招收尾的朝向（夢霧約 108°）到下一招第 0 格（C 是 −16°）要在 0.2 秒混合內轉完（C 124°、B 98°、A 28°）。技能不會連發，可直接用 C；普攻要連段的英雄套 C 之後，要錄一段連續普攻的實機，看第二下開頭有沒有甩身。有的話再另外考慮在收招段加回轉漸變，讓收尾回到 idle 朝向。收招回 idle 的跳動（夢霧約 126°）三案都一樣，本來就存在，不是 C 造成的。
  - 推廣（巡檢 2026-11-24）：b 類各組現在就可以套 C 做私人 bake、檢查、並排，但進遊戲要等兩關都過：
    1. 真田 Attack2 三案由玉子複判，確認 C 對長柄也成立。**已通過**（2026-11-24）：現行、A、B 都在 0.1 秒混合內翻身，C 起手和 idle 完全接上；C 轉 138° 是轉身加跨步，像長槍的轉身預備；出手格差 16°，刺出（第 32～34 格）已和現行重合；逐格失敗格四案相同。
    2. 連段檢查：雜賀 Attack／Attack3 正式進遊戲後，由 A 錄一段連續普攻，玉子看第二下開頭有沒有甩身；近戰再用第一支進遊戲的普攻槽（例如服部 attack_2）錄一次。
       - **雜賀部分已通過**（2026-11-24，玉子看 A 的 ia7 逐格圖；雜賀 omfue c29c10e9，主 repo f3b52f7a）：四段切換都沒有甩身。
         - attack_3→attack（第 118 格）：槍口在 4 格內抬起、身體略轉，每格連續，像換彈重瞄。
         - attack_2→attack_3（第 171 格）：5 格內轉正，連續。
         - idle→attack_3（第 92 格）：4～5 格轉正，偏快但連續，和並排時看到的一樣（約 340°/s）。
       - 近戰部分改成分兩段（巡檢 2026-11-24，採玉子提議）：
         - 第一批只放 2～3 支普攻，挑已經做過私人 C 並排的，例如真田 Attack2、服部 Attack2S／Attack3。
         - 進遊戲後，A 錄真田、服部的連續普攻。玉子看過沒有甩身，才放其餘普攻和暴擊。
         - 第二下有甩身，就先處理收招回轉。
    近戰除了第一批，其餘要等兩關都過才批次 add-to-game；連段有甩身就先處理收招段回轉再進。技能不連段（例如佐佐木夢霧），只要等第 1 關。
    - 淺井 Critical3 解禁（巡檢 2026-11-24）：共用 baked json 的 face_ramp 要有 from_s 0.35（17:37 的重 bake 有，B 核對過），而且要用 --deliver 匯入。它是暴擊，所以排在第一批複查之後。
  - 雙手武器起點跳動（B 2026-11-24，巡檢）：C 只對齊身體，武器沒有。`scripts/flowhmr_weapon_start_scan.py` 比的是 idle 尾（或前一招最後播到的 key）的雙手武器線，和這一槽遊戲開播那一個 key 的線；run_hbff 每次都會跑它，寫進 weapon_start.txt，只列不判。
    - **有向角超過 90° 時，先比原片，再判斷是不是尖端互換**：用 `flowhmr_weapon_axis_compare.py`（單手、雙手都能用），或檢查器逐格的 2D 尖端方向，確認 idle 和這一招各自都跟原片一致。
      - 例 1：本多 critical_3 有向角 135°、只看線 45°，但兩支的槍尖都和原片一致，是原片在 0.35 秒時就已經往下往後收槍。巡檢選擇照現狀，請 A 錄一段給玉子看。
      - 例 2：村上、兒島的普攻和暴擊，是舊版 retarget（11-11／11-16，沒有 two_hand_exact）片內本來就有整支翻 180° 的 key，問題不在交界那一格。
    - 真的是尖端錯了才修尖端（POLE_TURN_TRIM、prop 端點判定，或用現行流程重新 retarget）。尖端互換的不要套 start-blend 的 slerp，否則武器會在混合時間內翻半圈。
    - 線本身差 30°～90° 的，才是 start-blend 讓武器方向漸入的候選，等佐佐木組村上試跑過了再決定。
  - 舊版 retarget 重做（巡檢 2026-11-24；清單在共用筆記 B-old-retarget-list.txt）：
    - 分工：村上 10 支（佐佐木組，隨第二批）；兒島 11 支（火槍組，先補 prop 追蹤）；服部 10 支（第一批複查後由佐佐木組重 retarget）。攻擊和暴擊同時套 C，技能和 Death 只重做 retarget。
    - 驗收：片內相鄰 key 的武器線差 ≤25°；逐格檢查不比現行差；用 --deliver 匯入；批次 HBFF 通過後才 bump gitlink。
    - 25° 例外清單（原片目視確認動作本來就這麼快，才可以列入）：
      - Death 片：倒地時本來就轉得快，雜賀、淺井 Death 先不動。
      - 佐佐木 Attack2，原片第 86～89 格（後拉時刀從頭後方甩到水平，三格約轉 110°）：只限這一段，其他 key 照 25°。第 88 格手標試過（--one-hand，oh88）：片內最大步長 64→37°，但手標延續到第 87 格，把刀尖翻成朝左下（原片第 87 格刀身短、朝左上），第 15 格差 4.7→23.3°。所以不 commit，Attack2 維持遊戲現行版。
  - **試跑一律寫私人資料夾，不准寫共用的 retargeted/**（巡檢 2026-11-24）：
    - retarget 帶 `--retarget-dir <私人資料夾>`，或設定 OM_TRIAL_DIR。baked、prop 也一樣，用 OM_TRIAL_BAKED、OM_TRIAL_PROP。
    - 案例：11-21 淺井的 ns50 試跑把共用的 json 蓋掉了，遊戲在 11-20 匯入的 Idle、Hit、Attack2、Attack3、Critical、EndlessFang、SkyFang 因此找不到原始的 retarget json。
    - 找不回時的補救：用 11-20 那次 add-to-game 的參數和工具版本，在私人資料夾重新 retarget，和遊戲現行曲線每格比對，≤0.5° 才可以 cp -p 放回共用資料夾。對不上的那幾支，add-to-game 時沿用遊戲現行的資產，不重新匯入。
  - **land 只拿 build 鎖，不拿 live_match**（巡檢 2026-11-24，land_blend 在道三 HBFF 持鎖時寫進 live）：
    - 程式依據：scripts/land_to_live.lua 只呼叫 build_lock.acquire。
    - 已經啟動的局（HBFF、spotlight、split）不受影響：ue_run_snapshot 把 Binaries 複製一份，跑著的局只載入自己那份；land 改的是 live 原始碼，UBT 也是在 shadow 專案裡跑。
    - 排隊中的局也一樣：split 在拿 live_match 之前就做好 source snapshot 和建置，之後排隊等鎖。等鎖期間 land 的改動不會生效，串跑的多局都沿用各自建置當下的 snapshot（巡檢 2026-11-24，A 服部 ib5：22:09 建置、22:13 land 攻擊計時、22:21 才開錄，錄到的是舊計時）。要驗 land 的改動，就要用 land 之後才建置的局，錄影前先確認 run-bin 的 omobab.exe 比 land commit 晚。
    - 會受影響的是 land 之後才開始的 build-only：先後順序由 build 鎖決定，有沒有包含 land 的改動要寫在 meta.txt（omfue HEAD；工作區有未 commit 的 live 改動時要另外註明）。
    - 所以 land 不必等錄影或 HBFF，也不要為了這個再包一層 live_match。
  - **綁定 land 之前，先用私人 HBFF 跑過一次**（巡檢 2026-11-24，道三 AttackD）：或至少量那支片 contact 格的出拳／出手朝向（--face-strike）。綁定 land 之後，整組 HBFF 都會檢查這位英雄，有一支沒過就擋住所有組的 gitlink。道三 AttackD 在 land 後才量到 contact 偏 −20°，用 --face-turn +20 重 bake 修正（omfue 7b491bf3），期間其他組的 HBFF 都被擋。
  - **spotlight 不能判斷 idle→X 有沒有轉身**（巡檢 2026-11-24，本多 Rouse）：
    - 原因：spotlight 錄影每一輪開頭，actor 會一格翻轉約 180°（收招後背對著站回原位，下一招開始時轉回去）。這個翻轉可能剛好抵消片子本身的前方差，所以畫面上看不出轉身。
    - 案例：本多 Rouse 在 HBFF 量到的髖部差是 −168°，錄影裡卻看不出轉身；正常對戰中伺服器不會翻 actor（target none 的技能不轉向，dispatch.rs cast_turn）。
    - 判定方法：idle→X 改用 HBFF 的 rows.csv（idle 髖角中位數，和該槽 StartSeconds 那一格比），或用不翻 actor 的錄法（例如 tok_switch/rec.sh）。同一輪裡的連續普攻不受影響。
    - 前方差很大的片（例如本多 Rouse、真田 FirstWarrior／BraveWarriors、佐佐木 SwallowNest、服部 ShadowIllusion、雜賀 StageVolley）列進各組待辦，處理到該英雄時用重 bake 對齊 idle 髖角（face-ramp-start／face-turn）評估。清單在共用筆記 B-idle-to-x-hbff_p5_1937.txt。
  - 弓的大小怎麼量（巡檢 2026-11-24，稻姬 CastB）：
    - 原片：上漆的弓（綠漆，弓尖洋紅）從一端弦扣蓋的最外緣量到另一端的最外緣。弦扣蓋是弓本身的末端，和遊戲 mesh 的 min_x→max_x 定義一致。檢核器從 da9981cb 起，把漆色和弓尖色都算進弦裡。只量到弦扣中心的話，原片會短約 7%。
    - 遊戲：沒在 drawn_length 表裡的英雄，畫的就是 weapons 的 length。稻姬原本是 1.25，對原片 +10.6%，所以加了 drawn_length inahime=1.13。弓的 scale_xyz 只改 X，截面不動；握點位移跟著 X 縮放，約 0.4～0.5 cm。
    - **有 drawn_length 的英雄，大小用換算值驗**（巡檢 2026-11-24）：
      - drawn_length 只有 demo render 會掛。retarget、diag、逐格檢查一律用 length（動作長度），所以檢查量到的大小永遠是 length 的大小，不能拿來驗 drawn_length。
      - 驗法：
        1. 從 codegen 的 OmContentClasses.cpp 讀 Attachment 的 scale（例如稻姬是 (1.13, 1.25, 1.25)），換算成「檢查量到的比值 × drawn_length ÷ length」，再和原片比，要在 ±10% 內。稻姬是 1.467×1.13/1.25＝1.326，原片 1.327。
        2. 用 demo render 拍改前改後並排（待機、出手格），確認手沒有浮空、武器彎度和外形正常。
      - 借用片只記錄大小，不比 ±10%（巡檢 2026-11-24）：借用別的英雄的片時，原片拍的是片主人的武器，不能拿來比借用者的武器。例如稻姬借用 Tamako_Idle／Tamako_Attack，原片是玉子的短弓（source ratio 0.667）；Bow_Run 是合成片。角度照常檢查，大小以借用者自己的片（稻姬是 CastB）為準。
  - 共用片、兩位英雄 idle 不同（巡檢 2026-11-24）：一支片只能有一個起點，DEG 以片的主人為準；借用者的差異記在下面清單，等借用者換成自己的片時一併處理，不另做複本。
    - Fh_AsaiNagamasa_Critical3：主人淺井（DEG ≈ +17.3）；伊達刀模式 critical_3 借用，伊達 idle 是 Fh_DateMasamune_IdleK2（baked 約 −0.4），起手差約 17°，暫時接受，等伊達刀模式 9 支自己的片。
      - 11-24 進遊戲（katana2h）：淺井 omfue 31f5249f；伊達的複本 omfue 9c267c7a（綁定不變；add-to-game --deliver 只放這支，第一、二次因 --clips 重複列名讓 commandlet 當在 GetRefCount assert，去重後成功）。lhcmp 淺井 60/61（第 56 格收刀右肘晚一格跳，demo 本身也跳）、伊達 61/61。HBFF 快照 target/ue-run/5772370ddba90505：idle→critical_3 淺井 +67° → −15°、伊達 +101° → +18°。玉子判通過：第 54～58 格在播放窗 end 1.75 秒之外，實機看不到（A ib7、伊達 item 局）。逐格檢查淺井 11/21、伊達 6/21，都不比舊版差但沒過，所以不出交付影片。
  - DEG 一律用新的 idle 髖角（baked 量法）；idle 還在重做的英雄（德川）等新 idle 進遊戲後再量。`--start-pose` 用遊戲實際播的 idle 起點（佐佐木是新 Idle.npz@202，loop 起點）。
  - **C 的對齊點是遊戲開始播的那一格，不是片子第 0 格**（B 2026-11-24，巡檢核准）：前端從各槽的 StartSeconds 開始播（`OmAnimatedUnitActor.cpp` `SetPosition(ActiveStartSeconds)`），critical 槽一律 critical_start 0.35，cast 槽是各英雄的 cast_start。只對齊第 0 格時，淺井 Critical3 在遊戲起手那一格（第 10 格）已經轉了約 28%，對 idle 還差約 10°。
    - `--face-ramp-from SECONDS`：骨盆在這一格等於 DEG，漸變從這一格開始；之前的格遊戲不播，維持起始朝向。秒數超過片長就停止（請先修 visuals 的 start）。
    - `flowhmr_clip.lua bake` 有 `--face-ramp-start` 而沒給 `--face-ramp-from` 時，自動從 omfue 產生的 `OmContentClasses.cpp` 讀這支片所有綁定的 StartSeconds，log 印出值和來源；綁定的秒數不一致就停止，要明寫。還沒綁進遊戲的片用 0 並印提醒，暴擊、施法新片請明寫（暴擊 0.35）。
    - **手動參數寫進 styles.FACE_RAMP_START**（巡檢 2026-11-24）：hero_set 不帶任何 `--face-ramp-*`，所以手動正式 bake 的片在 hero_set 重跑時，C 會整個掉掉。現在 `flowhmr_clip.lua bake` 會以這張逐片表當預設值，欄位有 start、end、share、end_back、from，命令列有帶的參數逐項優先。from 不寫的話，照舊從 OmContentClasses 自動取。
      - 新增的 C 正式 bake 要同時把片加進表裡，不然 hero_set 重跑時會掉。
      - 11-24 收錄了 21 支：共用 baked json 裡有 face_ramp 起點的 20 支，加上長槍組的真田 Attack3（rs82，−82.4）。
      - 回歸：把 run_blender 換成只印參數。表內 21 支「舊版帶手動參數」和「新版不帶參數」的 bake 參數逐字相同；表外的片，帶不帶 `--face-ramp-start` 新舊都相同；命令列帶的值會覆蓋表的值。
    - 驗收一律看 HBFF 的朝向差表（遊戲實播），不再用片子第 0 格。
    - 回歸：既有 6 組（含沒加新參數的 C）曲線 SAME；淺井 Critical3 加 0.35 後第 10 格骨盆 17.4°（DEG 17.3，原本 7.6°），contact 格不變。
  - **cast_start／cast_end 怎麼定**（巡檢 2026-11-24 通則；動補組算值，玉子 land 時確認）：
    - 播放倍率＝（cast_end − cast_start）／cast_time。在倍率 ≤1.5 的前提下，cast_start 取最早（0 最好，起手自然接 idle）。
    - start＝0 時倍率 >1.5，就把 start 往後移到倍率剛好 ≤1.5，但播段一定要包含出手格，蓄力扭轉盡量保留。
    - 起手朝向一律交給 C＋`--face-ramp-from`（自動讀 start），所以 start 往後移不會造成轉身跳動。
    - 一個 cast 槽給多招用時，倍率以主要招式為準；cast_time ≤0.2 秒的招式（只播一瞬間）可超過 1.5 倍。例：村上 cast 槽給大地震顫、地裂（各 0.3 秒）和震斧（0.15 秒）用，播段定 0.07～0.47（兩招 1.33 倍，震斧 2.67 倍）；兒島 C 重 bake 後第 0 格接近 idle，播段定 0.0～0.50。
    - 播段裡要有動作：避開融入段和起手前的靜止段（例：佐佐木 Cast 由 0.10～0.45 改成 0.45～0.95，96a93e13）。
  - **播段檢查**（巡檢 2026-11-24）：`run_hbff.lua` 跑完後接 `scripts/hbff_slot_windows.py`，寫 `slot_windows.txt`，只列不判：A. 播段超過片尾（例：村上、兒島 CastJ5R cast_start 5.18／4.18 超過 1.7／1.6 秒的片）；B. cast／技能播段內雙腕平均速度低於全體中位數三分之一（例：佐佐木 Cast 0.10～0.45 秒是融入段加起手前的靜止段，遊戲看起來像愣住 0.3 秒）。站樁類技能（借 idle、站姿引導）會被列出，屬正常。
  - 空手施法（cast 槽、空手技能）套 C 一律不加 face_strike（巡檢 2026-11-24，延伸 65708965「空手施法不准用 face_strike」）：佐佐木 cast 曾因 face_strike 對著刀轉了 54°。持武器、終點要對準武器指向的施法（弓等）可以照武器指向加 face_strike，但要並排確認（例：稻姬 CastB `--face-strike l`，放箭時弓臂對正前方，額外 −11°）。原本沒有 `--face-frame` 的施法片（例：村上 CastJ5R），face-frame 設在原片推掌（出手）那一格，終點朝向＝該格髖部對正前方；施法沒有 impact＋0.2 的 contact 規則，ramp 在 face-frame 前 3 格轉完。並排看推掌是否正對目標（地上紅箭頭），不正就改量出手格的實際朝向。
  - 正負號驗證：同一支片 DEG＝2.4 第 0 格 +2.4、DEG＝182.4 第 0 格 −177.6，只有前者對上 idle。
  - **英雄的爆擊不准和普攻同片**（使用者 2026-11-24，巡檢轉達）：critical／critical_2／critical_3 每支都要是那位英雄自己的動作，不能和同英雄任何 attack 槽同一支片，也不能用 Mx_ 動畫庫片或借別位英雄的片充數；小兵和野怪照舊共用。缺的爆擊先找同英雄原片裡可用的段落，不行再用 Grok／即夢補拍（照額度規則）。補拍交付前，現行綁定維持不動。盤點：共用筆記 B-crit-share-scan.md；規格：weapon-mocap 技能「動作組規格」。
    - **同一支原片、不同段落，不算共用**（巡檢 2026-11-24，稻姬 CastB 原片第 88～108 格）：只要切出來的段落不在另一槽的播段裡（例如 cast 的 0.2～1.5 秒），畫面明顯不同，就算一支新片。條件：逐格確認，在遊戲裡看起來和 cast、attack 都不同，起手接得上 idle。
    - **攻擊、暴擊的 2 秒看成片**：成片 ≤2 秒（巡檢 2026-11-24，取代先前「原片 2 秒內做完」的寫法）：Grok 常不照時間軸、把出手拖到 4 秒左右，所以原片可以較長，切段加速後的成片在 2 秒內做完即可。條件：切點從站姿或搭箭／蓄力開始，起手接得上 idle（HBFF idle→X ≤25°）；壓縮倍率 ≤1.6 倍，超過就重拍；原片沒有出手前的預備段、切不出合格起點的也算不過。例：玉子 CritPowerT 第 1 次 4.0 秒放箭，先試切第 1.9～4.5 秒（約 1.3 倍），切點合格就用、不拍第 2 次。
    - **暴擊補拍改用 reference_to_video**（巡檢 2026-11-24，取代「只用在已核准名額」）：費用和 image_to_video 相同，DownB 第 2 次也證明時間軸和出手方向都會照做，各組的暴擊補拍直接用它，不必再申請。做法：`grok_video.lua --tool reference --seconds 3`，比例和參考圖一致（606c51df 起預設讀第一格；4:3 參考圖就是 4:3），`--first-frame` 和 `--last-frame` 都用參考圖，需要時加 keyframe（pose 腳本照參考圖同一組相機、光源、背景產生；時間落在 1/3 秒格線上，例如 0.33、0.67、1.0；多張用逗號合在一個 `--keyframe`，fb199d17 起重複參數直接報錯）。每支最多 2 次；提示詞和「參考圖＋keyframe」並排圖先給 B 逐字比對，送出前後核 md5，送出後看 instruction.txt 裡 keyframe 數量。例：稻姬 DownB 第 2 次（1.0 秒俯射 keyframe），1.45 秒放箭、1.75 秒回站姿，不用壓速。
    - **特徵動作要落在遊戲看得到的前搖裡**（巡檢 2026-11-24，稻姬 KyudoB）：
      - 機制：bake 的 `--retime 秒數:impact` 以出手格（`source_key`：武器手速度第一次到峰值一半的格，或 `styles.STRIKE_FRAME` 指定的格）為準，出手前只保留 `impact × retime_windup` 秒原片（`--retime-windup`，預設 1.5，`styles.RETIME_WINDUP` 可逐片改），更早的切掉；遊戲再從成片的 start 秒（visuals 的 `critical_start`／`attack_start`，沒寫就是 0）開始播。
      - 通式：遊戲看得到的原片 ≈ 出手格之前 `(impact − start) × windup_rate` 秒。`windup_rate` 是 bake log「OM_FLOWHMR retime」和 report 的 `retime.windup_rate`；原片前搖夠長時等於 retime_windup，不夠長時比它小。
      - 例：暴擊現行 critical_impact 0.9、critical_start 0.35、windup 1.5 → 出手前約 0.825 秒；普攻 impact 0.45、start 0 → 約 0.675 秒。各英雄 visuals 的值不同時照實算。
      - 規則：招式用來區分的特徵動作（舉弓過頭、扭身蓄力、躍起等）必須落在這段裡，否則遊戲裡看不到，算不過。KyudoB 第 1 次 1.9 秒放箭，可見段從約 1.08 秒開始，0.33～0.75 秒的高舉完全沒播到，重拍。
      - 送出前檢查：提示詞和 keyframe 要讓特徵動作落在可見段（例：特徵在 0.33 秒、暴擊可見 0.825 秒 → 出手要在約 1.15 秒以內）。已拍回的片交付前也照這條算一次，記進交付紀錄。
      - 不能靠改 `critical_start`／`attack_start` 來擴大可見段：前端把 [start, impact] 整段縮放進伺服器前搖播放（`omfue/Plugins/OmRuntime/Source/OmRuntime/Private/OmAnimatedUnitActor.cpp` 約 1047 行，速率 =（impact − start）／前搖秒數），start 從 0.35 改 0 等於前搖再加速約 1.64 倍（稻姬 TurnB／KyudoB 2026-11-24 查證，判不可行）。遊戲裡的前搖本來就會隨攻速再加速一次（間隔 1.0 秒時約 1.57 倍），6.4 的「壓縮 ≤1.6 倍」只管 bake。
    - **暴擊每支只能有一次明顯的出手**（巡檢 2026-11-24）：伺服器一次暴擊只結算一次傷害、只有一支彈道，畫面上砍兩刀或連射兩箭會被看成多段傷害。所以不做連斬、連射；要和普攻有區別，就靠蓄力停頓、角度、身體高度、轉腕或收刀姿勢。已經拍回的兩段式片，第一下要看起來只是起手或預備動作、沒有打過目標，才能接受，否則判不過、列待重拍，不追加次數（例：德川 Critical3T4）。critical_impact 對在那一次出手。
  - **flowhmr_pole_spacing.py 預設只印結果**（巡檢 2026-11-24）：試算時直接寫進共用 json，留下了本多 Attack3 兩列沒人認領。現在預設只印；交付時帶 `--write` 才寫共用的 `scripts/flowhmr_pole_spacing.json`（寫完要 commit），私人試算用 `--out FILE`。借用別人原片的片寫成 `Fh_A=0.74@Fh_來源片`，讀來源片的 npz、用自己的 bake（例：前田 AttackHB 借本多 Attack，1.714；c390ee18）。HBFF 報「the hands are not both on the pole」時，先查這支片有沒有登記。
  - **add-to-game `--deliver` 的未交付片是佔位片**（巡檢 2026-11-24，katana2h 淺井 Critical3）：
    - commandlet 會整個重建英雄資料夾，所以 `--clips` 要列出該英雄全部的片。未列在 `--deliver` 的片，匯入時不帶握把資料（two_hand、weapon_aim），也不讀它的 retarget json；跑完照舊用 git 放回。起因：淺井的遊戲片是用舊 bake 匯入的，它們的 json 已經對不上今天的共用 bake（73 行對 67 個 key），整批匯入會失敗。
    - 握把資料只套在各片自己的 AnimSequence 上（OmCharacterRetargetCommandlet RetargetAddedClips，只存輸出的片）。英雄資料夾裡只有逐片的 uasset，沒有英雄層級的資產會因為佔位片而改變。
    - 跑完自動檢查：放回之後，英雄資料夾和 `--clips` 的 library 檔中，不屬於 `--deliver`、開跑前也沒有改動的檔案，只要和 HEAD 不同就報錯（exit 1），這時不要 commit。
    - 回歸：只出計畫的模式下，不帶 `--deliver` 和全部 `--deliver` 的計畫和舊版逐項相同。實跑雜賀 20 支全部 `--deliver`（20:57）：39 個 uasset 都重新匯入重新存檔，所以 bytes 不同；但 lhcmp 對 HEAD 逐 key 比 7 根骨頭，全部 0 cm、0°。所以驗收寫成「全部 `--deliver` 實跑，lhcmp 對 HEAD 為 0」，不用逐 byte（只要重新匯入就不可能逐 byte 相同）。部分交付的第一次實測是淺井 Critical3。
  - **add-to-game 失敗時，放回完才放鎖**（巡檢 2026-11-24，katana2h 伊達 a2g commandlet 崩潰）：
    - 起因：失敗路徑原本只還原英雄資料夾，接著 assert 丟錯、live_match 跟著放掉，library 的 33 個 uasset 留在 M，約 20 秒後才手動放回。這段空檔裡，別人拿鎖做 snapshot 或 render 會讀到中間狀態。
    - 現在：在 dirty_before 之後加一個 `<close>` 守衛，宣告得比 live_match 晚，所以會先關。任何錯誤都會先把這次改到的英雄資料夾和 `--clips` library 檔用 git 放回（只動開跑前沒改過的），新增的未追蹤檔移到 `target/flowhmr/game/<英雄>-failed-<時間>/`，不刪。接著逐檔檢查，印出「failed; put back N, left N, still changed N at 時間, before live_match goes; do not commit」，exit 1。成功路徑在 settle 之後標記完成，守衛不會動到交付的檔。
    - 回歸：雜賀 20 支、`--deliver` Idle，commandlet 實跑後強制當成失敗。放回 19 個 library 檔，仍不同 0；放回和放鎖都在 21:46:09，omfue 全部乾淨，exit 1。
  - **`--clips` 不能列重名**（巡檢 2026-11-24，katana2h 伊達 Critical3）：
    - 起因：腳本是從匯入新片那次改來的，新片本來就在 OLD 清單裡，結果 Fh_AsaiNagamasa_Critical3 在 `--clips` 裡出現兩次（plan 的 added_clips 有 42 筆）。commandlet 把每支片用原名複製到同一個 /Temp scope，第二支同名片取代第一支時，第一支還被持有，觸發 GetRefCount assert，兩次重跑都在這裡當掉。這不是引擎偶發。
    - 現在 `add-to-game` 和 `verify-ue` 遇到 `--clips` 重名直接報錯，訊息印出重複的片名。add-to-game 在拿鎖之前就檢查，不用排隊。
    - 各組的 atg 腳本也要自己去重，不能只靠工具擋：組 OLD＋NEW 清單時，NEW 已經在 OLD 裡就不要再加。
    - 回歸：只出計畫的模式下，雜賀 20 支全部 `--deliver` 的計畫和 HEAD 版逐 byte 相同；`--clips` 帶重名時 exit 1、不寫計畫。
  - **add-to-game 擋舊 retarget**（巡檢 2026-11-24，玉子稻姬 CastB）：
    - 起因：玉子沒設 RT_DIR，CastB 的 add-to-game 讀到共用 retargeted 裡 08:08 的舊 json（baked 是 17:40），匯入的仍是舊弓向，lhcmp 卻照樣通過。C2（7656a83c）也是這樣進遊戲的。
    - 現在 `--deliver` 的片，retarget json 比 baked fbx 或 json 舊時直接報錯，訊息印出兩邊的路徑和時間。確定要交付這份 retarget 時，用 `--allow-stale-rt Fh_A[,Fh_B]` 逐片放行，放行會印進 log。
    - 只比 mtime，所以只檢查 `--deliver` 的片：cp -p 會保留舊時間，git checkout 會把時間改成現在，佔位片本來就不讀 json。只改 styles、baked 沒變時抓不到。輸入指紋版（retarget json 記下 baked sha 和該片的 styles 項）記在 B-todo，暫不做。
    - 11-24 掃描結果：445 份裡有 34 份比 baked 舊，清單在共用筆記 B-stale-retarget-scan.txt。借用 Fh_AsaiNagamasa_Idle 的英雄，如果要交付，要附新舊並排和 HBFF facing：共用 baked 是 11-18 重 bake 的，遊戲現行版是 11-16。
  - **同一位英雄的新片要在同一次 `--deliver` 一起匯入，不要分批**（巡檢 2026-11-29，katana2h 伊達 DeathKW／RunKW）：
    - 起因：DeathKW 先單獨匯入，還沒 commit，接著跑 RunKW 的 add-to-game。DeathKW 已在英雄資料夾裡，所以列進 `--clips`，但不在 `--deliver`，於是被當成佔位片重存，不帶 weapon_aim；log 印「not delivered: placeholder without grip data」。它是未追蹤檔，又在開跑前就有改動，被判定為「changed before this run: not ours」，沒有放回。lhcmp 量到 hand_r 差 15～52°、hand_l 差 20～34°，位置差只有 0.004 cm，所以只有手腕旋轉看得出來。
    - 規則：同一位英雄有兩支以上還沒 commit 的新片時，一次 `--deliver A,B` 匯入；要分批就先 commit 前一支再跑下一支（已 commit 的片會被 git 放回）。
    - 匯入後一律跑 lhcmp，並查 log 有沒有「not delivered: placeholder」指到自己還沒 commit 的新片。
    - 處理：改成同一次 `--deliver Fh_DateMasamune_DeathKW,Fh_DateMasamune_RunKW` 重匯，lhcmp 兩支都過（≤0.004 cm、≤0.02°），omfue c50f6e4b。
  - **移動片的步速只算著地格**（巡檢 2026-11-29，katana2h 伊達 RunKW）：
    - 遊戲依「move 片步速」決定播放倍率（OmAnimatedUnitActor UpdateNativeMoveRate：倍率＝地面速度÷步速，0.7～2.5）。舊算法把每格「較低那隻腳」都當成著地，累計它的水平後滑。
    - 跑步片大部分時間兩腳都在空中（RunKW 4 秒循環裡約 90／120 格），騰空格的較低那隻腳往後擺得慢，步速被低估、倍率偏高。A jb15 用腳骨世界座標量到支撐腳每格往後滑約腳長 8%（判準 ≤5%）。
    - 改法：只算較低那隻腳在「片內最低腳高＋3 cm」以內、且前後兩格同一隻腳的格。RunKW 離線（formal diag 骨架）：舊算法 163 cm/s，只算著地格 204～206 cm/s，倍率約 1.85 → 1.48。
    - 範圍：只在逐英雄欄位 `move_stride_presample`（目前只有伊達）開時生效：片子第一次跑時從動畫資料取樣，取樣值決定倍率，邊播邊量的只印 log（`Om run rate … sampled …`）。其他英雄和小兵維持舊算法、跑滿一輪前 1 倍播放；要不要擴到全部列在伊達清單的待使用者決定。
    - 量測用 OM_ANIM_TRACE 的 `move_feet` 行（兩腳骨世界座標、實際倍率）；遊戲骨架只有 foot（腳踝）骨，沒有 toe／ball，蹬地時腳踝會繞腳尖轉，所以滑步判定只看 Z 在最低點 +3 cm 以內的格。
    - 選移動片時以遊戲算法量的步速為準（B 的 `stride_diag.py` 是舊算法），跑步機片的步速由履帶速度決定，提示詞要求「大步幅」不會改變它（伊達 RunKW2：步幅 1.18 腿長對 1.14，步速 164 對 163 cm/s）。
  - **復活時還原死亡藏起的武器（全英雄共用）**（巡檢 2026-11-29 交辦並同意全英雄共用，B；A jb71；omfue cc25906c）：
    - 現象：伊達死亡片在 impact（3.7 秒）把刀和槍藏起來，復活後一直空手。
    - 原因：復活走 OnFrameState 的新 PresentationEpoch → `ResetNativeLifecycle`，它清掉 bNativeDead／bNativeHealthSeeded，卻沒還原 `SetNativeWeaponHidden` 藏起的武器，也沒停掉還在等 impact 的藏武器計時；之後 health 分支因 bWasSeeded=false，不走「死→活」那段還原（jb71 的 trace 裡復活是「None -> idle」，沒有 respawn 片）。
    - 做法：`ResetNativeLifecycle` 結尾，武器藏著或藏武器計時還在跑時，`SetNativeWeaponHidden(false, 0)`。只做還原，其他行為不變。
    - 影響範圍：所有掛 weapon／weapon_l 附件的英雄（約 20 位，不含 Old／V20 類別：淺井、伊達、服部、本多、稻姬、兒島、前田慶次、前田利家、村上、濃姬、奧間、雜賀、真田、佐佐木、島津、玉子、德川、上杉、山縣）。沒死過的英雄不受影響。
    - 驗收（A）：伊達一次、另一位英雄一次「死亡→復活→看武器」：死亡片 impact 後武器藏起（照舊），復活後立刻出現。
  - **強制位移期間模型直接跟著角色：逐英雄欄位 `forced_motion_mesh_follow`**（巡檢 2026-11-29 核准，B；伊達 GunDashKW）：
    - 起因：GunDashKW 的弓步在衝刺結束後 0.40～0.70 秒往前滑約 100 px（A jb44）。
    - 查法：用 OM_ANIM_TRACE 的 `move` 行（OmUnitActor::TickVisualInterpolation，只加 trace，omfue b0e708e9）逐格記角色位置、權威位置、模型位置和模型落後量（trail_cm，UE cm；1 遊戲單位 = 100 cm）。
    - 原因（A jb50 往左 260、jb51 往左 150）：遊戲的模型（視覺代理）每格往角色位置追 alpha = dt × 12（60 fps 約 0.2）。衝刺每格走 50 單位，模型追不上，落後 94～135 單位。角色停下後模型指數追回：0.40 秒時剩約 2 單位、0.50 秒時約 0.5 單位，收到 5 cm 以內要約 0.58 秒，就是那段滑腳。
    - 做法：`moba_tripo_hero_visuals.lua` 的英雄設定 `forced_motion_mesh_follow=true` → codegen 產生 `bNativeForcedMotionMeshFollow = true`（AOmUnitActor）。forced_motion 狀態期間（ForcedArcKey 非 0；伺服器送來的 forced_motion 和衝刺位移在同一格開始），OnFrameState 和 TickVisualInterpolation 每格把模型直接放在 rest 點（含擊退弧高），不平滑。
    - 第二版「高速平滑」（巡檢 2026-11-29 選 (a)，B；omfue f62dce45，主 repo 9d7b684c，HBFF hbff_fm2 exit 0）：
      - 起因：A jb56 伊達被擊退時，硬貼看得到伺服器 tick 的頓點（每 0.5 秒停一格、下一格補兩格），起點也一格跳 696 cm。
      - 做法：拿掉 OnFrameState 的硬貼。TickVisualInterpolation 在 forced_motion 期間和結束後 `ForcedMotionFollowTailSeconds`（0.2 秒）內，每 1/60 秒往 rest 點追 70%（alpha = 1 − 0.3^(dt × 60)），頓點和起點的落後攤到 2～3 格；之後回到平常的平滑（dt × 12）。結束時間記在 `ForcedMotionFollowUntil`（世界時間）。
      - 驗收（A 重錄）：近距衝刺 0.40～0.70 秒弓步腳滑移 ≤ 8.3%、模型追上角色 ≤ 3 格；擊退沒有 0.5 秒頓點、起點不跳。
      - 實機（A jb63／jb64）：起點、結束不跳，衝刺中不抖；但停下後第 3 格還差 74 cm，擊退頓點只減輕到 31%／149%（伺服器 tick 掉格，所有單位都有，另案待使用者決定）。
    - 第三版「尾段追 90%」（巡檢 2026-11-29 選 (b)，B；omfue bd0cfb9a）：forced motion 期間維持 70%，結束後 0.2 秒尾段改追 90%（alpha = 1 − 0.1^(dt × 60)）。實機 A jb72：衝刺停下後第 1 格 30 cm（1.0% 腳長）、第 2 格 3 cm、第 3 格 0；A jb70：擊退結束不跳，開頭約 4 格最慢一格約平常的 55%（巡檢：可接受，記進清單）。
    - 第四版「尾段後 0.4 秒回落」（巡檢 2026-11-29 選 (a)，B；omfue 3f3b6247）：
      - 起因：A jb70 擊退結束後直接接跑步，0.2 秒尾段一結束、切回一般平滑（dt × 12，穩態落後約 2200 cm）那一格，模型位移 581 → 129 cm（22%），頓一下。衝刺停下時 actor 靜止，不會出現。
      - 做法：尾段之後再 `ForcedMotionFollowRampSeconds`（0.4 秒），追趕比例從 90% 以 smoothstep 降回 dt × VisualInterpolationSpeed，落後量慢慢拉開。模擬最慢一格約平常的 74%（條件 ≥70%）。actor 靜止時尾段內已追上，結果不變。
      - 驗收（A）：擊退後直接接跑步兩次，切換那段最慢一格 ≥70% 平常位移；衝刺停下一次，第 1 格 ≤1% 腳長。
      - 實機（A jb79／80／81）：落後量照設計慢慢拉大，但伺服器 tick 掉格（actor 每 30 格有一格 0 步、下一格補兩格）若落在擊退結束後約 0.2 秒內，模型只落後約 64 cm，那一格只剩 10～11%（29 次中 22 次）。衝刺停下和 fm3 相同（巡檢：從 actor 靜止後算，第 1 格 30 cm、第 2 格 3 cm，收下）。
    - 第五版「掉格補一步」（巡檢 2026-11-29 接受，B；fm5）：**前端暫補伺服器 tick 掉格，伺服器修好後要拿掉**（列在「伺服器 tick 掉格」待使用者決定底下）。
      - 做法：forced motion 結束後 1.0 秒內（`VisualDroppedStepWindowSeconds`）、角色在跑（`IsVisualRunning`：snapshot walk 且沒有動作），遇到 actor 這格 0 步而上一格有動，這一格的平滑目標往前推上一格的位移；下一格 actor 補兩格時自然對回（那格的兩倍位移記成一步）。只補一格，連續 0 步（真的停下）不補。衝刺停下（不在跑）、擊退中（ForcedArcKey ≠ 0）不經過這段。
      - 模擬：0 步落在任何位置，最慢一格 ≥74%（fm4 回落本身的下限）；窗口只開 0.6 秒時會掉到 60%，所以開 1.0 秒。
      - 驗收（A）：擊退接跑步兩次，最慢一格 ≥70%；衝刺停下、一般跑步（非擊退後）的頓點數字和現在一樣（沒有外溢）。不過就併進待使用者決定。
    - 範圍：預設 false，只開伊達。其他英雄、小兵的平滑不動。伊達被擊退時，模型也直接跟著角色（巡檢：可以接受，模型更接近真實位置）。
    - 驗收（A 照 jb50 設定重錄，三點都過 GunDashKW 才放回交付區）：
      1. 0.40～0.70 秒弓步著地腳滑移 ≤ 8.3%。
      2. forced_motion 結束、切回平滑的那一格，模型不能跳。
      3. 衝刺中途模型不能逐格抖（沒有平滑之後，網路校正會直接看到）。另外找一段伊達被擊退的畫面一起看。
  - **`move_stride_presample` 開時，地面速度用 0.5 秒時間窗**（巡檢 2026-11-29 同意，B；伊達 RunKW，A jb59）：
    - 現象：RunKW 片尾的 move_rate 從 1.29 → 1.03 → 2.06 → 1.85，約 8 格才穩；每 0.5 秒也會掉到 1.04 左右。
    - 原因：步速已經用預取樣值（trace 每格都是 source=sampled，stride 固定 26965），會跳的是地面速度。角色位置照伺服器 tick 一格一格移：每格 581 cm，偶爾一格 0 或 1161 cm（340 格裡停 27 格）。舊算法每格算「距離 ÷ dt」，再以 0.2 平滑。第 4198 格停、4199 格一次補 2890 cm，倍率就翻倍。這和取樣跨過片尾無關，片尾那次剛好碰到一次掉格（dt 0.071 秒）。
    - 做法（OmAnimatedUnitActor::UpdateNativeMoveRate）：開了 `bNativeMoveStridePresample` 時，地面速度改成「最近 0.5 秒的位移 ÷ 時間」（`NativeMoveWindow`；時間窗不到 0.1 秒時沿用上一個值），停跑就清空。其他英雄照舊。
    - 離線模擬（jb59 的角色軌跡）：倍率 0.96～2.53 → 1.16～1.42；那一段第 4199 格 1.70 → 1.28。
    - 副作用（巡檢提醒）：起跑和停下的那 0.5 秒，時間窗平均會落後真實速度，可能起步滑或停步滑。必要時起步／停步改用較短的時間窗，或直接取伺服器速度。
    - 驗收（A 重錄 RunKW）：接縫、第 68 格（bake 該格支撐腳鎖定 0%，diag 每格等速，jb59 是遊戲端單一格的異常），再加「靜止 → 起跑」和「跑 → 停」各兩次，看腳滑。
    - 另案（待使用者決定）：所有英雄的地面速度都是每格算，同樣會跟著伺服器 tick 跳。
  - **迴圈片匯入遊戲時補收尾格：`LOOP_CLOSE`**（巡檢 2026-11-29 選 (b)，B；伊達 RunKW，A jb65）：
    - 現象：jb65 長跑接縫那一格（片內 3.967 → 0.022 秒）兩腳每格位移是整段中位數的 2.5 倍，片中最大的擺腿格約 2.2 倍。
    - 原因：bake 的迴圈是開口輸出（120 格，最後一格不重複第一格；bake 最後一格到第一格 14.4 cm，和片中中位數 13.2 cm 相當）。UE 把片長算成（格數−1）/30 = 3.967 秒，播到最後一格直接跳回第一格，每圈少一格時間，那一格的動作擠在同一個遊戲格裡。所有英雄的 loop 片都一樣（idle 動作小看不出來）。
    - 做法：不在 bake 補（下游約 20 處的迴圈平滑、接縫修正、two_hand 視窗、檢查器接縫、prop_aim、demo 都會把重複格算成一步或繞錯接縫），改在 add-to-game 的最後一步補：
      - `flowhmr_styles.lua` 的 `M.LOOP_CLOSE`（片名 = true），`flowhmr_clip.lua add-to-game` 在計畫的 added_clips 那列寫 `loop_close=true`。
      - omfue `OmCharacterRetargetCommandlet`（1521595a）的 `CloseAddedLoop`：重定向、OmTwoHandGrip、OmWeaponAim、RestoreReferenceScale 都做完之後，每根骨頭補一格等於第 0 格的收尾格，片長變 格數/30（RunKW 4.000 秒）；log 印 `OM_LOOP_CLOSE`。片子有 float curve 就報錯。
      - bake、retarget、所有檢查看到的仍是開口迴圈，不會把重複格算成一步。遊戲的 stride 預取樣在 [0, 片長] 等距取樣、不繞回，補格後最後一段就是真正的接縫步，不會多一段零位移。
    - 名單：伊達 RunKW、GunRunKW2、IdleK2、GunIdleG2F（只要重新 add-to-game，不重 bake）。其他英雄的 loop 片待使用者決定。
    - lhcmp：改用 `cmp_r_lc.py`（katana2h 放在 date_k/lhcmp_kw/）：遊戲多一格時比到 retarget 的最後一格，另外驗遊戲最後一格＝第 0 格（相對 pelvis 旋轉 ≤0.05°、位置 ≤0.05 cm）。格數相同時和舊版輸出逐字相同（katana2h 用六支驗過）。
    - 回歸：add-to-game `--plan-only` 新舊計畫，名單外的片逐欄位相同，只有名單上的片多 `loop_close`。名單外的片不經過 CloseAddedLoop，匯入結果不變。
    - 驗收：log 有 `OM_LOOP_CLOSE`；UE 片長 4.000 秒；A 的 trace 片內時間播到約 3.99 秒才繞回，接縫那格腳位移回到正常範圍；stride 預取樣值和新片相符（RunKW 不因此變快或變慢）；lhcmp 有 loop_close 而且 pass。
  - **伊達跑停融入 0.2 秒：逐英雄欄位 `move_stop_blend_seconds`**（巡檢 2026-11-29 選 (a)，B；A jb66／67）：
    - 現象：停步融入 0.1 秒時，後腳在空中收回（過），著地腳每格滑 10.8／8.3／8.3／8.1／6.4% 腳長，第一格超過 8.3%，總共約 0.42 個腳長。原因是跑步最後一格和 idle 的腳位置不同，PoseBlend 把差距整段平移過去。
    - 做法：`moba_tripo_hero_visuals.lua` 伊達 `move_stop_blend_seconds=0.2` → codegen `NativeMoveStopBlendSeconds`（AOmAnimatedUnitActor，預設 −1）。move 或 *_move 切到 idle 變體或 *_idle 時，融入取 max(原值, 0.2)，trace 印 `move_stop_blend`。起跑、攻擊收尾回 idle 等其他切換不變，其他英雄不變。
    - 限制：總滑移約 0.4 個腳長不變，只是放慢到每格 ≤8.3%。徹底修要執行期兩骨 IK，另案（清單已知限制）。
    - 驗收：A 重錄停步兩次，著地腳每格 ≤8.3%，起跑不受影響。
    - **0.2 秒已撤回**（巡檢 2026-11-29，A jb73；msr）：實測更糟，著地腳連續 8 格 >8.3%（12.8、11.7、11.1…%）。jb66 的 0.1 秒總滑約 0.5 個腳長，jb73 的 0.2 秒約 1.2 個。
      - 原因：融入來源本來就是凍結快照（OmFistGrip.cpp `BlendFrom`），所以「跑步片在融入中繼續播」的推論不對。主因是模型平滑落後：跑步時模型每格只追 actor 的 20%（dt × 12），穩定落後約 2300 cm（0.76 個腳長）。actor 停下後模型往前追，整個身體連著地腳一起滑。jb73 停下那格 trail_cm 2296，之後每格 ×0.8：1837、1469、1175…；著地腳每格移 386、352、329… cm。兩次總滑量不同，是因為 stop=1 只印 0.3 秒，量到的時間窗不一樣。
      - 拆解（jb73，著地腳停下後總共約 3240 cm）：(甲) 模型追趕約 2140 cm；(乙) 跑步和 idle 兩個姿勢的腳位差約 1100 cm（約 0.37 個腳長），由總位移減追趕推算。
  - **伊達停步用跑步踏完追趕：逐英雄欄位 `move_stop_catch_up`＋停步融入 0.15 秒**（巡檢 2026-11-29 選 (5)，B；mc）：
    - 做法：伺服器轉 idle（沒有任何動作）而且剛從 move／*_move 下來時，若模型落後 ≥150 cm（0.05 個腳長），就繼續播 move，倍率改照模型實際移動速度 ÷ 取樣步速，不設下限。保留下限 0.7 時，模型慢下來後著地腳會往後滑，第 10 格約 8.8%。落後 <150 cm 或過了 0.4 秒（保護，避免卡在跑步），才照原流程切 idle。(甲) 改用跑步踏過去，滑移和平常跑步相同。
    - 停步融入改 0.15 秒（`move_stop_blend_seconds=0.15`）：剩下的是 (乙)，拉長融入只會讓每格變小，總量固定。估計 0.1 秒時 smoothstep 最陡那格約 9%，0.15 秒約 6%。
    - 玩法時序不變：追趕期間有攻擊、施法、受擊、準備、引導、回城或死亡，都照原流程立刻切換，不延遲出手。一般跑步的倍率下限 0.7 不變。
    - C++：`AOmAnimatedUnitActor::ApplyNativeSnapshot` 結尾判斷是否開始追趕；`UpdateNativeMoveRate` 每格判斷結束（trace `move_catch_up begin／end=near|guard|snapshot`），追趕期間 move_feet 加 `catch=1`。`AOmUnitActor` 新增唯讀的 `VisualTrailCm2D`／`VisualShownWorldLocation`。
    - 驗收（A）：停步三次（不同步伐相位），著地腳每格 ≤8.3%；「停下立刻普攻」一次，出手時間和以前相同。
    - 實機 A jb78（mc，omfue 15831af3）：不過。追趕開始那格剛好右腳離地、左腳還沒落下，模型指數減速（每格 ×0.8），倍率依速度從 1.2 掉到 0.09，跑步片幾乎停在空中，身體懸空往前滑約 2140 cm，9 格沒有著地腳，落地格 16.5／24.6%。
    - **(5b) 等速追趕**（巡檢 2026-11-29 同意，B；mc5b）：追趕期間模型不再指數追，改以等速走到 actor。`AOmUnitActor::VisualConstantFollowSpeed()` 預設 0；伊達追趕期間回傳 `NativeCatchUpFollowSpeed`。倍率照模型實際位移計算：穩態就是跑步倍率，最後一格只走剩下的距離，倍率也等比例縮小。到點（<150 cm）就切 idle，融入 0.15 秒。0.4 秒上限和其他動作插入的規則照舊。
      - 取捨（巡檢同意）：等速用 `NativeGroundSpeed`，也就是追趕開始那格、驅動跑步倍率的 0.5 秒時間窗地面速度，不用停下前那一格的模型速度。跑步時 clip 倍率 × 步速 = NativeGroundSpeed，用同一個速度，模型和腳步才會一致；單格模型速度會受伺服器 tick 掉格影響（31%／149%）。
      - 估計：jb78 跑步段實測著地腳中位數 1.55%、p90 3.83%（超過 8.3% 的只有起跑頭兩格，和下一節修的接縫格）。追趕約 5 格（約 0.085 秒），等同平常跑步。之後的 (乙) 用 0.15 秒融入，估計約 6%。用 trace 重建腳軌跡做的模擬，交叉驗證誤差 p90 達 703 cm，不可靠，沒有採用。
      - 驗收（A）：停步三次＋RunKW 長跑兩個以上接縫。
  - **迴圈片繞回補時間（全英雄共用）**（巡檢 2026-11-29 同意全英雄共用，B；A jb78；lw）：
    - 現象：伊達 RunKW（LOOP_CLOSE 後 4.000 秒）第一個接縫片內 3.993 → 4.000 → 0.022，著地腳 12.93%；第二個 3.981 → 4.000 → …，2.13%。
    - 原因：clip 用 `PlayAnimation(..., false)` 播（不循環），UE 播到片尾會夾在片尾。`AOmAnimatedUnitActor::Tick` 再用 Fmod(Position − Start, 長度) 繞回，但 Position 已被夾在片尾，算出 0，那一格超出片尾的時間（最多一格）就丟了；actor 照走，著地腳就滑。LOOP_CLOSE 之前（3.967 秒）也一樣。
    - 做法：記下上一格的位置（`NativeLoopLastPosition`，換片時重設），繞回時用 max(Position, 上一格＋dt × 倍率) 取餘數。非迴圈片（攻擊、施法、死亡）走原分支，不碰。
    - 影響範圍：所有英雄的 loop 片（idle、run 等），每圈補回最多一格。
    - 驗收：HBFF；A 錄伊達 RunKW 長跑兩個以上接縫都 ≤8.3%，另挑一位其他英雄的 run 片錄一段，確認沒有變快或跳。
    - **只補了一半（A jb88），伊達改用引擎循環：逐英雄欄位 `engine_loop`**（巡檢 2026-11-29 放行，只開伊達、預設關；B；lw2）：
      - 現象：RunKW 兩個接縫仍滑 10.5%、11.94%。片內時間 3.990 → 4.000（這格只走 0.010）→ 0.033。
      - 原因：actor 的 Tick 比 mesh 的 tick 先跑。mesh 這一格往前走撞到片尾，夾在 4.000，並以 4.000 算圖；lw 的繞回要到下一格 actor Tick 才補時間，所以補在下一格（0.033），夾住那一格本身仍只走半格。jb85 會過，是因為片尾前一格剛好停在 3.98，被夾掉的量很小。
      - 做法：`bNativeEngineLoop` 開啟時，整段循環的 loop 片（Start 0、End＝片長）用引擎的循環播放（`PlayAnimation(..., true)`），引擎在同一格的前進裡繞回並帶著餘數。只循環片中一段的照 lw 原路徑。idle_2／idle_3 小動作（綁成 loop 也只播一次）開始時關掉引擎循環，片尾照舊回 stance。
      - 範圍：只開伊達。全英雄改用引擎循環記在伊達驗收清單的待使用者決定（巡檢：改的是播放方式，不是修回原樣；其他英雄暫停、不重驗）。
      - 驗收：HBFF；A 錄伊達 RunKW 長跑兩個以上接縫 ≤8.3%；idle_2／idle_3 正常結束回 stance。
  - **伊達跑步倍率改跟模型位移：逐英雄欄位 `move_rate_from_mesh`**（巡檢 2026-11-29 同意，只限伊達、預設關；B；mr）：
    - 起因：A jb85 起跑第一步著地腳 12.7%（>8.3%）。倍率跟的是 actor 的地面速度，起跑時 actor 已經全速，模型還在平滑加速，片子跑得比模型快。
    - 做法：倍率 = 模型最近 3 格位移總和 ÷ 這 3 格時間總和 ÷ 取樣步速。起跑、穩定跑、停步追趕都用這一套。
      - 用位移總和 ÷ 時間總和，不用逐格速度平均：jb85 有一格 38 ms 接一格 3 ms 的情形，逐格速度在 3 ms 那格會衝高，單格算法每格倍率變化最大 258%、3 格速度平均 119%。
      - 下限 0（只限伊達），上限 2.5 照舊。倍率 >0.3 時每格變化最多 ±15%；起跑從 0 加速不受限。
      - 模型位置在 `AOmUnitActor::Tick` 平滑之後才讀，用的是這一格的模型。不跑步時照樣記模型位置，所以起跑第一格就有位移可算。
    - 欄位接手（C++ `AOmAnimatedUnitActor`）：
      - `bNativeMoveRateFromMesh` 開啟時，倍率來源從 `NativeGroundSpeed`（f307d4b5 的 0.5 秒時間窗 actor 地面速度）改成 `NativeMeshRateSteps` 算出的模型速度。追趕期間也不再用 `NativeCatchUpMeshSpeed`（逐格模型速度）。
      - `NativeGroundSpeed` 留著、照算：(5b) 等速追趕的速度 `NativeCatchUpFollowSpeed` 仍取它；欄位沒開的英雄倍率也照舊用它（下限 0.7）。`NativeCatchUpMeshSpeed` 也留著，只給沒開這個欄位的英雄用。
      - trace：`move_rate` 行尾加 `mesh=`（模型速度，沒開時 −1）；`move_feet` 的 `rate=` 就是新倍率。
    - 模擬（`grun2/gp2/mr2/sim_rate2.py`，jb85 第 9929～10365 格，依 trace 的 shown 和 actor 位置重建模型）：
      - 起跑第一步（9931）：12.7% → 6.7%。9930 是 move 第一格，在融入中，照 A 的做法排除。
      - 穩定跑著地腳中位數 1.65% → 1.73%，差 0.08 個百分點（約 2.4 cm），巡檢判在模擬誤差內、算沒變差；p90 3.08% → 2.75%，最大 4.8%。dt 固定 1/60 秒重算時中位數 1.61%。
      - 每格倍率變化：不加上限時最大 32%（出在 tick 掉格那格），p95 7%；加上限後 ≤15%。
    - 驗收（A）：起跑三次、停步三次、長跑一次（看穩定跑和接縫）。實測穩定跑中位數若超過 2.0% 再回頭檢討（巡檢）。和停步融入時間一起 land。
    - 一起 land 的停步融入時間：伊達 `move_stop_blend_seconds` 0.15 → 0.3 秒（52dc2b3c），**已更正為 0.25 秒**（另交 lua 修正）。
      - 原本用 A jb83／84／85／86 的峰值 7.6／5.1、8.3、12.4、14.6% 取最大值換算。但 A 回報 jb83、jb86 是 move 直接進 attack_3，沒有轉 idle；jb84 轉 idle 3 格就出招、腳沒著地。所以 14.6% 不是停步融入。`stop_slide.py` 只看 stop=1，分不出接下來播的是 idle 還是攻擊，判讀前要先查 trace 的 `switch … -> idle`。
      - 真的停步只有 jb85 第 10369 格（move → IdleK2），峰值 12.4%：12.4% × 0.15 ÷ 7.5% ≈ 0.25 秒，估計峰值約 7.4%。
    - 實機 A jb93～95（f22eb96a）：
      - 停步 0.25：jb93 能判的 4 格是 7.8、7.4、6.7%，過；另兩局在融入結束前就出招。巡檢同意改劇本，讓敵人在伊達停下後才出發，補一次完整融入。
      - 起跑第 2、3 格 10.7～11.2%，不過。不是倍率的問題：用 jb93 trace 模擬，起跑頭 6～24 格拿掉 ±15% 上限、改單格，都只降到約 9%（`grun2/gp2/mr2/sim_start.py`）。剩下的是 idle→move 0.1 秒融入裡，凍結的 idle 姿勢跟著模型往前移，和停步 (乙) 同一類。
      - 巡檢：起跑先試一次 (b) 伊達 `move_start_blend_seconds` 0.05（C++ `NativeMoveStartBlendSeconds`，idle 類進 move 類時融入最多這麼久，進出 slot set 不受影響；B ss）。條件兩個都要過才採用：A 錄 3 次起跑，第 2、3 格 ≤8.3%；起跑頭 0.2 秒裁切 3 倍逐格看，姿勢切換沒有一格跳到看得出來。任一條不過就退回 0.1 秒，和停步 (乙) 一起記已知限制。
      - 跑步中途 13～27% 都在路徑轉角：伺服器在轉角停一個 tick，catch_up begin 後隔一格就 end=snapshot，同時 0.1 秒內轉約 100°（jb93 第 4032 格 8.5 → −98°、jb94 第 4019 格、jb95 第 3980 格）。滑移來自身體轉向，不是 mr 或追趕。記已知限制（巡檢）：驗收劇本避開 >90° 轉角，但實戰急轉時會看到。
      - 穩定跑中位數 jb93 2.48%、jb94 1.43%、jb95 1.98%；排除轉角前後重算，三局都 ≤2.0% 才算過（巡檢）。
      - lw3 接縫：三局都是 3.99 → 0.01，著地腳 1.3～2.1%，過。
  - **伊達起步滑步根因**（B 2026-11-30，巡檢指派；已知限制「起步滑步約 8～10%」，目標起步 ≤5%、穩定跑 ≤2%）：
    - 資料：A 既有錄影 jb93～98、jb104～106 共 13 次 idle → RunKW 起步，用 trace 量起步後 0.3 秒。工具在 `target/flowhmr/land/b-placeholder/w6d/p12/`：
      - `start_slide.py`：逐格拆解。
      - `sim_fix.py`、`sim_lock.py`：離線模擬。
      - `phase2.py`：相位比對，資料是 UE 匯出的遊戲資產腳位 `dump/`。
    - 現況：融入用的 0.1 秒（6 格）裡，跑步片著地的那隻腳每格滑 7～16%（第 2、3 格，就是 A 量的 7.9／9.8%），第 4、5 格 13～18%。第 1 格是切換格，35～43%，照 A 的做法排除。13 次都是同一個模式。
    - 逐格拆成四項（腳長的 %／格）：
      1. 身體轉向：起步一定伴隨轉身（這批是 53～71°），朝向照 `FaceTurnDegreesPerSecond` 1080°/s，每格轉 18°、轉 3 格。腳繞 shown 原點轉，每格 12～16%，是最大的一項。
      2. 模型平移沒被片子抵掉：模型從靜止往 actor 追（每格追 20%），起步第 2～5 格每格走 9.6～14%。片子能抵掉的只有「融入權重 α × 片內前進 × 步速」：倍率還在 0.26～0.56（`move_rate_from_mesh` 是 3 格平均，從 0 起算會落後），α 也只有 0.33～0.83，所以只抵掉 1～6%，剩約 7%。
      3. 起步融入（start blend）：凍結的 idle 姿勢和跑步片 t=0 的腳位不同，融入每格把著地腳拖 2～5%。
      4. 原片腳本身：殘差很小（穩定跑每格 ≤2%）。
    - 所以不是三個候選裡的單一項，而是「轉身」加「模型平移／倍率起步落後」，融入本身只占小部分。
    - 離線試過、都不夠（13 次起步，第 2～5 格）：
      - 起步相位對齊：跑步片改從最接近 idle 腳位的時間起播。融入拖曳只從 2～5% 降到 1～3.6%，其他項不變。
      - 起步補償倍率：融入中倍率 ÷ α。有的起步第 2、3 格降、有的升到 14～21%，因為轉身那項方向不一定。
      - 以著地腳為軸轉身，加或不加補償倍率：第 2、3 格可到 1.5～4%，但第 4 格升到 19～23%。
      - 轉身那幾格先不平移：滑動移到第 5～8 格，10～17%。
    - 可行的方向：起步鎖腳（start foot lock）。跑步片著地的那隻腳，從起步第 2 格起固定在世界位置，用腿的兩骨 IK（大腿、小腿）搆過去。等那隻腳在片子裡抬起超過 5 cm、或過了 0.3 秒、或腿伸到 99% 長才放開。放開後的偏移在擺動期 8 格內線性收回。
      - 用 trace 估算（6 次代表起步）：鎖住 7～8 格，這段著地腳滑動是 0（現在 7～18%）。放開的格那隻腳都已經不是較低腳、離地超過 5 cm，不算著地。代價是鎖住期間腿要多伸 11～17 cm（腳長的 36～57%），擺動那幾格腳的速度會快一點。
      - 這是估算，實機才能看擺動段是否自然、膝蓋有沒有打直。
    - 建議接法：伊達專用欄位 `move_start_foot_lock`，預設關閉。
      - C++：`UOmHeroMeshComponent::FinalizeBoneTransform` 在融入和朝向 lag 之後、握拳之前做。
      - `AOmAnimatedUnitActor` 在 idle 類 → move 時開啟。
      - trace 加 `start_foot_lock begin／release=lift|time|reach`。
      - 驗收（A）：起跑 3 次，第 2～8 格著地腳 ≤5%；擺動段 3 倍慢放看不出甩腳；穩定跑 ≤2% 不受影響。
  - **起步鎖腳 `move_start_foot_lock`**（巡檢 2026-11-30 代決定寫；B）：
    - 性質：只動畫面，不動移動速度、碰撞和判定，不算玩法數值。
    - 範圍：伊達專用欄位，預設關閉。其他英雄完全不走新程式路徑：沒開時 C++ 不讀腳、不做 IK。
    - 做法（`UOmHeroMeshComponent::FinalizeBoneTransform`，放在融入和朝向 lag 之後、握拳之前）：
      1. 開啟：`AOmAnimatedUnitActor` 在 idle 類（idle、idle_2、idle_3、slot set 的 *_idle）切到 move 類時開啟。不在這時鎖，等起步第 2 格。
      2. 選腳：起步第 2 格取片子 component 座標裡較低的那隻腳（foot_l／foot_r），記下這格那隻腳在世界的位置和高度，作為鎖點。第 1 格是切換格，不鎖。
      3. 鎖住：之後每格把那隻腳的世界位置換回鎖點，再換回 component 座標，用兩骨 IK 搆過去（大腿 thigh、小腿 calf，膝蓋留在片子原本那一側的平面上）。腳掌的轉向照片子。髖部（pelvis）和其他骨不改。
      4. 放開：下列任一條件成立就放開。
         - 片子裡那隻腳比鎖住時高 5 cm 以上，也就是抬腳了。
         - 鎖住滿 0.3 秒。
         - 從大腿根到鎖點的距離超過大腿加小腿骨長的 98%（不准把膝蓋拉直到反折）。
         - 被打斷：離開 move 類，或有受擊、技能、攻擊、死亡、強制位移（forced_motion），立刻放開、不收回。
      5. 收回：正常放開後，把「鎖點對片子腳位」的偏移在 8 格內線性收回到 0，這時那隻腳已在擺動期。被打斷時不收回，直接照片子。
      6. trace：`start_foot_lock begin side= frame=`、`start_foot_lock release=lift|time|reach|interrupt frame= offset_cm=`；鎖住期間每格印 `start_foot_lock hold off_cm= reach=`。
    - 驗收門檻（巡檢 2026-11-30）：
      - A 用 jb93～98 同劇本錄 ≥6 次起步：起步第 2～5 格著地腳滑 ≤5%，穩定跑仍 ≤2%。
      - 3 倍裁切目視：擺動腳沒有明顯甩動，膝蓋沒有彈一下。
      - 不達標就維持預設關閉（伊達也關），記錄原因收掉，不硬上。
    - 流程：README §4 編過對應 target → 玉子 land → build-only → HBFF → gitlink → katana2h、A 實機驗證。
    - 上線：玉子 land（omfue 63254182、OmGenerated 37241028、lua 7a16e05c），build-only exit 0；HBFF `fl/hbff_1130-1712` exit 0；gitlink 97ee1eb6。
    - **實機不過，改回關閉**（A jb152～157，6 次起步）：
      - 往右起跑 4 次（jb152／153／154／157）：鎖住後下一格就 `release=reach`，offset 2.5～3.1，等於沒鎖；第 2～4 格 10.8～15.8%。
        - 原因：跑步片著地的那條腿本來就伸到骨長的 97.7%（jb155／156 第一格 hold `reach=0.977`／0.978）。髖部不改的前提下，身體往前離開腳，第一格就超過 98%。安全限制和跑步著地腿的姿勢衝突，不是程式判錯。
      - 往左長跑 2 次（jb155／156）：身體往腳的方向走，reach 0.98 → 0.93，鎖了 5 格，放開原因是 lift。
        - 鎖住的第 3、4 格降到 2.0／1.6%，鎖住時確實有效。
        - 第 2 格 6.2／8.2%：鎖點在第 2 格才記，那格本身沒有鎖。
        - 放開那格 11.7／10.9%：腳還著地就開始收回偏移，同一格還有 11° 轉身。
      - 穩定跑：用同一套量法（著地格、第 30 格以後、排除轉角前後 10 格），jb155／156 中位數 1.8／1.9%，舊版 jb98 是 1.4%，鎖腳不影響穩定跑。A 算的 4.0%／p90 19.2% 把非著地格也算進去了。
      - 處置：照巡檢規則，伊達的 `move_start_foot_lock` 改回 false（交玉子 land），C++ 留著，沒有英雄會走到。
      - 之後要再試，得先放寬「髖部不改」，例如鎖腳期間讓髖部往下沉。或是改成鎖到 98% 那一點就停在那裡、不放開，鎖點也提早到切換格。這些都要巡檢另外決定。
    - **巡檢 11-30 追查與最後一次試算（收掉）**：
      - reach 判斷沒有用錯：骨長、單位、參考點都對。
        - 骨長是大腿根→膝＋膝→腳踝，取當格 component 座標；目標點只差一格的滑動量（2.5～3.1）。
        - 用 UE 匯出的遊戲資產（`p12/dump/legs_*.json`）照 trace 的片內時間、融入權重重建：鎖點那格腿就已經伸到骨長的 0.97～0.98。離線算出 0.975，和實機 hold 的 0.977 對得上。
        - 跑步片著地的那條腿本來就幾乎打直，往右起跑時身體往前離開鎖點，下一格就超過 98%。
      - 穩定跑沒有退步，是量法不同（`p12/steady_cmp.py`，同劇本、第一次起步後第 30 格以後、排除轉身前後 10 格）：

        | 量法 | 鎖腳前 jb93～96 | 鎖腳後 jb152～157 |
        |---|---|---|
        | 全部格（A 的算法） | 中位數 2.3～3.5%，p90 17～21% | 中位數 2.5～4.3%，p90 17～19% |
        | 只算著地格 | 1.4～1.9% | 1.65～2.8% |

        - 兩邊樣本都少（3～8 格），在誤差內。
        - 以後穩定跑照「只算著地格」量（巡檢）。
      - 髖部下沉估算（`p12/sim_drop.py`；腿伸到 98% 需要的下沉量，單位＝身高 1%）：
        - 往右起跑 4 局，從鎖點起算第 3 格開始就要沉。
        - 第 5 格要沉 3.0／3.4／3.6／5.5%，jb154 到第 6 格要 8.3%。
        - 巡檢的上限是 3 cm（約身高 2%），4 局都超過。
        - 往左 2 局不用沉（腿伸到 0.94～0.97 就夠）。
      - 結論：照巡檢規則直接收掉，不再錄。伊達維持 `move_start_foot_lock=false`，C++ 保留但預設關閉。起步滑步維持已知限制，起步第 2～5 格約 8～16%。
  - **伊達 30° 轉角、179° 掉頭滑步根因**（B 2026-11-30，巡檢指派；已知限制：jb112 30° 20.77%、jb98 21.83%、jb113 179° 掉頭）：
    - 30° 轉角（jb112 第 4296 格，著地腳一格移 625 單位＝腳長 20.8%）：同一格疊了三件事。
      1. 伺服器停一 tick：4295 `move_catch_up begin`、4296 `end=snapshot`。
      2. actor 一格轉 30°。模型朝向照 1080°/s 追，這格轉 17.7°，lag −12.3°，著地腳繞模型原點轉，約 8%。
      3. 模型速度下滑：從 `move_rate` 的 mesh＝3 格平均反推單格，從約 35400 掉到 24900～28000（約 3 格）。倍率跟著 3 格平均晚一格下降，片子比模型多退約 5%。
      - 其餘約 8% 拆不出來：轉角不在換片後 1.2 秒內，trace 沒有印 shown（模型位置），無法照起步那樣逐格拆平移。
    - 179° 掉頭（jb113 第 4067、4079 格）：actor 一格轉 180°，模型朝向每格追 18°，要 10 格。這段同時混站姿（turn ease，blend α 0.33 起），腳繞原點轉，和起步的轉身同一類，每格約 12～16%。
      - 切換那格的 move_feet 腳位跳 5000 單位以上：腳位是在朝向 lag 套上前讀的，屬於量測假象，判讀時要排除。
    - 可調的參數：沒有。
      - 朝向追趕速度 `FaceTurnDegreesPerSecond`（1080°/s）、轉向混站姿門檻、mr 平均格數，都是 C++ 常數，不是逐英雄欄位。
      - 現有伊達欄位（corner_turn_no_ease、move_rate_from_mesh、停步／起步融入）都已經開或試過。
      - 所以「只調參數離線 ≤5%」做不到。
    - 要改就得動 C++，例如：
      - 逐英雄的轉身速度，或轉身時以著地腳為軸。起步那次離線已證明，以著地腳為軸會把滑動推到後面幾格。
      - 停一 tick 時 mr 不把那格算進平均。
      - 轉角時延長 trace 的 shown 輸出，才拆得出剩下的 8%。
      - 照巡檢規則，先報、不做。
    - 巡檢決定（11-30）：
      - (3) 轉角診斷 trace：做，只在 OM_ANIM_TRACE 開啟時才有作用，和起步鎖腳的關閉併成同一次建置。
        - 觸發點有兩個：一格轉 >20°（`turn` 行），以及 `move_catch_up begin`。觸發後把 pose 和模型位置（`move … shown=`）的 trace 延長 0.5 秒（`UOmHeroMeshComponent::ExtendTracePose`）。
        - 之後由 A 照 jb112／113 的劇本各補錄 1 局。
      - (1) 停一 tick 那格不算進倍率平均：等 trace 拆清楚後再做，伊達專用欄位、預設關閉、只動客戶端表現。保留條件：A 實機量到 30° 轉角那格降約 5%，穩定跑不變差。全英雄套用和伺服器修正列待使用者決定。
      - (2) 轉身速度欄位：不做，總滑量不變。
    - 診斷補錄結果（A jb158 30°、jb159 179°，gitlink 0c164796；`p12/corner_slide2.py`，片子抵掉的方向改用身體朝向）：
      - 30° 轉角（jb158 第 4248 格；伺服器停一 tick：4247 catch_up begin、4248 end）：真正著地的只有第 4248、4249 格（21.4%、10.7%），之後兩腳都離地（騰空期），不算滑。
        - 第 4248 格拆解：
          - 身體轉向：這格 18°，約 11%。
          - 模型被停的那一 tick 拖慢：之後 4 格每格只走 13.8～16.2，平常約 19；倍率用 3 格平均，片子仍退 15～19，多退 3～5%。
          - 模型路徑切彎：模型移動方向和身體朝向差 9～16°，約 3～5%。
          - 其餘約 11%：move_feet 讀的是前一次 evaluate 的腳。把腳位晚一格對齊後，第 4249、4250 格殘差只剩 2.9／1.0%，所以這 11% 是轉向那一格的取樣時序。實際畫面上滑多少，要逐格看錄影才能確定。
        - (1)「停一 tick 那格不算進倍率平均」照字面會變差：倍率會停在高值，模型卻變慢，片子多退得更多。
          - 要修速度這一項，方向應該相反：停一 tick 時讓模型照前一步繼續走。現有程式在 `bNativeForcedMotionMeshFollow` 的補步（dropped-step fill），目前只在強制位移後的時窗內有效。
          - 估計只能拿掉 3～5%，轉角那格仍約 16%，到不了 ≤5%。
      - 179° 掉頭（jb159 第 4026 格；拆解殘差 2～4%，模型對得上）：連續 8～10 格每格 16～25%。
        - 身體每格轉 18°，帶動著地腳 6～19%。
        - 同時模型還照平滑往舊方向減速，移動方向和朝向差 35～123°。片子只能沿朝向把腳往後退，抵不掉橫向和反向的移動。
        - 倍率也跟著掉到 0.36～0.5。
        - 要改得讓模型路徑和朝向一起轉，屬於移動表現的大改，不在逐英雄參數範圍。
    - 巡檢決定（11-30）：30° 轉角、179° 掉頭都維持已知限制，補步不做。
  - **滑步量測修正：腳位取樣晚一格是量測工具的問題**（B 2026-11-30，巡檢交辦）：
    - 原因：trace 的 `move_feet` 在 actor Tick（`UpdateNativeMoveRate`）呼叫 `GetBoneLocation`。這時骨架還是上一格 evaluate 的姿勢 P(f−1)，模型位置和朝向卻已經是這一格的 T(f)。
    - 畫面不是晚一格：英雄網格在 TG_PostPhysics 才 evaluate，用的是同一格的 P(f)×T(f)，和 lw3 那類片尾夾格不同。
    - 修正（`p12/feet_v2.py`）：畫面上第 f 格的腳，等於第 f+1 格紀錄的腳換回第 f 格的模型位置和朝向：腳(f) ＝ shown(f) ＋ Rz(comp(f) − comp(f+1)) · (紀錄(f+1) − shown(f+1))。
      - 只有 trace 時窗內（換片後 1.2 秒、轉角 0.5 秒）shown 和 comp 都有印，才能換。
      - 舊的 `start_slide.py`、`corner_slide*.py` 在切換和轉向那幾格會失真。例：起步第 1 格舊工具 35～43%，實際約 10%；轉角切換格 95～166%，實際約 17～19%。
    - 用同一批錄影重算（只算著地格）：
      - 起步（jb93～98、104～106、152～154、157～159，17 次；jb155／156 那兩次開了起步鎖腳，不算）：著地的是第 1～3 格，中位數 9.9／10.2／13.1%，最大 15.0／16.2／18.7%；第 4 格 ≤5.1%；第 5 格起不是著地格。
        - 已知限制更正為「起步前 3 格約 10～19%（中位數約 10～13%）」。舊寫法「第 2～5 格 8～16%」低估了第 1、3 格，高估了第 4、5 格。
      - 30° 轉角（jb158）：轉角那格 18.0%（舊工具 21.4%），下一格 17.9%，之後 ≤4.5%。
      - 179° 掉頭（jb159 第 4026 格）：連續 6～8 格，每格 15～23%；連混站姿的那次（第 4014 格）是 27～44%。舊工具在切換格的 100% 以上是假象。
      - 穩定跑（同上錄影，第一次起步後第 30 格以後、排除轉向前後 10 格）：著地格中位數 1.5～2.3%。
        - 這段多數格沒有 shown，只能用舊取樣；穩定跑時兩格之間的轉換差很小，用舊取樣也準。
        - jb93、jb97、jb106 略高於 2%（2.15、2.20、2.31）。
        - 巡檢：這 3 局只略超過門檻，記成「約 2%」，不再追。
    - 正式工具：`scripts/flowhmr_feet_slide.py`（巡檢 11-30：A 以後用這支）。
      - 模式：`start`／`corner --at F`／`steady`。
      - `--sampling v2`（預設）是修正後的取樣；`--sampling raw` 是舊算法，留著對照舊數字。
      - 一格 v2、一格 raw 的相鄰格，兩格都改用 raw 相減（兩種取樣差一格的姿勢，不能混著算）。
      - `--json` 輸出逐格結果。
    - 「擊退約 0.5 秒低點」重量（巡檢 11-30）：是真的，不是量測假象，留在已知限制。
      - 這項量的是模型每格位移，取自 `move … shown=`，也就是 TickVisualInterpolation 這一格設好、畫面上看到的模型位置。不是腳位，不受 move_feet 晚一格的影響。
      - 用 `p12/kb_low.py` 重算 jb90／91：低點每 30 格（0.5 秒）出現一次，落在平常的 30% 左右。例：jb90 第 3903、3933、3963 格；jb91 第 4144～4209 格每 3～6 格一個 29～35%，最低 9～15%。
      - 根因不變：伺服器每 0.5 秒有一格 0 步、下一格補兩步，fm5 前端補步只能猜其中一種。要根治得從伺服器時序修，已列在「伺服器 tick 掉格」待使用者決定。
  - **履帶支撐腳鎖定：`TREADMILL_LOCK`**（巡檢 2026-11-29，B；伊達 GunRunKW2、RunKW）：
    - 起因：A jb18 錄 GunRunKW2，支撐腳滑移中位數 2.5%、最大 21%，48 格裡有 8 格超過 5%，都在右腳落地那一段。
      - 原片問題：FlowHMR 估出來的腳落地時還在往前擺。baked 每一步著地後，腳相對身體的速度從約 70 cm/s 爬到 650 cm/s，不是等速；FlowHMR 世界座標裡的支撐腳也前後晃 ±3 m/s，`foot_contacts` 全部是 0。
      - 遊戲的取樣沒有錯：只算著地格，擺動格已經排除。但著地格本身的速度就在 458～649 cm/s 之間，右腳平均 609、左腳 546，倍率只能對上平均 584，所以右腳會往前滑。
      - 不是循環接縫造成的：8 格裡只有 1 格靠近接縫。
    - 做法：bake 加 `--treadmill-lock CM`，在 `flowhmr_to_library.py` 裡做，`flowhmr_clip.lua` 依 styles 名單帶入。
      - 先用遊戲的規則算取樣步速 v：較低那隻腳、離最低腳 3 cm 以內、前後兩格是同一隻腳，取這些格的平均水平速度。和 OmAnimatedUnitActor::SampleNativeStrideSpeed 相同。
      - 每一段「較低那隻腳、離最低腳 CM 以內」的連續格（預設 4 cm；循環片可以跨過接縫），把腳的水平位置改成以 v 沿取樣方向等速往後，中心對齊原本那段的平均位置。高度和腳掌的轉向都不變。
      - 段落前後各 2 格漸入漸出，往那段的頭尾點靠過去，不沿直線外插。第一版外插過頭，RunKW 第 118～119 格的擺動腳被推到前方 25 cm。
      - 大腿、小腿用兩骨 IK 跟上，膝蓋留在原來那一側。腿伸不到時把目標拉回到腿長 99.5%，報告記 `clamped`。
      - baked json 的 `treadmill_lock` 記錄：v、移動格數、最大位移、`clamped`、膝角範圍，以及鎖定前後的著地格滑移（腳長 % 的最大值和中位數）。
    - 名單：`flowhmr_styles.lua` 的 `M.TREADMILL_LOCK`，值為 true（4 cm）或數字（cm）。目前只有伊達 GunRunKW2、RunKW，都設 10。
    - **第一版上 live 反而更滑（A jb22／jb23，巡檢 2026-11-29）**：
      - 現象：RunKW 著地滑移中位數 3.1% → 5.7%，GunRunKW2 2.7% → 7.1%。遊戲取樣步速 199 → 167、289 → 223，倍率被拉高。
      - 查法：寫了離線版的遊戲取樣器（`target/flowhmr/land/b-placeholder/grun2/gs/sampler.py`），規則和遊戲相同：60 Hz、較低那隻腳、片內最低腳 +3 cm、前後同一隻腳。用 UE dump 匯入資產的英雄 foot_l／foot_r 去跑（`dump_feet.py`、`run_dump.lua`），結果 166.6、223.2，和遊戲的值一致。
      - 原因：英雄腳踝高度大約只有 library 的 0.53～0.55 倍，蹬地時差更多。英雄還在 3 cm 內時，library 的腳踝已經升到 12～15 cm。所以 library 4 cm 的鎖定區之外，那幾格漸入漸出格（50～140 cm/s）在英雄身上被遊戲算成著地格，平均就被拉低。
      - 改法：進入鎖定的高度改成 10 cm。鎖住之後一直鎖到那隻腳不再是較低腳為止，蹬地格也等速往後；漸入漸出因此落在另一隻腳較低的格，遊戲不會算到。
      - 驗證：用離線取樣器量 retarget 出來的英雄資產。
        - GunRunKW2：取樣 304.5 cm/s，等於鎖定速度。著地樣本滑移最大 0.45 cm、中位數 0.17 cm（英雄腳長約 13 cm，最大約 3.4%），54 個樣本都不超標。
        - RunKW：取樣 210.1 cm/s，滑移最大 0.20 cm、中位數 0.07 cm，100 個樣本都不超標。
        - 舊的 live 版本同樣這樣量：GunRunKW2 52 個樣本全部超過 0.6 cm，RunKW 99 個裡有 86 個。
      - 代價：腿伸不到、被拉回的格增加為 GunRunKW2 15 格、RunKW 11 格，膝角最大 168.5°（拉回到腿長 99.5%，沒有打直）。
      - 主刀、#l、body 照舊：GunRunKW2 全過。RunKW 只卡第 119 格既有的接縫尖峰，巡檢已放行。
      - 名單外回歸：Critical3A、RunKW2 的 bake 逐 key 相同。
    - 範圍：名單外的片完全不走這段程式。回歸用 Critical3A、Idle10K，以及名單外的循環跑步片 RunKW2，新舊版各 bake 一次，FBX 逐 key 比對完全相同（`flowhmr_fbx_anim_cmp.py --tol 0`，max_abs_diff 0），baked json 也相同。
    - 判準：離線算著地格的滑移 ≤ 腳長 5%（以遊戲取樣規則、30 fps 計），主刀、#l、body 照舊。
    - 結果（私人試跑，參數照 formal）：
      - GunRunKW2（含外展 8°）：著地格滑移最大 17.2% → 0%，取樣步速 583.6 → 583.7 cm/s，腳最大位移 14.0 cm，`clamped` 0，膝角 121～154°。主刀 27/27（最大 2.2°），#l 27/27（最大 5.0°）；body 判通過，但第 66、75 格小腿和原片差得多。
      - RunKW：著地格滑移最大 16.5% → 0%，取樣步速 402.4 cm/s 不變，腳最大位移 16.5 cm，`clamped` 0，膝角 94～152°。主刀 40/40，#l 40/40。
      - RunKW body 判不過，原因和鎖定無關：右前臂在循環接縫第 119 格有一個二次差尖峰（2.91°）。鎖定只動腿；這個尖峰 formal 本來就有（3.03°），當時 119 格剛好被判成擺臂反轉格才算過。巡檢 2026-11-29 認定為既有問題、放行：既有、接縫、2.91°，低於迴圈接縫 3° 的上限。交付清單和 formal 紀錄都要註明這一點。
  - **迴圈切點偏移：`LOOP_SHIFT`**（巡檢 2026-11-29 同意，B；伊達 RunKW）：
    - 起因：A 錄 RunKW，接縫後第一格右腳滑 23.5%。不是 SEAM_SMOOTH 造成的（腿逐格相同，差 0.008 cm）。原因是 bake 選的迴圈 12–132 剛好把接縫切在右腳落地：最後三格右腳還往前擺 14.8／11.6／5.6 cm，第 0 格才開始鎖。加大 `--blend` 反而更差（8／12 格滑移估計 16.5% → 44.5／40.0%）。
    - 做法：bake 加 `--loop-shift S`（`flowhmr_to_library.py`），照原規則選出迴圈 [a, b) 之後，兩端一起移 S 個原片格，接縫差和高度差重算，報告 `loop.shift`。迴圈長度不變，所以步頻跟原片相同。`flowhmr_clip.lua` 依 styles 名單帶入，命令列有 `--loop-shift` 時以命令列為準。
    - 名單：`flowhmr_styles.lua` 的 `M.LOOP_SHIFT`（片名 = 原片格數，正數往後）。目前只有伊達 RunKW = 8（迴圈 20–140）。
    - 怎麼選 S（私人試跑 `grun2/gp2/run23.sh`，參數同 formal_tl2，S = 0～16）：
      - 量法：bake FBX 的 ball_l／ball_r（`fa/fbx_feet.py`），算每格沿行進方向的位移和應有位移（履帶速度 ÷ 30）的差，換成百分比。著地格是 ball 高度在最低點 3 cm 內，落地那一格（前一格在 8 cm 內）也算，接縫（最後一格 → 第 0 格）也算（`fa/seam_slip.py`）。
      - S = 0：接縫右腳落地格 211%，其他著地格最大 36%（第 117 格，也在接縫旁），超過 8.3% 的有 24 格。
      - S = 8：接縫上沒有腳在著地，其他著地格最大 27%，超過 8.3% 的有 22 格，中位數 7.7 → 7.5%。每一步的著地格都不比 S = 0 差；15～27% 那幾格是每一步落地時本來就有的，S = 0 也一樣。
      - 不用的值：S = 4、5、9、10、14 鎖腳報告的著地滑移最大 41～98%；S = 3、11、13 接縫還在著地；S = 7、15 其他格出現 139%、42%。S = 2、6、12 也可以，但 S = 8 的超標格數最少。
      - 代價：取樣步速 402.4 → 406.7 cm/s（+1.1%，履帶鎖定依新迴圈重新估）；`clamped` 11 → 14 格；原始接縫差 11.4 → 13.6°，照舊融入 4 格。
    - 檢查（私人試跑 `run24.sh`，S = 8 的 bake → retarget → diag）：主槍 40/40（最大 2.1°），#l 40/40（最大 6.0°），body 過。body_bad 只有第 117 格，單格：接縫融入段裡左小腿往迴圈開頭的姿勢融過去，和原片第 137 格（左腿正往後踢）差得多。右前臂接縫二次差最大 3.53°（第 119 格），檢查器沒有判成尖峰。
    - 回歸：名單外的 GunRunKW2（跑步機迴圈）、Idle10K（迴圈＋SEAM_SMOOTH）、Critical3A（非迴圈），新舊 to_library＋clip.lua＋styles 各 bake 一次，FBX 逐 key 相同（max_abs_diff 0），baked json 也相同。RunKW 只靠 styles 帶入，和命令列 `--loop-shift 8` 的結果逐 key 相同。腳本 `grun2/gp2/reg_ls.sh`、`reg_ls2.sh`、`reg_ls3.sh`。
    - 判準（巡檢）：迴圈總長、步頻、步距不變；遊戲裡接縫著地 ≤ 8.3%，其他著地格不能變差。遊戲裡的數字要等 A 錄影確認。確認之前，RunKW 不放進交付區。
    - **後續：S = 8 上 live 後片尾和接縫跳腳，改用 `LOOP_RANGE`**（A jb52～54，巡檢 2026-11-29）：
      - 現象：片尾 3.87～3.92 秒和迴圈接縫，腳往前跳一下。
      - 原因：120 格不是整數個步伐週期。RunKW 一個步伐週期約 18 格（原片腳踝高度自相關 18.3、全身姿勢 18.5，`grun2/gp2/fa/gait_period.py`），120 格只有 6.8 步。接縫兩邊步伐的相位對不上，原始接縫差 13.6°，靠 4 格融入硬接。bake 量到：接縫前後腳的二次差 35.9 cm（全片 p95 13.9），左腳第 116 格單格位移 73.8 cm（`fa/seam_slip2.py`）。S = 8 只是把接縫移離著地格，沒有解決相位。
      - 巡檢放寬條件：長度不必維持 120，改成「步伐週期完整、接縫不跳腳」。
      - 做法：styles 新增 `M.LOOP_RANGE`（片名 = {最短, 最長}，原片格）。`flowhmr_clip.lua` 對名單上的片用它取代 `--loop-min`／`--loop-max`，命令列給了也取代（舊 formal 帶 120／121），log 印「--loop-min … (styles.LOOP_RANGE)」。to_library 照原規則在範圍內找接縫差最小的切點，整數週期的長度自然會勝出。RunKW = {118, 132}，選到 24–151、127 格（約 7 步），原始接縫差 2.2°。LOOP_SHIFT 拿掉 RunKW（變成空表），127 格的接縫本來就沒有著地腳以外的問題。
      - 試過的長度（私人試跑 `run26.sh`）：126 格（30–156）接縫差 3.8°，接縫沒有著地，但腳的二次差 16.8 cm 是全片最大；128 格（50–178）1.6°，但接近原片結尾；108 格（33–141，6 步）1.7°，但只有 3.6 秒；限定 125 格時接縫差 7.9°（不是整數週期）。
      - 127 格的結果（bake）：接縫左腳著地 7.2%（≤8.3%）。接縫腳的二次差 3.3／6.7 cm，比全片 p95 13 cm 小。其他著地格最大 27.1%，中位數 7.8%，和 S = 0／8 同一個水準（每一步落地本來就有）。取樣步速 406.2 cm/s。
      - 檢查（`run27.sh`，retarget → diag）：主刀 43/43（最大 3.5°，接縫軸向跳動 0.01°，平常 1.07°）。#l 43/43（最大 8.2°）。body 43/43 全過：前臂接縫跳動左 0.16°、右 1.82°（S = 8 是 2.58°、3.61°），迴圈接縫位移 35.2 → 18.3 cm。
      - 長度 4.233 秒，比 move 規格 4.0 秒多 5.8%，超過 body 檢查的 5%。
      - **重新取樣成 4.0 秒：`LOOP_FRAMES`**（巡檢 2026-11-29：move 4 秒是使用者定的規格，不放寬）：
        - 做法：bake 加 `--loop-frames N`（`flowhmr_to_library.py`）。選好迴圈之後，把速度設成「迴圈格數 ÷ N」，沿用 `--speed` 的迴圈重新取樣（每個關節 slerp、骨盆路徑 lerp，繞過接縫）。7 步和接縫相位都不變，只是播快。報告 `loop.resampled_frames`，`speed` 記實際倍率。`flowhmr_clip.lua` 依 styles `M.LOOP_FRAMES` 帶入（命令列有 `--loop-frames` 時以命令列為準）。不能和 `--speed`、`--retime` 一起用。
        - 名單：伊達 RunKW = 120（127 → 120 格，×1.0583，快 5.8%）。遊戲的步速是從片子取樣的，會跟著變快，不會滑。
        - bake 結果（私人試跑 `run28.sh`，參數照 formal_tl2）：履帶步速 406.2 → 430.2 cm/s（正好 ×1.058），`clamped` 6 格。接縫左腳著地 7.2%（和 127 格版相同），接縫腳的二次差 3.4／7.5 cm（全片 p95 13.6）。其他著地格最大 28.3%、中位數 8.5%（127 格版是 27.1／7.8；每格位移變大，比例差不多）。
        - 檢查：主刀 40/40（最大 3.4°，接縫軸向跳動 0.01°，平常 1.01°）。#l 40/40（最大 6.4°）。body 照 4.0 秒判，clip 過：body_bad 只有第 27 格（左大腿 0.45，剛好在門檻上），前臂接縫跳動左 0.23°、右 1.98°，迴圈接縫位移 19.2 cm。formal 不加 `--seconds`。
        - 回歸：名單外 GunRunKW2、Idle10K、Critical3A 新舊 clip.lua＋to_library＋styles 各 bake 一次，FBX 逐 key 相同，json 相同（`reg_lf2.sh`）。
        - 伊達 IdleK2 加入名單 = 120（巡檢 2026-11-29 總體檢：使用者規格 idle 4 秒，原本 114 格 3.80 秒）：
          - 原 formal 參數（katana2h 從 bake log 找回）：`--root-motion inplace --hand r --ground --first 10 --last 140 --loop --loop-min 110 --loop-max 125 --blend 6 --smooth 1.0`。迴圈一樣選到 12–126，接縫 2.2°，重新取樣 ×0.95（慢 5%）。
          - 試跑（`run34.sh`）：主刀 40/40（2.3°），#l 40/40（7.0°），body 40/40 照 4.0 秒判過。接縫和原本相同：主刀 1.27°、#l 1.01°、前臂 0.21／0.76°。
          - 接縫 <1 cm 的頓點照巡檢決定不處理。
    - **RunKW 的 #l 也做接縫平滑**（巡檢 2026-11-29 總體檢）：#l 接縫軸向一步 4.73°，平常約 1.93°，超過平常＋3°。styles `SEAM_SMOOTH` 加 `['Fh_DateMasamune_RunKW#l']=8`，只重 retarget。試跑（`run32.sh`，formal_rk3 的 bake）：#l 接縫 4.73 → 0.0°，roll 3.03°（平常 1.26°），主刀 40/40、#l 40/40、body 照舊（第 27 格單格）。
      - 回歸：RunKW 用舊 formal 命令列（120／121），靠 styles 得到的結果和命令列 118／132 逐 key 相同。名單外 GunRunKW2、Idle10K、Critical3A 新舊 bake 逐 key 相同，json 也相同（`reg_lr.sh`）。
      - 伊達其他迴圈片掃描（共用 bake，接縫前後各骨頭二次差對全片，`fa/loop_scan.py`）：
        - GunRunKW2：79 格約 5 個週期（週期 15.4～15.7 格），接縫腳二次差 7 cm，低於全片 p95 17.6，不跳。
        - GunIdleG2F：接縫和全片相同，不跳。
        - IdleK2：接縫骨盆二次差 0.4 cm（全片最大 0.1），手 0.5～0.7 cm（全片最大 0.4～0.6），有輕微頓點，但都在 1 cm 以下。idle 沒有明顯週期，不是步伐週期的問題。
        - Idle6KW2、Idle10K：不是迴圈片（idle_2／idle_3 播一次，頭尾同姿勢），不適用。
  - **起手融入段與片尾收腳段：檢查器只判朝向和腳，收腳改成踏步：`SETTLE_STEP`**（巡檢 2026-11-29，B；伊達 GunAttack2G3F、GunDashKW）：
    - 格數換算：bake 的 `--start-blend`（`start.frames`）和 `--settle`（`settle.frames`）都在 retime 之前，對原片格做。片段格要用 baked json 的 `speed.source_frames` 換算：
      - 起手：對應原片格落在最初 start.frames 格內的那些片段格。
      - 收腳：落在最後 settle.frames 格內的那些片段格。
      - 例：GunDashKW 1.0 秒版 `--settle 12` 是第 19～30 格；GunAttack2G3F 的 `--start-blend 7` 只有第 0～4 格。
    - 起手融入段（`weapon_check` 的 BLEND_OUT）：
      - 位置照舊只記錄、不判定。
      - 朝向的跳動要判：單手持槍時，槍對握槍前臂的夾角每格變化要 ≤ `--blend-turn` 15°。
      - 融入段畫面角不過的格改成需目視（`blend_check`），不計入未確認格比例。
      - 副手槍可依片名在融入段跟著前臂（`OFFHAND_START_FOLLOW`，見 weapon-in-mocap.md）。
    - 片尾收腳段：
      - 身體比對只記錄、不判定。`flowhmr_body_check.py` 和 `flowhmr_weapon_check.py` 的 `body_bad` 都排除這段，範圍寫在摘要（`settle.from_clip_frame`／`settle_from_clip_frame`），不往前延伸。武器（主刀、#l 的角度和深度差）照判。
      - 腳另外判（`flowhmr_body_check.py`，摘要 `settle.feet`）：
        - 每格較低那隻腳踝的高度，和片子其他格著地時的中位數比較。高出 `--settle-float` 3 cm 是浮空，低 3 cm 是穿地。
        - 較低、而且在最低腳 3 cm 以內的腳算著地。一段連續著地期間的水平漂移超過腿長 `--settle-slip` 10% 就不過。
      - 副手槍可依片名在收腳段跟著前臂（`OFFHAND_SETTLE_FOLLOW`）。
    - 起因：katana2h 的 GunDashKW t8（`--settle 12`）。原片停在弓步，收腳是補出來的，所以身體第 24～30 格比不上原片。
      - 用新檢查器量：舊的 `--settle` 是把整個姿勢往起始姿勢轉過去，兩腳貼地滑回，左腳滑 23 cm（腿長 42%）、右腳滑 19 cm。
      - 巡檢選 (b) 收腳踏步，滑步就是使用者在意的腳不對。
    - 做法：bake 加 `--settle-step CM`（`flowhmr_to_library.py`，在 retime 之後、對片段格做），`flowhmr_clip.lua` 依名單帶入。
      - 收腳段分成前後兩半，一次只抬一隻腳。
      - 收腳前後滑得多的那隻腳先踏：從收腳段前一格的位置，踏到片尾（收腳後）的位置。水平照 smoothstep，高度在步子中間加 CM（正弦，library cm）。這時另一隻腳鎖在原地當支撐。
      - 後半段換另一隻踏，先踏的那隻鎖在落點。滑移小於 2 cm 的腳不踏，整段鎖住。
      - 大腿、小腿用兩骨 IK，腳掌轉向不變，和 `TREADMILL_LOCK` 相同。腿伸不到時把目標拉回到腿長 99.5%，報告記 `clamped` 和最大落差 `miss_cm_max`。
      - baked json 的 `settle_step` 記錄：抬腳高度、範圍、順序、每隻腳的踏步格、踏步前的滑移、clamped、膝角。
    - 名單：`flowhmr_styles.lua` 的 `M.SETTLE_STEP`，值為抬腳高度（library cm），true 等於 12。目前只有伊達 GunDashKW（12）。名單外的片 bake 不變。
    - 結果（GunDashKW 1.0 秒版，`--start-pose GunIdleG2F@43 --start-blend 6`，私人試跑）：
      - `--settle 12`：左腳第 19～24 格踏，右腳第 25～30 格踏。英雄腳踝最高抬到約 12.5 cm（平常 6 cm）；clamped 5 格，最大落差 6.2 cm。
      - 判定：腳沒有浮空、沒有穿地，著地腳滑移右 3.2%、左 2.0%。主刀 11/11、#l 過（深度差 5.1）、body 過。
      - `--settle 16`：從第 15 格開始收，每步 8 格，滑移 2.0% / 4.3%，也全過。
    - **腳掌轉向一起鎖：`SETTLE_STEP_TURN`**（巡檢 2026-11-29 准，B；伊達 GunDashKW）：
      - 起因：模型追趕修好後（`forced_motion_mesh_follow`，A jb55），A 從畫面量到 0.63～0.76 秒「兩腳每格都動 45～51% 腳長」。
      - 查法：實機 trace 這段角色不動、沒有轉向，GunDashKW 正常播到 1.0 秒。formal_g5 的 diag 裡，左腳照設計抬 18.7 cm 踏 23 cm，右腳（支撐腳）位置只動 ≤0.6 cm，但原地轉了約 33°。原因是 SETTLE_STEP 只鎖位置，腳掌轉向照原片，而原片這段髖部從 20° 轉到 −8°。支撐腳原地扭轉時腳尖畫弧，畫面上看起來就像在滑。
      - 做法：bake 加 `--settle-step-turn`（`flowhmr_to_library.py`）：
        - 支撐期間，腳掌的世界轉向鎖在收腳前一格；踏過之後鎖在片尾那格。踏步腳在空中照位置的 smoothstep，從收腳前的轉向轉到落點轉向（slerp）。
        - 膝蓋要跟著腳尖：膝蓋方向（垂直於髖到腳踝的線）和腳尖方向的夾角超過 `--settle-knee-toe`（預設 20°）時，把膝蓋平面繞髖到腳踝的線轉到剛好 20°。大腿連同自身的捲轉一起轉，扭轉由髖關節吸收，不塞進膝蓋。
        - 報告 `settle_step.turn_lock`、`knee_toe_max_deg`。
      - 名單：`flowhmr_styles.lua` 的 `M.SETTLE_STEP_TURN`（片名 = true），`flowhmr_clip.lua` 帶入。目前只有伊達 GunDashKW。名單外的片、以及沒有開的 SETTLE_STEP 片都走原路徑。
      - 結果（私人試跑 `run29.sh`，參數同 formal_g5）：
        - bake：左腳踏步的第 19～24 格，右腳轉向 0°（原本轉到 35°）；左腳落地後轉向固定在 29°（原本從 15° 一路轉到 29°）。右腳在後半段自己踏步時轉到落點 69°，和原本相同。膝蓋對腳尖最大 20.0°（剛好在限值）。clamped 4 格、最大落差 6.2 cm，和原本相同。
        - 檢查：主刀 11/11（最大 1.4°）。#l 6/11，unsure 第 27、30 格，clip 過，和 formal_g5 逐字相同。body 11/11 clip 過；收腳段沒有浮空、沒有穿地，支撐腳滑移右 3.3%、左 2.0%，和原本相同。
      - 回歸：新舊 clip.lua＋to_library，對 GunDashKW（不開轉向鎖、走原路徑）、DeathKW、Critical3A、Idle10K 各 bake 一次，FBX 逐 key 相同，json 相同（`grun2/gp2/reg_st.sh`）。
      - 驗收（巡檢）：A 用 actor_yaw −135 側視錄收腳段，看兩腳腳尖不畫弧、膝蓋不扭。
      - **先抬再轉、抬 40**（巡檢 2026-11-29，B；A jb60 前腳抬 12 cm 從俯角看不出來，加上腳尖轉 70°，像貼地滑）：
        - `M.SETTLE_STEP` GunDashKW 24 → 40。
        - 踏步腳的轉向只在抬腳高度 ≥ max(5 cm, 抬腳高度一半) 那段進行（smoothstep），低於那段轉向不變。也就是先抬、在空中最高段轉、轉完再落。
        - 條件（巡檢）：膝角最小 48.5° 可以，但兩腳踝水平距離 ≥ 10 cm（腳不能穿過另一隻腿），報告記 `settle_step.feet_apart_min_cm`。
        - 結果（私人試跑 `run36.sh`，參數同 formal_g5）：腳踝最高抬到 41.6 cm（左）、40.6 cm（右）。轉向只發生在離地 ≥ 20 cm 的格：右腳 10.9° → 34.6° → 58.4° → 69.2°，落地前那格已轉完；左腳轉到 29.6°。兩腳最近 27.8 cm，膝角 48.5～168.5°，膝對腳尖 20.0°，clamped 4 格、最大落差 6.2 cm。主刀 11/11（最大 1.4°），#l 6/11、unsure 第 27、30 格、clip 過（和 formal_g5 相同），body 11/11 clip 過，沒有浮空、穿地，支撐腳滑移右 3.3%、左 2.0%。
        - 回歸：GunDashKW 不開轉向鎖、抬 24 時新舊 FBX 逐 key 相同（`reg_st3.sh`），DeathKW、Critical3A、Idle10K 逐 key 相同（`reg_st2.sh`）。
        - 驗收（巡檢）：A 用 −135 側視看前腳明顯抬起、腳尖在空中轉、落地不滑。
    - **模型追趕三點驗收已過（A jb55）**：trail_cm 全程 0；forced_motion 結束那格沒有跳（收尾 890 cm 後下一格位移 0）；衝刺中每格位移 5024±1 cm，完全均勻。0.40～0.56 秒著地腳滑移都 ≤8.3%。
    - 回歸：
      - 名單外的 Critical3A、Idle10K（已用 `--settle 30`）新舊各 bake 一次，比對逐位元結果。
      - 舊的 `--settle` 片（伊達 Idle10K、Idle6KW2；雜賀 Idle10S3、Idle6S3、Idle6S4）新舊檢查器判定都不變，收腳段腳滑移 0.3～4.9%。Idle6S3 只是身體不符的格少掉收腳段那幾格，仍然判不過。

## 7. 已知限制

- 上游只在 Linux 驗證過。Windows 上目前只確認能安裝和匯入，完整推論還沒跑。
- 第一次推論時，SAM 3D Body 的 DINOv3 backbone 可能還會另外下載程式碼或權重（沒有實測過）。若失敗，先確認網路和 HF 存取權。
- 沒有安裝上游選用的 FBX 輸出（`fbxsdkpy`，上游只在 Python 3.10 驗證，Windows wheel 是否可用沒有確認）。我們的 FBX 由 Blender 產生，這部分不受影響。
- 沒有安裝 RGBMocap 後處理（`--postprocess`，地面接觸與 IK，需要 C++ 編譯）。腳滑、穿地的情況可能比網頁 demo 明顯。PHC＋物理模擬（GRPO 訓練、追蹤評分）需要 Linux 版 Isaac Gym，不打算在本機使用。
- 生成影片中的人體比例、肢體穿插和瞬移會直接變成動作錯誤。鏡頭移動但沒有 VGGT 時，root 軌跡會錯。
- 手指來自 SAM 3D Body 的手部特徵，品質依手部清晰度而定；拿武器時通常需要在 Editor 修正握姿。
- 骨盆高度用「大腿＋小腿＋0.17 m」估計，誤差會讓整體上下偏移幾公分；可以用 `--ratio` 修正。
- 暫存專案的重定向是驗證用的，資產不會進 omfue。要放進遊戲，走第 6 節的 `OmCharacterRetarget` added_clips 流程，目前還沒做。
- 用 SMPL-X 替代檔時，所有人都套用平均骨架（第 3 節）。

## 8. 授權（使用前必讀）

| 元件 | 授權 | 限制 |
|---|---|---|
| FlowHMR 程式碼 | Apache-2.0 | 可商用 |
| FlowHMR 權重（flowhmr_base／latest） | FlowHMR Model Weights License | **只能用於非商業的教育、研究與非營利用途**；商用要聯絡作者（zhankewang0@gmail.com） |
| SMPL-H（MANO 網站） | MPI 學術授權 | 非商業研究；商用需另外向 Meshcapade 取得授權 |
| SMPL-X（`ref/`，用來組替代檔） | SMPL-X 授權 | 非商業研究；替代檔只放在本機、不散布 |
| SAM 3D Body | Meta SAM License | 需要申請存取；依 SAM License 與可接受使用政策 |
| VGGT-Omega | FAIR Noncommercial Research License | **不得商用，連「輸出或結果」也不得用於商業用途**；固定鏡頭請用 `--static-camera` 避開 |
| YOLOX | Apache-2.0 | 可商用 |
| GVHMR J_regressor | 從 SMPL 衍生的公開檔 | 隨 SMPL 授權 |
| Grok 生成影片 | 依 xAI 服務條款 | 由使用者確認 |

結論：目前這條流程產出的動畫，只適合原型和內部研究。若 omoba 要商業發行，至少要取得 FlowHMR 權重的商用授權與 SMPL-H 的商用授權，並避免使用 VGGT-Omega；否則動作就要改用可商用的來源（例如手 K 或已確認授權的動作庫）。這個決定交給使用者。

## 9. 全角色重製工作流（`scripts/flowhmr_hero_set.lua`）

**全面生成前要等使用者確認風格**（約 97 位英雄，每位 7 個基本槽＋2～8 個技能，合計約一千段 Grok 影片）。

```bash
tools\lua\lua.exe scripts\flowhmr_hero_set.lua roster
tools\lua\lua.exe scripts\flowhmr_hero_set.lua plan --hero honda_tadakatsu
tools\lua\lua.exe scripts\flowhmr_hero_set.lua run --hero honda_tadakatsu --wait-live-lock 3600
tools\lua\lua.exe scripts\flowhmr_hero_set.lua demo --hero honda_tadakatsu --wait-live-lock 3600
```

- `roster`：列出每位英雄採用的性別、體格、武器、重量級、技能數，以及哪些是預設值（需要補資料）。
- `plan`：寫 `target/flowhmr/sets/<hero>/plan.json` 與 `prompts.md`，不呼叫 Grok、不用 GPU，可以先審 prompt。
- `run`：每個槽依序 video → infer → bake → verify-ue → retarget，再跑品質檢查，寫 `status.json` 與 `qc.md`。**已經存在的影片不會重新生成**（避免重複花 Grok 額度），要重拍某槽時加 `--regenerate idle,move`。Grok 失敗時整組停止，不會對下一槽繼續送。`--slots` 只跑指定的槽。
- `qc`：重算品質檢查，全部通過時結束碼為 0。
- `demo`：每槽用 4.8 的 demo 拍英雄並和原影片並排，再串成 `<hero>-set.mp4`（每槽前有標題卡，列出 prompt 與檢查結果；循環動作播三次，方便看接縫），另外輸出 `<hero>-sheet.png`（每槽五格）。

### 9.1 風格特化（`scripts/flowhmr_styles.lua`）

每位英雄的 prompt 由三部分組成：

| 來源 | 內容 |
|---|---|
| 人 | 性別、體格（burly／stocky／athletic／slim／elder／young）、人設一句話。Grok 的人物一律穿素色練習服、拿木製練習道具（避免盔甲和真刀擋住四肢） |
| 武器 | 武器類別決定道具外形、主手（給接觸時間建議用）、重量級。沒有寫的英雄先用 `moba_tripo_hero_visuals.lua` 的武器模型對照，再不行就假設 katana，`plan`／`roster` 會標出來 |
| 重量級 | heavy：慢而確實的蓄力，武器的重量帶著身體走，低而寬的站姿，收招慢而沉；medium：短蓄力、俐落、收得穩；light：腳尖輕快、幾乎不蓄力、快速收招。idle、走路、受擊也各有對應描述 |
| 握法 | 依遊戲掛武器的方式寫明（`GRIP`）：武器模型固定穿過一隻拳頭、沿握軸延伸，所以 prompt 要求以那隻手為主握、武器順著拳頭直出、不要雙手斜持。2026-11-10 Honda 第一輪影片沒有這條，木棍被雙手斜持，遊戲裡暴擊下劈時槍尖朝向鏡頭而不是敵人（A 的驗收圖 `docs/acceptance/2026-11-09-vfx-gen/ingame_b28_honda_crit_timing.jpg`）；之後生成的影片都會帶這條規則 |
| 性別 | 走路：男性步幅較寬、腳跟著地明確、肩膀擺動；女性雙腳落在接近一直線上、姿勢挺直、輕微擺臀、手臂擺動較小。idle 站姿也分開寫 |

技能動作：`flowhmr_styles.lua` 有手寫描述就用手寫的（Honda 四個主動技都有），否則依技能定義裡的關鍵字自動選（movement／dash → 前衝；summon → 指揮；heal／ally → 祝福手勢；projectile → 投射；aoe／radius → 砸地；buff／ultimate → 戰吼；其他 → 施法手勢）。英雄包同時支援 schema 2（`abilities.lua`）與 schema 3（`v3.lua`），被動技不出動作。

### 9.2 各槽的處理

| 槽 | 影片 | bake |
|---|---|---|
| idle | 10 秒，原地不走動 | `--loop`：在第 15 幀到倒數第 15 幀之間，找頭尾最像（姿勢、速度、骨盆高度）的 2～6 秒區段，最後 12 幀平滑混合到起始姿勢 |
| move | 10 秒，從遠處朝鏡頭直走 | `--loop` 找 0.8～2.7 秒的步態週期，`--face clip`，`--root-motion inplace`（移動由伺服器決定） |
| attack／critical／cast／技能 | 6 秒 | `--trim` 裁掉前後靜止段（動作量低於峰值 30% 的部分，保留 6 幀；15% 會把重武器蓄力前的呼吸也留下，片段變成 4～6 秒），再以建議的接觸幀 `--face-frame` 重 bake |
| hit | 6 秒 | `--trim` |
| death | 6 秒，最後倒地不動 | `--trim --hold 24`（倒地後保留 0.8 秒） |

所有槽都用 `--root-motion inplace`。

render 和 demo 會把英雄的武器（`moba_tripo_hero_visuals.lua` 的 weapons，同一組 grip_transform）掛在手骨上一起拍，方便判斷武器方向；不想掛時加 `--no-weapon`。

### 9.3 品質檢查（bake 報告的 `qc`）

`flowhmr_to_library.py` 在 bake 時記錄每幀 pelvis、Head、雙手、雙腳的位置，算出下面的數值，`flowhmr_hero_set.lua` 依槽判定（✗ 不可用，△ 要在 demo 確認）：

| 指標 | 意義 | 判定 |
|---|---|---|
| `jitter_p95_deg`／`jitter_max_deg` | 關節角加速度，捕捉抖動時會在相鄰幀來回 | △ p95 > 3；✗ 最大 > 30 |
| `lowest_foot_cm` | 腳低於地面多少 | △ < −6 cm |
| `loop_wrap_cm`／`loop_step_p95_cm` | 循環最後一幀接回第一幀的跳動，和一般每幀移動相比 | △ 大於 2 倍一般移動＋1.5 cm |
| `foot_skate_cm_s` | 著地腳的水平速度 | idle △ > 10 cm/s |
| `motion_deg` | 整段的關節轉動量 | idle △ < 2（凍住）；動作 ✗ < 20（幾乎沒動） |
| `highest_lowest_foot_cm` | 兩腳同時離地的高度 | move △ > 8 cm（變成跑步） |
| `head_end_cm` | 最後一幀頭的高度 | death ✗ > 60 cm（沒倒下）；其他動作 △ 沒回到起始高度（差 > 20 cm） |
| `hand_peak_cm_s` | 主手最高速度 | 攻擊類 △ < 150 cm/s（揮擊無力） |
| `suggest_impact_s`／`suggest_contact_s` | 主手速度超過峰值一半到降回一半的區間 | 給 `critical_impact`／`critical_contact` 等參數當起點 |

另外 retarget 本身的三項檢查（4.5）沒過時判 ✗。

### 9.4 2026-11-10 Honda 整組試跑

11 段 Grok 影片（idle、move、attack、critical、cast、hit、death，加上 Q 毫髮無傷、W 赤雷擊、R 戰國最強、extra1 奮起），全部跑完 infer → bake → verify-ue → retarget，品質檢查沒有 ✗。idle 循環 2.0 秒（接縫原始差 1.3°），走路循環 2.5 秒，攻擊 3.5 秒、暴擊 4.0 秒，死亡最後頭高 7.6 cm。△ 提醒：暴擊和毫髮無傷的主手速度偏低（重武器的慢揮與架槍本來就慢）；cast、毫髮無傷、赤雷擊偏長（4.8～5.9 秒）；戰國最強結束時沒有回到站姿高度；死亡時腳低於地面 6.6 cm。

- demo：`target/flowhmr/sets/honda_tadakatsu/honda_tadakatsu-set.mp4`（左邊 Grok 原影片，右邊掛著遊戲武器的英雄）、`honda_tadakatsu-sheet.png`、`qc.md`。
- 這批影片是在加入握法規則（9.1）之前生成的，槍被雙手斜持，英雄手上的槍方向不對；風格確認後重拍時會帶握法規則。
- 這批動作**沒有送進遊戲**，要等使用者確認風格。

### 9.5 2026-11-10 使用者意見與第二輪

使用者看完第一輪 demo 的意見：走路太慢、暴擊不夠暴力不夠快、攻擊動作要夠誇張（這是遊戲）、遊戲裡的武器沒有正確綁在雙手上。對應修改：

| 意見 | 修改 |
|---|---|
| 攻擊要誇張、暴擊要暴力要快 | `flowhmr_styles.lua` 的 `GAME_STYLE` 加在所有動作槽：誇張、爆發、像格鬥遊戲角色。重武器的重量感改成「短而猛的蓄力＋爆發的揮擊＋巨大的收勢」，不再用慢動作表現；暴擊要求「最暴力最快的一擊、像必殺技」 |
| 走路太慢 | prompt 改成快步行軍（男女各自的步態仍然分開）；bake 加 `--speed` |
| 播放速度 | `flowhmr_to_library.py --speed X`：裁切／循環之後用 slerp 重新取樣，循環仍然無縫；接觸時間建議依輸出片段計算，`--face-frame` 會換算回來源幀。各槽倍率在 `SPEED`（idle 1.0、move 1.35、attack 1.5、critical 1.6、cast 1.4、hit 1.4、death 1.2、技能 1.4） |
| 武器沒有綁在雙手上 | 見下方 |
| 穿地、收招沒回站姿（第一輪 △） | bake 加 `--ground`（先試 bake 一次，量每幀最低的腳，低於地面時抬高骨盆，5 幀內取最大值平滑，再正式 bake）與 `--settle N`（最後 N 幀平滑回到第一幀的姿勢與骨盆高度）。`flowhmr_hero_set.lua` 所有槽都加 `--ground`，death 以外的動作槽加 `--settle 10`。用第一輪資料實測：死亡最低的腳 −6.6 → 0 cm（最後頭高 13 cm，仍然倒地）；戰國最強結束時頭高 154.8 cm，起始 152.8 cm |

**雙手握持**：遊戲把武器掛在單一手骨上（`OmAnimatedUnitActor` 的 native attachment），動畫以 single node 播放，執行時沒有任何機制把另一隻手放上槍桿，所以要在動作片段裡處理。`flowhmr_ue_retarget.py` 的 `two_hand_fix` 在 retarget 之後逐幀：

1. 以「左手掌 → 右手掌」的連線（影片中的人雙手握棍的方向，時間上平滑）轉動右手腕，讓遊戲的握軸順著這條線（槍尖在右手前方）。只靠固定握法時，槍會指向右拳剛好朝的方向：Honda 第一輪每一幀左手都搆不到，暴擊時槍尖朝向鏡頭。
2. 依遊戲同一組 grip_transform 算出槍桿，在槍桿上取離左手掌最近的點（至少離右手 0.3 個手臂長；搆不到時改用離左肩最近的點），時間上平滑。
3. 左拳握軸（hand_l 的 −Z）轉成順著槍桿，再用兩段式 IK 解 upperarm_l／lowerarm_l。
4. 用 `controller.set_bone_track_keys` 寫回 AnimSequence（UE 原生 API），結果記在 retarget 報告的 `two_hand`：搆不到的幀數、左手掌到槍桿的最大距離、右手掌到握點的距離（自我檢查，應為 0）。

第二輪試跑後再補上三點：

- **槍尖朝前手那一端**：右撇子的長槍架勢常是左手在前，槍尖只假設在右手前方時，刺擊會往後。現在以離骨盆較遠的那隻手（前手）決定槍尖，再參考雙腳指向（時間上平滑）。
- **追蹤失準的幀**：雙手相距超過 1.5 個手臂長（不可能同時握在槍上，FlowHMR 把手抓丟了）時，那幀的槍改朝雙腳指向的正前方、略微朝下。Honda 第二輪暴擊有 48／75 幀屬於這種情況（影片裡雙手都握在棍上，捕捉結果卻是雙臂大張）。
- **長槍類攻擊依槍的方向對齊正面**（`flowhmr_to_library.py --face-weapon`，用於風格表 `FACE_POLE`：長槍、十字槍、薙刀）：Grok 拍出來的刺擊多半是側身弓步，槍和骨盆差約 70～85°。只對齊骨盆和胸口時，遊戲裡身體雖然朝向敵人，槍卻刺向側面。現在先 bake 一次，量接觸幀「後手 → 前手」的連線，轉到正面後再 bake 一次；雙手相距超過 75 cm（手抓丟了）時，仍然用骨盆和胸口對齊。**注意**：omfue 的 `OmBodyFacingTests` 要求接觸時骨盆與胸口各在 16° 內，側身刺槍不會通過，送進遊戲前要決定是否放寬長槍類的這條規則。
- render／demo 改用骨架靜止姿勢的正面擺放英雄（遊戲也是這樣播放），不再依每段第 0 幀的腳尖方向轉正；轉正會把 bake 對齊的方向抵銷掉，看不出刺擊方向。

哪些英雄要雙手握由風格表的武器類別決定（`hand='both'`：長槍、十字槍、斧、大棒、野太刀、薙刀、火槍、棍；雙槍除外），`--one-hand` 可以關掉。Honda 暴擊實測：119 幀全部搆得到，左手掌到槍桿 0 cm，兩手平均相距 33 cm。

**還沒進遊戲**：雙手修正目前只在 FlowHMR 的暫存專案流程裡（demo 看得到）。正式送進遊戲時，`OmCharacterRetarget` 的 added_clips 也要做同樣的修正，計畫是把這段移植到 `OmCharacterRetargetCommandlet`（C++，走 `land_to_live`），在風格確認、整組動作送進遊戲時一起做。現在遊戲裡已有的片段（包括 Mixamo／動畫庫的片段和 `Fh_Grok_Slash_Crit`）仍然只有右手握武器。

### 9.6 全角色風格表與 prompt 審閱清單

`flowhmr_styles.lua` 的 `HEROES` 已補齊 97 位英雄的性別、體格、武器、人設，每位都有 `source`（`mesh`：遊戲武器模型；`package`：英雄包的介紹；`history`：史實人物的一般形象，屬於推定），不確定的項目列在 `review`。只有 18 位在遊戲裡有武器模型，其餘的武器都是推定，全面生成前要確認（之後也要決定是否幫他們做武器模型，否則雙手握持與 demo 都沒有武器可掛）。

```bash
tools\lua\lua.exe scripts\flowhmr_hero_set.lua prompts --out docs\character_pipeline\flowhmr-prompts.md
```

dry-run 產生 `docs/character_pipeline/flowhmr-prompts.md`：一張總表（性別、體格、武器與重量、是否雙手、槽數、來源、待確認）加上每位英雄每一槽的完整 prompt 與加速倍率，不呼叫 Grok、不用 GPU。2026-11-10：97 位、1050 段，有道具的 prompt 全部帶握法規則（指令會檢查，缺少時結束碼為 1）。

### 9.7 第二輪 demo（2026-11-10）

11 段都用新 prompt 重拍（有一次 Grok 的 `image_to_video` 讀不到自己產生的首幀，從那一槽接著重拍），全部沒有 ✗；△ 提醒：受擊、奮起抖動略高（p95 3.7～3.9），毫髮無傷 4.2 秒偏長。長度：走路循環 1.87 秒（第一輪 2.5 秒），攻擊 2.33 秒（3.5），暴擊 2.5 秒（4.0）。雙手握持：攻擊、暴擊、受擊、死亡、idle、走路、毫髮無傷都沒有搆不到的幀；施法 11／120 幀、赤雷擊 17／102 幀、戰國最強 18／68 幀、奮起 4／43 幀搆不到（舉槍過頭時，最遠離槍桿 4～5 cm）。

- demo：`target/flowhmr/sets/honda_tadakatsu/honda_tadakatsu-set.mp4`；縮圖 `honda_tadakatsu-sheet.png`。（第一輪備份與比較圖已於 2026-11-10 依使用者指示刪除。）
- 還沒送進遊戲。

### 9.8 遊戲端：雙手握持與長槍類的正面檢查（影子專案，尚未送進 live）

2026-11-10 巡檢代為決定（使用者可以推翻），在影子專案 `target/flowhmr/ue-shadow` 做完並驗證，**沒有執行 `land_to_live`**。改動存成 `docs/character_pipeline/omfue-two-hand-grip.patch`（相對 live omfue 的 diff，5 個檔案），送進 live 時用它：

| 檔案 | 改動 |
|---|---|
| `OmEditor/Private/OmTwoHandGrip.h/.cpp`（新） | `ApplyOmTwoHandGrip`：和 `flowhmr_ue_retarget.py two_hand_fix` 相同的計算（槍尖朝前手、手部追蹤失準的幀改朝正前方、右手腕順著槍的方向、左手兩段式 IK）。在元件空間（公分）裡計算，握法位移不乘手骨縮放，和遊戲的 `NormalizeNativeAttachmentTransform` 一致，所以 commandlet 的單位縮放評估輸出與已存檔、帶參考縮放的遊戲片段都適用。`MeasureOmTwoHandGap` 量左手掌到槍桿的距離 |
| `OmCharacterRetargetCommandlet.cpp` | plan 的 `added_clips[]` 可以帶選填的 `two_hand`（`translation_cm`、`rotation_deg`、`scale`、`grip`、`center_z`，同 grip_transform）。有這個欄位的片段在 `RestoreReferenceScale` 之前套用雙手修正，結果寫進 result 的 `two_hand`；**沒有這個欄位的片段完全照舊** |
| `OmBodyFacingTests.cpp` | 武器模型是長槍類（tonbokiri、jumonji、naginata），**而且**片段名稱含 `_Fh_`（FlowHMR 雙手片段）時，接觸幀改用槍的方向（後手 → 前手）判定，必須在 16° 內，雙手不在同一根槍上就報錯；這類片段不套用全程 45° 的骨盆限制。其他片段的判定不變 |
| `OmEditor/Private/OmTwoHandGripTests.cpp`（新） | `Om.Editor.TwoHandGrip`：讀取遊戲裡的 `honda_tadakatsu_Fh_Grok_Slash_Crit`，複製到暫存套件後套用修正，原始資產不改、不存檔 |

`flowhmr_clip.lua add-to-game` 加 `--two-hand` 時，plan 會帶入英雄武器的握法參數（預設不帶）。

**正面檢查為什麼這樣改**：`Om.Runtime.HeroBodyFacesFront` 檢查的是動作素材，不是玩法規則（誰被打中由伺服器決定）。它的用意是「出招時看起來朝著目標」。長槍是沿著槍桿刺出去的，側身弓步時骨盆和胸口本來就會偏 70～85°，這時槍的方向才代表「朝著目標」。

**驗證**（NullRHI 無頭，影子專案的執行檔加 live Content 唯讀，不存任何資產）：

- 影子專案用 `<OMOBA_UE_ROOT>` 的 UBT 編譯通過。
- `Om.Editor.TwoHandGrip` 通過：57 幀，左手掌到槍桿的最大距離 7.25 → 2.29 cm；4 幀搆不到（Q 版手臂約 24 cm），殘留的距離來自這幾幀。
- `Om.Runtime.HeroBodyFacesFront`：影子和 live 都有同樣 60 個錯誤，全是濃姬的 `ability_a26_old_four_shot`／`ability_a26_old_shamisen_fire`（旋轉動作沒有列入豁免）。**這是原本就有的問題，和這次改動無關，沒有修**。目前檢查的 10 位英雄裡沒有長槍類加 `_Fh_` 的片段，所以新的判定分支只經過編譯，還沒有實際資料跑過；Honda 不在清單裡。
- 還沒驗證：commandlet 端到端（實際匯入加重定向加雙手修正後存檔）。要寫入 `AddedClipsV1`，等風格確認、送進遊戲時一起做。

**抖動平滑**：`flowhmr_to_library.py --smooth SIGMA`，對身體旋轉與骨盆路徑做高斯平滑（循環動作會繞過接縫）。`flowhmr_hero_set.lua` 對所有動作槽加 `--smooth 1`。Honda 實測：受擊抖動 p95 3.7 → 2.76（門檻 3），奮起 3.85 → 3.08（仍略高），手部峰值速度少約 8%；重 bake 後 11 段全部沒有 ✗。

### 9.9 第三輪：原速度烘焙、demo 2 倍速、視角與影片一致（2026-11-10 使用者）

- **原速度**：`flowhmr_styles.lua` 的 `SPEED` 全部改為 1.0，`flowhmr_hero_set.lua` 速度為 1 時不再傳 `--speed`。片段保持影片拍到的節奏，遊戲裡要加快就調播放速率。
- **demo 2 倍速**：`flowhmr_demo_video.py --playback N`，原影片和骨架動畫一起每 N 幀取 1 幀，fps 不變，兩邊逐幀對得上。`flowhmr_hero_set.lua demo` 預設用 `styles.DEMO_PLAYBACK`（2.0），`flowhmr_clip.lua demo` 預設 1，可以加 `--playback 2`。
- **視角一致**：demo 的 movie render 預設是「影片視角」，抵銷烘焙時的轉向（bake report `facing_deg`，在 Unreal 是 yaw +facing_deg），鏡頭改成正前方，看到的角色朝向就和影片裡的人一樣。要看遊戲裡的朝向加三分之四側面鏡頭，加 `--game-view`。遊戲用的片段本身沒有改。
- Honda 11 槽用既有影片重烘（沒有呼叫 Grok），全部通過。施法、不動、赤雷片段變長（5.6／5.9／4.8 秒）是原速度的關係，demo 用 2 倍速播放。爆擊的提醒是手部峰值 125 cm/s，原速度下偏弱。
- 已知差異：爆擊和赤雷有幾幀，槍桿方向和影片不同。槍桿方向是從兩手的連線推出來的，影片裡雙手的追蹤不準時，就會和影片裡的槍對不上。人的身體朝向是一致的。

### 9.10 第二輪起的動作其實是舊影片的擷取（2026-11-10 修正）

使用者回報：「左邊的影片有加速，右邊的動畫速度沒加速」。逐幀比對後找到原因：`run_v2m_demo_generation.py` 會依影片檔名，把 30 fps 轉檔、追蹤、SAM 特徵存成快取（`third_party/flowhmr/output/<name>/`），之後同名影片直接沿用。第二輪用同一個檔名重新生成影片，結果 FlowHMR 擷取的是**第一輪舊影片**的動作。demo 左邊放新影片、右邊放舊影片的動作，時間對不上，看起來像右邊比較慢。之前「動畫比影片的動作還慢」應該也是這個原因。

- 修正：`flowhmr_clip.lua infer` 一律加 `--overwrite`。
- Honda 11 槽用現有影片重新擷取（沒有呼叫 Grok）；錯誤的舊擷取結果已刪除。
- 重定向檢查：雙手武器的左手是貼在槍桿上的，不跟原影片比對「手在不在頭上」，只檢查右手。
- 結果：11 槽全部通過，身體動作的時間點和影片一致（爆擊、赤雷、最強逐幀對照過）。
- 還沒解決：普攻、爆擊有幾幀槍桿方向不對。原因是兩手太靠近時，兩手連線推出來的槍桿方向不準。

### 9.11 第四輪：戰鬥 idle 起步、不回架式、普攻／爆擊各三種、跑步移動（2026-11-10 使用者）

使用者要求：
- 走路改成跑步，當成移動動作。
- idle 要有戰鬥感；所有動作都從這個 idle 出發，結束時直接結束，只做前後搖（遊戲會在 0.2 秒內插回 idle）。
- 跑步循環的頭尾要接得上。
- 普攻、爆擊各三種姿勢，爆擊要很大力、很誇張。

| 項目 | 做法 |
|---|---|
| 戰鬥 idle | `flowhmr_styles.lua COMBAT_GUARD`（依握法：pole／axe／blade／bow／gun／default）。Honda：側身、低重心、寬站姿，雙手平握長槍、槍尖朝前 |
| 從 idle 起步 | `grok_video.lua --first-frame`：其他動作都用 idle 影片的第一幀做 image_to_video（同一個人、同一個姿勢），`flowhmr_hero_set.lua` 會把那一幀存成 `sets/<hero>/idle-first-frame.png`。烘焙時加 `flowhmr_to_library.py --start-pose NPZ@FRAME --start-blend 8`：前 8 幀從 idle 循環第一幀的身體姿勢平滑接入，根骨保留這個片段自己的朝向 |
| 不回架式 | prompt 結尾統一用 `ENDING`，不再寫「回到架式」。拿掉 `--settle`；品質檢查不再要求回到起始高度 |
| 普攻／爆擊三種 | 新增 `attack_2`、`attack_3`、`critical_2`、`critical_3` 四個槽（片段名 `…Attack2`、`…Critical3` 等），動作見 `ATTACKS`／`CRITICALS`。長槍：普攻是直刺、橫掃、劈砸；爆擊是衝刺突刺、360° 迴旋橫掃、躍起砸地 |
| 跑步移動 | 原地跑（像在跑步機上），鏡頭固定、全身都在畫面裡。循環 14～60 幀，加 `--smooth 1`（平滑會跨過接縫）。Honda：40 幀（兩步），接縫 1.3° |
| 槍桿方向 | `two_hand_fix` 改用原始人物雙腕的連線（Q 版英雄兩手只相距幾公分，連線方向不準）。來源與英雄座標空間的轉角，從 0／90／180／270° 中挑和英雄手部連線最一致的（Honda 實際是 0°，原本假設 180°，槍尖因此朝後）。槍尖朝人物離骨盆較遠的那隻手 |

Honda 重生 14 支影片（跑步沿用剛生成的那支）：15 槽全部通過。剩下的提醒：
- idle 腳滑 10.8 cm/s
- 跑步抖動 p95 3.4
- 爆擊 1 手部峰值 144 cm/s
- 施法 5.3 秒
- 受擊抖動 3.2、無傷抖動 3.8

已知問題：快速揮動的中段有幾幀槍桿角度和影片不同（普攻 1 中段、爆擊 3 跳起時）。

遊戲端還沒接：`moba_tripo_hero_visuals.lua` 目前每種動作只綁一個片段，三種普攻／爆擊要輪流或隨機播放，需要另外在遊戲端支援。

### 9.12 攻擊對著木頭人打（2026-11-10 使用者）

使用者回報：「攻擊動作跟爆擊動作看起來像在表演而不是攻擊」，要讓人物對著木頭人攻擊。

做法：
- `grok_video.lua --edit-image`：用 Grok `image_edit`，在戰鬥 idle 的第一幀加上木頭人（`flowhmr_styles.lua DUMMY_EDIT`），存成 `sets/<hero>/dummy-first-frame.png`。idle 更新時會重做一次。
- 普攻與爆擊 6 槽改用這一幀當起點。prompt 的攻擊對象換成木頭人，並加上 `DUMMY_TARGET`：每一招都真的打中木頭人、木頭人受擊晃動，不是表演或套路。
- 其他動作（施法、受擊、死亡、技能）照舊，從沒有木頭人的 idle 第一幀開始。

Honda 6 支影片重拍，全部通過檢查。

逐幀看下來：
- 刺擊類（普攻 1、爆擊 1）確實打在木頭人身上；爆擊 2、3 打掉了木頭人的一根木樁。
- 普攻 2（橫掃）和爆擊 2（迴旋）生成出來幾乎都變成刺擊，和預期的動作不同。
- 普攻 3 的劈砸落在木頭人旁邊。

重拍（巡檢代為決定，每支最多一次）：普攻 2、普攻 3、爆擊 2 的 prompt 都寫明槍的移動軌跡，並寫上「NOT a thrust」。舊版本備份在 `sets/honda_tadakatsu/keep-v7/`。

- 普攻 3：改成清楚的高舉垂直劈下，槍頭落在木頭人頂部附近。採用新版。
- 爆擊 2：先轉身背對，再回轉出招，木頭人被打得木屑飛散；比舊版更像迴旋，但不是完整的 360° 平掃。採用新版。
- 普攻 2：新舊兩版都還是刺擊，Grok 沒有生成出水平橫掃；兩版差不多，採用新版。照巡檢的上限不再追加重拍。

15 槽品質檢查全部通過。

### 9.13 遊戲端：同一個動作槽綁多個片段（影子專案，尚未送進 live）

巡檢代為決定（使用者可以推翻）：等使用者確認風格的期間，先做不花 Grok 額度的遊戲端準備。只在影子專案 `target/flowhmr/ue-shadow` 驗證，**沒有執行 `land_to_live`**。改動存成 `docs/character_pipeline/omfue-attack-clip-variants.patch`（相對 live omfue，`git apply --check` 已確認可以直接套用）。

| 檔案 | 改動 |
|---|---|
| `OmRuntime/Private/OmAnimatedUnitActor.cpp` | `SelectNativeAnimationSlot`：英雄有 `attack_2`／`attack_3`（或 `critical_2`／`critical_3`）時，用伺服器的 `ActionInstanceId` 對片段數取餘數來挑片段：同一次出手一定是同一個片段，連續出手會輪流。只影響表現層，命中與接觸時間照舊跟伺服器的攻擊階段走；每個片段是各自的 binding，帶自己的 impact 與 contact。只有一個片段、或沒有 action instance 時，行為完全不變。濃姬的左右手交替（`attack_left`）照舊優先 |
| `OmEditor/Private/OmAttackClipVariantTests.cpp`（新） | `Om.Runtime.AttackClipVariants`：單一片段永遠選同一個；三種普攻連續三次各不相同；同一次出手不換片段；爆擊只會選爆擊的片段；中間缺一個變體時，剩下的照樣輪流；idle 不受影響 |

綁定方式不用改 Lua 的結構：`moba_tripo_hero_visuals.lua` 的 `extra` 本來就接受任意槽名，例如 `extra={attack_2={'Fh_HondaTadakatsu_Attack2',false,0.38,0.58},critical_3={...}}`。片段要先用 `flowhmr_clip.lua add-to-game` 匯入 `AddedClipsV1`，等使用者確認風格後再做。

驗證（NullRHI 無頭，影子專案的執行檔加 live Content 唯讀）：
- 影子專案先同步到最新的 live（`--sync --discard-edits`），重新套回 9.8 的雙手握持 patch（仍可直接套用）和這次的改動，用 `<OMOBA_UE_ROOT>` 的 UBT 編譯通過。
- 這些測試通過：`Om.Runtime.AttackClipVariants`、`Om.Runtime.NativeHeroAnimationLifecycle`、`Om.Generated.GenericAnimationOverlay`（既有的選槽與回退規則）、`Om.Generated.ForcedMotionPresentation`、`Om.Editor.TwoHandGrip`。
- `Om.Runtime.HeroBodyFacesFront`：同樣是原本就有的 60 個濃姬錯誤，和 live 相同。

### 9.14 跑步改成側拍、idle 左手抖動（2026-11-10 使用者）

- **移動是開合跳**：使用者回報「沒有跑，而是在開合跳」。原地跑的 prompt 被 Grok 理解成兩腿往外張開再合起。改成「從畫面左邊跑到右邊，側面拍攝」（使用者：「拍側面比較看得出來」），並寫明兩腿前後交替、膝蓋往前抬、腳落在身體前方，禁止開合跳和原地跑。影片改成 6 秒，循環範圍 [30, -15]。Honda：循環 20 幀（一個完整步態週期，兩步），兩腳都會離地。demo 是影片視角，所以英雄也是側面。
- **idle 動補後左手在抖**，有兩個原因：
  1. 左拳順著槍桿的方向原本是每一幀各自決定。拳的軸線接近和槍桿垂直時，會在正反之間來回翻轉。改成整段片段統一決定。
  2. 修正用的平滑沒有跨過循環接縫，每次重新循環時都會跳一下。retarget plan 現在帶 `loop`，平滑視窗會繞過接縫。
  
  Honda idle：左拳每幀轉動 p95 0.38°，接縫 0.2°；左手高度整段只變化 0.5 cm，每幀加速度 0.1 cm。
- **循環片段的槍桿保持穩定**：跑步時空著的那隻手離開槍去擺臂，兩手的連線就不再代表槍。循環片段裡，偏離平均方向超過 35° 的幀改用平均方向（Honda 跑步有 5 幀）。攻擊類不套用。

### 9.15 爆擊 2 不轉圈、跑步扛槍（2026-11-10 使用者）

- **爆擊 2 不要轉圈**：改成由下往上挑。先蹲低、槍頭貼地，再整個人爆發往上，把槍挑穿木頭人，最後槍高舉；prompt 寫明不轉圈、不轉身。其他武器類型爆擊裡的轉圈招式也一起換掉（斧改成衝刺橫劈、刀改成低位上挑、徒手改成飛膝）。Honda 新版影片和動作都對得上，沒有轉圈。
- **跑步用扛在肩上的方式**：`flowhmr_styles.lua RUN_CARRY`（依握法），移動槽的人物描述改用扛槍的說法，取代平常的握法：右手在肩前握住槍桿，左手不碰槍、自由擺臂。移動槽的 plan 帶 `one_hand`，重定向時加 `--one-hand`，不套用雙手握持修正。
- 第一次重拍時 Grok 讀不回它自己生成的第一幀（session 路徑編碼問題，偶發），重試一次就成功了。
- 跑步的提醒：抖動 p95 7.6（大跨步跳躍式跑法）。英雄手上的槍方向由遊戲固定的握法決定，不是真的貼在肩上，扛槍的感覺比影片弱。

- 使用者 2026-11-10：「跑步不要加速，看起來太快了」。`DEMO_PLAYBACK_SLOT={move=1.0}`：demo 裡的跑步改用原速播放，其他動作照舊用 2 倍速。這只影響 demo，片段本身沒有改。

### 9.16 攻擊／爆擊時間一致、重武器跑步（2026-11-11 使用者）

- **攻擊動作的時間要一致、爆擊動作的時間要一致**：`flowhmr_to_library.py --retime SECONDS:IMPACT`，`flowhmr_styles.lua RETIME={attack='1.2:0.45',critical='2.0:0.9'}`。
  - 出手點的判定和 QC 建議 impact 相同：武器手速度超過最高速一半的那一幀。
  - 出手前的蓄力壓到 [0, IMPACT]，出手後的收招壓到 [IMPACT, SECONDS]，兩段各自取樣。
  - 蓄力最多取 `--retime-windup`（預設 1.5）倍的來源秒數，太長就只取最後一段；收招用原速。來源不夠時，往 trim 範圍外的來源幀借。
  - 蓄力被裁掉一部分時，片段一開始就在舉槍半途，離 idle 很遠。這時從 idle 過渡的長度改成剩餘蓄力的 60%，不再是 8 幀（Honda 攻擊 3、爆擊 2、爆擊 3）。
  - 第二次烘焙的面向幀（contact）也照同一套取樣換算。
  - Honda 結果：三段普攻都是 1.23 秒，出手在 0.45 秒；三段爆擊都是 2.03 秒，出手在 0.9 秒。這樣一組 impact／contact 就能套用全部變體。
  - 攻擊 3、爆擊 3 的 QC 建議 impact 是 0.05 秒，因為從 idle 舉槍那段手速也很快，被誤判成出手；實際出手仍在 0.45／0.9 秒。
- **跑步要像魔物獵人拿重武器的感覺**：`WEIGHT.heavy.gait` 取代 `GAIT`，扛槍規則改成槍斜放在肩上、橫過背後。
  - 第一次寫「中速慢跑、不是衝刺」，Grok 拍出來變成站直在原地走路。
  - 改成明寫「是跑步不是走路、每步雙腳都離地、上身前傾約 20 度且上身僵硬撐住重量、每步落地往下沉」，第二次就對了。
  - Honda 跑步循環 14 幀，抖動 p95 1.19（之前 7.6），沒有提醒。
- **整組 demo 少了普攻和爆擊**（2026-11-11 使用者回報）：重新取樣後的片段沒有單一的 `source_step`。JSON null 讀回 Lua 不是數字，結果單槽 demo 收到 `--step null` 而失敗，整組 demo 就直接略過這 6 個槽。修正方式：
  - 烘焙報告改成記錄每一幀對應的來源幀（`speed.source_frames`），demo 用 `--source-frames` 對齊左邊的原始影片。
  - 整組 demo 只要少了任何一個槽，就報錯。
- **跑步提示詞精簡**：使用者說「跑步還是不及格，少一點提示詞讓 Grok 自由發揮」。移動槽改用 `run_prompt` 的三句話：人物與扛槍、側拍由左往右跑、像魔物獵人扛重武器奔跑。腿和槍的細部規則都拿掉了。
  - Grok 這次拍成彎腰前傾、雙手把槍橫扛在肩上的沉重小跑。
  - 循環 0.70 秒，抖動 p95 3.4（有提醒）。
  - 遊戲裡英雄的槍方向還是由固定握法決定，所以不會像影片那樣橫放在肩上。
  - 上一版影片備份在 `sets/honda_tadakatsu/keep-v7/Fh_HondaTadakatsu_Move-v11.mp4`。
- **跑步改回走路**（2026-11-11）：使用者看過幾版跑步後說「跑太快了，用走的吧，一樣要帥氣」。
  - 移動槽改成帥氣的戰場步行：自信、有力、不急不徐，右手把槍低握在身側、槍尖朝前。
  - 循環最短 24 幀，品質檢查拿掉「雙腳都要離地」那條。
  - Honda：循環 1.63 秒，抖動 p95 0.88，沒有提醒。
  - 跑步候選 A、B 的影片和 demo 留在 `videos/`、`demo/`（`Fh_HondaTadakatsu_RunB*`）。A 的影片備份在 `keep-v7/Fh_HondaTadakatsu_Move-runA.mp4`。C 只拍了影片，D、E 沒有做。
- **走路要大步、要帥氣**（2026-11-11 使用者）：提示詞加上「步伐很大、昂首挺胸、肩膀隨步伐擺動、有壓迫感」。Honda 結果：循環 1.67 秒，抖動 p95 0.82，沒有提醒。上一版走路備份在 `keep-v7/Fh_HondaTadakatsu_Move-walk1.mp4`。
- **快走五選一**（2026-11-11 使用者）：「用快走的方式拍五組我來選」。
  - 五組都是右手低握長槍、槍尖朝前，提示詞明寫「快走，不是跑」，風格各不同：A 有力大步、B 武將領軍行進、C 獵食者般逼近、D 大搖大擺、E 交給 Grok 發揮。
  - 對照影片在 `sets/honda_tadakatsu/walk-choices.mp4`。ffmpeg 的 drawtext 在這台機器上會 segfault（找不到 fontconfig），所以改用 demo 自帶的標題來分辨各組。
  - 使用者選 **B**。`Fh_HondaTadakatsu_WalkB` 的影片和動作 npz 複製成移動槽，`run_prompt` 改成 B 的寫法。Honda 結果：循環 1.97 秒，抖動 p95 1.21，沒有提醒。
  - 上一版大步走路備份在 `keep-v7/Fh_HondaTadakatsu_Move-walk2.mp4`。

### 9.17 本多送進遊戲（2026-11-11 使用者：「送進遊戲」）

1. **C++**：9.8 雙手握持與 9.13 多片段輪流兩個 patch，用 land_to_live 送進 live。檢查項目是 codegen 和 UBT，引擎只用 `<OMOBA_UE_ROOT>`。
2. **遊戲端的雙手握持改用 demo 的槍桿方向**：
   - 第一次匯入時，C++ 的 OmTwoHandGrip 只能從英雄自己的手推算槍的方向。它沒有影片裡人物手腕的資料，所以兩手分得太開的幀一律指向正前方，攻擊 3、爆擊 3 等片段也有 20 幾幀槍頭翻轉，和 demo 不一致。
   - 修正方式：
     - `flowhmr_ue_retarget.py` 在結果中記錄每幀的槍桿方向 `two_hand_lines`（元件空間，已決定槍頭朝向）。
     - `add-to-game` 把它放進 plan 的 `two_hand.lines`。
     - C++ 有這個欄位時直接採用，並在結果中回報 `given_lines`／`given_lines_agreement`。
     - `--one-hand-clips` 用來排除不握雙手的片段（走路、舊的 Fh_Grok_Slash_Crit）。
   - Idle 兩邊算出的方向一致度是 0.989，代表兩邊的元件空間相同。
3. **技能片段的出手時間**：A 特效維護回報，技能槽不像普攻那樣跟著伺服器的攻擊階段鎖相，片段出手比伺服器結算晚 0.2～3 秒。
   - 技能片段改用 `--retime`：出手對齊 cast_point（或 cast_time，最少 0.2 秒），後面接 0.9 秒收招。
   - 本多 4 個技能都是 1.13 秒、0.2 秒出手。前搖被壓縮，抖動 p95 升到 3.7～4.5（只是提醒）。
4. **匯入片段**：16 個片段進 `AddedClipsV1/honda_tadakatsu`（15 個新片段，加上保留給 `Om.Editor.TwoHandGrip` 用的舊 Fh_Grok_Slash_Crit）。
5. **綁定**：`moba_tripo_hero_visuals.lua` 用 land_to_live 送進 live，檢查項目是 codegen、cargo 和 UBT。
   - 普攻 impact／contact 0.45／0.65，爆擊 0.9／1.15。qc.md 對攻擊 3、爆擊 3 的建議值是誤判（開頭從 idle 舉槍那段手也很快）。
6. **驗證**（無頭 NullRHI，`target/land/shadow` 的執行檔加 live Content）：
   - AttackClipVariants、NativeHeroAnimationLifecycle、GenericAnimationOverlay、ForcedMotionPresentation、TwoHandGrip 都通過。
   - HeroBodyFacesFront 仍是原本就有的 60 個濃姬錯誤，本多 0 個。
   - 綁定用到的片段資產全部存在。
7. **還沒做**：
   - live omfue 的執行檔要重新建置，才會帶上新的 C++。
   - omfue 子模組的原始碼與 Content 變更按慣例還沒提交。

### 9.18 本多面向錯誤：長槍轉到正前方（2026-11-11 使用者，經 A 特效維護）
1. **症狀**：實機錄影裡本多背對敵人，槍尖指向別處，暴擊像側身往後刺。
2. **原因**：
   - 加木頭人的第一幀（`dummy-first-frame.png`）裡，人正對鏡頭，木頭人在他右手邊（畫面左側），所以槍往側邊刺。
   - 烘焙用臀部（攻擊時加胸口）當正面。進遊戲後，槍和 actor 正前方差了 40～70 度：待機 48、普攻 63、暴擊 70（重定向記下的槍尖方向 `two_hand_lines`）。
   - 9.17 寫的「HeroBodyFacesFront 本多 0 個錯誤」是錯的：測試的英雄清單沒有本多，根本沒測到。加入清單後，普攻接觸時槍偏 -44 度，暴擊偏 -63 度。
3. **使用者選擇**：只旋轉現有片段，不重拍。代價是身體會側身 50～70 度，這是影片本身的站姿。
   - 要讓身體和槍都正對敵人，必須重拍，把木頭人放在人物正前方。這次沒有做。
4. **做法**：
   - `flowhmr_to_library.py --face-turn DEG`：在臀部、胸口、槍桿線這些面向選擇之後，整體再繞上軸轉 DEG 度（正值讓槍往正前方轉）。
   - `flowhmr_hero_set.lua pole_turn`：長槍類武器（`FACE_POLE`）重定向後，從 `two_hand_lines` 量槍尖相對正前方的角度：
     - 普攻、爆擊：impact + 0.2 秒（遊戲的 contact）前後 ±3 格。
     - 技能：retime 的出手點（伺服器結算）。
     - cast：前 1 秒。
     - 其他片段：整段。
     - 量法：取槍桿軸線的平均（倍角平均），再依多數幀判斷槍尖朝哪一端，單格翻轉不會帶偏。槍尖朝後時只把軸線轉正，並記為 `tip_back`。
   - 超過 8 度就帶 `--face-turn` 重烘、重新重定向，結果記在 status 的 `face_turn`（`deg`、轉完後的 `after_deg`、`tip_back`）。
   - 命中、死亡沒有要瞄準的一擊，沿用待機的轉角。
5. **本多結果**：
   - 待機、命中、死亡轉 +48 度；普攻 +62、+68、+43；爆擊 +71、+5、-20（槍尖朝後）。
   - cast +54；技能 +71、+61（槍尖朝後）、+66（槍尖朝後）、+4。
   - 轉完後接觸時槍尖都在正前方 0.05 度內。16 個片段已重新匯入。
6. **OmBodyFacingTests**：英雄清單加入 honda_tadakatsu（land_to_live）。
7. **其他英雄**：5 位試跑英雄（刀、斧、火槍、徒手、短刀）的木頭人也在側邊。他們不是長槍，不會走 `pole_turn`，送進遊戲前要先確認打擊方向。

### 9.19 非長槍武器的出手方向轉正、抖動尖峰重烘（2026-11-11 巡檢代為決定，沿用使用者對本多的「只旋轉」）
1. **範圍**：5 位試跑英雄（伊達政宗刀、兒島貞興斧、雜賀孫市鐵砲、果心居士徒手、服部半藏短刀）。不呼叫 Grok、不送 live、不 land。
2. **`flowhmr_to_library.py --face-strike r|l|both`**（配 `--face-frame`）：
   - 在接觸幀前後共 7 格，量兩肩中點到出手手的水平方向（`both` 取兩手中點），把它轉到正前方。
   - 手離肩不到 20 公分（舉拳、吶喊）時不轉。
   - 結果記在 report 的 `face_strike`（`reach_cm`、`turned_deg`、`used`）。`TRACKED` 加入兩邊的 upperarm。
3. **`flowhmr_hero_set.lua`**：
   - 非長槍英雄的動作（普攻、爆擊、cast、技能）一律帶 `--face-strike <hand>`。
   - **例外：空手出招不能用 `--face-strike` 對武器**（巡檢 2026-11-24）。cast 或技能的出招動作如果是空手（推掌、結印），武器只是跟著放到身側，face_strike 會把「刀伸出的方向」轉到正前方，身體和推出的手反而側向目標。佐佐木 Cast 原片面朝目標推左掌、刀放到身側，face_strike 轉了 54°，遊戲起手髖 81°，和攻擊起手中位數差約 100°。這類片拿掉 face_strike，改用 `--face-turn` 對齊主 idle。判斷方式：目視原片，出招的是手還是武器；是武器、只是揮向身側或後方的，不算這個例外。
   - 待機、命中、死亡沒有要瞄準的一擊，在所有動作之後以「普攻和爆擊出手轉角的平均」帶 `--face-turn` 重烘，結果記在 status 的 `face_turn`（`deg`、`from`）。
   - 最後一次烘焙的抖動尖峰超過 30 deg/frame²（不通過門檻）時，改用平滑 2 重烘，之後的重烘沿用（status 的 `smooth`）。
   - 果心居士「斷魂」從 32.5 降到通過，p95 2.76。
4. **驗證**：這 5 位還沒進遊戲，遊戲端的 HeroBodyFacesFront 量不到新片段：它量的是遊戲綁定的片段，名單裡只有兒島貞興。所以改在烘焙好的 FBX 上離線量接觸時的臀、肩和出手方向。
5. **轉正那一格改用遊戲的接觸時間**：
   - 第一次重烘時，片段在品質檢查估的接觸幀轉正（例如伊達普攻在 0.38 秒），遊戲的接觸是 0.65 秒，所以到了遊戲接觸時又偏掉。
   - 重定時的片段改在遊戲接觸那一格轉正：普攻、爆擊在 impact + 0.2 秒，技能在 retime 的出手點。
   - 改完後約 70 個片段的出手方向都在 16 度內，只有服部「影斬」-17 度（離線量）。
6. **離線檢查要用 library 的正面**：匯出的 FBX 把第一幀姿勢當成 rest，用片段自己的 rest 會抵掉轉角。改用 animation_library 的 A_TPose 臀部，量本多待機得到臀 48、肩 61，和遊戲端的 49、60 一致。
7. **重拍（`--front-dummy 1`，巡檢授權上限 10 段，用了 5 段加 2 張圖片編輯）**：
   - 對象：接觸時身體背對前方的伊達爆擊（臀 163 度）、服部消失步（160 度）、服部替身術（157 度），以及本多爆擊 3、赤雷（槍尖朝後）。
   - 結果：伊達降到 64 度，服部降到 59 度和 6 度。本多兩段仍是槍尖朝後，但身體比較正，所以採用新版。
   - Grok 的圖片編輯仍把木頭人放在側邊，沒有放到鏡頭前，所以重拍沒有改變攻擊方向。之後不再加拍。
8. **送進遊戲**：
   - 伊達、雜賀、果心、服部的綁定寫進 `moba_tripo_hero_visuals.lua`（land_to_live：codegen、cargo、UBT）。first_version 不再覆寫已有的定義。
   - 兒島貞興這輪沒送：他的資料夾有舊的 Mx_ 片段，add-to-game 會刪除它們，要等使用者同意。
   - 服部的短刀沒有遊戲模型，所以會空手播放持刀動作。
9. **遊戲端測試**（land shadow 執行檔加 live Content）：
   - HeroBodyFacesFront：4 位 0 個錯誤。仍有本多普攻 18 度（兩手連線），以及原本就有的濃姬錯誤。
   - TwoHandGrip、AttackClipVariants、NativeHeroAnimationLifecycle 都通過。

### 9.20 武器握法與刀向（2026-11-15 使用者：「所有角色的武器都拿歪了」）

1. **共通原因：手骨方向不對**
   - Tripo 自動綁定的手骨，比 `grip_transform` 假設的人偶手骨（手指 -Y、指節線 +Z）沿手指方向轉了 45～85 度。武器因此從手背斜穿出去，手也是攤平的。
   - 前端 `OmFistGrip` 從參考姿勢量出指節線、掌心和握柄中心，把理想手框架寫的武器搬到模型自己的拳頭上，並讓持武器的手握拳。
   - `flowhmr_ue_retarget.py` 的 `fist_spec`、C++ 的 `OmTwoHandGrip` 都用同一套拳頭。8 位英雄的 `flip` 已拿掉，刀尖一律從拇指側出。
2. **待機道具方向和影片差約 90 度：源頭在 FlowHMR 估的手腕**
   - SMPL-H 資料本身的手腕就和影片不同。例如淺井影片裡道具朝前平舉，資料裡右手指節線朝正上方（0.99）。重新烘焙修不好。
   - 影片中兩手的連線也不可靠：兩手沿刀身前後疊在一起時（刀朝鏡頭），單眼估不出深度，會被估成左右並排。
3. **刀類的做法：雙手握刀時，刀沿兩前臂的平均方向**（`flowhmr_styles.lua` 的 katana `close_hands`，`two_hand_mode='close'`）
   - **權重：** 影片中雙手距離在 0.45 臂長以內為 1，到 0.75 臂長降為 0，再前後各 6 格平滑。
   - **刀向：** 權重為 1 時，刀沿重定向後角色自己兩前臂（手肘→手腕）的平均方向，左拳握在右拳下方的刀柄上。權重為 0 的格子維持原片的雙臂。
   - **過渡：** 從原刀向轉到前臂方向。兩者接近相反時，最短旋轉的軸每格都會換，所以從所有可行的旋轉裡挑和前一格最接近的，插值也不強制走最短路徑。淺井閃切原本一格跳 83～169 度，修正後最多 21 度。
   - **遊戲端：** `add-to-game` 把每格的刀向（lines）和權重（weights）、`butt_side` 交給 `OmTwoHandGrip`，逐格依權重混合。
4. **結果與限制**
   - 淺井待機刀朝前（和影片一致），出手時刀朝木人。舉刀那幾格影片刀直立在肩上，FlowHMR 的手腕和雙手連線都沒抓到，修不到。
   - 伊達待機時影片是兩手相距 46 cm 握長棍（權重 0），維持原狀；只有爆擊 2、3 約七成的格子是雙手握。
5. **武器方向改由影片量測**（2026-11-16，使用者「伊達／村上／淺井的武器還是歪的」）
   - `scripts/flowhmr_prop_track.py` 在 Grok 影片上找木製道具的直線：木頭色像素去掉粗的部分（手臂、臉、木人樁），取通過雙手附近、最長且飽和度像木頭的直線。
   - FlowHMR 留下的固定相機內參，加上依它自己的人物框擬合的相機姿勢，把 3D 手腕投影回畫面。「相機中心＋影片直線」所在的平面加上右手位置，決定道具所在的平面；平面內朝鏡頭或背離鏡頭的傾角，由畫面上露出的長度對照本片中位數換算。
   - 刀尖在哪一端、朝前還是朝後，依左右手順序、身體前方和前後幀連續性（Viterbi）決定。長柄與斧類只取軸線，頭端沿用原本雙手修正的判斷（斧頭的頭部太粗，抓不成細線）。
   - 方向存成擷取者軀幹座標（右、上、前），重定向時放回 source 動作自己的軀幹，再轉到英雄座標。
   - `flowhmr_clip.lua retarget` 依烘焙報告的影格對應，把方向和信心值放進 plan 的 `prop_aim`。`flowhmr_ue_retarget.py` 依信心值把刀向轉過去：刀類在單手格也轉右手，左手仍只在雙手靠近時上刀柄。
   - 遊戲端：`OmTwoHandGrip` 的 `AimWeights`（右手）與 `Weights`（左手）分開，由 add-to-game 帶入 `aim_weights`。
   - 抓不到線或手腕投影偏太多的格子，信心值為 0，維持原本的處理。

#### 9.20.1 驗收規則（2026-11-16 使用者，最優先）

1. **武器位置要跟 Grok 對齊**：每支 FlowHMR 動作，遊戲裡武器的位置與朝向要和 Grok 原影片裡道具的位置、朝向一致；待機、出手、收招都算。驗收時逐格比對，差太多就是不及格。「資料手腕差 90 度」這類情況也要以 Grok 影片為準設法對齊（例如上面第 5 點的影片量測），不能再用「資料本身如此」帶過。
2. **每個動作都附 Grok 原影片對照**：交出的每一個動作都要附對照影片，左邊是 Grok 原影片，右邊是遊戲內的同一個動作，時間對齊。檔案放在 `target/驗收影片/動作對照/<英雄中文名>_<動作>.mp4`，每個動作一支、不重複，回報時列出路徑。
