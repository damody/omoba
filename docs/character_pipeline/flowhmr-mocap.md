# 影片動作捕捉：Grok 影片 → FlowHMR → UE 動畫

建立日期：2026-11-09。用途：把一段人物動作影片（例如 Grok 生成的影片）轉成 omfue 角色可以用的動畫。

```
影片 (.mp4)
  └─ flowhmr_clip.lua infer   FlowHMR：偵測人物 → 鏡頭 → SAM 3D Body 特徵 → SMPL-H 動作
       target/flowhmr/motions/<name>.npz      poses (T,52,3) 軸角、trans、pelvis_world、關節位置，30 fps
  └─ flowhmr_clip.lua bake    Blender 4.5：scripts/flowhmr_to_library.py
       target/flowhmr/baked/<name>.fbx        CC0 動畫庫骨架（UE 命名：pelvis、spine_01…，65 骨）
  └─ flowhmr_clip.lua verify-ue   UE 5.8 暫存專案匯入檢查（不碰 omfue）
  └─ 下一步：OmCharacterRetarget 的 added_clips → 各英雄骨架（見第 6 節）
```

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
| 工具 | `scripts/flowhmr_clip.lua`（入口）、`scripts/flowhmr_to_library.py`（Blender 執行）、`scripts/flowhmr_ue_verify.py`（UnrealEditor-Cmd 執行） | 是 |

`.py` 檔只在 Blender 和 Unreal 內執行，和 `scripts/mixamo_to_library.py` 一樣；流程入口仍是 Lua。FlowHMR 本身是 Python 專案，由 Lua 呼叫 venv 裡的 python 執行。

## 2. 安裝

從 clone 根目錄執行。已在本機（Windows 11、RTX 5090 32 GB、驅動 610.88）裝好。換機時照下面重做：

```bash
git submodule update --init third_party/flowhmr
git -C third_party/flowhmr submodule update --init --depth 1 third_party/YOLOX third_party/sam-3d-body third_party/vggt-omega
uv venv --python 3.10 target/flowhmr/venv
uv pip install --python target/flowhmr/venv/Scripts/python.exe torch==2.7.1 torchvision==0.22.1 --index-url https://download.pytorch.org/whl/cu128
grep -v -E "^(torch|torchvision|--extra-index)" third_party/flowhmr/requirements.txt > target/flowhmr/req-nontorch.txt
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
2. **SAM 3D Body（必要）**：在 <https://huggingface.co/facebook/sam-3d-body-dinov3> 申請存取。本機的 HF token 目前回應 403，表示還沒有存取權。通過後執行：
   ```bash
   target\flowhmr\venv\Scripts\huggingface-cli.exe download facebook/sam-3d-body-dinov3 --local-dir third_party\flowhmr\ckpts\sam-3d-body-dinov3
   ```
3. **VGGT-Omega（只有移動鏡頭才需要）**：在 <https://huggingface.co/facebook/VGGT-Omega> 申請存取，通過後執行：
   ```bash
   target\flowhmr\venv\Scripts\huggingface-cli.exe download facebook/VGGT-Omega vggt_omega_1b_512.pt --local-dir third_party\flowhmr\ckpts\vggt-omega
   ```
   固定鏡頭的影片加上 `--static-camera` 就不需要這個模型。它的授權禁止商業使用，連輸出也包含在內（見第 8 節），所以建議 Grok 影片一律使用固定鏡頭。
4. **Grok 生影片**：Grok Build CLI（`grok --prompt-file`）有影片生成工具，但 2026-11-09 測試時回應「Video generation failed due to a ZDR issue」：帳號開了零資料保留（ZDR）時，影片工具不能用。要改帳號的 ZDR 設定，或在 grok.com 網頁生成後下載 mp4。這是帳號設定，由使用者決定。

## 4. 從 Grok 影片到 UE 動畫

### 4.1 生成影片

FlowHMR 只看得到影片中的人，所以影片的拍法會直接影響結果。建議用下面的條件：

- 只有一個人，全身（包含腳）在整段影片中都入鏡，背景單純、光線均勻。
- 鏡頭固定，不推拉搖移，不切鏡頭，這樣才能用 `--static-camera`。
- 5～10 秒，一開始和最後各站穩半秒，方便剪出循環或接回待機。
- 寫實人體比例；武器可以拿，但 FlowHMR 只輸出身體和手指，不會輸出武器。
- 要避開會擋住手腳的寬袍、披風和大型道具。

2026-11-09 試用的 prompt（揮劍；因為 ZDR 沒有產出影片）：

> Full-body shot of a single adult martial artist in plain grey training clothes on an empty, evenly lit studio floor with a plain light background. Fixed camera at chest height, about 4 meters away, the whole body including feet always in frame, no camera movement, no cuts. The person stands still for half a second, then performs one big two-handed overhead sword slash with a wooden practice sword, steps forward, and returns to a ready stance. Realistic human proportions and natural motion.

影片放到 `target/flowhmr/videos/`（不進版控）。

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
tools\lua\lua.exe scripts\flowhmr_clip.lua verify-ue --clips Fh_Sword_Slash --ue-root D:\UE5.8_Omoba
```

這個指令在 `target/flowhmr/ue-verify/proj` 建立暫存的 content-only 專案，只在這個專案裡啟用 PythonScriptPlugin，不會改到 omfue 的插件設定。它用 NullRHI 執行 UnrealEditor-Cmd，先匯入動畫庫 mesh，再把 clip 匯入到它的骨架上。接著比對幀數，以及 pelvis、Head、雙手、左腳在探測幀的位置，與 Blender 寫出的數值相差超過 0.5 cm 就失敗。啟動前會確認可用實體記憶體至少有 50 GB。UE 回報的 frames 是幀間隔數，等於 key 數減 1。

## 5. 2026-11-09 驗證紀錄

| 項目 | 結果 |
|---|---|
| venv | torch 2.7.1+cu128，`torch.cuda.is_available()` True，RTX 5090 sm_120；`flowhmr.pipeline.v2m_inference`、SAM、VGGT 模組都能匯入 |
| FlowHMR 真實推論 | **還沒跑**：缺 SMPL-H、SAM 3D Body（第 3 節） |
| bake：合成動作 | 90 幀；以骨架火柴人在 Blender 渲染目視確認：第 45 幀右手上舉、蹲下、上身前傾，第 89 幀回到 T-pose 並轉 30° |
| bake：仿 FlowHMR 格式 npz | 這是測試用 fixture，用自訂骨長正向運動學產生 `poses`／`trans`／`pelvis_world`／`local_joints_positions`，並模擬上游的 180° 旋轉，不含任何 SMPL 資料。180° 補正判斷正確（前進方向和朝向一致）；骨盆高度估計 0.95 m，和 fixture 骨長加 0.17 m 相符；`--face first` 與 `--face none --root-motion inplace` 的各骨頭高度完全相同 |
| UE 5.8.4 匯入 | 三個 clip 都成功：89／59／59 個幀間隔，65 條骨骼軌，五個探測骨頭與 Blender 的誤差都在 0.5 cm 內（實測 ≤0.02 cm，UE 的 Y 等於 Blender 的 −Y）。log 只有動畫庫原本就有的 bind pose 與 smoothing group 警告 |

## 6. 下一步：套到英雄骨架

各英雄的 Tripo 骨架已經有從動畫庫重定向的 retargeter，`OmCharacterRetarget` commandlet 在 plan 有 `added_clips` 時，會把額外的動畫庫骨架 FBX 匯入並重定向到 `/Game/Omoba/Characters/AddedClipsV1/<hero>/`（`scripts/mixamo_clips.lua` 就是這樣用的）。

**注意**：commandlet 每次執行時，會先刪除該英雄 `AddedClipsV1/<hero>/` 裡既有的所有 clip，再重建這次 plan 列出的 clip。如果只把 FlowHMR 的 clip 傳進去，該英雄原有的 Mixamo clip 會被刪掉。所以目前沒有提供 FlowHMR 單獨的 retarget 子指令，也還沒在 omfue 上執行。建議的接法：

1. 在 `scripts/mixamo_clips.lua` 的 `CLIPS` 加入一種來源，例如 `Fh_Sword_Slash={baked='target/flowhmr/baked/Fh_Sword_Slash.fbx'}`。這種 clip 不重新 bake，直接加入 `added`，讓 FlowHMR 和 Mixamo 的 clip 一起進同一次 commandlet。
2. 用 `mixamo_clips.lua --ue-root D:\UE5.8_Omoba --heroes <hero> --reuse-baked`，把該英雄所有 clip 一起列出。
3. 依 `docs/plans/2026-10-24-omfue-month-mvp/unreal-art-guide.md` 把 clip 綁到英雄的動畫槽，再用 Editor 預覽確認。
4. 如果動作要用在技能上，還要決定接觸幀（mixamo_clips 的第 6 欄），並視需要限制身體轉角。這些參數目前只寫在 `mixamo_to_library.py` 裡，FlowHMR 這邊還沒有對應選項。

## 7. 已知限制

- 上游只在 Linux 驗證過。Windows 上目前只確認能安裝和匯入，完整推論還沒跑。
- 第一次推論時，SAM 3D Body 的 DINOv3 backbone 可能還會另外下載程式碼或權重（沒有實測過）。若失敗，先確認網路和 HF 存取權。
- 沒有安裝上游選用的 FBX 輸出（`fbxsdkpy`，上游只在 Python 3.10 驗證，Windows wheel 是否可用沒有確認）。我們的 FBX 由 Blender 產生，這部分不受影響。
- 沒有安裝 RGBMocap 後處理（`--postprocess`，地面接觸與 IK，需要 C++ 編譯）。腳滑、穿地的情況可能比網頁 demo 明顯。PHC＋物理模擬（GRPO 訓練、追蹤評分）需要 Linux 版 Isaac Gym，不打算在本機使用。
- 生成影片中的人體比例、肢體穿插和瞬移會直接變成動作錯誤。鏡頭移動但沒有 VGGT 時，root 軌跡會錯。
- 手指來自 SAM 3D Body 的手部特徵，品質依手部清晰度而定；拿武器時通常需要在 Editor 修正握姿。
- 骨盆高度用「大腿＋小腿＋0.17 m」估計，誤差會讓整體上下偏移幾公分；可以用 `--ratio` 修正。
- 重定向到英雄骨架還沒做（第 6 節）。

## 8. 授權（使用前必讀）

| 元件 | 授權 | 限制 |
|---|---|---|
| FlowHMR 程式碼 | Apache-2.0 | 可商用 |
| FlowHMR 權重（flowhmr_base／latest） | FlowHMR Model Weights License | **只能用於非商業的教育、研究與非營利用途**；商用要聯絡作者（zhankewang0@gmail.com） |
| SMPL-H（MANO 網站） | MPI 學術授權 | 非商業研究；商用需另外向 Meshcapade 取得授權 |
| SAM 3D Body | Meta SAM License | 需要申請存取；依 SAM License 與可接受使用政策 |
| VGGT-Omega | FAIR Noncommercial Research License | **不得商用，連「輸出或結果」也不得用於商業用途**；固定鏡頭請用 `--static-camera` 避開 |
| YOLOX | Apache-2.0 | 可商用 |
| GVHMR J_regressor | 從 SMPL 衍生的公開檔 | 隨 SMPL 授權 |
| Grok 生成影片 | 依 xAI 服務條款 | 由使用者確認 |

結論：目前這條流程產出的動畫，只適合原型和內部研究。若 omoba 要商業發行，至少要取得 FlowHMR 權重的商用授權與 SMPL-H 的商用授權，並避免使用 VGGT-Omega；否則動作就要改用可商用的來源（例如手 K 或已確認授權的動作庫）。這個決定交給使用者。
